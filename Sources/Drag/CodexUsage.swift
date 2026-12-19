import Foundation

/// Codex writes its own rate limits into ~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl as token_count events.
/// This format is undocumented, so every field is optional here.
final class CodexUsage {
    private let counter = LineCounter()
    private let tokenCounter = LineCounter()
    private let sessions = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions")

    func read(length: LengthWindow) -> Usage {
        let today = Calendar.current.startOfDay(for: Date())
        let recent = Logs.files(under: sessions, since: today.addingTimeInterval(-7 * 86_400))
        let count = counter.count(files: Logs.files(under: sessions, since: today), today: today, matches: { line in
            guard let payload = line["payload"] as? [String: Any], payload["type"] as? String == "user_message",
                  let time = Logs.date(line["timestamp"]) else { return false }
            return time >= today
        }, mustContain: "\"user_message\"")
        // Codex repeats token_count events when only the limits change, so count each running total once.
        let tokens = tokenCounter.sum(files: Logs.files(under: sessions, since: today), today: today, value: { line, seen in
            guard let payload = line["payload"] as? [String: Any], payload["type"] as? String == "token_count",
                  let time = Logs.date(line["timestamp"]), time >= today, let info = payload["info"] as? [String: Any],
                  let running = (info["total_token_usage"] as? [String: Any])?["total_tokens"] as? NSNumber,
                  seen.insert(running.stringValue).inserted else { return 0 }
            return ((info["last_token_usage"] as? [String: Any])?["total_tokens"] as? NSNumber)?.intValue ?? 0
        }, mustContain: "\"token_count\"")

        for file in recent.prefix(5) {
            if let d = UsageText.describe(windows(in: file), length: length) {
                let saved = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                return Usage(id: "codex", left: d.left, detail: d.detail, count: count, unit: "prompts", rings: d.rings, tokens: tokens,
                             age: UsageText.age(of: saved))
            }
        }
        return Usage(id: "codex", left: 1, detail: "No Codex limits found yet", count: count, unit: "prompts", tokens: tokens)
    }

    /// The newest limits are at the end, so read only the last part of the file.
    private func windows(in file: URL) -> [LimitWindow] {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return [] }
        defer { try? handle.close() }
        let end = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: end > 1_000_000 ? end - 1_000_000 : 0)
        guard let data = try? handle.readToEnd() else { return [] }
        let needle = Data("\"rate_limits\"".utf8)
        for line in data.split(separator: 0x0A).reversed() where line.range(of: needle) != nil {
            guard let json = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any],
                  let payload = json["payload"] as? [String: Any],
                  let limits = payload["rate_limits"] as? [String: Any] else { continue }
            let found: [LimitWindow] = ["primary", "secondary"].compactMap { key in
                guard let w = limits[key] as? [String: Any],
                      let used = (w["used_percent"] as? NSNumber)?.doubleValue,
                      let resets = (w["resets_at"] as? NSNumber)?.doubleValue else { return nil }
                let minutes = (w["window_minutes"] as? NSNumber)?.intValue ?? 0
                return LimitWindow(usedPercent: used, resetsAt: Date(timeIntervalSince1970: resets),
                                   name: minutes == 300 ? "5-hour" : minutes == 10_080 ? "weekly" : minutes >= 40_000 ? "monthly" : "limit")
            }
            if !found.isEmpty { return found }
        }
        return []
    }
}
