import CasyAPI
import CasyCore
import CasyUI
import SwiftUI

/// The part of a rule's screens the AI is using while it fills them in.
enum RulePart: Hashable {
    /// A row of Ny regel, by its kind ("window" for a time you can).
    case kind(String)
    case time, endTime, days, dates, amount, evening, morning, wholeDay, includeNever, strength
    /// One of a built rule's tests, in the order they are said.
    case test(Int)
}

/// What the AI's filling in does to a rule's settings: nil when a person holds them.
struct RuleFill: Equatable { var part: RulePart? }

extension EnvironmentValues {
    @Entry var ruleFill: RuleFill?
}

/// One moment of the filling in: the screen shown, the part lit, and for how long.
struct RuleFrame {
    enum Page {
        case kinds
        case rule(PersonalRule)
        case window(AvailableWindow)
        /// A built rule with the first so many of its tests put in; nil when it is done.
        case built(SaidRule, shown: Int?)
    }
    var page: Page
    var lit: RulePart?
    var ms: Int

    /// The same while one screen is being filled in, so only a new one slides in.
    var screen: String {
        switch page {
        case .kinds: "kinds"
        case .rule(let rule): rule.id
        case .window(let window): window.id
        case .built(let said, _): said.id
        }
    }

    var title: String {
        switch page {
        case .kinds: CasyStrings.rulesNew
        case .rule(let rule): CasyStrings.rulesKind(rule.kind.rawValue)
        case .window: CasyStrings.rulesWindowsTitle
        case .built: CasyStrings.rulesBuilt("title")
        }
    }
}

enum RuleTiming {
    /// The row under the box pressed, and the light's stop at each kind while we wait.
    static let press = 450
    static let look = 220
    /// A screen sliding in, and the look at it when it is done.
    static let screen = 550
    static let done = 600
    static let wheel = FillTiming.wheel
    static let tap = FillTiming.tap
    /// The most the whole playback takes, however many rules there are.
    static let longest = 10_000
}

/// The rules made as a person would by hand, frame by frame (Planlæg's
/// `fillScript`): the kind picked under Ny regel, then its time, days and
/// strength set, each lit even where the usual value is right, so every part of
/// the rule is seen. One already in the proposal is opened and only what
/// changed is done; one that stayed as it was isn't shown. A built rule (#292)
/// gets its tests one by one, its sentence growing with them, then what it does.
func ruleFillScript(
    from before: (rules: [PersonalRule], windows: [AvailableWindow], built: [SaidRule]), rules: [PersonalRule],
    windows: [AvailableWindow], built: [SaidRule]
) -> [RuleFrame] {
    var frames: [RuleFrame] = []

    func pick(_ kind: String) {
        frames.append(RuleFrame(page: .kinds, ms: RuleTiming.screen))
        frames.append(RuleFrame(page: .kinds, lit: .kind(kind), ms: RuleTiming.tap * 3 / 2))
    }

    for rule in rules where !before.rules.contains(where: { $0.says(rule) }) {
        let old = before.rules.first { $0.id == rule.id && $0.kind == rule.kind }
        if old == nil { pick(rule.kind.rawValue) }
        var r = old ?? freshRule(rule.kind)
        r.id = rule.id
        // A new one's days are tapped on from none.
        if old == nil, r.days != nil { r.days = [] }
        func push(_ lit: RulePart?, _ ms: Int, _ change: (inout PersonalRule) -> Void = { _ in }) {
            change(&r)
            frames.append(RuleFrame(page: .rule(r), lit: lit, ms: ms))
        }
        push(nil, RuleTiming.screen)
        /// Set when it differs; on a new rule also just lit.
        func set<T: Equatable>(_ part: RulePart, _ path: WritableKeyPath<PersonalRule, T>, _ ms: Int) {
            let same = r[keyPath: path] == rule[keyPath: path]
            if same, old != nil { return }
            push(part, same ? RuleTiming.tap * 3 / 2 : ms) { $0[keyPath: path] = rule[keyPath: path] }
        }
        if rule.time != nil { set(.time, \.time, RuleTiming.wheel) }
        for days in dayTaps(r.days ?? [], rule.days ?? []) { push(.days, RuleTiming.tap) { $0.days = days } }
        if r.from != rule.from || r.to != rule.to {
            // As a person taps them: the first day, then the last.
            push(.dates, RuleTiming.tap * 2) { $0.from = rule.from; $0.to = rule.from }
            if rule.to != rule.from { push(.dates, RuleTiming.tap * 2) { $0.to = rule.to } }
        }
        if (r.evenings ?? false) != (rule.evenings ?? false) {
            push(.dates, RuleTiming.tap * 2) { $0.evenings = rule.evenings }
        }
        if rule.minutes != nil { set(.amount, \.minutes, RuleTiming.tap * 2) }
        while let now = r.max, let want = rule.max, now != want {
            push(.amount, RuleTiming.tap) { $0.max = now + (now < want ? 1 : -1) }
        }
        if rule.max != nil { set(.amount, \.max, RuleTiming.tap) }
        if rule.evening != nil {
            if r.evening != rule.evening { push(.evening, RuleTiming.tap) }
            set(.evening, \.evening, RuleTiming.wheel)
        }
        if rule.morning != nil {
            if r.morning != rule.morning { push(.morning, RuleTiming.tap) }
            set(.morning, \.morning, RuleTiming.wheel)
        }
        set(.strength, \.strength, RuleTiming.tap * 2)
        push(nil, RuleTiming.done) { $0 = rule }
    }

    for window in windows where !before.windows.contains(where: { $0.says(window) }) {
        let old = before.windows.first { $0.id == window.id }
        if old == nil { pick("window") }
        var w = old ?? freshWindow()
        w.id = window.id
        if old == nil { w.days = [] }
        func push(_ lit: RulePart?, _ ms: Int, _ change: (inout AvailableWindow) -> Void = { _ in }) {
            change(&w)
            frames.append(RuleFrame(page: .window(w), lit: lit, ms: ms))
        }
        push(nil, RuleTiming.screen)
        if w.from != window.from || w.to != window.to {
            push(.dates, RuleTiming.tap * 2) { $0.from = window.from; $0.to = window.from }
            if window.to != window.from { push(.dates, RuleTiming.tap * 2) { $0.to = window.to } }
        }
        for days in dayTaps(w.days, window.days) { push(.days, RuleTiming.tap) { $0.days = days } }
        if w.wholeDay != window.wholeDay {
            push(.wholeDay, RuleTiming.tap * 2) {
                $0.start = window.wholeDay ? nil : "17:00"
                $0.end = window.wholeDay ? nil : "23:00"
            }
        }
        if w.start != window.start {
            push(.time, RuleTiming.wheel) { $0.start = window.start }
        } else if old == nil, !window.wholeDay {
            push(.time, RuleTiming.tap * 3 / 2)
        }
        if w.end != window.end {
            push(.endTime, RuleTiming.tap)
            push(.endTime, RuleTiming.wheel) { $0.end = window.end }
        }
        if w.includeNever != window.includeNever {
            push(.includeNever, RuleTiming.tap * 2) { $0.includeNever = window.includeNever }
        }
        push(nil, RuleTiming.done) { $0 = window }
    }

    for said in built where !before.built.contains(where: { $0.rule.says(said.rule) }) {
        func push(_ shown: Int?, _ lit: RulePart?, _ ms: Int) {
            frames.append(RuleFrame(page: .built(said, shown: shown), lit: lit, ms: ms))
        }
        push(0, nil, RuleTiming.screen)
        for i in said.tests.indices { push(i + 1, .test(i), RuleTiming.tap * 2) }
        push(said.tests.count, .strength, RuleTiming.tap * 2)
        push(nil, nil, RuleTiming.done)
    }

    // Many rules go by faster, so nobody waits long for them.
    let total = frames.reduce(0) { $0 + $1.ms }
    guard total > RuleTiming.longest else { return frames }
    return frames.map { frame in
        var quick = frame
        quick.ms = frame.ms * RuleTiming.longest / total
        return quick
    }
}

/// The days after each tap from `from` to `to`: the new ones on first, so at least one is always on.
private func dayTaps(_ from: [Int], _ to: [Int]) -> [[Int]] {
    var days = from
    var taps: [[Int]] = []
    for d in to where !days.contains(d) {
        days = (days + [d]).sorted()
        taps.append(days)
    }
    for d in from where !to.contains(d) {
        days.removeAll { $0 == d }
        taps.append(days)
    }
    return taps
}

/// The rule's own screens, filled in while you watch: nothing in them can be
/// pressed, a tap anywhere goes straight to the result.
struct RuleFillStage: View {
    let frame: RuleFrame
    let skip: () -> Void

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    switch frame.page {
                    case .kinds: RuleKindsList()
                    case .rule(let rule): RuleSettings(rule: .constant(rule))
                    case .window(let window): WindowSettings(window: .constant(window))
                    case .built(let said, let shown): RuleParts(said: said, rule: said.rule, shown: shown) { EmptyView() }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
            .onChange(of: frame.lit, initial: true) { _, part in
                if let part { withAnimation(.smooth(duration: 0.3)) { scroll.scrollTo(part) } }
            }
        }
        .environment(\.ruleFill, RuleFill(part: frame.lit))
        .id(frame.screen)
        .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .opacity))
        .accessibilityHidden(true)
        .overlay {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(perform: skip)
                .accessibilityElement()
                .accessibilityLabel(CasyStrings.tellThinking)
                .accessibilityIdentifier("rules.fill")
        }
    }
}

/// What the rules do, in full: written from the rules themselves, never from
/// what was said to the AI, so a misunderstanding shows before it is kept.
struct RuleEffects: View {
    let lines: [String]

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            LucideIcon("shield-check", size: 18)
                .foregroundStyle(Theme.primary.color)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 6) {
                Text(CasyStrings.rulesEffectTitle(lines.count))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.foreground.color)
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if lines.count > 1 { Text(verbatim: "•").foregroundStyle(Theme.primary.color) }
                        Text(line).fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.subheadline)
                    .foregroundStyle(Theme.foreground.color)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Theme.card.color, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("rules.tell.effects")
    }
}
