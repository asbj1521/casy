import CasyAPI
import CasyCore
import CasyUI
import SwiftUI

/// Your personal rules (#66), read as Dine regler opens and saved whole: the
/// server checks them and turns them into busy time in every group search.
/// Beside them your available windows, saved whole on their own.
@MainActor @Observable
final class RulesModel {
    static let shared = RulesModel()

    /// The rules as kept, with any of a kind this app doesn't know, sent back as they came.
    private var kept: PersonalRules?
    var list: [PersonalRule]? { kept?.rules }
    /// Nil until read, and while a function too old to keep them answers.
    private(set) var windows: [AvailableWindow]?
    private(set) var failure: String?

    func load() async {
        guard let api = await Native.api() else { return }
        async let rules = api.personalRules(errorMessage: CasyStrings.rulesLoadFailed)
        async let windows = api.availableWindows(errorMessage: CasyStrings.rulesLoadFailed)
        do {
            kept = try await rules
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
        // The windows are a section of their own: without them the rules still work.
        self.windows = try? await windows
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
    func add(_ new: [PersonalRule], _ newWindows: [AvailableWindow]) async throws {
        guard var rules = list, newWindows.isEmpty || windows != nil else {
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
    }
}

extension PersonalRule {
    /// The same rule, whatever its id.
    fileprivate func says(_ other: PersonalRule) -> Bool {
        var same = other
        same.id = id
        return same == self
    }
}

extension AvailableWindow {
    fileprivate func says(_ other: AvailableWindow) -> Bool {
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

/// What a rule says, in one line: "Ikke før 10:00", "Hold søndag fri".
func ruleSummary(_ rule: PersonalRule) -> String {
    switch rule.kind {
    case .notBefore: CasyStrings.rulesSayNotBefore(rule.time ?? "")
    case .notAfter: CasyStrings.rulesSayNotAfter(rule.time ?? "")
    case .dayFree: CasyStrings.rulesSayDayFree(daysPhrase(rule.days ?? []))
    case .quiet:
        CasyStrings.rulesSayQuiet(
            formatDayMonth(noon(rule.from ?? ""), lang), formatDayMonth(noon(rule.to ?? ""), lang),
            evenings: rule.evenings == true)
    case .buffer: CasyStrings.rulesSayBuffer(rule.minutes ?? 30)
    case .perWeek: CasyStrings.rulesSayPerWeek(rule.max ?? 2)
    case .earlyStart: CasyStrings.rulesSayEarlyStart
    case .restAfterLate: CasyStrings.rulesKind(rule.kind.rawValue)
    }
}

/// The line under it: the days when the summary doesn't say them, and how firm it is.
func ruleDetail(_ rule: PersonalRule) -> String {
    let firm = rule.strength == .never ? CasyStrings.rulesNever : CasyStrings.rulesRather
    switch rule.kind {
    case .notBefore, .notAfter: return capitalize(daysPhrase(rule.days ?? [])) + " · " + firm
    case .earlyStart, .restAfterLate:
        if let e = rule.evening, let m = rule.morning {
            return e + " → " + m + " · " + firm
        }
        return firm
    default: return firm
    }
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
private func fresh(_ kind: PersonalRule.Kind) -> PersonalRule {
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

// MARK: - Dine regler

/// Dine regler, pushed inside Profil: each rule as a row (a tap changes it),
/// Tilføj regel after them, and what the rules promise under the list.
struct RulesScreen: View {
    let leave: (LeavingProfile) -> Void
    private let model = RulesModel.shared
    @Environment(\.closeSheet) private var closeSheet
    @State private var adding = false
    @State private var telling = false
    @State private var editing: PersonalRule?
    @State private var editingWindow: AvailableWindow?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let failure = model.failure {
                    Notice(failure, tone: .error, bare: true).padding(.bottom, 12)
                }
                CardList(footnote: CasyStrings.rulesFootnote, spaced: false) {
                    ForEach(Array((model.list ?? []).enumerated()), id: \.element.id) { i, rule in
                        Button { editing = rule } label: {
                            CardRow(ruleSummary(rule), icon: ruleIcon(rule.kind), detail: ruleDetail(rule), chevron: true)
                        }
                        .buttonStyle(.cardRow)
                        .accessibilityIdentifier("rules.row.\(i)")
                    }
                    Button { adding = true } label: {
                        CardRow(CasyStrings.rulesAdd, icon: "plus", tone: .primary)
                    }
                    .buttonStyle(.cardRow)
                    .disabled(model.list == nil)
                    .accessibilityIdentifier("rules.add")
                    Button { telling = true } label: {
                        CardRow(CasyStrings.rulesTell, icon: "sparkles", tone: .primary)
                    }
                    .buttonStyle(.cardRow)
                    .disabled(model.list == nil)
                    .accessibilityIdentifier("rules.tell")
                }
                if let windows = model.windows {
                    CardList(CasyStrings.rulesWindows, footnote: CasyStrings.rulesWindowsFootnote) {
                        ForEach(Array(windows.enumerated()), id: \.element.id) { i, window in
                            Button { editingWindow = window } label: {
                                CardRow(
                                    windowSummary(window), icon: "calendar-check", detail: windowDetail(window),
                                    chevron: true)
                            }
                            .buttonStyle(.cardRow)
                            .accessibilityIdentifier("rules.window.\(i)")
                        }
                        Button { editingWindow = freshWindow() } label: {
                            CardRow(CasyStrings.rulesWindowsAdd, icon: "plus", tone: .primary)
                        }
                        .buttonStyle(.cardRow)
                        .accessibilityIdentifier("rules.windows.add")
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .accessibilityIdentifier("rules.screen")
        .casyPushedBar(CasyStrings.rulesTitle, close: CasyStrings.done, action: closeSheet)
        .task { await model.load() }
        .navigationDestination(isPresented: $adding) {
            RuleKindsScreen(finished: { adding = false })
        }
        .navigationDestination(isPresented: $telling) {
            RulesTellScreen(leave: leave, finished: { telling = false })
        }
        .navigationDestination(item: $editing) { rule in
            RuleEditor(start: rule, isNew: false, finished: { editing = nil })
        }
        .navigationDestination(item: $editingWindow) { window in
            WindowEditor(
                start: window, isNew: !(model.windows ?? []).contains { $0.id == window.id },
                finished: { editingWindow = nil })
        }
    }
}

/// Ny regel: the kinds as rows, each with an example; a tap opens its editor.
private struct RuleKindsScreen: View {
    let finished: () -> Void
    @Environment(\.closeSheet) private var closeSheet
    @State private var picked: PersonalRule?

    var body: some View {
        ScrollView {
            CardList(spaced: false) {
                ForEach(PersonalRule.Kind.allCases, id: \.self) { kind in
                    Button { picked = fresh(kind) } label: {
                        CardRow(
                            CasyStrings.rulesKind(kind.rawValue), icon: ruleIcon(kind),
                            detail: CasyStrings.rulesKindDetail(kind.rawValue), chevron: true, wrap: true)
                    }
                    .buttonStyle(.cardRow)
                    .accessibilityIdentifier("rules.kind.\(kind.rawValue)")
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .casyPushedBar(CasyStrings.rulesNew, close: CasyStrings.cancel, action: closeSheet)
        .navigationDestination(item: $picked) { rule in
            RuleEditor(start: rule, isNew: true, finished: finished)
        }
    }
}

// MARK: - A rule's editor

/// One rule's settings, then how firm it is; Gem along the bottom, and for a
/// rule already kept, Slet regel last, asked first.
struct RuleEditor: View {
    let start: PersonalRule
    let isNew: Bool
    let finished: () -> Void
    /// For one only proposed so far: handed back changed, nothing kept.
    var change: ((PersonalRule) -> Void)?
    private let model = RulesModel.shared
    @Environment(\.closeSheet) private var closeSheet
    @State private var rule: PersonalRule
    @State private var busy = false
    @State private var failure: String?
    @State private var removing = false

    init(
        start: PersonalRule, isNew: Bool, finished: @escaping () -> Void, change: ((PersonalRule) -> Void)? = nil
    ) {
        self.start = start
        self.isNew = isNew
        self.finished = finished
        self.change = change
        _rule = State(initialValue: start)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let failure {
                    Notice(failure, tone: .error, bare: true).padding(.bottom, 12)
                }
                settings
                RulePreview(rule: rule)
                CardList(CasyStrings.rulesStrength) {
                    PickRow(
                        label: CasyStrings.rulesNever, detail: CasyStrings.rulesNeverDetail, picked: rule.strength == .never,
                        wrap: true, action: { rule.strength = .never }, leading: { EmptyView() }
                    )
                    .accessibilityIdentifier("rules.strength.never")
                    PickRow(
                        label: CasyStrings.rulesRather, detail: CasyStrings.rulesRatherDetail, picked: rule.strength == .rather,
                        wrap: true, action: { rule.strength = .rather }, leading: { EmptyView() }
                    )
                    .accessibilityIdentifier("rules.strength.rather")
                }
                if !isNew {
                    CardList {
                        Button { removing = true } label: {
                            CardRow(CasyStrings.rulesDelete, icon: "trash", tone: .danger)
                        }
                        .buttonStyle(.cardRow)
                        .accessibilityIdentifier("rules.delete")
                    }
                    .askFirst(
                        AskWords(message: CasyStrings.rulesDeleteAsk, confirm: CasyStrings.rulesDeleteConfirm),
                        isPresented: $removing
                    ) {
                        try await model.remove(start.id)
                        finished()
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .accessibilityIdentifier("rules.editor")
        .casyPushedBar(CasyStrings.rulesKind(rule.kind.rawValue), close: CasyStrings.cancel, action: closeSheet)
        .safeAreaInset(edge: .bottom) {
            FlowButton(busy: busy, action: save) { Text(change == nil ? CasyStrings.save : CasyStrings.tellUpdate) }
                .disabled(!changed)
                .accessibilityIdentifier("rules.save")
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
        }
    }

    /// A new rule can always be saved; a kept one once something changed.
    private var changed: Bool { isNew || rule != start }

    private func save() {
        if let change {
            change(rule)
            return finished()
        }
        busy = true
        failure = nil
        Task {
            defer { busy = false }
            do {
                try await model.put(rule)
                finished()
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    @ViewBuilder private var settings: some View {
        switch rule.kind {
        case .notBefore, .notAfter:
            CardList(CasyStrings.rulesTime, spaced: false) { TimeWheels(time: binding(\.time, "10:00")) }
            CardList(CasyStrings.rulesDays) { DayChips(days: binding(\.days, [6, 7])).padding(12) }
        case .dayFree:
            CardList(CasyStrings.rulesDays, spaced: false) { DayChips(days: binding(\.days, [7])).padding(12) }
        case .quiet:
            QuietCalendar(rule: $rule)
        case .buffer:
            CardList(CasyStrings.rulesRoom, spaced: false) {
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
                }.padding(10)
            }
        case .perWeek:
            WeeklyLimit(count: binding(\.max, 2))
        case .earlyStart, .restAfterLate:
            NightRule(rule: $rule)
        }
    }

    /// One of the rule's optional fields as a plain binding, with its value when unset.
    private func binding<T>(_ path: WritableKeyPath<PersonalRule, T?>, _ fallback: T) -> Binding<T> {
        Binding(get: { rule[keyPath: path] ?? fallback }, set: { rule[keyPath: path] = $0 })
    }
}

/// Hours and quarters on two wheels: "10:00" in and out.
private struct TimeWheels: View {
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
private struct DayChips: View {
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
    @State private var active: Bool?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
                    .background(Theme.card.color, in: RoundedRectangle(cornerRadius: 16))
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
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) { active = open ? nil : am }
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
            .background(Theme.card.color, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.primary.color.opacity(open ? 1 : 0), lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(am ? "rules.morning" : "rules.evening")
    }
}

private struct WeeklyLimit: View {
    @Binding var count: Int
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
        .background(Theme.card.color, in: RoundedRectangle(cornerRadius: 18))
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
            Text(ruleSummary(rule)).font(.subheadline.weight(.medium))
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
        .background(Theme.card.color, in: RoundedRectangle(cornerRadius: 18))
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
private struct RangeCalendar: View {
    @Binding var from: String
    @Binding var to: String
    var marked = false
    @State private var month: Int64
    @State private var anchor: Int64?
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

/// What a window says, in one line: "Fredag fra 17:00 til 23:00", "Lørdag og søndag hele dagen".
func windowSummary(_ window: AvailableWindow) -> String {
    CasyStrings.rulesWindowsSay(capitalize(daysPhrase(window.days)), from: window.start, to: window.end)
}

/// Its dates: "1. nov. til 30. nov.", or the one day.
func windowDetail(_ window: AvailableWindow) -> String {
    let from = formatDayMonth(noon(window.from), lang)
    return window.from == window.to ? from : CasyStrings.rulesWindowsRange(from, formatDayMonth(noon(window.to), lang))
}

/// A new window: this coming month's Fridays from 17:00, the usual "I can after work".
private func freshWindow() -> AvailableWindow {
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

/// One window: its dates, days and hours, and whether it frees what is never
/// skipped; Gem along the bottom, and for a window already kept, Slet tid last, asked first.
struct WindowEditor: View {
    let start: AvailableWindow
    let isNew: Bool
    let finished: () -> Void
    /// For one only proposed so far: handed back changed, nothing kept.
    var change: ((AvailableWindow) -> Void)?
    private let model = RulesModel.shared
    @Environment(\.closeSheet) private var closeSheet
    @State private var window: AvailableWindow
    @State private var endActive = false
    @State private var busy = false
    @State private var failure: String?
    @State private var removing = false

    init(
        start: AvailableWindow, isNew: Bool, finished: @escaping () -> Void, change: ((AvailableWindow) -> Void)? = nil
    ) {
        self.start = start
        self.isNew = isNew
        self.finished = finished
        self.change = change
        _window = State(initialValue: start)
    }

    private var hoursValid: Bool { window.wholeDay || (window.end ?? "") > (window.start ?? "") }
    private var changed: Bool { isNew || window != start }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let failure {
                    Notice(failure, tone: .error, bare: true).padding(.bottom, 12)
                }
                CardList(CasyStrings.rulesWindowsDates, spaced: false) {
                    RangeCalendar(from: $window.from, to: $window.to).padding(8)
                }
                CardList(CasyStrings.rulesDays) { DayChips(days: $window.days).padding(12) }
                CardList(CasyStrings.rulesWindowsHours) {
                    CardRow(CasyStrings.rulesWindowsWholeDay, icon: "sun") {
                        Toggle(CasyStrings.rulesWindowsWholeDay, isOn: wholeDay)
                            .labelsHidden()
                            .tint(Theme.primary.color)
                            .accessibilityIdentifier("rules.windows.wholeDay")
                    }
                    .accessibilityElement(children: .contain)
                    if !window.wholeDay { hours }
                }
                if !hoursValid {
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
                    .accessibilityElement(children: .contain)
                }
                if windowMeetsNeverRule(window, model.list ?? []) {
                    Notice(CasyStrings.rulesWindowsClash, tone: .info, bare: true)
                        .padding(.top, 12)
                        .accessibilityIdentifier("rules.windows.clash")
                }
                if !isNew {
                    CardList {
                        Button { removing = true } label: {
                            CardRow(CasyStrings.rulesWindowsDelete, icon: "trash", tone: .danger)
                        }
                        .buttonStyle(.cardRow)
                        .accessibilityIdentifier("rules.windows.delete")
                    }
                    .askFirst(
                        AskWords(message: CasyStrings.rulesWindowsDeleteAsk, confirm: CasyStrings.rulesDeleteConfirm),
                        isPresented: $removing
                    ) {
                        try await model.removeWindow(start.id)
                        finished()
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .accessibilityIdentifier("rules.windows.editor")
        .casyPushedBar(CasyStrings.rulesWindowsTitle, close: CasyStrings.cancel, action: closeSheet)
        .safeAreaInset(edge: .bottom) {
            FlowButton(busy: busy, action: save) { Text(change == nil ? CasyStrings.save : CasyStrings.tellUpdate) }
                .disabled(!changed || !hoursValid)
                .accessibilityIdentifier("rules.windows.save")
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
        }
    }

    /// Off: the hours come back as they were, or 17:00 to 23:00.
    private var wholeDay: Binding<Bool> {
        Binding(
            get: { window.wholeDay },
            set: { on in
                window.start = on ? nil : (start.start ?? "17:00")
                window.end = on ? nil : (start.end ?? "23:00")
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
        return Button { endActive = end } label: {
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

    private func save() {
        if let change {
            change(window)
            return finished()
        }
        busy = true
        failure = nil
        Task {
            defer { busy = false }
            do {
                try await model.put(window)
                finished()
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}
