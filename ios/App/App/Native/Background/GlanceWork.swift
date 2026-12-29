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
    /// The groups' pictures, asked for once in a launch when no screen has read the groups.
    private static var groups: [String: String]?
    /// While answers pressed on the widget are on their way, it has them and nothing else does:
    /// the app started for one knows only the lists it kept, and wrote the old question back.
    static var isAhead = false

    /// At once with what is known, then with the pictures. They are fetched, and somebody who only
    /// looked in was gone before they came, which left the widget as it was the time before.
    static func write(_ events: [SuggestedEvent], asks: [EventAsk], blind: [BlindDate]) async {
        guard GlanceFile.folder != nil, !isAhead else { return }
        // Time to finish it when the app is left meanwhile.
        let held = UIApplication.shared.beginBackgroundTask()
        defer { UIApplication.shared.endBackgroundTask(held) }
        GlanceFile.write(glance(events, asks: asks, blind: blind, of: GroupsModel.shared.groups.map(links) ?? groups))
        // Also when nothing is new: one added before the app was opened, or whose redraw iOS
        // dropped, would go on saying "Log ind". It costs nothing while the app is on screen.
        WidgetCenter.shared.reloadTimelines(ofKind: GlanceFile.kind)

        let ofGroups = await groupPictures()
        guard !Task.isCancelled, !isAhead else { return }
        let whole = glance(events, asks: asks, blind: blind, of: ofGroups)
        let links = events.flatMap(\.invitees).compactMap(\.avatarUrl) + asks.flatMap(\.people).compactMap(\.avatarUrl)
            + (ofGroups.map { Array($0.values) } ?? []) + blind.compactMap(\.group.pictureUrl)
        let fetched = await keepPictures(links, for: whole)
        guard !Task.isCancelled, !isAhead else { return }
        if GlanceFile.write(whole) || fetched { WidgetCenter.shared.reloadTimelines(ofKind: GlanceFile.kind) }
    }

    private static func glance(
        _ events: [SuggestedEvent], asks: [EventAsk], blind: [BlindDate], of groupLinks: [String: String]?
    ) -> Glance {
        let now = Native.now
        let kept = GlanceFile.read()
        let ofGroups = groupLinks?.compactMapValues(name) ?? kept?.groupPictures ?? [:]
        // Asked to something: until it begins.
        let waiting =
            glanceVotes(events, now: now, title: \.shownTitle, groupPictures: ofGroups, picture: { $0.avatarUrl.flatMap(name) })
            + asks.compactMap { ask in
                guard let start = parseInstant(ask.start), let end = parseInstant(ask.end) else { return nil }
                let people = ask.people.map { GlanceEvent.Person(name: $0.name, picture: $0.avatarUrl.flatMap(name)) }
                return GlanceAsk(
                    title: CasyStrings.eventTitle(ask.title), group: ask.group.name, groupPicture: ofGroups[ask.group.id],
                    kind: ask.settings.kind, path: "/events/\(ask.id)", id: ask.id, asks: .ask,
                    dates: [GlanceDate(start: start, end: end, people: people)])
            }
            + blind.map { date in
                GlanceAsk(
                    title: date.group.name, group: date.group.name, groupPicture: date.group.pictureUrl.flatMap(name), path: "/blind/\(date.id)", id: date.id,
                    asks: .blind,
                    dates: [GlanceDate(start: date.starts, end: parseInstant(date.end) ?? date.starts)])
            }
        let coming = glanceEvents(
            events, now: now, title: \.shownTitle, groupPictures: ofGroups, picture: { $0.avatarUrl.flatMap(name) })
        return Glance(
            lang: CasyStrings.language == "en" ? .en : .da, who: AppSession.shared.whose, asks: waiting, events: coming,
            // Woken without its calendar read: the days it had.
            days: glanceDays(
                calendar: HomeModel.shared.glanceCalendar, colors: HomeModel.shared.colors, kept: kept?.days, events: events, now: now),
            groupPictures: ofGroups)
    }

    /// An answer the server has (#345): the next question at once.
    static func answered(_ answer: PushAnswer) {
        guard let kept = GlanceFile.read() else { return }
        if GlanceFile.write(kept.answered(answer)) { WidgetCenter.shared.reloadTimelines(ofKind: GlanceFile.kind) }
    }

    /// The same, said on the widget itself: before it is sent, as iOS redraws the widget when
    /// the press is over. What it showed is given back, for `askAgain`.
    static func pressed(_ answer: PushAnswer) -> Glance? {
        isAhead = true
        guard let kept = GlanceFile.read() else { return nil }
        var next = kept.answered(answer)
        next.answeredAt = Int64(Date.now.timeIntervalSince1970 * 1000)
        GlanceFile.write(next)
        return kept
    }

    /// It couldn't be sent.
    static func askAgain(_ answer: PushAnswer, before: Glance) {
        guard var now = GlanceFile.read() else { return }
        now = now.askedAgain(answer, before: before)
        now.answeredAt = nil
        GlanceFile.write(now)
        WidgetCenter.shared.reloadTimelines(ofKind: GlanceFile.kind)
    }

    static func clear() {
        groups = nil
        GlanceFile.clear()
        WidgetCenter.shared.reloadTimelines(ofKind: GlanceFile.kind)
    }

    // MARK: Pictures

    /// The links by the group's id; nil when they can't be had, and what the widget has stays.
    private static func groupPictures() async -> [String: String]? {
        if let known = GroupsModel.shared.groups { return links(known) }
        if groups == nil, let api = await Native.api(), let list = try? await api.groups() { groups = links(list) }
        return groups
    }

    private static func links(_ list: [CasyAPI.Group]) -> [String: String] {
        Dictionary(list.compactMap { group in group.pictureUrl.map { (group.id, $0) } }, uniquingKeysWith: { first, _ in first })
    }

    /// The same file whatever the link's signature; a new picture is a new address.
    private static func name(_ link: String) -> String? {
        guard let bare = link.split(separator: "?").first else { return nil }
        return SHA256.hash(data: Data(bare.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined() + ".jpg"
    }

    /// The faces the widget has room for, small, as it can't fetch any. One that can't be had
    /// is a letter there. True when there is a new one.
    private static func keepPictures(_ links: [String], for glance: Glance) async -> Bool {
        guard let folder = GlanceFile.folder else { return false }
        var fetched = false
        let wanted = Set(
            (glance.events.flatMap { $0.people.prefix(faces) } + glance.asks.flatMap(\.dates).flatMap { $0.people.prefix(faces) })
                .compactMap(\.picture) + glance.events.compactMap(\.groupPicture) + glance.asks.compactMap(\.groupPicture))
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
            if (try? small.write(to: place, options: .atomic)) != nil { fetched = true }
        }
        return fetched
    }
}
