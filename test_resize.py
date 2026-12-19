"""Check panel geometry without opening a window."""
import subprocess
import tempfile
import unittest
from pathlib import Path


class ResizeTests(unittest.TestCase):
    def test_edges_and_corners(self):
        source = Path(__file__).with_name("Overlay.swift").read_text()
        start = source.index("    static func resized(")
        method = source[start:source.index("    override func resetCursorRects", start)]
        checks = """
let original = NSRect(x:100,y:100,width:700,height:300)
let minimum = NSSize(width:560,height:112)
func check(_ edge: NSCursor.FrameResizePosition, _ x:CGFloat, _ y:CGFloat, _ w:CGFloat, _ h:CGFloat) {
    precondition(Geometry.resized(original,edge,20,30,minimum) == NSRect(x:x,y:y,width:w,height:h))
}
check(.top,100,100,700,330)
check(.bottom,100,130,700,270)
check(.left,120,100,680,300)
check(.right,100,100,720,300)
check(.topLeft,120,100,680,330)
check(.topRight,100,100,720,330)
check(.bottomLeft,120,130,680,270)
check(.bottomRight,100,130,720,270)
let small = Geometry.resized(original,.bottomLeft,900,900,minimum)
precondition(small.size == minimum && small.maxX == original.maxX && small.maxY == original.maxY)
print("Geometry passed")
"""
        with tempfile.TemporaryDirectory() as folder:
            script = Path(folder) / "resize.swift"
            script.write_text("import AppKit\nenum Geometry {\n" + method + "}\n" + checks)
            output = subprocess.check_output(["/usr/bin/swift", "-module-cache-path", folder, str(script)])
            self.assertIn(b"Geometry passed", output)
