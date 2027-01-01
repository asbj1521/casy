import CasyCore
import CasyUI
import SwiftUI

/// One entry changed by hand before it is saved (#348): its name, its time, how
/// it repeats and where it goes; in a calendar on the phone also its place and
/// a reminder, in the app its category and priority (#283). Every change takes
/// effect at once: Færdig.
struct TellEntrySheet: View {
    @Binding var draft: TellDraft
    let accounts: [PhoneCalendars.Account]
    @Environment(\.dismiss) private var dismiss
    @State private var choosingTarget = false
    /// Its name as it was: an empty one is no name.
    @State private var named = ""

    private var lang: Lang { CasyStrings.language == "en" ? .en : .da }
    private var entry: CasyEntry { draft.entry }
    private var start: Int64 { parseInstant(entry.start) ?? Native.now }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    CasyField(CasyStrings.tellName, text: $draft.entry.label)
                        .accessibilityIdentifier("tell.entry.name")
                    time
                    if draft.place.target != .app { more }
                    if !accounts.isEmpty {
                        CardList {
                            Button {
                                choosingTarget = true
                            } label: {
                                CardRow(
                                    CasyStrings.tellSaveIn, value: draft.place.target?.name ?? CasyStrings.tellChoose,
                                    chevron: true)
                            }
                            .buttonStyle(.cardRow)
                            .accessibilityIdentifier("tell.entry.saveIn")
                        }
                    }
                    if draft.place.target == .app { tags }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
            .scrollDismissesKeyboard(.interactively)
            .casySheetBar(named, close: CasyStrings.done) { dismiss() }
        }
        .nativeSheetLook(NativePreferences.shared)
        // Below full height, so iOS 26 draws it in glass, as the app's sheets.
        .presentationDetents([.fraction(0.85)])
        .accessibilityIdentifier("tell.entry")
        .sheet(isPresented: $choosingTarget) {
            TellTargetSheet(target: draft.place.target, accounts: accounts) { draft.pick($0) }
        }
        .onAppear { named = entry.label }
        .onDisappear {
            let label = entry.label.trimmingCharacters(in: .whitespacesAndNewlines)
            draft.entry.label = label.isEmpty ? named : String(label.prefix(60))
        }
    }

    // MARK: When

    private var time: some View {
        CardList {
            CardRow(CasyStrings.tellAllDay) {
                EmptyView()
            } trailing: {
                Toggle(
                    CasyStrings.tellAllDay,
                    isOn: Binding(get: { entry.allDay }, set: { draft.entry.setAllDay($0) })
                )
                .labelsHidden()
                .tint(Theme.primary.color)
                .accessibilityIdentifier("tell.entry.allDay")
            }
            .accessibilityElement(children: .contain)
            picker(CasyStrings.tellStarts, id: "start", clock: !entry.allDay, start, from: startOfDay(Native.now, appTimeZone)) {
                draft.entry.setStart($0)
            }
            picker(CasyStrings.tellEnds, id: "end", clock: !entry.allDay, entry.lastMoment, from: startOfDay(start, appTimeZone)) {
                draft.entry.setEnd($0)
            }
            menu(CasyStrings.tellRepeat, id: "repeat", repeats, picked: entry.repeat) { rule in
                draft.entry.repeat = rule
                if rule == nil { draft.entry.repeatUntil = nil }
            } name: {
                $0.map { describeRepeat($0, at: start, lang) } ?? CasyStrings.tellNever
            }
            if entry.repeat != nil {
                menu(CasyStrings.tellRepeatEnds, id: "ends", [false, true], picked: entry.repeatUntil != nil) { ends in
                    // A month on, to have something to change.
                    draft.entry.repeatUntil = ends ? dayKey(addDays(start, 28, appTimeZone), appTimeZone) : nil
                } name: {
                    $0 ? CasyStrings.tellRepeatUntil : CasyStrings.tellNever
                }
            }
            if let until = entry.repeatUntil {
                picker(
                    CasyStrings.tellRepeatUntil, id: "until", clock: false,
                    parseInstant(until + "T12:00:00.000Z") ?? start, from: startOfDay(start, appTimeZone)
                ) {
                    draft.entry.repeatUntil = dayKey($0, appTimeZone)
                }
            }
        }
    }

    /// The usual ones, said as they fall from its first day, and the one it has if it is another.
    private var repeats: [RepeatRule?] {
        let usual = [
            RepeatRule(.day), RepeatRule(.day, days: [1, 2, 3, 4, 5]), .weekly, RepeatRule(.week, interval: 2),
            RepeatRule(.month), RepeatRule(.month, monthBy: .date), RepeatRule(.year),
        ].filter { $0.days?.contains(dayOfWeek(start, appTimeZone)) ?? true }
        let own = entry.repeat.flatMap { usual.contains($0) ? nil : $0 }
        return [nil] + usual.map { $0 } + (own.map { [$0] } ?? [])
    }

    private func picker(
        _ label: String, id: String, clock: Bool, _ ms: Int64, from: Int64, set: @escaping (Int64) -> Void
    ) -> some View {
        CardRow(label) {
            EmptyView()
        } trailing: {
            DatePicker(
                label,
                selection: Binding(
                    get: { Date(timeIntervalSince1970: Double(ms) / 1000) },
                    set: { set(Int64(($0.timeIntervalSince1970 * 1000).rounded())) }),
                in: Date(timeIntervalSince1970: Double(min(from, ms)) / 1000)...,
                displayedComponents: clock ? [.date, .hourAndMinute] : .date
            )
            .labelsHidden()
            .tint(Theme.primary.color)
            .environment(\.timeZone, TimeZone(identifier: appTimeZone) ?? .current)
            .environment(\.locale, Locale(identifier: lang == .da ? "da_DK" : "en_GB"))
            .accessibilityIdentifier("tell.entry.\(id)")
        }
        .accessibilityElement(children: .contain)
    }

    /// A row whose choices grow out of its value (design rule 1).
    private func menu<Value: Hashable>(
        _ label: String, id: String, _ values: [Value], picked: Value, pick: @escaping (Value) -> Void,
        name: @escaping (Value) -> String
    ) -> some View {
        CardRow(label) {
            EmptyView()
        } trailing: {
            Menu {
                Picker(label, selection: Binding(get: { picked }, set: pick)) {
                    ForEach(values, id: \.self) { Text(name($0)).tag($0) }
                }
                .pickerStyle(.inline)
            } label: {
                HStack(spacing: 4) {
                    Text(name(picked)).font(.casy(size: 15)).lineLimit(1)
                    LucideIcon("chevron-down", size: 14)
                }
                .foregroundStyle(Theme.mutedForeground.color)
                // The row's own height, all of it to press (design rule 10).
                .frame(minHeight: 32)
                .contentShape(Rectangle().inset(by: -10))
            }
            .accessibilityLabel(label)
            .accessibilityValue(name(picked))
            .accessibilityIdentifier("tell.entry.\(id)")
        }
        .accessibilityElement(children: .contain)
    }

    // MARK: Only in a real calendar

    private var more: some View {
        VStack(spacing: 0) {
            CasyField(
                CasyStrings.eventPlace,
                text: Binding(get: { entry.place ?? "" }, set: { draft.entry.place = $0.isEmpty ? nil : $0 })
            )
            .padding(.top, 24)
            .accessibilityIdentifier("tell.entry.place")
            CardList {
                menu(CasyStrings.tellReminder, id: "reminder", reminders, picked: entry.reminder) {
                    draft.entry.reminder = $0
                } name: {
                    $0.map { reminderWords($0, lang) } ?? CasyStrings.tellNoReminder
                }
            }
        }
    }

    private var reminders: [Int?] {
        let usual = [0, 10, 30, 60, 120, 1440, 10_080]
        let own = entry.reminder.flatMap { usual.contains($0) ? nil : $0 }
        return [nil] + (usual + (own.map { [$0] } ?? [])).sorted().map { $0 }
    }

    // MARK: Only in the app

    private var tags: some View {
        VStack(spacing: 0) {
            CardList(CasyStrings.tellCategory) {
                ForEach(["work", "school", "personal", "other"], id: \.self) { purpose in
                    PickRow(CasyStrings.category(purpose), picked: entry.purpose == purpose) {
                        draft.entry.purpose = purpose
                    }
                }
                PickRow(CasyStrings.calendarsNoCategory, picked: entry.purpose == nil) {
                    draft.entry.purpose = nil
                }
            }
            CardList(CasyStrings.tellPriority, footnote: CasyStrings.priorityLevelsHelp) {
                ForEach(["skip", "normal", "never"], id: \.self) { level in
                    PickRow(CasyStrings.priorityLevel(level), picked: entry.effectivePriority == level) {
                        draft.entry.priority = level
                    }
                }
            }
        }
    }
}
