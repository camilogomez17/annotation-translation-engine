"""Exercise the Swift history model without opening a window or capturing audio."""
import subprocess
import tempfile
import unittest
from pathlib import Path


class HistoryTests(unittest.TestCase):
    def test_retention_corrections_and_clear(self):
        source = Path(__file__).with_name("Overlay.swift").read_text()
        model = source[source.index("struct Phrase {"):source.index("extension HUD {", source.index("struct Timeline {"))]
        checks = """
var call = Timeline()
func phrase(_ n: Int, final: Bool) -> Phrase {
    Phrase(start: Double(n), end: Double(n+1), language: "es",
           words: "Prueba", confidence: 0.9, final: final)
}
for i in 0..<600 { precondition(call.insert(phrase(i, final: true))) }
precondition(call.phrases.count == 600 && call.phrases.first?.start == 0)
precondition(call.insert(phrase(600, final: false)))
call.phrases[600].star = true
let draft = call.phrases[600].id
precondition(call.insert(phrase(600, final: true)))
precondition(call.phrases.count == 601 && call.phrases[600].star)
precondition(!call.phrases.contains { $0.id == draft })
precondition(!call.insert(phrase(600, final: false)))
call = Timeline()
precondition(call.phrases.isEmpty)
func candidate(_ start: Double, _ end: Double, _ lang: String, _ words: String, _ score: Double, _ final: Bool = true) -> Phrase {
    Phrase(start: start, end: end, language: lang, words: words, confidence: score, final: final)
}
let sentence = candidate(0,6,"en","The meeting is Friday at ten in the morning",0.80)
precondition(call.insert(sentence))
call.phrases[0].star = true
call.phrases[0].translated = "La reunión es el viernes a las diez de la mañana"
_ = call.insert(candidate(2,3,"es","viernes",0.92))
precondition(call.phrases.first?.id == sentence.id && call.phrases[0].star && call.phrases[0].translated != nil, "Nested result erased a sentence")
precondition(!call.insert(candidate(0,6,"es","viernes",0.99,false)))
precondition(call.insert(candidate(6,8,"es","Muchas gracias",0.95)))
precondition(call.phrases.last?.language == "es")
precondition(call.resumeOffset == 8)
precondition(!call.insert(candidate(6,8,"en","many thanks",0.96)))
let original = call.phrases[1]
precondition(call.insert(candidate(6,8,"es","Muchas gracias.",0.97)))
precondition(call.phrases[1].alternatives.contains(original.words))
precondition(call.index(of: original) == nil)
precondition(call.insert(candidate(8,10,"en","Welcome",0.75)))
precondition(call.insert(candidate(8,10,"es","Bienvenido",0.95)))
precondition(call.phrases.last?.alternatives == ["Welcome"])
call = Timeline()
for n in 0..<3600 { precondition(call.insert(phrase(n, final:true))) }
for n in [0,16,1800,3599] {
    let window = call.window(around:n)
    precondition(window.count == 32 && window.contains(n))
    precondition(call.index(of:call.phrases[n]) == n)
}
precondition(call.resumeOffset == 3600)
call = Timeline()
precondition(call.resumeOffset == 0 && call.window(around:0).isEmpty)

precondition(Comparison.flags("0.5 milligrams every 8 hours", "0,5 miligramos cada 8 horas").isEmpty)
precondition(Comparison.flags("No tengo dolor", "I don’t have pain").isEmpty)
precondition(Comparison.flags("No tengo dolor", "I have pain") == ["negation"])
precondition(Comparison.flags("No fever", "Sin fiebre").isEmpty)
precondition(Comparison.flags("5 mg", "50 mg") == ["numbers"])
precondition(Comparison.flags("5 mg", "5 mcg") == ["units"])
precondition(Comparison.flags("5 mg and 2 mL", "5 ml y 2 mg") == ["units"])
precondition(Comparison.flags("2 tablets", "2 tabletas").isEmpty)
precondition(Comparison.flags("10 mg twice", "10 dos veces") == ["units"])
precondition(Comparison.flags("10 10", "10") == ["numbers"])
precondition(Comparison.flags("120/80", "120/90") == ["numbers"])
precondition(Comparison.flags("never 5 mg", "50 g") == ["numbers","units","negation"])
var review = candidate(0,2,"en","No pain",0.5)
review.setTranslation("Dolor")
precondition(review.warnings == ["negation"])
review.setTranslation("Sin dolor")
var meds = candidate(0,2,"en","Ibuprofen 200 mg and metformin 500 mg",0.1)
meds.setTranslation("Ibuprofen 200 mg y metformin 500 mg")
precondition(meds.translated == "Ibuprofeno 200 mg y metformina 500 mg" && meds.warnings.isEmpty)
meds.setTranslation("Aspirina 200 mg y metformina 500 mg")
precondition(meds.warnings == ["medication"])
for (en, es) in MedicationGlossary.names {
    precondition(MedicationGlossary.translate(en, output:en, target:"es").text == es)
    precondition(MedicationGlossary.translate(es, output:es, target:"en").text == en)
}
precondition(MedicationGlossary.translate("paracetamol", output:"paracetamol", target:"en").text == "acetaminophen")
precondition(MedicationGlossary.translate("insulinoma", output:"insulinoma", target:"es").text == "insulinoma")
precondition(review.warnings.isEmpty)
review.setTranslation("Dolor")
precondition(review.warnings == ["negation"])
review.setTranslation(nil)
precondition(review.warnings == ["translation unavailable"])
let strong = candidate(0,1,"es","Hola",0.95)
precondition(strong.warnings.isEmpty)

"""
        with tempfile.TemporaryDirectory() as folder:
            script = Path(folder) / "history.swift"
            script.write_text("import Foundation\n" + model + checks)
            subprocess.run(["/usr/bin/swift", "-module-cache-path", folder, str(script)], check=True)
