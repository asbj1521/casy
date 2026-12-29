import CasyAPI
import CasyCore
import CasyUI
import EventKit
import Foundation
import UIKit

/// One week of a month, laid out once: its days, its number, and where each
/// item sits (CasyCore's `layoutWeek`), so drawing it costs nothing.
struct HomeWeek: Identifiable, Equatable {
    let id: Int64
    let days: [MonthDay]
    let number: Int
    let layout: WeekLayout
}

/// One month of the home page.
struct HomeMonth: Identifiable, Equatable {
    /// Its first local midnight.
    let id: Int64
    let weeks: [HomeWeek]
    /// The column (0 = Monday) its first day is in, where its short name goes.
    let firstColumn: Int
}

/// What a UI test plays on the home page, whose finding out of votes, trips and
/// labels is switched off under test (`-casyNativeHome YES`, TestLaunch): empty in real use.
struct HomePlayed: Equatable {
    /// A vote's pencilled date, a trip's bar.
    var extras: [MonthItem] = []
    /// Their colours, "r, g, b".
    var colors: [String: String] = [:]
    /// The vote pill's words.
    var pill: String?
    /// Tilføj til kalender is offered.
    var tell = false
    /// Events that matter, with their labels (#114).
    var important: [LabelledEvent] = []
}

/// The home page's counts: calendars not set up yet (Kalendere), votes waiting
/// on you (Aftaler), invitations (Profil). 0 draws none.
struct HomeBadges: Equatable {
    var calendars = 0
    var events = 0
    var profile = 0
}

/// The native home page's data (#201): your calendar over the year searched,
/// read here (the busy times from the server, this phone's own events with
/// their titles from the phone), laid out a month at a time off the main
/// thread, with what the page adds on top.
@MainActor @Observable
final class HomeModel {
    static let shared = HomeModel()

    /// The months, from this one, laid out.
    private(set) var months: [HomeMonth] = []
    /// A month to scroll to (the paper pile's, #282: the web scrolls My calendar to the
    /// dates' month and throws the calendars onto it); the home page clears it once there.
    var focus: Int64?

    /// Back on this month once the pile is gone, as the home page opens (#282).
    func backToToday() {
        focus = months.first?.id
    }
    private(set) var colors: [String: String] = [:]
    private(set) var failure: String?
    private(set) var loading = false
    @ObservationIgnored private var reading = false
    @ObservationIgnored private var readAgainAfter = false
    /// Someone is signed in, so there is a home page.
    private(set) var shown = false
    private var played = HomePlayed()

    /// The last press, under a UI test, where it can read it.
    var testAction = ""

    /// One of the app's sheets, or the welcome, is over the home page (AppCoordinator).
    var sheetOver = false
    /// Nothing at all over the month (HomeScreen): something may be asked.
    @ObservationIgnored var free = false
    /// The home page has settled (the bridge's: its sheets are made ready then).
    @ObservationIgnored var onSettled: (() -> Void)?
    /// A vote to answer over the month, from a notification's tap (#202): the home page opens it.
    var voteToOpen: String?
    /// A friend who said yes to sharing calendars, from the notification (#306): theirs on yours.
    var togetherToOpen: String?
    /// A day to show in the day view (an agreed event's day, from Aftaler, #202).
    var dayToOpen: Int64?
    /// The bridge's: a press the app answers itself with its own sheet (#202), true when it did.
    @ObservationIgnored var route: ((_ action: String, _ day: Int64?) -> Bool)?

    /// A press on the home page: its sheet opens over it.
    func press(_ action: String, _ day: Int64? = nil) {
        #if DEBUG
            if TestLaunch.isActive { testAction = action + (day.map { " " + dayKey($0, appTimeZone) } ?? "") }
        #endif
        _ = route?(action, day)
    }

    /// The window searched, as the web's SEARCH_WINDOW: this month and eleven more.
    nonisolated static let monthCount = 12

    /// Your own calendar's items, before the page's are added.
    private var own: [MonthItem] = []
    /// What they were made from, for a day's view: the counted blocks with
    /// their titles, places and notes, and your calendars.
    private var occurrences = EventOccurrences()

    var levelError: String?
    var eventPresented = false

    private struct LevelKey: Hashable {
        let calendar, start, end: String
        init(_ block: OverviewBlock) {
            calendar = block.calendarId
            start = block.start
            end = block.end
        }
    }

    private struct PendingLevel {
        let id: UUID
        let level: String?
        let task: Task<Void, Never>
    }
    private var pendingLevels: [LevelKey: PendingLevel] = [:]

    func occurrence(_ segment: DaySegment) -> OverviewBlock? {
        guard var block = occurrences.occurrence(segment) else { return nil }
        if let pending = pendingLevels[LevelKey(block)] { block.eventPriority = pending.level }
        return block
    }

    /// An all-day event that only may take its days ("Måske optaget", guessed or chosen, #310):
    /// drawn striped on the month and the day.
    func unsure(_ segment: DaySegment) -> Bool {
        guard let block = occurrence(segment),
            EventDaysPicture.wholeDays(instantOrZero(block.start), instantOrZero(block.end))
        else { return false }
        let base = calendars.first { $0.id == segment.calendarId }?.priority ?? "normal"
        return eventLevel(own: block.eventPriority, guess: block.guess, calendar: base) == "maybe"
    }

    /// Show the last dismissed choice immediately. Reopening and editing the
    /// same event while offline or on a slow connection must preserve write order.
    func saveLevel(_ level: String?, for block: OverviewBlock) {
        let key = LevelKey(block)
        let previous = pendingLevels[key]?.task
        let id = UUID()
        let task = Task { [userId] in
            await previous?.value
            guard self.userId == userId, !Task.isCancelled else { return }
            do {
                guard let api = await Native.api(), self.userId == userId, !Task.isCancelled else {
                    throw URLError(.notConnectedToInternet)
                }
                try await api.setEventLevel(block, level: level ?? "inherit",
                                            errorMessage: CasyStrings.named("eventLevel", "failed"))
                guard self.userId == userId, !Task.isCancelled else { return }
                occurrences.set(level, for: block)
                DayOfCalendar.forgetDays()
                guard pendingLevels[key]?.id == id else { return }
                await load()
            } catch {
                guard self.userId == userId, pendingLevels[key]?.id == id else { return }
                let message: String
                switch error {
                case APIError.failed(status: 409, message: _): message = "ambiguous"
                case APIError.offline, APIError.timedOut, is URLError: message = "offline"
                default: message = "failed"
                }
                levelError = CasyStrings.named("eventLevel", message)
            }
            if pendingLevels[key]?.id == id {
                pendingLevels[key] = nil
                DayOfCalendar.forgetDays()
                layOut()
            }
        }
        pendingLevels[key] = PendingLevel(id: id, level: level, task: task)
        DayOfCalendar.forgetDays()
        // Its stripes come or go on the month at once.
        layOut()
    }

    private(set) var calendars: [OverviewCalendar] = []
    /// Read, or being read, since someone signed in.
    private var loaded = false

    /// When the calendar was last read, and whether this phone's own events
    /// were missing then (EventKit not readable yet, as when iOS starts the
    /// app in the background to sync): read again on coming back, so the
    /// titles never stay missing until the app is closed.
    @ObservationIgnored private var readAt: Date = .distantPast
    @ObservationIgnored private var phoneMissing = false
    @ObservationIgnored private var watching: [NSObjectProtocol] = []
    @ObservationIgnored private var settle: Task<Void, Never>?
    private static let staleAfter: TimeInterval = 2 * 60

    private init() {
        let center = NotificationCenter.default
        watching = [
            center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { HomeModel.shared.cameBack() }
            },
            // Changed on the phone: drawn again with what changed, after a moment's settling.
            center.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { HomeModel.shared.readAgain(after: .seconds(2)) }
            },
        ]
    }

    private func cameBack() {
        guard phoneMissing || Date().timeIntervalSince(readAt) > Self.staleAfter else { return }
        readAgain(after: .zero)
    }

    /// The phone's calendars were sent with something new in them (PhoneSyncWork): the server's
    /// times are read again, or an event just added, or just guessed about (#310), couldn't be
    /// opened as its own until the app had been away. Or they were changed in Kalendere (#314),
    /// where several ticks in a row make one read.
    func calendarsChanged(after wait: Duration = .zero) { readAgain(after: wait) }

    /// Your calendar as it is now, and never one read before.
    func reload() async {
        DayOfCalendar.forgetDays()
        await SharedAnswers.shared.forget()
        await load()
    }

    /// Read without a screen, for the widget (#345): the app may have been started just for it.
    func reload(for id: String) async {
        if userId == nil { signedIn(id) }
        await reload()
    }

    private func readAgain(after wait: Duration) {
        // Nothing read and nothing on its way: whoever reads first gets it. A first read that
        // failed (no internet as the app opened, #313) is tried again.
        guard !months.isEmpty || reading || failure != nil else { return }
        // At once, so nobody is given the old one meanwhile.
        DayOfCalendar.forgetDays()
        settle?.cancel()
        settle = Task {
            try? await Task.sleep(for: wait)
            guard !Task.isCancelled else { return }
            await load()
        }
    }
    /// Your blocks cut at each day's midnights, made once off the main thread
    /// as your calendar loads (#281): the day view only looks a day up.
    private var byDay: [String: [DaySegment]] = [:]
    private var names: [String: String] = [:]
    /// Each day as the day view draws it, made once and kept until something
    /// it shows changes; never observed, so filling it redraws nothing.
    @ObservationIgnored private var dayCache: [Int64: HomeDay] = [:]
    @ObservationIgnored private var holidayYears: [Int: [Holiday]] = [:]
    private var layoutTask: Task<Void, Never>?

    /// Your events that matter (#114): the app's own labels when it labels
    /// (LabelsWork), else what a UI test plays.
    var important: [LabelledEvent] { LabelsWork.on ? LabelsWork.shared.important : played.important }

    func color(_ calendarId: String) -> String {
        if Self.ownData && calendarId == casyVoteCalendar { return casyRGB }
        return played.colors[calendarId] ?? colors[calendarId] ?? "113, 113, 122"
    }

    /// Signed in or out; your calendar is read the first time.
    func show(_ shown: Bool) {
        self.shown = shown
        loadIfNeeded()
    }

    #if DEBUG
        /// A UI test's home page: shown, with what the test plays on it.
        func play(_ played: HomePlayed) {
            self.played = played
            show(true)
        }
    #endif

    /// On the screen: read, unless it is already.
    func loadIfNeeded() {
        if shown && !loaded { Task { await load() } }
    }

    func load() async {
        // One read at a time: asked again meanwhile, it reads once more after.
        if reading {
            readAgainAfter = true
            return
        }
        reading = true
        defer {
            reading = false
            if readAgainAfter {
                readAgainAfter = false
                Task { await load() }
            }
        }
        guard await Native.api() != nil else { return }
        let reader = userId
        loaded = true
        let from = startOfMonth(Native.now, appTimeZone)
        DayHours.prepareDates(from: from)
        let to = startOfMonth(from, appTimeZone, Self.monthCount)
        // Opened again: the calendar as it was last read, at once, while the
        // server is asked; the answer then quietly takes its place.
        // (The months are laid out before anything is read: nothing read yet is no calendars.)
        if calendars.isEmpty, let kept = HomeKept.read(userId) { await show(kept, from: from, to: to, fresh: false) }
        loading = months.isEmpty
        defer { loading = false }
        do {
            let data = try await CalendarYear.shared.read()
            // Signed out meanwhile: neither shown to nor kept for the next person (#312).
            guard userId == reader else { return }
            HomeKept.write(data, userId)
            await show(data, from: from, to: to)
        } catch {
            if months.isEmpty { failure = error.localizedDescription }
        }
    }

    /// The calendar as `data` has it, drawn.
    private func show(_ data: OverviewData, from: Int64, to: Int64, fresh: Bool = true) async {
        let lang = CasyStrings.language == "en" ? Lang.en : Lang.da
        let oursShown = !holidaysHidden
        let (items, palette, index, cut, missing) = await Task.detached(priority: .userInitiated) {
            let (blocks, phoneColors) = DayOfCalendar.phoneDrawn(data, from: from, to: to)
            // Calendars from a phone, none of them read here: this one's weren't readable yet.
            let missing = phoneColors.isEmpty && data.calendars.contains { $0.externalId != nil }
            let included = Set(data.calendars.filter(\.included).map(\.id))
            // What you told Casy has no tick: it always counts, so it is always drawn.
            let counted =
                blocks.filter { included.contains($0.calendarId) }
                + (data.entries ?? []).map {
                    OverviewBlock(
                        calendarId: casyCalendarId, start: $0.start, end: $0.end,
                        details: EventDetails(title: $0.label, location: "", notes: "", ref: "entry:\($0.id)"))
                }
            let names = Dictionary(data.calendars.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
            // A holiday by its own name ("Juledag"), not its calendar's ("Helligdage i Danmark").
            let years = localDate(from, appTimeZone).year...localDate(to, appTimeZone).year
            let holidayNames = Dictionary(
                years.flatMap { danishHolidays($0, appTimeZone) }.map { ($0.date, lang == .da ? $0.name : $0.englishName) },
                uniquingKeysWith: { a, b in "\(a), \(b)" })
            // A holiday calendar of your own (the iPhone's "Helligdage i Danmark") whose
            // titles didn't come (read off the server, not the phone): named by the day too,
            // and left out where Casy's own holidays already name the day.
            let holidayish = Set(
                data.calendars.filter {
                    let n = $0.name.lowercased()
                    return $0.id != holidayCalendarId && (n.contains("helligdag") || n.contains("holiday"))
                }.map(\.id))
            let items = calendarItems(counted, names: names, from: from, to: to, appTimeZone, lang).compactMap { item -> MonthItem? in
                let named = holidayNames[startOfDay(item.start, appTimeZone)]
                if item.calendarId == holidayCalendarId, let named {
                    var item = item
                    item.label = named
                    return item
                }
                guard holidayish.contains(item.calendarId), let named else { return item }
                if oursShown { return nil }
                guard item.label == names[item.calendarId] else { return item }
                var item = item
                item.label = named
                return item
            }
            return (
                items,
                calendarColors(data.calendars, own: phoneColors),
                EventOccurrences(displayed: counted, synced: data.blocks),
                segmentByDay(counted, from: from, to: to, appTimeZone),
                missing
            )
        }.value
        if fresh { readAt = Date() }
        phoneMissing = missing
        own = items
        occurrences = index
        byDay = cut
        calendars = data.calendars
        names = Dictionary(data.calendars.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        dayCache = [:]
        colors = palette
        failure = nil
        if HomeTrips.on { HomeTrips.shared.calendarChanged() }
        layOut()
        // The widget draws it too.
        WaitingNumber.changed()
    }

    /// An agreed date being said and flown in: its chip waits on the month until it lands.
    var landing: (start: Int64, end: Int64)? {
        didSet { if landing?.start != oldValue?.start || landing?.end != oldValue?.end { dayCache = [:]; layOut() } }
    }

    /// Every month laid out again, off the main thread; the newest wins.
    /// Casy's own events on the month (#172), worked out here (#202): the waiting votes'
    /// dates pencilled in, the decided ones as chips; one decided since this device last
    /// looked waits to fly into its day (AgreedSeen) before its chip shows.
    private var voteItems: [MonthItem] {
        let events = EventsModel.shared.events ?? []
        let now = Native.now
        let titleOf = { (e: SuggestedEvent) in CasyStrings.eventTitle(e.title) }
        let flying = Set(AgreedSeen.read().map { newlyDecided(events, seen: $0, now: now).map(\.id) } ?? [])
        // Every agreed date as Casy's own chip, in Casy's orange, also one Casy wrote into
        // your calendar: its copy there is left out instead (`casyCopies`), so a date you
        // planned here always reads as one (the web draws the copy in its calendar's colour).
        return pencilItems(waitingVotes(events, now: now), titleOf: titleOf, now: now)
            // A weekly series (#94): each of its coming weeks as a chip.
            + scheduledItems(
                expandSeries(events.filter { !flying.contains($0.id) }, now: now, appTimeZone), calendarItems: [],
                titleOf: titleOf, now: now)
    }

    /// Your calendar's own copies of Casy's agreed dates (the same start and end): left out
    /// for Casy's chip.
    private func withoutCasyCopies(_ items: [MonthItem], _ votes: [MonthItem]) -> [MonthItem] {
        let chips = Set(votes.filter { $0.pencil != true }.map { "\($0.start)/\($0.end)" })
        guard !chips.isEmpty else { return items }
        return items.filter { !chips.contains("\($0.start)/\($0.end)") }
    }

    /// What goes on the month besides your calendar: Casy's events, the trips'
    /// bars, and what a UI test plays.
    private var extras: [MonthItem] {
        (Self.ownData ? voteItems : []) + (HomeTrips.on ? HomeTrips.shared.bars : []) + played.extras
    }

    /// Your own calendar's items, for the trips: one put in it is shown once, as that event.
    var ownItems: [MonthItem] { own }

    /// Your calendar for the widget (#345), as the month has it; nil until it is read.
    /// A holiday is on it, but is nothing you are doing.
    var glanceCalendar: [MonthItem]? {
        own.isEmpty ? nil : own.filter { $0.calendarId != holidayCalendarId }
    }

    /// The trips' bars changed (an answer, a pulse's guess): the month drawn again with them.
    func tripsChanged() {
        dayCache = [:]
        layOut()
    }

    /// Your calendar on the month: without the copies of Casy's chips when the app draws them.
    private func calendarShown(_ extras: [MonthItem]) -> [MonthItem] {
        let mine = holidaysHidden ? own.filter { $0.calendarId != holidayCalendarId } : own
        return Self.ownData ? withoutCasyCopies(mine, extras) : mine
    }

    /// The vote pill's words, when votes are waiting.
    var pill: String? {
        guard Self.ownData else { return played.pill }
        let waiting = waitingVotes(EventsModel.shared.events ?? [], now: Native.now)
        guard let first = waiting.first else { return nil }
        return waiting.count > 1 ? CasyStrings.homeVotesWaiting(waiting.count) : CasyStrings.homeVoteAnswer(CasyStrings.eventTitle(first.title))
    }

    /// What somebody new is led on to (#339): their calendar, a group, friends in it; one at
    /// a time, once all three are known, and gone when done.
    var step: HomeStep? {
        guard readAt != nil, let groups = GroupsModel.shared.groups else { return nil }
        return homeStep(
            hasCalendar: calendars.contains { $0.provider != "builtin" }, calendarSeen: calendarStepSeen,
            groups: groups.map { NudgeGroup(id: $0.id, name: $0.name, members: $0.members.count, invited: $0.invited.count) },
            invitations: GroupsModel.shared.invitations.count, sent: invitedTo)
    }

    /// An agreed event of Casy's at an item's time: what its chip opens.
    func agreedEvent(_ item: MonthItem) -> SuggestedEvent? {
        guard item.calendarId == casyVoteCalendar, item.pencil != true else { return nil }
        return sectionEvents(EventsModel.shared.events ?? [], now: Native.now).scheduled.first {
            $0.currentDate.map { instantOrZero($0.start) == item.start && instantOrZero($0.end) == item.end } ?? false
        }
    }

    /// Aftaler opened on an event (the bridge's).
    @ObservationIgnored var openEvent: ((String) -> Void)?
    /// The trip sheet opened on a trip Casy found (the bridge's).
    @ObservationIgnored var openTrip: ((TripMark) -> Void)?

    /// The votes changed (or one landed): the month drawn again with them.
    func votesChanged() {
        if Self.ownData {
            dayCache = [:]
            layOut()
        }
    }

    private func layOut() {
        let extras = extras
        let shown = landing.map { l in extras.filter { !($0.start == l.start && $0.end == l.end && $0.pencil != true) } } ?? extras
        let items =
            shown
            + calendarShown(extras).map { item in
                guard EventDaysPicture.wholeDays(item.start, item.end),
                    unsure(
                        DaySegment(
                            calendarId: item.calendarId, start: item.start, end: item.end, allDay: true,
                            continuesBefore: false, continuesAfter: false))
                else { return item }
                var item = item
                item.maybe = true
                return item
            }
        let first = startOfMonth(Native.now, appTimeZone)
        layoutTask?.cancel()
        layoutTask = Task {
            let laid = await Task.detached(priority: .userInitiated) {
                Self.months(items, from: first)
            }.value
            if !Task.isCancelled { months = laid }
        }
    }

    nonisolated static func months(_ items: [MonthItem], from first: Int64) -> [HomeMonth] {
        (0..<monthCount).map { n in
            let month = startOfMonth(first, appTimeZone, n)
            let local = localDate(month, appTimeZone)
            let layout = monthLayout(local.year, local.month, appTimeZone)
            // Only what touches the month, a week to spare each side.
            let near = items.filter {
                $0.end > addDays(month, -7, appTimeZone)
                    && $0.start < addDays(startOfMonth(month, appTimeZone, 1), 7, appTimeZone)
            }
            let weeks = layout.weeks.enumerated().map { w, week in
                let days = week.map(\.date)
                return HomeWeek(
                    id: days[0], days: week, number: layout.weekNumbers[w],
                    layout: layoutWeek(near, days: days, weekEnd: addDays(days[6], 1, appTimeZone), lanes: monthLanes))
            }
            return HomeMonth(
                id: month, weeks: weeks, firstColumn: max(0, layout.weeks[0].firstIndex(where: \.inMonth) ?? 0))
        }
    }

    /// One day as the day view draws it (the web's useDayCalendar): your
    /// blocks cut at its midnights, the holidays first as whole days, and what
    /// the page adds on top (a vote's date, a trip) as items of their own.
    func day(_ midnight: Int64) -> (calendar: DayOfCalendar, extras: [MonthItem]) {
        let shown = laidOut(midnight)
        return (shown.calendar, shown.extras)
    }

    /// A day's timed blocks placed in its hours, as Apple Calendar does.
    func placed(_ midnight: Int64) -> [PlacedBlock] { laidOut(midnight).placed }

    /// A day, from the cut made as your calendar loaded: a lookup, its
    /// holidays (worked out once a year) and the page's few items.
    private func laidOut(_ midnight: Int64) -> HomeDay {
        if let kept = dayCache[midnight] { return kept }
        let next = addDays(midnight, 1, appTimeZone)
        var segments = byDay[dayKey(midnight, appTimeZone)] ?? []
        let dayExtras = extras.filter { $0.end > midnight && $0.start < next }
        // Casy's agreed date drawn as its own; your calendar's copy of it left out.
        if Self.ownData {
            let chips = Set(dayExtras.filter { $0.calendarId == casyVoteCalendar && $0.pencil != true }.map { "\($0.start)/\($0.end)" })
            if !chips.isEmpty { segments = segments.filter { !chips.contains("\($0.start)/\($0.end)") } }
        }
        let lang = CasyStrings.language == "en" ? Lang.en : Lang.da
        var holidayNames: [String: String] = [:]
        if !holidaysHidden {
            let year = localDate(midnight, appTimeZone).year
            if holidayYears[year] == nil { holidayYears[year] = danishHolidays(year, appTimeZone) }
            let holidays = (holidayYears[year] ?? []).filter { $0.date == midnight }
            for h in holidays { holidayNames[h.key] = lang == .da ? h.name : h.englishName }
            segments =
                holidays.map {
                    DaySegment(
                        calendarId: holidayCalendarId, start: $0.date, end: next, allDay: true,
                        continuesBefore: false, continuesAfter: false)
                } + segments
        }
        let calendar = DayOfCalendar(
            segments: segments, colors: colors, names: names, holidays: holidayNames, none: calendars.isEmpty)
        let day = HomeDay(
            calendar: calendar,
            extras: dayExtras,
            placed: placeBlocks(segments.filter { !$0.allDay }, midnight: midnight, appTimeZone, minHeight: DayHours.linePoints / DayHours.dayPoints))
        dayCache[midnight] = day
        return day
    }

    /// The vote being answered over the day view (#282), as its card has it.
    var voting: VoteView?

    /// The first thing in your own calendar a date runs into, and how many
    /// more (the web's clashesOn): for a meeting anything during it, for a
    /// trip or holiday anything on its days. Holidays aren't counted, nor what leaves the time
    /// free. `maybe` (#310): only all-day events nobody knows about, so it asks rather than warns.
    func clash(start: Int64, end: Int64) -> (what: String, more: Int, maybe: Bool)? {
        var hits: [(DaySegment, DayOfCalendar)] = []
        var maybes: [(DaySegment, DayOfCalendar)] = []
        var day = startOfDay(start, appTimeZone)
        while day < end {
            let shown = laidOut(day)
            for s in byDay[dayKey(day, appTimeZone)] ?? [] where s.start < end && s.end > start {
                let base = calendars.first { $0.id == s.calendarId }?.priority ?? "normal"
                let event = occurrence(s)
                switch eventLevel(own: event?.eventPriority, guess: event?.guess, calendar: base) {
                case "free": break
                case "day":
                    if daytime(s.start, s.end).contains(where: { $0.start < end && $0.end > start }) {
                        hits.append((s, shown.calendar))
                    }
                case "maybe": maybes.append((s, shown.calendar))
                default: hits.append((s, shown.calendar))
                }
            }
            day = addDays(day, 1, appTimeZone)
        }
        let maybe = hits.isEmpty
        if maybe { hits = maybes }
        guard let (first, calendar) = hits.first else { return nil }
        let when = formatSegmentRange(first, appTimeZone, allDay: "")
        let what = when.isEmpty ? calendar.label(first) : "\(calendar.label(first)) \(when)"
        return (what, hits.count - 1, maybe)
    }

    /// A day with a vote's date to answer on it: a waiting vote's pencilled
    /// date, or one of the vote being answered.
    func votesOn(_ midnight: Int64) -> Bool {
        let next = addDays(midnight, 1, appTimeZone)
        if voting?.dates.contains(where: { $0.start >= midnight && $0.start < next }) == true { return true }
        return extras.contains { $0.pencil == true && $0.pulse != true && $0.start >= midnight && $0.start < next }
    }

    // MARK: What the app works out itself (#202), else as a UI test plays it

    /// The home page's data found here rather than played by a UI test: as the rest of the
    /// app's own background work.
    static var ownData: Bool { AppCoordinator.nativeLabels }

    /// The counts on Kalendere (calendars still wanting a look in the tour), Aftaler
    /// (votes waiting for your answer, blind dates on without you, and events you are asked to) and Profil (invitations and friend requests).
    var badges: HomeBadges {
        // What you are asked to come to, dates already set.
        let asked = BlindModel.shared.joinable.count + EventsModel.shared.asks.count
        guard Self.ownData else { return HomeBadges(events: asked) }
        let now = Native.now
        return HomeBadges(
            calendars: calendars.isEmpty ? 0 : unsortedCalendars(calendars, seen: tourSeen).count,
            events: (EventsModel.shared.events.map { $0.filter { needsYourAnswer($0, now: now) }.count } ?? 0)
                + asked,
            profile: ProfileModel.shared.whoAmI == nil ? 0
                : ProfileModel.shared.invitations + GroupsModel.shared.shareAsks)
    }

    /// Tilføj til kalender offered: the AI is on for you, as last time until it is read again.
    var tell: Bool {
        guard Self.ownData, let who = ProfileModel.shared.whoAmI else { return played.tell || keptTell }
        return who.aiAllowed == true
    }

    /// The Danish holidays switched off in Kalendere: kept on this phone per person, as no
    /// calendar of yours holds them (#314).
    private(set) var holidaysHidden = false

    func rememberHolidays(hidden: Bool) {
        guard hidden != holidaysHidden else { return }
        holidaysHidden = hidden
        if let userId { UserDefaults.standard.set(hidden, forKey: Self.holidaysKey(userId)) }
        // Drawn from what is read already: a holiday calendar of your own shows when ours doesn't.
        dayCache = [:]
        Task { await load() }
    }

    private static func holidaysKey(_ userId: String) -> String { "casy.holidaysHidden.\(userId)" }

    /// The calendars gone through in the tour, kept here per person.
    private(set) var tourSeen: Set<String> = []
    /// The groups somebody was invited to with a link or an email, which the server may not
    /// tell of (the web's `rememberInviteSent`), and the calendar step looked at once.
    private(set) var invitedTo: Set<String> = []
    private(set) var calendarStepSeen = false
    private static func invitedKey(_ userId: String) -> String { "casy.invitedTo.\(userId)" }
    private static func calendarStepKey(_ userId: String) -> String { "casy.calendarStepSeen.\(userId)" }

    func rememberInvited(to groupId: String) {
        guard invitedTo.insert(groupId).inserted, let userId else { return }
        UserDefaults.standard.set(Array(invitedTo), forKey: Self.invitedKey(userId))
    }

    #if DEBUG
        /// A UI test starts with nobody led on yet.
        static func forgetSteps() {
            let store = UserDefaults.standard
            for key in store.dictionaryRepresentation().keys
            where key.hasPrefix(invitedKey("")) || key.hasPrefix(calendarStepKey("")) {
                store.removeObject(forKey: key)
            }
        }
    #endif

    func rememberCalendarStep() {
        calendarStepSeen = true
        if let userId { UserDefaults.standard.set(true, forKey: Self.calendarStepKey(userId)) }
    }

    /// The AI was on for you when the app was last here.
    private var keptTell = false
    @ObservationIgnored private var userId: String?
    private static func tourKey(_ userId: String) -> String { "casy.calendarTourSeen.\(userId)" }

    func signedIn(_ userId: String?) {
        self.userId = userId
        PhoneKept.userId = userId
        // Signed out: nobody's calendar is kept on the phone.
        if userId == nil {
            HomeKept.forgetAll()
            PhoneKept.forgetAll()
        }
        tourSeen = userId.flatMap { UserDefaults.standard.stringArray(forKey: Self.tourKey($0)) }.map(Set.init) ?? []
        invitedTo =
            userId.flatMap { UserDefaults.standard.stringArray(forKey: Self.invitedKey($0)) }.map(Set.init) ?? []
        calendarStepSeen = userId.map { UserDefaults.standard.bool(forKey: Self.calendarStepKey($0)) } ?? false
        holidaysHidden = userId.map { UserDefaults.standard.bool(forKey: Self.holidaysKey($0)) } ?? false
        keptTell = PhoneKept.read("aiOn", as: Bool.self) == true
        // The faces beside Kalendere are there from the first moment (#288).
        if userId != nil { TogetherModel.shared.remembered() }
    }

    /// The tour has been through a calendar: kept, and counted again.
    func rememberTourSeen(_ id: String) {
        guard tourSeen.insert(id).inserted, let userId else { return }
        UserDefaults.standard.set(Array(tourSeen), forKey: Self.tourKey(userId))
    }

    /// A day a UI test plays something on: a press on it is only written down.
    func dayIsPlayed(_ midnight: Int64) -> Bool {
        let next = addDays(midnight, 1, appTimeZone)
        return played.extras.contains { ($0.pencil == true || $0.pulse == true) && $0.end > midnight && $0.start < next }
    }

    func reset() {
        BlindModel.shared.reset()
        TogetherModel.shared.reset()
        months = []
        own = []
        for pending in pendingLevels.values { pending.task.cancel() }
        pendingLevels = [:]
        levelError = nil
        eventPresented = false
        occurrences = EventOccurrences()
        byDay = [:]
        names = [:]
        dayCache = [:]
        calendars = []
        colors = [:]
        failure = nil
        loaded = false
        shown = false
        played = HomePlayed()
    }
}

/// One day of the day view, worked out once (`HomeModel.laidOut`).
struct HomeDay {
    let calendar: DayOfCalendar
    let extras: [MonthItem]
    let placed: [PlacedBlock]
}

/// The home calendar as last read from the server, kept on this phone for
/// the one signed in (Caches, so iOS may clear it), so the month is drawn at
/// once when the app opens rather than after the network (#202). Only ever
/// the signed-in person's own; forgotten when they sign out. One kept in another
/// month does as well (#313): the months are laid out from today's, and only the
/// last of them waits for the server.
enum HomeKept {
    private static var folder: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("home-calendar", isDirectory: true)
    }

    private static func file(_ userId: String) -> URL? {
        // A test's made-up worlds share one login: nothing is carried between them unless it asks.
        #if DEBUG
            if TestLaunch.isActive && !TestLaunch.keepHome { return nil }
        #endif
        // The id is a uuid; anything else is never made a path.
        guard userId.allSatisfy({ $0.isHexDigit || $0 == "-" }) else { return nil }
        return folder?.appendingPathComponent("\(userId).json")
    }

    static func read(_ userId: String?) -> OverviewData? {
        guard let userId, let url = file(userId), let bytes = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(OverviewData.self, from: bytes)
    }

    static func write(_ data: OverviewData, _ userId: String?) {
        guard let userId, let folder, let url = file(userId) else { return }
        Task.detached(priority: .utility) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            guard let bytes = try? JSONEncoder().encode(data) else { return }
            try? bytes.write(to: url, options: [.atomic, .completeFileProtection])
        }
    }

    static func forgetAll() {
        guard let folder else { return }
        try? FileManager.default.removeItem(at: folder)
    }
}


/// What else opens at once from the last time, kept on this phone for the one
/// signed in (Caches; forgotten on sign-out), as `HomeKept` keeps the calendar:
/// Planlæg's groups and friends and whether the AI is on, so its sheet is whole
/// from the first frame instead of filling in as the server answers.
enum PhoneKept {
    @MainActor static var userId: String?

    private static var folder: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("kept", isDirectory: true)
    }

    private static func file(_ name: String, _ userId: String?) -> URL? {
        #if DEBUG
            if TestLaunch.isActive { return nil }
        #endif
        guard let userId, userId.allSatisfy({ $0.isHexDigit || $0 == "-" }) else { return nil }
        return folder?.appendingPathComponent(userId, isDirectory: true).appendingPathComponent("\(name).json")
    }

    @MainActor static func read<T: Decodable>(_ name: String, as type: T.Type) -> T? {
        guard let url = file(name, userId), let bytes = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(T.self, from: bytes)
    }

    @MainActor static func write<T: Encodable & Sendable>(_ name: String, _ value: T) {
        guard let url = file(name, userId) else { return }
        Task.detached(priority: .utility) {
            try? FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            guard let bytes = try? JSONEncoder().encode(value) else { return }
            try? bytes.write(to: url, options: [.atomic, .completeFileProtection])
        }
    }

    static func forgetAll() {
        guard let folder else { return }
        try? FileManager.default.removeItem(at: folder)
    }
}
