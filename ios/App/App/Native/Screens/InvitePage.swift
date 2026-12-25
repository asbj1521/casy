import CasyUI
import SwiftUI

/// What a link's page shows: read, or not to be read, and why.
enum InviteLoad<Shown> {
    case loading
    case shown(Shown)
    case broken(String)
}

/// The page an invite link (JoinScreen) and a friend link (FriendLinkScreen) land on, as
/// the web's InviteScreen.tsx on a phone: the header, and under it, centred, what is
/// offered, or a spinner while it is read, or why the link no longer works. `name` starts
/// the names the UI tests know it by.
struct InvitePage<Shown, Details: View>: View {
    let name: String
    let preferences: NativePreferences
    let signedIn: Bool
    let load: InviteLoad<Shown>
    let onChoose: (_ lang: String, _ theme: String) -> Void
    let home: () -> Void
    @ViewBuilder let details: (Shown) -> Details

    /// The web's InviteShell: the page's background, its header, and under it
    /// the invite centred (px-6, pt-4, the safe area or 24 under it).
    var body: some View {
        VStack(spacing: 0) {
            header
            GeometryReader { outer in
                ScrollView {
                    content
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 24)
                        .padding(.top, 16)
                        // The web's pb-[max(env(safe-area-inset-bottom),1.5rem)]: the
                        // safe area already lies under this, so only what 24 exceeds it by.
                        .padding(.bottom, max(0, 24 - outer.safeAreaInsets.bottom))
                        // Centred, as the web's justify-center.
                        .frame(minHeight: outer.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .background(Theme.background.color.ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("\(name).screen")
        .nativeSheetLook(preferences)
    }

    /// Signed in, the web's PhoneSubHeader: "‹ Hjem" (h-12, px-2; chevron 24,
    /// 15 orange). Signed out, its TopNav: only the language, on the right.
    private var header: some View {
        HStack(spacing: 0) {
            if signedIn {
                Button(action: home) {
                    HStack(spacing: 0) {
                        LucideIcon("chevron-left", size: 24)
                        Text(CasyStrings.joinHome).font(.system(size: 15))
                    }
                    .foregroundStyle(Theme.primary.color)
                    .padding(.vertical, 4)
                    .padding(.trailing, 8)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("\(name).home")
                Spacer()
            } else {
                Spacer()
                LanguageSwitch(lang: preferences.lang) { lang in
                    preferences.lang = lang
                    onChoose(lang, preferences.theme)
                }
            }
        }
        .padding(.horizontal, signedIn ? 8 : 16)
        .frame(height: 48)
    }

    @ViewBuilder private var content: some View {
        switch load {
        case .loading:
            // The web's InviteLoading: a spinner and the words, muted.
            HStack(spacing: 12) {
                ProgressView()
                Text(CasyStrings.joinOpening).cssLineHeight(24, size: 16)
            }
            .font(.system(size: 16))
            .foregroundStyle(Theme.mutedForeground.color)
        case .broken(let reason): broken(reason)
        case .shown(let shown): VStack(spacing: 0) { details(shown) }
        }
    }

    /// The web's InviteBroken: circle-x (48, red-600), the title (16 under, 17
    /// bold), why (8 under, 15 muted), and a glass capsule home (24 under).
    private func broken(_ reason: String) -> some View {
        VStack(spacing: 0) {
            LucideIcon("circle-x", size: 48)
                .foregroundStyle(Theme.red600.color)
                .frame(width: 48, height: 48)
            Text(CasyStrings.joinBroken)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Theme.foreground.color)
                // The body's 1.5, inherited: no line height of its own on the web.
                .cssLineHeight(25.5, size: 17)
                .padding(.top, 16)
            InviteText(CasyStrings.joinBrokenBody(reason), color: Theme.mutedForeground.color)
                .padding(.top, 8)
            Button(action: home) {
                Text(CasyStrings.joinGoToCasy)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.primary.color)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .casyGlass(in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("\(name).home")
            .padding(.top, 24)
        }
    }
}

/// A line of an invite's own text: 15, over as many lines as it takes.
struct InviteText: View {
    let words: String
    let color: Color

    init(_ words: String, color: Color = Theme.foreground.color) {
        self.words = words
        self.color = color
    }

    var body: some View {
        Text(words)
            .font(.system(size: 15))
            .foregroundStyle(color)
            .cssLineHeight(22.5, size: 15)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The picture of the group or the friend: the web's hero (112, shadow-sm).
struct InvitePicture: View {
    let name: String
    let url: String?

    var body: some View {
        Avatar(name: name, index: 0, size: .hero, url: url.flatMap(URL.init(string:)))
            .shadow(color: .black.opacity(0.05), radius: 1, y: 1)
    }
}

/// The web's InviteAction: the one solid orange answer, h-14, 17 bold white.
/// `busy` spins in it; `waiting` keeps it from being pressed.
struct InviteAnswer: View {
    let words: String
    let busy: Bool
    let waiting: Bool
    let action: () -> Void
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 56
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 17

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if busy { ProgressView().tint(.white) }
                Text(words)
            }
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: height)
            .background(Theme.cta.color, in: Capsule())
            .contentShape(Capsule())
            .opacity(waiting ? 0.6 : 1)
        }
        .buttonStyle(.plain)
        .disabled(waiting)
    }
}

/// One muted line (13) with the ? beside it, and what a yes shares behind it
/// (the web's HelpButton).
struct InviteAbout: View {
    let line: String
    let label: String
    let words: String
    @State private var open = false

    var body: some View {
        HStack(spacing: 8) {
            Text(line)
                .font(.system(size: 13))
                .foregroundStyle(Theme.mutedForeground.color)
            Button {
                open = true
            } label: {
                LucideIcon("circle-question-mark", size: 20)
                    .foregroundStyle(Theme.primary.color)
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle().inset(by: -12))
            }
            .accessibilityLabel(label)
            .popover(isPresented: $open) {
                Text(words)
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.foreground.color)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
                    .padding(20)
                    .frame(idealWidth: 320)
                    .presentationCompactAdaptation(.popover)
            }
        }
    }
}
