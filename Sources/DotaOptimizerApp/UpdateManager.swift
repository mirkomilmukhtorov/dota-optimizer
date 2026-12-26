import AppKit
import DotaOptimizerCore
import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class UpdateManager {
    private(set) var phase: UpdatePhase = .hidden

    private static let lastCheckKey = "dotaOptimizerLastUpdateCheckUnix"
    private var dismissTask: Task<Void, Never>?

    var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.1.1"
    }

    func checkIfStale() {
        let now = Date().timeIntervalSince1970
        let last = UserDefaults.standard.double(forKey: Self.lastCheckKey)
        // Check lazily at most once every 6 hours on open (zero background network while playing).
        guard now - last >= 6 * 3600 else { return }
        checkForUpdates(userInitiated: false)
    }

    func checkForUpdates(userInitiated: Bool) {
        dismissTask?.cancel()
        if userInitiated {
            phase = .checking
        }

        let current = currentVersion
        let startedAt = ContinuousClock.now
        Task { [weak self] in
            var req = URLRequest(url: UpdateService.latestReleaseAPI)
            req.timeoutInterval = 8
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            req.setValue("dota-optimizer/\(current)", forHTTPHeaderField: "User-Agent")

            do {
                let (data, response) = try await URLSession.shared.data(for: req)
                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    throw URLError(.badServerResponse)
                }
                let outcome = try UpdateService.parseRelease(data: data, currentVersion: current)
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.lastCheckKey)

                if userInitiated {
                    let elapsed = ContinuousClock.now - startedAt
                    if elapsed < .milliseconds(420) {
                        try? await Task.sleep(for: .milliseconds(420) - elapsed)
                    }
                }

                guard let self else { return }
                switch outcome {
                case .updateAvailable(let latest, let downloadURL, let releaseURL):
                    self.phase = .available(
                        version: latest,
                        downloadURL: downloadURL,
                        releaseURL: releaseURL
                    )
                case .upToDate(let currentVer):
                    if userInitiated {
                        self.phase = .upToDate(version: currentVer)
                        self.scheduleAutoDismiss(after: 2.6)
                    }
                }
            } catch {
                guard let self else { return }
                if userInitiated {
                    self.phase = .error(message: "Update check failed")
                    self.scheduleAutoDismiss(after: 3.2)
                }
            }
        }
    }

    func installAvailableUpdate() {
        guard case .available(let version, let downloadURL, let releaseURL) = phase else { return }
        dismissTask?.cancel()
        phase = .downloading(version: version, progress: 0.0)

        let targetAppURL: URL = {
            let bundleURL = Bundle.main.bundleURL
            if bundleURL.pathExtension.lowercased() == "app" {
                return bundleURL
            }
            return URL(fileURLWithPath: "/Applications/Dota Optimizer.app")
        }()

        Task { [weak self] in
            guard let manager = self else { return }
            do {
                let archiveURL = try await UpdateService.downloadWithProgress(from: downloadURL) { [weak manager] frac in
                    Task { @MainActor [weak manager] in
                        manager?.phase = .downloading(version: version, progress: frac)
                    }
                }
                manager.phase = .installing(version: version)

                let installed = try await Task.detached(priority: .userInitiated) {
                    try UpdateService.extractAndInstallApp(
                        archiveURL: archiveURL,
                        targetAppURL: targetAppURL
                    )
                }.value

                if installed {
                    manager.phase = .readyToRelaunch(version: version)
                } else {
                    NSWorkspace.shared.open(releaseURL)
                    manager.phase = .error(message: "Opened release page (move to /Applications)")
                    manager.scheduleAutoDismiss(after: 4.0)
                }
            } catch {
                manager.phase = .error(message: "Download failed")
                manager.scheduleAutoDismiss(after: 3.5)
            }
        }
    }

    func relaunchApp() {
        let appURL: URL = {
            let bundleURL = Bundle.main.bundleURL
            if bundleURL.pathExtension.lowercased() == "app" {
                return bundleURL
            }
            return URL(fileURLWithPath: "/Applications/Dota Optimizer.app")
        }()
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: appURL, configuration: config) { _, _ in
            Task { @MainActor in
                NSApp.terminate(nil)
            }
        }
    }

    func dismiss() {
        dismissTask?.cancel()
        phase = .hidden
    }

    private func scheduleAutoDismiss(after seconds: Double) {
        dismissTask?.cancel()
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self, !Task.isCancelled else { return }
            self.phase = .hidden
        }
    }
}

// MARK: - Horizontal Shake + Sheen Helpers

private struct UpdateShakeEffect: GeometryEffect {
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        let shift = sin(animatableData * .pi * 3.0) * (1.0 - animatableData) * 3.5
        return ProjectionTransform(CGAffineTransform(translationX: shift, y: 0))
    }
}

private struct UpdateBarSheen: View {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = -0.5

    var body: some View {
        GeometryReader { geo in
            if active && !reduceMotion {
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.0),
                        Color.white.opacity(0.42),
                        Color.white.opacity(0.0),
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: max(32, geo.size.width * 0.36))
                .offset(x: phase * geo.size.width)
                .onAppear {
                    phase = -0.5
                    withAnimation(.easeInOut(duration: 1.75).repeatForever(autoreverses: false)) {
                        phase = 1.35
                    }
                }
                .onDisappear {
                    phase = -0.5
                }
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - XMUM-Attendance Concentric Animated Update Disc & Banner

struct UpdateBannerView: View {
    let phase: UpdatePhase
    let onApply: () -> Void
    let onRelaunch: () -> Void
    let onDismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var ringAngle: Double = -90
    @State private var arrowFloat = false
    @State private var installBreathe = false
    @State private var rippleExpanded = false
    @State private var checkDraw: CGFloat = 0
    @State private var errorShake: CGFloat = 0

    private enum AnimKind: Equatable {
        case idle, checkingOrDownloading, installing, done, error
    }

    private var animationKind: AnimKind {
        switch phase {
        case .checking, .downloading: return .checkingOrDownloading
        case .installing: return .installing
        case .upToDate, .readyToRelaunch: return .done
        case .error: return .error
        case .hidden, .available: return .idle
        }
    }

    var body: some View {
        let isError: Bool = {
            if case .error = phase { return true }
            return false
        }()
        let accent = isError ? XMUMTokens.dangerFg : XMUMTokens.successFg
        let fillTint = isError ? XMUMTokens.dangerBg : XMUMTokens.successBg
        let borderTint = isError ? XMUMTokens.dangerBorder : XMUMTokens.successBorder
        let barAnim = reduceMotion ? XMUMTokens.fade : XMUMTokens.standard

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                updateDisc(accent: accent, isError: isError)

                VStack(alignment: .leading, spacing: 1) {
                    Text(titleText)
                        .font(.footnote.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(accent)
                        .lineLimit(1)

                    if let sub = subtitleText {
                        Text(sub)
                            .font(.caption)
                            .foregroundStyle(XMUMTokens.muted)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                trailingAction
            }

            if case .downloading(_, let progress) = phase {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(XMUMTokens.progressTrack)
                        Capsule()
                            .fill(XMUMTokens.successFg)
                            .overlay {
                                UpdateBarSheen(active: true)
                            }
                            .clipShape(Capsule())
                            .frame(width: max(8, geo.size.width * min(1, max(0, progress))))
                            .animation(barAnim, value: progress)
                    }
                }
                .frame(height: 4)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(fillTint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(borderTint, lineWidth: 1)
        }
        .modifier(UpdateShakeEffect(animatableData: errorShake))
        .onAppear { syncAnimations() }
        .onChange(of: animationKind) { _, _ in syncAnimations() }
    }

    private func updateDisc(accent: Color, isError: Bool) -> some View {
        let showRing: Bool
        let indeterminate: Bool
        let progress: Double
        switch phase {
        case .checking, .installing:
            showRing = true
            indeterminate = true
            progress = 0.28
        case .downloading(_, let p):
            showRing = true
            indeterminate = p <= 0.02
            progress = max(0.08, p)
        default:
            showRing = false
            indeterminate = false
            progress = 0
        }

        let isDone: Bool = {
            switch phase {
            case .upToDate, .readyToRelaunch: return true
            default: return false
            }
        }()
        let isDownload: Bool = {
            switch phase {
            case .checking, .downloading: return true
            default: return false
            }
        }()
        let isInstall: Bool = {
            if case .installing = phase { return true }
            return false
        }()
        let isAvailable: Bool = {
            if case .available = phase { return true }
            return false
        }()

        let blurAnim = reduceMotion ? XMUMTokens.fade : XMUMTokens.standard
        let rippleAnim = Animation.timingCurve(0.33, 1, 0.68, 1, duration: 0.56)

        return ZStack {
            if isDone && !reduceMotion {
                Circle()
                    .strokeBorder(accent, lineWidth: 1.5)
                    .scaleEffect(rippleExpanded ? 1.34 : 0.92)
                    .opacity(rippleExpanded ? 0.0 : 0.48)
                    .animation(rippleAnim, value: rippleExpanded)
            }

            Circle()
                .fill(XMUMTokens.surfaceAlt.opacity(0.95))
                .overlay {
                    Circle().strokeBorder(accent.opacity(showRing ? 0.16 : 0.30), lineWidth: 1)
                }

            if showRing {
                Circle()
                    .stroke(accent.opacity(0.18), lineWidth: 2)
                Circle()
                    .trim(from: 0, to: indeterminate ? 0.28 : progress)
                    .stroke(accent, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                    .rotationEffect(.degrees(indeterminate && !reduceMotion ? ringAngle : -90))
            }

            Image(systemName: "arrow.down.circle")
                .font(.footnote.weight(.bold))
                .foregroundStyle(accent)
                .opacity(isAvailable ? 1 : 0)
                .scaleEffect(isAvailable ? 1 : 0.35)
                .blur(radius: isAvailable ? 0 : 3)
                .animation(blurAnim, value: isAvailable)

            Image(systemName: "arrow.down")
                .font(.footnote.weight(.bold))
                .foregroundStyle(accent)
                .offset(y: isDownload && !reduceMotion ? (arrowFloat ? 1.8 : -1.5) : 0)
                .opacity(isDownload ? (arrowFloat ? 1.0 : 0.78) : 0)
                .scaleEffect(isDownload ? 1 : 0.35)
                .blur(radius: isDownload ? 0 : 3)
                .animation(blurAnim, value: isDownload)

            Image(systemName: "shippingbox.fill")
                .font(.caption.weight(.bold))
                .foregroundStyle(accent)
                .scaleEffect(isInstall ? (installBreathe && !reduceMotion ? 1.05 : 0.95) : 0.35)
                .opacity(isInstall ? 1 : 0)
                .blur(radius: isInstall ? 0 : 3)
                .animation(blurAnim, value: isInstall)

            AnimatedCheckmarkShape()
                .trim(from: 0, to: isDone ? (reduceMotion ? 1.0 : checkDraw) : 0)
                .stroke(accent, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                .frame(width: 12, height: 12)
                .opacity(isDone ? 1 : 0)
                .animation(blurAnim, value: isDone)

            Image(systemName: "exclamationmark")
                .font(.footnote.weight(.bold))
                .foregroundStyle(accent)
                .opacity(isError ? 1 : 0)
                .scaleEffect(isError ? 1 : 0.35)
                .blur(radius: isError ? 0 : 3)
                .animation(blurAnim, value: isError)
        }
        .frame(width: 32, height: 32)
    }

    @ViewBuilder
    private var trailingAction: some View {
        switch phase {
        case .available:
            Button("Update") {
                onApply()
            }
            .buttonStyle(MinimalPrimaryButtonStyle(compact: true))
        case .readyToRelaunch:
            Button("Relaunch") {
                onRelaunch()
            }
            .buttonStyle(MinimalPrimaryButtonStyle(compact: true))
        case .error:
            Button {
                onDismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(XMUMTokens.muted)
                    .frame(width: 26, height: 26)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss update notice")
        default:
            EmptyView()
        }
    }

    private var titleText: String {
        switch phase {
        case .hidden: return ""
        case .checking: return "Checking for updates…"
        case .available(let v, _, _): return "Update v\(v) available"
        case .downloading(let v, let p): return "Downloading v\(v) · \(Int((p * 100).rounded()))%"
        case .installing(let v): return "Installing v\(v)…"
        case .readyToRelaunch(let v): return "Updated to v\(v)"
        case .upToDate(let v): return "Up to date · v\(v)"
        case .error(let msg): return msg
        }
    }

    private var subtitleText: String? {
        switch phase {
        case .available: return "GitHub Release · one-click install"
        case .readyToRelaunch: return "Relaunch Dota Optimizer to apply"
        default: return nil
        }
    }

    private func syncAnimations() {
        if reduceMotion {
            checkDraw = 1.0
            return
        }
        switch animationKind {
        case .checkingOrDownloading:
            ringAngle = -90
            withAnimation(.linear(duration: 1.15).repeatForever(autoreverses: false)) {
                ringAngle = 270
            }
            arrowFloat = false
            withAnimation(.timingCurve(0.4, 0, 0.6, 1, duration: 1.35).repeatForever(autoreverses: true)) {
                arrowFloat = true
            }
        case .installing:
            ringAngle = -90
            withAnimation(.linear(duration: 1.15).repeatForever(autoreverses: false)) {
                ringAngle = 270
            }
            installBreathe = false
            withAnimation(.timingCurve(0.4, 0, 0.6, 1, duration: 1.7).repeatForever(autoreverses: true)) {
                installBreathe = true
            }
        case .done:
            withAnimation(nil) {
                ringAngle = -90
                arrowFloat = false
                installBreathe = false
            }
            rippleExpanded = false
            checkDraw = 0
            withAnimation(.timingCurve(0.33, 1, 0.68, 1, duration: 0.56).delay(0.04)) {
                rippleExpanded = true
            }
            withAnimation(.easeOut(duration: 0.36).delay(0.06)) {
                checkDraw = 1.0
            }
        case .error:
            withAnimation(nil) {
                ringAngle = -90
                arrowFloat = false
                installBreathe = false
            }
            errorShake = 0
            withAnimation(.easeOut(duration: 0.32)) {
                errorShake = 1.0
            }
        case .idle:
            withAnimation(nil) {
                ringAngle = -90
                arrowFloat = false
                installBreathe = false
            }
        }
    }
}
