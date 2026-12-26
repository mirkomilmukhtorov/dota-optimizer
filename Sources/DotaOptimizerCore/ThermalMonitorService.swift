import AppKit
import CoreGraphics
import Darwin
import Foundation
import IOKit.ps

public struct ThermalMonitorService: Sendable {
    private let appGuard = AppGuardService()

    public init() {}

    public func captureSnapshot(includeTopProcesses: Bool) async -> ThermalSnapshot {
        let (severity, desc) = readThermalState()
        let (usedGB, totalGB) = readMemoryUsageGB()
        let (swapUsedGB, swapTotalGB) = readSwapUsageGB()
        let diskFreeGB = readFreeDiskGB()
        let isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        let battery = readBatteryState()
        let isClamshell = detectClamshellMode()

        let uiState = await MainActor.run { () -> (String, Bool, Bool, Bool, Bool, Bool) in
            let display = describeMainDisplay()
            let macsFan = appGuard.isAppRunning(bundleID: AppGuardService.macsFanControlBundleID, fallbackName: "Macs Fan Control")
            let alDente = appGuard.isAppRunning(bundleID: "com.apphousekitchen.aldente-pro", fallbackName: "AlDente")
            let spotify = appGuard.isAppRunning(bundleID: AppGuardService.spotifyBundleID, fallbackName: "Spotify")
            let discord = appGuard.isAppRunning(bundleID: AppGuardService.discordBundleID, fallbackName: "Discord")
            let steam = appGuard.isAppRunning(bundleID: AppGuardService.steamBundleID, fallbackName: "Steam")
            return (display, macsFan, alDente, spotify, discord, steam)
        }

        let dotaRunning = await appGuard.isDotaRunning()
        let topProcs = includeTopProcesses ? await readTopCPUProcesses(limit: 5) : []

        return ThermalSnapshot(
            severity: severity,
            thermalDescription: desc,
            memoryUsedGB: usedGB,
            memoryTotalGB: totalGB,
            swapUsedGB: swapUsedGB,
            swapTotalGB: swapTotalGB,
            diskFreeGB: diskFreeGB,
            isLowPowerMode: isLowPower,
            isClamshellMode: isClamshell,
            displaySummary: uiState.0,
            batteryPercent: battery.percent,
            isOnACPower: battery.onAC,
            isActivelyCharging: battery.activelyCharging,
            macsFanControlRunning: uiState.1,
            alDenteRunning: uiState.2,
            spotifyRunning: uiState.3,
            discordRunning: uiState.4,
            dotaRunning: dotaRunning,
            steamRunning: uiState.5,
            topProcesses: topProcs,
            capturedAt: .now
        )
    }

    public func hardwareSummary() -> String {
        let totalGB = Int((Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824.0).rounded())
        var size = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        var brand = "Apple Silicon"
        if size > 0 {
            var buf = [CChar](repeating: 0, count: size)
            if sysctlbyname("machdep.cpu.brand_string", &buf, &size, nil, 0) == 0 {
                brand = String(decoding: buf.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }, as: UTF8.self)
                    .replacingOccurrences(of: "Apple ", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return "\(brand) · \(totalGB) GB"
    }

    private func readThermalState() -> (ThermalSeverity, String) {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal:
            return (.cool, "Nominal thermal headroom")
        case .fair:
            return (.warm, "Warm · fans ramping smoothly")
        case .serious:
            return (.hot, "High heat · consider Cool 60 FPS or open lid")
        case .critical:
            return (.critical, "Thermal throttling active · cool down recommended")
        @unknown default:
            return (.cool, "Thermal state nominal")
        }
    }

    private func readMemoryUsageGB() -> (usedGB: Double, totalGB: Double) {
        let totalBytes = Double(ProcessInfo.processInfo.physicalMemory)
        let totalGB = totalBytes / 1_073_741_824.0

        var vmStats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let hostPort = mach_host_self()

        let result = withUnsafeMutablePointer(to: &vmStats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(hostPort, HOST_VM_INFO64, intPtr, &count)
            }
        }

        guard result == KERN_SUCCESS else {
            return (0, totalGB)
        }

        var pageSize: vm_size_t = 0
        host_page_size(hostPort, &pageSize)
        let pSize = Double(pageSize)

        let active = Double(vmStats.active_count) * pSize
        let wired = Double(vmStats.wire_count) * pSize
        let compressed = Double(vmStats.compressor_page_count) * pSize
        let usedGB = (active + wired + compressed) / 1_073_741_824.0
        return (min(totalGB, max(0, usedGB)), totalGB)
    }

    private func readSwapUsageGB() -> (usedGB: Double, totalGB: Double) {
        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 else {
            return (0, 0)
        }
        let used = Double(swap.xsu_used) / 1_073_741_824.0
        let total = Double(swap.xsu_total) / 1_073_741_824.0
        return (max(0, used), max(0, total))
    }

    private func readFreeDiskGB() -> Double {
        let rootURL = URL(fileURLWithPath: "/")
        if let vals = try? rootURL.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let bytes = vals.volumeAvailableCapacityForImportantUsage {
            return Double(bytes) / 1_073_741_824.0
        }
        return 0
    }

    private func detectClamshellMode() -> Bool {
        var displayCount: UInt32 = 0
        var activeDisplays = [CGDirectDisplayID](repeating: 0, count: 16)
        guard CGGetOnlineDisplayList(16, &activeDisplays, &displayCount) == .success, displayCount > 0 else {
            return false
        }
        let online = activeDisplays.prefix(Int(displayCount))
        let hasBuiltinOnline = online.contains { CGDisplayIsBuiltin($0) != 0 }
        // On a MacBook (battery present), having external display(s) online with no built-in display indicates clamshell.
        let hasBattery = readBatteryState().percent != nil
        return hasBattery && !hasBuiltinOnline
    }

    @MainActor
    private func describeMainDisplay() -> String {
        guard let screen = NSScreen.main else { return "Display active" }
        let logicalW = Int(screen.frame.width.rounded())
        let logicalH = Int(screen.frame.height.rounded())
        let scale = screen.backingScaleFactor
        let hz = screen.maximumFramesPerSecond
        let hiDPI = scale > 1.01 ? "HiDPI" : "1x"
        return "\(logicalW)×\(logicalH) \(hiDPI) @ \(hz) Hz"
    }

    private func readBatteryState() -> (percent: Int?, onAC: Bool, activelyCharging: Bool) {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef],
              !list.isEmpty else {
            return (nil, true, false)
        }

        for ps in list {
            guard let desc = IOPSGetPowerSourceDescription(snapshot, ps)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            let current = desc[kIOPSCurrentCapacityKey] as? Int
            let maxCap = desc[kIOPSMaxCapacityKey] as? Int
            let powerSource = desc[kIOPSPowerSourceStateKey] as? String
            let isCharging = (desc[kIOPSIsChargingKey] as? Bool) ?? false

            var pct: Int?
            if let c = current, let m = maxCap, m > 0 {
                pct = Int((Double(c) / Double(m) * 100.0).rounded())
            }
            let onAC = (powerSource == kIOPSACPowerValue)
            return (pct, onAC, isCharging)
        }
        return (nil, true, false)
    }

    private func readTopCPUProcesses(limit: Int) async -> [ProcessCPUInfo] {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/bin/ps")
                proc.arguments = ["-Ao", "pid=,pcpu=,rss=,comm=", "-r"]
                let pipe = Pipe()
                proc.standardOutput = pipe
                proc.standardError = Pipe()

                do {
                    try proc.run()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    proc.waitUntilExit()
                    let text = String(data: data, encoding: .utf8) ?? ""
                    var items: [ProcessCPUInfo] = []

                    for line in text.split(separator: "\n") {
                        let trimmed = line.trimmingCharacters(in: .whitespaces)
                        let parts = trimmed.split(maxSplits: 3, omittingEmptySubsequences: true, whereSeparator: { $0.isWhitespace })
                        guard parts.count == 4,
                              let pid = Int32(parts[0]),
                              let cpu = Double(parts[1]),
                              let rssKB = Int(parts[2]) else {
                            continue
                        }
                        let fullComm = String(parts[3])
                        let shortName = URL(fileURLWithPath: fullComm).lastPathComponent
                        if shortName == "ps" || shortName == "DotaOptimizer" { continue }
                        let memMB = max(1, rssKB / 1024)
                        items.append(ProcessCPUInfo(pid: pid, name: shortName, cpuPercent: cpu, memoryMB: memMB))
                        if items.count >= limit { break }
                    }
                    continuation.resume(returning: items)
                } catch {
                    continuation.resume(returning: [])
                }
            }
        }
    }
}
