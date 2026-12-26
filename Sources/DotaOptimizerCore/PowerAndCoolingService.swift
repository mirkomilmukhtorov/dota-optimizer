import Foundation

public enum LowPowerChangeResult: Equatable, Sendable {
    case alreadyEnabled
    case enabledNow
    case restoredOff
    case cancelledByUser
    case failed(String)
}

public final class PowerAndCoolingService: @unchecked Sendable {
    public static let sudoersPath = "/etc/sudoers.d/dota-optimizer"

    private let lock = NSLock()
    private var sleepActivity: NSObjectProtocol?
    private var enabledLowPowerDuringSession = false

    public init() {}

    public var isLowPowerModeCurrentlyEnabled: Bool {
        ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    public var didEnableLowPowerDuringSession: Bool {
        lock.withLock { enabledLowPowerDuringSession }
    }

    /// Builds a tightly scoped sudoers line allowing ONLY toggling `pmset -a lowpowermode 0|1`
    /// for the validated local username (no wildcards, no shell access).
    public static func buildSudoersRule(username: String) -> String? {
        guard !username.isEmpty,
              username.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "_" || $0 == "-") }) else {
            return nil
        }
        return "\(username) ALL=(root) NOPASSWD: /usr/bin/pmset -a lowpowermode 0, /usr/bin/pmset -a lowpowermode 1\n"
    }

    public func beginKeepAwake() {
        lock.withLock {
            guard sleepActivity == nil else { return }
            sleepActivity = ProcessInfo.processInfo.beginActivity(
                options: [.idleSystemSleepDisabled, .idleDisplaySleepDisabled, .userInitiated],
                reason: "Dota 2 optimized session active"
            )
        }
    }

    public func endKeepAwake() {
        lock.withLock {
            if let token = sleepActivity {
                ProcessInfo.processInfo.endActivity(token)
                sleepActivity = nil
            }
        }
    }

    public func enableLowPowerModeForSession() async -> LowPowerChangeResult {
        if ProcessInfo.processInfo.isLowPowerModeEnabled {
            lock.withLock { enabledLowPowerDuringSession = false }
            return .alreadyEnabled
        }

        // Fast silent path: works with zero prompts once `/etc/sudoers.d/dota-optimizer` is installed.
        if await runPasswordlessPmset(lowPowerValue: 1) {
            lock.withLock { enabledLowPowerDuringSession = true }
            return .enabledNow
        }

        // One-time native admin setup: validates with `visudo -cf`, installs scoped rule, and applies Low Power Mode.
        let outcome = await installScopedRuleAndRunPmset(lowPowerValue: 1)
        switch outcome {
        case .success:
            lock.withLock { enabledLowPowerDuringSession = true }
            return .enabledNow
        case .cancelled:
            return .cancelledByUser
        case .failure(let msg):
            return .failed(msg)
        }
    }

    public func restoreLowPowerModeIfNeeded() async -> LowPowerChangeResult? {
        let shouldRestore = lock.withLock { enabledLowPowerDuringSession }
        guard shouldRestore else { return nil }

        // Silent restore using scoped sudoers rule (zero prompts on exit).
        if await runPasswordlessPmset(lowPowerValue: 0) {
            lock.withLock { enabledLowPowerDuringSession = false }
            return .restoredOff
        }

        let outcome = await installScopedRuleAndRunPmset(lowPowerValue: 0)
        switch outcome {
        case .success:
            lock.withLock { enabledLowPowerDuringSession = false }
            return .restoredOff
        case .cancelled:
            return .cancelledByUser
        case .failure(let msg):
            return .failed(msg)
        }
    }

    private enum AdminOutcome {
        case success
        case cancelled
        case failure(String)
    }

    private func runPasswordlessPmset(lowPowerValue: Int) async -> Bool {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
                proc.arguments = ["-n", "/usr/bin/pmset", "-a", "lowpowermode", String(lowPowerValue)]
                proc.standardOutput = Pipe()
                proc.standardError = Pipe()
                do {
                    try proc.run()
                    proc.waitUntilExit()
                    continuation.resume(returning: proc.terminationStatus == 0)
                } catch {
                    continuation.resume(returning: false)
                }
            }
        }
    }

    private func installScopedRuleAndRunPmset(lowPowerValue: Int) async -> AdminOutcome {
        guard let rule = Self.buildSudoersRule(username: NSUserName()) else {
            return .failure("Invalid macOS username for scoped Low Power rule.")
        }

        let tmpURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("dota-opt-sudoers-\(UUID().uuidString)")
        do {
            try rule.write(to: tmpURL, atomically: true, encoding: .utf8)
        } catch {
            return .failure(error.localizedDescription)
        }

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                defer { try? FileManager.default.removeItem(at: tmpURL) }

                let safeTmp = tmpURL.path.replacingOccurrences(of: "'", with: "'\\''")
                let shellCmd = "/usr/sbin/visudo -cf '\(safeTmp)' && /usr/sbin/chown root:wheel '\(safeTmp)' && /bin/chmod 0440 '\(safeTmp)' && /bin/mkdir -p /etc/sudoers.d && /bin/mv '\(safeTmp)' \(Self.sudoersPath) && /usr/bin/pmset -a lowpowermode \(lowPowerValue)"
                let escapedForAppleScript = shellCmd
                    .replacingOccurrences(of: "\\", with: "\\\\")
                    .replacingOccurrences(of: "\"", with: "\\\"")

                let prompt = "One-time setup: allow Dota Optimizer to toggle Low Power Mode silently without future password prompts."
                let script = "do shell script \"\(escapedForAppleScript)\" with prompt \"\(prompt)\" with administrator privileges"

                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                proc.arguments = ["-e", script]

                let errPipe = Pipe()
                proc.standardError = errPipe
                proc.standardOutput = Pipe()

                do {
                    try proc.run()
                    proc.waitUntilExit()
                    if proc.terminationStatus == 0 {
                        continuation.resume(returning: .success)
                        return
                    }
                    let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                    let errText = String(data: errData, encoding: .utf8) ?? ""
                    if errText.contains("-128") || errText.localizedCaseInsensitiveContains("cancel") {
                        continuation.resume(returning: .cancelled)
                    } else {
                        continuation.resume(returning: .failure(errText.trimmingCharacters(in: .whitespacesAndNewlines)))
                    }
                } catch {
                    continuation.resume(returning: .failure(error.localizedDescription))
                }
            }
        }
    }
}
