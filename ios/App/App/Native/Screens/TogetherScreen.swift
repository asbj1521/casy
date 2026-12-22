import CasyAPI
import CasyCore
import CasyUI
import SwiftUI

// Your friends' calendars on top of yours (#288): what the home page draws while
// `TogetherModel` is open. The month stays exactly where it is, its weeks and
// numbers untouched; under each number the day becomes a small timeline from 8
// to 23, a layer of ink over the hours for everyone who is busy, and green where
// everyone is free. A tap spreads one day out side by side.

/// The colours only this page has.
enum TogetherLook {
    /// One person's busy hours: a layer of ink, darker for each one more.
    static func ink(_ dark: Bool) -> Color {
        dark ? .white.opacity(0.11) : Color(red: 60 / 255, green: 68 / 255, blue: 92 / 255).opacity(0.13)
    }
    static func track(_ dark: Bool) -> Color {
        dark ? .white.opacity(0.05) : Color(red: 60 / 255, green: 68 / 255, blue: 92 / 255).opacity(0.05)
    }
    static let free = Theme.emerald100.color
    static let near = Theme.emerald50.color
    static let words = Theme.emerald800.color
    /// The stretch offered: solid, its white text checked (5.1 to 1), the same in the dark.
    static let picked = Color(red: 11 / 255, green: 127 / 255, blue: 88 / 255)
    /// The table the calendar lies on.
    static func table(_ dark: Bool) -> Color {
        dark ? Color(red: 4 / 255, green: 4 / 255, blue: 5 / 255) : Color(red: 237 / 255, green: 233 / 255, blue: 225 / 255)
    }

    /// The day opening and closing, and everything that moves with it.
    static let spread = Animation.timingCurve(0.2, 0.9, 0.25, 1, duration: 0.46)
    /// Where the paper's top edge is under the safe area: the toolbar's middle, so the
    /// sheets under it peek out behind the buttons.
    static let paperTop: CGFloat = 46
}

/// "17-19", "fra 17", "til 12", "Hele dagen".
@MainActor func togetherWords(_ free: TogetherFree) -> String {
    let (from, to) = (togetherHour(free.from), togetherHour(free.to))
    switch togetherShape(free) {
    case .allDay: return CasyStrings.togetherAllDay
    case .from: return CasyStrings.togetherFromHour(from)
    case .until: return CasyStrings.togetherUntilHour(to)
    case .between: return "\(from)-\(to)"
    }
}

// MARK: - The month

/// A week's items, or the pile's hours in their place.
struct TogetherWeek<Chips: View>: View {
    let days: [MonthDay]
    let column: CGFloat
    let today: Int64
    let dark: Bool
    @ViewBuilder let chips: () -> Chips

    private let model = TogetherModel.shared
    /// A day's timeline: under its number, as tall as the chips have it.
    static var height: CGFloat { 71 }
    static var inset: CGFloat { 2 }

    var body: some View {
        ZStack(alignment: .topLeading) {
            chips().opacity(model.isOpen ? 0 : 1)
            if model.isOpen { pile.transition(.opacity) }
        }
        .animation(.easeInOut(duration: 0.3), value: model.isOpen)
    }

    private var pile: some View {
        ZStack(alignment: .topLeading) {
            DayColumns(days: days.map(\.inMonth), column: column).fill(TogetherLook.track(dark))
            ZStack(alignment: .topLeading) {
                Ink(hours: days.map { $0.inMonth ? model.mine($0.date) : [] }, column: column)
                    .fill(TogetherLook.ink(dark))
                ForEach(model.pile, id: \.self) { id in
                    let ink = Ink(hours: days.map { $0.inMonth ? model.blocks(id, $0.date) : [] }, column: column)
                    ZStack {
                        ink.fill(TogetherLook.ink(dark))
                        // Just landed: in their own colour, soaking into the grey.
                        ink.fill(Color(rgb: model.person(id)?.color ?? TogetherModel.yours).opacity(0.55))
                            .opacity(model.wet.contains(id) ? 1 : 0)
                    }
                    .transition(.asymmetric(insertion: .identity, removal: .opacity))
                }
            }
            .clipShape(DayColumns(days: days.map(\.inMonth), column: column))
            // Days gone: there, but nothing to plan.
            DayColumns(days: days.map { $0.inMonth && $0.date < today }, column: column)
                .fill(Theme.card.color.opacity(0.62))
            ForEach(Array(days.enumerated()), id: \.offset) { c, day in
                if day.inMonth, day.date >= today {
                    ForEach(model.days[day.date] ?? []) { stretch in
                        let top = togetherMonthScale(stretch.free.from) * Self.height
                        let bottom = togetherMonthScale(stretch.free.to) * Self.height
                        MonthFree(
                            free: stretch.free, height: bottom - top,
                            picked: model.pick.map { $0.day == day.date && $0.free.from == stretch.free.from } ?? false
                        )
                        .frame(width: column - 2 * Self.inset, height: bottom - top)
                        .offset(x: column * CGFloat(c) + Self.inset, y: top)
                        .transition(.opacity)
                    }
                }
            }
        }
        .frame(height: Self.height, alignment: .topLeading)
    }
}

/// The days' timelines, as rounded columns.
private struct DayColumns: Shape {
    let days: [Bool]
    let column: CGFloat

    nonisolated func path(in rect: CGRect) -> Path {
        var path = Path()
        for (c, there) in days.enumerated() where there {
            path.addRoundedRect(
                in: CGRect(x: column * CGFloat(c) + 2, y: 0, width: column - 4, height: 71),
                cornerSize: CGSize(width: 8, height: 8), style: .continuous)
        }
        return path
    }
}

/// One person's busy hours over a week.
private struct Ink: Shape {
    let hours: [[TogetherBlock]]
    let column: CGFloat

    nonisolated func path(in rect: CGRect) -> Path {
        var path = Path()
        for (c, blocks) in hours.enumerated() {
            for b in blocks {
                let top = togetherMonthScale(b.from) * 71
                path.addRect(
                    CGRect(
                        x: column * CGFloat(c) + 2, y: top, width: column - 4, height: togetherMonthScale(b.to) * 71 - top))
            }
        }
        return path
    }
}

/// A free stretch of a day in the month: when, in as few letters as say it, or the face of
/// the only one missing.
private struct MonthFree: View {
    let free: TogetherFree
    let height: CGFloat
    let picked: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: min(7, height / 2), style: .continuous)
            .fill(picked ? TogetherLook.picked : free.missing == nil ? TogetherLook.free : TogetherLook.near)
            .overlay {
                if let missing = free.missing {
                    if height >= 18, let person = TogetherModel.shared.person(missing) {
                        TogetherFace(person: person, size: 18)
                    }
                } else if height >= 12 {
                    Text(verbatim: togetherWords(free))
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(-0.2)
                        .lineLimit(height >= 30 ? 2 : 1)
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.75)
                        .foregroundStyle(picked ? .white : TogetherLook.words)
                        .padding(.horizontal, 1)
                }
            }
    }
}

/// What a day says aloud while the pile is on it.
@MainActor func togetherDayWords(_ day: Int64) -> String? {
    let model = TogetherModel.shared
    guard model.isOpen, let list = model.days[day], !list.isEmpty else { return nil }
    return list.map { s in
        if let missing = s.free.missing {
            return "\(CasyStrings.togetherAllBut(model.person(missing)?.first ?? "")) \(togetherWords(s.free).lowercased())"
        }
        return "\(model.pile.isEmpty ? CasyStrings.togetherYouCan : CasyStrings.togetherEveryone) \(togetherWords(s.free).lowercased())"
    }.joined(separator: ", ")
}

// MARK: - Faces

/// Somebody on the pile: their picture ringed in their sheet's colour, or their letter on it.
struct TogetherFace: View {
    let person: TogetherPerson
    var size: CGFloat = 30
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if let url = person.url {
                RemoteImage(url: url) { letter }
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(Color(rgb: person.color), lineWidth: max(1.5, size / 16)))
            } else {
                letter
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var letter: some View {
        Circle()
            .fill(Color(rgb: CasyCore.tint(person.color, dark: scheme == .dark)))
            .overlay {
                Text(verbatim: (person.letter ?? String(person.name.prefix(1))).uppercased())
                    .font(.system(size: size * 0.44, weight: .semibold))
                    .foregroundStyle(Color(rgb: CasyCore.shade(person.color, dark: scheme == .dark)))
            }
    }
}

/// The capsule of faces in the toolbar. On your own month: two faces, one press lays their
/// calendars on yours. On the pile: everyone in the row, each lifting their sheet off or
/// laying it back, and + for who else.
struct TogetherFaces: View {
    /// The most it may take of the toolbar.
    let room: CGFloat
    let open: () -> Void

    private let model = TogetherModel.shared
    @State private var picking = false
    @Environment(\.colorScheme) private var scheme

    private static let face: CGFloat = 30

    /// How wide it is: what is in it, up to its room.
    static func width(_ model: TogetherModel, room: CGFloat) -> CGFloat {
        let n = CGFloat(model.faces.count)
        if !model.isOpen { return 10 + face + CGFloat(min(n, 2) - 1) * (face - 9) }
        return min(room, 6 + n * (face + 8) + 40)
    }

    var body: some View {
        let on = model.isOpen
        HStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: on ? 8 : -9) {
                    ForEach(Array(model.faces.enumerated()), id: \.element.id) { n, person in
                        Button { model.toggle(person.id) } label: { face(person) }
                            .buttonStyle(.plain)
                            .opacity(on || n < 2 ? 1 : 0)
                            .zIndex(Double(-n))
                            .accessibilityLabel(person.name)
                            .accessibilityValue(said(person))
                            .accessibilityAddTraits(model.pile.contains(person.id) ? .isSelected : [])
                            .accessibilityIdentifier("together.face.\(person.name)")
                            .transition(.scale(scale: 0.4).combined(with: .opacity))
                    }
                }
                .padding(.leading, on ? 9 : 5)
                .frame(height: 40)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .scrollDisabled(!on)
            if on {
                Button { picking = true } label: {
                    LucideIcon("plus", size: 22, stroke: 2.25)
                        .foregroundStyle(Theme.primary.color)
                        .frame(width: 40, height: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(CasyStrings.togetherAdd)
                .accessibilityIdentifier("together.add")
                .popover(isPresented: $picking, attachmentAnchor: .rect(.bounds), arrowEdge: .top) {
                    TogetherPicker().presentationCompactAdaptation(.popover)
                }
                .transition(.opacity)
            }
        }
        .frame(width: Self.width(model, room: room), height: 40, alignment: .leading)
        .clipShape(Capsule())
        .contentShape(Capsule())
        .casyGlass(clear: true)
        .overlay {
            if !on {
                Button(action: open) { Color.clear.contentShape(Capsule()) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(CasyStrings.togetherOpen)
                    .accessibilityIdentifier("home.together")
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func face(_ person: TogetherPerson) -> some View {
        let on = !model.isOpen || model.pile.contains(person.id) || model.flights.contains { $0.person.id == person.id && !$0.away }
        let missing = model.unknown.contains(person.id)
        return TogetherFace(person: person, size: Self.face)
            .grayscale(on ? 0 : 1)
            .opacity(on ? 1 : scheme == .dark ? 0.6 : 0.4)
            .scaleEffect(on ? 1 : 0.88)
            // Ringed in the capsule's own white where they overlap.
            .background { if !model.isOpen { Circle().fill(Theme.card.color).padding(-2) } }
            .overlay(alignment: .bottomTrailing) {
                if model.isOpen, missing || model.outdated[person.id] != nil {
                    LucideIcon(missing ? "calendar-x" : "clock", size: 10)
                        .foregroundStyle(Theme.mutedForeground.color)
                        .frame(width: 16, height: 16)
                        .background(Theme.card.color, in: Circle())
                        .offset(x: 3, y: 2)
                }
            }
            .contentShape(Circle().inset(by: -5))
            .animation(.spring(response: 0.32, dampingFraction: 0.7), value: on)
    }

    private func said(_ person: TogetherPerson) -> String {
        if model.unknown.contains(person.id) { return CasyStrings.togetherNoneYet }
        let on = model.pile.contains(person.id) ? CasyStrings.togetherIsOn : CasyStrings.togetherIsOff
        return model.outdated[person.id].map { "\(on), \(togetherSince($0))" } ?? on
    }
}

@MainActor private func togetherSince(_ iso: String) -> String {
    CasyStrings.togetherSince(formatDayMonth(iso, CasyStrings.language == "en" ? .en : .da))
}

/// Who to look at, out of the + : a whole group in one press, or one person at a time.
private struct TogetherPicker: View {
    private let model = TogetherModel.shared
    @State private var tall: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var textSize
    private var large: Bool { textSize.isAccessibilitySize }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if !model.groups.isEmpty {
                    heading(CasyStrings.planGroupsTab)
                    ForEach(Array(model.groups.enumerated()), id: \.element.id) { n, group in
                        if n > 0 { line }
                        groupRow(group)
                    }
                }
                heading(CasyStrings.planFriendsTitle)
                ForEach(Array(model.friends.enumerated()), id: \.element.id) { n, person in
                    if n > 0 { line }
                    personRow(person)
                }
                if large { note.padding(.top, 8) }
            }
            .padding(.bottom, 8)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(max(tall, 120), 460))
        // The promise, always in sight however many friends there are.
        .safeAreaInset(edge: .bottom, spacing: 0) { if !large { note } }
        .frame(width: large ? 340 : 290)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("together.picker")
    }

    private var note: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Theme.border.color).frame(height: 1)
            Text(CasyStrings.togetherNote)
                .font(.caption)
                .foregroundStyle(Theme.mutedForeground.color)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 14)
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.mutedForeground.color)
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 2)
            .accessibilityAddTraits(.isHeader)
    }

    private var line: some View {
        Rectangle().fill(Theme.border.color).frame(height: 1).padding(.leading, large ? 16 : 62)
    }

    private func groupRow(_ group: CasyAPI.Group) -> some View {
        let picked = model.group(of: model.row)?.id == group.id
        return row(label: group.name, detail: nil, picked: picked, id: "together.group.\(group.name)") {
            model.set(group)
        } leading: {
            if let url = group.pictureUrl.flatMap(URL.init(string:)) {
                Avatar(name: group.name, index: 0, size: .medium, url: url)
            } else {
                GroupDots(people: group.members.filter { !$0.isYou }.compactMap { model.person($0.profileId) })
            }
        }
    }

    private func personRow(_ person: TogetherPerson) -> some View {
        let missing = model.unknown.contains(person.id)
        return row(
            label: person.name,
            detail: missing ? CasyStrings.togetherNoneYet : model.outdated[person.id].map(togetherSince),
            picked: model.row.contains(person.id), id: "together.friend.\(person.name)"
        ) {
            model.set(person.id, !model.row.contains(person.id))
        } leading: {
            TogetherFace(person: person, size: 32)
        }
    }

    private func row<Leading: View>(
        label: String, detail: String?, picked: Bool, id: String, action: @escaping () -> Void,
        @ViewBuilder leading: () -> Leading
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                // The words need the room at the largest sizes.
                if !large { leading().frame(width: 34) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: label).font(.subheadline).foregroundStyle(Theme.foreground.color).lineLimit(large ? 2 : 1)
                    if let detail {
                        Text(verbatim: detail).font(.footnote).foregroundStyle(Theme.mutedForeground.color).lineLimit(large ? 3 : 1)
                    }
                }
                Spacer(minLength: 0)
                LucideIcon("check", size: 20)
                    .foregroundStyle(Theme.primary.color)
                    .opacity(picked ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .frame(minHeight: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(picked ? .isSelected : [])
        .accessibilityIdentifier(id)
    }
}

/// A group without a picture, small: up to four of its faces, two and two.
private struct GroupDots: View {
    let people: [TogetherPerson]

    var body: some View {
        let shown = Array(people.prefix(4))
        VStack(spacing: 2) {
            ForEach(0..<(shown.count > 2 ? 2 : 1), id: \.self) { r in
                HStack(spacing: 2) {
                    ForEach(shown.dropFirst(r * 2).prefix(2)) { TogetherFace(person: $0, size: 16) }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - The paper

/// The month cut out as a sheet of paper lying on a table: nothing is cut on your own
/// month, and its top edge comes down with rounded corners as the pile opens.
struct TogetherPaper: Shape {
    var open: CGFloat
    nonisolated var animatableData: CGFloat {
        get { open }
        set { open = newValue }
    }

    nonisolated func path(in rect: CGRect) -> Path {
        // Well past the screen's top while closed, so the status bar's part is never cut.
        let top = open <= 0 ? -400 : -90 + (46 + 90) * open
        return Path(
            roundedRect: CGRect(x: -1, y: top, width: rect.width + 2, height: rect.height + 400 - top),
            cornerRadius: 26 * max(0, open), style: .continuous)
    }
}

/// The table, and the sheets under the month: one edge peeking out for each calendar on
/// the pile, a little crooked, as they landed.
struct TogetherTable: View {
    let dark: Bool
    private let model = TogetherModel.shared

    var body: some View {
        ZStack(alignment: .top) {
            TogetherLook.table(dark).ignoresSafeArea()
            ForEach(Array(model.pile.prefix(6).enumerated()), id: \.element) { k, _ in
                let tilt = sheetTilt(k + 1)
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(Theme.card.color)
                    .overlay {
                        RoundedRectangle(cornerRadius: 26, style: .continuous)
                            .strokeBorder(Theme.border.color.opacity(dark ? 1 : 0.8), lineWidth: 0.75)
                    }
                    .shadow(color: .black.opacity(dark ? 0.5 : 0.08), radius: 4, y: -1)
                    .rotationEffect(.degrees(tilt.rotate * 0.12))
                    .offset(x: tilt.x * 0.25, y: TogetherLook.paperTop - 3.5 * CGFloat(model.pile.prefix(6).count - k))
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .accessibilityHidden(true)
    }
}

/// The sheets in the air, over the month: Planlæg's own throw onto the pile, and off it
/// the way they came.
struct TogetherFlights: View {
    let size: CGSize
    private let model = TogetherModel.shared

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(model.flights) { flight in
                FlyingSheet(flight: flight, size: size, landed: model.knocks)
                    .transition(.identity)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct FlyingSheet: View {
    let flight: TogetherFlight
    let size: CGSize
    let landed: Int

    @State private var go = false
    @State private var pressed = false
    /// On the pile: its shadow goes first, so the paper never fades out grey.
    @State private var lying = false
    @State private var faded = false
    @State private var out: CGFloat = 0
    @State private var began = 0

    var body: some View {
        let side = CGFloat(throwSide(flight.k))
        ThrownLayer(
            k: flight.k, land: flight.land, placed: flight.away, go: go, landed: flight.k + 1,
            pressed: pressed, revealed: lying, alpha: 0.9, name: flight.person.first, color: flight.person.color,
            width: size.width
        ) {
            SheetPicture(person: flight.person).frame(width: size.width, height: size.height)
        }
        .rotationEffect(.degrees(Double(side * out * 16)), anchor: UnitPoint(x: 0.5, y: 0.7))
        .offset(x: side * out * size.width * 1.25, y: -out * 130)
        .opacity(faded ? 0 : 1)
        .onAppear {
            if flight.away {
                pressed = true
                go = true
                withAnimation(.timingCurve(0.45, 0, 0.9, 0.6, duration: flight.land.duration).delay(flight.land.at)) { out = 1 }
            } else {
                go = true
                withAnimation(.easeInOut(duration: 0.42).delay(flight.land.at + flight.land.duration + 0.18)) { faded = true }
            }
        }
        .task {
            guard !flight.away else { return }
            try? await Task.sleep(for: .seconds(flight.land.at + flight.land.duration + 0.04))
            lying = true
            try? await Task.sleep(for: .milliseconds(60))
            pressed = true
        }
    }
}

/// A person's calendar as their sheet has it: the days where they are on the screen now,
/// and their busy hours in their colour.
private struct SheetPicture: View {
    let person: TogetherPerson
    @State private var weeks = HomeFrames.shared.weeks()

    var body: some View {
        // Where it lies once landed, whatever turn it is drawn in: from the paper's own corner.
        let top = HomeFrames.shared.paperTop
        Canvas { context, size in
            let color = Color(rgb: person.color)
            for week in weeks {
                let y = week.frame.minY - top
                guard y + week.frame.height > 60, y < size.height else { continue }
                for c in 0..<7 {
                    let day = addDays(week.id, c, appTimeZone)
                    guard startOfMonth(day, appTimeZone) == week.month else { continue }
                    let x = week.column * CGFloat(c)
                    if y > 60 {
                        context.draw(
                            Text(verbatim: "\(localDate(day, appTimeZone).day)").font(.system(size: 18))
                                .foregroundStyle(Theme.foreground.color.opacity(0.55)),
                            at: CGPoint(x: x + week.column / 2, y: y + 21))
                    }
                    for b in TogetherModel.shared.blocks(person.id, day) {
                        let from = togetherMonthScale(b.from) * 71
                        let rect = CGRect(
                            x: x + 2, y: y + 41 + from, width: week.column - 4, height: togetherMonthScale(b.to) * 71 - from)
                        context.fill(Path(roundedRect: rect, cornerRadius: 5), with: .color(color.opacity(0.55)))
                    }
                }
            }
        }
    }
}

// MARK: - One day

/// One day up close: the pile spread out side by side, a column each, the hours even, the
/// green across them all. It grows out of the day's own little timeline, and swipes from
/// day to day.
struct TogetherDayView: View {
    /// The day the pages stand around; the one in view is the model's.
    @Binding var day: Int64
    let spread: Bool
    /// The day's cell in the month, in this view's coordinates; nil only fades.
    let cell: CGRect?
    /// What the button along the bottom takes.
    let bottom: CGFloat

    private let model = TogetherModel.shared
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drag: CGFloat = 0
    /// A day further off than the next, on its way in: the page beside is that day's.
    @State private var jump: (side: Int, day: Int64)?
    @State private var run = 0
    @State private var event: ShownEvent?

    private static let strip: CGFloat = 50
    private static let faces: CGFloat = 46
    private static let gutter: CGFloat = 50
    private static let slide = Animation.timingCurve(0.2, 0.9, 0.25, 1, duration: 0.38)

    private var lang: Lang { CasyStrings.language == "en" ? .en : .da }
    private var dark: Bool { scheme == .dark }

    struct Column: Identifiable {
        let person: TogetherPerson
        let blocks: [TogetherBlock]
        var id: String { person.id }
    }

    var body: some View {
        GeometryReader { box in
            let top = Self.strip + 1 + Self.faces
            let hours = CGRect(
                x: Self.gutter, y: top, width: box.size.width - Self.gutter - 6,
                height: max(100, box.size.height - top - bottom))
            ZStack(alignment: .topLeading) {
                Theme.card.color
                    .frame(width: box.size.width, height: box.size.height + 100)
                    .opacity(spread ? 1 : 0)
                lines(hours, width: box.size.width).opacity(spread ? 1 : 0)
                ZStack(alignment: .topLeading) {
                    ForEach(-1...1, id: \.self) { side in
                        let shown = jump.flatMap { $0.side == side ? $0.day : nil } ?? addDays(day, side, appTimeZone)
                        page(shown, hours, spread: side == 0 ? spread : true, here: side == 0)
                            .offset(x: CGFloat(side) * box.size.width + drag)
                            .opacity(side == 0 || (spread && drag != 0) ? 1 : 0)
                    }
                }
                .frame(width: box.size.width, height: box.size.height, alignment: .topLeading)
                // Swiped under the hours' names; not cut while it grows out of its cell.
                .mask(alignment: .leading) {
                    Rectangle().frame(width: box.size.width * 3).padding(.leading, drag != 0 ? Self.gutter - 2 : -box.size.width)
                        .padding(.vertical, -400)
                }
                week(width: box.size.width).opacity(spread ? 1 : 0)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 14)
                    .onChanged { v in
                        guard abs(v.translation.width) > abs(v.translation.height) || drag != 0 else { return }
                        drag = v.translation.width
                    }
                    .onEnded { v in
                        guard drag != 0 else { return }
                        let far = v.predictedEndTranslation.width
                        turn(far < -box.size.width * 0.35 ? 1 : far > box.size.width * 0.35 ? -1 : 0, width: box.size.width)
                    })
            .onChange(of: model.day) { _, wanted in
                // From outside: I dag.
                guard let wanted, wanted != day, jump == nil else { return }
                go(to: wanted, width: box.size.width)
            }
        }
        .sheet(item: $event) { EventSheet(event: $0) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("together.day")
    }

    // MARK: Turning

    private func turn(_ by: Int, width: CGFloat) {
        let next = addDays(day, by, appTimeZone)
        guard by != 0, inReach(next) else {
            withAnimation(Self.slide) { drag = 0 }
            return
        }
        move(to: next, side: by, width: width)
    }

    private func go(to wanted: Int64, width: CGFloat) {
        guard wanted != day, inReach(wanted) else { return }
        let side = wanted > day ? 1 : -1
        jump = (side, wanted)
        move(to: wanted, side: side, width: width)
    }

    private func move(to next: Int64, side: Int, width: CGFloat) {
        run += 1
        let now = run
        withAnimation(TogetherModel.settle) { model.show(next) }
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(reduceMotion ? nil : Self.slide) {
            drag = -CGFloat(side) * width
        } completion: {
            guard now == run else { return }
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) {
                day = next
                drag = 0
                jump = nil
            }
        }
    }

    private func inReach(_ d: Int64) -> Bool {
        let first = startOfMonth(Native.now, appTimeZone)
        return d >= first && d < startOfMonth(first, appTimeZone, HomeModel.monthCount)
    }

    // MARK: The week

    /// The week's numbers under the weekdays' letters, a green dot under each day everyone
    /// has time together.
    private func week(width: CGFloat) -> some View {
        let shown = model.day ?? day
        let monday = addDays(shown, -((localDate(shown, appTimeZone).dow + 6) % 7), appTimeZone)
        let today = startOfDay(Native.now, appTimeZone)
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { c in
                    let d = addDays(monday, c, appTimeZone)
                    let here = d == shown
                    let good = model.days[d]?.contains { $0.free.missing == nil } ?? false
                    Button { go(to: d, width: width) } label: {
                        Text(verbatim: "\(localDate(d, appTimeZone).day)")
                            .font(.system(size: 18, weight: here || d == today ? .semibold : .regular))
                            .foregroundStyle(
                                here ? (d == today ? .white : Theme.card.color)
                                    : d == today ? Theme.primary.color : c >= 5 ? Theme.mutedForeground.color : Theme.foreground.color)
                            .frame(width: 32, height: 32)
                            .background { if here { Circle().fill(d == today ? Theme.cta.color : Theme.foreground.color) } }
                            .overlay(alignment: .bottom) {
                                Circle().fill(TogetherLook.picked).frame(width: 5, height: 5)
                                    .offset(y: 7)
                                    .opacity(good ? 1 : 0)
                            }
                            .opacity(inReach(d) ? 1 : 0.35)
                            .frame(maxWidth: .infinity)
                            .frame(height: Self.strip, alignment: .center)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel([dayLabel(d, lang), togetherDayWords(d)].compactMap { $0 }.joined(separator: ", "))
                    .accessibilityAddTraits(here ? .isSelected : [])
                    .accessibilityIdentifier("together.week.\(dayKey(d, appTimeZone))")
                }
            }
            .id(monday)
            .transition(.opacity)
            Rectangle().fill(Theme.border.color.opacity(0.7)).frame(height: 1)
        }
        .background(Theme.card.color)
    }

    private func lines(_ hours: CGRect, width: CGFloat) -> some View {
        let from = Int(togetherFrom)
        let step = hours.height / CGFloat(togetherTo - togetherFrom)
        return ZStack(alignment: .topLeading) {
            ForEach(from...Int(togetherTo), id: \.self) { h in
                let y = hours.minY + CGFloat(h - from) * step
                Rectangle().fill(Theme.border.color.opacity(0.7))
                    .frame(width: width - Self.gutter, height: 1)
                    .offset(x: Self.gutter, y: y)
                Text(verbatim: h < 10 ? "0\(h):00" : "\(h):00")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Theme.mutedForeground.color)
                    .frame(width: Self.gutter - 6, height: 14, alignment: .trailing)
                    .offset(y: y - 7)
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: A page

    private func columns(_ d: Int64) -> [Column] {
        let mine = model.me.map { [Column(person: $0, blocks: model.mine(d))] } ?? []
        return mine + model.shown.compactMap { id in
            model.person(id).map { Column(person: $0, blocks: model.blocks(id, d)) }
        }
    }

    /// Where the day lies in its cell: under the number, as the month draws it.
    private var pile: CGRect? {
        cell.map { CGRect(x: $0.minX + 2, y: $0.minY + 41, width: $0.width - 4, height: 71) }
    }

    /// `here`: the day in view. The ones beside it, waiting off the screen, are only drawn:
    /// nothing in them to press, or for VoiceOver to find.
    private func page(_ d: Int64, _ hours: CGRect, spread: Bool, here: Bool) -> some View {
        let columns = columns(d)
        let wide = hours.width / CGFloat(max(1, columns.count))
        let face = min(32, wide - 4)
        let free = model.days[d] ?? []
        let past = d < startOfDay(Native.now, appTimeZone)
        return ZStack(alignment: .topLeading) {
            // Without somebody: under their hours, which are what is in the way.
            ForEach(free.filter { $0.free.missing != nil }) { band($0, d, hours, spread: spread, here: here) }
            ForEach(Array(columns.enumerated()), id: \.element.id) { k, column in
                let slot = CGRect(x: hours.minX + wide * CGFloat(k), y: hours.minY, width: wide, height: hours.height)
                TogetherFace(person: column.person, size: face)
                    .frame(width: wide, height: Self.faces)
                    .offset(x: slot.minX, y: hours.minY - Self.faces)
                    .opacity(spread ? 1 : 0)
                    .transition(.opacity)
                ForEach(Array(column.blocks.enumerated()), id: \.offset) { _, block in
                    self.block(block, column, slot, d, spread: spread, here: here)
                }
                .transition(.opacity)
                if here {
                    Color.clear
                        .frame(width: wide, height: hours.height)
                        .offset(x: slot.minX, y: slot.minY)
                        .allowsHitTesting(false)
                        .accessibilityElement()
                        .accessibilityLabel(column.person.name)
                        .accessibilityValue(said(column.blocks))
                        .accessibilityIdentifier("together.column.\(column.person.name)")
                }
            }
            ForEach(free.filter { $0.free.missing != nil }) {
                nearWords($0.free, columns, hours).opacity(spread ? 1 : 0).transition(.opacity)
            }
            ForEach(free.filter { $0.free.missing == nil }) { band($0, d, hours, spread: spread, here: here) }
            if free.isEmpty, !past, spread, !model.busy.isEmpty {
                Text(CasyStrings.togetherNobody)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.mutedForeground.color)
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(Theme.card.color.opacity(0.92), in: Capsule())
                    .overlay(Capsule().strokeBorder(Theme.border.color, lineWidth: 1))
                    .frame(width: hours.width)
                    .offset(x: hours.minX, y: hours.maxY - 40)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .opacity(past && spread ? 0.55 : 1)
    }

    private func said(_ blocks: [TogetherBlock]) -> String {
        blocks.isEmpty
            ? CasyStrings.togetherAllDay
            : CasyStrings.togetherBusy(
                blocks.map { togetherWords(TogetherFree(from: $0.from, to: $0.to)).lowercased() }.joined(separator: ", "))
    }

    /// Somebody's busy hours: a layer of ink in the cell, their own colour once spread out.
    private func block(_ b: TogetherBlock, _ column: Column, _ slot: CGRect, _ d: Int64, spread: Bool, here: Bool) -> some View {
        let from = frame(b.from, b.to, slot.insetBy(dx: 3, dy: 0), gap: 2)
        let at = spread ? from : pile.map { cellFrame(b.from, b.to, $0) } ?? from
        let color = column.person.color
        return RoundedRectangle(cornerRadius: spread ? 7 : 2, style: .continuous)
            .fill(TogetherLook.ink(dark))
            .overlay { Color(rgb: CasyCore.tint(color, dark: dark)).opacity(spread ? 1 : 0) }
            .overlay(alignment: .leading) { Color(rgb: color).frame(width: 3).opacity(spread ? 1 : 0) }
            .overlay(alignment: .topLeading) {
                if column.person.id == model.me?.id { titles(b, d, at.height, here: here).opacity(spread ? 1 : 0) }
            }
            .clipShape(RoundedRectangle(cornerRadius: spread ? 7 : 2, style: .continuous))
            .frame(width: at.width, height: max(1, at.height))
            .offset(x: at.minX, y: at.minY)
            .opacity(cell == nil && !spread ? 0 : 1)
    }

    /// Your own hours say what they are, to you; a tap opens the event.
    private func titles(_ b: TogetherBlock, _ d: Int64, _ height: CGFloat, here: Bool) -> some View {
        let shown = HomeModel.shared.day(d).calendar
        let opens = atHour(d, togetherFrom, appTimeZone)
        let hours = { (ms: Int64) in togetherFrom + Double(ms - opens) / 3_600_000 }
        let mine = shown.segments.filter { !$0.allDay && hours($0.end) > b.from && hours($0.start) < b.to }
        return ZStack(alignment: .topLeading) {
            ForEach(Array(mine.enumerated()), id: \.offset) { _, s in
                let from = max(b.from, hours(s.start))
                let to = min(b.to, hours(s.end))
                let y = (from - b.from) / max(0.01, b.to - b.from) * height
                let h = (to - from) / max(0.01, b.to - b.from) * height
                if h >= 15 {
                    pressed(here) { event = ShownEvent(segment: s, calendar: shown) } label: {
                        Text(verbatim: shown.label(s))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color(rgb: CasyCore.shade(TogetherModel.yours, dark: dark)))
                            .lineLimit(max(1, Int(h / 14)))
                            .padding(.leading, 7)
                            .padding(.trailing, 2)
                            .padding(.top, h >= 20 ? 4 : 0)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .frame(height: h)
                    .overlay(alignment: .top) {
                        if y > 1 { Color(rgb: TogetherModel.yours).opacity(0.3).frame(height: 1) }
                    }
                    .offset(y: y)
                }
            }
        }
    }

    /// A button on the day in view, only its picture on the ones beside it.
    @ViewBuilder
    private func pressed<Label: View>(_ here: Bool, action: @escaping () -> Void, @ViewBuilder label: () -> Label) -> some View {
        if here { Button(action: action, label: label) } else { label().accessibilityHidden(true) }
    }

    private func frame(_ from: Double, _ to: Double, _ slot: CGRect, gap: CGFloat = 0) -> CGRect {
        let top = togetherDayScale(from) * slot.height
        return CGRect(x: slot.minX, y: slot.minY + top, width: slot.width, height: togetherDayScale(to) * slot.height - top - gap)
    }

    private func cellFrame(_ from: Double, _ to: Double, _ slot: CGRect) -> CGRect {
        let top = togetherMonthScale(from) * slot.height
        return CGRect(x: slot.minX, y: slot.minY + top, width: slot.width, height: togetherMonthScale(to) * slot.height - top)
    }

    /// When, and who can. One line where two won't fit: the hours are what matters.
    private func words(_ free: TogetherFree, _ who: String) -> some View {
        let when = "\(togetherHour(free.from))-\(togetherHour(free.to))"
        return ViewThatFits(in: .vertical) {
            VStack(spacing: 1) {
                Text(verbatim: when).font(.system(size: 21, weight: .bold)).tracking(-0.4)
                Text(verbatim: who).font(.system(size: 13, weight: .medium))
            }
            .padding(.vertical, 4)
            Text(verbatim: "\(when) \(who.lowercased())").font(.system(size: 13, weight: .semibold))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .foregroundStyle(TogetherLook.words)
        .padding(.horizontal, 8)
    }

    /// The words of a stretch somebody can't make: beside their column, where the others are free.
    private func nearWords(_ free: TogetherFree, _ columns: [Column], _ hours: CGRect) -> some View {
        let at = frame(free.from, free.to, hours, gap: 2)
        let wide = hours.width / CGFloat(max(1, columns.count))
        let k = columns.firstIndex { $0.person.id == free.missing } ?? columns.count
        let after = columns.count - k - 1
        let run = k >= after ? (x: CGFloat(0), n: CGFloat(k)) : (x: CGFloat(k + 1), n: CGFloat(after))
        let who = CasyStrings.togetherAllBut(free.missing.flatMap(model.person)?.first ?? "")
        return words(free, who)
            .frame(width: max(1, run.n * wide), height: max(1, at.height))
            .offset(x: hours.minX + run.x * wide, y: at.minY)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// Free for everyone, across all the columns; or for everyone but one.
    private func band(_ stretch: TogetherStretch, _ d: Int64, _ hours: CGRect, spread: Bool, here: Bool) -> some View {
        let free = stretch.free
        let there = frame(free.from, free.to, hours, gap: 2)
        let at = spread ? there : pile.map { cellFrame(free.from, free.to, $0) } ?? there
        let picked = model.pick.map { $0.day == d && $0.free.from == free.from } ?? false
        let missing = free.missing.flatMap(model.person)
        let who =
            missing.map { CasyStrings.togetherAllBut($0.first) }
            ?? (model.pile.isEmpty ? CasyStrings.togetherYouCan : CasyStrings.togetherEveryone)
        let shape = RoundedRectangle(cornerRadius: spread ? 10 : 7, style: .continuous)
        return pressed(here) { model.choose(d, stretch) } label: {
            shape
                .fill(missing != nil ? TogetherLook.near : TogetherLook.free)
                .overlay { shape.fill(TogetherLook.picked).opacity(picked && !spread ? 1 : 0) }
                .overlay { shape.strokeBorder(TogetherLook.picked, lineWidth: 2).opacity(picked && spread ? 1 : 0) }
                .overlay { if missing == nil { words(free, who).opacity(spread ? 1 : 0) } }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(missing != nil)
        .frame(width: at.width, height: max(1, at.height))
        .offset(x: at.minX, y: at.minY)
        .opacity(cell == nil && !spread ? 0 : 1)
        .transition(.opacity)
        .accessibilityHidden(!here)
        .accessibilityLabel("\(togetherWords(free)), \(who)")
        .accessibilityAddTraits(picked ? .isSelected : [])
        .accessibilityIdentifier(missing == nil ? "together.free" : "together.near")
    }
}

// MARK: - Along the bottom

/// The one button: always the next time that works, by name, into Planlæg with the people,
/// the day and the hour filled in.
struct TogetherPlanBar: View {
    private let model = TogetherModel.shared
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 48
    @ScaledMetric(relativeTo: .body) private var textSize: CGFloat = 17
    private var lang: Lang { CasyStrings.language == "en" ? .en : .da }

    private var words: String {
        if let pick = model.pick {
            let when = formatDate(isoString(pick.day), lang)
            return CasyStrings.togetherPlanAt(
                togetherShape(pick.free) == .allDay ? when : "\(when) \(togetherWords(pick.free))")
        }
        return model.day == nil ? CasyStrings.togetherNoDay : CasyStrings.togetherNoTime
    }

    var body: some View {
        let ready = model.pick != nil
        let waiting = model.busy.isEmpty && model.failure == nil
        Button { model.plan() } label: {
            HStack(spacing: 8) {
                if waiting {
                    ProgressView().controlSize(.small)
                } else {
                    LucideIcon("calendar-search", size: 20)
                    Text(verbatim: words)
                        .lineLimit(textSize > 24 ? 2 : 1)
                        .minimumScaleFactor(0.7)
                        .contentTransition(.numericText())
                }
            }
            .font(.system(size: textSize, weight: ready ? .semibold : .regular))
            .foregroundStyle(ready ? Theme.primary.color : Theme.mutedForeground.color)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .casyGlass()
        }
        .buttonStyle(.plain)
        .disabled(!ready)
        .animation(.snappy(duration: 0.3), value: words)
        .accessibilityIdentifier("together.plan")
    }
}
