import AppKit

@main
enum DragApp {
    @MainActor
    static func main() {
        // `swift run Drag --usage` prints what each cigarette would show, then exits
        if CommandLine.arguments.contains("--usage") {
            let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let usage = UsageReader().read(slots: SlotStore.load(), opens: [:], opensPerPack: 20, length: LengthWindow.current)
            print(String(data: (try? encoder.encode(usage)) ?? Data(), encoding: .utf8) ?? "")
            return
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory) // no Dock icon
        withExtendedLifetime(delegate) { app.run() }
    }
}
