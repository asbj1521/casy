import CasyAPI
import CasyUI
import SwiftUI

/// How the friend link's page was left.
enum FriendLinkOutcome {
    /// Friends now: on to Venner in the Profil sheet, as the web goes to its friends screen.
    case added
    /// Signed out, a yes: an account first, then straight back in.
    case signUp
    /// Hjem, or Find en dag under a link that no longer works.
    case home
}

/// The page a friend link lands on (#226), the web's FriendLink on a phone:
/// laid out as an invite's (InvitePage), who is asking and the answer, tapping
/// it being the yes to being friends (#334), which shows each other when they
/// are busy. Shown before signing in: the link is all that proves you were
/// meant to see who made it.
struct FriendLinkScreen: View {
    let preferences: NativePreferences
    let token: String
    let signedIn: Bool
    /// Back from making the account, having said yes before: friends at once. Never from an
    /// address: anyone can write one.
    let saidYes: Bool
    let onChoose: (_ lang: String, _ theme: String) -> Void
    let finish: (FriendLinkOutcome) -> Void

    @State private var load: InviteLoad<FriendPreview> = .loading
    @State private var adding = false
    @State private var failure: String?

    var body: some View {
        InvitePage(
            name: "friendLink", preferences: preferences, signedIn: signedIn, load: load, onChoose: onChoose,
            home: { finish(.home) }
        ) { preview in details(preview.friend) }
        .task { await open() }
    }

    /// The web's FriendLink: the picture, who asks (20 under, 28 bold,
    /// leading-tight), what a yes shows of each other, never behind a ? (15);
    /// signed out what we are (16 under, 15); 32 under it the answer.
    @ViewBuilder private func details(_ friend: FriendPreview.Person) -> some View {
        InvitePicture(name: friend.name ?? "?", url: friend.avatarUrl)
        Text(friend.name.map(CasyStrings.friendLinkAsks) ?? CasyStrings.friendLinkAsksAnon)
            .font(.casy(size: 28, weight: .bold))
            .foregroundStyle(Theme.foreground.color)
            .cssLineHeight(35, size: 28)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 20)
        InviteText(CasyStrings.sharePromise).padding(.top, 8)
        if !signedIn { InviteText(CasyStrings.joinWhatIsCasy).padding(.top, 16) }
        VStack(spacing: 8) {
            InviteAnswer(words: CasyStrings.friendLinkAccept, busy: adding, waiting: adding) {
                if signedIn { add() } else { finish(.signUp) }
            }
            .accessibilityIdentifier("friendLink.answer")
            if let failure { Notice(failure, tone: .error, bare: true).padding(.top, 4) }
        }
        .padding(.top, 32)
    }

    private func open() async {
        guard let api = await Native.publicApi() else {
            load = .broken(CasyStrings.friendLinkFailed)
            return
        }
        do {
            load = .shown(try await api.previewFriend(token, errorMessage: CasyStrings.friendLinkFailed))
            if saidYes, signedIn { add() }
        } catch {
            load = .broken(error.localizedDescription)
        }
    }

    private func add() {
        adding = true
        failure = nil
        Task {
            defer { adding = false }
            do {
                guard let api = await Native.api() else { throw APIError.unreadable(CasyStrings.friendLinkFailed) }
                FriendSharing.told(
                    try await api.addFriend(token, share: true, errorMessage: CasyStrings.friendLinkFailed))
                finish(.added)
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}
