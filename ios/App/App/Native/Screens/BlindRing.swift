import CasyCore
import CasyUI
import SwiftUI

/// The knock every ring you haven't answered makes, on the month and in the pill at once.
@MainActor @Observable
final class BlindKnock {
    static let shared = BlindKnock()
    private(set) var beat = 0
    func knock() { beat += 1 }
}

/// A blind date's day (#311): its number with a ring round it, a line for each of those asked;
/// whole, once it is on. While you haven't answered it knocks (`BlindKnock`): the ring winds
/// back, clicks one line on, and as it lands the day bumps and a thin ring spreads from it.
/// The number stands still in the turn. Never for what somebody else did.
struct BlindDay<Number: View>: View {
    let mark: BlindMark
    /// The ring's box, 32 round a day on the month.
    let size: CGFloat
    @ViewBuilder let number: Number

    var body: some View {
        // No beat reaches a ring that is answered, or whole.
        if mark.knocks {
            KeyframeAnimator(initialValue: Knock(), trigger: BlindKnock.shared.beat) { knock in
                drawn(knock)
            } keyframes: { _ in
                let step = 360 / Double(max(1, min(mark.lines, BlindRing.most)))
                KeyframeTrack(\.angle) {
                    MoveKeyframe(0)
                    LinearKeyframe(-9, duration: 0.2, timingCurve: .easeInOut)
                    LinearKeyframe(step + 7, duration: 0.45, timingCurve: .easeInOut)
                    // Where it began, one line on: the same picture.
                    LinearKeyframe(step, duration: 0.2, timingCurve: .easeInOut)
                }
                KeyframeTrack(\.scale) {
                    LinearKeyframe(1, duration: 0.55)
                    LinearKeyframe(1.16, duration: 0.2, timingCurve: .easeOut)
                    LinearKeyframe(0.98, duration: 0.35, timingCurve: .easeOut)
                    LinearKeyframe(1, duration: 0.25, timingCurve: .easeOut)
                }
                KeyframeTrack(\.spread) {
                    MoveKeyframe(1)
                    LinearKeyframe(1, duration: 0.6)
                    LinearKeyframe(1.85, duration: 1.3, timingCurve: .easeOut)
                }
                KeyframeTrack(\.fade) {
                    LinearKeyframe(0, duration: 0.6)
                    LinearKeyframe(0.65, duration: 0.1)
                    LinearKeyframe(0, duration: 1.2, timingCurve: .easeOut)
                }
            }
        } else {
            drawn(Knock())
        }
    }

    private func drawn(_ knock: Knock) -> some View {
        ZStack {
            Circle()
                .stroke(Theme.primary.color, lineWidth: 1.5)
                .padding(0.75)
                .scaleEffect(knock.spread)
                .opacity(knock.fade)
            BlindRing(lines: mark.lines, closed: mark.closed)
                .stroke(Theme.primary.color, style: StrokeStyle(lineWidth: BlindRing.width, lineCap: .round))
                .rotationEffect(.degrees(knock.angle))
            number
        }
        .frame(width: size, height: size)
        .scaleEffect(knock.scale)
    }
}

/// A moment of the knock.
private struct Knock {
    var angle = 0.0
    var scale = 1.0
    var spread = 1.0
    var fade = 0.0
}

/// The ring alone: `lines` with the same room between, one gap at the top; whole when `closed`.
struct BlindRing: Shape {
    let lines: Int
    let closed: Bool

    static let width: CGFloat = 2.2
    /// More than this and they are only dots.
    static let most = 12

    nonisolated func path(in box: CGRect) -> Path {
        let radius = min(box.width, box.height) / 2 - 1.4
        let middle = CGPoint(x: box.midX, y: box.midY)
        var path = Path()
        guard !closed else {
            path.addArc(center: middle, radius: radius, startAngle: .zero, endAngle: .degrees(360), clockwise: false)
            return path
        }
        let count = max(2, min(lines, 12))
        let step = 360 / Double(count)
        // What is seen between two lines, and the round ends they each reach into it.
        let ends = Double(2.2 / radius) * 180 / .pi
        let gap = min(17, step * 0.27) + ends
        for i in 0..<count {
            let from = -90 + step * Double(i) + gap / 2
            path.move(to: CGPoint(
                x: middle.x + radius * cos(from * .pi / 180), y: middle.y + radius * sin(from * .pi / 180)))
            path.addArc(
                center: middle, radius: radius, startAngle: .degrees(from), endAngle: .degrees(from + step - gap),
                clockwise: false)
        }
        return path
    }
}
