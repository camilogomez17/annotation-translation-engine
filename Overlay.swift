import AppKit

struct Pair: Decodable {
    let original: String
    let translation: String
}

class HUD: NSObject {
    let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    var pairs = [Pair]()
    var compact = false

    func start() {
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.isMovableByWindowBackground = true
        item.button?.title = "EN ⇄ ES"
        let menu = NSMenu()
        for (name, action) in [("Show / hide", #selector(toggle)), ("Unlock / lock position", #selector(lock)), ("Compact / expanded", #selector(size)), ("Change opacity", #selector(fade)), ("Center at bottom", #selector(center)), ("Quit", #selector(quit))] {
            menu.addItem(withTitle: name, action: action, keyEquivalent: "").target = self
        }
        item.menu = menu
        render()
        center()
        panel.orderFrontRegardless()
        DispatchQueue.global().async {
            while let line = readLine() {
                guard let rows = try? JSONDecoder().decode([Pair].self, from: Data(line.utf8)) else { continue }
                DispatchQueue.main.async { self.pairs = rows; self.render() }
            }
            DispatchQueue.main.async { self.quit() }
        }
    }

    @objc func toggle() {
        if panel.isVisible { panel.orderOut(nil) } else { panel.orderFrontRegardless() }
    }
    @objc func lock() { panel.ignoresMouseEvents.toggle(); render() }
    @objc func size() { compact.toggle(); render() }
    @objc func fade() { panel.alphaValue = panel.alphaValue == 1 ? 0.78 : 1 }
    @objc func quit() { NSApp.terminate(nil) }
    @objc func center() {
        guard let screen = NSScreen.main?.visibleFrame else { return }
        panel.setFrameOrigin(NSPoint(x: screen.midX - panel.frame.width/2, y: screen.minY + 24))
    }

    func render() {
        let w = min(880, (NSScreen.main?.visibleFrame.width ?? 900) - 32)
        let h: CGFloat = compact ? 112 : 218
        panel.setContentSize(NSSize(width: w, height: h))
        let view = NSView(frame: NSRect(x: 0, y: 0, width: w, height: h))
        view.wantsLayer = true
        view.layer?.cornerRadius = 16
        view.layer?.backgroundColor = NSColor(white: 0.055, alpha: 0.94).cgColor
        panel.contentView = view
        func label(_ text: String, _ x: CGFloat, _ y: CGFloat, _ color: NSColor, header: Bool = false) {
            let field = NSTextField(wrappingLabelWithString: text)
            field.font = header ? .monospacedSystemFont(ofSize: 12, weight: .semibold) : .systemFont(ofSize: 17, weight: .medium)
            field.textColor = color
            field.frame = NSRect(x: x, y: y, width: w/2 - 36, height: header ? 20 : 46)
            view.addSubview(field)
        }
        label("SCRIPT   /   DEMO", 20, h-36, .systemMint, header: true)
        label(panel.ignoresMouseEvents ? "TRANSLATION" : "TRANSLATION   /   DRAG TO MOVE", w/2+12, h-36, .systemMint, header: true)
        for (i, pair) in pairs.suffix(compact ? 1 : 3).reversed().enumerated() {
            let color = NSColor(white: 1, alpha: 1 - CGFloat(i)*0.23)
            let y = CGFloat(12 + i*53)
            label(pair.original, 20, y, color)
            label(pair.translation, w/2+12, y, color)
        }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let hud = HUD()
hud.start()
app.run()
