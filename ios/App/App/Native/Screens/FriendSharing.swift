import CasyAPI
import CasyCore
import CasyUI
import SwiftUI

/// Sharing calendars with a friend (#306): one yes, both ways. The asking, and
/// everyone who shows a friend told what came of it.
@MainActor
enum FriendSharing {
    /// Asks each of them; someone who has asked you already has your yes by it.
    static func ask(_ profileIds: [String]) async throws {
        let api = try await signedIn(CasyStrings.shareFailed)
        for id in profileIds {
            told(try await api.askToShare(id, errorMessage: CasyStrings.shareFailed))
        }
    }

    static func answer(_ profileId: String, yes: Bool) async throws {
        let api = try await signedIn(CasyStrings.shareAnswerFailed)
        do {
            told(try await api.answerShare(profileId, yes: yes, errorMessage: CasyStrings.shareAnswerFailed).friends ?? [])
        } catch {
            // Gone meanwhile (they removed you, say): the fresh list drops it.
            await read()
            throw error
        }
    }

    static func stop(_ profileId: String) async throws {
        let api = try await signedIn(CasyStrings.shareStopFailed)
        told(try await api.stopSharing(profileId, errorMessage: CasyStrings.shareStopFailed))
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
        GroupsModel.shared.friendsAdded(friends)
        PlanModel.shared.friendsNow(friends)
        TogetherModel.shared.friendsNow(friends)
    }
}

extension View {
    /// What a yes means for you both, said before anyone is asked.
    func asksToShare(_ friends: Binding<[Friend]>) -> some View {
        askFirst(
            isPresented: Binding(get: { !friends.wrappedValue.isEmpty }, set: { if !$0 { friends.wrappedValue = [] } }),
            presenting: friends.wrappedValue,
            words: { asked in
                AskWords(
                    title: CasyStrings.shareTitle,
                    message: asked.count == 1 ? CasyStrings.shareAskOne(asked[0].name) : CasyStrings.shareAskMany,
                    confirm: CasyStrings.shareAsk, danger: false)
            }
        ) { asked in try await FriendSharing.ask(asked.map(\.profileId)) }
    }
}

/// Under Planlæg's people: whose time isn't known, as they don't share calendars
/// with you, and Spørg. The dates can be sent to them all the same.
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
            .asksToShare($asking)
            .sheet(item: $answering) { friend in
                ShareAnswerSheet(friend: friend)
                    .nativeSheetLook(NativePreferences.shared)
            }
        }
    }
}

/// A friend asks to share calendars: what a yes means for you both, and the
/// answer. Pushed from Venner, or a sheet of its own over Planlæg.
struct ShareAnswerScreen: View {
    let friend: Friend
    let answered: () -> Void

    @State private var answering: Bool?
    @State private var failure: String?

    /// Laid out as an invitation to a group (InvitationScreen).
    var body: some View {
        VStack(spacing: 0) {
            // Their face as in Venner and the shared calendar.
            if let face = GroupsModel.shared.faces().first(where: { $0.id == friend.profileId }) {
                TogetherFace(person: face, size: 112, ring: true)
            }
            Text(CasyStrings.shareWants(friend.name))
                .font(.casy(size: 22, weight: .bold))
                .foregroundStyle(Theme.foreground.color)
                .padding(.top, 20)
            Text(CasyStrings.sharePromise)
                .font(.casy(size: 15))
                .foregroundStyle(Theme.foreground.color)
                .cssLineHeight(22.5, size: 15)
                .padding(.top, 8)
            VStack(spacing: 8) {
                FlowButton(kind: .solid, busy: answering == true) { answer(true) } label: {
                    Text(CasyStrings.shareTitle)
                }
                .accessibilityIdentifier("share.yes")
                FlowButton(kind: .quiet, busy: answering == false) { answer(false) } label: {
                    Text(CasyStrings.invitationsNoThanks)
                }
                .accessibilityIdentifier("share.no")
                if let failure {
                    Notice(failure, tone: .error, bare: true).padding(.top, 4)
                }
                Text(CasyStrings.shareNoIsQuiet(friend.name))
                    .font(.casy(size: 12))
                    .foregroundStyle(Theme.mutedForeground.color)
                    .padding(.top, 4)
            }
            .disabled(answering != nil)
            .padding(.top, 32)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.vertical, 24)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("share.screen")
    }

    private func answer(_ yes: Bool) {
        answering = yes
        failure = nil
        Task {
            defer { answering = nil }
            do {
                try await FriendSharing.answer(friend.profileId, yes: yes)
                answered()
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}

/// The same over Planlæg, as tall as it needs.
struct ShareAnswerSheet: View {
    let friend: Friend
    @Environment(\.dismiss) private var dismiss
    @State private var height: CGFloat = 420

    var body: some View {
        NavigationStack {
            ScrollView {
                ShareAnswerScreen(friend: friend) { dismiss() }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .casySheetBar(CasyStrings.shareTitle, close: CasyStrings.cancel) { dismiss() }
        }
        .sheetFits(height, chrome: 70)
    }
}
