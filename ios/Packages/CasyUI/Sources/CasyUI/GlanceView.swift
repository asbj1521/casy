import ImageIO
import SwiftUI
import WidgetKit

/// What the widget shows (#345), worked out already: a small copy of a place in the app.
public enum GlanceCard: Sendable, Equatable {
    case day(GlanceDay)
    case trip(GlanceTrip)
    case vote(GlanceVote)
    case month(GlanceMonth)
    /// Signed out, or nothing to answer: a symbol and a word.
    case word(symbol: String, String)
}

public struct GlancePerson: Sendable, Equatable {
    public var name: String
    public var picture: URL?

    public init(name: String, picture: URL? = nil) {
        self.name = name
        self.picture = picture
    }
}

/// A calendar's colour as its events are drawn: the tint, the words on it and the bar beside.
public struct GlanceTone: Sendable, Equatable {
    public var fill: CasyColor
    public var words: CasyColor
    public var bar: CasyColor

    public init(fill: CasyColor, words: CasyColor, bar: CasyColor) {
        self.fill = fill
        self.words = words
        self.bar = bar
    }
}

/// A day's number in a week or the month.
public struct GlanceNumber: Sendable, Equatable {
    public enum Mark: Sendable, Equatable { case none, agreed, vote }

    public var number: Int
    /// Its weekday's letter.
    public var letter: String
    public var isToday: Bool
    /// The day the widget is about.
    public var isShown: Bool
    public var isWeekend: Bool
    /// False for a neighbouring month's day.
    public var inMonth: Bool
    public var mark: Mark
    /// The calendars that have something that day.
    public var dots: [GlanceTone]

    public init(
        number: Int, letter: String, isToday: Bool = false, isShown: Bool = false, isWeekend: Bool = false, inMonth: Bool = true,
        mark: Mark = .none, dots: [GlanceTone] = []
    ) {
        self.number = number
        self.letter = letter
        self.isToday = isToday
        self.isShown = isShown
        self.isWeekend = isWeekend
        self.inMonth = inMonth
        self.mark = mark
        self.dots = dots
    }
}

/// The day view, around the event. Times are hours from the event's beginning.
public struct GlanceDay: Sendable, Equatable {
    public struct Block: Sendable, Equatable {
        public var title: String
        public var from: Double
        public var hours: Double
        /// Where across the day it is, and how much of it it takes.
        public var left: Double
        public var width: Double
        public var tone: GlanceTone

        public init(title: String, from: Double, hours: Double, left: Double, width: Double, tone: GlanceTone) {
            self.title = title
            self.from = from
            self.hours = hours
            self.left = left
            self.width = width
            self.tone = tone
        }
    }

    public struct Hour: Sendable, Equatable {
        public var label: String
        public var from: Double

        public init(label: String, from: Double) {
            self.label = label
            self.from = from
        }
    }

    /// "fredag 15. jan."
    public var name: String
    public var week: [GlanceNumber]
    public var title: String
    public var time: String
    public var group: String?
    public var place: String?
    public var hours: Double
    public var people: [GlancePerson]
    public var lines: [Hour]
    /// What else you have that day.
    public var blocks: [Block]

    public init(
        name: String, week: [GlanceNumber], title: String, time: String, group: String? = nil, place: String? = nil, hours: Double,
        people: [GlancePerson] = [], lines: [Hour], blocks: [Block] = []
    ) {
        self.name = name
        self.week = week
        self.title = title
        self.time = time
        self.group = group
        self.place = place
        self.hours = hours
        self.people = people
        self.lines = lines
        self.blocks = blocks
    }
}

/// A week of the month with its events under the numbers.
public struct GlanceWeek: Sendable, Equatable {
    public struct Bar: Sendable, Equatable {
        public var label: String
        public var lane: Int
        public var from: Int
        public var to: Int
        public var tone: GlanceTone
        /// A vote's date: only pencilled in.
        public var pencil: Bool

        public init(label: String, lane: Int, from: Int, to: Int, tone: GlanceTone, pencil: Bool = false) {
            self.label = label
            self.lane = lane
            self.from = from
            self.to = to
            self.tone = tone
            self.pencil = pencil
        }
    }

    public var days: [GlanceNumber]
    public var bars: [Bar]

    public init(days: [GlanceNumber], bars: [Bar] = []) {
        self.days = days
        self.bars = bars
    }
}

/// An event of several days: its leaf, and its week.
public struct GlanceTrip: Sendable, Equatable {
    public var weekday: String
    public var day: String
    public var title: String
    public var when: String
    public var group: String?
    public var place: String?
    public var people: [GlancePerson]
    public var week: GlanceWeek

    public init(
        weekday: String, day: String, title: String, when: String, group: String? = nil, place: String? = nil,
        people: [GlancePerson] = [], week: GlanceWeek
    ) {
        self.weekday = weekday
        self.day = day
        self.title = title
        self.when = when
        self.group = group
        self.place = place
        self.people = people
        self.week = week
    }
}

/// A vote's card, or something else you are asked to.
public struct GlanceVote: Sendable, Equatable {
    public var title: String
    public var group: String?
    /// "Dato 1 af 3" and where that is; nil when there is one date only.
    public var count: String?
    public var number: Int
    public var total: Int
    public var date: String
    public var time: String
    public var people: [GlancePerson]

    public init(
        title: String, group: String? = nil, count: String? = nil, number: Int = 1, total: Int = 1, date: String, time: String,
        people: [GlancePerson] = []
    ) {
        self.title = title
        self.group = group
        self.count = count
        self.number = number
        self.total = total
        self.date = date
        self.time = time
        self.people = people
    }
}

public struct GlanceMonth: Sendable, Equatable {
    public var name: String
    /// Nothing is planned, and a tap finds a day.
    public var finds: Bool
    /// The whole month, for the small one.
    public var weeks: [[GlanceNumber]]
    /// This week and the next, for the wide one.
    public var near: [GlanceWeek]

    public init(name: String, finds: Bool = true, weeks: [[GlanceNumber]], near: [GlanceWeek]) {
        self.name = name
        self.finds = finds
        self.weeks = weeks
        self.near = near
    }
}

public enum GlanceSize: Sendable, CaseIterable {
    case small, medium
}

/// The widget in both its sizes, to the widget's own edges (it brings its margins). Nothing is
/// told by colour alone: on a tinted Home Screen iOS keeps only how solid each thing is.
public struct GlanceView: View {
    private let card: GlanceCard
    private let size: GlanceSize
    @Environment(\.widgetRenderingMode) private var mode
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1
    /// The text's size, held where the box has no room for more (xxLarge).
    private var grown: CGFloat { min(scale, 21 / 17) }
    /// In a grid, which has less.
    private var gridGrown: CGFloat { min(scale, 1.1) }

    public init(_ card: GlanceCard, size: GlanceSize) {
        self.card = card
        self.size = size
    }

    public var body: some View {
        Group {
            switch (card, size) {
            case (.day(let day), .small): smallDay(day)
            case (.day(let day), .medium): mediumDay(day)
            case (.trip(let trip), .small): smallTrip(trip)
            case (.trip(let trip), .medium): mediumTrip(trip)
            case (.vote(let vote), .small): smallVote(vote)
            case (.vote(let vote), .medium): mediumVote(vote)
            case (.month(let month), .small): smallMonth(month)
            case (.month(let month), .medium): mediumMonth(month)
            case (.word(let symbol, let text), _): word(symbol, text)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size * grown, weight: weight) }
    private func gridFont(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size * gridGrown, weight: weight) }

    /// A filled shape under words: in one colour it is thinned, or the words would drown in it.
    private func fill(_ color: CasyColor, _ thin: Double = 0.2) -> Color {
        mode == .fullColor ? color.color : Color.primary.opacity(thin)
    }

    private var line: some View { Rectangle().fill(Theme.border.color).frame(height: 1) }

    // MARK: The day

    private func smallDay(_ day: GlanceDay) -> some View {
        VStack(spacing: 0) {
            Text(day.name)
                .font(font(14, .semibold))
                .foregroundStyle(Theme.primary.color)
                .widgetAccentable()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity)
                .frame(height: 34)
            line
            hours(day, gutter: 42 * gridGrown, labels: 11)
        }
        .accessibilityElement(children: .combine)
    }

    private func mediumDay(_ day: GlanceDay) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(Array(day.week.enumerated()), id: \.offset) { _, number in
                    VStack(spacing: 1) {
                        letter(number)
                        circled(number, size: 28, font: 16)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 9)
            .padding(.bottom, 5)
            line
            hours(day, gutter: 54 * gridGrown, labels: 12)
        }
        .accessibilityElement(children: .combine)
    }

    /// The hours with the event as the day view pencils it, what else you have behind it.
    private func hours(_ day: GlanceDay, gutter: CGFloat, labels: CGFloat) -> some View {
        GeometryReader { box in
            // The event's words always have room: a short one is drawn on taller hours.
            let under = [day.group, day.place].compactMap { $0 }.count
            let words = CGFloat(44 + 16 * (size == .small ? under : min(under, 1))) * grown
            let hour = min(max(words / max(day.hours, 0.25), 30), 60)
            let top: CGFloat = 20
            let tall = max(day.hours * hour, words)
            let width = box.size.width - gutter - 8
            ZStack(alignment: .topLeading) {
                ForEach(Array(day.lines.enumerated()), id: \.offset) { _, line in
                    let y = top + line.from * hour
                    // One cut in half says nothing.
                    if y > 6, y < box.size.height - 8 {
                        Text(line.label)
                            .font(gridFont(labels).monospacedDigit())
                            .foregroundStyle(Theme.mutedForeground.color)
                            .frame(width: gutter - 4, height: 16, alignment: .trailing)
                            .offset(y: y - 8)
                        // In one colour the event isn't solid, and they would run through its words.
                        if mode == .fullColor || y <= top || y >= top + tall {
                            self.line.frame(width: box.size.width - gutter).offset(x: gutter, y: y)
                        }
                    }
                }
                ForEach(Array(day.blocks.enumerated()), id: \.offset) { _, block in
                    let from = top + block.from * hour
                    let until = from + block.hours * hour
                    // Named where its name is whole.
                    own(block, height: max(block.hours * hour - 2, 18), named: until > 20 && from < box.size.height - 18)
                        .frame(width: max(0, width * block.width - 2))
                        .offset(x: gutter + 2 + width * block.left, y: from + 1)
                }
                event(day)
                    .frame(width: width, height: tall, alignment: .topLeading)
                    .background {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Theme.primary.color.opacity(0.2))
                            .strokeBorder(Theme.primary.color, lineWidth: 2)
                            .widgetAccentable()
                    }
                    // Solid, so what is behind doesn't run into its words.
                    .background(Theme.background.color.opacity(mode == .fullColor ? 1 : 0))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .offset(x: gutter + 2, y: top)
            }
            .frame(width: box.size.width, height: box.size.height, alignment: .topLeading)
            .clipped()
        }
    }

    private func event(_ day: GlanceDay) -> some View {
        HStack(alignment: .top, spacing: 6) {
            VStack(alignment: .leading, spacing: 0) {
                Text(day.title).font(font(size == .small ? 15 : 16, .bold)).privacySensitive()
                Text(day.time).font(font(13).monospacedDigit())
                if size == .small {
                    if let group = day.group { Text(group).font(font(13, .semibold)).privacySensitive() }
                    if let place = day.place { Text(place).font(font(13)).privacySensitive() }
                } else if day.group != nil || day.place != nil {
                    // Wider than it is high. A long group cuts the place, not itself.
                    (Text(day.group ?? "").fontWeight(.semibold) + Text((day.group == nil ? "" : "  ") + (day.place ?? "")))
                        .font(font(13)).privacySensitive()
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .foregroundStyle(Theme.primary.color)
            if size == .medium {
                Spacer(minLength: 0)
                faces(day.people, most: 4).padding(.top, 2)
            }
        }
        .padding(.horizontal, size == .small ? 7 : 8)
        .padding(.top, 4)
    }

    private func own(_ block: GlanceDay.Block, height: CGFloat, named: Bool) -> some View {
        RoundedRectangle(cornerRadius: 5)
            .fill(fill(block.tone.fill, 0.15))
            .overlay(alignment: .leading) {
                Capsule().fill(block.tone.bar.color).frame(width: 3).padding(.vertical, 2).padding(.leading, 2)
            }
            // At its end, where it is seen: it began above.
            .overlay(alignment: block.from < 0 ? .bottomLeading : .topLeading) {
                Text(named ? block.title : "")
                    .font(gridFont(12, .semibold))
                    .lineLimit(1)
                    .foregroundStyle(block.tone.words.color)
                    .padding(.leading, 9)
                    .padding(.vertical, 1)
                    .privacySensitive()
            }
            .frame(height: height)
    }

    // MARK: Numbers

    private func letter(_ number: GlanceNumber) -> some View {
        Text(number.letter)
            .font(gridFont(11, .medium))
            .foregroundStyle(number.isWeekend ? Theme.mutedForeground.color : Theme.foreground.color)
    }

    /// A day of the week over the hours, as `WeekStrip`: the one shown filled, orange if today.
    private func circled(_ number: GlanceNumber, size: CGFloat, font: CGFloat) -> some View {
        let filled = number.isShown
        return Text(verbatim: "\(number.number)")
            .font(gridFont(font, filled || number.isToday ? .semibold : .regular))
            .foregroundStyle(
                filled && mode == .fullColor
                    ? (number.isToday ? Color.white : Theme.background.color)
                    : number.isToday ? Theme.primary.color : number.isWeekend ? Theme.mutedForeground.color : Theme.foreground.color)
            .frame(width: size, height: size)
            .background { if filled { Circle().fill(fill(number.isToday ? Theme.cta : Theme.foreground, 0.25)).widgetAccentable() } }
    }

    // MARK: The month

    private func smallMonth(_ month: GlanceMonth) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(month.name).font(gridFont(16, .bold)).foregroundStyle(Theme.foreground.color)
                Spacer(minLength: 0)
                if month.finds {
                    Image(systemName: "plus").font(gridFont(14, .semibold)).foregroundStyle(Theme.primary.color).widgetAccentable()
                }
            }
            .padding(.horizontal, 5)
            .padding(.bottom, 3)
            HStack(spacing: 0) {
                ForEach(Array((month.weeks.first ?? []).enumerated()), id: \.offset) { _, day in
                    Text(day.letter).font(.system(size: 10, weight: .medium)).foregroundStyle(Theme.mutedForeground.color)
                        .frame(maxWidth: .infinity)
                }
            }
            ForEach(Array(month.weeks.enumerated()), id: \.offset) { _, week in
                HStack(spacing: 0) {
                    ForEach(Array(week.enumerated()), id: \.offset) { _, day in
                        ZStack { if day.inMonth { small(day) } }.frame(maxWidth: .infinity)
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 12)
        .padding(.bottom, 9)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(month.finds ? CasyStrings.widgetNothing : month.name)
    }

    private func small(_ day: GlanceNumber) -> some View {
        Text(verbatim: "\(day.number)")
            .font(.system(size: 12, weight: day.isToday || day.mark != .none ? .bold : .regular))
            .foregroundStyle(
                day.isToday && mode == .fullColor
                    ? .white
                    : day.mark != .none ? Theme.primary.color : day.isWeekend ? Theme.mutedForeground.color : Theme.foreground.color)
            .frame(width: 19, height: 19)
            .background {
                if day.isToday {
                    Circle().fill(fill(Theme.cta, 0.3)).widgetAccentable()
                } else if day.mark == .agreed {
                    Circle().fill(Theme.primary.color.opacity(0.18))
                } else if day.mark == .vote {
                    Circle().strokeBorder(Theme.primary.color, lineWidth: 1.5)
                }
            }
            .overlay(alignment: .bottom) {
                if !day.isToday, day.mark == .none, !day.dots.isEmpty {
                    HStack(spacing: 1.5) {
                        ForEach(Array(day.dots.prefix(3).enumerated()), id: \.offset) { _, tone in
                            Circle().fill(tone.bar.color).frame(width: 3, height: 3)
                        }
                    }
                }
            }
    }

    private func mediumMonth(_ month: GlanceMonth) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(Array((month.near.first?.days ?? []).enumerated()), id: \.offset) { _, day in
                    letter(day).frame(maxWidth: .infinity)
                }
            }
            .padding(.bottom, 2)
            ForEach(Array(month.near.enumerated()), id: \.offset) { _, week in
                line
                self.week(week, lanes: 2).frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .padding(.horizontal, 6)
        .padding(.top, 9)
        .padding(.bottom, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(month.finds ? CasyStrings.widgetNothing : month.name)
    }

    /// A week of the home page's month: the numbers, and a tinted chip or bar for each event.
    private func week(_ week: GlanceWeek, lanes: Int) -> some View {
        VStack(spacing: 1) {
            HStack(spacing: 0) {
                ForEach(Array(week.days.enumerated()), id: \.offset) { _, day in
                    Text(verbatim: "\(day.number)")
                        .font(gridFont(15, day.isToday ? .semibold : .regular))
                        .foregroundStyle(
                            day.isToday && mode == .fullColor ? .white : day.isWeekend ? Theme.mutedForeground.color : Theme.foreground.color)
                        .frame(width: 24, height: 24)
                        .background { if day.isToday { Circle().fill(fill(Theme.cta, 0.3)).widgetAccentable() } }
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, 2)
            GeometryReader { box in
                let column = box.size.width / 7
                ForEach(Array(week.bars.filter { $0.lane < lanes }.enumerated()), id: \.offset) { _, bar in
                    chip(bar)
                        .frame(width: column * CGFloat(bar.to - bar.from + 1) - 2)
                        .offset(x: column * CGFloat(bar.from) + 1, y: CGFloat(bar.lane) * 18)
                }
            }
            .frame(height: CGFloat(lanes) * 18)
        }
    }

    private func chip(_ bar: GlanceWeek.Bar) -> some View {
        let shape = RoundedRectangle(cornerRadius: 4)
        return Text(bar.label)
            .font(.system(size: 11, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .foregroundStyle(bar.pencil ? Theme.primary.color : bar.tone.words.color)
            .privacySensitive()
            .padding(.horizontal, 2.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 16)
            .background {
                if bar.pencil {
                    shape.fill(Theme.primary.color.opacity(0.1))
                        .overlay(shape.strokeBorder(Theme.primary.color, style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
                } else {
                    shape.fill(fill(bar.tone.fill, 0.18))
                }
            }
    }

    // MARK: An event of several days

    private func smallTrip(_ trip: GlanceTrip) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            leaf(trip, 54)
            Spacer(minLength: 4)
            named(trip, 16)
            faces(trip.people, most: 4).padding(.top, 6)
        }
        .padding(15)
        .accessibilityElement(children: .combine)
    }

    private func mediumTrip(_ trip: GlanceTrip) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                leaf(trip, 46)
                named(trip, 17)
                Spacer(minLength: 0)
                faces(trip.people, most: 4)
            }
            .padding(.horizontal, 8)
            Spacer(minLength: 4)
            HStack(spacing: 0) {
                ForEach(Array(trip.week.days.enumerated()), id: \.offset) { _, day in letter(day).frame(maxWidth: .infinity) }
            }
            week(trip.week, lanes: 2)
        }
        .padding(.horizontal, 6)
        .padding(.top, 13)
        .padding(.bottom, 4)
        .accessibilityElement(children: .combine)
    }

    private func named(_ trip: GlanceTrip, _ size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(trip.title).font(font(size, .semibold)).foregroundStyle(Theme.foreground.color).privacySensitive()
            if let group = trip.group { Text(group).font(font(13)).foregroundStyle(Theme.foreground.color).privacySensitive() }
            HStack(spacing: 4) {
                Text(trip.when).layoutPriority(1)
                if self.size == .medium, let place = trip.place { Text(place).privacySensitive() }
            }
            .font(font(13))
            .foregroundStyle(Theme.mutedForeground.color)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.85)
    }

    /// The day as the event's own page has it.
    private func leaf(_ trip: GlanceTrip, _ side: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: side * 0.27, style: .continuous)
        return VStack(spacing: 0) {
            Text(trip.weekday).font(.system(size: side * 0.24, weight: .bold)).foregroundStyle(Theme.primary.color).widgetAccentable()
            Text(trip.day).font(.system(size: side * 0.46, weight: .semibold)).foregroundStyle(Theme.foreground.color)
        }
        .frame(width: side, height: side * 1.06)
        .background(shape.fill(fill(Theme.card, 0.15)))
        .overlay(shape.strokeBorder(Theme.border.color))
    }

    // MARK: The vote

    private func smallVote(_ vote: GlanceVote) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 0) {
                Text(vote.title).font(font(15, .semibold)).foregroundStyle(Theme.foreground.color)
                if let group = vote.group { Text(group).font(font(12)).foregroundStyle(Theme.mutedForeground.color) }
            }
            .lineLimit(1).minimumScaleFactor(0.8).privacySensitive()
            .padding(.horizontal, 3)
            if vote.total > 1 { segments(vote) }
            voteCard(vote, answer: true)
        }
        .padding(12)
        .padding(.top, 1)
        .accessibilityElement(children: .combine)
    }

    private func mediumVote(_ vote: GlanceVote) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                Text(vote.title).font(font(16, .semibold)).foregroundStyle(Theme.foreground.color).privacySensitive()
                Spacer(minLength: 8)
                if let group = vote.group { Text(group).font(font(13)).foregroundStyle(Theme.mutedForeground.color).privacySensitive() }
            }
            .lineLimit(1)
            .padding(.horizontal, 3)
            if vote.total > 1 { segments(vote) }
            HStack(spacing: 14) {
                voteCard(vote, answer: false)
                Text(CasyStrings.eventsAnswerNow)
                    .font(font(16, .semibold))
                    .foregroundStyle(mode == .fullColor ? .white : Theme.primary.color)
                    .lineLimit(1)
                    .padding(.horizontal, 20)
                    .frame(height: 46)
                    .background { Capsule().fill(fill(Theme.cta, 0.25)).widgetAccentable() }
            }
        }
        .padding(14)
        .accessibilityElement(children: .combine)
    }

    private func segments(_ vote: GlanceVote) -> some View {
        HStack(spacing: 4) {
            ForEach(1...max(vote.total, 1), id: \.self) { n in
                Capsule()
                    .fill(n == vote.number ? Theme.foreground.color : fill(Theme.secondary, 0.25))
                    .frame(height: 5)
            }
        }
        .accessibilityHidden(true)
    }

    private func voteCard(_ vote: GlanceVote, answer: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 17, style: .continuous)
        return HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                // The small one has the bars for it, and needs the room for the group.
                if let count = vote.count, !answer {
                    Text(count.uppercased())
                        .font(font(11, .bold)).tracking(0.3).foregroundStyle(Theme.primary.color).widgetAccentable()
                }
                Text(vote.date).font(font(answer ? 18 : 20, .heavy)).tracking(-0.4).foregroundStyle(Theme.foreground.color)
                Text(vote.time).font(font(answer ? 13 : 14)).foregroundStyle(Theme.mutedForeground.color)
                if answer {
                    Spacer(minLength: 0)
                    HStack(spacing: 4) {
                        Text(CasyStrings.eventsAnswerNow).font(font(14, .semibold)).foregroundStyle(Theme.primary.color).widgetAccentable()
                            .fixedSize()
                        Spacer(minLength: 0)
                        faces(vote.people, most: 3)
                    }
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .layoutPriority(1)
            Spacer(minLength: 0)
            if !answer { faces(vote.people, most: 4) }
        }
        .padding(.horizontal, answer ? 11 : 14)
        .padding(.vertical, 9)
        .frame(maxHeight: .infinity)
        .background(
            shape.fill(fill(Theme.card, 0.12)).shadow(color: .black.opacity(mode == .fullColor ? 0.08 : 0), radius: 5, y: 3))
    }

    // MARK: Signed out

    private func word(_ symbol: String, _ text: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 34, weight: .medium)).foregroundStyle(Theme.primary.color)
                .widgetAccentable().accessibilityHidden(true)
            Text(text).font(font(16, .semibold)).foregroundStyle(Theme.foreground.color)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    // MARK: Faces

    private func faces(_ people: [GlancePerson], most: Int) -> some View {
        let shown = people.count > most ? most - 1 : people.count
        return HStack(spacing: -5) {
            ForEach(Array(people.prefix(shown).enumerated()), id: \.offset) { index, face in picture(face, index) }
            if people.count > shown {
                Text(verbatim: "+\(people.count - shown)").font(gridFont(12, .medium)).foregroundStyle(Theme.mutedForeground.color)
                    .padding(.leading, 8)
            }
        }
        .privacySensitive()
        .accessibilityHidden(true)
    }

    @ViewBuilder private func picture(_ face: GlancePerson, _ index: Int) -> some View {
        if let image = face.picture.flatMap(Self.image) {
            Image(decorative: image, scale: 1).resizable().keepingItsColours()
                .scaledToFill().frame(width: 24, height: 24).clipShape(Circle())
        } else if mode == .fullColor {
            Avatar(name: face.name, index: index)
        } else {
            // In one colour the letter would drown in its circle. The rings stand side by side, so
            // they are smaller, and the row takes no more room than the coloured one.
            Text(avatarLetter(face.name)).font(.system(size: 10, weight: .semibold))
                .frame(width: 20, height: 20)
                .overlay(Circle().strokeBorder(.primary.opacity(0.5)))
                .padding(.trailing, 4)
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
