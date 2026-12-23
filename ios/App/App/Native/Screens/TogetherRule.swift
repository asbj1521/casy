import CasyCore
import CasyUI
import SwiftUI

// When a time is green in everyone's calendars (#308): a low sheet under the month, which turns
// green above it as the slider is dragged, and what doing without one would give, said over
// Planlæg when it is weeks sooner. The slider is Planlæg's own "Hvor mange skal kunne".

/// The title is the rule itself, so nothing in the sheet explains it. The calendar stays in
/// reach: no dimming, and a tap on it puts the sheet away (`HomeScreen.pick`).
struct TogetherRuleSheet: View {
    private let model = TogetherModel.shared
    @State private var height: CGFloat = 130
    /// The sheet's own height: it waits for the finger to leave the slider, which would
    /// otherwise slip away from under it as the faces come and go.
    @State private var room: CGFloat = 130
    @State private var held = false
    /// Room for a name under its face, at any text size.
    @ScaledMetric(relativeTo: .footnote) private var wide: CGFloat = 52
    private var lang: Lang { CasyStrings.language == "en" ? .en : .da }

    /// From the fewest to everyone, each with the first time it gives.
    private var steps: [HowManyStep] {
        let count = model.counted
        let all = model.firsts.first.flatMap { $0 }
        return (0...model.most).reversed().map { without in
            guard model.firsts.indices.contains(without), let first = model.firsts[without] else {
                return HowManyStep(count: count - without, of: count, date: CasyStrings.planHowManyNone)
            }
            let sooner = all.map { daysSooner(isoString(first.day), than: isoString($0.day), appTimeZone) } ?? 0
            return HowManyStep(
                count: count - without, of: count,
                date: sooner > 0 ? CasyStrings.planHowManySooner(sooner) : formatDate(isoString(first.day), lang),
                sooner: sooner > 0)
        }
    }

    private var title: AttributedString {
        var title = AttributedString(CasyStrings.togetherGreen(model.ruleWords))
        if let rule = title.range(of: model.ruleWords) { title[rule].foregroundColor = TogetherLook.words }
        return title
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if model.most > 0 {
                        HowManySlider(
                            steps: steps, count: model.counted - model.without, name: "together.howMany", live: true,
                            onHold: { held = $0 }
                        ) {
                            model.allow(model.counted - $0)
                        }
                    }
                    if model.without > 0 {
                        // Names no larger than the button they lead to.
                        must.dynamicTypeSize(...DynamicTypeSize.accessibility1).transition(.opacity)
                    }
                }
                .padding(.bottom, 16)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .casySheetBar(CasyStrings.togetherGreen(model.ruleWords), styled: title, close: CasyStrings.done) {
                model.closeRule()
            }
        }
        // However many they are, the week of the time found stays in sight over it.
        .sheetGlides(room, chrome: 90, most: 0.6)
        .onChange(of: held ? nil : height, initial: true) { _, free in if let free { room = free } }
        .presentationBackgroundInteraction(.enabled)
        .accessibilityIdentifier("together.rule")
        // Somebody left meanwhile, and you are too few to choose.
        .onChange(of: model.most) { _, most in if most == 0 { model.closeRule() } }
    }

    /// Who no time is green without, while somebody may be missing.
    private var must: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(CasyStrings.togetherMust)
                .textCase(.uppercase)
                .font(.system(size: 12, weight: .medium))
                .tracking(0.3)
                .foregroundStyle(Theme.mutedForeground.color)
                .padding(.horizontal, 4)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: min(wide, 76)), spacing: 4, alignment: .top)], spacing: 12) {
                ForEach(model.shown.compactMap(model.person)) { face($0) }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    private func face(_ person: TogetherPerson) -> some View {
        let on = model.rule.must.contains(person.id)
        return Button { model.toggleMust(person.id) } label: {
            VStack(spacing: 6) {
                TogetherFace(person: person, size: 44, ring: true)
                    .overlay(alignment: .bottomTrailing) {
                        LucideIcon("check", size: 12)
                            .foregroundStyle(.white)
                            .frame(width: 18, height: 18)
                            .background(Theme.cta.color, in: Circle())
                            .padding(2)
                            .background(Theme.card.color, in: Circle())
                            .offset(x: 5, y: 4)
                            .scaleEffect(on ? 1 : 0.4)
                            .opacity(on ? 1 : 0)
                    }
                Text(verbatim: person.called.circle)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Theme.foreground.color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .animation(.snappy(duration: 0.2), value: on)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(person.name)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("together.must.\(person.name)")
    }
}

/// Over the button along the bottom, where the time offered stands: how much sooner it would be
/// without one of you, or, once the rule allows it, who the time is without. Both open the sheet.
struct TogetherOffer: View {
    private let model = TogetherModel.shared
    @ScaledMetric(relativeTo: .subheadline) private var textSize: CGFloat = 15
    private var lang: Lang { CasyStrings.language == "en" ? .en : .da }

    private var said: (free: TogetherFree, words: AttributedString)? {
        guard model.day == nil, !model.dropped, !model.ruling, model.pick?.mine != true else { return nil }
        if let offer = model.offer {
            let when = model.pick.map {
                CasyStrings.planHowManySooner(daysSooner(isoString(offer.day), than: isoString($0.day), appTimeZone))
            } ?? formatDate(isoString(offer.day), lang)
            var words = AttributedString(CasyStrings.togetherSooner(when, model.names(offer.free)))
            if let bold = words.range(of: when) { words[bold].font = .system(size: textSize, weight: .semibold) }
            return (offer.free, words)
        }
        guard let free = model.pick?.free, !free.missing.isEmpty else { return nil }
        return (free, AttributedString(CasyStrings.togetherMissing(model.names(free))))
    }

    var body: some View {
        ZStack {
            if let said {
                Button { model.tryOffer() } label: {
                    HStack(spacing: 8) {
                        HStack(spacing: -7) {
                            ForEach(said.free.missing.compactMap(model.person)) { TogetherFace(person: $0, size: 26, ring: true) }
                        }
                        Text(said.words)
                            .font(.system(size: textSize))
                            .foregroundStyle(Theme.foreground.color)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .padding(.leading, 9)
                    .padding(.trailing, 16)
                    .frame(minHeight: 44)
                    .casyGlass()
                }
                .buttonStyle(.plain)
                .transition(.opacity.combined(with: .scale(scale: 0.94)))
                .accessibilityIdentifier("together.offer")
            }
        }
        .animation(.snappy(duration: 0.3), value: said?.words)
    }
}
