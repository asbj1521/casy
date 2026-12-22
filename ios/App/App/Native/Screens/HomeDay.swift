import CasyAPI
import CasyCore
import CasyUI
import SwiftUI

/// A day of the home page's month, opened as Apple Calendar's day view, the
/// web's DayView and DayColumns (#176, #201) value for value (#281): the week
/// row, a line, the day's name with the week number in the corner, the whole
/// days, then the hours with the day first, one day or the day and the next
/// (`span`). A sideways swipe on the hours turns the days (the name and whole
/// day rows sliding with them), on the week row a whole week; a tap on a
/// number shows that day. A tap on one of your events opens it in a sheet; on
/// something the page added (a vote's date, a trip) it is the page's.
struct HomeDayView: View {
    @Binding var day: Int64
    let span: Int
    let pageTap: (Int64) -> Void

    @State private var event: ShownEvent?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pager = DayPager()

    var body: some View {
        VStack(spacing: 0) {
            WeekStrip(day: $day, span: span, pager: pager)
            Rectangle().fill(Theme.border.color).frame(height: 1)
            DayNames(pager: pager, span: span, day: day)
            let height = AllDayRows.height(day: day, span: span)
            VStack(spacing: 0) {
                AllDayRows(pager: pager, span: span, open: { event = $0 }, pageTap: pageTap)
                    .frame(height: height, alignment: .top)
                    .clipped()
                    .accessibilityHidden(height == 0)
                DayHours(day: $day, span: span, pager: pager, pageTap: pageTap, open: { event = $0 })
            }
            .animation(reduceMotion ? nil : .smooth(duration: 0.24), value: height)
        }
        .sheet(item: $event) { EventSheet(event: $0) }
    }
}

/// A segment opened in its sheet.
struct ShownEvent: Identifiable {
    let id = UUID()
    let segment: DaySegment
    let calendar: DayOfCalendar
}

/// Where the hours' pager is, for the rows over it that slide with it (the
/// days' names, the whole days), as the web moves them by the same `x`. Only
/// those rows read it, so a swipe redraws nothing else.
@MainActor @Observable
final class DayPager {
    /// The pager's scroll offset, and one page's width.
    var x: CGFloat = 0
    var width: CGFloat = 0
    // Keep the header pages fixed throughout a swipe too.
    var page = DayHours.reach
    var tracking = false
    @ObservationIgnored var origin = DayHours.reach
    @ObservationIgnored var swipedTo: Int64?
    /// Each page's first day.
    var pages: [Int64] = []
}

/// Keep the frame-by-frame offset separate from building dates and all-day rows.
private struct FollowHours: ViewModifier {
    let pager: DayPager
    func body(content: Content) -> some View {
        content.offset(x: -pager.x)
    }
}

/// A row's share of the days, sliding with the hours (the web's Track): the
/// pages around the one in view, each `page(firstDay)` a page wide.
private struct Track<Page: View>: View {
    let pager: DayPager
    @ViewBuilder let page: (Int64) -> Page

    var body: some View {
        GeometryReader { box in
            let w = pager.width
            if w > 0, !pager.pages.isEmpty {
                let at = min(pager.page, pager.pages.count - 1)
                ZStack(alignment: .topLeading) {
                    ForEach(max(0, at - 2)...min(pager.pages.count - 1, at + 2), id: \.self) { k in
                        page(pager.pages[k])
                            .frame(width: w, height: box.size.height, alignment: .topLeading)
                            .offset(x: CGFloat(k) * w)
                    }
                }
                .modifier(FollowHours(pager: pager))
            }
        }
        .clipped()
    }
}

// MARK: - The week row

/// Apple's week row over its day view, the web's WeekStrip value for value:
/// the weekdays' letters (12 medium on an 18 line), 4 under them a 40 tall
/// row of the week's numbers (19, in a 36 circle: the day in view filled,
/// orange if today, else the text's colour; today otherwise orange and
/// semibold; weekends muted), one capsule in the secondary colour under every
/// day in view, 4 at the sides and 8 under. A sideways swipe of 40 points
/// turns the week, the numbers sliding in with the web's spring (SLIDE).
/// The number labels stay fixed in their week. Only the two offsets and
/// the lens geometry depend on each sample of the hours scroll position.
private struct MovingWeek<Numbers: View>: View {
    let pager: DayPager
    let start: Int
    let span: Int
    let week: Int
    let column: CGFloat
    let numbers: Numbers
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let pages = pager.x / max(1, pager.width) - CGFloat(pager.origin)
        let lower = Int(floor(pages))
        let fraction = pages - CGFloat(lower)
        let from = start + lower * span
        let to = from + span
        let first = floor(CGFloat(from) / 7)
        let last = floor(CGFloat(to) / 7)
        let shift = first + (last - first) * fraction
        // At Sunday/Monday the old lens leaves with its row and the new
        // one enters with the next row. Never glide backwards across six dates.
        let local = first == last ? CGFloat(from) + fraction * CGFloat(span)
            : CGFloat(CGFloat(week) == first ? from : to)
        let slot = local - CGFloat(week * 7)
        ZStack(alignment: .topLeading) {
            Capsule()
                .fill(Theme.secondary.color)
                .frame(width: column * max(0, min(CGFloat(span), 7 - slot)), height: 40)
                .offset(x: slot * column)
            numbers
            Color.clear.frame(width: 36, height: 36)
                .casyGlass(in: Circle(), clear: true)
                .scaleEffect(reduceMotion ? 1 : 1.28)
                .offset(x: column * slot + (column - 36) / 2, y: 2)
        }
        .offset(x: (CGFloat(week) - shift) * column * 7)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// What the week row is of, where it isn't your own day view: everyone's calendars (#288)
/// have the weekdays' letters over them already, a dot under the days that are good, and
/// words of their own for each.
struct WeekLook {
    var letters = true
    var inset: CGFloat = 4
    var name = "week"
    /// Your votes' dates in orange.
    var votes = true
    var dot: Color?
    var dotted: (Int64) -> Bool = { _ in false }
    var said: (Int64) -> String? = { _ in nil }
    var reach: (Int64) -> Bool = { _ in true }
}

struct WeekStrip: View {
    @Binding var day: Int64
    let span: Int

    let pager: DayPager
    let look: WeekLook

    /// Which way the week last turned, for its slide.
    @State private var turn: CGFloat = 0
    /// The selection turns to glass while it moves (asked for on 18 Nov 2026,
    /// after a weather app's slider): the day's circle becomes a clear lens
    /// where it stands, swells, glides to the new date and turns back into
    /// that date's circle. Plain colour at rest, glass only on the way.
    /// `lensAt` is the column it is over.
    @State private var lensAt: CGFloat = 0
    @State private var lensOn = false
    @State private var lensUp = false
    @State private var lensRun = 0
    /// The date whose circle shows: the day, except while the glass is on its
    /// way there (so the new date's circle never shows before it arrives).
    @State private var settled: Int64

    init(day: Binding<Int64>, span: Int, pager: DayPager, look: WeekLook = WeekLook()) {
        self.pager = pager
        self.look = look
        _day = day
        self.span = span
        _settled = State(initialValue: day.wrappedValue)
    }
    private var lang: Lang { CasyStrings.language == "en" ? .en : .da }

    /// The web's SLIDE: damping 38, stiffness 380, mass 0.8.
    static let slide = Animation.interpolatingSpring(mass: 0.8, stiffness: 380, damping: 38)

    private var monday: Int64 {
        let dow = localDate(day, appTimeZone).dow
        return addDays(day, -((dow + 6) % 7), appTimeZone)
    }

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
            GeometryReader { box in
                if pager.tracking {
                    let start = Int(column(day))
                    let base = Int(floor(CGFloat(start + (pager.page - pager.origin) * span) / 7))
                    ForEach((base - 1)...(base + 1), id: \.self) { offset in
                        MovingWeek(pager: pager, start: start, span: span, week: offset,
                                   column: box.size.width / 7,
                                   numbers: numbers(addDays(monday, offset * 7, appTimeZone), moving: true))
                    }
                } else {
                    week(monday, column: box.size.width / 7)
                        .id(monday)
                        .transition(
                            .asymmetric(
                                insertion: .offset(x: turn * box.size.width), removal: .offset(x: -turn * box.size.width)))
                }
            }
            .frame(height: 40)
            // Clipped at the sides only, for the week's slide: the glass, swelling
            // past the row's 40 points, isn't cut at its top and bottom.
            .mask { Rectangle().padding(.vertical, -12) }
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
        .onChange(of: monday) { old, new in turn = new > old ? 1 : -1 }
        .onChange(of: day) { old, new in
            if pager.swipedTo == new {
                pager.swipedTo = nil
                lensRun += 1
                lensOn = false
                lensUp = false
                settled = new
                return
            }
            // Within the week the lens carries it; a week turned slides instead.
            if mondayOf(old) == mondayOf(new) {
                glide(to: new, from: column(old))
            } else {
                settled = new
            }
        }
    }

    private func mondayOf(_ d: Int64) -> Int64 {
        addDays(d, -((localDate(d, appTimeZone).dow + 6) % 7), appTimeZone)
    }

    private func column(_ d: Int64) -> CGFloat { CGFloat((localDate(d, appTimeZone).dow + 6) % 7) }

    /// The circle to glass where it stands (0.12 s) and swelling (0.16 s),
    /// across on an even curve (0.32 s), then back to a circle, the new
    /// date's (0.2 s), as it arrives. A newer change takes over.
    private func glide(to day: Int64, from: CGFloat) {
        lensRun += 1
        let run = lensRun
        if !lensOn { lensAt = from }
        withAnimation(.easeOut(duration: 0.12)) { lensOn = true }
        withAnimation(.spring(duration: 0.16, bounce: 0.3)) { lensUp = true }
        // Even in and out, so it arrives as it turns back (a front-loaded curve
        // arrived early and sat on the new date as glass).
        withAnimation(.timingCurve(0.35, 0, 0.25, 1, duration: 0.32)) {
            lensAt = column(day)
        } completion: {
            guard run == lensRun else { return }
            settled = day
            withAnimation(.easeOut(duration: 0.2)) {
                lensUp = false
                lensOn = false
            }
        }
    }

    private func turnWeek(_ direction: Int) {
        let next = addDays(day, 7 * direction, appTimeZone)
        guard look.reach(next) else { return }
        turn = CGFloat(direction)
        withAnimation(Self.slide) { day = next }
    }

    private func week(_ monday: Int64, column: CGFloat) -> some View {
        let shown = (0..<7).filter { c in
            let d = addDays(monday, c, appTimeZone)
            return d >= day && d < addDays(day, span, appTimeZone)
        }
        return ZStack(alignment: .topLeading) {
            if let first = shown.first {
                Capsule()
                    .fill(Theme.secondary.color)
                    .frame(width: column * CGFloat(shown.count), height: 40)
                    .offset(x: column * CGFloat(first))
                    .animation(Self.slide, value: first)
                    .animation(Self.slide, value: shown.count)
            }
            numbers(monday, moving: false)
            // The day's circle turned to Apple's clear glass, over the numbers,
            // which show through it bent.
            Color.clear
                .frame(width: 36, height: 36)
                .casyGlass(in: Circle(), clear: true)
                .zIndex(1)
                .scaleEffect(lensUp ? 1.28 : 1)
                .offset(x: column * lensAt + (column - 36) / 2, y: 2)
                .opacity(lensOn ? 1 : 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private func numbers(_ monday: Int64, moving: Bool) -> some View {
        let today = startOfDay(Native.now, appTimeZone)
        return HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { c in
                number(addDays(monday, c, appTimeZone), today: today, weekend: c >= 5, moving: moving)
            }
        }
    }

    private func number(_ d: Int64, today: Int64, weekend: Bool, moving: Bool) -> some View {
        // The settled date's circle, hidden while it is glass.
        let center = !moving && d == (pager.swipedTo ?? settled) && !lensOn
        let isToday = d == today
        // A vote's date on it (the web's `marked`): bold and orange.
        let marked = look.votes && HomeModel.shared.votesOn(d)
        let there = look.reach(d)
        return Button {
            if there { withAnimation(Self.slide) { day = d } }
        } label: {
            Text(verbatim: "\(localDate(d, appTimeZone).day)")
                .font(.system(size: 19, weight: center || isToday ? .semibold : marked ? .bold : .regular))
                .foregroundStyle(
                    center
                        ? (isToday ? .white : Theme.background.color)
                        : isToday || marked
                            ? Theme.primary.color : weekend ? Theme.mutedForeground.color : Theme.foreground.color
                )
                .frame(width: 36, height: 36)
                .background {
                    // Turning to glass as the lens appears; back from it as it goes.
                    Circle()
                        .fill(isToday ? Theme.cta.color : Theme.foreground.color)
                        .opacity(center ? 1 : 0)
                        .animation(nil, value: day)
                        .animation(.easeOut(duration: lensOn ? 0.12 : 0.2), value: lensOn)
                }
                .overlay(alignment: .bottom) {
                    if let dot = look.dot {
                        Circle().fill(dot).frame(width: 5, height: 5).offset(y: 7).opacity(look.dotted(d) ? 1 : 0)
                    }
                }
                .opacity(there ? 1 : 0.35)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel([dayLabel(d, lang), look.said(d)].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(d == day ? .isSelected : [])
        .accessibilityIdentifier("\(look.name).\(dayKey(d, appTimeZone))")
    }
}

// MARK: - The days' names

/// The days' names, 44 tall with a line under them, the week number in the
/// corner (15, muted, centred in the 52 gutter) as Apple has it: alone
/// "torsdag 8. okt." (its year only when it is another), side by side "tors. 8. okt."; 15 semibold, orange
/// for today beside another day or for a vote's date, else the text's colour.
private struct DayNames: View {
    let pager: DayPager
    let span: Int
    let day: Int64

    private var lang: Lang { CasyStrings.language == "en" ? .en : .da }

    var body: some View {
        HStack(spacing: 0) {
            Text(verbatim: CasyStrings.dayWeek(isoWeekNumber(day, appTimeZone)))
                .font(.system(size: 15))
                .foregroundStyle(Theme.mutedForeground.color)
                .frame(width: DayHours.gutter)
            Track(pager: pager) { first in
                HStack(spacing: 0) {
                    ForEach(0..<span, id: \.self) { n in
                        name(addDays(first, n, appTimeZone))
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
        .frame(height: 44)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.border.color).frame(height: 1) }
        .accessibilityHidden(true)
    }

    private func name(_ midnight: Int64) -> some View {
        let today = startOfDay(Native.now, appTimeZone)
        let pencilled = HomeModel.shared.votesOn(midnight)
        return Text(verbatim: text(midnight))
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(
                (midnight == today && span > 1) || pencilled ? Theme.primary.color : Theme.foreground.color)
            .lineLimit(1)
            .frame(maxWidth: .infinity)
    }

    /// The web's headerText.
    private func text(_ midnight: Int64) -> String {
        let local = localDate(midnight, appTimeZone)
        let sep = lang == .da ? "." : ""
        let month = monthShortName(midnight, lang)
        if span == 1 { return "\(weekdayName(midnight, lang)) \(local.day)\(sep) \(month)\(otherYear(midnight, now: Native.now))" }
        return "\(weekdayShortName(midnight, lang)) \(local.day)\(sep) \(month)"
    }
}

// MARK: - Whole days

/// The whole days, when a day in view has one: under the names, a line under
/// them, each day's rows stacked 4 apart (2 at the sides, 1 at the top), 12
/// semibold on a 20 line, a 3 point bar of the calendar's colour on the left,
/// rounded 4; up to three, past that two and the count of the rest. As tall as
/// the fullest day in view needs: its rows times 24, and 2.
private struct AllDayRows: View {
    let pager: DayPager
    let span: Int
    let open: (ShownEvent) -> Void
    let pageTap: (Int64) -> Void

    private static let rows = 3
    @Environment(\.colorScheme) private var scheme

    /// Casy's trips on a day: whole days away, so up here rather than over every hour.
    static func trips(_ midnight: Int64) -> [MonthItem] {
        HomeModel.shared.day(midnight).extras.filter { $0.calendarId == casyCalendarId }
    }

    static func height(day: Int64, span: Int) -> CGFloat {
        let inView = (0..<span).map { addDays(day, $0, appTimeZone) }
        let most =
            inView.map { Self.trips($0).count + HomeModel.shared.day($0).calendar.segments.filter(\.allDay).count }.max() ?? 0
        return most == 0 ? 0 : CGFloat(min(most, Self.rows)) * 24 + 2
    }

    var body: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: DayHours.gutter)
            Track(pager: pager) { first in
                HStack(alignment: .top, spacing: 0) {
                    ForEach(0..<span, id: \.self) { n in
                        column(addDays(first, n, appTimeZone))
                    }
                }
            }
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.border.color).frame(height: 1) }
    }

    private func column(_ midnight: Int64) -> some View {
        let calendar = HomeModel.shared.day(midnight).calendar
        let trips = Self.trips(midnight)
        let list = calendar.segments.filter(\.allDay)
        let full = trips.count + list.count > Self.rows
        let room = max(0, (full ? Self.rows - 1 : Self.rows) - trips.count)
        let shown = Array(list.prefix(room))
        let dark = scheme == .dark
        return VStack(alignment: .leading, spacing: 4) {
            // A trip opens its sheet: to answer it, or put it in your calendar or delete it.
            ForEach(Array(trips.prefix(Self.rows).enumerated()), id: \.offset) { _, item in
                let rgb = HomeModel.shared.color(item.calendarId)
                Button {
                    if HomeTrips.on, let mark = markOn(HomeTrips.shared.marks, day: midnight) {
                        HomeModel.shared.openTrip?(mark)
                    } else {
                        pageTap(midnight)
                    }
                } label: {
                    Text(verbatim: item.label)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(rgb: CasyCore.shade(rgb, dark: dark)))
                        .lineLimit(1)
                        .padding(.leading, 7)
                        .padding(.trailing, 4)
                        .frame(maxWidth: .infinity, minHeight: 20, maxHeight: 20, alignment: .leading)
                        .background(Color(rgb: CasyCore.tint(rgb, dark: dark)))
                        .overlay(alignment: .leading) { Rectangle().fill(Color(rgb: rgb)).frame(width: 3) }
                        .overlay {
                            // Waiting for an answer: pencilled in, as on the month.
                            if item.pencil == true {
                                RoundedRectangle(cornerRadius: 4)
                                    .strokeBorder(Color(rgb: rgb), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.label)
            }
            ForEach(Array(shown.enumerated()), id: \.offset) { _, s in
                let rgb = calendar.color(s.calendarId)
                Button { open(ShownEvent(segment: s, calendar: calendar)) } label: {
                    Text(verbatim: calendar.label(s))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(rgb: CasyCore.shade(rgb, dark: dark)))
                        .lineLimit(1)
                        .padding(.leading, 7)
                        .padding(.trailing, 4)
                        .frame(maxWidth: .infinity, minHeight: 20, maxHeight: 20, alignment: .leading)
                        .background(Color(rgb: CasyCore.tint(rgb, dark: dark)))
                        .overlay(alignment: .leading) { Rectangle().fill(Color(rgb: rgb)).frame(width: 3) }
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                .buttonStyle(.plain)
            }
            if full {
                Text(verbatim: "+\(trips.count + list.count - shown.count - min(trips.count, Self.rows))")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.mutedForeground.color)
                    .padding(.horizontal, 4)
                    .frame(maxWidth: .infinity, minHeight: 20, maxHeight: 20, alignment: .leading)
                    .background(Theme.muted.color, in: RoundedRectangle(cornerRadius: 4))
            }
        }
        .padding(.horizontal, 2)
        .padding(.top, 1)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

// MARK: - The hours

/// The hours of the days in view: an hour line across from the gutter every
/// 46 points (1 point, the border at 80 %), labelled "09:00" in the 52 gutter
/// (12, muted, 6 from its right edge, centred on the line; none at 0 or 24, or
/// under the time now), and a sideways paging list of days (or pairs of days)
/// inside the hours' own scroll, so a sideways swipe turns the days as iOS
/// pages anything, and an up or down one scrolls the hours. Today has the time
/// now: a 2 point orange line across it and the time in an orange capsule in
/// the gutter.
struct DayHours: View {
    @Binding var day: Int64
    let span: Int
    let pager: DayPager
    let pageTap: (Int64) -> Void
    let open: (ShownEvent) -> Void

    static let hourHeight: CGFloat = 46
    static let gutter: CGFloat = 52
    static let dayPoints: Double = 46 * 24
    /// A line of a block's name, the least a block is drawn as, and two (its time shows too).
    static let linePoints: Double = 22
    static let twoLines: CGFloat = 40
    /// Pages drawn either side of where it opened; a jump further starts again from there.
    fileprivate static let reach = 120

    /// Anchor the calendar dates independently of the visible selection.
    @State private var anchor: Int64
    private var pages: [Int64] { Self.pages(from: anchor, span: span) }
    /// The day a sideways swipe just paged to: the hours stay where they are.
    @State private var paged: Int64?
    @State private var horizontal = ScrollPosition(edge: .leading)
    @State private var center = Self.reach
    @State private var now = Native.now
    /// Where the hours are scrolled to, set to the web's opening (`openingOf`).
    @State private var vertical = ScrollPosition(edge: .top)

    init(
        day: Binding<Int64>, span: Int, pager: DayPager, pageTap: @escaping (Int64) -> Void,
        open: @escaping (ShownEvent) -> Void
    ) {
        _day = day
        self.span = span
        self.pager = pager
        self.pageTap = pageTap
        self.open = open
        // There from the first frame, so the paging lands on the day at once.
        _anchor = State(initialValue: day.wrappedValue)
    }

    /// Build the dates for the visible year and the pager's margins off the
    /// main thread. A two-day page still advances by local days across DST.
    @MainActor private static var prepared: (origin: Int64, days: [Int64])?

    @MainActor static func prepareDates(from first: Int64) {
        guard prepared?.origin != first else { return }
        let margin = 2 * reach
        Task {
            let days = await Task.detached(priority: .utility) {
                (-margin...366 + margin).map { addDays(first, $0, appTimeZone) }
            }.value
            prepared = (first, days)
        }
    }

    @MainActor private static var made: [String: [Int64]] = [:]

    @MainActor private static func pages(from first: Int64, span: Int) -> [Int64] {
        let key = "\(first):\(span)"
        if let kept = made[key] { return kept }
        if made.count >= 16, let victim = made.keys.first { made.removeValue(forKey: victim) }
        let pages: [Int64]
        if let days = prepared?.days, let center = days.firstIndex(of: first),
           center >= reach * span, center + reach * span < days.count {
            pages = (-reach...reach).map { days[center + $0 * span] }
        } else {
            pages = (-reach...reach).map { addDays(first, $0 * span, appTimeZone) }
        }
        made[key] = pages
        return pages
    }

    var body: some View {
        GeometryReader { box in
            let width = box.size.width - Self.gutter
            ScrollView {
                    ZStack(alignment: .topLeading) {
                        HourLines(nowTop: nowTop)
                        horizontalHours(width: width)
                        .frame(width: width, height: Self.hourHeight * 24)
                        .offset(x: Self.gutter)
                        if let nowTop {
                            Text(verbatim: formatTime(isoString(now)))
                                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .frame(height: 18)
                                .background(Theme.cta.color, in: Capsule())
                                .fixedSize()
                                .offset(x: 2, y: nowTop - 9)
                                .accessibilityHidden(true)
                        }
                    }
                    .frame(height: Self.hourHeight * 24, alignment: .topLeading)
                    // Room under the day for a vote's card, so its late dates can come up above it.
                    .padding(.bottom, HomeModel.shared.voting?.clear ?? 0)
                }
                .scrollPosition($vertical)
                .accessibilityIdentifier("day.hours")
                .onAppear {
                    pager.width = width
                    pager.pages = pages
                    pager.x = CGFloat(center) * width
                    open(height: box.size.height)
                }
                .onChange(of: width) { _, w in
                    pager.width = w
                    jump(to: day, width: w)
                }
                .onChange(of: pages) { _, p in pager.pages = p }
                .onChange(of: day) { _, new in
                    // Swiped to: the hours stay where they are, as on the web.
                    if paged == new {
                        paged = nil
                        return
                    }
                    jump(to: new, width: width)
                    open(height: box.size.height)
                }
                .onChange(of: span) { _, _ in jump(to: day, width: width) }
                // The vote's next date, or its card growing: brought into view above it.
                .onChange(of: HomeModel.shared.voting?.current) { _, _ in
                    withAnimation(.timingCurve(0.6, 0, 0.1, 1, duration: 0.45)) { open(height: box.size.height) }
                }
                .onChange(of: HomeModel.shared.voting?.clear) { old, new in
                    if (new ?? 0) > (old ?? 0) { withAnimation(.easeOut(duration: 0.3)) { open(height: box.size.height) } }
                }
        }
        .task {
            // The time now moves on each minute.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                now = Native.now
            }
        }
    }

    /// One native paging surface with a constant content extent. Nearby days
    /// are already laid out when the finger lands. No selected-day binding,
    /// view insertion or all-day height change during the drag or deceleration.
    private func horizontalHours(width: CGFloat) -> some View {
        let dates = pages
        let range = max(0, center - 2)...min(center + 2, dates.count - 1)
        return ScrollView(.horizontal) {
            ZStack(alignment: .topLeading) {
                ForEach(range, id: \.self) { i in
                    HStack(spacing: 0) {
                        ForEach(0..<span, id: \.self) { n in
                            DayColumn(midnight: addDays(dates[i], n, appTimeZone), now: now,
                                      pageTap: pageTap, open: open)
                        }
                    }
                    .frame(width: width)
                    .offset(x: CGFloat(i) * width)
                }
            }
            .frame(width: CGFloat(dates.count) * width, alignment: .leading)
        }
        .defaultScrollAnchor(.center, for: .initialOffset)
        .scrollTargetBehavior(.paging)
        .scrollIndicators(.hidden)
        .scrollPosition($horizontal)
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.x } action: { _, x in
            pager.x = x
        }
        .onScrollPhaseChange { _, phase, context in
            guard width > 0 else { return }
            let i = min(dates.count - 1, max(0, Int((context.geometry.contentOffset.x / width).rounded())))
            // A quick swipe while the phone is busy can come as decelerating straight
            // away, with no interacting before it: a swipe all the same. Without it the
            // days turned while the week above stayed. (Our own jumps are neither.)
            if phase == .interacting || phase == .decelerating {
                if !pager.tracking { pager.origin = center }
                pager.tracking = true
            }
            if phase == .interacting {
                // A fresh fling can interrupt deceleration before an idle
                // callback. Keep the two pages ahead ready for that fling.
                if abs(i - center) >= 1 {
                    center = i
                    pager.page = i
                }
            }
            guard phase == .idle, pager.tracking else { return }
            pager.tracking = false
            center = i
            pager.page = i
            guard dates[i] != day else { return }
            pager.swipedTo = dates[i]
            paged = dates[i]
            day = dates[i]
        }
    }

    /// Keep a jump independent of the scroll view's own swipe callback.
    private func jump(to date: Int64, width: CGFloat) {
        pager.tracking = false
        let target = pages.firstIndex(of: date)
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            if target == nil { anchor = date }
            center = target ?? Self.reach
            pager.page = center
            pager.x = CGFloat(center) * width
            horizontal.scrollTo(x: CGFloat(center) * width)
        }
    }

    /// Where the time now is, when today is in view.
    private var nowTop: CGFloat? {
        let today = startOfDay(now, appTimeZone)
        guard (0..<span).contains(where: { addDays(day, $0, appTimeZone) == today }) else { return nil }
        return placeSpan(now, now + 1, midnight: today, appTimeZone).top * Self.dayPoints
    }

    /// The web's opening (dayColumns.ts's `openingOf`): today with the time now
    /// in the middle, another day an hour before its first timed event, else
    /// 08:00 at the top.
    private func open(height: CGFloat) {
        let today = startOfDay(Native.now, appTimeZone)
        let shown = (0..<span).map { addDays(day, $0, appTimeZone) }
        let dayHeight = CGFloat(Self.dayPoints)
        let y: CGFloat
        if let aim = HomeModel.shared.voting?.current, shown.contains(startOfDay(aim.start, appTimeZone)) {
            // A vote's date being answered: centred above its card (the web's `aim`, `clear`).
            let span = placeSpan(aim.start, aim.end, midnight: startOfDay(aim.start, appTimeZone), appTimeZone)
            y = (span.top + span.height / 2) * dayHeight - (height - (HomeModel.shared.voting?.clear ?? 0)) / 2
        } else if shown.contains(today) {
            y = placeSpan(Native.now, Native.now + 1, midnight: today, appTimeZone).top * dayHeight - height / 2
        } else if let first = shown.flatMap({ HomeModel.shared.placed($0).map(\.top) }).min() {
            y = max(0, first - 1.0 / 24) * dayHeight
        } else {
            y = 8.0 / 24 * dayHeight
        }
        // Room under the day for a vote's card, so its late dates can come up above it.
        let below = HomeModel.shared.voting?.clear ?? 0
        vertical.scrollTo(y: min(max(0, y), max(0, dayHeight + below - height)))
    }
}

/// The hour lines across from the gutter and their labels in it.
private struct HourLines: View {
    let nowTop: CGFloat?

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(0..<25, id: \.self) { h in
                let y = CGFloat(h) * DayHours.hourHeight
                Rectangle().fill(Theme.border.color.opacity(0.8))
                    .frame(height: 1)
                    .padding(.leading, DayHours.gutter)
                    .offset(y: y)
                if h > 0, h < 24, nowTop.map({ abs(y - $0) >= 12 }) ?? true {
                    Text(verbatim: formatClockMinutes(h * 60))
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(Theme.mutedForeground.color)
                        .padding(.trailing, 6)
                        // Centred on its line: a 16 tall box moved up half its height
                        // (an alignment guide would stretch the stack and move the lines).
                        .frame(width: DayHours.gutter, height: 16, alignment: .trailing)
                        .offset(y: y - 8)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .accessibilityHidden(true)
    }
}

/// One day's hours (the web's column): a line down its left (the border at
/// 60 %), your blocks placed as Apple Calendar does, the page's own items,
/// and the time now on today.
private struct DayColumn: View {
    let midnight: Int64
    let now: Int64
    let pageTap: (Int64) -> Void
    let open: (ShownEvent) -> Void

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shown = HomeModel.shared.day(midnight)
        let calendar = shown.calendar
        let day = CGFloat(DayHours.dayPoints)
        GeometryReader { box in
            let width = box.size.width
            ZStack(alignment: .topLeading) {
                Rectangle().fill(Theme.border.color.opacity(0.6)).frame(width: 1)
                // Your available windows (#66): a soft green behind the hours your calendar doesn't count.
                ForEach(Array(windowSpans(RulesModel.shared.windows ?? [], on: midnight).enumerated()), id: \.offset) { _, w in
                    let span = placeSpan(w.start, w.end, midnight: midnight, appTimeZone)
                    Rectangle().fill(Theme.everyone.color.opacity(0.15))
                        .frame(width: max(0, width - 1), height: span.height * day)
                        .offset(x: 1, y: span.top * day)
                        .accessibilityElement()
                        .accessibilityLabel(windowBandLabel(w.start, w.end, midnight: midnight))
                        .accessibilityIdentifier("window.\(dayKey(midnight, appTimeZone))")
                }
                ForEach(Array(HomeModel.shared.placed(midnight).enumerated()), id: \.offset) { _, p in
                    let height = p.height * day
                    Button { open(ShownEvent(segment: p.segment, calendar: calendar)) } label: {
                        block(
                            calendar.label(p.segment), time: height >= DayHours.twoLines ? range(p.segment) : nil,
                            rgb: calendar.color(p.segment.calendarId))
                    }
                    .buttonStyle(.plain)
                    .frame(width: max(0, width * p.width - 4), height: max(0, height - 2))
                    .offset(x: width * p.left + 2, y: p.top * day + 1)
                    .accessibilityLabel("\(calendar.label(p.segment)), \(range(p.segment))")
                }
                let voting = HomeModel.shared.voting
                // Casy's trips are whole days away: in the all-day row (AllDayRows), never over the hours.
                ForEach(
                    Array(shown.extras.filter { !Self.isVoting($0, voting) && $0.calendarId != casyCalendarId }.enumerated()),
                    id: \.offset
                ) { _, item in
                    let span = placeSpan(max(item.start, midnight), item.end, midnight: midnight, appTimeZone)
                    let height = max(span.height * day, CGFloat(DayHours.linePoints))
                    // A vote's date or a trip waiting for an answer opens the page's
                    // own; anything else of the page's (an agreed date, a trip
                    // already answered) is only shown: handed over, the page would
                    // open its day view over this one.
                    let asks = item.pencil == true || item.pulse == true
                    // An agreed date of Casy's opens its event in Aftaler.
                    let agreed = HomeModel.shared.agreedEvent(item)
                    Button {
                        if let agreed { HomeModel.shared.openEvent?(agreed.id) } else { pageTap(midnight) }
                    } label: { extra(item, height: height) }
                        .buttonStyle(.plain)
                        .disabled(!asks && agreed == nil)
                        .frame(width: max(0, width - 4), height: height)
                        .offset(x: 2, y: span.top * day)
                        .accessibilityLabel(item.label)
                }
                // The vote being answered: its dates as its card has them, the
                // one on screen lit, your answers stamped in their corner.
                if let voting {
                    ForEach(voting.dates.filter { $0.end > midnight && $0.start < addDays(midnight, 1, appTimeZone) }, id: \.id) { slot in
                        let span = placeSpan(max(slot.start, midnight), slot.end, midnight: midnight, appTimeZone)
                        let height = max(span.height * day, CGFloat(DayHours.linePoints))
                        answering(slot, voting: voting, height: height)
                            .frame(width: max(0, width - 4), height: height)
                            .offset(x: 2, y: span.top * day)
                            .allowsHitTesting(false)
                    }
                }
                if startOfDay(now, appTimeZone) == midnight {
                    let y = placeSpan(now, now + 1, midnight: midnight, appTimeZone).top * day
                    Rectangle().fill(Theme.cta.color).frame(height: 2).offset(y: y)
                }
            }
        }
        .frame(height: day)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("column.\(dayKey(midnight, appTimeZone))")
    }

    private func range(_ s: DaySegment) -> String { formatSegmentRange(s, appTimeZone, allDay: CasyStrings.dayAllDay) }

    /// The web's block: the calendar's tint, rounded 5 with a 1 point ring of the
    /// card's colour round it, a 3 point bar of the calendar's colour 2 in from
    /// the left, top and bottom; the name 13 semibold on a 17 line, under it
    /// from two lines on a clock (12) and the time (12, at 90 %), 8 left, 4
    /// right, 2 at the top, in the calendar's darker shade.
    private func block(_ name: String, time: String?, rgb: String) -> some View {
        let dark = scheme == .dark
        let shape = RoundedRectangle(cornerRadius: 5)
        return shape.fill(Color(rgb: CasyCore.tint(rgb, dark: dark)))
            .overlay(alignment: .leading) {
                Capsule().fill(Color(rgb: rgb)).frame(width: 3).padding(.vertical, 2).padding(.leading, 2)
            }
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: name)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .frame(height: 17)
                    if let time {
                        HStack(spacing: 2) {
                            LucideIcon("clock", size: 12)
                            Text(verbatim: time).font(.system(size: 12).monospacedDigit()).lineLimit(1)
                        }
                        .frame(height: 18)
                        .opacity(0.9)
                    }
                }
                .foregroundStyle(Color(rgb: CasyCore.shade(rgb, dark: dark)))
                .padding(.leading, 8)
                .padding(.trailing, 4)
                .padding(.top, 2)
            }
            .clipShape(shape)
            .background(RoundedRectangle(cornerRadius: 6).fill(Theme.card.color).padding(-1))
    }

    /// The page's pencilled date of the vote being answered: drawn by `answering` instead.
    static func isVoting(_ item: MonthItem, _ voting: VoteView?) -> Bool {
        guard let voting, item.pencil == true else { return false }
        return voting.dates.contains { $0.start == item.start && $0.end == item.end }
    }

    /// A date of the vote being answered (the web's Pencil with `lit` and
    /// `stamp`): dashed while it waits, a solid 2 point orange ring on the
    /// orange at 20 % while it is the one on screen; your answer a 20 point
    /// badge 4 in from its top right corner, stamped in as it is given.
    private func answering(_ slot: VoteView.Slot, voting: VoteView, height: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 5)
        let lit = voting.current?.id == slot.id
        return shape.fill(Theme.primary.color.opacity(lit ? 0.2 : 0.1))
            .overlay(
                shape.strokeBorder(
                    Theme.primary.color, style: StrokeStyle(lineWidth: 2, dash: lit ? [] : [6, 4])))
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: voting.label)
                        .font(.system(size: 13, weight: .bold))
                        .lineLimit(1)
                        .frame(height: 18)
                    if height >= DayHours.twoLines {
                        Text(verbatim: "\(formatTime(isoString(slot.start)))-\(formatTime(isoString(slot.end)))")
                            .font(.system(size: 12).monospacedDigit())
                    }
                }
                .foregroundStyle(Theme.primary.color)
                .padding(.horizontal, 6)
                .padding(.top, 2)
            }
            .overlay(alignment: .topTrailing) {
                if let stamp = voting.answers[slot.id] {
                    AnswerBadge(answer: stamp, size: 20, ring: false)
                        .padding(4)
                        .id(stamp)
                        .transition(.scale(scale: 1.6).combined(with: .opacity))
                }
            }
            .animation(.spring(duration: 0.3, bounce: 0.4), value: voting.answers[slot.id])
            .clipShape(shape)
            .accessibilityElement()
            .accessibilityLabel(voting.label)
            .accessibilityIdentifier("vote.date.\(slot.id)")
    }

    /// The page's own: a vote's date pencilled in (the web's pencil: a 2 point
    /// dashed orange border, rounded 5, the orange at 10 %, 6 at the sides; its
    /// title 13 bold on an 18 line, from two lines the time, 12, in orange);
    /// anything else (a trip) tinted as a block.
    @ViewBuilder private func extra(_ item: MonthItem, height: CGFloat) -> some View {
        if item.pencil == true {
            pencilled(item, height: height)
        } else {
            // An agreed date (or a trip): drawn as any event of the day, in its own colour,
            // its bar at the left, its time under its name.
            block(
                item.label,
                time: height >= DayHours.twoLines
                    ? "\(formatTime(isoString(item.start)))-\(formatTime(isoString(item.end)))" : nil,
                rgb: HomeModel.shared.color(item.calendarId))
        }
    }

    private func pencilled(_ item: MonthItem, height: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 5)
        let rgb = HomeModel.shared.color(item.calendarId)
        let pencil = item.pencil == true
        return Group {
            if pencil {
                shape.fill(Theme.primary.color.opacity(0.1))
                    .overlay(shape.strokeBorder(Theme.primary.color, style: StrokeStyle(lineWidth: 2, dash: [6, 4])))
            } else {
                shape.fill(Color(rgb: CasyCore.tint(rgb, dark: scheme == .dark)))
            }
        }
        .overlay(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: item.label)
                    .font(.system(size: 13, weight: pencil ? .bold : .semibold))
                    .lineLimit(1)
                    .frame(height: 18)
                if pencil, height >= DayHours.twoLines {
                    Text(verbatim: "\(formatTime(isoString(item.start)))-\(formatTime(isoString(item.end)))")
                        .font(.system(size: 12).monospacedDigit())
                }
            }
            .foregroundStyle(pencil ? Theme.primary.color : Color(rgb: CasyCore.shade(rgb, dark: scheme == .dark)))
            .padding(.horizontal, 6)
            .padding(.top, 2)
        }
        .clipShape(shape)
    }
}

// MARK: - An event

/// One of your events, opened: the web's DayView sheet (#281), its title
/// the day, Færdig to close, one DayRow in it. A 4 point bar in the
/// calendar's colour; the title (14 medium, with a holiday's other name or
/// the length beside it, muted), where it comes from (14 muted), where it is
/// with a 14 point pin, its notes and whether it carries on (12 muted); the
/// category as a pill at the end. As tall as that, in iOS's glass.
struct EventSheet: View {
    let event: ShownEvent
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @State private var contentHeight: CGFloat = 80
    @State private var draft: (block: OverviewBlock, level: String?)?
    /// What can be done with it (#279): read once, as the sheet opens.
    @State private var ability: PhoneEventDelete.Ability = .none
    @State private var asking = false

    /// Read off another phone's calendars, which only that phone can change.
    private var fromOtherPhone: Bool {
        HomeModel.shared.calendars.first { $0.id == event.segment.calendarId }?.provider == "device"
    }

    private var lang: Lang { CasyStrings.language == "en" ? .en : .da }

    var body: some View {
        let s = event.segment
        let calendar = HomeModel.shared.calendars.first { $0.id == s.calendarId }
        let holiday =
            s.calendarId == holidayCalendarId
            ? danishHolidays(localDate(s.start, appTimeZone).year, appTimeZone).first {
                dayKey($0.date, appTimeZone) == dayKey(s.start, appTimeZone)
            } : nil
        let details = holiday == nil ? s.details : nil
        let range = formatSegmentRange(s, appTimeZone, allDay: CasyStrings.dayAllDay)
        let duration = s.allDay ? "" : formatDuration(s.start, s.end, hourUnit: CasyStrings.dayHourUnit)
        let fallback = CasyStrings.dayCalendarFallback
        let title: String =
            if let holiday { lang == .da ? holiday.name : holiday.englishName } else if let details {
                details.title.isEmpty ? (calendar?.name ?? fallback) : details.title
            } else { range }
        let aside: String =
            if let holiday { lang == .da ? holiday.englishName : holiday.name } else if details != nil { "" } else {
                duration
            }
        let source: String =
            if let holiday {
                "\(holiday.kind == .public ? CasyStrings.dayPublicHoliday : CasyStrings.dayObservedDay) · \(CasyStrings.dayDenmark)"
            } else if details != nil {
                [[range, duration].filter { !$0.isEmpty }.joined(separator: " "), calendar?.name ?? ""]
                    .filter { !$0.isEmpty }.joined(separator: " · ")
            } else {
                [calendar?.name ?? fallback, calendar?.account ?? "", calendar.flatMap { CasyStrings.providerName($0.provider) } ?? ""]
                    .filter { !$0.isEmpty }.joined(separator: " · ")
            }
        let pill =
            holiday != nil
            ? CasyStrings.calendarsHolidayCategory
            : s.calendarId == casyCalendarId
                ? CasyStrings.dayCasyPill
                : calendar.map {
                    categoryLabel(
                        purpose: $0.purpose, categoryName: $0.categoryName, categories: CasyStrings.category,
                        none: CasyStrings.calendarsNoCategory)
                } ?? CasyStrings.calendarsNoCategory
        let rgb = event.calendar.color(s.calendarId)
        let muted = Theme.mutedForeground.color
        NavigationStack {
            ScrollView {
            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 12) {
                    Capsule()
                        .fill(Color(rgb: rgb))
                        .frame(width: 4, height: 32)
                        .padding(.top, 2)
                    VStack(alignment: .leading, spacing: 0) {
                        (Text(title).fontWeight(.medium).foregroundStyle(Theme.foreground.color)
                            + Text(aside.isEmpty ? "" : "  \(aside)").foregroundStyle(muted))
                            .cssLineHeight(20, size: 14)
                        Text(source).foregroundStyle(muted).cssLineHeight(20, size: 14)
                        if let location = details?.location, !location.isEmpty {
                            HStack(alignment: .top, spacing: 4) {
                                LucideIcon("map-pin", size: 14).padding(.top, 3)
                                Text(location).cssLineHeight(20, size: 14)
                            }
                            .foregroundStyle(muted)
                            .padding(.top, 2)
                        }
                        if let notes = details?.notes, !notes.isEmpty {
                            Text(notes)
                                .font(.system(size: 12))
                                .foregroundStyle(muted)
                                .lineLimit(4)
                                .cssLineHeight(16, size: 12)
                                .padding(.top, 4)
                        }
                        if holiday == nil, let carries = continues(s) {
                            Text(carries).font(.system(size: 12)).foregroundStyle(muted).cssLineHeight(16, size: 12)
                        }
                    }
                    .font(.system(size: 14))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(pill)
                        .font(.system(size: 12))
                        .foregroundStyle(Color(rgb: scheme == .dark ? CasyCore.shade(rgb, dark: true) : rgb))
                        .cssLineHeight(16, size: 12)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color(rgb: rgb).opacity(0.16), in: Capsule())
                        .fixedSize()
                }
                .padding(.vertical, 12)
                .padding(.horizontal, 16)
                if let calendar, calendar.provider != "builtin", s.calendarId != casyCalendarId, holiday == nil {
                    if let block = HomeModel.shared.occurrence(s) {
                        EventPrioritySlider(block: block, inherited: calendar.priority) { choice in
                            draft = (draft?.block ?? block, choice)
                        }
                            .padding(.horizontal, 16).padding(.bottom, 12)
                    } else {
                        Text(CasyStrings.named("eventLevel", "ambiguous"))
                            .font(.footnote).foregroundStyle(.secondary).padding(12)
                    }
                }
                deleting
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .accessibilityIdentifier("event.sheet")
            .casySheetBar(capitalize(dayLabel(s.start, lang)), close: CasyStrings.done) { dismiss() }
            .askFirst(
                AskWords(
                    message: {
                        if case .phone(let calendar) = ability { return CasyStrings.dayDeletePhoneAsk(calendar) }
                        return CasyStrings.dayDeleteEntryAsk
                    }(),
                    confirm: CasyStrings.dayDelete),
                isPresented: $asking
            ) {
                try await PhoneEventDelete.delete(s)
                draft = nil
                dismiss()
            }
        }
        .sheetFits(contentHeight, chrome: 90)
        .nativeSheetLook(NativePreferences.shared)
        .task { ability = PhoneEventDelete.ability(s) }
        .onAppear { HomeModel.shared.eventPresented = true }
        .onDisappear {
            HomeModel.shared.eventPresented = false
            guard let draft, draft.level != draft.block.eventPriority else { return }
            HomeModel.shared.saveLevel(draft.level, for: draft.block)
        }
    }

    /// Deleting comes last, red and asked first (CLAUDE.md, rule 8); where it
    /// can't be done here, one line says why.
    @ViewBuilder private var deleting: some View {
        switch ability {
        case .entry, .phone:
            CardList {
                Button {
                    asking = true
                } label: {
                    CardRow(CasyStrings.dayDelete, icon: "trash-2", tone: .danger)
                }
                .buttonStyle(.cardRow)
                .accessibilityIdentifier("event.delete")
            }
        case .readOnly, .elsewhere:
            Text(
                ability == .readOnly
                    ? CasyStrings.dayReadOnlyNote
                    // From the phone calendars of another phone (#279): deleted there.
                    : fromOtherPhone ? CasyStrings.dayOtherPhoneNote : CasyStrings.dayElsewhereNote)
                .font(.system(size: 12))
                .foregroundStyle(Theme.mutedForeground.color)
                .cssLineHeight(16, size: 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
                .accessibilityIdentifier("event.cantDelete")
        case .none:
            EmptyView()
        }
    }

    private func continues(_ s: DaySegment) -> String? {
        if s.calendarId == holidayCalendarId { return nil }
        if s.continuesBefore && s.continuesAfter { return CasyStrings.dayContinuesBoth }
        if s.continuesBefore { return CasyStrings.dayContinuesBefore }
        if s.continuesAfter { return CasyStrings.dayContinuesAfter }
        return nil
    }
}

/// Stops are local until the sheet closes. Calendar inheritance is independent of
/// the four levels, so changing the calendar later still does what it says.
private struct EventPrioritySlider: View {
    let change: (String?) -> Void
    let inherited: String
    private let levels = ["free", "skip", "normal", "never"]
    private let marks = ["checkmark", "forward.end.fill", "calendar", "lock.fill"]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var choice: String?
    @State private var position: CGFloat
    @State private var moving = false
    @State private var run = 0

    init(block: OverviewBlock, inherited: String, change: @escaping (String?) -> Void) {
        self.change = change
        self.inherited = inherited
        _choice = State(initialValue: block.eventPriority)
        _position = State(initialValue: CGFloat(levels.firstIndex(of: block.eventPriority ?? inherited) ?? 2))
    }

    private func label(_ name: String) -> String { CasyStrings.named("eventLevel", name) }
    private var index: Int { min(3, max(0, Int(position.rounded()))) }
    private var tint: Color { index == 0 ? .green : Theme.primary.color }

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text(label("scope")).font(.subheadline)
                Spacer()
                Text(label(levels[index])).font(.headline).foregroundStyle(tint)
                    .contentTransition(.interpolate)
            }
            GeometryReader { box in
                let step = max(1, (box.size.width - 44) / 3)
                ZStack(alignment: .leading) {
                    Capsule().fill(.secondary.opacity(0.18)).frame(height: 5).padding(.horizontal, 22)
                    Capsule().fill(tint.opacity(0.45)).frame(width: step * position, height: 5).offset(x: 22)
                    ForEach(0..<4, id: \.self) { i in
                        ZStack {
                            Circle().fill(Theme.card.color)
                            Image(systemName: marks[i]).font(.subheadline.weight(.semibold))
                        }.frame(width: 32, height: 32).offset(x: step * CGFloat(i) + 6)
                    }
                    ZStack {
                        Circle().fill(tint).opacity(moving ? 0 : 1)
                        Image(systemName: marks[index]).font(.body.bold()).foregroundStyle(.white).opacity(moving ? 0 : 1)
                        Color.clear.casyGlass(in: Circle(), clear: true).opacity(moving ? 1 : 0)
                    }
                    .frame(width: 38, height: 38)
                    .scaleEffect(moving && !reduceMotion ? 1.24 : 1)
                    .offset(x: step * position + 3)
                }
                .frame(height: 56)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !moving {
                            run += 1
                            withAnimation(reduceMotion ? nil : .spring(duration: 0.16)) { moving = true }
                        }
                        if abs(value.translation.width) > 2 {
                            position = min(3, max(0, (value.location.x - 22) / step))
                        }
                    }
                    .onEnded { value in
                        let stop = min(3, max(0, Int(((value.location.x - 22) / step).rounded())))
                        settle(levels[stop])
                    })
            }
            .frame(height: 56)
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("event.priority")
            .accessibilityLabel(label("scope"))
            .accessibilityValue(label(levels[index]))
            .accessibilityAdjustableAction { direction in
                settle(levels[min(3, max(0, index + (direction == .increment ? 1 : -1)))])
            }
            .sensoryFeedback(.selection, trigger: index)
            HStack {
                Text(choice == nil ? label("default") : label("hint")).font(.footnote).foregroundStyle(.secondary)
                Spacer()
                if choice != nil {
                    Button(label("reset")) { settle(nil) }
                        .accessibilityIdentifier("event.inherit").font(.subheadline.weight(.medium))
                }
            }.frame(minHeight: 44)
        }
        .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 4)
        .background(Theme.secondary.color, in: RoundedRectangle(cornerRadius: 18))
    }

    private func settle(_ selection: String?) {
        run += 1
        let token = run
        let target = CGFloat(levels.firstIndex(of: selection ?? inherited) ?? 2)
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.26)) {
            position = target
        } completion: {
            if run == token { withAnimation(.easeOut(duration: 0.16)) { moving = false } }
        }
        guard selection != choice else { return }
        if choice == nil && selection == inherited { return }
        choice = selection
        change(selection)
    }
}
