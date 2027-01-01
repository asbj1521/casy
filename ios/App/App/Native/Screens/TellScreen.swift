import CasyAPI
import CasyCore
import CasyUI
import SwiftUI

/// Tilføj til kalender opened by itself (#116, #193, #200; Tell Casy in the
/// code), from the plus at the top of My calendar.
struct TellSheet: View {
    let preferences: NativePreferences
    let onDone: () -> Void
    let leave: (LeavingProfile) -> Void

    var body: some View {
        NavigationStack {
            TellScreen(leave: leave)
        }
        .environment(\.closeSheet, onDone)
        .nativeSheetLook(preferences)
    }
}

/// Say or write when you are away or busy and it is in no calendar, check what
/// we made of it, and keep it. Kept, the sheet closes and the month glides to
/// the first day added (`LeavingProfile.added`). What is kept already is listed
/// under, each with a delete: it counts in every search until then.
struct TellScreen: View {
    let leave: (LeavingProfile) -> Void

    private let calendars = CalendarsModel.shared
    @Environment(\.closeSheet) private var closeSheet
    @Environment(\.growSheet) private var growSheet
    /// What has been written, oldest first.
    @State private var texts: [String] = []
    /// The proposal: the whole list as it stands, each with where it goes (#348).
    @State private var drafts: [TellDraft] = []
    /// What was asked to be remembered, kept with Gem; `declined` were crossed out.
    @State private var remembering: [TellRemember] = []
    @State private var declined: Set<String> = []
    private let memory = TellMemory.shared
    @State private var message: String?
    @State private var left: Int?
    @State private var pending = false
    @State private var failure: String?
    /// What was sent when the answer failed, back in the box to fix and send again.
    @State private var failedText = ""
    @State private var adding = false
    @State private var saving = false
    @State private var saveFailure: String?
    @State private var deleting: String?
    @State private var deleteFailure: String?
    @State private var asking: (() -> Void)?
    @State private var choosingTarget = false
    /// The phone's calendars that can be written to; none without access.
    @State private var phoneCalendars: [PhoneCalendars.Account] = []
    /// The entry open to be changed by hand.
    @State private var editing: EditingEntry?

    /// What the server takes as earlier descriptions, at most.
    private static let maxEarlier = 4
    /// AI answers left today below which the count is shown.
    private static let fewLeft = 10

    /// The AI's message is a question to answer (it ends in one).
    private var asked: Bool { message?.trimmingCharacters(in: .whitespaces).hasSuffix("?") == true }

    private var started: Bool { !texts.isEmpty }
    /// Our reading on screen, waiting to be kept: the sheet's main button.
    private var proposing: Bool {
        started && !(drafts.isEmpty && remembering.isEmpty) && !pending && !adding && unclear == nil
    }
    private var entries: [CasyEntry] { drafts.map(\.entry) }
    /// The one calendar everything goes in (#283); nil when they differ, or one is still to pick.
    private var target: TellTarget? {
        let all = Set(drafts.map(\.place.target))
        return all.count == 1 ? all.first! : nil
    }
    /// The calendars to pick from where what was said fits several.
    private var unclear: [CalendarChoice]? {
        let places = drafts.map(\.place) + remembering.filter { $0.entryId == nil }.map(\.place)
        return places.first { $0.target == nil }?.options
    }
    private var missing: String? { drafts.compactMap(\.place.missing).first }
    /// Kept in the app, some of what was said has no place there.
    private var losesInTheApp: Bool {
        drafts.contains {
            $0.place.target == .app && ($0.entry.repeat != nil || $0.entry.place != nil || $0.entry.reminder != nil)
        }
    }
    /// What is worth saying under the list, when it matters.
    private var note: String? {
        let lines = [
            missing.map { phoneCalendars.isEmpty ? CasyStrings.tellNoAccess : CasyStrings.tellNoCalendar($0) },
            losesInTheApp ? CasyStrings.tellAppOnlyNote : nil,
        ].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: " ")
    }
    private var lang: Lang { CasyStrings.language == "en" ? .en : .da }

    /// The web's TellCasySheet (#281): one column 12 apart, the box first;
    /// what we made of it as a CardList, its two glass buttons under it; what
    /// is kept as a CardList with its footnote.
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if !started {
                    if pending {
                        thinking
                    } else {
                        TellComposer(
                            initial: failedText, big: true, placeholder: CasyStrings.tellPlaceholder,
                            sendLabel: CasyStrings.tellSend, send: describe)
                            .id("first-\(failedText)")
                    }
                } else {
                    if !drafts.isEmpty {
                        CardList(CasyStrings.tellUnderstood, footnote: note, spaced: false) {
                            ForEach(drafts) { draft in
                                EntryRow(
                                    entry: draft.entry, lang: lang, tagged: draft.place.target == .app,
                                    calendar: target == nil ? draft.place.target?.name : nil
                                ) {
                                    HStack(spacing: 4) {
                                        RowIconButton(icon: "pencil", label: CasyStrings.tellEdit(draft.entry.label)) {
                                            open(draft)
                                        }
                                        .accessibilityIdentifier("tell.edit")
                                        RowIconButton(icon: "x", label: CasyStrings.tellLeaveOut(draft.entry.label)) {
                                            leaveOut(draft)
                                        }
                                    }
                                    .disabled(pending || saving)
                                }
                                // The whole row opens it too, to change anything by hand (#348).
                                .contentShape(Rectangle())
                                .onTapGesture { open(draft) }
                            }
                            // Where it goes, the list's last row: one card, not two (#283).
                            if !phoneCalendars.isEmpty, !pending {
                                Button {
                                    choosingTarget = true
                                } label: {
                                    CardRow(CasyStrings.tellSaveIn, value: targetName, chevron: true)
                                }
                                .buttonStyle(.cardRow)
                                .disabled(saving)
                                .accessibilityIdentifier("tell.saveIn")
                            }
                        }
                    } else if message == nil, remembering.isEmpty {
                        Text(CasyStrings.tellNothingFound)
                            .font(.casy(size: 15))
                            .foregroundStyle(Theme.mutedForeground.color)
                            .padding(.horizontal, 4)
                    }
                    if let unclear, !pending {
                        CardList(CasyStrings.tellWhichCalendar, spaced: false) {
                            ForEach(unclear) { choice in
                                PickRow(label: choice.name, detail: choice.account, picked: false) {
                                    settle(choice)
                                } leading: {
                                    EmptyView()
                                }
                            }
                        }
                        .accessibilityIdentifier("tell.which")
                    }
                    if !remembering.isEmpty {
                        CardList(CasyStrings.tellRemember, spaced: false) {
                            ForEach(remembering) { one in
                                CardRow(
                                    one.habit.when, icon: "bookmark", detail: one.item(drafts).detail, wrap: true
                                ) {
                                    RowIconButton(icon: "x", label: CasyStrings.tellDontRemember(one.habit.when)) {
                                        declined.insert(one.id)
                                        remembering.removeAll { $0.id == one.id }
                                    }
                                    .disabled(pending || saving)
                                }
                            }
                        }
                        .accessibilityIdentifier("tell.remembering")
                    }
                    if let message { AiMessage(text: message) }
                    if pending {
                        thinking
                    } else if adding || (drafts.isEmpty && remembering.isEmpty) || asked {
                        // Asked something: the box is there to answer in, no tap first.
                        TellComposer(
                            initial: failedText, big: false,
                            placeholder: asked ? CasyStrings.tellAnswerPlaceholder : CasyStrings.tellMorePlaceholder,
                            sendLabel: CasyStrings.tellUpdate,
                            send: { text in
                                describe(text)
                                adding = false
                            },
                            cancel: drafts.isEmpty || asked ? nil : { adding = false }
                        )
                        .id("more-\(failedText)")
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
                }
                if let failure { Notice(failure, tone: .error) }
                if let saveFailure { Notice(saveFailure, tone: .error) }
                // Only once it matters: a few answers left today.
                if let left, left <= Self.fewLeft {
                    Text(CasyStrings.aiLeft(left) + ".")
                        .font(.casy(size: 12))
                        .foregroundStyle(Theme.mutedForeground.color)
                        .cssLineHeight(16, size: 12)
                        .padding(.horizontal, 4)
                }
                let kept = calendars.data?.entries ?? []
                if !kept.isEmpty {
                    CardList(CasyStrings.tellKept, footnote: CasyStrings.tellKeptNote, spaced: false) {
                        ForEach(kept, id: \.id) { stored in
                            EntryRow(entry: stored.entry, lang: lang, tagged: false, calendar: nil) {
                                RowIconButton(
                                    icon: "trash", spinning: deleting == stored.id,
                                    label: CasyStrings.tellRemove(stored.label)
                                ) {
                                    delete(stored.id)
                                }
                                .disabled(deleting != nil)
                            }
                        }
                    }
                    // The web's mt-3, on top of the column's 12.
                    .padding(.top, 12)
                }
                if let deleteFailure { Notice(deleteFailure, tone: .error) }
                if !memory.items.isEmpty, !started {
                    CardList(CasyStrings.tellRemembered, footnote: CasyStrings.tellRememberedNote, spaced: false) {
                        ForEach(memory.items) { item in
                            CardRow(item.when, icon: "bookmark", detail: item.detail, wrap: true) {
                                RowIconButton(icon: "trash", label: CasyStrings.tellForget(item.when)) {
                                    memory.remove(item.id)
                                }
                            }
                        }
                    }
                    .padding(.top, 12)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .casySheetBar(CasyStrings.tellTitle, close: CasyStrings.tellDone, action: closeSheet)
        // What we made of it needs the room.
        .onChange(of: started) { _, now in if now { growSheet() } }
        .safeAreaInset(edge: .bottom) {
            if proposing {
                FlowButton(busy: saving, action: save) {
                    Text(
                        saving
                            ? CasyStrings.tellSaving
                            : drafts.isEmpty ? CasyStrings.tellRememberOnly : CasyStrings.tellSave(drafts.count))
                }
                .accessibilityIdentifier("tell.save")
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }
        }
        .aiConsentGate($asking, leave: leave)
        .pageLinks(leave: leave)
        .task {
            phoneCalendars = PhoneCalendars.writable()
            if calendars.data == nil {
                await calendars.load()
            } else if calendars.connections == nil {
                // The calendars' categories, to know which one is for work.
                await calendars.loadAccounts()
            }
        }
        .sheet(isPresented: $choosingTarget) {
            TellTargetSheet(target: target, accounts: phoneCalendars) { picked in
                for i in drafts.indices { drafts[i].pick(picked) }
                TellTarget.remember(picked)
            }
        }
        .sheet(item: $editing) { open in
            if let i = drafts.firstIndex(where: { $0.id == open.id }) {
                TellEntrySheet(draft: $drafts[i], accounts: phoneCalendars)
            }
        }
    }

    private var targetName: String {
        if let target { return target.name }
        return unclear == nil ? CasyStrings.tellSeveral : CasyStrings.tellChoose
    }

    private func open(_ draft: TellDraft) {
        guard !pending, !saving else { return }
        editing = EditingEntry(id: draft.id)
    }

    private func leaveOut(_ draft: TellDraft) {
        // What was to be remembered of it stays, as it stood.
        for i in remembering.indices where remembering[i].entryId == draft.id {
            remembering[i].habit.label = remembering[i].habit.label.isEmpty ? "" : draft.entry.label
            remembering[i].place = draft.place
            remembering[i].entryId = nil
        }
        drafts.removeAll { $0.id == draft.id }
    }

    /// One of the calendars that fitted is picked, for everything that could go in the same ones.
    private func settle(_ choice: CalendarChoice) {
        let picked = TellTarget.phone(id: choice.id, name: choice.name)
        for i in drafts.indices where drafts[i].place.target == nil && drafts[i].place.options.contains(choice) {
            drafts[i].pick(picked)
        }
        for i in remembering.indices
        where remembering[i].place.target == nil && remembering[i].place.options.contains(choice) {
            remembering[i].place = TellPlace(target: picked)
        }
    }

    /// The phone's calendars with the category each has in the app.
    private var choices: [CalendarChoice] {
        let purposes = Dictionary(
            (calendars.connections ?? []).flatMap(\.calendar_sources).compactMap { source in
                source.external_id.map { ($0, source.purpose) }
            }, uniquingKeysWith: { a, _ in a })
        return phoneCalendars.flatMap { account in
            account.calendars.map {
                CalendarChoice(id: $0.id, name: $0.name, account: account.name, purpose: purposes[$0.id] ?? nil)
            }
        }
    }

    /// What the AI answered, each entry with its calendar: the one said, else the one
    /// remembered for it, else where it stood before the details, else the last one picked.
    private func take(_ proposal: EntriesProposal, known: [TellMemory.Item]) {
        let before = drafts
        let choices = choices
        let usual = phoneCalendars.isEmpty ? TellTarget.app : TellTarget.remembered
        drafts = proposal.entries.enumerated().map { i, entry in
            let same =
                before.first { $0.entry.label == entry.label && $0.entry.start == entry.start }
                ?? before.first { $0.entry.label == entry.label }
                ?? (before.count == proposal.entries.count ? before[i] : nil)
            let habit = entry.habit.flatMap { known.indices.contains($0 - 1) ? known[$0 - 1] : nil }
            // Said again only because it was so before: a pick made since then stands.
            if let same, entry.calendar == nil || entry.calendar == same.entry.calendar {
                return TellDraft(entry: entry, place: same.place)
            }
            return TellDraft(
                entry: entry, place: .meant(entry.calendar, among: choices, other: habit?.target ?? usual))
        }
        let new = (proposal.remember ?? []).filter { !declined.contains($0.when.lowercased()) }
        let all = remembering.map(\.habit).filter { old in
            !new.contains { $0.when.lowercased() == old.when.lowercased() }
        } + new
        remembering = all.map { habit in
            let draft =
                habit.label.isEmpty
                ? drafts.first { $0.entry.calendar == habit.calendar && !habit.calendar.isEmpty }
                : drafts.first { $0.entry.label.lowercased() == habit.label.lowercased() }
            return TellRemember(
                habit: habit, entryId: draft?.id,
                place: draft?.place ?? .meant(habit.calendar, among: choices, other: .app))
        }
    }

    /// The web's Thinking: a 16 point spinner and 15 point muted words.
    private var thinking: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(CasyStrings.tellThinking)
                .font(.casy(size: 15))
                .foregroundStyle(Theme.mutedForeground.color)
        }
    }

    /// A first description, or more details on the proposal so far; asked
    /// first for the yes to the AI if it is missing.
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
                guard let api = await Native.api() else { throw APIError.failed(status: 401, message: CasyStrings.tellFailed) }
                let known = memory.items
                let proposal = try await api.proposeEntries(
                    text: text, earlier: Array(texts.suffix(Self.maxEarlier)),
                    current: entries.isEmpty ? nil : entries, habits: known.map { ($0.when, $0.label) },
                    errorMessage: CasyStrings.tellFailed)
                texts.append(text)
                take(proposal, known: known)
                message = proposal.message
                left = proposal.left
            } catch {
                failure = error.localizedDescription
                failedText = text
            }
        }
    }

    private func startOver() {
        texts = []
        drafts = []
        remembering = []
        declined = []
        message = nil
        failure = nil
        failedText = ""
        saveFailure = nil
    }

    private func save() {
        saving = true
        saveFailure = nil
        Task {
            defer { saving = false }
            do {
                // As they stand now: a name or a calendar changed by hand counts.
                let items = remembering.map { $0.item(drafts) }
                var first = entries.map(\.start).min()
                let inApp = drafts.filter { $0.place.target == .app }
                if !inApp.isEmpty {
                    guard let api = await Native.api() else {
                        throw APIError.failed(status: 401, message: CasyStrings.tellSaveFailed)
                    }
                    let saved = try await api.saveEntries(inApp.map(\.entry), errorMessage: CasyStrings.tellSaveFailed)
                    if inApp.count == drafts.count { first = saved.map(\.start).min() ?? first }
                    // Kept now: trying again after the phone failed must not add them twice.
                    let done = Set(inApp.map(\.id))
                    drafts.removeAll { done.contains($0.id) }
                }
                let onPhone = drafts.compactMap { draft -> (CasyEntry, String)? in
                    if case .phone(let id, _) = draft.place.target { (draft.entry, id) } else { nil }
                }
                if !onPhone.isEmpty {
                    // Real events in their calendars, and nothing kept in the app (#283).
                    do {
                        try PhoneCalendars.write(onPhone)
                    } catch {
                        throw APIError.failed(status: 0, message: CasyStrings.tellPhoneFailed)
                    }
                    await HomeModel.shared.reload()
                }
                for item in items { memory.keep(item) }
                // The month glides to the first day added, to show it landed. Only something
                // remembered: back to the box, where it is listed.
                if let first { leave(.added(first)) } else { startOver() }
            } catch {
                saveFailure = error.localizedDescription
            }
        }
    }

    private func delete(_ id: String) {
        deleting = id
        deleteFailure = nil
        Task {
            defer { deleting = nil }
            do {
                guard let api = await Native.api() else { throw APIError.failed(status: 401, message: CasyStrings.tellDeleteFailed) }
                try await api.deleteEntry(id, errorMessage: CasyStrings.tellDeleteFailed)
                await calendars.settled()
            } catch {
                deleteFailure = error.localizedDescription
            }
        }
    }
}

/// What the AI says back (#283): a question as one, "Vi mangler lige en
/// ting" over it, a remark as plain words; in a card with its sparkles, so it
/// reads as said to you, not as small print.
struct AiMessage: View {
    let text: String
    /// Without its card: the label of the box that answers it.
    var bare = false

    private var question: Bool { text.trimmingCharacters(in: .whitespaces).hasSuffix("?") }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            LucideIcon("sparkles", size: 18)
                .foregroundStyle(Theme.primary.color)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                if question {
                    Text(CasyStrings.tellQuestionTitle)
                        .font(.casy(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.primary.color)
                }
                Text(text)
                    .font(.casy(size: 16, weight: question ? .semibold : .regular))
                    .foregroundStyle(Theme.foreground.color)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(bare ? EdgeInsets(top: 0, leading: 4, bottom: -4, trailing: 4) : EdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14))
        .background {
            if !bare { RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.card.color) }
        }
        .overlay {
            if !bare {
                RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.primary.color.opacity(0.35), lineWidth: 1)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("tell.message")
    }
}

/// One entry as a row (the web's EntryRow): plane or clock, what it is
/// called, what kind and when, and its button at the end.
private struct EntryRow<Action: View>: View {
    let entry: CasyEntry
    let lang: Lang
    /// With its category and priority (#283): when it is kept in the app.
    let tagged: Bool
    /// Its own calendar, when they don't all go in one.
    let calendar: String?
    @ViewBuilder let action: () -> Action

    var body: some View {
        CardRow(
            entry.label, icon: entry.repeat != nil ? "repeat" : entry.kind == "away" ? "plane" : "clock",
            detail: (kind + [entryWhenRepeating(entry, lang)] + tags).joined(separator: " · "),
            wrap: true
        ) {
            action()
        }
    }

    /// "Optaget" goes without saying of an event in a real calendar (#348).
    private var kind: [String] { tagged || entry.kind == "away" ? [CasyStrings.tellKind(entry.kind)] : [] }

    private var tags: [String] {
        // Place and reminder only where they are kept: in a real calendar.
        guard tagged else {
            return [entry.place, entry.reminder.map { reminderWords($0, lang) }, calendar].compactMap { $0 }
        }
        return (entry.purpose.map { [CasyStrings.category($0)] } ?? [])
            + [CasyStrings.priorityLevel(entry.effectivePriority)] + [calendar].compactMap { $0 }
    }
}

/// The open entry, for `.sheet(item:)`.
private struct EditingEntry: Identifiable {
    let id: UUID
}

/// A row's 36 point round button at its end (`-mr-2`), its 16 point icon muted.
struct RowIconButton: View {
    let icon: String
    var spinning = false
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if spinning {
                    ProgressView().controlSize(.small)
                } else {
                    LucideIcon(icon, size: 16)
                }
            }
            .foregroundStyle(Theme.mutedForeground.color)
            .frame(width: 36, height: 36)
            .contentShape(Circle().inset(by: -4))
        }
        .buttonStyle(.plain)
        .padding(.trailing, -8)
        .accessibilityLabel(label)
    }
}

/// The box to write or say a description in, as the web's Composer: a card
/// (`rounded-2xl border`, the first one's border orange-200 with a small
/// shadow, orange with a soft ring while written in or listening), the text
/// 17 at 1.625 (16 at 24 for more details), and inside along its bottom the
/// microphone (a 44 point orange-50 circle with the waveform, red while
/// listening) and the send as a glass capsule with sparkles.
struct TellComposer: View {
    let big: Bool
    let placeholder: String
    let sendLabel: String
    let send: (String) -> Void
    var cancel: (() -> Void)?

    @State private var draft: String
    /// What was typed before the microphone went on; speech is added after it.
    @State private var before = ""
    @State private var speech = SpeechInput()
    @FocusState private var focused: Bool

    init(
        initial: String, big: Bool, placeholder: String, sendLabel: String, send: @escaping (String) -> Void,
        cancel: (() -> Void)? = nil
    ) {
        _draft = State(initialValue: initial)
        self.big = big
        self.placeholder = placeholder
        self.sendLabel = sendLabel
        self.send = send
        self.cancel = cancel
    }

    private var size: CGFloat { big ? 17 : 16 }
    private var line: CGFloat { big ? 27.625 : 24 }
    /// The web's line height less the font's own, at the phone's text size.
    private var leading: CGFloat { TextSize.scaled(line) - TextSize.scaled(size) * 1.193 }
    private var lit: Bool { focused || speech.listening }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(spacing: 0) {
                ZStack(alignment: .topLeading) {
                    if draft.isEmpty {
                        Text(speech.listening ? CasyStrings.listening : placeholder)
                            .foregroundStyle(Theme.mutedForeground.color)
                            .cssLineHeight(line, size: size)
                            .padding(.horizontal, 14)
                            .padding(.top, 12)
                            .accessibilityHidden(true)
                    }
                    TextEditor(text: $draft)
                        .focused($focused)
                        .scrollContentBackground(.hidden)
                        .lineSpacing(leading)
                        // The editor's own inset (5 across, 8 down) taken off the web's px-3.5 pt-3.
                        .padding(.horizontal, 9)
                        .padding(.top, 4 + leading / 2)
                        .frame(height: (big ? 6 : 3) * TextSize.scaled(line) + 12)
                        .accessibilityLabel(placeholder)
                        .accessibilityIdentifier("tell.box")
                        .onChange(of: draft) { _, typed in
                            if typed.count > 500 { draft = String(typed.prefix(500)) }
                        }
                }
                .font(.casy(size: size))
                .foregroundStyle(Theme.foreground.color)
                HStack(spacing: 4) {
                    MicButton(listening: speech.listening) {
                        Task {
                            if !speech.listening { before = draft.trimmingCharacters(in: .whitespacesAndNewlines) }
                            await speech.toggle()
                        }
                    }
                    .accessibilityIdentifier("tell.mic")
                    Spacer(minLength: 8)
                    if let cancel {
                        Button {
                            Task { await speech.stop() }
                            cancel()
                        } label: {
                            Text(CasyStrings.aiCancel)
                                .font(.casy(size: 15, weight: .medium))
                                .foregroundStyle(Theme.mutedForeground.color)
                                .padding(.horizontal, 12)
                                .frame(height: 40)
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    Button(action: submit) {
                        HStack(spacing: 6) {
                            LucideIcon("sparkles", size: 16)
                            Text(sendLabel)
                        }
                        .font(.casy(size: 15, weight: .bold))
                        .foregroundStyle(Theme.primary.color)
                        .padding(.horizontal, 14)
                        .frame(height: 40)
                        .casyGlass()
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .opacity(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.5 : 1)
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("tell.send")
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
            }
            .background(Theme.card.color, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(
                        lit ? Theme.primary.color : big ? Theme.orange200.color : Theme.border.color, lineWidth: 1)
            }
            // The web's ring-2 ring-primary/20, outside the border.
            .background {
                if lit {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Theme.primary.color.opacity(0.2))
                        .padding(-2)
                }
            }
            .shadow(color: .black.opacity(big ? 0.05 : 0), radius: 1, y: 1)
            .contentShape(Rectangle())
            .onTapGesture { focused = true }
            if let failure = speech.failure {
                Notice(failure, tone: .warning, bare: true)
            }
        }
        .onAppear {
            speech.onHeard = { heard in
                draft = before.isEmpty ? heard : "\(before) \(heard)"
            }
        }
        .onDisappear {
            // Let go of: it holds this view's state, which holds the microphone (#328).
            speech.onHeard = nil
            Task { await speech.stop() }
        }
    }

    private func submit() {
        Task {
            await speech.stop()
            send(draft)
        }
    }
}

/// The web's speak button: a 44 point circle, orange-50 with the orange
/// waveform (red-600 and white while listening), a ring spreading out of it
/// (`animate-sound-ring`: 1 to 1.55, 45 % to nothing, 2.6 s).
private struct MicButton: View {
    let listening: Bool
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            ZStack {
                if !reduceMotion {
                    TimelineView(.animation) { context in
                        let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.6) / 2.6
                        // ease-out
                        let eased = 1 - pow(1 - t, 3)
                        Circle()
                            .fill(listening ? Theme.red600.color.opacity(0.4) : Theme.primary.color.opacity(0.3))
                            .scaleEffect(1 + 0.55 * eased)
                            .opacity(0.45 * (1 - eased))
                    }
                }
                Circle().fill(listening ? Theme.red600.color : Theme.orange50.color)
                SoundWave(listening: listening)
                    .foregroundStyle(listening ? Color.white : Theme.primary.color)
            }
            .frame(width: 44, height: 44)
            .contentShape(Circle())
        }
        .buttonStyle(PressScale())
        .accessibilityLabel(listening ? CasyStrings.stopSpeaking : CasyStrings.speak)
        .accessibilityAddTraits(listening ? .isSelected : [])
    }
}

/// `active:scale-95`.
private struct PressScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.95 : 1)
    }
}

/// The web's SoundWave: five 3 point bars, 3 apart, 24 high, peaking in the
/// middle, each breathing slowly at rest and fast and tall while listening.
struct SoundWave: View {
    let listening: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let rest: [Double] = [0.4, 0.7, 1, 0.65, 0.35]

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let now = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 3) {
                ForEach(0..<5, id: \.self) { i in
                    let rest = Self.rest[i]
                    let low = listening ? 0.2 : rest * 0.55
                    let high = listening ? min(1, rest + 0.3) : rest
                    let speed = listening ? 0.7 : 1.8
                    let delay = Double(i) * (listening ? -0.15 : -0.35)
                    // ease-in-out between low and high, there and back in `speed`.
                    let phase = ((now - delay) / speed).truncatingRemainder(dividingBy: 1)
                    let wave = (1 - cos(phase * 2 * .pi)) / 2
                    Capsule()
                        .frame(width: 3, height: 24)
                        .scaleEffect(y: reduceMotion ? rest : low + (high - low) * wave)
                }
            }
            .frame(height: 24)
        }
        .accessibilityHidden(true)
    }
}
