import CasyCore
import CasyUI
import SwiftUI
import UIKit

/// "Hvad skal I" written on the keyboard, as Messages does: typed inside the
/// Planlæg sheet, iOS lifts the sheet for the keyboard, draws it solid and drops
/// it back with a jolt at its bottom edge (recorded frame by frame on the phone,
/// Dec 2026). So the field itself goes down onto the keyboard, in a window over
/// everything, and back into its place: one field, and the sheet never moves.
@MainActor final class PlanComposer: NSObject {
    static let shared = PlanComposer()
    private var window: UIWindow?
    /// The field, moved as a view (UIKit), never laid out anew while it moves:
    /// redrawn on every step, typed letters went missing.
    private var bar: UIView?
    private var from: CGRect = .zero
    private var ask: () -> Void = {}
    private var leaving = false
    private var scale: CGFloat = 1
    /// Lit (orange) while written in; fading back as it flies home, so it lands
    /// looking just like the sheet's own field.
    private let look = ComposerLook()
    /// The window that had the keys before: it gets them back, or the sheet
    /// can't open its pickers (the AI's filling-in turns the wheels in them).
    private weak var before: UIWindow?

    /// The field, from where it stands in the sheet (`from`, on screen), onto
    /// the keyboard; `ask` sends what is written to the AI.
    func open(from: CGRect, scale: CGFloat = 1, ask: @escaping () -> Void) {
        guard window == nil, from.width > 0,
            let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive })
        else { return }
        self.from = from
        self.ask = ask
        leaving = false
        look.lit = true
        look.mic = true
        before = scene.windows.first { $0.isKeyWindow }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .normal + 5
        window.backgroundColor = .clear
        let root = UIViewController()
        root.view.backgroundColor = .clear
        // A tap anywhere else puts it away.
        let tap = UITapGestureRecognizer(target: self, action: #selector(tappedBeside))
        root.view.addGestureRecognizer(tap)
        let host = UIHostingController(
            rootView: PlanComposerView(
                look: look,
                send: { [weak self] in self?.send() }, leave: { [weak self] in self?.leave() },
                focusLost: { [weak self] in self?.focusLost() }))
        host.view.backgroundColor = .clear
        // The bar is moved by hand: no safe area or keyboard room inside it.
        host.safeAreaRegions = []
        root.addChild(host)
        // Laid out at the field's own size and drawn at the sheet's scale, so
        // its words are exactly the size they are in the sheet.
        self.scale = scale
        host.view.frame = CGRect(x: from.minX, y: from.minY, width: from.width / scale, height: from.height / scale)
        host.view.layer.anchorPoint = .zero
        host.view.layer.position = from.origin
        host.view.transform = CGAffineTransform(scaleX: scale, y: scale)
        root.view.addSubview(host.view)
        host.didMove(toParent: root)
        window.rootViewController = root
        // Casy's own light or dark, as the sheet under it.
        window.overrideUserInterfaceStyle = scene.windows.first { $0.isKeyWindow }?.overrideUserInterfaceStyle ?? .unspecified
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(keyboardShows(_:)), name: UIResponder.keyboardWillShowNotification, object: nil)
        center.addObserver(self, selector: #selector(keyboardHides(_:)), name: UIResponder.keyboardWillHideNotification, object: nil)
        PlanModel.shared.composing = true
        window.makeKeyAndVisible()
        self.window = window
        bar = host.view
    }

    /// Gone at once (Planlæg closing).
    func close() {
        guard let window else { return }
        window.endEditing(true)
        finish()
    }

    @objc private func tappedBeside(_ tap: UITapGestureRecognizer) {
        guard let bar, !bar.frame.contains(tap.location(in: tap.view)) else { return }  // frame includes the transform
        leave()
    }

    /// To the AI once the field is home: its filling-in plays in the sheet.
    private func send() {
        let ask = ask
        leave(then: ask)
    }

    /// Back up into its place as the keyboard goes down, its orange fading on
    /// the way: one motion, landing as the sheet's own field.
    private func leave(then: @escaping () -> Void = {}) {
        guard window != nil, !leaving else { return }
        leaving = true
        withAnimation(.easeOut(duration: 0.3)) {
            look.lit = false
            look.mic = true
        }
        move(to: from.minY, duration: 0.3, curve: 7) { [weak self] in
            self?.finish()
            then()
        }
        window?.endEditing(true)
    }

    @objc private func keyboardShows(_ note: Notification) {
        guard !leaving else { return }
        let end = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect) ?? .zero
        move(to: end.minY - from.height - 10, duration: Self.duration(note), curve: Self.curve(note)) {}
    }

    /// The keyboard can go while the field still has it in mind (another
    /// keyboard, dictation, a hardware one): the field then waits at the
    /// bottom. It goes back only when it is done with (`focusLost`).
    @objc private func keyboardHides(_ note: Notification) {
        guard !leaving, let window else { return }
        let bottom = window.bounds.height - window.safeAreaInsets.bottom
        move(to: bottom - from.height - 10, duration: Self.duration(note), curve: Self.curve(note)) {}
    }

    /// The field let go of the keyboard (return, ✨, a tap beside, swiped away).
    /// A beat later: return (send) is heard first when it was what let go.
    private func focusLost() { DispatchQueue.main.async { [weak self] in self?.leave() } }

    private func move(to y: CGFloat, duration: Double, curve: UInt, then: @escaping () -> Void) {
        guard let bar else { return }
        UIView.animate(
            withDuration: duration, delay: 0,
            options: [UIView.AnimationOptions(rawValue: curve << 16), .beginFromCurrentState]
        ) {
            // Moved, not laid out anew: a frame change re-laid the field out
            // and the move happened in one frame.
            bar.transform = CGAffineTransform(translationX: 0, y: y - self.from.minY)
                .scaledBy(x: self.scale, y: self.scale)
        } completion: { _ in then() }
    }

    private func finish() {
        NotificationCenter.default.removeObserver(self)
        // The sheet's own field shown first, under the landed bar; the bar goes
        // once that is drawn (gone the same moment, a frame showed neither).
        PlanModel.shared.composing = false
        let window = window
        self.window = nil
        bar = nil
        before?.makeKey()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { window?.isHidden = true }
    }

    private static func duration(_ note: Notification) -> Double {
        note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0.25
    }

    private static func curve(_ note: Notification) -> UInt {
        note.userInfo?[UIResponder.keyboardAnimationCurveUserInfoKey] as? UInt ?? 7
    }
}

@Observable final class ComposerLook {
    var lit = true
    /// The sheet's microphone, seen only as the field leaves the sheet and as it
    /// lands there again: on the keyboard it can't be pressed, so it isn't shown.
    var mic = true
}

private struct PlanComposerView: View {
    let look: ComposerLook
    let send: () -> Void
    let leave: () -> Void
    let focusLost: () -> Void
    @Bindable private var model = PlanModel.shared
    @FocusState private var focused: Bool
    @ScaledMetric(relativeTo: .body) private var textSize: CGFloat = 17

    private var written: Bool { !model.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var limit: Int { model.aiOn ? PlanModel.maxDescription : PlanModel.maxName }
    private var sends: Bool { model.aiOn && written }

    var body: some View {
        field
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onAppear {
                focused = true
                withAnimation(.easeOut(duration: 0.15)) { look.mic = false }
            }
            .onChange(of: focused) { _, now in if !now { focusLost() } }
    }

    /// The sheet's field as it looks lit: same size, same words, ✨ to send.
    private var field: some View {
        HStack(spacing: 0) {
            TextField(
                "", text: Binding(get: { model.name }, set: { model.name = String($0.prefix(limit)) }),
                prompt: Text(CasyStrings.planNamePlaceholder).foregroundStyle(Theme.mutedForeground.color)
            )
            .font(.system(size: textSize))
            .foregroundStyle(Theme.foreground.color)
            .textFieldStyle(.plain)
            .focused($focused)
            // Fixed while typing (a key that changes reloads the keyboard).
            .submitLabel(model.aiOn ? .go : .done)
            .onSubmit { sends ? send() : leave() }
            .accessibilityLabel(CasyStrings.planName)
            .accessibilityIdentifier("plan.compose")
            if model.aiOn {
                Group {
                    if sends {
                        Button(action: send) {
                            LucideIcon("sparkles", size: 20)
                                .foregroundStyle(Theme.primary.color)
                                .frame(width: 36, height: 36)
                                .background(Theme.primary.color.opacity(0.1), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(CasyStrings.aiStart)
                        .accessibilityIdentifier("plan.compose.ai")
                    } else {
                        // Its place is kept, so the words never move as ✨ comes.
                        LucideIcon("mic", size: 20).foregroundStyle(Theme.primary.color).frame(width: 36, height: 36)
                            .opacity(look.mic ? 1 : 0)
                            .accessibilityHidden(true)
                    }
                }
                .frame(width: 44, height: 44)
                .padding(.trailing, 6)
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, model.aiOn ? 0 : 14)
        .background(Theme.card.color, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(look.lit ? Theme.primary.color : Theme.border.color, lineWidth: 1)
        }
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Theme.primary.color.opacity(look.lit ? 0.2 : 0))
                .padding(-2)
        }
    }
}
