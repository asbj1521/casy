import CasyAPI
import CasyCore
import CasyUI
import SwiftUI

/// The quick reasons, in the order they are offered: what someone can say
/// with one press and no AI (`DeclineReason.kind`, `_shared/declineReasons.ts`).
private let quickReasons = ["work", "family", "travel", "early", "late", "rest"]

/// What a reason says: the line someone sent, or else its kind's own words.
/// A kind this app doesn't know (a newer one) is "Andet".
func reasonText(_ reason: EventReason) -> String {
    if let line = reason.line { return line }
    return CasyStrings.reasonKind(quickReasons.contains(reason.kind) ? reason.kind : "other")
}

/// "Vil du sige hvorfor?" (#66, part 4): asked once on the vote's panel, when
/// every date is answered and at least one was a no. One press says why, a
/// sheet takes it in your own words, and Nej tak leaves it unsaid. The
/// answers are sent already: nothing here holds them back.
struct ReasonAsk: View {
    let deck: VoteDeck
    /// The suggester can see why now.
    let sent: () -> Void
    let skip: () -> Void

    @State private var sending: String?
    @State private var failure: String?
    @State private var telling = false

    private var suggester: String { deck.event.createdBy.name }

    var body: some View {
        VStack(spacing: 0) {
            Text(CasyStrings.reasonTitle)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Theme.foreground.color)
            Text(CasyStrings.reasonOnlySees(suggester))
                .font(.system(size: 15))
                .foregroundStyle(Theme.mutedForeground.color)
                .padding(.top, 4)
            WrapLayout(spacing: 8, lineSpacing: 0) {
                ForEach(quickReasons, id: \.self) { kind in
                    GlassButton(size: .small, busy: sending == kind, action: { send(kind) }) {
                        Text(CasyStrings.reasonKind(kind))
                    }
                    .accessibilityIdentifier("reason.\(kind)")
                }
                GlassButton(icon: "mic", size: .small, action: { telling = true }) {
                    Text(CasyStrings.reasonOwn)
                }
                .accessibilityIdentifier("reason.own")
            }
            .padding(.top, 12)
            if let failure { Notice(failure, tone: .error).padding(.top, 8) }
            FlowButton(kind: .quiet, action: skip) { Text(CasyStrings.reasonSkip) }
                .accessibilityIdentifier("reason.skip")
                .padding(.top, 12)
        }
        .multilineTextAlignment(.center)
        .padding(.top, 16)
        .frame(maxWidth: .infinity)
        .disabled(sending != nil)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reason.ask")
        .sheet(isPresented: $telling) {
            ReasonSheet(deck: deck) {
                telling = false
                sent()
            }
            .nativeSheetLook(NativePreferences.shared)
        }
    }

    private func send(_ kind: String) {
        sending = kind
        failure = nil
        Task {
            defer { sending = nil }
            do {
                try await deck.say(kind, line: nil)
                sent()
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}

/// Why you can't, in your own words: written or said, made into one short line
/// to read before it goes to whoever suggested the event, and, when what you
/// said will hold again, a rule or two for your own time, off until you switch
/// them on. What you wrote is kept nowhere.
struct ReasonSheet: View {
    let deck: VoteDeck
    let sent: () -> Void

    private let rules = RulesModel.shared
    @Environment(\.dismiss) private var dismiss
    @State private var proposal: ReasonProposal?
    /// The suggested rules switched on, by id.
    @State private var kept: Set<String> = []
    @State private var pending = false
    @State private var saving = false
    @State private var failure: String?
    /// What was sent when the answer failed, back in the box to fix and send again.
    @State private var failedText = ""
    @State private var asking: (() -> Void)?

    private var suggester: String { deck.event.createdBy.name }

    /// The suggested rules worth asking about: not one you have already, and
    /// none when your rules couldn't be read (there would be no keeping it).
    private var suggested: [PersonalRule] {
        guard rules.list != nil else { return [] }
        return proposal?.rules.filter { !rules.has($0) } ?? []
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let proposal {
                        line(proposal.reason)
                        if !suggested.isEmpty { suggestions }
                        GlassButton(icon: "rotate-ccw", size: .small, action: startOver) {
                            Text(CasyStrings.tellAgain)
                        }
                        .disabled(saving)
                        .accessibilityIdentifier("reason.again")
                    } else if pending {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(CasyStrings.tellThinking)
                                .font(.system(size: 15))
                                .foregroundStyle(Theme.mutedForeground.color)
                        }
                    } else {
                        TellComposer(
                            initial: failedText, big: true, placeholder: CasyStrings.reasonPlaceholder,
                            sendLabel: CasyStrings.reasonMake, send: describe
                        )
                        .id(failedText)
                    }
                    if let failure { Notice(failure, tone: .error) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
            .accessibilityIdentifier("reason.sheet")
            .casySheetBar(CasyStrings.reasonSheetTitle, close: CasyStrings.cancel, disabled: saving) { dismiss() }
            .safeAreaInset(edge: .bottom) {
                if proposal != nil {
                    FlowButton(busy: saving, action: send) { Text(CasyStrings.reasonSend(suggester)) }
                        .accessibilityIdentifier("reason.send")
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                }
            }
            // The question's one link is the privacy policy, a page of the app's own.
            .aiConsentGate($asking, leave: { _ in })
        }
        // Room for the line, a rule and Start forfra over the pinned Send.
        .presentationDetents([.fraction(0.65), .large])
        .interactiveDismissDisabled(saving)
    }

    private func line(_ reason: DeclineReason) -> some View {
        let given = EventReason(profileId: "", kind: reason.kind, line: reason.line)
        return CardList(
            CasyStrings.reasonLine(suggester), footnote: CasyStrings.reasonOnlySees(suggester), spaced: false
        ) {
            CardRow(reasonText(given), icon: "message-square", wrap: true)
                .accessibilityIdentifier("reason.line")
        }
    }

    private var suggestions: some View {
        CardList(CasyStrings.reasonRules, footnote: CasyStrings.reasonRulesFootnote) {
            ForEach(Array(suggested.enumerated()), id: \.element.id) { i, rule in
                CardRow(ruleSummary(rule), icon: ruleIcon(rule.kind), detail: detail(rule), wrap: true) {
                    Toggle(
                        ruleSummary(rule),
                        isOn: Binding(
                            get: { kept.contains(rule.id) },
                            set: { if $0 { kept.insert(rule.id) } else { kept.remove(rule.id) } })
                    )
                    .labelsHidden()
                    .tint(Theme.primary.color)
                    .disabled(saving)
                    .accessibilityIdentifier("reason.rule.\(i)")
                }
            }
        }
    }

    /// How firm it is, and the rule you have that it takes the place of.
    private func detail(_ rule: PersonalRule) -> String {
        let firm = ruleDetail(rule)
        return rules.replaced(by: rule).map { firm + " · " + CasyStrings.rulesTellReplaces(ruleSummary($0)) } ?? firm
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
                let answer = try await api.proposeReason(text: text, errorMessage: CasyStrings.rulesTellFailed)
                // To leave out what you have already, and to keep one beside it.
                if !answer.rules.isEmpty { await rules.load() }
                kept = []
                proposal = answer
            } catch {
                failure = error.localizedDescription
                failedText = text
            }
        }
    }

    private func startOver() {
        proposal = nil
        kept = []
        failure = nil
        failedText = ""
    }

    /// The rules first: if one can't be kept, nothing has been sent yet, and
    /// trying again keeps none of them twice.
    private func send() {
        guard let reason = proposal?.reason else { return }
        saving = true
        failure = nil
        Task {
            defer { saving = false }
            do {
                let wanted = suggested.filter { kept.contains($0.id) }
                if !wanted.isEmpty { try await rules.add(wanted, []) }
                try await deck.say(reason.kind, line: reason.line)
                sent()
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}

/// Why people can't, on the vote's own screen: everyone's for whoever
/// suggested it, and otherwise only your own, with a cross to take it back.
struct EventReasons: View {
    let event: SuggestedEvent
    let removing: Bool
    let remove: () -> Void

    var body: some View {
        let mine = event.createdBy.isYou
        let given = (event.reasons ?? []).compactMap { reason in
            event.invitees.first { $0.profileId == reason.profileId && (mine || $0.isYou) }.map { ($0, reason) }
        }
        if !given.isEmpty {
            CardList(
                mine ? CasyStrings.reasonWhy : CasyStrings.reasonYours,
                footnote: mine ? CasyStrings.reasonWhyFootnote : CasyStrings.reasonOnlySees(event.createdBy.name)
            ) {
                ForEach(given, id: \.0.profileId) { person, reason in
                    if mine {
                        CardRow(person.name, detail: reasonText(reason), wrap: true) {
                            Avatar(
                                name: person.name, index: event.invitees.firstIndex(of: person) ?? 0, size: .row,
                                url: person.avatarUrl.flatMap(URL.init(string:)))
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("vote.reason.\(person.profileId)")
                    } else {
                        CardRow(reasonText(reason), icon: "message-square", wrap: true) {
                            RowIconButton(icon: "x", spinning: removing, label: CasyStrings.reasonRemove, action: remove)
                                .disabled(removing)
                                .accessibilityIdentifier("vote.reason.remove")
                        }
                    }
                }
            }
        }
    }
}
