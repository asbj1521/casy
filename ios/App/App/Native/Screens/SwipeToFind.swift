import CasyUI
import SwiftUI

/// Planlæg's main action as a swipe (#284): drag the handle across to find
/// the day, like slide to unlock. The words shimmer along the track and fade
/// as the handle goes; light ticks on the way, a firm one at the end, which
/// starts the search. Let go early and it springs back; a tap nudges it, as
/// a hint. VoiceOver and Switch Control can't swipe: there it is the plain
/// button (FlowButton). Reduced motion: no spring, still a swipe.
struct SwipeToFind: View {
    let label: String
    let accessibilityTitle: String
    var identifier = "plan.find"
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 56

    /// How far the handle is dragged, in points.
    @State private var offset: CGFloat = 0
    @State private var dragging = false
    @State private var done = false
    /// The quarter last ticked, so each is felt once per swipe.
    @State private var ticked = 0

    /// Let go past this share of the way, it finds.
    private static let enough: CGFloat = 0.85

    var body: some View {
        if voiceOver || switchControl {
            FlowButton(action: action) { Text(accessibilityTitle) }
                .accessibilityIdentifier(identifier)
        } else {
            track
        }
    }

    private var track: some View {
        GeometryReader { geo in
            let knob = height - 8
            let travel = max(geo.size.width - knob - 8, 1)
            let progress = min(max(offset / travel, 0), 1)
            ZStack(alignment: .leading) {
                // The way travelled, filling in behind the handle.
                Capsule()
                    .fill(Theme.primary.color.opacity(0.14))
                    .frame(width: offset + knob + 8)
                Shimmer(text: label, active: isEnabled && !dragging && !done && !reduceMotion)
                    .frame(maxWidth: .infinity)
                    .padding(.leading, knob * 0.6)
                    .opacity(Double(max(0, 1 - progress * 1.8)))
                Circle()
                    .fill(Theme.cta.color)
                    .overlay {
                        LucideIcon(done ? "check" : "arrow-right", size: 22)
                            .foregroundStyle(.white)
                    }
                    .frame(width: knob, height: knob)
                    .scaleEffect(dragging ? 1.06 : 1)
                    .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
                    .padding(.leading, 4)
                    .offset(x: offset)
            }
            .frame(height: height)
            .contentShape(Capsule())
            .gesture(drag(travel: travel))
            .simultaneousGesture(TapGesture().onEnded { nudge() })
        }
        .frame(height: height)
        .casyGlass(in: Capsule(), clear: true)
        .opacity(isEnabled ? 1 : 0.5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityTitle)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
        .accessibilityIdentifier(identifier)
        .onDisappear { reset() }
    }

    private func drag(travel: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                guard isEnabled, !done else { return }
                if !dragging {
                    dragging = true
                    ticked = 0
                }
                offset = min(max(value.translation.width, 0), travel)
                let quarter = Int(offset / travel * 4)
                if quarter > ticked, quarter < 4 {
                    ticked = quarter
                    UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.6)
                }
            }
            .onEnded { value in
                guard isEnabled, !done else { return }
                dragging = false
                // A quick flick counts too: where it would have come to rest.
                let landed = max(offset, min(value.predictedEndTranslation.width, travel))
                if landed / travel >= Self.enough {
                    done = true
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .snappy(duration: 0.18)) {
                        offset = travel
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { action() }
                } else {
                    withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.35, dampingFraction: 0.62)) {
                        offset = 0
                    }
                }
            }
    }

    /// A tap shows the way: the handle hops a little to the right and back.
    private func nudge() {
        guard isEnabled, !dragging, !done else { return }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        if reduceMotion { return }
        withAnimation(.easeOut(duration: 0.14)) { offset = 22 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) { offset = 0 }
        }
    }

    /// Back at the start for next time (Ret planen brings the sheet back).
    private func reset() {
        done = false
        dragging = false
        offset = 0
    }
}

/// The track's words with a band of light running along them, as iOS's
/// slide to unlock drew it.
private struct Shimmer: View {
    let text: String
    let active: Bool
    @State private var phase: CGFloat = -1

    var body: some View {
        let words = Text(text)
            .font(.body.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        words
            .foregroundStyle(Theme.primary.color.opacity(0.55))
            .overlay {
                if active {
                    words
                        .foregroundStyle(Theme.primary.color)
                        .mask {
                            GeometryReader { geo in
                                LinearGradient(
                                    colors: [.clear, .white, .clear], startPoint: .leading, endPoint: .trailing
                                )
                                .frame(width: geo.size.width * 0.45)
                                .offset(x: phase * geo.size.width)
                            }
                        }
                }
            }
            .onAppear { run() }
            .onChange(of: active) { _, on in if on { run() } }
    }

    private func run() {
        guard active else { return }
        phase = -0.5
        withAnimation(.linear(duration: 2.2).repeatForever(autoreverses: false)) { phase = 1.1 }
    }
}

extension View {
    /// A main action pinned along a scrolling sheet's bottom (#284): on iOS 26
    /// a bar with the system's scroll edge effect, which fades and
    /// blurs what scrolls under it, so clear glass over the sheet's controls
    /// stays clear (hard: a firmer shade, so an orange control under it never
    /// shows through, #284); before 26 the plain inset.
    @ViewBuilder func swipeBar<Bar: View>(@ViewBuilder _ bar: () -> Bar) -> some View {
        if #available(iOS 26.0, *) {
            safeAreaBar(edge: .bottom, content: bar)
                .scrollEdgeEffectStyle(.hard, for: .bottom)
        } else {
            safeAreaInset(edge: .bottom, content: bar)
        }
    }
}
