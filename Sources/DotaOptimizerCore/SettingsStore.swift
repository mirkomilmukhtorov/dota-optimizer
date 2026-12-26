import Foundation

public struct SettingsStore: Sendable {
    public let settingsURL: URL

    public init(settingsURL: URL? = nil) {
        if let url = settingsURL {
            self.settingsURL = url
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
            self.settingsURL = appSupport
                .appendingPathComponent("DotaOptimizer/settings.json")
        }
    }

    public func load() -> OptimizerSettings {
        guard let data = try? Data(contentsOf: settingsURL),
              let decoded = try? JSONDecoder().decode(OptimizerSettings.self, from: data) else {
            return OptimizerSettings()
        }
        return decoded
    }

    public func save(_ settings: OptimizerSettings) {
        let fm = FileManager.default
        let dir = settingsURL.deletingLastPathComponent()
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(settings) {
            try? data.write(to: settingsURL, options: .atomic)
        }
    }
}
