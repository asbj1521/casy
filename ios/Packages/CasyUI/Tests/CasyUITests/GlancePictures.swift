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
    let blue = GlanceTone(fill: CasyColor([219, 232, 254], [18, 39, 74]), words: CasyColor([42, 94, 177], [96, 165, 250]), bar: CasyColor([59, 130, 246], [59, 130, 246]))
    let green = GlanceTone(fill: CasyColor([220, 246, 229], [10, 59, 28]), words: CasyColor([24, 142, 68], [74, 222, 128]), bar: CasyColor([34, 197, 94], [34, 197, 94]))
    let orange = GlanceTone(fill: CasyColor([252, 228, 216], [70, 26, 4]), words: CasyColor([168, 63, 9], [250, 136, 72]), bar: CasyColor([234, 88, 12], [234, 88, 12]))
    let letters = ["M", "T", "O", "T", "F", "L", "S"]
    func week(_ first: Int, today: Int = 11, shown: Int? = nil) -> [GlanceNumber] {
        letters.enumerated().map { i, letter in
            GlanceNumber(number: first + i, letter: letter, isToday: first + i == today, isShown: first + i == shown, isWeekend: i > 4)
        }
    }
    func lines(_ first: Int, _ from: Double) -> [GlanceDay.Hour] {
        (0..<8).map { .init(label: String(format: "%02d:00", (first + $0) % 24), from: from + Double($0)) }
    }
    let dinner = GlanceDay(
        name: "fredag 15. jan.", week: week(11, shown: 15), title: "Middag", time: "19:00-22:00", group: "Fredagsbar", place: "Hos Sara", hours: 3,
        people: Array(people.prefix(3)), lines: lines(19, 0),
        blocks: [.init(title: "Arbejde", from: -10, hours: 9.6, left: 0, width: 1, tone: blue)])
    let short = GlanceDay(
        name: "onsdag 28. september", week: week(26, today: 28, shown: 28), title: "Generalforsamling i andelsboligforeningen",
        time: "16:30-17:00", group: "Andelsboligforeningens bestyrelse", place: "Forsamlingshuset, Nørrebrogade 12", hours: 0.5, people: people, lines: lines(16, -0.5),
        blocks: [.init(title: "Kor", from: 1.5, hours: 2, left: 0.5, width: 0.5, tone: green)])
    func vote(_ number: Int, _ total: Int, title: String = "Brætspilsaften", group: String? = "Fredagsbar") -> GlanceVote {
        GlanceVote(
            title: title, group: group, count: total > 1 ? CasyStrings.voteDateOf(number, total) : nil, number: number, total: total,
            date: "Ons. 20. jan.", time: "18:30-22:00", people: Array(people.prefix(total)))
    }
    let near = [
        GlanceWeek(
            days: week(11),
            bars: (0..<5).map { .init(label: "Arbejde", lane: 0, from: $0, to: $0, tone: blue) } + [
                .init(label: "Kor", lane: 1, from: 2, to: 2, tone: green), .init(label: "Middag", lane: 1, from: 4, to: 4, tone: orange),
            ]),
        GlanceWeek(
            days: week(18),
            bars: [
                .init(label: "Ferie i Rørvig", lane: 0, from: 1, to: 4, tone: green),
                .init(label: "Brætspil", lane: 1, from: 2, to: 2, tone: orange, pencil: true),
            ]),
    ]
    // Six weeks, the most a month has.
    let month = (0..<6).map { w in
        letters.enumerated().map { c, letter in
            let n = w * 7 + c - 5
            return GlanceNumber(
                number: n, letter: letter, isToday: n == 11, isWeekend: c > 4, inMonth: n > 0 && n < 32,
                mark: n == 15 ? .agreed : n == 20 ? .vote : .none, dots: c < 5 ? (n % 3 == 0 ? [blue, green] : [blue]) : [])
        }
    }
    let cards: [GlanceCard] = [
        .day(dinner), .day(short), .vote(vote(1, 3)),
        .vote(vote(1, 1, title: "Generalforsamling i andelsboligforeningen", group: nil)),
        .month(GlanceMonth(name: "Januar", weeks: month, near: near)),
        .trip(
            GlanceTrip(
                weekday: "TIRS", day: "19", title: "Sommerhus", when: "Til 22. jan.", group: "Holdet fra højskolen", place: "Rørvig", people: people,
                week: GlanceWeek(days: week(18), bars: [.init(label: "Sommerhus", lane: 0, from: 1, to: 4, tone: orange)]))),
        .word(symbol: "person.crop.circle", CasyStrings.widgetSignedOut), .word(symbol: "checkmark.circle", CasyStrings.widgetAnswered),
    ]
    // The smallest and the largest an iPhone has.
    let sizes: [(GlanceSize, CGFloat, CGFloat)] = [(.small, 158, 158), (.medium, 338, 158), (.small, 170, 170), (.medium, 364, 170)]
    func sheet(_ scheme: ColorScheme, _ mode: WidgetRenderingMode) -> some View {
        Grid(horizontalSpacing: 16, verticalSpacing: 16) {
            ForEach(Array(cards.enumerated()), id: \.offset) { _, card in
                GridRow {
                    ForEach(Array(sizes.enumerated()), id: \.offset) { _, size in
                        GlanceView(card, size: size.0)
                            .frame(width: size.1, height: size.2)
                            .background(Theme.background.color)
                            .clipShape(RoundedRectangle(cornerRadius: 24))
                    }
                }
            }
        }
        .padding(20)
        .background(Color.gray)
        .environment(\.colorScheme, scheme)
        .environment(\.widgetRenderingMode, mode)
    }
    // The last as on a tinted Home Screen, where iOS then takes the colours out.
    for (name, scheme, mode) in [("light", ColorScheme.light, WidgetRenderingMode.fullColor), ("dark", .dark, .fullColor), ("tinted", .dark, .accented)] {
        let renderer = ImageRenderer(content: sheet(scheme, mode))
        renderer.scale = 1.5
        let image = try #require(renderer.cgImage)
        #expect(image.width > 1000)
        guard let folder = ProcessInfo.processInfo.environment["CASY_SHOTS_DIR"] else { continue }
        let file = URL(fileURLWithPath: folder).appendingPathComponent("widget-\(name).png")
        let to = try #require(CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(to, image, nil)
        CGImageDestinationFinalize(to)
    }
}
