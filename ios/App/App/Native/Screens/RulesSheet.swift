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
    static let effects = ["never", "rather", "prefer", "can", "ask", "tell"]

    static func color(_ effect: String) -> Color {
        switch effect {
        case "never": Theme.never.color
        case "rather": Theme.amber600.color
        // A time you can is no type, but is shown beside them.
        case "prefer", "can", "yes": Theme.emerald600.color
        case "tell": Theme.sky700.color
        // What it fills in is no type to change to either.
        case "set", "nudge": Theme.violet700.color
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

    /// How a sentence begins (the server's `sayRule`, and `ruleSummary`), the longer first: what is
    /// said in the rule's colour.
    private static let leads = [
        "Du bliver spurgt først", "Du får besked", "Helst ikke", "Helst kun", "Aldrig", "Helst", "Kun",
        "You are asked first", "You are told", "Preferably only", "Preferably not", "Rather not", "Preferably",
        "Never", "Only", "Du kan godt", "Du kan", "You can",
        "Dit ja er klar", "Your yes is ready", "Når du planlægger", "When you plan", "Når der er gået", "After",
    ]

    static func sentence(_ text: String, _ effect: String) -> Text {
        guard let lead = leads.first(where: { text.hasPrefix($0 + " ") }) else { return Text(text) }
        let first = Text(lead).foregroundStyle(color(effect)).fontWeight(.semibold)
        return Text("\(first)\(Text(text.dropFirst(lead.count)))")
    }
}

extension EnvironmentValues {
    /// A cross or a line is drawn as it appears, when a rule has just been made (#300).
    @Entry var ruleMarkDraws = false
}

/// A cross, a line, a star, a question mark or a bell; a tick for a time you can, two for a yes that is ready, a wand for
/// what fills in a plan, and a day in the calendar for what finds one.
struct RuleMark: View {
    let effect: String
    let size: CGFloat
    var weight: CGFloat = 2.5
    @Environment(\.ruleMarkDraws) private var draws
    @State private var drawn = false

    var body: some View {
        switch effect {
        case "never": strokes(both: true)
        case "rather": strokes(both: false)
        case "prefer": Image(systemName: "star.fill").font(.system(size: size))
        case "can": Image(systemName: "checkmark").font(.system(size: size, weight: .bold))
        case "tell": LucideIcon("bell", size: size * 1.2)
        case "set": LucideIcon("wand-sparkles", size: size * 1.3)
        case "nudge": LucideIcon("calendar-heart", size: size * 1.3)
        case "yes": LucideIcon("check-check", size: size * 1.4, stroke: 2.5)
        default: Text(verbatim: "?").font(.system(size: size * 1.3, weight: .bold))
        }
    }

    private func strokes(both: Bool) -> some View {
        Strokes(both: both)
            .trim(from: 0, to: !draws || drawn ? 1 : 0)
            .stroke(style: line)
            .frame(width: size, height: size)
            .onAppear { withAnimation(.easeOut(duration: 0.4).delay(0.25)) { drawn = true } }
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

/// What stands in front of a rule wherever there is one: its type's mark in a
/// round field of its colour. Anything else in the same lists (a period, a kind
/// to pick) has its icon in the same round field, without a type's colour.
struct RuleBadge: View {
    private enum Face { case type(String), icon(String, Color) }
    private let face: Face
    private let size: CGFloat

    init(_ effect: String, size: CGFloat = 30) {
        face = .type(effect)
        self.size = size
    }

    init(icon: String, color: Color = Theme.mutedForeground.color, size: CGFloat = 30) {
        face = .icon(icon, color)
        self.size = size
    }

    var body: some View {
        // Unlike a row's icon it stays at the largest text sizes: it says the rule's type.
        mark
            .frame(width: size, height: size)
            .background(color.opacity(0.18), in: Circle())
            .accessibilityHidden(true)
    }

    private var color: Color {
        switch face {
        case .type(let effect): RuleLook.color(effect)
        case .icon(_, let color): color
        }
    }

    @ViewBuilder private var mark: some View {
        switch face {
        case .type(let effect): RuleMark(effect: effect, size: size * 0.38).foregroundStyle(color)
        case .icon(let name, _): LucideIcon(name, size: size * 0.53).foregroundStyle(color)
        }
    }
}

extension PersonalRule {
    /// Its type, as a built rule's effect.
    var effect: String { strength.rawValue }
}

extension View {
    /// A card that is no list, with the lists' own ground and outline.
    func ruleSurface() -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return background(Theme.card.color, in: shape).overlay(shape.strokeBorder(Theme.border.color, lineWidth: 1))
    }
}

// MARK: - The rule itself

/// What the rule says beside its mark, and under it the month it is felt in.
/// The same card for a built rule, a ready-made one and a time you can.
struct RuleCard: View {
    let effect: String
    let text: String
    var detail: String?
    var days: RuleDays?
    /// Its words are on their way.
    var busy = false
    /// In place of the type's mark, for what has none (a period).
    var badge: RuleBadge?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                badge ?? RuleBadge(effect, size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    RuleLook.sentence(text, effect)
                        .font(.system(size: 17))
                        .foregroundStyle(Theme.foreground.color)
                        .fixedSize(horizontal: false, vertical: true)
                        .opacity(busy ? 0.45 : 1)
                        .accessibilityIdentifier("rules.built.say")
                    if let detail {
                        Text(detail).font(.system(size: 13)).foregroundStyle(Theme.mutedForeground.color)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16)
            if let days { days }
        }
        .ruleSurface()
    }
}

/// The days the rule is felt on, marked in a month to leaf through; one line
/// when there are no days to show.
struct RuleDays: View {
    let effect: String
    let days: RuleMarks
    let line: String?

    init(_ said: SaidRule) {
        effect = said.rule.effect
        days = RuleMarks(said)
        line = switch said.depends {
        case "days", "calendar", "event", "answer", "weather", "town", "travelBy": builtDetail(said)
        default: days.isEmpty ? builtDetail(said) : days.everyDayInPart ? CasyStrings.rulesBuilt("everyDay") : nil
        }
    }

    /// A ready-made rule's days are in the rule itself; the kinds that hang on
    /// your plans say what they go by.
    init(_ rule: PersonalRule) {
        effect = rule.effect
        days = RuleMarks(rule)
        line = switch rule.kind {
        case .notBefore, .notAfter, .dayFree, .quiet:
            days.isEmpty
                ? CasyStrings.rulesBuilt("none") : days.everyDayInPart ? CasyStrings.rulesBuilt("everyDay") : nil
        case .restAfterLate where rule.morning == nil: CasyStrings.rulesPreview("legacy")
        case .buffer, .perWeek, .earlyStart, .restAfterLate: CasyStrings.rulesPreview(rule.kind.rawValue)
        }
    }

    init(_ window: AvailableWindow) {
        effect = "can"
        days = RuleMarks(window)
        line = days.isEmpty ? CasyStrings.rulesBuilt("none") : nil
    }

    var body: some View {
        if let line {
            Text(line)
                .font(.system(size: 13))
                .foregroundStyle(Theme.mutedForeground.color)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
                .accessibilityIdentifier("rules.built.dates")
        } else {
            RuleMonth(effect: effect, days: days)
                .padding(.horizontal, 8)
                .padding(.bottom, 10)
                // Another first day is another month to open on.
                .id(days.first)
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

    init(_ rule: PersonalRule) {
        switch rule.kind {
        case .notBefore, .notAfter:
            add(weekdays: rule.days ?? [], 1)
            everyDayInPart = Set(rule.days ?? []).count == 7
        case .dayFree: add(weekdays: rule.days ?? [], 2)
        case .quiet: add(weekdays: Array(1...7), from: rule.from, to: rule.to, rule.evenings == true ? 1 : 2)
        case .buffer, .perWeek, .earlyStart, .restAfterLate: break
        }
    }

    init(_ window: AvailableWindow) {
        add(weekdays: window.days, from: window.from, to: window.to, window.wholeDay ? 2 : 1)
    }

    var isEmpty: Bool { level.isEmpty }

    /// Those weekdays (1 Monday) from today and a year on, within the dates given.
    private mutating func add(weekdays: [Int], from: String? = nil, to: String? = nil, _ mark: Int) {
        let today = startOfDay(Native.now, appTimeZone)
        for i in 0..<365 {
            let date = addDays(today, i, appTimeZone)
            let key = dayKey(date, appTimeZone)
            if let to, key > to { return }
            if let from, key < from { continue }
            if weekdays.contains((dayOfWeek(date, appTimeZone) + 6) % 7 + 1) { add(key, mark) }
        }
    }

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
                Text(monthTitle(month, now: Native.now, lang))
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
/// and, for one kept, Slet regel under the card. The same page for every rule.
struct RuleLookPage<Content: View>: View {
    struct Removal {
        let label: String
        let ask: String
        let id: String
        let action: () async throws -> Void
    }

    var title = CasyStrings.rulesBuilt("title")
    var editLabel = CasyStrings.rulesBuilt("edit")
    /// Kept already, not only proposed.
    let isKept: Bool
    var removal: Removal?
    let edit: () -> Void
    @ViewBuilder let content: Content
    @Environment(\.closeSheet) private var closeSheet
    @State private var removing = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                content
                if let removal {
                    Button { removing = true } label: {
                        Text(removal.label)
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.red600.color)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 12)
                    .accessibilityIdentifier(removal.id)
                    .askFirst(
                        AskWords(message: removal.ask, confirm: CasyStrings.rulesDeleteConfirm),
                        isPresented: $removing, action: removal.action)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .accessibilityIdentifier("rules.built.look")
        .casyPushedBar(title, close: isKept ? CasyStrings.done : CasyStrings.cancel, action: closeSheet)
        .safeAreaInset(edge: .bottom) {
            FlowButton(action: edit) { Text(editLabel) }
                .accessibilityIdentifier("rules.edit")
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
        }
    }
}

/// A built rule looked at, and Ret regel from there.
struct BuiltEditor: View {
    let start: SaidRule
    let isNew: Bool
    let finished: () -> Void
    /// For one only proposed so far: handed back changed, nothing kept.
    var change: ((SaidRule) -> Void)?
    /// The periods proposed with it, not kept yet (#293).
    var proposed: [SaidState] = []
    private let model = RulesModel.shared
    @State private var said: SaidRule
    @State private var editing = false
    @State private var picking = false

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
        RuleLookPage(
            isKept: change == nil,
            removal: isNew
                ? nil
                : .init(
                    label: CasyStrings.rulesDelete,
                    ask: ["never", "rather"].contains(start.rule.effect)
                        ? CasyStrings.rulesDeleteAsk : CasyStrings.rulesDeleteAskOther,
                    id: "rules.delete"
                ) {
                    try await model.removeBuilt(start.id)
                    finished()
                },
            edit: { editing = true }
        ) {
            // One about plans, or with a yes ready (#299), is felt on no days.
            RuleCard(
                effect: said.rule.effect, text: said.say,
                detail: said.rule.hasDays ? nil : builtDetail(said),
                days: said.rule.hasDays ? RuleDays(said) : nil)
            if change == nil, said.rule.effect == "nudge" { NudgeNeedsPush() }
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
            if change == nil { HomeRows(rules: [said.rule], missing: true, close: CasyStrings.done) }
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

/// A rule that finds a day (#299) is only felt as a notification: without them it
/// says so, and turns them on where it stands.
private struct NudgeNeedsPush: View {
    @State private var permission: String?
    @State private var busy = false

    var body: some View {
        VStack(spacing: 0) {
            if permission == "prompt" {
                CardList(footnote: CasyStrings.rulesBuilt("nudge.push")) {
                    Button {
                        busy = true
                        Task {
                            _ = await PushWork.shared.enable()
                            permission = await PushWork.shared.permission()
                            busy = false
                        }
                    } label: {
                        CardRow(CasyStrings.pushTurnOn, icon: "bell")
                    }
                    .buttonStyle(.cardRow)
                    .disabled(busy)
                    .accessibilityIdentifier("rules.nudge.push")
                }
            } else if permission == "denied" {
                CardList(footnote: CasyStrings.rulesBuilt("nudge.push")) {
                    CardRow(CasyStrings.pushDeniedTitle, icon: "bell", detail: CasyStrings.pushDenied, wrap: true)
                }
            }
        }
        .task { permission = await PushWork.shared.permission() }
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
                    if isKept {
                        HomeRows(rules: [rule], close: CasyStrings.cancel) { say(again: true) { _ in } }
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
                    start: test, states: states, choosesPlan: rule.isAboutPlans && place.in == "any",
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
        // One that finds a day always says how long it may be.
        if place.in == "set" { return set.count > 1 && self[place]?.fact != "unmet" }
        // One with a yes ready (#299) always says whom it is for.
        if effect == "yes", place.in == "any", let all = any.dropFirst(place.all).first {
            let who = all.indices.filter { ["group", "member", "by"].contains(all[$0].fact) && !all[$0].not }
            if who == [place.test] { return false }
        }
        let always = any.allSatisfy(\.isEmpty)
        return place.in == "except"
            ? !always || except.count > 1 || (except.first?.count ?? 0) > 1
            : any.count > 1 || (any.first?.count ?? 0) > 1
    }
}

/// The types as their marks, the picked one in its colour. A ready-made rule has
/// only the first two.
struct RuleTypes: View {
    var effects = RuleLook.effects
    let picked: String
    let set: (String) -> Void

    var body: some View {
        CardList(footnote: RuleLook.detail(picked)) {
            HStack(alignment: .top, spacing: 0) {
                ForEach(effects, id: \.self) { effect in
                    let on = effect == picked
                    Button { set(effect) } label: {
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
        }
    }
}

/// A rule's parts, as Ret regel shows them.
struct RuleParts<More: View>: View {
    let said: SaidRule
    /// With the changes the sentence hasn't caught up with.
    let rule: BuiltRule
    var busy = false
    /// A part changed, or left out for nil.
    var set: (SaidRule.Test, RuleTest?) -> Void = { _, _ in }
    var setEffect: (String) -> Void = { _ in }
    var edit: (SaidRule.Test) -> Void = { _ in }
    /// What comes after the rule's own.
    @ViewBuilder var more: More

    private struct Section: Identifiable {
        let id: String
        let title: String?
        var tests: [(index: Int, place: SaidRule.Test)]
    }

    /// One section for each list of tests that must all fit at once.
    private var sections: [Section] {
        var out: [Section] = []
        for (index, place) in said.tests.enumerated() {
            // How long it may be (#299) stands with the groups it is about.
            let id = rule[place]?.fact == "unmet" ? "any-0" : "\(place.in)-\(place.all)"
            if let i = out.firstIndex(where: { $0.id == id }) {
                out[i].tests.append((index, place))
            } else {
                let title = place.in == "set" ? "\(rule.effect).fills" : place.in == "except" ? "except" : place.all == 0 ? nil : "orWhen"
                out.append(Section(id: id, title: title.map { CasyStrings.rulesBuilt($0) }, tests: [(index, place)]))
            }
        }
        return out
    }

    var body: some View {
        RuleCard(effect: said.rule.effect, text: said.say, busy: busy)
        if rule.hasDays { RuleTypes(picked: rule.effect, set: setEffect) }
        ForEach(sections) { section in
            parts(section)
        }
        more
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
            }
        }
        if !rows.isEmpty {
            CardList(days.isEmpty ? section.title : nil) {
                ForEach(rows, id: \.index) { part in
                    RulePartRow(
                        index: part.index, text: part.place.text, fact: rule[part.place]?.fact ?? "",
                        who: rule[part.place].map { $0[strings: "groups"] + $0[strings: "people"] } ?? [],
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
    /// The groups or people picked, whose pictures are shown.
    let who: [String]
    let edit: () -> Void
    let drop: (() -> Void)?

    var body: some View {
        if TestEditor.facts.contains(fact) {
            Button(action: edit) { ValueRow(RuleFacts.name(fact), RuleFacts.value(text, fact), who: who) }
                .buttonStyle(.cardRow)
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
    let color: Color
    let who: [String]
    private let groups = GroupsModel.shared
    @Environment(\.cardRowIsFirst) private var isFirst
    @Environment(\.dynamicTypeSize) private var textSize

    init(_ name: String, _ value: String, color: Color = Theme.foreground.color, who: [String] = []) {
        self.name = name
        self.value = value
        self.color = color
        self.who = who
    }

    private var faces: [RuleFace] {
        textSize.isAccessibilitySize ? [] : groups.ruleFaces(who)
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(name).font(.system(size: 15)).foregroundStyle(Theme.mutedForeground.color).layoutPriority(1)
            HStack(spacing: 8) {
                if !faces.isEmpty {
                    HStack(spacing: -7) { ForEach(faces) { $0.avatar(.small) } }
                }
                Text(value)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(color)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
            }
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
        .task { if !who.isEmpty, groups.groups == nil { await groups.load() } }
    }
}

// MARK: - Pictures

/// A group or a person a rule can be about, with their picture.
struct RuleFace: Identifiable {
    let id: String
    let name: String
    let index: Int
    let url: String?

    func avatar(_ size: AvatarSize) -> Avatar {
        Avatar(name: name, index: index, size: size, url: url.flatMap(URL.init(string:)))
    }
}

extension GroupsModel {
    /// Coloured by their place in Grupper, as everywhere else.
    var ruleGroups: [RuleFace] {
        (groups ?? []).enumerated().map { RuleFace(id: $1.id, name: $1.name, index: $0, url: $1.pictureUrl) }
    }

    /// The first of those a rule names.
    func ruleFaces(_ who: [String]) -> [RuleFace] {
        who.isEmpty ? [] : Array((ruleGroups + rulePeople).filter { who.contains($0.id) }.prefix(3))
    }

    /// The people in your groups, each once, by name.
    var rulePeople: [RuleFace] {
        var seen: Set<String> = []
        return (groups ?? []).flatMap(\.members)
            .filter { !$0.isYou && seen.insert($0.profileId).inserted }
            .sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
            .enumerated().map { RuleFace(id: $1.profileId, name: $1.name, index: $0, url: $1.avatarUrl) }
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

// MARK: - Your town and how you get around

/// What a rule needs to know of you before it can say anything: your town, for the
/// weather (#297) and for how long it takes to get somewhere (#305), and how you
/// get around. A row each, orange until it is picked, shown where such a rule is
/// made or opened. Kept at once, for every rule; `picked` after each.
struct HomeRows: View {
    let rules: [BuiltRule]
    /// Only what isn't picked yet.
    var missing = false
    let close: String
    var picked: () -> Void = {}
    private let model = RulesModel.shared
    @State private var opened: Need?

    private enum Need: String, Identifiable {
        case town, way
        var id: String { rawValue }
    }

    private var needs: [Need] {
        guard let home = model.town else { return [] }
        let town = rules.contains { $0.asksWeather || $0.asksTravel } && !(missing && home.town != nil)
        let way = rules.contains(where: \.asksWay) && !(missing && home.by != nil)
        return (town ? [.town] : []) + (way ? [.way] : [])
    }

    private var footnote: String {
        [
            rules.contains(where: \.asksTravel) ? CasyStrings.rulesTravel("footnote") : nil,
            rules.contains(where: \.asksWeather) ? CasyStrings.rulesWeather("footnote") : nil,
        ].compactMap { $0 }.joined(separator: " ")
    }

    var body: some View {
        // The group stays while a picker it opened is on screen, though nothing is missing any more.
        VStack(spacing: 0) {
            if !needs.isEmpty {
                CardList(footnote: footnote) {
                    ForEach(needs) { need in
                        switch need {
                        case .town: row(.town, CasyStrings.rulesWeather("town"), model.town?.name)
                        case .way:
                            row(.way, CasyStrings.rulesTravel("way"), model.town?.by.map { CasyStrings.rulesTravel("by.\($0)") })
                        }
                    }
                }
            }
        }
        .navigationDestination(item: $opened) { need in
            switch need {
            case .town: TownPicker(close: close, finished: done)
            case .way: WayPicker(close: close, finished: done)
            }
        }
    }

    private func row(_ need: Need, _ name: String, _ value: String?) -> some View {
        Button { opened = need } label: {
            ValueRow(
                name, value ?? CasyStrings.rulesWeather("pick"),
                color: value == nil ? Theme.primary.color : Theme.foreground.color)
        }
        .buttonStyle(.cardRow)
        .accessibilityIdentifier("rules.\(need.rawValue)")
    }

    private func done() {
        opened = nil
        picked()
    }
}

/// How you get around (#305): a tap picks it and goes back.
private struct WayPicker: View {
    let close: String
    let finished: () -> Void
    private let model = RulesModel.shared
    @Environment(\.closeSheet) private var closeSheet
    @State private var picking: String?
    @State private var failure: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let failure { Notice(failure, tone: .error, bare: true).padding(.bottom, 12) }
                CardList(footnote: CasyStrings.rulesTravel("way.footnote"), spaced: false) {
                    ForEach(TravelWays.all, id: \.self) { by in
                        PickRow(CasyStrings.rulesTravel("by.\(by)"), picked: (picking ?? model.town?.by) == by) { pick(by) }
                            .accessibilityIdentifier("rules.way.\(by)")
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .casyPushedBar(CasyStrings.rulesTravel("way"), close: close, action: closeSheet)
        .disabled(picking != nil)
    }

    private func pick(_ by: String) {
        picking = by
        failure = nil
        Task {
            defer { picking = nil }
            do {
                try await model.setTravelBy(by)
                finished()
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}

/// The town your rules go by: a tap picks it and goes back.
private struct TownPicker: View {
    let close: String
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
        .casyPushedBar(CasyStrings.rulesWeather("town"), close: close, action: closeSheet)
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
