import CasyAPI
import CasyCore
import CasyUI
import CryptoKit
import UIKit
import WidgetKit

/// What the widget shows (#345), written where it can read it whenever the app knows something
/// new, and emptied on signing out. The widget has no login and moves on by itself (`Glance`).
@MainActor
enum GlanceWork {
    private static let faces = 5

    static func write(_ events: [SuggestedEvent], asks: [EventAsk], blind: [BlindDate]) async {
        guard GlanceFile.folder != nil else { return }
        let now = Native.now
        let kept = GlanceFile.read()
        // Asked to something: until it begins.
        let waiting =
            glanceVotes(events, now: now, title: \.shownTitle, picture: { $0.avatarUrl.flatMap(name) })
            + asks.compactMap { ask in
                guard let start = parseInstant(ask.start), let end = parseInstant(ask.end) else { return nil }
                let people = ask.people.map { GlanceEvent.Person(name: $0.name, picture: $0.avatarUrl.flatMap(name)) }
                return GlanceAsk(
                    title: CasyStrings.eventTitle(ask.title), group: ask.group.name, kind: ask.settings.kind, path: "/events/\(ask.id)",
                    dates: [GlanceDate(start: start, end: end, people: people)])
            }
            + blind.map { date in
                GlanceAsk(
                    title: date.group.name, group: date.group.name, path: "/blind/\(date.id)",
                    dates: [GlanceDate(start: date.starts, end: parseInstant(date.end) ?? date.starts)])
            }
        let coming = glanceEvents(events, now: now, title: \.shownTitle, picture: { $0.avatarUrl.flatMap(name) })
        // Woken without its calendar read: the one it had.
        let own = HomeModel.shared.glanceCalendar
        let glance = Glance(
            lang: CasyStrings.language == "en" ? .en : .da, asks: waiting, events: coming,
            items: glanceItems(calendar: own?.items ?? kept?.items ?? [], events: events, coming: coming, now: now, title: \.shownTitle),
            colors: own?.colors ?? kept?.colors ?? [:])
        let links = events.flatMap(\.invitees).compactMap(\.avatarUrl) + asks.flatMap(\.people).compactMap(\.avatarUrl)
        await keepPictures(links, for: glance)
        guard !Task.isCancelled else { return }
        GlanceFile.write(glance)
        // Also when nothing is new: one added before the app was opened, or whose redraw iOS
        // dropped, would go on saying "Log ind". It costs nothing while the app is on screen.
        WidgetCenter.shared.reloadTimelines(ofKind: GlanceFile.kind)
    }

    static func clear() {
        GlanceFile.clear()
        WidgetCenter.shared.reloadTimelines(ofKind: GlanceFile.kind)
    }

    // MARK: Pictures

    /// The same file whatever the link's signature; a new picture is a new address.
    private static func name(_ link: String) -> String? {
        guard let bare = link.split(separator: "?").first else { return nil }
        return SHA256.hash(data: Data(bare.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined() + ".jpg"
    }

    /// The faces the widget has room for, small, as it can't fetch any. One that can't be had
    /// is a letter there.
    private static func keepPictures(_ links: [String], for glance: Glance) async {
        guard let folder = GlanceFile.folder else { return }
        let wanted = Set(
            (glance.events.flatMap { $0.people.prefix(faces) } + glance.asks.flatMap(\.dates).flatMap { $0.people.prefix(faces) })
                .compactMap(\.picture))
        let links = Dictionary(links.compactMap { link in name(link).map { ($0, link) } }, uniquingKeysWith: { first, _ in first })
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for file in wanted {
            let place = folder.appendingPathComponent(file)
            guard !FileManager.default.fileExists(atPath: place.path), let url = links[file].flatMap(URL.init(string:)),
                let image = await PictureMemory.load(url), !Task.isCancelled
            else { continue }
            let side: CGFloat = 96
            let scale = side / CGFloat(max(1, min(image.width, image.height)))
            let drawn = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let small = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).jpegData(withCompressionQuality: 0.8) { _ in
                UIImage(cgImage: image).draw(
                    in: CGRect(origin: CGPoint(x: (side - drawn.width) / 2, y: (side - drawn.height) / 2), size: drawn))
            }
            try? small.write(to: place, options: .atomic)
        }
    }
}
