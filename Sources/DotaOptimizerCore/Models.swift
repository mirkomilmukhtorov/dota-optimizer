import Foundation

public enum ThermalProfile: String, CaseIterable, Codable, Identifiable, Sendable {
    case cool
    case balanced
    case monitor
    case monitor144

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .cool: return "Cool"
        case .balanced: return "Balanced"
        case .monitor: return "100 Hz"
        case .monitor144: return "144 Hz"
        }
    }

    public var badgeText: String {
        switch self {
        case .cool: return "60 FPS"
        case .balanced: return "75 FPS"
        case .monitor: return "100 FPS"
        case .monitor144: return "144 FPS"
        }
    }

    public var subtitle: String {
        switch self {
        case .cool:
            return "60 FPS · 60 UI"
        case .balanced:
            return "75 FPS · 60 UI"
        case .monitor:
            return "100 FPS · 60 UI"
        case .monitor144:
            return "144 FPS · 60 UI"
        }
    }

    public var fpsMax: Int {
        switch self {
        case .cool: return 60
        case .balanced: return 75
        case .monitor: return 100
        case .monitor144: return 144
        }
    }

    public var fpsMaxUI: Int { 60 }

    /// Desired external display refresh rate (Hz) when switching to 1× 1080p during Dota 2.
    /// `nil` keeps the display's current refresh rate.
    public var targetDisplayRefreshRate: Double? {
        switch self {
        case .cool, .balanced: return nil
        case .monitor: return 100.0
        case .monitor144: return 144.0
        }
    }

    public var noFocusSleepMs: Int { 100 }
    public var soundMixahead: String { "0.025" }
    public var cpuLevel: String { "0" }
    public var fxaaEnabled: String { "false" }
    public var ragdollLimit: String { "0" }
    public var hideFrontpageVideo: String { "true" }
    public var launchFlags: [String] { ["-novid", "-nojoy"] }

    public var defaultLowPowerMode: Bool {
        switch self {
        case .cool, .balanced: return true
        case .monitor, .monitor144: return false
        }
    }

    public var convarUpdates: [(String, String)] {
        [
            ("fps_max", String(fpsMax)),
            ("fps_max_ui", String(fpsMaxUI)),
            ("engine_no_focus_sleep", String(noFocusSleepMs)),
            ("snd_mixahead", soundMixahead),
            ("snd_steamaudio_enable_perspective_correction", "false"),
            ("dota_hide_frontpage_video", hideFrontpageVideo),
            ("dota_show_ability_video_in_tooltips", "false"),
            ("enable_boneflex", "false"),
            ("func_break_max_pieces", "0"),
            ("cl_ragdoll_limit", ragdollLimit),
            ("cl_joystick_enabled", "false"),
            ("panorama_joystick_enabled", "false")
        ]
    }

    public var videoUpdates: [(String, String)] {
        videoUpdates(enforce1080p16x9: true)
    }

    public func videoUpdates(enforce1080p16x9: Bool) -> [(String, String)] {
        var updates: [(String, String)] = [
            ("setting.cpu_level", cpuLevel),
            ("setting.mem_level", "1"),
            ("setting.gpu_mem_level", "1"),
            ("setting.r_dota_fxaa", fxaaEnabled)
        ]
        if enforce1080p16x9 {
            updates.append(contentsOf: [
                ("setting.defaultres", "1920"),
                ("setting.defaultresheight", "1080"),
                ("setting.aspectratiomode", "1"),
                ("setting.fullscreen", "0"),
                ("setting.coop_fullscreen", "1"),
                ("setting.nowindowborder", "0")
            ])
        }
        return updates
    }
}

public struct OptimizerSettings: Codable, Equatable, Sendable {
    public var defaultProfile: ThermalProfile
    public var autoLaunchOnOpen: Bool
    public var enableLowPowerMode: Bool
    public var hideSpotifyAndDiscord: Bool
    public var ensureMacsFanControl: Bool
    public var applyToAllAccounts: Bool
    public var closeOtherAppsOnLaunch: Bool
    public var stopDevWorkloadsOnLaunch: Bool
    public var enforce1080p16x9: Bool
    public var switchDisplayTo1xDuringDota: Bool
    public var disableNightShiftInDota: Bool
    public var trimSteamRAMOnLaunch: Bool
    public var quitSteamOnDotaExit: Bool
    public var lowMemoryModeWhilePlaying: Bool
    public var hideClamshellBanner: Bool
    public var keepRunningBundleIDs: [String]

    public init(
        defaultProfile: ThermalProfile = .monitor,
        autoLaunchOnOpen: Bool = true,
        enableLowPowerMode: Bool = false,
        hideSpotifyAndDiscord: Bool = true,
        ensureMacsFanControl: Bool = true,
        applyToAllAccounts: Bool = false,
        closeOtherAppsOnLaunch: Bool = true,
        stopDevWorkloadsOnLaunch: Bool = true,
        enforce1080p16x9: Bool = true,
        switchDisplayTo1xDuringDota: Bool = true,
        disableNightShiftInDota: Bool = true,
        trimSteamRAMOnLaunch: Bool = true,
        quitSteamOnDotaExit: Bool = false,
        lowMemoryModeWhilePlaying: Bool = true,
        hideClamshellBanner: Bool = false,
        keepRunningBundleIDs: [String] = []
    ) {
        self.defaultProfile = defaultProfile
        self.autoLaunchOnOpen = autoLaunchOnOpen
        self.enableLowPowerMode = enableLowPowerMode
        self.hideSpotifyAndDiscord = hideSpotifyAndDiscord
        self.ensureMacsFanControl = ensureMacsFanControl
        self.applyToAllAccounts = applyToAllAccounts
        self.closeOtherAppsOnLaunch = closeOtherAppsOnLaunch
        self.stopDevWorkloadsOnLaunch = stopDevWorkloadsOnLaunch
        self.enforce1080p16x9 = enforce1080p16x9
        self.switchDisplayTo1xDuringDota = switchDisplayTo1xDuringDota
        self.disableNightShiftInDota = disableNightShiftInDota
        self.trimSteamRAMOnLaunch = trimSteamRAMOnLaunch
        self.quitSteamOnDotaExit = quitSteamOnDotaExit
        self.lowMemoryModeWhilePlaying = lowMemoryModeWhilePlaying
        self.hideClamshellBanner = hideClamshellBanner
        self.keepRunningBundleIDs = keepRunningBundleIDs
    }

    private enum CodingKeys: String, CodingKey {
        case defaultProfile
        case autoLaunchOnOpen
        case enableLowPowerMode
        case hideSpotifyAndDiscord
        case ensureMacsFanControl
        case applyToAllAccounts
        case closeOtherAppsOnLaunch
        case stopDevWorkloadsOnLaunch
        case enforce1080p16x9
        case switchDisplayTo1xDuringDota
        case disableNightShiftInDota
        case trimSteamRAMOnLaunch
        case quitSteamOnDotaExit
        case lowMemoryModeWhilePlaying
        case hideClamshellBanner
        case keepRunningBundleIDs
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.defaultProfile = try c.decodeIfPresent(ThermalProfile.self, forKey: .defaultProfile) ?? .monitor
        self.autoLaunchOnOpen = try c.decodeIfPresent(Bool.self, forKey: .autoLaunchOnOpen) ?? true
        self.enableLowPowerMode = try c.decodeIfPresent(Bool.self, forKey: .enableLowPowerMode) ?? false
        self.hideSpotifyAndDiscord = try c.decodeIfPresent(Bool.self, forKey: .hideSpotifyAndDiscord) ?? true
        self.ensureMacsFanControl = try c.decodeIfPresent(Bool.self, forKey: .ensureMacsFanControl) ?? true
        self.applyToAllAccounts = try c.decodeIfPresent(Bool.self, forKey: .applyToAllAccounts) ?? false
        self.closeOtherAppsOnLaunch = try c.decodeIfPresent(Bool.self, forKey: .closeOtherAppsOnLaunch) ?? true
        self.stopDevWorkloadsOnLaunch = try c.decodeIfPresent(Bool.self, forKey: .stopDevWorkloadsOnLaunch) ?? true
        self.enforce1080p16x9 = try c.decodeIfPresent(Bool.self, forKey: .enforce1080p16x9) ?? true
        self.switchDisplayTo1xDuringDota = try c.decodeIfPresent(Bool.self, forKey: .switchDisplayTo1xDuringDota) ?? true
        self.disableNightShiftInDota = try c.decodeIfPresent(Bool.self, forKey: .disableNightShiftInDota) ?? true
        self.trimSteamRAMOnLaunch = try c.decodeIfPresent(Bool.self, forKey: .trimSteamRAMOnLaunch) ?? true
        self.quitSteamOnDotaExit = try c.decodeIfPresent(Bool.self, forKey: .quitSteamOnDotaExit) ?? false
        self.lowMemoryModeWhilePlaying = try c.decodeIfPresent(Bool.self, forKey: .lowMemoryModeWhilePlaying) ?? true
        self.hideClamshellBanner = try c.decodeIfPresent(Bool.self, forKey: .hideClamshellBanner) ?? false
        self.keepRunningBundleIDs = try c.decodeIfPresent([String].self, forKey: .keepRunningBundleIDs) ?? []
    }
}

public enum PillTone: String, Sendable, Equatable {
    case success
    case warn
    case danger
    case neutral
}

public struct SessionStepItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let detail: String
    public let pillText: String
    public let tone: PillTone

    public init(id: String, title: String, detail: String, pillText: String, tone: PillTone) {
        self.id = id
        self.title = title
        self.detail = detail
        self.pillText = pillText
        self.tone = tone
    }
}

public enum SessionPhase: Equatable, Sendable {
    case idle
    case countdown(secondsRemaining: Int, profile: ThermalProfile)
    case optimizing(detail: String)
    case waitingForDota(profile: ThermalProfile, launchedAt: Date)
    case running(profile: ThermalProfile, startedAt: Date)
    case restoring(detail: String)
    case restored(summary: String)
    case error(message: String)

    public var isBusy: Bool {
        switch self {
        case .optimizing, .restoring:
            return true
        default:
            return false
        }
    }

    public var isSessionActive: Bool {
        switch self {
        case .waitingForDota, .running:
            return true
        default:
            return false
        }
    }
}

public struct SteamAccountConfig: Identifiable, Equatable, Sendable {
    public let id: String
    public let accountDirectory: URL
    public let videoConfigURL: URL
    public let machineConvarsURL: URL
    public let localConfigURL: URL
    public let lastModified: Date

    public init(
        id: String,
        accountDirectory: URL,
        videoConfigURL: URL,
        machineConvarsURL: URL,
        localConfigURL: URL,
        lastModified: Date
    ) {
        self.id = id
        self.accountDirectory = accountDirectory
        self.videoConfigURL = videoConfigURL
        self.machineConvarsURL = machineConvarsURL
        self.localConfigURL = localConfigURL
        self.lastModified = lastModified
    }
}

public struct ConfigApplyResult: Equatable, Sendable {
    public let accountsUpdated: Int
    public let launchOptionsUpdated: Bool
    public let launchOptionsSkippedSteamRunning: Bool
    public let backupCreated: Bool
    public let conflictingSteamFPSFlag: String?

    public init(
        accountsUpdated: Int,
        launchOptionsUpdated: Bool,
        launchOptionsSkippedSteamRunning: Bool,
        backupCreated: Bool,
        conflictingSteamFPSFlag: String? = nil
    ) {
        self.accountsUpdated = accountsUpdated
        self.launchOptionsUpdated = launchOptionsUpdated
        self.launchOptionsSkippedSteamRunning = launchOptionsSkippedSteamRunning
        self.backupCreated = backupCreated
        self.conflictingSteamFPSFlag = conflictingSteamFPSFlag
    }
}

public struct RunningAppInfo: Identifiable, Equatable, Sendable {
    public var id: String { bundleIdentifier }
    public let bundleIdentifier: String
    public let name: String
    public let bundleURL: URL?
    public let isProtected: Bool
    public let protectionReason: String?
    public let isHidden: Bool

    public init(
        bundleIdentifier: String,
        name: String,
        bundleURL: URL?,
        isProtected: Bool,
        protectionReason: String?,
        isHidden: Bool
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.name = name
        self.bundleURL = bundleURL
        self.isProtected = isProtected
        self.protectionReason = protectionReason
        self.isHidden = isHidden
    }
}

public struct PausedAppRecord: Equatable, Sendable {
    public let bundleIdentifier: String
    public let name: String
    public let bundleURL: URL

    public init(bundleIdentifier: String, name: String, bundleURL: URL) {
        self.bundleIdentifier = bundleIdentifier
        self.name = name
        self.bundleURL = bundleURL
    }
}

public enum ThermalSeverity: String, Sendable, Equatable {
    case cool
    case warm
    case hot
    case critical

    public var label: String {
        switch self {
        case .cool: return "Cool"
        case .warm: return "Warm"
        case .hot: return "Hot"
        case .critical: return "Throttling"
        }
    }

    public var tone: PillTone {
        switch self {
        case .cool: return .success
        case .warm: return .warn
        case .hot, .critical: return .danger
        }
    }

    public var fraction: Double {
        switch self {
        case .cool: return 0.24
        case .warm: return 0.56
        case .hot: return 0.82
        case .critical: return 1.0
        }
    }

    public var symbolName: String {
        switch self {
        case .cool: return "thermometer.low"
        case .warm: return "thermometer.medium"
        case .hot, .critical: return "thermometer.high"
        }
    }
}

public struct ProcessCPUInfo: Identifiable, Equatable, Sendable {
    public var id: String { "\(pid)-\(name)" }
    public let pid: Int32
    public let name: String
    public let cpuPercent: Double
    public let memoryMB: Int

    public init(pid: Int32, name: String, cpuPercent: Double, memoryMB: Int) {
        self.pid = pid
        self.name = name
        self.cpuPercent = cpuPercent
        self.memoryMB = memoryMB
    }
}

public struct ThermalSnapshot: Equatable, Sendable {
    public let severity: ThermalSeverity
    public let thermalDescription: String
    public let memoryUsedGB: Double
    public let memoryTotalGB: Double
    public let swapUsedGB: Double
    public let swapTotalGB: Double
    public let diskFreeGB: Double
    public let isLowPowerMode: Bool
    public let isClamshellMode: Bool
    public let displaySummary: String
    public let batteryPercent: Int?
    public let isOnACPower: Bool
    public let isActivelyCharging: Bool
    public let macsFanControlRunning: Bool
    public let alDenteRunning: Bool
    public let spotifyRunning: Bool
    public let discordRunning: Bool
    public let dotaRunning: Bool
    public let steamRunning: Bool
    public let topProcesses: [ProcessCPUInfo]
    public let capturedAt: Date

    public var memoryFraction: Double {
        guard memoryTotalGB > 0 else { return 0 }
        return min(1.0, max(0.0, memoryUsedGB / memoryTotalGB))
    }

    public var memoryTone: PillTone {
        if memoryFraction >= 0.85 { return .danger }
        if memoryFraction >= 0.70 { return .warn }
        return .success
    }

    public var swapFraction: Double {
        // Visual scale: 0 to 4 GB swap fills bar (swap > 2 GB is high for gaming)
        return min(1.0, max(0.0, swapUsedGB / 4.0))
    }

    public var swapTone: PillTone {
        if swapUsedGB >= 2.0 { return .danger }
        if swapUsedGB >= 0.5 { return .warn }
        return .success
    }

    public static let placeholder = ThermalSnapshot(
        severity: .cool,
        thermalDescription: "Nominal thermal headroom",
        memoryUsedGB: 0,
        memoryTotalGB: 18,
        swapUsedGB: 0,
        swapTotalGB: 0,
        diskFreeGB: 0,
        isLowPowerMode: false,
        isClamshellMode: false,
        displaySummary: "Checking display…",
        batteryPercent: nil,
        isOnACPower: true,
        isActivelyCharging: false,
        macsFanControlRunning: false,
        alDenteRunning: false,
        spotifyRunning: false,
        discordRunning: false,
        dotaRunning: false,
        steamRunning: false,
        topProcesses: [],
        capturedAt: .now
    )
}
