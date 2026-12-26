import DotaOptimizerCore
import SwiftUI

struct ContentView: View {
    @Bindable var coordinator: SessionCoordinator
    @Bindable var updater: UpdateManager
    @State private var activeTab: MainTab = .launch
    @State private var showRestoreConfigConfirm = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let stdAnim = reduceMotion ? XMUMTokens.fade : XMUMTokens.standard
        ZStack {
            XMUMTokens.ground
                .ignoresSafeArea()

            VStack(spacing: 0) {
                headerBar
                    .padding(.top, 30)
                    .padding(.bottom, 12)

                if updater.phase.isVisible {
                    UpdateBannerView(
                        phase: updater.phase,
                        onApply: { updater.installAvailableUpdate() },
                        onRelaunch: { updater.relaunchApp() },
                        onDismiss: { updater.dismiss() }
                    )
                    .padding(.bottom, 10)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.985, anchor: .top).combined(with: .opacity))
                }

                if coordinator.snapshot.severity == .hot || coordinator.snapshot.severity == .critical {
                    CompactActiveRibbon(text: "High temperature — check fans or lower FPS", tone: .danger)
                        .padding(.bottom, 10)
                        .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                }

                mainCard

                controlsRow
                    .padding(.top, 11)

                footerBar
                    .padding(.top, 10)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 16)
            .scaleEffect(showRestoreConfigConfirm && !reduceMotion ? 0.982 : 1.0)
            .animation(stdAnim, value: showRestoreConfigConfirm)

            if showRestoreConfigConfirm {
                confirmRestoreOverlay
                    .transition(.opacity)
            }

            if let toast = coordinator.toastMessage {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(XMUMTokens.ink)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 6)
                        .background(XMUMTokens.thumb.opacity(0.96), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
                        .padding(.bottom, 18)
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
        .frame(width: 420, height: 576)
        .animation(stdAnim, value: coordinator.toastMessage)
        .animation(stdAnim, value: showRestoreConfigConfirm)
        .animation(stdAnim, value: updater.phase.isVisible)
        .preferredColorScheme(.dark)
    }

    // MARK: - Minimal Header

    private var headerBar: some View {
        HStack(spacing: 10) {
            BrandAppIconView()
            Text("Dota Optimizer")
                .font(.headline.weight(.semibold))
                .tracking(-0.2)
                .foregroundStyle(XMUMTokens.ink)
            Spacer()
            ThermalStatusChip(
                severity: coordinator.snapshot.severity,
                isPulsing: coordinator.phase.isBusy || isCountdown
            )
        }
    }

    private var isCountdown: Bool {
        if case .countdown = coordinator.phase { return true }
        return false
    }

    // MARK: - Sculpted Surface Card

    private var mainCard: some View {
        VStack(spacing: 0) {
            MinimalSegmentedControl(selection: $activeTab)
                .padding(.bottom, 12)

            ScrollView(.vertical, showsIndicators: false) {
                Group {
                    switch activeTab {
                    case .launch:
                        LaunchTabView(coordinator: coordinator)
                    case .apps:
                        AppsTabView(coordinator: coordinator)
                    case .system:
                        SystemTabView(
                            coordinator: coordinator,
                            appVersion: updater.currentVersion,
                            onCheckUpdates: { updater.checkForUpdates(userInitiated: true) },
                            onRequestRestoreConfig: { showRestoreConfigConfirm = true }
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .background(XMUMTokens.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(XMUMTokens.hairline, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.45), radius: 18, x: 0, y: 10)
    }

    // MARK: - Bottom Toggles

    private var controlsRow: some View {
        HStack {
            MinimalToggleSwitch(
                label: "Low Power",
                isOn: Binding(
                    get: { coordinator.settings.enableLowPowerMode },
                    set: {
                        coordinator.settings.enableLowPowerMode = $0
                        coordinator.saveSettings()
                    }
                )
            )
            Spacer()
            MinimalToggleSwitch(
                label: "Auto-launch",
                isOn: Binding(
                    get: { coordinator.settings.autoLaunchOnOpen },
                    set: {
                        coordinator.settings.autoLaunchOnOpen = $0
                        coordinator.saveSettings()
                    }
                )
            )
        }
        .padding(.horizontal, 2)
    }

    // MARK: - Footer CTA

    private var footerBar: some View {
        HStack(spacing: 8) {
            if coordinator.phase.isSessionActive {
                Button("Restore Session") {
                    Task { await coordinator.restoreSession(manual: true) }
                }
                .buttonStyle(MinimalPrimaryButtonStyle())
                .disabled(coordinator.phase.isBusy)
            } else {
                Button("Launch Dota 2") {
                    activeTab = .launch
                    Task { await coordinator.optimizeAndLaunch() }
                }
                .buttonStyle(MinimalPrimaryButtonStyle())
                .disabled(coordinator.phase.isBusy)
            }

            Button {
                coordinator.openMacsFanControl()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "fanblades")
                        .font(.caption.weight(.semibold))
                    Text("Fans")
                }
            }
            .buttonStyle(MinimalSecondaryButtonStyle())
            .help("Open Macs Fan Control")
        }
    }

    // MARK: - Confirm Restore Sheet

    private var confirmRestoreOverlay: some View {
        ZStack {
            Color.black.opacity(0.58)
                .ignoresSafeArea()
                .onTapGesture { showRestoreConfigConfirm = false }

            VStack(alignment: .leading, spacing: 10) {
                Text("Restore original config?")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(XMUMTokens.ink)

                Text("Restores your pre-optimizer backup of video.txt and machine_convars.vcfg.")
                    .font(.footnote)
                    .foregroundStyle(XMUMTokens.muted)

                HStack(spacing: 8) {
                    Spacer()
                    Button("Cancel") {
                        showRestoreConfigConfirm = false
                    }
                    .buttonStyle(MinimalSecondaryButtonStyle(compact: true))

                    Button("Restore") {
                        showRestoreConfigConfirm = false
                        Task { await coordinator.restoreOriginalDotaConfigs() }
                    }
                    .buttonStyle(MinimalPrimaryButtonStyle(compact: true))
                }
                .padding(.top, 6)
            }
            .padding(18)
            .frame(maxWidth: 310)
            .background(XMUMTokens.surfaceAlt, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.11), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.55), radius: 24, x: 0, y: 12)
            .padding(20)
        }
    }
}
