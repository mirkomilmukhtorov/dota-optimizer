import DotaOptimizerCore
import SwiftUI

// MARK: - Launch Tab (Ultra-Minimal Single-Line Rows)

struct LaunchTabView: View {
    @Bindable var coordinator: SessionCoordinator

    var body: some View {
        switch coordinator.phase {
        case .countdown(let seconds, let profile):
            loadingStage(
                title: "\(profile.badgeText) · \(coordinator.settings.effectiveResolutionPreset.label)",
                detail: "Launching in \(seconds)s…",
                showCancel: true
            )
        case .optimizing(let detail):
            loadingStage(title: "Optimizing", detail: detail, showCancel: false)
        case .restoring(let detail):
            loadingStage(title: "Restoring", detail: detail, showCancel: false)
        default:
            mainLaunchView
        }
    }

    private func loadingStage(title: String, detail: String, showCancel: Bool) -> some View {
        VStack(spacing: 12) {
            Spacer(minLength: 32)
            Text(title)
                .font(.headline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(XMUMTokens.ink)
            Text(detail)
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(XMUMTokens.muted)
            ProgressSweepBar()
                .padding(.top, 4)
            if showCancel {
                Button("Cancel") {
                    coordinator.cancelCountdown()
                }
                .buttonStyle(MinimalSecondaryButtonStyle(compact: true))
                .padding(.top, 6)
            }
            Spacer(minLength: 32)
        }
        .frame(maxWidth: .infinity, minHeight: 240)
    }

    private var mainLaunchView: some View {
        VStack(spacing: 12) {
            ProfilePillPicker(
                selected: coordinator.settings.defaultProfile,
                onSelect: { coordinator.selectDefaultProfile($0) }
            )

            if let ribbon = activeRibbon {
                CompactActiveRibbon(text: ribbon.text, tone: ribbon.tone)
            }

            if coordinator.steps.isEmpty {
                quickToggleChecklist
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(coordinator.steps.enumerated()), id: \.element.id) { index, row in
                        if index > 0 { MinimalDivider() }
                        HStack(spacing: 8) {
                            Text(row.title)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(XMUMTokens.ink)
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            if !row.detail.isEmpty {
                                Text(row.detail)
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(XMUMTokens.muted)
                                    .lineLimit(1)
                            }
                            StatusPill(text: row.pillText, tone: row.tone)
                        }
                        .padding(.vertical, 9)
                    }
                }
            }
        }
    }

    private var quickToggleChecklist: some View {
        let devCount = coordinator.activeDevProcesses.count
        let profile = coordinator.settings.defaultProfile
        let resLabel = coordinator.settings.effectiveResolutionPreset.label
        let hzPart: String? = {
            guard coordinator.settings.switchDisplayTo1xDuringDota,
                  let targetHz = profile.resolvedDisplayRefreshRate(using: coordinator.settings) else {
                return nil
            }
            return "\(Int(targetHz.rounded())) Hz"
        }()
        let displayDetail = [resLabel, hzPart].compactMap { $0 }.joined(separator: " · ")

        return VStack(spacing: 0) {
            quickToggleRow(
                title: "Display 1×",
                detail: displayDetail,
                isOn: Binding(
                    get: { coordinator.settings.switchDisplayTo1xDuringDota },
                    set: { coordinator.settings.switchDisplayTo1xDuringDota = $0; coordinator.saveSettings() }
                )
            )
            MinimalDivider()
            quickToggleRow(
                title: "Steam Lite",
                detail: coordinator.settings.trimSteamRAMOnLaunch ? "Small Mode · Friends kept" : "Standard",
                isOn: Binding(
                    get: { coordinator.settings.trimSteamRAMOnLaunch },
                    set: { coordinator.settings.trimSteamRAMOnLaunch = $0; coordinator.saveSettings() }
                )
            )
            MinimalDivider()
            quickToggleRow(
                title: "Hide Spotify & Discord",
                detail: "",
                isOn: Binding(
                    get: { coordinator.settings.hideSpotifyAndDiscord },
                    set: { coordinator.settings.hideSpotifyAndDiscord = $0; coordinator.saveSettings() }
                )
            )
            MinimalDivider()
            quickToggleRow(
                title: "Close other apps",
                detail: "",
                isOn: Binding(
                    get: { coordinator.settings.closeOtherAppsOnLaunch },
                    set: { coordinator.settings.closeOtherAppsOnLaunch = $0; coordinator.saveSettings() }
                )
            )
            MinimalDivider()
            quickToggleRow(
                title: "Dev & simulators",
                detail: devCount > 0 ? "\(devCount) active" : "",
                isOn: Binding(
                    get: { coordinator.settings.stopDevWorkloadsOnLaunch },
                    set: { coordinator.settings.stopDevWorkloadsOnLaunch = $0; coordinator.saveSettings() }
                )
            )
            MinimalDivider()
            quickToggleRow(
                title: "Macs Fan Control",
                detail: coordinator.snapshot.macsFanControlRunning ? "Running" : "Auto-start",
                isOn: Binding(
                    get: { coordinator.settings.ensureMacsFanControl },
                    set: { coordinator.settings.ensureMacsFanControl = $0; coordinator.saveSettings() }
                )
            )
            MinimalDivider()
            quickToggleRow(
                title: "Pause Night Shift",
                detail: "",
                isOn: Binding(
                    get: { coordinator.settings.disableNightShiftInDota },
                    set: { coordinator.settings.disableNightShiftInDota = $0; coordinator.saveSettings() }
                )
            )
        }
    }

    private func quickToggleRow(title: String, detail: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(XMUMTokens.ink)
                .lineLimit(1)
            Spacer(minLength: 6)
            if !detail.isEmpty {
                Text(detail)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(XMUMTokens.muted)
                    .lineLimit(1)
            }
            MinimalToggleSwitch(label: "", isOn: isOn)
                .accessibilityLabel(title)
        }
        .padding(.vertical, 4)
    }

    private var activeRibbon: (text: String, tone: PillTone)? {
        switch coordinator.phase {
        case .waitingForDota(let profile, _):
            return ("Launching \(profile.badgeText) · auto-restore armed", .success)
        case .running(let profile, _):
            return ("Active · \(profile.badgeText) · auto-restore armed", .success)
        case .restored(let summary):
            return (summary, .success)
        case .error(let msg):
            return (msg, .danger)
        default:
            return nil
        }
    }
}

// MARK: - Apps Tab (Clean Single-Line Controls)

struct AppsTabView: View {
    @Bindable var coordinator: SessionCoordinator

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(spacing: 0) {
                let devCount = coordinator.activeDevProcesses.count
                let devMB = coordinator.activeDevProcesses.reduce(0) { $0 + $1.memoryMB }
                HStack(spacing: 8) {
                    Text("Dev, Simulators & MCP")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(XMUMTokens.ink)
                    Spacer()
                    if devCount > 0 {
                        Text("\(devMB) MB")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(XMUMTokens.warnFg)
                    }
                    Button("Clean") {
                        Task { await coordinator.cleanDevWorkloadsNow() }
                    }
                    .buttonStyle(MinimalSecondaryButtonStyle(compact: true))
                    MinimalToggleSwitch(
                        label: "",
                        isOn: Binding(
                            get: { coordinator.settings.stopDevWorkloadsOnLaunch },
                            set: { coordinator.settings.stopDevWorkloadsOnLaunch = $0; coordinator.saveSettings() }
                        )
                    )
                    .accessibilityLabel("Auto-stop dev servers, simulators, and MCP servers")
                }
                .padding(.vertical, 8)

                ForEach(coordinator.activeDevProcesses.prefix(5)) { proc in
                    MinimalDivider()
                    HStack(spacing: 8) {
                        Text(proc.name)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(XMUMTokens.muted)
                            .lineLimit(1)
                        Spacer()
                        Text("\(proc.memoryMB) MB")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(XMUMTokens.warnFg)
                    }
                    .padding(.vertical, 6)
                }

                MinimalDivider()

                HStack(spacing: 8) {
                    Text("Protected")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(XMUMTokens.ink)
                    Spacer()
                    Text("Spotify · Discord · Fans · AlDente · Steam")
                        .font(.caption)
                        .foregroundStyle(XMUMTokens.muted)
                        .lineLimit(1)
                }
                .padding(.vertical, 9)
            }

            HStack {
                Text("Close on launch")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(XMUMTokens.subtle)
                Spacer()
                Button {
                    coordinator.refreshRunningApps()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(XMUMTokens.muted)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Refresh running apps")
            }
            .padding(.top, 2)

            let optionalApps = coordinator.runningApps.filter { !$0.isProtected }
            if optionalApps.isEmpty {
                Text("No other apps open")
                    .font(.footnote)
                    .foregroundStyle(XMUMTokens.subtle)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 20)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(optionalApps.enumerated()), id: \.element.id) { idx, app in
                        if idx > 0 { MinimalDivider() }
                        HStack(spacing: 8) {
                            Text(app.name)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(XMUMTokens.ink)
                                .lineLimit(1)
                            Spacer()
                            MinimalToggleSwitch(
                                label: "",
                                isOn: Binding(
                                    get: { !coordinator.isKeptRunning(bundleID: app.bundleIdentifier) },
                                    set: { shouldClose in
                                        let kept = coordinator.isKeptRunning(bundleID: app.bundleIdentifier)
                                        if shouldClose == kept {
                                            coordinator.toggleKeepRunning(bundleID: app.bundleIdentifier)
                                        }
                                    }
                                )
                            )
                            .accessibilityLabel("Close \(app.name) on launch")
                            .disabled(!coordinator.settings.closeOtherAppsOnLaunch)
                        }
                        .padding(.vertical, 7)
                    }
                }
            }
        }
        .onAppear { coordinator.refreshRunningApps() }
    }
}

// MARK: - Settings Tab (Live Meters + Full Selectors & Toggles)

struct SystemTabView: View {
    @Bindable var coordinator: SessionCoordinator
    let appVersion: String
    let onCheckUpdates: () -> Void
    let onRequestRestoreConfig: () -> Void

    var body: some View {
        let snap = coordinator.snapshot
        VStack(spacing: 0) {
            MetricBarRow(
                title: "Thermal",
                valueText: snap.severity.label,
                fraction: snap.severity.fraction,
                tone: snap.severity.tone
            )
            MinimalDivider()
            MetricBarRow(
                title: "Memory",
                valueText: String(format: "%.1f / %.0f GB", snap.memoryUsedGB, snap.memoryTotalGB),
                fraction: snap.memoryFraction,
                tone: snap.memoryTone
            )
            MinimalDivider()
            MetricBarRow(
                title: "Swap",
                valueText: String(format: "%.2f GB · %.0f GB free", snap.swapUsedGB, snap.diskFreeGB),
                fraction: snap.swapFraction,
                tone: snap.swapTone
            )

            // MARK: Display & FPS
            SettingsSectionHeader(title: "DISPLAY & FPS")
            MinimalDivider()

            selectorRow(
                title: "Game resolution",
                options: GameResolutionPreset.allCases,
                selected: coordinator.settings.effectiveResolutionPreset,
                label: { $0.label },
                onSelect: { preset in
                    coordinator.settings.resolutionPreset = preset
                    coordinator.settings.enforce1080p16x9 = (preset != .native)
                    coordinator.saveSettings()
                }
            )
            MinimalDivider()
            settingToggle(
                "External 1× mode during Dota",
                isOn: Binding(
                    get: { coordinator.settings.switchDisplayTo1xDuringDota },
                    set: { coordinator.settings.switchDisplayTo1xDuringDota = $0; coordinator.saveSettings() }
                )
            )
            if coordinator.settings.switchDisplayTo1xDuringDota {
                MinimalDivider()
                selectorRow(
                    title: "Display refresh (Hz)",
                    options: DisplayRefreshOption.allCases,
                    selected: coordinator.settings.displayRefreshOverride,
                    label: { $0.label },
                    onSelect: { opt in
                        coordinator.settings.displayRefreshOverride = opt
                        coordinator.saveSettings()
                    }
                )
            }
            MinimalDivider()
            inlineSelectorRow(
                title: "Menu UI FPS",
                options: UIFPSCapOption.allCases,
                selected: coordinator.settings.uiFPSCap,
                label: { $0.label },
                width: 132,
                onSelect: { cap in
                    coordinator.settings.uiFPSCap = cap
                    coordinator.saveSettings()
                }
            )

            // MARK: Dota 2 Engine (VAC-safe)
            SettingsSectionHeader(title: "DOTA 2 ENGINE")
            MinimalDivider()

            inlineSelectorRow(
                title: "CPU effects",
                options: EngineQualityLevel.allCases,
                selected: coordinator.settings.cpuEffectLevel,
                label: { $0.label },
                width: 132,
                onSelect: { level in
                    coordinator.settings.cpuEffectLevel = level
                    coordinator.saveSettings()
                }
            )
            MinimalDivider()
            inlineSelectorRow(
                title: "Memory pool",
                options: EngineQualityLevel.allCases,
                selected: coordinator.settings.memoryPoolLevel,
                label: { $0.label },
                width: 132,
                onSelect: { level in
                    coordinator.settings.memoryPoolLevel = level
                    coordinator.saveSettings()
                }
            )
            MinimalDivider()
            settingToggle(
                "FXAA anti-aliasing",
                isOn: Binding(
                    get: { coordinator.settings.enableFXAA },
                    set: { coordinator.settings.enableFXAA = $0; coordinator.saveSettings() }
                )
            )
            MinimalDivider()
            settingToggle(
                "Hide lobby & tooltip videos",
                isOn: Binding(
                    get: { coordinator.settings.hideFrontpageVideos },
                    set: { coordinator.settings.hideFrontpageVideos = $0; coordinator.saveSettings() }
                )
            )
            MinimalDivider()
            settingToggle(
                "Disable ragdolls & boneflex",
                isOn: Binding(
                    get: { coordinator.settings.disableRagdollsAndBoneflex },
                    set: { coordinator.settings.disableRagdollsAndBoneflex = $0; coordinator.saveSettings() }
                )
            )
            MinimalDivider()
            settingToggle(
                "Disable joystick polling",
                isOn: Binding(
                    get: { coordinator.settings.disableJoystickPolling },
                    set: { coordinator.settings.disableJoystickPolling = $0; coordinator.saveSettings() }
                )
            )
            MinimalDivider()
            settingToggle(
                "Steam launch flags (-novid -nojoy)",
                isOn: Binding(
                    get: { coordinator.settings.applyLaunchFlags },
                    set: { coordinator.settings.applyLaunchFlags = $0; coordinator.saveSettings() }
                )
            )

            // MARK: Steam & Apps
            SettingsSectionHeader(title: "STEAM & APPS")
            MinimalDivider()

            settingToggle(
                "Steam lite mode (keep Friends)",
                isOn: Binding(
                    get: { coordinator.settings.trimSteamRAMOnLaunch },
                    set: { coordinator.settings.trimSteamRAMOnLaunch = $0; coordinator.saveSettings() }
                )
            )
            MinimalDivider()
            settingToggle(
                "Quit Steam after Dota exits",
                isOn: Binding(
                    get: { coordinator.settings.quitSteamOnDotaExit },
                    set: { coordinator.settings.quitSteamOnDotaExit = $0; coordinator.saveSettings() }
                )
            )
            MinimalDivider()
            settingToggle(
                "Hide Spotify & Discord",
                isOn: Binding(
                    get: { coordinator.settings.hideSpotifyAndDiscord },
                    set: { coordinator.settings.hideSpotifyAndDiscord = $0; coordinator.saveSettings() }
                )
            )
            MinimalDivider()
            settingToggle(
                "Close other apps on launch",
                isOn: Binding(
                    get: { coordinator.settings.closeOtherAppsOnLaunch },
                    set: { coordinator.settings.closeOtherAppsOnLaunch = $0; coordinator.saveSettings() }
                )
            )
            MinimalDivider()
            settingToggle(
                "Stop dev servers & simulators",
                isOn: Binding(
                    get: { coordinator.settings.stopDevWorkloadsOnLaunch },
                    set: { coordinator.settings.stopDevWorkloadsOnLaunch = $0; coordinator.saveSettings() }
                )
            )
            MinimalDivider()
            settingToggle(
                "All \(max(1, coordinator.discoveredAccountCount)) Steam accounts",
                isOn: Binding(
                    get: { coordinator.settings.applyToAllAccounts },
                    set: { coordinator.settings.applyToAllAccounts = $0; coordinator.saveSettings() }
                )
            )

            // MARK: Cooling & Session
            SettingsSectionHeader(title: "COOLING & SESSION")
            MinimalDivider()

            settingToggle(
                "Auto-start Macs Fan Control",
                isOn: Binding(
                    get: { coordinator.settings.ensureMacsFanControl },
                    set: { coordinator.settings.ensureMacsFanControl = $0; coordinator.saveSettings() }
                )
            )
            MinimalDivider()
            settingToggle(
                "Low Power Mode during Dota",
                isOn: Binding(
                    get: { coordinator.settings.enableLowPowerMode },
                    set: { coordinator.settings.enableLowPowerMode = $0; coordinator.saveSettings() }
                )
            )
            MinimalDivider()
            settingToggle(
                "Pause Night Shift",
                isOn: Binding(
                    get: { coordinator.settings.disableNightShiftInDota },
                    set: { coordinator.settings.disableNightShiftInDota = $0; coordinator.saveSettings() }
                )
            )
            MinimalDivider()
            settingToggle(
                "Keep Mac awake while playing",
                isOn: Binding(
                    get: { coordinator.settings.keepAwakeDuringDota },
                    set: { coordinator.settings.keepAwakeDuringDota = $0; coordinator.saveSettings() }
                )
            )
            MinimalDivider()
            settingToggle(
                "Dormant RAM mode while playing",
                isOn: Binding(
                    get: { coordinator.settings.lowMemoryModeWhilePlaying },
                    set: { coordinator.settings.lowMemoryModeWhilePlaying = $0; coordinator.saveSettings() }
                )
            )
            MinimalDivider()
            settingToggle(
                "Auto-launch on open",
                isOn: Binding(
                    get: { coordinator.settings.autoLaunchOnOpen },
                    set: { coordinator.settings.autoLaunchOnOpen = $0; coordinator.saveSettings() }
                )
            )
            if coordinator.settings.autoLaunchOnOpen {
                MinimalDivider()
                inlineSelectorRow(
                    title: "Launch countdown",
                    options: LaunchCountdownOption.allCases,
                    selected: coordinator.settings.autoLaunchCountdown,
                    label: { $0.label },
                    width: 132,
                    onSelect: { delay in
                        coordinator.settings.autoLaunchCountdown = delay
                        coordinator.saveSettings()
                    }
                )
            }

            // MARK: Updates & Backup
            SettingsSectionHeader(title: "UPDATES & BACKUP")
            MinimalDivider()

            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("App updates")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(XMUMTokens.ink)
                    Text("v\(appVersion) · GitHub Releases")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(XMUMTokens.muted)
                }
                Spacer()
                Button("Check") {
                    onCheckUpdates()
                }
                .buttonStyle(MinimalSecondaryButtonStyle(compact: true))
                .help("Check GitHub Releases for a newer version (⌘U)")
            }
            .padding(.vertical, 8)
            MinimalDivider()
            HStack {
                Text("Optimizer settings")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(XMUMTokens.ink)
                Spacer()
                Button("Reset") {
                    coordinator.resetSettingsToDefaults()
                }
                .buttonStyle(MinimalSecondaryButtonStyle(compact: true))
            }
            .padding(.vertical, 8)
            MinimalDivider()
            HStack {
                Text("Original Dota config")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(XMUMTokens.ink)
                Spacer()
                Button("Restore") {
                    onRequestRestoreConfig()
                }
                .buttonStyle(MinimalSecondaryButtonStyle(compact: true, destructive: true))
                .disabled(!coordinator.hasBackup)
            }
            .padding(.vertical, 8)
        }
        .onAppear { coordinator.isMonitorTabVisible = true }
        .onDisappear { coordinator.isMonitorTabVisible = false }
    }

    private func settingToggle(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(XMUMTokens.ink)
            Spacer()
            MinimalToggleSwitch(label: "", isOn: isOn)
                .accessibilityLabel(title)
        }
        .padding(.vertical, 7)
    }

    private func selectorRow<Option: Hashable & Identifiable>(
        title: String,
        options: [Option],
        selected: Option,
        label: @escaping (Option) -> String,
        onSelect: @escaping (Option) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(XMUMTokens.ink)
            MinimalOptionSelector(
                options: options,
                selected: selected,
                label: label,
                onSelect: onSelect
            )
        }
        .padding(.vertical, 8)
    }

    private func inlineSelectorRow<Option: Hashable & Identifiable>(
        title: String,
        options: [Option],
        selected: Option,
        label: @escaping (Option) -> String,
        width: CGFloat,
        onSelect: @escaping (Option) -> Void
    ) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(XMUMTokens.ink)
                .lineLimit(1)
            Spacer(minLength: 6)
            MinimalOptionSelector(
                options: options,
                selected: selected,
                label: label,
                onSelect: onSelect
            )
            .frame(width: width)
        }
        .padding(.vertical, 7)
    }
}
