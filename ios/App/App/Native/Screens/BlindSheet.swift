import CasyAPI
import CasyCore
import CasyUI
import SwiftUI

/// Blind date's one question (#311), opened from its day, the pill or its notification: the day
/// as a leaf, whether it should become something, and that nobody sees who answered, or what.
/// Answered, the leaf turns to the group's picture and says the same whatever the answer was;
/// until it is settled, Ret svar turns it back.
struct BlindSheet: View {
    let preferences: NativePreferences
    /// As it was when the sheet opened: kept should it be settled meanwhile.
    let blind: BlindDate
    let onDone: () -> Void

    @Environment(\.fitSheet) private var fitSheet
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var turned: Bool
    /// The answer on its way.
    @State private var sending: Bool?
    @State private var failure: String?
    @State private var bar: CGFloat = 0
    @State private var content: CGFloat = 0

    init(preferences: NativePreferences, blind: BlindDate, onDone: @escaping () -> Void) {
        self.preferences = preferences
        self.blind = blind
        self.onDone = onDone
        _turned = State(initialValue: blind.answered == true)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    TurningLeaf(angle: turned ? 180 : 0) {
                        BlindLeaf(start: blind.starts)
                    } back: {
                        BlindPicture(url: blind.group.pictureUrl.flatMap(URL.init(string:)))
                    }
                    .padding(.top, 8)
                    if turned { kept.transition(.opacity) } else { question.transition(.opacity) }
                    if let failure { Notice(failure, tone: .error).padding(.top, 14) }
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 16)
                .padding(.bottom, 20)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { content = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { bar = $0 }
            .onChange(of: bar + content, initial: true) { _, height in
                if bar > 0, content > 0 { fitSheet(height) }
            }
            .accessibilityIdentifier("blind.screen")
            .casySheetBar(CasyStrings.blindTitle, close: turned ? CasyStrings.done : CasyStrings.close, action: onDone)
        }
        .nativeSheetLook(preferences)
    }

    private var question: some View {
        let people = blind.people ?? []
        let count = countWord(people.count, blindLang)
        let who = blind.everyone == true ? CasyStrings.blindAllCan(count) : CasyStrings.blindSomeCan(capitalize(count))
        return VStack(spacing: 0) {
            Text(CasyStrings.blindFound)
                .font(.casy(size: 15, weight: .semibold))
                .foregroundStyle(Theme.primary.color)
                .padding(.top, 20)
            BlindHeading(CasyStrings.blindHeading).padding(.top, 4)
            BlindLine("\(CasyStrings.blindWhen(blind.group.name, blind.hour)) \(who)").padding(.top, 6)
            VStack(spacing: 10) {
                BlindFaces(people: people)
                BlindLine(CasyStrings.blindSecret, size: 14)
            }
            .padding(.top, 16)
            VStack(spacing: 10) {
                answer(true, CasyStrings.blindYes, seen: CasyStrings.blindYesSeen)
                answer(false, CasyStrings.blindNo, seen: CasyStrings.blindNoSeen)
            }
            .padding(.top, 22)
            .disabled(sending != nil)
        }
    }

    /// What you say, and right under it who will ever see it.
    private func answer(_ yes: Bool, _ words: String, seen: String) -> some View {
        FlowButton(kind: yes ? .main : .quiet, busy: sending == yes, action: { send(yes) }) {
            VStack(spacing: 2) {
                Text(words)
                HStack(spacing: 5) {
                    LucideIcon("eye-off", size: 14)
                    Text(seen)
                }
                .font(.casy(size: 13))
                .foregroundStyle(Theme.mutedForeground.color)
            }
            .padding(.vertical, 12)
        }
        .accessibilityIdentifier(yes ? "blind.yes" : "blind.no")
    }

    /// The same for a yes and a no, so a look over the shoulder tells nothing.
    private var kept: some View {
        VStack(spacing: 0) {
            BlindHeading(CasyStrings.blindKept).padding(.top, 20)
            BlindLine(CasyStrings.blindKeptBody(blind.group.name, blind.dayWords)).padding(.top, 6)
            FlowButton(kind: .quiet, action: { turn(false) }) { Text(CasyStrings.blindChange) }
                .accessibilityIdentifier("blind.change")
                .padding(.top, 22)
            BlindNote(CasyStrings.blindSame)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("blind.kept")
    }

    private func send(_ yes: Bool) {
        sending = yes
        failure = nil
        Task {
            defer { sending = nil }
            do {
                try await BlindModel.shared.answer(blind.id, yes: yes)
                turn(true)
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    private func turn(_ over: Bool) {
        withAnimation(reduceMotion ? nil : .timingCurve(0.45, 0.05, 0.3, 1, duration: 0.6)) { turned = over }
    }
}

/// "Er du med fredag?" (#311), pushed in Mine aftaler: a blind date that is on without you, with
/// how many are, and who they are once you are too. A yes makes it an event of yours, shown here.
struct BlindJoinScreen: View {
    let blindId: String
    let leave: (LeavingProfile) -> Void

    @Environment(\.closeSheet) private var closeSheet
    @Environment(\.dismiss) private var dismiss
    @State private var sending: Bool?
    @State private var failure: String?

    var body: some View {
        if let event = EventsModel.shared.events?.first(where: { $0.blind?.id == blindId && $0.status == .scheduled }) {
            DatedScreen(eventId: event.id, leave: leave)
        } else if let blind = BlindModel.shared.date(blindId) {
            content(blind)
        } else {
            // A no, or it is off again: back to the list.
            Color.clear.task { dismiss() }
        }
    }

    private func content(_ blind: BlindDate) -> some View {
        let going = blind.going ?? 0
        return ScrollView {
            VStack(spacing: 0) {
                BlindLeaf(start: blind.starts).padding(.top, 8)
                BlindHeading(CasyStrings.blindHappening(capitalize(blind.dayWords))).padding(.top, 20)
                BlindLine(CasyStrings.blindJoinBody(blind.hour, capitalize(countWord(going, blindLang)))).padding(.top, 6)
                HStack(spacing: 10) {
                    ForEach(0..<min(going, BlindFaces.most), id: \.self) { _ in
                        LucideIcon("user", size: 22)
                            .foregroundStyle(Theme.mutedForeground.color)
                            .frame(width: 44, height: 44)
                            .background(Theme.secondary.color, in: Circle())
                    }
                }
                .accessibilityHidden(true)
                .padding(.top, 16)
                if let failure { Notice(failure, tone: .error).padding(.top, 14) }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .accessibilityIdentifier("blindJoin.screen")
        .casyPushedBar(blind.group.name, close: CasyStrings.close, action: closeSheet)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 10) {
                FlowButton(busy: sending == true, action: { send(true) }) { Text(CasyStrings.blindJoinYes) }
                    .accessibilityIdentifier("blindJoin.yes")
                FlowButton(kind: .quiet, busy: sending == false, action: { send(false) }) { Text(CasyStrings.blindNo) }
                    .accessibilityIdentifier("blindJoin.no")
                BlindNote(CasyStrings.blindJoinSeen).padding(.top, -6)
            }
            .disabled(sending != nil)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
    }

    private func send(_ yes: Bool) {
        sending = yes
        failure = nil
        Task {
            defer { sending = nil }
            do { try await BlindModel.shared.join(blindId, yes: yes) } catch { failure = error.localizedDescription }
        }
    }
}

/// What you will do, or where (#311): one line, which anyone on a blind date may write.
struct BlindEdit: View {
    enum What: String, Identifiable {
        case what, place
        var id: String { rawValue }
    }

    let event: SuggestedEvent
    let editing: What

    @Environment(\.dismiss) private var dismiss
    @State private var words: String
    @State private var saving = false
    @State private var failure: String?
    @State private var contentHeight: CGFloat = 80

    init(event: SuggestedEvent, editing: What) {
        self.event = event
        self.editing = editing
        _words = State(initialValue: (editing == .what ? event.blindTitle : event.place) ?? "")
    }

    /// The longest the server keeps (`MAX_EVENT_TITLE_LENGTH`, `MAX_PLACE_LENGTH`).
    private var most: Int { editing == .what ? 60 : 100 }

    var body: some View {
        let title = editing == .what ? CasyStrings.blindWhat : CasyStrings.blindWhere
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    CasyField(nil, text: $words, accessibilityLabel: title, autofocus: true)
                        .onChange(of: words) { _, now in
                            if now.count > most { words = String(now.prefix(most)) }
                        }
                        .accessibilityIdentifier("blindEdit.field")
                    if let failure { Notice(failure, tone: .error).padding(.top, 12) }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .accessibilityIdentifier("blindEdit.screen")
            .casySheetBar(title, close: CasyStrings.cancel, disabled: saving) { dismiss() }
            .safeAreaInset(edge: .bottom) {
                FlowButton(busy: saving, action: save) { Text(CasyStrings.save) }
                    .accessibilityIdentifier("blindEdit.save")
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
        }
        .sheetFits(contentHeight)
        .interactiveDismissDisabled(saving)
    }

    private func save() {
        saving = true
        failure = nil
        let written = words.trimmingCharacters(in: .whitespacesAndNewlines)
        // The other one goes as it is: the server keeps what it is given.
        let title = editing == .what ? written : event.blindTitle ?? ""
        let place = editing == .place ? written : event.place ?? ""
        Task {
            defer { saving = false }
            do {
                try await EventsModel.shared.change(CasyStrings.blindEditFailed) {
                    try await $0.editBlindEvent(event.id, title: title, place: place, note: event.note ?? "")
                }
                dismiss()
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}

extension SuggestedEvent {
    /// What somebody wrote they will do; nil until then.
    var blindTitle: String? { blind?.named == true ? title : nil }
}

// MARK: - Its pieces

/// A day as a leaf of a tear-off calendar: "FRE", 8, "januar".
struct BlindLeaf: View {
    let start: Int64
    static let size = CGSize(width: 132, height: 148)
    static let shape = RoundedRectangle(cornerRadius: 30, style: .continuous)

    var body: some View {
        VStack(spacing: 0) {
            Text(weekdayShortName(start, blindLang).replacingOccurrences(of: ".", with: "").uppercased())
                .font(.system(size: 17, weight: .bold))
                .tracking(1)
                .foregroundStyle(Theme.primary.color)
            Text(verbatim: "\(localDate(start, appTimeZone).day)")
                .font(.system(size: 70, weight: .semibold))
                .tracking(-2)
                .foregroundStyle(Theme.foreground.color)
                .padding(.vertical, -6)
            Text(monthName(start, blindLang))
                .font(.system(size: 15))
                .foregroundStyle(Theme.mutedForeground.color)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Theme.card.color, in: Self.shape)
        .overlay(Self.shape.strokeBorder(Theme.border.color))
        .shadow(color: .black.opacity(0.12), radius: 12, y: 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(formatLongDate(isoString(start), blindLang))
    }
}

/// The leaf's other side: the group's picture, or the app's own logo when it has none.
private struct BlindPicture: View {
    let url: URL?

    var body: some View {
        Group {
            if let url {
                RemoteImage(url: url) { logo }.scaledToFill()
            } else {
                logo
            }
        }
        .frame(width: BlindLeaf.size.width, height: BlindLeaf.size.height)
        .clipShape(BlindLeaf.shape)
        .shadow(color: .black.opacity(0.18), radius: 12, y: 8)
        .accessibilityHidden(true)
    }

    private var logo: some View {
        ZStack {
            // The icon's own orange.
            Color(red: 1, green: 77 / 255, blue: 0)
            WelcomeLogo().foregroundStyle(.white).frame(width: 103, height: 104)
        }
    }
}

/// A leaf with two sides, at an angle of its turn.
private struct TurningLeaf<Front: View, Back: View>: View, Animatable {
    var angle: Double
    @ViewBuilder let front: Front
    @ViewBuilder let back: Back

    nonisolated var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    var body: some View {
        ZStack {
            front.opacity(angle < 90 ? 1 : 0).accessibilityHidden(angle >= 90)
            back.rotation3DEffect(.degrees(180), axis: (0, 1, 0)).opacity(angle < 90 ? 0 : 1)
        }
        .rotation3DEffect(.degrees(angle), axis: (0, 1, 0), perspective: 0.2)
    }
}

/// Everyone asked, the same closed eye on each: nobody's answer shows, nor whether there is one.
private struct BlindFaces: View {
    let people: [BlindDate.Person]
    /// As many as fit beside each other on the smallest iPhone.
    static let most = 6

    var body: some View {
        let shown = people.count > Self.most ? Array(people.prefix(Self.most - 1)) : people
        HStack(spacing: 12) {
            ForEach(Array(shown.enumerated()), id: \.element.profileId) { i, person in
                closed {
                    Avatar(name: person.name, index: i, size: .row, url: person.avatarUrl.flatMap(URL.init(string:)))
                }
            }
            if people.count > shown.count {
                closed {
                    Text(verbatim: "+\(people.count - shown.count)")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.mutedForeground.color)
                        .frame(width: 40, height: 40)
                        .background(Theme.secondary.color, in: Circle())
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(people.map { $0.isYou ? CasyStrings.eventsYou : $0.name }.joined(separator: ", "))
    }

    private func closed(@ViewBuilder _ face: () -> some View) -> some View {
        VStack(spacing: -10) {
            face()
            LucideIcon("eye-off", size: 14)
                .foregroundStyle(Theme.background.color)
                .frame(width: 26, height: 20)
                .background(Theme.foreground.color, in: Capsule())
                .padding(2)
                .background(Theme.card.color, in: Capsule())
        }
    }
}

private struct BlindHeading: View {
    let words: String
    init(_ words: String) { self.words = words }

    var body: some View {
        Text(words)
            .font(.casy(size: 28, weight: .bold))
            .tracking(-0.7)
            .foregroundStyle(Theme.foreground.color)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct BlindLine: View {
    let words: String
    let size: CGFloat
    init(_ words: String, size: CGFloat = 15) { (self.words, self.size) = (words, size) }

    var body: some View {
        Text(words)
            .font(.casy(size: size))
            .foregroundStyle(Theme.mutedForeground.color)
            .multilineTextAlignment(.center)
            .cssLineHeight(size * 1.45, size: size)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// What stays hidden, small under the buttons.
private struct BlindNote: View {
    let words: String
    init(_ words: String) { self.words = words }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            LucideIcon("eye-off", size: 16)
            Text(words)
                .font(.casy(size: 13))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(Theme.mutedForeground.color)
        .padding(.top, 14)
        .padding(.horizontal, 8)
        .accessibilityElement(children: .combine)
    }
}
