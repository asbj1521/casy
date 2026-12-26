import CasyAPI
import CasyCore
import CasyUI
import SwiftUI

/// Somebody as the friends screens show them, whether you know them or found them by name (#334).
struct Someone: Identifiable, Equatable {
    let id: String
    let name: String
    var avatarUrl: String?
    /// How many friends you have in common, for one found by name.
    var mutual = 0
    /// The groups you are in together.
    var groups: [String] = []

    init(id: String, name: String, avatarUrl: String?) {
        (self.id, self.name, self.avatarUrl) = (id, name, avatarUrl)
    }

    init(_ person: KnownPerson, mutual: Int = 0) {
        (id, name, avatarUrl) = (person.profileId, person.name, person.avatarUrl)
        (self.mutual, groups) = (mutual, person.groupNames)
    }

    init(_ friend: Friend) {
        (id, name, avatarUrl) = (friend.profileId, friend.name, friend.avatarUrl)
    }

    init(_ member: GroupMember) {
        (id, name, avatarUrl) = (member.profileId, member.name, member.avatarUrl)
    }

    init(_ found: FoundPerson) {
        (id, name, avatarUrl, mutual) = (found.profileId, found.name, found.avatarUrl, found.mutual)
    }
}

/// Looking for people by name (#334): those you know at once, then anyone with an account, a
/// moment after the last letter. What has been asked is remembered while the screen is open, as
/// there is a limit to how often a day may be looked.
@MainActor @Observable
final class PeopleSearch {
    var text = "" { didSet { if text != oldValue { look() } } }
    private(set) var looking = false
    private(set) var failure: String?
    private var found: [FoundPerson] = []
    @ObservationIgnored private var asked: [String: [FoundPerson]] = [:]
    @ObservationIgnored private var task: Task<Void, Never>?

    /// Two letters can be a whole name (Bo, Li); the server says no to the rest that short.
    private static let fewest = 2
    private static let pause: Duration = .milliseconds(350)

    private var query: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    var isOn: Bool { !query.isEmpty }

    /// Those you know by that name, then the others found, without `except`.
    func people(except: Set<String> = []) -> [Someone] {
        let words = query
        let mutual = Dictionary(found.map { ($0.profileId, $0.mutual) }, uniquingKeysWith: { a, _ in a })
        let known = GroupsModel.shared.people()
            .filter { $0.name.range(of: words, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
            .map { Someone($0, mutual: mutual[$0.profileId] ?? 0) }
        let ids = Set(known.map(\.id))
        return (known + found.filter { !ids.contains($0.profileId) }.map { Someone($0) })
            .filter { !except.contains($0.id) }
    }

    private func look() {
        task?.cancel()
        failure = nil
        let words = query.lowercased()
        guard words.count >= Self.fewest else {
            (found, looking) = ([], false)
            return
        }
        if let before = asked[words] {
            (found, looking) = (before, false)
            return
        }
        looking = true
        task = Task {
            try? await Task.sleep(for: Self.pause)
            guard !Task.isCancelled else { return }
            do {
                guard let api = await Native.api() else { throw APIError.unreadable(CasyStrings.friendsSearchFailed) }
                let answer = try await api.findPeople(words, errorMessage: CasyStrings.friendsSearchFailed)
                asked[words] = answer
                guard !Task.isCancelled else { return }
                (found, looking) = (answer, false)
            } catch {
                guard !Task.isCancelled else { return }
                (found, looking, failure) = ([], false, error.localizedDescription)
            }
        }
    }
}

/// "Søg efter navn": the field with its glass and a cross to clear it, drawn as `CasyField`.
struct SearchField: View {
    @Bindable var search: PeopleSearch
    @FocusState private var focused: Bool
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 48

    var body: some View {
        HStack(spacing: 10) {
            LucideIcon("search", size: 20)
                .foregroundStyle(Theme.mutedForeground.color)
                .accessibilityHidden(true)
            TextField(CasyStrings.friendsSearch, text: $search.text)
                .font(.casy(size: 17))
                .foregroundStyle(Theme.foreground.color)
                .textFieldStyle(.plain)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($focused)
                .accessibilityIdentifier("people.search")
            if !search.text.isEmpty {
                Button { search.text = "" } label: {
                    LucideIcon("x", size: 16)
                        .foregroundStyle(Theme.mutedForeground.color)
                        .contentShape(Rectangle().inset(by: -14))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(CasyStrings.friendsClearSearch)
                .accessibilityIdentifier("people.clear")
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: height)
        .background(Theme.card.color, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(focused ? Theme.primary.color : Theme.border.color, lineWidth: 1)
        }
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
    }
}

/// Under the field while something is written: those found, that they are on their way, or nobody.
struct PeopleFound<Row: View>: View {
    let search: PeopleSearch
    var except: Set<String> = []
    @ViewBuilder let row: (Someone, Int) -> Row

    var body: some View {
        let people = search.people(except: except)
        VStack(spacing: 12) {
            if !people.isEmpty {
                CardList(spaced: false) {
                    ForEach(Array(people.enumerated()), id: \.element.id) { i, person in row(person, i) }
                }
            }
            if let failure = search.failure {
                Notice(failure, tone: .error, bare: true)
            } else if search.looking {
                ProgressView().controlSize(.small).frame(minHeight: 32)
            } else if people.isEmpty {
                Text(CasyStrings.friendsSearchNone)
                    .font(.casy(size: 15))
                    .foregroundStyle(Theme.mutedForeground.color)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 12)
                    .accessibilityIdentifier("people.none")
            }
        }
    }
}

/// Somebody in a list, and at the end what you are to each other: Ven, Spurgt, or the way to
/// become friends. The whole row is the button.
struct PersonRow: View {
    let person: Someone
    /// Under the name: the friends you have in common, or your groups together.
    var detailed = true
    /// In the list of your friends, where "Ven" would be on every row: a chevron instead.
    var mine = false
    let press: (PersonSheet) -> Void

    private let model = GroupsModel.shared

    var body: some View {
        let share = model.share(person.id)
        Button {
            if let sheet = model.sheet(for: person) { press(sheet) }
        } label: {
            CardRow(person.name, detail: detailed ? said : nil, wrap: true) {
                TogetherFace(person: model.face(person), size: 40, ring: true)
            } trailing: {
                switch share {
                case .on where mine: chevron
                case .on: quiet(CasyStrings.friendsIsFriend)
                case .asked:
                    // While you wait for their answer, it can be taken back.
                    HStack(spacing: 8) {
                        quiet(CasyStrings.shareAsked)
                        chevron
                    }
                case .asks: pill(CasyStrings.shareAnswer)
                case nil: pill(CasyStrings.friendsAdd)
                }
            }
        }
        .buttonStyle(.cardRow)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("\(mine ? "friends.friend" : "person").\(person.name)")
    }

    private var said: String? {
        if person.mutual > 0 { return CasyStrings.friendsMutual(person.mutual) }
        return person.groups.isEmpty ? nil : person.groups.joined(separator: ", ")
    }

    private var chevron: some View {
        LucideIcon("chevron-right", size: 16)
            .foregroundStyle(Theme.mutedForeground.color.opacity(0.6))
    }

    private func quiet(_ word: String) -> some View {
        Text(word)
            .font(.casy(size: 15))
            .foregroundStyle(Theme.mutedForeground.color)
            .fixedSize()
    }

    /// Looks like a small GlassButton; the row is what is pressed.
    private func pill(_ word: String) -> some View {
        Text(word)
            .font(.casy(size: 15, weight: .semibold))
            .foregroundStyle(Theme.primary.color)
            .fixedSize()
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .casyGlass()
    }
}

/// What pressing somebody opens: who they are once you are friends, else the question between you,
/// your own to take back.
enum PersonSheet: Identifiable {
    case friend(TogetherPerson)
    case ask(Someone)
    case asked(Someone)
    case answer(Friend)

    var id: String {
        switch self {
        case .friend(let face): "friend:\(face.id)"
        case .ask(let person): "ask:\(person.id)"
        case .asked(let person): "asked:\(person.id)"
        case .answer(let friend): "answer:\(friend.id)"
        }
    }
}

extension GroupsModel {
    /// Everyone you know as a face, by name. The colours go by place in the list, as on the web, so
    /// two beside each other never share one; the letter is the first name's, with the name under it.
    func faces() -> [TogetherPerson] {
        let people = people()
        let called = togetherNames(people.map(\.name))
        return people.enumerated().map { n, person in
            var called = called[n]
            called.letter = person.name.prefix(1).uppercased()
            return TogetherPerson(
                id: person.profileId, name: person.name, url: person.avatarUrl.flatMap(URL.init(string:)),
                color: TogetherModel.color(n), called: called)
        }
    }

    /// Their face as in Venner; a stranger's colour goes by who they are.
    func face(_ person: Someone) -> TogetherPerson {
        if let known = faces().first(where: { $0.id == person.id }) { return known }
        var called = togetherNames([person.name])[0]
        called.letter = person.name.prefix(1).uppercased()
        return TogetherPerson(
            id: person.id, name: person.name, url: person.avatarUrl.flatMap(URL.init(string:)),
            color: TogetherModel.color(person.id.utf8.reduce(0) { $0 + Int($1) }), called: called)
    }

    func sheet(for person: Someone) -> PersonSheet? {
        switch share(person.id) {
        case .on: .friend(face(person))
        case .asks: friends.first { $0.profileId == person.id }.map { .answer($0) }
        case .asked: .asked(person)
        case nil: .ask(person)
        }
    }
}

extension View {
    /// The sheets a person opens, and where a friend's rows or a yes to a group lead once closed.
    func personSheets(_ opened: Binding<PersonSheet?>, go: @escaping (FriendSheet.Way) -> Void) -> some View {
        modifier(PersonSheets(opened: opened, go: go))
    }
}

private struct PersonSheets: ViewModifier {
    @Binding var opened: PersonSheet?
    let go: (FriendSheet.Way) -> Void
    @State private var next: FriendSheet.Way?

    func body(content: Content) -> some View {
        content.sheet(item: $opened, onDismiss: follow) { sheet in
            Group {
                switch sheet {
                case .friend(let face): FriendSheet(face: face) { next = $0 }
                case .ask(let person): AskFriendSheet(person: person)
                case .asked(let person):
                    ConfirmAsk(
                        message: CasyStrings.friendRequestTakeBackAsk(person.name),
                        confirmLabel: CasyStrings.friendRequestTakeBack
                    ) { try await FriendSharing.takeBack(person.id) }
                case .answer(let friend): FriendAnswerSheet(friend: friend) { next = .group($0) }
                }
            }
            .nativeSheetLook(NativePreferences.shared)
        }
    }

    private func follow() {
        guard let next else { return }
        self.next = nil
        go(next)
    }
}
