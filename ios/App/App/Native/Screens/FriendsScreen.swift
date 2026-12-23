import CasyAPI
import CasyCore
import CasyUI
import SwiftUI

/// Venner (#198), pushed inside the Profil sheet, as the web's FriendsContent
/// (#227): everyone you share a group with or once did, each with where from.
/// Only someone from a group since gone, or added by link, can be removed:
/// anyone else would be back at the next look. Tilføj en ven sends a link (#226).
struct FriendsScreen: View {
    private let model = GroupsModel.shared
    @Environment(\.closeSheet) private var closeSheet
    @State private var adding = false
    @State private var removing: KnownPerson?
    @State private var stopping: KnownPerson?
    @State private var working = false
    @State private var failure: String?

    /// Everyone you know: your groups' members and your friends.
    private var people: [KnownPerson] { model.people() }

    /// Sharing calendars (#306) with someone, or a question about it: only told
    /// apart from the groups, whose members see each other anyway.
    private func share(_ person: KnownPerson) -> CalendarShare? {
        guard person.groupNames.isEmpty else { return nil }
        return model.friends.first { $0.profileId == person.profileId }?.share
    }

    private func detail(_ person: KnownPerson) -> String {
        guard person.groupNames.isEmpty else {
            return CasyStrings.inviteFrom(person.groupNames.joined(separator: ", "))
        }
        return switch share(person) {
        case .on: CasyStrings.shareSharing
        case .asked: CasyStrings.shareAskedDetail
        case .asks, nil: CasyStrings.inviteFromPast
        }
    }

    /// The web's FriendsContent (#281): one CardList, Tilføj en ven first
    /// (user-plus, orange), then each person led by their 40 point picture,
    /// where from under the name, and Fjern (13 medium muted) at the end for
    /// someone from a group since gone; the footnote under it.
    var body: some View {
        let everyone = people
        ScrollView {
            VStack(spacing: 0) {
                asks
                CardList(footnote: everyone.isEmpty ? CasyStrings.friendsEmpty : CasyStrings.friendsNote) {
                    Button {
                        adding = true
                    } label: {
                        CardRow(CasyStrings.friendLinkAdd, icon: "user-plus", tone: .primary)
                    }
                    .buttonStyle(.cardRow)
                    ForEach(Array(everyone.enumerated()), id: \.element.id) { i, person in
                        CardRow(
                            person.name,
                            detail: detail(person)
                        ) {
                            Avatar(
                                name: person.name, index: i, size: .row,
                                url: person.avatarUrl.flatMap(URL.init(string:)))
                        } trailing: {
                            // Only a friend from a group since gone: anyone else would come back.
                            // While you share calendars, stopping that comes first.
                            if share(person) == .on {
                                rowAction(CasyStrings.shareStop, person) { stopping = person }
                            } else if person.groupNames.isEmpty {
                                rowAction(CasyStrings.friendsRemove, person) { removing = person }
                            }
                        }
                    }
                }
                if let failure {
                    Notice(failure, tone: .error, bare: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 12)
                }
            }
            .disabled(working)
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .accessibilityIdentifier("friends.list")
        .casyPushedBar(CasyStrings.profileFriends, close: CasyStrings.done, action: closeSheet)
        .task {
            async let groups: Void = model.load()
            async let friends: Void = model.loadFriends()
            _ = await (groups, friends)
        }
        .refreshable { await model.loadFriends() }
        .askFirst(
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing,
            words: { AskWords(message: CasyStrings.friendsRemoveAsk($0.name), confirm: CasyStrings.friendsRemove) }
        ) { remove($0) }
        .askFirst(
            isPresented: Binding(get: { stopping != nil }, set: { if !$0 { stopping = nil } }), presenting: stopping,
            words: { AskWords(message: CasyStrings.shareStopAsk($0.name), confirm: CasyStrings.shareStop) }
        ) { try await FriendSharing.stop($0.profileId) }
        .sheet(isPresented: $adding) {
            AddFriendSheet()
                .nativeSheetLook(NativePreferences.shared)
                .glassHeight()
        }
    }

    /// Friends asking to share calendars, above everyone, as Grupper's invitations.
    @ViewBuilder private var asks: some View {
        let asking = model.friends.filter { $0.share == .asks }
        if !asking.isEmpty {
            CardList(CasyStrings.shareWantsTitle) {
                ForEach(Array(asking.enumerated()), id: \.element.id) { i, friend in
                    NavigationLink {
                        ShareAnswerPage(friend: friend, index: i)
                    } label: {
                        CardRow(friend.name, chevron: true) {
                            Avatar(
                                name: friend.name, index: i, size: .row,
                                url: friend.avatarUrl.flatMap(URL.init(string:)))
                        }
                    }
                    .buttonStyle(.cardRow)
                    .accessibilityIdentifier("friends.asks.\(friend.name)")
                }
            }
        }
    }

    private func rowAction(_ label: String, _ person: KnownPerson, action: @escaping () -> Void) -> some View {
        Button(label, action: action)
            .buttonStyle(.plain)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Theme.mutedForeground.color)
            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
            .contentShape(Rectangle())
            .accessibilityLabel("\(label) \(person.name)")
    }

    private func remove(_ person: KnownPerson) {
        working = true
        failure = nil
        Task {
            defer { working = false }
            do {
                try await model.removeFriend(person.profileId)
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}

/// The question, pushed inside Profil; back to Venner once answered.
private struct ShareAnswerPage: View {
    let friend: Friend
    let index: Int
    @Environment(\.dismiss) private var dismiss
    @Environment(\.closeSheet) private var closeSheet

    var body: some View {
        GeometryReader { outer in
            ScrollView {
                ShareAnswerScreen(friend: friend, index: index) { dismiss() }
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
