import CoreGraphics
import Foundation

public struct DisplayModeDescriptor: Equatable, Sendable {
    public let width: Int
    public let height: Int
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let refreshRate: Double
    public let ioDisplayModeID: Int32
    public let isUsable: Bool

    public var isHiDPI: Bool {
        pixelWidth > width || pixelHeight > height
    }

    public init(
        width: Int,
        height: Int,
        pixelWidth: Int,
        pixelHeight: Int,
        refreshRate: Double,
        ioDisplayModeID: Int32,
        isUsable: Bool
    ) {
        self.width = width
        self.height = height
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.refreshRate = refreshRate
        self.ioDisplayModeID = ioDisplayModeID
        self.isUsable = isUsable
    }
}

public enum DisplaySwitchResult: Equatable, Sendable {
    case switchedTo1x(width: Int, height: Int, hz: Int)
    case alreadyNonHiDPI
    case skippedBuiltinDisplay
    case noMatching1xMode
    case failed
}

/// Switches an external HiDPI display (e.g., 24B36X 3840×2160 HiDPI → 1920×1080 1× @ 100 Hz)
/// during Dota 2 to cut WindowServer pixel compositing 4×, then restores the exact prior HiDPI mode on exit.
public final class DisplayModeService: @unchecked Sendable {
    private let lock = NSLock()
    private var savedDisplayID: CGDirectDisplayID?
    private var savedMode: CGDisplayMode?

    public init() {}

    /// Pure selection logic: finds a 1× (`pixelWidth == width`, `pixelHeight == height`) mode
    /// matching the current logical dimensions and closest to `targetRefreshRate` (or the current
    /// refresh rate when `nil`). When already non-HiDPI, only selects a new mode if `targetRefreshRate`
    /// is provided and a usable 1× mode gets strictly closer to it.
    public static func selectNonHiDPIMode(
        current: DisplayModeDescriptor,
        candidates: [DisplayModeDescriptor],
        targetRefreshRate: Double? = nil
    ) -> DisplayModeDescriptor? {
        let desiredRefreshRate = targetRefreshRate ?? current.refreshRate

        if !current.isHiDPI {
            guard let targetRefreshRate, abs(current.refreshRate - targetRefreshRate) > 0.5 else {
                return nil
            }
        }

        let matching1x = candidates.filter { mode in
            mode.isUsable
                && mode.width == current.width
                && mode.height == current.height
                && mode.pixelWidth == current.width
                && mode.pixelHeight == current.height
        }
        guard !matching1x.isEmpty else { return nil }

        // Prefer exact refresh rate match (within 0.5 Hz); otherwise closest refresh rate.
        guard let best = matching1x.min(by: { lhs, rhs in
            abs(lhs.refreshRate - desiredRefreshRate) < abs(rhs.refreshRate - desiredRefreshRate)
        }) else {
            return nil
        }

        if !current.isHiDPI {
            if best.ioDisplayModeID == current.ioDisplayModeID
                || abs(best.refreshRate - current.refreshRate) <= 0.5
                || abs(best.refreshRate - desiredRefreshRate) >= abs(current.refreshRate - desiredRefreshRate) {
                return nil
            }
        }

        return best
    }

    public func switchExternalMainDisplayTo1x(targetRefreshRate: Double? = nil) -> DisplaySwitchResult {
        let displayID = CGMainDisplayID()
        guard CGDisplayIsBuiltin(displayID) == 0 else {
            return .skippedBuiltinDisplay
        }
        guard let currentMode = CGDisplayCopyDisplayMode(displayID) else {
            return .failed
        }

        let currentDesc = descriptor(for: currentMode)
        if !currentDesc.isHiDPI {
            if let targetRefreshRate, abs(currentDesc.refreshRate - targetRefreshRate) > 0.5 {
                // Continue to check whether a matching 1× mode at targetRefreshRate exists.
            } else {
                return .alreadyNonHiDPI
            }
        }

        let opts: CFDictionary = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue!] as CFDictionary
        guard let allModes = CGDisplayCopyAllDisplayModes(displayID, opts) as? [CGDisplayMode] else {
            return currentDesc.isHiDPI ? .noMatching1xMode : .alreadyNonHiDPI
        }

        let descriptors = allModes.map(descriptor(for:))
        guard let chosenDesc = Self.selectNonHiDPIMode(
            current: currentDesc,
            candidates: descriptors,
            targetRefreshRate: targetRefreshRate
        ),
              let targetMode = allModes.first(where: { $0.ioDisplayModeID == chosenDesc.ioDisplayModeID }) else {
            return currentDesc.isHiDPI ? .noMatching1xMode : .alreadyNonHiDPI
        }

        // Only save the original HiDPI mode on the first switch so re-apply mid-session never clobbers it.
        lock.withLock {
            if savedMode == nil {
                savedDisplayID = displayID
                savedMode = currentMode
            }
        }

        let err = CGDisplaySetDisplayMode(displayID, targetMode, nil)
        guard err == .success else {
            return .failed
        }

        return .switchedTo1x(
            width: chosenDesc.width,
            height: chosenDesc.height,
            hz: Int(chosenDesc.refreshRate.rounded())
        )
    }

    @discardableResult
    public func restoreOriginalModeIfNeeded() -> Bool {
        let state: (CGDirectDisplayID, CGDisplayMode)? = lock.withLock {
            guard let id = savedDisplayID, let mode = savedMode else { return nil }
            savedDisplayID = nil
            savedMode = nil
            return (id, mode)
        }
        guard let (displayID, originalMode) = state else { return false }
        return CGDisplaySetDisplayMode(displayID, originalMode, nil) == .success
    }

    private func descriptor(for mode: CGDisplayMode) -> DisplayModeDescriptor {
        DisplayModeDescriptor(
            width: mode.width,
            height: mode.height,
            pixelWidth: mode.pixelWidth,
            pixelHeight: mode.pixelHeight,
            refreshRate: mode.refreshRate,
            ioDisplayModeID: mode.ioDisplayModeID,
            isUsable: mode.isUsableForDesktopGUI()
        )
    }
}
