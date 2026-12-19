import Foundation

/// What one cigarette shows. Encoded straight into drag.setUsage().
struct Usage: Codable {
    var id: String
    var left: Double    // 1 = full length, 0 = burnt out
    var detail: String  // text in the pill
    var count: Int
    var unit: String    // "prompts" when read from logs, "opens" when Drag only knows launches
    var rings: [Ring] = [] // shown when the cigarette is drawn out; empty means no data
    var tokens: Int? = nil // tokens today, from the tool's own logs; nil when unknown
    var lit = true         // false for plain apps: full length, no ember
    var age: String? = nil // "as of 2 hr. ago" when the limits are old; nil when fresh
}

/// One usage ring: how much of a window is used, and when it resets.
struct Ring: Codable {
    var label: String   // "Session", "Weekly", "Today"
    var used: Double    // 0...1
    var sub: String     // "in 1h", "Thu", "estimate"
}

/// One rate-limit window as reported by the tool itself.
struct LimitWindow {
    var usedPercent: Double
    var resetsAt: Date
    var name: String // "5-hour", "weekly", "monthly" or "limit"
}

enum UsageText {
    /// `length` picks the window that sets the cigarette's length; when it is missing, the tightest one does.
    static func describe(_ windows: [LimitWindow], length: LengthWindow, now: Date = Date()) -> (left: Double, detail: String, rings: [Ring])? {
        guard !windows.isEmpty else { return nil }
        let active = windows.filter { $0.resetsAt > now }
        let rings = windows.sorted { $0.resetsAt < $1.resetsAt }.map { w in
            w.resetsAt > now ? Ring(label: label(w.name), used: max(0, min(1, w.usedPercent / 100)), sub: until(w.resetsAt, now: now))
                             : Ring(label: label(w.name), used: 0, sub: "reset")
        }
        // The tightest window is the one that will stop you.
        guard let tightest = active.max(by: { $0.usedPercent < $1.usedPercent }) else { return (1, "Limit has reset", rings) }
        let wanted: [String] = length == .session ? ["5-hour"] : length == .weekly ? ["weekly", "monthly"] : []
        let tight = active.first { wanted.contains($0.name) } ?? tightest
        let left = max(0, min(1, 1 - tight.usedPercent / 100))
        let clock = DateFormatter()
        clock.setLocalizedDateFormatFromTemplate(Calendar.current.isDate(tight.resetsAt, inSameDayAs: now) ? "jmm" : "EEEjmm")
        let state = left <= 0 ? "Burnt out" : "\(Int((left * 100).rounded()))% left"
        return (left, "\(state), \(tight.name) resets \(clock.string(from: tight.resetsAt))", rings)
    }

    private static func label(_ name: String) -> String {
        switch name { case "5-hour": return "Session"; case "weekly": return "Weekly"; case "monthly": return "Monthly"; default: return "Limit" }
    }

    /// "in 40m", "in 3h" within a day, else the weekday.
    private static func until(_ date: Date, now: Date) -> String {
        let s = date.timeIntervalSince(now)
        if s < 3600 { return "in \(max(1, Int((s / 60).rounded(.up))))m" }
        if s < 86_400 { return "in \(Int((s / 3600).rounded()))h" }
        let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate("EEE")
        return f.string(from: date)
    }
}

extension UsageText {
    /// Limits only update while the tool runs, so say how old they are once that matters.
    static func age(of date: Date?, now: Date = Date()) -> String? {
        guard let date, now.timeIntervalSince(date) > 15 * 60 else { return nil }
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .abbreviated
        return "as of " + f.localizedString(for: date, relativeTo: now)
    }
}

/// For recording a preview (`open Drag.app --args --demo`): believable numbers, not real ones. Claude is always nearly
/// burnt out; every other filled slot burns at a random length each launch, plain apps included, for the video.
enum DemoUsage {
    static func make(for slots: [Slot]) -> [Usage] {
        slots.enumerated().map { i, slot in
            let id = String(i)
            switch slot.resolvedUsage {
            case .claude:
                return Usage(id: id, left: 0.1, detail: "", count: 212, unit: "prompts",
                             rings: [Ring(label: "Session", used: 0.9, sub: "in 47m"), Ring(label: "Weekly", used: 0.71, sub: "Thu")],
                             tokens: 48_213_904)
            case .codex:
                let used = Double.random(in: 0.2...0.45)
                return Usage(id: id, left: 1 - used, detail: "", count: 64, unit: "prompts",
                             rings: [Ring(label: "Session", used: used, sub: "in 2h"), Ring(label: "Weekly", used: used * 0.6, sub: "Mon")],
                             tokens: Int.random(in: 2_000_000...9_000_000))
            case .opens:
                let n = Int.random(in: 1...9), used = Double(n) / 20
                return Usage(id: id, left: 1 - used, detail: "\(n) opens today (estimate)", count: n, unit: "opens",
                             rings: [Ring(label: "Today", used: used, sub: "estimate")])
            case .auto, .none:
                if slot.isEmpty {
                    var u = Usage(id: id, left: 1, detail: "", count: 0, unit: "opens")
                    u.lit = false
                    return u
                }
                let n = Int.random(in: 1...9), used = Double(n) / 20
                return Usage(id: id, left: 1 - used, detail: "\(n) opens today", count: n, unit: "opens")
            }
        }
    }
}

enum DragFolder {
    static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Drag", isDirectory: true)
}

/// Reads usage off the main thread. Everything stays on this Mac: no network, no credentials.
/// Used only on AppDelegate's serial usage queue.
final class UsageReader: @unchecked Sendable {
    private let claude = ClaudeUsage()
    private let codex = CodexUsage()

    /// One entry per slot, with the slot's index as id.
    func read(slots: [Slot], opens: [String: Int], opensPerPack: Int, length: LengthWindow) -> [Usage] {
        var claudeNow: Usage?, codexNow: Usage? // read each source once, however many slots use it
        return slots.enumerated().map { i, slot in
            let id = String(i)
            var u: Usage
            switch slot.resolvedUsage {
            case .claude:
                u = claudeNow ?? claude.read(length: length); claudeNow = u
            case .codex:
                u = codexNow ?? codex.read(length: length); codexNow = u
            case .opens:
                let n = opens[id] ?? 0, used = min(1, Double(n) / Double(max(1, opensPerPack)))
                u = Usage(id: id, left: 1 - used,
                          detail: n == 0 ? "Not opened today (estimate)" : "\(n) \(n == 1 ? "open" : "opens") today (estimate)",
                          count: n, unit: "opens", rings: [Ring(label: "Today", used: used, sub: "estimate")])
            case .auto, .none:
                u = Usage(id: id, left: 1, detail: "", count: opens[id] ?? 0, unit: "opens")
                u.lit = false
            }
            u.id = id
            return u
        }
    }
}

/// Adds up a value over the lines of each log file, re-reading a file only when it has changed.
/// Use one instance per kind of total: the cache is keyed by file.
final class LineCounter {
    private struct Entry { var modified: Date; var size: Int; var total: Int }
    private var cache: [String: Entry] = [:]
    private var day = Date.distantPast

    func count(files: [URL], today: Date, matches: @escaping ([String: Any]) -> Bool, mustContain: String) -> Int {
        sum(files: files, today: today, value: { line, _ in matches(line) ? 1 : 0 }, mustContain: mustContain)
    }

    /// `seen` starts empty for each file, for skipping lines the log repeats.
    func sum(files: [URL], today: Date, value: ([String: Any], inout Set<String>) -> Int, mustContain: String) -> Int {
        if day != today { cache = [:]; day = today }
        let needle = Data(mustContain.utf8)
        return files.reduce(0) { total, url in
            guard let info = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
                  let modified = info.contentModificationDate, let size = info.fileSize else { return total }
            if let hit = cache[url.path], hit.modified == modified, hit.size == size { return total + hit.total }
            guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return total }
            var n = 0, seen = Set<String>()
            for line in data.split(separator: 0x0A) where line.range(of: needle) != nil {
                if let json = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any] { n += value(json, &seen) }
            }
            cache[url.path] = Entry(modified: modified, size: size, total: n)
            return total + n
        }
    }
}

enum Logs {
    private static let fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let plain = ISO8601DateFormatter()

    static func date(_ value: Any?) -> Date? {
        guard let text = value as? String else { return nil }
        return fractional.date(from: text) ?? plain.date(from: text)
    }

    /// .jsonl files under a folder changed since a date, newest first.
    static func files(under root: URL, since: Date) -> [URL] {
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        guard let walk = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { return [] }
        var found: [(URL, Date)] = []
        for case let url as URL in walk where url.pathExtension == "jsonl" {
            if let m = try? url.resourceValues(forKeys: Set(keys)).contentModificationDate, m >= since { found.append((url, m)) }
        }
        return found.sorted { $0.1 > $1.1 }.map { $0.0 }
    }
}
