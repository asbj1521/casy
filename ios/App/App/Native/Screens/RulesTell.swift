import CasyAPI
import CasyCore
import CasyUI
import SwiftUI

/// Dine regler (#66), pushed inside Profil: a box open at the top to write or say
/// what you want for your time, and under it the way to the rules you have
/// (Tilføj regel while there are none). What we made of your words is checked
/// first: it is filled into the rules' own screens while you watch (`RulesFill.swift`),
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
    /// The row under the box, pressed as the filling in begins.
    @State private var pressing = false
    /// Not left for Profil, so there is someone to play it for.
    @State private var onScreen = true
    @State private var listing = false
    @State private var addingByHand = false
    @State private var editing: PersonalRule?
    @State private var editingWindow: AvailableWindow?
    @State private var editingBuilt: SaidRule?

    /// What the server takes as earlier descriptions, at most.
    private static let maxEarlier = 4
    /// AI answers left today below which the count is shown.
    private static let fewLeft = 10

    private var started: Bool { !texts.isEmpty }
    private var empty: Bool { rules.isEmpty && windows.isEmpty && built.isEmpty && choices.isEmpty }
    /// How many rules and times are kept.
    private var kept: Int { (model.list?.count ?? 0) + (model.windows?.count ?? 0) + (model.built?.count ?? 0) }
    /// The message is a question to answer (it ends in one).
    private var asked: Bool { message?.trimmingCharacters(in: .whitespaces).hasSuffix("?") == true }
    /// A window here that a rule set to Aldrig, kept or proposed, still covers some of.
    private var clashes: Bool {
        windows.contains { windowMeetsNeverRule($0, (model.list ?? []) + rules) }
    }

    var body: some View {
        ZStack {
            if let fill {
                RuleFillStage(frame: fill, skip: { if !pending { endFill() } })
            } else {
                content.transition(.opacity)
            }
        }
        .casyPushedBar(
            fill?.title ?? CasyStrings.rulesTitle, close: empty && !pending ? CasyStrings.done : CasyStrings.cancel,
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
        .navigationDestination(isPresented: $listing) { RulesListScreen() }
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
            BuiltEditor(start: said, isNew: true, finished: { editingBuilt = nil }) { changed in
                built = built.map { $0.id == changed.id ? changed : $0 }
            }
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
                    if built.contains(where: \.leavesNothing) {
                        Notice(CasyStrings.rulesBuilt("leavesNothing"), tone: .warning, bare: true)
                    }
                }
                if clashes { Notice(CasyStrings.rulesWindowsClash, tone: .info, bare: true) }
                if let message { AiMessage(text: message) }
                if empty || (!pending && (adding || asked)) {
                    box.allowsHitTesting(!pending)
                }
                if pending, !pressing {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(CasyStrings.tellThinking)
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.mutedForeground.color)
                    }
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
                if empty { yours.padding(.top, 12) }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .accessibilityIdentifier("rules.screen")
    }

    /// The rules you have; with none, straight to making one.
    private var yours: some View {
        CardList(footnote: CasyStrings.rulesFootnote, spaced: false) {
            if model.list != nil, kept == 0 {
                Button { addingByHand = true } label: {
                    CardRow(CasyStrings.rulesAdd, icon: "plus", tone: .primary)
                }
                .buttonStyle(.cardRow)
                .litRow(pressing)
                .accessibilityIdentifier("rules.add")
            } else {
                Button { listing = true } label: {
                    CardRow(
                        CasyStrings.rulesOpen, icon: "list-checks", value: kept > 0 ? "\(kept)" : nil, chevron: true)
                }
                .buttonStyle(.cardRow)
                .disabled(model.list == nil)
                .litRow(pressing)
                .accessibilityIdentifier("rules.open")
            }
        }
        .allowsHitTesting(!pending)
    }

    private var proposal: some View {
        CardList(CasyStrings.tellUnderstood, spaced: false) {
            ForEach(Array(built.enumerated()), id: \.element.id) { i, said in
                row(
                    said.say, icon: builtIcon(said.rule), detail: builtDetail(said), id: "rules.tell.built.\(i)",
                    edit: { editingBuilt = said }, drop: { built.removeAll { $0.id == said.id } }
                )
                .environment(\.cardRowWrapsLabel, true)
            }
            ForEach(Array(rules.enumerated()), id: \.element.id) { i, rule in
                row(
                    ruleSummary(rule), icon: ruleIcon(rule.kind), detail: detail(rule), id: "rules.tell.rule.\(i)",
                    edit: { editing = rule }, drop: { rules.removeAll { $0.id == rule.id } })
            }
            ForEach(Array(windows.enumerated()), id: \.element.id) { i, window in
                row(
                    windowSummary(window), icon: "calendar-check",
                    detail: CasyStrings.rulesWindowsTitle + " · " + windowDetail(window), id: "rules.tell.window.\(i)",
                    edit: { editingWindow = window }, drop: { windows.removeAll { $0.id == window.id } })
            }
        }
    }

    /// How firm it is, and the rule you have that it takes the place of.
    private func detail(_ rule: PersonalRule) -> String {
        let firm = ruleDetail(rule)
        return model.replaced(by: rule).map { firm + " · " + CasyStrings.rulesTellReplaces(ruleSummary($0)) } ?? firm
    }

    private func row(
        _ title: String, icon: String, detail: String, id: String, edit: @escaping () -> Void,
        drop: @escaping () -> Void
    ) -> some View {
        let still = pending || saving
        return CardRow(title, icon: icon, detail: detail, wrap: true) {
            RowIconButton(icon: "x", label: CasyStrings.rulesTellDrop(title), action: drop)
                .disabled(still)
                .accessibilityIdentifier(id + ".drop")
        }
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
        let opening = empty ? open() : nil
        Task {
            defer { pending = false }
            do {
                guard let api = await Native.api() else {
                    throw APIError.failed(status: 401, message: CasyStrings.rulesTellFailed)
                }
                let answer = try await api.proposeRules(
                    text: text, earlier: Array(texts.suffix(Self.maxEarlier)), rules: rules, windows: windows,
                    built: built.map(\.rule), errorMessage: CasyStrings.rulesTellFailed)
                await opening?.value
                texts.append(text)
                failedText = ""
                left = answer.left
                adding = false
                choices = answer.alternatives ?? []
                doubt = answer.doubt
                if choices.isEmpty {
                    take(answer.rules, answer.windows, answer.built ?? [], answer.message)
                } else {
                    // Which one is asked before anything is made of it.
                    message = nil
                    endFill()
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
        take(reading.rules, reading.windows, reading.built, reading.message)
    }

    /// The proposal as it stands now, played in from what it was.
    private func take(
        _ newRules: [PersonalRule], _ newWindows: [AvailableWindow], _ newBuilt: [SaidRule], _ newMessage: String?
    ) {
        let before = (rules: rules, windows: windows, built: built)
        rules = newRules
        windows = newWindows
        built = newBuilt
        message = newMessage
        play(ruleFillScript(from: before, rules: rules, windows: windows, built: built))
    }

    /// No filling in under reduced motion, or read aloud by VoiceOver: the answer is simply there.
    private var still: Bool { UIAccessibility.isReduceMotionEnabled || UIAccessibility.isVoiceOverRunning }

    /// The filling in begins as the words are sent, before the answer is here: the
    /// row under the box is pressed, Ny regel comes in, and a light goes down its
    /// kinds until we know which. Done once Ny regel stands there.
    private func open() -> Task<Void, Never>? {
        guard !still else { return nil }
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        fillTask?.cancel()
        pressing = true
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        return Task {
            try? await Task.sleep(for: .milliseconds(RuleTiming.press))
            guard onScreen else { return pressing = false }
            withAnimation(.smooth(duration: 0.3)) { fill = RuleFrame(page: .kinds, ms: 0) }
            pressing = false
            try? await Task.sleep(for: .milliseconds(RuleTiming.screen))
            guard onScreen else { return }
            fillTask = Task {
                let kinds = PersonalRule.Kind.allCases.map(\.rawValue)
                var i = 0
                while !Task.isCancelled {
                    fill = RuleFrame(page: .kinds, lit: .kind(kinds[i % kinds.count]), ms: 0)
                    i += 1
                    try? await Task.sleep(for: .milliseconds(RuleTiming.look))
                }
            }
        }
    }

    /// The answer played into the rules' own screens, as Planlæg's is.
    private func play(_ script: [RuleFrame]) {
        fillTask?.cancel()
        var frames = script
        // Ny regel is there already: straight on to the kind.
        if fill != nil, case .kinds? = frames.first?.page { frames.removeFirst() }
        guard let first = frames.first, !still, onScreen else { return endFill() }
        // Shown at once, so the result isn't seen before it is made.
        fill = first
        fillTask = Task {
            for frame in frames {
                withAnimation(.smooth(duration: 0.3)) { fill = frame }
                if frame.lit != nil { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                try? await Task.sleep(for: .milliseconds(frame.ms))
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
                try await model.add(rules, windows, built.map(\.rule))
                // Shown where they landed, the box ready again behind it.
                startOver()
                listing = true
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}
