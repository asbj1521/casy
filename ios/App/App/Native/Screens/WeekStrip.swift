import CasyCore
import CasyUI
import SwiftUI

/// What the week row is of, where it isn't your own day view: everyone's calendars (#288)
/// have the weekdays' letters over them already, a dot under the days that are good, and
/// words of their own for each.
struct WeekLook {
    var letters = true
    var inset: CGFloat = 4
    var name = "week"
    /// What it is written on.
    var paper = Theme.background.color
    /// Your votes' dates in orange.
    var votes = true
    var dot: Color?
    var dotted: (Int64) -> Bool = { _ in false }
    var said: (Int64) -> String? = { _ in nil }
    var reach: (Int64) -> Bool = { _ in true }
}

/// Apple's week row over its day view, the web's WeekStrip value for value:
/// the weekdays' letters (12 medium on an 18 line), 4 under them a 40 tall
/// row of the week's numbers (19, in a 36 circle: the day in view filled,
/// orange if today, else the text's colour; today otherwise orange and
/// semibold; weekends muted), one capsule in the secondary colour under every
/// day in view, 4 at the sides and 8 under. A sideways swipe of 40 points
/// turns the week, the numbers sliding in with the web's spring (SLIDE).
///
/// The day's circle is a drop (asked for on 18 Nov 2026, made a real lens for
/// #288): solid at rest, glass on its way, with the numbers bent through it
/// (`WeekLens.metal`). Swiping the days, it is wherever the hours are, worked
/// out from their offset alone; pressing a day, its front runs ahead of its
/// back. Turning the week, it stays and the numbers run under it.
struct WeekStrip: View {
    @Binding var day: Int64
    let span: Int

    let pager: DayPager
    let look: WeekLook

    /// Where the drop belongs: the column of the day, and its week. The weeks are numbered from
    /// the one it opened on, so however far a jump, the next one slides in beside this.
    @State private var column: CGFloat
    @State private var week: NumberedWeek
    @State private var before: NumberedWeek?
    /// Where it is: its front and its back, in columns, and the week in view.
    @State private var head: CGFloat
    @State private var tail: CGFloat
    @State private var turned: CGFloat = 0
    /// Where it last set off from.
    @State private var from: CGFloat
    @State private var turnedFrom: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(day: Binding<Int64>, span: Int, pager: DayPager, look: WeekLook = WeekLook()) {
        self.pager = pager
        self.look = look
        _day = day
        self.span = span
        let column = weekColumn(day.wrappedValue)
        _column = State(initialValue: column)
        _week = State(initialValue: NumberedWeek(number: 0, monday: weekMonday(day.wrappedValue)))
        _head = State(initialValue: column)
        _tail = State(initialValue: column)
        _from = State(initialValue: column)
    }

    private var lang: Lang { CasyStrings.language == "en" ? .en : .da }

    /// The web's SLIDE: damping 38, stiffness 380, mass 0.8.
    static let slide = Animation.interpolatingSpring(mass: 0.8, stiffness: 380, damping: 38)

    var body: some View {
        VStack(spacing: 4) {
            if look.letters {
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { c in
                        // Monday first; 5 January 2026 was a Monday.
                        let d = wallTime(2026, 0, 5 + c, 12, appTimeZone)
                        Text(verbatim: String(weekdayShortName(d, lang).prefix(1)).uppercased())
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(c >= 5 ? Theme.mutedForeground.color : Theme.foreground.color)
                            .frame(maxWidth: .infinity)
                            .frame(height: 18)
                    }
                }
                .accessibilityHidden(true)
            }
            ZStack {
                FollowingWeek(
                    pager: pager, span: span, look: look, today: startOfDay(Native.now, appTimeZone), day: day, week: week,
                    before: before, column: column,
                    rest: WeekPlace(head: head, tail: tail, week: turned),
                    from: from, turnedFrom: turnedFrom)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                presses
            }
            .frame(height: 40)
            // Clipped at the sides only, for the week's slide: the drop, swelling past the row's
            // 40 points, isn't cut at its top and bottom.
            .mask { Rectangle().padding(.vertical, -14) }
            .contentShape(Rectangle())
            // Beside the numbers' own taps, not instead of them.
            .simultaneousGesture(
                DragGesture(minimumDistance: 12).onEnded { value in
                    let dx = value.translation.width
                    if abs(dx) > 40, abs(dx) > abs(value.translation.height) { turnWeek(dx < 0 ? 1 : -1) }
                })
        }
        .padding(.horizontal, look.inset)
        .padding(.bottom, 8)
        .onChange(of: day) { _, new in move(to: new) }
        // The lens ready before it is needed: compiled on first use, it would hold up the first swipe.
        .task {
            try? await ShaderLibrary.casyLens(
                .float2(0, 0), .float2(0, 0), .float(1), .float(0), .color(.white), .color(.black)
            ).compile(as: .layerEffect)
        }
    }

    /// The week's numbers to press; what they look like is drawn under them.
    private var presses: some View {
        let monday = weekMonday(day)
        return HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { c in
                let d = addDays(monday, c, appTimeZone)
                Button {
                    if look.reach(d) { withAnimation(Self.slide) { day = d } }
                } label: {
                    Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel([dayLabel(d, lang), look.said(d)].compactMap { $0 }.joined(separator: ", "))
                .accessibilityAddTraits(d == day ? .isSelected : [])
                .accessibilityIdentifier("\(look.name).\(dayKey(d, appTimeZone))")
            }
        }
    }

    private func move(to new: Int64) {
        let monday = weekMonday(new)
        if pager.swipedTo == new {
            // It went along with the hours, and is there.
            pager.swipedTo = nil
            let days = CGFloat(week.number * 7) + column + CGFloat((pager.page - pager.origin) * span)
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) {
                week = NumberedWeek(number: Int((days / 7).rounded(.down)), monday: monday)
                before = nil
                set(weekColumn(new))
                from = column
                turnedFrom = turned
            }
            return
        }
        from = column
        turnedFrom = CGFloat(week.number)
        if monday != week.monday {
            before = week
            week = NumberedWeek(number: week.number + (monday > week.monday ? 1 : -1), monday: monday)
        }
        if reduceMotion { return set(weekColumn(new)) }
        column = weekColumn(new)
        withAnimation(.spring(duration: 0.34, bounce: 0.08)) { head = column }
        withAnimation(.spring(duration: 0.5, bounce: 0.14)) { tail = column }
        withAnimation(Self.slide) { turned = CGFloat(week.number) }
    }

    private func set(_ at: CGFloat) {
        column = at
        head = at
        tail = at
        turned = CGFloat(week.number)
    }

    private func turnWeek(_ direction: Int) {
        let next = addDays(day, 7 * direction, appTimeZone)
        guard look.reach(next) else { return }
        withAnimation(Self.slide) { day = next }
    }
}

private struct NumberedWeek: Equatable {
    var number: Int
    var monday: Int64
}

private func weekMonday(_ d: Int64) -> Int64 {
    addDays(d, -((localDate(d, appTimeZone).dow + 6) % 7), appTimeZone)
}

private func weekColumn(_ d: Int64) -> CGFloat { CGFloat((localDate(d, appTimeZone).dow + 6) % 7) }

private func smooth(_ from: CGFloat, _ to: CGFloat, _ x: CGFloat) -> CGFloat {
    let t = min(1, max(0, (x - from) / (to - from)))
    return t * t * (3 - 2 * t)
}

/// The drop's front and back in columns of the screen, the week in view, and, while a finger
/// moves it, how much of it is glass.
private struct WeekPlace {
    var head: CGFloat
    var tail: CGFloat
    var week: CGFloat
    var glass: CGFloat?
}

/// The week as the hours are swiped. Everything comes from how far they are, so the drop is
/// never behind them: solid on a day, glass and drawn out between two.
private struct FollowingWeek: View {
    let pager: DayPager
    let span: Int
    let look: WeekLook
    let today: Int64
    let day: Int64
    let week: NumberedWeek
    let before: NumberedWeek?
    let column: CGFloat
    let rest: WeekPlace
    let from: CGFloat
    let turnedFrom: CGFloat

    var body: some View {
        // Come to rest on a new day, it waits there until the row is told so.
        let swiped = pager.tracking || pager.swipedTo != nil
        let place = swiped ? following : rest
        LensWeek(
            head: place.head, tail: place.tail, turned: place.week, glass: place.glass, span: span, look: look,
            today: today, week: week, before: before, from: from, to: column, turnedFrom: turnedFrom)
    }

    private var following: WeekPlace {
        let pages =
            pager.tracking
            ? pager.x / max(1, pager.width) - CGFloat(pager.origin) : CGFloat(pager.page - pager.origin)
        let lower = pages.rounded(.down)
        let part = pages - lower
        let a = CGFloat(week.number * 7) + column + lower * CGFloat(span)
        let b = a + CGFloat(span)
        let (first, last) = ((a / 7).rounded(.down), (b / 7).rounded(.down))
        // From Sunday to Monday the week goes along, and the drop with it.
        let turned = first + (last - first) * part
        let middle = a + CGFloat(span) * part - turned * 7
        let drawn = 0.15 * sin(.pi * part) * (span > 1 ? 1.5 : 1)
        return WeekPlace(
            head: middle + drawn, tail: middle - drawn, week: turned,
            glass: smooth(0, 0.14, part) * smooth(0, 0.14, 1 - part))
    }
}

/// The row drawn: the numbers with the drop bending them, and over them, where it is solid, its
/// circle with the number in it.
private struct LensWeek: View, Animatable {
    var head: CGFloat
    var tail: CGFloat
    var turned: CGFloat
    /// Nil: worked out from how far it has come.
    let glass: CGFloat?
    let span: Int
    let look: WeekLook
    let today: Int64
    let week: NumberedWeek
    let before: NumberedWeek?
    let from: CGFloat
    let to: CGFloat
    let turnedFrom: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    nonisolated var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(head, AnimatablePair(tail, turned)) }
        set {
            head = newValue.first
            tail = newValue.second.first
            turned = newValue.second.second
        }
    }

    /// Room over and under the row for the drop and its shadow.
    private static let room: CGFloat = 14

    var body: some View {
        GeometryReader { box in
            let column = box.size.width / 7
            let middle = (head + tail) / 2
            let glass = reduceMotion ? 0 : self.glass ?? moved(middle)
            let long = abs(head - tail) * column
            // Larger as glass; drawn out, a little thinner.
            let radius = (18 + 5 * glass) * (1 - min(0.12, long / 160))
            let back = CGPoint(x: (tail + 0.5) * column, y: 20)
            let front = CGPoint(x: (head + 0.5) * column, y: 20)
            ZStack(alignment: .topLeading) {
                Capsule()
                    .fill(Theme.secondary.color)
                    .frame(width: column * max(0, min(CGFloat(span), 7 - middle)), height: 40)
                    .offset(x: column * middle)
                    // It would tint the glass; under two days it still says which.
                    .opacity(1 - (span > 1 ? 0.5 : 1) * glass)
                weeks(box.size.width, solid: false)
            }
            .frame(width: box.size.width, height: 40, alignment: .topLeading)
            .padding(.vertical, Self.room)
            // An effect is only worked out near something drawn, and on each thing drawn by itself:
            // the whole row is one picture first, on paper too thin to be seen, or the glass has seams.
            .background(look.paper.opacity(glass > 0.001 ? 0.01 : 0))
            .compositingGroup()
            .layerEffect(
                ShaderLibrary.casyLens(
                    .float2(back.x, back.y + Self.room), .float2(front.x, front.y + Self.room), .float(radius),
                    .float(glass), .color(look.paper), .color(Theme.foreground.color)),
                maxSampleOffset: CGSize(width: 16, height: 16), isEnabled: glass > 0.001)
            .padding(.vertical, -Self.room)
            .overlay(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    (onToday(middle) ? Theme.cta.color : Theme.foreground.color)
                    weeks(box.size.width, solid: true)
                }
                .clipShape(Drop(back: back, front: front, radius: radius))
                .opacity(1 - smooth(0, 0.6, glass))
            }
        }
    }

    /// Pressed, not swiped: glass from the moment it leaves until it is there, or while the
    /// numbers run under it.
    private func moved(_ middle: CGFloat) -> CGFloat {
        let went = smooth(0, 0.2, abs(middle - from)) * smooth(0, 0.3, abs(middle - to))
        let drawn = smooth(0.04, 0.35, abs(head - tail))
        let past = smooth(0, 0.06, abs(turned - turnedFrom)) * smooth(0, 0.06, abs(turned - CGFloat(week.number)))
        return max(went, drawn, past)
    }

    /// The day it is nearest is today: the web's orange circle.
    private func onToday(_ middle: CGFloat) -> Bool {
        let days = Int((middle + turned * 7).rounded())
        let number = Int((Double(days) / 7).rounded(.down))
        return addDays(monday(number), days - number * 7, appTimeZone) == today
    }

    private func monday(_ number: Int) -> Int64 {
        if let before, before.number == number { return before.monday }
        return addDays(week.monday, 7 * (number - week.number), appTimeZone)
    }

    private func weeks(_ width: CGFloat, solid: Bool) -> some View {
        let first = Int(turned.rounded(.down))
        return ForEach((first - 1)...(first + 1), id: \.self) { number in
            WeekNumbers(monday: monday(number), today: today, solid: solid, look: look)
                .equatable()
                .frame(width: width, height: 40)
                .offset(x: (CGFloat(number) - turned) * width)
        }
    }
}

/// A week's seven numbers: on the paper, or as they are in the solid circle.
private struct WeekNumbers: View, Equatable {
    let monday: Int64
    let today: Int64
    let solid: Bool
    let look: WeekLook

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.monday == b.monday && a.today == b.today && a.solid == b.solid
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { c in number(addDays(monday, c, appTimeZone), weekend: c >= 5) }
        }
    }

    private func number(_ d: Int64, weekend: Bool) -> some View {
        let isToday = d == today
        // A vote's date on it (the web's `marked`): bold and orange.
        let marked = look.votes && HomeModel.shared.votesOn(d)
        return Text(verbatim: "\(localDate(d, appTimeZone).day)")
            .font(.system(size: 19, weight: solid || isToday ? .semibold : marked ? .bold : .regular))
            .foregroundStyle(
                solid
                    ? (isToday ? .white : Theme.background.color)
                    : isToday || marked
                        ? Theme.primary.color : weekend ? Theme.mutedForeground.color : Theme.foreground.color
            )
            .frame(width: 36, height: 36)
            .overlay(alignment: .bottom) {
                if let dot = look.dot, !solid {
                    Circle().fill(dot).frame(width: 5, height: 5).offset(y: 7).opacity(look.dotted(d) ? 1 : 0)
                }
            }
            .opacity(look.reach(d) ? 1 : 0.35)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A circle drawn out from one point to another.
private struct Drop: Shape {
    let back: CGPoint
    let front: CGPoint
    let radius: CGFloat

    func path(in _: CGRect) -> Path {
        let left = min(back.x, front.x) - radius
        let right = max(back.x, front.x) + radius
        return Path(
            roundedRect: CGRect(x: left, y: front.y - radius, width: right - left, height: radius * 2),
            cornerRadius: radius, style: .circular)
    }
}
