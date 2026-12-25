import CasyAPI
import CasyCore
import CasyUI
import SwiftUI
import UIKit

/// Planlæg, opened as its own sheet (#282).
struct PlanSheet: View {
    let preferences: NativePreferences
    let onDone: () -> Void
    let leave: (LeavingProfile) -> Void
    /// Find dato: on to the paper pile.
    var onFind: () -> Void = {}
    @State private var path: [PlanPage] = []

    var body: some View {
        NavigationStack(path: $path) {
            PlanScreen(leave: leave, onFind: onFind, path: $path)
                .navigationDestination(for: PlanPage.self) { page in
                    switch page {
                    case .shortcuts: ShortcutsScreen(onFind: onFind, path: $path)
                    case .editor(let id): ShortcutEditor(id: id, path: $path)
                    }
                }
        }
        .environment(\.closeSheet, onDone)
        .nativeSheetLook(preferences)
    }
}

/// The Planlæg sheet, as the web's PlanSetup (#173, #126, #282): the group
/// beside Genveje, the name, then the time as rows (Aftale or Tur / ferie,
/// each setting a row with its value on the right, opening a picker that
/// grows out of it), the months, and how many must be able to come. "Find
/// dato" is the one main action, pinned along the bottom.
struct PlanScreen: View {
    let leave: (LeavingProfile) -> Void
    @Bindable private var model = PlanModel.shared
    @Environment(\.closeSheet) private var closeSheet
    var onFind: () -> Void = {}
    @Binding var path: [PlanPage]
    /// The AI's yes asked first (useAiConsentGate).
    @State private var consent: (() -> Void)?
    /// The AI's questions open, the sheet held as it was until they are answered.
    @State private var asking = false
    /// The keyboard is up (Genveje waits for it to go; the swipe keeps its place).
    @State private var keyboardUp = false
    @State private var swipeHeight: CGFloat = 0
    /// Where the swipe stands, from the sheet's top, as it was with no keyboard.
    @State private var swipeTop: CGFloat = 0
    /// From the keyboard coming until the sheet has stood still again after it
    /// went (it keeps changing size ~0.25 s): no new place for the swipe then.
    @State private var settling = false
    private static let root = "plan.root"
    @State private var before: PlanState?

    private var lang: Lang { CasyStrings.language == "en" ? .en : .da }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // Planning a starred day (#243): which, and when everyone is free, said first.
                if let prime = model.shownPrime {
                    HStack(spacing: 8) {
                        Image(systemName: "star.fill")
                            .font(.casy(size: 14))
                            .foregroundStyle(Theme.primary.color)
                            .frame(width: 16, height: 16)
                        (Text(CasyStrings.primeTitle).fontWeight(.semibold)
                            + Text(verbatim: " · \(capitalized(dayLabel(prime.day, lang))), \(primeWhen(prime))"))
                            .font(.casy(size: 15))
                            .foregroundStyle(Theme.foreground.color)
                    }
                    .padding(.horizontal, 4)
                    .padding(.bottom, 12)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("plan.prime")
                }
                // The day one of your rules found (#299), as its notification said it.
                if let day = model.foundDay {
                    HStack(spacing: 8) {
                        LucideIcon("calendar-heart", size: 16).foregroundStyle(RuleLook.color("nudge"))
                        (Text(CasyStrings.planFoundDay).fontWeight(.semibold)
                            + Text(verbatim: " · \(capitalized(dayLabel(day, lang)))"))
                            .font(.casy(size: 15))
                            .foregroundStyle(Theme.foreground.color)
                    }
                    .padding(.horizontal, 4)
                    .padding(.bottom, 12)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("plan.foundDay")
                }
                if model.again != nil {
                    // A vote searched again (#264): its group and name are the
                    // vote's, so only what may find an earlier date is here.
                    Text(model.name)
                        .font(.casy(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.foreground.color)
                        .padding(.horizontal, 4)
                        .accessibilityIdentifier("plan.againName")
                } else {
                    PlanGroupRow(shortcuts: openShortcuts)
                    PlanUnknownRow()
                    if let failure = model.planWithFailure {
                        Text(failure)
                            .font(.casy(size: 13))
                            .foregroundStyle(Theme.red600.color)
                            .padding(.horizontal, 4)
                            .padding(.top, 6)
                    }
                    PlanNameField(onAsk: askAi).padding(.top, 16)
                    if !model.filling.filled.isEmpty, !model.isFilling {
                        FromYourRule().transition(.opacity)
                    }
                }
                Group {
                    PlanTimeRows()
                    PlanMonths()
                    PlanHowMany()
                }
                .allowsHitTesting(!model.isFilling)
                if viewerElsewhere {
                    HStack(spacing: 6) {
                        LucideIcon("globe", size: 16)
                        Text(CasyStrings.planTimeNote).font(.casy(size: 12))
                    }
                    .foregroundStyle(Theme.mutedForeground.color)
                    .padding(.horizontal, 4)
                    .padding(.top, 12)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .scrollDismissesKeyboard(.interactively)

        .accessibilityIdentifier("plan.screen")
        .casySheetBar(
            model.again == nil ? CasyStrings.planTitle : CasyStrings.searchAgain, close: CasyStrings.cancel,
            icon: model.again == nil
                ? SheetIconAction(icon: "rotate-ccw", label: CasyStrings.planReset) { model.startOver() } : nil,
            action: closeSheet
        )
        .safeAreaInset(edge: .bottom) {
            // The swipe's room at the bottom; the swipe itself is laid over it
            // (below), held from the sheet's top.
            Color.clear
                .frame(height: swipeHeight)
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(Self.root)).minY } action: { y in
                    if !keyboardUp && !settling { swipeTop = y }
                }
        }
        // The search starts with a swipe (#284): its own small moment. While
        // typing it stays where it is, under the keyboard, and is there as the
        // keyboard goes. Held from the sheet's top: iOS makes the sheet taller
        // for the keyboard and shorter again after, so its bottom edge dips
        // and rises while its top glides evenly (recorded frame by frame; riding
        // the keyboard, or hidden and shown again, it jumped or swapped too).
        .overlay(alignment: .topLeading) {
            SwipeToFind(label: CasyStrings.planSwipeToFind, accessibilityTitle: CasyStrings.planFindDate, action: onFind)
                .disabled(model.activeGroup == nil || model.planningWith)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { swipeHeight = $0 }
                .offset(y: swipeTop)
                .opacity(swipeTop > 0 ? 1 : 0)
        }
        .coordinateSpace(.named(Self.root))
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardUp = true
            settling = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidHideNotification)) { _ in
            keyboardUp = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { if !keyboardUp { settling = false } }
        }
        .task {
            ShortcutsModel.shared.loadAhead()
            await model.open()
            await model.loadAi()
        }
        .onDisappear {
            model.closed()
            // Planlæg gone: the writing bar with it (not when its field redraws).
            PlanComposer.shared.close()
        }
        .aiConsentGate($consent, leave: leave)
        .sheet(isPresented: $asking, onDismiss: questionsDone) {
            PlanQuestionsSheet(done: { asking = false })
                .nativeSheetLook(NativePreferences.shared)
        }
    }

    /// What is written goes to the AI; its questions (if any) are asked, then
    /// the sheet fills itself in before your eyes.
    /// Genveje, pushed once the keyboard has gone and the sheet has settled:
    /// pushed while both still move, the two screens slid over each other.
    private func openShortcuts() {
        guard keyboardUp else { return path.append(.shortcuts) }
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { path.append(.shortcuts) }
    }

    private func askAi() {
        consent = {
            let from = model.state
            model.describe(model.name) { hasQuestions in
                before = from
                if hasQuestions {
                    model.holdFill(from: from)
                    asking = true
                } else {
                    model.startFill(from: from)
                }
            }
        }
    }

    private func questionsDone() {
        if let before { model.startFill(from: before) }
        before = nil
    }

    /// Whether this phone's clock isn't Danish time, so every time needs saying so.
    private var viewerElsewhere: Bool {
        let year = Calendar(identifier: .gregorian).component(.year, from: Date())
        return !sameClock(TimeZone.current.identifier, appTimeZone, year)
    }
}

/// What one of your own rules filled in (#299), and Fortryd. The place stands only
/// here, as the sheet has no row for it.
private struct FromYourRule: View {
    private let model = PlanModel.shared

    private var words: String {
        let (filled, setup) = (model.filling.filled, model.filling.setup)
        var words: [String] = []
        if filled.contains(.days), let days = setup?.days {
            words.append(planDays(allDows.filter(days.contains)))
        }
        if filled.contains(.starts), let hour = setup?.hour { words.append(formatClockMinutes(hour * 60)) }
        if filled.contains(.lasts), let minutes = setup?.minutes { words.append(CasyStrings.planLength(minutes)) }
        if filled.contains(.place), let place = setup?.place { words.append(place) }
        return words.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            LucideIcon("wand-sparkles", size: 14)
                .foregroundStyle(RuleLook.color("set"))
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 }
                .accessibilityHidden(true)
            Text("\(CasyStrings.planFromRule): \(Text(words).foregroundStyle(Theme.foreground.color))")
                .font(.casy(size: 13))
                .foregroundStyle(Theme.mutedForeground.color)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("plan.fromRule")
            Button { withAnimation(.smooth(duration: 0.25)) { model.undoSetup() } } label: {
                Text(CasyStrings.planUndoRule)
                    .font(.casy(size: 13, weight: .medium))
                    .foregroundStyle(Theme.primary.color)
                    .frame(minHeight: 28)
                    .contentShape(Rectangle().inset(by: -8))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("plan.undoRule")
        }
        .padding(.horizontal, 4)
        .padding(.top, 8)
    }
}

// MARK: - The group

/// The plan's group as one row (#173, #185): its members as bubbles and its
/// name big, the groups unfolding from the row to pick another; Genveje beside it.
struct PlanGroupRow: View {
    /// Genveje beside the group; none under a genvej about to run.
    var shortcuts: (() -> Void)?
    private let model = PlanModel.shared
    @State private var picking = false

    private var lang: Lang { CasyStrings.language == "en" ? .en : .da }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button { picking = true } label: {
                CardList(spaced: false) {
                    CardRow(
                        model.pendingNames ?? model.activeGroup.map { planLabel($0, lang) } ?? CasyStrings.planGroup,
                        chevron: !model.planningWith
                    ) {
                        // At a large text size the name needs the faces' room (the web's large-text:hidden).
                        if !TextSize.isLarge, let group = model.activeGroup,
                            group.pictureUrl != nil || !group.members.isEmpty
                        {
                            GroupBubbles(
                                members: group.members, picture: group.pictureUrl.flatMap(URL.init(string:)))
                        }
                    }
                }
            }
            .buttonStyle(.card)
            .accessibilityLabel("\(CasyStrings.planGroup) \(model.activeGroup.map { planLabel($0, lang) } ?? "")")
            .overlay(alignment: .trailing) {
                if model.planningWith { ProgressView().controlSize(.small).padding(.trailing, 16) }
            }
            .accessibilityIdentifier("plan.group")
            // Who it is for (#285): groups and friends in a sheet of their own.
            .sheet(isPresented: $picking) {
                PlanWhoSheet(done: { picking = false })
            }
            if let shortcuts {
            Button(action: shortcuts) {
                Text(CasyStrings.shortcutsTitle)
                    .font(.casy(size: 15, weight: .medium))
                    .foregroundStyle(Theme.primary.color)
                    .padding(.horizontal, 14)
                    .frame(maxHeight: .infinity)
                    .background(Theme.card.color, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Theme.border.color, lineWidth: 1)
                    }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("plan.shortcuts")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// What the plan is for, as its row says it: a group's name, or for a plan
/// with friends (#285) the friends' names, you left out.
func planLabel(_ group: CasyAPI.Group, _ lang: Lang) -> String {
    guard group.isHidden else { return group.name }
    return nameList(group.members.filter { !$0.isYou }.map(\.name), lang)
}

// MARK: - The time

private let dayMinutes = 24 * 60

/// Aftale or Tur / ferie, then one row per setting, each opening a small
/// picker of its own (#173): a meeting is "17:00 - 19:00" (start and end
/// wheels), give or take (Kan rykkes, stepped by half hours in its row), on
/// some weekdays; a trip is its days and the weekday it starts on.
struct PlanTimeRows: View {
    @Bindable private var model = PlanModel.shared
    @State private var open: Open?

    private enum Open { case time, days, startDay, repeatEvery, monthBy, clash }

    private var lang: Lang { CasyStrings.language == "en" ? .en : .da }
    private var settings: SchedulerSettings { model.shownSettings }
    private var flex: Int? { flexOf(settings) }
    private var fixedStart: Bool { !settings.anyTime && flex != nil }
    private var kind: PlanKind {
        settings.multiDay ? .trip : model.again == nil && model.repeatClash != nil ? .repeating : .meeting
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // A vote searched again (#264) stays the kind it is.
            if model.again == nil {
                // Aftale | Fast aftale | Tur / ferie: repeating has its own tab (#94),
                // so a plain meeting stays as simple as it was.
                KindChoice(kind: kind) { pick in
                    switch pick {
                    case .meeting, .trip: model.repeatClash = nil
                    case .repeating: if model.repeatClash == nil { model.repeatClash = .meet }
                    }
                    if settings.multiDay != (pick == .trip) { model.update { $0.multiDay = pick == .trip } }
                }
                    .litRing(model.lit == .kind, radius: 12)
                    .padding(.bottom, 12)
            }
            if settings.multiDay {
                CardList(spaced: false) {
                    CardRow(CasyStrings.planTripDays, icon: "calendar-days") {
                        PlanStepper(
                            pressed: model.fillPress == .tripLess ? -1 : model.fillPress == .tripMore ? 1 : 0,
                            value: settings.days, values: Array(1...(settings.startDow == nil ? maxSpanDays : maxWeeklyTripDays)),
                            format: { CasyStrings.days($0) }, less: CasyStrings.planFewerDays,
                            more: CasyStrings.planMoreDays
                        ) { days in model.update { $0.days = days } }
                    }
                    .litRow(model.lit == .tripDays)
                    pickerRow(
                        CasyStrings.planTripStarts, icon: "flag", id: .startDay,
                        value: settings.startDow.map { weekdayLong($0) } ?? CasyStrings.planAnyDay)
                }
            } else {
                CardList(spaced: false) {
                    pickerRow(CasyStrings.planTime, icon: "clock", id: .time, value: timeValue)
                    if fixedStart {
                        CardRow(CasyStrings.planFlex, icon: "diff") {
                            PlanStepper(
                                pressed: model.fillPress == .flexLess ? -1 : model.fillPress == .flexMore ? 1 : 0,
                                value: flex ?? 0, values: flexMinutes,
                                format: { $0 == 0 ? CasyStrings.planFlexNone : "± \(CasyStrings.planLength($0))" },
                                less: CasyStrings.planFlexLess, more: CasyStrings.planFlexMore
                            ) { f in
                                model.update { $0.startWindow = flexWindow($0.startHour, f) }
                            }
                        }
                        .litRow(model.lit == .flex)
                    }
                    pickerRow(CasyStrings.planDayLabel, icon: "calendar-days", id: .days, value: daysLabel)
                    // Fast aftale (#94): how often, and what a time someone can't make does.
                    if kind == .repeating {
                        pickerRow(CasyStrings.planHowOften, icon: "refresh-cw", id: .repeatEvery, value: repeatValue)
                        // Monthly: the same weekday ("første fredag") or the same date, the group's pick.
                        if model.repeatRule.every == .month {
                            pickerRow(
                                CasyStrings.planMonthBy, icon: "calendar-range", id: .monthBy,
                                value: model.repeatRule.monthBy == .date
                                    ? CasyStrings.planMonthByDateShort : CasyStrings.planMonthByWeekdayShort)
                        }
                        if let clash = model.repeatClash {
                            pickerRow(
                                CasyStrings.planClash, icon: "user-x", id: .clash,
                                value: clash == .meet ? CasyStrings.planClashMeet : CasyStrings.planClashCancelShort)
                            if clash == .cancel, coming >= 2 {
                                // How few are too few: a week under this many is called off.
                                CardRow(CasyStrings.planCancelBelow, icon: "users") {
                                    PlanStepper(
                                        value: model.cancelBelow, values: Array(1...coming),
                                        format: { CasyStrings.planHowManySome($0, coming) },
                                        less: CasyStrings.planCancelBelowLess, more: CasyStrings.planCancelBelowMore
                                    ) { model.repeatAtLeast = $0 }
                                }
                                .accessibilityIdentifier("plan.row.cancelBelow")
                            }
                        }
                    }
                }
                if kind == .repeating, model.repeatClash == .cancel, coming >= 2 {
                    Text(CasyStrings.planCancelBelowFootnote(String(model.cancelBelow)))
                        .font(.casy(size: 12))
                        .foregroundStyle(Theme.mutedForeground.color)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                        .padding(.top, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(.top, 16)
        .onChange(of: model.settings, initial: true) { _, settings in
            // The phone's rows know a start as an hour give or take: a window the
            // AI (or a widened search) chose is put in that shape.
            if !settings.multiDay, !settings.anyTime, let window = settings.startWindow, flexOf(settings) == nil {
                let around = flexAround(window)
                model.update {
                    $0.startHour = around.startHour
                    $0.startWindow = around.startWindow
                }
            }
        }
    }

    /// The picker open: the AI's while it fills the sheet in, else the person's.
    private var shownOpen: Open? {
        switch model.fillSheet {
        case .time: .time
        case .days: .days
        case .startDay: .startDay
        case nil: model.fill == nil ? open : nil
        }
    }

    private func pickerRow(_ label: String, icon: String, id: Open, value: String) -> some View {
        Button { open = id } label: {
            CardRow(label, icon: icon, value: value, chevron: true)
                .litRow(litKey(id).map { model.lit == $0 } ?? false || justFilled(id))
        }
        .buttonStyle(.cardRow)
        .accessibilityIdentifier("plan.row.\(id)")
        .popover(
            isPresented: Binding(get: { shownOpen == id }, set: { if !$0, open == id { open = nil } }),
            // Gentag's list is tall and its row low in the sheet: over the row, where there is room.
            attachmentAnchor: .rect(.bounds), arrowEdge: id == .repeatEvery ? .bottom : .top
        ) {
            Group {
                switch id {
                case .time: TimePicker()
                case .days: DaysPicker()
                case .startDay: StartDayPicker(done: { open = nil })
                case .repeatEvery: RepeatPicker(close: { open = nil })
                case .monthBy:
                    choices([
                        (CasyStrings.planMonthByWeekday, model.repeatRule.monthBy == .weekday, {
                            model.repeatRule.monthBy = .weekday
                        }),
                        (CasyStrings.planMonthByDate, model.repeatRule.monthBy == .date, { model.repeatRule.monthBy = .date }),
                    ])
                case .clash:
                    choices([
                        (CasyStrings.planClashMeet, model.repeatClash == .meet, { model.repeatClash = .meet }),
                        (CasyStrings.planClashCancel, model.repeatClash == .cancel, { model.repeatClash = .cancel }),
                    ])
                }
            }
            .presentationCompactAdaptation(.popover)
        }
    }

    /// One of your rules has just filled it in (#299).
    private func justFilled(_ id: Open) -> Bool {
        switch id {
        case .time: !model.justFilled.isDisjoint(with: [.starts, .lasts])
        case .days: model.justFilled.contains(.days)
        default: false
        }
    }

    private func litKey(_ id: Open) -> FillKey? {
        switch id {
        case .time: .time
        case .days: .days
        case .startDay: .startDay
        case .repeatEvery, .monthBy, .clash: nil
        }
    }

    /// A small picker of list rows with a tick (rule 5), closed by a pick.
    private func choices(_ options: [(label: String, picked: Bool, pick: () -> Void)]) -> some View {
        CardList(spaced: false) {
            ForEach(options.indices, id: \.self) { i in
                PickRow(options[i].label, picked: options[i].picked) {
                    options[i].pick()
                    open = nil
                }
            }
        }
        .padding(8)
        .frame(width: 280)
    }

    private func clock(_ minutes: Int) -> String { formatClockMinutes(minutes % dayMinutes) }

    private var timeValue: String {
        if fixedStart {
            let start = Int(settings.startHour * 60)
            return CasyStrings.planFromTo(clock(start), clock(start + settings.durationMinutes))
        }
        // A starred day's free hours stand for "any time" (#243).
        let anyTime = PlanModel.shared.shownPrime.map { capitalized(primeWhen($0)) } ?? CasyStrings.planAnyTime
        let start = settings.anyTime ? anyTime : startOptions(settings).first { $0.value == startValue(settings) }?.label ?? ""
        return "\(start), \(CasyStrings.planLength(settings.durationMinutes))"
    }

    /// How often, with the Dage row's days where they say more: "Hver fredag"
    /// (weekly, one day), "Hverdage" (daily, Man-Fre), "Hver anden uge", "Hver måned".
    private var repeatValue: String {
        let rule = model.repeatRuleSearched
        let lang: Lang = CasyStrings.language == "en" ? .en : .da
        if rule.every == .day { return describeRepeat(rule, at: Native.now, lang) }
        if rule.every != .week || rule.interval > 1 { return describeRepeat(rule, lang) }
        let dows = settings.dows
        if dows.count == 1 {
            let day = weekdayLong(dows[0])
            return CasyStrings.eventsEveryWeek(CasyStrings.language == "en" ? day : day.lowercased())
        }
        if describeDays(dows) == .all { return CasyStrings.planRepeatWeekly }
        return "\(CasyStrings.planRepeatWeekly) · \(daysLabel)"
    }
    /// Those who must come, as the people choice has it: the most a week can need.
    private var coming: Int { requiredCount(model.members, model.peopleChoice) }

    private var daysLabel: String { planDays(settings.dows) }
}

/// The days a meeting may be on, as its row says them.
private func planDays(_ dows: [Int]) -> String {
    switch describeDays(dows) {
    case .list(let dows):
        dows == [5, 6] ? CasyStrings.planFriSat : dows.map { CasyStrings.planWeekdayShort($0) }.joined(separator: ", ")
    case .all: capitalized(CasyStrings.planDayList("all"))
    case .weekdays: capitalized(CasyStrings.planDayList("weekdays"))
    case .weekends: capitalized(CasyStrings.planDayList("weekends"))
    }
}

private func capitalized(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }

/// "fredag" / "Friday" for a day of week (0 is Sunday), capitalised.
private func weekdayLong(_ dow: Int) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: CasyStrings.language == "en" ? "en_GB" : "da_DK")
    formatter.timeZone = TimeZone(identifier: "UTC")
    formatter.dateFormat = "EEEE"
    // 21 June 2026 is a Sunday.
    let day = Date(timeIntervalSince1970: Double((Int64(1_782_043_200) + Int64(dow) * 86_400)))
    return capitalized(formatter.string(from: day))
}

/// The start dropdown's choices: the AI's window while there is one (-2), "any time" (-1), then the hours.
private func startOptions(_ settings: SchedulerSettings) -> [(label: String, value: Int)] {
    var options: [(label: String, value: Int)] = []
    if let window = settings.startWindow {
        options.append(
            (CasyStrings.planStartWindow(formatClockMinutes(Int(window.from)), formatClockMinutes(Int(window.to))), -2))
    }
    options.append((CasyStrings.planAnyTime, -1))
    for hour in 0..<24 { options.append((String(format: "%02d:00", hour), hour)) }
    return options
}

private func startValue(_ settings: SchedulerSettings) -> Int {
    if settings.startWindow != nil { return -2 }
    return settings.anyTime ? -1 : Int(settings.startHour)
}

/// Start and end wheels side by side; the end keeps its distance as the start moves.
private struct TimePicker: View {
    @Bindable private var model = PlanModel.shared

    private var settings: SchedulerSettings { model.shownSettings }
    private var flex: Int? { flexOf(settings) }
    private var fixedStart: Bool { !settings.anyTime && flex != nil }
    /// A window made by Kan rykkes is the hour itself on the wheel.
    private var wheel: SchedulerSettings {
        var copy = settings
        if flex != nil { copy.startWindow = nil }
        return copy
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            column(CasyStrings.planFrom) {
                Picker("", selection: Binding(get: { startValue(wheel) }, set: { pickStart($0) })) {
                    ForEach(startOptions(wheel), id: \.value) { Text($0.label).tag($0.value) }
                }
            }
            column(fixedStart ? CasyStrings.planTo : CasyStrings.planDuration) {
                Picker("", selection: Binding(get: { settings.durationMinutes }, set: { d in model.update { $0.durationMinutes = d } })) {
                    ForEach(Array(1...24).map { $0 * 30 }, id: \.self) { d in
                        Text(
                            fixedStart
                                ? formatClockMinutes((Int(settings.startHour * 60) + d) % dayMinutes)
                                : CasyStrings.planLength(d)
                        ).tag(d)
                    }
                }
            }
        }
        .padding(12)
        .frame(width: 300)
    }

    private func column<Wheel: View>(_ title: String, @ViewBuilder _ wheel: () -> Wheel) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .textCase(.uppercase)
                .font(.casy(size: 12, weight: .medium))
                .tracking(0.3)
                .foregroundStyle(Theme.mutedForeground.color)
            wheel().pickerStyle(.wheel).frame(height: 180)
        }
        .frame(maxWidth: .infinity)
    }

    /// A new hour keeps the flexibility; any other pick drops the AI's window.
    private func pickStart(_ value: Int) {
        if value == -2 { return }
        // Read before the change: inside it the settings are being written.
        let flex = flex
        model.update { s in
            if value == -1 {
                s.anyTime = true
                s.startWindow = nil
            } else {
                s.startHour = Double(value)
                s.anyTime = false
                s.startWindow = flexWindow(Double(value), flex ?? 0)
            }
        }
    }
}

/// The weekdays: quick picks, then the seven in a row.
private struct DaysPicker: View {
    @Bindable private var model = PlanModel.shared

    private var days: DayListLabel { describeDays(model.shownSettings.dows) }
    private var presets: [(label: String, dows: [Int], on: Bool)] {
        let friSat: Bool = { if case .list(let d) = days { return d == [5, 6] } else { return false } }()
        return [
            (capitalized(CasyStrings.planDayList("all")), allDows, days == .all),
            (capitalized(CasyStrings.planDayList("weekdays")), [1, 2, 3, 4, 5], days == .weekdays),
            (capitalized(CasyStrings.planDayList("weekends")), [6, 0], days == .weekends),
            (CasyStrings.planFriSat, [5, 6], friSat),
        ]
    }

    var body: some View {
        VStack(spacing: 16) {
            CardList(spaced: false) {
                ForEach(Array(presets.enumerated()), id: \.offset) { _, preset in
                    PickRow(preset.label, picked: preset.on) {
                        model.update { $0.dows = preset.dows }
                    }
                }
            }
            WeekdayChips()
        }
        .padding(8)
        .frame(width: 320)
    }
}

/// The seven days in a row, each on or off; at least one always stays on.
private struct WeekdayChips: View {
    @Bindable private var model = PlanModel.shared

    var body: some View {
        HStack(spacing: 4) {
            ForEach(allDows, id: \.self) { d in
                let on = model.shownSettings.dows.contains(d)
                Button { toggle(d) } label: {
                    Text(CasyStrings.planWeekdayShort(d))
                        .font(.casy(size: 12, weight: on ? .semibold : .medium))
                        .lineLimit(1)
                        .foregroundStyle(on ? Theme.primaryForeground.color : Theme.mutedForeground.color)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(
                            on ? Theme.primary.color : Theme.secondary.color,
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.border.color, lineWidth: 1)
        }
    }

    /// At least one day always stays on.
    private func toggle(_ d: Int) {
        let selected = model.settings.dows
        if selected.contains(d) {
            if selected.count <= 1 { return }
            model.update { $0.dows = selected.filter { $0 != d } }
        } else {
            model.update { $0.dows = selected + [d] }
        }
    }
}

/// Hvor tit (#94, Fast aftale): the usual repeats as rows, closed by a pick, and Tilpasset…
/// with two wheels for any other ("Hver 3. uge", "Hver anden måned"). The
/// wheels take the list's own place, so the picker never changes size.
private struct RepeatPicker: View {
    @Bindable private var model = PlanModel.shared
    let close: () -> Void
    @State private var custom = false

    private var lang: Lang { CasyStrings.language == "en" ? .en : .da }
    private var on: Bool { model.repeatClash != nil }
    private var presets: [RepeatRule] {
        let monthBy = model.repeatRule.monthBy
        return [RepeatRule(.day), .weekly, RepeatRule(.week, interval: 2), RepeatRule(.month, monthBy: monthBy), RepeatRule(.year)]
    }
    private var isPreset: Bool { presets.contains(model.repeatRule) }

    var body: some View {
        ZStack(alignment: .top) {
            CardList(spaced: false) {
                ForEach(presets, id: \.self) { rule in
                    PickRow(describeRepeat(rule, lang), picked: on && model.repeatRule == rule) { pick(rule) }
                }
                PickRow(CasyStrings.planRepeatCustom, picked: on && !isPreset) {
                    if !on { model.repeatClash = .meet }
                    custom = true
                }
            }
            .opacity(custom ? 0 : 1)
            .allowsHitTesting(!custom)
            .accessibilityHidden(custom)
            // Always there, shown only for Tilpasset: a picker that grows or
            // changes what it holds while open is closed by iOS.
            wheels
                .frame(maxHeight: .infinity)
                .opacity(custom ? 1 : 0)
                .allowsHitTesting(custom)
                .accessibilityHidden(!custom)
        }
        .padding(8)
        .frame(width: 300)
    }

    private func pick(_ rule: RepeatRule) {
        model.repeatRule = rule
        if model.repeatClash == nil { model.repeatClash = .meet }
        close()
    }

    /// "Hver [3] [uge]", with how it reads under the wheels.
    private var wheels: some View {
        VStack(spacing: 8) {
            HStack(spacing: 0) {
                Text(CasyStrings.planRepeatEveryWord)
                    .font(.casy(size: 17, weight: .medium))
                    .padding(.leading, 12)
                Picker("", selection: Binding(get: { model.repeatRule.interval }, set: { n in
                    model.repeatRule = RepeatRule(model.repeatRule.every, interval: n, monthBy: model.repeatRule.monthBy)
                })) {
                    ForEach(1...30, id: \.self) { Text("\($0)").tag($0) }
                }
                .accessibilityIdentifier("plan.repeat.interval")
                Picker("", selection: Binding(get: { model.repeatRule.every }, set: { unit in
                    model.repeatRule = RepeatRule(unit, interval: model.repeatRule.interval, monthBy: model.repeatRule.monthBy)
                })) {
                    ForEach(RepeatRule.Unit.allCases, id: \.self) { Text(unitName($0)).tag($0) }
                }
                .accessibilityIdentifier("plan.repeat.unit")
            }
            .pickerStyle(.wheel)
            .frame(height: 180)
            Text(describeRepeat(model.repeatRule, lang))
                .font(.casy(size: 15, weight: .semibold))
                .foregroundStyle(Theme.primary.color)
                .accessibilityIdentifier("plan.repeat.custom")
        }
        .padding(.top, 8)
    }

    private func unitName(_ unit: RepeatRule.Unit) -> String {
        let many = model.repeatRule.interval > 1
        return switch unit {
        case .day: many ? CasyStrings.planUnitDays : CasyStrings.planUnitDay
        case .week: many ? CasyStrings.planUnitWeeks : CasyStrings.planUnitWeek
        case .month: many ? CasyStrings.planUnitMonths : CasyStrings.planUnitMonth
        case .year: many ? CasyStrings.planUnitYears : CasyStrings.planUnitYear
        }
    }
}

private struct StartDayPicker: View {
    @Bindable private var model = PlanModel.shared
    let done: () -> Void

    var body: some View {
        CardList(spaced: false) {
            PickRow(CasyStrings.planAnyDay, picked: model.shownSettings.startDow == nil) { choose(nil) }
            ForEach(allDows, id: \.self) { d in
                PickRow(weekdayLong(d), picked: model.shownSettings.startDow == d) { choose(d) }
            }
        }
        .padding(8)
        .frame(width: 280)
    }

    private func choose(_ d: Int?) {
        model.update { $0.startDow = d }
        done()
    }
}

// MARK: - Pieces

/// Aftale | Tur / ferie: two equal halves in a track (`KindChoice` with `fill`).
/// A tab's small calendar: three weeks of seven days, the planned days lit in
/// orange. Picked, they light one after another in the order they're read
/// (down the weeks for Fast aftale, along the days for a trip).
private struct KindGlyph: View {
    let kind: PlanKind
    let on: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let cell: CGFloat = 5
    private static let gap: CGFloat = 2

    /// The lit days as (week, day), in the order they light.
    private var days: [(Int, Int)] {
        switch kind {
        case .meeting: [(1, 4)]
        case .repeating: [(0, 4), (1, 4), (2, 4)]
        case .trip: [(1, 3), (1, 4), (1, 5), (1, 6)]
        }
    }

    var body: some View {
        VStack(spacing: Self.gap) {
            ForEach(0..<3, id: \.self) { week in
                HStack(spacing: Self.gap) {
                    ForEach(0..<7, id: \.self) { day in
                        let order = days.firstIndex { $0 == (week, day) }
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                            .fill(
                                order == nil
                                    ? Theme.mutedForeground.color.opacity(0.18)
                                    : on ? Theme.primary.color : Theme.mutedForeground.color.opacity(0.6))
                            .frame(width: Self.cell, height: Self.cell)
                            .scaleEffect(order != nil && on ? 1.12 : 1)
                            // Each lit day in turn as the tab is picked.
                            .animation(
                                reduceMotion
                                    ? nil
                                    : .spring(response: 0.3, dampingFraction: 0.55)
                                        .delay(on ? 0.08 * Double(order ?? 0) : 0),
                                value: on)
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// What is planned: a meeting, a recurring one (#94) or a trip.
private enum PlanKind: CaseIterable { case meeting, repeating, trip }

/// Aftale | Fast aftale | Tur / ferie: three equal parts in a track, each
/// with a small calendar showing what it plans (`KindGlyph`): one day, the
/// same day week after week, days in a row.
private struct KindChoice: View {
    let kind: PlanKind
    let onChange: (PlanKind) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(PlanKind.allCases, id: \.self) { value in
                Button { onChange(value) } label: {
                    VStack(spacing: 6) {
                        KindGlyph(kind: value, on: kind == value)
                        Text(label(value))
                            .font(.casy(size: 15, weight: .bold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .padding(.horizontal, 4)
                    }
                    .foregroundStyle(kind == value ? Theme.foreground.color : Theme.mutedForeground.color)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background {
                            if kind == value {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Theme.card.color)
                                    .shadow(color: .black.opacity(0.05), radius: 1, y: 1)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(kind == value ? .isSelected : [])
                .accessibilityIdentifier(id(value))
            }
        }
        .padding(4)
        .frame(height: 72)
        .background(Theme.secondary.color.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.border.color, lineWidth: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(CasyStrings.planKind)
    }

    private func label(_ kind: PlanKind) -> String {
        switch kind {
        case .meeting: CasyStrings.planMeeting
        case .repeating: CasyStrings.planKindRepeating
        case .trip: CasyStrings.planTrip
        }
    }

    private func id(_ kind: PlanKind) -> String {
        switch kind {
        case .meeting: "plan.kind.meeting"
        case .repeating: "plan.kind.repeating"
        case .trip: "plan.kind.trip"
        }
    }
}

/// A value stepped with minus and plus at the end of a row: orange buttons
/// and the value muted between them (`Stepper inRow`).
private struct PlanStepper: View {
    /// A button the AI is pressing as it fills the sheet in: -1 minus, 1 plus.
    var pressed = 0
    let value: Int
    let values: [Int]
    let format: (Int) -> String
    let less: String
    let more: String
    let onChange: (Int) -> Void

    private var index: Int? { values.firstIndex(of: value) }

    var body: some View {
        HStack(spacing: 0) {
            button("minus", less, enabled: (index ?? 0) > 0, step: -1, pressed: pressed == -1)
            Text(format(value))
                .font(.casy(size: 14))
                .foregroundStyle(Theme.mutedForeground.color)
                .frame(minWidth: 48)
                .lineLimit(1)
                .fixedSize()
            button("plus", more, enabled: index.map { $0 < values.count - 1 } ?? false, step: 1, pressed: pressed == 1)
        }
        .frame(height: 36)
    }

    private func button(_ icon: String, _ label: String, enabled: Bool, step: Int, pressed: Bool) -> some View {
        Button {
            if let index, values.indices.contains(index + step) { onChange(values[index + step]) }
        } label: {
            LucideIcon(icon, size: 16)
                .foregroundStyle(Theme.primary.color)
                .frame(width: 40, height: 36)
                .background(Theme.primary.color.opacity(pressed ? 0.15 : 0), in: Capsule())
                .scaleEffect(pressed ? 1.1 : 1)
                .animation(.easeOut(duration: 0.15), value: pressed)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.3)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}

// MARK: - The months

/// When, in the Planlæg sheet (#173): the twelve months searched, all in view
/// as two rows of six. A tap picks a month, a tap on another stretches the
/// period to it, a tap on either end takes that month off.
struct PlanMonths: View {
    /// The months for something else than the plan (a genvej's Hvornår, #259).
    var value: Binding<Period?>?
    @Bindable private var model = PlanModel.shared
    @State private var now = Native.now

    init(value: Binding<Period?>? = nil) { self.value = value }

    private var lang: Lang { CasyStrings.language == "en" ? .en : .da }
    private var period: Period? { value?.wrappedValue ?? (value == nil ? model.shownSettings.period : nil) }

    private func set(_ change: (Period?) -> Period?) {
        if let value { value.wrappedValue = change(value.wrappedValue) } else { model.update { $0.period = change($0.period) } }
    }
    private var months: [String] {
        let first = startOfMonth(now, appTimeZone)
        return (0..<12).map { isoString(startOfMonth(first, appTimeZone, $0)) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(CasyStrings.planMonths)
                    .textCase(.uppercase)
                    .font(.casy(size: 12, weight: .medium))
                    .tracking(0.3)
                    .foregroundStyle(Theme.mutedForeground.color)
                    .padding(.horizontal, 4)
                Spacer()
                Button { set { _ in nil } } label: {
                    Text(CasyStrings.planAllMonths)
                        .font(.casy(size: 13, weight: .semibold))
                        .foregroundStyle(period == nil ? Theme.primary.color : Theme.mutedForeground.color)
                        .padding(.horizontal, 4)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(period == nil ? .isSelected : [])
            }
            .padding(.bottom, 6)
            let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 6)
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(Array(months.enumerated()), id: \.element) { i, month in
                    monthButton(month, index: i)
                }
            }
            .padding(6)
            .background(Theme.card.color, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.border.color, lineWidth: 1) }
            .litRing(value == nil && model.lit == .months, radius: 16)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(CasyStrings.planMonths)
            if let period {
                Text(
                    period.days == true
                        ? CasyStrings.planPeriodDaysHint(
                            periodText(period, lang, Self.words, now: now))
                        : CasyStrings.planPeriodHint
                )
                .font(.casy(size: 12))
                .foregroundStyle(Theme.mutedForeground.color)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
                .padding(.top, 6)
            }
        }
        .padding(.top, value == nil ? 16 : 0)
    }

    private static let words = PeriodWords(
        any: "", one: { $0 }, range: { "\($0) - \($1)" }, day: { $0 }, until: { $0 })

    private func inPeriod(_ month: String) -> Bool {
        guard let period else { return false }
        let m = parseInstant(month) ?? 0
        let from = parseInstant(period.from) ?? 0
        let to = parseInstant(period.to) ?? 0
        if period.days == true { return startOfMonth(from, appTimeZone) <= m && m <= to }
        return m >= from && m <= to
    }

    private func isEnd(_ month: String) -> Bool {
        guard let period, period.days != true else { return false }
        return month == period.from || month == period.to
    }

    private func monthButton(_ month: String, index: Int) -> some View {
        let ms = parseInstant(month) ?? 0
        let on = period == nil || inPeriod(month)
        let end = isEnd(month)
        let local = localDate(ms, appTimeZone)
        let name = capitalized(monthShortName(ms, lang).replacingOccurrences(of: ".", with: ""))
        return Button {
            set { pickPeriodMonth($0, month, appTimeZone) }
        } label: {
            VStack(spacing: 0) {
                Text(name).font(.casy(size: 15, weight: .semibold))
                // The year where it changes, so January reads as next year's.
                if local.month == 0, index > 0 {
                    Text(String(local.year)).font(.casy(size: 10, weight: .medium)).opacity(0.7)
                }
            }
            .foregroundStyle(end ? Color.white : Theme.foreground.color)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(
                end ? Theme.cta.color : on ? Theme.primary.color.opacity(0.15) : Color.clear,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(capitalized(monthName(ms, lang))) \(local.year)")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("plan.month.\(index)")
    }
}

// MARK: - The name, and the AI

/// The name field (#173), which is also where the AI is asked: for someone
/// the AI is on for, its right end holds a microphone while it is empty and
/// ✨ once something is written or said; ✨ (or return) sends it as it stands.
/// Without the AI it is the plain name field, as long as a title may be.
private struct PlanNameField: View {
    let onAsk: () -> Void
    @FocusState private var focused: Bool
    @Bindable private var model = PlanModel.shared
    @State private var speech = SpeechInput()
    /// What was typed before the microphone went on; speech is added after it.
    @State private var before = ""
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 48
    @State private var fieldFrame: CGRect = .zero
    @State private var fieldWidth: CGFloat = 0

    private var written: Bool { !model.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var lit: Bool { focused || model.composing || speech.listening || model.lit == .name }
    private var limit: Int { model.aiOn ? PlanModel.maxDescription : PlanModel.maxName }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(CasyStrings.planName)
                .textCase(.uppercase)
                .font(.casy(size: 12, weight: .medium))
                .tracking(0.3)
                .foregroundStyle(Theme.mutedForeground.color)
                .padding(.horizontal, 4)
                .accessibilityHidden(true)
            HStack(spacing: 0) {
                TextField(
                    "",
                    text: Binding(get: { model.shownName }, set: { model.name = String($0.prefix(limit)) }),
                    prompt: Text(speech.listening ? CasyStrings.listening : CasyStrings.planNamePlaceholder)
                        .foregroundStyle(Theme.mutedForeground.color)
                )
                .font(.casy(size: 17))
                .foregroundStyle(Theme.foreground.color)
                .textFieldStyle(.plain)
                .focused($focused)
                .allowsHitTesting(false)
                // Fixed while typing (a key that changes reloads the keyboard).
                .submitLabel(model.aiOn ? .go : .done)
                // Nothing written: return just puts the keyboard away.
                .onSubmit { if model.aiOn && written { ask() } else { focused = false } }
                .disabled(model.isFilling)
                .accessibilityLabel(CasyStrings.planName)
                .accessibilityIdentifier("plan.name")
                // While the bar is out, its own icon is the one seen (this one's
                // own way in slipped past the hiding).
                if model.aiOn {
                    if model.composing { Color.clear.frame(width: 44, height: 44).padding(.trailing, 6) } else { aiButton.padding(.trailing, 6) }
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, model.aiOn ? 0 : 14)
            .frame(minHeight: height)
            .background(Theme.card.color, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(lit ? Theme.primary.color : Theme.border.color, lineWidth: 1)
            }
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Theme.primary.color.opacity(lit ? 0.2 : 0))
                    .padding(-2)
            }
            .contentShape(Rectangle())
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { fieldFrame = $0 }
            // Its own width too: the sheet is drawn a little smaller than it is
            // laid out, and the bar on the keyboard is drawn to match.
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { fieldWidth = $0 }
            // Written in the bar on the keyboard (PlanComposer): this field itself
            // goes down onto the keyboard and back, so the sheet stays still.
            .opacity(model.composing ? 0 : 1)
            .onTapGesture { if !model.isFilling { PlanComposer.shared.open(
                        from: fieldFrame, scale: fieldWidth > 0 ? fieldFrame.width / fieldWidth : 1, ask: ask) } }
            if let failure = speech.failure {
                Text(failure).font(.casy(size: 12)).foregroundStyle(Theme.red700.color).padding(.horizontal, 4)
            }
            if let failure = model.aiFailure {
                Text(failure).font(.casy(size: 12)).foregroundStyle(Theme.red700.color).padding(.horizontal, 4)
            }
        }
        .onAppear {
            speech.onHeard = { heard in
                model.name = String((before.isEmpty ? heard : "\(before) \(heard)").prefix(limit))
            }
        }
        .onDisappear {
            // Let go of: it holds this view's state, which holds the microphone (#328).
            speech.onHeard = nil
            Task { await speech.stop() }
        }
    }

    /// A spinner while the AI thinks, ✨ once something is written, else the microphone.
    @ViewBuilder private var aiButton: some View {
        Group {
            if model.aiPending {
                ProgressView()
                    .tint(Theme.primary.color)
                    .frame(width: 36, height: 36)
                    .background(Theme.primary.color.opacity(0.1), in: Circle())
                    .accessibilityLabel(CasyStrings.aiThinking)
            } else if written {
                Button(action: ask) {
                    LucideIcon("sparkles", size: 20)
                        .foregroundStyle(Theme.primary.color)
                        .frame(width: 36, height: 36)
                        .background(Theme.primary.color.opacity(0.1), in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(CasyStrings.aiStart)
                .accessibilityIdentifier("plan.ai")
            } else {
                Button {
                    Task {
                        if !speech.listening { before = model.name.trimmingCharacters(in: .whitespacesAndNewlines) }
                        await speech.toggle()
                    }
                } label: {
                    Group {
                        if speech.listening {
                            SoundWave(listening: true).scaleEffect(0.75).foregroundStyle(Color.white)
                        } else {
                            LucideIcon("mic", size: 20).foregroundStyle(Theme.primary.color)
                        }
                    }
                    .frame(width: 36, height: 36)
                    .background(speech.listening ? Theme.red600.color : Color.clear, in: Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(speech.listening ? CasyStrings.stopSpeaking : CasyStrings.speak)
                .accessibilityIdentifier("plan.mic")
            }
        }
        .transition(.scale(scale: 0.4).combined(with: .opacity))
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: written)
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: model.aiPending)
    }

    private func ask() {
        Task { await speech.stop() }
        focused = false
        if written, !model.aiPending { onAsk() }
    }
}

/// What the AI needs to know before it fills in the sheet (#173): its
/// questions as one short sheet of tap answers. Answering the last one closes
/// it, and Færdig does too, the rest left as the AI guessed.
private struct PlanQuestionsSheet: View {
    let done: () -> Void
    private let model = PlanModel.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(model.questions.enumerated()), id: \.offset) { qi, entry in
                        CardList(entry.question.question, spaced: qi > 0) {
                            ForEach(Array(entry.question.options.enumerated()), id: \.offset) { oi, option in
                                PickRow(option.label, picked: entry.picked == oi) { pick(qi, oi) }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
            .accessibilityIdentifier("plan.questions")
            .casySheetBar(CasyStrings.aiQuickQuestion, close: CasyStrings.planQuestionsDone, action: done)
        }
        .presentationDetents([.medium, .large])
    }

    /// The last one answered: a moment to see its tick, then on to the filling in.
    private func pick(_ question: Int, _ option: Int) {
        let wasOpen = model.questions[question].picked == nil
        let open = model.questions.filter { $0.picked == nil }.count
        model.answer(question, option)
        if wasOpen, open == 1 {
            Task {
                try? await Task.sleep(for: .milliseconds(300))
                done()
            }
        }
    }
}

extension View {
    /// A row's light while the AI fills it in (#173): soft orange while it is
    /// the one, fading out as the next one takes over.
    func litRow(_ on: Bool) -> some View {
        background(Theme.primary.color.opacity(on ? 0.15 : 0))
            .animation(.easeOut(duration: on ? 0.15 : 0.7), value: on)
    }

    /// The same light as a ring, for a box with a background of its own.
    func litRing(_ on: Bool, radius: CGFloat) -> some View {
        overlay {
            RoundedRectangle(cornerRadius: radius + 2, style: .continuous)
                .strokeBorder(Theme.primary.color.opacity(on ? 0.5 : 0), lineWidth: 2)
                .padding(-2)
                .allowsHitTesting(false)
        }
        .animation(.easeOut(duration: on ? 0.15 : 0.7), value: on)
    }
}
