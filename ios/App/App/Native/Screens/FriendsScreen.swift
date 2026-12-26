import CasyAPI
import CasyCore
import CasyUI
import SwiftUI

/// Venner (#198, #306, #334), pushed inside the Profil sheet, as the web's FriendsContent: a
/// field that finds anyone by name, those waiting for your answer, your friends as faces to tap
/// (FriendSheet), and the people from your groups you aren't friends with yet. For someone who
/// isn't here, a link to the app (#226).
struct FriendsScreen: View {
    let leave: (LeavingProfile) -> Void
    /// Whose friend request it opens on (a notification's address).
    var request: String?

    private let model = GroupsModel.shared
    @Environment(\.closeSheet) private var closeSheet
    @State private var search = PeopleSearch()
    @State private var linking = false
    @State private var opened: PersonSheet?
    @State private var group: String?
    @State private var requested = false

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                SearchField(search: search)
                if search.isOn {
                    PeopleFound(search: search) { person, _ in PersonRow(person: person) { opened = $0 } }
                } else {
                    everyone
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.immediately)
        .accessibilityIdentifier("friends.list")
        .safeAreaInset(edge: .bottom) {
            FlowButton {
                linking = true
            } label: {
                LucideIcon("link-2", size: 20)
                Text(CasyStrings.friendsSendLink)
            }
            .accessibilityIdentifier("friends.add")
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
        .casyPushedBar(CasyStrings.profileFriends, close: CasyStrings.done, action: closeSheet)
        .task {
            async let groups: Void = model.load()
            async let friends: Void = model.loadFriends()
            // The next thing you do together, on a friend's sheet.
            async let events: Void = EventsModel.shared.events == nil ? EventsModel.shared.load() : ()
            _ = await (groups, friends, events)
            openRequest()
        }
        .refreshable { await model.loadFriends() }
        .navigationDestination(item: $group) { GroupScreen(groupId: $0) }
        .sheet(isPresented: $linking) {
            AddFriendSheet()
                .nativeSheetLook(NativePreferences.shared)
        }
        .personSheets($opened) { way in
            switch way {
            case .group(let id): group = id
            case .event(let id): leave(.webScreen("/events/\(id)"))
            }
        }
    }

    /// Once, and only while they still ask.
    private func openRequest() {
        guard let request, !requested else { return }
        requested = true
        if let friend = model.friends.first(where: { $0.profileId == request && $0.share == .asks }) {
            opened = .answer(friend)
        }
    }

    @ViewBuilder private var everyone: some View {
        let asking = model.friends.filter { $0.share == .asks }
        let people = model.people()
        let friends = model.faces().filter { model.share($0.id) == .on }
        let asked = people.filter { model.share($0.profileId) == .asked }
        // Only once your friends have been read is anyone known not to be one.
        let others = model.friendsRead ? people.filter { model.share($0.profileId) == nil } : []
        VStack(spacing: 24) {
            if !asking.isEmpty {
                VStack(spacing: 8) { ForEach(asking) { ask($0) } }
            }
            if !friends.isEmpty {
                LazyVGrid(
                    columns: Array(
                        repeating: GridItem(.flexible(), spacing: 8, alignment: .top),
                        count: TextSize.isLarge ? 2 : 3),
                    spacing: 24
                ) {
                    ForEach(friends) { face($0) }
                }
            } else if model.friendsRead, asking.isEmpty {
                Text(CasyStrings.friendsEmpty)
                    .font(.casy(size: 15))
                    .foregroundStyle(Theme.mutedForeground.color)
                    .multilineTextAlignment(.center)
                    .padding(.vertical, 24)
            }
            if !asked.isEmpty { list(CasyStrings.shareAsked, asked) }
            if !others.isEmpty { list(CasyStrings.friendsFromGroups, others) }
        }
        .animation(.snappy(duration: 0.3), value: friends.map(\.id))
        .animation(.snappy(duration: 0.3), value: asking.map(\.id) + asked.map(\.id))
    }

    private func list(_ title: String, _ people: [KnownPerson]) -> some View {
        CardList(title, spaced: false) {
            ForEach(people) { person in PersonRow(person: Someone(person)) { opened = $0 } }
        }
    }

    /// "Alma Holst vil være venner", and the group she wants you in: pressed, what a yes means and the
    /// answer.
    private func ask(_ friend: Friend) -> some View {
        let face = model.face(Someone(friend))
        return Button {
            opened = .answer(friend)
        } label: {
            HStack(spacing: 12) {
                TogetherFace(person: face, size: 40, ring: true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(boldName(face.name, in: CasyStrings.friendRequestWants(face.name), size: 16))
                        .foregroundStyle(Theme.foreground.color)
                    if let group = friend.group {
                        Text(CasyStrings.friendRequestBringsYou(group.name))
                            .font(.casy(size: 13))
                            .foregroundStyle(Theme.mutedForeground.color)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                LucideIcon("chevron-right", size: 18)
                    .foregroundStyle(Theme.primary.color)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 64)
            .casyGlass(in: RoundedRectangle(cornerRadius: 20))
            .contentShape(RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("friends.asks.\(friend.name)")
    }

    private func face(_ face: TogetherPerson) -> some View {
        Button {
            opened = .friend(face)
        } label: {
            VStack(spacing: 7) {
                TogetherFace(person: face, size: 68, ring: true)
                Text(verbatim: face.name)
                    .font(.casy(size: 14, weight: .medium))
                    .foregroundStyle(Theme.foreground.color)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(face.name)
        .accessibilityIdentifier("friends.face.\(face.name)")
    }
}

/// A sentence with the name in it bold.
func boldName(_ name: String, in words: String, size: CGFloat) -> AttributedString {
    var text = AttributedString(words)
    text.font = .casy(size: size)
    if let at = text.range(of: name) { text[at].font = .casy(size: size, weight: .bold) }
    return text
}

/// A friend (#306, #334): who they are, the next thing you do, the groups you are in together and
/// putting them in one more, and what friends see of each other. Removing is asked first.
struct FriendSheet: View {
    /// Where one of its rows leads, once it has closed.
    enum Way {
        case group(String)
        case event(String)
    }

    let face: TogetherPerson
    let go: (Way) -> Void

    private let model = GroupsModel.shared
    @Environment(\.dismiss) private var dismiss
    @State private var height: CGFloat = 380
    @State private var adding = false
    @State private var removing = false

    private var lang: Lang { CasyStrings.language == "en" ? .en : .da }
    private var isFriend: Bool { model.share(face.id) == .on }

    var body: some View {
        let together = nextTogether(EventsModel.shared.events ?? [], with: face.id, now: Native.now)
        let all = model.groups ?? []
        let groups = all.filter { $0.members.contains { $0.profileId == face.id } }
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    TogetherFace(person: face, size: 96, ring: true)
                    Text(verbatim: face.name)
                        .font(.casy(size: 24, weight: .bold))
                        .foregroundStyle(Theme.foreground.color)
                        .multilineTextAlignment(.center)
                        .padding(.top, 12)
                        .accessibilityAddTraits(.isHeader)
                    if together != nil || !all.isEmpty {
                        CardList {
                            if let together {
                                Button { leave(.event(together.id)) } label: {
                                    CardRow(
                                        together.title, icon: "calendar-check",
                                        detail: formatLongDate(together.currentDate?.start ?? "", lang), chevron: true)
                                }
                                .buttonStyle(.cardRow)
                                .accessibilityIdentifier("friend.next")
                            }
                            ForEach(groups) { group in
                                Button { leave(.group(group.id)) } label: {
                                    CardRow(group.name, icon: "users", chevron: true)
                                }
                                .buttonStyle(.cardRow)
                                .accessibilityIdentifier("friend.group.\(group.name)")
                            }
                            if groups.count < all.count {
                                Button { adding = true } label: {
                                    CardRow(CasyStrings.friendsAddToGroup, icon: "plus", tone: .primary)
                                }
                                .buttonStyle(.cardRow)
                                .accessibilityIdentifier("friend.addToGroup")
                            }
                        }
                    }
                    CardList {
                        CardRow(
                            CasyStrings.friendRequestSee, icon: "calendar",
                            detail: CasyStrings.friendRequestSeeNever, wrap: true
                        )
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("friend.sharing")
                        Button { removing = true } label: {
                            CardRow(CasyStrings.friendsRemoveFriend, icon: "user-x", tone: .danger)
                        }
                        .buttonStyle(.cardRow)
                        .accessibilityIdentifier("friend.remove")
                    }
                }
                // Up beside Færdig, which stands alone up there.
                .padding(.top, -20)
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .casySheetBar("", close: CasyStrings.done) { dismiss() }
        }
        .sheetFits(height, chrome: 60)
        .accessibilityIdentifier("friend.sheet")
        .askFirst(
            AskWords(message: CasyStrings.friendsRemoveAsk(face.name), confirm: CasyStrings.friendsRemove),
            isPresented: $removing
        ) { try await model.removeFriend(face.id) }
        .sheet(isPresented: $adding) {
            AskFriendSheet(person: Someone(id: face.id, name: face.name, avatarUrl: face.url?.absoluteString))
                .nativeSheetLook(NativePreferences.shared)
        }
        // Removed, here or by them: no friend to show.
        .onChange(of: isFriend || removing) { _, shown in if !shown { dismiss() } }
    }

    private func leave(_ way: Way) {
        go(way)
        dismiss()
    }
}

/// Send et link til appen (#226): the invite sheet's contacts and link, for whoever isn't here
/// yet. Their yes makes you friends.
struct AddFriendSheet: View {
    @State private var model = InviteModel.forFriend()

    var body: some View {
        NavigationStack {
            InviteContent(model: model, onSent: nil)
        }
    }
}
