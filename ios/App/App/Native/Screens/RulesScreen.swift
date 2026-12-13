import CasyAPI
import CasyCore
import CasyUI
import SwiftUI

/// Your personal rules (#66), read as Dine regler opens and saved whole: the
/// server checks them and turns them into busy time in every group search.
@MainActor @Observable
final class RulesModel {
    static let shared = RulesModel()

    private(set) var list: [PersonalRule]?
    private(set) var failure: String?

    func load() async {
        guard let api = await Native.api() else { return }
        do {
            list = try await api.personalRules(errorMessage: CasyStrings.rulesLoadFailed)
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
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
        list = try await api.savePersonalRules(rules, errorMessage: CasyStrings.rulesSaveFailed)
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
private func ruleDetail(_ rule: PersonalRule) -> String {
    let firm = rule.strength == .never ? CasyStrings.rulesNever : CasyStrings.rulesRather
    switch rule.kind {
    case .notBefore, .notAfter: return capitalize(daysPhrase(rule.days ?? [])) + " · " + firm
    default: return firm
    }
}

private func icon(_ kind: PersonalRule.Kind) -> String {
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
    case .earlyStart, .restAfterLate: PersonalRule(kind: kind)
    }
}

// MARK: - Dine regler

/// Dine regler, pushed inside Profil: each rule as a row (a tap changes it),
/// Tilføj regel after them, and what the rules promise under the list.
struct RulesScreen: View {
    private let model = RulesModel.shared
    @Environment(\.closeSheet) private var closeSheet
    @State private var adding = false
    @State private var editing: PersonalRule?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let failure = model.failure {
                    Notice(failure, tone: .error, bare: true).padding(.bottom, 12)
                }
                CardList(footnote: CasyStrings.rulesFootnote, spaced: false) {
                    ForEach(Array((model.list ?? []).enumerated()), id: \.element.id) { i, rule in
                        Button { editing = rule } label: {
                            CardRow(ruleSummary(rule), icon: icon(rule.kind), detail: ruleDetail(rule), chevron: true)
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
        .navigationDestination(item: $editing) { rule in
            RuleEditor(start: rule, isNew: false, finished: { editing = nil })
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
                            CasyStrings.rulesKind(kind.rawValue), icon: icon(kind),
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
private struct RuleEditor: View {
    let start: PersonalRule
    let isNew: Bool
    let finished: () -> Void
    private let model = RulesModel.shared
    @Environment(\.closeSheet) private var closeSheet
    @State private var rule: PersonalRule
    @State private var busy = false
    @State private var failure: String?
    @State private var removing = false

    init(start: PersonalRule, isNew: Bool, finished: @escaping () -> Void) {
        self.start = start
        self.isNew = isNew
        self.finished = finished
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
            FlowButton(busy: busy, action: save) { Text(CasyStrings.save) }
                .disabled(!changed)
                .accessibilityIdentifier("rules.save")
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
        }
    }

    /// A new rule can always be saved; a kept one once something changed.
    private var changed: Bool { isNew || rule != start }

    private func save() {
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
            CardList(spaced: false) {
                DateRow(label: CasyStrings.rulesFrom, day: binding(\.from, ""), id: "rules.from")
                DateRow(label: CasyStrings.rulesTo, day: binding(\.to, ""), id: "rules.to")
                CardRow(CasyStrings.rulesEveningsOnly, detail: CasyStrings.rulesEveningsOnlyDetail) {
                    EmptyView()
                } trailing: {
                    Toggle("", isOn: binding(\.evenings, false))
                        .labelsHidden()
                        .tint(Theme.primary.color)
                        .accessibilityLabel(CasyStrings.rulesEveningsOnly)
                        .accessibilityIdentifier("rules.evenings")
                }
            }
            .onChange(of: rule.from) { _, from in
                // The end never before the start.
                if let from, let to = rule.to, to < from { rule.to = from }
            }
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
            CardList(spaced: false) {
                CardRow(CasyStrings.rulesPerWeekRow, value: "\(rule.max ?? 2)") {
                    EmptyView()
                } trailing: {
                    Stepper("", value: binding(\.max, 2), in: 1...14).labelsHidden()
                        .accessibilityIdentifier("rules.max")
                }
            }
        case .earlyStart, .restAfterLate:
            Text(CasyStrings.rulesKindDetail(rule.kind.rawValue))
                .font(.system(size: 15))
                .foregroundStyle(Theme.foreground.color)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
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
                ForEach(0..<24, id: \.self) { Text(String(format: "%02d", $0)).tag($0) }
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

/// A day ("2026-12-01") picked with iOS's own compact date picker, in Danish time.
private struct DateRow: View {
    let label: String
    @Binding var day: String
    let id: String

    private static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: appTimeZone)!
        return c
    }

    private var date: Binding<Date> {
        Binding(
            get: {
                let parts = day.split(separator: "-").compactMap { Int($0) }
                guard parts.count == 3 else { return Date() }
                return Self.calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
                    ?? Date()
            },
            set: {
                let c = Self.calendar.dateComponents([.year, .month, .day], from: $0)
                day = String(format: "%04d-%02d-%02d", c.year ?? 2026, c.month ?? 1, c.day ?? 1)
            })
    }

    var body: some View {
        CardRow(label) {
            EmptyView()
        } trailing: {
            // The date in the app's own words, iOS's picker invisible over it so a
            // tap still opens its calendar: iOS's own label wrote a date the app set
            // as "19.12.2026" beside one it hadn't as "6. dec. 2026".
            Text(formatDayMonthYear(noon(day), lang))
                .font(.system(size: 17))
                .foregroundStyle(Theme.foreground.color)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Theme.secondary.color, in: Capsule())
                .overlay {
                    DatePicker("", selection: date, displayedComponents: .date)
                        .labelsHidden()
                        .environment(\.timeZone, TimeZone(identifier: appTimeZone)!)
                        .environment(\.locale, Locale(identifier: lang == .en ? "en_GB" : "da_DK"))
                        .opacity(0.02)
                        .accessibilityIdentifier(id)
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
        case .notBefore, .dayFree:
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
                switch rule.kind {
                case .quiet: quietRange
                case .perWeek: week
                case .earlyStart:
                    HStack(spacing: 10) {
                        tile("moon.stars.fill", CasyStrings.rulesPreview("night"), "22:00", protected: true)
                        Image(systemName: "arrow.right")
                        tile("sunrise.fill", CasyStrings.rulesPreview("work"), "08:00")
                    }
                case .restAfterLate:
                    VStack(spacing: 8) {
                        evening(5, "calendar", CasyStrings.rulesPreview("end") + " 23:30")
                        evening(6, "bed.double.fill", CasyStrings.rulesPreview("free") + " 17:00 – 05:00")
                    }
                default: EmptyView()
                }
                Text(CasyStrings.rulesPreview(rule.kind == .quiet && rule.evenings == true ? "evenings" : rule.kind.rawValue))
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

    private var accent: Color { Theme.primary.color }

    private func tile(_ icon: String, _ label: String, _ time: String, protected: Bool = false) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.title).foregroundStyle(accent)
            Text(label).font(.subheadline)
            Text(time).font(.title2.bold().monospacedDigit())
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(protected ? accent.opacity(0.14) : Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 16))
    }

    private func evening(_ day: Int, _ icon: String, _ detail: String) -> some View {
        HStack {
            Image(systemName: icon).font(.title2).foregroundStyle(accent).frame(width: 32)
            Text(weekday(day).capitalized)
            Spacer()
            Text(detail).bold().monospacedDigit()
        }
        .font(.body)
        .padding(12)
        .background(day == 6 ? accent.opacity(0.14) : Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
    }

    private var week: some View {
        let count = rule.max ?? 2
        // Distribute example plans across the week before adding a second on any day.
        let order = [1, 4, 6, 2, 0, 5, 3]
        return VStack(spacing: 12) {
            HStack(spacing: 5) {
                ForEach(0..<7, id: \.self) { day in
                    VStack(spacing: 5) {
                        Text(weekday(day + 1).prefix(1).uppercased()).font(.subheadline.bold())
                        ForEach(0..<2, id: \.self) { row in
                            let filled = order[day] + row * 7 < count
                            Capsule().fill(filled ? accent : Color.secondary.opacity(0.15))
                                .frame(height: 13)
                                .overlay {
                                    if filled { Image(systemName: "checkmark").font(.caption2.bold()).foregroundStyle(.white) }
                                }
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .animation(reduceMotion ? nil : .smooth, value: count)
            Text("\(count) / \(count) · " + CasyStrings.rulesPreview("full"))
                .font(.headline.monospacedDigit())
        }
        .padding(14)
        .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
    }

    private var quietRange: some View {
        let evenings = rule.evenings == true
        let days = visibleDays
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 7), spacing: 6) {
            ForEach(days.indices, id: \.self) { i in
                if let day = days[i] {
                    VStack(spacing: 4) {
                        Text(String(day)).font(.body.bold().monospacedDigit())
                        Image(systemName: evenings ? "moon.fill" : "sun.max.fill")
                            .font(.subheadline)
                            .foregroundStyle(accent)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .background(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 10).fill(accent.opacity(0.16))
                            .frame(height: evenings ? 26 : 58)
                    }
                } else {
                    Text("…")
                }
            }
        }
        .animation(reduceMotion ? nil : .smooth, value: evenings)
        .accessibilityHidden(true)
    }

    // Keep both ends visible even for a long break, without walking the whole range.
    private var visibleDays: [Int?] {
        guard let from = rule.from, let to = rule.to,
              let start = parseInstant(noon(from)), let end = parseInstant(noon(to)), start <= end else { return [] }
        func number(_ date: Int64) -> Int? { Int(dayKey(date, appTimeZone).suffix(2)) }
        var result: [Int?] = []
        for offset in 0..<14 {
            let date = addDays(start, offset, appTimeZone)
            if date > end { break }
            result.append(number(date))
        }
        if addDays(start, 14, appTimeZone) <= end {
            return Array(result.prefix(7)) + [nil] + (-5...0).map { number(addDays(end, $0, appTimeZone)) }
        }
        return result
    }
}
