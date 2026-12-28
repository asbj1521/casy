import CasyAPI
import CasyCore
import CasyUI
import SwiftUI

/// An agreed event's screen in Aftaler (#199), as the web's DatedScreen:
/// its date as a tile with the time beside it, everyone's face with where
/// they stand, its place and note, and what you can do last, as rows: say
/// you can't after all (an agreed vote, moving it for everyone), report it,
/// cancel or leave, each asked first. Tilføj til min kalender is pinned along
/// the bottom. One that is over (#341) is only to look back at, and to save as
/// a genvej. One you are asked to (#342) is the same screen before it is yours,
/// with the question along the bottom and nothing else to do.
struct DatedScreen: View {
    let eventId: String
    let leave: (LeavingProfile) -> Void

    private let model = EventsModel.shared
    @Environment(\.closeSheet) private var closeSheet
    @Environment(\.dismiss) private var dismiss
    @State private var asking: Asking?
    @State private var reporting = false
    @State private var working = false
    @State private var failure: String?
    /// Everyone in its group, for who isn't on it (#342).
    @State private var members: [GroupMember] = []

    private enum Asking: Hashable { case exit, backOut, callOff }

    private var lang: Lang { CasyStrings.language == "en" ? .en : .da }

    var body: some View {
        if let event = model.events?.first(where: { $0.id == eventId }), event.status == .scheduled,
            let date = event.currentDate
        {
            content(event, date)
        } else if let ask = model.asks.first(where: { $0.id == eventId }), let date = ask.event.currentDate {
            content(ask.event, date, ask: ask)
        } else {
            // Cancelled, left, moved, or a no to coming: back to the list.
            Color.clear.task { dismiss() }
        }
    }

    /// The web's DatedScreen (#281): the hero tile with what and when (8
    /// below the bar), the day slice and the faces 20 apart, the place and
    /// note, then what you can do as a CardList.
    private func content(_ event: SuggestedEvent, _ date: EventDate, ask: EventAsk? = nil) -> some View {
        let mine = event.createdBy.isYou
        // Your no moves the date (an agreed vote). A blind date is left instead, and so is an
        // event your answer decides nothing on, as when you were asked to it later (#342).
        let you = event.invitees.first(where: \.isYou)?.profileId ?? ""
        let movable = event.mode == .vote && event.blind == nil && event.settings.people?.optional.contains(you) != true
        // Over (#341): only to look back at, and to do again.
        let over = isOver(event, now: Native.now)
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header(event, date).padding(.top, 8)
                if let ask {
                    Text(CasyStrings.joiningAsks(ask.askedBy))
                        .font(.casy(size: 15, weight: .medium))
                        .foregroundStyle(Theme.foreground.color)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 16)
                }
                if !over, let start = parseInstant(date.start), let end = parseInstant(date.end) {
                    DaySlice(start: start, end: end, label: event.shownTitle) { day in
                        leave(.webScreen("/?day=\(dayKey(day, appTimeZone))"))
                    }
                    .padding(.top, 20)
                }
                if event.clash == true, !over {
                    ClashCard(
                        onKeep: {
                            run {
                                try await model.change(CasyStrings.eventsAnswerFailed) {
                                    try await $0.keepComing(event.id, errorMessage: CasyStrings.eventsAnswerFailed)
                                }
                            }
                        }, onCant: { asking = movable ? .backOut : .exit }
                    )
                    .disabled(working)
                    .padding(.top, 20)
                }
                PeopleRow(
                    invitees: event.invitees, suggesterId: event.createdBy.id,
                    standing: { $0.response?.rawValue ?? "none" },
                    optional: ask == nil ? event.settings.people?.optional ?? [] : [],
                    asked: askedPeople(event, members)
                )
                .padding(.top, 20)
                if event.blind != nil {
                    // Always so, whoever has said what: it gives nobody away.
                    Text(CasyStrings.blindAskedAll)
                        .font(.casy(size: 13))
                        .foregroundStyle(Theme.mutedForeground.color)
                        .padding(.top, 10)
                }
                if !over {
                    RuleNoteLine(event: event, dateId: date.id).padding(.top, 12)
                    if event.settings.repeat != nil { comingWeeks(event).padding(.top, 20) }
                    if ask == nil { ChatBack(event: event).padding(.top, 20) }
                }
                if let failure { Notice(failure, tone: .error, bare: true).padding(.top, 16) }
                PlaceNoteRows(event: event, closed: over || ask != nil)
                if ask == nil { actions(event, over: over, movable: movable).disabled(working) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .accessibilityIdentifier("dated.screen")
        // Nothing is done yet while it asks.
        .casyPushedBar(event.group.name, close: ask == nil ? CasyStrings.done : CasyStrings.close, action: closeSheet)
        // Its one main action, pinned along the bottom.
        .casyBottomBar {
            if let ask { AskAnswer(ask: ask) } else if !over { AddToCalendar(event: event) }
        }
        .task(id: ask == nil) {
            guard ask == nil, event.blind == nil, !over, let api = await Native.api() else { return }
            let groups = try? await api.groups(errorMessage: CasyStrings.groupsLoadFailed)
            members = groups?.first { $0.id == event.group.id }?.members ?? []
        }
        .refreshable { await model.load() }
        .askFirst(
            isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), presenting: asking,
            words: { asked in
                asked == .backOut
                    ? AskWords(
                        message: CasyStrings.eventsMoveConfirm, confirm: CasyStrings.eventsMoveYes,
                        cancel: CasyStrings.eventsMoveKeep)
                    : asked == .callOff
                    ? .callOff
                    : event.blind != nil
                    ? AskWords(message: CasyStrings.blindCantConfirm, confirm: CasyStrings.blindCantYes)
                    : AskWords(
                        message: mine ? CasyStrings.eventsCancelConfirm : CasyStrings.eventsLeaveConfirm,
                        confirm: mine ? CasyStrings.eventsCancelEvent : CasyStrings.eventsLeaveEvent,
                        cancel: mine ? CasyStrings.eventsKeepIt : CasyStrings.eventsStayIn)
            }
        ) { asked in
            if asked == .backOut {
                run { try await model.answer(event.id, dateId: date.id, .declined) }
            } else {
                run { try await mine || asked == .callOff ? model.cancel(event.id) : model.leave(event.id) }
            }
        }
        .sheet(isPresented: $reporting) {
            ReportSheet(event: event)
                .nativeSheetLook(NativePreferences.shared)
        }
    }

    /// What you can do with it, the way out last.
    private func actions(_ event: SuggestedEvent, over: Bool, movable: Bool) -> some View {
        let mine = event.createdBy.isYou
        return CardList {
            SaveShortcutRow(event: event)
            if event.blind == nil, !over {
                let missing = canBeAsked(event, members)
                if !missing.isEmpty { AskMoreRow(event: event, missing: missing) }
            }
            if movable, !over, event.clash != true {
                Button {
                    asking = .backOut
                } label: {
                    CardRow(CasyStrings.eventsCantAfterAll, icon: "calendar-x", tone: .primary)
                }
                .buttonStyle(.cardRow)
            }
            // Nobody suggested a blind date: there is nobody to report for it.
            if !mine, event.blind == nil {
                Button {
                    reporting = true
                } label: {
                    CardRow(CasyStrings.reportEvent, icon: "flag")
                }
                .buttonStyle(.cardRow)
            }
            if !over {
                Button {
                    asking = .exit
                } label: {
                    CardRow(
                        event.blind != nil
                            ? CasyStrings.blindCant
                            : mine ? CasyStrings.eventsCancelEvent : CasyStrings.eventsLeaveEvent, icon: "log-out",
                        tone: .danger)
                }
                .buttonStyle(.cardRow)
                // Its words are the question's button's too.
                .accessibilityIdentifier("dated.exit")
                if !mine, runsEvent(event) { CallOffRow { asking = .callOff } }
            }
        }
    }

    /// The group is the bar's title; here what it is, and when.
    private func header(_ event: SuggestedEvent, _ date: EventDate) -> some View {
        let when =
            event.settings.kind == .single
            ? "\(formatTime(date.start))-\(formatTime(date.end))"
            : formatEventDate(event.settings.kind, start: date.start, end: date.end, lang)
        let yours = yourTime(
            event.settings.kind, start: date.start, end: date.end, lang, viewerZone: TimeZone.current.identifier)
        return HStack(spacing: 16) {
            DateTile(start: parseInstant(date.start), size: .hero)
            // The web's: the name 17 semibold, the time 15 muted, the viewer's own 13.
            VStack(alignment: .leading, spacing: 0) {
                Text(event.shownTitle)
                    .font(.casy(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.foreground.color)
                    .lineLimit(1)
                    .cssLineHeight(25.5, size: 17)
                Text(when)
                    .font(.casy(size: 15).monospacedDigit())
                    .foregroundStyle(Theme.mutedForeground.color)
                    .cssLineHeight(22.5, size: 15)
                // The group's home zone (#94): its times there, when it isn't Danish time.
                if let zone = event.settings.timeZone, zone != appTimeZone, event.settings.kind == .single {
                    Text(
                        verbatim: "\(CasyStrings.eventsTimesIn(zoneCity(zone))): "
                            + "\(formatTime(date.start, zone))-\(formatTime(date.end, zone))"
                    )
                    .font(.casy(size: 13, weight: .medium))
                    .foregroundStyle(Theme.mutedForeground.color)
                    .accessibilityIdentifier("event.zoneTimes")
                }
                // Repeating (#94): how it comes back, "Hver fredag", "Første fredag i måneden".
                if let rule = event.settings.repeat?.rule, let start = parseInstant(date.start) {
                    HStack(spacing: 4) {
                        LucideIcon("refresh-cw", size: 12)
                        Text(describeRepeat(rule, at: start, lang))
                    }
                    .font(.casy(size: 13, weight: .medium))
                    .foregroundStyle(Theme.primary.color)
                    .padding(.top, 2)
                    .accessibilityIdentifier("dated.everyWeek")
                }
                if let yours {
                    Text(CasyStrings.timeZoneYours(yours))
                        .font(.casy(size: 13))
                        .foregroundStyle(Theme.mutedForeground.color)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    /// A weekly event's next weeks (#94), each with who can't or that it is off,
    /// as the server last checked them; a week it said nothing of is on for all.
    private func comingWeeks(_ event: SuggestedEvent) -> some View {
        let flagged = Dictionary(
            (event.seriesWeeks ?? []).map { ($0.start, $0) }, uniquingKeysWith: { a, _ in a })
        let weeks: [(start: Int64, end: Int64)] =
            event.currentDate.flatMap { d in
                parseInstant(d.start).flatMap { s in
                    parseInstant(d.end).map { e in
                        seriesWeeks(start: s, end: e, now: Native.now, appTimeZone, rule: event.settings.repeat?.rule ?? .weekly)
                    }
                }
            } ?? []
        return CardList(CasyStrings.eventsNextWeeks, spaced: false) {
            ForEach(weeks, id: \.start) { week in
                let note = flagged[isoString(week.start)]
                let detail =
                    note?.cancelled == true
                    ? CasyStrings.eventsWeekOff
                    : note.map { $0.cant.isEmpty ? CasyStrings.eventsWeekAllCan : CasyStrings.eventsWeekCant(nameList($0.cant, lang)) }
                        ?? CasyStrings.eventsWeekAllCan
                CardRow(
                    capitalize(dayLabel(week.start, lang)),
                    icon: note?.cancelled == true ? "calendar-x" : note?.cant.isEmpty == false ? "user-x" : "calendar-check",
                    value: detail,
                    tone: note?.cancelled == true ? .danger : .standard)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("dated.week")
            }
        }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        working = true
        failure = nil
        Task {
            defer { working = false }
            do { try await action() } catch { failure = error.localizedDescription }
        }
    }
}

/// What your own rules say about a date, to you only, your answer left as it
/// is: one that no longer fits (#293), a question only you can answer, and what
/// you wanted to be asked about first or told (#296).
struct RuleNoteLine: View {
    let event: SuggestedEvent
    let dateId: String

    private var asks: [RuleHint] { (event.ruleAsks ?? []).filter { $0.dateId == dateId } }

    var body: some View {
        let note = event.ruleNotes?.first { $0.dateId == dateId }
        if note != nil || !asks.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                if let note {
                    line(CasyStrings.ruleNote(note.say, missing: note.missing), Theme.rose700.color)
                        .accessibilityIdentifier("event.ruleNote")
                }
                ForEach(Array(asks.enumerated()), id: \.offset) { _, ask in
                    if ask.kind == "question", let question = ask.question {
                        RuleQuestion(dateId: dateId, question: question, answer: ask.answer)
                    } else {
                        line(CasyStrings.ruleNotePart(ask.kind == "ask" ? "ask" : "tell", ask.say), Theme.foreground.color)
                            .accessibilityIdentifier("event.ruleAsk")
                    }
                }
            }
        }
    }

    private func line(_ words: String, _ color: Color) -> some View {
        Text(words)
            .font(.casy(size: 14, weight: .medium))
            .foregroundStyle(color)
            .cssLineHeight(20, size: 14)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A question of your own with Ja and Nej; the one you picked is orange, and a tap on it takes it back.
private struct RuleQuestion: View {
    let dateId: String
    let question: String
    let answer: Bool?
    /// Shown at once, before the server has it.
    @State private var picked: Bool?
    @State private var saving = false
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(question)
                    .font(.casy(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.foreground.color)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                pick(true)
                pick(false)
            }
            if failed {
                Text(CasyStrings.ruleNotePart("failed"))
                    .font(.casy(size: 12))
                    .foregroundStyle(Theme.rose700.color)
            }
        }
        .onAppear { picked = answer }
        .onChange(of: answer) { picked = answer }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("event.ruleQuestion")
    }

    private func pick(_ yes: Bool) -> some View {
        let on = picked == yes
        return Button { set(on ? nil : yes) } label: {
            Text(CasyStrings.ruleNotePart(yes ? "yes" : "no"))
                .font(.casy(size: 14, weight: .semibold))
                .foregroundStyle(on ? Theme.primary.color : Theme.foreground.color)
                .padding(.horizontal, 14)
                .frame(minHeight: 32)
                .background(on ? Theme.primary.color.opacity(0.16) : Theme.secondary.color, in: Capsule())
                .contentShape(Rectangle().inset(by: -6))
        }
        .buttonStyle(.plain)
        .disabled(saving)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(yes ? "event.ruleQuestion.yes" : "event.ruleQuestion.no")
    }

    private func set(_ yes: Bool?) {
        let before = picked
        picked = yes
        saving = true
        failed = false
        Task {
            defer { saving = false }
            do {
                try await EventsModel.shared.change(CasyStrings.ruleNotePart("failed")) {
                    try await $0.answerRule(dateId: dateId, question: question, yes: yes)
                }
            } catch {
                picked = before
                failed = true
            }
        }
    }
}

/// Everyone asked, as a row of faces (#177): each with a small badge for where
/// they stand, the one who suggested it with an orange star, those still to
/// answer greyed. With `split` (a vote), those still to answer stand apart at
/// the end, after a thin line; so do those `asked` once the date was set (#342).
struct PeopleRow: View {
    @Environment(\.colorScheme) private var scheme
    let invitees: [EventInvitee]
    let suggesterId: String?
    /// "accepted", "maybe", "declined", "none" for not yet, or "" with nothing to say.
    let standing: (EventInvitee) -> String
    var optional: [String] = []
    var split = false
    var asked: [EventInvitee] = []

    private var lang: Lang { CasyStrings.language == "en" ? .en : .da }

    private var people: [EventInvitee] {
        let waiting = { (p: EventInvitee) in split && standing(p) == "none" }
        return invitees.enumerated().sorted { a, b in
            let (wa, wb) = (waiting(a.element), waiting(b.element))
            if wa != wb { return !wa }
            let (sa, sb) = (a.element.profileId == suggesterId, b.element.profileId == suggesterId)
            if sa != sb { return sa }
            return a.offset < b.offset
        }.map(\.element)
    }

    var body: some View {
        let on = people
        let people = on + asked
        let apart = !asked.isEmpty ? on.count : split ? on.firstIndex { standing($0) == "none" } : nil
        let optionalNames = people.filter { optional.contains($0.profileId) }.map { $0.isYou ? CasyStrings.eventsYou : $0.name }
        // The web's: faces 12 apart, wrapping 8 under; a thin line before
        // those still to answer; the members whose answer decides nothing named
        // under it (12 muted).
        VStack(alignment: .leading, spacing: 6) {
            WrapLayout(spacing: 12, lineSpacing: 8) {
                ForEach(Array(people.enumerated()), id: \.element.profileId) { i, p in
                    if i == apart && i > 0 {
                        Rectangle().fill(Theme.border.color).frame(width: 1, height: 52).padding(.horizontal, 4)
                    }
                    face(p, index: invitees.firstIndex(of: p) ?? i)
                }
            }
            if !optionalNames.isEmpty {
                Text(CasyStrings.eventsOptionalAre(nameList(optionalNames, lang)))
                    .font(.casy(size: 12))
                    .foregroundStyle(Theme.mutedForeground.color)
            }
        }
    }

    private func face(_ p: EventInvitee, index: Int) -> some View {
        let stand = standing(p)
        let name = p.isYou ? CasyStrings.eventsYou : p.name
        let suggested =
            p.profileId == suggesterId
            ? ". \(p.isYou ? CasyStrings.eventsYouSuggested : CasyStrings.eventsSuggestedBy(p.name))" : ""
        return VStack(spacing: 4) {
            Avatar(
                name: p.name, index: index, size: .row,
                url: p.avatarUrl.flatMap(URL.init(string:))
            )
            .opacity(stand == "none" ? 0.5 : 1)
            // Faded on a solid ground, as the web's: the page behind never shows in it.
            .background(Circle().fill(Theme.card.color))
            .overlay(alignment: .bottomTrailing) { if !stand.isEmpty { badge(stand).offset(x: 2, y: 2) } }
            .overlay(alignment: .bottomLeading) {
                if p.profileId == suggesterId {
                    // The web's: an orange 16 point circle in a 2 point ring of the
                    // page's colour, a filled white star (10) in it.
                    ZStack {
                        Circle().fill(Theme.background.color).frame(width: 20, height: 20)
                        Circle().fill(Theme.cta.color).frame(width: 16, height: 16)
                        Image(systemName: "star.fill")
                            .symbolRenderingMode(.monochrome)
                            .font(.casy(size: 9))
                            .foregroundStyle(Color.white)
                    }
                    .frame(width: 16, height: 16)
                    .offset(x: -2, y: 2)
                }
            }
            Text(name)
                .font(.casy(size: 11))
                .foregroundStyle(Theme.mutedForeground.color)
                .lineLimit(1)
                .frame(width: 48)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel((stand.isEmpty ? name : "\(name): \(CasyStrings.eventsAnswered(stand))") + suggested)
    }

    private func badge(_ stand: String) -> some View {
        // The web's BADGES: lucide check, meh, x and clock at 10 on 16 point circles.
        let (icon, color): (String, Color) =
            switch stand {
            case "accepted": ("check", Theme.emerald500.color)
            case "maybe": ("face-neutral", Theme.amber400.color)
            case "declined": ("x", Theme.rose500.color)
            default: ("clock", scheme == .dark ? Theme.zinc500.color : Theme.zinc400.color)
            }
        return LucideIcon(icon, size: 10, stroke: 3)
            .foregroundStyle(.white)
            .frame(width: 16, height: 16)
            .background(Circle().fill(color))
            .overlay(Circle().strokeBorder(Theme.background.color, lineWidth: 2))
    }
}
