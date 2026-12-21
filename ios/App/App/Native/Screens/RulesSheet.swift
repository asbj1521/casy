import CasyAPI
import CasyCore
import CasyUI
import SwiftUI

// A built rule opened (#304): first only looked at, what it says over a month
// with its days marked, then Ret regel, where its type and days are changed
// right there and the rest is a row each. Shown rather than told: each type
// has a mark and a colour of its own, the same on both pages and in the calendar.

private var lang: Lang { CasyStrings.language == "en" ? .en : .da }

// MARK: - A type's mark

enum RuleLook {
    static let effects = ["never", "rather", "prefer", "ask", "tell"]

    static func color(_ effect: String) -> Color {
        switch effect {
        case "never": Theme.never.color
        case "rather": Theme.amber600.color
        case "prefer": Theme.emerald600.color
        case "tell": Theme.sky700.color
        default: Theme.primary.color
        }
    }

    static func name(_ effect: String) -> String {
        switch effect {
        case "never": CasyStrings.rulesNever
        case "rather": CasyStrings.rulesRather
        default: CasyStrings.rulesBuilt(effect)
        }
    }

    /// The name where there is room for little.
    static func short(_ effect: String) -> String {
        effect == "ask" || effect == "tell" ? CasyStrings.rulesBuilt("short.\(effect)") : name(effect)
    }

    static func detail(_ effect: String) -> String {
        switch effect {
        case "never": CasyStrings.rulesNeverDetail
        case "rather": CasyStrings.rulesRatherDetail
        default: CasyStrings.rulesBuilt("\(effect).detail")
        }
    }

    /// How the server begins a sentence (`sayRule`), the longer first: what is said in the rule's colour.
    private static let leads = [
        "Du bliver spurgt først", "Du får besked", "Helst ikke", "Helst kun", "Aldrig", "Helst", "Kun",
        "You are asked first", "You are told", "Preferably only", "Preferably not", "Rather not", "Preferably",
        "Never", "Only",
    ]

    static func sentence(_ said: SaidRule) -> Text {
        guard let lead = leads.first(where: { said.say.hasPrefix($0 + " ") }) else { return Text(said.say) }
        let first = Text(lead).foregroundStyle(color(said.rule.effect)).fontWeight(.semibold)
        return Text("\(first)\(Text(said.say.dropFirst(lead.count)))")
    }
}

/// A cross, a line, a star, a question mark or a bell.
struct RuleMark: View {
    let effect: String
    let size: CGFloat
    var weight: CGFloat = 2.5

    var body: some View {
        switch effect {
        case "never": Strokes(both: true).stroke(style: line).frame(width: size, height: size)
        case "rather": Strokes(both: false).stroke(style: line).frame(width: size, height: size)
        case "prefer": Image(systemName: "star.fill").font(.system(size: size))
        case "tell": LucideIcon("bell", size: size * 1.2)
        default: Text(verbatim: "?").font(.system(size: size * 1.3, weight: .bold))
        }
    }

    private var line: StrokeStyle { StrokeStyle(lineWidth: weight, lineCap: .round) }

    private struct Strokes: Shape {
        let both: Bool

        func path(in r: CGRect) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: r.minX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
            if both {
                p.move(to: CGPoint(x: r.minX, y: r.minY))
                p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
            }
            return p
        }
    }
}

// MARK: - The rule itself

/// What the rule says beside its mark, and under it the month it is felt in.
struct RuleCard: View {
    let said: SaidRule
    var calendar = false
    /// Its words are on their way.
    var busy = false
    /// While the AI fills it in, the share of its words said so far.
    var part: Double = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                RuleMark(effect: said.rule.effect, size: 13)
                    .foregroundStyle(RuleLook.color(said.rule.effect))
                    .frame(width: 34, height: 34)
                    .background(RuleLook.color(said.rule.effect).opacity(0.18), in: Circle())
                    .accessibilityHidden(true)
                sentence
                    .font(.system(size: 17))
                    .foregroundStyle(Theme.foreground.color)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .opacity(busy ? 0.45 : 1)
                    .accessibilityIdentifier("rules.built.say")
            }
            .padding(16)
            if calendar { RuleDays(said: said) }
        }
        .background(Theme.card.color, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    /// The room is there from the start, so nothing moves as the words come.
    private var sentence: Text {
        guard part < 1 else { return RuleLook.sentence(said) }
        let words = said.say.split(separator: " ")
        let here = Int(Double(words.count) * part)
        let coming = Text((here > 0 ? " " : "") + words.dropFirst(here).joined(separator: " ")).foregroundStyle(.clear)
        return Text("\(Text(words.prefix(here).joined(separator: " ")))\(coming)")
    }
}

/// The days the rule is felt on, marked in a month to leaf through; one line
/// when there are no days to show.
private struct RuleDays: View {
    let said: SaidRule

    var body: some View {
        let days = RuleMarks(said)
        if let line = line(days) {
            Text(line)
                .font(.system(size: 13))
                .foregroundStyle(Theme.mutedForeground.color)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
                .accessibilityIdentifier("rules.built.dates")
        } else {
            RuleMonth(effect: said.rule.effect, days: days)
                .padding(.horizontal, 8)
                .padding(.bottom, 10)
                // Another first day is another month to open on.
                .id(days.first)
        }
    }

    private func line(_ days: RuleMarks) -> String? {
        switch said.depends {
        case "days", "calendar", "answer", "weather", "town": return builtDetail(said)
        default:
            if days.isEmpty { return builtDetail(said) }
            return days.everyDayInPart ? CasyStrings.rulesBuilt("everyDay") : nil
        }
    }
}

/// The marked days by date: 1 for some of the day, 2 for all of it.
struct RuleMarks: Equatable {
    private(set) var level: [String: Int] = [:]
    private(set) var first: String?
    private(set) var last: String?
    /// The same hours every day ("aldrig før kl. 10"): a month of marks would say never.
    private(set) var everyDayInPart = false

    init(_ said: SaidRule) {
        guard let marks = said.marks, let from = parseInstant(marks.from + "T12:00:00Z") else {
            // A function from before the calendar: the next days are all it says.
            if !said.only { said.next.forEach { add($0, 2) } }
            return
        }
        for (i, mark) in marks.days.enumerated() where mark != "0" {
            add(dayKey(addDays(from, i, appTimeZone), appTimeZone), mark == "2" ? 2 : 1)
        }
        // Today may be nearly over.
        everyDayInPart = marks.days.count > 60 && marks.days.dropFirst().allSatisfy { $0 == "1" }
    }

    var isEmpty: Bool { level.isEmpty }

    private mutating func add(_ day: String, _ mark: Int) {
        level[day] = mark
        first = first ?? day
        last = day
    }
}

/// A month to look at, opening on the first marked day; not a picker.
private struct RuleMonth: View {
    let effect: String
    let days: RuleMarks
    @State private var month: Int64

    init(effect: String, days: RuleMarks) {
        self.effect = effect
        self.days = days
        _month = State(initialValue: Self.month(of: days.first) ?? startOfMonth(Native.now, appTimeZone))
    }

    private static func month(of day: String?) -> Int64? {
        day.flatMap { parseInstant($0 + "T12:00:00Z") }.map { startOfMonth($0, appTimeZone) }
    }

    var body: some View {
        let offset = (dayOfWeek(month, appTimeZone) + 6) % 7
        let count = localDate(addDays(startOfMonth(month, appTimeZone, 1), -1, appTimeZone), appTimeZone).day
        VStack(spacing: 4) {
            HStack {
                arrow(-1)
                Spacer()
                Text(monthYear(month, lang).capitalized)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.foreground.color)
                Spacer()
                arrow(1)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 7), spacing: 3) {
                ForEach(-(offset + 7)..<count, id: \.self) { index in
                    if index < -offset {
                        Text(CasyStrings.planWeekdayShort((index + offset + 8) % 7))
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.mutedForeground.color)
                            .accessibilityHidden(true)
                    } else if index < 0 {
                        Color.clear.frame(height: 1)
                    } else {
                        day(addDays(month, index, appTimeZone), index + 1)
                    }
                }
            }
        }
    }

    private func arrow(_ step: Int) -> some View {
        let to = startOfMonth(month, appTimeZone, step)
        let there = step < 0
            ? to >= startOfMonth(Native.now, appTimeZone) : Self.month(of: days.last).map { to <= $0 } ?? false
        return Button { month = to } label: {
            Image(systemName: step < 0 ? "chevron.left" : "chevron.right")
                .foregroundStyle(Theme.primary.color)
                .frame(width: 44, height: 44)
        }
        .opacity(there ? 1 : 0.25)
        .disabled(!there)
        .accessibilityLabel(monthYear(to, lang))
        .accessibilityIdentifier(step < 0 ? "rules.month.prev" : "rules.month.next")
    }

    private func day(_ date: Int64, _ number: Int) -> some View {
        let key = dayKey(date, appTimeZone)
        let level = days.level[key] ?? 0
        let color = RuleLook.color(effect)
        // Days left out are crossed; the others carry their mark in the corner.
        let crossed = effect == "never" || effect == "rather"
        return Text(String(number))
            .font(.system(size: 15, weight: level > 0 ? .semibold : .regular))
            .foregroundStyle(level > 0 ? Theme.foreground.color : Theme.mutedForeground.color)
            .frame(maxWidth: .infinity, minHeight: 38)
            .background {
                if level > 0, crossed {
                    RuleMark(effect: effect, size: 26, weight: 1.5).foregroundStyle(color.opacity(0.75))
                }
            }
            .background(color.opacity(level == 2 ? 0.24 : level == 1 ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 9))
            .overlay(alignment: .topTrailing) {
                if level > 0, !crossed {
                    RuleMark(effect: effect, size: 9).foregroundStyle(color).offset(x: 1, y: -3)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                formatDayMonthYear(key + "T12:00:00Z", lang) + (level > 0 ? ", " + RuleLook.name(effect) : ""))
            .accessibilityHidden(level == 0)
            .accessibilityIdentifier(level > 0 ? "rules.marked.\(key)" : "")
    }
}

// MARK: - Looking at it

/// Din regel: what it says and where it is felt, Ret regel along the bottom
/// and, for one kept, Slet regel under the card.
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
    @State private var editing = false
    @State private var picking = false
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

    private var states: [SaidState] { ruleStates(proposed, model.states) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                RuleCard(said: said, calendar: true)
                if said.leavesNothing {
                    Notice(CasyStrings.rulesBuilt("leavesNothing"), tone: .warning, bare: true).padding(.top, 12)
                }
                if said.depends == "people" {
                    Text(CasyStrings.rulesBuilt("people.footnote"))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.mutedForeground.color)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                }
                // Missing, it is asked for here; one only proposed has it on the proposal itself.
                if change == nil, let week = model.winterWeek, week.week == nil, asksWinter(said.rule, states) {
                    CardList { WinterWeekRow { picking = true } }
                }
                if !isNew {
                    Button { removing = true } label: {
                        Text(CasyStrings.rulesDelete)
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.red600.color)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 12)
                    .accessibilityIdentifier("rules.delete")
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
        .accessibilityIdentifier("rules.built.look")
        .casyPushedBar(
            CasyStrings.rulesBuilt("title"), close: change == nil ? CasyStrings.done : CasyStrings.cancel,
            action: closeSheet)
        .safeAreaInset(edge: .bottom) {
            FlowButton(action: { editing = true }) { Text(CasyStrings.rulesBuilt("edit")) }
                .accessibilityIdentifier("rules.edit")
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
        }
        .navigationDestination(isPresented: $editing) {
            BuiltChange(start: said, proposed: proposed, isKept: change == nil) { new in
                if let change {
                    change(new)
                    finished()
                } else {
                    said = new
                    editing = false
                }
            }
        }
        .navigationDestination(isPresented: $picking) { WinterWeekScreen(close: CasyStrings.done) }
        // Said again as it is kept, and when the week or the phone's calendar tells it more.
        .onChange(of: model.built) { _, all in
            guard change == nil, let new = all?.first(where: { $0.id == start.id }) else { return }
            withAnimation(.smooth(duration: 0.25)) { said = new }
        }
    }
}

/// The periods a rule can ask about: the proposed, and the kept ones not among them.
@MainActor private func ruleStates(_ proposed: [SaidState], _ kept: [SaidState]?) -> [SaidState] {
    proposed + (kept ?? []).filter { state in !proposed.contains { $0.id == state.id } }
}

/// Whether it is about the winter holiday (#298), itself or through a period.
private func asksWinter(_ rule: BuiltRule, _ states: [SaidState]) -> Bool {
    rule.asksWinter || states.contains { $0.state.asksWinter && rule.asks(about: $0.id) }
}

// MARK: - Changing it

/// Ret regel: the sentence following every change, the type and the weekdays
/// changed where they stand, and the other parts a row each. Every change is
/// said again by the server before it can be saved, so the words are always
/// the rule's own.
private struct BuiltChange: View {
    let start: SaidRule
    let proposed: [SaidState]
    let isKept: Bool
    let done: (SaidRule) -> Void
    private let model = RulesModel.shared
    @Environment(\.closeSheet) private var closeSheet
    /// As last said by the server, and as changed since.
    @State private var said: SaidRule
    @State private var rule: BuiltRule
    @State private var saying: Task<Void, Never>?
    /// A part is on its way out: the others' places may move.
    @State private var moving = false
    @State private var busy = false
    @State private var failure: String?
    @State private var editing: SaidRule.Test?
    @State private var picking = false

    init(start: SaidRule, proposed: [SaidState], isKept: Bool, done: @escaping (SaidRule) -> Void) {
        self.start = start
        self.proposed = proposed
        self.isKept = isKept
        self.done = done
        _said = State(initialValue: start)
        _rule = State(initialValue: start.rule)
    }

    private var states: [SaidState] { ruleStates(proposed, model.states) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let failure { Notice(failure, tone: .error, bare: true).padding(.bottom, 12) }
                RuleParts(
                    said: said, rule: rule, busy: saying != nil,
                    set: { place, test in say(moving: test == nil) { $0[place] = test } },
                    setEffect: { effect in say { $0.effect = effect } }, edit: { editing = $0 }
                ) {
                    if isKept, model.winterWeek != nil, asksWinter(rule, states) {
                        CardList { WinterWeekRow { picking = true } }
                    }
                }
                .disabled(moving)
                if said.leavesNothing {
                    Notice(CasyStrings.rulesBuilt("leavesNothing"), tone: .warning, bare: true).padding(.top, 12)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .accessibilityIdentifier("rules.built.editor")
        .casyPushedBar(CasyStrings.rulesBuilt("edit"), close: CasyStrings.cancel, action: closeSheet)
        .safeAreaInset(edge: .bottom) {
            FlowButton(busy: busy, action: save) { Text(isKept ? CasyStrings.save : CasyStrings.tellUpdate) }
                .disabled(saying != nil || said.rule == start.rule)
                .accessibilityIdentifier("rules.save")
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
        }
        .navigationDestination(item: $editing) { place in
            if let test = rule[place] {
                TestEditor(
                    start: test, states: states,
                    drop: rule.canDrop(place)
                        ? {
                            editing = nil
                            say(moving: true) { $0[place] = nil }
                        } : nil
                ) { new in
                    editing = nil
                    if new != test { say { $0[place] = new } }
                }
            }
        }
        .navigationDestination(isPresented: $picking) {
            WinterWeekScreen(close: CasyStrings.cancel) { say(again: true) { _ in } }
        }
        .onDisappear { if editing == nil, !picking { saying?.cancel() } }
    }

    /// The rule changed (or only its days, `again`) and said again once the taps
    /// rest; as it last was when it can't be like that.
    private func say(again: Bool = false, moving: Bool = false, _ edit: (inout BuiltRule) -> Void) {
        var new = rule
        edit(&new)
        guard again || new != rule else { return }
        rule = new
        failure = nil
        self.moving = moving
        saying?.cancel()
        saying = Task {
            var problem: String?
            do {
                if !moving { try await Task.sleep(for: .milliseconds(200)) }
                let answer = try await Native.api()?.sayBuiltRule(new, states: proposed.map(\.state))
                guard !Task.isCancelled else { return }
                if let answer {
                    withAnimation(.smooth(duration: 0.25)) { said = answer }
                } else {
                    problem = CasyStrings.rulesBuilt("sayFailed")
                }
            } catch APIError.failed(status: 400, _) {
                problem = CasyStrings.rulesBuilt("notThatWay")
            } catch {
                problem = CasyStrings.rulesBuilt("sayFailed")
            }
            // A newer change took over.
            guard !Task.isCancelled else { return }
            failure = problem
            rule = said.rule
            saying = nil
            self.moving = false
        }
    }

    private func save() {
        guard isKept else { return done(said) }
        busy = true
        failure = nil
        Task {
            defer { busy = false }
            do {
                try await model.put(said.rule)
                done(model.built?.first { $0.id == said.id } ?? said)
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}

extension BuiltRule {
    /// A rule must ask for something: its last test is changed, or the rule deleted.
    fileprivate func canDrop(_ place: SaidRule.Test) -> Bool {
        let always = any.allSatisfy(\.isEmpty)
        return place.in == "except"
            ? !always || except.count > 1 || (except.first?.count ?? 0) > 1
            : any.count > 1 || (any.first?.count ?? 0) > 1
    }
}

/// A rule's parts, as Ret regel shows them and the AI's filling in plays them.
struct RuleParts<More: View>: View {
    let said: SaidRule
    /// With the changes the sentence hasn't caught up with.
    let rule: BuiltRule
    /// How many of the tests have been put in so far; nil for all of them.
    var shown: Int?
    var busy = false
    /// A part changed, or left out for nil.
    var set: (SaidRule.Test, RuleTest?) -> Void = { _, _ in }
    var setEffect: (String) -> Void = { _ in }
    var edit: (SaidRule.Test) -> Void = { _ in }
    /// What comes after the rule's own.
    @ViewBuilder var more: More
    @Environment(\.ruleFill) private var fill

    private struct Section: Identifiable {
        let id: String
        let title: String?
        var tests: [(index: Int, place: SaidRule.Test)]
    }

    /// One section for each list of tests that must all fit at once.
    private var sections: [Section] {
        var out: [Section] = []
        for (index, place) in said.tests.enumerated() where index < shown ?? .max {
            let id = "\(place.in)-\(place.all)"
            if let i = out.firstIndex(where: { $0.id == id }) {
                out[i].tests.append((index, place))
            } else {
                let title = place.in == "except" ? "except" : place.all == 0 ? nil : "orWhen"
                out.append(Section(id: id, title: title.map { CasyStrings.rulesBuilt($0) }, tests: [(index, place)]))
            }
        }
        return out
    }

    var body: some View {
        RuleCard(
            said: said, busy: busy,
            part: shown.map { said.tests.isEmpty ? 1 : Double($0) / Double(said.tests.count) } ?? 1)
        types
        ForEach(sections) { section in
            parts(section).transition(.opacity)
        }
        more
    }

    /// The five types as their marks, the picked one in its colour.
    private var types: some View {
        // While it is filled in, the pick comes last.
        let picked = shown == nil || fill?.part == .strength ? rule.effect : ""
        return CardList(footnote: picked.isEmpty ? " " : RuleLook.detail(picked)) {
            HStack(alignment: .top, spacing: 0) {
                ForEach(RuleLook.effects, id: \.self) { effect in
                    let on = effect == picked
                    Button { setEffect(effect) } label: {
                        VStack(spacing: 7) {
                            RuleMark(effect: effect, size: 16)
                                .foregroundStyle(on ? RuleLook.color(effect) : Theme.mutedForeground.color)
                                .frame(width: 46, height: 46)
                                .background(on ? RuleLook.color(effect).opacity(0.2) : Theme.secondary.color, in: Circle())
                                .overlay(Circle().stroke(RuleLook.color(effect), lineWidth: on ? 2 : 0))
                            Text(RuleLook.short(effect))
                                .font(.system(size: 12, weight: on ? .semibold : .regular))
                                .foregroundStyle(on ? Theme.foreground.color : Theme.mutedForeground.color)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(RuleLook.name(effect))
                    .accessibilityHint(RuleLook.detail(effect))
                    .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                    .accessibilityIdentifier("rules.built.effect.\(effect)")
                }
            }
            .padding(.vertical, 14)
            .padding(.horizontal, 4)
            .litRow(fill?.part == .strength)
        }
        .id(RulePart.strength)
    }

    /// The weekdays are changed where they stand; everything else is a row.
    private func inPlace(_ place: SaidRule.Test) -> Bool {
        rule[place].map { $0.fact == "weekday" && !$0.not } ?? false
    }

    @ViewBuilder private func parts(_ section: Section) -> some View {
        let days = section.tests.filter { inPlace($0.place) }
        let rows = section.tests.filter { !inPlace($0.place) }
        ForEach(Array(days.enumerated()), id: \.element.index) { i, part in
            CardList(i == 0 ? section.title : nil) {
                DayChips(days: weekdays(part.place))
                    .padding(12)
                    .litRow(fill?.part == .test(part.index))
                    .id(RulePart.test(part.index))
            }
        }
        if !rows.isEmpty {
            CardList(days.isEmpty ? section.title : nil) {
                ForEach(rows, id: \.index) { part in
                    RulePartRow(
                        index: part.index, text: part.place.text, fact: rule[part.place]?.fact ?? "",
                        edit: { edit(part.place) },
                        drop: rule.canDrop(part.place) ? { set(part.place, nil) } : nil)
                }
            }
        }
    }

    /// All seven are no condition at all, so that takes it out, when something else is left.
    private func weekdays(_ place: SaidRule.Test) -> Binding<[Int]> {
        Binding(
            get: { rule[place]?[numbers: "days"] ?? [] },
            set: { days in
                guard var test = rule[place] else { return }
                if days.count == 7 { return rule.canDrop(place) ? set(place, nil) : () }
                test[numbers: "days"] = days
                set(place, test)
            })
    }
}

/// One part: what it is about, and what is picked. One of a kind this app
/// doesn't know is in the server's words and can only be left out.
private struct RulePartRow: View {
    let index: Int
    let text: String
    let fact: String
    let edit: () -> Void
    let drop: (() -> Void)?
    @Environment(\.ruleFill) private var fill

    /// The small word the name of the row makes needless: "Grupper: Fredagsbar", not "med Fredagsbar".
    private var value: String {
        let named = ["group", "member", "weekday", "month", "holiday", "schoolHoliday"]
        let small = ["med ", "på ", "i ", "with ", "on ", "in ", "at "]
        guard named.contains(fact), let word = small.first(where: { text.hasPrefix($0) }) else { return capitalize(text) }
        return capitalize(String(text.dropFirst(word.count)))
    }

    var body: some View {
        if TestEditor.facts.contains(fact) {
            Button(action: edit) { ValueRow(CasyStrings.rulesBuilt("fact.\(fact)"), value) }
                .buttonStyle(.cardRow)
                .litRow(fill?.part == .test(index))
                .id(RulePart.test(index))
                .accessibilityIdentifier("rules.built.test.\(index)")
        } else {
            CardRow(capitalize(text), leading: { EmptyView() }) {
                if let drop {
                    RowIconButton(icon: "x", label: CasyStrings.rulesTellDrop(capitalize(text)), action: drop)
                        .accessibilityIdentifier("rules.built.test.\(index).drop")
                }
            }
            .environment(\.cardRowWrapsLabel, true)
        }
    }
}

/// A name and what is picked for it, however long, a tap from changing.
private struct ValueRow: View {
    let name: String
    let value: String
    var color = Theme.foreground.color
    @Environment(\.cardRowIsFirst) private var isFirst

    init(_ name: String, _ value: String, color: Color = Theme.foreground.color) {
        self.name = name
        self.value = value
        self.color = color
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(name).font(.system(size: 15)).foregroundStyle(Theme.mutedForeground.color).layoutPriority(1)
            Text(value)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(color)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .trailing)
            LucideIcon("chevron-right", size: 16).foregroundStyle(Theme.mutedForeground.color.opacity(0.6))
        }
        .padding(.vertical, 10)
        .padding(.trailing, 16)
        .frame(minHeight: 52)
        .overlay(alignment: .top) { if !isFirst { Rectangle().fill(Theme.border.color).frame(height: 1) } }
        .padding(.leading, 16)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - The winter week

/// The week of the winter holiday as one of the rule's rows, orange until it is picked.
private struct WinterWeekRow: View {
    let open: () -> Void
    private let model = RulesModel.shared

    var body: some View {
        let week = model.winterWeek?.week
        Button(action: open) {
            ValueRow(
                CasyStrings.rulesSchool("winter"), week.map(CasyStrings.rulesSchoolWeek) ?? CasyStrings.rulesBuilt("pick"),
                color: week == nil ? Theme.primary.color : Theme.foreground.color)
        }
        .buttonStyle(.cardRow)
        .accessibilityIdentifier("rules.winter")
    }
}

private struct WinterWeekScreen: View {
    let close: String
    var picked: () -> Void = {}
    @Environment(\.closeSheet) private var closeSheet

    var body: some View {
        ScrollView {
            WinterWeekRows(picked: picked)
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
        }
        .casyPushedBar(CasyStrings.rulesSchool("winter"), close: close, action: closeSheet)
    }
}
