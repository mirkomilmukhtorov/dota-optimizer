import AppKit
import Darwin
import Foundation

public enum DevWorkloadCategory: String, CaseIterable, Codable, Identifiable, Sendable {
    case simulators = "Simulators"
    case unityBlender = "Unity & Blender"
    case devServers = "Dev Servers"
    case mcpServers = "MCP Servers"

    public var id: String { rawValue }
}

public struct DevProcessMatch: Identifiable, Equatable, Sendable {
    public var id: String { "\(pid)-\(category.rawValue)" }
    public let pid: Int32
    public let name: String
    public let category: DevWorkloadCategory
    public let memoryMB: Int

    public init(pid: Int32, name: String, category: DevWorkloadCategory, memoryMB: Int) {
        self.pid = pid
        self.name = name
        self.category = category
        self.memoryMB = memoryMB
    }
}

public struct DevCleanupReport: Equatable, Sendable {
    public let terminatedCount: Int
    public let freedMemoryMB: Int
    public let simulatorsShutdown: Bool
    public let adbStopped: Bool
    public let brewServicesStopped: [String]
    public let categoriesAffected: [DevWorkloadCategory]

    public init(
        terminatedCount: Int,
        freedMemoryMB: Int,
        simulatorsShutdown: Bool,
        adbStopped: Bool,
        brewServicesStopped: [String] = [],
        categoriesAffected: [DevWorkloadCategory]
    ) {
        self.terminatedCount = terminatedCount
        self.freedMemoryMB = freedMemoryMB
        self.simulatorsShutdown = simulatorsShutdown
        self.adbStopped = adbStopped
        self.brewServicesStopped = brewServicesStopped
        self.categoriesAffected = categoriesAffected
    }

    public var totalActions: Int {
        terminatedCount + (simulatorsShutdown ? 1 : 0) + (adbStopped ? 1 : 0) + brewServicesStopped.count
    }

    public var summaryText: String {
        var parts: [String] = []
        if terminatedCount > 0 {
            parts.append("Stopped \(terminatedCount) process\(terminatedCount == 1 ? "" : "es") (~\(freedMemoryMB) MB)")
        }
        if !brewServicesStopped.isEmpty {
            parts.append("Stopped brew: \(brewServicesStopped.joined(separator: ", "))")
        }
        if simulatorsShutdown {
            parts.append("iOS Simulators shut down")
        }
        if adbStopped {
            parts.append("adb server stopped")
        }
        if parts.isEmpty {
            return "Clean"
        }
        return parts.joined(separator: " · ")
    }
}

/// Surgically detects and cleanly stops user-owned dev servers, simulators/emulators,
/// Unity/Blender workers, and standalone MCP servers without touching protected or system processes.
public struct DevCleanupService: Sendable {
    private static let devRuntimes: Set<String> = [
        "node", "bun", "deno", "python", "python3", "python3.11", "python3.12", "python3.13",
        "uv", "uvx", "npx", "pnpm", "yarn", "npm", "ruby", "php", "cargo", "go",
        "esbuild", "vite", "next-server", "hugo", "java", "dotnet", "air", "nodemon"
    ]

    private static let unityBlenderNames: Set<String> = [
        "unity", "unity hub", "unityshadercompiler", "assetimportworker",
        "unitypackagemanager", "vbcscompiler", "il2cpp", "blender"
    ]

    private static let simulatorProcessFragments: [String] = [
        "qemu-system-", "emulator64-", "android-emulator", "launchd_sim"
    ]

    private static let mcpArgMarkers: [String] = [
        "@modelcontextprotocol/",
        "mcp-server",
        "mcp_server",
        "fastmcp",
        "mcp-remote",
        "chrome-devtools-mcp",
        "playwright-mcp",
        "context7-mcp",
        "server-filesystem",
        "server-github",
        "server-postgres",
        "server-memory",
        "server-sequential-thinking",
        "mcp_bridge",
        "/mcp/index.js",
        "/mcp/server.js",
        "/mcp/server.py",
        "mcp.py"
    ]

    private static let devServerArgMarkers: [String] = [
        "next dev",
        "next start",
        "next-server",
        "/next/dist/bin/next",
        "vite",
        "webpack-dev-server",
        "webpack serve",
        "turbopack",
        "react-scripts start",
        "astro dev",
        "nuxt dev",
        "svelte-kit dev",
        "remix vite:dev",
        "parcel ",
        "esbuild --serve",
        "nodemon",
        "tsx watch",
        "ts-node-dev",
        "bun --watch",
        "bun --hot",
        "uvicorn",
        "gunicorn",
        "flask run",
        "manage.py runserver",
        "rails server",
        "rails s",
        "cargo watch",
        "hugo server",
        "jekyll serve",
        "php -s",
        "http.server",
        "live-server",
        "wrangler dev",
        "vercel dev",
        "prisma studio",
        "storybook dev"
    ]

    public init() {}

    /// Pure classifier for a single user-owned process line. Safe to unit-test without spawning or killing anything.
    public static func classifyProcess(
        pid: Int32,
        executableName: String,
        commandLine: String,
        memoryMB: Int,
        ownPID: Int32,
        parentPID: Int32
    ) -> DevProcessMatch? {
        guard pid > 1, pid != ownPID, pid != parentPID else { return nil }

        let execLower = executableName.lowercased()
        let cmdLower = commandLine.lowercased()

        // Hard safety exclusions: macOS system paths, Chromium/Electron browser helpers, and protected gaming/media stack.
        if cmdLower.hasPrefix("/system/") || cmdLower.hasPrefix("/usr/libexec/") || cmdLower.hasPrefix("/sbin/") {
            return nil
        }
        if cmdLower.contains("--type=renderer")
            || cmdLower.contains("--type=utility")
            || cmdLower.contains("--type=gpu-process")
            || cmdLower.contains("--standard-schemes=") {
            return nil
        }
        if AppGuardService.protectionStatus(bundleIdentifier: nil, name: executableName).isProtected {
            return nil
        }
        if cmdLower.contains("spotify")
            || cmdLower.contains("discord")
            || cmdLower.contains("macs fan control")
            || cmdLower.contains("aldente")
            || cmdLower.contains("steam")
            || cmdLower.contains("dota") {
            return nil
        }

        // 1. Unity & Blender workers / editors
        if unityBlenderNames.contains(execLower)
            || cmdLower.contains("/unity.app/")
            || cmdLower.contains("/blender.app/") {
            return DevProcessMatch(pid: pid, name: executableName, category: .unityBlender, memoryMB: memoryMB)
        }

        // 2. Android/iOS emulator/simulator processes
        if execLower == "simulator"
            || simulatorProcessFragments.contains(where: { execLower.contains($0) || cmdLower.contains($0) }) {
            return DevProcessMatch(pid: pid, name: executableName, category: .simulators, memoryMB: memoryMB)
        }

        // 3. Standalone MCP servers (must be a script/runtime binary, never an IDE UI helper)
        let isRuntime = devRuntimes.contains(execLower)
            || execLower.hasPrefix("python3.")
            || execLower.hasPrefix("node")
            || execLower.hasSuffix("-mcp")
            || execLower.hasPrefix("mcp-")
        if isRuntime {
            if execLower.hasSuffix("-mcp") || execLower.hasPrefix("mcp-")
                || mcpArgMarkers.contains(where: { cmdLower.contains($0) }) {
                return DevProcessMatch(pid: pid, name: friendlyProcessLabel(exec: executableName, cmd: commandLine), category: .mcpServers, memoryMB: memoryMB)
            }
        }

        // 4. Local dev servers (Next.js, Vite, Uvicorn, Webpack, Flask, Rails, etc.)
        if isRuntime || execLower == "next" || execLower == "webpack" {
            if devServerArgMarkers.contains(where: { cmdLower.contains($0) }) {
                return DevProcessMatch(pid: pid, name: friendlyProcessLabel(exec: executableName, cmd: commandLine), category: .devServers, memoryMB: memoryMB)
            }
        }

        return nil
    }

    /// Scans current user's running processes (read-only) for active dev servers, simulators, Unity/Blender, and MCP servers.
    public func scanActiveDevProcesses() async -> [DevProcessMatch] {
        let uid = getuid()
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let parentPID = getppid()

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/bin/ps")
                proc.arguments = ["-u", String(uid), "-o", "pid=,rss=,comm=,args="]
                let pipe = Pipe()
                proc.standardOutput = pipe
                proc.standardError = Pipe()

                do {
                    try proc.run()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    proc.waitUntilExit()
                    let text = String(data: data, encoding: .utf8) ?? ""
                    var matches: [DevProcessMatch] = []

                    for line in text.split(separator: "\n") {
                        let trimmed = line.trimmingCharacters(in: .whitespaces)
                        let parts = trimmed.split(maxSplits: 3, omittingEmptySubsequences: true, whereSeparator: { $0.isWhitespace })
                        guard parts.count == 4,
                              let pid = Int32(parts[0]),
                              let rssKB = Int(parts[1]) else {
                            continue
                        }
                        let commPath = String(parts[2])
                        let execName = URL(fileURLWithPath: commPath).lastPathComponent
                        let fullArgs = String(parts[3])
                        let memMB = max(1, rssKB / 1024)

                        if let match = Self.classifyProcess(
                            pid: pid,
                            executableName: execName,
                            commandLine: fullArgs,
                            memoryMB: memMB,
                            ownPID: ownPID,
                            parentPID: parentPID
                        ) {
                            matches.append(match)
                        }
                    }

                    continuation.resume(returning: matches.sorted { $0.memoryMB > $1.memoryMB })
                } catch {
                    continuation.resume(returning: [])
                }
            }
        }
    }

    /// Pure parser for `brew services list` output: returns only service names currently marked `started`.
    public static func parseStartedBrewServices(output: String) -> [String] {
        var started: [String] = []
        for (idx, line) in output.split(separator: "\n").enumerated() {
            if idx == 0 && line.lowercased().hasPrefix("name") { continue }
            let cols = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            guard cols.count >= 2 else { continue }
            if cols[1].lowercased() == "started" {
                started.append(cols[0])
            }
        }
        return started
    }

    /// Cleanly terminates detected user-owned dev servers, MCP servers, Unity/Blender workers,
    /// shuts down booted iOS Simulators, stops `adb` if active, and stops any started Homebrew services.
    public func cleanupActiveDevWorkloads() async -> DevCleanupReport {
        // 1. Gracefully close Unity, Unity Hub, Blender, and Simulator GUI apps first
        await MainActor.run {
            let guiTargets = ["unity", "unity hub", "blender", "simulator"]
            for app in NSWorkspace.shared.runningApplications {
                let name = (app.localizedName ?? "").lowercased()
                let bid = (app.bundleIdentifier ?? "").lowercased()
                if guiTargets.contains(where: { name == $0 || bid.contains("unity3d") || bid.contains("blenderfoundation") || bid == "com.apple.iphonesimulator" }) {
                    _ = app.terminate()
                }
            }
        }

        // 2. Shut down booted iOS Simulators cleanly (only if any device is currently Booted)
        let simShutdown = await shutdownBootedSimulatorsIfAny()

        // 3. Stop adb server cleanly ONLY if an adb daemon is currently running
        let adbStopped = await stopRunningAdbIfActive()

        // 4. Stop any running Homebrew background services (e.g. postgresql@16, redis)
        let stoppedBrew = await stopStartedBrewServices()

        // 5. Send graceful SIGTERM to matched user-owned background dev/MCP/Unity/Blender processes
        let matches = await scanActiveDevProcesses()
        var terminated = 0
        var freedMB = 0
        var categories = Set<DevWorkloadCategory>()

        if simShutdown || adbStopped {
            categories.insert(.simulators)
        }
        if !stoppedBrew.isEmpty {
            categories.insert(.devServers)
        }

        for match in matches {
            if kill(match.pid, SIGTERM) == 0 {
                terminated += 1
                freedMB += match.memoryMB
                categories.insert(match.category)
            }
        }

        return DevCleanupReport(
            terminatedCount: terminated,
            freedMemoryMB: freedMB,
            simulatorsShutdown: simShutdown,
            adbStopped: adbStopped,
            brewServicesStopped: stoppedBrew,
            categoriesAffected: DevWorkloadCategory.allCases.filter { categories.contains($0) }
        )
    }

    // MARK: - Helpers

    private static func friendlyProcessLabel(exec: String, cmd: String) -> String {
        let tokens = cmd.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        for token in tokens.dropFirst() where !token.hasPrefix("-") {
            let base = URL(fileURLWithPath: token).lastPathComponent
            if !base.isEmpty && base != exec {
                return "\(exec) (\(base))"
            }
        }
        return exec
    }

    private func shutdownBootedSimulatorsIfAny() async -> Bool {
        let xcrunPath = "/usr/bin/xcrun"
        guard FileManager.default.isExecutableFile(atPath: xcrunPath) else { return false }

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let check = Process()
                check.executableURL = URL(fileURLWithPath: xcrunPath)
                check.arguments = ["simctl", "list", "devices", "booted"]
                let pipe = Pipe()
                check.standardOutput = pipe
                check.standardError = Pipe()

                do {
                    try check.run()
                    let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                    check.waitUntilExit()
                    guard out.contains("(Booted)") else {
                        continuation.resume(returning: false)
                        return
                    }

                    let stop = Process()
                    stop.executableURL = URL(fileURLWithPath: xcrunPath)
                    stop.arguments = ["simctl", "shutdown", "all"]
                    stop.standardOutput = Pipe()
                    stop.standardError = Pipe()
                    try stop.run()
                    stop.waitUntilExit()
                    continuation.resume(returning: stop.terminationStatus == 0)
                } catch {
                    continuation.resume(returning: false)
                }
            }
        }
    }

    private func stopRunningAdbIfActive() async -> Bool {
        let adbPaths = ["/opt/homebrew/bin/adb", "/usr/local/bin/adb"]
        guard let adbPath = adbPaths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            return false
        }
        let uid = getuid()

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let check = Process()
                check.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
                check.arguments = ["-u", String(uid), "-x", "adb"]
                check.standardOutput = Pipe()
                check.standardError = Pipe()

                do {
                    try check.run()
                    check.waitUntilExit()
                    guard check.terminationStatus == 0 else {
                        continuation.resume(returning: false)
                        return
                    }

                    let killProc = Process()
                    killProc.executableURL = URL(fileURLWithPath: adbPath)
                    killProc.arguments = ["kill-server"]
                    killProc.standardOutput = Pipe()
                    killProc.standardError = Pipe()
                    try killProc.run()
                    killProc.waitUntilExit()
                    continuation.resume(returning: killProc.terminationStatus == 0)
                } catch {
                    continuation.resume(returning: false)
                }
            }
        }
    }

    private func stopStartedBrewServices() async -> [String] {
        let brewPaths = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"]
        guard let brewPath = brewPaths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            return []
        }

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let listProc = Process()
                listProc.executableURL = URL(fileURLWithPath: brewPath)
                listProc.arguments = ["services", "list"]
                let pipe = Pipe()
                listProc.standardOutput = pipe
                listProc.standardError = Pipe()

                do {
                    try listProc.run()
                    let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                    listProc.waitUntilExit()
                    guard listProc.terminationStatus == 0 else {
                        continuation.resume(returning: [])
                        return
                    }

                    let running = Self.parseStartedBrewServices(output: out)
                    var stopped: [String] = []
                    for svc in running {
                        let stopProc = Process()
                        stopProc.executableURL = URL(fileURLWithPath: brewPath)
                        stopProc.arguments = ["services", "stop", svc]
                        stopProc.standardOutput = Pipe()
                        stopProc.standardError = Pipe()
                        try stopProc.run()
                        stopProc.waitUntilExit()
                        if stopProc.terminationStatus == 0 {
                            stopped.append(svc)
                        }
                    }
                    continuation.resume(returning: stopped)
                } catch {
                    continuation.resume(returning: [])
                }
            }
        }
    }
}
