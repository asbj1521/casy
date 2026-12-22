import CasyAPI
import CasyCore
import CasyUI
import SwiftUI

// What plays while the AI makes a rule (#300), all on one screen: your words over
// every part a rule can be made of. When the answer is here a few lights look
// through them all, each asking of one after another "is it this?": a no closes
// it, until each has found the one it is after.
// They line up, are set one by one, and join into the rule, where your words stood. Only the
// answer decides what is picked, so what you see made is what you get.

// MARK: - The parts

/// Every kind of test a rule can be made of, in the order they stand, each with an
/// icon of its own.
enum RuleFacts {
    static let all: [(fact: String, icon: String)] = [
        ("weekday", "calendar-days"), ("clock", "clock"), ("month", "calendar"), ("dates", "calendar-range"),
        ("yearly", "cake"), ("nth", "list-ordered"), ("monthDay", "calendar-check"),
        ("parity", "columns-2"), ("everyWeeks", "repeat"), ("holiday", "flag"), ("schoolHoliday", "backpack"),
        ("squeezed", "layers"), ("dark", "moon"), ("notice", "hourglass"),
        ("group", "users"), ("member", "user"), ("groupSize", "users-round"), ("coming", "user-check"),
        ("comingCount", "hash"), ("knownComing", "handshake"), ("by", "megaphone"),
        ("state", "bookmark"), ("workDay", "briefcase"), ("emptyDay", "calendar-x"), ("near", "move-horizontal"),
        ("earlyNext", "sunrise"), ("lateBefore", "bed"), ("already", "list-checks"),
        ("row", "link"), ("keepFree", "armchair"), ("away", "plane"), ("named", "text-search"),
        ("event", "utensils"), ("place", "map-pin"), ("length", "timer"), ("travel", "route"),
        ("repeats", "refresh-cw"), ("answer", "circle-question-mark"), ("sky", "cloud-sun"),
        ("temperature", "thermometer"), ("wind", "wind"),
        // What a plan is filled in with (#299).
        ("starts", "alarm-clock"), ("lasts", "clock-fading"), ("where", "house"),
        // How long it may be before a day is found.
        ("unmet", "hourglass"),
    ]

    private static let icons = Dictionary(uniqueKeysWithValues: all.map { ($0.fact, $0.icon) })

    /// One a newer server made up has the icon of no kind in particular.
    static func icon(_ fact: String) -> String { icons[fact] ?? "list-checks" }

    /// How many stand in a row.
    static let columns = 7

    /// How far each part stands from the nearest of these, in steps.
    static func distances(to needed: Set<String>) -> [String: Double] {
        func place(_ i: Int) -> (Double, Double) {
            let row = i / columns
            let inRow = min(columns, all.count - row * columns)
            return (Double(row), Double(i % columns) + Double(columns - inRow) / 2)
        }
        let goals = all.indices.filter { needed.contains(all[$0].fact) }.map(place)
        return Dictionary(uniqueKeysWithValues: all.indices.map { i in
            let (row, column) = place(i)
            return (all[i].fact, goals.map { hypot($0.0 - row, $0.1 - column) }.min() ?? 0)
        })
    }

    static func name(_ fact: String) -> String { CasyStrings.rulesBuilt("fact.\(fact)") }

    /// What is picked, without the small word the name in front makes needless:
    /// "Grupper: Fredagsbar", not "med Fredagsbar".
    static func value(_ text: String, _ fact: String) -> String {
        let named = ["group", "member", "weekday", "month", "holiday", "schoolHoliday"]
        let small = ["med ", "på ", "i ", "with ", "on ", "in ", "at "]
        guard named.contains(fact), let word = small.first(where: { text.hasPrefix($0) }) else { return capitalize(text) }
        return capitalize(String(text.dropFirst(word.count)))
    }
}

// MARK: - What is made

/// One part of a rule being made.
struct RulePiece: Equatable, Identifiable {
    enum Value: Equatable { case days([Int]), text(String) }
    var id: String
    let fact: String
    let value: Value
    var except = false
    /// The groups or people it names, whose pictures are shown.
    var who: [String] = []
    /// What it is set to so far; nil until it is its turn.
    var shown: Value?

    /// The values it goes through on its way: a day tapped on at a time, a clock or
    /// a count running up to where it stops.
    var steps: [Value] {
        switch value {
        case .days(let days): days.indices.map { .days(Array(days[...$0])) }
        case .text(let text): RulePiece.rolled(text, clock: !text.matches(of: /\d\d:\d\d/).isEmpty, counts: counted).map { .text($0) }
        }
    }

    private var counted: Bool {
        ["near", "notice", "groupSize", "comingCount", "length", "travel", "already", "row", "temperature", "wind"].contains(fact)
    }

    /// The last clock in it runs its last hour and a half, else its last number the last three.
    static func rolled(_ text: String, clock: Bool, counts: Bool) -> [String] {
        if clock, let last = text.matches(of: /(\d\d):(\d\d)/).last, let h = Int(last.1), let m = Int(last.2) {
            return stride(from: -90, through: 0, by: 15).map { back in
                let at = (h * 60 + m + back + 1440) % 1440
                return text.replacingCharacters(in: last.range, with: String(format: "%02d:%02d", at / 60, at % 60))
            }
        }
        if counts, let last = text.matches(of: /\d+/).last, let n = Int(last.0), n < 1000 {
            return (max(0, n - 3)...n).map { text.replacingCharacters(in: last.range, with: String($0)) }
        }
        return [text]
    }
}

/// A rule, a time you can or a period being made: its parts, and what it is when they have joined.
struct RuleBuild: Equatable, Identifiable {
    private(set) var id: String
    /// Its type; nil for a period, which has none.
    let effect: String?
    let text: String
    var detail: String?
    var pieces: [RulePiece]

    init(_ rule: PersonalRule) {
        id = rule.id
        effect = rule.effect
        text = ruleSummary(rule)
        let from = CasyStrings.rulesProse("notBefore", rule.time ?? rule.morning ?? "", "")
        let until = CasyStrings.rulesProse("notAfter", rule.time ?? rule.evening ?? "", "")
        // Each ready-made kind is only some of the parts put together, as the server reads them (`asFixedKind`).
        let parts: [(String, String)] = switch rule.kind {
        case .notBefore: [("clock", from)]
        case .notAfter: [("clock", until)]
        case .dayFree: []
        case .quiet:
            [("dates", ruleDates(rule.from ?? "", rule.to ?? ""))]
                + (rule.evenings == true ? [("clock", CasyStrings.rulesProse("notAfter", "17:00", ""))] : [])
        case .buffer: [("near", CasyStrings.rulesMinutes(rule.minutes ?? 30))]
        case .perWeek:
            [("already", rule.max == 1 ? CasyStrings.rulesProse("perWeekOne") : CasyStrings.rulesProse("perWeek", rule.max ?? 2))]
        case .earlyStart: [("clock", until), ("earlyNext", from)]
        case .restAfterLate:
            rule.morning == nil
                ? [("lateBefore", CasyStrings.rulesProse("restEvening"))] : [("lateBefore", until), ("clock", from)]
        }
        pieces = parts.map { fact, words in
            RulePiece(
                id: "\(rule.id).\(fact)", fact: fact,
                value: .text(capitalize(words.trimmingCharacters(in: .whitespaces))))
        }
        if let days = rule.days, rule.kind == .dayFree || days.count < 7 { pieces.append(Self.days(days, rule.id)) }
    }

    init(_ window: AvailableWindow) {
        id = window.id
        effect = "can"
        text = windowSentence(window)
        detail = windowDetail(window)
        pieces = [RulePiece(id: "\(window.id).dates", fact: "dates", value: .text(windowDetail(window)))]
        if window.days.count < 7 { pieces.append(Self.days(window.days, window.id)) }
        if let start = window.start, let end = window.end {
            pieces.append(RulePiece(id: "\(window.id).clock", fact: "clock", value: .text("\(start) - \(end)")))
        }
    }

    init(_ said: SaidRule) {
        id = said.id
        effect = said.rule.effect
        text = said.say
        pieces = said.tests.enumerated().map { i, place in
            let test = said.rule[place]
            let fact = test?.fact ?? ""
            let days = fact == "weekday" && test?.not == false ? test?[numbers: "days"] ?? [] : []
            return RulePiece(
                id: "\(said.id).\(i)", fact: fact,
                value: days.isEmpty ? .text(RuleFacts.value(place.text, fact)) : .days(days.sorted()),
                except: place.in == "except",
                who: test.map { $0[strings: "groups"] + $0[strings: "people"] } ?? [])
        }
    }

    init(_ said: SaidState) {
        id = said.id
        effect = nil
        text = said.state.name
        detail = stateDetail(said)
        pieces = [RulePiece(id: "\(said.id).state", fact: "state", value: .text(said.state.name))]
    }

    private static func days(_ days: [Int], _ id: String) -> RulePiece {
        RulePiece(id: "\(id).weekday", fact: "weekday", value: .days(days.sorted()))
    }

    /// Told apart from another way to read the same words, which may carry the same ids.
    func numbered(_ n: Int) -> RuleBuild {
        var new = self
        new.id = "\(n).\(id)"
        for i in pieces.indices { new.pieces[i].id = "\(n).\(pieces[i].id)" }
        return new
    }

    /// With what it already had in place, so only what changed is set.
    func over(_ old: RuleBuild?) -> RuleBuild {
        guard let old else { return self }
        var new = self
        for i in pieces.indices
        where old.pieces.contains(where: {
            $0.fact == pieces[i].fact && $0.value == pieces[i].value && $0.except == pieces[i].except
        }) {
            new.pieces[i].shown = pieces[i].value
        }
        return new
    }
}

// MARK: - The script

/// One moment of it, and for how long.
struct RuleFrame: Equatable {
    /// The parts asked about right now, one for each light still looking.
    var looking: Set<String> = []
    /// The name over them: the longest looking light's, or what was just found.
    var name: String?
    /// The parts that were not the one.
    var gone: Set<String> = []
    /// The parts taken so far.
    var picked: Set<String> = []
    /// What is being made; empty while we wait, when nothing is known.
    var builds: [RuleBuild] = []
    /// The parts it takes stand as rows.
    var lined = false
    /// The part being set.
    var lit: String?
    /// How many of `builds` have joined into what they are.
    var joined = 0
    /// Felt in the hand.
    var tap = false
    var ms = 0

    /// No answer yet.
    var waiting: Bool { builds.isEmpty }
}

enum RuleTiming {
    /// The least we are seen thinking before an answer is shown.
    static let think = 700
    /// All the looking, and the longest a light stops at one part.
    static let search = 3800
    static let stop = 460
    /// A found one's name stays this long.
    static let found = 420
    static let line = 650
    static let tap = 230
    static let roll = 45
    static let set = 260
    static let join = 700
    static let done = 500
    /// The most the rest takes once they are found, however many rules there are.
    static let longest = 5000
}

/// The lights' way through the parts: each has its own share of those not used,
/// from the far ones in, and at last the one it is after. The shares differ, so some
/// find theirs while others still look, and together they look at every part.
private func search(for needed: [String]) -> [RuleFrame] {
    let lights = max(3, needed.count)
    var unused = RuleFacts.all.map(\.fact).filter { !needed.contains($0) }.shuffled()
    // A light with nothing to find (there are always a few of them) has the least to do.
    let goals = Array(repeating: nil, count: lights - needed.count) + needed.shuffled().map(Optional.some)
    let weights = goals.indices.map { 0.65 + 0.7 * Double($0) / Double(lights - 1) }
    let share = Double(unused.count) / weights.reduce(0, +)
    let paths = goals.enumerated().map { k, goal -> [String] in
        let count = k == lights - 1 ? unused.count : min(unused.count, Int((weights[k] * share).rounded()))
        let mine = unused.prefix(count)
        unused.removeFirst(count)
        guard let goal else { return Array(mine) }
        let far = RuleFacts.distances(to: [goal]).mapValues { $0 + .random(in: 0..<2) }
        return mine.sorted { far[$0]! > far[$1]! } + [goal]
    }
    let longest = paths.indices.max { paths[$0].count < paths[$1].count }!
    let stop = min(RuleTiming.stop, RuleTiming.search / (paths[longest].count + 1))
    // Each moves at its own moment, never all at once; the last move is off the last part.
    let moves = paths.indices.flatMap { k in
        (0...paths[k].count).map { (at: $0 * stop + k * stop / lights, light: k, step: $0) }
    }.sorted { $0.at < $1.at }

    var now = RuleFrame()
    var nameFrom = 0
    return moves.enumerated().map { i, move in
        let path = paths[move.light]
        now.tap = false
        if move.step > 0 {
            let was = path[move.step - 1]
            now.looking.remove(was)
            if was == goals[move.light] {
                now.picked.insert(was)
                now.name = was
                now.tap = true
                nameFrom = move.at + RuleTiming.found
            } else {
                now.gone.insert(was)
            }
        }
        if move.step < path.count {
            now.looking.insert(path[move.step])
            if move.light == longest, move.at >= nameFrom { now.name = path[move.step] }
        }
        now.ms = i + 1 < moves.count ? moves[i + 1].at - move.at : RuleTiming.found
        return now
    }
}

/// The parts the answer takes, found among them all.
func ruleSearchScript(_ builds: [RuleBuild]) -> [RuleFrame] {
    guard !builds.isEmpty else { return [] }
    // One this app doesn't know yet isn't up there to be found.
    let known = Set(RuleFacts.all.map(\.fact))
    var taken: Set<String> = []
    let needed = builds.flatMap(\.pieces).map(\.fact).filter { known.contains($0) && taken.insert($0).inserted }
    return search(for: needed).map { frame in
        var frame = frame
        frame.builds = builds
        return frame
    }
}

/// Those parts lined up, set and joined, a rule at a time. What was there before
/// and stayed as it was isn't shown.
func ruleMakeScript(_ builds: [RuleBuild]) -> [RuleFrame] {
    guard !builds.isEmpty else { return [] }
    var now = RuleFrame(picked: Set(builds.flatMap(\.pieces).map(\.fact)), builds: builds)
    var frames: [RuleFrame] = []
    func push(_ ms: Int, tap: Bool = false, _ change: (inout RuleFrame) -> Void) {
        change(&now)
        now.ms = ms
        now.tap = tap
        frames.append(now)
    }
    push(RuleTiming.line) {
        $0.lined = true
    }
    for b in builds.indices {
        for p in builds[b].pieces.indices where builds[b].pieces[p].shown == nil {
            let piece = builds[b].pieces[p]
            let steps = piece.steps
            let rolls = if case .text = piece.value { steps.count > 1 } else { false }
            for (i, step) in steps.enumerated() {
                push(rolls ? RuleTiming.roll : RuleTiming.tap, tap: i == 0 || !rolls) {
                    $0.lit = piece.id
                    $0.builds[b].pieces[p].shown = step
                }
            }
            push(RuleTiming.set) { _ in }
        }
        push(RuleTiming.join, tap: true) {
            $0.lit = nil
            $0.joined = b + 1
        }
    }
    push(RuleTiming.done) { _ in }

    // Many rules go by faster, so nobody waits long for them.
    let total = frames.reduce(0) { $0 + $1.ms }
    guard total > RuleTiming.longest else { return frames }
    return frames.map { frame in
        var quick = frame
        quick.ms = frame.ms * RuleTiming.longest / total
        return quick
    }
}

// MARK: - The screen

/// Nothing in it can be pressed; a tap anywhere goes straight to the result.
struct RuleFillStage: View {
    /// What was said.
    let words: String
    let frame: RuleFrame
    let skip: () -> Void
    @Namespace private var space

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(spacing: 12) {
                    if frame.joined == 0 {
                        said.transition(.opacity)
                    }
                    if frame.lined {
                        ForEach(Array(frame.builds.enumerated()), id: \.element.id) { i, build in
                            if i < frame.joined {
                                RuleCard(
                                    effect: build.effect ?? "", text: build.text, detail: build.detail,
                                    badge: build.effect == nil ? RuleBadge(icon: RuleFacts.icon("state"), size: 34) : nil
                                )
                                .environment(\.ruleMarkDraws, true)
                                .id(build.id)
                                .transition(.scale(scale: 0.94).combined(with: .opacity))
                            } else {
                                rows(build).transition(
                                    .asymmetric(
                                        insertion: .opacity,
                                        removal: .scale(scale: 0.6, anchor: .top).combined(with: .opacity)))
                            }
                        }
                    } else {
                        parts
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
            .onChange(of: frame.lit) { _, piece in
                if let piece { withAnimation(.smooth(duration: 0.3)) { scroll.scrollTo(piece) } }
            }
            .onChange(of: frame.joined) { _, count in
                if count > 0 { withAnimation(.smooth(duration: 0.3)) { scroll.scrollTo(frame.builds[count - 1].id) } }
            }
        }
        .accessibilityHidden(true)
        .overlay {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(perform: skip)
                .accessibilityElement()
                .accessibilityLabel(CasyStrings.tellThinking)
                // Never read aloud (it isn't played for VoiceOver); the tests see how many are found, and when one is made.
                .accessibilityValue(frame.waiting ? "" : frame.joined > 0 ? "made" : String(frame.picked.count))
                .accessibilityIdentifier("rules.fill")
        }
        .task { if GroupsModel.shared.groups == nil { await GroupsModel.shared.load() } }
    }

    private var said: some View {
        Text(verbatim: "“\(words)”")
            .font(.system(size: 17))
            .foregroundStyle(Theme.mutedForeground.color)
            .lineLimit(5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .ruleSurface()
    }

    // MARK: Every part

    private var parts: some View {
        VStack(spacing: 12) {
            Text(frame.waiting ? CasyStrings.tellThinking : frame.name.map(RuleFacts.name) ?? " ")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(frame.picked.contains(frame.name ?? "") ? Theme.primary.color : Theme.mutedForeground.color)
                .lineLimit(1)
                .transaction { $0.animation = nil }
                .padding(.top, 6)
            ForEach(Array(stride(from: 0, to: RuleFacts.all.count, by: RuleFacts.columns)), id: \.self) { start in
                HStack(spacing: 10) {
                    ForEach(start..<min(start + RuleFacts.columns, RuleFacts.all.count), id: \.self) { i in
                        part(i).modifier(Thinking(on: frame.waiting, place: i / RuleFacts.columns + i % RuleFacts.columns))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .transition(.opacity)
    }

    private func part(_ i: Int) -> some View {
        let (fact, icon) = RuleFacts.all[i]
        let picked = frame.picked.contains(fact)
        let gone = frame.gone.contains(fact)
        let lit = frame.looking.contains(fact)
        return PartMark(icon: icon, look: picked ? .picked : lit ? .looked : .waiting, size: 40)
            .matchedGeometryEffect(id: fact, in: space)
            .scaleEffect(gone ? 0.1 : lit ? 1.18 : 1)
            .opacity(gone ? 0.35 : 1)
            // Asked about for a moment; a no closes it at once.
            .animation(.easeOut(duration: 0.12), value: lit)
            .animation(.easeIn(duration: 0.22), value: gone)
            .animation(.spring(duration: 0.35, bounce: 0.4), value: picked)
            .zIndex(lit ? 1 : 0)
    }

    // MARK: The ones it takes

    /// The first part of each kind is the one that comes from up there.
    private var flying: Set<String> {
        var seen: Set<String> = []
        return Set(frame.builds.flatMap(\.pieces).filter { seen.insert($0.fact).inserted }.map(\.id))
    }

    private func rows(_ build: RuleBuild) -> some View {
        let flying = flying
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(build.pieces.enumerated()), id: \.element.id) { i, piece in
                if piece.except, i == 0 || !build.pieces[i - 1].except {
                    Text(CasyStrings.rulesBuilt("except"))
                        .font(.system(size: 12, weight: .medium))
                        .textCase(.uppercase)
                        .foregroundStyle(Theme.mutedForeground.color)
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                        .padding(.bottom, 4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(alignment: .top) { if i > 0 { line } }
                }
                PieceRow(piece: piece, space: flying.contains(piece.id) ? space : nil)
                    .litRow(frame.lit == piece.id)
                    .overlay(alignment: .top) {
                        if i > 0, build.pieces[i - 1].except == piece.except { line.padding(.leading, 58) }
                    }
                    .id(piece.id)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .ruleSurface()
    }

    private var line: some View { Rectangle().fill(Theme.border.color).frame(height: 1) }
}

/// A soft wave over the parts while we wait. Nothing is lit before the answer is here:
/// until then no part can be told yes or no.
private struct Thinking: ViewModifier {
    let on: Bool
    /// How far down the wave's way it stands.
    let place: Int

    func body(content: Content) -> some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !on)) { time in
            let wave = sin(time.date.timeIntervalSinceReferenceDate * 3.2 - Double(place) * 0.55)
            content.opacity(on ? 0.7 + 0.3 * wave : 1)
        }
    }
}

/// A part as its icon in a round field: waiting, under the light, or taken.
private struct PartMark: View {
    enum Look { case waiting, looked, picked }
    let icon: String
    let look: Look
    let size: CGFloat

    var body: some View {
        LucideIcon(icon, size: size / 2)
            .foregroundStyle(
                look == .looked ? Color.white : look == .picked ? Theme.primary.color : Theme.mutedForeground.color)
            .frame(width: size, height: size)
            .background(look == .looked ? Theme.cta.color : Theme.secondary.color, in: Circle())
            .background(Theme.primary.color.opacity(look == .picked ? 0.18 : 0), in: Circle())
            .overlay(Circle().stroke(Theme.primary.color, lineWidth: look == .picked && size > 34 ? 2 : 0))
    }
}

/// A part as a row: what it is, and what it is set to so far.
private struct PieceRow: View {
    let piece: RulePiece
    /// Where its mark comes from; nil for one that is simply there.
    let space: Namespace.ID?
    private let groups = GroupsModel.shared
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        HStack(spacing: 12) {
            if let space {
                mark.matchedGeometryEffect(id: piece.fact, in: space)
            } else {
                mark
            }
            Text(piece.fact.isEmpty ? "" : RuleFacts.name(piece.fact))
                .font(.system(size: 15))
                .foregroundStyle(Theme.mutedForeground.color)
                .layoutPriority(1)
            value.frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.vertical, 10)
        .padding(.leading, 14)
        .padding(.trailing, 16)
        .frame(minHeight: 54)
    }

    private var mark: some View { PartMark(icon: RuleFacts.icon(piece.fact), look: .picked, size: 32) }

    @ViewBuilder private var value: some View {
        switch piece.value {
        case .days: week
        case .text(let whole):
            // The room is there from the start, so nothing moves as it is set.
            HStack(spacing: 8) {
                if piece.shown != nil, !textSize.isAccessibilitySize {
                    let faces = groups.ruleFaces(piece.who)
                    if !faces.isEmpty {
                        HStack(spacing: -7) { ForEach(faces) { $0.avatar(.small) } }
                            .transition(.scale(scale: 0.4).combined(with: .opacity))
                    }
                }
                ZStack(alignment: .trailing) {
                    Text(whole).hidden()
                    if case .text(let text) = piece.shown {
                        Text(text).contentTransition(.numericText()).transition(.opacity)
                    }
                }
                .font(.system(size: 15, weight: .medium).monospacedDigit())
                .foregroundStyle(Theme.foreground.color)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var week: some View {
        HStack(spacing: 3) {
            ForEach(1...7, id: \.self) { d in
                let on = if case .days(let days) = piece.shown { days.contains(d) } else { false }
                Text(CasyStrings.planWeekdayShort(d % 7).prefix(1).uppercased())
                    .font(.system(size: 12, weight: on ? .bold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(on ? Color.white : Theme.mutedForeground.color)
                    .frame(width: 25, height: 27)
                    .background(
                        on ? Theme.cta.color : Theme.secondary.color,
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .scaleEffect(on ? 1.08 : 1)
            }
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
