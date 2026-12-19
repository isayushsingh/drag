import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

/// "Fill your pack": the five apps and what sets their length. Shown on first run and from the menu.
/// This is an ordinary window that takes focus while open; the pack itself never does.
@MainActor
final class SetupWindow {
    var onDone: (([Slot], LengthWindow) -> Void)?
    private var window: NSWindow?

    func show(slots: [Slot], length: LengthWindow) {
        let view = SetupView(slots: slots, length: length) { [weak self] slots, length in
            self?.onDone?(slots, length)
            self?.window?.close()
        }
        let window = self.window ?? NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Drag"
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: view)
        window.center()
        self.window = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}

private struct SetupView: View {
    @State var slots: [Slot]
    @State var length: LengthWindow
    let done: ([Slot], LengthWindow) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Fill your pack").font(.system(size: 26, weight: .bold, design: .serif))
                Text("Five cigarettes, five apps. Click one to open it. AI apps burn down as you use them.")
                    .foregroundStyle(.secondary)
            }
            VStack(spacing: 8) {
                ForEach(slots.indices, id: \.self) { i in SlotRow(number: i + 1, slot: $slots[i]) }
            }
            Divider()
            UsageSources()
            Divider()
            HStack {
                Text("Length follows")
                Picker("", selection: $length) {
                    ForEach(LengthWindow.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 320)
                Text("limit").foregroundStyle(.secondary)
            }
            Text("Claude and Codex report their real limits. Other AI apps keep no usage on your Mac, so they burn by how often you opened them from Drag, marked as an estimate.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Done") { done(slots, length) }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 740)
    }
}

/// Where real limits come from, and the one-click Claude connection.
private struct UsageSources: View {
    @State private var claude = ClaudeConnect.state
    @State private var codexFound = UsageSources.hasCodexSessions()
    private let tick = Timer.publish(every: 5, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Real limits").font(.headline)
            row(name: "Claude", ok: claude != .notConnected, detail: claudeText) {
                if claude == .notConnected { Button("Connect…", action: connect) } else { Button("Disconnect", action: disconnect) }
            }
            row(name: "Codex", ok: codexFound,
                detail: codexFound ? "Found in your Codex sessions. Nothing to set up."
                                   : "No Codex sessions in the last 7 days. Limits appear after you use Codex.") { EmptyView() }
        }
        .onReceive(tick) { _ in claude = ClaudeConnect.state; codexFound = UsageSources.hasCodexSessions() }
    }

    private var claudeText: String {
        switch claude {
        case .notConnected: return "Not connected. Claude Code shares your plan's limits through its status line."
        case .connected(nil, nil):
            return "Connected, but Claude Code has not run it yet. Status lines run in Claude Code in a terminal; IDE extensions may not run them."
        case .connected(nil, _?):
            return "Connected. Limits arrive after your next Claude Code reply (Pro, Max and Ultra plans)."
        case .connected(let seen?, _):
            return "Connected, limits updated \(RelativeDateTimeFormatter().localizedString(for: seen, relativeTo: Date()))."
        }
    }

    private func row<Action: View>(name: String, ok: Bool, detail: String, @ViewBuilder action: () -> Action) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: ok ? "checkmark.circle.fill" : "circle.dashed").foregroundStyle(ok ? .green : .secondary)
            Text(name).fontWeight(.semibold).frame(width: 56, alignment: .leading)
            Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer()
            action()
        }
    }

    private func connect() {
        let alert = NSAlert()
        alert.messageText = "Connect Claude Code to Drag?"
        alert.informativeText = ClaudeConnect.plan
        alert.addButton(withTitle: "Connect")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        run(ClaudeConnect.connect)
    }

    private func disconnect() { run(ClaudeConnect.disconnect) }

    private func run(_ action: () throws -> Void) {
        do { try action() } catch { NSAlert(error: error).runModal() }
        claude = ClaudeConnect.state
    }

    private static func hasCodexSessions() -> Bool {
        let sessions = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions")
        return !Logs.files(under: sessions, since: Date().addingTimeInterval(-7 * 86_400)).isEmpty
    }
}

private struct SlotRow: View {
    let number: Int
    @Binding var slot: Slot

    private var appLabel: String {
        guard let path = slot.appPath else { return "Choose App…" }
        return FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: "")
    }

    private var website: Binding<String> {
        Binding(get: { slot.website ?? "" }, set: { text in
            slot.website = text
            if !text.isEmpty { slot.appPath = nil }
        })
    }

    var body: some View {
        HStack(spacing: 10) {
            Text("\(number)").monospacedDigit().foregroundStyle(.secondary).frame(width: 12)
            Image(nsImage: slot.icon).resizable().frame(width: 26, height: 26)
            TextField("Name on the cigarette", text: $slot.name).frame(width: 130)
            Button(appLabel, action: choose).frame(width: 130)
            TextField("or a website", text: website).frame(width: 150)
            Picker("", selection: $slot.usage) {
                ForEach(UsageSource.allCases, id: \.self) { source in
                    Text(source == .auto ? "Auto: \(Slot.detect(bundleID: slot.bundleID, url: slot.url).title)" : source.title).tag(source)
                }
            }
            .labelsHidden().frame(width: 190)
            Button { slot = Slot() } label: { Image(systemName: "xmark.circle.fill") }
                .buttonStyle(.borderless).foregroundStyle(.secondary).help("Empty this cigarette")
                .opacity(slot.isEmpty ? 0 : 1)
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Put in Pack"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let picked = Slot.app(at: url)
        let oldAuto = slot.appPath.map { FileManager.default.displayName(atPath: $0).replacingOccurrences(of: ".app", with: "") }
        if slot.name.isEmpty || slot.name == oldAuto { slot.name = picked.name }
        slot.appPath = picked.appPath
        slot.website = nil
    }
}
