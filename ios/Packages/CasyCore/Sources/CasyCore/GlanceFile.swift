// Where the app leaves the widget's glance (#345): one file in the App Group
// both can reach, with small pictures of the people in it beside it.

import Foundation

public enum GlanceFile {
    /// The widget's own name for itself, by which the app asks it to look again.
    public static let kind = "casy.glance"
    public static let group = "group.app.casy"

    /// Nil in a build that isn't signed (the UI tests'), which has no App Group.
    public static var folder: URL? {
        guard let shared = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else { return nil }
        return shared.appendingPathComponent("glance", isDirectory: true)
    }

    public static func read(in folder: URL? = folder) -> Glance? {
        guard let folder, let data = try? Data(contentsOf: folder.appendingPathComponent("glance.json")) else { return nil }
        return try? JSONDecoder().decode(Glance.self, from: data)
    }

    /// True when it says something new, so the widget is only asked to draw again then.
    @discardableResult
    public static func write(_ glance: Glance, in folder: URL? = folder) -> Bool {
        guard let folder, read(in: folder) != glance, let data = try? JSONEncoder().encode(glance) else { return false }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard (try? data.write(to: folder.appendingPathComponent("glance.json"), options: .atomic)) != nil else { return false }
        // Pictures of nobody in it any more.
        let used = Set(glance.events.flatMap(\.people).compactMap(\.picture))
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        where name.hasSuffix(".jpg") && !used.contains(name) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
        return true
    }

    /// Signed out: nothing of the last person is left.
    public static func clear(in folder: URL? = folder) {
        guard let folder else { return }
        try? FileManager.default.removeItem(at: folder)
    }

    public static func picture(_ name: String, in folder: URL? = folder) -> URL? {
        folder?.appendingPathComponent(name)
    }
}

/// Where a tap on the widget leads in the app.
public func glancePath(_ face: GlanceFace) -> String {
    switch face {
    case .event(let event): "/events/\(event.id)"
    case .ask(let ask, _): ask.path
    case .nothing: "/plan"
    case .signedOut: "/"
    }
}

/// When an event is, beside its day: "19:00", or how long it goes on for one over several days.
public func glanceWhen(_ event: GlanceEvent, _ lang: Lang, wholeDay: String, until: (String) -> String) -> String {
    // A vacation ends at the midnight after its last day.
    let last = event.kind == .vacation ? event.end - 1 : event.end
    if event.kind != .single, startOfDay(last, appTimeZone) > startOfDay(event.start, appTimeZone) {
        return until(formatDayMonth(isoString(last), lang))
    }
    return event.kind == .vacation ? wholeDay : formatTime(isoString(event.start))
}
