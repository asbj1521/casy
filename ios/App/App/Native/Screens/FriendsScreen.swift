import CasyAPI
import CasyCore
import CasyUI
import SwiftUI

/// Venner (#198, #306), pushed inside the Profil sheet, as the web's FriendsContent:
/// everyone you share a group with or once did, as faces to tap (FriendSheet). A friend who
/// asks to share calendars is a capsule over them until you answer; Tilføj en ven sends a
/// link (#226).
struct FriendsScreen: View {
    let leave: (LeavingProfile) -> Void

    private let model = GroupsModel.shared
    @Environment(\.closeSheet) private var closeSheet
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .subheadline) private var nameSize: CGFloat = 14
    @ScaledMetric(relativeTo: .body) private var askSize: CGFloat = 16
    @State private var adding = false
    @State private var opened: TogetherPerson?
    /// Where a friend's sheet led, gone to once it has closed.
    @State private var next: FriendSheet.Way?
    @State private var group: String?

    var body: some View {
        let asking = model.friends.filter { $0.share == .asks }
        let faces = model.faces()
        let others = faces.filter { face in !asking.contains { $0.profileId == face.id } }
        ScrollView {
            VStack(spacing: 28) {
                if !asking.isEmpty {
                    VStack(spacing: 8) {
                        ForEach(asking) { friend in
                            if let face = faces.first(where: { $0.id == friend.id }) { ask(friend, face) }
                        }
                    }
                }
                if faces.isEmpty {
                    Text(CasyStrings.friendsEmpty)
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.mutedForeground.color)
                        .multilineTextAlignment(.center)
                        .padding(.top, 48)
                } else {
                    LazyVGrid(
                        columns: Array(
                            repeating: GridItem(.flexible(), spacing: 8, alignment: .top),
                            count: textSize.isAccessibilitySize ? 2 : 4),
                        spacing: 24
                    ) {
                        ForEach(others) { friend($0) }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 24)
            .animation(.snappy(duration: 0.3), value: faces.map(\.id))
            .animation(.snappy(duration: 0.3), value: asking.map(\.id))
        }
        .scrollBounceBehavior(.basedOnSize)
        .accessibilityIdentifier("friends.list")
        .safeAreaInset(edge: .bottom) {
            FlowButton {
                adding = true
            } label: {
                LucideIcon("user-plus", size: 20)
                Text(CasyStrings.friendLinkAdd)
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
        }
        .refreshable { await model.loadFriends() }
        .navigationDestination(item: $group) { GroupScreen(groupId: $0) }
        .sheet(isPresented: $adding) {
            AddFriendSheet()
                .nativeSheetLook(NativePreferences.shared)
        }
        .sheet(item: $opened, onDismiss: follow) { friend in
            FriendSheet(face: friend) { next = $0 }
                .nativeSheetLook(NativePreferences.shared)
        }
    }

    private func follow() {
        guard let next else { return }
        self.next = nil
        switch next {
        case .group(let id): group = id
        case .event(let id): leave(.webScreen("/events/\(id)"))
        }
    }

    /// "Alma vil dele kalender": pressed, what a yes means and the answer.
    private func ask(_ friend: Friend, _ face: TogetherPerson) -> some View {
        NavigationLink {
            ShareAnswerPage(friend: friend)
        } label: {
            HStack(spacing: 12) {
                TogetherFace(person: face, size: 40, ring: true)
                Text(bold(face.first, in: CasyStrings.shareWantsTo(face.first)))
                    .font(.system(size: askSize))
                    .foregroundStyle(Theme.foreground.color)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                LucideIcon("chevron-right", size: 18)
                    .foregroundStyle(Theme.primary.color)
            }
            .padding(.leading, 8)
            .padding(.trailing, 18)
            .padding(.vertical, 8)
            .frame(minHeight: 56)
            // A capsule while it is one line; round corners when large text makes it more.
            .casyGlass(in: RoundedRectangle(cornerRadius: 28))
            .contentShape(RoundedRectangle(cornerRadius: 28))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("friends.asks.\(friend.name)")
    }

    private func bold(_ name: String, in words: String) -> AttributedString {
        var text = AttributedString(words)
        if let at = text.range(of: name) { text[at].font = .system(size: askSize, weight: .bold) }
        return text
    }

    private func friend(_ face: TogetherPerson) -> some View {
        Button {
            opened = face
        } label: {
            VStack(spacing: 7) {
                TogetherFace(person: face, size: 68, ring: true)
                Text(verbatim: face.first)
                    .font(.system(size: nameSize, weight: .medium))
                    .foregroundStyle(Theme.foreground.color)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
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

extension GroupsModel {
    /// Everyone in Venner as a face, by name. The colours go by place in the list, as on the web, so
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
}

/// A friend (#306): who they are, whether you share calendars, the groups you are in together
/// and the next thing you do. Stopping and removing are asked first. Someone you share a group
/// with can't be removed: they would be back at the next look.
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
    @ScaledMetric(relativeTo: .title2) private var nameSize: CGFloat = 24
    @State private var height: CGFloat = 380
    @State private var asking: [Friend] = []
    @State private var answering: Friend?
    @State private var stopping = false
    @State private var removing = false

    private var lang: Lang { CasyStrings.language == "en" ? .en : .da }
    private var friend: Friend? { model.friends.first { $0.profileId == face.id } }
    private var groups: [CasyAPI.Group] {
        (model.groups ?? []).filter { $0.members.contains { $0.profileId == face.id } }
    }

    var body: some View {
        let together = nextTogether(EventsModel.shared.events ?? [], with: face.id, now: Native.now)
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    TogetherFace(person: face, size: 96, ring: true)
                    Text(verbatim: face.name)
                        .font(.system(size: nameSize, weight: .bold))
                        .foregroundStyle(Theme.foreground.color)
                        .multilineTextAlignment(.center)
                        .padding(.top, 12)
                        .accessibilityAddTraits(.isHeader)
                    CardList {
                        sharing
                        ForEach(groups) { group in
                            Button { leave(.group(group.id)) } label: {
                                CardRow(group.name, icon: "users", chevron: true)
                            }
                            .buttonStyle(.cardRow)
                            .accessibilityIdentifier("friend.group.\(group.name)")
                        }
                        if let together {
                            Button { leave(.event(together.id)) } label: {
                                CardRow(
                                    together.title, icon: "calendar-check",
                                    detail: formatLongDate(together.currentDate?.start ?? "", lang), chevron: true)
                            }
                            .buttonStyle(.cardRow)
                            .accessibilityIdentifier("friend.next")
                        }
                    }
                    if groups.isEmpty {
                        CardList(spaced: false) {
                            Button { removing = true } label: {
                                Text(CasyStrings.friendsRemoveFriend)
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(Theme.red600.color)
                                    .frame(maxWidth: .infinity, minHeight: 52)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.cardRow)
                            .accessibilityIdentifier("friend.remove")
                        }
                        .padding(.top, 14)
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
        .asksToShare($asking)
        .askFirst(
            AskWords(message: CasyStrings.shareStopAsk(face.name), confirm: CasyStrings.shareStop),
            isPresented: $stopping
        ) { try await FriendSharing.stop(face.id) }
        .askFirst(
            AskWords(
                message: friend?.share == .on
                    ? CasyStrings.friendsRemoveSharingAsk(face.name) : CasyStrings.friendsRemoveAsk(face.name),
                confirm: CasyStrings.friendsRemove),
            isPresented: $removing
        ) {
            try await model.removeFriend(face.id)
            dismiss()
        }
        .sheet(item: $answering) { friend in
            ShareAnswerSheet(friend: friend)
                .nativeSheetLook(NativePreferences.shared)
        }
    }

    private func leave(_ way: Way) {
        go(way)
        dismiss()
    }

    /// Whether you see when each other is busy. A switch that stops it, or the way to ask;
    /// members of a group see each other by it, and there is nothing to switch.
    @ViewBuilder private var sharing: some View {
        if !groups.isEmpty {
            CardRow(
                CasyStrings.shareSharing, icon: "calendar",
                detail: groups.count == 1 ? CasyStrings.shareByGroup : CasyStrings.shareByGroups)
        } else {
            switch friend?.share {
            case .on:
                CardRow(CasyStrings.shareSharing, icon: "calendar", detail: CasyStrings.shareOnlyWhen) {
                    Toggle(
                        CasyStrings.shareSharing,
                        isOn: Binding(get: { friend?.share == .on && !stopping }, set: { if !$0 { stopping = true } })
                    )
                    .labelsHidden()
                    .tint(Theme.primary.color)
                    .accessibilityIdentifier("friend.sharing")
                }
            case .asked:
                CardRow(CasyStrings.shareNone, icon: "calendar", value: CasyStrings.shareAsked)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("friend.asked")
            case .asks:
                CardRow(CasyStrings.shareNone, icon: "calendar") {
                    word(CasyStrings.shareAnswer) { answering = friend }
                }
            case nil:
                CardRow(CasyStrings.shareNone, icon: "calendar") {
                    word(CasyStrings.shareAsk) { asking = friend.map { [$0] } ?? [] }
                        .accessibilityIdentifier("friend.ask")
                }
            }
        }
    }

    private func word(_ label: String, action: @escaping () -> Void) -> some View {
        Button(label, action: action)
            .buttonStyle(.plain)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Theme.primary.color)
            .contentShape(Rectangle().inset(by: -12))
    }
}

/// The question, pushed inside Profil; back to Venner once answered.
private struct ShareAnswerPage: View {
    let friend: Friend
    @Environment(\.dismiss) private var dismiss
    @Environment(\.closeSheet) private var closeSheet

    var body: some View {
        GeometryReader { outer in
            ScrollView {
                ShareAnswerScreen(friend: friend) { dismiss() }
                    // Centred in the sheet, as an invitation to a group.
                    .frame(minHeight: outer.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .casyPushedBar(CasyStrings.shareTitle, close: CasyStrings.done, action: closeSheet)
    }
}

/// Tilføj en ven (#226): the invite sheet's contacts and link, for a friend.
struct AddFriendSheet: View {
    @State private var model = InviteModel.forFriend()

    var body: some View {
        NavigationStack {
            InviteContent(model: model, onSent: nil)
        }
    }
}
