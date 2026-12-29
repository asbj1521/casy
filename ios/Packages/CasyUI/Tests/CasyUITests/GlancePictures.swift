import Foundation
import SwiftUI
import Testing

@testable import CasyUI

/// The widget (#345) drawn in each size, light, dark and with long words, into the folder
/// `CASY_SHOTS_DIR` names, to be looked at. Without one it only checks that everything draws.
@MainActor
@Test func theWidgetDrawsInEverySizeAndLook() throws {
    CasyStrings.language = "da"
    let leaf = GlanceCard.Leaf(weekday: "FRE", day: "15", month: "januar", date: "Fre. 15. jan.")
    let people = ["Sara", "Jonas", "Freja", "Emil", "Oda", "Bo", "Ida"].map { GlanceCard.Face(name: $0) }
    let cards: [(String, GlanceCard)] = [
        ("event", GlanceCard(leaf: leaf, title: "Middag", when: "19:00", place: "Hos Sara", people: Array(people.prefix(3)), line: "Fre 19:00 Middag")),
        (
            "long",
            GlanceCard(
                leaf: .init(weekday: "ONS", day: "28", month: "september", date: "Ons. 28. sep."),
                title: "Generalforsamling i andelsboligforeningen", when: "Til 30. sep", place: "Forsamlingshuset, Nørrebrogade 12",
                people: people, line: "x")
        ),
        ("ask", GlanceCard(symbol: "calendar.badge.exclamationmark", lead: CasyStrings.widgetAnswer, title: "Biograf", line: "x")),
        ("asks", GlanceCard(symbol: "calendar.badge.exclamationmark", title: CasyStrings.widgetAnswerMore(3), when: "Biograf", line: "x")),
        ("nothing", GlanceCard(symbol: "calendar.badge.plus", title: CasyStrings.widgetNothing, line: "x", isPrivate: false)),
        ("out", GlanceCard(symbol: "person.crop.circle", title: CasyStrings.widgetSignedOut, line: "x", isPrivate: false)),
    ]
    let sizes: [(GlanceSize, CGFloat, CGFloat)] = [(.small, 158, 158), (.medium, 338, 158), (.lockScreen, 172, 76)]
    func sheet(_ scheme: ColorScheme, _ text: DynamicTypeSize) -> some View {
        Grid(horizontalSpacing: 16, verticalSpacing: 16) {
            ForEach(cards, id: \.0) { _, card in
                GridRow {
                    ForEach(sizes, id: \.0) { size, width, height in
                        GlanceView(card, size: size)
                            .padding(size == .lockScreen ? 0 : 16)
                            .frame(width: width, height: height)
                            .background(Theme.card.color, in: RoundedRectangle(cornerRadius: size == .lockScreen ? 0 : 24))
                    }
                }
            }
        }
        .padding(20)
        .background(Color.gray)
        .environment(\.colorScheme, scheme)
        .environment(\.dynamicTypeSize, text)
    }
    for (name, scheme, text) in [("light", ColorScheme.light, DynamicTypeSize.large), ("dark", .dark, .large), ("largest", .light, .accessibility5)] {
        let renderer = ImageRenderer(content: sheet(scheme, text))
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        #expect(image.width > 1000)
        guard let folder = ProcessInfo.processInfo.environment["CASY_SHOTS_DIR"] else { continue }
        let file = URL(fileURLWithPath: folder).appendingPathComponent("widget-\(name).png")
        let to = try #require(CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(to, image, nil)
        CGImageDestinationFinalize(to)
    }
}
