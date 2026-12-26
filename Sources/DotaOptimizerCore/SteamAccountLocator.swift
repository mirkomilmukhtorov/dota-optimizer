import Foundation

public struct SteamAccountLocator: Sendable {
    public let steamUserdataRoot: URL

    public init(steamUserdataRoot: URL? = nil) {
        if let root = steamUserdataRoot {
            self.steamUserdataRoot = root
        } else {
            let home = FileManager.default.homeDirectoryForCurrentUser
            self.steamUserdataRoot = home
                .appendingPathComponent("Library/Application Support/Steam/userdata", isDirectory: true)
        }
    }

    /// Discovers all Steam accounts with a local Dota 2 (`570`) cfg directory,
    /// ordered by most recently modified first.
    public func discoverAccounts() -> [SteamAccountConfig] {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: steamUserdataRoot,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var accounts: [SteamAccountConfig] = []
        for entry in entries {
            let isDir = (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            guard isDir else { continue }

            let cfgDir = entry.appendingPathComponent("570/local/cfg", isDirectory: true)
            let videoURL = cfgDir.appendingPathComponent("video.txt")
            let convarsURL = cfgDir.appendingPathComponent("machine_convars.vcfg")
            let localConfigURL = entry.appendingPathComponent("config/localconfig.vdf")

            guard fm.fileExists(atPath: videoURL.path) || fm.fileExists(atPath: convarsURL.path) else {
                continue
            }

            let videoDate = (try? videoURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let convarsDate = (try? convarsURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let latest = max(videoDate, convarsDate)

            accounts.append(
                SteamAccountConfig(
                    id: entry.lastPathComponent,
                    accountDirectory: entry,
                    videoConfigURL: videoURL,
                    machineConvarsURL: convarsURL,
                    localConfigURL: localConfigURL,
                    lastModified: latest
                )
            )
        }

        return accounts.sorted { $0.lastModified > $1.lastModified }
    }
}
