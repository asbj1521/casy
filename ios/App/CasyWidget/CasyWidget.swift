import AppIntents
import CasyCore
import CasyUI
import SwiftUI
import WidgetKit

/// The widget (#345): a poster of your next event, the answer you owe or your calendar, by itself
/// or as chosen (`ChooseGlance`). It reads what the app wrote
/// (`GlanceFile`) and nothing else: no login, no network.
@main
struct CasyWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: GlanceFile.kind, intent: ChooseGlance.self, provider: GlanceProvider()) { entry in
            GlanceWidgetView(entry: entry)
        }
        .configurationDisplayName(CasyStrings.widgetName)
        .description(CasyStrings.widgetAbout)
        .supportedFamilies([.systemSmall, .systemMedium])
        // The letters fill it, with margins of their own.
        .contentMarginsDisabled()
    }

    init() {
        // Its gallery speaks the app's language too, once the app has been opened.
        if let lang = GlanceFile.read()?.lang { CasyStrings.language = lang.rawValue }
    }
}

struct GlanceEntry: TimelineEntry {
    let date: Date
    let face: CasyCore.GlanceFace
    let glance: Glance?
    /// The answer just pressed, on the question before.
    var pressed: PushButton?
    var lang: Lang { glance?.lang ?? .da }
}

struct GlanceProvider: AppIntentTimelineProvider {
    private static func ms(_ date: Date) -> Int64 { Int64(date.timeIntervalSince1970 * 1000) }
    private static func entry(_ glance: Glance?, _ ms: Int64, _ choice: GlanceChoice) -> GlanceEntry {
        GlanceEntry(
            date: Date(timeIntervalSince1970: Double(ms) / 1000), face: glanceFace(glance, now: ms, choice), glance: glance)
    }

    /// Before anything is read, and in the gallery for somebody not signed in: a made-up dinner.
    private static func example(_ kept: Glance?) -> GlanceEntry {
        let now = ms(.now)
        let day = addDays(startOfDay(now, appTimeZone), 2, appTimeZone)
        let event = GlanceEvent(
            id: "example", title: CasyStrings.widgetExample, kind: .single, start: day + 19 * 3_600_000, end: day + 22 * 3_600_000,
            people: [.init(name: "Sara"), .init(name: "Jonas"), .init(name: "Freja")])
        return GlanceEntry(date: .now, face: .event(event), glance: Glance(lang: kept?.lang ?? .da, asks: [], events: [event]))
    }

    func placeholder(in context: Context) -> GlanceEntry { Self.example(GlanceFile.read()) }

    func snapshot(for configuration: ChooseGlance, in context: Context) async -> GlanceEntry {
        let glance = GlanceFile.read()
        let entry = Self.entry(glance, Self.ms(.now), configuration.show.choice)
        return context.isPreview && entry.face == .signedOut ? Self.example(glance) : entry
    }

    /// Every time it looks different, two weeks ahead; the app asks for a new one when it knows more.
    func timeline(for configuration: ChooseGlance, in context: Context) async -> Timeline<GlanceEntry> {
        let glance = GlanceFile.read()
        let now = Self.ms(.now)
        if let glance, glance.isJustPressed(now) {
            var next = Self.entry(glance, now, configuration.show.choice)
            next.pressed = glance.justPressed(now, configuration.show.choice)
            // The app asks for the rest in a few seconds; by itself, should it not get to.
            return Timeline(entries: [next], policy: .after(.now + 5 * 60))
        }
        let entries = glanceMoments(glance, now: now).map { Self.entry(glance, $0, configuration.show.choice) }
        // At the end of the days drawn it goes on from there. Nothing to read yet: look again by
        // itself, should the app's word never arrive.
        return Timeline(entries: entries, policy: glance == nil ? .after(.now + 15 * 60) : .atEnd)
    }
}

struct GlanceWidgetView: View {
    let entry: GlanceEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        // Read as it is drawn: each entry in the language it was written in.
        let _ = CasyStrings.language = entry.lang.rawValue
        let card = GlanceCard(entry.face, of: entry.glance, now: Int64(entry.date.timeIntervalSince1970 * 1000), entry.lang, pressed: entry.pressed)
        GlanceView(card, size: family == .systemMedium ? .medium : .small) { index, look in
            guard case .ask(let ask) = entry.face, ask.buttons.indices.contains(index),
                let carried = ask.carried(Int64(entry.date.timeIntervalSince1970 * 1000), who: entry.glance?.who)
            else { return look }
            // Never a `Toggle`, though iOS dims one at once: the next question was ready in a tenth
            // of a second, and stood unseen behind it until something else moved, seconds later.
            return AnyView(Button(intent: AnswerVote(ask.buttons[index], carried, name: ask.title)) { look }.buttonStyle(GlancePressStyle()))
        }
            .containerBackground(for: .widget) { card.ground.color }
            .widgetURL(URL(string: "casy://\(glancePath(entry.face))"))
    }
}
