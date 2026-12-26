import CasyAPI
import CasyCore
import CasyUI
import SwiftUI

/// Told once that people find each other by name (#334), and findable from the moment it is
/// read: what is new for an account from before friends, the name to be found by for a new
/// one. There is one way on, so nothing puts it away but a failure (`Asks.friends`).
struct FriendsNewsSheet: View {
    let leave: (LeavingProfile) -> Void
    let onDone: () -> Void

    private let profile = ProfileModel.shared
    private let model = GroupsModel.shared
    // As it was opened: being told changes the answer while the sheet slides away.
    @State private var before = ProfileModel.shared.whoAmI?.beforeFriends == true
    @State private var unnamed = ProfileModel.shared.whoAmI?.needsName == true
    @State private var name = ProfileModel.shared.whoAmI.map { $0.needsName == true ? "" : $0.name } ?? ""
    @State private var saving = false
    @State private var failure: String?

    @Environment(\.fitSheet) private var fitSheet
    @State private var bar: CGFloat = 0
    @State private var content: CGFloat = 0
    @State private var button: CGFloat = 0

    /// As many faces as there is room for beside each other.
    private static let faces = 5

    private var ownName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// Your friends among those you are in a group with.
    private var mates: [TogetherPerson] {
        let together = Set(model.people().filter { !$0.groupNames.isEmpty }.map(\.profileId))
        return model.faces().filter { together.contains($0.id) && model.share($0.id) == .on }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 0) {
                        if before {
                            if !mates.isEmpty { friends(mates) }
                        } else {
                            picture
                        }
                        if !before || unnamed { yourName }
                        if before { whatIsNew }
                        promise
                        if let failure = failure ?? profile.failure {
                            Notice(failure, tone: .error).padding(.top, 12)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { content = $0 }
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollDismissesKeyboard(.interactively)
                FlowButton(busy: saving, action: tell) { Text(CasyStrings.friendsNewsNext) }
                    .disabled(ownName.isEmpty)
                    .accessibilityIdentifier("friendsNews.next")
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { button = $0 }
            }
            // Never less than it was: the keyboard lifts the sheet, which shrinks the bar, and a
            // sheet made shorter for that would come down and grow it again, without end.
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { bar = max(bar, $0) }
            .onChange(of: bar + content + button, initial: true) { _, height in
                if bar > 0, content > 0, button > 0 { fitSheet(height) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("friendsNews.screen")
            .casySheetBar(
                before ? CasyStrings.friendsNewsTitle : CasyStrings.friendsNewsNewTitle,
                // Only after a failure is there anything to put away.
                close: failure == nil ? "" : CasyStrings.pushAskLater, disabled: failure == nil || saving,
                action: onDone)
            .pageLinks(leave: leave)
        }
    }

    /// Those you became friends with, all at once, for being in a group together.
    private func friends(_ mates: [TogetherPerson]) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: -12) {
                ForEach(mates.prefix(Self.faces)) { mate in
                    TogetherFace(person: mate, size: 64)
                        .padding(2)
                        .background(Theme.background.color, in: Circle())
                }
            }
            Text(Self.now(mates.map(\.first)))
                .font(.casy(size: 22, weight: .bold))
                .foregroundStyle(Theme.foreground.color)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
                .accessibilityAddTraits(.isHeader)
            Text(CasyStrings.friendsNewsTogether)
                .font(.casy(size: 15))
                .foregroundStyle(Theme.mutedForeground.color)
                .padding(.top, 4)
        }
        .padding(.top, 8)
    }

    /// "Alma, Bo og 3 andre er nu dine venner": three by name, or two and how many more.
    private static func now(_ names: [String]) -> String {
        switch names.count {
        case 1: CasyStrings.friendsNewsNowOne(names[0])
        case 2: CasyStrings.friendsNewsNowTwo(names[0], names[1])
        case 3: CasyStrings.friendsNewsNowThree(names[0], names[1], names[2])
        default: CasyStrings.friendsNewsNowMany(names[0], names[1], names.count - 2)
        }
    }

    private var whatIsNew: some View {
        CardList {
            CardRow(
                CasyStrings.friendsNewsSearch, icon: "search", detail: CasyStrings.friendsNewsSearchHow, wrap: true)
            CardRow(
                CasyStrings.friendsNewsGroups, icon: "plus",
                detail: CasyStrings.friendRequestAddEachOtherTold, wrap: true)
            CardRow(
                CasyStrings.friendsNewsBusy, icon: "calendar", detail: CasyStrings.friendsNewsBusyCounts, wrap: true)
        }
    }

    private var picture: some View {
        PictureMenu(
            hasPicture: profile.whoAmI?.avatarUrl != nil,
            addLabel: CasyStrings.picturesAdd,
            changeLabel: CasyStrings.picturesChange,
            onPicked: profile.setPicture,
            onRemove: profile.removePicture,
            onUnreadable: profile.unreadable
        ) {
            Avatar(
                name: ownName.isEmpty ? profile.whoAmI?.name ?? "" : ownName, index: 0, size: .extraLarge,
                url: profile.whoAmI?.avatarUrl.flatMap(URL.init(string:))
            )
            .cameraBadge(busy: profile.pictureBusy)
        }
        .buttonStyle(.plain)
        .disabled(profile.pictureBusy)
        .accessibilityIdentifier("friendsNews.picture")
        .padding(.top, 8)
    }

    private var yourName: some View {
        CasyField(CasyStrings.friendRequestYourName, text: $name)
            .textContentType(.name)
            .submitLabel(.done)
            .accessibilityIdentifier("friendsNews.name")
            .onChange(of: name) { _, now in
                if now.count > ProfileModel.maxName { name = String(now.prefix(ProfileModel.maxName)) }
            }
            .padding(.top, 20)
    }

    private var promise: some View {
        Text(
            AiConsentSheet.linked(
                "\(before ? CasyStrings.friendsNewsBlocked : CasyStrings.friendsNewsNewPromise) "
                    + "\(CasyStrings.aiConsentReadMore) [\(CasyStrings.aiConsentPrivacyLink)](/privacy).")
        )
        .font(.casy(size: 12))
        .tint(Theme.mutedForeground.color)
        .foregroundStyle(Theme.mutedForeground.color)
        .cssLineHeight(16, size: 12)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private func tell() {
        saving = true
        failure = nil
        Task {
            defer { saving = false }
            do {
                if unnamed || ownName != profile.whoAmI?.name { try await profile.setName(ownName) }
                try await profile.beFound()
                onDone()
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}
