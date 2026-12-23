import CasyCore
import CasyUI
import SwiftUI

/// When a time is green in everyone's calendars together (#308): along the bottom, on glass,
/// Planlæg's own slider, the month turning green over it as it moves. There only when there is
/// something to choose: never with two, who both have to be able to. The title is the rule
/// itself, so nothing explains it, and beside it stands the first day it gives. Who must be
/// there comes in over both, so nothing under the finger moves.
struct TogetherRuleBar: View {
    /// How high it is without the faces, for what must keep clear of it.
    @Binding var low: CGFloat
    /// To the first day that works.
    let show: (Int64) -> Void

    /// The faces' row over the rule.
    static let faces: CGFloat = 46

    private let model = TogetherModel.shared
    @ScaledMetric(relativeTo: .subheadline) private var scaled: CGFloat = 15
    /// No larger than the rule and its day have room for side by side, so all of it is one size.
    private var textSize: CGFloat { min(scaled, 19) }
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
        let steps = steps
        let asks = model.asksWho, month = model.day == nil
        let glass = RoundedRectangle(cornerRadius: 28, style: .continuous)
        // The faces' room is always there and only the glass behind grows up over it, so nothing
        // changes place under the finger, or falls through the title as it fades.
        VStack(alignment: .leading, spacing: 0) {
            // The room only: a hidden row in it kept VoiceOver from the whole bar.
            ZStack {
                if asks {
                    must.transition(
                        .asymmetric(
                            insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.1)),
                            removal: .opacity.animation(.easeOut(duration: 0.1))))
                }
            }
            .frame(height: Self.faces)
            HStack(spacing: 8) {
                Text(title)
                    .foregroundStyle(Theme.foreground.color)
                    .accessibilityIdentifier("together.rule")
                Spacer(minLength: 0)
                first(steps.first { $0.count == model.counted - model.without })
                    .opacity(month ? 1 : 0)
                    .allowsHitTesting(month)
                    .accessibilityHidden(!month)
            }
            .font(.system(size: textSize, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(minHeight: 32)
            HowManySlider(steps: steps, count: model.counted - model.without, name: "together.howMany", live: true, bare: true) {
                model.allow(model.counted - $0)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 8)
        .padding(.bottom, 2)
        .background {
            Color.clear
                .contentShape(glass)
                // A press beside the slider is not for the day under it.
                .onTapGesture {}
                .casyGlass(in: glass)
                .padding(.top, asks ? 0 : Self.faces)
                .animation(.snappy(duration: 0.3), value: asks)
                .accessibilityHidden(true)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { low = $0 - Self.faces }
        .accessibilityElement(children: .contain)
    }

    /// How much sooner that is than with everyone, else which day; pressed, the day itself.
    @ViewBuilder private func first(_ step: HowManyStep?) -> some View {
        if let step {
            Button { if let day = model.first?.day { show(day) } } label: {
                Text(verbatim: step.date)
                    .foregroundStyle(model.first == nil ? Theme.mutedForeground.color : Theme.primary.color)
                    .contentTransition(.numericText())
                    .frame(minHeight: 32)
                    .contentShape(Rectangle().inset(by: -6))
            }
            .buttonStyle(.plain)
            .disabled(model.first == nil)
            .accessibilityIdentifier("together.first")
        }
    }

    /// Who no time is green without, while somebody may be missing.
    private var must: some View {
        HStack(spacing: 10) {
            Text(CasyStrings.togetherMust)
                .font(.system(size: textSize - 2, weight: .medium))
                .foregroundStyle(Theme.mutedForeground.color)
                .fixedSize()
                .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) { ForEach(model.shown.compactMap(model.person)) { face($0) } }
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        }
        .frame(height: Self.faces)
    }

    private func face(_ person: TogetherPerson) -> some View {
        let on = model.rule.must.contains(person.id)
        return Button { model.toggleMust(person.id) } label: {
            TogetherFace(person: person, size: 34, ring: true)
                .overlay(alignment: .bottomTrailing) {
                    LucideIcon("check", size: 10)
                        .foregroundStyle(.white)
                        .frame(width: 15, height: 15)
                        .background(Theme.cta.color, in: Circle())
                        .padding(1.5)
                        .background(Theme.card.color, in: Circle())
                        .offset(x: 4, y: 3)
                        .scaleEffect(on ? 1 : 0.4)
                        .opacity(on ? 1 : 0)
                }
                .frame(width: 44, height: 46)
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
