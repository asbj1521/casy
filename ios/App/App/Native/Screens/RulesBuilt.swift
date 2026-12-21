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
    if said.depends == "people" { return CasyStrings.rulesBuilt("people") }
    if said.depends == "days" { return CasyStrings.rulesBuilt("days") }
    if said.depends == "calendar" { return CasyStrings.rulesBuilt("calendar") }
    if said.depends == "event" { return CasyStrings.rulesBuilt("event") }
    if said.depends == "answer" { return CasyStrings.rulesBuilt("answer") }
    if said.depends == "weather" { return CasyStrings.rulesWeather("weather") }
    if said.depends == "town" { return CasyStrings.rulesWeather("missing") }
    if said.depends == "winterWeek" { return CasyStrings.rulesSchool("missing") }
    guard !said.next.isEmpty else { return CasyStrings.rulesBuilt("none") }
    return CasyStrings.rulesBuilt(said.only ? "left" : "next") + ": " + said.next.map(shortDate).joined(separator: ", ")
}

/// The line under a period's name (#293): its days in words, and the next of them.
func stateDetail(_ said: SaidState) -> String {
    guard !said.state.when.isEmpty else { return CasyStrings.rulesBuilt("days") }
    // The rule that asks about it already shows the next days.
    return capitalize(said.say)
}

extension RuleTest {
    /// Whether it is about the winter holiday (#298), alone or among the others.
    var asksWinter: Bool {
        fact == "schoolHoliday" && (self[strings: "names"].isEmpty || self[strings: "names"].contains("winter"))
    }
}

extension RuleState {
    var asksWinter: Bool { when.joined().contains(where: \.asksWinter) }
}

extension BuiltRule {
    var asksWinter: Bool { (any + except).joined().contains(where: \.asksWinter) }

    /// Whether it asks about a named thing, which only this phone can find (#301).
    var asksPhone: Bool { (any + except).joined().contains { $0.fact == "named" } }

    /// Whether it asks about the weather (#297), so we must know which town.
    var asksWeather: Bool {
        (any + except).joined().contains { ["sky", "temperature", "wind"].contains($0.fact) }
    }

    /// Whether it asks about this period.
    func asks(about state: String) -> Bool {
        (any + except).joined().contains { $0.fact == "state" && $0["state"] == state }
    }
}

func builtIcon(_ rule: BuiltRule) -> String {
    switch rule.effect {
    case "never": "ban"
    case "rather": "hand"
    case "prefer": "star"
    case "ask": "circle-question-mark"
    case "tell": "bell"
    default: "list-checks"
    }
}

private func factIcon(_ fact: String) -> String {
    switch fact {
    case "weekday": "calendar-days"
    case "clock": "clock"
    case "month", "dates", "yearly", "nth", "monthDay", "parity", "everyWeeks", "state": "calendar-range"
    case "holiday": "flag"
    case "schoolHoliday": "backpack"
    case "squeezed": "layers"
    case "dark": "moon"
    case "notice": "hourglass"
    case "group", "groupSize", "comingCount": "users"
    case "member", "coming", "knownComing": "user"
    case "workDay": "calendar-days"
    case "emptyDay", "keepFree": "calendar-x"
    case "near", "earlyNext", "lateBefore": "clock"
    case "already", "row": "list-checks"
    case "away": "plane"
    case "named": "calendar-days"
    case "event": "sparkles"
    case "place": "map-pin"
    case "length": "hourglass"
    case "repeats": "refresh-cw"
    case "by": "user"
    case "answer": "circle-question-mark"
    case "sky": "cloud-sun"
    case "temperature": "thermometer"
    case "wind": "wind"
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
                ForEach(section.tests, id: \.index) { index, place in
                    TestRow(
                        index: index, text: place.text, fact: said.rule[place]?.fact ?? "", busy: busy,
                        edit: { edit(place) }, drop: canDrop(place) ? { drop(place) } : nil)
                }
            }
            .transition(.opacity)
        }
        CardList(CasyStrings.rulesBuilt("effect")) {
            effect("never", CasyStrings.rulesNever, CasyStrings.rulesNeverDetail)
            effect("rather", CasyStrings.rulesRather, CasyStrings.rulesRatherDetail)
            effect("prefer", CasyStrings.rulesBuilt("prefer"), CasyStrings.rulesBuilt("prefer.detail"))
            effect("ask", CasyStrings.rulesBuilt("ask"), CasyStrings.rulesBuilt("ask.detail"))
            effect("tell", CasyStrings.rulesBuilt("tell"), CasyStrings.rulesBuilt("tell.detail"))
        }
        .id(RulePart.strength)
        if said.depends == "people", shown == nil {
            Text(CasyStrings.rulesBuilt("people.footnote"))
                .font(.system(size: 12))
                .foregroundStyle(Theme.mutedForeground.color)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
                .padding(.top, 8)
        }
    }

    /// What its days wait for, when showing any would say nothing.
    private var waits: String? {
        switch said.depends {
        case "days", "calendar", "answer", "weather", "town": builtDetail(said)
        // The other holidays in it are known.
        case "winterWeek" where said.next.isEmpty: builtDetail(said)
        default: nil
        }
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
                NextDays(
                    title: CasyStrings.rulesBuilt(
                        said.depends == "people" || said.depends == "event" ? "may" : said.only ? "left" : "next"),
                    days: waits == nil ? said.next : [], none: waits ?? CasyStrings.rulesBuilt("none"), busy: busy)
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

/// The next days a rule or a period is about, as small capsules; `none` when there are none.
private struct NextDays: View {
    let title: String
    let days: [String]
    let none: String
    var busy = false

    var body: some View {
        if days.isEmpty {
            Text(none)
                .font(.system(size: 13))
                .foregroundStyle(Theme.mutedForeground.color)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.mutedForeground.color)
                WrapLayout(spacing: 6) {
                    ForEach(days, id: \.self) { day in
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
}

/// One test in words: a tap changes it, when this app knows its kind, and its cross leaves it out.
private struct TestRow: View {
    let index: Int
    let text: String
    let fact: String
    var busy = false
    let edit: () -> Void
    let drop: (() -> Void)?
    @Environment(\.ruleFill) private var fill

    var body: some View {
        let known = TestEditor.facts.contains(fact)
        let title = capitalize(text)
        CardRow(title, icon: factIcon(fact)) {
            if known {
                LucideIcon("pencil", size: 16)
                    .foregroundStyle(Theme.mutedForeground.color)
                    .accessibilityHidden(true)
            }
            if let drop {
                RowIconButton(icon: "x", label: CasyStrings.rulesTellDrop(title), action: drop)
                    .accessibilityIdentifier("rules.built.test.\(index).drop")
            }
        }
        .environment(\.cardRowWrapsLabel, true)
        .contentShape(Rectangle())
        .onTapGesture { if known { edit() } }
        .accessibilityAction(named: CasyStrings.rulesTellEdit) { if known { edit() } }
        .litRow(fill?.part == .test(index))
        .id(RulePart.test(index))
        .disabled(busy)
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
    /// The periods proposed with it, not kept yet (#293).
    var proposed: [SaidState] = []
    private let model = RulesModel.shared
    @Environment(\.closeSheet) private var closeSheet
    @State private var said: SaidRule
    @State private var saying: Task<Void, Never>?
    @State private var busy = false
    @State private var failure: String?
    @State private var editing: SaidRule.Test?
    @State private var removing = false

    init(
        start: SaidRule, isNew: Bool, finished: @escaping () -> Void, proposed: [SaidState] = [],
        change: ((SaidRule) -> Void)? = nil
    ) {
        self.proposed = proposed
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
                // One only proposed has it on the proposal itself.
                if change == nil, model.winterWeek != nil, asksWinter {
                    WinterWeekRows(picked: { say(again: true) { _ in } })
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
                TestEditor(start: test, states: states) { new in
                    editing = nil
                    if new != test { say { $0[place] = new } }
                }
            }
        }
    }

    /// The periods it can ask about: the proposed, and the kept ones not among them.
    private var states: [SaidState] {
        proposed + (model.states ?? []).filter { kept in !proposed.contains { $0.id == kept.id } }
    }

    /// Whether it is about the winter holiday (#298), itself or through a period.
    private var asksWinter: Bool {
        said.rule.asksWinter || states.contains { $0.state.asksWinter && said.rule.asks(about: $0.id) }
    }

    /// The rule changed (or its days, `again`) and said again; as it was when it can't be like that.
    private func say(again: Bool = false, _ edit: (inout BuiltRule) -> Void) {
        var rule = said.rule
        edit(&rule)
        guard again || rule != said.rule, saying == nil else { return }
        failure = nil
        saying = Task {
            defer { saying = nil }
            do {
                guard let api = await Native.api(), let new = try await api.sayBuiltRule(rule, states: proposed.map(\.state))
                else {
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
        "schoolHoliday", "squeezed", "dark", "notice", "group", "member", "groupSize", "coming", "comingCount", "state",
        "workDay", "emptyDay", "near", "earlyNext", "lateBefore", "already", "row", "keepFree", "away", "knownComing",
        "named", "event", "place", "length", "repeats", "by", "answer",
        "sky", "temperature", "wind",
    ]

    let start: RuleTest
    /// Not there yet, so it can be taken as it stands.
    let isNew: Bool
    /// The periods to pick from.
    let states: [SaidState]
    let done: (RuleTest) -> Void
    @Environment(\.closeSheet) private var closeSheet
    @State private var test: RuleTest

    init(
        start: RuleTest, isNew: Bool = false, states: [SaidState] = [], done: @escaping (RuleTest) -> Void
    ) {
        self.start = start
        self.isNew = isNew
        self.states = states
        self.done = done
        _test = State(initialValue: start)
    }

    /// The kinds whose opposite is another pick ("not on Mondays" is the other days).
    private var turnsByPicking: Bool {
        // Someone you know is only ever "only if": its opposite would be against people.
        ["weekday", "month", "clock", "parity", "groupSize", "comingCount", "knownComing", "length", "temperature", "wind"]
            .contains(test.fact)
    }

    private var valid: Bool {
        switch test.fact {
        case "weekday": (1..<7).contains(test[numbers: "days"].count)
        case "month": (1..<12).contains(test[numbers: "months"].count)
        case "clock": test["from"] != test["to"]
        case "nth": !test[numbers: "nth"].isEmpty
        case "group": !test[strings: "groups"].isEmpty
        case "member", "coming": !test[strings: "people"].isEmpty
        case "workDay": !test[strings: "kinds"].isEmpty
        case "named": !(test[strings: "kinds"] + test[strings: "words"]).isEmpty
        case "event": !(test[strings: "is"] + test[strings: "words"]).isEmpty
        case "place": !test[strings: "places"].isEmpty
        case "by": !test[strings: "people"].isEmpty
        case "answer": (test["question"] ?? "").contains { $0.isLetter || $0.isNumber }
        case "sky": (1..<5).contains(test[strings: "is"].count)
        case "temperature": test[number: "min"] ?? -50 > -50 || test[number: "max"] ?? 50 < 50
        case "wind": test[number: "min"] ?? 0 > 0 || test[number: "max"] ?? 60 < 60
        case "length": test[number: "min"] ?? 0 > 0 || test[number: "max"] ?? 0 < PlanLength.most
        case "near": (test[number: "before"] ?? 0) + (test[number: "after"] ?? 0) > 0
        // All of them is no test.
        case "comingCount": test[number: "min"] ?? 0 > least || test[number: "max"] ?? 0 < most
        case "monthDay":
            // "From the 25th to the last" is fine; backwards within the same end is not.
            if let from = test[number: "from"], let to = test[number: "to"] {
                (from > 0) == (to > 0) ? from <= to : from > 0
            } else { false }
        default: true
        }
    }

    /// Of everyone, you are always one; of some people, it may be none of them.
    private var some: Int? { test.fields["of"] == nil ? nil : test[strings: "of"].count }
    private var least: Int { some == nil ? 1 : 0 }
    private var most: Int { some ?? 20 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                settings
                if !turnsByPicking {
                    CardList(spaced: !["squeezed", "dark", "repeats"].contains(test.fact)) {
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
                .disabled(!valid || (test == start && !isNew))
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
        case "schoolHoliday":
            CardList(spaced: false) {
                ForEach(["on", "before", "after"], id: \.self) { when in
                    PickRow(CasyStrings.rulesSchool(when), picked: test["when"] == when) {
                        // A week is what people mean by just before or after one.
                        let days = test[number: "days"] ?? 0
                        test["when"] = when
                        test[number: "days"] = when == "on" ? 0 : days > 0 ? days : 7
                    }
                }
                if test["when"] != "on" { stepper("days", CasyStrings.rulesBuilt("named.days"), 1...31) }
            }
            CardList(CasyStrings.rulesBuilt("holiday.which")) {
                PickRow(CasyStrings.rulesSchool("all"), picked: test[strings: "names"].isEmpty) {
                    test[strings: "names"] = []
                }
                ForEach(["autumn", "christmas", "winter", "easter", "summer"], id: \.self) { name in
                    many(CasyStrings.rulesSchool(name), name, $test[strings: "names"])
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
        case "coming":
            WhoRows(people: true, picked: $test[strings: "people"])
            if test[strings: "people"].count > 1 {
                CardList {
                    PickRow(CasyStrings.rulesBuilt("coming.any"), picked: !test[flag: "all"]) { test[flag: "all"] = false }
                    PickRow(CasyStrings.rulesBuilt("coming.all"), picked: test[flag: "all"]) { test[flag: "all"] = true }
                }
            }
        case "comingCount":
            CardList(footnote: some == nil ? CasyStrings.rulesBuilt("coming.you") : nil, spaced: false) {
                stepper("min", CasyStrings.rulesBuilt("min"), least...max(least, test[number: "max"] ?? most))
                stepper("max", CasyStrings.rulesBuilt("max"), min(most, test[number: "min"] ?? least)...most)
            }
        case "state":
            CardList(spaced: false) {
                ForEach(states) { said in
                    PickRow(said.state.name, picked: test["state"] == said.id) { test["state"] = said.id }
                }
            }
        case "workDay":
            CardList(spaced: false) {
                ForEach(["work", "school"], id: \.self) { kind in
                    many(CasyStrings.rulesBuilt("own.\(kind)"), kind, $test[strings: "kinds"])
                }
            }
        case "near":
            whatRows
            CardList {
                stepper("before", CasyStrings.rulesBuilt("own.before"), 0...720, step: 15)
                stepper("after", CasyStrings.rulesBuilt("own.after"), 0...720, step: 15)
            }
        case "earlyNext", "lateBefore":
            whatRows
            CardList(CasyStrings.rulesBuilt("own.time")) {
                timeWheel(test.fact == "earlyNext" ? "before" : "after")
            }
        case "already":
            CardList(spaced: false) {
                ForEach(["plans", "busy"], id: \.self) { what in
                    PickRow(CasyStrings.rulesBuilt(what == "plans" ? "own.what.plan" : "own.what.anything"), picked: test["what"] == what) {
                        test["what"] = what
                        if what == "busy" { test[flag: "sameGroup"] = false }
                    }
                }
            }
            CardList {
                ForEach(["day", "week", "weekend", "month", "days"], id: \.self) { per in
                    PickRow(CasyStrings.rulesBuilt("own.per.\(per)"), picked: test["per"] == per) {
                        test["per"] = per
                        test[number: "within"] = per == "days" ? max(1, test[number: "within"] ?? 0) : 0
                    }
                }
            }
            CardList {
                if test["per"] == "days" { stepper("within", CasyStrings.rulesBuilt("own.within"), 1...60) }
                stepper("atLeast", CasyStrings.rulesBuilt("own.atLeast"), 1...(test[flag: "hours"] ? 200 : 50))
                CardRow(CasyStrings.rulesBuilt("own.hours"), leading: { EmptyView() }) {
                    Toggle(CasyStrings.rulesBuilt("own.hours"), isOn: $test[flag: "hours"]).labelsHidden().tint(Theme.primary.color)
                }
                if test["what"] == "plans" {
                    CardRow(CasyStrings.rulesBuilt("own.sameGroup"), leading: { EmptyView() }) {
                        Toggle(CasyStrings.rulesBuilt("own.sameGroup"), isOn: $test[flag: "sameGroup"]).labelsHidden().tint(Theme.primary.color)
                    }
                }
            }
        case "row":
            CardList(spaced: false) { stepper("days", CasyStrings.rulesBuilt("own.rowDays"), 2...14) }
        case "keepFree":
            CardList(spaced: false) {
                ForEach(["weekend", "evening"], id: \.self) { per in
                    PickRow(CasyStrings.rulesBuilt("own.keep.\(per)"), picked: test["per"] == per) {
                        test["per"] = per
                        test[number: "keep"] = min(test[number: "keep"] ?? 1, per == "weekend" ? 4 : 6)
                    }
                }
            }
            CardList { stepper("keep", CasyStrings.rulesBuilt("own.keep"), 1...(test["per"] == "weekend" ? 4 : 6)) }
        case "away":
            CardList(spaced: false) {
                ForEach(["during", "leave", "home", "before", "after"], id: \.self) { when in
                    PickRow(CasyStrings.rulesBuilt("own.away.\(when)"), picked: test["when"] == when) { test["when"] = when }
                }
            }
        case "named": NamedThing(test: $test)
        case "event": PlanIs(test: $test)
        case "place":
            WordsField(
                label: CasyStrings.rulesBuilt("place.where"), example: CasyStrings.rulesBuilt("place.example"), most: 3,
                words: $test[strings: "places"])
        case "length": PlanLength(test: $test)
        case "sky":
            CardList(footnote: CasyStrings.rulesWeather("sky.footnote"), spaced: false) {
                ForEach(["sunny", "cloudy", "rain", "snow", "thunder"], id: \.self) {
                    many(CasyStrings.rulesWeather("sky.\($0)"), $0, $test[strings: "is"])
                }
            }
        case "temperature": Measure(test: $test, limits: -50...50, common: -20...40, unit: "°")
        case "wind": Measure(test: $test, limits: 0...60, common: 0...30, unit: " m/s")
        case "by": WhoRows(people: true, picked: $test[strings: "people"])
        case "answer":
            CasyField(
                CasyStrings.rulesBuilt("answer.question"), text: text("question", ""),
                placeholder: CasyStrings.rulesBuilt("answer.example")
            )
            .accessibilityIdentifier("rules.test.question")
            Text(CasyStrings.rulesBuilt("answer.footnote"))
                .font(.system(size: 12))
                .foregroundStyle(Theme.mutedForeground.color)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
                .padding(.top, 8)
        default: EmptyView()
        }
    }

    /// What a test about your own time looks at: anything, work or school, or plans in the app.
    private var whatRows: some View {
        CardList(spaced: false) {
            ForEach(["anything", "work", "plan"], id: \.self) { what in
                PickRow(CasyStrings.rulesBuilt("own.what.\(what)"), picked: test["what"] == what) { test["what"] = what }
            }
        }
    }

    /// A time of day in quarter hours.
    private func timeWheel(_ key: String) -> some View {
        let times = (0..<96).map { String(format: "%02d:%02d", $0 / 4, ($0 % 4) * 15) }
        return Picker("", selection: Binding(get: { test[key] ?? "09:00" }, set: { test[key] = $0 })) {
            ForEach(times, id: \.self) { Text($0).tag($0) }
        }
        .pickerStyle(.wheel)
        .frame(height: 120)
        .accessibilityIdentifier("rules.test.\(key)")
    }

    private func text(_ key: String, _ fallback: String) -> Binding<String> {
        Binding(get: { test[key] ?? fallback }, set: { test[key] = $0 })
    }

    private func stepper(_ key: String, _ label: String, _ range: ClosedRange<Int>, step: Int = 1) -> some View {
        let value = Binding(get: { test[number: key] ?? range.lowerBound }, set: { test[number: key] = $0 })
        return CardRow(label, value: "\(value.wrappedValue)", leading: { EmptyView() }) {
            Stepper(label, value: value, in: range, step: step).labelsHidden().accessibilityIdentifier("rules.test.\(key)")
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

/// A named thing in your calendar (#301): what it is, or a word in its title,
/// and which days around it.
private struct NamedThing: View {
    @Binding var test: RuleTest
    @State private var words: String
    /// The kinds rules are mostly about, and any this one has beside them.
    private let kinds: [String]

    init(test: Binding<RuleTest>) {
        _test = test
        _words = State(
            initialValue: test.wrappedValue[strings: "words"].map { $0.prefix(1).uppercased() + $0.dropFirst() }
                .joined(separator: ", "))
        let common = [
            "shift", "exam", "deadline", "presentation", "meeting", "appointment", "flight", "travel", "sport",
            "competition", "party", "vacation",
        ]
        kinds = common + test.wrappedValue[strings: "kinds"].filter { !common.contains($0) }
    }

    var body: some View {
        CardList(footnote: CasyStrings.rulesBuilt("named.footnote"), spaced: false) {
            ForEach(kinds, id: \.self) { many(CasyStrings.eventLabelKind($0), $0, $test[strings: "kinds"]) }
        }
        CasyField(CasyStrings.rulesBuilt("named.words"), text: $words, placeholder: CasyStrings.rulesBuilt("named.example"))
            .accessibilityIdentifier("rules.test.words")
            .padding(.top, 20)
            .onChange(of: words) {
                var seen: Set<String> = []
                test[strings: "words"] = Array(
                    words.split(separator: ",").map { String($0.trimmingCharacters(in: .whitespaces).lowercased().prefix(40)) }
                        .filter { $0.contains { $0.isLetter || $0.isNumber } && seen.insert($0).inserted }
                        .sorted().prefix(5))
            }
        CardList {
            ForEach(["during", "sameDay", "before", "after"], id: \.self) { when in
                PickRow(CasyStrings.rulesBuilt("named.\(when)"), picked: test["when"] == when) {
                    test["when"] = when
                    test[number: "days"] = when == "before" || when == "after" ? max(1, test[number: "days"] ?? 0) : 0
                }
            }
        }
        CardList {
            if test["when"] == "before" || test["when"] == "after" {
                let days = Binding(get: { test[number: "days"] ?? 1 }, set: { test[number: "days"] = $0 })
                CardRow(CasyStrings.rulesBuilt("named.days"), value: "\(days.wrappedValue)", leading: { EmptyView() }) {
                    Stepper(CasyStrings.rulesBuilt("named.days"), value: days, in: 1...14).labelsHidden()
                        .accessibilityIdentifier("rules.test.days")
                }
                .accessibilityElement(children: .contain)
            }
            CardRow(CasyStrings.rulesBuilt("named.night"), leading: { EmptyView() }) {
                Toggle(CasyStrings.rulesBuilt("named.night"), isOn: $test[flag: "night"]).labelsHidden().tint(Theme.primary.color)
            }
        }
    }
}

/// What the plan is or involves (#295), or anything in the person's own words:
/// read from the plan's name, place and note when somebody makes one.
private struct PlanIs: View {
    @Binding var test: RuleTest
    private static let all = [
        "dinner", "lunch", "coffee", "drinks", "party", "birthday", "sport", "game", "culture", "walk", "study", "trip",
    ]
    private static let involves = ["alcohol", "lateNight", "exercise", "travel", "outdoors", "online", "overnight"]

    var body: some View {
        CardList(spaced: false) {
            ForEach(Self.all, id: \.self) { many(CasyStrings.rulesBuilt("event.\($0)"), $0, $test[strings: "is"]) }
        }
        CardList(CasyStrings.rulesBuilt("event.involves")) {
            ForEach(Self.involves, id: \.self) { many(CasyStrings.rulesBuilt("event.\($0)"), $0, $test[strings: "is"]) }
        }
        WordsField(
            label: CasyStrings.rulesBuilt("event.words"), example: CasyStrings.rulesBuilt("event.example"), most: 3,
            words: $test[strings: "words"]
        )
        .padding(.top, 20)
        Text(CasyStrings.rulesBuilt("event.footnote"))
            .font(.system(size: 12))
            .foregroundStyle(Theme.mutedForeground.color)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16)
            .padding(.top, 8)
    }
}

/// A few words or phrases, separated by commas, as the server keeps them.
private struct WordsField: View {
    let label: String
    let example: String
    let most: Int
    @Binding var words: [String]
    @State private var text = ""

    var body: some View {
        CasyField(label, text: $text, placeholder: example)
            .accessibilityIdentifier("rules.test.words")
            .onAppear { text = words.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: ", ") }
            .onChange(of: text) {
                var seen: Set<String> = []
                words = Array(
                    text.split(separator: ",")
                        .map { String($0.trimmingCharacters(in: .whitespaces).lowercased().prefix(60)) }
                        .filter { $0.contains { $0.isLetter || $0.isNumber } && seen.insert($0).inserted }
                        .sorted().prefix(most))
            }
    }
}

/// How long the plan is (#295): at least, at most, or between two, in half hours up to a day.
private struct PlanLength: View {
    /// As in `_shared/eventAsks.ts`: thirty days, which is no limit.
    static let most = 43_200
    @Binding var test: RuleTest

    private static let steps = Array(stride(from: 30, through: 1440, by: 30))

    private func words(_ minutes: Int) -> String {
        if minutes % 60 == 1 { return CasyStrings.rulesBuilt("length.over", CasyStrings.planLength(minutes - 1)) }
        if minutes % 60 == 59 { return CasyStrings.rulesBuilt("length.under", CasyStrings.planLength(minutes + 1)) }
        return CasyStrings.planLength(minutes)
    }

    var body: some View {
        CardList(CasyStrings.rulesBuilt("min"), spaced: false) { wheel("min", none: 0) }
        CardList(CasyStrings.rulesBuilt("max")) { wheel("max", none: Self.most) }
    }

    private func wheel(_ key: String, none: Int) -> some View {
        let value = test[number: key] ?? none
        let other = test[number: key == "min" ? "max" : "min"] ?? (key == "min" ? Self.most : 0)
        // The rule's own, when it isn't a whole half hour ("over 3 timer").
        let steps = (Self.steps + (value == none || Self.steps.contains(value) ? [] : [value])).sorted()
            .filter { key == "min" ? $0 <= other : $0 >= other }
        return Picker("", selection: Binding(get: { value }, set: { test[number: key] = $0 })) {
            Text(CasyStrings.rulesBuilt("length.any")).tag(none)
            ForEach(steps, id: \.self) { Text(words($0)).tag($0) }
        }
        .pickerStyle(.wheel)
        .frame(height: 120)
        .accessibilityIdentifier("rules.test.\(key)")
    }
}

/// Degrees or metres a second (#297): at least, at most, or between two.
private struct Measure: View {
    @Binding var test: RuleTest
    /// The server's own, which are no limit at all.
    let limits: ClosedRange<Int>
    let common: ClosedRange<Int>
    let unit: String

    var body: some View {
        CardList(CasyStrings.rulesBuilt("min"), spaced: false) { wheel("min", none: limits.lowerBound) }
        CardList(CasyStrings.rulesBuilt("max"), footnote: CasyStrings.rulesWeather("sky.footnote")) {
            wheel("max", none: limits.upperBound)
        }
    }

    private func wheel(_ key: String, none: Int) -> some View {
        let value = test[number: key] ?? none
        let (low, high) = (test[number: "min"] ?? limits.lowerBound, test[number: "max"] ?? limits.upperBound)
        let steps = (Array(common) + (value == none || common.contains(value) ? [] : [value])).sorted()
            .filter { $0 != none && (key == "min" ? $0 <= high : $0 >= low) }
        return Picker("", selection: Binding(get: { value }, set: { test[number: key] = $0 })) {
            Text(CasyStrings.rulesBuilt("length.any")).tag(none)
            ForEach(steps, id: \.self) { Text("\($0)\(unit)").tag($0) }
        }
        .pickerStyle(.wheel)
        .frame(height: 120)
        .accessibilityIdentifier("rules.test.\(key)")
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

// MARK: - A period

/// A period told once (#293): its name, its days to change, leave out or add,
/// and the next of them. Said again by the server after every change, as a rule is.
struct StateEditor: View {
    let start: SaidState
    let isNew: Bool
    let finished: () -> Void
    /// For one only proposed so far: handed back changed, nothing kept.
    var change: ((SaidState) -> Void)?
    private let model = RulesModel.shared
    @Environment(\.closeSheet) private var closeSheet
    @State private var said: SaidState
    @State private var name: String
    @State private var saying: Task<Void, Never>?
    @State private var busy = false
    @State private var failure: String?
    @State private var editing: SaidRule.Test?
    @State private var adding: RuleTest?
    @State private var removing = false

    init(
        start: SaidState, isNew: Bool, finished: @escaping () -> Void, change: ((SaidState) -> Void)? = nil
    ) {
        self.start = start
        self.isNew = isNew
        self.finished = finished
        self.change = change
        _said = State(initialValue: start)
        _name = State(initialValue: start.state.name)
    }

    private static let longestName = 40
    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var changed: Bool { said.state.when != start.state.when || trimmed != start.state.name }

    /// What can be added by hand, each set to its most usual values.
    private var fresh: [RuleTest] {
        let today = dayKey(Native.now, appTimeZone)
        let later = dayKey(addDays(startOfDay(Native.now, appTimeZone), 6, appTimeZone), appTimeZone)
        return [
            RuleTest(["fact": .string("dates"), "from": .string(today), "to": .string(later)]),
            RuleTest(["fact": .string("parity"), "odd": .bool(false)]),
            RuleTest(["fact": .string("weekday"), "days": .array([.number(6), .number(7)])]),
        ]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let failure { Notice(failure, tone: .error, bare: true).padding(.bottom, 12) }
                CasyField(CasyStrings.rulesStates("name"), text: $name)
                    .accessibilityIdentifier("rules.state.name")
                    .onChange(of: name) { name = String(name.prefix(Self.longestName)) }
                NextDays(
                    title: CasyStrings.rulesBuilt("next"), days: said.next,
                    none: said.state.asksWinter && model.winterWeek?.week == nil
                        ? CasyStrings.rulesSchool("missing")
                        : CasyStrings.rulesBuilt(said.state.when.isEmpty ? "days" : "none"),
                    busy: saying != nil
                )
                .padding(.top, 16)
                .padding(.horizontal, 4)
                ForEach(said.state.when.indices, id: \.self) { all in
                    let tests = Array(said.tests.enumerated()).filter { $0.element.all == all }
                    CardList(
                        CasyStrings.rulesStates(all == 0 ? "days" : "orDays"),
                        footnote: tests.count > 1 ? CasyStrings.rulesBuilt("together") : nil
                    ) {
                        ForEach(tests, id: \.offset) { index, place in
                            TestRow(
                                index: index, text: place.text, fact: said.state[place]?.fact ?? "",
                                busy: saying != nil, edit: { editing = place },
                                drop: { say { $0[place] = nil } })
                        }
                    }
                }
                if change == nil, model.winterWeek != nil, said.state.asksWinter {
                    WinterWeekRows(picked: { say(again: true) { _ in } })
                }
                CardList(CasyStrings.rulesStates("add"), footnote: CasyStrings.rulesStates("saving")) {
                    ForEach(fresh, id: \.fact) { test in
                        Button { adding = test } label: {
                            CardRow(
                                test.fact == "weekday"
                                    ? CasyStrings.rulesStates("weekday") : CasyStrings.rulesBuilt("fact.\(test.fact)"),
                                icon: factIcon(test.fact), chevron: true)
                        }
                        .buttonStyle(.cardRow)
                        .accessibilityIdentifier("rules.state.add.\(test.fact)")
                    }
                }
                .disabled(saying != nil)
                if !isNew {
                    CardList {
                        Button { removing = true } label: {
                            CardRow(CasyStrings.rulesStates("delete"), icon: "trash", tone: .danger)
                        }
                        .buttonStyle(.cardRow)
                        .accessibilityIdentifier("rules.state.delete")
                    }
                    .askFirst(
                        AskWords(
                            message: CasyStrings.rulesStates(model.uses(start.id) ? "deleteAskUsed" : "deleteAsk"),
                            confirm: CasyStrings.rulesDeleteConfirm),
                        isPresented: $removing
                    ) {
                        try await model.removeState(start.id)
                        finished()
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .accessibilityIdentifier("rules.state.editor")
        .casyPushedBar(CasyStrings.rulesBuilt("fact.state"), close: CasyStrings.cancel, action: closeSheet)
        .safeAreaInset(edge: .bottom) {
            FlowButton(busy: busy, action: save) { Text(change == nil ? CasyStrings.save : CasyStrings.tellUpdate) }
                .disabled(saying != nil || !changed || trimmed.isEmpty)
                .accessibilityIdentifier("rules.state.save")
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
        }
        .navigationDestination(item: $editing) { place in
            if let test = said.state[place] {
                TestEditor(start: test) { new in
                    editing = nil
                    if new != test { say { $0[place] = new } }
                }
            }
        }
        .navigationDestination(item: $adding) { test in
            TestEditor(start: test, isNew: true) { new in
                adding = nil
                say { $0.when.append([new]) }
            }
        }
    }

    private func say(again: Bool = false, _ edit: (inout RuleState) -> Void) {
        var state = said.state
        edit(&state)
        guard again || state != said.state, saying == nil else { return }
        failure = nil
        saying = Task {
            defer { saying = nil }
            do {
                guard let api = await Native.api(), let new = try await api.sayRuleState(state) else {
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
        var new = said
        new.state.name = trimmed
        if let change {
            change(new)
            return finished()
        }
        busy = true
        failure = nil
        Task {
            defer { busy = false }
            do {
                try await model.put(new.state)
                finished()
            } catch {
                failure = error.localizedDescription
            }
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
            r.built.map(\.say) + r.rules.map(ruleSummary)
            + (r.states ?? []).filter { !$0.say.isEmpty }.map { "\($0.state.name): \($0.say)" }
            + r.windows.map { windowSentence($0) + " (" + windowDetail($0) + ")" }
        return all.isEmpty ? r.message ?? "" : all.joined(separator: "\n")
    }

    /// The dates, when it is one rule they can be said of.
    private func detail(_ r: RulesProposal.Reading) -> String? {
        r.built.count == 1 && r.rules.isEmpty && r.windows.isEmpty ? builtDetail(r.built[0]) : nil
    }
}
