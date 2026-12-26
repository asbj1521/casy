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
    /// Everyone can; those the rule asks for can (#308); one more is missing than it allows.
    static let everyone = Color(
        uiColor: UIColor {
            $0.userInterfaceStyle == .dark
                ? UIColor(red: 9 / 255, green: 104 / 255, blue: 77 / 255, alpha: 1)
                : UIColor(red: 142 / 255, green: 230 / 255, blue: 189 / 255, alpha: 1)
        })
    static let enough = Theme.emerald100.color
    static let near = Theme.emerald50.color
    static func fill(_ free: TogetherFree) -> Color { free.near ? near : free.missing.isEmpty ? everyone : enough }
    static let words = Theme.emerald800.color
    /// The stretch offered: solid, its white text checked (5.1 to 1), the same in the dark.
    static let picked = Color(red: 11 / 255, green: 127 / 255, blue: 88 / 255)
    /// An event you have agreed on (#337): the app's own orange, over everything else.
    static let agreed = Theme.cta.color
    /// Where one lies in a day of the month, from the timeline's top: tall enough to be read,
    /// however short it is.
    static func agreedSpan(_ event: TogetherEvent, in height: CGFloat = 71) -> (top: CGFloat, height: CGFloat) {
        let top = togetherMonthScale(event.from) * height
        let tall = max(17, togetherMonthScale(event.to) * height - top)
        return (min(top, height - tall), tall)
    }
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

/// "18-23", as its clock has it; a day of a longer one as that day is taken: "fra 17".
@MainActor func togetherWords(_ event: TogetherEvent) -> String {
    let day = startOfDay(event.start, appTimeZone)
    guard startOfDay(event.end - 1, appTimeZone) == day else { return togetherWords(TogetherFree(from: event.from, to: event.to)) }
    let hour = { (ms: Int64) in 12 + Double(ms - atHour(day, 12, appTimeZone)) / 3_600_000 }
    return "\(togetherHour(hour(event.start)))-\(togetherHour(hour(event.end)))"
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
                            picked: model.first.map { $0.day == day.date && $0.free.from == stretch.free.from } ?? false
                        )
                        .frame(width: column - 2 * Self.inset, height: bottom - top)
                        .offset(x: column * CGFloat(c) + Self.inset, y: top)
                        .transition(.opacity)
                    }
                }
            }
            ForEach(Array(days.enumerated()), id: \.offset) { c, day in
                if day.inMonth {
                    ForEach(model.agreed[day.date] ?? []) { event in
                        let span = TogetherLook.agreedSpan(event)
                        Text(verbatim: event.title)
                            .font(.casy(size: 11, weight: .semibold))
                            .tracking(-0.2)
                            .lineLimit(span.height >= 32 ? 2 : 1)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 3)
                            .frame(width: column - 2 * Self.inset, height: span.height)
                            .background(TogetherLook.agreed, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .offset(x: column * CGFloat(c) + Self.inset, y: span.top)
                            .transition(.opacity)
                    }
                }
            }
        }
        .frame(height: Self.height, alignment: .topLeading)
    }
}

/// The agreed events of a week, to press over the days (#337): each opens itself, the rest of
/// its day the day.
struct TogetherAgreedTaps: View {
    let days: [MonthDay]
    let column: CGFloat
    private let model = TogetherModel.shared

    var body: some View {
        if model.laid {
            ForEach(Array(days.enumerated()), id: \.offset) { c, day in
                if day.inMonth {
                    ForEach(model.agreed[day.date] ?? []) { event in
                        let span = TogetherLook.agreedSpan(event)
                        // A little more than is seen, for the finger.
                        let tall = max(30, span.height)
                        Button { model.open(event) } label: { Color.clear.contentShape(Rectangle()) }
                            .buttonStyle(.plain)
                            .frame(width: column, height: tall)
                            .offset(x: column * CGFloat(c), y: 40 + min(71 - tall, max(0, span.top - (tall - span.height) / 2)))
                            .accessibilityLabel("\(event.title), \(togetherWords(event))")
                            .accessibilityIdentifier("together.event.\(event.title)")
                    }
                }
            }
        }
    }
}

/// The days' timelines, as rounded columns.
private struct DayColumns: Shape {
    let days: [Bool]
    let column: CGFloat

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
    let column: CGFloat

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
            .fill(picked ? TogetherLook.picked : TogetherLook.fill(free))
            .overlay {
                if free.missing.isEmpty {
                    if height >= 12 { words(lines: height >= 30 ? 2 : 1) }
                } else if height >= 18 {
                    // Who it is without, and when, where there is room for both.
                    if free.near {
                        faces.opacity(0.7)
                    } else if height >= 31 {
                        VStack(spacing: 0) {
                            words(lines: height >= 46 ? 2 : 1)
                            faces
                        }
                    } else {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 1) {
                                words(lines: 1).fixedSize()
                                faces
                            }
                            faces
                        }
                    }
                }
            }
    }

    private func words(lines: Int) -> some View {
        Text(verbatim: togetherWords(free))
            .font(.casy(size: 11, weight: .semibold))
            .tracking(-0.2)
            .lineLimit(lines)
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.75)
            .foregroundStyle(picked ? .white : TogetherLook.words)
            .padding(.horizontal, 1)
    }

    /// At most two, and how many more.
    private var faces: some View {
        let people = free.missing.compactMap(TogetherModel.shared.person)
        let shown = people.count > 2 ? 1 : people.count
        return HStack(spacing: -4) {
            ForEach(people.prefix(shown)) { TogetherFace(person: $0, size: 18, ring: false) }
            if people.count > shown {
                Text(verbatim: "+\(people.count - shown)")
                    .font(.casy(size: 10, weight: .semibold))
                    .foregroundStyle(picked ? .white : TogetherLook.words)
                    .padding(.leading, 6)
            }
        }
    }
}

/// What a day says aloud while the pile is on it.
@MainActor func togetherDayWords(_ day: Int64) -> String? {
    let model = TogetherModel.shared
    guard model.laid else { return nil }
    let events = (model.agreed[day] ?? []).map { "\($0.title) \(togetherWords($0).lowercased())" }
    let free = (model.days[day] ?? []).map { s in
        if !s.free.missing.isEmpty {
            return "\(CasyStrings.togetherAllBut(model.names(s.free))) \(togetherWords(s.free).lowercased())"
        }
        return "\(model.pile.isEmpty ? CasyStrings.togetherYouCan : CasyStrings.togetherEveryone) \(togetherWords(s.free).lowercased())"
    }
    return events.isEmpty && free.isEmpty ? nil : (events + free).joined(separator: ", ")
}

// MARK: - Faces

/// Somebody on the pile: their picture ringed in their sheet's colour, or their letter on it.
struct TogetherFace: View {
    let person: TogetherPerson
    var size: CGFloat = 30
    /// A thin ring round a letter too: the faces in Venner, and theirs in the shared calendar's list.
    var ring = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if let url = person.url {
                RemoteImage(url: url) { letter }
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(Circle())
                    .overlay(edge(ring ? 2 : max(1.5, size / 16)))
            } else if ring {
                letter.overlay(edge(2))
            } else {
                letter
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func edge(_ width: CGFloat) -> some View {
        Circle().strokeBorder(Color(rgb: person.color), lineWidth: width)
    }

    private var letter: some View {
        Circle()
            .fill(Color(rgb: CasyCore.tint(person.color, dark: scheme == .dark)))
            .overlay {
                Text(verbatim: person.called.letter)
                    .font(.system(size: size * 0.44, weight: .semibold))
                    .foregroundStyle(Color(rgb: CasyCore.shade(person.color, dark: scheme == .dark)))
            }
    }
}

/// Who is on the page, one piece in three places: beside Kalendere on your own month, two
/// faces to press; in the toolbar's corner, where I dag was, while it is open, with an arrow
/// down; and expanded from there over the month, in glass and no wider than the button. Two
/// columns then: the people, those in it at the top and the rest under them, each flying to
/// its place as it is tapped, and last a + to Venner, where more come from, which stays in
/// sight when there are more people than there is room for; and your groups, each a whole row
/// in one press.
struct TogetherPeople: View {
    /// Its left edge on your own month, and the toolbar's width.
    let home: CGFloat
    let width: CGFloat
    /// The furthest down it may go.
    let room: CGFloat
    let open: () -> Void

    private enum Place { case home, corner, dropped }
    private let model = TogetherModel.shared
    @Environment(\.colorScheme) private var scheme
    @State private var scroll = ScrollPosition(edge: .top)
    /// The one just tapped flies over the others.
    @State private var moved: String?
    @State private var note: CGFloat = 0

    /// The button's width and the list's: it only ever grows downwards.
    private static let wide: CGFloat = 132
    private static let pad: CGFloat = 8
    private static let small: CGFloat = 30
    private static let big: CGFloat = 50
    private static let step: CGFloat = 57
    /// The groups' column, from the left.
    private static let second: CGFloat = wide - pad - big
    /// Between those in it and the rest.
    private static let gap: CGFloat = 9
    private static let fall = Animation.spring(response: 0.42, dampingFraction: 0.82)
    private static let fly = Animation.spring(response: 0.46, dampingFraction: 0.76)

    private var place: Place { !model.isOpen ? .home : model.dropped ? .dropped : .corner }

    /// How many faces show in the button: two on your month; four in the corner, or three and how many more.
    private var shown: Int {
        let n = model.row.count
        return place == .home ? min(n, 2) : n > 4 ? 3 : n
    }

    /// From one face to the next in the button: side by side while there is room.
    private var apart: CGFloat { place == .home || model.row.count > 3 ? 21 : model.row.count == 3 ? 29 : 34 }

    /// The people's column and the groups', as tall as they would be.
    private var peopleTall: CGFloat { under(model.friends.count) + Self.big + 2 * Self.pad }

    /// How far down the list the one after `n` people is, past the line between those in it and the rest.
    private func under(_ n: Int) -> CGFloat {
        CGFloat(n) * Self.step + (model.row.isEmpty || model.others.isEmpty || n < model.row.count ? 0 : Self.gap)
    }
    private var groupsTall: CGFloat { CGFloat(model.pickable.count + 1) * Self.step - (Self.step - Self.big) + 2 * Self.pad }

    private var size: CGSize {
        switch place {
        case .home: CGSize(width: 10 + Self.small + CGFloat(max(0, shown - 1)) * 21, height: 40)
        case .corner: CGSize(width: Self.wide, height: 40)
        case .dropped: CGSize(width: Self.wide, height: min(room, max(peopleTall, groupsTall) + note))
        }
    }

    var body: some View {
        let place = place
        let size = size
        let down = place == .dropped
        // Round about the first circle, once it is down.
        let shape = RoundedRectangle(cornerRadius: down ? Self.pad + Self.big / 2 : 20, style: .continuous)
        ZStack(alignment: .topLeading) {
            people(down, size)
            button(place)
            if down {
                groups(size).transition(.opacity)
                promise
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { note = $0 }
                    .offset(y: size.height - note)
                    .transition(.opacity)
            }
            arrow
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipShape(shape)
        .contentShape(shape)
        .casyGlass(in: shape, clear: place == .home)
        .overlay { if !down { press } }
        .accessibilityElement(children: .contain)
        .offset(x: place == .home ? home : width - size.width)
        .animation(Self.fall, value: model.dropped)
        .animation(Self.fly, value: model.row)
        .onChange(of: model.dropped) { _, down in
            // The faces in the corner are the first of the list again.
            if !down { withAnimation(Self.fall) { scroll.scrollTo(edge: .top) } }
        }
    }

    /// All of the button is one, until it is expanded.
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

    /// What the button has beside the faces: a name when there is only one, and nobody's face when there are none.
    @ViewBuilder private func button(_ place: Place) -> some View {
        let corner = place == .corner
        if let only = model.faces.first, model.row.count == 1 {
            Text(verbatim: only.called.circle)
                .font(.casy(size: 15, weight: .medium))
                .foregroundStyle(Theme.foreground.color)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(width: 56, height: 40, alignment: .leading)
                .offset(x: 41)
                .opacity(corner ? 1 : 0)
                .accessibilityHidden(true)
        } else if model.row.isEmpty {
            LucideIcon("users", size: 20)
                .foregroundStyle(Theme.mutedForeground.color)
                .frame(width: 40, height: 40)
                .offset(x: 4)
                .opacity(corner ? 1 : 0)
        }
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
                .frame(width: down ? Self.wide / 2 : 34, height: down ? Self.step : 40)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .offset(x: down ? Self.wide / 2 : Self.wide - 34)
            .allowsHitTesting(down)
            .accessibilityHidden(!down)
            .accessibilityLabel(CasyStrings.togetherWhoDone)
            .accessibilityIdentifier("together.fold")
            .transition(.opacity)
        }
    }

    // MARK: The people

    private func people(_ down: Bool, _ size: CGSize) -> some View {
        // The + is after everyone, or at the bottom when they are more than there is room for.
        let all = Self.pad + under(model.friends.count)
        let last = min(all, size.height - note - Self.pad - Self.big)
        let tall = down ? last : size.height
        return ScrollView(.vertical, showsIndicators: false) {
            ZStack(alignment: .topLeading) {
                ForEach(model.friends) { circle($0, down) }
                if down, !model.row.isEmpty, !model.others.isEmpty {
                    Rectangle().fill(Theme.border.color).frame(width: 30, height: 1)
                        .offset(x: Self.pad + 10, y: Self.pad + CGFloat(model.row.count) * Self.step)
                        .transition(.opacity)
                }
            }
            .frame(width: down ? Self.wide / 2 : size.width, height: down ? all : 40, alignment: .topLeading)
        }
        .scrollPosition($scroll)
        .scrollDisabled(!down)
        .scrollBounceBehavior(.basedOnSize)
        // On their way from the button they cross the other column.
        .scrollClipDisabled()
        .frame(width: down ? Self.wide / 2 : size.width, height: tall, alignment: .topLeading)
        .mask(alignment: .topLeading) { fade(tall, more: down && all > tall) }
        .overlay(alignment: .topLeading) { if down { more.offset(x: Self.pad, y: last).transition(.opacity) } }
    }

    /// Somebody who isn't in the list: Venner, where friends are added and asked.
    private var more: some View {
        Button { HomeModel.shared.press("friends") } label: {
            LucideIcon("plus", size: 20)
                .foregroundStyle(Theme.primary.color)
                .frame(width: Self.big, height: Self.big)
                .background { Circle().fill(Theme.muted.color).scaleEffect(0.9) }
                .contentShape(Circle().inset(by: -3))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(CasyStrings.profileFriends)
        .accessibilityIdentifier("together.more")
    }

    /// Cut over the + and the promise at the bottom, softly while there are more to scroll to.
    private func fade(_ tall: CGFloat, more: Bool) -> some View {
        VStack(spacing: 0) {
            Rectangle()
            LinearGradient(colors: [.black, .black.opacity(more ? 0 : 1)], startPoint: .top, endPoint: .bottom).frame(height: 18)
        }
        .frame(width: Self.wide, height: max(18, tall))
    }

    private func circle(_ person: TogetherPerson, _ down: Bool) -> some View {
        let at = model.row.firstIndex(of: person.id)
        let on = at != nil
        let n = at ?? model.others.firstIndex { $0.id == person.id } ?? 0
        let size = down ? Self.big : Self.small
        let more = place == .corner && on && model.row.count > 4 && n == 3
        return Button {
            moved = person.id
            model.toggle(person.id)
        } label: {
            bubble(person, size: size, named: down, on: on)
                .opacity(more ? 0 : 1)
                .overlay {
                    if more {
                        Text(verbatim: "+\(model.row.count - 3)")
                            .font(.casy(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.mutedForeground.color)
                            .transition(.opacity)
                    }
                }
        }
        .buttonStyle(.plain)
        .opacity(down || (on && (n < shown || more)) ? 1 : 0)
        .offset(
            x: down ? Self.pad : on ? 5 + CGFloat(n) * apart + (more ? (model.row.count > 12 ? 6 : 2) : 0) : Self.pad,
            y: down ? Self.pad + under(on ? n : model.row.count + n) : on ? 5 : 30)
        .zIndex(moved == person.id ? 1000 : on ? Double(500 - n) : 0)
        .animation(Self.fall.delay(down ? Double(min(n, 8)) * 0.018 : 0), value: model.dropped)
        .allowsHitTesting(down)
        .accessibilityHidden(!down)
        .accessibilityLabel(person.name)
        .accessibilityValue(said(person, on))
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("together.\(on ? "face" : "friend").\(person.name)")
    }

    private func bubble(_ person: TogetherPerson, size: CGFloat, named: Bool, on: Bool) -> some View {
        let color = Color(rgb: person.color)
        let missing = model.unknown.contains(person.id)
        // Outside it only the circle is faded: the name is there to be read.
        let faded = on ? 1 : 0.55
        return ZStack {
            Circle().fill(Color(rgb: CasyCore.tint(person.color, dark: scheme == .dark))).opacity(faded)
            if let url = person.url {
                RemoteImage(url: url) { Color.clear }
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .overlay(alignment: .bottom) {
                        // Their name on their picture, as the others have it in their circle.
                        Text(verbatim: person.called.circle)
                            .font(.casy(size: 10.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .padding(.horizontal, 6)
                            .padding(.bottom, 5)
                            .frame(width: size, height: size * 0.5, alignment: .bottom)
                            .background(LinearGradient(colors: [.clear, .black.opacity(0.62)], startPoint: .top, endPoint: .bottom))
                            .opacity(named ? 1 : 0)
                    }
                    .clipShape(Circle())
                    .opacity(faded)
            } else {
                let ink = on ? Color(rgb: CasyCore.shade(person.color, dark: scheme == .dark)) : Theme.mutedForeground.color
                Text(verbatim: person.called.letter)
                    .font(.casy(size: 13, weight: .semibold))
                    .foregroundStyle(ink)
                    .opacity(named ? 0 : 1)
                Text(verbatim: person.called.circle)
                    .font(.casy(size: 14, weight: .semibold))
                    .tracking(-0.2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, 4)
                    .foregroundStyle(ink)
                    .opacity(named ? 1 : 0)
            }
            // Dashed around someone with no calendar: along, but none of their hours are here.
            Circle()
                .strokeBorder(color, style: StrokeStyle(lineWidth: named ? 2 : 1.5, dash: named && missing ? [4, 3.5] : []))
                .opacity(named || person.url != nil ? faded : 0)
        }
        .frame(width: size, height: size)
        .grayscale(on ? 0 : 1)
        .scaleEffect(on ? 1 : 0.9)
        // Ringed in the button's own white where they overlap.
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
        .contentShape(Circle().inset(by: -3))
    }

    private func said(_ person: TogetherPerson, _ on: Bool) -> String {
        if on, model.unknown.contains(person.id) { return CasyStrings.togetherNoneYet }
        let words = on ? CasyStrings.togetherIsOn : CasyStrings.togetherIsOff
        return model.outdated[person.id].map { "\(words), \(TogetherModel.since($0, CasyStrings.language == "en" ? .en : .da))" }
            ?? words
    }

    // MARK: The groups

    /// Your groups under the arrow, square where people are round.
    private func groups(_ size: CGSize) -> some View {
        let tall = max(18, size.height - note - Self.step)
        return ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: Self.step - Self.big) { ForEach(model.pickable) { tile($0) } }
                .padding(.vertical, Self.pad)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: Self.big, height: tall)
        .mask { fade(tall, more: groupsTall - Self.step > tall) }
        .offset(x: Self.second, y: Self.step)
    }

    /// A whole group in one press: theirs and nobody else's, and off again with the next.
    private func tile(_ group: CasyAPI.Group) -> some View {
        let picked = model.group?.id == group.id
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let url = group.pictureUrl.flatMap(URL.init(string:))
        return Button {
            moved = nil
            model.press(group)
        } label: {
            ZStack {
                shape.fill(Theme.muted.color)
                if let url {
                    RemoteImage(url: url) { Color.clear }
                        .scaledToFill()
                        .frame(width: Self.big, height: Self.big)
                } else {
                    LucideIcon("users", size: 18)
                        .foregroundStyle(picked ? Theme.primary.color : Theme.mutedForeground.color)
                        .offset(y: -7)
                }
                // On one line, cut where it ends: a long name never breaks inside a word.
                Text(verbatim: group.name)
                    .font(.casy(size: 10.5, weight: .semibold))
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

    // MARK: The promise

    /// In sight while people are chosen: what they see of each other, and never more. What
    /// there is to say of the one just tapped takes its place for a moment.
    private var promise: some View {
        ZStack {
            Text(CasyStrings.togetherNote)
                .accessibilityIdentifier("together.note")
                .opacity(model.about == nil ? 1 : 0)
            if let about = model.about {
                Text(verbatim: about).foregroundStyle(Theme.foreground.color).transition(.opacity)
                    .accessibilityIdentifier("together.about")
            }
        }
        .font(.caption2)
        // Any larger, it would take the people's room.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        // On glass, over whatever is under it: more than the pages' muted grey.
        .foregroundStyle(Theme.foreground.color.opacity(0.78))
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .padding(.bottom, 14)
        .frame(width: Self.wide)
        .overlay(alignment: .top) { Rectangle().fill(Theme.border.color).frame(height: 1).padding(.horizontal, 14) }
    }
}

/// A tap beside the expanded list closes it, as a menu's; a swipe there still moves what is
/// under it, so the calendar can be looked through while people come and go.
struct TapBesideTheList: ViewModifier {
    private let model = TogetherModel.shared

    func body(content: Content) -> some View {
        content.gesture(TapGesture().onEnded { model.drop(false) }, including: model.dropped ? .all : .subviews)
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
            width: size.width, pressing: flight.quick ? 0.16 : 0.45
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
                let (after, long) = flight.quick ? (0.11, 0.2) : (0.18, 0.42)
                withAnimation(.easeInOut(duration: long).delay(flight.land.at + flight.land.duration + after)) { faded = true }
            }
        }
        .onChange(of: flight.held) { _, held in
            // The last one is down and your calendar has given way: straightened, and faded off it.
            guard !held else { return }
            lying = true
            pressed = true
            withAnimation(.easeInOut(duration: flight.quick ? 0.2 : 0.4).delay(flight.quick ? 0.09 : 0.14)) { faded = true }
        }
        .task {
            guard !flight.away, !flight.held else { return }
            try? await Task.sleep(for: .seconds(flight.land.at + flight.land.duration + (flight.quick ? 0 : 0.04)))
            lying = true
            try? await Task.sleep(for: .milliseconds(flight.quick ? 20 : 60))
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
                Text(verbatim: title).font(.casy(size: 30, weight: .bold)).tracking(-0.75)
                    .foregroundStyle(Theme.foreground.color),
                at: CGPoint(x: 12, y: Self.titleY), anchor: .leading)
            for c in 0..<7 {
                let day = wallTime(2026, 0, 5 + c, 12, appTimeZone)
                context.draw(
                    Text(verbatim: String(weekdayShortName(day, lang).prefix(1)).uppercased())
                        .font(.casy(size: 12, weight: .medium))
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
                        Text(verbatim: "\(localDate(day, appTimeZone).day)").font(.casy(size: 18))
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

/// The open day's name, where the month's was. By itself, so a swipe that turns it redraws
/// nothing else.
struct TogetherDayTitle: View {
    let day: Int64
    private let model = TogetherModel.shared
    private var lang: Lang { CasyStrings.language == "en" ? .en : .da }

    var body: some View {
        let name = capitalize(dayLabel(model.passing ?? day, lang))
        Text(verbatim: name)
            .font(.casy(size: 24, weight: .bold))
            .contentTransition(.numericText())
            .animation(.snappy(duration: 0.3), value: name)
    }
}

/// A day of the pile spread out: everyone side by side, each in their own column, and the
/// green across them all. It grows out of the day's own little timeline; then the days beside
/// it are there to swipe to, on the home page's own paging surface, so a finger may land on
/// anything, with the week's glass over the date.
struct TogetherDayView: View {
    /// The day it closes into: the one in view.
    @Binding var day: Int64
    let spread: Bool
    /// All the way open: it can be swiped.
    let grown: Bool
    /// The day's cell in the month, in this view's coordinates; nil only fades.
    let cell: CGRect?
    /// What the button along the bottom takes.
    let bottom: CGFloat

    private let model = TogetherModel.shared
    @State private var pager = DayPager()
    /// The paging days are drawn, exactly over the one that grew.
    @State private var ready = false
    @State private var event: ShownEvent?

    /// The week's numbers and the line under them; everyone's faces.
    private static let strip: CGFloat = 49
    static let faces: CGFloat = 46
    static let gutter: CGFloat = 50

    var body: some View {
        GeometryReader { box in
            let hours = max(100, box.size.height - Self.strip - Self.faces - bottom)
            let page = CGSize(width: box.size.width - Self.gutter, height: Self.faces + hours)
            ZStack(alignment: .topLeading) {
                Theme.card.color
                    .frame(width: box.size.width, height: box.size.height + 100)
                    .opacity(spread ? 1 : 0)
                TogetherHours(top: Self.strip + Self.faces, height: hours, width: box.size.width).opacity(spread ? 1 : 0)
                Group {
                    if grown {
                        TogetherPages(
                            day: day, pager: pager, page: page, ready: $ready, turned: { day = $0 }, open: { event = $0 })
                            .opacity(ready ? 1 : 0)
                    }
                    // The one that grew, gone while the paging days lie exactly over it.
                    if !(grown && ready) {
                        TogetherDayPage(
                            day: day, page: page, spread: spread, here: true,
                            cell: cell?.offsetBy(dx: -Self.gutter, dy: -Self.strip), open: { event = $0 }
                        )
                        .transition(.identity)
                    }
                    TogetherColumnFaces(page: page).opacity(spread ? 1 : 0)
                }
                .frame(width: page.width, height: page.height, alignment: .topLeading)
                .modifier(TapBesideTheList())
                .offset(x: Self.gutter, y: Self.strip)
                week.opacity(spread ? 1 : 0)
            }
        }
        .onChange(of: grown) { _, grown in if !grown { ready = false } }
        .sheet(item: $event) { EventSheet(event: $0) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("together.day")
    }

    /// The home page's week, a dot under each day: orange with an event you have agreed on, green
    /// when everyone has time together.
    private var week: some View {
        VStack(spacing: 0) {
            WeekStrip(
                day: Binding(
                    get: { model.day ?? day },
                    set: { wanted in
                        guard wanted != model.day, model.reaches(wanted) else { return }
                        model.show(wanted)
                        day = wanted
                    }),
                span: 1, pager: pager,
                look: WeekLook(
                    letters: false, inset: 0, name: "together.week", paper: Theme.card.color, votes: false,
                    dot: { d in
                        if model.agreed[d] != nil { return TogetherLook.agreed }
                        return model.days[d]?.contains { !$0.free.near } == true ? TogetherLook.picked : nil
                    },
                    said: togetherDayWords, reach: model.reaches))
            Rectangle().fill(Theme.border.color.opacity(0.7)).frame(height: 1)
        }
        .background(Theme.card.color)
    }
}

/// The hours' names and lines, still while the days go by.
private struct TogetherHours: View {
    let top: CGFloat
    let height: CGFloat
    let width: CGFloat

    var body: some View {
        let from = Int(togetherFrom)
        let step = height / CGFloat(togetherTo - togetherFrom)
        ZStack(alignment: .topLeading) {
            ForEach(from...Int(togetherTo), id: \.self) { h in
                let y = top + CGFloat(h - from) * step
                Rectangle().fill(Theme.border.color.opacity(0.7))
                    .frame(width: width - TogetherDayView.gutter, height: 1)
                    .offset(x: TogetherDayView.gutter, y: y)
                Text(verbatim: h < 10 ? "0\(h):00" : "\(h):00")
                    .font(.casy(size: 11).monospacedDigit())
                    .foregroundStyle(Theme.mutedForeground.color)
                    .frame(width: TogetherDayView.gutter - 6, height: 14, alignment: .trailing)
                    .offset(y: y - 7)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Everyone over their column: the same people every day, so they stay as the days go by.
private struct TogetherColumnFaces: View {
    let page: CGSize
    private let model = TogetherModel.shared

    var body: some View {
        let people = model.columns
        let wide = (page.width - 6) / CGFloat(max(1, people.count))
        ZStack(alignment: .topLeading) {
            ForEach(Array(people.enumerated()), id: \.element.id) { k, person in
                TogetherFace(person: person, size: min(32, wide - 4))
                    .frame(width: wide, height: TogetherDayView.faces)
                    .offset(x: wide * CGFloat(k))
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
    }
}

/// The days to swipe through: one native paging surface, as the home page's hours are
/// (`DayHours`), so a swipe takes over from whatever is under the finger, and only the days
/// around the one in view are drawn. Nothing but the offset changes while it moves.
private struct TogetherPages: View {
    let pager: DayPager
    let page: CGSize
    @Binding var ready: Bool
    let turned: (Int64) -> Void
    let open: (ShownEvent) -> Void

    private let model = TogetherModel.shared
    @State private var dates: [Int64]
    @State private var center: Int
    @State private var horizontal: ScrollPosition
    /// The day a swipe just turned to: already where it should be.
    @State private var paged: Int64?
    /// The finger is off it, and it glides to where it stops.
    @State private var gliding = false

    /// On `day` from the first frame.
    init(
        day: Int64, pager: DayPager, page: CGSize, ready: Binding<Bool>, turned: @escaping (Int64) -> Void,
        open: @escaping (ShownEvent) -> Void
    ) {
        self.pager = pager
        self.page = page
        _ready = ready
        self.turned = turned
        self.open = open
        let dates = TogetherModel.shared.dates()
        let at = dates.firstIndex(of: day) ?? 0
        _dates = State(initialValue: dates)
        _center = State(initialValue: at)
        _horizontal = State(initialValue: ScrollPosition(x: CGFloat(at) * page.width))
    }

    var body: some View {
        let range = max(0, center - 2)...max(0, min(center + 2, dates.count - 1))
        ScrollView(.horizontal) {
            ZStack(alignment: .topLeading) {
                ForEach(range, id: \.self) { i in
                    TogetherDayPage(day: dates[i], page: page, spread: true, here: ready && dates[i] == model.day, cell: nil, open: open)
                        .equatable()
                        .offset(x: CGFloat(i) * page.width)
                }
            }
            .frame(width: CGFloat(dates.count) * page.width, height: page.height, alignment: .topLeading)
        }
        .scrollTargetBehavior(.paging)
        .scrollIndicators(.hidden)
        .scrollPosition($horizontal)
        .frame(width: page.width, height: page.height)
        .onAppear { jump(to: model.day) }
        .task {
            // Laid out only after it appeared, it may still be at the first day: asked again.
            for _ in 0..<20 where !ready {
                try? await Task.sleep(for: .milliseconds(16))
                if !ready, !pager.tracking { jump(to: model.day) }
            }
        }
        .onChange(of: page.width) { _, _ in jump(to: model.day) }
        .onChange(of: model.day) { _, day in
            if paged == day {
                paged = nil
            } else {
                jump(to: day)
            }
        }
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.x } action: { _, x in
            pager.x = x
            if !ready, abs(x - CGFloat(center) * page.width) < 1 { ready = true }
            if gliding { model.pass(dates[min(dates.count - 1, max(0, Int((x / page.width).rounded())))]) }
        }
        .onScrollPhaseChange { _, phase, context in
            let i = min(dates.count - 1, max(0, Int((context.geometry.contentOffset.x / page.width).rounded())))
            if phase == .interacting || phase == .decelerating {
                if !pager.tracking { pager.origin = center }
                pager.tracking = true
            }
            gliding = phase == .decelerating
            // A fresh swipe while the last still glides: the days ahead are ready for it.
            if phase == .interacting, i != center {
                center = i
                pager.page = i
            }
            guard phase == .idle, pager.tracking else { return }
            pager.tracking = false
            center = i
            pager.page = i
            guard dates[i] != model.day else { return model.pass(dates[i]) }
            pager.swipedTo = dates[i]
            paged = dates[i]
            withAnimation(TogetherModel.settle) { model.show(dates[i]) }
            turned(dates[i])
        }
    }

    /// Straight there, as the home page's hours: the week's glass is what glides.
    private func jump(to day: Int64?) {
        guard let day, let i = dates.firstIndex(of: day) else { return }
        pager.tracking = false
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            center = i
            pager.page = i
            pager.width = page.width
            pager.x = CGFloat(i) * page.width
            horizontal.scrollTo(x: CGFloat(i) * page.width)
        }
        // The first day of all is where the surface starts: nothing moves to say it is there.
        if i == 0 { ready = true }
    }
}

/// One day of it, everyone's hours side by side and the green across them.
private struct TogetherDayPage: View, Equatable {
    let day: Int64
    let page: CGSize
    /// Out in its columns, or still the little timeline in the month's cell.
    let spread: Bool
    /// The day in view. The ones beside it, waiting off the screen, are only drawn: nothing in
    /// them to press, or for VoiceOver to find.
    let here: Bool
    let cell: CGRect?
    let open: (ShownEvent) -> Void

    private let model = TogetherModel.shared
    @Environment(\.colorScheme) private var scheme
    private var dark: Bool { scheme == .dark }

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.day == b.day && a.page == b.page && a.spread == b.spread && a.here == b.here && a.cell == b.cell
    }

    private struct Column: Identifiable {
        let person: TogetherPerson
        let blocks: [TogetherBlock]
        var id: String { person.id }
    }

    private var hours: CGRect {
        CGRect(x: 0, y: TogetherDayView.faces, width: page.width - 6, height: page.height - TogetherDayView.faces)
    }

    /// Where the day lies in its cell: under the number, as the month draws it.
    private var pile: CGRect? {
        cell.map { CGRect(x: $0.minX + 2, y: $0.minY + 41, width: $0.width - 4, height: 71) }
    }

    var body: some View {
        let people = model.columns
        let columns = people.map { p in Column(person: p, blocks: p.id == model.me?.id ? model.mine(day) : model.blocks(p.id, day)) }
        let wide = hours.width / CGFloat(max(1, columns.count))
        let free = model.days[day] ?? []
        let past = day < startOfDay(Native.now, appTimeZone)
        ZStack(alignment: .topLeading) {
            // Without somebody: under their hours, which are what is in the way.
            ForEach(free.filter { !$0.free.missing.isEmpty }) { band($0) }
            ForEach(Array(columns.enumerated()), id: \.element.id) { k, column in
                let slot = CGRect(x: wide * CGFloat(k), y: hours.minY, width: wide, height: hours.height)
                ForEach(Array(column.blocks.enumerated()), id: \.offset) { _, block in
                    self.block(block, column, slot)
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
            ForEach(free.filter { !$0.free.missing.isEmpty }) {
                nearWords($0.free, columns).opacity(spread ? 1 : 0).transition(.opacity)
            }
            ForEach(free.filter(\.free.missing.isEmpty)) { band($0) }
            ForEach(model.agreed[day] ?? []) { agreed($0, people.map(\.id)) }
            if free.isEmpty, !past, spread, !model.busy.isEmpty {
                Text(CasyStrings.togetherNobody)
                    .font(.casy(size: 13, weight: .medium))
                    .foregroundStyle(Theme.mutedForeground.color)
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(Theme.card.color.opacity(0.92), in: Capsule())
                    .overlay(Capsule().strokeBorder(Theme.border.color, lineWidth: 1))
                    .frame(width: hours.width)
                    .offset(y: hours.maxY - 40)
                    .transition(.opacity)
            }
        }
        .frame(width: page.width, height: page.height, alignment: .topLeading)
        .opacity(past && spread ? 0.55 : 1)
        .accessibilityHidden(!here)
    }

    private func said(_ blocks: [TogetherBlock]) -> String {
        blocks.isEmpty
            ? CasyStrings.togetherAllDay
            : CasyStrings.togetherBusy(
                blocks.map { togetherWords(TogetherFree(from: $0.from, to: $0.to)).lowercased() }.joined(separator: ", "))
    }

    /// Somebody's busy hours: a layer of ink in the cell, their own colour once spread out.
    private func block(_ b: TogetherBlock, _ column: Column, _ slot: CGRect) -> some View {
        let from = frame(b.from, b.to, slot.insetBy(dx: 3, dy: 0), gap: 2)
        let at = spread ? from : pile.map { cellFrame(b.from, b.to, $0) } ?? from
        let color = column.person.color
        return RoundedRectangle(cornerRadius: spread ? 7 : 2, style: .continuous)
            .fill(TogetherLook.ink(dark))
            .overlay { Color(rgb: CasyCore.tint(color, dark: dark)).opacity(spread ? 1 : 0) }
            .overlay(alignment: .leading) { Color(rgb: color).frame(width: 3).opacity(spread ? 1 : 0) }
            .overlay(alignment: .topLeading) {
                if column.person.id == model.me?.id { titles(b, at.size).opacity(spread ? 1 : 0) }
            }
            .clipShape(RoundedRectangle(cornerRadius: spread ? 7 : 2, style: .continuous))
            .frame(width: at.width, height: max(1, at.height))
            .offset(x: at.minX, y: at.minY)
            .opacity(cell == nil && !spread ? 0 : 1)
    }

    /// Your own hours say what they are, to you, where a name has room: one line of it. A tap
    /// opens the event; where several lie on each other, it asks which.
    private func titles(_ b: TogetherBlock, _ size: CGSize) -> some View {
        let shown = HomeModel.shared.day(day).calendar
        let opens = atHour(day, togetherFrom, appTimeZone)
        let hour = { (ms: Int64) in togetherFrom + Double(ms - opens) / 3_600_000 }
        let place = { (h: Double) in (min(b.to, max(b.from, h)) - b.from) / max(0.01, b.to - b.from) * size.height }
        let mine = shown.segments
            .filter { !$0.allDay && hour($0.end) > b.from && hour($0.start) < b.to }
            .map { Mine(event: $0, top: place(hour($0.start)), bottom: place(hour($0.end))) }
        return ZStack(alignment: .topLeading) {
            ForEach(Array(together(mine).enumerated()), id: \.offset) { _, several in
                let top = several.map(\.top).min() ?? 0
                let height = max(1, (several.map(\.bottom).max() ?? 0) - top)
                Group {
                    if several.count == 1, let one = several.first {
                        pressed { open(ShownEvent(segment: one.event, calendar: shown)) } label: {
                            name([shown.label(one.event)], CGSize(width: size.width, height: height))
                        }
                    } else {
                        Menu {
                            ForEach(Array(several.enumerated()), id: \.offset) { _, one in
                                Button(shown.label(one.event)) { open(ShownEvent(segment: one.event, calendar: shown)) }
                            }
                        } label: {
                            name(several.map { shown.label($0.event) }, CGSize(width: size.width, height: height))
                        }
                        .allowsHitTesting(here && !model.dropped)
                        .accessibilityIdentifier("together.several")
                    }
                }
                .buttonStyle(.plain)
                .frame(height: height)
                .overlay(alignment: .top) {
                    if top > 1 { Color(rgb: TogetherModel.yours).opacity(0.3).frame(height: 1) }
                }
                .offset(y: top)
            }
        }
    }

    private struct Mine {
        let event: DaySegment
        let top: CGFloat
        let bottom: CGFloat
    }

    /// Those that lie on each other, or too close for a finger to tell them apart, as one.
    private func together(_ mine: [Mine]) -> [[Mine]] {
        var out: [[Mine]] = []
        for one in mine.sorted(by: { ($0.top, $0.bottom) < ($1.top, $1.bottom) }) {
            if let last = out.last, let end = last.map(\.bottom).max(), let top = last.first?.top,
                one.top < end - 1 || one.top - top < 15
            {
                out[out.count - 1].append(one)
            } else {
                out.append([one])
            }
        }
        return out
    }

    /// The first one's name, and how many more; nothing in a column too narrow to read it in.
    private func name(_ names: [String], _ size: CGSize) -> some View {
        HStack(spacing: 3) {
            if size.width >= 56, size.height >= 15 {
                Text(verbatim: names.first ?? "").lineLimit(1)
                if names.count > 1 { Text(verbatim: "+\(names.count - 1)").opacity(0.7).fixedSize() }
            }
        }
        .font(.casy(size: 11, weight: .semibold))
        .foregroundStyle(Color(rgb: CasyCore.shade(TogetherModel.yours, dark: dark)))
        .padding(.leading, 7)
        .padding(.trailing, 4)
        .padding(.top, size.height >= 20 ? 4 : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())
        .accessibilityElement()
        .accessibilityLabel(names.joined(separator: ", "))
    }

    /// The same button on every day, so nothing on the page is drawn anew as it comes to rest;
    /// only the day in view answers.
    private func pressed<Label: View>(action: @escaping () -> Void, @ViewBuilder label: () -> Label) -> some View {
        // Beside the list, a tap closes it, whatever it lands on.
        Button { if model.dropped { model.drop(false) } else { action() } } label: { label() }
            .allowsHitTesting(here)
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
                Text(verbatim: when).font(.casy(size: 21, weight: .bold)).tracking(-0.4)
                Text(verbatim: who).font(.casy(size: 13, weight: .medium))
            }
            .padding(.vertical, 4)
            Text(verbatim: "\(when) \(who.lowercased())").font(.casy(size: 13, weight: .semibold))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .foregroundStyle(TogetherLook.words)
        .padding(.horizontal, 8)
    }

    /// The words of a stretch somebody can't make: where most columns side by side are free.
    private func nearWords(_ free: TogetherFree, _ columns: [Column]) -> some View {
        let at = frame(free.from, free.to, hours, gap: 2)
        let wide = hours.width / CGFloat(max(1, columns.count))
        var run = (x: CGFloat(0), n: CGFloat(0))
        var from = 0
        for (k, column) in (columns.map { Optional($0) } + [nil]).enumerated()
        where column.map({ free.missing.contains($0.person.id) }) ?? true {
            if CGFloat(k - from) > run.n { run = (CGFloat(from), CGFloat(k - from)) }
            from = k + 1
        }
        let who = CasyStrings.togetherAllBut(model.names(free))
        return words(free, who)
            .frame(width: max(1, run.n * wide), height: max(1, at.height))
            .offset(x: hours.minX + run.x * wide, y: at.minY)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// An event you have agreed on (#337): orange across the columns of those going, over their
    /// hours, its name where most of them stand side by side. A tap opens it.
    private func agreed(_ event: TogetherEvent, _ people: [String]) -> some View {
        let wide = hours.width / CGFloat(max(1, people.count))
        var runs: [(from: Int, count: Int)] = []
        for (k, id) in people.enumerated() where id == model.me?.id || event.who.contains(id) {
            if let last = runs.last, last.from + last.count == k { runs[runs.count - 1].count += 1 } else { runs.append((k, 1)) }
        }
        let named = runs.enumerated().max { ($0.element.count, $1.offset) < ($1.element.count, $0.offset) }?.offset
        let there = frame(event.from, event.to, hours, gap: 2)
        let tall = max(24, there.height)
        let top = min(there.minY, hours.maxY - tall)
        let span = TogetherLook.agreedSpan(event)
        let shape = RoundedRectangle(cornerRadius: spread ? 10 : 6, style: .continuous)
        return ForEach(Array(runs.enumerated()), id: \.element.from) { n, run in
            let open = CGRect(x: hours.minX + wide * CGFloat(run.from) + 2, y: top, width: wide * CGFloat(run.count) - 4, height: tall)
            let at = spread ? open : pile.map { CGRect(x: $0.minX, y: $0.minY + span.top, width: $0.width, height: span.height) } ?? open
            pressed { model.open(event) } label: {
                shape.fill(TogetherLook.agreed)
                    .overlay { if n == named { agreedWords(event).opacity(spread ? 1 : 0) } }
                    .contentShape(shape)
            }
            .buttonStyle(.plain)
            .frame(width: max(1, at.width), height: at.height)
            .offset(x: at.minX, y: at.minY)
            .opacity(cell == nil && !spread ? 0 : 1)
            .transition(.opacity)
            .accessibilityHidden(n != named)
            .accessibilityLabel("\(event.title), \(togetherWords(event))")
            .accessibilityIdentifier("together.event.\(event.title)")
        }
    }

    /// Its name and when; one line where two won't fit, the name alone in a narrow column.
    private func agreedWords(_ event: TogetherEvent) -> some View {
        ViewThatFits(in: .vertical) {
            VStack(spacing: 1) {
                Text(verbatim: event.title).font(.casy(size: 17, weight: .bold))
                Text(verbatim: togetherWords(event)).font(.casy(size: 13, weight: .medium))
            }
            .padding(.vertical, 4)
            ViewThatFits(in: .horizontal) {
                Text(verbatim: "\(event.title) \(togetherWords(event).lowercased())").font(.casy(size: 13, weight: .semibold))
                Text(verbatim: event.title).font(.casy(size: 13, weight: .semibold))
            }
        }
        .lineLimit(1)
        .foregroundStyle(.white)
        .padding(.horizontal, 8)
    }

    /// Free for everyone, across all the columns; or for those the rule asks for, under the hours
    /// of whoever is missing.
    private func band(_ stretch: TogetherStretch) -> some View {
        let free = stretch.free
        let there = frame(free.from, free.to, hours, gap: 2)
        let at = spread ? there : pile.map { cellFrame(free.from, free.to, $0) } ?? there
        let first = model.first.map { $0.day == day && $0.free.from == free.from } ?? false
        let whole = free.missing.isEmpty
        let who =
            !whole
            ? CasyStrings.togetherAllBut(model.names(free))
            : model.pile.isEmpty ? CasyStrings.togetherYouCan : CasyStrings.togetherEveryone
        let shape = RoundedRectangle(cornerRadius: spread ? 10 : 7, style: .continuous)
        return shape
            .fill(TogetherLook.fill(free))
            // The first time is the month's darkest green until the day is all the way out.
            .overlay { shape.fill(TogetherLook.picked).opacity(first && !spread ? 1 : 0) }
            .overlay { if whole { words(free, who).opacity(spread ? 1 : 0) } }
            .frame(width: at.width, height: max(1, at.height))
            .offset(x: at.minX, y: at.minY)
            .opacity(cell == nil && !spread ? 0 : 1)
            .transition(.opacity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(togetherWords(free)), \(who)")
            .accessibilityIdentifier(free.near ? "together.near" : "together.free")
    }
}
