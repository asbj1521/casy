import CasyAPI
import CasyCore
import CasyUI
import Foundation
import UIKit

/// Planning an event for a group, natively (#282): the web's usePlanning for
/// what the Planlæg sheet needs: which group, what it is called, what and
/// when (`settings`), who it is for, the extras sent with the dates, and
/// the first date everyone can make, searched from the group's busy times.
/// One for the launch: the plan stays as it was left (as the web's
/// pageMemory), forgotten after PLAN_FORGET and when the person changes.
@MainActor @Observable
final class PlanModel {
    static let shared = PlanModel()

    /// How long a plan left alone is remembered, as the web's PLAN_FORGET_MS.
    static let forgetAfter: TimeInterval = 10 * 60
    /// The titles' length (MAX_NAME_LENGTH) and what a description for the AI may hold.
    static let maxName = 60
    static let maxDescription = 500

    /// The plan's group's home zone (#94): its dates are found and shown in it.
    var zone: String { activeGroup?.timeZone ?? appTimeZone }

    // MARK: What is planned

    var name = "" {
        didSet {
            guard name != oldValue else { return }
            planChanged()
            if !composing { fitSetup() }
        }
    }
    var extras = EventExtras.defaults { didSet { if extras != oldValue { planChanged() } } }
    var settings: SchedulerSettings = PlanModel.randomSettings()
    /// Who each group's event is for, per group: members differ (#89).
    private(set) var peopleChoices: [String: PeopleChoice] = [:]
    private(set) var steps = AnswerSteps.restart()
    private(set) var selectedGroupId: String?
    /// The starred day Planlæg was begun from (#171, #243), said at the top
    /// while its day is still the one planned (`shownPrime`).
    private(set) var prime: PrimeDate?
    /// A vote searched again (#240), for as long as this plan is open: its
    /// answers count in the search, and sending gives it the dates.
    private(set) var again: AgainStart?
    /// The plan as it was before a vote was searched again, put back after.
    private var beforeAgain: (snapshot: Snapshot, group: String?, people: [String: PeopleChoice])?

    // MARK: What it is planned from

    private(set) var groups: [CasyAPI.Group]?
    private(set) var groupsFailed = false
    /// Friends to plan with one by one (#285); nil until read.
    private(set) var friends: [Friend]?
    /// Asking for the friends' group (#285), and why it failed.
    private(set) var planningWith = false
    private(set) var planWithFailure: String?

    /// The groups to pick from: never a plan with friends (#285).
    var visibleGroups: [CasyAPI.Group] { (groups ?? []).filter { !$0.isHidden } }
    private(set) var busy: GroupBusy?
    private(set) var busyFailed = false
    private(set) var busyLoading = false
    private var busyFor: String?
    /// The plan the busy times were read for, when someone's rule asks what is planned (#295).
    private var busyPlan: SentPlan?
    /// A rule was saved since they were read.
    private var busyStale = false
    private var rereadTask: Task<Void, Never>?
    private var busyTask: Task<Void, Never>?
    private var closedAt: Date?

    /// The answer on screen: the first date for the step, nil while the
    /// group's calendars load or when nothing fits.
    private(set) var found: MultiDayResult?
    private var searchTask: Task<Void, Never>?
    /// Each "at least N" with its first date (#259), nil until the calendars are read.
    private(set) var counts: [CountOption]?
    private var countsTask: Task<Void, Never>?
    /// The group the person last planned for, kept on the phone as the web does (lastGroupKey).
    private static let lastGroupKey = "casy-last-group"

    // MARK: Groups

    func reset() {
        prime = nil
        again = nil
        beforeAgain = nil
        name = ""
        extras = .defaults
        repeatClash = nil
        repeatRule = .weekly
        repeatAtLeast = nil
        settings = Self.randomSettings()
        peopleChoices = [:]
        steps = .restart()
        selectedGroupId = nil
        setups = nil
        nudges = []
        nudged = nil
        filling = PlanFilling()
        groups = nil
        groupsFailed = false
        friends = nil
        planWithFailure = nil
        fillTask?.cancel()
        fill = nil
        questions = []
        aiFailure = nil
        busyTask?.cancel()
        busy = nil
        busyFor = nil
        busyPlan = nil
        rereadTask?.cancel()
        searchTask?.cancel()
        countsTask?.cancel()
        counts = nil
        found = nil
    }

    /// Your rules changed, so the calendars as read before no longer hold: they are read
    /// again when Planlæg opens or its dates are found. Without it a new rule did
    /// nothing until the app started anew.
    func rulesChanged() { busyStale = true }

    /// Begun from a starred day (the web's PlanStart with `prime`): its group,
    /// a fresh plan with the day's settings over it.
    func begin(prime: PrimeDate) {
        fillTask?.cancel()
        fill = nil
        questions = []
        aiFailure = nil
        name = ""
        extras = .defaults
        settings = primeDatePlan(prime, zone, onto: Self.randomSettings())
        // The starred day is when; how long and where a rule may still say.
        filling = PlanFilling(yours: [.days, .starts])
        peopleChoices = [:]
        extraTimes = []
        steps = .restart()
        selectedGroupId = prime.groupId
        self.prime = prime
        nudged = nil
        closedAt = nil
        fitSetup()
    }

    /// Begun from the notification of a rule that finds a day (#299): its group and
    /// that day, with what else the rule says of the plan filled in. A day that has
    /// been is no day, so then the whole search is open.
    func begin(nudge group: String, day: String?) {
        endAgain()
        fillTask?.cancel()
        fill = nil
        questions = []
        aiFailure = nil
        name = ""
        extras = .defaults
        selectedGroupId = group
        let base = Self.randomSettings()
        let onDay = day.flatMap { nudgeDayPlan($0, now: Native.now, zone, onto: base) }
        settings = onDay ?? base
        filling = PlanFilling(yours: onDay == nil ? [] : [.days])
        peopleChoices = [:]
        extraTimes = []
        steps = .restart()
        prime = nil
        nudged = group
        closedAt = nil
        fitSetup()
    }

    /// Opened from the pill: no starred day said, the plan as it was left
    /// (a vote searched again leaves it as it was before).
    func forgetStart() {
        prime = nil
        endAgain()
    }

    /// A vote searched again (#240, the web's useSearchAgain `planFor`): its
    /// own plan, every month from today, for those it was for and the members
    /// `add`ed, its answers counted. The plan as it was is put back after.
    func begin(again event: SuggestedEvent, add: [String], group: CasyAPI.Group) {
        if again == nil { beforeAgain = (snapshot, selectedGroupId, peopleChoices) }
        fillTask?.cancel()
        fill = nil
        questions = []
        aiFailure = nil
        let invited = event.invitees.map(\.profileId)
        let everyone = Array(Set(invited + add))
        let plan = planFromVote(
            event.settings, invited: everyone, group: group.members.map(\.profileId), onto: Self.randomSettings())
        name = event.title
        settings = plan.sched
        filling = .off
        extras = .defaults
        extras.place = event.place ?? ""
        extras.note = event.note ?? ""
        extras.dateCount = min(5, max(2, event.candidates.count))
        extraTimes = []
        peopleChoices = [group.id: plan.people]
        selectedGroupId = group.id
        if !(groups?.contains { $0.id == group.id } ?? false) { groups = (groups ?? []) + [group] }
        prime = nil
        again = AgainStart(eventId: event.id, add: add, before: invited, dates: event.candidates)
        steps = .restart()
        closedAt = nil
    }

    /// Done searching a vote again: the plan as it was before.
    func endAgain() {
        guard again != nil else { return }
        again = nil
        if let before = beforeAgain {
            restore(before.snapshot)
            selectedGroupId = before.group
            peopleChoices = before.people
        }
        beforeAgain = nil
        restart()
    }

    /// The starred day, while it is the day being planned.
    var shownPrime: PrimeDate? {
        guard let prime, let from = settings.period?.from, parseInstant(from) == prime.day else { return nil }
        return prime
    }

    /// The day a rule found (#299), while it is the day being planned.
    var foundDay: Int64? {
        guard nudged != nil, nudged == activeGroup?.id, let period = settings.period, period.days == true,
            period.from == period.to
        else { return nil }
        return parseInstant(period.from)
    }

    /// "Nulstil planen": a fresh plan for the same group (the web's reset, #189).
    func startOver() {
        fillTask?.cancel()
        fill = nil
        questions = []
        aiFailure = nil
        name = ""
        extras = .defaults
        settings = Self.randomSettings()
        peopleChoices = [:]
        extraTimes = []
        filling = PlanFilling()
        nudged = nil
        fitSetup()
        restart()
    }

    /// Opened: a plan left long ago starts over; groups and calendars are read again.
    func open() async {
        if let closedAt, Date().timeIntervalSince(closedAt) > Self.forgetAfter {
            name = ""
            extras = .defaults
            settings = Self.randomSettings()
            filling = PlanFilling()
            nudged = nil
            peopleChoices = [:]
            steps = .restart()
            selectedGroupId = nil
        }
        closedAt = nil
        planning = true
        Task { await readSetups() }
        await loadGroups()
        freshen()
    }

    func closed() {
        closedAt = Date()
        planning = false
        freshTask?.cancel()
    }

    func loadGroups() async {
        // Opened again: the groups and friends as last read, at once, so the
        // sheet is whole from the first frame; the server's answer follows.
        if groups == nil, let kept = PhoneKept.read("groups", as: [CasyAPI.Group].self) { groups = kept }
        if friends == nil, let kept = PhoneKept.read("friends", as: [Friend].self) { friends = kept }
        fitSetup()
        guard let api = await Native.api() else { return }
        let reader = PhoneKept.userId
        async let friendsRead = try? api.friends()
        do {
            var read = try await api.groups(errorMessage: CasyStrings.groupsLoadFailed)
            // Signed out meanwhile: not the next person's (#312).
            guard PhoneKept.userId == reader else { return }
            // The plan with friends may have been made while this was on its way.
            if let mine = groups?.first(where: { $0.id == selectedGroupId && $0.isHidden }), !read.contains(where: { $0.id == mine.id }) {
                read.append(mine)
            }
            groups = read
            groupsFailed = false
            PhoneKept.write("groups", read)
            fitSetup()
        } catch {
            if groups == nil { groupsFailed = true }
        }
        if let read = await friendsRead, PhoneKept.userId == reader { friendsNow(read) }
        await loadBusy()
    }

    /// The group on screen: the one picked, else the one last planned for, else the first.
    var activeGroup: CasyAPI.Group? {
        guard let groups, !groups.isEmpty else { return nil }
        let remembered = UserDefaults.standard.string(forKey: Self.lastGroupKey)
        return groups.first { $0.id == (selectedGroupId ?? remembered) } ?? visibleGroups.first ?? groups[0]
    }

    /// The friends' names while their group is being made (#285): the row
    /// says them at once, the sheet having closed already.
    private(set) var pendingNames: String?

    /// Plans for exactly you and these friends (#285): their hidden group,
    /// made the first time, then picked like any group. `names` are shown
    /// meanwhile: the first time takes a moment (the group is made).
    func planWith(_ profileIds: [String], names: String? = nil) async -> Bool {
        guard !profileIds.isEmpty else { return false }
        // Said before anything is waited for, so the sheet shows it at once.
        planningWith = true
        pendingNames = names
        planWithFailure = nil
        defer {
            planningWith = false
            pendingNames = nil
        }
        guard let api = await Native.api() else { return false }
        do {
            let answer = try await api.planWith(profileIds, errorMessage: CasyStrings.planWithFailed)
            groups = answer.groups
            if let group = answer.groups.first(where: { $0.id == answer.groupId }) { select(group) }
            return true
        } catch {
            planWithFailure = error.localizedDescription
            return false
        }
    }

    func select(_ group: CasyAPI.Group) {
        selectedGroupId = group.id
        UserDefaults.standard.set(group.id, forKey: Self.lastGroupKey)
        fitSetup()
        restart()
        Task {
            await loadBusy()
            freshen()
        }
    }

    // MARK: Sharing calendars (#306)

    /// Your friends as read now; one who shares since has their time read.
    func friendsNow(_ now: [Friend]) {
        let sharing = { (friends: [Friend]?) in Set((friends ?? []).filter { $0.share == .on }.map(\.profileId)) }
        let changed = friends != nil && sharing(friends) != sharing(now)
        friends = now
        PhoneKept.write("friends", now)
        guard changed, activeGroup?.isHidden == true else { return }
        busyStale = true
        Task { await loadBusy() }
    }

    /// Whether a friend's time can't be known: no group in common, and no calendars shared.
    func isUnknown(_ profileId: String) -> Bool {
        friends?.first { $0.profileId == profileId }?.share != .on
            && !visibleGroups.contains { $0.members.contains { $0.profileId == profileId } }
    }

    /// Those the plan is for whose time isn't known, as they don't share calendars with
    /// you: as the server says, or worked out here until it has.
    var unknown: [GroupMember] {
        guard let group = activeGroup, group.isHidden, friends != nil else { return [] }
        let known = busyFor == group.id && !busyStale ? busy : nil
        return group.members.filter { m in
            !m.isYou && (known.map { ($0.notShared ?? []).contains(m.profileId) } ?? isUnknown(m.profileId))
        }
    }

    /// Those of them who can be asked: friends not asked yet, or who are asking you.
    var friendsToAsk: [Friend] {
        let ids = Set(unknown.map(\.profileId))
        return (friends ?? []).filter { ids.contains($0.profileId) && $0.share != .asked && $0.share != .on }
    }

    var askedToShare: Bool {
        let ids = Set(unknown.map(\.profileId))
        return (friends ?? []).contains { ids.contains($0.profileId) && $0.share == .asked }
    }

    var members: [String] { activeGroup?.members.map(\.profileId) ?? [] }
    var you: String? { activeGroup?.members.first(where: \.isYou)?.profileId }

    // MARK: Who it is for

    var peopleChoice: PeopleChoice {
        activeGroup.flatMap { peopleChoices[$0.id] } ?? PeopleChoice()
    }

    func updatePeople(_ choice: PeopleChoice) {
        guard let id = activeGroup?.id else { return }
        peopleChoices[id] = choice
        // Like any other setting: back to the first date for the new rules.
        restart()
    }

    // MARK: What is searched

    /// What is searched, as the sheet's settings and the people choice make it.
    var search: EventSettings {
        var search = settingsToSearch(settings, people: peopleFromChoice(members, peopleChoice, meeting: !settings.multiDay))
        if !settings.multiDay, again == nil, let repeatClash {
            search.repeat = RepeatSettings(repeatRuleSearched, clash: repeatClash, atLeast: repeatAtLeast.map { _ in cancelBelow })
        }
        if zone != appTimeZone { search.timeZone = zone }
        return search
    }

    /// Repeating (#94), and what a time someone can't make does; nil = once.
    var repeatClash: RepeatSettings.Clash? {
        didSet { if repeatClash != oldValue { restart() } }
    }

    /// How often, while `repeatClash` says it repeats: every day, week, month
    /// or year, or every few. A daily one keeps to the Dage row's days
    /// (`repeatRuleSearched`): Man-Fre is "hverdage".
    var repeatRule: RepeatRule = .weekly {
        didSet { if repeatRule != oldValue { restart() } }
    }

    var repeatRuleSearched: RepeatRule {
        guard repeatRule.every == .day else { return repeatRule }
        return RepeatRule(.day, interval: repeatRule.interval, days: settings.dows)
    }

    /// With "Aflys, hvis for få kan": how many must be able for a week to go
    /// ahead, as picked; nil = as many as must be able to find the date.
    /// The dates found are the same either way, so nothing is searched again.
    var repeatAtLeast: Int?

    /// "Hvad skal I" is being written in the bar on the keyboard (PlanComposer).
    var composing = false {
        didSet {
            guard !composing, oldValue else { return }
            planChanged()
            fitSetup()
        }
    }

    /// The week's "too few" line as it stands: what was picked, else the
    /// vote's own count, never more than those coming.
    var cancelBelow: Int {
        let of = requiredCount(members, peopleChoice)
        return max(1, min(repeatAtLeast ?? peopleChoice.atLeast ?? of, of))
    }

    /// The months to search, else the whole year from today.
    var searchWindow: (start: String, end: String) {
        let limit = searchWindowFrom(Native.now)
        return periodWindow(settings.period, today: isoString(startOfDay(Native.now, zone)), limitEnd: limit.end, zone)
    }

    private func searchWindowFrom(_ now: Int64) -> (start: String, end: String) {
        CasyCore.searchWindow(now: now, zone)
    }

    /// Every searched member, with Christmas and New Year blocked: nil while the calendars load.
    var people: GroupPeople? {
        guard let group = activeGroup, let busy else { return nil }
        var people = participantsFromGroup(group, busy, markYou: { $0 }, now: Native.now, zone)
        // Searched again (#240): everyone's answers to the vote's dates count.
        if let again { people.participants = withAnswers(people.participants, again.dates) }
        return people
    }

    // MARK: Changing it

    /// A setting changed, by hand or by the AI: back to the first date. A
    /// genvej's other times go once the time is changed by hand.
    func update(_ change: (inout SchedulerSettings) -> Void) {
        let before = settings
        change(&settings)
        if timeOf(settings) != timeOf(before) { extraTimes = [] }
        filling.take(PlanFilling.changed(before, settings))
        // A trip has no hours to fill in, a meeting has.
        if settings.multiDay != before.multiDay { fitSetup() }
        restart()
        freshen()
    }

    // MARK: What your rules fill in (#299)

    /// Your rules that fill in a plan; nil until read.
    private var setups: [SetupRule]?
    /// Those that find a day; what else they say goes only for the plan their notification began.
    private var nudges: [SetupRule] = []
    /// The group of that plan.
    private var nudged: String?
    /// What a rule has filled in, what is yours, and what you took back.
    private(set) var filling = PlanFilling()
    /// The rows it has just filled in, lit a moment.
    private(set) var justFilled: Set<PlanPart> = []

    /// Read as Planlæg opens: the ones kept on the phone at once, then as they are.
    private func readSetups() async {
        if setups == nil, let kept = PhoneKept.read("setups", as: [BuiltRule].self) { setupsRead(kept) }
        guard let said = try? await Native.api()?.builtRules() else { return }
        setupsRead(said.map(\.rule))
    }

    func setupsRead(_ rules: [BuiltRule]) {
        let mine = rules.filter(\.isAboutPlans)
        PhoneKept.write("setups", mine)
        let read = mine.filter { $0.effect == "set" }.compactMap(SetupRule.init)
        let days = mine.filter { $0.effect == "nudge" }.compactMap(SetupRule.init)
        guard read != setups || days != nudges else { return }
        setups = read
        nudges = days
        fitSetup()
    }

    /// The plan as your rules have it, where you haven't set it yourself.
    private func fitSetup() {
        var (new, place, now) = (settings, extras.place, filling)
        let group = activeGroup?.id
        let first = group != nil && group == nudged ? nudges : []
        let found = planSetup(first + (setups ?? []), group: group, name: name)
        now.fit(found, &new, place: &place)
        take(now, new, place)
    }

    /// Fortryd: the plan as it was before the rule.
    func undoSetup() {
        var (new, place, now) = (settings, extras.place, filling)
        now.undo(&new, place: &place)
        take(now, new, place)
    }

    private func take(_ now: PlanFilling, _ new: SchedulerSettings, _ place: String) {
        let fresh = now.filled.subtracting(filling.filled)
        if now != filling { filling = now }
        if place != extras.place { extras.place = place }
        guard new != settings else { return }
        settings = new
        restart()
        guard !fresh.isEmpty, fill == nil else { return }
        justFilled = fresh
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            justFilled = []
        }
    }

    // MARK: Genveje (#175)

    /// A genvej's other times, searched beside the plan's own until a time is changed by hand.
    private(set) var extraTimes: [ShortcutTime] = []

    /// Those times as searches; none for a trip, whose days are whole.
    var extraSearches: [EventSettings] {
        guard !settings.multiDay else { return [] }
        return extraTimes.map { time in
            var s = settings
            s.startHour = time.startHour
            s.startWindow = time.startWindow
            s.anyTime = time.anyTime
            s.durationMinutes = time.durationMinutes
            return settingsToSearch(s, people: peopleFromChoice(members, peopleChoice, meeting: true))
        }
    }

    /// A genvej as the plan: its name, settings (no months: it runs from today), extras and times.
    func load(_ shortcut: Shortcut) {
        let s = shortcut.plan.settings
        name = shortcut.name
        settings = SchedulerSettings(
            multiDay: s.multiDay, startHour: s.startHour, durationMinutes: s.durationMinutes, dows: s.dows,
            anyTime: s.anyTime, startWindow: s.startWindow, days: s.days, startDow: s.startDow, period: nil)
        extras = shortcut.plan.extras
        filling = .off
        extraTimes = Array(shortcut.plan.times.dropFirst())
        restart()
    }

    /// One of the editor's times as the plan's own, the others kept as they are.
    func showTime(_ time: ShortcutTime) {
        settings.startHour = time.startHour
        settings.startWindow = time.startWindow
        settings.anyTime = time.anyTime
        settings.durationMinutes = time.durationMinutes
        restart()
    }

    /// The plan as it stands, to put back if a genvej looked at isn't run.
    struct Snapshot {
        let name: String
        let settings: SchedulerSettings
        let extras: EventExtras
        let extraTimes: [ShortcutTime]
        let filling: PlanFilling
    }

    var snapshot: Snapshot { 
        Snapshot(name: name, settings: settings, extras: extras, extraTimes: extraTimes, filling: filling)
    }

    func restore(_ s: Snapshot) {
        // As it was, whatever its name would fill in now.
        filling = .off
        name = s.name
        settings = s.settings
        extras = s.extras
        extraTimes = s.extraTimes
        filling = s.filling
        restart()
    }

    func restart() {
        steps = .restart()
        research()
    }

    func jump(to from: String, day: Bool = false) {
        steps = steps.jump(from, day: day)
        research()
    }

    /// Your sign-off on the time off the date on screen costs you.
    func acceptOwnTimeOff() {
        guard let start = found?.slot?.start else { return }
        steps = steps.accept(start)
    }

    /// The answer once the search under way has finished.
    func waitForSearch() async -> MultiDayResult? {
        await settleFresh()
        // The dates sent are found for the plan as it is now, not as it was a moment ago.
        rereadTask?.cancel()
        if busyStale { await loadBusy() }
        // Still being read: the dates wait for them, rather than for ever.
        await busyTask?.value
        await rereadBusy()
        await searchTask?.value
        return found
    }

    /// A way to widen the search picked (#135): only what it changes.
    func apply(_ option: WidenOption) {
        if let people = option.people {
            updatePeople(people)
        } else {
            update { $0 = option.settings }
        }
    }

    /// The ways to widen a search that found nothing, each with its first date.
    func widenings() async -> [WidenOption] {
        guard let people, !people.participants.isEmpty else { return [] }
        let input = WidenInput(
            participants: people.participants, settings: settings, members: members, choice: peopleChoice,
            today: isoString(startOfDay(Native.now, zone)), limitEnd: searchWindowFrom(Native.now).end,
            timeZone: zone, now: Native.now)
        return await Task.detached(priority: .userInitiated) { widenOptions(input) }.value
    }

    /// What the event is called when sent: the name, or the matching type's English name.
    var sentTitle: String {
        let typed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxName))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !typed.isEmpty { return typed }
        let stored = [
            "evening": "Evening", "lunch": "Lunch", "dinner": "Dinner", "gaming": "Gaming", "nightout": "Night out",
            "weekend": "Weekend trip", "vacation": "Vacation", "meeting": "Hangout",
        ]
        return stored[fallbackTitleId(search)] ?? "Hangout"
    }

    func stepBack() {
        steps = steps.back()
        research()
    }

    // MARK: Reading the calendars

    func loadBusy() async {
        guard let group = activeGroup, let api = await Native.api() else { return }
        if busyFor == group.id, busy != nil, !busyStale {
            research()
            return
        }
        busyTask?.cancel()
        busyFor = group.id
        busyStale = false
        busyLoading = true
        busyFailed = false
        let window = CasyCore.searchWindow(now: Native.now, zone)
        let plan = sentPlan
        rereadTask?.cancel()
        busyTask = Task {
            defer { busyLoading = false }
            do {
                let data = try await api.groupBusy(
                    group.id, from: window.start, to: window.end, plan: plan, maybe: true,
                    errorMessage: CasyStrings.loadGroupCalendarsFailed)
                guard !Task.isCancelled, busyFor == group.id else { return }
                busy = data
                busyPlan = plan
                research()
            } catch {
                guard !Task.isCancelled else { return }
                busy = nil
                busyFailed = true
                found = nil
            }
        }
        await busyTask?.value
    }

    // MARK: Fresh calendars (#85, #309)

    /// The sheet is open: only then are anyone's calendars asked for, never as it is made ready.
    private var planning = false
    private var freshened: [String: Date] = [:]
    private var freshTask: Task<Void, Never>?
    /// The server hasn't answered yet: worth a moment's wait before the dates are found.
    private var freshComing = false
    private var freshRun = 0
    private static let freshEvery: TimeInterval = 60
    private static let freshWait: Duration = .seconds(2)
    /// Phones answer in seconds, slow accounts a little later: looked for again after these.
    private static let lateAfter: [Duration] = [.seconds(5), .seconds(8), .seconds(15)]

    /// While somebody plans, at most once a minute for a group: its members' accounts synced
    /// by the server and their phones woken, and the dates found again from what comes in.
    func freshen() {
        guard planning, let group = activeGroup else { return }
        if let at = freshened[group.id], Date().timeIntervalSince(at) < Self.freshEvery { return }
        freshened[group.id] = Date()
        freshTask?.cancel()
        freshRun += 1
        let run = freshRun
        freshComing = true
        freshTask = Task {
            let api = await Native.api()
            let answer = try? await api?.refreshGroup(group.id, freshForSeconds: Int(Self.freshEvery))
            if answer?.synced == true { await readFresh(group) }
            if run == freshRun { freshComing = false }
            guard answer?.complete == false else { return }
            for wait in Self.lateAfter {
                try? await Task.sleep(for: wait)
                if Task.isCancelled { return }
                await readFresh(group)
            }
        }
    }

    /// Pressed right after opening: a moment for what is on its way, and from here on the
    /// dates stay as they are found.
    private func settleFresh() async {
        let end = ContinuousClock.now + Self.freshWait
        while freshComing, ContinuousClock.now < end { try? await Task.sleep(for: .milliseconds(50)) }
        freshTask?.cancel()
        freshComing = false
    }

    /// Everyone's times read again, and the dates found again only if anything is new.
    private func readFresh(_ group: CasyAPI.Group) async {
        await busyTask?.value
        guard busyFor == group.id, let api = await Native.api() else { return }
        let plan = sentPlan
        let window = CasyCore.searchWindow(now: Native.now, zone)
        guard let data = try? await api.groupBusy(group.id, from: window.start, to: window.end, plan: plan, maybe: true),
            !Task.isCancelled, planning, busyFor == group.id, data != busy
        else { return }
        busy = data
        busyPlan = plan
        research()
    }

    /// What is planned, as the event would be sent, for the members' rules that ask (#295).
    var sentPlan: SentPlan {
        SentPlan(title: sentTitle, place: extras.place, note: extras.note, settings: search)
    }

    /// Someone's rule asks what is planned, and it isn't what the busy times were read for.
    private var planMoved: Bool {
        guard busy?.aboutPlan == true, let busyPlan else { return false }
        let plan = sentPlan
        // Where in the day and who it is for change no answer.
        return (plan.title, plan.place, plan.note) != (busyPlan.title, busyPlan.place, busyPlan.note)
            || plan.settings.kind != busyPlan.settings.kind || plan.settings.days != busyPlan.settings.days
            || plan.settings.durationMinutes != busyPlan.settings.durationMinutes
            || plan.settings.shape != busyPlan.settings.shape
            || (plan.settings.repeat == nil) != (busyPlan.settings.repeat == nil)
    }

    /// The plan changed: its busy times read again once it has stood still a moment.
    private func planChanged() {
        guard planMoved, !composing else { return }
        rereadTask?.cancel()
        rereadTask = Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            await rereadBusy()
        }
    }

    /// The busy times for the plan as it stands; as they were when they can't be read.
    private func rereadBusy() async {
        guard planMoved, let group = activeGroup, let api = await Native.api() else { return }
        let plan = sentPlan
        let window = CasyCore.searchWindow(now: Native.now, zone)
        guard
            let data = try? await api.groupBusy(group.id, from: window.start, to: window.end, plan: plan, maybe: true),
            !Task.isCancelled, busyFor == group.id
        else { return }
        busy = data
        busyPlan = plan
        research()
    }

    /// The first date for the step on screen, searched off the main thread.
    func research() {
        planChanged()
        searchTask?.cancel()
        countsTask?.cancel()
        guard let people = people, !people.participants.isEmpty else {
            found = nil
            counts = nil
            return
        }
        let participants = people.participants
        let search = search
        let step = steps.current
        let window = searchWindow
        let now = Native.now
        let zone = zone
        searchTask = Task {
            let result = await Task.detached(priority: .userInitiated) {
                findAnswer(
                    participants, search, from: step.from, day: step.day == true, windowStart: window.start,
                    windowEnd: window.end, now: now, zone)
            }.value
            if !Task.isCancelled {
                found = result
                recount()
            }
        }
    }

    /// "Hvor mange skal kunne": the first date for each count, searched off the main thread.
    private func recount() {
        countsTask?.cancel()
        guard let people, !settings.multiDay else {
            counts = nil
            return
        }
        let input = WidenInput(
            participants: people.participants, settings: settings, members: members,
            choice: peopleChoice, today: isoString(startOfDay(Native.now, zone)), limitEnd: searchWindowFrom(Native.now).end,
            timeZone: zone, now: Native.now)
        countsTask = Task {
            let result = await Task.detached(priority: .utility) { firstDateByCount(input) }.value
            if !Task.isCancelled { counts = result }
        }
    }

    // MARK: Asking the AI (#173)

    /// Whether the name field also asks the AI (the web's useAiAllowed).
    private(set) var aiOn = false
    private(set) var aiPending = false
    private(set) var aiFailure: String?
    /// The AI's questions, each with the option picked (nil while unanswered).
    private(set) var questions: [(question: PlanQuestion, picked: Int?)] = []
    /// AI answers left today.
    private(set) var aiLeft: Int?

    func loadAi() async {
        let profile = ProfileModel.shared
        // As last time at once (the field's ✨ and microphone), then as it is.
        if profile.whoAmI == nil, let kept = PhoneKept.read("aiOn", as: Bool.self) { aiOn = kept }
        if profile.whoAmI == nil { await profile.load() }
        guard let whoAmI = profile.whoAmI else { return }
        aiOn = whoAmI.aiAllowed == true
    }

    /// The plan as it stands, for the fill to play back from.
    var state: PlanState { PlanState(name: name, settings: settings) }

    /// What is written, sent as a fresh plan (the phone's sheet always starts
    /// over): settings, title and how many from the answer; no places, notes or
    /// people by name, which the phone has no rows for (#260). `onAnswer` hears
    /// whether there are questions to ask first.
    func describe(_ text: String, onAnswer: @escaping (_ hasQuestions: Bool) -> Void) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !aiPending else { return }
        aiPending = true
        aiFailure = nil
        Task {
            defer { aiPending = false }
            do {
                guard let api = await Native.api() else {
                    throw APIError.failed(status: 401, message: CasyStrings.planAiFailed)
                }
                let answer = try await api.planWithAi(
                    text: trimmed, earlier: [], current: nil, errorMessage: CasyStrings.planAiFailed)
                let plan = answer.plan
                settings = applyPlan(aiBaseSettings, plan.settings, zone)
                extras = .defaults
                filling = PlanFilling(yours: partsSaid(plan.settings, assumed: plan.assumed))
                name = String((plan.title ?? "").prefix(Self.maxName))
                fitSetup()
                if let id = activeGroup?.id {
                    peopleChoices[id] = applyPeople(PeopleChoice(), plan, resolved: [:])
                }
                questions = plan.questions.map { ($0, nil) }
                aiLeft = answer.left
                restart()
                onAnswer(!plan.questions.isEmpty)
            } catch {
                aiFailure = error.localizedDescription
            }
        }
    }

    /// One of a question's options: its settings applied as they are, no call.
    func answer(_ question: Int, _ option: Int) {
        guard questions.indices.contains(question),
            questions[question].question.options.indices.contains(option)
        else { return }
        let patch = questions[question].question.options[option].patch
        settings = applyPlan(settings, patch, zone)
        filling.take(partsSaid(patch))
        questions[question].picked = option
        restart()
    }

    // MARK: The AI filling the sheet in (useAiFill)

    /// The fill playing: the sheet as it was, played forward a move at a time.
    private(set) var fill: PlanFill?
    private var fillTask: Task<Void, Never>?

    /// What the rows show: the fill's frame while it plays, else the plan.
    var shownSettings: SchedulerSettings { fill?.frame?.settings ?? settings }
    var shownName: String { fill?.frame?.name ?? name }
    var lit: FillKey? { fill?.frame?.lit }
    var fillSheet: FillSheet? { fill?.frame?.sheet }
    var fillPress: FillPress? { fill?.frame?.press }
    /// Nothing to press while the AI answers or fills the sheet in.
    var isFilling: Bool { fill != nil || aiPending }

    /// The sheet as it was while the AI's questions are open.
    func holdFill(from: PlanState) {
        fillTask?.cancel()
        fill = PlanFill(frames: [Frame(name: from.name, settings: from.settings, ms: 0)], tick: 0)
    }

    /// Play the answer back from the sheet as it was before it was asked;
    /// under reduced motion it is simply there.
    func startFill(from: PlanState) {
        fillTask?.cancel()
        if UIAccessibility.isReduceMotionEnabled {
            fill = nil
            return
        }
        let frames = fillScript(from: from, to: state)
        fill = PlanFill(frames: frames, tick: 0)
        fillTask = Task {
            for i in frames.indices {
                guard !Task.isCancelled else { return }
                fill?.tick = i
                let frame = frames[i]
                if frame.lit != .name {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                } else if frame.ms == FillTiming.type {
                    UISelectionFeedbackGenerator().selectionChanged()
                }
                try? await Task.sleep(for: .milliseconds(frame.ms))
            }
            guard !Task.isCancelled else { return }
            // The last light fades before the sheet is the plan's own again.
            fill?.tick = frames.count
            try? await Task.sleep(for: .milliseconds(FillTiming.sheet))
            guard !Task.isCancelled else { return }
            fill = nil
        }
    }

    // MARK: Defaults

    /// A fresh plan's settings: one of the meetings people plan most (the web's randomDefaultSettings).
    static func randomSettings() -> SchedulerSettings {
        let presets: [(Double, Int)] = [(18, 180), (19, 120), (12, 60), (10, 120), (14, 180), (17, 120)]
        var preset = presets.randomElement() ?? (18, 180)
        #if DEBUG
            // The web's seeded draw in the parity build (the browser tests' generator).
            if TestLaunch.isActive { preset = presets[5] }
        #endif
        return SchedulerSettings(
            multiDay: false, startHour: preset.0, durationMinutes: preset.1, dows: allDows, anyTime: false,
            startWindow: nil, days: 3, startDow: 5, period: nil)
    }
}

extension SetupRule {
    /// As the server keeps it (`_shared/setups.ts`); nil when it asks what this app doesn't know.
    init?(_ rule: BuiltRule) {
        var known = true
        let any = rule.any.map { all in
            all.compactMap { test -> Test? in
                switch test.fact {
                case "group" where !test.not: return .groups(test[strings: "groups"])
                case "event" where !test.not && test[strings: "is"].isEmpty: return .words(test[strings: "words"])
                default:
                    known = false
                    return nil
                }
            }
        }
        guard known else { return nil }
        var setup = PlanSetup()
        for part in rule.set {
            switch part.fact {
            // 7 is Sunday there, 0 here.
            case "weekday": setup.days = part[numbers: "days"].map { $0 % 7 }
            case "starts": setup.hour = part[number: "hour"]
            case "lasts": setup.minutes = part[number: "minutes"]
            case "where": setup.place = part["place"]
            default: break
            }
        }
        self.init(any: any, setup: setup)
    }
}

/// What Planlæg opens with to search a vote again (#240, searchAgain.ts's AgainStart).
struct AgainStart: Equatable {
    let eventId: String
    /// The members it left out, added now: their calendars are thrown on the pile.
    let add: [String]
    /// Everyone it was for: their calendars lie on the pile already.
    let before: [String]
    /// Its dates and everyone's answers to them.
    let dates: [CandidateDate]
}
