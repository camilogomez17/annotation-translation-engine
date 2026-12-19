import AppKit

import ScreenCaptureKit
import CoreMedia
import Speech
import AVFoundation

import Translation

import NaturalLanguage

final class HistoryPanel: NSPanel {
    weak var hud: HUD?
    override var canBecomeKey: Bool { true }
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.modifierFlags.intersection([.option,.command,.control,.shift]) == .option,
           let hud, hud.showingCall, windowResponderIsNotEditing {
            switch event.keyCode {
            case 126: hud.previous()
            case 125: hud.next()
            case 49: hud.freeze()
            case 37: hud.live()
            case 11: hud.bookmark()
            case 3: hud.find()
            case 51: hud.resetCall()
            default: super.sendEvent(event)
            }
        } else { super.sendEvent(event) }
    }
    var windowResponderIsNotEditing: Bool { !(firstResponder is NSTextView) }
}

final class Rows: NSView {
    override var isFlipped: Bool { true }
}

final class HistoryScroll: NSScrollView {
    weak var hud: HUD?
    override func scrollWheel(with event: NSEvent) {
        window?.makeKey()
        window?.makeFirstResponder(nil)
        if event.scrollingDeltaY > 0 { hud?.pauseReview() }
        super.scrollWheel(with: event)
        hud?.trackScroll()
    }
}

final class Line: NSView {
    weak var hud: HUD?
    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        window?.makeFirstResponder(nil)
        if let index = hud?.lines.firstIndex(where: { $0 === self }) { hud?.jump(index + (hud?.pageStart ?? 0)) }
    }
    let time = NSTextField(labelWithString: "")
    let left = NSTextField(wrappingLabelWithString: "")
    let right = NSTextField(wrappingLabelWithString: "")
    var id: UUID?
    var translated: String?
    static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.address.rawValue | NSTextCheckingResult.CheckingType.date.rawValue)
    static let numbers = try! NSRegularExpression(pattern: #"(?i)\b\d+(?:[.,:/-]\d+)*(?:\s?(?:mcg|mg|ml|kg|g|units?|unidades|miligramos?))?\b"#)
    static func mark(_ text: String) -> NSAttributedString {
        let value = NSMutableAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 15), .foregroundColor: NSColor.white])
        let range = NSRange(location: 0, length: value.length)
        func tint(_ r: NSRange) { value.addAttribute(.foregroundColor, value: NSColor.systemYellow, range: r) }
        for match in numbers.matches(in: text, range: range) { tint(match.range) }
        for match in detector?.matches(in: text, range: range) ?? [] { tint(match.range) }
        let tagger = NLTagger(tagSchemes: [.nameType])
        tagger.string = text
        tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .nameType, options: [.joinNames,.omitWhitespace]) { tag, r in
            if tag == .personalName { tint(NSRange(r, in: text)) }
            return true
        }
        return value
    }
    func configure(_ p: Phrase, width: CGFloat, y: CGFloat, selected: Bool) {
        if time.superview == nil {
            for field in [time,left,right] { addSubview(field) }
            time.font = .monospacedSystemFont(ofSize: 11, weight: .medium)
            wantsLayer = true
        }
        let seconds = Int(p.start)
        time.stringValue = String(format: "%02d:%02d", seconds/60, seconds%60) + (p.star ? " ★" : "")
        time.textColor = p.star ? .systemYellow : .systemMint
        layer?.backgroundColor = selected ? NSColor.white.withAlphaComponent(0.16).cgColor : nil
        if id != p.id || translated != p.translated {
            let original = ([p.words] + p.alternatives.map { "Earlier: " + $0 }).joined(separator: "\n")
            left.attributedStringValue = Self.mark(original)
            let target = NSMutableAttributedString(attributedString: Self.mark(p.translated ?? "…"))
            if !p.warnings.isEmpty { target.append(Self.notice("Check " + p.warnings.joined(separator:", "))) }
            right.attributedStringValue = target
        }
        id = p.id
        translated = p.translated
        let col = (width-98)/2
        let h = rowHeight(left,right, width: col)
        frame = NSRect(x: 0, y: y, width: width, height: h+14)
        time.frame = NSRect(x: 4,y: h-10,width: 72,height: 18)
        left.frame = NSRect(x: 76,y: 7,width: col,height: h)
        right.frame = NSRect(x: 88+col,y: 7,width: col,height: h)
    }
    static func notice(_ text: String) -> NSAttributedString {
        NSAttributedString(string:"\n⚠ " + text, attributes:[.font:NSFont.systemFont(ofSize:13,weight:.semibold),.foregroundColor:NSColor.systemOrange])
    }
    private func rowHeight(_ a: NSTextField, _ b: NSTextField, width: CGFloat) -> CGFloat {
        let size = NSSize(width: width,height: 100000)
        return ceil(Swift.max(22,a.cell!.cellSize(forBounds: NSRect(origin:.zero,size:size)).height,b.cell!.cellSize(forBounds: NSRect(origin:.zero,size:size)).height))
    }
}

extension HUD {
    @objc func resetCall() {
        let current = stream
        let needsStop = !preparing && current != nil
        if let stopping {
            guard audioItem.isEnabled else { return }
            resetAudio()
            confirmStop(stopping)
            return
        }
        resetAudio()
        if needsStop, let current { confirmStop(current) }
    }

    func confirmStop(_ source: SCStream) {
        stopping = source
        audioItem.isEnabled = false
        item.button?.title = "Stopping…"
        source.stopCapture { error in
            DispatchQueue.main.async {
                guard self.stopping === source else { return }
                self.audioItem.isEnabled = true
                if error != nil {
                    self.audioItem.title = "Retry stop • quit if unsuccessful"
                    self.item.button?.title = "⚠ STOP FAILED"
                } else {
                    self.stopping = nil
                    self.idleStatus()
                }
            }
        }
    }

    func idleStatus() {
        audioItem.title = reviewing ? "Resume same call…" : "Choose app for audio…"
        item.button?.title = reviewing ? "Review • paused" : "EN ⇄ ES"
    }
    var position: Int {
        guard let anchor else { return timeline.phrases.count-1 }
        var lo = 0, hi = timeline.phrases.count
        while lo < hi {
            let mid = (lo+hi)/2
            if timeline.phrases[mid].start <= anchor { lo = mid+1 } else { hi = mid }
        }
        return max(0,lo-1)
    }
    func pauseReview() {
        if anchor == nil { anchor = timeline.phrases.last?.start }
    }
    func trackScroll() {
        guard anchor != nil else { return }
        let rect = history.documentVisibleRect
        if let index = lines.firstIndex(where: { $0.frame.maxY > rect.minY }), timeline.phrases.indices.contains(index+pageStart) {
            anchor = timeline.phrases[index+pageStart].start
        }
        refreshHistory()
    }
    func jump(_ index: Int) {
        guard timeline.phrases.indices.contains(index) else { return }
        anchor = timeline.phrases[index].start
        if compact { compact = false; render() }
        refreshHistory()
        guard lines.indices.contains(index-pageStart) else { return }
        history.contentView.scroll(to: NSPoint(x:0,y:lines[index-pageStart].frame.minY))
        history.reflectScrolledClipView(history.contentView)
    }
    @objc func previous() { jump(max(0,position-1)) }
    @objc func next() { if position+1 >= timeline.phrases.count { live() } else { jump(position+1) } }
    @objc func live() { anchor = nil; refreshHistory() }
    @objc func freeze() { if anchor == nil { jump(position) } else { live() } }
    @objc func bookmark() {
        guard timeline.phrases.indices.contains(position) else { return }
        timeline.phrases[position].star.toggle()
        refreshHistory()
    }
    @objc func nextWarning() {
        let entries = timeline.phrases
        guard !entries.isEmpty else { NSSound.beep(); return }
        let current = position
        for step in 1...entries.count {
            let index = (current + step) % entries.count
            if !entries[index].warnings.isEmpty {
                if !panel.isVisible { panel.orderFrontRegardless() }
                jump(index)
                return
            }
        }
        NSSound.beep()
    }
    @objc func nextStar() {
        let marked = timeline.phrases.indices.filter { timeline.phrases[$0].star }
        if let index = marked.first(where: { $0 > position }) ?? marked.first { jump(index) } else { NSSound.beep() }
    }
    @objc func find() {
        guard showingCall else { return }
        compact = false
        panel.ignoresMouseEvents = false
        render()
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(search)
    }
    @objc func locate() {
        let query = search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { live(); return }
        let entries = timeline.phrases
        let selected = position
        for offset in 1...max(1,entries.count) where !entries.isEmpty {
            let index = (selected+offset) % entries.count
            let p = entries[index]
            if p.alternatives.contains(where: { $0.localizedCaseInsensitiveContains(query) }) || p.words.localizedCaseInsensitiveContains(query) || (p.translated ?? "").localizedCaseInsensitiveContains(query) {
                jump(index)
                return
            }
        }
        NSSound.beep()
    }
    func refreshHistory() {
        guard !compact, showingCall, history.contentSize.width > 120 else { return }
        let phrases = timeline.phrases
        let width = history.contentSize.width
        let oldY = history.documentVisibleRect.minY
        let oldTop = lines.firstIndex { $0.frame.maxY > oldY }
        let offset = oldTop.map { oldY-lines[$0].frame.minY } ?? 0
        let selected = anchor == nil ? -1 : position
        let oldStart = pageStart
        let focus = selected < 0 ? phrases.count-1 : selected
        let window = timeline.window(around: focus)
        pageStart = window.lowerBound
        let shift = pageStart-oldStart
        if shift != 0 && !lines.isEmpty {
            let count = min(abs(shift),lines.count)
            if shift > 0 {
                lines.prefix(count).forEach { $0.removeFromSuperview() }
                lines.removeFirst(count)
            } else {
                for _ in 0..<count {
                    let row = Line()
                    row.hud = self
                    lines.insert(row, at:0)
                    rows.addSubview(row)
                }
            }
        }
        while lines.count > window.count { lines.removeLast().removeFromSuperview() }
        var y: CGFloat = 0
        for (i,p) in phrases[window].enumerated() {
            if i == lines.count { let row = Line(); row.hud = self; lines.append(row); rows.addSubview(row) }
            let row = lines[i]
            if row.id != p.id || row.translated != p.translated || row.frame.width != width || row.frame.minY != y || i+pageStart == selected || row.layer?.backgroundColor != nil || row.time.stringValue.contains("★") != p.star {
                row.configure(p,width:width,y:y,selected:i+pageStart == selected)
            }
            y = row.frame.maxY
        }
        rows.frame.size = NSSize(width: width,height: max(y,history.contentSize.height))
        let target = anchor == nil ? y-history.contentSize.height : oldTop.flatMap { lines.indices.contains($0-shift) ? lines[$0-shift].frame.minY+offset : nil } ?? oldY
        history.contentView.scroll(to: NSPoint(x:0,y:max(0,target)))
        history.reflectScrolledClipView(history.contentView)
        follow.title = anchor == nil ? "Live" : "↓ Live · \(max(0, phrases.count-1-selected)) newer"
    }
}

struct Phrase {
    var alternatives = [String]()
    var star = false
    let id = UUID()
    let start: Double
    let end: Double
    let language: String
    let words: String
    let confidence: Double
    let final: Bool
    var translated: String?
    var target: String { language == "en" ? "es" : "en" }
    private(set) var warnings = [String]()
    mutating func setTranslation(_ text: String?, failure: String = "Translation unavailable. Check offline English and Spanish downloads.") {
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            translated = failure
            warnings = ["translation unavailable"]
            return
        }
        let result = MedicationGlossary.translate(words, output: text, target: target)
        translated = result.text
        warnings = Comparison.flags(words, result.text)
        if result.mismatch { warnings.append("medication") }
    }
}

// Normalize only whole drug names confirmed by the source. Never guess a missing drug.
enum MedicationGlossary {
    static let names = [
        "acetaminophen": "acetaminofén", "amoxicillin": "amoxicilina",
        "aspirin": "aspirina", "atorvastatin": "atorvastatina",
        "azithromycin": "azitromicina", "cetirizine": "cetirizina",
        "gabapentin": "gabapentina", "ibuprofen": "ibuprofeno",
        "insulin": "insulina", "levothyroxine": "levotiroxina",
        "loratadine": "loratadina", "losartan": "losartán",
        "metformin": "metformina", "naproxen": "naproxeno",
        "omeprazole": "omeprazol", "prednisone": "prednisona",
        "sertraline": "sertralina", "warfarin": "warfarina"
    ]
    private static func key(_ name: String) -> String {
        name.lowercased().folding(options: .diacriticInsensitive, locale: nil)
    }
    private static let english: [String:String] = {
        var table = ["paracetamol":"acetaminophen"]
        for (en, es) in names {
            table[key(en)] = en
            table[key(es)] = en
        }
        return table
    }()
    private static let word = try! NSRegularExpression(pattern: #"\b\p{L}+\b"#)
    private static func matches(_ text: String) -> [(NSRange,String)] {
        let string = text as NSString
        return word.matches(in: text, range: NSRange(location:0, length:string.length)).compactMap { match in
            english[key(string.substring(with:match.range))].map { (match.range, $0) }
        }
    }
    static func translate(_ source: String, output: String, target: String) -> (text:String, mismatch:Bool) {
        let original = matches(source)
        let translated = matches(output)
        guard original.map({ $0.1 }).sorted() == translated.map({ $0.1 }).sorted() else {
            return (output, true)
        }
        let result = NSMutableString(string:output)
        for (range, en) in translated.reversed() {
            var name = target == "es" ? names[en]! : en
            if result.substring(with:range).first?.isUppercase == true { name = name.capitalized }
            result.replaceCharacters(in:range, with:name)
        }
        return (result as String, false)
    }
}

// Compare visible tokens conservatively. These are review cues, not semantic validation.
enum Comparison {
    static let amount = try! NSRegularExpression(pattern: #"(?i)(?<!\d)([+−-]?(?:\d+(?:[.,]\d+)*|[.,]\d+))\s*(%|(?:mcg|[µμ]g|microgram(?:o)?s?|mg|miligram(?:o)?s?|milligrams?|kg|kilogram(?:o)?s?|g|gram(?:o)?s?|ml|mililitros?|millilit(?:er|re)s?|l|litros?|lit(?:er|re)s?|units?|unidades|unidad|tablets?|tabletas?|pastillas?|pills?|capsules?|cápsulas?|hours?|horas?|minutos?|minutes?|days?|días?|weeks?|semanas?|months?|meses|mes|years?|años?)\b)?"#)
    static let negative = try! NSRegularExpression(pattern: #"(?i)\b(?:no|not|never|none|nothing|neither|without|cannot|denies|denied|negative|nunca|jamás|sin|ningún|ningun[oa]s?|nada|niega|negó|negativ[oa]s?|\p{L}+n['’]t)\b"#)
    static let groups = [
        "mcg µg μg microgram micrograms microgramo microgramos",
        "mg milligram milligrams miligramo miligramos",
        "kg kilogram kilograms kilogramo kilogramos",
        "g gram grams gramo gramos", "ml milliliter milliliters millilitre millilitres mililitro mililitros",
        "l liter liters litre litres litro litros", "unit units unidad unidades",
        "tablet tablets tableta tabletas pill pills pastilla pastillas", "capsule capsules cápsula cápsulas",
        "hour hours hora horas", "minute minutes minuto minutos", "day days día días",
        "week weeks semana semanas", "month months mes meses", "year years año años"
    ]
    static let aliases: [String:String] = {
        var table = [String:String]()
        for group in groups {
            let tokens = group.components(separatedBy: " ")
            for word in tokens { table[word] = tokens[0] }
        }
        return table
    }()
    static func extract(_ text: String) -> ([String], [String], Bool) {
        let string = text as NSString
        let range = NSRange(location:0,length:string.length)
        var values = [String](), units = [String]()
        for match in amount.matches(in: text, range: range) {
            var value = string.substring(with: match.range(at:1)).replacingOccurrences(of:"−",with:"-")
            // Leave ambiguous thousands separators intact.
            let parts = value.split(separator:",")
            if parts.count == 2 && parts[1].count < 3 { value = value.replacingOccurrences(of:",",with:".") }
            let unitRange = match.range(at:2)
            let raw = unitRange.location == NSNotFound ? "" : string.substring(with:unitRange).lowercased()
            values.append(value)
            units.append(aliases[raw] ?? raw)
        }
        return (values, units, negative.firstMatch(in:text,range:range) != nil)
    }
    static func flags(_ original: String, _ translation: String) -> [String] {
        let a = extract(original), b = extract(translation)
        var flags = [String]()
        if a.0 != b.0 { flags.append("numbers") }
        if a.1 != b.1 && (a.1+b.1).contains(where: { !$0.isEmpty }) { flags.append("units") }
        if a.2 != b.2 { flags.append("negation") }
        return flags
    }

}
struct Timeline {
    var phrases = [Phrase]()
    private var maxEnds = [Double]()
    private(set) var replaced = [UUID]()
    func window(around index: Int) -> Range<Int> {
        let start = max(0, min(index-16, phrases.count-32))
        return start..<min(start+32, phrases.count)
    }
    var resumeOffset: Double { maxEnds.last ?? 0 }

    // Find the first interval that could intersect the incoming audio.
    func lowerBound(_ time: Double) -> Int {
        var lo = 0, hi = maxEnds.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if maxEnds[mid] <= time { lo = mid+1 } else { hi = mid }
        }
        return lo
    }

    func index(of phrase: Phrase) -> Int? {
        var i = lowerBound(phrase.start)
        while i < phrases.count && phrases[i].start <= phrase.start {
            if phrases[i].id == phrase.id { return i }
            i += 1
        }
        return nil
    }

    mutating func insert(_ next: Phrase) -> Bool {
        replaced.removeAll(keepingCapacity: true)
        guard !next.words.isEmpty, next.start.isFinite, next.end.isFinite, next.start >= 0,
              next.end > next.start else { return false }
        let first = lowerBound(next.start)
        var remove = [Int]()
        var replacement = next
        for i in first..<phrases.count {
            let old = phrases[i]
            if old.start >= next.end { break }
            let shared = min(old.end,next.end) - max(old.start,next.start)
            let shorter = min(old.end-old.start,next.end-next.start)
            guard shared > shorter * 0.5 else { continue }
            let coverage = shared / max(old.end-old.start,next.end-next.start)
            if old.final && !next.final { return false }
            if (old.final || old.language != next.language) && coverage < 0.85 {
                // Different segmentation is not evidence that a whole phrase was wrong.
                if next.start >= old.start && next.end <= old.end { return false }
                continue
            }
            if old.language != next.language {
                if coverage < 0.8 && !next.final { return false }
                if old.final == next.final {
                    let margin = min(old.words.count, next.words.count) < 6 ? 0.15 : 0.08
                    if next.confidence < old.confidence + margin { return false }
                }
            }
            if old.final {
                if old.words == next.words && old.language == next.language { return false }
                replacement.alternatives += old.alternatives + [old.words]
            }
            replacement.star = replacement.star || old.star
            remove.append(i)
        }
        for i in remove.reversed() {
            replaced.append(phrases.remove(at:i).id)
            maxEnds.remove(at:i)
        }
        var index = first
        while index < phrases.count && phrases[index].start <= next.start { index += 1 }
        phrases.insert(replacement, at:index)
        maxEnds.insert(0, at:index)
        for i in first..<phrases.count {
            maxEnds[i] = max(i == 0 ? 0 : maxEnds[i-1], phrases[i].end)
        }
        return true
    }
}

extension HUD {
    @MainActor func receive(_ phrase: Phrase) {
        guard timeline.insert(phrase) else { return }
        for id in timeline.replaced {
            jobs.removeValue(forKey: id)?.cancel()
        }
        updateCaption()
        jobs[phrase.id] = Task { @MainActor in
            defer { jobs[phrase.id] = nil }
            do {
                if !phrase.final { try await Task.sleep(for: .milliseconds(220)) }
                try Task.checkCancellation()
                let session = sessions[phrase.language] ?? TranslationSession(
                    installedSource: Locale.Language(identifier: phrase.language),
                    target: Locale.Language(identifier: phrase.target))
                sessions[phrase.language] = session
                let started = ProcessInfo.processInfo.systemUptime
                let response = try await session.translate(phrase.words)
                try Task.checkCancellation()
                latency.title = "Last translation • " + String(Int((ProcessInfo.processInfo.systemUptime-started)*1000)) + " ms"
                guard let i = timeline.index(of: phrase) else { return }
                timeline.phrases[i].setTranslation(response.targetText)
                updateCaption()
            } catch {
                guard !Task.isCancelled, let i = timeline.index(of: phrase) else { return }
                timeline.phrases[i].setTranslation(nil)
                updateCaption()
            }
        }
    }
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
    let input: [AsyncStream<AnalyzerInput>.Continuation]
    var converter: AVAudioConverter?
    var lastLevel = 0.0
    var fedSeconds = 0.0
    var progress: ((Double) -> Void)?
    var peak: Float = 0
    let level: (Result<Int, CaptionError>) -> Void
    init(format: AVAudioFormat, input: [AsyncStream<AnalyzerInput>.Continuation], level: @escaping (Result<Int, CaptionError>) -> Void) {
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
            fedSeconds += Double(pcm.frameLength) / pcm.format.sampleRate
            if now - lastLevel > 0.15 {
                progress?(fedSeconds)
                level(.success(Int(min(1, sqrt(peak)) * 20)))
                peak = 0
                lastLevel = now
            }
            let out = try convert(pcm)
            guard out.frameLength > 0 else { return }
            for sink in input {
                if case .dropped = sink.yield(AnalyzerInput(buffer: out)) { throw CaptionError.lag }
            }
        } catch {
            input.forEach { $0.finish() }
            level(.failure(error as? CaptionError ?? .conversion))
        }
    }
}

extension HUD {
    @objc func language(_ sender: NSMenuItem) {
        localeID = ["Auto", "en-US", "es-MX"][sender.tag]
        for option in languages { option.state = option === sender ? .on : .off }
    }

    func prepare(_ source: SCStream) {
        preparing = true
        audioItem.title = "Cancel speech setup"
        audioItem.isEnabled = true
        setup = Task { @MainActor in
            do {
                let offset = timeline.resumeOffset
                var decoders = [(String, SpeechTranscriber)]()
                for id in localeID == "Auto" ? ["en-US", "es-MX"] : [localeID] {
                    guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: id)) else { throw CaptionError.unavailable }
                    let speech = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults], attributeOptions: [.transcriptionConfidence])
                    if let request = try await AssetInventory.assetInstallationRequest(supporting: [speech]) {
                        guard stream === source else { return }
                        caption.stringValue = "Downloading speech model • " + id
                        try await request.downloadAndInstall()
                    }
                    decoders.append((String(id.prefix(2)), speech))
                }
                guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: decoders.map { $0.1 }) else { throw CaptionError.unavailable }
                var sinks = [AsyncStream<AnalyzerInput>.Continuation]()
                for (language, speech) in decoders {
                    guard stream === source else { return }
                    let engine = SpeechAnalyzer(modules: [speech])
                    analyzers.append(engine)
                    let (sequence, sink) = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .bufferingOldest(300))
                    sinks.append(sink)
                    results.append(Task { @MainActor in
                        do {
                            for try await result in speech.results {
                                guard stream === source else { return }
                                let behind = max(0, audioSeconds-result.range.end.seconds)
                                if behind.isFinite && behind < 86400 {
                                    speechLag.title = "Speech lag estimate • " + String(Int(behind * 1000)) + " ms"
                                }
                                let scores = result.text.runs.compactMap { $0.transcriptionConfidence }.map { Double($0) }
                                let score = scores.reduce(0, +) / Double(max(1, scores.count))
                                receive(Phrase(start: offset + result.range.start.seconds, end: offset + result.range.end.seconds,
                                    language: language, words: String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines),
                                    confidence: score, final: result.isFinal))
                            }
                            if stream === source { fail(source, CaptionError.unavailable) }
                        } catch { fail(source, error) }
                    })
                    try await engine.start(inputSequence: sequence)
                }
                guard stream === source else { return }
                let output = SpeechFeed(format: format, input: sinks) { [weak self, weak source] result in
                    DispatchQueue.main.async {
                        guard let self, let source, self.stream === source else { return }
                        switch result {
                        case .failure(let error): self.fail(source, error)
                        case .success(let count):
                            self.meter.stringValue = count == 0 ? "Quiet" : String(repeating: "▮", count: count)
                        }
                    }
                }
                output.progress = { [weak self, weak source] seconds in
                    DispatchQueue.main.async {
                        guard let self, let source, self.stream === source else { return }
                        self.audioSeconds = seconds
                    }
                }
                feed = output
                try source.addStreamOutput(output, type: .audio, sampleHandlerQueue: queue)
                audioItem.isEnabled = false
                preparing = false
                try await source.startCapture()
                guard stream === source else {
                    try? await source.stopCapture()
                    return
                }
                captureActive = true
                audioItem.title = "Stop audio"
                audioItem.isEnabled = true

                if timeline.phrases.isEmpty { caption.stringValue = "Listening…" } else { updateCaption() }
            } catch { fail(source, error) }
        }
    }

    func fail(_ source: SCStream, _ error: Error) {
        guard stream === source else { return }
        let wasActive = captureActive
        resetAudio(preserve: true)
        if wasActive { confirmStop(source) }
        showError(error.localizedDescription)
    }

    func updateCaption() {
        guard let last = timeline.phrases.last else { return }
        verification.stringValue = last.warnings.isEmpty ? "TRANSLATION" : "⚠ Check " + last.warnings.joined(separator:", ")
        verification.textColor = last.warnings.isEmpty ? .systemMint : .systemOrange
        meter.isHidden = !last.warnings.isEmpty
        direction.stringValue = (reviewing ? "PAUSED" : (last.final ? localeID : "Draft")) + "   /   " + last.language.uppercased() + " → " + last.target.uppercased()
        refreshHistory()
        let recent = timeline.phrases.suffix(1)
        fit(recent.map { $0.words }.joined(separator: "  •  "), into: caption)
        fit(recent.map { $0.translated ?? "…" }.joined(separator: "  •  "), into: translation)
    }

    func fit(_ words: String, into caption: NSTextField) {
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
    var onResize: ((NSSize) -> Void)?
    override func resizeSubviews(withOldSize oldSize: NSSize) {
        super.resizeSubviews(withOldSize: oldSize)
        onResize?(bounds.size)
        window?.invalidateCursorRects(for:self)
    }

    // Extend the native border inward so rounded corners are easy to grab.
    private var handles: [(NSRect, NSCursor.FrameResizePosition)] {
        let w = bounds.width, h = bounds.height
        let c: CGFloat = 16
        return [
            (NSRect(x:0,y:0,width:c,height:c), .bottomLeft),
            (NSRect(x:w-c,y:0,width:c,height:c), .bottomRight),
            (NSRect(x:0,y:h-c,width:c,height:c), .topLeft),
            (NSRect(x:w-c,y:h-c,width:c,height:c), .topRight),
            (NSRect(x:c,y:0,width:w-2*c,height:9), .bottom),
            (NSRect(x:c,y:h-9,width:w-2*c,height:9), .top),
            (NSRect(x:0,y:c,width:9,height:h-2*c), .left),
            (NSRect(x:w-9,y:c,width:9,height:h-2*c), .right)
        ]
    }
    static func resized(_ initial: NSRect, _ edge: NSCursor.FrameResizePosition,
                        _ dx: CGFloat, _ dy: CGFloat, _ minimum: NSSize) -> NSRect {
        let left = edge == .left || edge == .topLeft || edge == .bottomLeft
        let bottom = edge == .bottom || edge == .bottomLeft || edge == .bottomRight
        var frame = initial
        if edge != .top && edge != .bottom {
            frame.size.width = max(minimum.width, initial.width + (left ? -dx : dx))
            if left { frame.origin.x = initial.maxX-frame.width }
        }
        if edge != .left && edge != .right {
            frame.size.height = max(minimum.height, initial.height + (bottom ? -dy : dy))
            if bottom { frame.origin.y = initial.maxY-frame.height }
        }
        return frame
    }
    override func resetCursorRects() {
        for (rect, position) in handles {
            addCursorRect(rect, cursor: .frameResize(position: position, directions: .all))
        }
    }
    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        window.makeKey()
        let point = convert(event.locationInWindow, from:nil)
        guard let (_, edge) = handles.first(where: { $0.0.contains(point) }) else {
            window.performDrag(with:event)
            return
        }
        let initial = window.frame
        let start = window.convertPoint(toScreen:event.locationInWindow)
        while let drag = window.nextEvent(matching:[.leftMouseDragged, .leftMouseUp]) {
            if drag.type == .leftMouseUp { break }
            let current = window.convertPoint(toScreen:drag.locationInWindow)
            let frame = Self.resized(initial, edge, current.x-start.x, current.y-start.y, window.minSize)
            window.setFrame(frame, display:true)
        }
    }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        if hit is NSButton || hit is NSScrollView || hit?.enclosingScrollView != nil || (hit as? NSTextField)?.isEditable == true || hit is NSTextView { return hit }
        return self
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

}

extension HUD: SCContentSharingPickerObserver, SCStreamDelegate {
    @objc func chooseAudio() {
        if let stopping { confirmStop(stopping); return }
        if stream != nil { resetCall(); return }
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

    func resetAudio(_ message: String = "", preserve: Bool = false) {
        stream = nil
        captureActive = false
        preparing = false
        setup?.cancel()
        results.forEach { $0.cancel() }
        setup = nil
        results.removeAll()
        feed?.input.forEach { $0.finish() }
        feed = nil
        for old in analyzers { Task { await old.cancelAndFinishNow() } }
        analyzers.removeAll()
        jobs.values.forEach { $0.cancel() }
        jobs.removeAll()
        sessions.removeAll()
        anchor = nil
        panel.makeFirstResponder(nil)
        search.stringValue = ""
        lines.forEach { $0.removeFromSuperview() }
        lines.removeAll()
        rows.frame = .zero
        meter.stringValue = ""
        meter.isHidden = false
        if !preserve {
            timeline = Timeline()
            latency.title = "Last translation • —"
        } else {
            for i in timeline.phrases.indices where timeline.phrases[i].translated == nil {
                timeline.phrases[i].setTranslation(nil, failure:"Translation interrupted")
            }
        }
        audioSeconds = 0
        speechLag.title = "Speech lag estimate • —"
        pageStart = 0
        translation.stringValue = ""
        direction.stringValue = ""
        caption.stringValue = ""
        languages.forEach { $0.isEnabled = true }
        SCContentSharingPicker.shared.isActive = false
        audioItem.isEnabled = true
        idleStatus()
        pairs.removeAll()
        render()
        if !message.isEmpty { showError(message) }
    }

    func showError(_ message: String) {
        if !message.isEmpty {
            let alert = NSAlert()
            alert.messageText = message
            alert.runModal()
        }
    }

    func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        DispatchQueue.main.async { if self.stream == nil && self.stopping == nil { self.resetAudio(preserve: true) } }
    }
    func contentSharingPickerStartDidFailWithError(_ error: Error) {
        DispatchQueue.main.async { if self.stream == nil && self.stopping == nil { self.resetAudio(error.localizedDescription, preserve: true) } }
    }
    func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        DispatchQueue.main.async {
            guard self.stream == nil, self.stopping == nil, picker.isActive else { return }
            self.audioItem.title = "Preparing…"
            let config = SCStreamConfiguration()
            config.capturesAudio = true
            config.captureMicrophone = false
            config.sampleRate = 16000
            config.channelCount = 1
            config.width = 2
            config.height = 2
            let source = SCStream(filter: filter, configuration: config, delegate: self)
            self.hasCaptured = true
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
            if self.stream === source { self.resetAudio(error.localizedDescription, preserve: true) }
        }
    }

}

struct Pair: Decodable {
    let original: String
    let translation: String
}

class HUD: NSObject {
    let history = HistoryScroll()
    let rows = Rows()
    var lines = [Line]()
    var anchor: Double?
    let search = NSTextField()
    let follow = NSButton()
    let panel = HistoryPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: false)
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    var pairs = [Pair]()
    let queue = DispatchQueue(label: "audio")
    var localeID = "Auto"
    var languages = [NSMenuItem]()
    var audioSeconds = 0.0
    let speechLag = NSMenuItem(title:"Speech lag estimate • —", action:nil, keyEquivalent:"")
    let latency = NSMenuItem(title:"Last translation • —", action:nil, keyEquivalent:"")
    var captureActive = false
    var stopping: SCStream?
    var reviewing: Bool { stream == nil && !timeline.phrases.isEmpty }
    var showingCall: Bool { stream != nil || reviewing }
    var pageStart = 0
    var hasCaptured = false
    var preparing = false
    var setup: Task<Void, Never>?
    var results = [Task<Void, Never>]()
    var feed: SpeechFeed?
    var analyzers = [SpeechAnalyzer]()
    var timeline = Timeline()
    var jobs = [UUID: Task<Void, Never>]()
    var sessions = [String: TranslationSession]()
    let verification = NSTextField(labelWithString:"TRANSLATION")
    let direction = NSTextField(labelWithString: "")
    let translation = NSTextField(wrappingLabelWithString: "")
    let caption = NSTextField(wrappingLabelWithString: "")
    var stream: SCStream?
    let meter = NSTextField(labelWithString: "")
    let audioItem = NSMenuItem(title: "Choose app for audio…", action: #selector(chooseAudio), keyEquivalent: "")
    var opacity: CGFloat = 0.52
    var compact = false

    func start() {
        panel.hud = self
        history.hud = self
        history.drawsBackground = false
        history.hasVerticalScroller = true
        history.scrollerStyle = .overlay
        history.documentView = rows
        search.placeholderString = "Search • Enter for next"
        search.target = self
        search.action = #selector(locate)
        search.isAutomaticTextCompletionEnabled = false
        follow.target = self
        follow.action = #selector(live)
        follow.bezelStyle = .rounded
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
        menu.addItem(withTitle: "Reset call — stop and clear", action: #selector(resetCall), keyEquivalent: "").target = self
        menu.addItem(.separator())
        for (index, title) in ["Auto • English ⇄ Español", "English → Español", "Español → English"].enumerated() {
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
        menu.addItem(.separator())
        for (title, action) in [("Previous phrase   ⌥↑",#selector(previous)),("Next phrase   ⌥↓",#selector(next)),("Pause / resume history   ⌥Space",#selector(freeze)),("Return to live   ⌥L",#selector(live)),("Toggle bookmark   ⌥B",#selector(bookmark)),("Next bookmark",#selector(nextStar)),("Next phrase to check",#selector(nextWarning)),("Search call   ⌥F",#selector(find))] {
            menu.addItem(withTitle:title,action:action,keyEquivalent:"").target = self
        }
        speechLag.isEnabled = false
        menu.addItem(speechLag)
        latency.isEnabled = false
        menu.addItem(latency)
        item.menu = menu
        render()
        center()
        panel.orderFrontRegardless()
        DispatchQueue.global().async {
            while let line = readLine() {
                guard let rows = try? JSONDecoder().decode([Pair].self, from: Data(line.utf8)) else { continue }
                DispatchQueue.main.async { if self.stream == nil && !self.hasCaptured { self.pairs = rows; self.render() } }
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

    private var preferredWidth: CGFloat = 880
    private var expandedHeight: CGFloat = 340
    private var stripHeight: CGFloat = 112
    private var demoHeight: CGFloat = 218

    func render() {
        let screen = (panel.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x:0,y:0,width:900,height:600)
        let expanded = showingCall && !compact
        let w = min(preferredWidth, screen.width - 16)
        let strip = compact || (!showingCall && hasCaptured)
        let minimum: CGFloat = expanded ? 240 : (strip ? 112 : 218)
        let h = min(screen.height, expanded ? expandedHeight : (strip ? stripHeight : demoHeight))
        let origin = panel.frame.origin
        (panel.contentView as? DragSurface)?.onResize = nil
        panel.minSize = NSSize(width: min(560, w), height: min(minimum,h))
        panel.setFrame(NSRect(x:max(screen.minX,min(origin.x,screen.maxX-w)),
                              y:max(screen.minY,min(origin.y,screen.maxY-h)),
                              width:w,height:h), display:true)
        let view = DragSurface(frame: NSRect(x: 0, y: 0, width: w, height: h))
        view.wantsLayer = true
        view.layer?.cornerRadius = 16
        view.layer?.backgroundColor = NSColor(white: 0.055, alpha: opacity).cgColor
        panel.contentView = view
        view.onResize = { [weak self] size in
            self?.preferredWidth = size.width
            if strip { self?.stripHeight = size.height } else { self?.demoHeight = size.height }
        }
        func label(_ text: String, _ x: CGFloat, _ y: CGFloat, _ color: NSColor, header: Bool = false) {
            let field = NSTextField(wrappingLabelWithString: text)
            field.font = header ? .monospacedSystemFont(ofSize: 12, weight: .semibold) : .systemFont(ofSize: 17, weight: .medium)
            field.textColor = color
            field.frame = NSRect(x: x, y: y, width: w/2 - 36, height: header ? 20 : 46)
            field.autoresizingMask = x > w/2 ? [.minXMargin, .width] : [.width, .maxXMargin]
            field.autoresizingMask.insert(.minYMargin)
            view.addSubview(field)
        }
        if showingCall {
            let star = NSButton(title:"★ Bookmark",target:self,action:#selector(bookmark))
            if expanded {
                for control in [history, search, follow, star] as [NSView] { view.addSubview(control) }
            }
            direction.font = .monospacedSystemFont(ofSize: 12, weight: .semibold)
            direction.textColor = .systemMint
            direction.stringValue = "ORIGINAL   /   " + localeID
            verification.font = .monospacedSystemFont(ofSize: 12, weight: .semibold)
            verification.stringValue = "TRANSLATION"
            verification.textColor = .systemMint
            verification.lineBreakMode = .byTruncatingTail
            meter.textColor = .white
            meter.alignment = .right
            for field in [caption, translation] {
                field.font = .systemFont(ofSize: 18, weight: .medium)
                field.textColor = .white
            }
            for field in [direction, verification, meter, caption, translation] { view.addSubview(field) }
            view.onResize = { [weak self] size in
                guard let self else { return }
                let w = size.width, h = size.height
                self.preferredWidth = w
                if expanded {
                    self.expandedHeight = h
                    self.history.frame = NSRect(x:14,y:116,width:w-28,height:h-164)
                    self.search.frame = NSRect(x:18,y:h-37,width:min(220,w/2-104),height:24)
                    self.follow.frame = NSRect(x:w-188,y:h-40,width:170,height:30)
                    star.frame = NSRect(x:w/2-68,y:h-40,width:136,height:30)
                }
                if !expanded { self.stripHeight = h }
                let extra = expanded ? 0 : h-112
                self.direction.frame = NSRect(x:20,y:76+extra,width:w/2-36,height:20)
                self.verification.frame = NSRect(x:w/2+12,y:76+extra,width:w/2-36,height:20)
                let meterWidth = min(180,w/2-140)
                self.meter.frame = NSRect(x:w-meterWidth-20,y:76+extra,width:meterWidth,height:22)
                self.caption.frame = NSRect(x:18,y:10,width:w/2-30,height:60+extra)
                self.translation.frame = NSRect(x:w/2+10,y:10,width:w/2-30,height:60+extra)
                self.updateCaption()
            }
            view.onResize?(view.bounds.size)
            return
        }
        if hasCaptured {
            label("READY   /   NO ACTIVE CALL", 20, h-36, .systemMint, header: true)
            label("Choose app for audio… in the menu bar to start.", 20, h-96, .white)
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
