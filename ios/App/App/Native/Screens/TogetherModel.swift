import CasyAPI
import CasyCore
import CasyUI
import SwiftUI

/// Somebody whose calendar can lie on yours: you share a group with them.
struct TogetherPerson: Identifiable, Equatable {
    let id: String
    let name: String
    let url: URL?
    /// Their sheet's colour, "r, g, b".
    var color: String
    /// The letter in place of a picture, where the name isn't theirs ("Dig").
    var letter: String?

    var first: String { String(name.split(separator: " ").first ?? Substring(name)) }
}

/// A stretch of a day that is free, the same one while it only grows or shrinks, so it is
/// seen to change as calendars come and go rather than blink.
struct TogetherStretch: Identifiable, Equatable {
    let id: Int
    var free: TogetherFree
}

/// The time the page offers to plan: the first good one, or the one you tapped (`mine`).
struct TogetherPick: Equatable {
    let day: Int64
    let free: TogetherFree
    var mine = false
}

/// A sheet in the air: on its way onto the pile, or off it.
struct TogetherFlight: Identifiable, Equatable {
    let id: Int
    let person: TogetherPerson
    let k: Int
    var land = PileLand(at: 0, duration: PileTiming.firstLand)
    var away = false
}

/// Your friends' calendars on top of yours (#288): the paper pile from Planlæg, kept on the
/// month and always up to date. Whose calendars are on it, when each of them is busy (read
/// as Planlæg reads it, so only ever when, never what), and from that when everyone is free,
/// worked out again the moment a sheet lands or is lifted off. Only people you share a group
/// with, who are told there that members see when each other is busy. Their times are kept
/// in memory only.
@MainActor @Observable
final class TogetherModel {
    static let shared = TogetherModel()

    /// The pile is on the month.
    private(set) var isOpen = false
    /// Your groups with somebody else in them.
    private(set) var groups: [CasyAPI.Group] = []
    /// Everyone in them but you, by name.
    private(set) var friends: [TogetherPerson] = []
    /// You, for your own column.
    private(set) var me: TogetherPerson?
    /// The faces at the top, in the order they came.
    private(set) var row: [String] = []
    /// Whose calendars lie on yours, the lowest first.
    private(set) var pile: [String] = []
    /// The same, in the order of their faces, however they were laid.
    var shown: [String] { row.filter(pile.contains) }
    /// Just landed: still in their own colour, before it soaks into the grey.
    private(set) var wet: Set<String> = []
    private(set) var flights: [TogetherFlight] = []
    /// How often a sheet has landed: each lands with a knock.
    private(set) var knocks = 0

    /// When each person is busy, a day at a time; nobody here has not been read.
    private(set) var busy: [String: [Int64: [TogetherBlock]]] = [:]
    /// Members with no calendar linked: nothing is known, so they are never on the pile.
    private(set) var unknown: Set<String> = []
    /// Whose calendar is days old, and since when.
    private(set) var outdated: [String: String] = [:]
    /// When everyone on the pile is free, for the days that have it.
    private(set) var days: [Int64: [TogetherStretch]] = [:]
    private(set) var pick: TogetherPick?
    /// The day spread out side by side.
    private(set) var day: Int64?

    private(set) var reading = false
    private(set) var failure: String?
    /// Whose missing calendar was asked about: said at the top for a moment.
    private(set) var about: String?

    @ObservationIgnored private var you: String?
    @ObservationIgnored private var waiting: [String] = []
    @ObservationIgnored private var ids = 0
    @ObservationIgnored private var watching: Task<Void, Never>?
    @ObservationIgnored private var throwing: Task<Void, Never>?
    @ObservationIgnored private var told: Task<Void, Never>?
    @ObservationIgnored private var workedAt: Date = .distantPast

    /// The row as it was left, kept on this phone for the one signed in.
    private static let kept = "together"
    /// Your own sheet under the pile, and your column.
    static let yours = "88, 86, 214"
    /// A sheet's colour each. Never green: green is when everyone is free.
    private static let colors = [
        "0, 122, 255", "175, 82, 222", "255, 149, 0", "255, 45, 85", "48, 176, 199", "162, 132, 94", "120, 120, 140",
    ]
    /// How often the pile is read again while it is on the screen.
    private static let again: Duration = .seconds(45)
    /// A calendar synced within this many seconds is fresh enough to open on.
    private static let freshFor = 120

    private var lang: Lang { CasyStrings.language == "en" ? .en : .da }

    // MARK: Who

    /// Shown on the home page: somebody to look at.
    var offered: Bool { !friends.isEmpty }

    func person(_ id: String) -> TogetherPerson? { friends.first { $0.id == id } }

    /// The faces of the small capsule on the home page: the ones it opens with.
    var faces: [TogetherPerson] { row.compactMap(person) }

    /// The groups' members, from the server; as last read meanwhile.
    func loadPeople() async {
        if groups.isEmpty, let kept = PhoneKept.read("groups", as: [CasyAPI.Group].self) { take(kept) }
        guard let api = await Native.api(), let read = try? await api.groups() else { return }
        PhoneKept.write("groups", read)
        take(read)
    }

    private func take(_ read: [CasyAPI.Group]) {
        groups = read.filter { g in !g.isHidden && g.members.contains { !$0.isYou } }
        let mine = groups.lazy.flatMap(\.members).first(where: \.isYou)
        you = mine?.profileId
        me = mine.map {
            TogetherPerson(
                id: $0.profileId, name: CasyStrings.groupsYou, url: $0.avatarUrl.flatMap(URL.init(string:)), color: Self.yours,
                letter: String($0.name.prefix(1)))
        }
        var seen = Set<String>()
        let others = groups.flatMap(\.members).filter { !$0.isYou && seen.insert($0.profileId).inserted }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        let had = Dictionary(friends.map { ($0.id, $0.color) }, uniquingKeysWith: { a, _ in a })
        friends = others.enumerated().map { n, m in
            TogetherPerson(
                id: m.profileId, name: m.name, url: m.avatarUrl.flatMap(URL.init(string:)),
                color: had[m.profileId] ?? Self.colors[n % Self.colors.count])
        }
        // Somebody who left your groups is off the pile with their calendar.
        let here = Set(friends.map(\.id))
        for id in busy.keys where id != you && !here.contains(id) { busy[id] = nil }
        if pile.contains(where: { !here.contains($0) }) {
            pile.removeAll { !here.contains($0) }
            work()
        }
        row.removeAll { !here.contains($0) }
        if row.isEmpty { row = firstRow(here) }
        spreadColors()
    }

    /// Who the page opens with: whoever was on it last, else the group last planned for.
    private func firstRow(_ here: Set<String>) -> [String] {
        let last = (PhoneKept.read(Self.kept, as: [String].self) ?? []).filter(here.contains)
        if !last.isEmpty { return last }
        let planned = UserDefaults.standard.string(forKey: "casy-last-group")
        let group = groups.first { $0.id == planned } ?? groups.first
        return others(group)
    }

    private func others(_ group: CasyAPI.Group?) -> [String] {
        (group?.members ?? []).filter { !$0.isYou }.map(\.profileId)
    }

    /// Two faces on the pile never share a colour while there are colours left.
    private func spreadColors() {
        var used = Set<String>()
        for id in row {
            guard let n = friends.firstIndex(where: { $0.id == id }) else { continue }
            if used.contains(friends[n].color), let free = Self.colors.first(where: { !used.contains($0) }) {
                friends[n].color = free
            }
            used.insert(friends[n].color)
        }
    }

    private func remember() { PhoneKept.write(Self.kept, row) }

    /// Everyone it is about: those on the pile, and those in the row who have no calendar to lay there.
    var everyone: [String] { row.filter { pile.contains($0) || unknown.contains($0) } }

    /// The group whose members are exactly those it is about, or those in `ids`.
    func group(of ids: [String]? = nil) -> CasyAPI.Group? {
        let wanted = Set(ids ?? everyone)
        return wanted.isEmpty ? nil : groups.first { Set(others($0)) == wanted }
    }

    /// Who is on the pile, as the line beside the month says it: "Brætspil", "Brætspil uden
    /// Ida", "Dig, Jonas og Sara"; a missing calendar for a moment when it is asked about.
    var title: String {
        if let about, let one = person(about) { return CasyStrings.togetherNoCalendar(one.first) }
        if let failure { return failure }
        let names = shown.compactMap(person).map(\.first)
        if names.isEmpty { return CasyStrings.togetherJustYou }
        guard let group = group() else { return Self.list([CasyStrings.groupsYou] + names, lang) }
        // Never the whole group's while somebody's time isn't known.
        let missing = everyone.filter(unknown.contains).compactMap(person).map(\.first)
        return missing.isEmpty ? group.name : CasyStrings.togetherWithout(group.name, Self.list(missing, lang))
    }

    /// Every name, as it is said: "Dig, Jonas og Sara".
    private static func list(_ names: [String], _ lang: Lang) -> String {
        guard names.count > 1, let last = names.last else { return names.first ?? "" }
        return "\(names.dropLast().joined(separator: ", ")) \(lang == .da ? "og" : "and") \(last)"
    }

    // MARK: Opening

    /// Laid on the month: everyone in the row thrown on, one after the other, once their
    /// calendars are read (at once when they were read a moment ago).
    func open() {
        guard !isOpen, offered else { return }
        isOpen = true
        failure = nil
        waiting = row
        work()
        watching?.cancel()
        watching = Task {
            await read()
            land()
            // Their calendars synced if they haven't been lately, and then read once more.
            if await refresh() { await read() }
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.again)
                if !Task.isCancelled, UIApplication.shared.applicationState == .active { await read() }
            }
        }
        if waiting.allSatisfy({ busy[$0] != nil || unknown.contains($0) }) { land() }
    }

    func close() {
        guard isOpen else { return }
        watching?.cancel()
        throwing?.cancel()
        told?.cancel()
        isOpen = false
        about = nil
        waiting = []
        flights = []
        wet = []
        pile = []
        days = [:]
        pick = nil
        day = nil
    }

    func reset() {
        close()
        groups = []
        friends = []
        row = []
        busy = [:]
        unknown = []
        outdated = [:]
        failure = nil
        you = nil
        me = nil
    }

    /// Something others changed (the pulse), or the app is back on the screen.
    func changed() {
        guard isOpen else { return }
        Task {
            await loadPeople()
            await read()
        }
    }

    // MARK: Reading the calendars

    /// The fewest groups that hold everyone in the row: a person's times are the same in each.
    private func sources(_ ids: [String]) -> [CasyAPI.Group] {
        var left = Set(ids)
        var out: [CasyAPI.Group] = []
        while !left.isEmpty {
            guard let best = groups.max(by: { left.intersection(others($0)).count < left.intersection(others($1)).count }),
                !left.isDisjoint(with: others(best))
            else { break }
            out.append(best)
            left.subtract(others(best))
        }
        return out.isEmpty ? Array(groups.prefix(1)) : out
    }

    /// Everyone's busy times read again, and what is free worked out from them. What was
    /// read before stays when it can't be.
    func read() async {
        guard let api = await Native.api() else { return }
        reading = busy.isEmpty
        defer { reading = false }
        let now = Native.now
        let window = searchWindow(now: now, appTimeZone)
        let from = startOfMonth(now, appTimeZone)
        let to = parseInstant(window.end) ?? addDays(from, 365, appTimeZone)
        let count = Int((Double(to - from) / 86_400_000).rounded())
        var failed: String?
        for group in sources(row) {
            do {
                let answer = try await api.groupBusy(
                    group.id, from: window.start, to: window.end, errorMessage: CasyStrings.loadGroupCalendarsFailed)
                let people = participantsFromGroup(group, answer, now: now, appTimeZone)
                let cut = await Task.detached(priority: .userInitiated) {
                    Dictionary(
                        people.participants.map { p in
                            let spans = p.busy.map { (start: instantOrZero($0.start), end: instantOrZero($0.end)) }
                            return (p.profileId, togetherBlocks(spans, from: from, days: count, appTimeZone))
                        }, uniquingKeysWith: { a, _ in a })
                }.value
                guard !Task.isCancelled else { return }
                let missing = Set(people.waitingFor.map(\.profileId))
                for m in group.members {
                    if missing.contains(m.profileId) {
                        unknown.insert(m.profileId)
                        busy[m.profileId] = nil
                    } else {
                        unknown.remove(m.profileId)
                    }
                    outdated[m.profileId] = nil
                }
                for one in people.outdated { outdated[one.member.profileId] = one.since }
                let known = cut.filter { !missing.contains($0.key) }
                // Drawn again when something moved, or when time has: what is left of today.
                if known.contains(where: { busy[$0.key] != $0.value }) || Date().timeIntervalSince(workedAt) > 600 {
                    withAnimation(Self.settle) {
                        for (id, blocks) in known { busy[id] = blocks }
                        pile.removeAll(where: unknown.contains)
                        work()
                    }
                }
            } catch {
                failed = error.localizedDescription
            }
        }
        // Said only while there is nothing to show instead.
        failure = busy.isEmpty ? failed : nil
        if you.map({ unknown.contains($0) }) == true, failure == nil { failure = CasyStrings.togetherYouNoCalendar }
    }

    /// Asks the server to sync calendars that haven't been lately; true if any were.
    private func refresh() async -> Bool {
        guard let api = await Native.api() else { return false }
        var synced = false
        for group in sources(row) {
            if let answer = try? await api.refreshGroup(group.id, freshForSeconds: Self.freshFor), answer.synced { synced = true }
        }
        return synced && !Task.isCancelled
    }

    // MARK: What is free

    static let settle = Animation.timingCurve(0.2, 0.9, 0.25, 1, duration: 0.42)

    /// Your own busy hours that day: always under the pile.
    func mine(_ day: Int64) -> [TogetherBlock] { you.flatMap { busy[$0]?[day] } ?? [] }

    func blocks(_ id: String, _ day: Int64) -> [TogetherBlock] { busy[id]?[day] ?? [] }

    /// When everyone on the pile is free, day by day, each stretch kept as itself where it
    /// can be; then which time to offer.
    private func work() {
        guard isOpen, let you, busy[you] != nil || unknown.contains(you) else {
            days = [:]
            pick = nil
            return
        }
        workedAt = Date()
        // Without a calendar of your own it is the others' time that is shown, and said so.
        let own = busy[you] != nil
        let now = Native.now
        let first = startOfDay(now, appTimeZone)
        let last = startOfMonth(first, appTimeZone, HomeModel.monthCount)
        var out: [Int64: [TogetherStretch]] = [:]
        var d = first
        while d < last {
            let people = (own ? [(id: you, blocks: mine(d))] : []) + pile.map { (id: $0, blocks: blocks($0, d)) }
            let free = togetherDay(people, you: you, earliest: d == first ? togetherEarliest(d, now: now, appTimeZone) : togetherFrom)
            if !free.isEmpty {
                var before = days[d] ?? []
                out[d] = free.map { f in
                    if let k = before.firstIndex(where: { $0.free.from < f.to && $0.free.to > f.from }) {
                        return TogetherStretch(id: before.remove(at: k).id, free: f)
                    }
                    ids += 1
                    return TogetherStretch(id: ids, free: f)
                }
            }
            d = addDays(d, 1, appTimeZone)
        }
        days = out
        choose()
    }

    /// The time to offer: yours while it still holds, the open day's, else the first good one.
    private func choose() {
        if let p = pick, p.mine, day == nil || day == p.day,
            let still = days[p.day]?.first(where: { $0.free.missing == nil && $0.free.from < p.free.to && $0.free.to > p.free.from })
        {
            pick = TogetherPick(day: p.day, free: still.free, mine: true)
        } else if let day {
            let all = (days[day] ?? []).map(\.free).filter { $0.missing == nil }
            pick = (all.first { $0.hours >= togetherOffered } ?? all.first).map { TogetherPick(day: day, free: $0) }
        } else {
            pick = togetherNext(days.mapValues { $0.map(\.free) }).map { TogetherPick(day: $0.day, free: $0.free) }
        }
    }

    /// A free stretch tapped: the one to plan.
    func choose(_ day: Int64, _ stretch: TogetherStretch) {
        guard stretch.free.missing == nil else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(Self.settle) { pick = TogetherPick(day: day, free: stretch.free, mine: true) }
    }

    /// A day opened side by side, or (nil) back on the month.
    func show(_ day: Int64?) {
        self.day = day
        // Nothing flies over an open day: whoever was in the air is on the pile.
        if day != nil, !flights.isEmpty {
            pile += flights.filter { !$0.away && !pile.contains($0.person.id) && row.contains($0.person.id) }.map(\.person.id)
            flights = []
            work()
        }
        // The day you looked at is the one you meant, when it has a time.
        if day == nil, let p = pick { pick = TogetherPick(day: p.day, free: p.free, mine: true) }
        choose()
    }

    // MARK: Laying on, lifting off

    /// A face tapped: its calendar off the pile, or back on it.
    func toggle(_ id: String) {
        if unknown.contains(id) {
            say(id)
            return
        }
        if pile.contains(id) { lift([id]) } else { lay([id]) }
    }

    /// Somebody added to the row or taken out of it (the list under +).
    func set(_ id: String, _ wanted: Bool) {
        if wanted {
            if !row.contains(id) { withAnimation(Self.settle) { row.append(id) } }
            spreadColors()
            lay([id])
        } else {
            lift([id])
            withAnimation(Self.settle) { row.removeAll { $0 == id } }
        }
        remember()
    }

    /// A whole group: its calendars and nobody else's.
    func set(_ group: CasyAPI.Group) {
        let wanted = others(group)
        lift(pile.filter { !wanted.contains($0) })
        withAnimation(Self.settle) { row = row.filter(wanted.contains) + wanted.filter { !row.contains($0) } }
        spreadColors()
        remember()
        lay(wanted.filter { !pile.contains($0) })
    }

    private func say(_ id: String) {
        told?.cancel()
        withAnimation(.easeOut(duration: 0.2)) { about = id }
        told = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { about = nil }
        }
    }

    /// Thrown on once they are read; those already read fly at once.
    private func lay(_ ids: [String]) {
        waiting += ids.filter { !waiting.contains($0) && !pile.contains($0) }
        if ids.contains(where: { busy[$0] == nil && !unknown.contains($0) }) {
            Task {
                await read()
                land()
            }
        }
        land()
    }

    /// Whoever is waiting and read, thrown on: from the left, then the right, faster each time.
    private func land() {
        guard isOpen else { return }
        let ready = waiting.filter { busy[$0] != nil }
        waiting.removeAll { ready.contains($0) || unknown.contains($0) }
        let people = ready.compactMap(person)
        guard !people.isEmpty else { return }
        if UIAccessibility.isReduceMotionEnabled || day != nil {
            withAnimation(Self.settle) {
                pile += people.map(\.id)
                work()
            }
            return
        }
        let under = pile.count + flights.filter { !$0.away }.count
        let lands = pileTimeline(people.count, start: 0.08).lands
        for (n, person) in people.enumerated() {
            ids += 1
            let flight = TogetherFlight(id: ids, person: person, k: under + n, land: lands[n])
            flights.append(flight)
            Task {
                try? await Task.sleep(for: .seconds(flight.land.at + flight.land.duration))
                hit(flight)
                try? await Task.sleep(for: .seconds(PileTiming.impact + 0.45))
                flights.removeAll { $0.id == flight.id }
            }
        }
    }

    /// A sheet hits the pile: its hours are on the month in its own colour, which then
    /// soaks into the grey of everyone's, and the green gives way under it.
    private func hit(_ flight: TogetherFlight) {
        let id = flight.person.id
        guard isOpen, flights.contains(where: { $0.id == flight.id }), !pile.contains(id), row.contains(id) else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        wet.insert(id)
        knocks += 1
        withAnimation(Self.settle) {
            pile.append(id)
            work()
        }
        Task {
            try? await Task.sleep(for: .milliseconds(420))
            withAnimation(.easeInOut(duration: 0.8)) { _ = wet.remove(id) }
        }
    }

    /// Lifted off: the sheet flies the way it came, and what it hid is free again at once.
    private func lift(_ ids: [String]) {
        waiting.removeAll(where: ids.contains)
        let gone = pile.filter(ids.contains)
        flights.removeAll { ids.contains($0.person.id) && !$0.away }
        guard !gone.isEmpty else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if !UIAccessibility.isReduceMotionEnabled, day == nil {
            for (n, person) in gone.compactMap(person).enumerated() {
                self.ids += 1
                let flight = TogetherFlight(
                    id: self.ids, person: person, k: pile.firstIndex(of: person.id) ?? n,
                    land: PileLand(at: Double(n) * 0.08, duration: 0.42), away: true)
                flights.append(flight)
                Task {
                    try? await Task.sleep(for: .seconds(flight.land.at + flight.land.duration + 0.05))
                    flights.removeAll { $0.id == flight.id }
                }
            }
        }
        withAnimation(Self.settle) {
            pile.removeAll(where: gone.contains)
            work()
        }
    }

    // MARK: Planning it

    /// Planlæg opened on the time offered, with those on the pile: nobody hears anything
    /// before you send it there.
    func plan() {
        guard let pick else { return }
        let people = everyone
        let names = nameList(people.compactMap(person).map(\.name), lang)
        PlanModel.shared.begin(
            together: people, names: names, group: group(), groups: groups, day: pick.day, free: pick.free)
        HomeModel.shared.press("together", pick.day)
    }
}
