import CasyAPI
import CasyCore
import CasyUI
import SwiftUI

// Your friends' calendars on top of yours (#288): what the home page draws while
// `TogetherModel` is open. The month stays exactly where it is, its weeks and
// numbers untouched; under each number the day becomes a small timeline from 8
// to 23, a layer of ink over the hours for everyone who is busy, and green where
// everyone is free. A tap spreads one day out side by side.

/// The colours only this page has.
enum TogetherLook {
    /// One person's busy hours: a layer of ink, darker for each one more.
    static func ink(_ dark: Bool) -> Color {
        dark ? .white.opacity(0.11) : Color(red: 60 / 255, green: 68 / 255, blue: 92 / 255).opacity(0.13)
    }
    static func track(_ dark: Bool) -> Color {
        dark ? .white.opacity(0.05) : Color(red: 60 / 255, green: 68 / 255, blue: 92 / 255).opacity(0.05)
    }
    static let free = Theme.emerald100.color
    static let near = Theme.emerald50.color
    static let words = Theme.emerald800.color
    /// The stretch offered: solid, its white text checked (5.1 to 1), the same in the dark.
    static let picked = Color(red: 11 / 255, green: 127 / 255, blue: 88 / 255)
    /// The table the calendar lies on.
    static func table(_ dark: Bool) -> Color {
        dark ? Color(red: 4 / 255, green: 4 / 255, blue: 5 / 255) : Color(red: 237 / 255, green: 233 / 255, blue: 225 / 255)
    }

    /// The day opening and closing, and everything that moves with it.
    static let spread = Animation.timingCurve(0.2, 0.9, 0.25, 1, duration: 0.46)
    /// Where the paper's top edge is under the safe area: the toolbar's middle, so the
    /// sheets under it peek out behind the buttons.
    static let paperTop: CGFloat = 46
}

/// "17-19", "fra 17", "til 12", "Hele dagen".
@MainActor func togetherWords(_ free: TogetherFree) -> String {
    let (from, to) = (togetherHour(free.from), togetherHour(free.to))
    switch togetherShape(free) {
    case .allDay: return CasyStrings.togetherAllDay
    case .from: return CasyStrings.togetherFromHour(from)
    case .until: return CasyStrings.togetherUntilHour(to)
    case .between: return "\(from)-\(to)"
    }
}

// MARK: - The month

/// A week's items, or the pile's hours in their place.
struct TogetherWeek<Chips: View>: View {
    let days: [MonthDay]
    let column: CGFloat
    let today: Int64
    let dark: Bool
    @ViewBuilder let chips: () -> Chips

    private let model = TogetherModel.shared
    /// A day's timeline: under its number, as tall as the chips have it.
    static var height: CGFloat { 71 }
    static var inset: CGFloat { 2 }

    var body: some View {
        ZStack(alignment: .topLeading) {
            chips().opacity(model.laid ? 0 : 1)
            if model.laid { pile.transition(.opacity) }
        }
        // Given way to at once, under the last sheet; faded back to yours.
        .animation(model.laid ? nil : .easeInOut(duration: 0.3), value: model.laid)
    }

    private var pile: some View {
        ZStack(alignment: .topLeading) {
            DayColumns(days: days.map(\.inMonth), column: column).fill(TogetherLook.track(dark))
            ZStack(alignment: .topLeading) {
                Ink(hours: days.map { $0.inMonth ? model.mine($0.date) : [] }, column: column)
                    .fill(TogetherLook.ink(dark))
                ForEach(model.pile, id: \.self) { id in
                    let ink = Ink(hours: days.map { $0.inMonth ? model.blocks(id, $0.date) : [] }, column: column)
                    ZStack {
                        ink.fill(TogetherLook.ink(dark))
                        // Just landed: in their own colour, soaking into the grey.
                        ink.fill(Color(rgb: model.person(id)?.color ?? TogetherModel.yours).opacity(0.55))
                            .opacity(model.wet.contains(id) ? 1 : 0)
                    }
                    .transition(.asymmetric(insertion: .identity, removal: .opacity))
                }
            }
            .clipShape(DayColumns(days: days.map(\.inMonth), column: column))
            // Days gone: there, but nothing to plan.
            DayColumns(days: days.map { $0.inMonth && $0.date < today }, column: column)
                .fill(Theme.card.color.opacity(0.62))
            ForEach(Array(days.enumerated()), id: \.offset) { c, day in
                if day.inMonth, day.date >= today {
                    ForEach(model.days[day.date] ?? []) { stretch in
                        let top = togetherMonthScale(stretch.free.from) * Self.height
                        let bottom = togetherMonthScale(stretch.free.to) * Self.height
                        MonthFree(
                            free: stretch.free, height: bottom - top,
                            picked: model.pick.map { $0.day == day.date && $0.free.from == stretch.free.from } ?? false
                        )
                        .frame(width: column - 2 * Self.inset, height: bottom - top)
                        .offset(x: column * CGFloat(c) + Self.inset, y: top)
                        .transition(.opacity)
                    }
                }
            }
        }
        .frame(height: Self.height, alignment: .topLeading)
    }
}

/// The days' timelines, as rounded columns.
private struct DayColumns: Shape {
    let days: [Bool]
    var column: CGFloat
    nonisolated var animatableData: CGFloat {
        get { column }
        set { column = newValue }
    }

    nonisolated func path(in rect: CGRect) -> Path {
        var path = Path()
        for (c, there) in days.enumerated() where there {
            path.addRoundedRect(
                in: CGRect(x: column * CGFloat(c) + 2, y: 0, width: column - 4, height: 71),
                cornerSize: CGSize(width: 8, height: 8), style: .continuous)
        }
        return path
    }
}

/// One person's busy hours over a week.
private struct Ink: Shape {
    let hours: [[TogetherBlock]]
    var column: CGFloat
    nonisolated var animatableData: CGFloat {
        get { column }
        set { column = newValue }
    }

    nonisolated func path(in rect: CGRect) -> Path {
        var path = Path()
        for (c, blocks) in hours.enumerated() {
            for b in blocks {
                let top = togetherMonthScale(b.from) * 71
                path.addRect(
                    CGRect(
                        x: column * CGFloat(c) + 2, y: top, width: column - 4, height: togetherMonthScale(b.to) * 71 - top))
            }
        }
        return path
    }
}

/// A free stretch of a day in the month: when, in as few letters as say it, or the face of
/// the only one missing.
private struct MonthFree: View {
    let free: TogetherFree
    let height: CGFloat
    let picked: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: min(7, height / 2), style: .continuous)
            .fill(picked ? TogetherLook.picked : free.missing == nil ? TogetherLook.free : TogetherLook.near)
            .overlay {
                if let missing = free.missing {
                    if height >= 18, let person = TogetherModel.shared.person(missing) {
                        TogetherFace(person: person, size: 18)
                    }
                } else if height >= 12 {
                    Text(verbatim: togetherWords(free))
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(-0.2)
                        .lineLimit(height >= 30 ? 2 : 1)
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.75)
                        .foregroundStyle(picked ? .white : TogetherLook.words)
                        .padding(.horizontal, 1)
                }
            }
    }
}

/// What a day says aloud while the pile is on it.
@MainActor func togetherDayWords(_ day: Int64) -> String? {
    let model = TogetherModel.shared
    guard model.laid, let list = model.days[day], !list.isEmpty else { return nil }
    return list.map { s in
        if let missing = s.free.missing {
            return "\(CasyStrings.togetherAllBut(model.person(missing)?.first ?? "")) \(togetherWords(s.free).lowercased())"
        }
        return "\(model.pile.isEmpty ? CasyStrings.togetherYouCan : CasyStrings.togetherEveryone) \(togetherWords(s.free).lowercased())"
    }.joined(separator: ", ")
}

// MARK: - Faces

/// Somebody on the pile: their picture ringed in their sheet's colour, or their letter on it.
struct TogetherFace: View {
    let person: TogetherPerson
    var size: CGFloat = 30
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if let url = person.url {
                RemoteImage(url: url) { letter }
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(Color(rgb: person.color), lineWidth: max(1.5, size / 16)))
            } else {
                letter
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var letter: some View {
        Circle()
            .fill(Color(rgb: CasyCore.tint(person.color, dark: scheme == .dark)))
            .overlay {
                Text(verbatim: (person.letter ?? String(person.name.prefix(1))).uppercased())
                    .font(.system(size: size * 0.44, weight: .semibold))
                    .foregroundStyle(Color(rgb: CasyCore.shade(person.color, dark: scheme == .dark)))
            }
    }
}

/// Who is on the page, one piece in three places: beside Kalendere on your own month, two
/// faces to press; in the toolbar's corner while the page is open, in I dag's place, with an
/// arrow down; and dropped down from there along the right side, a circle each to tap off
/// and on, then your groups and the friends outside this one. The same faces move all the
/// way, and the month makes room, so nothing of it is covered.
struct TogetherPeople: View {
    /// Its left edge on your own month, and the toolbar's width.
    let home: CGFloat
    let width: CGFloat
    /// The furthest down it may go.
    let room: CGFloat
    let open: () -> Void

    /// What the month gives up for it: the column, and air on both sides.
    static let takes: CGFloat = 74

    private enum Place { case home, corner, dropped }
    private let model = TogetherModel.shared
    @Environment(\.colorScheme) private var scheme

    private static let small: CGFloat = 30
    private static let big: CGFloat = 50
    private static let step: CGFloat = 57
    private static let rail: CGFloat = 62
    /// The arrow's part, over the first circle.
    private static let top: CGFloat = 40
    private static let fall = Animation.spring(response: 0.42, dampingFraction: 0.8)

    private var place: Place { !model.isOpen ? .home : model.dropped ? .dropped : .corner }

    /// How many faces show in a capsule: two on your month; four in the corner, or three and how many more.
    private var shown: Int {
        let n = model.faces.count
        return place == .home ? min(n, 2) : n > 4 ? 3 : n
    }

    private var size: CGSize {
        let faces = Self.small + CGFloat(max(0, shown - 1)) * 21
        switch place {
        case .home: return CGSize(width: 10 + faces, height: 40)
        case .corner: return CGSize(width: 5 + faces + (model.faces.count > 4 ? 26 : 0) + 30, height: 40)
        case .dropped: return CGSize(width: Self.rail, height: min(room, tall))
        }
    }

    // The dropped column, from the top: the row's circles, the groups, the friends outside it.
    private var groups: [CasyAPI.Group] {
        model.groups.count > 1 || model.group(of: model.row) == nil ? model.groups : []
    }
    private var groupsTop: CGFloat { Self.top + CGFloat(model.faces.count) * Self.step + 9 }
    private var othersTop: CGFloat { groupsTop + (groups.isEmpty ? 0 : CGFloat(groups.count) * Self.step + 9) }
    private var tall: CGFloat {
        let end = othersTop + CGFloat(model.others.count) * Self.step
        return model.others.isEmpty ? end - 9 : end
    }

    var body: some View {
        let place = place
        let size = size
        ScrollView(.vertical, showsIndicators: false) {
            ZStack(alignment: .topLeading) {
                ForEach(Array(model.faces.enumerated()), id: \.element.id) { n, person in
                    circle(person, n)
                }
                if place == .dropped { rest.transition(.opacity) }
            }
            .frame(width: size.width, height: place == .dropped ? tall : 40, alignment: .topLeading)
        }
        .scrollDisabled(place != .dropped)
        .scrollBounceBehavior(.basedOnSize)
        // Nothing scrolls up under the arrow.
        .mask {
            VStack(spacing: 0) {
                Rectangle().frame(height: place == .dropped ? Self.top - 6 : 0).opacity(0)
                Rectangle()
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .overlay(alignment: .topTrailing) { arrow }
        .clipShape(Capsule())
        .contentShape(Capsule())
        // Half over the table and half over the month, the column has a colour of its own: clear
        // glass showed the one through its top, and lost its edge on the other.
        .background { Capsule().fill(Theme.card.color).opacity(place == .dropped ? 0.94 : 0) }
        .casyGlass(clear: true)
        .overlay {
            Capsule().strokeBorder(Theme.border.color, lineWidth: 1)
                .opacity(place == .dropped ? 1 : 0)
                .allowsHitTesting(false)
        }
        .overlay { if place != .dropped { press } }
        .accessibilityElement(children: .contain)
        // From the corner it hangs a little closer to the edge than the toolbar does.
        .offset(x: place == .home ? home : width - size.width + (place == .dropped ? 8 : 0))
        .animation(Self.fall, value: model.dropped)
        .animation(Self.fall, value: model.row)
    }

    /// All of the capsule is one button, until it is dropped down.
    private var press: some View {
        Button {
            if model.isOpen { model.drop(true) } else { open() }
        } label: {
            Color.clear.contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.isOpen ? CasyStrings.togetherWho : CasyStrings.togetherOpen)
        .accessibilityValue(model.isOpen ? model.title : "")
        .accessibilityIdentifier(model.isOpen ? "together.who" : "home.together")
    }

    @ViewBuilder private var arrow: some View {
        let down = place == .dropped
        if place != .home {
            Button { model.drop(false) } label: {
                ZStack {
                    if model.waitingToOpen {
                        ProgressView().controlSize(.small)
                    } else {
                        LucideIcon("chevron-down", size: 20)
                            .foregroundStyle(Theme.primary.color)
                            .rotationEffect(.degrees(down ? 180 : 0))
                    }
                }
                .frame(width: down ? Self.rail : 32, height: 40)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .allowsHitTesting(down)
            .accessibilityHidden(!down)
            .accessibilityLabel(CasyStrings.togetherWhoDone)
            .accessibilityIdentifier("together.fold")
            .transition(.opacity)
        }
    }

    // MARK: A person

    private func circle(_ person: TogetherPerson, _ n: Int) -> some View {
        let down = place == .dropped
        let size = down ? Self.big : Self.small
        let more = place == .corner && model.faces.count > 4 && n == 3
        return Button { model.toggle(person.id) } label: {
            bubble(person, size: size, named: down, on: place == .home || model.isIn(person.id))
                .opacity(more ? 0 : 1)
                .overlay {
                    if more {
                        Text(verbatim: "+\(model.faces.count - 3)")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.mutedForeground.color)
                            .transition(.opacity)
                    }
                }
        }
        .buttonStyle(.plain)
        .opacity(down || n < shown || more ? 1 : 0)
        .zIndex(Double(-n))
        .offset(
            x: down ? (Self.rail - Self.big) / 2 : 5 + CGFloat(n) * 21 + (more ? 2 : 0),
            y: down ? Self.top + CGFloat(n) * Self.step : 5)
        .animation(Self.fall.delay(down ? Double(min(n, 8)) * 0.022 : 0), value: model.dropped)
        .allowsHitTesting(down)
        .accessibilityHidden(!down)
        .accessibilityLabel(person.name)
        .accessibilityValue(said(person))
        .accessibilityAddTraits(model.isIn(person.id) ? .isSelected : [])
        .accessibilityIdentifier("together.face.\(person.name)")
        .transition(.scale(scale: 0.4).combined(with: .opacity))
    }

    private func bubble(_ person: TogetherPerson, size: CGFloat, named: Bool, on: Bool) -> some View {
        let color = Color(rgb: person.color)
        let missing = model.unknown.contains(person.id)
        return ZStack {
            Circle().fill(Color(rgb: CasyCore.tint(person.color, dark: scheme == .dark)))
            if let url = person.url {
                RemoteImage(url: url) { Color.clear }
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .overlay(alignment: .bottom) {
                        // Their name on their picture, as the others have it in their circle.
                        Text(verbatim: person.short)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.bottom, 5)
                            .frame(width: size, height: size * 0.5, alignment: .bottom)
                            .background(LinearGradient(colors: [.clear, .black.opacity(0.62)], startPoint: .top, endPoint: .bottom))
                            .opacity(named ? 1 : 0)
                    }
                    .clipShape(Circle())
            } else {
                let ink = Color(rgb: CasyCore.shade(person.color, dark: scheme == .dark))
                Text(verbatim: person.name.prefix(1).uppercased())
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ink)
                    .opacity(named ? 0 : 1)
                Text(verbatim: person.short)
                    .font(.system(size: 14, weight: .semibold))
                    .tracking(-0.2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 4)
                    .foregroundStyle(ink)
                    .opacity(named ? 1 : 0)
            }
            // Dashed around someone with no calendar: along, but none of their hours are here.
            Circle()
                .strokeBorder(color, style: StrokeStyle(lineWidth: named ? 2 : 1.5, dash: named && missing ? [4, 3.5] : []))
                .opacity(named || person.url != nil ? 1 : 0)
        }
        .frame(width: size, height: size)
        .grayscale(on ? 0 : 1)
        .opacity(on ? 1 : scheme == .dark ? 0.6 : 0.42)
        .scaleEffect(on ? 1 : 0.88)
        // Ringed in the capsule's own white where they overlap.
        .background { if !named { Circle().fill(Theme.card.color).padding(-2) } }
        .overlay(alignment: .bottomTrailing) {
            // Only where there is room to read it; the line under says who is missing.
            if named, missing || model.outdated[person.id] != nil {
                LucideIcon(missing ? "calendar-x" : "clock", size: 12)
                    .foregroundStyle(Theme.mutedForeground.color)
                    .frame(width: 20, height: 20)
                    .background(Theme.card.color, in: Circle())
                    .offset(x: 3, y: 2)
            }
        }
        .contentShape(Circle().inset(by: -5))
        .animation(.spring(response: 0.32, dampingFraction: 0.7), value: on)
    }

    private func said(_ person: TogetherPerson) -> String {
        if model.unknown.contains(person.id) { return CasyStrings.togetherNoneYet }
        let on = model.isIn(person.id) ? CasyStrings.togetherIsOn : CasyStrings.togetherIsOff
        return model.outdated[person.id].map { "\(on), \(TogetherModel.since($0, CasyStrings.language == "en" ? .en : .da))" } ?? on
    }

    // MARK: Under them

    /// Your groups, square where people are round, and the friends outside this one.
    private var rest: some View {
        let x = (Self.rail - Self.big) / 2
        return ZStack(alignment: .topLeading) {
            if !groups.isEmpty {
                line.offset(y: groupsTop - 9)
                ForEach(Array(groups.enumerated()), id: \.element.id) { n, group in
                    tile(group).offset(x: x, y: groupsTop + CGFloat(n) * Self.step)
                }
            }
            if !model.others.isEmpty {
                line.offset(y: othersTop - 9)
                ForEach(Array(model.others.enumerated()), id: \.element.id) { n, person in
                    Button { model.add(person.id) } label: {
                        bubble(person, size: Self.big, named: true, on: false)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(person.name)
                    .accessibilityValue(CasyStrings.togetherIsOff)
                    .accessibilityIdentifier("together.friend.\(person.name)")
                    .offset(x: x, y: othersTop + CGFloat(n) * Self.step)
                }
            }
        }
    }

    private var line: some View {
        Rectangle().fill(Theme.border.color).frame(width: 30, height: 1).offset(x: (Self.rail - 30) / 2, y: 1)
    }

    /// A whole group in one press: theirs and nobody else's.
    private func tile(_ group: CasyAPI.Group) -> some View {
        let picked = model.group(of: model.row)?.id == group.id
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let url = group.pictureUrl.flatMap(URL.init(string:))
        return Button { model.set(group) } label: {
            ZStack {
                shape.fill(Theme.muted.color)
                if let url {
                    RemoteImage(url: url) { Color.clear }
                        .scaledToFill()
                        .frame(width: Self.big, height: Self.big)
                }
                if url == nil {
                    LucideIcon("users", size: 18)
                        .foregroundStyle(picked ? Theme.primary.color : Theme.mutedForeground.color)
                        .offset(y: -7)
                }
                // On one line, cut where it ends: a long name never breaks inside a word.
                Text(verbatim: group.name)
                    .font(.system(size: 10.5, weight: .semibold))
                    .tracking(-0.2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .foregroundStyle(url == nil ? Theme.foreground.color : .white)
                    .padding(.horizontal, 4)
                    .padding(.bottom, url == nil ? 7 : 5)
                    .frame(width: Self.big, height: Self.big, alignment: .bottom)
                    .background {
                        if url != nil {
                            LinearGradient(colors: [.clear, .black.opacity(0.66)], startPoint: UnitPoint(x: 0.5, y: 0.3), endPoint: .bottom)
                        }
                    }
            }
            .frame(width: Self.big, height: Self.big)
            .clipShape(shape)
            .overlay { shape.strokeBorder(Theme.primary.color, lineWidth: 2).opacity(picked ? 1 : 0) }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(group.name)
        .accessibilityAddTraits(picked ? .isSelected : [])
        .accessibilityIdentifier("together.group.\(group.name)")
    }
}

/// The promise, in sight while people are chosen: what they see of each other, and never more.
struct TogetherNote: View {
    var body: some View {
        Text(CasyStrings.togetherNote)
            .font(.caption)
            // Any larger, it would lie over half the month it is about.
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .foregroundStyle(Theme.mutedForeground.color)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .casyGlass(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .accessibilityIdentifier("together.note")
    }
}

// MARK: - The paper

/// The month cut out as a sheet of paper lying on a table: nothing is cut on your own
/// month, and its top edge comes down with rounded corners as the pile opens.
struct TogetherPaper: Shape {
    var open: CGFloat
    nonisolated var animatableData: CGFloat {
        get { open }
        set { open = newValue }
    }

    nonisolated func path(in rect: CGRect) -> Path {
        // Well past the screen's top while closed, so the status bar's part is never cut.
        let top = open <= 0 ? -400 : -90 + (46 + 90) * open
        return Path(
            roundedRect: CGRect(x: -1, y: top, width: rect.width + 2, height: rect.height + 400 - top),
            cornerRadius: 26 * max(0, open), style: .continuous)
    }
}

/// The table, and the sheets under the month: one edge peeking out for each calendar on
/// the pile, a little crooked, as they landed.
struct TogetherTable: View {
    let dark: Bool
    private let model = TogetherModel.shared

    var body: some View {
        ZStack(alignment: .top) {
            TogetherLook.table(dark).ignoresSafeArea()
            ForEach(Array(model.pile.prefix(6).enumerated()), id: \.element) { k, _ in
                let tilt = sheetTilt(k + 1)
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(Theme.card.color)
                    .overlay {
                        RoundedRectangle(cornerRadius: 26, style: .continuous)
                            .strokeBorder(Theme.border.color.opacity(dark ? 1 : 0.8), lineWidth: 0.75)
                    }
                    .shadow(color: .black.opacity(dark ? 0.5 : 0.08), radius: 4, y: -1)
                    .rotationEffect(.degrees(tilt.rotate * 0.12))
                    .offset(x: tilt.x * 0.25, y: TogetherLook.paperTop - 3.5 * CGFloat(model.pile.prefix(6).count - k))
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .accessibilityHidden(true)
    }
}

/// The sheets in the air, over the month: Planlæg's own throw onto the pile, and off it
/// the way they came.
struct TogetherFlights: View {
    let size: CGSize
    /// The month's title, on each sheet as on yours.
    let title: String
    private let model = TogetherModel.shared

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(model.flights) { flight in
                FlyingSheet(flight: flight, size: size, title: title, landed: model.knocks)
                    .transition(.identity)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct FlyingSheet: View {
    let flight: TogetherFlight
    let size: CGSize
    let title: String
    /// How many of the first ones are down: each knocks those under it.
    let landed: Int

    @State private var go = false
    @State private var pressed = false
    /// On the pile: its shadow goes first, so the paper never fades out grey.
    @State private var lying = false
    @State private var faded = false
    @State private var out: CGFloat = 0
    /// One of those the page opens with: it lies there until the last is down.
    @State private var first = false

    var body: some View {
        let side = CGFloat(throwSide(flight.k))
        ThrownLayer(
            k: flight.k, land: flight.land, placed: flight.away, go: go, landed: first ? landed : flight.k + 1,
            pressed: pressed, revealed: lying, alpha: first ? 0.97 : 0.9, name: flight.person.first, color: flight.person.color,
            width: size.width
        ) {
            SheetPicture(person: flight.person, title: title).frame(width: size.width, height: size.height)
        }
        .rotationEffect(.degrees(Double(side * out * 16)), anchor: UnitPoint(x: 0.5, y: 0.7))
        .offset(x: side * out * size.width * 1.25, y: -out * 130)
        .opacity(faded ? 0 : 1)
        .onAppear {
            if flight.away {
                pressed = true
                go = true
                withAnimation(.timingCurve(0.45, 0, 0.9, 0.6, duration: flight.land.duration).delay(flight.land.at)) { out = 1 }
            } else if flight.held {
                first = true
                go = true
            } else {
                go = true
                withAnimation(.easeInOut(duration: 0.42).delay(flight.land.at + flight.land.duration + 0.18)) { faded = true }
            }
        }
        .onChange(of: flight.held) { _, held in
            // The last one is down and your calendar has given way: straightened, and faded off it.
            guard !held else { return }
            lying = true
            pressed = true
            withAnimation(.easeInOut(duration: 0.5).delay(0.26)) { faded = true }
        }
        .task {
            guard !flight.away, !flight.held else { return }
            try? await Task.sleep(for: .seconds(flight.land.at + flight.land.duration + 0.04))
            lying = true
            try? await Task.sleep(for: .milliseconds(60))
            pressed = true
        }
    }
}

/// A person's calendar as their sheet has it: the same page of the calendar as yours, the
/// month, the weekdays and the days where they are on the screen now, with their busy hours
/// in their colour.
private struct SheetPicture: View {
    let person: TogetherPerson
    let title: String
    @State private var weeks = HomeFrames.shared.weeks()
    private var lang: Lang { CasyStrings.language == "en" ? .en : .da }

    /// The header's lines from the paper's own top edge, as HomeScreen's header has them.
    private static let titleY: CGFloat = 56 + 18.75 - TogetherLook.paperTop
    private static let lettersY: CGFloat = 56 + 37.5 + 4 + 12 - TogetherLook.paperTop
    private static let weeksY: CGFloat = 56 + 37.5 + 4 + 24 + 6 - TogetherLook.paperTop

    var body: some View {
        // Where it lies once landed, whatever turn it is drawn in: from the paper's own corner.
        let top = HomeFrames.shared.paperTop
        Canvas { context, size in
            let color = Color(rgb: person.color)
            let column = weeks.first?.column ?? size.width / 7
            context.draw(
                Text(verbatim: title).font(.system(size: 30, weight: .bold)).tracking(-0.75)
                    .foregroundStyle(Theme.foreground.color),
                at: CGPoint(x: 12, y: Self.titleY), anchor: .leading)
            for c in 0..<7 {
                let day = wallTime(2026, 0, 5 + c, 12, appTimeZone)
                context.draw(
                    Text(verbatim: String(weekdayShortName(day, lang).prefix(1)).uppercased())
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(c >= 5 ? Theme.mutedForeground.color : Theme.foreground.color),
                    at: CGPoint(x: column * (CGFloat(c) + 0.5), y: Self.lettersY))
            }
            // What is scrolled under the header is not on the page.
            context.clip(to: Path(CGRect(x: 0, y: Self.weeksY, width: size.width, height: size.height)))
            for week in weeks {
                let y = week.frame.minY - top
                guard y + week.frame.height > Self.weeksY, y < size.height else { continue }
                context.fill(
                    Path(CGRect(x: 0, y: y, width: week.column * 7, height: 1)), with: .color(Theme.border.color.opacity(0.7)))
                for c in 0..<7 {
                    let day = addDays(week.id, c, appTimeZone)
                    guard startOfMonth(day, appTimeZone) == week.month else { continue }
                    let x = week.column * CGFloat(c)
                    context.draw(
                        Text(verbatim: "\(localDate(day, appTimeZone).day)").font(.system(size: 18))
                            .foregroundStyle(c >= 5 ? Theme.mutedForeground.color : Theme.foreground.color),
                        at: CGPoint(x: x + week.column / 2, y: y + 21))
                    for b in TogetherModel.shared.blocks(person.id, day) {
                        let from = togetherMonthScale(b.from) * 71
                        let rect = CGRect(
                            x: x + 2, y: y + 41 + from, width: week.column - 4, height: togetherMonthScale(b.to) * 71 - from)
                        context.fill(Path(roundedRect: rect, cornerRadius: 5), with: .color(color.opacity(0.55)))
                    }
                }
            }
        }
    }
}

// MARK: - One day

/// One day up close: the pile spread out side by side, a column each, the hours even, the
/// green across them all. It grows out of the day's own little timeline, and swipes from
/// day to day.
struct TogetherDayView: View {
    /// The day the pages stand around; the one in view is the model's.
    @Binding var day: Int64
    let spread: Bool
    /// The day's cell in the month, in this view's coordinates; nil only fades.
    let cell: CGRect?
    /// What the button along the bottom takes, and the people along the right.
    let bottom: CGFloat
    let side: CGFloat

    private let model = TogetherModel.shared
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drag: CGFloat = 0
    /// A day further off than the next, on its way in: the page beside is that day's.
    @State private var jump: (side: Int, day: Int64)?
    @State private var run = 0
    @State private var event: ShownEvent?

    private static let strip: CGFloat = 50
    private static let faces: CGFloat = 46
    private static let gutter: CGFloat = 50
    private static let slide = Animation.timingCurve(0.2, 0.9, 0.25, 1, duration: 0.38)

    private var lang: Lang { CasyStrings.language == "en" ? .en : .da }
    private var dark: Bool { scheme == .dark }

    struct Column: Identifiable {
        let person: TogetherPerson
        let blocks: [TogetherBlock]
        var id: String { person.id }
    }

    var body: some View {
        GeometryReader { box in
            let top = Self.strip + 1 + Self.faces
            let hours = CGRect(
                x: Self.gutter, y: top, width: box.size.width - Self.gutter - 6 - side,
                height: max(100, box.size.height - top - bottom))
            ZStack(alignment: .topLeading) {
                Theme.card.color
                    .frame(width: box.size.width, height: box.size.height + 100)
                    .opacity(spread ? 1 : 0)
                lines(hours, width: box.size.width - side).opacity(spread ? 1 : 0)
                ZStack(alignment: .topLeading) {
                    ForEach(-1...1, id: \.self) { side in
                        let shown = jump.flatMap { $0.side == side ? $0.day : nil } ?? addDays(day, side, appTimeZone)
                        page(shown, hours, spread: side == 0 ? spread : true, here: side == 0)
                            .offset(x: CGFloat(side) * box.size.width + drag)
                            .opacity(side == 0 || (spread && drag != 0) ? 1 : 0)
                    }
                }
                .frame(width: box.size.width, height: box.size.height, alignment: .topLeading)
                // Swiped under the hours' names; not cut while it grows out of its cell.
                .mask(alignment: .leading) {
                    Rectangle().frame(width: box.size.width * 3).padding(.leading, drag != 0 ? Self.gutter - 2 : -box.size.width)
                        .padding(.vertical, -400)
                }
                week(width: box.size.width).opacity(spread ? 1 : 0)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 14)
                    .onChanged { v in
                        guard abs(v.translation.width) > abs(v.translation.height) || drag != 0 else { return }
                        drag = v.translation.width
                    }
                    .onEnded { v in
                        guard drag != 0 else { return }
                        let far = v.predictedEndTranslation.width
                        turn(far < -box.size.width * 0.35 ? 1 : far > box.size.width * 0.35 ? -1 : 0, width: box.size.width)
                    })
            .onChange(of: model.day) { _, wanted in
                // From outside: I dag.
                guard let wanted, wanted != day, jump == nil else { return }
                go(to: wanted, width: box.size.width)
            }
        }
        .sheet(item: $event) { EventSheet(event: $0) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("together.day")
    }

    // MARK: Turning

    private func turn(_ by: Int, width: CGFloat) {
        let next = addDays(day, by, appTimeZone)
        guard by != 0, inReach(next) else {
            withAnimation(Self.slide) { drag = 0 }
            return
        }
        move(to: next, side: by, width: width)
    }

    private func go(to wanted: Int64, width: CGFloat) {
        guard wanted != day, inReach(wanted) else { return }
        let side = wanted > day ? 1 : -1
        jump = (side, wanted)
        move(to: wanted, side: side, width: width)
    }

    private func move(to next: Int64, side: Int, width: CGFloat) {
        run += 1
        let now = run
        withAnimation(TogetherModel.settle) { model.show(next) }
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(reduceMotion ? nil : Self.slide) {
            drag = -CGFloat(side) * width
        } completion: {
            guard now == run else { return }
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) {
                day = next
                drag = 0
                jump = nil
            }
        }
    }

    private func inReach(_ d: Int64) -> Bool {
        let first = startOfMonth(Native.now, appTimeZone)
        return d >= first && d < startOfMonth(first, appTimeZone, HomeModel.monthCount)
    }

    // MARK: The week

    /// The week's numbers under the weekdays' letters, a green dot under each day everyone
    /// has time together.
    private func week(width: CGFloat) -> some View {
        let shown = model.day ?? day
        let monday = addDays(shown, -((localDate(shown, appTimeZone).dow + 6) % 7), appTimeZone)
        let today = startOfDay(Native.now, appTimeZone)
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { c in
                    let d = addDays(monday, c, appTimeZone)
                    let here = d == shown
                    let good = model.days[d]?.contains { $0.free.missing == nil } ?? false
                    Button { go(to: d, width: width) } label: {
                        Text(verbatim: "\(localDate(d, appTimeZone).day)")
                            .font(.system(size: 18, weight: here || d == today ? .semibold : .regular))
                            .foregroundStyle(
                                here ? (d == today ? .white : Theme.card.color)
                                    : d == today ? Theme.primary.color : c >= 5 ? Theme.mutedForeground.color : Theme.foreground.color)
                            .frame(width: 32, height: 32)
                            .background { if here { Circle().fill(d == today ? Theme.cta.color : Theme.foreground.color) } }
                            .overlay(alignment: .bottom) {
                                Circle().fill(TogetherLook.picked).frame(width: 5, height: 5)
                                    .offset(y: 7)
                                    .opacity(good ? 1 : 0)
                            }
                            .opacity(inReach(d) ? 1 : 0.35)
                            .frame(maxWidth: .infinity)
                            .frame(height: Self.strip, alignment: .center)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel([dayLabel(d, lang), togetherDayWords(d)].compactMap { $0 }.joined(separator: ", "))
                    .accessibilityAddTraits(here ? .isSelected : [])
                    .accessibilityIdentifier("together.week.\(dayKey(d, appTimeZone))")
                }
            }
            .padding(.trailing, side)
            .id(monday)
            .transition(.opacity)
            Rectangle().fill(Theme.border.color.opacity(0.7)).frame(height: 1)
        }
        .background(Theme.card.color)
    }

    private func lines(_ hours: CGRect, width: CGFloat) -> some View {
        let from = Int(togetherFrom)
        let step = hours.height / CGFloat(togetherTo - togetherFrom)
        return ZStack(alignment: .topLeading) {
            ForEach(from...Int(togetherTo), id: \.self) { h in
                let y = hours.minY + CGFloat(h - from) * step
                Rectangle().fill(Theme.border.color.opacity(0.7))
                    .frame(width: width - Self.gutter, height: 1)
                    .offset(x: Self.gutter, y: y)
                Text(verbatim: h < 10 ? "0\(h):00" : "\(h):00")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Theme.mutedForeground.color)
                    .frame(width: Self.gutter - 6, height: 14, alignment: .trailing)
                    .offset(y: y - 7)
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: A page

    private func columns(_ d: Int64) -> [Column] {
        let mine = model.me.map { [Column(person: $0, blocks: model.mine(d))] } ?? []
        return mine + model.shown.compactMap { id in
            model.person(id).map { Column(person: $0, blocks: model.blocks(id, d)) }
        }
    }

    /// Where the day lies in its cell: under the number, as the month draws it.
    private var pile: CGRect? {
        cell.map { CGRect(x: $0.minX + 2, y: $0.minY + 41, width: $0.width - 4, height: 71) }
    }

    /// `here`: the day in view. The ones beside it, waiting off the screen, are only drawn:
    /// nothing in them to press, or for VoiceOver to find.
    private func page(_ d: Int64, _ hours: CGRect, spread: Bool, here: Bool) -> some View {
        let columns = columns(d)
        let wide = hours.width / CGFloat(max(1, columns.count))
        let face = min(32, wide - 4)
        let free = model.days[d] ?? []
        let past = d < startOfDay(Native.now, appTimeZone)
        return ZStack(alignment: .topLeading) {
            // Without somebody: under their hours, which are what is in the way.
            ForEach(free.filter { $0.free.missing != nil }) { band($0, d, hours, spread: spread, here: here) }
            ForEach(Array(columns.enumerated()), id: \.element.id) { k, column in
                let slot = CGRect(x: hours.minX + wide * CGFloat(k), y: hours.minY, width: wide, height: hours.height)
                TogetherFace(person: column.person, size: face)
                    .frame(width: wide, height: Self.faces)
                    .offset(x: slot.minX, y: hours.minY - Self.faces)
                    .opacity(spread ? 1 : 0)
                    .transition(.opacity)
                ForEach(Array(column.blocks.enumerated()), id: \.offset) { _, block in
                    self.block(block, column, slot, d, spread: spread, here: here)
                }
                .transition(.opacity)
                if here {
                    Color.clear
                        .frame(width: wide, height: hours.height)
                        .offset(x: slot.minX, y: slot.minY)
                        .allowsHitTesting(false)
                        .accessibilityElement()
                        .accessibilityLabel(column.person.name)
                        .accessibilityValue(said(column.blocks))
                        .accessibilityIdentifier("together.column.\(column.person.name)")
                }
            }
            ForEach(free.filter { $0.free.missing != nil }) {
                nearWords($0.free, columns, hours).opacity(spread ? 1 : 0).transition(.opacity)
            }
            ForEach(free.filter { $0.free.missing == nil }) { band($0, d, hours, spread: spread, here: here) }
            if free.isEmpty, !past, spread, !model.busy.isEmpty {
                Text(CasyStrings.togetherNobody)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.mutedForeground.color)
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(Theme.card.color.opacity(0.92), in: Capsule())
                    .overlay(Capsule().strokeBorder(Theme.border.color, lineWidth: 1))
                    .frame(width: hours.width)
                    .offset(x: hours.minX, y: hours.maxY - 40)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .opacity(past && spread ? 0.55 : 1)
    }

    private func said(_ blocks: [TogetherBlock]) -> String {
        blocks.isEmpty
            ? CasyStrings.togetherAllDay
            : CasyStrings.togetherBusy(
                blocks.map { togetherWords(TogetherFree(from: $0.from, to: $0.to)).lowercased() }.joined(separator: ", "))
    }

    /// Somebody's busy hours: a layer of ink in the cell, their own colour once spread out.
    private func block(_ b: TogetherBlock, _ column: Column, _ slot: CGRect, _ d: Int64, spread: Bool, here: Bool) -> some View {
        let from = frame(b.from, b.to, slot.insetBy(dx: 3, dy: 0), gap: 2)
        let at = spread ? from : pile.map { cellFrame(b.from, b.to, $0) } ?? from
        let color = column.person.color
        return RoundedRectangle(cornerRadius: spread ? 7 : 2, style: .continuous)
            .fill(TogetherLook.ink(dark))
            .overlay { Color(rgb: CasyCore.tint(color, dark: dark)).opacity(spread ? 1 : 0) }
            .overlay(alignment: .leading) { Color(rgb: color).frame(width: 3).opacity(spread ? 1 : 0) }
            .overlay(alignment: .topLeading) {
                if column.person.id == model.me?.id { titles(b, d, at.height, here: here).opacity(spread ? 1 : 0) }
            }
            .clipShape(RoundedRectangle(cornerRadius: spread ? 7 : 2, style: .continuous))
            .frame(width: at.width, height: max(1, at.height))
            .offset(x: at.minX, y: at.minY)
            .opacity(cell == nil && !spread ? 0 : 1)
    }

    /// Your own hours say what they are, to you; a tap opens the event.
    private func titles(_ b: TogetherBlock, _ d: Int64, _ height: CGFloat, here: Bool) -> some View {
        let shown = HomeModel.shared.day(d).calendar
        let opens = atHour(d, togetherFrom, appTimeZone)
        let hours = { (ms: Int64) in togetherFrom + Double(ms - opens) / 3_600_000 }
        let mine = shown.segments.filter { !$0.allDay && hours($0.end) > b.from && hours($0.start) < b.to }
        return ZStack(alignment: .topLeading) {
            ForEach(Array(mine.enumerated()), id: \.offset) { _, s in
                let from = max(b.from, hours(s.start))
                let to = min(b.to, hours(s.end))
                let y = (from - b.from) / max(0.01, b.to - b.from) * height
                let h = (to - from) / max(0.01, b.to - b.from) * height
                if h >= 15 {
                    pressed(here) { event = ShownEvent(segment: s, calendar: shown) } label: {
                        Text(verbatim: shown.label(s))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color(rgb: CasyCore.shade(TogetherModel.yours, dark: dark)))
                            // One word is never broken in two: a little smaller instead.
                            .lineLimit(shown.label(s).contains(" ") ? max(1, Int(h / 14)) : 1)
                            .minimumScaleFactor(0.8)
                            .padding(.leading, 7)
                            .padding(.trailing, 2)
                            .padding(.top, h >= 20 ? 4 : 0)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .frame(height: h)
                    .overlay(alignment: .top) {
                        if y > 1 { Color(rgb: TogetherModel.yours).opacity(0.3).frame(height: 1) }
                    }
                    .offset(y: y)
                }
            }
        }
    }

    /// A button on the day in view, only its picture on the ones beside it.
    @ViewBuilder
    private func pressed<Label: View>(_ here: Bool, action: @escaping () -> Void, @ViewBuilder label: () -> Label) -> some View {
        if here { Button(action: action, label: label) } else { label().accessibilityHidden(true) }
    }

    private func frame(_ from: Double, _ to: Double, _ slot: CGRect, gap: CGFloat = 0) -> CGRect {
        let top = togetherDayScale(from) * slot.height
        return CGRect(x: slot.minX, y: slot.minY + top, width: slot.width, height: togetherDayScale(to) * slot.height - top - gap)
    }

    private func cellFrame(_ from: Double, _ to: Double, _ slot: CGRect) -> CGRect {
        let top = togetherMonthScale(from) * slot.height
        return CGRect(x: slot.minX, y: slot.minY + top, width: slot.width, height: togetherMonthScale(to) * slot.height - top)
    }

    /// When, and who can. One line where two won't fit: the hours are what matters.
    private func words(_ free: TogetherFree, _ who: String) -> some View {
        let when = "\(togetherHour(free.from))-\(togetherHour(free.to))"
        return ViewThatFits(in: .vertical) {
            VStack(spacing: 1) {
                Text(verbatim: when).font(.system(size: 21, weight: .bold)).tracking(-0.4)
                Text(verbatim: who).font(.system(size: 13, weight: .medium))
            }
            .padding(.vertical, 4)
            Text(verbatim: "\(when) \(who.lowercased())").font(.system(size: 13, weight: .semibold))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .foregroundStyle(TogetherLook.words)
        .padding(.horizontal, 8)
    }

    /// The words of a stretch somebody can't make: beside their column, where the others are free.
    private func nearWords(_ free: TogetherFree, _ columns: [Column], _ hours: CGRect) -> some View {
        let at = frame(free.from, free.to, hours, gap: 2)
        let wide = hours.width / CGFloat(max(1, columns.count))
        let k = columns.firstIndex { $0.person.id == free.missing } ?? columns.count
        let after = columns.count - k - 1
        let run = k >= after ? (x: CGFloat(0), n: CGFloat(k)) : (x: CGFloat(k + 1), n: CGFloat(after))
        let who = CasyStrings.togetherAllBut(free.missing.flatMap(model.person)?.first ?? "")
        return words(free, who)
            .frame(width: max(1, run.n * wide), height: max(1, at.height))
            .offset(x: hours.minX + run.x * wide, y: at.minY)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// Free for everyone, across all the columns; or for everyone but one.
    private func band(_ stretch: TogetherStretch, _ d: Int64, _ hours: CGRect, spread: Bool, here: Bool) -> some View {
        let free = stretch.free
        let there = frame(free.from, free.to, hours, gap: 2)
        let at = spread ? there : pile.map { cellFrame(free.from, free.to, $0) } ?? there
        let picked = model.pick.map { $0.day == d && $0.free.from == free.from } ?? false
        let missing = free.missing.flatMap(model.person)
        let who =
            missing.map { CasyStrings.togetherAllBut($0.first) }
            ?? (model.pile.isEmpty ? CasyStrings.togetherYouCan : CasyStrings.togetherEveryone)
        let shape = RoundedRectangle(cornerRadius: spread ? 10 : 7, style: .continuous)
        return pressed(here) { model.choose(d, stretch) } label: {
            shape
                .fill(missing != nil ? TogetherLook.near : TogetherLook.free)
                .overlay { shape.fill(TogetherLook.picked).opacity(picked && !spread ? 1 : 0) }
                .overlay { shape.strokeBorder(TogetherLook.picked, lineWidth: 2).opacity(picked && spread ? 1 : 0) }
                .overlay { if missing == nil { words(free, who).opacity(spread ? 1 : 0) } }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(missing != nil)
        .frame(width: at.width, height: max(1, at.height))
        .offset(x: at.minX, y: at.minY)
        .opacity(cell == nil && !spread ? 0 : 1)
        .transition(.opacity)
        .accessibilityHidden(!here)
        .accessibilityLabel("\(togetherWords(free)), \(who)")
        .accessibilityAddTraits(picked ? .isSelected : [])
        .accessibilityIdentifier(missing == nil ? "together.free" : "together.near")
    }
}

// MARK: - Along the bottom

/// The one button: always the next time that works, by name, into Planlæg with the people,
/// the day and the hour filled in.
struct TogetherPlanBar: View {
    private let model = TogetherModel.shared
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 48
    @ScaledMetric(relativeTo: .body) private var textSize: CGFloat = 17
    private var lang: Lang { CasyStrings.language == "en" ? .en : .da }

    private var words: String {
        if let pick = model.pick {
            let when = formatDate(isoString(pick.day), lang)
            return CasyStrings.togetherPlanAt(
                togetherShape(pick.free) == .allDay ? when : "\(when) \(togetherWords(pick.free))")
        }
        return model.day == nil ? CasyStrings.togetherNoDay : CasyStrings.togetherNoTime
    }

    var body: some View {
        let ready = model.pick != nil
        let waiting = model.busy.isEmpty && model.failure == nil
        Button { model.plan() } label: {
            HStack(spacing: 8) {
                if waiting {
                    ProgressView().controlSize(.small)
                } else {
                    LucideIcon("calendar-search", size: 20)
                    Text(verbatim: words)
                        .lineLimit(textSize > 24 ? 2 : 1)
                        .minimumScaleFactor(0.7)
                        .contentTransition(.numericText())
                }
            }
            .font(.system(size: textSize, weight: ready ? .semibold : .regular))
            .foregroundStyle(ready ? Theme.primary.color : Theme.mutedForeground.color)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .casyGlass()
        }
        .buttonStyle(.plain)
        .disabled(!ready)
        .animation(.snappy(duration: 0.3), value: words)
        .accessibilityIdentifier("together.plan")
    }
}
