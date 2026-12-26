// Draws words in Hoefler Text (which ships with macOS) as white-on-transparent PNGs.
import AppKit

let words = ["SAINT", "JOHN", "THE", "BELOVED", "DISCIPLE", "CRUCIFIED", "BEHEADED", "FLAYED", "BOILED", "IN OIL", "BOILED IN OIL", "POISONED", "SURVIVED", "APOSTLE", "EVANGELIST"]
let size: CGFloat = 800
for face in ["HoeflerText-Black"] {
    guard let font = NSFont(name: face, size: size) else { fatalError("\(face) is not installed") }
    precondition(font.fontName == face, "got \(font.fontName)")
    for word in words {
        let line = NSAttributedString(string: word, attributes: [.font: font, .foregroundColor: NSColor.white])
        let width = Int(line.size().width) + 400, height = 1200
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        let context = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.current = context
        // The baseline sits 300 px above the bottom edge of every image.
        context.cgContext.textPosition = CGPoint(x: 200, y: 300)
        CTLineDraw(CTLineCreateWithAttributedString(line), context.cgContext)
        NSGraphicsContext.restoreGraphicsState()
        let kind = word == word.uppercased() ? "caps" : "mixed"
        try rep.representation(using: .png, properties: [:])!
            .write(to: URL(fileURLWithPath: "out/\(face)-\(kind)-\(word).png"))
    }
}
