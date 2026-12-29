import ImageIO
import SwiftUI
import WidgetKit

/// What the widget shows (#345), worked out already: a poster in the app icon's letters.
public enum GlanceCard: Sendable, Equatable {
    case event(GlancePoster)
    case vote(GlancePoster)
    case calendar(GlanceCalendar)
    case answered(GlanceLetters)
    case signedOut(GlanceLetters)

    /// The paper it is printed on, so each kind is known before it is read.
    public var ground: CasyColor {
        switch self {
        case .event, .signedOut: Poster.orange
        case .vote, .answered, .calendar: Poster.paper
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

/// An answer to give on the rectangle itself.
public struct GlanceAnswer: Sendable, Equatable {
    public var words: String
    /// The yes, which stands out.
    public var isYes: Bool
    /// Pressed on the question before: it springs back as this one comes.
    public var isPressed: Bool

    public init(_ words: String, isYes: Bool = false, isPressed: Bool = false) {
        self.words = words
        self.isYes = isYes
        self.isPressed = isPressed
    }
}

/// An event, or a question whether you can.
public struct GlancePoster: Sendable, Equatable {
    public var letters: GlanceLetters
    public var title: String
    public var group: String?
    /// Where the rectangle's letters don't say it: always told, under the title.
    public var hour: String?
    /// The place.
    public var details: [String]
    /// "Dato 1 af 3".
    public var count: String?
    public var faces: [GlancePerson]
    /// Only the rectangle has room for them.
    public var answers: [GlanceAnswer]

    public init(
        letters: GlanceLetters, title: String, group: String? = nil, hour: String? = nil, details: [String] = [], count: String? = nil,
        faces: [GlancePerson] = [], answers: [GlanceAnswer] = []
    ) {
        self.letters = letters
        self.title = title
        self.group = group
        self.hour = hour
        self.details = details
        self.count = count
        self.faces = faces
        self.answers = answers
    }
}

/// A day in the calendar.
public struct GlanceNumber: Sendable, Equatable {
    public enum Mark: Sendable, Equatable { case none, agreed, vote }

    public var number: Int
    public var isToday: Bool
    public var isPast: Bool
    public var mark: Mark
    /// The calendars with something that day, "r, g, b": a dot each.
    public var dots: [String]

    public init(number: Int, isToday: Bool = false, isPast: Bool = false, mark: Mark = .none, dots: [String] = []) {
        self.number = number
        self.isToday = isToday
        self.isPast = isPast
        self.mark = mark
        self.dots = dots
    }
}

/// Something you are doing.
public struct GlanceRow: Sendable, Equatable {
    public var title: String
    public var detail: String
    /// The square's, beside the title.
    public var short: String?
    /// Its calendar's; nil is ours.
    public var color: String?
    public var isToday: Bool

    public init(_ title: String, detail: String, short: String? = nil, color: String? = nil, isToday: Bool = true) {
        self.title = title
        self.detail = detail
        self.short = short
        self.color = color
        self.isToday = isToday
    }
}

/// Today, what is on, and the weeks to come.
public struct GlanceCalendar: Sendable, Equatable {
    /// "TIRS" and "29".
    public var letters: GlanceLetters
    public var rows: [GlanceRow]
    /// The weekdays' letters.
    public var weekdays: [String]
    /// From this week on.
    public var weeks: [[GlanceNumber]]

    public init(letters: GlanceLetters, rows: [GlanceRow], weekdays: [String], weeks: [[GlanceNumber]]) {
        self.letters = letters
        self.rows = rows
        self.weekdays = weekdays
        self.weeks = weeks
    }
}

public enum GlanceSize: Sendable, CaseIterable {
    case small, medium
}

/// The poster's own colours: the icon's orange, brighter than the app's, only under big letters
/// and near black words (white small text on it can't be read). The rest is black, white and
/// greys with no colour of their own (the user's choice, 29 Dec 2026), unlike the app's warm ones.
private enum Poster {
    /// Black in dark, as the rest: then the letters are the orange.
    static let orange = CasyColor([255, 77, 0], [14, 14, 14])
    static let paper = CasyColor([255, 255, 255], [14, 14, 14])
    static let ink = CasyColor([12, 12, 12], [12, 12, 12])
    static let white = CasyColor([255, 255, 255], [255, 255, 255])
    /// On the paper, which is black in dark.
    static let words = CasyColor([12, 12, 12], [255, 255, 255])
    static let quiet = CasyColor([100, 100, 100], [172, 172, 172])
    static let past = CasyColor([150, 150, 150], [118, 118, 118])
    /// White words on it can be read.
    static let answer = CasyColor([214, 63, 0], [214, 63, 0])
    static let question = CasyColor([214, 63, 0], [255, 106, 38])
    static let bright = CasyColor([255, 106, 38], [255, 106, 38])
}

/// The widget in both its sizes, to the widget's own edges (it brings its margins). Nothing is
/// told by colour alone: on a tinted Home Screen iOS keeps only how solid each thing is.
public struct GlanceView: View {
    private let card: GlanceCard
    private let size: GlanceSize
    private let press: @MainActor (Int, AnyView) -> AnyView
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.showsWidgetContainerBackground) private var hasPaper
    @Environment(\.colorScheme) private var scheme
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1
    /// The small text's size, held where the box has no room for more (xxLarge). The letters
    /// fill the rest, whatever is left.
    private var grown: CGFloat { min(scale, 21 / 17) }

    private static let margin: CGFloat = 14

    /// `press` makes the nth answer's look a button; only the widget can, as only there is it pressed.
    public init(_ card: GlanceCard, size: GlanceSize, press: @escaping @MainActor (Int, AnyView) -> AnyView = { $1 }) {
        self.card = card
        self.size = size
        self.press = press
    }

    public var body: some View {
        Group {
            switch card {
            case .event(let poster): sheet(poster, asks: false)
            case .vote(let poster): sheet(poster, asks: true)
            case .calendar(let calendar): self.calendar(calendar)
            case .answered(let words): letters(words, question)
            case .signedOut(let words): letters(words, onOrange(Poster.white, else: Poster.bright))
            }
        }
        .padding(Self.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Colours

    /// In dark, and where iOS takes the paper away (StandBy, a tinted Home Screen), what was
    /// printed for the orange is seen on black.
    private func onOrange(_ color: CasyColor, else bare: CasyColor) -> Color {
        mode == .fullColor && hasPaper && scheme == .light ? color.color : self.bare(bare)
    }

    private func onPaper(_ color: CasyColor) -> Color { mode == .fullColor && hasPaper ? color.color : bare(color) }

    private func bare(_ color: CasyColor) -> Color {
        guard mode != .fullColor else { return CasyColor(color.dark, color.dark).color }
        // One colour: only how solid it is stays.
        return color == Poster.quiet || color == Poster.past ? .white.opacity(0.65) : .white
    }

    private var question: Color { onPaper(Poster.question) }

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
        PosterLetters(words).fill(color).clipped().widgetAccentable().invalidatableContent()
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
        let words = asks ? onPaper(Poster.words) : onOrange(Poster.ink, else: Poster.white)
        let quiet = asks ? onPaper(Poster.quiet) : onOrange(Poster.ink, else: Poster.quiet)
        let color = asks ? question : onOrange(Poster.white, else: Poster.bright)
        return VStack(alignment: .leading, spacing: size == .small ? 9 : 11) {
            if size == .small {
                lines(poster.letters, color, leads: !asks)
            } else {
                // The next question comes up from below as the one answered goes.
                changing(with: poster.letters.wide, .spring(duration: 0.45, bounce: 0.15)) {
                    line(poster.letters.wide, color).transition(.push(from: .bottom))
                }
                .clipped()
            }
            Group {
                if size == .small {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(poster.title).font(font(14, .bold))
                        if poster.group != nil {
                            group(poster, 14)
                        } else if let detail = poster.details.first ?? (asks ? poster.hour : nil) {
                            Text(detail).font(font(14)).foregroundStyle(quiet)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .minimumScaleFactor(0.78)
                } else {
                    // Both names whole and as large as each other, for as long as they can be.
                    ViewThatFits(in: .horizontal) {
                        band(poster, quiet, 17)
                        band(poster, quiet, 15)
                        band(poster, quiet, 15, people: false)
                        band(poster, quiet, 13.5, people: false)
                        band(poster, quiet, 14, people: false, whole: false)
                    }
                }
            }
            .foregroundStyle(words)
            .lineLimit(1)
            .fixedSize(horizontal: false, vertical: true)
            .privacySensitive()
            // Faded while an answer is on its way.
            .invalidatableContent()
            if size == .medium, !poster.answers.isEmpty { answers(poster.answers, words, to: poster.letters.wide) }
        }
        .accessibilityElement(children: size == .medium && !poster.answers.isEmpty ? .contain : .ignore)
        .accessibilityLabel(
            ([poster.letters.wide, poster.hour, poster.title].compactMap { $0 } + poster.details + [poster.group].compactMap { $0 }).joined(separator: ", "))
    }

    private func answers(_ answers: [GlanceAnswer], _ words: Color, to question: String) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(answers.enumerated()), id: \.offset) { index, answer in
                // A quick tap is over before it is seen, so the next question's button comes in as
                // this one was left, large and lit, and springs back. In one movement: with a
                // drawing for each, iOS took up to two seconds from one to the other.
                changing(with: question, .spring(duration: 0.7, bounce: 0.6)) {
                    press(index, AnyView(self.answer(answer, words)))
                        .transition(.asymmetric(insertion: answer.isPressed ? .scale(scale: 1.22) : .identity, removal: .identity))
                }
                .overlay {
                    sheen(question, isOn: answer.isPressed)
                }
                // Over the ones beside it.
                .zIndex(answer.isPressed ? 1 : 0)
            }
        }
        // The outer ones reach into the margin as far as the inner ones reach each other.
        .padding(.horizontal, -Self.apart / 2)
        .padding(.top, -Self.reach)
        .padding(.bottom, -Self.margin)
    }

    /// Light over the glass that slides off it, and rests outside it unseen.
    private func sheen(_ question: String, isOn: Bool) -> some View {
        GeometryReader { box in
            let away = box.size.width * 1.7
            changing(with: question, .easeOut(duration: 0.75)) {
                if isOn {
                    LinearGradient(
                        stops: [
                            .init(color: .white.opacity(0), location: 0), .init(color: .white.opacity(0.75), location: 0.4),
                            .init(color: .white.opacity(0.35), location: 0.75), .init(color: .white.opacity(0), location: 1),
                        ], startPoint: .leading, endPoint: .trailing
                    )
                    .frame(width: box.size.width * 1.5)
                    .offset(x: away)
                    .transition(.asymmetric(insertion: .offset(x: -away), removal: .identity))
                }
            }
            .frame(width: box.size.width, height: box.size.height)
        }
        .clipShape(Capsule())
        .padding(.horizontal, Self.apart / 2)
        .padding(.top, Self.reach)
        .padding(.bottom, Self.margin)
        .allowsHitTesting(false)
    }

    /// iOS only plays a widget's movement when it is one view for another inside a third, told
    /// what it moves with, and is one of SwiftUI's own (`.push`, `.scale`, `.offset`).
    private func changing(with question: String, _ animation: Animation, @ViewBuilder _ content: () -> some View) -> some View {
        ZStack { content().id(question) }.animation(animation, value: question)
    }

    private static let apart: CGFloat = 7
    /// Pressed a little above it too: the capsule is lower than a finger.
    private static let reach: CGFloat = 6

    private func answer(_ answer: GlanceAnswer, _ words: Color) -> some View {
        let isOrange = answer.isYes && mode == .fullColor
        let onOrange = hasPaper ? Color.white : Poster.ink.color
        return Text(answer.words).font(font(14, .bold)).lineLimit(1).minimumScaleFactor(0.8)
            .foregroundStyle(isOrange ? onOrange : words)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity).frame(height: 32)
            .modifier(
                DrawnGlass(
                    tint: isOrange ? (hasPaper ? Poster.answer.color : Poster.bright.color) : nil, words: words,
                    isOnWhite: mode == .fullColor && hasPaper && scheme == .light, isStrong: answer.isYes))
            .padding(.horizontal, Self.apart / 2)
            .padding(.top, Self.reach)
            .padding(.bottom, Self.margin)
            .contentShape(Rectangle())
    }

    /// Under the letters: what it is and the hour at one end, who it is with at the other (the user's choice).
    private func band(_ poster: GlancePoster, _ quiet: Color, _ points: CGFloat, people: Bool = true, whole: Bool = true) -> some View {
        let more = ([poster.hour].compactMap { $0 } + poster.details + [poster.count].compactMap { $0 }).joined(separator: ", ")
        return HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 1) {
                Text(poster.title).font(font(points, .bold))
                // As much of it as there is room for under the title: at least the hour.
                if !more.isEmpty { Text(more).font(font(14)).foregroundStyle(quiet).frame(idealWidth: 44, maxWidth: .infinity, alignment: .leading) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            group(poster, points, people: people, whole: whole).layoutPriority(1)
        }
    }

    /// The group's name and its picture, always together; without a picture, those in it where there is room.
    private func group(_ poster: GlancePoster, _ points: CGFloat, people: Bool = true, whole: Bool = true) -> some View {
        let hasPicture = poster.faces.first?.isGroup == true
        return HStack(spacing: size == .small ? 5 : 8) {
            if size == .small, hasPicture { faces(poster.faces, most: 1) }
            if let name = poster.group {
                AtMost(width: whole ? .infinity : 130) { Text(name).font(font(points, .bold)) }
            }
            if size == .medium, people || hasPicture || poster.group == nil { faces(poster.faces, most: poster.group == nil ? 4 : 3) }
        }
    }

    // MARK: The calendar

    private func calendar(_ calendar: GlanceCalendar) -> some View {
        Group {
            if size == .small {
                VStack(spacing: 7) {
                    today(calendar, rows: 2)
                    grid(calendar, weeks: calendar.rows.isEmpty ? 3 : 2).frame(height: calendar.rows.isEmpty ? 66 : 44)
                }
            } else {
                HStack(spacing: 16) {
                    // As many as there is height for.
                    ViewThatFits(in: .vertical) {
                        today(calendar, rows: 3)
                        today(calendar, rows: 2)
                        today(calendar, rows: 1)
                    }
                    .frame(maxWidth: .infinity)
                    grid(calendar, weeks: 5).frame(width: 160)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            ([calendar.letters.wide] + calendar.rows.prefix(3).map { "\($0.title) \($0.detail)" }).joined(separator: ", "))
    }

    /// The day in letters as tall as what is on leaves them, and that under it.
    private func today(_ calendar: GlanceCalendar, rows: Int) -> some View {
        let shown = Array(calendar.rows.prefix(rows))
        // Today's that there is no room for are at least counted.
        let more = calendar.rows.filter(\.isToday).count - shown.count
        return VStack(alignment: .leading, spacing: size == .small ? 7 : 8) {
            Group {
                if size == .medium, shown.count < 2 {
                    lines(calendar.letters, question, leads: false)
                } else {
                    line(calendar.letters.wide, question)
                }
            }
            .frame(minHeight: 26)
            if !shown.isEmpty {
                VStack(alignment: .leading, spacing: size == .small ? 3 : 4) {
                    ForEach(Array(shown.enumerated()), id: \.offset) { index, row in
                        self.row(row, more: index == shown.count - 1 && more > 0 ? more : 0)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .privacySensitive()
            }
        }
    }

    private func row(_ row: GlanceRow, more: Int) -> some View {
        HStack(spacing: 6) {
            Capsule().fill(dot(row.color)).frame(width: 3).padding(.vertical, 1)
            if size == .small {
                Text(row.title).font(font(13, .semibold)).foregroundStyle(onPaper(Poster.words))
                Spacer(minLength: 4)
                Text([row.short, more > 0 ? "+\(more)" : nil].compactMap { $0 }.joined(separator: "  ")).font(font(12)).foregroundStyle(onPaper(Poster.quiet)).fixedSize()
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    Text(row.title).font(font(13, .semibold)).foregroundStyle(onPaper(Poster.words))
                    Text(row.detail).font(font(11)).foregroundStyle(onPaper(Poster.quiet))
                }
                Spacer(minLength: 0)
                if more > 0 { Text(verbatim: "+\(more)").font(font(12, .semibold)).foregroundStyle(onPaper(Poster.quiet)).fixedSize() }
            }
        }
        .lineLimit(1)
    }

    /// Its calendar's colour, as in the app; ours is orange.
    private func dot(_ color: String?) -> Color {
        guard mode == .fullColor else { return .white }
        guard let color else { return Poster.bright.color }
        let parts = color.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count == 3 else { return onPaper(Poster.quiet) }
        return Color(red: parts[0] / 255, green: parts[1] / 255, blue: parts[2] / 255)
    }

    private func grid(_ calendar: GlanceCalendar, weeks: Int) -> some View {
        VStack(spacing: 0) {
            if size == .medium {
                HStack(spacing: 0) {
                    ForEach(Array(calendar.weekdays.enumerated()), id: \.offset) { _, letter in
                        Text(letter).font(.system(size: 10, weight: .bold)).foregroundStyle(onPaper(Poster.quiet)).frame(maxWidth: .infinity)
                    }
                }
                .padding(.bottom, 1)
            }
            ForEach(Array(calendar.weeks.prefix(weeks).enumerated()), id: \.offset) { _, week in
                HStack(spacing: 0) {
                    ForEach(Array(week.enumerated()), id: \.offset) { _, day in number(day).frame(maxWidth: .infinity) }
                }
                .frame(maxHeight: .infinity)
            }
        }
    }

    private func number(_ day: GlanceNumber) -> some View {
        let box = RoundedRectangle(cornerRadius: 5)
        let full = mode == .fullColor
        let words: Color =
            day.mark == .agreed && full ? Poster.ink.color
            : day.isToday && full ? (hasPaper ? Poster.paper.color : Poster.ink.color)
            : onPaper(day.isPast ? Poster.past : Poster.words)
        return VStack(spacing: 1.5) {
            Text(verbatim: "\(day.number)")
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(words)
                .frame(width: 20, height: 15)
                .background {
                    if day.mark == .agreed {
                        box.fill(full ? Poster.bright.color : .white.opacity(0.35)).widgetAccentable()
                    } else if day.isToday {
                        box.fill(full ? onPaper(Poster.words) : .white.opacity(0.2))
                    }
                    if day.mark == .vote { box.strokeBorder(full ? question : .white, lineWidth: 1.5).widgetAccentable() }
                }
                // Today with an event keeps both: the event's colour, with today's round it.
                .overlay { if day.isToday, day.mark == .agreed { box.strokeBorder(onPaper(Poster.words), lineWidth: 2) } }
            HStack(spacing: 2) {
                ForEach(Array(day.dots.prefix(3).enumerated()), id: \.offset) { _, color in
                    Circle().fill(dot(color)).frame(width: 4, height: 4)
                }
            }
            .frame(height: 4)
            .opacity(day.isPast ? 0.5 : 1)
        }
    }

    // MARK: Faces

    private static let overlap: CGFloat = 6

    private func faces(_ people: [GlancePerson], most: Int) -> some View {
        let shown = people.count > most ? most - 1 : people.count
        return HStack(spacing: -Self.overlap) {
            ForEach(Array(people.prefix(shown).enumerated()), id: \.offset) { index, face in
                // The one after it takes a bite of it: a ring in the paper's colour would show, as iOS
                // lays its own light over the paper.
                let overlaps = index < shown - 1 && (mode == .fullColor || face.picture != nil)
                picture(face, index).clipShape(Bitten(by: overlaps ? Self.overlap : nil))
            }
            if people.count > shown {
                Text(verbatim: "+\(people.count - shown)").font(font(13, .bold))
                    .foregroundStyle(card.ground == Poster.orange ? onOrange(Poster.ink, else: Poster.white) : onPaper(Poster.words))
                    .padding(.leading, 9)
            }
        }
        .fixedSize()
        .privacySensitive()
    }

    @ViewBuilder private func picture(_ face: GlancePerson, _ index: Int) -> some View {
        let side: CGFloat = !face.isGroup ? 28 : size == .small ? 18 : 36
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

/// A round picture with room cut out for the next one over it.
private struct Bitten: Shape {
    var by: CGFloat?

    func path(in rect: CGRect) -> Path {
        guard let by else { return Path(rect) }
        let next = rect.offsetBy(dx: rect.width - by, dy: 0).insetBy(dx: -2, dy: -2)
        return Path(rect).subtracting(Path(ellipseIn: next))
    }
}

/// As wide as its words, up to a limit, so what stands beside it keeps the rest.
private struct AtMost: Layout {
    let width: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let view = subviews.first else { return .zero }
        return view.sizeThatFits(ProposedViewSize(width: min(view.sizeThatFits(.unspecified).width, width, proposal.width ?? .infinity), height: nil))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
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

/// Glass drawn by hand: iOS draws nothing at all where a widget has its own (`glassEffect` and the
/// glass button styles left even the words out, iOS 27.3). Lit along the rim and from above, and
/// it swells and lights up under a finger, as Apple's does.
private struct DrawnGlass: ViewModifier {
    /// Nil is clear.
    let tint: Color?
    let words: Color
    let isOnWhite: Bool
    let isStrong: Bool
    @Environment(\.isGlancePressed) private var isPressed

    func body(content: Content) -> some View {
        content
            .background { ground }
            .overlay { rim }
            .scaleEffect(isPressed ? 1.1 : 1)
            .animation(.spring(duration: isPressed ? 0.25 : 0.7, bounce: 0.6), value: isPressed)
    }

    private var ground: some View {
        ZStack {
            if let tint { Capsule().fill(tint) } else { Capsule().fill(words.opacity(isStrong ? 0.3 : 0.1)) }
            // From above, and a little back up from below.
            Capsule().fill(
                LinearGradient(
                    stops: [
                        .init(color: .white.opacity(isOnWhite && tint == nil ? 0.7 : 0.2), location: 0),
                        .init(color: .white.opacity(0), location: 0.5),
                        .init(color: .white.opacity(isOnWhite && tint == nil ? 0.35 : 0.07), location: 1),
                    ], startPoint: .top, endPoint: .bottom))
            Capsule().fill(
                RadialGradient(colors: [glow.opacity(0.55), glow.opacity(0.12)], center: .center, startRadius: 0, endRadius: 56)
            )
            .opacity(isPressed ? 1 : 0)
        }
    }

    private var glow: Color { isOnWhite && tint == nil ? .black.opacity(0.5) : .white }

    /// Brightest where the light comes from, at the upper left, and opposite it.
    private var rim: some View {
        let light: Color = isOnWhite && tint == nil ? .black.opacity(0.35) : .white
        return Capsule().strokeBorder(
            LinearGradient(
                stops: [
                    .init(color: light.opacity(isPressed ? 1 : 0.75), location: 0),
                    .init(color: light.opacity(isPressed ? 0.5 : 0.12), location: 0.45),
                    .init(color: light.opacity(isPressed ? 0.9 : 0.45), location: 1),
                ], startPoint: .topLeading, endPoint: .bottomTrailing),
            lineWidth: 1)
    }
}

private struct Lit: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View { content.transformEnvironment(\.isGlancePressed) { $0 = $0 || isOn } }
}

extension EnvironmentValues {
    @Entry var isGlancePressed = false
}

/// The answers on the widget: the glass in them is told that it is pressed.
public struct GlancePressStyle: ButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(Lit(isOn: configuration.isPressed))
    }
}
