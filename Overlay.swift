import AppKit

import ScreenCaptureKit
import CoreMedia

final class DragSurface: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { self }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
}

extension HUD: SCContentSharingPickerObserver, SCStreamOutput, SCStreamDelegate {
    @objc func chooseAudio() {
        if let current = stream {
            audioItem.isEnabled = false
            current.stopCapture { error in
                DispatchQueue.main.async {
                    guard self.stream === current else { return }
                    if error != nil {
                        self.audioItem.isEnabled = true
                        self.meter.stringValue = "STOP FAILED • Quit to stop"
                    } else { self.resetAudio() }
                }
            }
            return
        }
        audioItem.isEnabled = false
        let picker = SCContentSharingPicker.shared
        var config = SCContentSharingPickerConfiguration()
        config.allowedPickerModes = [.singleApplication]
        config.allowsChangingSelectedContent = false
        picker.defaultConfiguration = config
        picker.isActive = true
        picker.present()
    }

    func resetAudio(_ message: String = "") {
        stream = nil
        SCContentSharingPicker.shared.isActive = false
        audioItem.title = "Choose app for audio…"
        audioItem.isEnabled = true
        item.button?.title = "EN ⇄ ES"
        pairs.removeAll()
        render()
        if !message.isEmpty {
            let alert = NSAlert()
            alert.messageText = message
            alert.runModal()
        }
    }

    func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        DispatchQueue.main.async { if self.stream == nil { self.resetAudio() } }
    }
    func contentSharingPickerStartDidFailWithError(_ error: Error) {
        DispatchQueue.main.async { if self.stream == nil { self.resetAudio(error.localizedDescription) } }
    }
    func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        DispatchQueue.main.async {
            guard self.stream == nil, picker.isActive else { return }
            let config = SCStreamConfiguration()
            config.capturesAudio = true
            config.captureMicrophone = false
            config.sampleRate = 16000
            config.channelCount = 1
            config.width = 2
            config.height = 2
            let source = SCStream(filter: filter, configuration: config, delegate: self)
            do {
                try source.addStreamOutput(self, type: .audio, sampleHandlerQueue: self.queue)
                self.stream = source
                self.item.button?.title = "● AUDIO"
                self.render()
                source.startCapture { error in
                    DispatchQueue.main.async {
                        guard self.stream === source else { return }
                        if let error { self.resetAudio(error.localizedDescription); return }
                        self.audioItem.title = "Stop audio"
                        self.audioItem.isEnabled = true
                    }
                }
            } catch { self.resetAudio(error.localizedDescription) }
        }
    }
    func stream(_ source: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async {
            if self.stream === source { self.resetAudio(error.localizedDescription) }
        }
    }
    func stream(_ source: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, buffer.isValid else { return }
        // Only a peak value crosses to the UI. Discard PCM after each buffer.
        try? buffer.withAudioBufferList { list, _ in
            for channel in list {
                guard let data = channel.mData else { continue }
                let samples = UnsafeRawBufferPointer(start: data, count: Int(channel.mDataByteSize)).bindMemory(to: Float.self)
                for sample in samples { peak = max(peak, abs(sample)) }
            }
        }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastUpdate > 0.1 else { return }
        lastUpdate = now
        let count = Int(min(1, sqrt(peak)) * 24)
        peak = 0
        DispatchQueue.main.async {
            guard self.stream === source else { return }
            self.meter.stringValue = count == 0 ? "Listening • quiet" : String(repeating: "▮", count: count)
        }
    }
}

struct Pair: Decodable {
    let original: String
    let translation: String
}

class HUD: NSObject {
    let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    var pairs = [Pair]()
    let queue = DispatchQueue(label: "audio")
    var peak: Float = 0
    var lastUpdate: TimeInterval = 0
    var stream: SCStream?
    let meter = NSTextField(labelWithString: "")
    let audioItem = NSMenuItem(title: "Choose app for audio…", action: #selector(chooseAudio), keyEquivalent: "")
    var opacity: CGFloat = 0.52
    var compact = false

    func start() {
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = false
        SCContentSharingPicker.shared.add(self)
        item.button?.title = "EN ⇄ ES"
        let menu = NSMenu()
        menu.autoenablesItems = false
        audioItem.target = self
        menu.addItem(audioItem)
        menu.addItem(.separator())
        for (name, action) in [("Show / hide", #selector(toggle)), ("Toggle click-through", #selector(lock)), ("Compact / expanded", #selector(size)), ("Cycle background opacity", #selector(fade)), ("Center at bottom", #selector(center)), ("Quit", #selector(quit))] {
            menu.addItem(withTitle: name, action: action, keyEquivalent: "").target = self
        }
        item.menu = menu
        render()
        center()
        panel.orderFrontRegardless()
        DispatchQueue.global().async {
            while let line = readLine() {
                guard let rows = try? JSONDecoder().decode([Pair].self, from: Data(line.utf8)) else { continue }
                DispatchQueue.main.async { if self.stream == nil { self.pairs = rows; self.render() } }
            }
            DispatchQueue.main.async { self.quit() }
        }
    }

    @objc func toggle() {
        if panel.isVisible { panel.orderOut(nil) } else { panel.orderFrontRegardless() }
    }
    @objc func lock() { panel.ignoresMouseEvents.toggle(); render() }
    @objc func size() { compact.toggle(); render() }
    @objc func fade() { opacity = opacity == 0.52 ? 0.25 : (opacity == 0.25 ? 0.85 : 0.52); render() }
    @objc func quit() { NSApp.terminate(nil) }
    @objc func center() {
        guard let screen = NSScreen.main?.visibleFrame else { return }
        panel.setFrameOrigin(NSPoint(x: screen.midX - panel.frame.width/2, y: screen.minY + 24))
    }

    func render() {
        let w = min(880, (NSScreen.main?.visibleFrame.width ?? 900) - 32)
        let h: CGFloat = compact ? 112 : 218
        panel.setContentSize(NSSize(width: w, height: h))
        let view = DragSurface(frame: NSRect(x: 0, y: 0, width: w, height: h))
        view.wantsLayer = true
        view.layer?.cornerRadius = 16
        view.layer?.backgroundColor = NSColor(white: 0.055, alpha: opacity).cgColor
        panel.contentView = view
        func label(_ text: String, _ x: CGFloat, _ y: CGFloat, _ color: NSColor, header: Bool = false) {
            let field = NSTextField(wrappingLabelWithString: text)
            field.font = header ? .monospacedSystemFont(ofSize: 12, weight: .semibold) : .systemFont(ofSize: 17, weight: .medium)
            field.textColor = color
            field.frame = NSRect(x: x, y: y, width: w/2 - 36, height: header ? 20 : 46)
            view.addSubview(field)
        }
        if stream != nil {
            label("APP AUDIO   /   LEVEL TEST", 20, h-36, .systemMint, header: true)
            label("TRANSCRIPTION OFF", w/2+12, h-36, .systemMint, header: true)
            meter.stringValue = "Waiting for audio…"
            meter.textColor = .white
            meter.frame = NSRect(x: 20, y: h-82, width: w-40, height: 28)
            view.addSubview(meter)
            return
        }
        label("SCRIPT   /   DEMO", 20, h-36, .systemMint, header: true)
        label(panel.ignoresMouseEvents ? "TRANSLATION" : "TRANSLATION   /   DRAG TO MOVE", w/2+12, h-36, .systemMint, header: true)
        for (i, pair) in pairs.suffix(compact ? 1 : 3).reversed().enumerated() {
            let color = NSColor.white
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
