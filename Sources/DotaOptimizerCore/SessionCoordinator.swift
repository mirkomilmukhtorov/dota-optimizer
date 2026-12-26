import Foundation
import Observation

@MainActor
@Observable
public final class SessionCoordinator {
    public var settings: OptimizerSettings
    public var phase: SessionPhase = .idle
    public var steps: [SessionStepItem] = []
    public var snapshot: ThermalSnapshot = .placeholder
    public var runningApps: [RunningAppInfo] = []
    public var activeDevProcesses: [DevProcessMatch] = []
    public var pausedApps: [PausedAppRecord] = []
    public var hardwareSubtitle: String
    public var activeConfigSummary: String = ""
    public var discoveredAccountCount: Int = 0
    public var hasBackup: Bool = false
    public var toastMessage: String?

    public var isMonitorTabVisible: Bool = false
    public var isWindowVisible: Bool = true
    public var isDormant: Bool = false

    public var onTrayStatusChange: ((String, String) -> Void)?
    public var onRequestDormantWindowRelease: (() -> Void)?
    public var onRequestRestoreWindow: (() -> Void)?

    private let settingsStore: SettingsStore
    private let configService: BackupAndConfigService
    private let powerService: PowerAndCoolingService
    private let nightShiftService: NightShiftService
    private let displayModeService: DisplayModeService
    private let appGuard: AppGuardService
    private let steamLiteService: SteamLiteService
    private let devCleanup: DevCleanupService
    private let thermalMonitor: ThermalMonitorService

    private var countdownTask: Task<Void, Never>?
    private var monitorTask: Task<Void, Never>?
    private var watcherTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var dormantDelayTask: Task<Void, Never>?

    public init(
        settingsStore: SettingsStore = SettingsStore(),
        configService: BackupAndConfigService = BackupAndConfigService(),
        powerService: PowerAndCoolingService = PowerAndCoolingService(),
        nightShiftService: NightShiftService = NightShiftService(),
        displayModeService: DisplayModeService = DisplayModeService(),
        appGuard: AppGuardService = AppGuardService(),
        steamLiteService: SteamLiteService = SteamLiteService(),
        devCleanup: DevCleanupService = DevCleanupService(),
        thermalMonitor: ThermalMonitorService = ThermalMonitorService()
    ) {
        self.settingsStore = settingsStore
        self.configService = configService
        self.powerService = powerService
        self.nightShiftService = nightShiftService
        self.displayModeService = displayModeService
        self.appGuard = appGuard
        self.steamLiteService = steamLiteService
        self.devCleanup = devCleanup
        self.thermalMonitor = thermalMonitor
        self.settings = settingsStore.load()
        self.hardwareSubtitle = thermalMonitor.hardwareSummary()
        refreshStaticMetadata()
    }

    public func start(triggerAutoLaunch: Bool = true) {
        refreshRunningApps()
        refreshStaticMetadata()
        startTelemetryLoop()

        if triggerAutoLaunch && settings.autoLaunchOnOpen {
            beginAutoLaunchCountdown()
        }
    }

    public func stopBackgroundLoops() {
        countdownTask?.cancel()
        monitorTask?.cancel()
        watcherTask?.cancel()
        dormantDelayTask?.cancel()
    }

    /// Suspends telemetry polling and frees transient UI collections whenever the window is closed,
    /// minimized, or released into dormant RAM mode while Dota 2 is running.
    public func setWindowVisible(_ visible: Bool) {
        isWindowVisible = visible
        if visible {
            isDormant = false
            dormantDelayTask?.cancel()
            startTelemetryLoop()
        } else {
            monitorTask?.cancel()
            monitorTask = nil
            runningApps = []
            activeDevProcesses = []
            URLCache.shared.removeAllCachedResponses()
        }
    }

    private func scheduleDormantModeIfEnabled() {
        guard settings.lowMemoryModeWhilePlaying, phase.isSessionActive else { return }
        dormantDelayTask?.cancel()
        dormantDelayTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1200))
            guard let self, !Task.isCancelled else { return }
            guard self.settings.lowMemoryModeWhilePlaying,
                  case .running = self.phase else { return }
            self.isDormant = true
            self.setWindowVisible(false)
            self.onRequestDormantWindowRelease?()
        }
    }

    public func saveSettings() {
        settings.enforce1080p16x9 = settings.resolutionPreset != .native
        settingsStore.save(settings)
    }

    public func resetSettingsToDefaults() {
        settings = OptimizerSettings()
        saveSettings()
        showToast("Settings reset to defaults")
    }

    public func selectDefaultProfile(_ profile: ThermalProfile) {
        settings.defaultProfile = profile
        saveSettings()
        showToast("\(profile.badgeText) set as default")
    }

    public func toggleKeepRunning(bundleID: String) {
        if let idx = settings.keepRunningBundleIDs.firstIndex(where: { $0.caseInsensitiveCompare(bundleID) == .orderedSame }) {
            settings.keepRunningBundleIDs.remove(at: idx)
        } else {
            settings.keepRunningBundleIDs.append(bundleID)
        }
        saveSettings()
    }

    public func isKeptRunning(bundleID: String) -> Bool {
        settings.keepRunningBundleIDs.contains { $0.caseInsensitiveCompare(bundleID) == .orderedSame }
    }

    public func refreshRunningApps() {
        runningApps = appGuard.listRunningRegularApps()
        Task {
            activeDevProcesses = await devCleanup.scanActiveDevProcesses()
        }
    }

    public func cleanDevWorkloadsNow() async {
        let report = await devCleanup.cleanupActiveDevWorkloads()
        activeDevProcesses = await devCleanup.scanActiveDevProcesses()
        runningApps = appGuard.listRunningRegularApps()
        await refreshTelemetryOnce()
        if report.totalActions > 0 {
            showToast(report.summaryText)
        } else {
            showToast("No dev servers, simulators, or MCP servers active")
        }
    }

    public func dismissClamshellBanner() {
        settings.hideClamshellBanner = true
        saveSettings()
    }

    public func refreshStaticMetadata() {
        hasBackup = configService.hasAnyBackup()
        let summary = configService.readActiveSummary()
        discoveredAccountCount = summary.accountCount
        if let fps = summary.fpsMax, let ui = summary.fpsMaxUI {
            activeConfigSummary = "Current Dota cfg: \(fps) FPS / \(ui) UI FPS"
        } else {
            activeConfigSummary = "Dota 2 config detected"
        }
    }

    public func beginAutoLaunchCountdown() {
        guard !phase.isBusy && !phase.isSessionActive else { return }
        countdownTask?.cancel()
        let profile = settings.defaultProfile
        let seconds = settings.autoLaunchCountdown.rawValue

        countdownTask = Task { [weak self] in
            guard let self else { return }
            for sec in stride(from: seconds, through: 1, by: -1) {
                self.phase = .countdown(secondsRemaining: sec, profile: profile)
                self.emitTrayStatus()
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
            }
            if Task.isCancelled { return }
            await self.optimizeAndLaunch(profileOverride: profile)
        }
    }

    public func cancelCountdown() {
        countdownTask?.cancel()
        countdownTask = nil
        if case .countdown = phase {
            phase = .idle
            showToast("Auto-launch cancelled")
            emitTrayStatus()
        }
    }

    public func optimizeAndLaunch(profileOverride: ThermalProfile? = nil) async {
        countdownTask?.cancel()
        watcherTask?.cancel()
        let profile = profileOverride ?? settings.defaultProfile
        steps = []
        phase = .optimizing(detail: "Backing up & tuning Dota 2 config (\(profile.badgeText))…")
        emitTrayStatus()

        let alreadyRunning = await appGuard.isDotaRunning()
        let steamRunning = appGuard.isAppRunning(bundleID: AppGuardService.steamBundleID, fallbackName: "Steam")

        // 1. Apply Dota 2 config safely with first-touch backup
        // (When Steam is closed and trimSteamRAMOnLaunch is on, also writes SmallMode + low-perf
        // settings across all accounts while keeping Friends & Chat enabled.)
        phase = .optimizing(detail: "Backing up & tuning Dota 2 config (\(profile.badgeText))…")
        do {
            let result = try configService.applyProfile(
                profile,
                applyToAllAccounts: settings.applyToAllAccounts,
                isSteamRunning: steamRunning,
                enforce1080p16x9: settings.effectiveResolutionPreset != .native,
                enableSteamLiteMode: settings.trimSteamRAMOnLaunch,
                settings: settings
            )
            hasBackup = configService.hasAnyBackup()
            refreshStaticMetadata()

            let resPrefix = settings.effectiveResolutionPreset.dimensions.map { "\($0.width)×\($0.height) · " } ?? ""
            steps.append(
                SessionStepItem(
                    id: "dota-config",
                    title: "Config",
                    detail: "\(resPrefix)\(profile.fpsMax) FPS · \(settings.uiFPSCap.rawValue) UI",
                    pillText: result.backupCreated ? "Backed up" : "Applied",
                    tone: .success
                )
            )

            if let conflictFlag = result.conflictingSteamFPSFlag {
                steps.append(
                    SessionStepItem(
                        id: "steam-fps-conflict",
                        title: "Steam launch flag",
                        detail: "Overrides cap with \(conflictFlag)",
                        pillText: conflictFlag,
                        tone: .warn
                    )
                )
            }
        } catch {
            phase = .error(message: error.localizedDescription)
            emitTrayStatus()
            return
        }

        // 1b. Trim Steam UI without quitting/restarting Steam (preserves active account & Friends Chat)
        if settings.trimSteamRAMOnLaunch {
            if steamRunning {
                steamLiteService.switchRunningSteamToSmallMode()
                // Brief settle so Steam finishes switching to Small Mode before opening rungameid/570
                try? await Task.sleep(for: .milliseconds(350))
            }
            steps.append(
                SessionStepItem(
                    id: "steam-lite",
                    title: "Steam",
                    detail: "Small Mode · Friends kept",
                    pillText: steamRunning ? "Small Mode" : "Lite cfg",
                    tone: .success
                )
            )
        }

        // 2. Ensure Macs Fan Control is running
        if settings.ensureMacsFanControl {
            phase = .optimizing(detail: "Checking fans…")
            let fanStatus = await appGuard.ensureMacsFanControlRunning()
            let tone: PillTone = (fanStatus == "Running" || fanStatus == "Started") ? .success : .warn
            steps.append(
                SessionStepItem(
                    id: "macs-fan",
                    title: "Macs Fan Control",
                    detail: "",
                    pillText: fanStatus,
                    tone: tone
                )
            )
        }

        // 3. Protect & hide Spotify & Discord (leave Steam unhidden in Lite Mode so Friends Chat stays accessible)
        if settings.hideSpotifyAndDiscord {
            phase = .optimizing(detail: "Hiding background windows…")
            let hidden = appGuard.hideSpotifyAndDiscord(includeSteam: !settings.trimSteamRAMOnLaunch)
            steps.append(
                SessionStepItem(
                    id: "media-guard",
                    title: settings.trimSteamRAMOnLaunch ? "Spotify & Discord" : "Spotify, Discord & Steam",
                    detail: "",
                    pillText: hidden.isEmpty ? "Protected" : "Hidden",
                    tone: .success
                )
            )
        } else {
            steps.append(
                SessionStepItem(
                    id: "media-guard",
                    title: settings.trimSteamRAMOnLaunch ? "Spotify & Discord" : "Spotify, Discord & Steam",
                    detail: "",
                    pillText: "Protected",
                    tone: .neutral
                )
            )
        }

        // 4. Close all other non-protected desktop apps (reopen automatically on exit)
        if settings.closeOtherAppsOnLaunch {
            phase = .optimizing(detail: "Closing other apps…")
            let newlyPaused = appGuard.pauseAllOtherApps(keepRunningBundleIDs: settings.keepRunningBundleIDs)
            pausedApps.append(contentsOf: newlyPaused.filter { rec in
                !pausedApps.contains(where: { $0.bundleIdentifier == rec.bundleIdentifier })
            })
            steps.append(
                SessionStepItem(
                    id: "pause-apps",
                    title: "Other apps",
                    detail: "",
                    pillText: newlyPaused.isEmpty ? "Clean" : "\(newlyPaused.count) closed",
                    tone: .success
                )
            )
        }

        // 4b. Stop heavy background dev servers, simulators, Unity/Blender workers & MCP servers
        if settings.stopDevWorkloadsOnLaunch {
            phase = .optimizing(detail: "Cleaning dev workloads…")
            let report = await devCleanup.cleanupActiveDevWorkloads()
            activeDevProcesses = await devCleanup.scanActiveDevProcesses()
            steps.append(
                SessionStepItem(
                    id: "dev-cleanup",
                    title: "Dev & simulators",
                    detail: "",
                    pillText: report.totalActions == 0 ? "Clean" : "\(report.totalActions) stopped",
                    tone: .success
                )
            )
        }

        // 5. Low Power Mode (thermal wattage cap)
        if settings.enableLowPowerMode {
            phase = .optimizing(detail: "Enabling Low Power…")
            let lpmResult = await powerService.enableLowPowerModeForSession()
            switch lpmResult {
            case .enabledNow:
                steps.append(
                    SessionStepItem(
                        id: "low-power",
                        title: "Low Power Mode",
                        detail: "",
                        pillText: "Active",
                        tone: .success
                    )
                )
            case .alreadyEnabled:
                steps.append(
                    SessionStepItem(
                        id: "low-power",
                        title: "Low Power Mode",
                        detail: "",
                        pillText: "On",
                        tone: .neutral
                    )
                )
            case .cancelledByUser, .failed:
                steps.append(
                    SessionStepItem(
                        id: "low-power",
                        title: "Low Power Mode",
                        detail: "",
                        pillText: "Skipped",
                        tone: .warn
                    )
                )
            case .restoredOff:
                break
            }
        }

        // 5b. Switch external HiDPI display to 1× (at selected refresh rate) during Dota (auto-restores on exit)
        if settings.switchDisplayTo1xDuringDota {
            let dispResult = displayModeService.switchExternalMainDisplayTo1x(
                targetRefreshRate: profile.resolvedDisplayRefreshRate(using: settings)
            )
            switch dispResult {
            case .switchedTo1x(let w, let h, let hz):
                steps.append(
                    SessionStepItem(
                        id: "display-1x",
                        title: "Display",
                        detail: "\(w)×\(h) @ \(hz) Hz",
                        pillText: "1×",
                        tone: .success
                    )
                )
            case .alreadyNonHiDPI:
                steps.append(
                    SessionStepItem(
                        id: "display-1x",
                        title: "Display",
                        detail: "",
                        pillText: "1×",
                        tone: .neutral
                    )
                )
            case .skippedBuiltinDisplay, .noMatching1xMode, .failed:
                break
            }
        }

        // 5c. Pause Night Shift & suspend schedule so it won't turn on mid-match
        if settings.disableNightShiftInDota {
            let nsResult = nightShiftService.pauseForSession()
            switch nsResult {
            case .pausedAndScheduleDisabled:
                steps.append(
                    SessionStepItem(
                        id: "night-shift",
                        title: "Night Shift",
                        detail: "",
                        pillText: "Paused",
                        tone: .success
                    )
                )
            case .alreadyOff:
                steps.append(
                    SessionStepItem(
                        id: "night-shift",
                        title: "Night Shift",
                        detail: "",
                        pillText: "Off",
                        tone: .neutral
                    )
                )
            case .unavailable, .restored:
                break
            }
        }

        // 6. Keep awake (if enabled) & launch Dota 2 via Steam
        if settings.keepAwakeDuringDota {
            powerService.beginKeepAwake()
        }
        phase = .optimizing(detail: "Launching Dota 2…")

        if alreadyRunning {
            phase = .running(profile: profile, startedAt: .now)
            steps.append(
                SessionStepItem(
                    id: "launch-dota",
                    title: "Dota 2",
                    detail: "",
                    pillText: "Running",
                    tone: .success
                )
            )
        } else {
            let launched = appGuard.launchDota2()
            if launched {
                phase = .waitingForDota(profile: profile, launchedAt: .now)
                steps.append(
                    SessionStepItem(
                        id: "launch-dota",
                        title: "Dota 2",
                        detail: "",
                        pillText: "Launching",
                        tone: .success
                    )
                )
            } else {
                phase = .error(message: "Could not open Steam (steam://rungameid/570).")
                emitTrayStatus()
                return
            }
        }

        refreshRunningApps()
        await refreshTelemetryOnce()
        startDotaExitWatcher(profile: profile, alreadyDetected: alreadyRunning)
        if alreadyRunning {
            scheduleDormantModeIfEnabled()
        }
        emitTrayStatus()
    }

    public func restoreSession(manual: Bool) async {
        countdownTask?.cancel()
        watcherTask?.cancel()
        dormantDelayTask?.cancel()
        let wasDormant = isDormant || !isWindowVisible
        phase = .restoring(detail: "Restoring macOS power & paused apps…")
        emitTrayStatus()

        powerService.endKeepAwake()

        var summaryParts: [String] = []

        if let lpmRestore = await powerService.restoreLowPowerModeIfNeeded() {
            switch lpmRestore {
            case .restoredOff:
                summaryParts.append("Low Power Mode off")
            case .cancelledByUser:
                summaryParts.append("Low Power prompt skipped")
            case .failed:
                summaryParts.append("Low Power unchanged")
            default:
                break
            }
        }

        if displayModeService.restoreOriginalModeIfNeeded() {
            summaryParts.append("Display restored")
        }

        if let nsRestore = nightShiftService.restoreIfNeeded(), nsRestore == .restored {
            summaryParts.append("Night Shift restored")
        }

        if !pausedApps.isEmpty {
            let count = await appGuard.restorePausedApps(pausedApps)
            pausedApps = []
            if count > 0 {
                summaryParts.append("\(count) app\(count == 1 ? "" : "s") reopened")
            }
        }

        if settings.quitSteamOnDotaExit, !(await appGuard.isDotaRunning()) {
            let exited = await steamLiteService.quitSteamGracefully(timeoutSeconds: 5.0)
            if exited {
                summaryParts.append("Steam closed")
            }
        }

        let summary = summaryParts.isEmpty
            ? (manual ? "Session guard cleared — your Mac is ready." : "Dota 2 closed — session guard cleared.")
            : summaryParts.joined(separator: " · ")

        phase = .restored(summary: summary)
        if wasDormant {
            onRequestRestoreWindow?()
        }
        refreshRunningApps()
        await refreshTelemetryOnce()
        showToast(manual ? "Session restored" : "Dota 2 closed · restored")
        emitTrayStatus()
    }

    public func restoreOriginalDotaConfigs() async {
        let steamRunning = appGuard.isAppRunning(bundleID: AppGuardService.steamBundleID, fallbackName: "Steam")
        do {
            let count = try configService.restoreOriginalConfigs(isSteamRunning: steamRunning)
            refreshStaticMetadata()
            if count > 0 {
                showToast("Restored \(count) original Dota config file\(count == 1 ? "" : "s")")
            } else {
                showToast("No original backup found yet")
            }
        } catch {
            showToast("Restore failed: \(error.localizedDescription)")
        }
    }

    public func openMacsFanControl() {
        if !appGuard.openMacsFanControl() {
            showToast("Macs Fan Control not found in /Applications")
        }
    }

    public func showToast(_ message: String) {
        toastTask?.cancel()
        toastMessage = message
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.8))
            guard let self, !Task.isCancelled else { return }
            self.toastMessage = nil
        }
    }

    public func cleanupOnAppTerminate() {
        stopBackgroundLoops()
        powerService.endKeepAwake()
        displayModeService.restoreOriginalModeIfNeeded()
        nightShiftService.restoreIfNeeded()
    }

    // MARK: - Private Loops

    private func startTelemetryLoop() {
        monitorTask?.cancel()
        guard isWindowVisible else { return }
        monitorTask = Task { [weak self] in
            while let self, !Task.isCancelled, self.isWindowVisible {
                await self.refreshTelemetryOnce()
                let interval: Duration = self.isMonitorTabVisible ? .seconds(3) : .seconds(6)
                try? await Task.sleep(for: interval)
            }
        }
    }

    private func refreshTelemetryOnce() async {
        let snap = await thermalMonitor.captureSnapshot(includeTopProcesses: isMonitorTabVisible)
        snapshot = snap
        emitTrayStatus()
    }

    private func startDotaExitWatcher(profile: ThermalProfile, alreadyDetected: Bool) {
        watcherTask?.cancel()
        watcherTask = Task { [weak self] in
            guard let self else { return }
            var sawDotaRunning = alreadyDetected
            var waitTicks = 0
            var missingTicks = 0

            while !Task.isCancelled {
                let pollSeconds = self.isDormant ? 5 : 3
                try? await Task.sleep(for: .seconds(pollSeconds))
                if Task.isCancelled { return }

                let running = await self.appGuard.isDotaRunning()
                if running {
                    missingTicks = 0
                    if !sawDotaRunning {
                        sawDotaRunning = true
                        self.phase = .running(profile: profile, startedAt: .now)
                        if let idx = self.steps.firstIndex(where: { $0.id == "launch-dota" }) {
                            self.steps[idx] = SessionStepItem(
                                id: "launch-dota",
                                title: "Dota 2 session",
                                detail: "Running smoothly · auto-restore armed on exit",
                                pillText: "Running",
                                tone: .success
                            )
                        }
                        self.emitTrayStatus()
                        self.scheduleDormantModeIfEnabled()
                    }
                } else if sawDotaRunning {
                    missingTicks += 1
                    // Wait 2 consecutive checks (~6s) to confirm Dota actually exited
                    if missingTicks >= 2 {
                        await self.restoreSession(manual: false)
                        return
                    }
                } else {
                    waitTicks += 1
                    // Give Steam up to 2 minutes to start Dota 2 before reverting wait message
                    if waitTicks >= 40 {
                        if let idx = self.steps.firstIndex(where: { $0.id == "launch-dota" }) {
                            self.steps[idx] = SessionStepItem(
                                id: "launch-dota",
                                title: "Dota 2 session",
                                detail: "Still waiting for Dota 2 — click Restore if you closed Steam",
                                pillText: "Waiting",
                                tone: .warn
                            )
                        }
                    }
                }
            }
        }
    }

    private func emitTrayStatus() {
        let thermal = snapshot.severity
        let text: String
        switch phase {
        case .running(let profile, _):
            text = "Dota active (\(profile.badgeText)) · \(thermal.label)"
        case .waitingForDota(let profile, _):
            text = "Launching Dota (\(profile.badgeText)) · \(thermal.label)"
        case .countdown(let sec, _):
            text = "Optimizing in \(sec)s…"
        case .optimizing:
            text = "Optimizing Dota 2…"
        case .restoring:
            text = "Restoring session…"
        default:
            text = "Ready · \(thermal.label)"
        }
        onTrayStatusChange?(text, thermal.symbolName)
    }
}
