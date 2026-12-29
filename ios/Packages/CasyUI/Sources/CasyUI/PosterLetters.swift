import CoreText
import SwiftUI

/// Words in the app icon's letters (Anton, `docs/brand/README.md`), stretched until they fill
/// the whole box, as on the icon.
struct PosterLetters: Shape {
    /// Standing on y = 0 and going up to -1; how wide that makes them is `width`.
    private let letters: Path
    let width: CGFloat

    init(_ words: String) {
        guard let font = Self.font else {
            letters = Path()
            width = 1
            return
        }
        let height = CTFontGetCapHeight(font)
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: words.uppercased(), attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]))
        let drawn = CGMutablePath()
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var places = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(), &glyphs)
            CTRunGetPositions(run, CFRange(), &places)
            for (glyph, place) in zip(glyphs, places) {
                guard let outline = CTFontCreatePathForGlyph(font, glyph, nil) else { continue }
                drawn.addPath(outline, transform: CGAffineTransform(translationX: place.x, y: place.y))
            }
        }
        // Edge to edge: without the air beside the first and the last letter.
        let box = drawn.boundingBoxOfPath
        letters = Path(drawn).applying(CGAffineTransform(scaleX: 1 / height, y: -1 / height).translatedBy(x: -box.minX, y: 0))
        width = box.isEmpty ? 1 : box.width / height
    }

    func path(in rect: CGRect) -> Path {
        letters.applying(
            CGAffineTransform(translationX: rect.minX, y: rect.maxY).scaledBy(x: rect.width / width, y: rect.height))
    }

    /// Read once from the package; the font needs no registering for its outlines.
    private nonisolated(unsafe) static let font: CTFont? = {
        guard let url = Bundle.module.url(forResource: "Anton", withExtension: "ttf"),
            let made = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor], let first = made.first
        else { return nil }
        return CTFontCreateWithFontDescriptor(first, 100, nil)
    }()
}
