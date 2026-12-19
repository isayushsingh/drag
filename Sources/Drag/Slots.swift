import AppKit

/// Where a cigarette's length comes from.
enum UsageSource: String, Codable, CaseIterable {
    case auto, claude, codex, opens, none

    var title: String {
        switch self {
        case .auto: return "Auto"
        case .claude: return "Claude limits"
        case .codex: return "Codex limits"
        case .opens: return "Opens today (estimate)"
        case .none: return "None, stays unlit"
        }
    }
}

/// Which limit window sets the length when a tool reports more than one.
enum LengthWindow: String, CaseIterable {
    case session, weekly, tightest

    var title: String {
        switch self {
        case .session: return "Session"
        case .weekly: return "Weekly"
        case .tightest: return "Whichever is tighter"
        }
    }

    static var current: LengthWindow {
        LengthWindow(rawValue: UserDefaults.standard.string(forKey: "lengthWindow") ?? "") ?? .tightest
    }
}

/// One cigarette: any app or website the user put in the pack.
struct Slot: Codable, Equatable {
    var name = ""
    var appPath: String?
    var website: String?
    var usage = UsageSource.auto

    var isEmpty: Bool { appPath == nil && url == nil }

    var url: URL? {
        guard var text = website?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
        if !text.contains("://") { text = "https://" + text }
        return URL(string: text)
    }

    var bundleID: String? { appPath.flatMap { Bundle(url: URL(fileURLWithPath: $0))?.bundleIdentifier } }

    var resolvedUsage: UsageSource {
        if isEmpty { return .none }
        return usage == .auto ? Slot.detect(bundleID: bundleID, url: url) : usage
    }

    /// Claude and Codex report real limits; other AI apps can only be estimated from opens; anything else stays unlit.
    static func detect(bundleID: String?, url: URL?) -> UsageSource {
        let id = bundleID ?? "", host = url?.host ?? "", path = url?.path ?? ""
        if id.hasPrefix("com.anthropic.") || host.hasSuffix("claude.ai") { return .claude }
        if id == "com.openai.codex" || (host.hasSuffix("chatgpt.com") && path.hasPrefix("/codex")) { return .codex }
        let aiApps = ["com.openai.", "ai.perplexity.", "com.google.gemini", "com.microsoft.copilot", "ai.x.grok", "ai.mistral", "com.deepseek"]
        let aiSites = ["chatgpt.com", "gemini.google.com", "perplexity.ai", "copilot.microsoft.com", "grok.com", "chat.mistral.ai", "chat.deepseek.com"]
        if aiApps.contains(where: id.hasPrefix) || aiSites.contains(where: host.hasSuffix) { return .opens }
        return .none
    }

    @MainActor
    func open() {
        if let path = appPath, FileManager.default.fileExists(atPath: path) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: config, completionHandler: nil)
        } else if let url {
            NSWorkspace.shared.open(url)
        } else {
            NSSound.beep()
        }
    }

    @MainActor
    var icon: NSImage {
        if let path = appPath { return NSWorkspace.shared.icon(forFile: path) }
        let symbol = url == nil ? "circle.dashed" : "globe"
        return NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage()
    }

    static func app(at url: URL) -> Slot {
        let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        return Slot(name: name, appPath: url.path)
    }
}

enum SlotStore {
    static let count = 5
    private static let key = "slots"

    static var isSetUp: Bool { UserDefaults.standard.data(forKey: key) != nil }

    static func load() -> [Slot] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let saved = try? JSONDecoder().decode([Slot].self, from: data) else { return suggested() }
        return Array((saved + Array(repeating: Slot(), count: count)).prefix(count))
    }

    static func save(_ slots: [Slot]) {
        if let data = try? JSONEncoder().encode(slots) { UserDefaults.standard.set(data, forKey: key) }
    }

    /// First run: the AI apps found on this Mac, with websites where there is no app.
    static func suggested() -> [Slot] {
        func pick(_ name: String, _ ids: [String], _ site: String) -> Slot {
            for id in ids {
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                    var slot = Slot.app(at: url)
                    slot.name = name
                    return slot
                }
            }
            return Slot(name: name, website: site)
        }
        return [
            pick("Claude", ["com.anthropic.claudefordesktop"], "claude.ai/new"),
            // Since July 2026 the unified ChatGPT app uses Codex's old bundle id; com.openai.chat is ChatGPT Classic.
            pick("ChatGPT", ["com.openai.codex", "com.openai.chat"], "chatgpt.com"),
            pick("Gemini", [], "gemini.google.com/app"),
            pick("Perplexity", ["ai.perplexity.mac", "ai.perplexity.macv3"], "perplexity.ai"),
            Slot(),
        ]
    }
}
