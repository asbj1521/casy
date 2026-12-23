import CasyCore
import CasyUI
import SwiftUI
import UIKit

/// "Hvor mange skal kunne" (#259) in the Planlæg sheet: a number, not people
/// picked one by one. A slider with a step per count, from about two thirds
/// of those coming to everyone, each with the first date it finds (never the
/// date itself, which the pile reveals). Meetings only, with three or more.
struct PlanHowMany: View {
    /// The room above it: 16 in the sheet, 12 under a genvej about to run.
    var top: CGFloat = 16
    @Bindable private var model = PlanModel.shared

    private var of: Int { requiredCount(model.members, model.peopleChoice) }
    private var count: Int {
        model.peopleChoice.atLeast.map { min($0, of) } ?? of
    }
    private var shown: Bool { model.activeGroup != nil && !model.planningWith && !model.settings.multiDay && of > minCount }

    var body: some View {
        if shown {
            let steps =
                model.counts
                ?? (0...(of - lowestCount(of, model.peopleChoice.atLeast))).map {
                    CountOption(count: of - $0, of: of, first: nil)
                }
            VStack(alignment: .leading, spacing: 0) {
                Text(CasyStrings.planHowManyLabel)
                    .textCase(.uppercase)
                    .font(.system(size: 12, weight: .medium))
                    .tracking(0.3)
                    .foregroundStyle(Theme.mutedForeground.color)
                    .padding(.horizontal, 4)
                    .padding(.bottom, 6)
                HowManySlider(steps: steps.reversed().map { step($0, of: steps) }, count: count, name: "plan.howMany") { n in
                    var choice = model.peopleChoice
                    choice.atLeast = n == of ? nil : n
                    model.updatePeople(choice)
                }
                .background(Theme.card.color, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.border.color, lineWidth: 1) }
                if count < of {
                    Text(CasyStrings.planHowManyFootnote)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.mutedForeground.color)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                        .padding(.top, 6)
                }
            }
            .padding(.top, top)
        }
    }

    /// What a count buys: how much sooner than with everyone, else its month.
    private func step(_ option: CountOption, of steps: [CountOption]) -> HowManyStep {
        guard model.counts != nil else { return HowManyStep(count: option.count, of: option.of, date: "…") }
        guard let first = option.first else {
            return HowManyStep(count: option.count, of: option.of, date: CasyStrings.planHowManyNone)
        }
        if option.count != of, let all = steps.first(where: { $0.count == of })?.first {
            let sooner = daysSooner(first.slot.start, than: all.slot.start, appTimeZone)
            if sooner > 0 {
                return HowManyStep(count: option.count, of: option.of, date: CasyStrings.planHowManySooner(sooner), sooner: true)
            }
        }
        let lang: Lang = CasyStrings.language == "en" ? .en : .da
        return HowManyStep(
            count: option.count, of: option.of, date: capitalize(monthName(parseInstant(first.slot.start) ?? 0, lang)))
    }
}

/// One step of the slider: how many of how many, and what is said over the knob there.
struct HowManyStep: Equatable {
    let count: Int
    let of: Int
    let date: String
    var sooner = false
}

/// The slider itself, here and in the shared calendar (`TogetherRuleBar`, #308): the knob
/// follows the finger as glass, a tick is felt at each step, and let go it springs onto the
/// nearest and turns solid again. The count is picked as the finger lifts, or (`live`) at
/// each step on the way.
struct HowManySlider: View {
    /// From the fewest to everyone.
    let steps: [HowManyStep]
    let count: Int
    let name: String
    var live = false
    /// Only the track: what a step gives is said beside it.
    var bare = false
    let onPick: (Int) -> Void

    @State private var drag: Double?
    /// Also false when iOS takes the touch away, which `onEnded` isn't told of.
    @GestureState private var touched = false
    /// The knob is glass: from the touch until it has settled on its step.
    @State private var glass = false
    @State private var touchRun = 0
    private static let knob = CGSize(width: 38, height: 24)

    private var last: Int { steps.count - 1 }
    private var picked: Int { max(0, steps.firstIndex { $0.count == count } ?? 0) }
    private static let maxLabels = 9

    var body: some View {
        if last >= 1 {
            let pos = drag ?? Double(picked)
            let step = Int(pos.rounded())
            let shownStep = steps[min(max(step, 0), last)]
            let pct = pos / Double(last)
            GeometryReader { geo in
                let width = geo.size.width
                // The knob's middle travels between half a knob in from each
                // end, so the pill (and its swollen glass) stays in the card.
                let travel = max(width - Self.knob.width, 1)
                if bare {
                    track(pos: pos, pct: pct, width: width, travel: travel)
                } else {
                    VStack(spacing: 0) {
                        // What the step buys rides over the knob, kept inside the card at the ends.
                        ZStack(alignment: .bottomLeading) {
                            Color.clear
                            Text(shownStep.date)
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(shownStep.sooner ? Theme.primary.color : Theme.foreground.color)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .frame(minWidth: 120)
                                .fixedSize()
                                .background(Theme.background.color, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.border.color, lineWidth: 1) }
                                .shadow(color: .black.opacity(0.05), radius: 1, y: 1)
                                .offset(x: min(max(Self.knob.width / 2 + CGFloat(pct) * travel, 60), max(width - 60, 60)) - 60, y: -8)
                        }
                        .frame(width: width, height: 52)
                        .animation(drag == nil ? .spring(response: 0.3, dampingFraction: 0.65) : nil, value: pct)
                        track(pos: pos, pct: pct, width: width, travel: travel)
                        labels(step: step, width: width, travel: travel)
                    }
                }
            }
            .frame(height: bare ? 44 : 116)
            .padding(.horizontal, bare ? 0 : 16)
            .padding(.top, bare ? 0 : 4)
            .padding(.bottom, bare ? 0 : 8)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(CasyStrings.planHowManyLabel)
            .accessibilityValue(
                "\(shownStep.count == shownStep.of ? CasyStrings.planHowManyAll(shownStep.of) : CasyStrings.planHowManySome(shownStep.count, shownStep.of)), \(shownStep.date)"
            )
            .accessibilityAdjustableAction { direction in
                let to = direction == .increment ? picked + 1 : picked - 1
                if (0...last).contains(to) { onPick(steps[to].count) }
            }
            .accessibilityIdentifier(name)
        }
    }

    private func track(pos: Double, pct: Double, width: CGFloat, travel: CGFloat) -> some View {
        let inset = Self.knob.width / 2
        return ZStack(alignment: .leading) {
            Capsule().fill(Theme.secondary.color).frame(height: 6)
            Capsule().fill(Theme.cta.color).frame(width: inset + CGFloat(pct) * travel, height: 6)
            ForEach(0...last, id: \.self) { i in
                Circle()
                    .fill(Double(i) <= pos ? Theme.cta.color : Theme.mutedForeground.color.opacity(0.3))
                    .frame(width: 10, height: 10)
                    .offset(x: inset + CGFloat(i) / CGFloat(last) * travel - 5)
            }
            // The knob, as the weather app's slider the owner showed (20 Nov 2026):
            // a solid orange pill at rest; touched, it turns to Apple's clear
            // glass where it stands and swells, the steps showing through it
            // bent, and let go it springs onto the nearest step and turns
            // back to the pill there.
            ZStack {
                Capsule()
                    .fill(Theme.cta.color)
                    .opacity(glass ? 0 : 1)
                Color.clear
                    .casyGlass(in: Capsule(), clear: true)
                    .opacity(glass ? 1 : 0)
            }
            .frame(width: Self.knob.width, height: Self.knob.height)
            .scaleEffect(glass ? 1.3 : 1)
            .offset(x: CGFloat(pct) * travel)
            .zIndex(1)
            .allowsHitTesting(false)
        }
        .frame(height: 44)
        .contentShape(Rectangle())
        .animation(drag == nil ? .spring(response: 0.3, dampingFraction: 0.65) : nil, value: pct)
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .updating($touched) { _, touched, _ in touched = true }
                .onChanged { value in
                    if drag == nil {
                        touchRun += 1
                        withAnimation(.spring(duration: 0.18, bounce: 0.3)) { glass = true }
                    }
                    let next = Double(min(max(value.location.x - inset, 0), travel) / travel) * Double(last)
                    if Int(next.rounded()) != Int((drag ?? Double(picked)).rounded()) {
                        UISelectionFeedbackGenerator().selectionChanged()
                        if live { onPick(steps[Int(next.rounded())].count) }
                    }
                    drag = next
                }
                .onEnded { _ in letGo() }
        )
        .onChange(of: touched) { _, touched in if !touched { letGo() } }
    }

    private func letGo() {
        guard let drag else { return }
        let to = min(max(Int(drag.rounded()), 0), last)
        self.drag = nil
        if steps[to].count != count { onPick(steps[to].count) }
        // Glass until the spring has carried it onto the step.
        let run = touchRun
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.26) {
            guard run == touchRun else { return }
            withAnimation(.easeOut(duration: 0.2)) { glass = false }
        }
    }

    /// The counts under their steps; with many, only the ends.
    private func labels(step: Int, width: CGFloat, travel: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(steps.enumerated()), id: \.offset) { i, option in
                if steps.count <= Self.maxLabels || i == 0 || i == last {
                    Text(i == last ? CasyStrings.planHowManyAll(option.of) : String(option.count))
                        .font(.system(size: 12, weight: i == step ? .bold : .medium))
                        .foregroundStyle(i == step ? Theme.foreground.color : Theme.mutedForeground.color)
                        .fixedSize()
                        .modifier(
                            LabelAt(
                                x: i == 0 ? 0 : i == last ? width : Self.knob.width / 2 + CGFloat(i) / CGFloat(last) * travel,
                                anchor: i == 0 ? 0 : i == last ? 1 : 0.5))
                }
            }
        }
        // As wide as the track, so each label's offset is from its start.
        .frame(width: width, height: 20, alignment: .topLeading)
        .accessibilityHidden(true)
    }
}

/// A label placed by its start (0), middle (0.5) or end (1) at `x`.
private struct LabelAt: ViewModifier {
    let x: CGFloat
    let anchor: CGFloat
    @State private var size: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { size = $0 }
            .offset(x: x - size * anchor)
    }
}
