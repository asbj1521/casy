import CasyAPI
import CasyCore
import CasyUI
import SwiftUI

/// One group (#198), pushed from Grupper: who is in it, and changing,
/// reporting, leaving or deleting it (`GroupDetails`' phone screen on the
/// web). Left, deleted or gone from elsewhere, it goes back to Grupper.
struct GroupScreen: View {
    let groupId: String

    private enum Asking { case leave, delete }

    /// The group as last seen: shown on while a sheet over it finishes (a
    /// report that left the group says thank you first).
    private struct Shown: Equatable {
        let group: CasyAPI.Group
        let index: Int
    }

    private let model = GroupsModel.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.closeSheet) private var closeSheet
    @State private var asking: Asking?
    @State private var removing = false
    @State private var failure: String?
    @State private var editing = false
    @State private var choosingZone = false
    @State private var reporting = false
    @State private var inviting = false
    @State private var aboutMembers = false
    /// Somebody in it you are asking, or answering.
    @State private var person: PersonSheet?
    /// The switch moves at once while the choice is saved (as the web's).
    @State private var blindSaving: Bool?
    @State private var blindFailure: String?
    @State private var kept: Shown?
    /// Another group a yes put you in.
    @State private var next: String?

    /// With only two, one that came to nothing would tell what the other answered (#311).
    private static let blindMinimum = 3

    private var found: Shown? {
        model.indexed(groupId).map { Shown(group: $0.group, index: $0.index) }
    }

    var body: some View {
        ZStack {
            if let shown = found ?? kept { content(shown.group, index: shown.index) }
        }
        // Left or deleted, here or on another phone: back to the list, once
        // no sheet is open over it.
        .onChange(of: found, initial: true) { _, now in
            if let now { kept = now } else { goBackIfGone() }
        }
        .onChange(of: reporting || editing || inviting) { _, open in
            if !open { goBackIfGone() }
        }
    }

    private func goBackIfGone() {
        if found == nil, !reporting, !editing, !inviting { dismiss() }
    }

    private func content(_ group: CasyAPI.Group, index: Int) -> some View {
        let sole = group.members.count <= 1
        // The same rule as Grupper's swipe, so the two never offer different things.
        let canDelete = model.swipe(for: group) == .deleteForAll
        // GroupDetails' phone screen (#281): its ListGroups under the centred
        // heading, px-4 as the sheet's, pb-4 at the end.
        return ScrollView {
            VStack(spacing: 0) {
                header(group, index: index)

                if let by = group.addedBy { added(by, group) }
                members(group)

                CardList {
                    Button {
                        editing = true
                    } label: {
                        CardRow(CasyStrings.groupEdit, icon: "pencil")
                    }
                    .buttonStyle(.cardRow)
                }

                // Its home time zone (#94): where its plans are found and shown.
                CardList(footnote: CasyStrings.groupTimeZoneFootnote) {
                    Button { choosingZone = true } label: {
                        CardRow(
                            CasyStrings.groupTimeZone, icon: "globe",
                            value: zoneCity(group.timeZone ?? appTimeZone), chevron: true)
                    }
                    .buttonStyle(.cardRow)
                    .accessibilityIdentifier("group.timeZone")
                }

                if group.blindDates == true, group.members.count >= Self.blindMinimum {
                    CardList(footnote: blindFailure ?? CasyStrings.blindSwitchFootnote) {
                        CardRow(CasyStrings.blindTitle, icon: "circle-dashed") {
                            Toggle(
                                CasyStrings.blindTitle,
                                isOn: Binding(
                                    get: { blindSaving ?? (group.primeDates != false) },
                                    set: { setBlind(group, on: $0) })
                            )
                            .labelsHidden()
                            .tint(Theme.primary.color)
                            .disabled(blindSaving != nil)
                        }
                    }
                }

                CardList {
                    // Report or block (#142): only once there is someone else to report.
                    if !sole {
                        Button {
                            reporting = true
                        } label: {
                            CardRow(CasyStrings.reportOrBlock, icon: "flag")
                        }
                        .buttonStyle(.cardRow)
                    }
                    Button {
                        asking = .leave
                    } label: {
                        CardRow(
                            sole ? CasyStrings.groupDeleteGroup : CasyStrings.groupLeave,
                            icon: sole ? "trash" : "log-out", tone: .danger)
                    }
                    .buttonStyle(.cardRow)
                    if canDelete {
                        Button {
                            asking = .delete
                        } label: {
                            CardRow(CasyStrings.groupDeleteForAll, icon: "trash", tone: .danger)
                        }
                        .buttonStyle(.cardRow)
                    }
                }
                .disabled(removing)
                if let failure {
                    Notice(failure, tone: .error, bare: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 12)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .accessibilityIdentifier("group.screen")
        .task { if !model.friendsRead { await model.loadFriends() } }
        .personSheets($person) { way in if case .group(let id) = way, id != groupId { next = id } }
        .navigationDestination(item: $next) { GroupScreen(groupId: $0) }
        .casyPushedBar(group.name, close: CasyStrings.done, action: closeSheet)
        .askFirst(
            isPresented: isAsking, presenting: asking,
            words: { asked in
                AskWords(
                    message: question(group, sole: sole),
                    confirm: asked == .delete || sole ? CasyStrings.groupDeleteGroup : CasyStrings.groupLeave)
            }
        ) { asked in
            // `asked`, not `asking`: the sheet lets go of `asking` before it runs.
            remove(group, forAll: asked == .delete)
        }
        .sheet(isPresented: $choosingZone) {
            if let group = (found ?? kept)?.group { GroupTimeZoneSheet(group: group) }
        }
        .sheet(isPresented: $editing) {
            EditGroupSheet(group: group, index: index)
                .nativeSheetLook(NativePreferences.shared)
        }
        .sheet(isPresented: $inviting) {
            InviteSheet(group: group)
                .nativeSheetLook(NativePreferences.shared)
        }
        .sheet(isPresented: $reporting) {
            ReportSheet(group: group)
                .nativeSheetLook(NativePreferences.shared)
        }
    }

    /// The friend who put you in it (#334), for its first week.
    private func added(_ by: CasyAPI.Group.AddedBy, _ group: CasyAPI.Group) -> some View {
        let member = group.members.first { $0.profileId == by.profileId }
        let face = model.face(Someone(id: by.profileId, name: by.name, avatarUrl: member?.avatarUrl))
        return CardList {
            HStack(spacing: 12) {
                TogetherFace(person: face, size: 40, ring: true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(boldName(face.first, in: CasyStrings.groupAddedYou(face.first), size: 15))
                        .foregroundStyle(Theme.foreground.color)
                    Text(formatLongDate(by.at, CasyStrings.language == "en" ? .en : .da))
                        .font(.casy(size: 13))
                        .foregroundStyle(Theme.mutedForeground.color)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 60)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("group.addedBy")
        }
    }

    /// Who is in it. With people who aren't your friends in it (#334), your friends first, then
    /// the others, each with the way to become friends, and who sees what; else one list.
    @ViewBuilder private func members(_ group: CasyAPI.Group) -> some View {
        let known = model.friendsRead
        let others = known ? group.members.filter { !$0.isYou && model.share($0.profileId) != .on } : []
        let near = group.members.filter { member in !others.contains { $0.id == member.id } }
        CardList(
            others.isEmpty ? CasyStrings.groupMembers : CasyStrings.groupYourFriends, accessory: AnyView(membersHelp)
        ) {
            ForEach(Array(near.enumerated()), id: \.element.id) { i, member in
                CardRow(member.isYou ? CasyStrings.groupWithYou(member.name) : member.name) {
                    Avatar(
                        name: member.name, index: i, size: .row,
                        url: member.avatarUrl.flatMap(URL.init(string:)))
                }
            }
            Button {
                inviting = true
            } label: {
                CardRow(CasyStrings.groupInvitePeople, icon: "plus", tone: .primary)
            }
            .buttonStyle(.cardRow)
        }
        if !others.isEmpty {
            CardList(CasyStrings.groupOthers, footnote: CasyStrings.groupOthersCount) {
                ForEach(others) { member in PersonRow(person: Someone(member), detailed: false) { person = $0 } }
            }
        }
    }

    /// The picture, the name, how big and how old, and what it is for: mt-2,
    /// centred; the picture 96 (its letter 32); the name mt-3, 20 bold (its
    /// line 28), wrapping; the facts 14 muted (20); the description mt-1,
    /// 15 in the text's colour (22.5).
    private func header(_ group: CasyAPI.Group, index: Int) -> some View {
        VStack(spacing: 0) {
            Avatar(
                name: group.name, index: index, size: .extraLarge,
                url: group.pictureUrl.flatMap(URL.init(string:)))
            Text(group.name)
                .font(.casy(size: 20, weight: .bold))
                .foregroundStyle(Theme.foreground.color)
                .cssLineHeight(28, size: 20)
                .padding(.top, 12)
            Text(facts(group))
                .font(.casy(size: 14))
                .foregroundStyle(Theme.mutedForeground.color)
                .cssLineHeight(20, size: 14)
            if let description = group.description, !description.isEmpty {
                Text(description)
                    .font(.casy(size: 15))
                    .foregroundStyle(Theme.foreground.color)
                    .cssLineHeight(22.5, size: 15)
                    .padding(.top, 4)
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }

    /// "4 medlemmer · lavet sep. 2026".
    private func facts(_ group: CasyAPI.Group) -> String {
        let members = CasyStrings.members(group.members.count)
        guard let made = parseInstant(group.createdAt) else { return members }
        let lang: Lang = CasyStrings.language == "en" ? .en : .da
        return "\(members) · \(CasyStrings.groupMade(monthYear(made, lang)))"
    }

    /// Medlemmer's ? (HelpButton): a 20 point circle-help in orange, a 44
    /// point touch area that moves nothing; what members see of each other
    /// in the system's popover.
    private var membersHelp: some View {
        HStack(spacing: 0) {
            Button {
                aboutMembers = true
            } label: {
                LucideIcon("circle-question-mark", size: 20)
                    .foregroundStyle(Theme.primary.color)
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle().inset(by: -12))
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(CasyStrings.groupWhatMembersSee)
            .popover(isPresented: $aboutMembers) {
                Text(CasyStrings.groupWhatMembersSeeBody)
                    .font(.subheadline)
                    .foregroundStyle(Theme.foreground.color)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .textCase(nil)
                    .padding(20)
                    .frame(idealWidth: 320)
                    .presentationCompactAdaptation(.popover)
            }
        }
    }

    private var isAsking: Binding<Bool> {
        Binding(get: { asking != nil }, set: { if !$0 { asking = nil } })
    }

    private func question(_ group: CasyAPI.Group, sole: Bool) -> String {
        if asking == .delete {
            return CasyStrings.groupsDeleteConfirm(
                group.name, members: group.members.count, coming: group.comingEvents)
        }
        return sole
            ? CasyStrings.groupLeaveSole(group.name, coming: group.comingEvents) : CasyStrings.groupLeaveConfirm(group.name)
    }

    private func remove(_ group: CasyAPI.Group, forAll: Bool) {
        removing = true
        failure = nil
        Task {
            defer { removing = false }
            do {
                // Gone from the list: the screen goes back by itself.
                try await model.remove(group, forAll: forAll)
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    private func setBlind(_ group: CasyAPI.Group, on: Bool) {
        blindSaving = on
        blindFailure = nil
        Task {
            defer { blindSaving = nil }
            do {
                try await model.setPrimeDates(group, on: on)
            } catch {
                blindFailure = error.localizedDescription
            }
        }
    }
}

/// A group's picture, name and description in one sheet (#227), as the web's
/// EditGroupSheet: any member may change them, and only what changed is saved.
struct EditGroupSheet: View {
    let group: CasyAPI.Group
    let index: Int

    private static let maxName = 60
    private static let maxDescription = 200

    private let model = GroupsModel.shared
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var description: String
    @State private var picture = PictureChange.keep
    @State private var saving = false
    @State private var failure: String?

    init(group: CasyAPI.Group, index: Int) {
        self.group = group
        self.index = index
        _name = State(initialValue: group.name)
        _description = State(initialValue: group.description ?? "")
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var hasPicture: Bool {
        switch picture {
        case .keep: group.pictureUrl != nil
        case .set: true
        case .remove: false
        }
    }

    @State private var contentHeight: CGFloat = 380

    /// The web's EditGroupSheet (#281): the picture (112, the camera badge)
    /// 20 above the fields, Fjern billede under it while there is one; the
    /// name (semibold) and what the group is for, 16 apart; Gem along the
    /// bottom; as tall as that, in iOS's glass.
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(spacing: 0) {
                        PictureMenu(
                            hasPicture: hasPicture,
                            addLabel: CasyStrings.groupPictureAdd,
                            changeLabel: CasyStrings.groupPictureChange,
                            onPicked: { jpeg in
                                failure = nil
                                picture = .set(jpeg)
                            },
                            onRemove: { picture = .remove },
                            onUnreadable: { failure = CasyStrings.picturesUnreadable }
                        ) {
                            shownPicture.cameraBadge()
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(hasPicture ? CasyStrings.groupPictureChange : CasyStrings.groupPictureAdd)
                        if hasPicture {
                            Button(CasyStrings.picturesRemove) { picture = .remove }
                                .font(.casy(size: 13, weight: .medium))
                                .foregroundStyle(Theme.primary.color)
                                .frame(minHeight: 44)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 20)
                    CasyField(CasyStrings.groupNameLabel, text: $name, weight: .semibold)
                        .onChange(of: name) { _, now in
                            if now.count > Self.maxName { name = String(now.prefix(Self.maxName)) }
                        }
                    CasyField(
                        CasyStrings.groupDescriptionLabel, text: $description,
                        placeholder: CasyStrings.groupDescriptionPlaceholder
                    )
                    .onChange(of: description) { _, now in
                        if now.count > Self.maxDescription {
                            description = String(now.prefix(Self.maxDescription))
                        }
                    }
                    .padding(.top, 16)
                    if let failure { Notice(failure, tone: .error).padding(.top, 12) }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .accessibilityIdentifier("editGroup.screen")
            .casySheetBar(CasyStrings.groupEdit, close: CasyStrings.cancel, disabled: saving) {
                dismiss()
            }
            .safeAreaInset(edge: .bottom) {
                FlowButton(busy: saving, action: save) {
                    Text(CasyStrings.save)
                }
                .disabled(trimmedName.isEmpty)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }
        }
        .sheetFits(contentHeight)
        .interactiveDismissDisabled(saving)
    }

    /// The new picture before it is saved, else the group's or its letter.
    @ViewBuilder private var shownPicture: some View {
        if case .set(let jpeg) = picture, let data = Data(base64Encoded: jpeg),
            let image = UIImage(data: data)
        {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: AvatarSize.hero.rawValue, height: AvatarSize.hero.rawValue)
                .clipShape(Circle())
        } else {
            Avatar(
                name: trimmedName.isEmpty ? group.name : trimmedName, index: index, size: .hero,
                url: picture == .remove ? nil : group.pictureUrl.flatMap(URL.init(string:)))
        }
    }

    private func save() {
        saving = true
        failure = nil
        let description = description.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            defer { saving = false }
            do {
                try await model.save(group, name: trimmedName, description: description, picture: picture)
                dismiss()
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}

/// Reporting something in a group to us (#142, App Store guideline 1.2), as
/// the web's ReportDialog: the group or a member, why, and a note; a member
/// can be blocked with it, and the group left. Whoever is reported isn't told.
struct ReportSheet: View {
    /// The group a report is about, with its members to choose from and to leave; nil for an event.
    private let group: CasyAPI.Group?
    private let choices: [Choice]

    /// A group, or one of its members (#142).
    init(group: CasyAPI.Group) {
        self.group = group
        choices =
            [Choice(label: CasyStrings.reportTargetGroup(group.name), target: .group(groupId: group.id), person: nil)]
            + group.members.filter { !$0.isYou }.map {
                Choice(label: $0.name, target: .member(groupId: group.id, memberId: $0.profileId), person: $0)
            }
    }

    /// Somebody who asks to be friends (#334), with no group between you: blocked with it unless
    /// that is switched off.
    init(asker: Friend) {
        group = nil
        choices = [
            Choice(
                label: asker.name, target: .person(id: asker.profileId),
                person: GroupMember(
                    profileId: asker.profileId, name: asker.name, isYou: false, avatarUrl: asker.avatarUrl))
        ]
        _block = State(initialValue: true)
    }

    /// Someone else's event: only the event itself, as the web's ReportEventButton.
    init(event: SuggestedEvent) {
        group = nil
        choices = [
            Choice(
                label: CasyStrings.reportTargetEvent(CasyStrings.eventTitle(event.title)),
                target: .event(groupId: event.group.id, eventId: event.id), person: nil)
        ]
    }

    private struct Choice {
        let label: String
        let target: ReportTarget
        /// A member, who can be blocked too.
        let person: GroupMember?
    }

    private static let reasons = ["spam", "offensive", "harassment", "other"]
    private static let maxNote = 500

    private let model = GroupsModel.shared
    @Environment(\.dismiss) private var dismiss
    @State private var picked = 0
    @State private var reason: String?
    @State private var note = ""
    @State private var block = false
    @State private var leaveToo = false
    @State private var sending = false
    @State private var sent = false
    @State private var failure: String?

    @State private var contentHeight: CGFloat = 500

    /// The web's ReportDialog sheet (#281): what (when there is a choice) and
    /// why as lists of ticked rows, the note under them, then blocking the
    /// person and leaving the group as switches with the promise under them;
    /// Send along the bottom; once sent, only that it was. As tall as it is,
    /// in iOS's glass.
    var body: some View {
        let choice = choices[min(picked, choices.count - 1)]
        return NavigationStack {
            // The button under the list, not over it: a long form scrolls
            // above it, as the web's footer is its own row.
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if sent {
                            Notice(CasyStrings.reportSent, tone: .success)
                        } else {
                            form(choice)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                }
                .scrollBounceBehavior(.basedOnSize)
                .accessibilityIdentifier("report.screen")
                if !sent {
                    FlowButton(busy: sending) {
                        send(choice)
                    } label: {
                        Text(CasyStrings.reportSend)
                    }
                    .disabled(reason == nil)
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 8)
                }
            }
            .casySheetBar(
                CasyStrings.reportTitle, close: sent ? CasyStrings.close : CasyStrings.cancel,
                disabled: sending
            ) {
                dismiss()
            }
        }
        .sheetFits(contentHeight, chrome: sent ? 90 : 150)
        .interactiveDismissDisabled(sending)
    }

    @ViewBuilder private func form(_ choice: Choice) -> some View {
        if choices.count > 1 {
            CardList(CasyStrings.reportWhat, spaced: false) {
                ForEach(Array(choices.enumerated()), id: \.offset) { i, option in
                    PickRow(option.label, picked: picked == i) {
                        picked = i
                        block = false
                    }
                }
            }
        }
        CardList(CasyStrings.reportWhy, spaced: choices.count > 1) {
            ForEach(Self.reasons, id: \.self) { option in
                PickRow(CasyStrings.reportReason(option), picked: reason == option) { reason = option }
            }
        }
        CasyField(CasyStrings.reportNote, text: $note, lines: 3)
            .onChange(of: note) { _, now in
                if now.count > Self.maxNote { note = String(now.prefix(Self.maxNote)) }
            }
            .padding(.top, 24)
        // The promise that whoever is reported isn't told, always (rule 7).
        if choice.person != nil || group != nil {
            CardList(footnote: CasyStrings.reportIntro) {
                if let person = choice.person {
                    switchRow(
                        CasyStrings.reportBlockToo(person.name), icon: "ban",
                        detail: CasyStrings.reportBlockHelp(person.name), isOn: $block)
                }
                if let group {
                    switchRow(CasyStrings.reportLeaveToo(group.name), icon: "log-out", detail: nil, isOn: $leaveToo)
                }
            }
        } else {
            Text(CasyStrings.reportIntro)
                .font(.casy(size: 12))
                .foregroundStyle(Theme.mutedForeground.color)
                .cssLineHeight(16, size: 12)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
                .padding(.top, 6)
        }
        if let failure { Notice(failure, tone: .error).padding(.top, 12) }
    }

    /// ListSwitchRow: its icon, the words (the detail over several lines), the switch.
    private func switchRow(_ label: String, icon: String, detail: String?, isOn: Binding<Bool>) -> some View {
        CardRow(label, icon: icon, detail: detail, wrap: true) {
            Toggle(label, isOn: isOn)
                .labelsHidden()
                .tint(Theme.primary.color)
        }
        .accessibilityElement(children: .contain)
    }

    private func send(_ choice: Choice) {
        guard let reason else { return }
        sending = true
        failure = nil
        Task {
            defer { sending = false }
            do {
                try await model.report(
                    choice.target, reason: reason, note: note,
                    block: block ? choice.person?.profileId : nil, leave: leaveToo ? group : nil)
                // Left the group: its screen goes back by itself once the sheet closes.
                sent = true
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}

/// "København", "London", "New York": a zone by its city, in the app's language
/// where iOS knows the name.
func zoneCity(_ identifier: String) -> String {
    if identifier == "Europe/Copenhagen", CasyStrings.language != "en" { return "København" }
    return (identifier.split(separator: "/").last.map(String.init) ?? identifier).replacingOccurrences(of: "_", with: " ")
}

/// Picking a group's home time zone (#94): the likely ones first, then every
/// zone by city, searched; a pick takes effect at once (Færdig).
struct GroupTimeZoneSheet: View {
    let group: CasyAPI.Group
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var saving = false
    @State private var failure: String?

    private static let likely = [
        "Europe/Copenhagen", "Europe/Stockholm", "Europe/Oslo", "Europe/Berlin", "Europe/London",
        "Europe/Amsterdam", "Europe/Paris", "Europe/Madrid", "America/New_York", "Asia/Bangkok",
    ]

    private var zones: [String] {
        let all = TimeZone.knownTimeZoneIdentifiers.filter { $0.contains("/") && !$0.hasPrefix("Etc/") }
        let wanted = query.trimmingCharacters(in: .whitespaces).lowercased()
        if wanted.isEmpty { return Self.likely + all.filter { !Self.likely.contains($0) }.sorted { zoneCity($0) < zoneCity($1) } }
        return all.filter { zoneCity($0).lowercased().contains(wanted) || $0.lowercased().contains(wanted) }
            .sorted { zoneCity($0) < zoneCity($1) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    if let failure { Notice(failure, tone: .error).padding(.bottom, 12) }
                    CardList(spaced: false) {
                        ForEach(zones, id: \.self) { zone in
                            PickRow(
                                "\(zoneCity(zone)) · \(offset(zone))",
                                picked: (group.timeZone ?? appTimeZone) == zone
                            ) { pick(zone) }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
            .searchable(text: $query, prompt: CasyStrings.groupTimeZoneSearch)
            .casySheetBar(CasyStrings.groupTimeZone, close: CasyStrings.done) { dismiss() }
        }
        .nativeSheetLook(NativePreferences.shared)
        .glassHeight()
        .disabled(saving)
        .accessibilityIdentifier("group.timeZones")
    }

    /// "GMT+1" now, as iOS says it.
    private func offset(_ zone: String) -> String {
        TimeZone(identifier: zone)?.localizedName(for: .shortStandard, locale: Locale(identifier: "en_GB")) ?? ""
    }

    private func pick(_ zone: String) {
        guard zone != (group.timeZone ?? appTimeZone) else { return dismiss() }
        saving = true
        failure = nil
        Task {
            defer { saving = false }
            do {
                try await GroupsModel.shared.setTimeZone(group, to: zone)
                dismiss()
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}
