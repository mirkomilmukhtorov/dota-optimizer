import Foundation

public enum UpdatePhase: Equatable, Sendable {
    case hidden
    case checking
    case available(version: String, downloadURL: URL, releaseURL: URL)
    case downloading(version: String, progress: Double)
    case installing(version: String)
    case readyToRelaunch(version: String)
    case upToDate(version: String)
    case error(message: String)

    public var isVisible: Bool {
        self != .hidden
    }
}

public struct GitHubReleasePayload: Decodable, Sendable {
    public struct Asset: Decodable, Equatable, Sendable {
        public let name: String
        public let browserDownloadURL: URL

        public init(name: String, browserDownloadURL: URL) {
            self.name = name
            self.browserDownloadURL = browserDownloadURL
        }

        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
        }
    }

    public let tagName: String
    public let htmlURL: URL
    public let assets: [Asset]

    public init(tagName: String, htmlURL: URL, assets: [Asset]) {
        self.tagName = tagName
        self.htmlURL = htmlURL
        self.assets = assets
    }

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case htmlURL = "html_url"
        case assets
    }
}

public enum ReleaseCheckOutcome: Equatable, Sendable {
    case updateAvailable(version: String, downloadURL: URL, releaseURL: URL)
    case upToDate(currentVersion: String)
}

public enum UpdateService {
    public static let latestReleaseAPI = URL(
        string: "https://api.github.com/repos/mirkomilmukhtorov/dota-optimizer/releases/latest"
    )!

    public static func normalizedVersion(_ tag: String) -> String {
        tag.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
    }

    public static func isNewer(latest: String, current: String) -> Bool {
        let l = normalizedVersion(latest).split(separator: ".").compactMap { Int($0) }
        let c = normalizedVersion(current).split(separator: ".").compactMap { Int($0) }
        let count = max(l.count, c.count)
        for i in 0..<count {
            let lv = i < l.count ? l[i] : 0
            let cv = i < c.count ? c[i] : 0
            if lv != cv { return lv > cv }
        }
        return false
    }

    public static func selectArchiveAsset(
        from assets: [GitHubReleasePayload.Asset]
    ) -> GitHubReleasePayload.Asset? {
        let zips = assets.filter { $0.name.lowercased().hasSuffix(".zip") }
        if let armMac = zips.first(where: {
            let lower = $0.name.lowercased()
            return lower.contains("arm64") && lower.contains("macos")
        }) {
            return armMac
        }
        if let mac = zips.first(where: { $0.name.lowercased().contains("macos") }) {
            return mac
        }
        return zips.first
    }

    public static func parseRelease(data: Data, currentVersion: String) throws -> ReleaseCheckOutcome {
        let release = try JSONDecoder().decode(GitHubReleasePayload.self, from: data)
        let latest = normalizedVersion(release.tagName)
        if isNewer(latest: latest, current: currentVersion),
           let asset = selectArchiveAsset(from: release.assets)
        {
            return .updateAvailable(
                version: latest,
                downloadURL: asset.browserDownloadURL,
                releaseURL: release.htmlURL
            )
        }
        return .upToDate(currentVersion: normalizedVersion(currentVersion))
    }

    public static func downloadWithProgress(
        from url: URL,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        let (bytes, response) = try await URLSession.shared.bytes(from: url)
        let expected = max(1, response.expectedContentLength)
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("dota-optimizer-update-\(UUID().uuidString).zip")
        FileManager.default.createFile(atPath: tmp.path, contents: nil)
        let handle = try FileHandle(forWritingTo: tmp)
        defer { try? handle.close() }

        var chunk = Data()
        chunk.reserveCapacity(32_768)
        var received: Int64 = 0

        for try await byte in bytes {
            chunk.append(byte)
            received += 1
            if chunk.count >= 32_768 {
                try handle.write(contentsOf: chunk)
                chunk.removeAll(keepingCapacity: true)
                onProgress(min(1.0, Double(received) / Double(expected)))
            }
        }
        if !chunk.isEmpty {
            try handle.write(contentsOf: chunk)
            onProgress(1.0)
        }
        return tmp
    }

    public static func extractAndInstallApp(archiveURL: URL, targetAppURL: URL) throws -> Bool {
        let fm = FileManager.default
        let extractDir = fm.temporaryDirectory
            .appendingPathComponent("dota-optimizer-extract-\(UUID().uuidString)", isDirectory: true)
        defer {
            try? fm.removeItem(at: archiveURL)
            try? fm.removeItem(at: extractDir)
        }
        try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)

        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-x", "-k", archiveURL.path, extractDir.path]
        ditto.standardOutput = Pipe()
        ditto.standardError = Pipe()
        try ditto.run()
        ditto.waitUntilExit()
        guard ditto.terminationStatus == 0 else { return false }

        guard let newApp = locateAppBundle(in: extractDir) else { return false }

        // Best-effort clear quarantine on extracted bundle before replacing.
        let xattr = Process()
        xattr.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        xattr.arguments = ["-dr", "com.apple.quarantine", newApp.path]
        xattr.standardOutput = Pipe()
        xattr.standardError = Pipe()
        try? xattr.run()
        xattr.waitUntilExit()

        let parentDir = targetAppURL.deletingLastPathComponent()
        guard fm.isWritableFile(atPath: targetAppURL.path) || fm.isWritableFile(atPath: parentDir.path) else {
            return false
        }

        if fm.fileExists(atPath: targetAppURL.path) {
            _ = try fm.replaceItemAt(targetAppURL, withItemAt: newApp)
        } else {
            try fm.copyItem(at: newApp, to: targetAppURL)
        }
        return true
    }

    private static func locateAppBundle(in root: URL) -> URL? {
        let fm = FileManager.default
        let direct = root.appendingPathComponent("Dota Optimizer.app")
        if fm.fileExists(atPath: direct.path) {
            return direct
        }
        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }
        for case let url as URL in enumerator {
            if url.pathExtension.lowercased() == "app" {
                return url
            }
        }
        return nil
    }
}
