import CasyCore
import CasyUI
import SwiftUI

/// My calendar, the home page, native (#201): your calendar as Apple
/// Calendar's month view, the months scrolling under a glass header whose
/// title follows them (the web's MonthView with a `header`), with Kalendere,
/// Tilføj til kalender and I dag at the top and Aftaler, Planlæg and Profil
/// along the bottom. What isn't native yet is the page's: every press is
/// handed to it (`HomeModel.onAction`), which opens its own sheets, native
/// ones included, as it does from its own buttons.
struct HomeScreen: View {
    let preferences: NativePreferences

    private let model = HomeModel.shared
    @State private var position: Int64?
    /// The months whose weeks have reached the header (their short names gone under it),
    /// of those drawn: the last is the big title's.
    @State private var reached: Set<Int64> = []
    /// The header's bottom edge on screen (global points): where a month's weeks go
    /// under it and the big title takes their month (#286). Measured on the header
    /// itself: the scroll view's top inset, compared in its own coordinates, put the
    /// edge about 150 points below the header, so the title changed while the last
    /// week of the month before was still in full view.
    @State private var headerBottom: CGFloat = 0
    @Environment(\.colorScheme) private var scheme
    /// The day open in the day view, and whether it has zoomed out of its cell.
    @State private var shownDay: Int64?
    @State private var dayOpen = false
    /// The cell it zooms out of and back into; nil fades instead.
    @State private var cell: CGRect?
    /// One day or two, kept on this phone as the web's toggle is.
    @AppStorage("casy.daySpan") private var span = 1
    /// The toolbar shows the day view's buttons: as the growing day reaches it
    /// (40 % into the zoom), and the month's again as the day starts closing.
    @State private var toolbarDay = false
    /// The toolbar's pieces as wide as they draw, measured, for its capsules to
    /// morph between (HomeToolbar's layout animation).
    @State private var listWidth: CGFloat = 0
    @State private var backWidth: CGFloat = 0
    @State private var spanWidth: CGFloat = 0
    @State private var pinnedWidth: CGFloat = 0
    /// The vote being answered over the day view (#282), and how much of the
    /// screen its card covers.
    @State private var deck: VoteDeck?
    @State private var voteClear: CGFloat = 0
    /// Its card folded down while the calendar is touched; "‹ Oktober" takes
    /// it out onto the whole month, folded, free to look anywhere (the web's
    /// `folded` and `month`).
    @State private var voteFolded = false
    /// An agreed date said over the month, then flown into its day, with
    /// confetti as it lands (the web's AgreedCard, flyIntoDay, Celebration).
    @State private var agreed: SuggestedEvent?
    @State private var flight: DateFlight?
    @State private var celebrations = 0
    @State private var settled = false
    @State private var voteOnMonth = false
    /// Færdig on a vote (#241): the pill stays away until the app is opened
    /// again, or back after half an hour away (the web's voteLater.ts).
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var votesAway = false
    /// How often a blind date still knocks.
    @State private var knocks = 3
    @State private var awaySince: Date?
    /// The app is in front. Told by iOS's notifications: `scenePhase` says "background" for as
    /// long as a screen lives in a UIHostingController, as this one does.
    @State private var inFront = UIApplication.shared.applicationState != .background

    /// Everyone's calendars on top of yours (#288), and the day of theirs spread out:
    /// the one its pages stand around, whether it has grown out of its cell, and the cell.
    private let together = TogetherModel.shared
    /// On the way to the first day the rule gives (#308).
    @State private var revealing: Task<Void, Never>?
    @State private var wanted: Int64?
    @State private var spreadDay: Int64?
    @State private var spread = false
    /// All the way out, the days beside it there to swipe to.
    @State private var grown = false
    @State private var spreadCell: CGRect?
    @State private var ruleLow: CGFloat = 86
    /// How high the bar comes to be, not where it is on its way there.
    private var ruleBar: CGFloat { ruleLow + (together.asksWho ? TogetherRuleBar.faces : 0) }

    /// The toolbar's row (HomeToolbar's stand-in): 8 under the safe area, 40
    /// tall; the day view leaves its bottom and 8 (PhoneCalendar's dayFrame.room).
    static let toolbarRoom: CGFloat = 8 + 40 + 8
    /// HomeToolbar's MORPH: damping 34, stiffness 420, mass 0.7.
    private static let morph = Animation.interpolatingSpring(mass: 0.7, stiffness: 420, damping: 34)

    private var lang: Lang { CasyStrings.language == "en" ? .en : .da }

    var body: some View {
        GeometryReader { box in
            let column = box.size.width / 7
            let paper = box.frame(in: .global).minY + TogetherLook.paperTop
            ZStack(alignment: .top) {
                // The month as paper on a table while calendars lie on it (#288).
                TogetherTable(dark: scheme == .dark).opacity(together.laid ? 1 : 0).allowsHitTesting(false)
                months(column, bottomSafe: box.safeAreaInsets.bottom)
                    .background((together.laid ? Theme.card.color : Theme.background.color).ignoresSafeArea())
                    .clipShape(TogetherPaper(open: together.laid ? 1 : 0))
                    // The taller day must never participate in sizing the month or its bar.
                    .overlay(alignment: .top) {
                        if let day = shownDay {
                            VStack(spacing: 0) {
                                // The toolbar's room: it stays where it is, over the day growing in.
                                Theme.background.color
                                    .frame(height: Self.toolbarRoom)
                                    .opacity(dayOpen ? 1 : 0)
                                dayContent(day, dayFrame: CGRect(
                                    x: box.frame(in: .global).minX, y: box.frame(in: .global).minY + Self.toolbarRoom,
                                    width: box.size.width,
                                    height: max(0, box.size.height - Self.toolbarRoom + box.safeAreaInsets.bottom)))
                            }
                            // Give the grid its final size before zooming. A transformed
                            // child cannot reliably extend into the bottom safe area.
                            .frame(width: box.size.width, height: box.size.height + box.safeAreaInsets.bottom, alignment: .top)
                            .background(Theme.background.color.ignoresSafeArea().opacity(dayOpen ? 1 : 0))
                        }
                    }
                if let spreadDay {
                    let top = headerBottom - box.frame(in: .global).minY
                    TogetherDayView(
                        day: Binding(get: { spreadDay }, set: { self.spreadDay = $0 }), spread: spread, grown: grown,
                        cell: spreadCell?.offsetBy(dx: -box.frame(in: .global).minX, dy: -headerBottom),
                        bottom: (together.most > 0 ? ruleBar : 0) + 14 + max(0, 12 - box.safeAreaInsets.bottom)
                    )
                    .padding(.top, top)
                }
                if together.isOpen {
                    TogetherFlights(
                        size: CGSize(
                            width: box.size.width,
                            height: box.size.height + box.safeAreaInsets.bottom - TogetherLook.paperTop),
                        title: monthTitle(titleMonth)
                    )
                    .offset(y: TogetherLook.paperTop)
                    .onAppear { HomeFrames.shared.paperTop = paper }
                    .zIndex(1)
                }
                if together.laid, together.most > 0 {
                    VStack {
                        Spacer()
                        TogetherRuleBar(low: $ruleLow, show: show)
                            .padding(.horizontal, 16)
                            .padding(.bottom, max(0, 12 - box.safeAreaInsets.bottom))
                    }
                    .transition(.opacity)
                    .zIndex(2)
                }
                // A vote as tall as the screen (large text) lies over it: its glass would still take the touches.
                let covered = deck != nil && voteClear > box.size.height + box.safeAreaInsets.bottom - Self.toolbarRoom
                toolbar(box.size.width, drop: box.size.height - 8 - ruleBar - 12)
                    .opacity(covered ? 0 : 1)
                    .allowsHitTesting(!covered)
                    .accessibilityHidden(covered)
                    .zIndex(2)
                if let agreed {
                    AgreedCard(event: agreed) { from in flyIn(agreed, from: from) }
                        .transition(.opacity)
                        .zIndex(4)
                }
                if let flight {
                    FlyingDate(flight: flight) { landed() }
                        .id(flight.id)
                        .zIndex(5)
                }
                if celebrations > 0 {
                    Celebration().id(celebrations).zIndex(6)
                }
                if let deck {
                    HomeVotePanel(
                        deck: deck, close: { closeVote(away: false) }, later: { closeVote(away: true) },
                        onClear: { voteClear = $0 }, folded: voteFolded, onUnfold: unfoldVote
                    )
                    .id(deck.eventId)
                    .transition(.move(edge: .bottom))
                    .zIndex(3)
                }
            }
        }
        .background(Theme.background.color.ignoresSafeArea())
        .alert(model.levelError ?? "", isPresented: Binding(
            get: { model.levelError != nil && !model.eventPresented },
            set: { if !$0 { model.levelError = nil } }
        )) { Button("OK") { model.levelError = nil } }
        .task {
            // Nobody remembered on this phone yet (#288): asked for at once, not once it has settled.
            if !together.offered { Task { await together.loadPeople() } }
            async let blind: Void = BlindModel.shared.load()
            if EventsModel.shared.events == nil { await EventsModel.shared.load() }
            await blind
            // As the web's SHEETS_AFTER_MS: the home page settles before anything is said over it.
            try? await Task.sleep(for: .milliseconds(1200))
            settled = true
            model.onSettled?()
            // Who can be laid on your calendar (#288), and their times, before they are asked for.
            Task { await together.warm() }
            // Your AI setting and invitations, for Tilføj til kalender and Profil's count.
            if HomeModel.ownData || Asks.on { await ProfileModel.shared.load() }
            // Your groups, for the pill that leads somebody new on (#339).
            if GroupsModel.shared.groups == nil { await GroupsModel.shared.load() }
            // Your available windows (#66), drawn behind the day's hours.
            await RulesModel.shared.load()
            sayAgreed()
        }
        .onChange(of: EventsModel.shared.events) { _, _ in
            model.votesChanged()
            together.markAgreed()
            sayAgreed()
        }
        .onChange(of: idle) { _, _ in sayAgreed() }
        .sheet(item: $stepping) { step in
            Group {
                if case .invite(let id, _) = step, let group = GroupsModel.shared.indexed(id)?.group {
                    InviteSheet(group: group)
                } else {
                    NewGroupSheet()
                }
            }
            .nativeSheetLook(NativePreferences.shared)
        }
        .onChange(of: idle && !model.sheetOver && inFront, initial: true) { _, inView in
            HomeTrips.shared.show(inView)
        }
        // A blind date you haven't answered knocks three times, then rests until you come back.
        .task(id: mayKnock) {
            guard mayKnock else { return }
            try? await Task.sleep(for: .seconds(1))
            while knocks > 0, !Task.isCancelled {
                knocks -= 1
                BlindKnock.shared.knock()
                try? await Task.sleep(for: .seconds(5))
            }
        }
        .onChange(of: idle && !model.sheetOver) { _, free in model.free = free }
        .onChange(of: mayAsk) { _, may in if may { Asks.shared.ai() } }
        .onChange(of: mayTell) { _, may in if may { Asks.shared.friends() } }
        .onChange(of: deck?.view) { _, view in showVote(view) }
        .onChange(of: voteClear) { _, clear in model.voting?.clear = clear }
        .onChange(of: together.isOpen) { _, open in
            // Closed from outside (Planlæg's own pile, signing out): no day of it left open.
            if !open { (spreadDay, spread, grown) = (nil, false, false) }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            inFront = false
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            inFront = true
        }
        .onChange(of: inFront) { _, inFront in
            if !inFront { awaySince = Date() }
            if inFront { knocks = 3 }
            if inFront, let since = awaySince {
                if Date().timeIntervalSince(since) >= 30 * 60 { votesAway = false }
                awaySince = nil
                if together.isOpen { together.changed() } else { Task { await together.warm() } }
            }
        }
        .overlay {
            if model.loading { ProgressView() }
        }
        // Over everything, as the web's fixed note (z-100): a password weaker than today's rules.
        .overlay(alignment: .top) {
            if WeakPassword.shared.flagged {
                WeakPasswordNote { PushWork.shared.open("/profile/password?password=new") }
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .center) {
            #if DEBUG
                if TestLaunch.isActive {
                    Text(verbatim: model.testAction)
                        .font(.caption2)
                        .opacity(0.01)
                        .accessibilityIdentifier("home.lastAction")
                }
            #endif
        }
        .tint(Theme.primary.color)
        .preferredColorScheme(
            preferences.theme == "light" ? .light : preferences.theme == "dark" ? .dark : nil)
    }

    private func months(_ column: CGFloat, bottomSafe: CGFloat) -> some View {
            ScrollViewReader { reader in
                ScrollView {
                    // Its own view, drawn again only when what it shows changes: never
                    // as an open day moves (every day changed redrew a year of months
                    // under it, part of the 18 Nov 2026 freeze).
                    MonthList(
                        months: model.months, column: column, today: startOfDay(Native.now, appTimeZone),
                        marks: BlindModel.shared.marks, lang: lang, dark: scheme == .dark, color: model.color,
                        headerBottom: headerBottom, pick: pick,
                        reach: { month, now in
                            if now { reached.insert(month) } else { reached.remove(month) }
                        }
                    )
                    .equatable()
                }
                .scrollPosition(id: $position, anchor: .top)
                .onChange(of: model.months.first?.id, initial: true) { _, first in
                    // Opened on this month's first week, once the months are there.
                    if position == nil, let first { position = first }
                }
                // The first time it opens with a trip waiting for an answer, it glides there.
                .onChange(of: HomeTrips.shared.marks, initial: true) { _, _ in
                    if let day = HomeTrips.shared.reveal() { model.focus = startOfMonth(day, appTimeZone) }
                }
                // A notification's vote: answered over the month, as from the pill.
                .onChange(of: model.voteToOpen, initial: true) { _, id in
                    guard let id else { return }
                    model.voteToOpen = nil
                    closeTogether()
                    if let vote = waiting.first(where: { $0.id == id }) { openVote(vote, from: nil) }
                }
                // A yes to sharing calendars: just the two of you, or Venner if it was taken back.
                .onChange(of: model.togetherToOpen, initial: true) { _, friend in
                    guard let friend else { return }
                    model.togetherToOpen = nil
                    Task {
                        guard await together.meet(friend) else { return model.press("friends") }
                        closeDay()
                        openTogether()
                    }
                }
                // A day from Aftaler: the month there, then its day view.
                .onChange(of: model.dayToOpen) { _, day in
                    guard let day else { return }
                    model.dayToOpen = nil
                    closeTogether()
                    position = startOfMonth(day, appTimeZone)
                    openDayView(day, from: HomeFrames.shared.cell(of: day))
                }
                // What the rule for everyone's calendars gave (#308), where it can be seen.
                .onChange(of: together.turns) { _, _ in
                    if let day = together.first?.day, spreadDay == nil { reveal(day, reader) }
                }
                .onChange(of: wanted) { _, day in
                    guard let day else { return }
                    wanted = nil
                    reveal(day, reader)
                }
                .onChange(of: model.focus) { _, month in
                    guard let month else { return }
                    withAnimation(.easeInOut(duration: 0.45)) { position = month }
                    model.focus = nil
                }
                .refreshable {
                    if together.isOpen { await together.read() }
                    await model.reload()
                    await BlindModel.shared.load()
                }
                .accessibilityIdentifier("home.months")
                .modifier(TapBesideTheList())
                .casyTopBar { header }
                .safeAreaInset(edge: .bottom, spacing: 0) { bottom(safe: bottomSafe) }
                // Behind an open day it isn't read out either; the header over it still is.
                .accessibilityHidden(shownDay != nil || spreadDay != nil)
                // Under an open day nothing reaches it: no tap, no swipe, no pull to refresh.
                .allowsHitTesting(shownDay == nil && spreadDay == nil && together.isOpen == together.laid)
            }
    }

    /// A day in sight between the header and the slider, when it isn't already: its week first
    /// under the header. A month that isn't drawn yet is scrolled to first.
    private func reveal(_ day: Int64, _ reader: ScrollViewProxy, again: Bool = true) {
        revealing?.cancel()
        let glide = Animation.timingCurve(0.2, 0.9, 0.25, 1, duration: 0.45)
        guard let week = HomeFrames.shared.week(of: day) else {
            guard again else { return }
            withAnimation(glide) { position = startOfMonth(day, appTimeZone) }
            revealing = Task {
                try? await Task.sleep(for: .milliseconds(480))
                if !Task.isCancelled { reveal(day, reader, again: false) }
            }
            return
        }
        let end = UIScreen.main.bounds.height - ruleBar - 30
        if week.frame.minY >= headerBottom - 1, week.frame.maxY <= end { return }
        withAnimation(glide) { reader.scrollTo(week.key, anchor: .top) }
    }

    /// The first day the rule gives, pressed on the slider: found on the month, then opened.
    private func show(_ day: Int64) {
        guard spreadDay == nil else { return }
        if let cell = HomeFrames.shared.cell(of: day), cell.minY >= headerBottom - 1,
            cell.maxY <= UIScreen.main.bounds.height - ruleBar - 30
        {
            return spreadOut(day, from: cell)
        }
        wanted = day
        Task {
            try? await Task.sleep(for: .milliseconds(560))
            if together.laid, spreadDay == nil { spreadOut(day, from: HomeFrames.shared.cell(of: day)) }
        }
    }

    // MARK: The day view

    /// A tap on a day: the page's when it has something there (a trip
    /// waiting, a vote's date, a blind date), else its day view, zoomed out of its cell.
    private func pick(_ day: Int64, _ from: CGRect?) {
        // Everyone's calendars on it (#288): the day spread out side by side.
        if together.isOpen {
            // Beside the list, a tap closes it, whatever it lands on.
            if together.dropped { together.drop(false) } else if together.laid { spreadOut(day, from: from) }
            return
        }
        // While a vote is answered, a day opens in the day view, the vote still on.
        if deck != nil {
            voteOnMonth = false
            openDayView(day, from: from)
            return
        }
        // A day of a trip waiting for an answer opens the trip, not the day.
        if let trip = HomeTrips.shared.waiting(on: day) {
            model.openTrip?(trip)
            return
        }
        if let vote = waitingVote(on: day) {
            openVote(vote, from: from)
            return
        }
        // A blind date (#311): the question, or what is on without you. One you are on is an event.
        if BlindModel.shared.date(on: day) != nil {
            model.press("blind", day)
            return
        }
        if model.dayIsPlayed(day) {
            model.press("day", day)
            return
        }
        openDayView(day, from: from)
    }

    // MARK: Everyone's calendars on top of yours (#288)

    /// Whose calendars they are. Beside a day's longer title only when it fits whole: the
    /// columns have their faces.
    @ViewBuilder
    private func names(shortened: Bool) -> some View {
        if shortened, together.about == nil, together.failure == nil {
            ViewThatFits(in: .horizontal) {
                Text(verbatim: together.title).lineLimit(1)
                Color.clear.frame(width: 0, height: 0)
            }
        } else {
            Text(verbatim: together.title).lineLimit(shortened ? 2 : 1).multilineTextAlignment(.trailing).minimumScaleFactor(0.85)
        }
    }

    private func openTogether() {
        withAnimation(Self.morph) { together.open() }
    }

    private func closeTogether() {
        guard together.isOpen else { return }
        spreadDay = nil
        spread = false
        grown = false
        withAnimation(Self.morph) { together.close() }
    }

    /// A day of the pile grown out of its cell, a column for each of you.
    private func spreadOut(_ day: Int64, from: CGRect?) {
        spreadCell = from
        spread = false
        grown = false
        spreadDay = day
        Task { @MainActor in
            withAnimation(TogetherLook.spread) {
                spread = true
                together.show(day)
            }
            // Out: from here it can be swiped. By the clock, as the animation's own word that it
            // has ended doesn't always come.
            try? await Task.sleep(for: .milliseconds(480))
            if spread, spreadDay == day { grown = true }
        }
    }

    /// Back on the pile, into the cell of the day it is on now.
    private func gather() {
        guard let day = together.day ?? spreadDay else { return }
        // The one day again, before it moves.
        spreadDay = day
        grown = false
        let back = {
            withAnimation(TogetherLook.spread) {
                spread = false
                together.show(nil)
            }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(480))
                if !spread, spreadDay == day { spreadDay = nil }
            }
        }
        spreadCell = HomeFrames.shared.cell(of: day)
        if spreadCell != nil {
            Task { @MainActor in back() }
            return
        }
        position = startOfMonth(day, appTimeZone)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(30))
            spreadCell = HomeFrames.shared.cell(of: day)
            back()
        }
    }

    /// Its day view, zoomed out of its cell.
    private func openDayView(_ day: Int64, from: CGRect?) {
        cell = from
        dayOpen = false
        shownDay = day
        Task { @MainActor in
            withAnimation(Self.zoomIn) { dayOpen = true }
            try? await Task.sleep(for: .milliseconds(Int(380 * 0.4)))
            if shownDay != nil, dayOpen { withAnimation(Self.morph) { toolbarDay = true } }
        }
    }

    /// The web's zoom (morph.ts's ZOOM): cubic-bezier(0.32, 0.72, 0, 1), 380 ms
    /// out of the cell and 320 ms back into it.
    private static let zoomIn = Animation.timingCurve(0.32, 0.72, 0, 1, duration: 0.38)
    private static let zoomOut = Animation.timingCurve(0.32, 0.72, 0, 1, duration: 0.32)

    /// Back to the month, shrinking into the cell of the day it is on now,
    /// brought into view first; faded if it can't be found.
    private func closeDay() {
        guard let day = shownDay else { return }
        // The toolbar is the month's again at once, as the day starts closing.
        withAnimation(Self.morph) { toolbarDay = false }
        if let visible = HomeFrames.shared.cell(of: day) {
            // In sight: the zoom starts on this very frame, no wait.
            cell = visible
            withAnimation(Self.zoomOut) { dayOpen = false } completion: { shownDay = nil }
            return
        }
        // Out of sight: its month brought into view first, then into its cell.
        position = startOfMonth(day, appTimeZone)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(30))
            cell = HomeFrames.shared.cell(of: day)
            withAnimation(Self.zoomOut) { dayOpen = false } completion: { shownDay = nil }
        }
    }

    /// HomeToolbar (#180, #281): one toolbar over the month and the day view
    /// alike, so its buttons never move as a day opens, they morph into their
    /// use there. "Kalendere" (lucide Layers 20, 6 between, 14 left 16 right)
    /// becomes "‹ <month>" (ChevronLeft 24, 2 between, 8 left 16 right), its
    /// words crossfading as the capsule's width follows; the right capsule
    /// takes the 1/2 day switch (15 semibold, 16 left 12 right, a divider) in
    /// on its left, so the plus and I dag stay put. 17 regular, 16 at the
    /// sides, 8 under the safe area, on HomeToolbar's MORPH spring.
    /// How much of the right capsule shows: I dag and the plus, and the 1/2
    /// day switch beside them in the day view; nil until measured (all of it).
    private var rightWidth: CGFloat? {
        pinnedWidth > 0 ? pinnedWidth + (toolbarDay && shownDay != nil ? spanWidth : 0) : nil
    }

    private func toolbar(_ width: CGFloat, drop: CGFloat) -> some View {
        let day = toolbarDay && shownDay != nil
        // Everyone's calendars (#288): an arrow back, "‹ Oktober" from a day of them.
        let pile = together.isOpen
        let spreadOn = pile && spread
        let month = (spreadOn ? together.day : shownDay).map { capitalize(monthName($0, lang)) } ?? ""
        let named = day || spreadOn
        return HStack(alignment: .top) {
            Button {
                if spreadOn {
                    gather()
                } else if pile {
                    closeTogether()
                } else if !day {
                    model.press("calendars", nil)
                } else if deck != nil {
                    voteToMonth()
                } else {
                    closeDay()
                }
            } label: {
                // Both words always laid out, one faded in (0.18 s, the web's
                // crossfade); the capsule's width morphs from one to the other.
                ZStack(alignment: .leading) {
                    HStack(spacing: 6) {
                        // Large text: the words alone, so the faces beside them still fit.
                        if !TextSize.isLarge { LucideIcon("layers", size: 20) }
                        Text(CasyStrings.calendarsTitle).font(.casy(size: 17))
                    }
                    .padding(.leading, 14)
                    .padding(.trailing, 16)
                    .fixedSize()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { listWidth = $0 }
                    .opacity(day || pile ? 0 : 1)
                    LucideIcon("chevron-left", size: 24)
                        .frame(width: 40, height: 40)
                        .opacity(pile && !spreadOn ? 1 : 0)
                    HStack(spacing: 2) {
                        LucideIcon("chevron-left", size: 24)
                        if !TextSize.isLarge {
                            Text(verbatim: month).font(.casy(size: 17))
                        }
                    }
                    .padding(.leading, 8)
                    .padding(.trailing, 16)
                    .fixedSize()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { backWidth = $0 }
                    .opacity(named ? 1 : 0)
                }
                .animation(.linear(duration: 0.18), value: named)
                .animation(.linear(duration: 0.18), value: pile)
                .frame(width: (named ? backWidth : pile ? 40 : listWidth).nonZero, height: 40, alignment: .leading)
                .clipped()
                .contentShape(Capsule())
                .casyGlass(clear: true)
            }
            .overlay(alignment: .topTrailing) { if !day && !pile { badge(model.badges.calendars) } }
            .accessibilityLabel(
                named ? CasyStrings.dayShowMonth(month) : pile ? CasyStrings.togetherBack : CasyStrings.calendarsTitle)
            .accessibilityValue(
                !day && !pile && model.badges.calendars > 0 ? CasyStrings.homeToSort(model.badges.calendars) : "")
            .accessibilityIdentifier(spreadOn ? "together.month" : day ? "day.back" : pile ? "together.close" : "home.calendars")
            Spacer(minLength: 0)
        }
        // Laid over the row, not in it: the hidden 1/2 day switch takes no room
        // from the page, which larger text would make wider than the screen (#331).
        .overlay(alignment: .topTrailing) {
            // While everyone's calendars are open (#288) their faces are here instead.
            if !pile {
                // The plus and I dag never move: pinned to the capsule's right edge,
                // with the 1/2 day switch laid out to their left. Only the capsule's
                // width (its clip and glass) morphs, revealing the switch leftward
                // as it widens (the web's width 0 to auto) and hiding it as it
                // narrows; nothing slides over anything.
                HStack(spacing: 0) {
                    HStack(spacing: 0) {
                        Button { span = span == 1 ? 2 : 1 } label: {
                            // What a press shows, in words, as the web's.
                            Text(span == 1 ? CasyStrings.dayTwo : CasyStrings.dayOne)
                                .font(.casy(size: 15, weight: .semibold))
                                .padding(.leading, 16)
                                .padding(.trailing, 12)
                                .frame(height: 40)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel(span == 1 ? CasyStrings.dayShowTwo : CasyStrings.dayShowOne)
                        .accessibilityIdentifier("day.span")
                        divider
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { spanWidth = $0 }
                    .opacity(day ? 1 : 0)
                    .allowsHitTesting(day)
                    .accessibilityHidden(!day)
                    HStack(spacing: 0) {
                        if model.tell {
                            Button { model.press("tell", nil) } label: {
                                LucideIcon("plus", size: 24, stroke: 2.25)
                                    .frame(width: 44, height: 40)
                                    .contentShape(Rectangle())
                            }
                            .accessibilityLabel(CasyStrings.homeTell)
                            .accessibilityIdentifier("home.tell")
                            divider
                        }
                        Button {
                            if shownDay != nil {
                                withAnimation(.snappy) { shownDay = startOfDay(Native.now, appTimeZone) }
                            } else {
                                goToday()
                            }
                        } label: {
                            Text(CasyStrings.homeToday)
                                .font(.casy(size: 17))
                                .padding(.horizontal, 16)
                                .frame(height: 40)
                                .contentShape(Rectangle())
                        }
                        .accessibilityIdentifier(day ? "day.today" : "home.today")
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { pinnedWidth = $0 }
                }
                .fixedSize()
                // The layout above never changes; only the window onto it does: a
                // capsule pinned to the right, as wide as what shows, the glass
                // drawn in the same shape behind it. (Animating the layout's frame
                // moved the buttons: I dag slid over the plus.)
                .mask(alignment: .trailing) { Capsule().frame(width: rightWidth) }
                .background(alignment: .trailing) {
                    Color.clear.frame(width: rightWidth, height: 40).casyGlass(clear: true)
                }
                .transition(.opacity)
            }
        }
        // Your friends' calendars on yours (#288): beside the left capsule, over the row rather
        // than in it, and into I dag's corner as the page opens. Not while a day of your own or
        // a vote is open.
        .overlay(alignment: .topLeading) {
            if together.offered, listWidth > 0, pile || (!day && deck == nil) {
                TogetherPeople(home: listWidth + 8, width: width - 32, room: drop, open: openTogether)
                    .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .leading)))
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.primary.color)
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .animation(Self.morph, value: day)
        .animation(Self.morph, value: span)
    }

    /// The toolbar capsule's divider: 1 by 20 in the orange at 30 %.
    private var divider: some View {
        Rectangle().fill(Theme.primary.color.opacity(0.3)).frame(width: 1, height: 20)
    }

    /// The day view grows out of the date's circle and shrinks back into it:
    /// scaled evenly down to the 32 point circle round the date's number (1
    /// point line, then 4, centred in its column) as its corners round off,
    /// the square of the page turning into that circle (asked for on 18 Nov
    /// 2026: the web shrinks into the whole cell, square, and fades). Faded in
    /// over the first 30 % of the way out and out over the last 30 % back.
    ///
    /// Use the parent geometry for the full frame, including the bottom inset,
    /// so the first frame and the last use the same grid and scroll viewport.
    private func dayContent(_ day: Int64, dayFrame: CGRect) -> some View {
        // The date's circle in its cell: 32 wide, under the row's 1 point line and 4.
        let from = cell.map { CGRect(x: $0.midX - 16, y: $0.minY + 5, width: 32, height: 32) } ?? .zero
        let zooms = cell != nil && dayFrame.width > 0
        let scale = zooms ? from.width / dayFrame.width : 1
        return ZStack(alignment: .topLeading) {
            HomeDayView(
                day: Binding(get: { shownDay ?? day }, set: { shownDay = $0 }), span: span,
                pageTap: { day in
                    if deck != nil { return }
                    if let trip = HomeTrips.shared.waiting(on: day) {
                        model.openTrip?(trip)
                    } else if let vote = waitingVote(on: day) {
                        openVote(vote, from: nil)
                    } else {
                        model.press("day", day)
                    }
                }
            )
            .frame(width: dayFrame.width, height: dayFrame.height)
            .background(Theme.background.color)
            // A finger on the week row or the hours folds a vote's card away.
            .simultaneousGesture(
                DragGesture(minimumDistance: 0).onChanged { _ in foldVote() },
                including: deck != nil && !voteFolded ? .all : .subviews)
            .mask(alignment: .topLeading) {
                // Open, nothing is clipped, the hours under the home indicator
                // included; in the circle, a square as wide as the page with
                // corners of half of it: a circle, scaled down to the date's.
                RoundedRectangle(cornerRadius: dayOpen || !zooms ? 0 : dayFrame.width / 2)
                    .frame(
                        width: dayFrame.width,
                        height: dayOpen || !zooms ? dayFrame.height + 200 : dayFrame.width)
            }
            .scaleEffect(dayOpen || !zooms ? 1 : scale, anchor: .topLeading)
            .offset(
                x: dayOpen || !zooms ? 0 : from.minX - dayFrame.minX,
                y: dayOpen || !zooms ? 0 : from.minY - dayFrame.minY)
            // The fade's own timing, for the fade alone: an `.animation` here would
            // also take over the scale and the move above it (it did: the zoom
            // ran in 0.11 s, and waited 0.22 s before closing).
            .animation(
                dayOpen ? .linear(duration: 0.38 * 0.3) : .linear(duration: 0.32 * 0.3).delay(0.32 * 0.7)
            ) { $0.opacity(dayOpen ? 1 : 0) }
        }
    }

    // MARK: An agreed date

    /// Nothing over the month: no vote, no open day, nothing of the page's, no flight.
    private var idle: Bool {
        settled && deck == nil && shownDay == nil && !together.isOpen && flight == nil && agreed == nil
            && pendingLanding == nil && stepping == nil
    }

    /// A blind date to answer, and the month in sight for its knock to be seen on.
    private var mayKnock: Bool {
        idle && !model.sheetOver && inFront && !reduceMotion && BlindModel.shared.unanswered != nil
    }

    /// They have yet to be told that people find each other by name (#334): before anything is asked.
    private var untold: Bool { ProfileModel.shared.whoAmI?.findable == false }

    /// Nothing over the month: the time to tell them.
    private var mayTell: Bool { idle && !model.sheetOver && untold }

    /// A calendar connected and nothing over the month, no sheet either: the AI's question may
    /// come (#120), once it is known whether they have answered it.
    private var mayAsk: Bool {
        idle && !model.sheetOver && ProfileModel.shared.whoAmI != nil && !untold
            && model.calendars.contains { $0.provider != "builtin" }
    }

    private func sayAgreed() {
        // Only once the events are known: on a first visit, what is decided by then counts as seen.
        guard idle, let events = EventsModel.shared.events, let next = AgreedSeen.next(events) else { return }
        if let date = next.currentDate {
            model.landing = (instantOrZero(date.start), instantOrZero(date.end))
        }
        withAnimation(.easeOut(duration: 0.25)) { agreed = next }
    }

    /// The card closed: the month glides to the day, and the date flies there.
    private func flyIn(_ event: SuggestedEvent, from: CGRect) {
        // On its way from now: nothing else is said until it has landed.
        pendingLanding = event.id
        withAnimation(.easeOut(duration: 0.25)) { agreed = nil }
        guard let date = event.currentDate else { return }
        let day = startOfDay(instantOrZero(date.start), appTimeZone)
        withAnimation(.easeInOut(duration: 0.5)) { position = startOfMonth(day, appTimeZone) }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(650))
            guard let cell = HomeFrames.shared.cell(of: day), !UIAccessibility.isReduceMotionEnabled else {
                pendingLanding = nil
                land(event.id)
                return
            }
            flight = DateFlight(label: CasyStrings.eventTitle(event.title), from: from, cell: cell)
        }
    }

    @State private var pendingLanding: String?
    /// The new group or the invite opened from the pill for somebody new (#339).
    @State private var stepping: HomeStep?

    private func landed() {
        if let id = pendingLanding { land(id) }
        pendingLanding = nil
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            flight = nil
        }
    }

    /// It has landed: the month's own chip takes over, confetti, and a
    /// moment to see it settle before the next is said.
    private func land(_ id: String) {
        AgreedSeen.mark(id)
        model.landing = nil
        celebrations += 1
        // A date agreed, landed in the calendar: the moment the page may ask
        // for a rating (#256).
        model.press("landed", nil)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1500))
            sayAgreed()
        }
    }

    // MARK: Votes

    /// The votes waiting for your answer, soonest first (My events' toSwipe).
    private var waiting: [SuggestedEvent] {
        sectionEvents(EventsModel.shared.events ?? [], now: Native.now).toSwipe
    }

    /// A waiting vote with a date on that day: a tap there starts answering it.
    private func waitingVote(on day: Int64) -> SuggestedEvent? {
        waiting.first { v in v.candidates.contains { startOfDay(instantOrZero($0.start), appTimeZone) == day } }
    }

    /// Answering a vote over the day view (#176): the day view opens on the
    /// date being answered, zoomed out of its cell, the card along the bottom.
    private func openVote(_ event: SuggestedEvent, from: CGRect?) {
        let opened = VoteDeck(event)
        let first = opened.current ?? opened.dates.first
        let day = first.map { startOfDay(instantOrZero($0.start), appTimeZone) } ?? startOfDay(Native.now, appTimeZone)
        model.voting = opened.view
        model.voting?.clear = voteClear
        withAnimation(.timingCurve(0.32, 0.72, 0, 1, duration: 0.38)) { deck = opened }
        if shownDay == nil {
            openDayView(day, from: from ?? HomeFrames.shared.cell(of: day))
        } else {
            withAnimation(Self.travel(from: shownDay ?? day, to: day)) { shownDay = day }
        }
    }

    private func foldVote() {
        guard deck != nil, !voteFolded else { return }
        withAnimation(.easeInOut(duration: 0.3)) { voteFolded = true }
    }

    /// Unfolded, back to the day view on the date being answered, from the
    /// month or another day looked at meanwhile.
    private func unfoldVote() {
        withAnimation(.easeInOut(duration: 0.3)) { voteFolded = false }
        voteOnMonth = false
        guard let current = model.voting?.current else { return }
        let day = startOfDay(current.start, appTimeZone)
        if shownDay == nil {
            openDayView(day, from: HomeFrames.shared.cell(of: day))
        } else if shownDay != day {
            withAnimation(Self.travel(from: shownDay ?? day, to: day)) { shownDay = day }
        }
    }

    /// "‹ Oktober" while answering: the vote out onto the month, its card folded.
    private func voteToMonth() {
        withAnimation(.easeInOut(duration: 0.3)) { voteFolded = true }
        voteOnMonth = true
        closeDay()
    }

    /// The card says which date is up: the day view glides there (the web's
    /// travel: off quickly, then a long soft stop); on the month, the month does.
    private func showVote(_ view: VoteView?) {
        guard var view else { return }
        view.clear = voteClear
        model.voting = view
        if voteOnMonth, let current = view.current {
            withAnimation(.easeInOut(duration: 0.45)) { position = startOfMonth(current.start, appTimeZone) }
            return
        }
        guard let current = view.current, let shown = shownDay else { return }
        let day = startOfDay(current.start, appTimeZone)
        let inView = (0..<span).contains { addDays(shown, $0, appTimeZone) == day }
        if !inView { withAnimation(Self.travel(from: shown, to: day)) { shownDay = day } }
    }

    /// dayTravel.ts: 350 ms and 40 more a day, at most 0.9 s, on (0.6, 0, 0.1, 1).
    static func travel(from: Int64, to: Int64) -> Animation {
        let days = abs(Double(to - from) / 86_400_000).rounded()
        return .timingCurve(0.6, 0, 0.1, 1, duration: min(0.35 + 0.04 * days, 0.9))
    }

    /// Færdig, or every date answered: back to the month, gliding to today.
    private func closeVote(away: Bool) {
        if away { votesAway = true }
        voteFolded = false
        voteOnMonth = false
        withAnimation(.timingCurve(0.32, 0.72, 0, 1, duration: 0.32)) { deck = nil }
        model.voting = nil
        closeDay()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            goToday()
        }
    }

    // MARK: The header

    /// The month on screen: the last whose short name (MonthLabel, the row just above
    /// its weeks) has reached the header's bottom edge, the moment that name goes
    /// under it, by the same measure (#286).
    private var titleMonth: Int64 {
        reached.max() ?? model.months.first?.id ?? startOfMonth(Native.now, appTimeZone)
    }

    /// MonthView's floating header with HomeToolbar on its stand-in row: the row
    /// 8 points under the safe area (APP_TOP_GAP), 40 tall, 4 under it, 16 at the
    /// sides; the title 30 bold, tight (-0.75), its line 37.5, 4 above and under,
    /// 12 at the sides; the weekdays 24 tall in 12 medium; 6 under the block.
    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The toolbar's row: the toolbar itself floats over it (`toolbar`).
            Color.clear
                .frame(height: 40)
                .padding(.top, 8)
                .padding(.bottom, 4)
            if let failure = model.failure {
                Notice(failure, tone: .error).padding(.horizontal, 16).padding(.bottom, 8)
            }
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                let day = together.isOpen && spread ? together.day : nil
                Group {
                    if let day {
                        TogetherDayTitle(day: day)
                    } else {
                        Text(verbatim: monthTitle(titleMonth)).font(.casy(size: 30, weight: .bold))
                    }
                }
                    .tracking(-0.75)
                    .lineLimit(1)
                    .foregroundStyle(Theme.foreground.color)
                    .layoutPriority(1)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("home.title")
                if together.laid {
                    // Whose calendars lie here (#288).
                    Spacer(minLength: 0)
                    names(shortened: day != nil)
                        .font(.casy(size: 13))
                        .foregroundStyle(Theme.mutedForeground.color)
                        .contentTransition(.opacity)
                        // The list lies over it, and says as much.
                        .opacity(together.dropped ? 0 : 1)
                        .animation(.easeOut(duration: 0.2), value: together.dropped)
                        .transition(.opacity)
                        .accessibilityIdentifier("together.title")
                }
            }
            .frame(height: 37.5)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { c in
                    // Monday first; 5 January 2026 was a Monday.
                    let day = wallTime(2026, 0, 5 + c, 12, appTimeZone)
                    Text(verbatim: String(weekdayShortName(day, lang).prefix(1)).uppercased())
                        .frame(maxWidth: .infinity)
                        .foregroundStyle(c >= 5 ? Theme.mutedForeground.color : Theme.foreground.color)
                }
            }
            .font(.casy(size: 12, weight: .medium))
            .frame(height: 24)
            .padding(.bottom, 6)
            .accessibilityHidden(true)
        }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { headerBottom = $0 }
        // Over an open day of everyone's (#288) it is paper: the month scrolled under it is put away.
        .background { Theme.card.color.padding(.top, -200).opacity(together.isOpen && spread ? 1 : 0) }
    }

    /// The web's count, 4 points outside the button's top right corner; none for 0.
    @ViewBuilder private func badge(_ count: Int) -> some View {
        if count > 0 { CountBadge(count).offset(x: 4, y: -4).allowsHitTesting(false) }
    }

    private func monthTitle(_ month: Int64) -> String {
        CasyCore.monthTitle(month, now: Native.now, lang)
    }

    private func goToday() {
        HomeTrips.shared.noReveal()
        withAnimation(.easeInOut(duration: 0.35)) { position = model.months.first?.id }
    }

    // MARK: Along the bottom

    /// The next thing for somebody new (#339, the web's GroupPill), as the vote pill.
    private func stepPill(_ step: HomeStep) -> some View {
        let (icon, words) =
            switch step {
            case .calendar: ("calendar-plus", CasyStrings.homeNudgeCalendar)
            case .newGroup: ("user-plus", CasyStrings.homeNudgeNewGroup)
            case .invite(_, let name): ("user-plus", CasyStrings.homeNudgeInvite(name))
            }
        return Button {
            if step == .calendar {
                model.rememberCalendarStep()
                model.press("connect", nil)
            } else {
                stepping = step
            }
        } label: {
            HStack(spacing: 8) {
                LucideIcon(icon, size: 20)
                Text(words).lineLimit(1)
                LucideIcon("chevron-right", size: 16)
            }
            .font(.casy(size: 15, weight: .semibold))
            .foregroundStyle(Theme.primary.color)
            .padding(.leading, 16)
            .padding(.trailing, 12)
            .frame(height: 44)
            .casyGlass()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home.step")
        .transition(.opacity)
    }

    /// HomeBar: max(safe area, 12) from the bottom, 16 at the sides, 12 between;
    /// Aftaler and Profil 48 round with a 24 icon, Planlæg 48 tall, 16 at its
    /// sides, a 20 icon 8 from 17 semibold. Over it HomePill (the vote pill):
    /// 12 above the bar, 44 tall, 16 left and 12 right, a 20 icon, 15 semibold,
    /// a 16 chevron, 8 between.
    private func bottom(safe: CGFloat) -> some View {
        VStack(spacing: 12) {
            if let ask = BlindModel.shared.unanswered, deck == nil {
                Button { model.press("blind", ask.day) } label: {
                    HStack(spacing: 8) {
                        // The day as on the month, knocking with it.
                        BlindDay(
                            mark: BlindMark(lines: ask.people?.count ?? 2, closed: false, knocks: true),
                            size: min(34, TextSize.scaled(26.7))
                        ) {
                            Text(verbatim: "\(localDate(ask.starts, appTimeZone).day)").foregroundStyle(Theme.foreground.color)
                        }
                        .accessibilityHidden(true)
                        Text(CasyStrings.blindPill(ask.dayWords)).lineLimit(1)
                        LucideIcon("chevron-right", size: 16)
                    }
                    .font(.casy(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.primary.color)
                    .padding(.leading, 10)
                    .padding(.trailing, 12)
                    .frame(height: 44)
                    .casyGlass()
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home.blind")
            }
            if let pill = model.pill, !votesAway, deck == nil, let first = waiting.first {
                Button { openVote(first, from: nil) } label: {
                    HStack(spacing: 8) {
                        LucideIcon("vote", size: 20)
                        Text(pill).lineLimit(1)
                        LucideIcon("chevron-right", size: 16)
                    }
                    .font(.casy(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.primary.color)
                    .padding(.leading, 16)
                    .padding(.trailing, 12)
                    .frame(height: 44)
                    .casyGlass()
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home.pill")
            } else if let step = model.step, settled, deck == nil, waiting.isEmpty, BlindModel.shared.unanswered == nil {
                stepPill(step)
            }
            HStack(spacing: 12) {
                round("calendar-check", label: CasyStrings.homeEvents, badge: model.badges.events, id: "home.events") {
                    model.press("events", nil)
                }
                Button { model.press("plan", nil) } label: {
                    HStack(spacing: 8) {
                        LucideIcon("calendar-search", size: 20)
                        Text(CasyStrings.homePlan).lineLimit(1)
                    }
                    .font(.casy(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.primary.color)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .casyGlass()
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home.plan")
                round("user", label: CasyStrings.homeProfile, badge: model.badges.profile, id: "home.profile") {
                    model.press("profile", nil)
                }
            }
        }
        .padding(.horizontal, 16)
        // The safe area is under it already; a phone without one keeps 12.
        .padding(.bottom, max(0, 12 - safe))
        // Gone while a vote is answered, its card where they were (HomeBar's `hidden`).
        .opacity(deck == nil && !together.laid ? 1 : 0)
        .allowsHitTesting(deck == nil && !together.isOpen)
        // Not only hidden: hidden alone, VoiceOver still found the buttons.
        .accessibilityElement(children: together.isOpen ? .ignore : .contain)
        .accessibilityHidden(together.isOpen)
        .animation(.easeOut(duration: 0.2), value: deck == nil && !together.laid)
    }

    private func round(
        _ icon: String, label: String, badge count: Int, id: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            LucideIcon(icon, size: 24)
                .foregroundStyle(Theme.primary.color)
                .frame(width: 48, height: 48)
                .casyGlass()
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) { badge(count) }
        .accessibilityLabel(label)
        .accessibilityValue(count > 0 ? CasyStrings.homeWaiting(count) : "")
        .accessibilityIdentifier(id)
    }
}

/// The months, each as two scroll targets, its short name and its weeks (ids
/// -month and month): opening on a month opens on its first week, the name
/// tucked under the header as on the web (monthScrollTop, MONTH_LABEL_PX).
private struct MonthList: View, Equatable {
    let months: [HomeMonth]
    let column: CGFloat
    let today: Int64
    let marks: [Int64: BlindMark]
    let lang: Lang
    let dark: Bool
    let color: (String) -> String
    /// The header's bottom edge on screen (global points).
    let headerBottom: CGFloat
    let pick: (Int64, CGRect?) -> Void
    /// A month's weeks reaching the header (true) or leaving it, or no longer drawn (false).
    let reach: (Int64, Bool) -> Void

    nonisolated static func == (a: MonthList, b: MonthList) -> Bool {
        a.months == b.months && a.column == b.column && a.today == b.today && a.marks == b.marks
            && a.lang == b.lang && a.dark == b.dark && a.headerBottom == b.headerBottom
    }

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(months.flatMap { [MonthRow(month: $0, label: true), MonthRow(month: $0, label: false)] }) { row in
                if row.label {
                    MonthLabel(
                        month: row.month.id, firstColumn: row.month.firstColumn, column: column, lang: lang,
                        headerBottom: headerBottom)
                } else {
                    MonthBlock(
                        month: row.month, column: column, today: today, marks: marks, lang: lang, dark: dark,
                        color: color, pick: pick
                    )
                    .equatable()
                    // Its short name (the 28 point row just above its weeks) at or past the header's
                    // bottom edge: the title's month, the instant MonthLabel goes by the same edge
                    // (#286). Only a crossing calls back, however fast it scrolls.
                    .modifier(Reaching(headerBottom: headerBottom) { reach(row.month.id, $0) })
                }
            }
        }
        .scrollTargetLayout()
    }
}

/// Tells when a month's weeks reach the header or leave it. A month scrolled away counts as
/// neither, and is told again as it comes back: the list may keep it meanwhile, and a crossing
/// it has already told is no change to SwiftUI, so the title stayed on the month before
/// (23 Dec 2026).
private struct Reaching: ViewModifier {
    let headerBottom: CGFloat
    let tell: (Bool) -> Void
    @State private var past = false

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: Bool.self) { [headerBottom] proxy in
                proxy.frame(in: .global).minY - 28 - headerBottom <= 0.5
            } action: { now in
                past = now
                tell(now)
            }
            .onAppear { if past { tell(true) } }
            .onDisappear { tell(false) }
    }
}

/// A row of the months' list: a month's short name, or its weeks.
private struct MonthRow: Identifiable {
    let month: HomeMonth
    let label: Bool
    var id: Int64 { label ? -month.id : month.id }
}

/// A month's short name ("Nov"), 17 bold, over the column of its first day,
/// in a 28 point row (MONTH_LABEL_PX). It is there until it goes under the
/// header, and gone the instant its top touches it, as the big title takes its
/// month (MonthList measures the same edge, #286): iOS 26's soft scroll edge only
/// softens what is under the header, and it showed through the weekdays (18 Nov
/// 2026); faded out by its own measure, it disagreed with the title (25 Nov).
private struct MonthLabel: View {
    let month: Int64
    let firstColumn: Int
    let column: CGFloat
    let lang: Lang
    let headerBottom: CGFloat

    var body: some View {
        Text(verbatim: capitalize(monthShortName(month, lang)).replacingOccurrences(of: ".", with: ""))
            .font(.casy(size: 17, weight: .bold))
            .foregroundStyle(Theme.foreground.color)
            .lineLimit(1)
            .frame(width: column)
            .offset(x: column * CGFloat(firstColumn))
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 28, alignment: .top)
            .visualEffect { [headerBottom] content, proxy in
                // There while its top is below the header, gone the instant it touches it and
                // the big title takes its month (MonthList, by the same edge), never fading:
                // gone by its row's bottom, the name slid over the weekdays first (#286).
                let below = proxy.frame(in: .global).minY - headerBottom
                return content.opacity(below > 0.5 ? 1 : 0)
            }
            .accessibilityHidden(true)
    }
}

// MARK: - A month

/// One month's weeks (its short name is a row of its own, `MonthLabel`).
private struct MonthBlock: View, Equatable {
    let month: HomeMonth
    let column: CGFloat
    let today: Int64
    let marks: [Int64: BlindMark]
    let lang: Lang
    let dark: Bool
    let color: (String) -> String
    let pick: (Int64, CGRect?) -> Void

    nonisolated static func == (a: MonthBlock, b: MonthBlock) -> Bool {
        a.month == b.month && a.column == b.column && a.today == b.today && a.marks == b.marks
            && a.lang == b.lang && a.dark == b.dark
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(month.weeks) { week in
                WeekRow(
                    month: month.id, week: week, column: column, today: today, marks: marks, lang: lang,
                    dark: dark, color: color, pick: pick)
                    // Found by the first day that works for everyone (#308).
                    .id(HomeFrames.key(month.id, week.id))
            }
        }
        .id(month.id)
    }
}

/// One week: the numbers, the items under them, and a tap on any day.
private struct WeekRow: View {
    let month: Int64
    let week: HomeWeek
    let column: CGFloat
    let today: Int64
    let marks: [Int64: BlindMark]
    let lang: Lang
    let dark: Bool
    let color: (String) -> String
    let pick: (Int64, CGRect?) -> Void

    private var first: Int { week.days.firstIndex(where: \.inMonth) ?? 0 }
    private var last: Int { week.days.lastIndex(where: \.inMonth) ?? 6 }

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Theme.border.color.opacity(0.7)).frame(height: 1)
                .frame(maxWidth: .infinity)
            ZStack(alignment: .topLeading) {
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        ForEach(Array(week.days.enumerated()), id: \.offset) { c, day in
                            number(day, c)
                        }
                    }
                    .frame(height: 40)
                    // Your items; everyone's hours in their place while the pile is on the month (#288).
                    TogetherWeek(days: week.days, column: column, today: today, dark: dark) {
                        ForEach(Array(week.layout.placed.enumerated()), id: \.offset) { _, p in
                            if p.item.grow == true {
                                GuessBar(longest: p, days: week.days.map(\.date)) { now, fades in bar(now, of: p, fades: fades) }
                            } else {
                                bar(p)
                            }
                        }
                        ForEach(0..<7, id: \.self) { c in
                            if week.layout.hidden[c] > 0 && week.days[c].inMonth {
                                Text(verbatim: "+\(week.layout.hidden[c])")
                                    .font(.casy(size: 10))
                                    .foregroundStyle(Theme.mutedForeground.color)
                                    .frame(width: column)
                                    .offset(x: column * CGFloat(c), y: CGFloat(monthLanes) * monthLanePoints)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .frame(height: CGFloat(monthLanes) * monthLanePoints + monthMorePoints, alignment: .topLeading)
                    .clipped()
                    .accessibilityHidden(true)
                }
                Text(verbatim: "\(week.number)")
                    .font(.casy(size: 10).monospacedDigit())
                    .foregroundStyle(Theme.mutedForeground.color)
                    .padding(.leading, 4)
                    .padding(.top, 2)
                    .accessibilityHidden(true)
                // A tap anywhere on a day opens it.
                HStack(spacing: 0) {
                    ForEach(Array(week.days.enumerated()), id: \.offset) { _, day in
                        if day.inMonth {
                            Button { pick(day.date, HomeFrames.shared.cell(of: day.date)) } label: {
                                Color.clear.contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(
                                togetherDayWords(day.date).map { "\(dayLabel(day.date, lang)), \($0)" }
                                    ?? (marks[day.date] != nil
                                        ? "\(dayLabel(day.date, lang)), \(CasyStrings.blindTitle)" : dayLabel(day.date, lang)))
                            .accessibilityIdentifier("day.\(dayKey(day.date, appTimeZone))")
                        } else {
                            Color.clear.accessibilityHidden(true)
                        }
                    }
                }
                TogetherAgreedTaps(days: week.days, column: column)
            }
        }
        // Where it is, for the day view to zoom out of and back into (not observed: no redraw).
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
            HomeFrames.shared.rows[HomeFrames.key(month, week.id)] = (frame, column)
        }
        .onDisappear { HomeFrames.shared.rows[HomeFrames.key(month, week.id)] = nil }
    }

    @ViewBuilder private func number(_ day: MonthDay, _ c: Int) -> some View {
        ZStack {
            if day.inMonth {
                let isToday = day.date == today
                let number = Text(verbatim: "\(day.dayOfMonth)")
                    .font(.casy(size: 18, weight: isToday ? .semibold : .regular))
                    .foregroundStyle(
                        isToday ? .white : c >= 5 ? Theme.mutedForeground.color : Theme.foreground.color)
                // A blind date's ring; today keeps its own circle.
                if let mark = marks[day.date], !isToday, !TogetherModel.shared.laid {
                    BlindDay(mark: mark, size: min(40, TextSize.scaled(32))) { number }
                } else {
                    number
                        .frame(width: 32, height: 32)
                        .background(isToday ? Theme.cta.color : .clear, in: Circle())
                }
            }
        }
        .frame(width: column, height: 40)
    }

    /// An item as a tinted chip, or a bar across days, cut at the month's own days. A guess
    /// (`of`: its longest) is given as it is now, nil in a week it doesn't reach, and
    /// `fades` out where it ends when nobody knows when that is.
    @ViewBuilder private func bar(_ now: PlacedItem?, of longest: PlacedItem? = nil, fades: Bool = false) -> some View {
        let p = now ?? longest
        if let p, max(p.from, first) <= min(p.to, last) {
            let from = max(p.from, first)
            let to = min(p.to, last)
            let before = p.continuesBefore || from > p.from
            let after = p.continuesAfter || to < p.to
            // Out of reach: no width, at the edge it comes in from.
            let backwards = p.continuesAfter && !p.continuesBefore
            let left = column * CGFloat(now == nil && backwards ? to + 1 : from) + (before ? 0 : 2)
            let width = now == nil ? 0 : column * CGFloat(to - from + 1) - (before ? 0 : 2) - (after ? 0 : 2)
            let shape = UnevenRoundedRectangle(
                topLeadingRadius: before ? 0 : 4, bottomLeadingRadius: before ? 0 : 4,
                bottomTrailingRadius: after ? 0 : 4, topTrailingRadius: after ? 0 : 4)
            let pencil = p.item.pencil == true
            let rgb = color(p.item.calendarId)
            // The web's chip: 11 semibold on a 16 point line, 4 at the sides; the
            // pencil's 1 point dashed border is inside the box, as CSS draws it,
            // so its words have a point less room each side and sit a point lower.
            Text(verbatim: p.item.label)
                .font(.casy(size: 11, weight: .semibold))
                .lineLimit(1)
                .frame(height: 16)
                .padding(.horizontal, pencil ? 5 : 4)
                .padding(.top, pencil ? 1 : 0)
                .frame(width: max(0, width), height: monthLanePoints - 3, alignment: .topLeading)
                .foregroundStyle(pencil ? Theme.primary.color : Color(rgb: CasyCore.shade(rgb, dark: dark)))
                .background {
                    if pencil {
                        shape.fill(Theme.primary.color.opacity(0.1))
                            .overlay(shape.strokeBorder(Theme.primary.color, style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
                            .mask {
                                let end = Color.black.opacity(fades ? 0 : 1)
                                LinearGradient(
                                    stops: [
                                        .init(color: longest?.item.fadesAtStart == true ? end : .black, location: 0),
                                        .init(color: .black, location: 0.4), .init(color: .black, location: 0.6),
                                        .init(color: longest?.item.fadesAtStart == true ? .black : end, location: 1),
                                    ], startPoint: .leading, endPoint: .trailing)
                            }
                    } else {
                        shape.fill(Color(rgb: CasyCore.tint(rgb, dark: dark)))
                            .overlay { if p.item.maybe == true { PerhapsStripes.onBar(rgb).clipShape(shape) } }
                    }
                }
                .overlay {
                    if p.item.pulse == true { Pulse(shape: shape) }
                }
                .opacity(longest != nil && now == nil ? 0 : 1)
                .offset(x: left, y: CGFloat(p.lane) * monthLanePoints)
                // A guess Casy is making glides to its next length (the web's 700 ms ease-out).
                .animation(longest == nil ? nil : .easeOut(duration: 0.7), value: [left, width, fades ? 1 : 0])
        }
    }
}

/// A question's bar in one week, as long as the trip is guessed to be just now: it alone is
/// drawn anew as the guess moves on, never the month (#316). At rest it is at its longest and
/// fades out where it ends, as nobody knows when that is.
private struct GuessBar<Bar: View>: View {
    let longest: PlacedItem
    let days: [Int64]
    @ViewBuilder let bar: (_ now: PlacedItem?, _ fades: Bool) -> Bar

    var body: some View {
        let endsHere = longest.item.fadesAtStart ? !longest.continuesBefore : !longest.continuesAfter
        bar(now, !HomeTrips.shared.glowing && endsHere)
    }

    /// The guess in this week, in the lane kept for its longest; nil when it doesn't reach it.
    private var now: PlacedItem? {
        let guess = HomeTrips.shared.guess(longest.item)
        var placed = layoutWeek([guess], days: days, weekEnd: addDays(days[6], 1, appTimeZone), lanes: 1).placed.first
        placed?.lane = longest.lane
        return placed
    }
}

extension MonthItem {
    /// A trip asked about by when it began ("Ud til London?"): the guess grows backwards.
    @MainActor fileprivate var fadesAtStart: Bool { HomeTrips.shared.growsBackwards(self) }
}

/// A trip Casy is asking about glows softly, fading in and out, for as long as `HomeTrips` says.
private struct Pulse<S: Shape>: View {
    let shape: S
    @State private var on = false

    var body: some View {
        let glowing = HomeTrips.shared.glowing
        shape.stroke(Theme.primary.color, lineWidth: 2)
            .opacity(on ? 0.9 : glowing ? 0.15 : 0)
            .animation(
                glowing ? .easeInOut(duration: 1.1).repeatForever(autoreverses: true) : .easeOut(duration: 0.6), value: on)
            .onChange(of: glowing, initial: true) { _, glowing in on = glowing }
    }
}

/// Where each week row of the month is on screen, kept outside SwiftUI's
/// state so that scrolling redraws nothing: the day view reads it as it zooms.
final class HomeFrames {
    @MainActor static let shared = HomeFrames()
    var rows: [String: (frame: CGRect, column: CGFloat)] = [:]

    /// Where the shared calendar's paper starts (#288), in the screen's coordinates.
    @MainActor var paperTop: CGFloat = 0

    static func key(_ month: Int64, _ week: Int64) -> String { "\(month):\(week)" }

    /// The weeks drawn now, for a calendar thrown onto them (#288).
    @MainActor func weeks() -> [(month: Int64, id: Int64, frame: CGRect, column: CGFloat)] {
        rows.compactMap { key, row in
            let ids = key.split(separator: ":").compactMap { Int64($0) }
            return ids.count == 2 ? (ids[0], ids[1], row.frame, row.column) : nil
        }
    }

    /// A day's cell, in the screen's coordinates, if it is drawn and in sight.
    @MainActor func cell(of day: Int64) -> CGRect? {
        let dow = localDate(day, appTimeZone).dow
        let monday = addDays(day, -((dow + 6) % 7), appTimeZone)
        guard let row = rows[Self.key(startOfMonth(day, appTimeZone), monday)] else { return nil }
        let c = CGFloat((dow + 6) % 7)
        let rect = CGRect(x: row.frame.minX + row.column * c, y: row.frame.minY, width: row.column, height: row.frame.height)
        return rect.minY > 0 && rect.maxY < UIScreen.main.bounds.height ? rect : nil
    }

    /// A day's week, if it is drawn, in sight or not, and what the list scrolls to it by.
    @MainActor func week(of day: Int64) -> (key: String, frame: CGRect)? {
        let monday = addDays(day, -((localDate(day, appTimeZone).dow + 6) % 7), appTimeZone)
        let key = Self.key(startOfMonth(day, appTimeZone), monday)
        return rows[key].map { (key, $0.frame) }
    }
}

private extension CGFloat {
    /// Nil until measured, so a piece is drawn at its own size meanwhile.
    var nonZero: CGFloat? { self > 0 ? self : nil }
}
