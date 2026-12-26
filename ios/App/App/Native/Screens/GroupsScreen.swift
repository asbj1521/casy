import CasyAPI
import CasyCore
import CasyUI
import SwiftUI

/// Your groups and the invitations waiting for you, as Grupper shows them.
/// One for the whole launch, like `ProfileModel`; forgotten when the person
/// changes. Every change also reaches the page, whose own copies (and the
/// Profil button's count) are fetched again.
@MainActor @Observable
final class GroupsModel {
    static let shared = GroupsModel()

    private(set) var groups: [CasyAPI.Group]?
    private(set) var invitations: [Invitation] = []
    private(set) var loadFailed = false
    /// The groups being left or deleted right now.
    private(set) var working: Set<String> = []
    var failure: String?
    /// Everyone you know, are friends with or have a question with (#222, #334): `share` says which.
    private(set) var friends: [Friend] = []
    /// They have been read, so who isn't a friend really isn't.
    private(set) var friendsRead = false

    func reset() {
        groups = nil
        invitations = []
        friends = []
        friendsRead = false
        loadFailed = false
        working = []
        failure = nil
    }

    func load() async {
        guard let api = await Native.api() else { return }
        async let mine = try? api.groups(errorMessage: CasyStrings.groupsLoadFailed)
        async let waiting = try? api.invitations()
        let (groups, invited) = await (mine, waiting)
        if let groups {
            // Plans with friends (#285) are no groups of yours to list.
            self.groups = groups.filter { !$0.isHidden }
            loadFailed = false
        } else if self.groups == nil {
            loadFailed = true
        }
        if let invited { setInvitations(invited) }
    }

    /// Who you are in a group, from the group itself: the same id the server
    /// has as its maker.
    func swipe(for group: CasyAPI.Group) -> GroupSwipe {
        groupSwipe(
            memberCount: group.members.count, createdBy: group.createdBy,
            youId: group.members.first(where: \.isYou)?.profileId)
    }

    /// A swipe's answer: deleting for everyone is asked first, by the screen.
    func leaveOrDelete(_ group: CasyAPI.Group) {
        let forAll = swipe(for: group) == .deleteForAll
        failure = nil
        working.insert(group.id)
        Task {
            defer { working.remove(group.id) }
            do {
                try await remove(group, forAll: forAll)
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    /// Leaves the group (the last one out deletes it), or deletes it for
    /// everyone: only whoever made it may.
    func remove(_ group: CasyAPI.Group, forAll: Bool) async throws {
        let message = forAll ? CasyStrings.groupsDeleteFailed : CasyStrings.groupsLeaveFailed
        let api = try await signedIn(message)
        let answer =
            forAll
            ? try await api.deleteGroup(group.id, errorMessage: message)
            : try await api.leaveGroup(group.id, errorMessage: message)
        groups = answer.groups ?? groups?.filter { $0.id != group.id }
    }

    /// Everyone you know, from your groups and your friends; `groupId`'s own
    /// members left out when inviting to it (Venner passes none).
    func people(for groupId: String? = nil) -> [KnownPerson] {
        let mine = (groups ?? []).map { group in
            GroupMembers(
                id: group.id, name: group.name,
                members: group.members.map {
                    (profileId: $0.profileId, name: $0.name, isYou: $0.isYou, avatarUrl: $0.avatarUrl)
                })
        }
        return knownPeople(
            mine, except: groupId,
            friends: friends.map { (profileId: $0.profileId, name: $0.name, avatarUrl: $0.avatarUrl) })
    }

    func loadFriends() async {
        guard let api = await Native.api() else { return }
        if let answer = try? await api.friends() { FriendSharing.told(answer) }
    }

    /// Friends (#334), or a question between you; nil for neither.
    func share(_ profileId: String) -> CalendarShare? {
        friends.first { $0.profileId == profileId }?.share
    }

    /// How many friend requests are waiting for your answer.
    var shareAsks: Int { friends.filter { $0.share == .asks }.count }

    func friendsNow(_ now: [Friend]) {
        friends = now
        friendsRead = true
    }

    /// Friends put in it, others asked to be friends and come along (#334), emails invited.
    func invite(_ groupId: String, profileIds: [String], emails: [String]) async throws {
        let api = try await signedIn(CasyStrings.inviteSendFailed)
        groups = try await api.inviteMembers(
            groupId, profileIds: profileIds, emails: emails, errorMessage: CasyStrings.inviteSendFailed)
        // Those asked now say so everywhere.
        await loadFriends()
    }

    /// A fresh link: only a fingerprint is stored, so one can't be shown again.
    func makeLink(_ groupId: String) async throws -> InviteLink {
        let api = try await signedIn(CasyStrings.inviteLinkFailed)
        return try await api.makeInviteLink(groupId, errorMessage: CasyStrings.inviteLinkFailed)
    }

    /// A link anyone can open to become your friend (#226).
    func makeFriendLink() async throws -> InviteLink {
        let api = try await signedIn(CasyStrings.friendLinkFailed)
        return try await api.makeFriendLink(errorMessage: CasyStrings.friendLinkFailed)
    }

    /// No longer friends, whether or not you have a group together (#334).
    func removeFriend(_ profileId: String) async throws {
        let api = try await signedIn(CasyStrings.friendsFailed)
        FriendSharing.told(try await api.removeFriend(profileId, errorMessage: CasyStrings.friendsFailed))
    }

    /// A new group with you in it, then its picture, which needs the group to
    /// exist; without the picture the group is still made (`pictureLost`).
    func create(
        name: String, description: String, picture: String?
    ) async throws -> (id: String, pictureLost: Bool) {
        let api = try await signedIn(CasyStrings.newGroupFailed)
        let made = try await api.createGroup(
            name: name, description: description.isEmpty ? nil : description,
            errorMessage: CasyStrings.newGroupFailed)
        groups = made.groups
        guard let picture else { return (made.createdId, false) }
        do {
            _ = try await api.setGroupPicture(made.createdId, picture)
            await load()
            return (made.createdId, false)
        } catch {
            return (made.createdId, true)
        }
    }

    /// One group and its place in the list, which colours its letter as its row.
    func indexed(_ id: String) -> (group: CasyAPI.Group, index: Int)? {
        guard let index = groups?.firstIndex(where: { $0.id == id }), let groups else { return nil }
        return (groups[index], index)
    }

    /// Blind date (#311), your own choice for this group.
    func setPrimeDates(_ group: CasyAPI.Group, on: Bool) async throws {
        let api = try await signedIn(CasyStrings.groupPrimeFailed)
        groups = try await api.setPrimeDates(group.id, on: on, errorMessage: CasyStrings.groupPrimeFailed)
    }

    /// The group's home time zone (#94), by any member.
    func setTimeZone(_ group: CasyAPI.Group, to zone: String) async throws {
        let api = try await signedIn(CasyStrings.groupTimeZoneFailed)
        groups = try await api.setGroupTimeZone(group.id, to: zone, errorMessage: CasyStrings.groupTimeZoneFailed)
        // Planlæg searches in it from now on: its list read again.
        Task { await PlanModel.shared.loadGroups() }
    }

    /// Rediger gruppe's Gem: only what changed, one call each, as the web.
    /// The list is fetched again either way, as part may have been saved.
    func save(
        _ group: CasyAPI.Group, name: String, description: String, picture: PictureChange
    ) async throws {
        defer {
            Task {
                await load()
            }
        }
        let api = try await signedIn(CasyStrings.groupRenameFailed)
        if name != group.name {
            groups = try await api.renameGroup(group.id, to: name, errorMessage: CasyStrings.groupRenameFailed)
        }
        if description != (group.description ?? "") {
            groups = try await api.describeGroup(
                group.id, as: description, errorMessage: CasyStrings.groupDescribeFailed)
        }
        switch picture {
        case .keep: break
        case .set(let jpeg):
            _ = try await api.setGroupPicture(group.id, jpeg, errorMessage: CasyStrings.picturesSaveFailed)
        case .remove:
            try await api.removeGroupPicture(group.id, errorMessage: CasyStrings.picturesRemoveFailed)
        }
    }

    /// A report to us (#142), then blocking the member and leaving the group
    /// if those were switched on, in that order, as the web.
    func report(
        _ target: ReportTarget, reason: String, note: String, block member: String?,
        leave group: CasyAPI.Group?
    ) async throws {
        let api = try await signedIn(CasyStrings.reportFailed)
        try await api.report(target, reason: reason, note: note, errorMessage: CasyStrings.reportFailed)
        if let member {
            _ = try await api.blockPerson(member, errorMessage: CasyStrings.invitationsBlockFailed)
            // Blocking ends a friendship, and any question about one.
            await loadFriends()
        }
        if let group { try await remove(group, forAll: false) }
    }

    /// Yes: returns once you are in the group, throws with words to show.
    func accept(_ invitation: Invitation) async throws {
        let api = try await signedIn(CasyStrings.invitationsAnswerFailed)
        do {
            let answer = try await api.acceptInvitation(
                invitation.groupId, errorMessage: CasyStrings.invitationsAnswerFailed)
            if let joined = answer.groups { groups = joined }
            setInvitations(answer.invitations ?? invitationsWithout(invitation))
        } catch {
            await load()  // gone meanwhile (deleted, say): the fresh list drops it
            throw error
        }
    }

    func decline(_ invitation: Invitation) async throws {
        let api = try await signedIn(CasyStrings.invitationsAnswerFailed)
        do {
            setInvitations(
                try await api.declineInvitation(
                    invitation.groupId, errorMessage: CasyStrings.invitationsAnswerFailed))
        } catch {
            await load()
            throw error
        }
    }

    /// Blocks whoever sent it (#142): the invitation is declined, and none come from them again.
    func blockSender(of invitation: Invitation) async throws {
        let api = try await signedIn(CasyStrings.invitationsBlockFailed)
        let answer = try await api.blockInvitationSender(
            invitation.groupId, errorMessage: CasyStrings.invitationsBlockFailed)
        setInvitations(answer.invitations ?? invitationsWithout(invitation))
    }

    /// The client, or the screen's own words when the page hasn't lent a login.
    private func signedIn(_ message: String) async throws -> EdgeFunctions {
        if let api = await Native.api() { return api }
        throw NotSignedIn(errorDescription: message)
    }

    private func invitationsWithout(_ invitation: Invitation) -> [Invitation] {
        invitations.filter { $0.groupId != invitation.groupId }
    }

    private func setInvitations(_ list: [Invitation]) {
        invitations = list
        ProfileModel.shared.invitations = list.count
    }

}

/// What Rediger gruppe does with the picture: leaves it, sets a new one, or takes it away.
enum PictureChange: Equatable {
    case keep
    case set(String)
    case remove
}

private struct NotSignedIn: LocalizedError {
    let errorDescription: String?
}

/// Grupper (#198), pushed inside the Profil sheet: the invitations waiting for
/// an answer, then your groups (`PhoneGroupsContent` on the web), and making
/// a new one.
struct GroupsScreen: View {
    let leave: (LeavingProfile) -> Void

    private let model = GroupsModel.shared
    @Environment(\.closeSheet) private var closeSheet
    @State private var asking: CasyAPI.Group?
    @State private var making = false
    /// The group row swiped open: one at a time, as on the web.
    @State private var swiped: String?

    /// The web's PhoneGroupsContent (#281): the invitations, then your groups
    /// with Lav en gruppe last, as its ListGroups; each row led by its 40
    /// point picture, its line under it the members (you first) or who
    /// invited you and how many are in it.
    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if !model.invitations.isEmpty {
                    CardList(CasyStrings.invitationsTitle) {
                        ForEach(Array(model.invitations.enumerated()), id: \.element.id) { i, invitation in
                            NavigationLink {
                                InvitationScreen(invitation: invitation, leave: leave)
                            } label: {
                                CardRow(
                                    invitation.groupName,
                                    detail: [invitation.invitedBy, CasyStrings.members(invitation.memberCount)]
                                        .compactMap { $0 }.joined(separator: " · "),
                                    chevron: true
                                ) {
                                    Avatar(
                                        name: invitation.groupName, index: i, size: .row,
                                        url: invitation.pictureUrl.flatMap(URL.init(string:)))
                                }
                            }
                            .buttonStyle(.cardRow)
                        }
                    }
                }
                yourGroups
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .accessibilityIdentifier("groups.list")
        .casyPushedBar(CasyStrings.groupsTitle, close: CasyStrings.done, action: closeSheet)
        .task { await model.load() }
        .refreshable { await model.load() }
        .sheet(isPresented: $making) {
            NewGroupSheet()
                .nativeSheetLook(NativePreferences.shared)
        }
        .askFirst(
            isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil; swiped = nil } }),
            presenting: asking,
            words: {
                AskWords(
                    message: model.swipe(for: $0) == .deleteAlone
                        ? CasyStrings.groupLeaveSole($0.name, coming: $0.comingEvents)
                        : CasyStrings.groupsDeleteConfirm(
                            $0.name, members: $0.members.count, coming: $0.comingEvents),
                    confirm: CasyStrings.groupsDelete)
            }
        ) { model.leaveOrDelete($0) }
    }

    /// GroupList: loading and failing as a line of their own (mt-6), else
    /// the groups and Lav en gruppe, the footnote when there are none.
    @ViewBuilder private var yourGroups: some View {
        if let groups = model.groups {
            CardList(
                CasyStrings.groupsYours, footnote: groups.isEmpty ? CasyStrings.groupsEmpty : nil
            ) {
                ForEach(Array(groups.enumerated()), id: \.element.id) { i, group in
                    groupRow(group, index: i)
                }
                Button {
                    making = true
                } label: {
                    CardRow(CasyStrings.groupsMake, icon: "plus", tone: .primary)
                }
                .buttonStyle(.cardRow)
            }
            if let failure = model.failure {
                Notice(failure, tone: .error, bare: true).padding(.top, 12)
            }
        } else if model.loadFailed {
            Notice(CasyStrings.groupsLoadFailed, tone: .error, bare: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 24)
        } else {
            // 14 muted with a 16 point spinner, 8 between.
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(CasyStrings.groupsLoading)
                    .font(.casy(size: 14))
                    .foregroundStyle(Theme.mutedForeground.color)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 24)
        }
    }

    /// Opens the group's screen; swiped left, leaves or deletes it, as on the web (#223).
    private func groupRow(_ group: CasyAPI.Group, index: Int) -> some View {
        let busy = model.working.contains(group.id)
        let swipe = model.swipe(for: group)
        return SwipeReveal(
            swipe == .leave ? CasyStrings.groupsLeave : CasyStrings.groupsDelete,
            isOpen: Binding(
                get: { swiped == group.id },
                set: { open in swiped = open ? group.id : (swiped == group.id ? nil : swiped) }),
            onPress: {
                // Alone in it there is nobody to ask about, unless it has events coming (#320).
                let asked = swipe == .deleteForAll || (swipe == .deleteAlone && (group.comingEvents ?? 0) > 0)
                if asked { asking = group } else { model.leaveOrDelete(group) }
            }
        ) {
            NavigationLink {
                GroupScreen(groupId: group.id)
            } label: {
                CardRow(
                    group.name,
                    detail: memberLine(
                        group.members.map { (name: $0.name, isYou: $0.isYou) }, you: CasyStrings.groupsYou),
                    chevron: true
                ) {
                    Avatar(
                        name: group.name, index: index, size: .row,
                        url: group.pictureUrl.flatMap(URL.init(string:)))
                } trailing: {
                    if busy { ProgressView().controlSize(.small) }
                }
            }
            .buttonStyle(.cardRow)
            .disabled(busy)
        }
    }
}

/// An invitation by name (#224), pushed from its row: the invite page's
/// contents. Joining closes the sheet, as Færdig does (#230); declining or
/// blocking goes back to Grupper.
struct InvitationScreen: View {
    let invitation: Invitation
    let leave: (LeavingProfile) -> Void

    private enum Answer { case join, decline, block }

    private let model = GroupsModel.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.closeSheet) private var closeSheet
    @State private var answering: Answer?
    @State private var failure: String?
    @State private var about = false
    @State private var blockAfterAbout = false
    @State private var blocking = false

    /// The web's InvitationContent (#281): centred in the sheet, py-6, the
    /// group's picture (112, its letter 40, shadow-sm), 20 under it who
    /// invited you (15 medium muted), the name (28 bold, tight), what it is
    /// for (15), how many are in it so far (13 muted) with the ? beside it,
    /// then 32 under that the answers: Bliv medlem solid orange, Nej tak quiet.
    var body: some View {
        GeometryReader { outer in
            ScrollView {
                VStack(spacing: 0) {
                    Avatar(
                        name: invitation.groupName, index: 0, size: .hero,
                        url: invitation.pictureUrl.flatMap(URL.init(string:))
                    )
                    .shadow(color: .black.opacity(0.05), radius: 1, y: 1)
                    Text(
                        invitation.invitedBy.map(CasyStrings.invitationsInvitedBy)
                            ?? CasyStrings.invitationsInvitedTo
                    )
                    .font(.casy(size: 15, weight: .medium))
                    .foregroundStyle(Theme.mutedForeground.color)
                    .cssLineHeight(22.5, size: 15)
                    .padding(.top, 20)
                    Text(invitation.groupName)
                        .font(.casy(size: 28, weight: .bold))
                        .foregroundStyle(Theme.foreground.color)
                        .cssLineHeight(35, size: 28)
                        .padding(.top, 2)
                    if let description = invitation.groupDescription, !description.isEmpty {
                        Text(description)
                            .font(.casy(size: 15))
                            .foregroundStyle(Theme.foreground.color)
                            .cssLineHeight(22.5, size: 15)
                            .padding(.top, 8)
                    }
                    HStack(spacing: 8) {
                        Text(CasyStrings.invitationsMembersSoFar(invitation.memberCount))
                            .font(.casy(size: 13))
                            .foregroundStyle(Theme.mutedForeground.color)
                        aboutButton
                    }
                    .padding(.top, 8)
                    VStack(spacing: 8) {
                        FlowButton(kind: .solid, busy: answering == .join) {
                            answer(.join)
                        } label: {
                            Text(CasyStrings.invitationsJoin)
                        }
                        FlowButton(kind: .quiet, busy: answering == .decline) {
                            answer(.decline)
                        } label: {
                            Text(CasyStrings.invitationsNoThanks)
                        }
                        if let failure {
                            Notice(failure, tone: .error, bare: true).padding(.top, 4)
                        }
                    }
                    .disabled(answering != nil)
                    .padding(.top, 32)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 16)
                .padding(.vertical, 24)
                // Centred in the sheet, as the web's justify-center.
                .frame(minHeight: outer.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .accessibilityIdentifier("invitation.screen")
        .casyPushedBar(CasyStrings.invitationsTitle, close: CasyStrings.done, action: closeSheet)
        // The question waits for the ? panel to have gone: two can't show at once.
        .onChange(of: about) { _, open in
            if !open, blockAfterAbout {
                blockAfterAbout = false
                blocking = true
            }
        }
        .askFirst(
            AskWords(
                message: invitation.invitedBy.map(CasyStrings.invitationsBlockConfirm) ?? "",
                confirm: CasyStrings.invitationsBlock),
            isPresented: $blocking
        ) { answer(.block) }
    }

    /// What joining shares, behind the ?, and blocking the sender under it.
    private var aboutButton: some View {
        Button {
            about = true
        } label: {
            LucideIcon("circle-question-mark", size: 20)
                .foregroundStyle(Theme.primary.color)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle().inset(by: -12))
        }
        .accessibilityLabel(CasyStrings.invitationsAbout)
        .popover(isPresented: $about) {
            VStack(alignment: .leading, spacing: 16) {
                Text(CasyStrings.invitationsPrivacy)
                    .font(.casy(size: 15))
                    .foregroundStyle(Theme.foreground.color)
                    .fixedSize(horizontal: false, vertical: true)
                if invitation.invitedBy != nil {
                    Button(CasyStrings.invitationsBlockSender) {
                        blockAfterAbout = true
                        about = false
                    }
                    .font(.casy(size: 15, weight: .medium))
                    .foregroundStyle(Theme.red700.color)
                    .disabled(answering != nil)
                }
            }
            // Read as a paragraph, not centred like the screen under it.
            .multilineTextAlignment(.leading)
            .padding(20)
            .frame(idealWidth: 320)
            .presentationCompactAdaptation(.popover)
        }
    }

    private func answer(_ answer: Answer) {
        answering = answer
        failure = nil
        Task {
            defer { answering = nil }
            do {
                switch answer {
                case .join:
                    try await model.accept(invitation)
                    leave(.joined)
                case .decline:
                    try await model.decline(invitation)
                    dismiss()
                case .block:
                    try await model.blockSender(of: invitation)
                    dismiss()
                }
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}
