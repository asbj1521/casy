import ImageIO
import SwiftUI
import WidgetKit

/// What the widget says (#345), in words already.
public struct GlanceCard: Sendable, Equatable {
    /// The day as a calendar leaf: "FRE", "15", "januar".
    public struct Leaf: Sendable, Equatable {
        public var weekday: String
        public var day: String
        public var month: String
        /// All of it on one line: "Fre. 15. jan."
        public var date: String

        public init(weekday: String, day: String, month: String, date: String) {
            self.weekday = weekday
            self.day = day
            self.month = month
            self.date = date
        }
    }

    public struct Face: Sendable, Equatable {
        public var name: String
        public var picture: URL?

        public init(name: String, picture: URL? = nil) {
            self.name = name
            self.picture = picture
        }
    }

    /// None when it is about no day: then `symbol`.
    public var leaf: Leaf?
    public var symbol: String
    /// Over the title, when it isn't a day: "Svar på".
    public var lead: String?
    public var title: String
    public var when: String?
    public var place: String?
    public var people: [Face]
    /// The one line over the clock: "Fre 19:00 Middag".
    public var line: String
    /// The title is an event's: hidden on a locked phone that hides such things.
    public var isPrivate: Bool

    public init(
        leaf: Leaf? = nil, symbol: String = "", lead: String? = nil, title: String, when: String? = nil, place: String? = nil,
        people: [Face] = [], line: String, isPrivate: Bool = true
    ) {
        self.leaf = leaf
        self.symbol = symbol
        self.lead = lead
        self.title = title
        self.when = when
        self.place = place
        self.people = people
        self.line = line
        self.isPrivate = isPrivate
    }
}

public enum GlanceSize: Sendable, CaseIterable {
    case small, medium, line, lockScreen
}

/// The widget in each of its sizes. The widget is the leaf, so there is no box in it. Nothing
/// is told by colour alone: iOS may draw it in one, on the Lock Screen or a tinted Home Screen.
public struct GlanceView: View {
    private let card: GlanceCard
    private let size: GlanceSize
    @Environment(\.widgetRenderingMode) private var mode
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1
    /// `scale` follows the phone's own size, not the cap in `body`: held at xxLarge's 21 over 17 here.
    private var grown: CGFloat { min(scale, 21 / 17) }

    public init(_ card: GlanceCard, size: GlanceSize) {
        self.card = card
        self.size = size
    }

    public var body: some View {
        Group {
            switch size {
            case .small: small
            case .medium: medium
            case .line: Text(card.line).privacySensitive(card.isPrivate)
            case .lockScreen: lockScreen
            }
        }
        // The day and the time are never cut: past this the box has no room for more.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size * grown, weight: weight)
    }

    // MARK: Home Screen

    private var small: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let leaf = card.leaf {
                HStack(alignment: .firstTextBaseline) {
                    weekday(leaf)
                    Spacer(minLength: 4)
                    Text(leaf.month.prefix(3)).font(font(13, .medium)).foregroundStyle(Theme.mutedForeground.color)
                }
                day(leaf, 48)
            } else {
                symbol(32)
            }
            Spacer(minLength: 2)
            title(15)
            if let when = card.when { under(when) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }

    private var medium: some View {
        HStack(alignment: .center, spacing: 18) {
            Group {
                if let leaf = card.leaf {
                    VStack(spacing: 0) {
                        weekday(leaf)
                        day(leaf, 58)
                        Text(leaf.month).font(font(14)).foregroundStyle(Theme.mutedForeground.color)
                    }
                } else {
                    symbol(44)
                }
            }
            .frame(width: 88)
            VStack(alignment: .leading, spacing: 4) {
                title(18)
                if let when = card.when { under(when) }
                if let place = card.place { under(place).privacySensitive() }
                if !card.people.isEmpty { faces.padding(.top, 6) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func weekday(_ leaf: GlanceCard.Leaf) -> some View {
        Text(leaf.weekday)
            .font(font(14, .bold))
            .tracking(1)
            .foregroundStyle(Theme.primary.color)
            .widgetAccentable()
    }

    private func day(_ leaf: GlanceCard.Leaf, _ size: CGFloat) -> some View {
        Text(leaf.day)
            .font(.system(size: size, weight: .semibold))
            .tracking(-1.5)
            .foregroundStyle(Theme.foreground.color)
            .padding(.vertical, -5)
    }

    private func symbol(_ size: CGFloat) -> some View {
        Image(systemName: card.symbol)
            .font(.system(size: size, weight: .medium))
            .foregroundStyle(Theme.primary.color)
            .widgetAccentable()
            .accessibilityHidden(true)
    }

    private func title(_ size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            if let lead = card.lead { under(lead) }
            Text(card.title)
                .font(font(size, .semibold))
                .foregroundStyle(Theme.foreground.color)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .privacySensitive(card.isPrivate)
        }
    }

    private func under(_ text: String) -> some View {
        Text(text).font(font(13)).foregroundStyle(Theme.mutedForeground.color).lineLimit(1)
    }

    private var faces: some View {
        HStack(spacing: -5) {
            ForEach(Array(card.people.prefix(card.people.count > 5 ? 4 : 5).enumerated()), id: \.offset) { index, face in
                picture(face, index)
            }
            if card.people.count > 5 {
                Text("+\(card.people.count - 4)").font(font(12, .medium)).foregroundStyle(Theme.mutedForeground.color)
                    .padding(.leading, 9)
            }
        }
        .privacySensitive()
        .accessibilityHidden(true)
    }

    @ViewBuilder private func picture(_ face: GlanceCard.Face, _ index: Int) -> some View {
        if let image = face.picture.flatMap(Self.image) {
            Image(decorative: image, scale: 1).resizable().keepingItsColours()
                .scaledToFill().frame(width: 24, height: 24).clipShape(Circle())
        } else if mode == .fullColor {
            Avatar(name: face.name, index: index)
        } else {
            // In one colour the letter would drown in its circle.
            Text(avatarLetter(face.name)).font(.system(size: 11, weight: .semibold))
                .frame(width: 24, height: 24)
                .overlay(Circle().strokeBorder(.primary.opacity(0.5)))
                .padding(.trailing, 7)
        }
    }

    private static func image(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    // MARK: Lock Screen

    private var lockScreen: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let leaf = card.leaf {
                Text(leaf.date).font(.headline).widgetAccentable()
            } else if let lead = card.lead {
                Text(lead).font(.headline).widgetAccentable()
            }
            Text(card.title).font(card.leaf == nil && card.lead == nil ? .headline : .body)
                .lineLimit(card.leaf == nil ? 2 : 1).privacySensitive(card.isPrivate)
            if card.leaf != nil {
                HStack(spacing: 4) {
                    if let when = card.when { Text(when).layoutPriority(1) }
                    if let place = card.place { Text(place).privacySensitive() }
                }
                .lineLimit(1).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

extension Image {
    /// A face stays itself on a tinted Home Screen.
    @ViewBuilder fileprivate func keepingItsColours() -> some View {
        #if os(iOS)
            self.widgetAccentedRenderingMode(.fullColor)
        #else
            self
        #endif
    }
}
