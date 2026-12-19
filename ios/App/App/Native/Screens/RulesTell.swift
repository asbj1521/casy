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
    @State private var listing = false
    @State private var addingByHand = false
    @State private var editing: PersonalRule?
    @State private var editingWindow: AvailableWindow?

    /// What the server takes as earlier descriptions, at most.
    private static let maxEarlier = 4
    /// AI answers left today below which the count is shown.
    private static let fewLeft = 10

    private var started: Bool { !texts.isEmpty }
    private var empty: Bool { rules.isEmpty && windows.isEmpty }
    /// How many rules and times are kept.
    private var kept: Int { (model.list?.count ?? 0) + (model.windows?.count ?? 0) }
    /// The message is a question to answer (it ends in one).
    private var asked: Bool { message?.trimmingCharacters(in: .whitespaces).hasSuffix("?") == true }
    /// A window here that a rule set to Aldrig, kept or proposed, still covers some of.
    private var clashes: Bool {
        windows.contains { windowMeetsNeverRule($0, (model.list ?? []) + rules) }
    }

    var body: some View {
        ZStack {
            if let fill {
                RuleFillStage(frame: fill, skip: endFill)
            } else {
                content.transition(.opacity)
            }
        }
        .casyPushedBar(
            fill?.title ?? CasyStrings.rulesTitle, close: empty ? CasyStrings.done : CasyStrings.cancel,
            action: closeSheet)
        .safeAreaInset(edge: .bottom) {
            if !empty, !pending, !adding, fill == nil {
                FlowButton(busy: saving, action: save) { Text(CasyStrings.save) }
                    .accessibilityIdentifier("rules.tell.save")
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
        }
        .aiConsentGate($asking, leave: leave)
        .task { await model.load() }
        .onDisappear { fillTask?.cancel() }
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
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let failure = model.failure { Notice(failure, tone: .error, bare: true) }
                if !empty {
                    proposal
                    RuleEffects(lines: rules.map(ruleEffect) + windows.map(windowEffect))
                }
                if clashes { Notice(CasyStrings.rulesWindowsClash, tone: .info, bare: true) }
                if let message { AiMessage(text: message) }
                if pending {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(CasyStrings.tellThinking)
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.mutedForeground.color)
                    }
                } else if empty || adding || asked {
                    box
                } else {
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
                .accessibilityIdentifier("rules.add")
            } else {
                Button { listing = true } label: {
                    CardRow(
                        CasyStrings.rulesOpen, icon: "list-checks", value: kept > 0 ? "\(kept)" : nil, chevron: true)
                }
                .buttonStyle(.cardRow)
                .disabled(model.list == nil)
                .accessibilityIdentifier("rules.open")
            }
        }
        .disabled(pending)
    }

    private var proposal: some View {
        CardList(CasyStrings.tellUnderstood, spaced: false) {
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
        failedText = ""
        Task {
            defer { pending = false }
            do {
                guard let api = await Native.api() else {
                    throw APIError.failed(status: 401, message: CasyStrings.rulesTellFailed)
                }
                let answer = try await api.proposeRules(
                    text: text, earlier: Array(texts.suffix(Self.maxEarlier)), rules: rules, windows: windows,
                    errorMessage: CasyStrings.rulesTellFailed)
                let before = (rules: rules, windows: windows)
                texts.append(text)
                rules = answer.rules
                windows = answer.windows
                message = answer.message
                left = answer.left
                adding = false
                play(ruleFillScript(from: before, rules: rules, windows: windows))
            } catch {
                failure = error.localizedDescription
                failedText = text
            }
        }
    }

    /// The answer played into the rules' own screens, as Planlæg's is; under
    /// reduced motion, or read aloud by VoiceOver, it is simply there.
    private func play(_ frames: [RuleFrame]) {
        fillTask?.cancel()
        guard !frames.isEmpty, !UIAccessibility.isReduceMotionEnabled, !UIAccessibility.isVoiceOverRunning else {
            return endFill()
        }
        // Shown at once, so the result isn't seen before it is made.
        fill = frames[0]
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
                try await model.add(rules, windows)
                // Shown where they landed, the box ready again behind it.
                startOver()
                listing = true
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}
