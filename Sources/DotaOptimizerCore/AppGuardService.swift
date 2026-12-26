import AppKit
import Darwin
import Foundation

public struct AppGuardService: Sendable {
    public static let macsFanControlBundleID = "com.crystalidea.macsfancontrol"
    public static let macsFanControlAppPath = "/Applications/Macs Fan Control.app"
    public static let spotifyBundleID = "com.spotify.client"
    public static let discordBundleID = "com.hnc.Discord"
    public static let steamBundleID = "com.valvesoftware.steam"

    private static let protectedBundleIDs: [String: String] = [
        "com.spotify.client": "Protected music app",
        "com.hnc.discord": "Protected voice chat",
        "com.crystalidea.macsfancontrol": "Active fan cooling",
        "com.apphousekitchen.aldente-pro": "Battery charge guard",
        "com.apphousekitchen.aldente": "Battery charge guard",
        "com.davidwernhart.aldente": "Battery charge guard",
        "com.mirko.battery-hud": "Battery charge guard",
        "com.valvesoftware.steam": "Required for Dota 2",
        "com.valvesoftware.steam.helper": "Required for Dota 2",
        "com.valvesoftware.dota2": "Game client",
        "com.apple.finder": "macOS system",
        "com.apple.systempreferences": "macOS system",
        "com.apple.systemsettings": "macOS system",
        "com.mirko.dota-optimizer": "Optimizer app"
    ]

    private static let protectedNameFragments: [(String, String)] = [
        ("spotify", "Protected music app"),
        ("discord", "Protected voice chat"),
        ("macs fan control", "Active fan cooling"),
        ("aldente", "Battery charge guard"),
        ("steam", "Required for Dota 2"),
        ("dota 2", "Game client"),
        ("dota2", "Game client"),
        ("dota optimizer", "Optimizer app"),
        ("finder", "macOS system")
    ]

    public init() {}

    /// Pure protection check guaranteeing Spotify, Discord, Macs Fan Control, AlDente, Steam, and Dota 2
    /// can never be terminated even if accidentally added to auto-quit settings.
    public static func protectionStatus(bundleIdentifier: String?, name: String) -> (isProtected: Bool, reason: String?) {
        if let bid = bundleIdentifier?.lowercased(), let reason = protectedBundleIDs[bid] {
            return (true, reason)
        }
        let loweredName = name.lowercased()
        for (fragment, reason) in protectedNameFragments where loweredName.contains(fragment) {
            return (true, reason)
        }
        return (false, nil)
    }

    @MainActor
    public func listRunningRegularApps() -> [RunningAppInfo] {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let apps = NSWorkspace.shared.runningApplications.filter { app in
            app.activationPolicy == .regular && app.processIdentifier != ownPID
        }

        var seen = Set<String>()
        var results: [RunningAppInfo] = []

        for app in apps {
            guard let bundleID = app.bundleIdentifier, !bundleID.isEmpty else { continue }
            guard !seen.contains(bundleID) else { continue }
            seen.insert(bundleID)

            let name = app.localizedName ?? bundleID
            let status = Self.protectionStatus(bundleIdentifier: bundleID, name: name)
            results.append(
                RunningAppInfo(
                    bundleIdentifier: bundleID,
                    name: name,
                    bundleURL: app.bundleURL,
                    isProtected: status.isProtected,
                    protectionReason: status.reason,
                    isHidden: app.isHidden
                )
            )
        }

        return results.sorted { lhs, rhs in
            if lhs.isProtected != rhs.isProtected {
                return lhs.isProtected && !rhs.isProtected
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    /// Hides Spotify, Discord, and optionally Steam windows (never quits them) so Chromium animations
    /// stop burning GPU/CPU. Pass `includeSteam: false` in Steam Lite Mode so Steam Friends & Chat stays usable.
    @MainActor
    public func hideSpotifyAndDiscord(includeSteam: Bool = true) -> [String] {
        var hiddenNames: [String] = []
        for app in NSWorkspace.shared.runningApplications {
            let bid = app.bundleIdentifier?.lowercased() ?? ""
            let name = app.localizedName ?? ""
            let isMedia = bid == Self.spotifyBundleID.lowercased()
                || bid == Self.discordBundleID.lowercased()
                || name.caseInsensitiveCompare("Spotify") == .orderedSame
                || name.caseInsensitiveCompare("Discord") == .orderedSame
            let isSteam = includeSteam && (
                bid == Self.steamBundleID.lowercased()
                || name.caseInsensitiveCompare("Steam") == .orderedSame
            )
            if isMedia || isSteam {
                if !app.isHidden {
                    app.hide()
                }
                hiddenNames.append(name.isEmpty ? bid : name)
            }
        }
        return Array(Set(hiddenNames)).sorted()
    }

    @MainActor
    public func isAppRunning(bundleID: String, fallbackName: String? = nil) -> Bool {
        let targetID = bundleID.lowercased()
        return NSWorkspace.shared.runningApplications.contains { app in
            if app.bundleIdentifier?.lowercased() == targetID {
                return true
            }
            if let fallback = fallbackName,
               let name = app.localizedName,
               name.localizedCaseInsensitiveContains(fallback) {
                return true
            }
            return false
        }
    }

    @MainActor
    public func ensureMacsFanControlRunning() async -> String {
        if isAppRunning(bundleID: Self.macsFanControlBundleID, fallbackName: "Macs Fan Control") {
            return "Running"
        }
        let url = URL(fileURLWithPath: Self.macsFanControlAppPath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return "Not installed"
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        config.hides = true
        do {
            _ = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
            return "Started"
        } catch {
            return "Launch failed"
        }
    }

    /// Builds the `NSWorkspace.OpenConfiguration` for opening Macs Fan Control.
    /// Because Macs Fan Control runs as a menu-bar agent (`LSUIElement = 1`), its Qt single-instance
    /// guard (`QApplicationExSingle`) only calls `slotRestore()` to reveal the hidden main window
    /// when a new launch instance signals the already-running process.
    @MainActor
    public static func openConfigurationForMacsFanControl(isAlreadyRunning: Bool) -> NSWorkspace.OpenConfiguration {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        config.createsNewApplicationInstance = isAlreadyRunning
        return config
    }

    @MainActor
    @discardableResult
    public func openMacsFanControl() -> Bool {
        let url = URL(fileURLWithPath: Self.macsFanControlAppPath)
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        let running = isAppRunning(
            bundleID: Self.macsFanControlBundleID,
            fallbackName: "Macs Fan Control"
        )
        let config = Self.openConfigurationForMacsFanControl(isAlreadyRunning: running)
        NSWorkspace.shared.openApplication(at: url, configuration: config, completionHandler: nil)
        return true
    }

    /// Pure check: should this running app be paused on Dota launch?
    public static func shouldCloseOnLaunch(
        bundleIdentifier: String?,
        name: String,
        keepRunningBundleIDs: [String]
    ) -> Bool {
        if protectionStatus(bundleIdentifier: bundleIdentifier, name: name).isProtected {
            return false
        }
        if let bid = bundleIdentifier?.lowercased(),
           keepRunningBundleIDs.contains(where: { $0.lowercased() == bid }) {
            return false
        }
        return true
    }

    /// Gracefully closes all running regular desktop apps EXCEPT hard-protected apps
    /// (Spotify, Discord, Macs Fan Control, AlDente, Steam, Dota 2, Finder, self)
    /// and any user-marked `keepRunningBundleIDs`. Returns records so they reopen on exit.
    @MainActor
    public func pauseAllOtherApps(keepRunningBundleIDs: [String]) -> [PausedAppRecord] {
        var paused: [PausedAppRecord] = []
        let ownPID = ProcessInfo.processInfo.processIdentifier

        for app in NSWorkspace.shared.runningApplications {
            guard app.processIdentifier != ownPID,
                  app.activationPolicy == .regular,
                  let bid = app.bundleIdentifier,
                  !bid.isEmpty else {
                continue
            }

            let name = app.localizedName ?? bid
            guard Self.shouldCloseOnLaunch(
                bundleIdentifier: bid,
                name: name,
                keepRunningBundleIDs: keepRunningBundleIDs
            ) else {
                continue
            }

            if let url = app.bundleURL {
                if app.terminate() {
                    paused.append(PausedAppRecord(bundleIdentifier: bid, name: name, bundleURL: url))
                }
            }
        }
        return paused
    }

    @MainActor
    public func restorePausedApps(_ records: [PausedAppRecord]) async -> Int {
        var reopened = 0
        for record in records {
            if isAppRunning(bundleID: record.bundleIdentifier) {
                continue
            }
            guard FileManager.default.fileExists(atPath: record.bundleURL.path) else { continue }
            let config = NSWorkspace.OpenConfiguration()
            config.activates = false
            do {
                _ = try await NSWorkspace.shared.openApplication(at: record.bundleURL, configuration: config)
                reopened += 1
            } catch {
                continue
            }
        }
        return reopened
    }

    @MainActor
    public func launchDota2() -> Bool {
        guard let url = URL(string: "steam://rungameid/570") else { return false }
        return NSWorkspace.shared.open(url)
    }

    /// Zero-spawn Darwin `libproc` process check for the current user (avoids forking `/usr/bin/pgrep`).
    public static func hasRunningProcess(named exactName: String) -> Bool {
        let uid = getuid()
        let byteEstimate = proc_listpids(UInt32(PROC_UID_ONLY), uid, nil, 0)
        guard byteEstimate > 0 else { return false }
        let capacity = Int(byteEstimate) / MemoryLayout<pid_t>.size + 64
        var pids = [pid_t](repeating: 0, count: capacity)
        let bytesReturned = pids.withUnsafeMutableBufferPointer { buf -> Int32 in
            proc_listpids(
                UInt32(PROC_UID_ONLY),
                uid,
                buf.baseAddress,
                Int32(buf.count * MemoryLayout<pid_t>.size)
            )
        }
        guard bytesReturned > 0 else { return false }
        let count = Int(bytesReturned) / MemoryLayout<pid_t>.size

        var nameBuf = [CChar](repeating: 0, count: 256)
        var pathBuf = [CChar](repeating: 0, count: Int(MAXPATHLEN))

        for i in 0..<count {
            let pid = pids[i]
            guard pid > 0 else { continue }

            let nameLen = nameBuf.withUnsafeMutableBufferPointer { buf -> Int32 in
                proc_name(pid, buf.baseAddress, UInt32(buf.count))
            }
            if nameLen > 0 {
                let procName = String(
                    decoding: nameBuf.prefix(Int(nameLen)).map { UInt8(bitPattern: $0) },
                    as: UTF8.self
                )
                if procName.caseInsensitiveCompare(exactName) == .orderedSame {
                    return true
                }
            }

            let pathLen = pathBuf.withUnsafeMutableBufferPointer { buf -> Int32 in
                proc_pidpath(pid, buf.baseAddress, UInt32(buf.count))
            }
            if pathLen > 0 {
                let path = String(
                    decoding: pathBuf.prefix(Int(pathLen)).map { UInt8(bitPattern: $0) },
                    as: UTF8.self
                )
                let base = URL(fileURLWithPath: path).lastPathComponent
                if base.caseInsensitiveCompare(exactName) == .orderedSame {
                    return true
                }
            }
        }
        return false
    }

    public func isDotaRunning() async -> Bool {
        let workspaceHit = await MainActor.run {
            NSWorkspace.shared.runningApplications.contains { app in
                if let bid = app.bundleIdentifier?.lowercased(), bid.contains("dota2") {
                    return true
                }
                if let exec = app.executableURL?.lastPathComponent.lowercased(), exec == "dota2" {
                    return true
                }
                if let name = app.localizedName?.lowercased(), name == "dota 2" || name == "dota2" {
                    return true
                }
                return false
            }
        }
        if workspaceHit { return true }

        return Self.hasRunningProcess(named: "dota2")
    }
}
