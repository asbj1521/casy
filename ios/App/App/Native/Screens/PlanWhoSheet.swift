import CasyAPI
import CasyCore
import CasyUI
import SwiftUI

/// Who the plan is for (#285), as its own sheet: Grupper and Venner side by
/// side, each with its own pick, shown in the box at the top. Grupper: the
/// group picked, its picture and name. Venner: the friends picked, their faces
/// flying up out of the list (the name stays behind), tapped up there to send
/// them back; "Fjern alle" clears the box. What the open tab holds is the plan.
struct PlanWhoSheet: View {
    let done: () -> Void

    private let model = PlanModel.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var flight
    @State private var tab: Tab = .groups
    @State private var pickedGroup: CasyAPI.Group?
    /// The friends picked, in the order they came.
    @State private var picked: [Person] = []

    private var lang: Lang { CasyStrings.language == "en" ? .en : .da }

    enum Tab { case groups, friends }

    struct Person: Identifiable, Equatable {
        let id: String
        let name: String
        let avatarUrl: String?
        let index: Int
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                pickedBox
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                TabChoice(tab: $tab)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 4)
                ScrollView {
                    Group {
                        switch tab {
                        case .groups: groupList
                        case .friends: friendList
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .casySheetBar(CasyStrings.planWhoTitle, close: CasyStrings.cancel) { done() }
            .safeAreaInset(edge: .bottom) {
                FlowButton(action: commit) { Text(commitLabel) }
                    .disabled(nothingPicked)
                    .accessibilityIdentifier("who.done")
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
        }
        .nativeSheetLook(NativePreferences.shared)
        .accessibilityIdentifier("who.sheet")
        .onAppear(perform: begin)
    }

    private var nothingPicked: Bool { tab == .groups ? pickedGroup == nil : picked.isEmpty }

    // MARK: The box

    private var pickedBox: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(CasyStrings.planPicked.uppercased())
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.mutedForeground.color)
                Spacer()
                if !nothingPicked {
                    Button(CasyStrings.planClearPicked) { clear() }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.primary.color)
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("who.clear")
                }
            }
            .padding(.horizontal, 4)
            Group {
                if tab == .groups { groupBox } else { friendBox }
            }
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            .background(Theme.card.color, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.border.color, lineWidth: 1)
            }
        }
    }

    @ViewBuilder private var groupBox: some View {
        if let group = pickedGroup {
            HStack(spacing: 10) {
                GroupBubbles(members: group.members, picture: group.pictureUrl.flatMap(URL.init(string:)))
                    .matchedGeometryEffect(id: "group-\(group.id)", in: flight)
                Text(group.name)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.foreground.color)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .transition(.opacity)
            .accessibilityIdentifier("who.picked.group")
        } else {
            hint
        }
    }

    @ViewBuilder private var friendBox: some View {
        if picked.isEmpty {
            hint
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(picked) { person in
                        Button { unpick(person) } label: {
                            VStack(spacing: 3) {
                                face(person, size: .medium)
                                Text(firstName(person.name))
                                    .font(.system(size: 11))
                                    .foregroundStyle(Theme.foreground.color)
                                    .lineLimit(1)
                                    .frame(maxWidth: 48)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(CasyStrings.planUnpick(person.name))
                        .accessibilityIdentifier("who.picked.\(person.name)")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
        }
    }

    private var hint: some View {
        Text(tab == .groups ? CasyStrings.planPickGroupHint : CasyStrings.planPickHint)
            .font(.system(size: 15))
            .foregroundStyle(Theme.mutedForeground.color)
            .padding(.horizontal, 14)
    }

    // MARK: The lists

    private var groupList: some View {
        CardList(spaced: false) {
            ForEach(model.visibleGroups, id: \.id) { group in
                let isPicked = pickedGroup?.id == group.id
                PickRow(label: group.name, detail: detail(group), picked: isPicked, action: { pick(group) }) {
                    if isPicked {
                        Circle().fill(Theme.secondary.color).frame(width: 40, height: 40)
                    } else {
                        GroupBubbles(members: group.members, picture: group.pictureUrl.flatMap(URL.init(string:)))
                            .matchedGeometryEffect(id: "group-\(group.id)", in: flight)
                    }
                }
                .accessibilityIdentifier("who.group.\(group.name)")
            }
        }
        .padding(.top, 12)
    }

    private var friendList: some View {
        CardList(footnote: CasyStrings.planFriendsNote, spaced: false) {
            ForEach(friends) { person in
                let isPicked = picked.contains(person)
                PickRow(label: person.name, picked: isPicked, action: { toggle(person) }) {
                    // Flies up while picked: an empty place is left behind, the name stays.
                    if isPicked {
                        Circle().fill(Theme.secondary.color).frame(width: 40, height: 40)
                    } else {
                        face(person, size: .row)
                    }
                }
                .accessibilityIdentifier("who.friend.\(person.name)")
            }
        }
        .padding(.top, 12)
    }

    private func face(_ person: Person, size: AvatarSize) -> some View {
        Avatar(name: person.name, index: person.index, size: size, url: person.avatarUrl.flatMap(URL.init(string:)))
            .matchedGeometryEffect(id: person.id, in: flight)
    }

    // MARK: Who

    /// Everyone who can be picked: your friends, and anyone else in your groups.
    private var friends: [Person] {
        var seen = Set<String>()
        var people: [(id: String, name: String, url: String?)] = []
        for f in model.friends ?? [] where seen.insert(f.profileId).inserted {
            people.append((f.profileId, f.name, f.avatarUrl))
        }
        for g in model.visibleGroups {
            for m in g.members where !m.isYou && seen.insert(m.profileId).inserted {
                people.append((m.profileId, m.name, m.avatarUrl))
            }
        }
        return people.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            .enumerated().map { Person(id: $1.id, name: $1.name, avatarUrl: $1.url, index: $0) }
    }

    private var commitLabel: String {
        if tab == .groups {
            return pickedGroup.map { CasyStrings.planWithNames($0.name) } ?? CasyStrings.planPickSomeone
        }
        if picked.isEmpty { return CasyStrings.planPickSomeone }
        return CasyStrings.planWithNames(nameList(picked.map { firstName($0.name) }, lang))
    }

    // MARK: Picking

    private var flightAnimation: Animation? {
        reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.42, dampingFraction: 0.8)
    }

    private func begin() {
        guard let group = model.activeGroup else { return }
        if group.isHidden {
            let ids = Set(group.members.filter { !$0.isYou }.map(\.profileId))
            picked = friends.filter { ids.contains($0.id) }
            tab = .friends
        } else {
            pickedGroup = group
            tab = .groups
        }
    }

    private func toggle(_ person: Person) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(flightAnimation) {
            if let i = picked.firstIndex(of: person) { picked.remove(at: i) } else { picked.append(person) }
        }
    }

    private func pick(_ group: CasyAPI.Group) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(flightAnimation) { pickedGroup = pickedGroup?.id == group.id ? nil : group }
    }

    private func unpick(_ person: Person) {
        withAnimation(flightAnimation) { picked.removeAll { $0 == person } }
    }

    private func clear() {
        withAnimation(flightAnimation) {
            if tab == .groups { pickedGroup = nil } else { picked = [] }
        }
    }

    /// Grupper: that group. Venner: the friends' own plan, said in the row at
    /// once while their group is made (the first time takes a moment).
    private func commit() {
        if tab == .groups {
            if let group = pickedGroup { model.select(group) }
            done()
            return
        }
        let ids = picked.map(\.id)
        let names = nameList(picked.map(\.name), lang)
        done()
        Task { _ = await model.planWith(ids, names: names) }
    }

    private func detail(_ group: CasyAPI.Group) -> String {
        nameList(group.members.map { $0.isYou ? CasyStrings.groupWithYou($0.name) : $0.name }, lang)
    }

    private func firstName(_ name: String) -> String {
        String(name.split(separator: " ").first ?? Substring(name))
    }
}

/// Grupper | Venner, drawn as Planlæg's Aftale | Tur / ferie.
private struct TabChoice: View {
    @Binding var tab: PlanWhoSheet.Tab

    var body: some View {
        HStack(spacing: 4) {
            item(.groups, CasyStrings.planGroupsTab, id: "who.tab.groups")
            item(.friends, CasyStrings.planFriendsTitle, id: "who.tab.friends")
        }
        .padding(4)
        .frame(height: 44)
        .background(Theme.secondary.color.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.border.color, lineWidth: 1) }
    }

    private func item(_ value: PlanWhoSheet.Tab, _ label: String, id: String) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.2)) { tab = value }
        } label: {
            Text(label)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tab == value ? Theme.foreground.color : Theme.mutedForeground.color)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    if tab == value {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Theme.card.color)
                            .shadow(color: .black.opacity(0.05), radius: 1, y: 1)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(tab == value ? .isSelected : [])
        .accessibilityIdentifier(id)
    }
}
