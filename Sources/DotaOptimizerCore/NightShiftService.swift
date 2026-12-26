import Foundation
import ObjectiveC

public struct NightShiftSnapshot: Equatable, Sendable {
    public let available: Bool
    public let enabled: Bool
    public let mode: Int32

    public init(available: Bool, enabled: Bool, mode: Int32) {
        self.available = available
        self.enabled = enabled
        self.mode = mode
    }
}

public enum NightShiftChangeResult: Equatable, Sendable {
    case pausedAndScheduleDisabled
    case alreadyOff
    case restored
    case unavailable
}

/// Controls macOS Night Shift natively via CoreBrightness (`CBBlueLightClient`) with zero admin prompts.
/// Disables both active Night Shift and scheduled auto-enable during Dota 2, then restores the exact prior state on exit.
public final class NightShiftService: @unchecked Sendable {
    private struct NightShiftTime {
        var hour: Int32
        var minute: Int32
    }

    private struct NightShiftSchedule {
        var fromTime: NightShiftTime
        var toTime: NightShiftTime
    }

    private struct BlueLightStatus {
        var active: UInt8
        var enabled: UInt8
        var sunSchedulePermitted: UInt8
        var _pad0: UInt8
        var mode: Int32
        var schedule: NightShiftSchedule
        var disableFlags: UInt64
        var available: UInt8
    }

    private typealias GetStatusFn = @convention(c) (AnyObject, Selector, UnsafeMutableRawPointer) -> UInt8
    private typealias SetEnabledFn = @convention(c) (AnyObject, Selector, UInt8) -> UInt8
    private typealias SetModeFn = @convention(c) (AnyObject, Selector, Int32) -> UInt8

    private let lock = NSLock()
    private var savedSnapshot: NightShiftSnapshot?
    private var client: AnyObject?

    public init() {}

    public func readStatus() -> NightShiftSnapshot? {
        guard let client = resolveClient() else { return nil }
        let sel = NSSelectorFromString("getBlueLightStatus:")
        guard client.responds(to: sel), let imp = (client as? NSObject)?.method(for: sel) else {
            return nil
        }
        let fn = unsafeBitCast(imp, to: GetStatusFn.self)
        var status = BlueLightStatus(
            active: 0,
            enabled: 0,
            sunSchedulePermitted: 0,
            _pad0: 0,
            mode: 0,
            schedule: NightShiftSchedule(
                fromTime: NightShiftTime(hour: 0, minute: 0),
                toTime: NightShiftTime(hour: 0, minute: 0)
            ),
            disableFlags: 0,
            available: 0
        )
        let ok = withUnsafeMutableBytes(of: &status) { raw -> UInt8 in
            guard let ptr = raw.baseAddress else { return 0 }
            return fn(client, sel, ptr)
        }
        guard ok != 0 else { return nil }
        return NightShiftSnapshot(
            available: status.available != 0,
            enabled: status.enabled != 0,
            mode: status.mode
        )
    }

    /// Disables active Night Shift and temporarily suspends any schedule (Sunset-to-Sunrise or Custom)
    /// so Night Shift cannot turn on mid-match.
    public func pauseForSession() -> NightShiftChangeResult {
        guard let current = readStatus(), current.available else {
            return .unavailable
        }

        // Only save the original state on the first call so re-applying mid-session never clobbers the backup.
        lock.withLock {
            if savedSnapshot == nil {
                savedSnapshot = current
            }
        }

        if !current.enabled && current.mode == 0 {
            return .alreadyOff
        }

        if current.mode != 0 {
            _ = setMode(0)
        }
        _ = setEnabled(false)
        return .pausedAndScheduleDisabled
    }

    /// Restores the exact Night Shift schedule mode and enabled state saved before the session.
    @discardableResult
    public func restoreIfNeeded() -> NightShiftChangeResult? {
        let prior: NightShiftSnapshot? = lock.withLock {
            let s = savedSnapshot
            savedSnapshot = nil
            return s
        }
        guard let prior else { return nil }
        guard prior.available else { return .unavailable }

        if prior.mode != 0 {
            _ = setMode(prior.mode)
        }
        _ = setEnabled(prior.enabled)
        return .restored
    }

    // MARK: - Private CoreBrightness Bridge

    private func resolveClient() -> AnyObject? {
        lock.withLock {
            if let existing = client { return existing }
            guard let bundle = Bundle(path: "/System/Library/PrivateFrameworks/CoreBrightness.framework"),
                  bundle.load(),
                  let cls = NSClassFromString("CBBlueLightClient") as? NSObject.Type else {
                return nil
            }
            let obj = cls.init()
            client = obj
            return obj
        }
    }

    private func setEnabled(_ enabled: Bool) -> Bool {
        guard let client = resolveClient() else { return false }
        let sel = NSSelectorFromString("setEnabled:")
        guard client.responds(to: sel), let imp = (client as? NSObject)?.method(for: sel) else {
            return false
        }
        let fn = unsafeBitCast(imp, to: SetEnabledFn.self)
        return fn(client, sel, enabled ? 1 : 0) != 0
    }

    private func setMode(_ mode: Int32) -> Bool {
        guard let client = resolveClient() else { return false }
        let sel = NSSelectorFromString("setMode:")
        guard client.responds(to: sel), let imp = (client as? NSObject)?.method(for: sel) else {
            return false
        }
        let fn = unsafeBitCast(imp, to: SetModeFn.self)
        return fn(client, sel, mode) != 0
    }
}
