import CasyAPI
import CasyUI
import SwiftUI

/// How the friend link's page was left.
enum FriendLinkOutcome {
    /// Friends now: on to Venner in the Profil sheet, as the web goes to its friends screen.
    case added
    /// Signed out, a yes: an account first, then straight back in, with what was said to.
    case signUp(share: Bool)
    /// Hjem, or Find en dag under a link that no longer works.
    case home
}

/// The page a friend link lands on (#226), the web's FriendLink on a phone:
/// laid out as an invite's (InvitePage), who is asking and
/// the answer, tapping it being the yes, to sharing calendars too when the link
/// says so (#306), with Kun venner under it. Shown before signing in: the link
/// is all that proves you were meant to see who made it.
struct FriendLinkScreen: View {
    let preferences: NativePreferences
    let token: String
    let signedIn: Bool
    /// Back from making the account, having said yes before: friends at once, and whether to
    /// sharing calendars too. Never from an address: anyone can write one.
    let said: Yes?
    let onChoose: (_ lang: String, _ theme: String) -> Void
    let finish: (FriendLinkOutcome) -> Void

    struct Yes { let share: Bool }

    @State private var load: InviteLoad<FriendPreview> = .loading
    /// What is being said yes to: with calendars, or friends only.
    @State private var adding: Bool?
    @State private var failure: String?

    var body: some View {
        InvitePage(
            name: "friendLink", preferences: preferences, signedIn: signedIn, load: load, onChoose: onChoose,
            home: { finish(.home) }
        ) { preview in details(preview.friend, shares: preview.shares == true) }
        .task { await open() }
    }

    /// The web's FriendLink: the picture, who asks (20 under, 28 bold,
    /// leading-tight), what for (8 under, 13 muted) with the ? beside it, or
    /// what a yes shares, never behind a ? (15); signed out what we are (16
    /// under, 15); 32 under it the answer.
    @ViewBuilder private func details(_ friend: FriendPreview.Person, shares: Bool) -> some View {
        InvitePicture(name: friend.name ?? "?", url: friend.avatarUrl)
        Text(asks(friend.name, shares: shares))
            .font(.system(size: 28, weight: .bold))
            .foregroundStyle(Theme.foreground.color)
            .cssLineHeight(35, size: 28)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 20)
        if shares {
            InviteText(CasyStrings.sharePromise).padding(.top, 8)
        } else {
            InviteAbout(
                line: CasyStrings.friendLinkDetail, label: CasyStrings.friendLinkAbout,
                words: CasyStrings.friendLinkPromise
            )
            .padding(.top, 8)
        }
        if !signedIn { InviteText(CasyStrings.joinWhatIsCasy).padding(.top, 16) }
        VStack(spacing: 8) {
            InviteAnswer(
                words: shares ? CasyStrings.friendLinkAcceptShare : CasyStrings.friendLinkAccept,
                busy: adding == shares, waiting: adding != nil
            ) { yes(share: shares) }
            .accessibilityIdentifier("friendLink.answer")
            if shares {
                FlowButton(kind: .quiet, busy: adding == false) {
                    yes(share: false)
                } label: {
                    Text(CasyStrings.friendLinkFriendsOnly)
                }
                .disabled(adding != nil)
                .accessibilityIdentifier("friendLink.friendsOnly")
            }
            if let failure { Notice(failure, tone: .error, bare: true).padding(.top, 4) }
        }
        .padding(.top, 32)
    }

    private func yes(share: Bool) {
        if signedIn { add(share: share) } else { finish(.signUp(share: share)) }
    }

    private func asks(_ name: String?, shares: Bool) -> String {
        guard let name else { return shares ? CasyStrings.friendLinkAsksShareAnon : CasyStrings.friendLinkAsksAnon }
        return shares ? CasyStrings.friendLinkAsksShare(name) : CasyStrings.friendLinkAsks(name)
    }

    private func open() async {
        guard let api = await Native.publicApi() else {
            load = .broken(CasyStrings.friendLinkFailed)
            return
        }
        do {
            let preview = try await api.previewFriend(token, errorMessage: CasyStrings.friendLinkFailed)
            load = .shown(preview)
            if let said, signedIn { add(share: said.share && preview.shares == true) }
        } catch {
            load = .broken(error.localizedDescription)
        }
    }

    private func add(share: Bool) {
        adding = share
        failure = nil
        Task {
            defer { adding = nil }
            do {
                guard let api = await Native.api() else { throw APIError.unreadable(CasyStrings.friendLinkFailed) }
                FriendSharing.told(
                    try await api.addFriend(token, share: share, errorMessage: CasyStrings.friendLinkFailed))
                finish(.added)
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}
