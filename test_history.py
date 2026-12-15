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
"""
        with tempfile.TemporaryDirectory() as folder:
            script = Path(folder) / "history.swift"
            script.write_text("import Foundation\n" + model + checks)
            subprocess.run(["/usr/bin/swift", "-module-cache-path", folder, str(script)], check=True)
