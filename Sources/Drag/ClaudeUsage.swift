import Foundation

/// Limits: Claude Code hands its status line the real rate limits; scripts/claude-statusline.sh saves
/// that JSON to claude-status.json. The session logs do not contain limits, so they only give the count.
final class ClaudeUsage {
    private let counter = LineCounter()
    private let tokenCounter = LineCounter()
    private let statusFile = DragFolder.url.appendingPathComponent("claude-status.json")
    private let projects = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")

    func read(length: LengthWindow) -> Usage {
        let count = promptsToday(), tokens = tokensToday()
        if let d = UsageText.describe(windows(), length: length) {
            let saved = (try? statusFile.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            return Usage(id: "claude", left: d.left, detail: d.detail, count: count, unit: "prompts", rings: d.rings, tokens: tokens,
                         age: UsageText.age(of: saved))
        }
        let detail = count > 0 ? "\(count) prompts today, limits not connected" : "Limits not connected, see Choose apps…"
        return Usage(id: "claude", left: 1, detail: detail, count: count, unit: "prompts", tokens: tokens)
    }

    private func windows() -> [LimitWindow] {
        guard let data = try? Data(contentsOf: statusFile),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let limits = json["rate_limits"] as? [String: Any] else { return [] }
        return [("five_hour", "5-hour"), ("seven_day", "weekly")].compactMap { key, name in
            guard let w = limits[key] as? [String: Any],
                  let used = (w["used_percentage"] as? NSNumber)?.doubleValue,
                  let resets = (w["resets_at"] as? NSNumber)?.doubleValue else { return nil }
            return LimitWindow(usedPercent: used, resetsAt: Date(timeIntervalSince1970: resets), name: name)
        }
    }

    /// Every token the API processed for you today, cache reads included. Claude Code writes one line per
    /// content block, each repeating the reply's usage, so each message id counts once.
    private func tokensToday() -> Int {
        let today = Calendar.current.startOfDay(for: Date())
        return tokenCounter.sum(files: Logs.files(under: projects, since: today), today: today, value: { line, seen in
            guard line["type"] as? String == "assistant", let time = Logs.date(line["timestamp"]), time >= today,
                  let message = line["message"] as? [String: Any], let usage = message["usage"] as? [String: Any],
                  let id = message["id"] as? String, seen.insert(id).inserted else { return 0 }
            return ["input_tokens", "output_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"]
                .reduce(0) { $0 + ((usage[$1] as? NSNumber)?.intValue ?? 0) }
        }, mustContain: "\"usage\"")
    }

    private func promptsToday() -> Int {
        let today = Calendar.current.startOfDay(for: Date())
        return counter.count(files: Logs.files(under: projects, since: today), today: today, matches: { line in
            guard line["type"] as? String == "user", line["isMeta"] as? Bool != true, line["isSidechain"] as? Bool != true,
                  let time = Logs.date(line["timestamp"]), time >= today,
                  let message = line["message"] as? [String: Any] else { return false }
            if let text = message["content"] as? String { return !text.hasPrefix("<") } // skip slash-command wrappers
            let parts = message["content"] as? [[String: Any]] ?? []
            return !parts.isEmpty && !parts.contains { $0["type"] as? String == "tool_result" }
        }, mustContain: "\"user\"")
    }
}
