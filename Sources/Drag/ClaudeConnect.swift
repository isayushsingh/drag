import Foundation

/// Connects Claude Code's status line to Drag, the only place Claude's real limits are handed out locally.
/// Only ever runs after the user clicks Connect and confirms (CLAUDE.md: ask before editing settings.json).
///
/// Connect: copies scripts/claude-statusline.sh to Application Support, keeps any status line the user already had
/// (its command goes to next-statusline, which our script still feeds; the whole entry to previous-statusline.json),
/// backs up settings.json, and points `statusLine` at our script. Disconnect puts the old entry back.
enum ClaudeConnect {
    enum State: Equatable {
        case notConnected
        case connected(lastSeen: Date?, ran: Date?) // last limits handed over / last time Claude Code ran the script; nil = never
    }

    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    // vars so a test can point them at a temporary folder
    static var settingsURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
    static var folder = DragFolder.url
    private static var script: URL { folder.appendingPathComponent("claude-statusline.sh") }
    private static var next: URL { folder.appendingPathComponent("next-statusline") }
    private static var previous: URL { folder.appendingPathComponent("previous-statusline.json") }
    private static var status: URL { folder.appendingPathComponent("claude-status.json") }
    private static var ran: URL { folder.appendingPathComponent("statusline-ran") }

    /// Paths with spaces ("Application Support") must be quoted: Claude Code runs the command in a shell.
    private static var command: String { "\"\(script.path)\"" }

    static var state: State {
        guard let line = (try? readSettings())?["statusLine"] as? [String: Any],
              (line["command"] as? String)?.contains(script.path) == true else { return .notConnected }
        let date = { (url: URL) in (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate }
        return .connected(lastSeen: date(status), ran: date(ran))
    }

    /// What Connect will do, for the confirmation alert.
    static var plan: String {
        var text = "Drag will add a status line to \(settingsURL.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")). "
            + "Claude Code hands that status line your plan's limits after each reply, and Drag reads them from there. "
            + "A backup is saved next to the file first. Nothing leaves your Mac."
        if let existing = existingCommand() {
            text += "\n\nYour current status line (\(existing)) keeps working: Drag passes everything on to it, and Disconnect puts it back."
        }
        return text
    }

    static func connect() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let source = bundledScript else { throw Failure("Drag's status line script is missing from the app.") }
        if fm.fileExists(atPath: script.path) { try fm.removeItem(at: script) }
        try fm.copyItem(at: source, to: script)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        var settings = try readSettings() ?? [:]
        if let old = settings["statusLine"] as? [String: Any], (old["command"] as? String)?.contains(script.path) != true {
            try JSONSerialization.data(withJSONObject: old, options: [.prettyPrinted]).write(to: previous, options: .atomic)
            if let oldCommand = old["command"] as? String { try oldCommand.write(to: next, atomically: true, encoding: .utf8) }
        }
        settings["statusLine"] = ["type": "command", "command": command]
        try writeSettings(settings, backup: true)
    }

    static func disconnect() throws {
        guard var settings = try readSettings() else { return }
        if let line = settings["statusLine"] as? [String: Any], (line["command"] as? String)?.contains(script.path) == true {
            if let data = try? Data(contentsOf: previous), let old = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                settings["statusLine"] = old
            } else {
                settings.removeValue(forKey: "statusLine")
            }
            try writeSettings(settings)
        }
        for url in [next, previous] { try? FileManager.default.removeItem(at: url) }
    }

    // MARK: Files

    /// In the app: Contents/Resources. From `swift run`: ./scripts.
    private static var bundledScript: URL? {
        [Bundle.main.resourceURL?.appendingPathComponent("claude-statusline.sh"),
         URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("scripts/claude-statusline.sh")]
            .compactMap { $0 }.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    private static func existingCommand() -> String? {
        guard let line = (try? readSettings())?["statusLine"] as? [String: Any], let cmd = line["command"] as? String,
              !cmd.contains(script.path) else { return nil }
        return cmd
    }

    /// nil when there is no settings file yet. Refuses a file it cannot parse rather than overwrite it.
    private static func readSettings() throws -> [String: Any]? {
        guard let data = try? Data(contentsOf: settingsURL) else { return nil }
        if data.allSatisfy({ $0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x09 }) { return [:] }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Failure("\(settingsURL.path) is not valid JSON, so Drag left it alone. Fix it, or add the status line by hand (see the README).")
        }
        return json
    }

    /// Only Connect backs up: a backup taken at Disconnect would replace the user's original with our version.
    private static func writeSettings(_ settings: [String: Any], backup: Bool = false) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if backup, fm.fileExists(atPath: settingsURL.path) {
            let backup = settingsURL.appendingPathExtension("drag-backup")
            try? fm.removeItem(at: backup)
            try fm.copyItem(at: settingsURL, to: backup)
        }
        let data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: settingsURL, options: .atomic)
    }
}
