import DotaOptimizerCore
import SwiftUI

// MARK: - Launch Tab (Ultra-Minimal Single-Line Rows)

struct LaunchTabView: View {
    @Bindable var coordinator: SessionCoordinator

    var body: some View {
        switch coordinator.phase {
        case .countdown(let seconds, let profile):
            loadingStage(
                title: "\(profile.badgeText) · \(coordinator.settings.enforce1080p16x9 ? "1080p" : "Native")",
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

            let rows = coordinator.steps.isEmpty ? idleRows : coordinator.steps
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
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

    private var idleRows: [SessionStepItem] {
        let devCount = coordinator.activeDevProcesses.count
        let profile = coordinator.settings.defaultProfile
        var displayDetailParts: [String] = []
        if coordinator.settings.enforce1080p16x9 {
            displayDetailParts.append("1920×1080")
        }
        if coordinator.settings.switchDisplayTo1xDuringDota,
           let targetHz = profile.targetDisplayRefreshRate {
            displayDetailParts.append("\(Int(targetHz.rounded())) Hz")
        }
        return [
            SessionStepItem(
                id: "idle-res",
                title: "Display",
                detail: displayDetailParts.joined(separator: " · "),
                pillText: coordinator.settings.switchDisplayTo1xDuringDota ? "Auto 1×" : (coordinator.settings.enforce1080p16x9 ? "16:9" : "Native"),
                tone: coordinator.settings.switchDisplayTo1xDuringDota ? .success : .neutral
            ),
            SessionStepItem(
                id: "idle-steam",
                title: "Steam",
                detail: coordinator.settings.trimSteamRAMOnLaunch ? "Small Mode · Friends kept" : "",
                pillText: coordinator.settings.trimSteamRAMOnLaunch ? "Lite mode" : "Standard",
                tone: coordinator.settings.trimSteamRAMOnLaunch ? .success : .neutral
            ),
            SessionStepItem(
                id: "idle-media",
                title: coordinator.settings.trimSteamRAMOnLaunch ? "Spotify & Discord" : "Spotify, Discord & Steam",
                detail: "",
                pillText: coordinator.settings.hideSpotifyAndDiscord ? "Hidden" : "Protected",
                tone: .success
            ),
            SessionStepItem(
                id: "idle-apps",
                title: "Other apps",
                detail: "",
                pillText: coordinator.settings.closeOtherAppsOnLaunch ? "Auto-close" : "Keep",
                tone: coordinator.settings.closeOtherAppsOnLaunch ? .success : .neutral
            ),
            SessionStepItem(
                id: "idle-dev",
                title: "Dev & simulators",
                detail: "",
                pillText: coordinator.settings.stopDevWorkloadsOnLaunch
                    ? (devCount == 0 ? "Armed" : "\(devCount) active")
                    : "Off",
                tone: coordinator.settings.stopDevWorkloadsOnLaunch ? (devCount > 0 ? .warn : .success) : .neutral
            ),
            SessionStepItem(
                id: "idle-fans",
                title: "Macs Fan Control",
                detail: "",
                pillText: coordinator.snapshot.macsFanControlRunning ? "Running" : "Auto-start",
                tone: coordinator.snapshot.macsFanControlRunning ? .success : .neutral
            ),
            SessionStepItem(
                id: "idle-nightshift",
                title: "Night Shift",
                detail: "",
                pillText: coordinator.settings.disableNightShiftInDota ? "Auto-off" : "Keep",
                tone: coordinator.settings.disableNightShiftInDota ? .success : .neutral
            )
        ]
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

// MARK: - System Tab (Compact Meters + Clean Settings)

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

            MinimalDivider()
                .padding(.vertical, 4)

            settingToggle(
                "1920×1080 (16:9)",
                isOn: Binding(
                    get: { coordinator.settings.enforce1080p16x9 },
                    set: { coordinator.settings.enforce1080p16x9 = $0; coordinator.saveSettings() }
                )
            )
            MinimalDivider()
            settingToggle(
                "1080p 1× during Dota",
                isOn: Binding(
                    get: { coordinator.settings.switchDisplayTo1xDuringDota },
                    set: { coordinator.settings.switchDisplayTo1xDuringDota = $0; coordinator.saveSettings() }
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
                "Close other apps",
                isOn: Binding(
                    get: { coordinator.settings.closeOtherAppsOnLaunch },
                    set: { coordinator.settings.closeOtherAppsOnLaunch = $0; coordinator.saveSettings() }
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
                "All \(max(1, coordinator.discoveredAccountCount)) Steam accounts",
                isOn: Binding(
                    get: { coordinator.settings.applyToAllAccounts },
                    set: { coordinator.settings.applyToAllAccounts = $0; coordinator.saveSettings() }
                )
            )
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
                Text("Original config")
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
}
