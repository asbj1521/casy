import CasyAPI
import CasyUI
import SwiftUI

/// What the invite page hands back to the page when it leaves (#282).
enum JoinOutcome {
    /// Joined: the page goes home, and it is the moment to offer notifications.
    case joined
    /// Already a member: into the group itself, in the Profil sheet.
    case group(String)
    /// Signed out, Bliv medlem: an account first, then straight back in.
    case signUp
    /// Hjem, or Find en dag under a link that no longer works.
    case home
}

/// The page an invite link lands on, as the web's JoinGroup on a phone
/// (`PhoneJoin`, InviteScreen.tsx, #224): what you are joining and who else
/// is in it, shown before signing in (the link is all that proves you were
/// meant to see it), then the one answer. Signed out it says in one line what
/// we are, and Bliv medlem makes the account first and comes back joining
/// (`autoJoin`, the web's `?join=1`).
struct JoinScreen: View {
    let preferences: NativePreferences
    let token: String
    let signedIn: Bool
    /// Back from making the account, having said yes before: joined at once.
    let autoJoin: Bool
    let onChoose: (_ lang: String, _ theme: String) -> Void
    let finish: (JoinOutcome) -> Void

    private struct Offer {
        let group: InvitePreview.InvitedGroup
        let alreadyIn: Bool
    }

    @State private var load: InviteLoad<Offer> = .loading
    @State private var joining = false
    @State private var failure: String?

    var body: some View {
        InvitePage(
            name: "join", preferences: preferences, signedIn: signedIn, load: load, onChoose: onChoose,
            home: { finish(.home) }
        ) { offer in details(offer.group, alreadyIn: offer.alreadyIn) }
        .task { await open() }
    }

    /// The web's InviteDetails, value for value as the invitation screen's
    /// (InvitationScreen): the picture, who invited you (20 under, 15 medium
    /// muted), the name (28 bold), what it is for (15), the members so far
    /// with the ? beside it; a note (16 under, 15); 32 under it the answer.
    @ViewBuilder private func details(_ group: InvitePreview.InvitedGroup, alreadyIn: Bool) -> some View {
        InvitePicture(name: group.name, url: group.pictureUrl)
        Text(group.invitedBy.map(CasyStrings.invitationsInvitedBy) ?? CasyStrings.invitationsInvitedTo)
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(Theme.mutedForeground.color)
            .cssLineHeight(22.5, size: 15)
            .padding(.top, 20)
        Text(group.name)
            .font(.system(size: 28, weight: .bold))
            .foregroundStyle(Theme.foreground.color)
            .cssLineHeight(35, size: 28)
            .padding(.top, 2)
        if let description = group.description, !description.isEmpty {
            InviteText(description).padding(.top, 8)
        }
        InviteAbout(
            line: CasyStrings.invitationsMembersSoFar(group.memberCount), label: CasyStrings.invitationsAbout,
            words: CasyStrings.invitationsPrivacy
        )
        .padding(.top, 8)
        if let note = alreadyIn ? CasyStrings.joinAlreadyIn : signedIn ? nil : CasyStrings.joinWhatIsCasy {
            InviteText(note).padding(.top, 16)
        }
        VStack(spacing: 8) {
            InviteAnswer(
                words: alreadyIn ? CasyStrings.joinToGroup : CasyStrings.invitationsJoin, busy: joining, waiting: joining
            ) {
                if alreadyIn { finish(.group(group.id)) } else if signedIn { join() } else { finish(.signUp) }
            }
            .accessibilityIdentifier("join.answer")
            if let failure { Notice(failure, tone: .error, bare: true).padding(.top, 4) }
        }
        .padding(.top, 32)
    }

    /// The invite, and whether you are in it already (signed in: your groups,
    /// so a member is never offered Bliv medlem, #244). Back from making an
    /// account, the yes said before is carried out at once.
    private func open() async {
        guard let api = await Native.publicApi() else {
            load = .broken(CasyStrings.joinPreviewFailed)
            return
        }
        do {
            let group = try await api.previewInvite(token, errorMessage: CasyStrings.joinPreviewFailed).group
            var alreadyIn = false
            if signedIn {
                let mine = try await api.groups(errorMessage: CasyStrings.groupsLoadFailed)
                alreadyIn = mine.contains { $0.id == group.id }
            }
            load = .shown(Offer(group: group, alreadyIn: alreadyIn))
            if autoJoin, signedIn, !alreadyIn { join() }
        } catch {
            load = .broken(error.localizedDescription)
        }
    }

    private func join() {
        joining = true
        failure = nil
        Task {
            defer { joining = false }
            do {
                guard let api = await Native.api() else { throw APIError.unreadable(CasyStrings.joinJoinFailed) }
                _ = try await api.joinByLink(token, errorMessage: CasyStrings.joinJoinFailed)
                finish(.joined)
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}
