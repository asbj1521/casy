import CasyCore
import CasyUI
import SwiftUI
import UIKit

/// "Hvad skal I" written in a bar of its own on the keyboard, as Messages does:
/// typed inside the Planlæg sheet, iOS lifts the sheet for the keyboard, draws
/// it solid, and drops it back with a jolt at its bottom edge (recorded frame by
/// frame on the phone, Dec 2026). The bar lives in a window over everything, so
/// the sheet never moves; what is typed is the sheet's own field's text.
@MainActor final class PlanComposer {
    static let shared = PlanComposer()
    private var window: UIWindow?

    /// Opens the bar, the keyboard with it; `ask` sends what is written to the AI.
    func open(ask: @escaping () -> Void) {
        guard window == nil,
            let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive })
        else { return }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .normal + 5
        window.backgroundColor = .clear
        let host = UIHostingController(
            rootView: PlanComposerView(
                close: { [weak self] in self?.close() },
                ask: { [weak self] in
                    self?.close()
                    ask()
                }))
        host.view.backgroundColor = .clear
        window.rootViewController = host
        // Casy's own light or dark, as the sheet under it.
        window.overrideUserInterfaceStyle = scene.windows.first { $0.isKeyWindow }?.overrideUserInterfaceStyle ?? .unspecified
        window.makeKeyAndVisible()
        self.window = window
        PlanModel.shared.composing = true
    }

    /// Puts the keyboard away; the bar goes down with it, then is gone.
    func close() {
        guard let window else { return }
        self.window = nil
        PlanModel.shared.composing = false
        window.endEditing(true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { window.isHidden = true }
    }
}

private struct PlanComposerView: View {
    let close: () -> Void
    let ask: () -> Void
    @Bindable private var model = PlanModel.shared
    @FocusState private var focused: Bool
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 48
    @ScaledMetric(relativeTo: .body) private var textSize: CGFloat = 17

    private var written: Bool { !model.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var limit: Int { model.aiOn ? PlanModel.maxDescription : PlanModel.maxName }
    private var sends: Bool { model.aiOn && written }

    var body: some View {
        ZStack(alignment: .bottom) {
            // A tap anywhere else puts it away.
            Color.black.opacity(0.001)
                .ignoresSafeArea()
                .onTapGesture { close() }
                .accessibilityHidden(true)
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
                .onSubmit { sends ? ask() : close() }
                .accessibilityLabel(CasyStrings.planName)
                .accessibilityIdentifier("plan.compose")
                if sends {
                    Button(action: ask) {
                        LucideIcon("sparkles", size: 20)
                            .foregroundStyle(Theme.primary.color)
                            .frame(width: 36, height: 36)
                            .background(Theme.primary.color.opacity(0.1), in: Circle())
                            .frame(width: 44, height: 44)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
                    .accessibilityLabel(CasyStrings.aiStart)
                    .accessibilityIdentifier("plan.compose.ai")
                }
            }
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: sends)
            .padding(.leading, 14)
            .padding(.trailing, sends ? 4 : 14)
            .frame(minHeight: height)
            // The sheet's field, as it looks lit.
            .background(Theme.card.color, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.primary.color, lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.25), radius: 12, y: 2)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
        .onAppear { focused = true }
    }
}
