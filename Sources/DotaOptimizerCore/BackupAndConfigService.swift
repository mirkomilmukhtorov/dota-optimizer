import Foundation

public struct BackupAndConfigService: Sendable {
    public let backupRoot: URL
    public let locator: SteamAccountLocator

    public init(backupRoot: URL? = nil, locator: SteamAccountLocator = SteamAccountLocator()) {
        if let root = backupRoot {
            self.backupRoot = root
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
            self.backupRoot = appSupport
                .appendingPathComponent("DotaOptimizer/backups", isDirectory: true)
        }
        self.locator = locator
    }

    public func hasAnyBackup() -> Bool {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: backupRoot, includingPropertiesForKeys: nil) else {
            return false
        }
        return !items.isEmpty
    }

    public func applyProfile(
        _ profile: ThermalProfile,
        applyToAllAccounts: Bool,
        isSteamRunning: Bool,
        enforce1080p16x9: Bool = true,
        enableSteamLiteMode: Bool = false,
        settings: OptimizerSettings? = nil
    ) throws -> ConfigApplyResult {
        let allAccounts = locator.discoverAccounts()
        guard !allAccounts.isEmpty else {
            throw NSError(
                domain: "DotaOptimizer.Config",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "No Dota 2 local config folder found under Steam userdata."]
            )
        }

        let targets = applyToAllAccounts ? allAccounts : [allAccounts[0]]
        let fm = FileManager.default
        var createdAnyBackup = false
        var updatedLaunchOptions = false
        var skippedLaunchOptionsSteamRunning = false
        var conflictingFPSFlag: String?

        let videoPatch = settings.map { profile.videoUpdates(using: $0) }
            ?? profile.videoUpdates(enforce1080p16x9: enforce1080p16x9)
        let convarPatch = settings.map { profile.convarUpdates(using: $0) }
            ?? profile.convarUpdates
        let shouldApplyLaunchFlags = settings?.applyLaunchFlags ?? true

        for account in targets {
            let acctBackupDir = backupRoot.appendingPathComponent(account.id, isDirectory: true)
            try fm.createDirectory(at: acctBackupDir, withIntermediateDirectories: true)

            if fm.fileExists(atPath: account.videoConfigURL.path) {
                if try backupOnceIfNeeded(source: account.videoConfigURL, destinationDir: acctBackupDir) {
                    createdAnyBackup = true
                }
                let raw = try String(contentsOf: account.videoConfigURL, encoding: .utf8)
                let patched = ValveConfigPatcher.patchVideoConfig(
                    text: raw,
                    updates: videoPatch
                )
                if patched != raw {
                    try atomicWrite(patched, to: account.videoConfigURL)
                }
            }

            if fm.fileExists(atPath: account.machineConvarsURL.path) {
                if try backupOnceIfNeeded(source: account.machineConvarsURL, destinationDir: acctBackupDir) {
                    createdAnyBackup = true
                }
                let raw = try String(contentsOf: account.machineConvarsURL, encoding: .utf8)
                let patched = ValveConfigPatcher.patchMachineConvars(text: raw, updates: convarPatch)
                if patched != raw {
                    try atomicWrite(patched, to: account.machineConvarsURL)
                }
            }

            if shouldApplyLaunchFlags && fm.fileExists(atPath: account.localConfigURL.path) {
                let raw = try String(contentsOf: account.localConfigURL, encoding: .utf8)
                if isSteamRunning {
                    skippedLaunchOptionsSteamRunning = true
                    if conflictingFPSFlag == nil {
                        conflictingFPSFlag = ValveConfigPatcher.detectConflictingFPSLaunchOption(
                            text: raw,
                            appId: "570",
                            targetFPSMax: profile.fpsMax
                        )
                    }
                } else {
                    if try backupOnceIfNeeded(source: account.localConfigURL, destinationDir: acctBackupDir) {
                        createdAnyBackup = true
                    }
                    let (patched, didChange) = ValveConfigPatcher.patchLocalConfigLaunchOptions(
                        text: raw,
                        appId: "570",
                        requiredFlags: profile.launchFlags,
                        targetFPSMax: profile.fpsMax
                    )
                    if didChange {
                        try atomicWrite(patched, to: account.localConfigURL)
                        updatedLaunchOptions = true
                    }
                }
            }
        }

        // Apply Steam Lite Mode (SmallMode + low perf/bandwidth + disable community content,
        // keeping Friends Chat enabled) across ALL discovered Steam accounts when Steam is closed,
        // so whichever account the user signs into starts in Small Mode.
        if enableSteamLiteMode && !isSteamRunning {
            for account in allAccounts {
                guard fm.fileExists(atPath: account.localConfigURL.path) else { continue }
                let acctBackupDir = backupRoot.appendingPathComponent(account.id, isDirectory: true)
                try fm.createDirectory(at: acctBackupDir, withIntermediateDirectories: true)
                if try backupOnceIfNeeded(source: account.localConfigURL, destinationDir: acctBackupDir) {
                    createdAnyBackup = true
                }
                let raw = try String(contentsOf: account.localConfigURL, encoding: .utf8)
                let (patched, didChange) = ValveConfigPatcher.patchLocalConfigSteamLiteMode(text: raw)
                if didChange {
                    try atomicWrite(patched, to: account.localConfigURL)
                }
            }
        }

        return ConfigApplyResult(
            accountsUpdated: targets.count,
            launchOptionsUpdated: updatedLaunchOptions,
            launchOptionsSkippedSteamRunning: skippedLaunchOptionsSteamRunning,
            backupCreated: createdAnyBackup,
            conflictingSteamFPSFlag: conflictingFPSFlag
        )
    }

    /// Restores every backed-up `video.txt`, `machine_convars.vcfg`, and (when Steam is closed) `localconfig.vdf`.
    public func restoreOriginalConfigs(isSteamRunning: Bool) throws -> Int {
        let fm = FileManager.default
        let accountsByID = Dictionary(uniqueKeysWithValues: locator.discoverAccounts().map { ($0.id, $0) })
        guard let backupDirs = try? fm.contentsOfDirectory(
            at: backupRoot,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }

        var restoredFiles = 0
        for dir in backupDirs {
            let acctID = dir.lastPathComponent
            guard let account = accountsByID[acctID] else { continue }

            let videoBackup = dir.appendingPathComponent("video.txt")
            if fm.fileExists(atPath: videoBackup.path) {
                let data = try Data(contentsOf: videoBackup)
                try data.write(to: account.videoConfigURL, options: .atomic)
                restoredFiles += 1
            }

            let convarsBackup = dir.appendingPathComponent("machine_convars.vcfg")
            if fm.fileExists(atPath: convarsBackup.path) {
                let data = try Data(contentsOf: convarsBackup)
                try data.write(to: account.machineConvarsURL, options: .atomic)
                restoredFiles += 1
            }

            let localConfigBackup = dir.appendingPathComponent("localconfig.vdf")
            if !isSteamRunning, fm.fileExists(atPath: localConfigBackup.path) {
                let data = try Data(contentsOf: localConfigBackup)
                try data.write(to: account.localConfigURL, options: .atomic)
                restoredFiles += 1
            }
        }

        return restoredFiles
    }

    /// Reads the currently active account's effective `fps_max` and `fps_max_ui` for UI display.
    public func readActiveSummary() -> (fpsMax: String?, fpsMaxUI: String?, accountCount: Int) {
        let accounts = locator.discoverAccounts()
        guard let primary = accounts.first,
              let raw = try? String(contentsOf: primary.machineConvarsURL, encoding: .utf8) else {
            return (nil, nil, accounts.count)
        }
        return (
            extractValue(for: "fps_max", in: raw),
            extractValue(for: "fps_max_ui", in: raw),
            accounts.count
        )
    }

    private func extractValue(for key: String, in text: String) -> String? {
        let pattern = "\"\(NSRegularExpression.escapedPattern(for: key))\"\\s+\"([^\"]*)\""
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges >= 2,
              let range = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[range])
    }

    private func backupOnceIfNeeded(source: URL, destinationDir: URL) throws -> Bool {
        let fm = FileManager.default
        let dest = destinationDir.appendingPathComponent(source.lastPathComponent)
        guard !fm.fileExists(atPath: dest.path) else { return false }
        try fm.copyItem(at: source, to: dest)
        return true
    }

    private func atomicWrite(_ text: String, to url: URL) throws {
        guard let data = text.data(using: .utf8) else { return }
        try data.write(to: url, options: .atomic)
    }
}
