import AppKit

import ScreenCaptureKit
import CoreMedia
import Speech
import AVFoundation

struct Transcript {
    var settled = ""
    var draft = ""
    mutating func receive(_ words: String, final: Bool) {
        draft = words.trimmingCharacters(in: .whitespacesAndNewlines)
        if final {
            settled = String([settled, draft].filter { !$0.isEmpty }.joined(separator: " ").suffix(1800))
            draft = ""
        }
    }
    var text: String { [settled, draft].filter { !$0.isEmpty }.joined(separator: " ") }
}

enum CaptionError: LocalizedError {
    case unavailable, conversion, lag
    var errorDescription: String? {
        switch self {
        case .unavailable: return "Speech recognition unavailable. Check the language and speech model download."
        case .conversion: return "Could not convert the selected application's audio."
        case .lag: return "Captions fell behind audio. Restart capture to resume."
        }
    }
}

// One output per capture. Only the serial audio queue touches the converter.
final class SpeechFeed: NSObject, SCStreamOutput {
    let format: AVAudioFormat
    let input: AsyncStream<AnalyzerInput>.Continuation
    var converter: AVAudioConverter?
    var lastLevel = 0.0
    var peak: Float = 0
    let level: (Result<Int, CaptionError>) -> Void
    init(format: AVAudioFormat, input: AsyncStream<AnalyzerInput>.Continuation, level: @escaping (Result<Int, CaptionError>) -> Void) {
        self.format = format
        self.input = input
        self.level = level
    }

    func convert(_ pcm: AVAudioPCMBuffer) throws -> AVAudioPCMBuffer {
        if pcm.format == format { return pcm }
        if converter?.inputFormat != pcm.format {
            converter = AVAudioConverter(from: pcm.format, to: format)
            converter?.primeMethod = .none
        }
        let frames = ceil(Double(pcm.frameLength) * format.sampleRate / pcm.format.sampleRate)
        guard let converter, let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: UInt32(frames) + 32) else { throw CaptionError.conversion }
        var supplied = false
        var error: NSError?
        let status = converter.convert(to: out, error: &error) { _, state in
            if supplied { state.pointee = .noDataNow; return nil }
            supplied = true
            state.pointee = .haveData
            return pcm
        }
        if status == .error { throw CaptionError.conversion }
        return out
    }

    func stream(_ source: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, buffer.isValid, buffer.numSamples > 0 else { return }
        do {
            guard let description = buffer.formatDescription,
                  let pcm = AVAudioPCMBuffer(pcmFormat: AVAudioFormat(cmAudioFormatDescription: description),
                                             frameCapacity: UInt32(buffer.numSamples)) else { throw CaptionError.conversion }
            pcm.frameLength = pcm.frameCapacity
            guard CMSampleBufferCopyPCMDataIntoAudioBufferList(buffer, at: 0, frameCount: Int32(buffer.numSamples),
                                                              into: pcm.mutableAudioBufferList) == noErr else { throw CaptionError.conversion }
            if let samples = pcm.floatChannelData?[0] {
                for i in 0..<Int(pcm.frameLength) { peak = max(peak, abs(samples[i])) }
            }
            let now = ProcessInfo.processInfo.systemUptime
            if now - lastLevel > 0.15 {
                level(.success(Int(min(1, sqrt(peak)) * 20)))
                peak = 0
                lastLevel = now
            }
            let out = try convert(pcm)
            if out.frameLength > 0, case .dropped = input.yield(AnalyzerInput(buffer: out)) {
                throw CaptionError.lag
            }
        } catch {
            input.finish()
            level(.failure(error as? CaptionError ?? .conversion))
        }
    }
}

extension HUD {
    @objc func language(_ sender: NSMenuItem) {
        localeID = sender.tag == 0 ? "en-US" : "es-MX"
        for option in languages { option.state = option === sender ? .on : .off }
    }

    func prepare(_ source: SCStream) {
        preparing = true
        audioItem.title = "Cancel speech setup"
        audioItem.isEnabled = true
        setup = Task { @MainActor in
            do {
                guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: localeID)) else { throw CaptionError.unavailable }
                let speech = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults], attributeOptions: [])
                if let request = try await AssetInventory.assetInstallationRequest(supporting: [speech]) {
                    guard stream === source else { return }
                    caption.stringValue = "Downloading speech model…"
                    try await request.downloadAndInstall()
                }
                guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [speech]) else { throw CaptionError.unavailable }
                guard stream === source else { return }
                let engine = SpeechAnalyzer(modules: [speech])
                analyzer = engine
                let (sequence, sink) = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .bufferingOldest(300))
                let output = SpeechFeed(format: format, input: sink) { [weak self, weak source] result in
                    DispatchQueue.main.async {
                        guard let self, let source, self.stream === source else { return }
                        switch result {
                        case .failure(let error): self.fail(source, error)
                        case .success(let count):
                            self.meter.stringValue = count == 0 ? "Quiet" : String(repeating: "▮", count: count)
                        }
                    }
                }
                feed = output
                try source.addStreamOutput(output, type: .audio, sampleHandlerQueue: queue)
                results = Task { @MainActor in
                    do {
                        for try await result in speech.results {
                            guard stream === source else { return }
                            transcript.receive(String(result.text.characters), final: result.isFinal)
                            updateCaption()
                        }
                        if stream === source { fail(source, CaptionError.unavailable) }
                    } catch { fail(source, error) }
                }
                try await engine.start(inputSequence: sequence)
                guard stream === source else { return }
                audioItem.isEnabled = false
                preparing = false
                try await source.startCapture()
                guard stream === source else { return }
                audioItem.title = "Stop audio"
                audioItem.isEnabled = true
                if transcript.text.isEmpty { caption.stringValue = "Listening…" }
            } catch { fail(source, error) }
        }
    }

    func fail(_ source: SCStream, _ error: Error) {
        guard stream === source else { return }
        source.stopCapture { _ in }
        resetAudio(error.localizedDescription)
    }

    func updateCaption() {
        let words = transcript.text
        guard !words.isEmpty else { return }
        let bounds = caption.bounds
        let attributes: [NSAttributedString.Key: Any] = [.font: caption.font!]
        var tail = words.suffix(900)
        while !tail.isEmpty && (String(tail) as NSString).boundingRect(
            with: NSSize(width: bounds.width - 12, height: 10000),
            options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attributes
        ).height > bounds.height - 4 {
            tail = tail.dropFirst((tail.prefix(40).firstIndex(where: { $0.isWhitespace }).map { tail.distance(from: tail.startIndex, to: $0) } ?? 20) + 1)
        }
        caption.stringValue = String(tail)
    }
}


final class DragSurface: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { self }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
}

extension HUD: SCContentSharingPickerObserver, SCStreamDelegate {
    @objc func chooseAudio() {
        if let current = stream {
            audioItem.isEnabled = false
            if preparing { resetAudio(); return }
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
        languages.forEach { $0.isEnabled = false }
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
        preparing = false
        setup?.cancel()
        results?.cancel()
        setup = nil
        results = nil
        feed?.input.finish()
        feed = nil
        if let old = analyzer { Task { await old.cancelAndFinishNow() } }
        analyzer = nil
        transcript = Transcript()
        caption.stringValue = ""
        languages.forEach { $0.isEnabled = true }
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
            self.stream = source
            self.pairs.removeAll()
            self.caption.stringValue = "Preparing on-device speech…"
            self.meter.stringValue = ""
            self.item.button?.title = "● AUDIO"
            self.render()
            self.prepare(source)
        }
    }
    func stream(_ source: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async {
            if self.stream === source { self.resetAudio(error.localizedDescription) }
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
    var localeID = "en-US"
    var languages = [NSMenuItem]()
    var preparing = false
    var setup: Task<Void, Never>?
    var results: Task<Void, Never>?
    var feed: SpeechFeed?
    var analyzer: SpeechAnalyzer?
    var transcript = Transcript()
    let caption = NSTextField(wrappingLabelWithString: "")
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
        for (index, title) in ["English", "Español"].enumerated() {
            let option = menu.addItem(withTitle: title, action: #selector(language(_:)), keyEquivalent: "")
            option.tag = index
            option.target = self
            option.state = index == 0 ? .on : .off
            languages.append(option)
        }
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
            label("LIVE TRANSCRIPT   /   " + localeID, 20, h-36, .systemMint, header: true)
            meter.textColor = .white
            meter.alignment = .right
            meter.frame = NSRect(x: w/2, y: h-36, width: w/2-20, height: 22)
            view.addSubview(meter)
            caption.font = .systemFont(ofSize: 19, weight: .medium)
            caption.textColor = .white
            caption.frame = NSRect(x: 18, y: 10, width: w-36, height: h-52)
            view.addSubview(caption)
            updateCaption()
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
