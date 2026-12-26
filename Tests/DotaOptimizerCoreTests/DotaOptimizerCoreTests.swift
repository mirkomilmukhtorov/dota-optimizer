import Foundation
import Testing
@testable import DotaOptimizerCore

@Test("Default settings target 100 Hz profile with full cleanup and 1080p 16:9")
func defaultSettingsAndProfiles() {
    let settings = OptimizerSettings()
    #expect(settings.defaultProfile == .monitor)
    #expect(settings.autoLaunchOnOpen == true)
    #expect(settings.enableLowPowerMode == false)
    #expect(settings.hideSpotifyAndDiscord == true)
    #expect(settings.ensureMacsFanControl == true)
    #expect(settings.closeOtherAppsOnLaunch == true)
    #expect(settings.stopDevWorkloadsOnLaunch == true)
    #expect(settings.enforce1080p16x9 == true)
    #expect(settings.switchDisplayTo1xDuringDota == true)
    #expect(settings.disableNightShiftInDota == true)
    #expect(settings.keepRunningBundleIDs.isEmpty)

    let p = ThermalProfile.monitor
    #expect(p.fpsMax == 100)
    #expect(p.fpsMaxUI == 60)
    #expect(p.targetDisplayRefreshRate == 100.0)
    #expect(p.noFocusSleepMs == 100)
    #expect(p.soundMixahead == "0.025")
    #expect(p.cpuLevel == "0")
    #expect(p.fxaaEnabled == "false")
    #expect(p.ragdollLimit == "0")
    #expect(p.hideFrontpageVideo == "true")
    #expect(p.launchFlags == ["-novid", "-nojoy"])

    let p144 = ThermalProfile.monitor144
    #expect(p144.title == "144 Hz")
    #expect(p144.badgeText == "144 FPS")
    #expect(p144.fpsMax == 144)
    #expect(p144.fpsMaxUI == 60)
    #expect(p144.targetDisplayRefreshRate == 144.0)
    #expect(p144.defaultLowPowerMode == false)
}

@Test("Patching machine_convars.vcfg updates target keys and preserves unrelated keys")
func patchMachineConvarsPreservesUserKeys() {
    let original = """
    "config"
    {
    \t"convars"
    \t{
    \t\t"cl_joystick_enabled"\t\t"true"
    \t\t"cl_ragdoll_limit"\t\t"20"
    \t\t"dota_hide_frontpage_video"\t\t"false"
    \t\t"dota_hud_flip"\t\t"true"
    \t\t"engine_no_focus_sleep"\t\t"20"
    \t\t"fps_max"\t\t"120"
    \t\t"fps_max_ui"\t\t"60"
    \t\t"panorama_joystick_enabled"\t\t"true"
    \t\t"snd_mixahead"\t\t"0.001"
    \t\t"volume"\t\t"0.632861"
    \t}
    }
    """

    let patched = ValveConfigPatcher.patchMachineConvars(
        text: original,
        updates: ThermalProfile.balanced.convarUpdates
    )

    #expect(patched.contains("\t\t\"fps_max\"\t\t\"75\""))
    #expect(patched.contains("\t\t\"fps_max_ui\"\t\t\"60\""))
    #expect(patched.contains("\t\t\"engine_no_focus_sleep\"\t\t\"100\""))
    #expect(patched.contains("\t\t\"snd_mixahead\"\t\t\"0.025\""))
    #expect(patched.contains("\t\t\"dota_hide_frontpage_video\"\t\t\"true\""))
    #expect(patched.contains("\t\t\"cl_ragdoll_limit\"\t\t\"0\""))
    #expect(patched.contains("\t\t\"cl_joystick_enabled\"\t\t\"false\""))
    #expect(patched.contains("\t\t\"panorama_joystick_enabled\"\t\t\"false\""))
    #expect(patched.contains("\t\t\"enable_boneflex\"\t\t\"false\""))
    #expect(patched.contains("\t\t\"func_break_max_pieces\"\t\t\"0\""))
    #expect(patched.contains("\t\t\"snd_steamaudio_enable_perspective_correction\"\t\t\"false\""))
    #expect(patched.contains("\t\t\"dota_show_ability_video_in_tooltips\"\t\t\"false\""))
    // Unrelated user preferences untouched
    #expect(patched.contains("\t\t\"dota_hud_flip\"\t\t\"true\""))
    #expect(patched.contains("\t\t\"volume\"\t\t\"0.632861\""))
}

@Test("Patching video.txt enforces 1920x1080 16:9 while preserving render scale and FSR")
func patchVideoConfigEnforces1080p16x9AndPreservesVisualSettings() {
    let original = """
    "video.cfg"
    {
    \t"setting.cpu_level"\t\t"2"
    \t"setting.defaultres"\t\t"1512"
    \t"setting.defaultresheight"\t\t"982"
    \t"setting.fullscreen"\t\t"0"
    \t"setting.coop_fullscreen"\t\t"1"
    \t"setting.nowindowborder"\t\t"1"
    \t"setting.r_dota_fxaa"\t\t"true"
    \t"setting.mat_viewportscale"\t\t"0.4"
    \t"setting.r_dota_fsr_upsample"\t\t"2"
    \t"setting.aspectratiomode"\t\t"2"
    }
    """

    let patched = ValveConfigPatcher.patchVideoConfig(
        text: original,
        updates: ThermalProfile.balanced.videoUpdates(enforce1080p16x9: true)
    )

    #expect(patched.contains("\t\"setting.cpu_level\"\t\t\"0\""))
    #expect(patched.contains("\t\"setting.mem_level\"\t\t\"1\""))
    #expect(patched.contains("\t\"setting.gpu_mem_level\"\t\t\"1\""))
    #expect(patched.contains("\t\"setting.r_dota_fxaa\"\t\t\"false\""))
    #expect(patched.contains("\t\"setting.defaultres\"\t\t\"1920\""))
    #expect(patched.contains("\t\"setting.defaultresheight\"\t\t\"1080\""))
    #expect(patched.contains("\t\"setting.aspectratiomode\"\t\t\"1\""))
    #expect(patched.contains("\t\"setting.coop_fullscreen\"\t\t\"1\""))
    #expect(patched.contains("\t\"setting.nowindowborder\"\t\t\"0\""))
    #expect(patched.contains("\t\"setting.mat_viewportscale\"\t\t\"0.4\""))
    #expect(patched.contains("\t\"setting.r_dota_fsr_upsample\"\t\t\"2\""))
}

@Test("Patching localconfig.vdf rewrites conflicting +fps_max 120 and deduplicates flags")
func patchLocalConfigRewritesConflictingFPSAndDeduplicates() {
    let sampleVDF = """
    "UserLocalConfigStore"
    {
    \t"Software"
    \t{
    \t\t"Valve"
    \t\t{
    \t\t\t"Steam"
    \t\t\t{
    \t\t\t\t"apps"
    \t\t\t\t{
    \t\t\t\t\t"570"
    \t\t\t\t\t{
    \t\t\t\t\t\t"LaunchOptions"\t\t"-prewarm -nojoy -novid +fps_max 120 -nojoy -console"
    \t\t\t\t\t}
    \t\t\t\t}
    \t\t\t}
    \t\t}
    \t}
    }
    """

    let conflict = ValveConfigPatcher.detectConflictingFPSLaunchOption(text: sampleVDF, appId: "570", targetFPSMax: 75)
    #expect(conflict == "+fps_max 120")

    let patched = ValveConfigPatcher.patchLocalConfigLaunchOptions(
        text: sampleVDF,
        appId: "570",
        requiredFlags: ["-novid", "-nojoy"],
        targetFPSMax: 75
    )
    #expect(patched.didChange == true)
    #expect(patched.updatedText.contains("\"-prewarm -nojoy -novid +fps_max 75 -console\""))
    #expect(ValveConfigPatcher.detectConflictingFPSLaunchOption(text: patched.updatedText, appId: "570", targetFPSMax: 75) == nil)
}

@Test("Legacy settings JSON migrates cleanly with closeOtherAppsOnLaunch and enforce1080p16x9 enabled")
func legacySettingsMigration() throws {
    let legacyJSON = """
    {"defaultProfile":"balanced","autoLaunchOnOpen":true,"enableLowPowerMode":true,"hideSpotifyAndDiscord":true,"ensureMacsFanControl":true,"applyToAllAccounts":false,"autoQuitBundleIDs":[]}
    """
    let decoded = try JSONDecoder().decode(OptimizerSettings.self, from: Data(legacyJSON.utf8))
    #expect(decoded.closeOtherAppsOnLaunch == true)
    #expect(decoded.enforce1080p16x9 == true)
    #expect(decoded.keepRunningBundleIDs.isEmpty)
}

@Test("Patching localconfig.vdf adds launch flags safely only inside app 570 without duplicates")
func patchLocalConfigLaunchOptionsBalancedBraces() {
    let sampleVDF = """
    "UserLocalConfigStore"
    {
    \t"Software"
    \t{
    \t\t"Valve"
    \t\t{
    \t\t\t"Steam"
    \t\t\t{
    \t\t\t\t"apps"
    \t\t\t\t{
    \t\t\t\t\t"730"
    \t\t\t\t\t{
    \t\t\t\t\t\t"LaunchOptions"\t\t"-freq 144"
    \t\t\t\t\t}
    \t\t\t\t\t"570"
    \t\t\t\t\t{
    \t\t\t\t\t\t"LastPlayed"\t\t"1765876246"
    \t\t\t\t\t\t"cloud"
    \t\t\t\t\t\t{
    \t\t\t\t\t\t\t"last_sync_state"\t\t"synchronized"
    \t\t\t\t\t\t}
    \t\t\t\t\t}
    \t\t\t\t}
    \t\t\t}
    \t\t}
    \t}
    }
    """

    let first = ValveConfigPatcher.patchLocalConfigLaunchOptions(
        text: sampleVDF,
        appId: "570",
        requiredFlags: ["-novid", "-nojoy"]
    )
    #expect(first.didChange == true)
    #expect(first.updatedText.contains("\"LaunchOptions\"\t\t\"-novid -nojoy\""))
    #expect(first.updatedText.contains("\"LaunchOptions\"\t\t\"-freq 144\""))

    // Second pass is idempotent
    let second = ValveConfigPatcher.patchLocalConfigLaunchOptions(
        text: first.updatedText,
        appId: "570",
        requiredFlags: ["-novid", "-nojoy"]
    )
    #expect(second.didChange == false)
    #expect(second.updatedText == first.updatedText)
}

@Test("BackupAndConfigService backs up once and restores pristine original files")
func backupOnceAndRestorePristine() throws {
    let tmp = FileManager.default.temporaryDirectory
        .appendingPathComponent("DotaOptTest-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: tmp) }

    let userdata = tmp.appendingPathComponent("userdata", isDirectory: true)
    let acctCfg = userdata.appendingPathComponent("12345/570/local/cfg", isDirectory: true)
    let acctSteamCfg = userdata.appendingPathComponent("12345/config", isDirectory: true)
    let backups = tmp.appendingPathComponent("backups", isDirectory: true)

    try FileManager.default.createDirectory(at: acctCfg, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: acctSteamCfg, withIntermediateDirectories: true)

    let originalVideo = "\"video.cfg\"\n{\n\t\"setting.cpu_level\"\t\t\"2\"\n\t\"setting.r_dota_fxaa\"\t\t\"true\"\n}\n"
    let originalConvars = "\"config\"\n{\n\t\"convars\"\n\t{\n\t\t\"fps_max\"\t\t\"120\"\n\t\t\"fps_max_ui\"\t\t\"60\"\n\t}\n}\n"

    let videoURL = acctCfg.appendingPathComponent("video.txt")
    let convarsURL = acctCfg.appendingPathComponent("machine_convars.vcfg")
    try originalVideo.write(to: videoURL, atomically: true, encoding: .utf8)
    try originalConvars.write(to: convarsURL, atomically: true, encoding: .utf8)

    let service = BackupAndConfigService(
        backupRoot: backups,
        locator: SteamAccountLocator(steamUserdataRoot: userdata)
    )

    // First apply creates backup
    let res1 = try service.applyProfile(.balanced, applyToAllAccounts: false, isSteamRunning: true)
    #expect(res1.accountsUpdated == 1)
    #expect(res1.backupCreated == true)
    let afterBalanced = try String(contentsOf: convarsURL, encoding: .utf8)
    #expect(afterBalanced.contains("\"fps_max\"\t\t\"75\""))

    // Second apply with Cool profile does NOT overwrite pristine backup
    let res2 = try service.applyProfile(.cool, applyToAllAccounts: false, isSteamRunning: true)
    #expect(res2.backupCreated == false)
    let afterCool = try String(contentsOf: convarsURL, encoding: .utf8)
    #expect(afterCool.contains("\"fps_max\"\t\t\"60\""))

    // Restore returns exact pristine original content (fps_max 120, cpu_level 2)
    let restoredCount = try service.restoreOriginalConfigs(isSteamRunning: true)
    #expect(restoredCount == 2)
    #expect(try String(contentsOf: videoURL, encoding: .utf8) == originalVideo)
    #expect(try String(contentsOf: convarsURL, encoding: .utf8) == originalConvars)
}

@Test("AppGuardService strictly protects Spotify, Discord, Macs Fan Control, AlDente, and Steam")
func appGuardProtectionRules() {
    #expect(AppGuardService.protectionStatus(bundleIdentifier: "com.spotify.client", name: "Spotify").isProtected)
    #expect(AppGuardService.protectionStatus(bundleIdentifier: "com.hnc.Discord", name: "Discord").isProtected)
    #expect(AppGuardService.protectionStatus(bundleIdentifier: "com.crystalidea.macsfancontrol", name: "Macs Fan Control").isProtected)
    #expect(AppGuardService.protectionStatus(bundleIdentifier: "com.apphousekitchen.aldente-pro", name: "AlDente").isProtected)
    #expect(AppGuardService.protectionStatus(bundleIdentifier: "com.valvesoftware.steam", name: "Steam").isProtected)
    #expect(AppGuardService.protectionStatus(bundleIdentifier: "com.apple.finder", name: "Finder").isProtected)

    // Regular optional apps are closed by default unless explicitly kept running
    #expect(AppGuardService.shouldCloseOnLaunch(bundleIdentifier: "com.apple.Safari", name: "Safari", keepRunningBundleIDs: []))
    #expect(!AppGuardService.shouldCloseOnLaunch(bundleIdentifier: "com.apple.Safari", name: "Safari", keepRunningBundleIDs: ["com.apple.Safari"]))
    #expect(!AppGuardService.shouldCloseOnLaunch(bundleIdentifier: "com.spotify.client", name: "Spotify", keepRunningBundleIDs: []))
    #expect(!AppGuardService.shouldCloseOnLaunch(bundleIdentifier: "com.hnc.Discord", name: "Discord", keepRunningBundleIDs: []))
}

@Test("AppGuardService uses a new launch signal to restore already-running Macs Fan Control window")
@MainActor
func macsFanControlOpenConfig() {
    let runningConfig = AppGuardService.openConfigurationForMacsFanControl(isAlreadyRunning: true)
    #expect(runningConfig.activates == true)
    #expect(runningConfig.createsNewApplicationInstance == true)

    let coldConfig = AppGuardService.openConfigurationForMacsFanControl(isAlreadyRunning: false)
    #expect(coldConfig.activates == true)
    #expect(coldConfig.createsNewApplicationInstance == false)
}

@Test("DevCleanupService surgically classifies dev servers, simulators, Unity/Blender, and MCP servers without false positives")
func devCleanupClassifierPrecision() {
    // True positives
    let nextMatch = DevCleanupService.classifyProcess(
        pid: 1001,
        executableName: "node",
        commandLine: "/opt/homebrew/bin/node /Users/mirko/app/node_modules/.bin/next dev -p 3000",
        memoryMB: 340,
        ownPID: 99,
        parentPID: 98
    )
    #expect(nextMatch?.category == .devServers)

    let mcpMatch = DevCleanupService.classifyProcess(
        pid: 1002,
        executableName: "node",
        commandLine: "/opt/homebrew/bin/node /Users/mirko/.npm/_npx/123/node_modules/@modelcontextprotocol/server-filesystem/dist/index.js",
        memoryMB: 120,
        ownPID: 99,
        parentPID: 98
    )
    #expect(mcpMatch?.category == .mcpServers)

    let unityMatch = DevCleanupService.classifyProcess(
        pid: 1003,
        executableName: "UnityShaderCompiler",
        commandLine: "/Applications/Unity/Hub/Editor/6000.0/Unity.app/Contents/Tools/UnityShaderCompiler",
        memoryMB: 510,
        ownPID: 99,
        parentPID: 98
    )
    #expect(unityMatch?.category == .unityBlender)

    let blenderMatch = DevCleanupService.classifyProcess(
        pid: 1004,
        executableName: "Blender",
        commandLine: "/Applications/Blender.app/Contents/MacOS/Blender --background scene.blend",
        memoryMB: 980,
        ownPID: 99,
        parentPID: 98
    )
    #expect(blenderMatch?.category == .unityBlender)

    let emuMatch = DevCleanupService.classifyProcess(
        pid: 1005,
        executableName: "qemu-system-aarch64",
        commandLine: "/Users/mirko/Library/Android/sdk/emulator/qemu/darwin-aarch64/qemu-system-aarch64 -avd Pixel_8",
        memoryMB: 1800,
        ownPID: 99,
        parentPID: 98
    )
    #expect(emuMatch?.category == .simulators)

    // Crucial false-positive exclusions
    let chromiumFlagFalsePositive = DevCleanupService.classifyProcess(
        pid: 2001,
        executableName: "Antigravity Helper (Renderer)",
        commandLine: "/Applications/Antigravity.app/Contents/Frameworks/Antigravity Helper.app/Contents/MacOS/Antigravity Helper --type=renderer --standard-schemes=plugin,agy-mcp-app",
        memoryMB: 250,
        ownPID: 99,
        parentPID: 98
    )
    #expect(chromiumFlagFalsePositive == nil)

    let systemProc = DevCleanupService.classifyProcess(
        pid: 2002,
        executableName: "node",
        commandLine: "/System/Library/CoreServices/something next dev",
        memoryMB: 50,
        ownPID: 99,
        parentPID: 98
    )
    #expect(systemProc == nil)

    let protectedMedia = DevCleanupService.classifyProcess(
        pid: 2003,
        executableName: "Discord",
        commandLine: "/Applications/Discord.app/Contents/MacOS/Discord",
        memoryMB: 210,
        ownPID: 99,
        parentPID: 98
    )
    #expect(protectedMedia == nil)
}

@Test("PowerAndCoolingService builds strictly scoped sudoers rule and rejects unsafe usernames")
func scopedSudoersRuleValidation() {
    let valid = PowerAndCoolingService.buildSudoersRule(username: "mirko")
    #expect(valid == "mirko ALL=(root) NOPASSWD: /usr/bin/pmset -a lowpowermode 0, /usr/bin/pmset -a lowpowermode 1\n")

    #expect(PowerAndCoolingService.buildSudoersRule(username: "") == nil)
    #expect(PowerAndCoolingService.buildSudoersRule(username: "mirko ALL") == nil)
    #expect(PowerAndCoolingService.buildSudoersRule(username: "mirko\nroot") == nil)
    #expect(PowerAndCoolingService.buildSudoersRule(username: "mirko;rm") == nil)
}

@Test("NightShiftService reads CoreBrightness status cleanly without mutating system state")
func nightShiftReadStatus() {
    let service = NightShiftService()
    let status = service.readStatus()
    #expect(status != nil)
    #expect(status?.available == true)
}

@Test("DisplayModeService selects exact 1x 1080p mode matching refresh rate from HiDPI mode")
func displayModeSelectsMatching1xMode() {
    let currentHiDPI = DisplayModeDescriptor(
        width: 1920, height: 1080, pixelWidth: 3840, pixelHeight: 2160,
        refreshRate: 100.0, ioDisplayModeID: 443, isUsable: true
    )
    let candidates = [
        DisplayModeDescriptor(width: 1920, height: 1080, pixelWidth: 1920, pixelHeight: 1080, refreshRate: 144.0, ioDisplayModeID: 409, isUsable: true),
        DisplayModeDescriptor(width: 1920, height: 1080, pixelWidth: 1920, pixelHeight: 1080, refreshRate: 100.0, ioDisplayModeID: 412, isUsable: true),
        DisplayModeDescriptor(width: 1920, height: 1080, pixelWidth: 1920, pixelHeight: 1080, refreshRate: 60.0, ioDisplayModeID: 413, isUsable: true),
        currentHiDPI
    ]

    let picked = DisplayModeService.selectNonHiDPIMode(current: currentHiDPI, candidates: candidates)
    #expect(picked?.ioDisplayModeID == 412)
    #expect(picked?.pixelWidth == 1920)
    #expect(picked?.refreshRate == 100.0)

    // Already 1x without target refresh rate returns nil
    let already1x = DisplayModeDescriptor(
        width: 1920, height: 1080, pixelWidth: 1920, pixelHeight: 1080,
        refreshRate: 100.0, ioDisplayModeID: 412, isUsable: true
    )
    #expect(DisplayModeService.selectNonHiDPIMode(current: already1x, candidates: candidates) == nil)

    // Targeting 144 Hz from HiDPI 100 Hz selects 1x 144 Hz
    let picked144FromHiDPI = DisplayModeService.selectNonHiDPIMode(
        current: currentHiDPI,
        candidates: candidates,
        targetRefreshRate: 144.0
    )
    #expect(picked144FromHiDPI?.ioDisplayModeID == 409)
    #expect(picked144FromHiDPI?.refreshRate == 144.0)

    // Targeting 144 Hz from 1x 100 Hz upgrades to 1x 144 Hz
    let picked144From100 = DisplayModeService.selectNonHiDPIMode(
        current: already1x,
        candidates: candidates,
        targetRefreshRate: 144.0
    )
    #expect(picked144From100?.ioDisplayModeID == 409)
    #expect(picked144From100?.refreshRate == 144.0)

    // Already 1x at 144 Hz returns nil
    let already144 = DisplayModeDescriptor(
        width: 1920, height: 1080, pixelWidth: 1920, pixelHeight: 1080,
        refreshRate: 144.0, ioDisplayModeID: 409, isUsable: true
    )
    #expect(DisplayModeService.selectNonHiDPIMode(current: already144, candidates: candidates, targetRefreshRate: 144.0) == nil)

    // 60 Hz-only 1x display with targetRefreshRate 144 Hz does not redundantly switch
    let only60 = DisplayModeDescriptor(
        width: 1920, height: 1080, pixelWidth: 1920, pixelHeight: 1080,
        refreshRate: 60.0, ioDisplayModeID: 413, isUsable: true
    )
    #expect(DisplayModeService.selectNonHiDPIMode(current: only60, candidates: [only60], targetRefreshRate: 144.0) == nil)
}

@Test("DevCleanupService parses only started Homebrew services")
func parseStartedBrewServices() {
    let sample = """
    Name          Status  User  File
    postgresql@16 started mirko ~/Library/LaunchAgents/homebrew.mxcl.postgresql@16.plist
    redis         none    mirko
    mysql         started mirko ~/Library/LaunchAgents/homebrew.mxcl.mysql.plist
    nginx         stopped
    """
    let started = DevCleanupService.parseStartedBrewServices(output: sample)
    #expect(started == ["postgresql@16", "mysql"])
}

@Test("Patching localconfig.vdf for Steam Lite Mode enables SmallMode and low-perf while preserving Friends Chat")
func patchLocalConfigSteamLiteModePreservesFriends() {
    let sampleVDF = """
    "UserLocalConfigStore"
    {
    \t"friends"
    \t{
    \t\t"SignIntoFriends"\t\t"1"
    \t}
    \t"Software"
    \t{
    \t\t"Valve"
    \t\t{
    \t\t\t"Steam"
    \t\t\t{
    \t\t\t\t"SmallMode"\t\t"0"
    \t\t\t\t"apps"
    \t\t\t\t{
    \t\t\t\t\t"570"
    \t\t\t\t\t{
    \t\t\t\t\t\t"OverlayAppEnable"\t\t"0"
    \t\t\t\t\t}
    \t\t\t\t}
    \t\t\t}
    \t\t}
    \t}
    \t"LibraryLowPerfMode"\t\t"0"
    }
    """

    let first = ValveConfigPatcher.patchLocalConfigSteamLiteMode(text: sampleVDF)
    #expect(first.didChange == true)
    #expect(first.updatedText.contains("\t\t\t\t\"SmallMode\"\t\t\"1\""))
    #expect(first.updatedText.contains("\t\"LibraryLowPerfMode\"\t\t\"1\""))
    #expect(first.updatedText.contains("\t\"LibraryLowBandwidthMode\"\t\t\"1\""))
    #expect(first.updatedText.contains("\t\"LibraryDisableCommunityContent\"\t\t\"1\""))
    // Friends Chat & unrelated Dota app keys strictly untouched
    #expect(first.updatedText.contains("\t\t\"SignIntoFriends\"\t\t\"1\""))
    #expect(first.updatedText.contains("\t\t\t\t\t\t\"OverlayAppEnable\"\t\t\"0\""))

    // Second pass is idempotent
    let second = ValveConfigPatcher.patchLocalConfigSteamLiteMode(text: first.updatedText)
    #expect(second.didChange == false)
    #expect(second.updatedText == first.updatedText)
}

@Test("SteamLiteService accurately sums Steam and Steam Helper memory")
func steamLiteProcessInspection() {
    let activePS = """
      79360 /Users/mirko/Library/Application Support/Steam/Steam.AppBundle/Steam/Contents/MacOS/steam_osx
      97296 /Users/mirko/Library/Application Support/Steam/Steam.AppBundle/Steam/Contents/Frameworks/Steam Helper.app/Contents/MacOS/Steam Helper -nocrashdialog
      51968 /Users/mirko/Library/Application Support/Steam/Steam.AppBundle/Steam/Contents/Frameworks/Steam Helper.app/Contents/MacOS/Steam Helper --type=gpu-process
     115600 /Users/mirko/Library/Application Support/Steam/Steam.AppBundle/Steam/Contents/Frameworks/Steam Helper.app/Contents/MacOS/Steam Helper --type=renderer
    """
    let active = SteamLiteService.inspectSteamProcesses(psOutput: activePS)
    #expect(active.steamRunning == true)
    #expect(active.totalMemoryMB == (79360 + 97296 + 51968 + 115600) / 1024)

    let stopped = SteamLiteService.inspectSteamProcesses(psOutput: "  3504 /usr/local/bin/battd\n")
    #expect(stopped.steamRunning == false)
    #expect(stopped.totalMemoryMB == 0)
}

@Test("BackupAndConfigService applies Steam Lite Mode across ALL accounts when Steam is closed")
func steamLiteAppliesAcrossAllAccounts() throws {
    let tmp = FileManager.default.temporaryDirectory
        .appendingPathComponent("DotaOptMultiAcct-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: tmp) }

    let userdata = tmp.appendingPathComponent("userdata", isDirectory: true)
    let backups = tmp.appendingPathComponent("backups", isDirectory: true)

    let sampleVDF = """
    "UserLocalConfigStore"
    {
    \t"friends"
    \t{
    \t\t"SignIntoFriends"\t\t"1"
    \t}
    \t"Software"
    \t{
    \t\t"Valve"
    \t\t{
    \t\t\t"Steam"
    \t\t\t{
    \t\t\t\t"SmallMode"\t\t"0"
    \t\t\t\t"apps"
    \t\t\t\t{
    \t\t\t\t\t"570"
    \t\t\t\t\t{
    \t\t\t\t\t\t"LastPlayed"\t\t"1"
    \t\t\t\t\t}
    \t\t\t\t}
    \t\t\t}
    \t\t}
    \t}
    }
    """

    for acct in ["111111", "222222"] {
        let cfgDir = userdata.appendingPathComponent("\(acct)/570/local/cfg", isDirectory: true)
        let steamCfg = userdata.appendingPathComponent("\(acct)/config", isDirectory: true)
        try FileManager.default.createDirectory(at: cfgDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: steamCfg, withIntermediateDirectories: true)
        try "\"video.cfg\"\n{\n\t\"setting.cpu_level\"\t\t\"2\"\n}\n".write(
            to: cfgDir.appendingPathComponent("video.txt"),
            atomically: true,
            encoding: .utf8
        )
        try sampleVDF.write(
            to: steamCfg.appendingPathComponent("localconfig.vdf"),
            atomically: true,
            encoding: .utf8
        )
    }

    let service = BackupAndConfigService(
        backupRoot: backups,
        locator: SteamAccountLocator(steamUserdataRoot: userdata)
    )
    _ = try service.applyProfile(
        .monitor,
        applyToAllAccounts: false,
        isSteamRunning: false,
        enforce1080p16x9: true,
        enableSteamLiteMode: true
    )

    for acct in ["111111", "222222"] {
        let text = try String(
            contentsOf: userdata.appendingPathComponent("\(acct)/config/localconfig.vdf"),
            encoding: .utf8
        )
        #expect(text.contains("\"SmallMode\"\t\t\"1\""))
        #expect(text.contains("\"LibraryLowPerfMode\"\t\t\"1\""))
        #expect(text.contains("\"SignIntoFriends\"\t\t\"1\""))
    }
}

@Test("Legacy settings default to Steam Lite Mode on and auto-quit Steam off; Battery HUD protected")
func steamLiteSettingsDefaultsAndBatteryProtection() throws {
    let legacyJSON = """
    {"defaultProfile":"monitor","autoLaunchOnOpen":true}
    """
    let decoded = try JSONDecoder().decode(OptimizerSettings.self, from: Data(legacyJSON.utf8))
    #expect(decoded.trimSteamRAMOnLaunch == true)
    #expect(decoded.quitSteamOnDotaExit == false)
    #expect(decoded.lowMemoryModeWhilePlaying == true)
    #expect(AppGuardService.protectionStatus(bundleIdentifier: "com.mirko.battery-hud", name: "Battery").isProtected)
}

@Test("UpdateService compares semantic versions accurately")
func updateServiceVersionComparison() {
    #expect(UpdateService.isNewer(latest: "v1.1.0", current: "1.0.0") == true)
    #expect(UpdateService.isNewer(latest: "1.10.0", current: "1.2.0") == true)
    #expect(UpdateService.isNewer(latest: "1.0.1", current: "1.0.0") == true)
    #expect(UpdateService.isNewer(latest: "v1.1.0", current: "1.1.0") == false)
    #expect(UpdateService.isNewer(latest: "0.9.9", current: "1.0.0") == false)
}

@Test("UpdateService parses GitHub release JSON and prefers universal DMG over zip assets")
func updateServiceParsesReleaseAndPrefersDmg() throws {
    let payload = """
    {
      "tag_name": "v1.2.0",
      "html_url": "https://github.com/mirkomilmukhtorov/dota-optimizer/releases/tag/v1.2.0",
      "assets": [
        {
          "name": "Dota-Optimizer-v1.2.0-macos-universal.dmg.sha256",
          "browser_download_url": "https://example.com/app.dmg.sha256"
        },
        {
          "name": "Dota-Optimizer-v1.2.0-macos-arm64.zip",
          "browser_download_url": "https://example.com/Dota-Optimizer-v1.2.0-macos-arm64.zip"
        },
        {
          "name": "Dota-Optimizer-v1.2.0-macos-universal.dmg",
          "browser_download_url": "https://example.com/Dota-Optimizer-v1.2.0-macos-universal.dmg"
        }
      ]
    }
    """
    let outcome = try UpdateService.parseRelease(data: Data(payload.utf8), currentVersion: "1.1.1")
    #expect(
        outcome == .updateAvailable(
            version: "1.2.0",
            downloadURL: URL(string: "https://example.com/Dota-Optimizer-v1.2.0-macos-universal.dmg")!,
            releaseURL: URL(string: "https://github.com/mirkomilmukhtorov/dota-optimizer/releases/tag/v1.2.0")!
        )
    )

    let sameOutcome = try UpdateService.parseRelease(data: Data(payload.utf8), currentVersion: "1.2.0")
    #expect(sameOutcome == .upToDate(currentVersion: "1.2.0"))
}

@Test("AppGuardService zero-spawn libproc check detects current process and rejects nonexistent processes")
func nativeLibprocProcessDetection() {
    let currentProc = ProcessInfo.processInfo.processName
    #expect(AppGuardService.hasRunningProcess(named: currentProc) == true)
    #expect(AppGuardService.hasRunningProcess(named: "definitely_not_running_dota_opt_xyz") == false)
}

@MainActor
@Test("SessionCoordinator dormant visibility transition clears transient UI collections")
func coordinatorClearsTransientStateWhenHidden() {
    let coordinator = SessionCoordinator()
    coordinator.runningApps = [
        RunningAppInfo(
            bundleIdentifier: "com.example.demo",
            name: "Demo",
            bundleURL: nil,
            isProtected: false,
            protectionReason: nil,
            isHidden: false
        )
    ]
    coordinator.setWindowVisible(false)
    #expect(coordinator.isWindowVisible == false)
    #expect(coordinator.runningApps.isEmpty)
    #expect(coordinator.activeDevProcesses.isEmpty)
}

@Test("Settings-aware video, convar, and refresh rate selectors customize Dota 2 patches accurately")
func customSettingsSelectorsCustomizePatches() throws {
    var settings = OptimizerSettings()
    settings.resolutionPreset = .p900
    settings.displayRefreshOverride = .hz120
    settings.uiFPSCap = .fps30
    settings.cpuEffectLevel = .high
    settings.memoryPoolLevel = .low
    settings.enableFXAA = true
    settings.hideFrontpageVideos = false
    settings.disableRagdollsAndBoneflex = false
    settings.disableJoystickPolling = false

    let videoMap = Dictionary(uniqueKeysWithValues: ThermalProfile.balanced.videoUpdates(using: settings))
    #expect(videoMap["setting.defaultres"] == "1600")
    #expect(videoMap["setting.defaultresheight"] == "900")
    #expect(videoMap["setting.cpu_level"] == "2")
    #expect(videoMap["setting.mem_level"] == "0")
    #expect(videoMap["setting.gpu_mem_level"] == "0")
    #expect(videoMap["setting.r_dota_fxaa"] == "true")

    let convarMap = Dictionary(uniqueKeysWithValues: ThermalProfile.balanced.convarUpdates(using: settings))
    #expect(convarMap["fps_max"] == "75")
    #expect(convarMap["fps_max_ui"] == "30")
    #expect(convarMap["dota_hide_frontpage_video"] == "false")
    #expect(convarMap["cl_ragdoll_limit"] == "20")
    #expect(convarMap["cl_joystick_enabled"] == "true")

    #expect(ThermalProfile.balanced.resolvedDisplayRefreshRate(using: settings) == 120.0)
    settings.displayRefreshOverride = .keep
    #expect(ThermalProfile.monitor144.resolvedDisplayRefreshRate(using: settings) == nil)
    settings.displayRefreshOverride = .auto
    #expect(ThermalProfile.monitor144.resolvedDisplayRefreshRate(using: settings) == 144.0)

    // Native resolution leaves defaultres untouched
    settings.resolutionPreset = .native
    let nativeVideoMap = Dictionary(uniqueKeysWithValues: ThermalProfile.monitor.videoUpdates(using: settings))
    #expect(nativeVideoMap["setting.defaultres"] == nil)

    // Legacy JSON with enforce1080p16x9=false migrates cleanly to .native
    let legacy = Data(#"{"enforce1080p16x9":false}"#.utf8)
    let decoded = try JSONDecoder().decode(OptimizerSettings.self, from: legacy)
    #expect(decoded.resolutionPreset == .native)
    #expect(decoded.effectiveResolutionPreset == .native)
}
