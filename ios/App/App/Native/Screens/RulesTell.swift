import CasyAPI
import CasyCore
import CasyUI
import SwiftUI

/// Dine regler (#66), pushed inside Profil: a box open at the top to write or say
/// what you want for your time, and under it Tilføj regel and the rules you have
/// (`KeptRules`). What we made of your words is checked
/// first: it is put together from its parts while you watch (`RulesFill.swift`),
/// then listed (a tap changes one, its cross leaves it out) over what the rules
/// do, and Gem keeps it. Built as Tilføj til kalender, with its box and its way
/// of asking back.
struct RulesScreen: View {
    let leave: (LeavingProfile) -> Void

    private let model = RulesModel.shared
    @Environment(\.closeSheet) private var closeSheet
    /// What has been written, oldest first.
    @State private var texts: [String] = []
    /// The proposal: all of it as it stands.
    @State private var rules: [PersonalRule] = []
    @State private var windows: [AvailableWindow] = []
    @State private var built: [SaidRule] = []
    /// The periods told (#293).
    @State private var states: [SaidState] = []
    /// The ways to read it when there are more than one (#292), until one is picked.
    @State private var choices: [RulesProposal.Reading] = []
    @State private var doubt: RulesProposal.Doubt?
    @State private var message: String?
    @State private var left: Int?
    @State private var pending = false
    @State private var failure: String?
    /// What was sent when the answer failed, back in the box to fix and send again.
    @State private var failedText = ""
    @State private var adding = false
    @State private var saving = false
    @State private var asking: (() -> Void)?
    /// The filling in, while it plays.
    @State private var fill: RuleFrame?
    @State private var fillTask: Task<Void, Never>?
    /// The words it is made of, shown over it.
    @State private var filling = ""
    /// Not left for Profil, so there is someone to play it for.
    @State private var onScreen = true
    /// The kept rules folded out, and the ones just saved.
    @State private var unfolded = false
    @State private var fresh: Set<String> = []
    @State private var addingByHand = false
    @State private var editing: PersonalRule?
    @State private var editingWindow: AvailableWindow?
    @State private var editingBuilt: SaidRule?
    @State private var editingState: SaidState?

    /// What the server takes as earlier descriptions, at most.
    private static let maxEarlier = 4
    /// AI answers left today below which the count is shown.
    private static let fewLeft = 10

    private var started: Bool { !texts.isEmpty }
    private var empty: Bool { rules.isEmpty && windows.isEmpty && built.isEmpty && states.isEmpty && choices.isEmpty }
    /// The message is a question to answer (it ends in one).
    private var asked: Bool { message?.trimmingCharacters(in: .whitespaces).hasSuffix("?") == true }
    /// A window here that a rule set to Aldrig, kept or proposed, still covers some of.
    private var clashes: Bool {
        windows.contains { windowMeetsNeverRule($0, (model.list ?? []) + rules) }
    }

    var body: some View {
        ZStack {
            if let fill {
                RuleFillStage(words: filling, frame: fill, skip: { if !pending { endFill() } })
            } else {
                content.transition(.opacity)
            }
        }
        .casyPushedBar(
            CasyStrings.rulesTitle, close: empty && !pending ? CasyStrings.done : CasyStrings.cancel,
            action: closeSheet)
        .safeAreaInset(edge: .bottom) {
            if !empty, choices.isEmpty, !pending, !adding, fill == nil {
                FlowButton(busy: saving, action: save) { Text(CasyStrings.save) }
                    .accessibilityIdentifier("rules.tell.save")
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
        }
        .aiConsentGate($asking, leave: leave)
        .task { await model.load() }
        .onAppear { onScreen = true }
        .onDisappear {
            onScreen = false
            fillTask?.cancel()
            fill = nil
        }
        .navigationDestination(isPresented: $addingByHand) {
            RuleKindsScreen(finished: { addingByHand = false })
        }
        .navigationDestination(item: $editing) { rule in
            RuleEditor(start: rule, isNew: true, finished: { editing = nil }) { changed in
                rules = rules.map { $0.id == changed.id ? changed : $0 }
            }
        }
        .navigationDestination(item: $editingWindow) { window in
            WindowEditor(start: window, isNew: true, finished: { editingWindow = nil }) { changed in
                windows = windows.map { $0.id == changed.id ? changed : $0 }
            }
        }
        .navigationDestination(item: $editingBuilt) { said in
            BuiltEditor(start: said, isNew: true, finished: { editingBuilt = nil }, proposed: states) { changed in
                built = built.map { $0.id == changed.id ? changed : $0 }
            }
        }
        .navigationDestination(item: $editingState) { said in
            StateEditor(start: said, isNew: true, finished: { editingState = nil }, change: changeState)
        }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let failure = model.failure { Notice(failure, tone: .error, bare: true) }
                if !choices.isEmpty {
                    RuleChoices(readings: choices, doubt: doubt, pick: choose)
                        .allowsHitTesting(!pending)
                } else if !empty {
                    proposal
                    // A built rule's row is its whole sentence already.
                    if rules.count + windows.count > 0 {
                        RuleEffects(lines: rules.map(ruleEffect) + windows.map(windowEffect))
                    }
                    // Asked here, as the rule needs it, and kept for every rule after.
                    if model.winterWeek != nil,
                        built.contains(where: \.rule.asksWinter) || states.contains(where: \.state.asksWinter)
                    {
                        WinterWeekRows(picked: { sayAgain { $0.rule.asksWinter || $0.depends == "winterWeek" } })
                            .allowsHitTesting(!pending && !saving)
                    }
                    HomeRows(rules: built.map(\.rule), close: CasyStrings.cancel) {
                        sayAgain { $0.rule.asksWeather || $0.rule.asksTravel }
                    }
                    .allowsHitTesting(!pending && !saving)
                    if built.contains(where: \.leavesNothing) {
                        Notice(CasyStrings.rulesBuilt("leavesNothing"), tone: .warning, bare: true)
                    }
                }
                if clashes { Notice(CasyStrings.rulesWindowsClash, tone: .info, bare: true) }
                // A question to answer is the label of the box under it, not a card of its own.
                let boxShown = empty || (!pending && (adding || asked))
                if let message { AiMessage(text: message, bare: asked && boxShown) }
                if boxShown {
                    box.allowsHitTesting(!pending)
                }
                if pending {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(CasyStrings.tellThinking)
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.mutedForeground.color)
                    }
                } else if !choices.isEmpty, !adding {
                    GlassButton(size: .small, action: { adding = true }) { Text(CasyStrings.rulesBuilt("neither")) }
                        .accessibilityIdentifier("rules.choice.neither")
                        .frame(maxWidth: .infinity)
                } else if !empty, !adding, !asked {
                    WrapLayout(spacing: 8) {
                        GlassButton(icon: "message-square-plus", size: .small, action: { adding = true }) {
                            Text(CasyStrings.tellAddDetails)
                        }
                        GlassButton(icon: "rotate-ccw", size: .small, action: startOver) {
                            Text(CasyStrings.tellAgain)
                        }
                    }
                    .disabled(saving)
                }
                if let failure { Notice(failure, tone: .error) }
                if let left, left <= Self.fewLeft {
                    Text(CasyStrings.aiLeft(left) + ".")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.mutedForeground.color)
                        .cssLineHeight(16, size: 12)
                        .padding(.horizontal, 4)
                }
                if empty {
                    KeptRules(add: { addingByHand = true }, fresh: fresh, unfolded: $unfolded)
                        .allowsHitTesting(!pending)
                        .padding(.top, 12)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .accessibilityIdentifier("rules.screen")
    }

    @ViewBuilder private var proposal: some View {
        if built.count + rules.count + windows.count + states.count > 0 { understood }
    }

    private func asks(about state: String) -> Bool { built.contains { $0.rule.asks(about: state) } }

    /// A rule left out, with the periods only it asked about.
    private func drop(_ said: SaidRule) {
        built.removeAll { $0.id == said.id }
        keepStates(states.filter { !said.rule.asks(about: $0.id) || asks(about: $0.id) })
    }

    /// The periods as they are now. With none left without days, our question about them is gone too.
    private func keepStates(_ now: [SaidState]) {
        let daysMissing = { (list: [SaidState]) in list.contains(where: \.state.when.isEmpty) }
        if asked, daysMissing(states), !daysMissing(now) { message = nil }
        states = now
    }

    /// The week of the winter holiday, the town or the way there picked: the rules that waited for it are said again.
    private func sayAgain(_ asks: @escaping (SaidRule) -> Bool) {
        let all = states.map(\.state)
        Task {
            guard let api = await Native.api() else { return }
            for said in built where asks(said) {
                guard let new = try? await api.sayBuiltRule(said.rule, states: all) else { continue }
                built = built.map { $0.id == said.id ? new : $0 }
            }
        }
    }

    /// A proposed period changed: the rules that ask about it are said again, and
    /// what we asked about its days is answered.
    private func changeState(_ changed: SaidState) {
        keepStates(states.map { $0.id == changed.id ? changed : $0 })
        let (rules, all) = (built.map(\.rule).filter { $0.asks(about: changed.id) }, states.map(\.state))
        Task {
            guard let api = await Native.api() else { return }
            for rule in rules {
                guard let said = try? await api.sayBuiltRule(rule, states: all) else { continue }
                built = built.map { $0.rule == rule ? said : $0 }
            }
        }
    }

    private var understood: some View {
        CardList(
            CasyStrings.tellUnderstood, footnote: states.isEmpty ? nil : CasyStrings.rulesStates("saving"), spaced: false
        ) {
            ForEach(Array(built.enumerated()), id: \.element.id) { i, said in
                row(
                    said.say, badge: RuleBadge(said.rule.effect),
                    // What is missing is said once, on the period.
                    detail: said.depends == "days" ? nil : builtDetail(said), id: "rules.tell.built.\(i)",
                    edit: { editingBuilt = said }, drop: { drop(said) }
                )
            }
            // Periods sit under the rules in the same card: they are part of what we understood.
            ForEach(Array(states.enumerated()), id: \.element.id) { i, said in
                row(
                    said.state.name, badge: RuleBadge(icon: "calendar-range"), detail: stateDetail(said), id: "rules.tell.state.\(i)",
                    edit: { editingState = said },
                    // One a rule here asks about goes with the rule.
                    drop: asks(about: said.id) ? nil : { keepStates(states.filter { $0.id != said.id }) })
            }
            ForEach(Array(rules.enumerated()), id: \.element.id) { i, rule in
                row(
                    ruleSummary(rule), badge: RuleBadge(rule.effect), detail: detail(rule), id: "rules.tell.rule.\(i)",
                    edit: { editing = rule }, drop: { rules.removeAll { $0.id == rule.id } })
            }
            ForEach(Array(windows.enumerated()), id: \.element.id) { i, window in
                row(
                    windowSentence(window), badge: RuleBadge("can"), detail: windowDetail(window),
                    id: "rules.tell.window.\(i)",
                    edit: { editingWindow = window }, drop: { windows.removeAll { $0.id == window.id } })
            }
        }
    }

    /// The rule you have that it takes the place of.
    private func detail(_ rule: PersonalRule) -> String? {
        model.replaced(by: rule).map { CasyStrings.rulesTellReplaces(ruleSummary($0)) }
    }

    private func row(
        _ title: String, badge: RuleBadge, detail: String?, id: String, edit: @escaping () -> Void,
        drop: (() -> Void)?
    ) -> some View {
        let still = pending || saving
        return CardRow(title, detail: detail, chevron: true, wrap: true, leading: { badge }) {
            if let drop {
                RowIconButton(icon: "x", label: CasyStrings.rulesTellDrop(title), action: drop)
                    .disabled(still)
                    .accessibilityIdentifier(id + ".drop")
            }
        }
        .environment(\.cardRowWrapsLabel, true)
        .contentShape(Rectangle())
        .onTapGesture { if !still { edit() } }
        .accessibilityAction(named: CasyStrings.rulesTellEdit) { if !still { edit() } }
    }

    /// The first time big; after that for more, or for an answer to what we asked.
    @ViewBuilder private var box: some View {
        if !started {
            Text(CasyStrings.rulesTell)
                .font(.system(size: 12, weight: .medium))
                .textCase(.uppercase)
                .tracking(0.3)
                .foregroundStyle(Theme.mutedForeground.color)
                .padding(.horizontal, 16)
                .padding(.bottom, -4)
        }
        TellComposer(
            initial: failedText, big: !started,
            placeholder: asked
                ? CasyStrings.tellAnswerPlaceholder
                : started ? CasyStrings.tellMorePlaceholder : CasyStrings.rulesTellPlaceholder,
            sendLabel: started ? CasyStrings.tellUpdate : CasyStrings.rulesTellSend,
            send: describe,
            cancel: adding && !empty && !asked ? { adding = false } : nil
        )
        .id("\(texts.count)-\(failedText)")
    }

    /// Asked first for the yes to the AI if it is missing.
    private func describe(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !pending else { return }
        asking = { ask(trimmed) }
    }

    private func ask(_ text: String) {
        pending = true
        failure = nil
        let opening = open(text)
        Task {
            defer { pending = false }
            do {
                guard let api = await Native.api() else {
                    throw APIError.failed(status: 401, message: CasyStrings.rulesTellFailed)
                }
                let answer = try await api.proposeRules(
                    text: text, earlier: Array(texts.suffix(Self.maxEarlier)), asked: asked ? message : nil, rules: rules, windows: windows,
                    built: built.map(\.rule), states: states.map(\.state), errorMessage: CasyStrings.rulesTellFailed)
                await opening?.value
                texts.append(text)
                failedText = ""
                left = answer.left
                adding = false
                choices = answer.alternatives ?? []
                doubt = answer.doubt
                if choices.isEmpty {
                    take(answer.rules, answer.windows, answer.built ?? [], answer.states ?? [], answer.message)
                } else {
                    // Every way to read it is made while you watch, then which one was meant is asked.
                    message = nil
                    var seen: Set<[String?]> = []
                    let ways = choices.flatMap { made($0.rules, $0.windows, $0.built, $0.states ?? []) }
                        .filter { seen.insert([$0.effect, $0.text, $0.detail]).inserted }
                        .enumerated().map { $1.numbered($0) }
                    play(ruleSearchScript(ways) + ruleMakeScript(ways))
                }
            } catch {
                await opening?.value
                endFill()
                failure = error.localizedDescription
                failedText = text
            }
        }
    }

    private func choose(_ reading: RulesProposal.Reading) {
        choices = []
        doubt = nil
        adding = false
        // It was made before we asked, so it is simply there.
        put(reading.rules, reading.windows, reading.built, reading.states ?? [], reading.message)
    }

    /// The proposal as it stands now, played in from what it was.
    private func take(
        _ newRules: [PersonalRule], _ newWindows: [AvailableWindow], _ newBuilt: [SaidRule],
        _ newStates: [SaidState], _ newMessage: String?
    ) {
        let made = made(newRules, newWindows, newBuilt, newStates)
        put(newRules, newWindows, newBuilt, newStates, newMessage)
        play(ruleSearchScript(made) + ruleMakeScript(made))
    }

    private func put(
        _ newRules: [PersonalRule], _ newWindows: [AvailableWindow], _ newBuilt: [SaidRule],
        _ newStates: [SaidState], _ newMessage: String?
    ) {
        rules = newRules
        windows = newWindows
        built = newBuilt
        states = newStates
        message = newMessage
    }

    /// What is new or changed against the proposal as it stands; a period that comes with a rule
    /// asking about it is a part of that.
    private func made(
        _ newRules: [PersonalRule], _ newWindows: [AvailableWindow], _ newBuilt: [SaidRule], _ newStates: [SaidState]
    ) -> [RuleBuild] {
        let fresh = newBuilt.filter { new in !built.contains { $0.rule.says(new.rule) } }
        var made = fresh.map { new in RuleBuild(new).over(built.first { $0.id == new.id }.map { RuleBuild($0) }) }
        made += newRules.filter { new in !rules.contains { $0.says(new) } }.map { new in
            RuleBuild(new).over(rules.first { $0.id == new.id }.map { RuleBuild($0) })
        }
        made += newWindows.filter { new in !windows.contains { $0.says(new) } }.map { new in
            RuleBuild(new).over(windows.first { $0.id == new.id }.map { RuleBuild($0) })
        }
        made += newStates.filter { new in
            !states.contains { $0.state == new.state } && !fresh.contains { $0.rule.asks(about: new.id) }
        }.map { RuleBuild($0) }
        return made
    }

    /// No filling in under reduced motion, or read aloud by VoiceOver: the answer is simply there.
    private var still: Bool { UIAccessibility.isReduceMotionEnabled || UIAccessibility.isVoiceOverRunning }

    /// It begins as the words are sent, before the answer is here: your words over the
    /// parts, thinking. Done once that has been seen.
    private func open(_ text: String) -> Task<Void, Never>? {
        guard !still else { return nil }
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        fillTask?.cancel()
        filling = text
        // Just pressed, so it is seen, whatever the screen's coming and going said last.
        onScreen = true
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(.smooth(duration: 0.3)) { fill = RuleFrame() }
        return Task { try? await Task.sleep(for: .milliseconds(RuleTiming.think)) }
    }

    /// The answer played, from the parts to the rules.
    private func play(_ frames: [RuleFrame]) {
        fillTask?.cancel()
        guard let first = frames.first, !still, onScreen else { return endFill() }
        // Shown at once, so the result isn't seen before it is made; softly when nothing was playing.
        withAnimation(fill == nil ? .smooth(duration: 0.3) : nil) { fill = first }
        fillTask = Task {
            // By the clock, so the many short moments don't add up to a long wait.
            var next = ContinuousClock.now
            for frame in frames {
                // Time lost to a slow moment is made up among the parts only: the making is always seen.
                if frame.lined { next = max(next, .now) }
                // The parts have their own pace while they are looked through.
                withAnimation(frame.lined ? .smooth(duration: 0.4) : nil) { fill = frame }
                if frame.tap { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                next += .milliseconds(frame.ms)
                try? await Task.sleep(until: next)
                guard !Task.isCancelled else { return }
            }
            endFill()
        }
    }

    private func endFill() {
        fillTask?.cancel()
        withAnimation(.smooth(duration: 0.3)) { fill = nil }
    }

    private func startOver() {
        texts = []
        rules = []
        windows = []
        built = []
        states = []
        choices = []
        doubt = nil
        message = nil
        failure = nil
        failedText = ""
    }

    private func save() {
        saving = true
        failure = nil
        Task {
            defer { saving = false }
            do {
                try await model.add(rules, windows, built.map(\.rule), states.map(\.state))
                // Shown where they landed, under the box ready again.
                fresh = Set(rules.map(\.id) + windows.map(\.id) + built.map(\.id) + states.map(\.id))
                unfolded = true
                withAnimation(.smooth(duration: 0.3)) { startOver() }
                Task {
                    try? await Task.sleep(for: .seconds(2))
                    fresh = []
                }
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}
