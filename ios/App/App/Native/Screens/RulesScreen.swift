import CasyAPI
import CasyCore
import CasyUI
import SwiftUI

/// Your personal rules (#66), read as Dine regler opens and saved whole: the
/// server checks them and turns them into busy time in every group search.
/// Beside them your available windows and your rules built from tests (#292),
/// each saved whole on their own.
@MainActor @Observable
final class RulesModel {
    static let shared = RulesModel()

    /// The rules as kept, with any of a kind this app doesn't know, sent back as they came.
    private var kept: PersonalRules?
    var list: [PersonalRule]? { kept?.rules }
    /// Nil until read, and while a function too old to keep them answers.
    private(set) var windows: [AvailableWindow]?
    /// In the server's words; nil until read, and while a function too old to know them answers.
    private(set) var built: [SaidRule]?
    /// The periods rules can ask about (#293), the same way.
    private(set) var states: [SaidState]?
    /// The town the weather in the rules is for (#297); nil until read.
    private(set) var town: WeatherTown?
    /// The week of the winter holiday (#298); nil until read.
    private(set) var winterWeek: WinterWeek?
    private(set) var failure: String?

    /// Counted up by each read, so only the newest is shown, and by each change
    /// kept, so a read begun before it never puts the old list back.
    private var reads = 0
    private var changes = 0

    func reset() {
        reads += 1
        changes += 1
        kept = nil
        windows = nil
        built = nil
        states = nil
        town = nil
        winterWeek = nil
        failure = nil
    }

    /// Reads it all again; what is shown stays until the answer is there, and
    /// stays when there is none (#303). In a task of its own: the screen that
    /// asked may be left before it is done, which cancels only the waiting.
    func load() async {
        await Task { await read() }.value
    }

    private func read() async {
        guard let api = await Native.api() else { return }
        reads += 1
        let mine = reads
        var before: Int
        repeat {
            before = changes
            async let rules = api.personalRules(errorMessage: CasyStrings.rulesLoadFailed)
            async let windows = api.availableWindows(errorMessage: CasyStrings.rulesLoadFailed)
            async let built = api.builtRules(errorMessage: CasyStrings.rulesLoadFailed)
            async let states = api.ruleStates(errorMessage: CasyStrings.rulesLoadFailed)
            async let place = api.weatherTown()
            async let week = api.winterWeek()
            // Without the windows or the built ones the rules still work. All are shown at once, so the count is right.
            let times = try? await windows
            let said = try? await built
            let periods = try? await states
            let town = try? await place
            let winterWeek = try? await week
            var list: PersonalRules?
            var problem: String?
            do { list = try await rules } catch { problem = error.localizedDescription }
            guard mine == reads else { return }
            // Something was saved meanwhile: these answers may be from before it.
            if before != changes { continue }
            kept = list ?? kept
            self.windows = times ?? self.windows
            self.built = said ?? self.built
            self.states = periods ?? self.states
            self.town = town ?? self.town
            self.winterWeek = winterWeek ?? self.winterWeek
            // Nothing to say while the rules read before are still there.
            failure = kept == nil ? problem : nil
        } while before != changes
        // A rule about a named thing (#301) is shown with its days once the phone has looked.
        if built?.contains(where: { $0.depends == "calendar" && $0.rule.asksPhone }) == true { await look() }
    }

    /// The phone looks for what the rules ask about, and they are said again with the days found.
    private func look(again: Bool = false) async {
        guard await RuleTimesWork.shared.run(again: again), let api = await Native.api() else { return }
        await sayAgain(api)
    }

    /// The built rules in the server's words once more, unless something is saved meanwhile.
    private func sayAgain(_ api: EdgeFunctions) async {
        let before = changes
        if let said = try? await api.builtRules(), before == changes { built = said }
    }

    /// Something was kept: reads under way are out of date, and so are the dates found.
    private func changed() {
        changes += 1
        PlanModel.shared.rulesChanged()
    }

    /// `rule` saved in its place (or added); throws what went wrong, the list as it was.
    func put(_ rule: PersonalRule) async throws {
        var rules = list ?? []
        if let i = rules.firstIndex(where: { $0.id == rule.id }) { rules[i] = rule } else { rules.append(rule) }
        try await save(rules)
    }

    func remove(_ id: String) async throws {
        try await save((list ?? []).filter { $0.id != id })
    }

    private func save(_ rules: [PersonalRule]) async throws {
        guard let api = await Native.api() else {
            throw APIError.failed(status: 401, message: CasyStrings.rulesSaveFailed)
        }
        kept = try await api.savePersonalRules(
            PersonalRules(rules: rules, unknown: kept?.unknown ?? []), errorMessage: CasyStrings.rulesSaveFailed)
        changed()
    }

    /// The kept rule a new one takes the place of: of the kinds there is only
    /// one sense in (how many plans a week), the one held as firmly.
    func replaced(by rule: PersonalRule) -> PersonalRule? {
        guard [.perWeek, .buffer, .earlyStart, .restAfterLate].contains(rule.kind) else { return nil }
        return list?.first { $0.kind == rule.kind && $0.strength == rule.strength && !$0.says(rule) }
    }

    /// Whether the same rule is kept already.
    func has(_ rule: PersonalRule) -> Bool { list?.contains { $0.says(rule) } == true }

    /// What was said in your own words, kept: what is there already is not kept
    /// twice, so trying again after half of it failed is safe. Never saves over
    /// a list that hasn't been read.
    func add(
        _ new: [PersonalRule], _ newWindows: [AvailableWindow], _ newBuilt: [BuiltRule] = [],
        _ newStates: [RuleState] = []
    ) async throws {
        guard var rules = list, newWindows.isEmpty || windows != nil, newBuilt.isEmpty || built != nil,
            newStates.isEmpty || states != nil
        else {
            throw APIError.failed(status: 0, message: CasyStrings.rulesSaveFailed)
        }
        for rule in new where !rules.contains(where: { $0.says(rule) }) {
            if let old = replaced(by: rule), let i = rules.firstIndex(where: { $0.id == old.id }) {
                rules[i] = rule
            } else {
                rules.append(rule)
            }
        }
        if rules != list { try await save(rules) }
        let kept = windows ?? []
        let added = newWindows.filter { window in !kept.contains { $0.says(window) } }
        if !added.isEmpty { try await save(kept + added) }
        // The periods first: a rule is never kept without what it asks about.
        if !newStates.isEmpty { try await save(newStates.reduce((states ?? []).map(\.state), Self.put)) }
        let keptBuilt = (built ?? []).map(\.rule)
        let addedBuilt = newBuilt.filter { rule in !keptBuilt.contains { $0.says(rule) } }
        if !addedBuilt.isEmpty { try await save(keptBuilt + addedBuilt) }
    }

    /// `rule` saved in its place (or added); throws what went wrong, the list as it was.
    func put(_ rule: BuiltRule) async throws {
        var all = (built ?? []).map(\.rule)
        if let i = all.firstIndex(where: { $0.id == rule.id }) { all[i] = rule } else { all.append(rule) }
        try await save(all)
    }

    func removeBuilt(_ id: String) async throws {
        try await save((built ?? []).map(\.rule).filter { $0.id != id })
    }

    private func save(_ all: [BuiltRule]) async throws {
        guard let api = await Native.api() else {
            throw APIError.failed(status: 401, message: CasyStrings.rulesSaveFailed)
        }
        built = try await api.saveBuiltRules(all, errorMessage: CasyStrings.rulesSaveFailed)
        changed()
        if all.contains(where: \.asksPhone) { Task { await look(again: true) } }
    }

    /// Another town for the weather (#297); the rules are said again, as they may have waited for it.
    func setTown(_ id: String) async throws {
        guard let api = await Native.api() else {
            throw APIError.failed(status: 401, message: CasyStrings.rulesSaveFailed)
        }
        try await api.setWeatherTown(id, errorMessage: CasyStrings.rulesWeather("failed"))
        town?.town = id
        changed()
        await sayAgain(api)
    }

    /// The week the winter holiday is in (#298); the rules are said again, with its days.
    func setWinterWeek(_ week: Int) async throws {
        guard let api = await Native.api() else {
            throw APIError.failed(status: 401, message: CasyStrings.rulesSaveFailed)
        }
        try await api.setWinterWeek(week, errorMessage: CasyStrings.rulesSchool("failed"))
        winterWeek = WinterWeek(week: week)
        changed()
        let before = changes
        async let rules: Void = sayAgain(api)
        if let said = try? await api.ruleStates(), before == changes { states = said }
        await rules
    }

    /// `state` saved in its place (or added); throws what went wrong, the list as it was.
    func put(_ state: RuleState) async throws {
        try await save(Self.put((states ?? []).map(\.state), state))
    }

    func removeState(_ id: String) async throws {
        try await save((states ?? []).map(\.state).filter { $0.id != id })
    }

    /// Whether a kept rule asks about it.
    func uses(_ id: String) -> Bool { built?.contains { $0.rule.asks(about: id) } == true }

    private static func put(_ all: [RuleState], _ state: RuleState) -> [RuleState] {
        all.contains { $0.id == state.id } ? all.map { $0.id == state.id ? state : $0 } : all + [state]
    }

    private func save(_ all: [RuleState]) async throws {
        guard let api = await Native.api() else {
            throw APIError.failed(status: 401, message: CasyStrings.rulesSaveFailed)
        }
        states = try await api.saveRuleStates(all, errorMessage: CasyStrings.rulesSaveFailed)
        changed()
        // The rules that ask about them are said with their names and days.
        if built?.isEmpty == false { await sayAgain(api) }
    }

    /// `window` saved in its place (or added); throws what went wrong, the list as it was.
    func put(_ window: AvailableWindow) async throws {
        var all = windows ?? []
        if let i = all.firstIndex(where: { $0.id == window.id }) { all[i] = window } else { all.append(window) }
        try await save(all)
    }

    func removeWindow(_ id: String) async throws {
        try await save((windows ?? []).filter { $0.id != id })
    }

    private func save(_ all: [AvailableWindow]) async throws {
        guard let api = await Native.api() else {
            throw APIError.failed(status: 401, message: CasyStrings.rulesWindowsSaveFailed)
        }
        windows = try await api.saveAvailableWindows(all, errorMessage: CasyStrings.rulesWindowsSaveFailed)
        changed()
    }
}

extension PersonalRule {
    /// The same rule, whatever its id.
    func says(_ other: PersonalRule) -> Bool {
        var same = other
        same.id = id
        return same == self
    }
}

extension AvailableWindow {
    func says(_ other: AvailableWindow) -> Bool {
        var same = other
        same.id = id
        return same == self
    }
}

// MARK: - Words

private var lang: Lang { CasyStrings.language == "en" ? .en : .da }

/// A day ("2026-12-19") as an instant the date formatters read: its noon in UTC,
/// the same date in Danish time.
private func noon(_ day: String) -> String { day + "T12:00:00Z" }

/// A weekday's full name, by ISO number (1 Monday); 5 January 2026 was a Monday.
private func weekday(_ iso: Int) -> String {
    weekdayName(wallTime(2026, 0, 4 + iso, 12, appTimeZone), lang)
}

/// "lørdag og søndag", "hverdage", "mandag, onsdag og fredag".
private func daysPhrase(_ days: [Int]) -> String {
    switch describeDays(days.map { $0 % 7 }) {
    case .all: return CasyStrings.planDayList("all")
    case .weekdays: return CasyStrings.planDayList("weekdays")
    case .weekends: return CasyStrings.planDayList("weekends")
    case .list:
        let names = days.sorted().map(weekday)
        guard names.count > 1 else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " \(CasyStrings.rulesAnd) " + names.last!
    }
}

/// The whole rule as one sentence, as a built rule's (#292): "Aldrig før kl. 10:00 i weekenden".
func ruleSummary(_ rule: PersonalRule) -> String {
    let never = rule.strength == .never
    let days = onDays(rule.days ?? [])
    let tail = switch rule.kind {
    case .notBefore: CasyStrings.rulesProse("notBefore", rule.time ?? "", days)
    case .notAfter: CasyStrings.rulesProse("notAfter", rule.time ?? "", days)
    case .dayFree: days
    case .quiet:
        if rule.from == rule.to, rule.evenings != true {
            dates(rule.from ?? "", rule.to ?? "")
        } else {
            CasyStrings.rulesProse(
                rule.evenings == true ? "quietEvenings" : "quiet", formatDayMonth(noon(rule.from ?? ""), lang),
                formatDayMonth(noon(rule.to ?? ""), lang))
        }
    case .buffer: CasyStrings.rulesProse("buffer", rule.minutes ?? 30)
    case .perWeek: rule.max == 1 ? CasyStrings.rulesProse("perWeekOne") : CasyStrings.rulesProse("perWeek", rule.max ?? 2)
    case .earlyStart: CasyStrings.rulesProse("earlyStart", rule.evening ?? "22:00", rule.morning ?? "09:00")
    case .restAfterLate:
        if let evening = rule.evening, let morning = rule.morning {
            CasyStrings.rulesProse("rest", evening, morning)
        } else {
            CasyStrings.rulesProse("restEvening")
        }
    }
    let said = (never ? CasyStrings.rulesNever : CasyStrings.rulesRather) + " " + tail
    return said.trimmingCharacters(in: .whitespaces)
}

/// The days as they stand in a sentence: "i weekenden", "på hverdage", "mandag og onsdag".
private func onDays(_ days: [Int]) -> String {
    switch describeDays(days.map { $0 % 7 }) {
    case .all: CasyStrings.rulesOn("all")
    case .weekdays: CasyStrings.rulesOn("weekdays")
    case .weekends: CasyStrings.rulesOn("weekends")
    case .list: String(format: CasyStrings.rulesOn("list"), daysPhrase(days))
    }
}

private func dates(_ from: String, _ to: String) -> String {
    let first = formatDayMonth(noon(from), lang)
    return from == to ? first : CasyStrings.rulesWindowsRange(first, formatDayMonth(noon(to), lang))
}

/// What the rule does in group searches, the end of "Denne regel sørger for, at":
/// what the server's `ruleBlocks` makes of it, with its own times and limits.
func ruleEffect(_ rule: PersonalRule) -> String {
    let days = onDays(rule.days ?? [])
    let effect = switch rule.kind {
    case .notBefore: CasyStrings.rulesEffect("notBefore", rule.time ?? "", days)
    // Before 05:00 it is the night after the day.
    case .notAfter: CasyStrings.rulesEffect((rule.time ?? "") < "05:00" ? "notAfterNight" : "notAfter", rule.time ?? "", days)
    case .dayFree: CasyStrings.rulesEffect("dayFree", days)
    case .quiet:
        CasyStrings.rulesEffect(rule.evenings == true ? "quietEvenings" : "quiet", dates(rule.from ?? "", rule.to ?? ""))
    case .buffer: CasyStrings.rulesEffect("buffer", rule.minutes ?? 30)
    case .perWeek: rule.max == 1 ? CasyStrings.rulesEffect("perWeekOne") : CasyStrings.rulesEffect("perWeek", rule.max ?? 2)
    case .earlyStart: CasyStrings.rulesEffect("earlyStart", rule.evening ?? "22:00", rule.morning ?? "09:00")
    case .restAfterLate:
        if let evening = rule.evening, let morning = rule.morning {
            CasyStrings.rulesEffect("rest", evening, morning)
        } else {
            CasyStrings.rulesEffect("restEvening")
        }
    }
    return rule.strength == .never ? effect : CasyStrings.rulesEffect("rather", effect)
}

/// The same for a time you can: when your calendar doesn't count, and what still does.
func windowEffect(_ window: AvailableWindow) -> String {
    var when = onDays(window.days)
    if let start = window.start, let end = window.end { when = CasyStrings.rulesEffect("hours", when, start, end) }
    return CasyStrings.rulesEffect(window.includeNever ? "windowAll" : "window", when, dates(window.from, window.to))
}

func ruleIcon(_ kind: PersonalRule.Kind) -> String {
    switch kind {
    case .notBefore: "sun"
    case .notAfter: "moon"
    case .dayFree: "calendar-heart"
    case .quiet: "calendar-range"
    case .buffer: "timer"
    case .earlyStart: "clock"
    case .perWeek: "list-checks"
    case .restAfterLate: "hourglass"
    }
}

/// A new rule of a kind, set to its most usual values.
func freshRule(_ kind: PersonalRule.Kind) -> PersonalRule {
    switch kind {
    case .notBefore: PersonalRule(kind: kind, time: "10:00", days: [6, 7])
    case .notAfter: PersonalRule(kind: kind, time: "22:00", days: [1, 2, 3, 4, 7])
    case .dayFree: PersonalRule(kind: kind, days: [7])
    case .quiet:
        PersonalRule(
            kind: kind, from: dayKey(Native.now, appTimeZone),
            to: dayKey(addDays(startOfDay(Native.now, appTimeZone), 13, appTimeZone), appTimeZone), evenings: false)
    case .buffer: PersonalRule(kind: kind, minutes: 30)
    case .perWeek: PersonalRule(kind: kind, max: 2)
    case .earlyStart, .restAfterLate:
        timedRule(kind)
    }
}

// MARK: - Your rules

/// On Dine regler under the box: Tilføj regel, then every rule and time you can
/// as a sentence, a tap away from its parts. More than a few are folded behind
/// one row. `lit` is the light on Tilføj regel as the AI's filling in begins.
struct KeptRules: View {
    let add: () -> Void
    var lit = false
    /// Just saved, lit for a moment.
    var fresh: Set<String> = []
    @Binding var unfolded: Bool
    private let model = RulesModel.shared
    @State private var opened: Opened?

    private static let shownUnfolded = 3

    private enum Opened: Hashable {
        case rule(PersonalRule), window(AvailableWindow), built(SaidRule), state(SaidState), town
    }

    private var count: Int { (model.list?.count ?? 0) + (model.windows?.count ?? 0) + (model.built?.count ?? 0) }
    private var folds: Bool { count > Self.shownUnfolded }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CardList(footnote: CasyStrings.rulesFootnote, spaced: false) {
                Button(action: add) {
                    CardRow(
                        CasyStrings.rulesAdd, tone: .primary,
                        leading: { RuleBadge(icon: "plus", color: Theme.primary.color) })
                }
                    .buttonStyle(.cardRow)
                    // Never saved over a list that hasn't been read.
                    .disabled(model.list == nil)
                    .litRow(lit)
                    .accessibilityIdentifier("rules.add")
                if folds {
                    Button { withAnimation(.smooth(duration: 0.25)) { unfolded.toggle() } } label: {
                        CardRow(
                            CasyStrings.rulesTitle, value: "\(count)", expanded: unfolded,
                            leading: { RuleBadge(icon: "list-checks") })
                    }
                    .buttonStyle(.cardRow)
                    .accessibilityIdentifier("rules.fold")
                }
                if !folds || unfolded {
                    ForEach(Array((model.built ?? []).enumerated()), id: \.element.id) { i, said in
                        row(said.say, RuleBadge(said.rule.effect), builtDetail(said), said.id, "rules.built.\(i)") {
                            .built(said)
                        }
                    }
                    ForEach(Array((model.list ?? []).enumerated()), id: \.element.id) { i, rule in
                        row(ruleSummary(rule), RuleBadge(rule.effect), nil, rule.id, "rules.row.\(i)") { .rule(rule) }
                    }
                    ForEach(Array((model.windows ?? []).enumerated()), id: \.element.id) { i, window in
                        row(
                            windowSentence(window), RuleBadge("can"), windowDetail(window), window.id,
                            "rules.window.\(i)"
                        ) {
                            .window(window)
                        }
                    }
                }
            }
            // Only once a rule asks about the weather: until then nobody needs to say where they live.
            if let town = model.town, model.built?.contains(where: { $0.rule.asksWeather }) == true {
                CardList(CasyStrings.rulesWeather("title"), footnote: CasyStrings.rulesWeather("footnote")) {
                    Button { opened = .town } label: {
                        CardRow(
                            CasyStrings.rulesWeather("town"), value: town.name ?? CasyStrings.rulesWeather("pick"),
                            chevron: true, leading: { RuleBadge(icon: "map-pin") })
                    }
                    .buttonStyle(.cardRow)
                    .accessibilityIdentifier("rules.town")
                }
            }
            if let states = model.states, !states.isEmpty {
                CardList(CasyStrings.rulesStates("title"), footnote: CasyStrings.rulesStates("footnote")) {
                    ForEach(Array(states.enumerated()), id: \.element.id) { i, said in
                        row(
                            said.state.name, RuleBadge(icon: "calendar-range"), stateDetail(said), said.id,
                            "rules.state.\(i)"
                        ) {
                            .state(said)
                        }
                    }
                }
            }
        }
        .navigationDestination(item: $opened) { what in
            switch what {
            case .town: TownPicker(finished: { opened = nil })
            case .state(let said): StateEditor(start: said, isNew: false, finished: { opened = nil })
            case .rule(let rule): RuleEditor(start: rule, isNew: false, finished: { opened = nil })
            case .window(let window): WindowEditor(start: window, isNew: false, finished: { opened = nil })
            case .built(let said): BuiltEditor(start: said, isNew: false, finished: { opened = nil })
            }
        }
    }

    private func row(
        _ sentence: String, _ badge: RuleBadge, _ detail: String?, _ id: String, _ name: String,
        open: @escaping () -> Opened
    ) -> some View {
        Button { opened = open() } label: {
            CardRow(sentence, detail: detail, chevron: true, wrap: true, leading: { badge })
        }
            .buttonStyle(.cardRow)
            .environment(\.cardRowWrapsLabel, true)
            .litRow(fresh.contains(id))
            .accessibilityIdentifier(name)
    }
}

/// The week the winter holiday is in where you live (#298): week 7 or 8 a tap,
/// another on a wheel that is folded away until its row is pressed. Kept at once;
/// `picked` after each. Shown where a rule about it is made or opened, never on Dine regler itself.
struct WinterWeekRows: View {
    var picked: () -> Void = {}
    private let model = RulesModel.shared
    private static let usual = [7, 8]
    /// The other weeks a school can have it in, as the server takes them.
    private static let others = [5, 6, 9, 10, 11, 12]
    @State private var turning = false
    /// Picked and on its way to be kept.
    @State private var picking: Int?
    @State private var saving: Task<Void, Never>?
    @State private var failure: String?

    private var week: Int? { picking ?? model.winterWeek?.week }
    /// The week, when it is none of the usual.
    private var other: Int? { week.flatMap { Self.usual.contains($0) ? nil : $0 } }

    var body: some View {
        CardList(CasyStrings.rulesSchool("ask"), footnote: CasyStrings.rulesSchool("footnote")) {
            ForEach(Self.usual, id: \.self) { n in
                PickRow(CasyStrings.rulesSchoolWeek(n), picked: week == n) {
                    withAnimation(.smooth(duration: 0.25)) { turning = false }
                    keep(n)
                }
                .accessibilityIdentifier("rules.winter.\(n)")
            }
            PickRow(
                label: CasyStrings.rulesSchool("other"), detail: turning ? nil : other.map(CasyStrings.rulesSchoolWeek),
                picked: other != nil,
                action: {
                    withAnimation(.smooth(duration: 0.25)) { turning = other == nil || !turning }
                    if other == nil { keep(9) }
                },
                leading: { EmptyView() }
            )
            .accessibilityIdentifier("rules.winter.other")
            if turning {
                Picker("", selection: Binding(get: { other ?? 9 }, set: { keep($0) })) {
                    ForEach(Self.others, id: \.self) { Text(CasyStrings.rulesSchoolWeek($0)).tag($0) }
                }
                .pickerStyle(.wheel)
                .frame(height: 120)
                .accessibilityIdentifier("rules.winter.wheel")
            }
        }
        if let failure { Notice(failure, tone: .error, bare: true).padding(.top, 8) }
    }

    /// Kept once it stands still: a wheel turned past several weeks saves the last.
    private func keep(_ n: Int) {
        guard n != week else { return }
        saving?.cancel()
        failure = nil
        picking = n
        saving = Task {
            try? await Task.sleep(for: .milliseconds(Self.usual.contains(n) ? 0 : 400))
            guard !Task.isCancelled else { return }
            do {
                try await model.setWinterWeek(n)
                guard !Task.isCancelled else { return }
                picked()
            } catch {
                guard !Task.isCancelled else { return }
                failure = error.localizedDescription
            }
            picking = nil
        }
    }
}

/// The town the weather in your rules is for (#297): a tap picks it and goes back.
private struct TownPicker: View {
    let finished: () -> Void
    private let model = RulesModel.shared
    @Environment(\.closeSheet) private var closeSheet
    @State private var search = ""
    @State private var picking: String?
    @State private var failure: String?

    private var found: [WeatherTown.Town] {
        let words = search.trimmingCharacters(in: .whitespaces)
        let all = model.town?.towns ?? []
        return words.isEmpty ? all : all.filter { $0.name.localizedStandardContains(words) }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                CasyField(
                    CasyStrings.rulesWeather("search"), text: $search, placeholder: CasyStrings.rulesWeather("search.example")
                )
                .accessibilityIdentifier("rules.town.search")
                if let failure { Notice(failure, tone: .error, bare: true).padding(.top, 12) }
                if found.isEmpty {
                    Text(CasyStrings.rulesWeather("none"))
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.mutedForeground.color)
                        .padding(.top, 16)
                        .padding(.horizontal, 4)
                } else {
                    CardList(footnote: CasyStrings.rulesWeather("near")) {
                        ForEach(found) { town in
                            PickRow(town.name, picked: (picking ?? model.town?.town) == town.id) { pick(town.id) }
                                .accessibilityIdentifier("rules.town.\(town.id)")
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .scrollDismissesKeyboard(.interactively)
        .casyPushedBar(CasyStrings.rulesWeather("town"), close: CasyStrings.done, action: closeSheet)
        .disabled(picking != nil)
    }

    private func pick(_ id: String) {
        picking = id
        failure = nil
        Task {
            defer { picking = nil }
            do {
                try await model.setTown(id)
                finished()
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}

/// Ny regel: the kinds as rows, each with an example, and a time you can last;
/// a tap opens its editor.
struct RuleKindsScreen: View {
    let finished: () -> Void
    @Environment(\.closeSheet) private var closeSheet
    @State private var picked: PersonalRule?
    @State private var pickedWindow: AvailableWindow?

    var body: some View {
        ScrollView {
            RuleKindsList(pick: { picked = freshRule($0) }, pickWindow: { pickedWindow = freshWindow() })
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .casyPushedBar(CasyStrings.rulesNew, close: CasyStrings.cancel, action: closeSheet)
        .navigationDestination(item: $picked) { rule in
            RuleEditor(start: rule, isNew: true, finished: finished)
        }
        .navigationDestination(item: $pickedWindow) { window in
            WindowEditor(start: window, isNew: true, finished: finished)
        }
    }
}

/// The kinds as rows, shown by Ny regel and by the AI's filling in (which lights the one it takes).
struct RuleKindsList: View {
    var pick: (PersonalRule.Kind) -> Void = { _ in }
    var pickWindow: () -> Void = {}
    @Environment(\.ruleFill) private var fill

    var body: some View {
        CardList(spaced: false) {
            ForEach(PersonalRule.Kind.allCases, id: \.self) { kind in
                row(
                    kind.rawValue, CasyStrings.rulesKind(kind.rawValue), icon: ruleIcon(kind),
                    detail: CasyStrings.rulesKindDetail(kind.rawValue)
                ) { pick(kind) }
            }
            // Not offered while a function too old to keep them answers.
            if RulesModel.shared.windows != nil {
                row(
                    "window", CasyStrings.rulesWindowsTitle, icon: "calendar-check",
                    detail: CasyStrings.rulesWindowsDetail, action: pickWindow)
            }
        }
    }

    private func row(
        _ kind: String, _ title: String, icon: String, detail: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            CardRow(title, detail: detail, chevron: true, wrap: true, leading: { RuleBadge(icon: icon) })
        }
            .buttonStyle(.cardRow)
            .litRow(fill?.part == .kind(kind))
            .id(RulePart.kind(kind))
            .accessibilityIdentifier("rules.kind.\(kind)")
    }
}

// MARK: - A rule's editor

/// A ready-made rule: one kept or proposed is looked at first, as a built one
/// (#304), and changed from there; a new one goes straight to its settings.
struct RuleEditor: View {
    let isNew: Bool
    let finished: () -> Void
    /// For one only proposed so far: handed back changed, nothing kept.
    var change: ((PersonalRule) -> Void)?
    private let model = RulesModel.shared
    @State private var rule: PersonalRule
    @State private var editing = false

    init(
        start: PersonalRule, isNew: Bool, finished: @escaping () -> Void, change: ((PersonalRule) -> Void)? = nil
    ) {
        self.isNew = isNew
        self.finished = finished
        self.change = change
        _rule = State(initialValue: start)
    }

    var body: some View {
        if isNew, change == nil {
            RuleChange(start: rule, isNew: true, isKept: true) { _ in finished() }
        } else {
            look
        }
    }

    private var look: some View {
        RuleLookPage(
            isKept: change == nil,
            removal: isNew
                ? nil
                : .init(label: CasyStrings.rulesDelete, ask: CasyStrings.rulesDeleteAsk, id: "rules.delete") {
                    try await model.remove(rule.id)
                    finished()
                },
            edit: { editing = true }
        ) {
            // The room around a plan is drawn, not told.
            RuleCard(
                effect: rule.effect, text: ruleSummary(rule), days: rule.kind == .buffer ? nil : RuleDays(rule))
            if rule.kind == .buffer { RulePreview(rule: rule) }
        }
        .navigationDestination(isPresented: $editing) {
            RuleChange(start: rule, isNew: false, isKept: change == nil) { new in
                if let change {
                    change(new)
                    finished()
                } else {
                    rule = new
                    editing = false
                }
            }
        }
    }
}

/// Its settings, Gem along the bottom.
private struct RuleChange: View {
    let start: PersonalRule
    let isNew: Bool
    let isKept: Bool
    let done: (PersonalRule) -> Void
    private let model = RulesModel.shared
    @Environment(\.closeSheet) private var closeSheet
    @State private var rule: PersonalRule
    @State private var busy = false
    @State private var failure: String?

    init(start: PersonalRule, isNew: Bool, isKept: Bool, done: @escaping (PersonalRule) -> Void) {
        self.start = start
        self.isNew = isNew
        self.isKept = isKept
        self.done = done
        _rule = State(initialValue: start)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let failure {
                    Notice(failure, tone: .error, bare: true).padding(.bottom, 12)
                }
                RuleSettings(rule: $rule)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .accessibilityIdentifier("rules.editor")
        .casyPushedBar(
            isNew ? CasyStrings.rulesKind(rule.kind.rawValue) : CasyStrings.rulesBuilt("edit"),
            close: CasyStrings.cancel, action: closeSheet)
        .safeAreaInset(edge: .bottom) {
            FlowButton(busy: busy, action: save) { Text(isKept ? CasyStrings.save : CasyStrings.tellUpdate) }
                // A new rule can always be saved; a kept one once something changed.
                .disabled(!isNew && rule == start)
                .accessibilityIdentifier("rules.save")
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
        }
    }

    private func save() {
        guard isKept else { return done(rule) }
        busy = true
        failure = nil
        Task {
            defer { busy = false }
            do {
                try await model.put(rule)
                done(rule)
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}

/// A rule's words, its type and its settings: what Ret regel holds, and what the
/// AI's filling in plays (`ruleFill`). Laid out as a built rule's (`RuleParts`).
struct RuleSettings: View {
    @Binding var rule: PersonalRule
    @Environment(\.ruleFill) private var fill
    private var part: RulePart? { fill?.part }

    var body: some View {
        RuleCard(effect: rule.effect, text: ruleSummary(rule))
        RuleTypes(effects: ["never", "rather"], picked: rule.effect) {
            rule.strength = PersonalRule.Strength(rawValue: $0) ?? rule.strength
        }
        settings
        RulePreview(rule: rule)
    }

    @ViewBuilder private var settings: some View {
        switch rule.kind {
        case .notBefore, .notAfter:
            CardList(CasyStrings.rulesTime) { TimeWheels(time: binding(\.time, "10:00")).litRow(part == .time).id(RulePart.time) }
            CardList(CasyStrings.rulesDays) { dayChips([6, 7]) }
        case .dayFree:
            CardList(CasyStrings.rulesDays) { dayChips([7]) }
        case .quiet:
            QuietCalendar(rule: $rule).litRing(part == .dates, radius: 16).padding(.top, 24).id(RulePart.dates)
        case .buffer:
            CardList(CasyStrings.rulesRoom) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 88))], spacing: 8) {
                    ForEach([15, 30, 45, 60, 90, 120], id: \.self) { m in
                        let picked = rule.minutes == m
                        Button { rule.minutes = m } label: {
                            Text(CasyStrings.rulesMinutes(m))
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .foregroundStyle(picked ? Color.white : Color.primary)
                                .background(picked ? Theme.primary.color : Color.secondary.opacity(0.09), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(picked ? .isSelected : [])
                        .accessibilityIdentifier("rules.minutes.\(m)")
                    }
                }
                .padding(10)
                .litRow(part == .amount)
            }
        case .perWeek:
            VStack(spacing: 0) { WeeklyLimit(count: binding(\.max, 2), lit: part == .amount) }.padding(.top, 24)
        case .earlyStart, .restAfterLate:
            NightRule(rule: $rule).padding(.top, 24)
        }
    }

    private func dayChips(_ fallback: [Int]) -> some View {
        DayChips(days: binding(\.days, fallback)).padding(12).litRow(part == .days).id(RulePart.days)
    }

    /// One of the rule's optional fields as a plain binding, with its value when unset.
    private func binding<T>(_ path: WritableKeyPath<PersonalRule, T?>, _ fallback: T) -> Binding<T> {
        Binding(get: { rule[keyPath: path] ?? fallback }, set: { rule[keyPath: path] = $0 })
    }
}

/// Hours and quarters on two wheels: "10:00" in and out.
struct TimeWheels: View {
    @Binding var time: String
    var hours = 0..<24

    private var hour: Binding<Int> {
        Binding(get: { Int(time.prefix(2)) ?? 10 }, set: { time = String(format: "%02d:%02d", $0, minute.wrappedValue) })
    }
    private var minute: Binding<Int> {
        Binding(
            get: { (Int(time.suffix(2)) ?? 0) / 15 * 15 },
            set: { time = String(format: "%02d:%02d", hour.wrappedValue, $0) })
    }

    var body: some View {
        HStack(spacing: 0) {
            Picker("", selection: hour) {
                ForEach(hours, id: \.self) { Text(String(format: "%02d", $0)).tag($0) }
            }
            .accessibilityIdentifier("rules.hour")
            Picker("", selection: minute) {
                ForEach([0, 15, 30, 45], id: \.self) { Text(String(format: "%02d", $0)).tag($0) }
            }
            .accessibilityIdentifier("rules.minute")
        }
        .pickerStyle(.wheel)
        .frame(height: 150)
        .padding(.horizontal, 16)
    }
}

/// The seven days in a row, Monday first, as Planlæg's; at least one stays on.
struct DayChips: View {
    @Binding var days: [Int]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(1...7, id: \.self) { d in
                let on = days.contains(d)
                Button {
                    if on {
                        if days.count > 1 { days.removeAll { $0 == d } }
                    } else {
                        days = (days + [d]).sorted()
                    }
                } label: {
                    Text(CasyStrings.planWeekdayShort(d % 7))
                        .font(.system(size: 12, weight: on ? .semibold : .medium))
                        .lineLimit(1)
                        .foregroundStyle(on ? Theme.primaryForeground.color : Theme.mutedForeground.color)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(
                            on ? Theme.primary.color : Theme.secondary.color,
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(weekday(d))
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("rules.day.\(d)")
            }
        }
    }
}

/// Illustrations use sample times only, including when a saved rule is reopened.
private struct RulePreview: View {
    let rule: PersonalRule
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var minutes: Int { rule.minutes ?? 30 }

    private func clock(_ total: Int) -> String {
        String(format: "%02d:%02d", total / 60, total % 60)
    }

    var body: some View {
        switch rule.kind {
        case .notBefore, .dayFree, .quiet, .earlyStart, .restAfterLate, .perWeek:
            EmptyView()
        default:
            VStack(spacing: 8) {
                if rule.kind == .buffer {
                    GeometryReader { geo in
                        let unit = geo.size.width / 300
                        ZStack {
                            Capsule().fill(.secondary.opacity(0.1))
                            Capsule().fill(Theme.primary.color.opacity(0.24))
                                .frame(width: unit * CGFloat(60 + 2 * minutes))
                            Image(systemName: "calendar").accessibilityLabel(CasyStrings.rulesPreview("plan"))
                                .font(.footnote.bold())
                                .frame(width: unit * 60, height: 34)
                                .background(.background, in: Capsule())
                        }
                        .animation(reduceMotion ? nil : .smooth(duration: 0.32), value: minutes)
                    }
                    .frame(height: 42)
                    HStack {
                        Text(clock(840 - minutes))
                        Spacer()
                        Text("14:00 – 15:00")
                        Spacer()
                        Text(clock(900 + minutes))
                    }
                    .font(.footnote.monospacedDigit())
                }
                Text(CasyStrings.rulesPreview(rule.kind.rawValue))
                    .font(rule.kind == .buffer ? .footnote : .subheadline)
                    .foregroundStyle(Theme.mutedForeground.color)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("rules.preview")
        }
    }
}

private func timedRule(_ kind: PersonalRule.Kind) -> PersonalRule {
    var rule = PersonalRule(kind: kind)
    rule.evening = kind == .earlyStart ? "22:00" : "23:00"
    rule.morning = kind == .earlyStart ? "09:00" : "11:00"
    return rule
}

private func words(_ key: String) -> String { CasyStrings.rulesPreview(key) }

private struct NightRule: View {
    @Binding var rule: PersonalRule
    @State private var opened: Bool?
    @Environment(\.ruleFill) private var fill
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The tile whose wheels are out: the one tapped, or the one the AI is setting.
    private var active: Bool? {
        guard let fill else { return opened }
        return fill.part == .morning ? true : fill.part == .evening ? false : nil
    }
    private var early: Bool { rule.kind == .earlyStart }
    private var evening: String { rule.evening ?? (early ? "22:00" : "23:00") }
    private var morning: String { rule.morning ?? (early ? "09:00" : "11:00") }

    var body: some View {
        VStack(spacing: 12) {
            if !early && rule.morning == nil {
                Text(words("legacy"))
                Button(words("convert")) {
                    rule.evening = "23:00"
                    rule.morning = "11:00"
                }.frame(minHeight: 44)
            } else {
                HStack(spacing: 8) {
                    tile(false)
                    Image(systemName: "arrow.right").foregroundStyle(.secondary)
                    tile(true)
                }
                if let active {
                    TimeWheels(time: Binding(get: { active ? morning : evening }, set: { value in
                        rule.evening = active ? evening : value
                        rule.morning = active ? value : morning
                    }), hours: active ? 5..<15 : 16..<24)
                    .id(active)
                    .ruleSurface()
                }
                Text(words(rule.kind.rawValue)).font(.subheadline).foregroundStyle(Theme.mutedForeground.color)
            }
        }
        .multilineTextAlignment(.center)
    }

    private func tile(_ am: Bool) -> some View {
        let open = active == am
        let label = early ? (am ? "before" : "from") : (am ? "until" : "late")
        return Button {
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) { opened = open ? nil : am }
        } label: {
            VStack(spacing: 6) {
                Image(systemName: am ? (early ? "sunrise.fill" : "bed.double.fill") : (early ? "moon.stars.fill" : "calendar"))
                    .font(.title2).foregroundStyle(Theme.primary.color)
                Text(words(am ? (early ? "work" : "then") : (early ? "night" : "plan"))).font(.headline)
                Text(words(label)).font(.subheadline)
                HStack(spacing: 4) {
                    Text(am ? morning : evening).font(.title2.bold().monospacedDigit())
                    Image(systemName: open ? "chevron.up" : "chevron.down").font(.caption)
                }.foregroundStyle(Theme.primary.color)
            }
            .frame(maxWidth: .infinity, minHeight: 130)
            .padding(.vertical, 8)
            .ruleSurface()
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.primary.color.opacity(open ? 1 : 0), lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(am ? "rules.morning" : "rules.evening")
    }
}

private struct WeeklyLimit: View {
    @Binding var count: Int
    var lit = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                step(-1)
                VStack {
                    Text(String(count)).font(.system(size: 48, weight: .bold, design: .rounded))
                        .contentTransition(.numericText())
                        .accessibilityIdentifier("rules.max")
                    Text(words(count == 1 ? "single" : "week")).font(.headline)
                }.frame(maxWidth: .infinity)
                step(1)
            }
            GeometryReader { geo in
                HStack(spacing: 0) {
                    ForEach(1...14, id: \.self) { i in
                        Circle().fill(i <= count ? Theme.primary.color : Color.secondary.opacity(0.18))
                            .scaleEffect(i <= count ? 0.88 : 0.42)
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 44)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                    count = min(14, max(1, Int(value.location.x / max(1, geo.size.width) * 14) + 1))
                })
            }
            .frame(height: 44)
            .accessibilityHidden(true)
        }
        .padding(16)
        .ruleSurface()
        .litRing(lit, radius: 16)
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: count)
        .sensoryFeedback(.selection, trigger: count)
        Text(words("perWeek")).font(.subheadline).foregroundStyle(Theme.mutedForeground.color)
            .multilineTextAlignment(.center).padding(10)
    }

    private func step(_ delta: Int) -> some View {
        Button { count += delta } label: {
            Image(systemName: delta > 0 ? "plus" : "minus").font(.title2.bold())
                .frame(width: 48, height: 48).background(.secondary.opacity(0.12), in: Circle())
        }
        .accessibilityLabel(words(delta > 0 ? "more" : "less"))
        .accessibilityIdentifier(delta > 0 ? "rules.plus" : "rules.minus")
        .disabled(!(1...14).contains(count + delta))
    }
}

/// The quiet period's card: its days on the range calendar, how many, and whole days or evenings.
private struct QuietCalendar: View {
    @Binding var rule: PersonalRule
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var count: Int { dayCount(rule.from ?? "", rule.to ?? "") }

    var body: some View {
        VStack(spacing: 8) {
            RangeCalendar(
                from: Binding(get: { rule.from ?? "" }, set: { rule.from = $0 }),
                to: Binding(get: { rule.to ?? "" }, set: { rule.to = $0 }),
                marked: rule.evenings == true)
            Text(count == 1 ? words("one") : String(format: words("days"), count))
                .font(.headline).foregroundStyle(Theme.primary.color)
            Picker(CasyStrings.rulesTitle, selection: Binding(get: { rule.evenings == true }, set: { rule.evenings = $0 })) {
                Text(words("whole")).tag(false)
                Text(CasyStrings.rulesEveningsOnly).tag(true)
            }.pickerStyle(.segmented)
            Text(rule.evenings == true ? CasyStrings.rulesEveningsOnlyDetail : words("range"))
                .font(.footnote).foregroundStyle(Theme.mutedForeground.color).multilineTextAlignment(.center)
        }
        .padding(8)
        .ruleSurface()
        .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: rule.evenings)
    }
}

/// How many days from `from` to `to`, both included ("2026-12-01").
private func dayCount(_ from: String, _ to: String) -> Int {
    guard let a = parseInstant(noon(from)), let b = parseInstant(noon(to)) else { return 1 }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: appTimeZone)!
    return 1 + (calendar.dateComponents([.day], from: Date(timeIntervalSince1970: Double(a) / 1000),
                                        to: Date(timeIntervalSince1970: Double(b) / 1000)).day ?? 0)
}

/// A month to page through, where a tap picks a day and a second tap the other
/// end of a range of a year at most: a quiet period's and a window's dates.
/// `marked` puts a moon on the days picked (a quiet period's evenings).
struct RangeCalendar: View {
    @Binding var from: String
    @Binding var to: String
    var marked = false
    @State private var month: Int64
    @State private var anchor: Int64?
    @Environment(\.ruleFill) private var fill
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(from: Binding<String>, to: Binding<String>, marked: Bool = false) {
        _from = from
        _to = to
        self.marked = marked
        let date = parseInstant(noon(from.wrappedValue)) ?? Native.now
        _month = State(initialValue: startOfMonth(date, appTimeZone))
    }

    var body: some View {
        let offset = (dayOfWeek(month, appTimeZone) + 6) % 7
        let last = localDate(addDays(startOfMonth(month, appTimeZone, 1), -1, appTimeZone), appTimeZone).day
        VStack(spacing: 8) {
            HStack {
                arrow(-1)
                Spacer()
                Text(monthYear(month, lang).capitalized).font(.headline)
                Spacer()
                arrow(1)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 2) {
                // One identity per cell, including weekday headings and empty cells.
                ForEach(-(offset + 7)..<last, id: \.self) { index in
                    if index < -offset {
                        Text(CasyStrings.planWeekdayShort((index + offset + 8) % 7))
                            .font(.caption.bold()).foregroundStyle(.secondary)
                    } else if index < 0 {
                        Color.clear.frame(height: 1)
                    } else {
                        dayButton(addDays(month, index, appTimeZone), index + 1)
                    }
                }
            }
        }
        // The AI's taps page to the month they are in; a person is there already.
        .onChange(of: from) { page(to: from) }
        .onChange(of: to) { page(to: to) }
    }

    private func page(to day: String) {
        guard fill != nil, let date = parseInstant(noon(day)) else { return }
        month = startOfMonth(date, appTimeZone)
    }

    private func arrow(_ delta: Int) -> some View {
        Button { month = startOfMonth(month, appTimeZone, delta) } label: {
            Image(systemName: delta < 0 ? "chevron.left" : "chevron.right").frame(width: 44, height: 44)
        }.accessibilityLabel(words(delta < 0 ? "prev" : "next"))
        .accessibilityIdentifier(delta < 0 ? "rules.prev" : "rules.next")
    }

    private func dayButton(_ date: Int64, _ number: Int) -> some View {
        let key = dayKey(date, appTimeZone)
        let selected = key >= from && key <= to
        let edge = key == from || key == to
        let allowed = anchor.map { date >= addDays($0, -366, appTimeZone) && date <= addDays($0, 366, appTimeZone) } ?? true
        return Button {
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.22)) {
                if let first = anchor {
                    from = dayKey(min(date, first), appTimeZone)
                    to = dayKey(max(date, first), appTimeZone)
                    anchor = nil
                } else {
                    from = key
                    to = key
                    anchor = date
                }
            }
        } label: {
            VStack(spacing: 1) {
                Text(String(number)).font(.body.weight(edge ? .bold : .regular))
                if selected && marked { Image(systemName: "moon.fill").font(.caption2) }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .foregroundStyle(edge ? Theme.primaryForeground.color : Theme.foreground.color)
            .background(Theme.primary.color.opacity(edge ? 1 : selected ? 0.18 : 0), in: RoundedRectangle(cornerRadius: edge ? 15 : 4))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!allowed)
        .accessibilityIdentifier("rules.date." + key)
        .accessibilityLabel(formatDayMonthYear(noon(key), lang))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Available windows

/// What a window says as a sentence: "Du kan fredag fra 17:00 til 23:00".
func windowSentence(_ window: AvailableWindow) -> String {
    CasyStrings.rulesProse("window", CasyStrings.rulesWindowsSay(onDays(window.days), from: window.start, to: window.end))
}

/// Its dates: "1. nov. til 30. nov.", or the one day.
func windowDetail(_ window: AvailableWindow) -> String {
    let from = formatDayMonth(noon(window.from), lang)
    return window.from == window.to ? from : CasyStrings.rulesWindowsRange(from, formatDayMonth(noon(window.to), lang))
}

/// A new window: this coming month's Fridays from 17:00, the usual "I can after work".
func freshWindow() -> AvailableWindow {
    let today = startOfDay(Native.now, appTimeZone)
    return AvailableWindow(
        from: dayKey(today, appTimeZone), to: dayKey(addDays(today, 30, appTimeZone), appTimeZone), days: [5],
        start: "17:00", end: "23:00")
}

/// The times on the local day `midnight` your windows cover, drawn on My calendar's day.
func windowSpans(_ windows: [AvailableWindow], on midnight: Int64) -> [(start: Int64, end: Int64)] {
    let key = dayKey(midnight, appTimeZone)
    let dow = dayOfWeek(midnight, appTimeZone)
    let iso = dow == 0 ? 7 : dow
    func hours(_ time: String) -> Double { (Double(time.prefix(2)) ?? 0) + (Double(time.suffix(2)) ?? 0) / 60 }
    return windows.compactMap { w in
        guard key >= w.from, key <= w.to, w.days.contains(iso) else { return nil }
        guard let s = w.start, let e = w.end else { return (midnight, addDays(midnight, 1, appTimeZone)) }
        return (atHour(midnight, hours(s), appTimeZone), atHour(midnight, hours(e), appTimeZone))
    }
}

/// What VoiceOver reads for a window on a day: "Tider du kan, 17:00 til 21:00", or the whole day.
func windowBandLabel(_ start: Int64, _ end: Int64, midnight: Int64) -> String {
    let whole = start == midnight && end == addDays(midnight, 1, appTimeZone)
    let hours = whole
        ? CasyStrings.dayAllDay.lowercased()
        : CasyStrings.rulesWindowsRange(formatTime(isoString(start)), formatTime(isoString(end)))
    return "\(CasyStrings.rulesWindows), \(hours)"
}

/// True when one of the person's "Aldrig" rules covers some of the window,
/// which then still holds there (the server adds rules after it frees time).
/// Only the rules that are fixed times are checked; the rest depend on plans.
func windowMeetsNeverRule(_ window: AvailableWindow, _ rules: [PersonalRule]) -> Bool {
    let start = window.start ?? "00:00"
    let end = window.end ?? "24:00"
    return rules.contains { rule in
        guard rule.strength == .never else { return false }
        let sameDays = !Set(rule.days ?? []).isDisjoint(with: window.days)
        switch rule.kind {
        case .dayFree: return sameDays
        case .notBefore: return sameDays && start < (rule.time ?? "00:00")
        // A time before 05:00 is the night after the day, which no window reaches.
        case .notAfter: return sameDays && (rule.time ?? "") >= "05:00" && end > (rule.time ?? "24:00")
        case .quiet:
            guard let from = rule.from, let to = rule.to, from <= window.to, to >= window.from else { return false }
            return rule.evenings != true || end > "17:00"
        default: return false
        }
    }
}

/// A time you can, opened as a rule is: looked at first, unless it is new.
struct WindowEditor: View {
    let isNew: Bool
    let finished: () -> Void
    /// For one only proposed so far: handed back changed, nothing kept.
    var change: ((AvailableWindow) -> Void)?
    private let model = RulesModel.shared
    @State private var window: AvailableWindow
    @State private var editing = false

    init(
        start: AvailableWindow, isNew: Bool, finished: @escaping () -> Void, change: ((AvailableWindow) -> Void)? = nil
    ) {
        self.isNew = isNew
        self.finished = finished
        self.change = change
        _window = State(initialValue: start)
    }

    var body: some View {
        if isNew, change == nil {
            WindowChange(start: window, isNew: true, isKept: true) { _ in finished() }
        } else {
            look
        }
    }

    private var look: some View {
        RuleLookPage(
            title: CasyStrings.rulesWindowsTitle, editLabel: CasyStrings.rulesWindowsEdit, isKept: change == nil,
            removal: isNew
                ? nil
                : .init(
                    label: CasyStrings.rulesWindowsDelete, ask: CasyStrings.rulesWindowsDeleteAsk,
                    id: "rules.windows.delete"
                ) {
                    try await model.removeWindow(window.id)
                    finished()
                },
            edit: { editing = true }
        ) {
            RuleCard(effect: "can", text: windowSentence(window), detail: windowDetail(window), days: RuleDays(window))
            WindowClash(window: window)
        }
        .navigationDestination(isPresented: $editing) {
            WindowChange(start: window, isNew: false, isKept: change == nil) { new in
                if let change {
                    change(new)
                    finished()
                } else {
                    window = new
                    editing = false
                }
            }
        }
    }
}

/// Said when a rule set to Aldrig still covers some of it.
private struct WindowClash: View {
    let window: AvailableWindow

    var body: some View {
        if windowMeetsNeverRule(window, RulesModel.shared.list ?? []) {
            Notice(CasyStrings.rulesWindowsClash, tone: .info, bare: true)
                .padding(.top, 12)
                .accessibilityIdentifier("rules.windows.clash")
        }
    }
}

/// Its dates, days and hours, and whether it frees what is never skipped; Gem along the bottom.
private struct WindowChange: View {
    let start: AvailableWindow
    let isNew: Bool
    let isKept: Bool
    let done: (AvailableWindow) -> Void
    private let model = RulesModel.shared
    @Environment(\.closeSheet) private var closeSheet
    @State private var window: AvailableWindow
    @State private var busy = false
    @State private var failure: String?

    init(start: AvailableWindow, isNew: Bool, isKept: Bool, done: @escaping (AvailableWindow) -> Void) {
        self.start = start
        self.isNew = isNew
        self.isKept = isKept
        self.done = done
        _window = State(initialValue: start)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let failure {
                    Notice(failure, tone: .error, bare: true).padding(.bottom, 12)
                }
                WindowSettings(window: $window)
                WindowClash(window: window)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .accessibilityIdentifier("rules.windows.editor")
        .casyPushedBar(
            isNew ? CasyStrings.rulesWindowsTitle : CasyStrings.rulesWindowsEdit, close: CasyStrings.cancel,
            action: closeSheet)
        .safeAreaInset(edge: .bottom) {
            FlowButton(busy: busy, action: save) { Text(isKept ? CasyStrings.save : CasyStrings.tellUpdate) }
                .disabled((!isNew && window == start) || !window.hoursValid)
                .accessibilityIdentifier("rules.windows.save")
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
        }
    }

    private func save() {
        guard isKept else { return done(window) }
        busy = true
        failure = nil
        Task {
            defer { busy = false }
            do {
                try await model.put(window)
                done(window)
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}

extension AvailableWindow {
    fileprivate var hoursValid: Bool { wholeDay || (end ?? "") > (start ?? "") }
}

/// A window's dates, days and hours: what its editor holds, and what the AI's filling in plays.
struct WindowSettings: View {
    @Binding var window: AvailableWindow
    @Environment(\.ruleFill) private var fill
    @State private var endPicked = false
    /// The hours to come back to when Hele dagen goes off again.
    @State private var hoursBefore: (String, String)?
    private var part: RulePart? { fill?.part }
    private var endActive: Bool { fill == nil ? endPicked : part == .endTime }

    var body: some View {
        RuleCard(effect: "can", text: windowSentence(window), detail: windowDetail(window))
        CardList(CasyStrings.rulesWindowsDates, footnote: CasyStrings.rulesWindowsFootnote) {
            RangeCalendar(from: $window.from, to: $window.to).padding(8).litRow(part == .dates).id(RulePart.dates)
        }
        CardList(CasyStrings.rulesDays) {
            DayChips(days: $window.days).padding(12).litRow(part == .days).id(RulePart.days)
        }
        CardList(CasyStrings.rulesWindowsHours) {
            CardRow(CasyStrings.rulesWindowsWholeDay, icon: "sun") {
                Toggle(CasyStrings.rulesWindowsWholeDay, isOn: wholeDay)
                    .labelsHidden()
                    .tint(Theme.primary.color)
                    .accessibilityIdentifier("rules.windows.wholeDay")
            }
            .litRow(part == .wholeDay)
            .id(RulePart.wholeDay)
            .accessibilityElement(children: .contain)
            if !window.wholeDay {
                hours.litRow(part == .time || part == .endTime).id(endActive ? RulePart.endTime : RulePart.time)
            }
        }
        if !window.hoursValid {
            Notice(CasyStrings.rulesWindowsBadHours, tone: .error, bare: true).padding(.top, 8)
        }
        CardList {
            CardRow(
                CasyStrings.rulesWindowsIncludeNever, icon: "lock",
                detail: CasyStrings.rulesWindowsIncludeNeverDetail, wrap: true
            ) {
                Toggle(CasyStrings.rulesWindowsIncludeNever, isOn: $window.includeNever)
                    .labelsHidden()
                    .tint(Theme.primary.color)
                    .accessibilityIdentifier("rules.windows.includeNever")
            }
            .litRow(part == .includeNever)
            .id(RulePart.includeNever)
            .accessibilityElement(children: .contain)
        }
    }

    /// Off: the hours come back as they were, or 17:00 to 23:00.
    private var wholeDay: Binding<Bool> {
        Binding(
            get: { window.wholeDay },
            set: { on in
                if on, let start = window.start, let end = window.end { hoursBefore = (start, end) }
                window.start = on ? nil : (hoursBefore?.0 ?? "17:00")
                window.end = on ? nil : (hoursBefore?.1 ?? "23:00")
            })
    }

    /// Fra and Til side by side, the one picked on the wheels below.
    private var hours: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                hourTile(false)
                hourTile(true)
            }
            .padding(12)
            TimeWheels(time: Binding(
                get: { (endActive ? window.end : window.start) ?? "17:00" },
                set: { if endActive { window.end = $0 } else { window.start = $0 } }))
            .id(endActive)
        }
    }

    private func hourTile(_ end: Bool) -> some View {
        let picked = endActive == end
        return Button { endPicked = end } label: {
            VStack(spacing: 2) {
                Text(end ? CasyStrings.rulesTo : CasyStrings.rulesFrom).font(.subheadline)
                Text((end ? window.end : window.start) ?? "").font(.title3.bold().monospacedDigit())
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .foregroundStyle(picked ? Theme.primary.color : Theme.foreground.color)
            .background(Theme.secondary.color, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.primary.color.opacity(picked ? 1 : 0), lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(picked ? .isSelected : [])
        .accessibilityIdentifier(end ? "rules.windows.end" : "rules.windows.start")
    }
}
