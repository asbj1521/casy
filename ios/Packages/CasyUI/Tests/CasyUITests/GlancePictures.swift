import Foundation
import SwiftUI
import Testing
import WidgetKit

@testable import CasyUI

/// The widget (#345) drawn in both sizes, light, dark and with long words, into the folder
/// `CASY_SHOTS_DIR` names, to be looked at. Without one it only checks that everything draws.
@MainActor
@Test func theWidgetDrawsInEverySizeAndLook() throws {
    CasyStrings.language = "da"
    let people = ["Sara", "Jonas", "Freja", "Emil", "Oda", "Bo", "Ida"].map { GlancePerson(name: $0) }
    // A made-up group's picture.
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("glance-group-\(UUID().uuidString).png")
    defer { try? FileManager.default.removeItem(at: file) }
    let painted = ImageRenderer(
        content: ZStack {
            Color.teal
            Circle().fill(.yellow).frame(width: 50).offset(x: 12, y: 14)
            Rectangle().fill(.indigo).frame(height: 30).offset(y: 36)
        }.frame(width: 96, height: 96))
    try write(try #require(painted.cgImage), to: file)
    let group = [GlancePerson(name: "Fredagsbar", picture: file, isGroup: true)]

    func letters(_ first: String, _ second: String, _ wide: String? = nil) -> GlanceLetters {
        GlanceLetters(first, second, wide: wide ?? "\(first) \(second)")
    }
    let (blue, green, purple) = ("37, 99, 235", "22, 163, 74", "147, 51, 234")
    func calendar(_ day: String, _ rows: [GlanceRow]) -> GlanceCalendar {
        GlanceCalendar(
            letters: letters(day, "29"), rows: rows, weekdays: ["M", "T", "O", "T", "F", "L", "S"],
            weeks: (0..<5).map { w in
                (0..<7).map { c in
                    let n = w * 7 + c + 28
                    return GlanceNumber(
                        number: n > 31 ? n - 31 : n, isToday: n == 29, isPast: n < 29, mark: n == 40 ? .agreed : n == 45 || n == 48 ? .vote : .none,
                        dots: c > 4 ? (w == 1 ? [purple] : []) : n % 3 == 0 ? [blue, green] : n % 5 == 0 ? [blue, green, purple] : n % 2 == 0 ? [blue] : [])
                }
            })
    }
    let busy = [
        GlanceRow("Tandlæge", detail: "14:00-14:30", short: "14:00", color: blue),
        GlanceRow("Middag", detail: "19:00-22:00", short: "19:00"),
        GlanceRow("Ferie", detail: "Hele dagen", color: green),
        GlanceRow("Løbetur", detail: "I morgen 10:00", short: "ons", color: purple, isToday: false),
    ]
    let answers = [GlanceAnswer("Kan ikke"), GlanceAnswer("Helst ikke"), GlanceAnswer("Kan", isYes: true)]
    let long = "Generalforsamling i andelsboligforeningen"
    let cards: [GlanceCard] = [
        .event(GlancePoster(letters: letters("søndag", "19:00"), title: "Middag", group: "Fredagsbar", details: ["Hos Sara"], faces: group)),
        // A longer name still has room on one line.
        .event(GlancePoster(letters: letters("27. feb", "20:00", "lør 27. feb"), title: "Filmaften", group: "Den Glade Filmklub", hour: "20:00", faces: group)),
        .event(GlancePoster(letters: letters("I dag", "19:00"), title: "Middag", group: "Fredagsbar", details: ["Hos Sara"], faces: Array(people.prefix(3)))),
        .event(GlancePoster(letters: letters("Lige nu", "Til 22:00"), title: "Løbetur", details: [], faces: Array(people.prefix(1)))),
        .event(
            GlancePoster(
                letters: letters("22. sep", "16:30", "ons 22. sep"), title: long, group: "Andelsboligforeningens bestyrelse",
                hour: "16:30", details: ["Forsamlingshuset, Nørrebrogade 12"], faces: people)),
        .event(GlancePoster(letters: letters("19.-22.", "jan"), title: "Sommerhus", group: "Holdet fra højskolen", details: ["Rørvig"], faces: people)),
        .vote(GlancePoster(letters: letters("Kan du", "ons 20?"), title: "Brætspilsaften", group: "Fredagsbar", hour: "18:30", count: "Dato 1 af 3", faces: group, answers: answers)),
        .vote(GlancePoster(letters: letters("Can you", "Tomorrow?"), title: long, group: "Fredagsbar", hour: "18:30", count: "Date 1 of 3", faces: people, answers: answers)),
        .calendar(calendar("tirs", busy)),
        .calendar(calendar("tirs", [GlanceRow(long, detail: "Fre 22. jan 16:30", short: "22. jan", color: blue, isToday: false)])),
        .calendar(calendar("lør", [])),
        .answered(letters("Alt er", "besvaret")), .signedOut(letters("Log", "ind")),
    ]
    // The smallest and the largest an iPhone has.
    let sizes: [(GlanceSize, CGFloat, CGFloat)] = [(.small, 158, 158), (.medium, 338, 158), (.small, 170, 170), (.medium, 364, 170)]
    func sheet(_ scheme: ColorScheme, _ mode: WidgetRenderingMode, paper: Bool) -> some View {
        Grid(horizontalSpacing: 16, verticalSpacing: 16) {
            ForEach(Array(cards.enumerated()), id: \.offset) { _, card in
                GridRow {
                    ForEach(Array(sizes.enumerated()), id: \.offset) { _, size in
                        // The widest with its answers under a finger.
                        GlanceView(card, size: size.0).environment(\.isGlancePressed, size.1 == 364)
                            .frame(width: size.1, height: size.2)
                            .background(paper ? card.ground.color : Color(white: 0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 24))
                    }
                }
            }
        }
        .padding(20)
        .background(Color(red: 0.72, green: 0.8, blue: 0.83))
        .environment(\.colorScheme, scheme)
        .environment(\.widgetRenderingMode, mode)
    }
    // The last as on a tinted Home Screen, where iOS takes the paper away and the colours out.
    for (name, scheme, mode, paper) in [
        ("light", ColorScheme.light, WidgetRenderingMode.fullColor, true), ("dark", .dark, .fullColor, true), ("tinted", .dark, .accented, false),
    ] {
        let renderer = ImageRenderer(content: sheet(scheme, mode, paper: paper))
        renderer.scale = 1.5
        let image = try #require(renderer.cgImage)
        #expect(image.width > 1000)
        guard let folder = ProcessInfo.processInfo.environment["CASY_SHOTS_DIR"] else { continue }
        try write(image, to: URL(fileURLWithPath: folder).appendingPathComponent("widget-\(name).png"))
    }
}

/// The font is in the package, and its letters are the widths they are on the icon.
@Test func thePostersLettersAreThere() {
    #expect(PosterLetters("VI").width < PosterLetters("LIGE EN DAG").width)
    #expect(PosterLetters("SØNDAG").width > 1.5)
    let box = CGRect(x: 10, y: 20, width: 140, height: 50)
    let drawn = PosterLetters("FREDAG").path(in: box).boundingRect
    #expect(abs(drawn.minX - 10) < 0.5 && abs(drawn.maxX - 150) < 0.5 && abs(drawn.maxY - 70) < 2 && abs(drawn.minY - 20) < 2)
}

private func write(_ image: CGImage, to file: URL) throws {
    let to = try #require(CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil))
    CGImageDestinationAddImage(to, image, nil)
    #expect(CGImageDestinationFinalize(to))
}
