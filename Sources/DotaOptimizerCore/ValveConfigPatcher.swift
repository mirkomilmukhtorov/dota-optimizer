import Foundation

/// Surgical, non-destructive KeyValues patcher for Dota 2 `video.txt`, `machine_convars.vcfg`,
/// and Steam `localconfig.vdf`. Preserves unrelated user keys, ordering, and indentation.
public enum ValveConfigPatcher {

    /// Patches key/value pairs inside a named Valve KeyValues section (e.g. `"convars"` or `"video.cfg"`).
    /// Updates matching keys in-place and inserts missing keys right before the section's closing brace.
    public static func patchKeyValueSection(
        text: String,
        sectionName: String,
        updates: [(String, String)]
    ) -> String {
        guard !updates.isEmpty else { return text }

        let lineEnding = text.contains("\r\n") ? "\r\n" : "\n"
        let hasTrailingNewline = text.hasSuffix("\n")
        var lines = text.replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)

        if hasTrailingNewline, lines.last == "" {
            lines.removeLast()
        }

        guard let (openIdx, closeIdx) = findSectionLineBounds(lines: lines, sectionName: sectionName) else {
            return text
        }

        let keyIndent = inferEntryIndent(lines: lines, openIdx: openIdx, closeIdx: closeIdx)
        var remaining: [(String, String)] = []

        for (key, newValue) in updates {
            var replaced = false
            for idx in (openIdx + 1)..<closeIdx {
                if let replacedLine = replaceKeyValueLine(lines[idx], key: key, newValue: newValue) {
                    lines[idx] = replacedLine
                    replaced = true
                    break
                }
            }
            if !replaced {
                remaining.append((key, newValue))
            }
        }

        if !remaining.isEmpty {
            let newLines = remaining.map { key, val in
                "\(keyIndent)\"\(key)\"\t\t\"\(val)\""
            }
            lines.insert(contentsOf: newLines, at: closeIdx)
        }

        var result = lines.joined(separator: lineEnding)
        if hasTrailingNewline {
            result += lineEnding
        }
        return result
    }

    /// Patches `"machine_convars.vcfg"` inside its `"convars"` block.
    public static func patchMachineConvars(text: String, updates: [(String, String)]) -> String {
        patchKeyValueSection(text: text, sectionName: "convars", updates: updates)
    }

    /// Patches `"video.txt"` inside its `"video.cfg"` block.
    public static func patchVideoConfig(text: String, updates: [(String, String)]) -> String {
        patchKeyValueSection(text: text, sectionName: "video.cfg", updates: updates)
    }

    /// Merges required Steam launch flags (e.g., `-novid`, `-nojoy`) into `localconfig.vdf`
    /// under `"apps" -> "<appId>" -> "LaunchOptions"`, deduplicates flags, and rewrites any
    /// conflicting `+fps_max <N>` to match `targetFPSMax` if provided.
    public static func patchLocalConfigLaunchOptions(
        text: String,
        appId: String = "570",
        requiredFlags: [String],
        targetFPSMax: Int? = nil
    ) -> (updatedText: String, didChange: Bool) {
        guard !requiredFlags.isEmpty || targetFPSMax != nil else { return (text, false) }

        let lineEnding = text.contains("\r\n") ? "\r\n" : "\n"
        let hasTrailingNewline = text.hasSuffix("\n")
        var lines = text.replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)

        if hasTrailingNewline, lines.last == "" {
            lines.removeLast()
        }

        // Locate "apps" block first, then locate "<appId>" inside it.
        guard let (appsOpen, appsClose) = findSectionLineBounds(lines: lines, sectionName: "apps", searchStart: 0, searchEnd: lines.count) else {
            return (text, false)
        }
        guard let (appOpen, appClose) = findSectionLineBounds(lines: lines, sectionName: appId, searchStart: appsOpen + 1, searchEnd: appsClose) else {
            return (text, false)
        }

        let entryIndent = inferEntryIndent(lines: lines, openIdx: appOpen, closeIdx: appClose)

        var existingLineIndex: Int?
        var existingValue = ""

        // Scan only direct child lines of the appId block (depth == 0 inside appOpen..<appClose)
        var depth = 0
        for idx in (appOpen + 1)..<appClose {
            let trimmed = lines[idx].trimmingCharacters(in: .whitespaces)
            if trimmed == "{" {
                depth += 1
                continue
            }
            if trimmed == "}" {
                depth = max(0, depth - 1)
                continue
            }
            if depth == 0, let parsed = parseKeyValueLine(lines[idx]), parsed.key == "LaunchOptions" {
                existingLineIndex = idx
                existingValue = parsed.value
                break
            }
        }

        let mergedValue = mergeLaunchFlags(existing: existingValue, required: requiredFlags, targetFPSMax: targetFPSMax)
        if existingLineIndex != nil, mergedValue == existingValue {
            return (text, false)
        }

        if let idx = existingLineIndex, let replaced = replaceKeyValueLine(lines[idx], key: "LaunchOptions", newValue: mergedValue) {
            lines[idx] = replaced
        } else {
            lines.insert("\(entryIndent)\"LaunchOptions\"\t\t\"\(mergedValue)\"", at: appClose)
        }

        var result = lines.joined(separator: lineEnding)
        if hasTrailingNewline {
            result += lineEnding
        }
        return (result, true)
    }

    /// Patches Steam `localconfig.vdf` to minimize Steam's Chromium webhelper RAM footprint
    /// (`SmallMode = 1`, `LibraryLowPerfMode = 1`, `LibraryLowBandwidthMode = 1`,
    /// `LibraryDisableCommunityContent = 1`) while explicitly preserving `friends -> SignIntoFriends`
    /// so Steam Friends & Chat continues working normally.
    public static func patchLocalConfigSteamLiteMode(text: String) -> (updatedText: String, didChange: Bool) {
        let lineEnding = text.contains("\r\n") ? "\r\n" : "\n"
        let hasTrailingNewline = text.hasSuffix("\n")
        var lines = text.replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)

        if hasTrailingNewline, lines.last == "" {
            lines.removeLast()
        }

        var didChange = false

        // 1. Direct children of "Software" -> "Valve" -> "Steam": SmallMode = 1
        if let (swOpen, swClose) = findSectionLineBounds(lines: lines, sectionName: "Software", searchStart: 0, searchEnd: lines.count),
           let (valveOpen, valveClose) = findSectionLineBounds(lines: lines, sectionName: "Valve", searchStart: swOpen + 1, searchEnd: swClose),
           let (steamOpen, steamClose) = findSectionLineBounds(lines: lines, sectionName: "Steam", searchStart: valveOpen + 1, searchEnd: valveClose)
        {
            if patchDirectChildren(
                lines: &lines,
                openIdx: steamOpen,
                closeIdx: steamClose,
                updates: [("SmallMode", "1")]
            ) {
                didChange = true
            }
        }

        // 2. Direct children of root "UserLocalConfigStore": low-perf, low-bandwidth, disable community bloat
        if let (rootOpen, rootClose) = findSectionLineBounds(lines: lines, sectionName: "UserLocalConfigStore", searchStart: 0, searchEnd: lines.count) {
            if patchDirectChildren(
                lines: &lines,
                openIdx: rootOpen,
                closeIdx: rootClose,
                updates: [
                    ("LibraryLowPerfMode", "1"),
                    ("LibraryLowBandwidthMode", "1"),
                    ("LibraryDisableCommunityContent", "1")
                ]
            ) {
                didChange = true
            }
        }

        guard didChange else {
            return (text, false)
        }

        var result = lines.joined(separator: lineEnding)
        if hasTrailingNewline {
            result += lineEnding
        }
        return (result, true)
    }

    private static func patchDirectChildren(
        lines: inout [String],
        openIdx: Int,
        closeIdx: Int,
        updates: [(String, String)]
    ) -> Bool {
        var didChange = false
        var currentClose = closeIdx
        let indent = inferEntryIndent(lines: lines, openIdx: openIdx, closeIdx: closeIdx)
        var toInsert: [(String, String)] = []

        for (key, newValue) in updates {
            var depth = 0
            var found = false
            for idx in (openIdx + 1)..<currentClose {
                let trimmed = lines[idx].trimmingCharacters(in: .whitespaces)
                if trimmed == "{" { depth += 1; continue }
                if trimmed == "}" { depth = max(0, depth - 1); continue }
                if depth == 0, let parsed = parseKeyValueLine(lines[idx]), parsed.key == key {
                    found = true
                    if parsed.value != newValue,
                       let replaced = replaceKeyValueLine(lines[idx], key: key, newValue: newValue)
                    {
                        lines[idx] = replaced
                        didChange = true
                    }
                    break
                }
            }
            if !found {
                toInsert.append((key, newValue))
            }
        }

        if !toInsert.isEmpty {
            let newLines = toInsert.map { key, val in
                "\(indent)\"\(key)\"\t\t\"\(val)\""
            }
            lines.insert(contentsOf: newLines, at: currentClose)
            currentClose += newLines.count
            didChange = true
        }
        return didChange
    }

    /// Inspects `localconfig.vdf` read-only and returns e.g. `"+fps_max 120"` if Steam's LaunchOptions
    /// contains a `+fps_max` value that differs from `targetFPSMax`.
    public static func detectConflictingFPSLaunchOption(
        text: String,
        appId: String = "570",
        targetFPSMax: Int
    ) -> String? {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
        guard let (appsOpen, appsClose) = findSectionLineBounds(lines: lines, sectionName: "apps", searchStart: 0, searchEnd: lines.count),
              let (appOpen, appClose) = findSectionLineBounds(lines: lines, sectionName: appId, searchStart: appsOpen + 1, searchEnd: appsClose) else {
            return nil
        }
        var depth = 0
        for idx in (appOpen + 1)..<appClose {
            let trimmed = lines[idx].trimmingCharacters(in: .whitespaces)
            if trimmed == "{" { depth += 1; continue }
            if trimmed == "}" { depth = max(0, depth - 1); continue }
            if depth == 0, let parsed = parseKeyValueLine(lines[idx]), parsed.key == "LaunchOptions" {
                let tokens = parsed.value.split(whereSeparator: { $0.isWhitespace }).map(String.init)
                var i = 0
                while i < tokens.count {
                    if tokens[i].lowercased() == "+fps_max", i + 1 < tokens.count {
                        let rawVal = tokens[i + 1]
                        if Int(rawVal) != targetFPSMax {
                            return "+fps_max \(rawVal)"
                        }
                    }
                    i += 1
                }
                return nil
            }
        }
        return nil
    }

    public static func mergeLaunchFlags(existing: String, required: [String], targetFPSMax: Int? = nil) -> String {
        let rawTokens = existing.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        var out: [String] = []
        var seenFlags = Set<String>()

        var i = 0
        while i < rawTokens.count {
            let tok = rawTokens[i]
            let lower = tok.lowercased()

            if lower == "+fps_max", i + 1 < rawTokens.count {
                if let targetFPSMax {
                    if !seenFlags.contains("+fps_max") {
                        out.append("+fps_max")
                        out.append(String(targetFPSMax))
                        seenFlags.insert("+fps_max")
                    }
                } else if !seenFlags.contains("+fps_max") {
                    out.append(tok)
                    out.append(rawTokens[i + 1])
                    seenFlags.insert("+fps_max")
                }
                i += 2
                continue
            }

            if tok.hasPrefix("-") {
                if !seenFlags.contains(lower) {
                    out.append(tok)
                    seenFlags.insert(lower)
                }
            } else {
                out.append(tok)
            }
            i += 1
        }

        for flag in required {
            let lowered = flag.lowercased()
            if !seenFlags.contains(lowered) {
                out.append(flag)
                seenFlags.insert(lowered)
            }
        }
        return out.joined(separator: " ")
    }

    // MARK: - Internal Helpers

    private struct ParsedKeyValue {
        let indent: String
        let key: String
        let separator: String
        let value: String
        let suffix: String
    }

    private static func parseKeyValueLine(_ line: String) -> ParsedKeyValue? {
        let chars = Array(line)
        var i = 0
        while i < chars.count && (chars[i] == " " || chars[i] == "\t") {
            i += 1
        }
        let indent = String(chars[0..<i])
        guard i < chars.count, chars[i] == "\"" else { return nil }
        i += 1
        let keyStart = i
        while i < chars.count && chars[i] != "\"" {
            if chars[i] == "\\" && i + 1 < chars.count { i += 2 } else { i += 1 }
        }
        guard i < chars.count else { return nil }
        let key = String(chars[keyStart..<i])
        i += 1

        let sepStart = i
        while i < chars.count && (chars[i] == " " || chars[i] == "\t") {
            i += 1
        }
        guard i > sepStart, i < chars.count, chars[i] == "\"" else { return nil }
        let separator = String(chars[sepStart..<i])
        i += 1

        let valStart = i
        while i < chars.count && chars[i] != "\"" {
            if chars[i] == "\\" && i + 1 < chars.count { i += 2 } else { i += 1 }
        }
        guard i < chars.count else { return nil }
        let value = String(chars[valStart..<i])
        i += 1
        let suffix = String(chars[i..<chars.count])

        return ParsedKeyValue(indent: indent, key: key, separator: separator, value: value, suffix: suffix)
    }

    private static func replaceKeyValueLine(_ line: String, key: String, newValue: String) -> String? {
        guard let parsed = parseKeyValueLine(line), parsed.key == key else {
            return nil
        }
        return "\(parsed.indent)\"\(parsed.key)\"\(parsed.separator)\"\(newValue)\"\(parsed.suffix)"
    }

    private static func findSectionLineBounds(
        lines: [String],
        sectionName: String,
        searchStart: Int = 0,
        searchEnd: Int? = nil
    ) -> (openIdx: Int, closeIdx: Int)? {
        let end = min(searchEnd ?? lines.count, lines.count)
        let targetHeader = "\"\(sectionName)\""

        var i = max(0, searchStart)
        while i < end {
            let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
            if trimmed == targetHeader {
                // Find the opening "{" line immediately following the header (skipping blank lines)
                var openIdx = i + 1
                while openIdx < end && lines[openIdx].trimmingCharacters(in: .whitespaces).isEmpty {
                    openIdx += 1
                }
                if openIdx < end && lines[openIdx].trimmingCharacters(in: .whitespaces) == "{" {
                    var depth = 0
                    for j in openIdx..<end {
                        let t = lines[j].trimmingCharacters(in: .whitespaces)
                        if t == "{" {
                            depth += 1
                        } else if t == "}" {
                            depth -= 1
                            if depth == 0 {
                                return (openIdx, j)
                            }
                        }
                    }
                }
            }
            i += 1
        }
        return nil
    }

    private static func inferEntryIndent(lines: [String], openIdx: Int, closeIdx: Int) -> String {
        for idx in (openIdx + 1)..<closeIdx {
            if let parsed = parseKeyValueLine(lines[idx]) {
                return parsed.indent
            }
        }
        // Fallback: open brace indentation + one tab
        let openLine = lines[openIdx]
        let prefix = openLine.prefix { $0 == " " || $0 == "\t" }
        return String(prefix) + "\t"
    }
}
