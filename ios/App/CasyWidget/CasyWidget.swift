import CasyCore
import CasyUI
import SwiftUI
import WidgetKit

/// The widget (#345): your next event, or the answer you owe. It reads what the app wrote
/// (`GlanceFile`) and nothing else: no login, no network.
@main
struct CasyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: GlanceFile.kind, provider: GlanceProvider()) { entry in
            GlanceWidgetView(entry: entry)
        }
        .configurationDisplayName(CasyStrings.widgetName)
        .description(CasyStrings.widgetAbout)
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryInline, .accessoryRectangular])
    }

    init() {
        // Its gallery speaks the app's language too, once the app has been opened.
        if let lang = GlanceFile.read()?.lang { CasyStrings.language = lang.rawValue }
    }
}

struct GlanceEntry: TimelineEntry {
    let date: Date
    let face: GlanceFace
    let lang: Lang
}

struct GlanceProvider: TimelineProvider {
    private static func ms(_ date: Date) -> Int64 { Int64(date.timeIntervalSince1970 * 1000) }
    private static func entry(_ glance: Glance?, _ ms: Int64) -> GlanceEntry {
        GlanceEntry(
            date: Date(timeIntervalSince1970: Double(ms) / 1000), face: glanceFace(glance, now: ms), lang: glance?.lang ?? .da)
    }

    /// Before anything is read, and in the gallery for somebody with nothing planned: a made-up dinner.
    private static func example(_ lang: Lang) -> GlanceEntry {
        let now = ms(.now)
        let day = addDays(startOfDay(now, appTimeZone), 2, appTimeZone)
        let event = GlanceEvent(
            id: "example", title: CasyStrings.widgetExample, kind: .single, start: day + 19 * 3_600_000, end: day + 22 * 3_600_000,
            people: [.init(name: "Sara"), .init(name: "Jonas"), .init(name: "Freja")])
        return GlanceEntry(date: .now, face: .event(event), lang: lang)
    }

    func placeholder(in context: Context) -> GlanceEntry { Self.example(GlanceFile.read()?.lang ?? .da) }

    func getSnapshot(in context: Context, completion: @escaping (GlanceEntry) -> Void) {
        let glance = GlanceFile.read()
        let entry = Self.entry(glance, Self.ms(.now))
        let empty = entry.face == .nothing || entry.face == .signedOut
        completion(context.isPreview && empty ? Self.example(glance?.lang ?? .da) : entry)
    }

    /// Every time its face changes, until all it knows is over; the app asks for a new one when it knows more.
    func getTimeline(in context: Context, completion: @escaping (Timeline<GlanceEntry>) -> Void) {
        let glance = GlanceFile.read()
        let entries = glanceMoments(glance, now: Self.ms(.now)).map { Self.entry(glance, $0) }
        // Nothing to read yet: look again by itself, should the app's word never arrive.
        completion(Timeline(entries: entries, policy: glance == nil ? .after(.now + 15 * 60) : .never))
    }
}

struct GlanceWidgetView: View {
    let entry: GlanceEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        // Read as it is drawn: each entry in the language it was written in.
        let _ = CasyStrings.language = entry.lang.rawValue
        let size: GlanceSize =
            switch family {
            case .systemMedium: .medium
            case .accessoryInline: .line
            case .accessoryRectangular: .lockScreen
            default: .small
            }
        GlanceView(GlanceCard(entry.face, now: Int64(entry.date.timeIntervalSince1970 * 1000), entry.lang), size: size)
            .containerBackground(for: .widget) { Theme.card.color }
            .widgetURL(URL(string: "casy://\(glancePath(entry.face))"))
    }
}
