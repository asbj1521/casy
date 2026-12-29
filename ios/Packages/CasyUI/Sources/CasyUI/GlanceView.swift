import ImageIO
import SwiftUI
import WidgetKit

/// What the widget shows (#345), worked out already: a poster in the app icon's letters.
public enum GlanceCard: Sendable, Equatable {
    case event(GlancePoster)
    case vote(GlancePoster)
    case month(GlanceMonth)
    case answered(GlanceLetters)
    case signedOut(GlanceLetters)

    /// The paper it is printed on, so each kind is known before it is read.
    public var ground: CasyColor {
        switch self {
        case .event, .signedOut: Poster.orange
        case .vote, .answered: Poster.cream
        case .month: Poster.black
        }
    }
}

/// The big letters: two lines in the square, one in the rectangle.
public struct GlanceLetters: Sendable, Equatable {
    public var first: String
    public var second: String
    public var wide: String

    public init(_ first: String, _ second: String, wide: String) {
        self.first = first
        self.second = second
        self.wide = wide
    }
}

public struct GlancePerson: Sendable, Equatable {
    public var name: String
    public var picture: URL?
    /// The group's own picture, in place of the people.
    public var isGroup: Bool

    public init(name: String, picture: URL? = nil, isGroup: Bool = false) {
        self.name = name
        self.picture = picture
        self.isGroup = isGroup
    }
}

/// An event, or a question whether you can.
public struct GlancePoster: Sendable, Equatable {
    public var letters: GlanceLetters
    public var title: String
    public var group: String?
    /// The hour and the place, where the letters don't say it. Only the rectangle has room.
    public var details: [String]
    /// "Dato 1 af 3".
    public var count: String?
    public var faces: [GlancePerson]

    public init(
        letters: GlanceLetters, title: String, group: String? = nil, details: [String] = [], count: String? = nil,
        faces: [GlancePerson] = []
    ) {
        self.letters = letters
        self.title = title
        self.group = group
        self.details = details
        self.count = count
        self.faces = faces
    }
}

/// A day in the month.
public struct GlanceNumber: Sendable, Equatable {
    public enum Mark: Sendable, Equatable { case none, agreed, vote }

    public var number: Int
    public var isToday: Bool
    public var isPast: Bool
    public var mark: Mark
    /// Something of your own that day.
    public var isBusy: Bool

    public init(number: Int, isToday: Bool = false, isPast: Bool = false, mark: Mark = .none, isBusy: Bool = false) {
        self.number = number
        self.isToday = isToday
        self.isPast = isPast
        self.mark = mark
        self.isBusy = isBusy
    }
}

public struct GlanceMonth: Sendable, Equatable {
    public var name: String
    /// Three letters, for the rectangle's side.
    public var short: String
    /// Nothing is planned, and a tap finds a day.
    public var finds: Bool
    /// The weekdays' letters.
    public var letters: [String]
    /// Nil where the week has another month's day.
    public var weeks: [[GlanceNumber?]]

    public init(name: String, short: String, finds: Bool = true, letters: [String], weeks: [[GlanceNumber?]]) {
        self.name = name
        self.short = short
        self.finds = finds
        self.letters = letters
        self.weeks = weeks
    }
}

public enum GlanceSize: Sendable, CaseIterable {
    case small, medium
}

/// The poster's own colours: the icon's orange, brighter than the app's, only under big letters
/// and near black words (white small text on it can't be read).
private enum Poster {
    static let orange = CasyColor([255, 77, 0], [255, 77, 0])
    static let cream = CasyColor([255, 244, 234], [23, 18, 14])
    static let black = CasyColor([23, 18, 14], [23, 18, 14])
    static let ink = CasyColor([28, 13, 5], [28, 13, 5])
    /// On the cream, which is black in dark.
    static let words = CasyColor([28, 13, 5], [251, 244, 238])
    static let quiet = CasyColor([107, 85, 72], [185, 173, 163])
    static let question = CasyColor([214, 63, 0], [255, 106, 38])
    /// White words on it can be read.
    static let answer = CasyColor([214, 63, 0], [214, 63, 0])
    static let white = CasyColor([255, 255, 255], [255, 255, 255])
    static let paper = CasyColor([251, 244, 238], [251, 244, 238])
    static let dim = CasyColor([148, 136, 127], [148, 136, 127])
    static let bright = CasyColor([255, 106, 38], [255, 106, 38])
}

/// The widget in both its sizes, to the widget's own edges (it brings its margins). Nothing is
/// told by colour alone: on a tinted Home Screen iOS keeps only how solid each thing is.
public struct GlanceView: View {
    private let card: GlanceCard
    private let size: GlanceSize
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.showsWidgetContainerBackground) private var hasPaper
    @Environment(\.colorScheme) private var scheme
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1
    /// The small text's size, held where the box has no room for more (xxLarge). The letters
    /// fill the rest, whatever is left.
    private var grown: CGFloat { min(scale, 21 / 17) }

    private static let margin: CGFloat = 14

    public init(_ card: GlanceCard, size: GlanceSize) {
        self.card = card
        self.size = size
    }

    public var body: some View {
        Group {
            switch card {
            case .event(let poster): sheet(poster, asks: false)
            case .vote(let poster): sheet(poster, asks: true)
            case .month(let month): self.month(month)
            case .answered(let words): letters(words, question)
            case .signedOut(let words): letters(words, onOrange(Poster.white, else: Poster.bright))
            }
        }
        .padding(Self.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Colours

    /// Where iOS takes the paper away (StandBy, a tinted Home Screen), what was printed for the
    /// orange is seen on black.
    private func onOrange(_ color: CasyColor, else bare: CasyColor) -> Color {
        mode == .fullColor && hasPaper ? color.color : self.bare(bare)
    }

    private func onCream(_ color: CasyColor) -> Color { mode == .fullColor && hasPaper ? color.color : bare(color) }

    private func bare(_ color: CasyColor) -> Color {
        guard mode != .fullColor else { return CasyColor(color.dark, color.dark).color }
        // One colour: only how solid it is stays.
        return color == Poster.quiet || color == Poster.dim ? .white.opacity(0.65) : .white
    }

    private var question: Color { onCream(Poster.question) }

    private func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size * grown, weight: weight) }

    // MARK: Letters

    /// Alone, over all of it.
    private func letters(_ words: GlanceLetters, _ color: Color) -> some View {
        Group {
            if size == .small { lines(words, color, leads: false) } else { line(words.wide, color) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(words.wide)
    }

    private func line(_ words: String, _ color: Color) -> some View {
        // The stroke through an Ø goes past the other letters, into what is under them.
        PosterLetters(words).fill(color).clipped().widgetAccentable()
    }

    /// Two lines as wide as each other. The day is the taller one, whether it `leads` or ends,
    /// but less so when the other is a short word its letters would be squeezed flat in.
    private func lines(_ words: GlanceLetters, _ color: Color, leads: Bool) -> some View {
        let first = PosterLetters(words.first)
        let second = PosterLetters(words.second)
        let gap: CGFloat = 6
        return GeometryReader { box in
            let share = (1 / first.width) / (1 / first.width + 1 / second.width)
            let room = box.size.height - gap
            VStack(spacing: gap) {
                first.fill(color).clipped().frame(height: room * (0.7 * (leads ? 0.58 : 0.42) + 0.3 * share))
                second.fill(color).clipped()
            }
        }
        .widgetAccentable()
    }

    // MARK: An event or a question

    private func sheet(_ poster: GlancePoster, asks: Bool) -> some View {
        let words = asks ? onCream(Poster.words) : onOrange(Poster.ink, else: Poster.paper)
        let quiet = asks ? onCream(Poster.quiet) : onOrange(Poster.ink, else: Poster.quiet)
        let color = asks ? question : onOrange(Poster.white, else: Poster.bright)
        return VStack(alignment: .leading, spacing: 9) {
            if size == .small { lines(poster.letters, color, leads: !asks) } else { line(poster.letters.wide, color) }
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    let title = Text(poster.title).font(font(size == .small ? 15 : 17, .bold)).foregroundStyle(words)
                    if size == .medium, let count = poster.count {
                        // Only beside a title it leaves whole.
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                title
                                Text(count).font(font(13)).foregroundStyle(quiet)
                            }
                            title
                        }
                    } else {
                        title
                    }
                    under(poster).font(font(size == .small ? 13 : 14)).foregroundStyle(quiet)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.78)
                .privacySensitive()
                Spacer(minLength: 0)
                // The square has room for one picture: the group's.
                if size == .medium || poster.faces.first?.isGroup == true {
                    faces(poster.faces, most: asks ? 3 : 4)
                }
                if asks, size == .medium { answer }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            ([poster.letters.wide, poster.title] + [poster.group].compactMap { $0 } + poster.details).joined(separator: ", "))
    }

    /// The group first and strongest; what is after it is cut before it is.
    @ViewBuilder private func under(_ poster: GlancePoster) -> some View {
        let rest = size == .medium ? poster.details.joined(separator: ", ") : poster.group == nil ? poster.details.first ?? "" : ""
        let group = poster.group ?? ""
        if !(group + rest).isEmpty {
            Text(group).fontWeight(.semibold) + Text((group.isEmpty || rest.isEmpty ? "" : "  ") + rest)
        }
    }

    private var answer: some View {
        Text(CasyStrings.eventsAnswerNow)
            .font(font(15, .bold))
            .foregroundStyle(mode == .fullColor ? (hasPaper ? Color.white : Poster.ink.color) : .white)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 15)
            .frame(height: 36)
            .background {
                Capsule().fill(mode == .fullColor ? (hasPaper ? Poster.answer.color : Poster.bright.color) : .white.opacity(0.25))
            }
    }

    // MARK: The month

    @ViewBuilder private func month(_ month: GlanceMonth) -> some View {
        let orange = mode == .fullColor ? Poster.bright.color : .white
        Group {
            if size == .small {
                VStack(spacing: 7) {
                    HStack(spacing: 8) {
                        line(month.name, orange)
                        if month.finds { plus(orange, 20) }
                    }
                    .frame(height: 25)
                    grid(month, letters: false)
                }
            } else {
                HStack(spacing: 18) {
                    VStack(alignment: .leading, spacing: 9) {
                        line(month.short, orange)
                        if month.finds { plus(orange, 26) }
                    }
                    .frame(width: 104)
                    grid(month, letters: true)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(month.finds ? CasyStrings.widgetNothing : month.name)
    }

    /// As heavy as the letters it stands beside.
    private func plus(_ color: Color, _ side: CGFloat) -> some View {
        ZStack {
            Rectangle().frame(width: side, height: side * 0.3)
            Rectangle().frame(width: side * 0.3, height: side)
        }
        .foregroundStyle(color)
        .widgetAccentable()
    }

    private func grid(_ month: GlanceMonth, letters: Bool) -> some View {
        VStack(spacing: 0) {
            if letters {
                HStack(spacing: 0) {
                    ForEach(Array(month.letters.enumerated()), id: \.offset) { _, letter in
                        Text(letter).font(.system(size: 11, weight: .bold)).foregroundStyle(bare(Poster.dim)).frame(maxWidth: .infinity)
                    }
                }
                .padding(.bottom, 2)
            }
            ForEach(Array(month.weeks.enumerated()), id: \.offset) { _, week in
                HStack(spacing: 0) {
                    ForEach(Array(week.enumerated()), id: \.offset) { _, day in
                        ZStack { if let day { number(day, wide: letters) } }.frame(maxWidth: .infinity)
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
    }

    private func number(_ day: GlanceNumber, wide: Bool) -> some View {
        let box = RoundedRectangle(cornerRadius: wide ? 6 : 5)
        let full = mode == .fullColor
        let filled = day.isToday || day.mark == .agreed
        return Text(verbatim: "\(day.number)")
            .font(.system(size: wide ? 14 : 12, weight: .bold))
            .foregroundStyle(filled && full ? Poster.ink.color : bare(day.isPast ? Poster.dim : Poster.paper))
            .frame(maxWidth: wide ? 30 : 20, maxHeight: wide ? 23 : 19)
            .background {
                if day.mark == .agreed {
                    box.fill(full ? Poster.bright.color : .white.opacity(0.35)).widgetAccentable()
                } else if day.isToday {
                    box.fill(full ? Poster.paper.color : .white.opacity(0.2))
                }
                if day.mark == .vote { box.strokeBorder(full ? Poster.bright.color : .white, lineWidth: 1.5).widgetAccentable() }
            }
            // Today with an event keeps both: the event's colour, with today's round it.
            .overlay { if day.isToday, day.mark == .agreed { box.strokeBorder(bare(Poster.paper), lineWidth: 2) } }
            .overlay {
                // Close under its own number, so it isn't taken for a line over the next week's.
                if day.isBusy, !filled, day.mark == .none {
                    Capsule().fill(bare(Poster.dim)).frame(width: 7, height: 1.5).offset(y: wide ? 8 : 6.5)
                }
            }
    }

    // MARK: Faces

    private func faces(_ people: [GlancePerson], most: Int) -> some View {
        let shown = people.count > most ? most - 1 : people.count
        return HStack(spacing: -6) {
            ForEach(Array(people.prefix(shown).enumerated()), id: \.offset) { index, face in
                picture(face, index).padding(2).background { if mode == .fullColor, hasPaper { Circle().fill(card.ground.color) } }.padding(-2)
            }
            if people.count > shown {
                Text(verbatim: "+\(people.count - shown)").font(font(13, .bold))
                    .foregroundStyle(card.ground == Poster.orange ? onOrange(Poster.ink, else: Poster.paper) : onCream(Poster.words))
                    .padding(.leading, 9)
            }
        }
        .fixedSize()
        .privacySensitive()
        // The orange is as bright in dark, and so are the faces on it.
        .environment(\.colorScheme, card.ground == Poster.orange && hasPaper ? .light : scheme)
    }

    @ViewBuilder private func picture(_ face: GlancePerson, _ index: Int) -> some View {
        let side: CGFloat = !face.isGroup ? 28 : size == .small ? 30 : 34
        if let image = face.picture.flatMap(Self.image) {
            Image(decorative: image, scale: 1).resizable().keepingItsColours()
                .scaledToFill().frame(width: side, height: side).clipShape(Circle())
        } else if mode == .fullColor {
            Avatar(name: face.name, index: index).scaleEffect(28 / 24).frame(width: 28, height: 28)
        } else {
            // In one colour the letter would drown in its circle. The rings stand side by side.
            Text(avatarLetter(face.name)).font(.system(size: 12, weight: .semibold))
                .frame(width: 24, height: 24)
                .overlay(Circle().strokeBorder(.white.opacity(0.5)))
                .padding(.trailing, 5)
        }
    }

    private static func image(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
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
