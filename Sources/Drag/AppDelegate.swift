import AppKit
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var pack: PackController!
    private var status: NSStatusItem!
    private var hotKey: HotKey?
    private let reader = UsageReader()
    private let queue = DispatchQueue(label: "drag.usage", qos: .utility)
    private let defaults = UserDefaults.standard
    private let setup = SetupWindow()
    private var slots = SlotStore.load()
    /// `--demo`: made-up usage for recording a preview, picked once per launch. Never used otherwise.
    private let isDemo = CommandLine.arguments.contains("--demo")
    private lazy var demo: [Usage]? = isDemo ? DemoUsage.make(for: slots) : nil

    func applicationDidFinishLaunching(_ notification: Notification) {
        defaults.register(defaults: ["keepOpen": true])
        pack = PackController()
        pack.makeMenu = { [weak self] in self?.buildMenu() ?? NSMenu() }
        pack.onOpen = { [weak self] id in self?.open(slot: id) }
        pack.setApps(slots, allLit: isDemo)
        pack.setKeepOpen(defaults.bool(forKey: "keepOpen"))
        if isDemo { pack.setSmokeAlways(true) }
        pack.show()

        setup.onDone = { [weak self] slots, length in self?.apply(slots: slots, length: length) }
        // Development: `Drag --snapshot out.png [--js "drag.pointer(120,90)"]` saves what the panel shows, then quits.
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            let js = args.firstIndex(of: "--js").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
            refresh()
            snapshot(js: js, path: args[i + 1])
            return
        }
        if !SlotStore.isSetUp {
            SlotStore.save(slots) // closing the window keeps these suggestions
            showSetup()
        }

        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "flame", accessibilityDescription: "Drag")
        let menu = NSMenu()
        menu.delegate = self
        status.menu = menu

        hotKey = HotKey()
        NotificationCenter.default.addObserver(self, selector: #selector(togglePack), name: HotKey.pressed, object: nil)
        Timer.scheduledTimer(timeInterval: 20, target: self, selector: #selector(refresh), userInfo: nil, repeats: true).tolerance = 5
        refresh()
    }

    private func snapshot(js: String?, path: String) {
        guard pack.isReady else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.snapshot(js: js, path: path) }
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.pack.snapshot(after: js, to: URL(fileURLWithPath: path)) { NSApp.terminate(nil) }
        }
    }

    // MARK: Usage

    @objc private func refresh() {
        let opens = opensToday()
        let perPack = defaults.object(forKey: "opensPerPack") as? Int ?? 20
        let reader = self.reader, slots = self.slots, length = LengthWindow.current
        if let demo = demo { pack.setUsage(demo); return }
        queue.async {
            let usage = reader.read(slots: slots, opens: opens, opensPerPack: perPack, length: length)
            DispatchQueue.main.async { [weak self] in self?.pack.setUsage(usage) }
        }
    }

    private var todayKey: String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }

    private func opensToday() -> [String: Int] {
        guard defaults.string(forKey: "opensDay") == todayKey else { return [:] }
        return defaults.dictionary(forKey: "opens") as? [String: Int] ?? [:]
    }

    private func open(slot id: String) {
        guard let i = Int(id), slots.indices.contains(i), !slots[i].isEmpty else { return }
        slots[i].open()
        var opens = opensToday()
        opens[id, default: 0] += 1
        defaults.set(todayKey, forKey: "opensDay")
        defaults.set(opens, forKey: "opens")
        refresh()
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let fresh = buildMenu()
        for item in fresh.items {
            fresh.removeItem(item)
            menu.addItem(item)
        }
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, on: Bool = false, to target: NSMenu? = nil, object: Any? = nil) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.state = on ? .on : .off
            item.representedObject = object
            (target ?? menu).addItem(item)
        }
        add(pack.isVisible ? "Hide pack (⌃⌥D)" : "Show pack (⌃⌥D)", #selector(togglePack))
        add("Choose apps…", #selector(showSetup))
        add("Copy today's card", #selector(copyCard))
        menu.addItem(.separator())
        let lengths = NSMenu()
        for length in LengthWindow.allCases {
            add(length.title, #selector(setLength(_:)), on: length == LengthWindow.current, to: lengths, object: length.rawValue)
        }
        let lengthItem = NSMenuItem(title: "Length follows", action: nil, keyEquivalent: "")
        lengthItem.submenu = lengths
        menu.addItem(lengthItem)
        let sizes = NSMenu()
        for size in PackController.Size.allCases {
            add(size.rawValue, #selector(setSize(_:)), on: size == pack.size, to: sizes, object: size.rawValue)
        }
        let sizeItem = NSMenuItem(title: "Size", action: nil, keyEquivalent: "")
        sizeItem.submenu = sizes
        menu.addItem(sizeItem)
        add("Keep pack open", #selector(toggleKeepOpen), on: defaults.bool(forKey: "keepOpen"))
        add("Open at login", #selector(toggleLogin), on: SMAppService.mainApp.status == .enabled)
        menu.addItem(.separator())
        add("Quit Drag", #selector(quit))
        return menu
    }

    @objc private func togglePack() { pack.toggle() }
    @objc private func showSetup() { setup.show(slots: slots, length: LengthWindow.current) }

    @objc private func setLength(_ item: NSMenuItem) {
        guard let raw = item.representedObject as? String, LengthWindow(rawValue: raw) != nil else { return }
        defaults.set(raw, forKey: "lengthWindow")
        refresh()
    }

    private func apply(slots new: [Slot], length: LengthWindow) {
        // a cigarette that now holds a different app starts the day unsmoked
        var opens = opensToday()
        for i in new.indices where slots.indices.contains(i) && new[i] != slots[i] { opens[String(i)] = nil }
        defaults.set(opens, forKey: "opens")
        slots = new
        SlotStore.save(new)
        defaults.set(length.rawValue, forKey: "lengthWindow")
        pack.setApps(new, allLit: isDemo)
        if demo != nil { demo = DemoUsage.make(for: new) }
        refresh()
    }
    @objc private func copyCard() { pack.copyCard() }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func setSize(_ item: NSMenuItem) {
        guard let raw = item.representedObject as? String, let size = PackController.Size(rawValue: raw) else { return }
        pack.setSize(size)
    }

    @objc private func toggleKeepOpen() {
        let on = !defaults.bool(forKey: "keepOpen")
        defaults.set(on, forKey: "keepOpen")
        pack.setKeepOpen(on)
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}
