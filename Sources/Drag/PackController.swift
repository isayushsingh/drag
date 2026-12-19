import AppKit
import WebKit

/// Owns the floating window, tells the scene where the pointer is, and opens apps when the scene asks.
@MainActor
final class PackController: NSObject, WKScriptMessageHandler {
    enum Size: String, CaseIterable {
        case small = "Small", medium = "Medium", large = "Large"
        var points: NSSize {
            switch self {
            case .small: return NSSize(width: 190, height: 258)
            case .medium: return NSSize(width: 250, height: 338)
            case .large: return NSSize(width: 340, height: 460)
            }
        }
    }

    var makeMenu: (() -> NSMenu)? { didSet { input.makeMenu = makeMenu } }
    var onOpen: ((String) -> Void)?

    private(set) var size: Size
    private let panel: PackPanel
    private let web: WKWebView
    private let input = InputView()
    private let defaults = UserDefaults.standard

    private var ready = false
    private var queued: [String] = []
    private var globalMonitor: Any?
    private var timer: Timer?
    private var asking = false
    private var overCigarette = false
    private var menuOpen = false

    override init() {
        let start = Size(rawValue: UserDefaults.standard.string(forKey: "size") ?? "") ?? .medium
        size = start
        panel = PackPanel(size: start.points)
        let config = WKWebViewConfiguration()
        web = WKWebView(frame: NSRect(origin: .zero, size: start.points), configuration: config)
        super.init()
        config.userContentController.add(self, name: "drag")

        web.setValue(false, forKey: "drawsBackground") // the usual way to get a clear WKWebView on macOS
        web.underPageBackgroundColor = .clear
        let content = NSView(frame: web.frame)
        for view in [web, input] as [NSView] {
            view.frame = content.bounds
            view.autoresizingMask = [.width, .height]
            content.addSubview(view)
        }
        panel.contentView = content

        input.onClick = { [weak self] p in self?.run("drag.click(\(p.x), \(p.y))") }
        input.onDragEnd = { [weak self] in self?.savePosition() }

        restorePosition()
        loadScene()
        // Mouse-moved monitoring needs no permission. It wakes us only when the pointer is over the panel.
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            self?.pointerMoved()
        }
        // While a menu is open (ours or the menu bar's), the pointer is over the menu, not the pack: stop asking the
        // scene what is under it, or the pack tilts and smokes along with the menu and the menu stutters.
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(menuBegan), name: NSMenu.didBeginTrackingNotification, object: nil)
        center.addObserver(self, selector: #selector(menuEnded), name: NSMenu.didEndTrackingNotification, object: nil)
    }

    @objc private func menuBegan() {
        menuOpen = true
        if timer != nil { stopTracking(); run("drag.leave()") }
    }

    @objc private func menuEnded() { menuOpen = false }

    // MARK: Window

    var isVisible: Bool { panel.isVisible }
    func show() { panel.orderFrontRegardless() }
    func hide() { stopTracking(); panel.orderOut(nil) }
    func toggle() { if isVisible { hide() } else { show() } }

    func setSize(_ new: Size) {
        size = new
        defaults.set(new.rawValue, forKey: "size")
        var frame = panel.frame
        frame.origin.x += (frame.width - new.points.width) / 2 // grow around the bottom centre
        frame.size = new.points
        panel.setFrame(frame, display: true)
        savePosition()
    }

    private func savePosition() {
        defaults.set(NSStringFromPoint(panel.frame.origin), forKey: "origin")
    }

    private func restorePosition() {
        if let saved = defaults.string(forKey: "origin") {
            let frame = NSRect(origin: NSPointFromString(saved), size: size.points)
            // ignore a spot on a display that is no longer connected
            if NSScreen.screens.contains(where: { $0.visibleFrame.intersection(frame).width > 60 }) {
                panel.setFrameOrigin(frame.origin)
                return
            }
        }
        guard let screen = NSScreen.main?.visibleFrame else { return }
        panel.setFrameOrigin(NSPoint(x: screen.maxX - size.points.width - 24, y: screen.minY + 24))
    }

    // MARK: Pointer. Clicks pass through unless the pointer is on the pack itself.

    private func pointerMoved() {
        guard timer == nil, !menuOpen, panel.isVisible, panel.frame.contains(NSEvent.mouseLocation) else { return }
        let t = Timer(timeInterval: 1.0 / 30, target: self, selector: #selector(track), userInfo: nil, repeats: true)
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    @objc private func track() {
        if input.isDragging { return }
        let mouse = NSEvent.mouseLocation
        guard panel.isVisible, panel.frame.contains(mouse) else {
            stopTracking()
            run("drag.leave()")
            return
        }
        guard ready, !asking else { return }
        asking = true
        let x = mouse.x - panel.frame.minX, y = panel.frame.maxY - mouse.y
        web.evaluateJavaScript("drag.pointer(\(x), \(y))") { [weak self] result, _ in
            guard let self else { return }
            self.asking = false
            guard self.timer != nil else { return }
            let hit = result as? String ?? "none"
            self.panel.ignoresMouseEvents = hit == "none"
            let over = hit == "cig"
            if over != self.overCigarette {
                self.overCigarette = over
                let cursor: NSCursor = over ? .pointingHand : .arrow
                cursor.set()
            }
        }
    }

    private func stopTracking() {
        timer?.invalidate()
        timer = nil
        panel.ignoresMouseEvents = true
        if overCigarette { overCigarette = false; NSCursor.arrow.set() }
    }

    // MARK: Scene

    private func loadScene() {
        guard let folder = Self.webFolder else {
            NSLog("Drag: web folder not found. Run scripts/make-app.sh, or start from the project folder.")
            return
        }
        web.loadFileURL(folder.appendingPathComponent("index.html"), allowingReadAccessTo: folder)
    }

    /// Contents/Resources/web in the app; ./web when started with `swift run`.
    private static var webFolder: URL? {
        let candidates = [
            Bundle.main.resourceURL?.appendingPathComponent("web"),
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("web"),
        ]
        return candidates.compactMap { $0 }.first {
            FileManager.default.fileExists(atPath: $0.appendingPathComponent("index.html").path)
        }
    }

    private func run(_ js: String) {
        guard ready else { queued.append(js); return }
        web.evaluateJavaScript(js, completionHandler: nil)
    }

    func setUsage(_ usage: [Usage]) {
        guard let data = try? JSONEncoder().encode(usage), let json = String(data: data, encoding: .utf8) else { return }
        run("drag.setUsage(\(json))")
    }

    func setKeepOpen(_ on: Bool) { run("drag.keepOpen(\(on))") }
    func setSmokeAlways(_ on: Bool) { run("drag.smokeAlways(\(on))") } // demo recording only: breaks the idle rule on purpose

    /// Names printed on the cigarettes, and which ones are lit (have a usage source).
    /// `allLit`: demo mode lights every filled slot.
    func setApps(_ slots: [Slot], allLit: Bool = false) {
        let list: [[String: Any]] = slots.enumerated().map { i, slot in
            ["id": String(i), "name": slot.isEmpty ? "" : slot.name, "lit": allLit ? !slot.isEmpty : slot.resolvedUsage != .none,
             "icon": Self.iconURL(slot) ?? ""]
        }
        guard let data = try? JSONSerialization.data(withJSONObject: list), let json = String(data: data, encoding: .utf8) else { return }
        run("drag.setApps(\(json))")
    }

    /// The app's own icon as macOS draws it (as in the Dock), as a PNG data URL. Websites have none: fetching a
    /// favicon would be a network call.
    private static func iconURL(_ slot: Slot) -> String? {
        guard let path = slot.appPath, FileManager.default.fileExists(atPath: path) else { return nil }
        let side = 256
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSWorkspace.shared.icon(forFile: path).draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:]).map { "data:image/png;base64," + $0.base64EncodedString() }
    }

    /// Development: renders the panel, after running `js`, into a PNG. Used by `--snapshot`.
    func snapshot(after js: String?, to url: URL, done: @escaping () -> Void) {
        if let js { web.evaluateJavaScript(js, completionHandler: nil) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [web] in
            web.takeSnapshot(with: nil) { image, error in
                if let image, let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                    try? png.write(to: url)
                } else {
                    NSLog("Drag: snapshot failed: \(String(describing: error))")
                }
                done()
            }
        }
    }

    var isReady: Bool { ready }

    func copyCard() {
        web.evaluateJavaScript("drag.card()") { result, _ in
            guard let text = result as? String, let comma = text.firstIndex(of: ","),
                  let data = Data(base64Encoded: String(text[text.index(after: comma)...])),
                  let image = NSImage(data: data) else { NSSound.beep(); return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([image])
        }
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        switch type {
        case "ready":
            ready = true
            let waiting = queued
            queued = []
            for js in waiting { run(js) }
        case "open":
            if let id = body["id"] as? String { onOpen?(id) }
        case "error":
            NSLog("Drag scene error: \(body["message"] ?? "unknown")")
        default:
            break
        }
    }
}
