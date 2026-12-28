import CasyAPI
import CasyCore
import CasyUI
import SwiftUI

/// Your answer, pinned under an agreed event you are asked to (#342). A yes makes it an event of yours, shown right here; a no takes it off the list.
struct AskAnswer: View {
    let ask: EventAsk

    @State private var sending: Bool?
    @State private var failure: String?

    var body: some View {
        VStack(spacing: 10) {
            if let failure { Notice(failure, tone: .error, bare: true) }
            FlowButton(busy: sending == true, action: { send(true) }) { Text(CasyStrings.blindJoinYes) }
                .accessibilityIdentifier("ask.yes")
            FlowButton(kind: .quiet, busy: sending == false, action: { send(false) }) { Text(CasyStrings.blindNo) }
                .accessibilityIdentifier("ask.no")
        }
        .disabled(sending != nil)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private func send(_ yes: Bool) {
        sending = yes
        failure = nil
        Task {
            defer { sending = nil }
            do { try await EventsModel.shared.answerAsk(ask.id, yes: yes) } catch { failure = error.localizedDescription }
        }
    }
}

/// "1 i gruppen er ikke med" on an event whose date is set (#342): a sheet to pick them, all
/// ticked, and ask them. They are on it once they say yes.
struct AskMoreRow: View {
    let event: SuggestedEvent
    let missing: [GroupMember]

    @State private var picking = false

    var body: some View {
        Button {
            picking = true
        } label: {
            CardRow(CasyStrings.searchAgainMissing(missing.count), icon: "user-plus", chevron: true)
        }
        .buttonStyle(.cardRow)
        .accessibilityIdentifier("dated.missing")
        .sheet(isPresented: $picking) {
            AskMoreSheet(event: event, missing: missing).nativeSheetLook(NativePreferences.shared)
        }
    }
}

private struct AskMoreSheet: View {
    let event: SuggestedEvent
    /// Kept as it opened: those asked leave the event's own list while the sheet closes.
    @State private var missing: [GroupMember]
    @State private var picked: Set<String>
    @State private var asking = false
    @State private var failure: String?
    @Environment(\.dismiss) private var dismiss

    init(event: SuggestedEvent, missing: [GroupMember]) {
        self.event = event
        _missing = State(initialValue: missing)
        _picked = State(initialValue: Set(missing.map(\.profileId)))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    CardList(spaced: false) {
                        ForEach(Array(missing.enumerated()), id: \.element.profileId) { i, m in
                            PickRow(
                                label: m.name, picked: picked.contains(m.profileId),
                                action: {
                                    if picked.contains(m.profileId) { picked.remove(m.profileId) } else { picked.insert(m.profileId) }
                                }
                            ) {
                                Avatar(name: m.name, index: i, size: .row, url: m.avatarUrl.flatMap(URL.init(string:)))
                            }
                        }
                    }
                    if let failure { Notice(failure, tone: .error) }
                }
                .padding(.horizontal, 16)
            }
            .casySheetBar(CasyStrings.joiningPickTitle, close: CasyStrings.cancel) { dismiss() }
            .safeAreaInset(edge: .bottom) {
                FlowButton(busy: asking, action: ask) { Text(CasyStrings.joiningAsk) }
                    .disabled(picked.isEmpty || asking)
                    .accessibilityIdentifier("dated.ask")
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func ask() {
        let members = missing.map(\.profileId).filter { picked.contains($0) }
        asking = true
        failure = nil
        Task {
            defer { asking = false }
            do {
                try await EventsModel.shared.change(CasyStrings.joiningAskFailed) {
                    try await $0.askInto(event.id, members: members, errorMessage: CasyStrings.joiningAskFailed)
                }
                dismiss()
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}

/// Something new in your calendar at the same time as an agreed event (#343): said once more
/// where the day shows both, until you still come or can't after all.
struct ClashCard: View {
    let onKeep: () -> Void
    let onCant: () -> Void

    var body: some View {
        CardList(spaced: false) {
            CardRow(CasyStrings.joiningClash, icon: "calendar-clock")
                .environment(\.cardRowWrapsLabel, true)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("dated.clash")
            Button(action: onKeep) {
                CardRow(CasyStrings.joiningKeep, icon: "calendar-check", tone: .primary)
            }
            .buttonStyle(.cardRow)
            .accessibilityIdentifier("dated.keep")
            Button(action: onCant) {
                CardRow(CasyStrings.eventsCantAfterAll, icon: "calendar-x", tone: .primary)
            }
            .buttonStyle(.cardRow)
            .accessibilityIdentifier("dated.cant")
        }
    }
}
