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
        // Asked to something: until it begins.
        let waiting =
            glanceVotes(events, now: now, title: \.shownTitle)
            + asks.compactMap { ask in
                parseInstant(ask.start).map { GlanceAsk(title: CasyStrings.eventTitle(ask.title), path: "/events/\(ask.id)", until: $0) }
            }
            + blind.map { GlanceAsk(title: $0.group.name, path: "/blind/\($0.id)", until: $0.starts) }
        let glance = Glance(
            lang: CasyStrings.language == "en" ? .en : .da, asks: waiting,
            events: glanceEvents(events, now: now, title: \.shownTitle, picture: { $0.avatarUrl.flatMap(name) }))
        await keepPictures(of: events, for: glance)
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
    private static func keepPictures(of events: [SuggestedEvent], for glance: Glance) async {
        guard let folder = GlanceFile.folder else { return }
        let wanted = Set(glance.events.flatMap { $0.people.prefix(faces) }.compactMap(\.picture))
        let links = Dictionary(
            events.flatMap(\.invitees).compactMap { person in person.avatarUrl.flatMap { link in name(link).map { ($0, link) } } },
            uniquingKeysWith: { first, _ in first })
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
