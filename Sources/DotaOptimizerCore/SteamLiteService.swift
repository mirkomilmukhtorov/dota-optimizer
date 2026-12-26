import AppKit
import Foundation

/// Manages Steam's memory footprint during Dota 2 sessions while keeping the user's active
/// Steam account login and Steam Friends & Chat untouched.
///
/// Strategy:
/// - Never quits or restarts an already-running Steam client on launch (preserves multi-account
///   login and avoids dropping `steam://rungameid/570` behind the Steam account picker).
/// - When Steam is already running, sends `steam://open/minigameslist` in the background so Steam
///   collapses its heavy Store/Library view into Small Mode while keeping Friends & Chat active.
/// - When Steam is closed before launch, `BackupAndConfigService` patches `SmallMode = 1`,
///   `LibraryLowPerfMode = 1`, `LibraryLowBandwidthMode = 1`, and `LibraryDisableCommunityContent = 1`
///   across all Steam accounts (preserving `SignIntoFriends`), and `steam://rungameid/570` is opened
///   directly so Steam queues Dota 2 across the multi-account picker.
public struct SteamLiteService: Sendable {
    public init() {}

    /// Pure parser for `ps -axo rss,args` output returning whether Steam is running and total RSS (MB)
    /// across `steam_osx` and all `Steam Helper` / `steamwebhelper` processes.
    public static func inspectSteamProcesses(psOutput: String) -> (steamRunning: Bool, totalMemoryMB: Int) {
        var steamRunning = false
        var totalKB = 0

        for rawLine in psOutput.split(separator: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            let parts = line.split(maxSplits: 1, whereSeparator: { $0.isWhitespace })
            guard parts.count == 2, let rssKB = Int(parts[0]) else { continue }
            let lower = String(parts[1]).lowercased()

            let isSteamCore = lower.contains("/steam_osx") || lower.hasSuffix("steam_osx")
            let isSteamHelper = lower.contains("steam helper.app/contents/macos/steam helper")
                || lower.contains("steamwebhelper")

            if isSteamCore {
                steamRunning = true
                totalKB += rssKB
            } else if isSteamHelper {
                totalKB += rssKB
            }
        }

        return (steamRunning, totalKB / 1024)
    }

    public func currentSteamMemorySnapshot() async -> (steamRunning: Bool, totalMemoryMB: Int) {
        let output = await runCommandOutput("/bin/ps", arguments: ["-axo", "rss,args"])
        return Self.inspectSteamProcesses(psOutput: output)
    }

    /// Switches an already-running Steam client into Small Mode without logging out, restarting,
    /// or closing Friends & Chat.
    @MainActor
    public func switchRunningSteamToSmallMode() {
        guard let url = URL(string: "steam://open/minigameslist") else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        NSWorkspace.shared.open(url, configuration: config, completionHandler: nil)
    }

    /// Gracefully asks Steam to exit (used only when the optional "Quit Steam after Dota exits"
    /// setting is enabled and Dota 2 has closed).
    @MainActor
    public func quitSteamGracefully(timeoutSeconds: Double = 6.0) async -> Bool {
        let steamApps = NSWorkspace.shared.runningApplications.filter { app in
            app.bundleIdentifier?.lowercased() == AppGuardService.steamBundleID
                || app.localizedName?.caseInsensitiveCompare("Steam") == .orderedSame
        }

        if steamApps.isEmpty {
            let snap = await currentSteamMemorySnapshot()
            if !snap.steamRunning { return true }
        }

        for app in steamApps {
            _ = app.terminate()
        }

        let deadline = Date().addingTimeInterval(timeoutSeconds)
        var sentExitURL = false

        while Date() < deadline {
            try? await Task.sleep(for: .milliseconds(300))
            let snap = await currentSteamMemorySnapshot()
            if !snap.steamRunning {
                return true
            }
            if !sentExitURL && Date() > deadline.addingTimeInterval(-timeoutSeconds * 0.5) {
                sentExitURL = true
                if let url = URL(string: "steam://exit") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
        return false
    }

    private func runCommandOutput(_ executable: String, arguments: [String]) async -> String {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: executable)
                proc.arguments = arguments
                let outPipe = Pipe()
                proc.standardOutput = outPipe
                proc.standardError = Pipe()
                do {
                    try proc.run()
                    let data = outPipe.fileHandleForReading.readDataToEndOfFile()
                    proc.waitUntilExit()
                    continuation.resume(returning: String(data: data, encoding: .utf8) ?? "")
                } catch {
                    continuation.resume(returning: "")
                }
            }
        }
    }
}
