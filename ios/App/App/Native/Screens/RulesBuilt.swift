import CasyAPI
import CasyCore
import CasyUI
import SwiftUI

// Rules built from tests (#292): a rule shown as one plain sentence with the
// real dates it is about, both written by the server from the rule itself, and
// each of its tests as a row to change or leave out. A test of a kind this app
// doesn't know is shown in the server's words and can only be left out.

private var lang: Lang { CasyStrings.language == "en" ? .en : .da }

/// "fre. 9. okt." for "2026-10-09", never broken over two lines.
private func shortDate(_ day: String) -> String {
    formatDate(day + "T12:00:00Z", lang).replacingOccurrences(of: " ", with: "\u{a0}")
}

// MARK: - Words

/// The line under a rule's sentence: the next days it is about.
func builtDetail(_ said: SaidRule) -> String {
    guard !said.next.isEmpty else { return CasyStrings.rulesBuilt("none") }
    return CasyStrings.rulesBuilt(said.only ? "left" : "next") + ": " + said.next.map(shortDate).joined(separator: ", ")
}

func builtIcon(_ rule: BuiltRule) -> String {
    switch rule.effect {
    case "never": "ban"
    case "rather": "hand"
    case "prefer": "star"
    default: "list-checks"
    }
}

private func factIcon(_ fact: String) -> String {
    switch fact {
    case "weekday": "calendar-days"
    case "clock": "clock"
    case "month", "dates", "yearly", "nth", "monthDay", "parity", "everyWeeks": "calendar-range"
    case "holiday": "flag"
    case "squeezed": "layers"
    case "dark": "moon"
    case "notice": "hourglass"
    case "group", "groupSize": "users"
    case "member": "user"
    default: "list-checks"
    }
}

/// What two readings of the same words don't agree on, as one example.
func doubtLine(_ doubt: RulesProposal.Doubt) -> String {
    let at = formatDate(doubt.at, lang) + (lang == .da ? " kl. " : " at ") + formatTime(doubt.at)
    return doubt.group.map { CasyStrings.rulesBuilt("differWith", at, $0) } ?? CasyStrings.rulesBuilt("differ", at)
}

// MARK: - A rule and its parts

/// The sentence and its dates, then the tests in the order they are said, as
/// the editor shows them and the AI's filling in plays them.
struct BuiltRuleParts: View {
    let said: SaidRule
    /// How many of the tests have been put in so far; nil for all of them.
    var shown: Int?
    var busy = false
    var edit: (SaidRule.Test) -> Void = { _ in }
    var drop: (SaidRule.Test) -> Void = { _ in }
    var setEffect: (String) -> Void = { _ in }
    @Environment(\.ruleFill) private var fill

    private struct Section: Identifiable {
        let id: String
        let title: String
        var tests: [(index: Int, test: SaidRule.Test)]
    }

    /// One section for each list of tests that must all fit at once.
    private var sections: [Section] {
        var out: [Section] = []
        for (index, test) in said.tests.enumerated() where index < shown ?? .max {
            let id = "\(test.in)-\(test.all)"
            if let i = out.firstIndex(where: { $0.id == id }) {
                out[i].tests.append((index, test))
            } else {
                let key = test.in == "except" ? "except" : test.all == 0 ? "when" : "orWhen"
                out.append(Section(id: id, title: CasyStrings.rulesBuilt(key), tests: [(index, test)]))
            }
        }
        return out
    }

    /// It holds at all times but the exceptions.
    private var always: Bool { said.rule.any.allSatisfy(\.isEmpty) }

    /// A rule must ask for something: its last test is changed, or the rule deleted.
    private func canDrop(_ test: SaidRule.Test) -> Bool {
        test.in == "except" ? !always || said.rule.except.count > 1 || said.rule.except[0].count > 1
            : said.rule.any.count > 1 || said.rule.any[0].count > 1
    }

    var body: some View {
        sentence
        if always, shown == nil || shown! > 0 {
            CardList(CasyStrings.rulesBuilt("when")) { CardRow(CasyStrings.rulesBuilt("always"), icon: "calendar-days") }
        }
        ForEach(sections) { section in
            CardList(
                section.title,
                footnote: section.tests.count > 1 ? CasyStrings.rulesBuilt("together") : nil
            ) {
                ForEach(section.tests, id: \.index) { row($0.index, $0.test) }
            }
            .transition(.opacity)
        }
        CardList(CasyStrings.rulesBuilt("effect")) {
            effect("never", CasyStrings.rulesNever, CasyStrings.rulesNeverDetail)
            effect("rather", CasyStrings.rulesRather, CasyStrings.rulesRatherDetail)
            effect("prefer", CasyStrings.rulesBuilt("prefer"), CasyStrings.rulesBuilt("prefer.detail"))
        }
        .id(RulePart.strength)
    }

    /// The rule as it will be kept. While it is filled in, its words come with the tests.
    private var sentence: some View {
        let words = said.say.split(separator: " ")
        let part = shown.map { said.tests.isEmpty ? words.count : words.count * $0 / said.tests.count } ?? words.count
        let (here, coming) = (words.prefix(part).joined(separator: " "), words.dropFirst(part).joined(separator: " "))
        return VStack(alignment: .leading, spacing: 10) {
            Text("\(Text(here))\(Text(coming.isEmpty ? "" : " " + coming).foregroundStyle(.clear))")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.foreground.color)
                .fixedSize(horizontal: false, vertical: true)
                .opacity(busy ? 0.45 : 1)
                .accessibilityIdentifier("rules.built.say")
            if shown == nil || part == words.count {
                dates
            }
            if said.leavesNothing {
                Notice(CasyStrings.rulesBuilt("leavesNothing"), tone: .warning, bare: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Theme.card.color, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(alignment: .topTrailing) {
            if busy { ProgressView().controlSize(.small).padding(12) }
        }
    }

    @ViewBuilder private var dates: some View {
        if said.next.isEmpty {
            Text(CasyStrings.rulesBuilt("none"))
                .font(.system(size: 13))
                .foregroundStyle(Theme.mutedForeground.color)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text(CasyStrings.rulesBuilt(said.only ? "left" : "next"))
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.mutedForeground.color)
                WrapLayout(spacing: 6) {
                    ForEach(said.next, id: \.self) { day in
                        Text(shortDate(day))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.foreground.color)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Theme.secondary.color, in: Capsule())
                    }
                }
            }
            .opacity(busy ? 0.45 : 1)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("rules.built.dates")
        }
    }

    private func row(_ index: Int, _ place: SaidRule.Test) -> some View {
        let fact = said.rule[place]?.fact ?? ""
        let known = TestEditor.facts.contains(fact)
        let title = capitalize(place.text)
        return CardRow(title, icon: factIcon(fact)) {
            if known {
                LucideIcon("pencil", size: 16)
                    .foregroundStyle(Theme.mutedForeground.color)
                    .accessibilityHidden(true)
            }
            if canDrop(place) {
                RowIconButton(icon: "x", label: CasyStrings.rulesTellDrop(title)) { drop(place) }
                    .accessibilityIdentifier("rules.built.test.\(index).drop")
            }
        }
        .environment(\.cardRowWrapsLabel, true)
        .contentShape(Rectangle())
        .onTapGesture { if known { edit(place) } }
        .accessibilityAction(named: CasyStrings.rulesTellEdit) { if known { edit(place) } }
        .litRow(fill?.part == .test(index))
        .id(RulePart.test(index))
        .disabled(busy)
    }

    private func effect(_ value: String, _ label: String, _ detail: String) -> some View {
        // While it is filled in, the pick comes last.
        let picked = said.rule.effect == value && (shown == nil || fill?.part == .strength)
        return PickRow(
            label: label, detail: detail, picked: picked, wrap: true, action: { setEffect(value) },
            leading: { EmptyView() }
        )
        .litRow(fill?.part == .strength && picked)
        .disabled(busy)
        .accessibilityIdentifier("rules.built.effect.\(value)")
    }
}

/// One built rule: its sentence, its tests to change or leave out, and what it
/// does. Every change is said again by the server before it can be saved, so
/// the sentence and the dates are always the rule's own.
struct BuiltEditor: View {
    let start: SaidRule
    let isNew: Bool
    let finished: () -> Void
    /// For one only proposed so far: handed back changed, nothing kept.
    var change: ((SaidRule) -> Void)?
    private let model = RulesModel.shared
    @Environment(\.closeSheet) private var closeSheet
    @State private var said: SaidRule
    @State private var saying: Task<Void, Never>?
    @State private var busy = false
    @State private var failure: String?
    @State private var editing: SaidRule.Test?
    @State private var removing = false

    init(start: SaidRule, isNew: Bool, finished: @escaping () -> Void, change: ((SaidRule) -> Void)? = nil) {
        self.start = start
        self.isNew = isNew
        self.finished = finished
        self.change = change
        _said = State(initialValue: start)
    }

    private var changed: Bool { said.rule != start.rule }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let failure { Notice(failure, tone: .error, bare: true).padding(.bottom, 12) }
                BuiltRuleParts(
                    said: said, busy: saying != nil, edit: { editing = $0 },
                    drop: { place in say { $0[place] = nil } }, setEffect: { value in say { $0.effect = value } })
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
                        try await model.removeBuilt(start.id)
                        finished()
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .accessibilityIdentifier("rules.built.editor")
        .casyPushedBar(CasyStrings.rulesBuilt("title"), close: CasyStrings.cancel, action: closeSheet)
        .safeAreaInset(edge: .bottom) {
            FlowButton(busy: busy, action: save) { Text(change == nil ? CasyStrings.save : CasyStrings.tellUpdate) }
                .disabled(saying != nil || !changed)
                .accessibilityIdentifier("rules.save")
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
        }
        .navigationDestination(item: $editing) { place in
            if let test = said.rule[place] {
                TestEditor(start: test) { new in
                    editing = nil
                    if new != test { say { $0[place] = new } }
                }
            }
        }
    }

    /// The rule changed and said again; as it was when it can't be like that.
    private func say(_ edit: (inout BuiltRule) -> Void) {
        var rule = said.rule
        edit(&rule)
        guard rule != said.rule, saying == nil else { return }
        failure = nil
        saying = Task {
            defer { saying = nil }
            do {
                guard let api = await Native.api(), let new = try await api.sayBuiltRule(rule) else {
                    return failure = CasyStrings.rulesBuilt("sayFailed")
                }
                withAnimation(.smooth(duration: 0.25)) { said = new }
            } catch APIError.failed(status: 400, _) {
                failure = CasyStrings.rulesBuilt("notThatWay")
            } catch {
                failure = CasyStrings.rulesBuilt("sayFailed")
            }
        }
    }

    private func save() {
        if let change {
            change(said)
            return finished()
        }
        busy = true
        failure = nil
        Task {
            defer { busy = false }
            do {
                try await model.put(said.rule)
                finished()
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}

// MARK: - One test

/// The settings of one test, by its kind (`Test` in `_shared/builtRules.ts`,
/// with its limits); Opdater hands it back.
struct TestEditor: View {
    /// The kinds this app has settings for.
    static let facts: Set<String> = [
        "weekday", "clock", "month", "dates", "yearly", "nth", "monthDay", "parity", "everyWeeks", "holiday",
        "squeezed", "dark", "notice", "group", "member", "groupSize",
    ]

    let start: RuleTest
    let done: (RuleTest) -> Void
    @Environment(\.closeSheet) private var closeSheet
    @State private var test: RuleTest

    init(start: RuleTest, done: @escaping (RuleTest) -> Void) {
        self.start = start
        self.done = done
        _test = State(initialValue: start)
    }

    /// The kinds whose opposite is another pick ("not on Mondays" is the other days).
    private var turnsByPicking: Bool { ["weekday", "month", "clock", "parity", "groupSize"].contains(test.fact) }

    private var valid: Bool {
        switch test.fact {
        case "weekday": (1..<7).contains(test[numbers: "days"].count)
        case "month": (1..<12).contains(test[numbers: "months"].count)
        case "clock": test["from"] != test["to"]
        case "nth": !test[numbers: "nth"].isEmpty
        case "group": !test[strings: "groups"].isEmpty
        case "member": !test[strings: "people"].isEmpty
        case "monthDay":
            // "From the 25th to the last" is fine; backwards within the same end is not.
            if let from = test[number: "from"], let to = test[number: "to"] {
                (from > 0) == (to > 0) ? from <= to : from > 0
            } else { false }
        default: true
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                settings
                if !turnsByPicking {
                    CardList(spaced: !["squeezed", "dark"].contains(test.fact)) {
                        CardRow(
                            CasyStrings.rulesBuilt("opposite"), icon: "diff",
                            detail: CasyStrings.rulesBuilt("opposite.detail")
                        ) {
                            Toggle(CasyStrings.rulesBuilt("opposite"), isOn: $test.not)
                                .labelsHidden()
                                .tint(Theme.primary.color)
                                .accessibilityIdentifier("rules.test.not")
                        }
                        .accessibilityElement(children: .contain)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .accessibilityIdentifier("rules.test.editor")
        .casyPushedBar(CasyStrings.rulesBuilt("fact.\(test.fact)"), close: CasyStrings.cancel, action: closeSheet)
        .safeAreaInset(edge: .bottom) {
            FlowButton(action: { done(test) }) { Text(CasyStrings.tellUpdate) }
                .disabled(!valid || test == start)
                .accessibilityIdentifier("rules.test.save")
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
        }
    }

    @ViewBuilder private var settings: some View {
        switch test.fact {
        case "weekday":
            CardList(spaced: false) { DayChips(days: $test[numbers: "days"]).padding(12) }
        case "month":
            CardList(spaced: false) { MonthChips(months: $test[numbers: "months"]).padding(12) }
        case "clock":
            CardList(footnote: CasyStrings.rulesBuilt("clock.footnote"), spaced: false) {
                ClockSpan(from: text("from", "05:00"), to: text("to", "05:00"))
            }
        case "dates":
            CardList(spaced: false) { RangeCalendar(from: text("from", ""), to: text("to", "")).padding(8) }
        case "yearly":
            CardList(spaced: false) { YearlyDates(test: $test).padding(8) }
        case "nth":
            CardList(spaced: false) {
                ForEach([1, 2, 3, 4, 5, -1], id: \.self) { n in
                    many(CasyStrings.rulesBuilt(n == -1 ? "nth.last" : "nth.\(n)"), n, $test[numbers: "nth"])
                }
            }
        case "monthDay":
            CardList(CasyStrings.rulesFrom, spaced: false) { monthDay("from") }
            CardList(CasyStrings.rulesTo) { monthDay("to") }
        case "parity":
            CardList(spaced: false) {
                PickRow(CasyStrings.rulesBuilt("odd"), picked: test[flag: "odd"]) { test[flag: "odd"] = true }
                PickRow(CasyStrings.rulesBuilt("even"), picked: !test[flag: "odd"]) { test[flag: "odd"] = false }
            }
        case "everyWeeks":
            CardList(spaced: false) { stepper("every", CasyStrings.rulesBuilt("every"), 2...12) }
            CardList(CasyStrings.rulesBuilt("first")) { StartDay(day: text("from", "")).padding(8) }
        case "holiday":
            CardList(spaced: false) {
                ForEach(["on", "before", "after"], id: \.self) { when in
                    PickRow(CasyStrings.rulesBuilt("holiday.\(when)"), picked: test["when"] == when) { test["when"] = when }
                }
            }
            CardList(CasyStrings.rulesBuilt("holiday.which")) {
                PickRow(CasyStrings.rulesBuilt("holiday.all"), picked: test[strings: "names"].isEmpty) {
                    test[strings: "names"] = []
                }
                ForEach(["newYear", "easter", "ascension", "whitsun", "christmas"], id: \.self) { name in
                    many(CasyStrings.rulesBuilt("holiday.\(name)"), name, $test[strings: "names"])
                }
            }
        case "notice":
            CardList(spaced: false) { stepper("days", CasyStrings.rulesBuilt("noticeDays"), 1...366) }
        case "groupSize":
            CardList(spaced: false) {
                stepper("min", CasyStrings.rulesBuilt("min"), 1...(test[number: "max"] ?? 20))
                stepper("max", CasyStrings.rulesBuilt("max"), (test[number: "min"] ?? 1)...20)
            }
        case "group": WhoRows(people: false, picked: $test[strings: "groups"])
        case "member": WhoRows(people: true, picked: $test[strings: "people"])
        default: EmptyView()
        }
    }

    private func text(_ key: String, _ fallback: String) -> Binding<String> {
        Binding(get: { test[key] ?? fallback }, set: { test[key] = $0 })
    }

    private func stepper(_ key: String, _ label: String, _ range: ClosedRange<Int>) -> some View {
        let value = Binding(get: { test[number: key] ?? range.lowerBound }, set: { test[number: key] = $0 })
        return CardRow(label, value: "\(value.wrappedValue)", leading: { EmptyView() }) {
            Stepper(label, value: value, in: range).labelsHidden().accessibilityIdentifier("rules.test.\(key)")
        }
        .accessibilityElement(children: .contain)
    }

    private func monthDay(_ key: String) -> some View {
        Picker("", selection: Binding(get: { test[number: key] ?? 1 }, set: { test[number: key] = $0 })) {
            ForEach(Array(1...31) + (1...10).map { -$0 }, id: \.self) { day in
                Text(
                    day == -1 ? CasyStrings.rulesBuilt("day.last")
                        : CasyStrings.rulesBuilt(day < 0 ? "day.fromLast" : "day", abs(day))
                ).tag(day)
            }
        }
        .pickerStyle(.wheel)
        .frame(height: 120)
        .accessibilityIdentifier("rules.test.\(key)")
    }
}

/// A row that goes on and off a list of picks.
@MainActor private func many<T: Equatable>(_ label: String, _ value: T, _ list: Binding<[T]>) -> some View {
    let picked = list.wrappedValue.contains(value)
    return PickRow(label, picked: picked) {
        if picked { list.wrappedValue.removeAll { $0 == value } } else { list.wrappedValue.append(value) }
    }
}

/// The twelve months, four to a row; at least one stays on.
private struct MonthChips: View {
    @Binding var months: [Int]

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
            ForEach(1...12, id: \.self) { m in
                let on = months.contains(m)
                let day = String(format: "2026-%02d-15T12:00:00Z", m)
                Button {
                    if !on { months = (months + [m]).sorted() } else if months.count > 1 { months.removeAll { $0 == m } }
                } label: {
                    Text(formatMonthYear(day, lang).split(separator: " ").first.map(String.init) ?? "")
                        .font(.system(size: 14, weight: on ? .semibold : .medium))
                        .foregroundStyle(on ? Theme.primaryForeground.color : Theme.mutedForeground.color)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(
                            on ? Theme.primary.color : Theme.secondary.color,
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(monthYear(parseInstant(day) ?? 0, lang).split(separator: " ").first ?? ""))
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("rules.month.\(m)")
            }
        }
    }
}

/// Fra and Til side by side, the one picked on the wheels below.
private struct ClockSpan: View {
    @Binding var from: String
    @Binding var to: String
    @State private var end = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                tile(false)
                tile(true)
            }
            .padding(12)
            TimeWheels(time: end ? $to : $from).id(end)
        }
    }

    private func tile(_ isEnd: Bool) -> some View {
        let picked = end == isEnd
        return Button { end = isEnd } label: {
            VStack(spacing: 2) {
                Text(isEnd ? CasyStrings.rulesTo : CasyStrings.rulesFrom).font(.subheadline)
                Text(isEnd ? to : from).font(.title3.bold().monospacedDigit())
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .foregroundStyle(picked ? Theme.primary.color : Theme.foreground.color)
            .background(Theme.secondary.color, in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12).stroke(Theme.primary.color.opacity(picked ? 1 : 0), lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(picked ? .isSelected : [])
        .accessibilityIdentifier(isEnd ? "rules.test.to" : "rules.test.from")
    }
}

/// The same days every year ("12-24" to "01-01"), picked on this year's calendar.
private struct YearlyDates: View {
    @Binding var test: RuleTest
    @State private var from: String
    @State private var to: String

    init(test: Binding<RuleTest>) {
        _test = test
        let year = localDate(Native.now, appTimeZone).year
        let (start, end) = (test.wrappedValue["from"] ?? "01-01", test.wrappedValue["to"] ?? "01-01")
        _from = State(initialValue: "\(year)-\(start)")
        _to = State(initialValue: "\(end < start ? year + 1 : year)-\(end)")
    }

    var body: some View {
        RangeCalendar(from: $from, to: $to)
            .onChange(of: from) { test["from"] = String(from.suffix(5)) }
            .onChange(of: to) { test["to"] = String(to.suffix(5)) }
    }
}

/// The day every second or third week is counted from.
private struct StartDay: View {
    @Binding var day: String

    var body: some View {
        DatePicker(
            "",
            selection: Binding(
                get: { Date(timeIntervalSince1970: Double(parseInstant(day + "T12:00:00Z") ?? Native.now) / 1000) },
                set: { day = dayKey(Int64($0.timeIntervalSince1970 * 1000), appTimeZone) }),
            displayedComponents: .date
        )
        .datePickerStyle(.graphical)
        .labelsHidden()
        .tint(Theme.primary.color)
        .environment(\.timeZone, TimeZone(identifier: appTimeZone) ?? .current)
        .environment(\.locale, Locale(identifier: lang == .da ? "da_DK" : "en_GB"))
    }
}

/// Your groups, or the people in them, to pick from.
private struct WhoRows: View {
    let people: Bool
    @Binding var picked: [String]
    @State private var all: [(id: String, name: String)]?
    @State private var failed = false

    var body: some View {
        SwiftUI.Group {
            if let all {
                CardList(spaced: false) {
                    ForEach(all, id: \.id) { many($0.name, $0.id, $picked) }
                }
            } else if failed {
                Notice(CasyStrings.groupsLoadFailed, tone: .error, bare: true)
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 80)
            }
        }
        .task {
            guard let groups = try? await Native.api()?.groups().filter({ !$0.isHidden }) else { return failed = true }
            guard people else { return all = groups.map { ($0.id, $0.name) } }
            var seen: Set<String> = []
            all = groups.flatMap(\.members)
                .filter { !$0.isYou && seen.insert($0.profileId).inserted }
                .map { ($0.profileId, $0.name) }
                .sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
        }
    }
}

// MARK: - More than one way to read it

/// What was said, read in more than one way: each as a row with what it would
/// do, and a time they don't agree on. A tap takes that one.
struct RuleChoices: View {
    let readings: [RulesProposal.Reading]
    let doubt: RulesProposal.Doubt?
    let pick: (RulesProposal.Reading) -> Void

    var body: some View {
        CardList(CasyStrings.rulesBuilt("choose"), footnote: doubt.map(doubtLine), spaced: false) {
            ForEach(Array(readings.enumerated()), id: \.offset) { i, reading in
                Button { pick(reading) } label: {
                    CardRow(lines(reading), detail: detail(reading), chevron: true, wrap: true)
                }
                .buttonStyle(.cardRow)
                .environment(\.cardRowWrapsLabel, true)
                .accessibilityIdentifier("rules.choice.\(i)")
            }
        }
    }

    private func lines(_ r: RulesProposal.Reading) -> String {
        let all =
            r.built.map(\.say) + r.rules.map { ruleSummary($0) + " (" + ruleDetail($0) + ")" }
            + r.windows.map { CasyStrings.rulesWindowsTitle + ": " + windowSummary($0) }
        return all.isEmpty ? r.message ?? "" : all.joined(separator: "\n")
    }

    /// The dates, when it is one rule they can be said of.
    private func detail(_ r: RulesProposal.Reading) -> String? {
        r.built.count == 1 && r.rules.isEmpty && r.windows.isEmpty ? builtDetail(r.built[0]) : nil
    }
}
