import CasyAPI
import CasyCore
import CasyUI
import SwiftUI

/// Being friends (#306, #334): one yes, both ways. Friends see when each other is busy, never
/// with what, and can put each other in groups. The asking, and everyone who shows a friend
/// told what came of it.
@MainActor
enum FriendSharing {
    /// Asks them to be friends, and to come along in a group; a friend is put in it at once.
    /// Someone who has asked you already has your yes by it.
    static func ask(_ profileId: String, bringTo groupId: String? = nil) async throws {
        let api = try await signedIn(CasyStrings.shareFailed)
        told(try await api.askToShare(profileId, groupId: groupId, errorMessage: CasyStrings.shareFailed))
        if groupId != nil { await GroupsModel.shared.load() }
    }

    /// Your answer; `groupId` is the group you were shown that a yes puts you in: the one you are
    /// in now, to open, or why you aren't.
    static func answer(_ profileId: String, yes: Bool, groupId: String?) async throws -> FriendsAnswer {
        let api = try await signedIn(CasyStrings.shareAnswerFailed)
        do {
            let answer = try await api.answerShare(
                profileId, yes: yes, groupId: groupId, errorMessage: CasyStrings.shareAnswerFailed)
            // The group known before anyone goes to it.
            if answer.joinedId != nil || answer.missed != nil { await GroupsModel.shared.load() }
            told(answer.friends ?? [])
            return answer
        } catch {
            // Gone meanwhile (they removed you, say): the fresh list drops it.
            await read()
            throw error
        }
    }

    /// Your own question taken back.
    static func takeBack(_ profileId: String) async throws {
        let api = try await signedIn(CasyStrings.shareWithdrawFailed)
        do {
            told(try await api.takeBackAsk(profileId, errorMessage: CasyStrings.shareWithdrawFailed))
        } catch {
            // They have just said yes, say: the fresh list shows it.
            await read()
            throw error
        }
    }

    static func read() async {
        if let friends = try? await Native.api()?.friends() { told(friends) }
    }

    private static func signedIn(_ message: String) async throws -> EdgeFunctions {
        if let api = await Native.api() { return api }
        throw APIError.failed(status: 401, message: message)
    }

    /// Your friends as the server has them now.
    static func told(_ friends: [Friend]) {
        GroupsModel.shared.friendsNow(friends)
        PlanModel.shared.friendsNow(friends)
        TogetherModel.shared.friendsNow(friends)
    }
}

/// Under Planlæg's people: whose time isn't known, as they are no longer friends with you, and
/// Spørg. The dates can be sent to them all the same.
struct PlanUnknownRow: View {
    private let model = PlanModel.shared
    @State private var asking: [Friend] = []
    @State private var answering: Friend?

    private var lang: Lang { CasyStrings.language == "en" ? .en : .da }

    var body: some View {
        let unknown = model.unknown
        if !unknown.isEmpty {
            let toAsk = model.friendsToAsk
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                LucideIcon("eye-off", size: 14)
                    .foregroundStyle(Theme.mutedForeground.color)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 }
                    .accessibilityHidden(true)
                Text(CasyStrings.planUnknown(nameList(unknown.map(\.name), lang)))
                    .font(.casy(size: 13))
                    .foregroundStyle(Theme.mutedForeground.color)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("plan.unknown")
                // One who has asked you already gets your answer instead.
                let waiting = toAsk.first { $0.share == .asks }
                if !toAsk.isEmpty {
                    Button {
                        if let waiting { answering = waiting } else { asking = toAsk }
                    } label: {
                        Text(waiting == nil ? CasyStrings.shareAsk : CasyStrings.shareAnswer)
                            .font(.casy(size: 13, weight: .medium))
                            .foregroundStyle(Theme.primary.color)
                            .frame(minHeight: 28)
                            .contentShape(Rectangle().inset(by: -8))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("plan.askToShare")
                } else if model.askedToShare {
                    Text(CasyStrings.shareAsked)
                        .font(.casy(size: 13, weight: .medium))
                        .foregroundStyle(Theme.mutedForeground.color)
                        // As tall as Spørg was, so nothing under it moves.
                        .frame(minHeight: 28)
                        .accessibilityIdentifier("plan.asked")
                }
            }
            .padding(.horizontal, 4)
            .padding(.top, 8)
            // What a yes means for you both, said before anyone is asked.
            .askFirst(
                isPresented: Binding(get: { !asking.isEmpty }, set: { if !$0 { asking = [] } }),
                presenting: asking,
                words: { asked in
                    AskWords(
                        title: CasyStrings.friendLinkAccept,
                        message: asked.count == 1
                            ? CasyStrings.friendRequestPromise(asked[0].name) : CasyStrings.shareAskMany,
                        confirm: CasyStrings.shareAsk, danger: false)
                }
            ) { asked in for friend in asked { try await FriendSharing.ask(friend.profileId) } }
            .sheet(item: $answering) { friend in
                FriendAnswerSheet(friend: friend)
                    .nativeSheetLook(NativePreferences.shared)
            }
        }
    }
}

/// Asking somebody to be friends (#334), with one of your groups along if you like: one yes to
/// both. For a friend, only which group to put them in, where they are at once.
struct AskFriendSheet: View {
    let person: Someone

    private let model = GroupsModel.shared
    @Environment(\.dismiss) private var dismiss
    @State private var group: String?
    @State private var name = ""
    @State private var asking = false
    @State private var failure: String?
    @State private var height: CGFloat = 420

    private var isFriend: Bool { model.share(person.id) == .on }
    private var called: String { model.face(person).first }
    /// Your groups they aren't in.
    private var groups: [CasyAPI.Group] {
        (model.groups ?? []).filter { group in !group.members.contains { $0.profileId == person.id } }
    }
    /// A stranger is asked by a name, never by the start of an email address.
    private var needsName: Bool {
        ProfileModel.shared.whoAmI?.needsName == true && !model.people().contains { $0.profileId == person.id }
    }
    private var ownName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 0) {
                        TogetherFace(person: model.face(person), size: 96, ring: true)
                        Text(verbatim: person.name)
                            .font(.casy(size: 24, weight: .bold))
                            .foregroundStyle(Theme.foreground.color)
                            .multilineTextAlignment(.center)
                            .padding(.top, 12)
                            .accessibilityAddTraits(.isHeader)
                        if person.mutual > 0 {
                            Text(CasyStrings.friendsMutual(person.mutual))
                                .font(.casy(size: 15))
                                .foregroundStyle(Theme.mutedForeground.color)
                                .padding(.top, 2)
                        }
                        if needsName { yourName }
                        if groups.isEmpty {
                            promise.padding(.top, 16)
                        } else {
                            CardList(CasyStrings.friendRequestBringAlong) {
                                ForEach(Array(groups.enumerated()), id: \.element.id) { i, option in
                                    PickRow(
                                        label: option.name, detail: CasyStrings.members(option.members.count),
                                        picked: group == option.id,
                                        action: { group = group == option.id ? nil : option.id }
                                    ) {
                                        Avatar(
                                            name: option.name, index: i, size: .row,
                                            url: option.pictureUrl.flatMap(URL.init(string:)))
                                    }
                                    .accessibilityIdentifier("ask.group.\(option.name)")
                                }
                            }
                            promise.padding(.top, 6)
                        }
                        if let failure { Notice(failure, tone: .error).padding(.top, 12) }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                }
                .scrollBounceBehavior(.basedOnSize)
                .accessibilityIdentifier("ask.screen")
                FlowButton(busy: asking, action: ask) {
                    Text(isFriend ? CasyStrings.friendRequestAdd(called) : CasyStrings.friendRequestAsk(called))
                }
                .disabled(isFriend ? group == nil : needsName && ownName.isEmpty)
                .accessibilityIdentifier("ask.send")
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 8)
            }
            .casySheetBar(
                isFriend ? CasyStrings.friendsAddToGroup : CasyStrings.friendRequestAskTitle,
                close: CasyStrings.cancel, disabled: asking
            ) { dismiss() }
        }
        .sheetFits(height)
        .interactiveDismissDisabled(asking)
        .task { if model.groups == nil { await model.load() } }
    }

    private var promise: some View {
        Text(isFriend ? CasyStrings.friendRequestAddPromise(called) : CasyStrings.friendRequestPromise(called))
            .font(.casy(size: 12))
            .foregroundStyle(Theme.mutedForeground.color)
            .cssLineHeight(16, size: 12)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
    }

    private var yourName: some View {
        VStack(alignment: .leading, spacing: 6) {
            CasyField(CasyStrings.friendRequestYourName, text: $name)
                .textContentType(.name)
                .accessibilityIdentifier("ask.name")
                .onChange(of: name) { _, now in
                    if now.count > ProfileModel.maxName { name = String(now.prefix(ProfileModel.maxName)) }
                }
            Text(CasyStrings.friendRequestYourNameHelp(called))
                .font(.casy(size: 12))
                .foregroundStyle(Theme.mutedForeground.color)
                .padding(.horizontal, 16)
        }
        .padding(.top, 24)
    }

    private func ask() {
        asking = true
        failure = nil
        Task {
            defer { asking = false }
            do {
                if needsName { try await ProfileModel.shared.setName(ownName) }
                try await FriendSharing.ask(person.id, bringTo: group)
                dismiss()
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}

/// Somebody wants to be friends (#334): what a yes means, the group it puts you in, and the
/// answer. Over Venner, a group or Planlæg.
struct FriendAnswerSheet: View {
    let friend: Friend
    /// The group a yes put you in, to open once this has closed.
    var joined: (String) -> Void = { _ in }

    private let model = GroupsModel.shared
    @Environment(\.dismiss) private var dismiss
    @State private var answering: Bool?
    /// Friends now, but not in the group: said instead of closing.
    @State private var missed: String?
    @State private var failure: String?
    @State private var reporting = false
    @State private var height: CGFloat = 520

    private var asks: Bool { model.share(friend.profileId) == .asks }

    var body: some View {
        let face = model.face(Someone(friend))
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 0) {
                        TogetherFace(person: face, size: 112, ring: true)
                        Text(missed == nil ? CasyStrings.friendRequestWants(face.first) : CasyStrings.friendRequestFriendsNow)
                            .font(.casy(size: 26, weight: .bold))
                            .foregroundStyle(Theme.foreground.color)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 20)
                            .accessibilityAddTraits(.isHeader)
                        if let group = friend.group {
                            CardList {
                                CardRow(
                                    joins(group), detail: missed == nil ? members(of: group) : nil, wrap: true
                                ) {
                                    Avatar(
                                        name: group.name, index: 0, size: .row,
                                        url: group.pictureUrl.flatMap(URL.init(string:)))
                                }
                                .accessibilityElement(children: .combine)
                                .accessibilityIdentifier("answer.group")
                            }
                        }
                        if missed == nil { terms(face.first) }
                        if let failure { Notice(failure, tone: .error).padding(.top, 8) }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                }
                .scrollBounceBehavior(.basedOnSize)
                .accessibilityIdentifier("share.screen")
                if missed == nil { answers }
            }
            .casySheetBar(CasyStrings.friendRequestTitle, close: CasyStrings.close, disabled: answering != nil) {
                dismiss()
            }
        }
        .sheetFits(height, chrome: missed == nil ? 210 : 90)
        .interactiveDismissDisabled(answering != nil)
        .sheet(isPresented: $reporting) {
            ReportSheet(asker: friend)
                .nativeSheetLook(NativePreferences.shared)
        }
        // Blocked from here, or no longer asking: nothing left to answer.
        .onChange(of: asks || reporting || answering != nil || missed != nil) { _, open in if !open { dismiss() } }
    }

    /// What a yes means, and the way out for one you don't know.
    @ViewBuilder private func terms(_ name: String) -> some View {
        CardList(footnote: CasyStrings.shareNoIsQuiet(name)) {
            CardRow(
                CasyStrings.friendRequestSee, icon: "calendar",
                detail: CasyStrings.friendRequestSeeNever, wrap: true)
            CardRow(
                CasyStrings.friendRequestAddEachOther, icon: "plus",
                detail: CasyStrings.friendRequestAddEachOtherTold, wrap: true)
        }
        Button(CasyStrings.reportOrBlock) { reporting = true }
            .buttonStyle(.plain)
            .font(.casy(size: 15, weight: .medium))
            .foregroundStyle(Theme.red600.color)
            .frame(minHeight: 44)
            .padding(.top, 8)
            .accessibilityIdentifier("answer.report")
    }

    private var answers: some View {
        VStack(spacing: 8) {
            FlowButton(busy: answering == true) { answer(true) } label: {
                Text(CasyStrings.friendLinkAccept)
            }
            .accessibilityIdentifier("share.yes")
            FlowButton(kind: .quiet, busy: answering == false) { answer(false) } label: {
                Text(CasyStrings.invitationsNoThanks)
            }
            .accessibilityIdentifier("share.no")
        }
        .disabled(answering != nil)
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    /// The group a yes puts you in, or why it didn't.
    private func joins(_ group: Friend.OfferedGroup) -> String {
        switch missed {
        case nil: CasyStrings.friendRequestJoins(group.name)
        case "full": CasyStrings.friendRequestGroupFull(group.name)
        default: CasyStrings.friendRequestGroupWaits(group.name)
        }
    }

    /// "6 medlemmer, 2 af dem er dine venner".
    private func members(of group: Friend.OfferedGroup) -> String {
        [CasyStrings.members(group.memberCount), group.friends > 0 ? CasyStrings.friendRequestJoinsFriends(group.friends) : nil]
            .compactMap { $0 }.joined(separator: ", ")
    }

    private func answer(_ yes: Bool) {
        answering = yes
        failure = nil
        Task {
            defer { answering = nil }
            do {
                let answer = try await FriendSharing.answer(friend.profileId, yes: yes, groupId: friend.group?.id)
                missed = answer.missed
                if let group = answer.joinedId { joined(group) }
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}
