// The glass and the buttons made of it. Every choice between iOS 26's real
// Liquid Glass and the frosted material before it is made here, never in a screen.

import SwiftUI

extension View {
    /// A capsule of glass behind the view: real on iOS 26, frosted before it.
    /// `clear` is Apple's clear glass, which shows what is behind it (the home
    /// page's toolbar, being tried, #281).
    @ViewBuilder
    public func casyGlass(clear: Bool = false) -> some View {
        if #available(iOS 26, macOS 26, *) {
            glassEffect(clear ? .clear.interactive() : .regular.interactive(), in: .capsule)
        } else {
            background(clear ? .ultraThinMaterial : .regularMaterial, in: Capsule())
        }
    }
}

extension View {
    /// A bar over a scroll view's top, as the web's glass header (#281): the
    /// page's own colour at rest, never a grey band. On iOS 26 what scrolls
    /// under it is softened by the system's scroll edge (native on purpose);
    /// before it, the bar is the page's colour.
    @ViewBuilder
    public func casyTopBar<Bar: View>(@ViewBuilder _ bar: () -> Bar) -> some View {
        if #available(iOS 26, macOS 26, *) {
            safeAreaBar(edge: .top, spacing: 0) { bar() }
                .scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            safeAreaInset(edge: .top, spacing: 0) { bar().background(Theme.background.color) }
        }
    }

    /// The same along the bottom, for a button with a line of words under it:
    /// rows scrolling behind it are softened, so the words can be read.
    @ViewBuilder
    public func casyBottomBar<Bar: View>(@ViewBuilder _ bar: () -> Bar) -> some View {
        if #available(iOS 26, macOS 26, *) {
            safeAreaBar(edge: .bottom) { bar() }
                .scrollEdgeEffectStyle(.soft, for: .bottom)
        } else {
            safeAreaInset(edge: .bottom) { bar().background(Theme.background.color) }
        }
    }
}

extension View {
    /// Glass in any shape (a selection turned to glass while it moves, #281):
    /// Apple's real Liquid Glass on iOS 26, `clear` for the kind that floats
    /// over content and shows it (no tint, no shadow of ours: both made it
    /// murky), frosted before iOS 26.
    @ViewBuilder
    public func casyGlass<S: Shape>(in shape: S, clear: Bool = false) -> some View {
        if #available(iOS 26, macOS 26, *) {
            glassEffect(clear ? .clear.interactive() : .regular.interactive(), in: shape)
        } else {
            background(clear ? .ultraThinMaterial : .regularMaterial, in: shape)
        }
    }
}

/// How a pressed capsule answers: a small shrink, as on the web. Not on
/// iOS 26's glass, whose own answer (it swells, lights and springs back, the
/// liquid part) is Apple's: a shrink of ours on top fought it and cut it short.
private struct PressStyle: ButtonStyle {
    let scale: CGFloat
    /// The capsule is interactive glass.
    var glass = true

    func makeBody(configuration: Configuration) -> some View {
        let shrinks: Bool = {
            if #available(iOS 26, macOS 26, *) { return !glass }
            return true
        }()
        configuration.label
            .scaleEffect(shrinks && configuration.isPressed ? scale : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

public enum FlowButtonKind: Sendable {
    /// The way on: orange.
    case main
    /// The second choice beside it: the text's own colour.
    case quiet
    /// What is lost for good: red.
    case danger
    /// Solid orange, kept for the one answer a screen is for: an invitation's
    /// yes (design.md, rule 2; `InviteAction` on the web).
    case solid
}

/// A screen's main action, a full-width glass capsule. One per sheet or screen,
/// pinned along the bottom with `.safeAreaInset(edge: .bottom)`.
public struct FlowButton<Label: View>: View {
    private let kind: FlowButtonKind
    private let busy: Bool
    private let action: () -> Void
    private let label: Label
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 48
    @Environment(\.isEnabled) private var isEnabled

    public init(
        kind: FlowButtonKind = .main,
        busy: Bool = false,
        action: @escaping () -> Void,
        @ViewBuilder label: () -> Label
    ) {
        self.kind = kind
        self.busy = busy
        self.action = action
        self.label = label()
    }

    private var foreground: Color {
        switch kind {
        case .main: Theme.primary.color
        case .quiet: Theme.foreground.color
        case .danger: Theme.red600.color
        case .solid: Theme.primaryForeground.color
        }
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if busy { ProgressView().controlSize(.small) }
                label
            }
            .font(.body.weight(kind == .quiet ? .semibold : .bold))
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity, minHeight: height)
            .contentShape(Capsule())
            .background {
                if kind == .solid { Capsule().fill(Theme.cta.color) }
            }
            .modifier(GlassUnlessSolid(solid: kind == .solid))
            .opacity(isEnabled && !busy ? 1 : 0.5)
        }
        .buttonStyle(PressStyle(scale: 0.98, glass: kind != .solid))
        .disabled(busy)
    }
}

public enum GlassButtonSize: Sendable {
    case medium, small
}

/// A button on its own: a glass capsule with orange text and icon.
public struct GlassButton<Label: View>: View {
    private let systemImage: String?
    private let icon: String?
    private let size: GlassButtonSize
    private let busy: Bool
    private let action: () -> Void
    private let label: Label
    @Environment(\.isEnabled) private var isEnabled

    public init(
        systemImage: String? = nil,
        icon: String? = nil,
        size: GlassButtonSize = .medium,
        busy: Bool = false,
        action: @escaping () -> Void,
        @ViewBuilder label: () -> Label
    ) {
        self.systemImage = systemImage
        self.icon = icon
        self.size = size
        self.busy = busy
        self.action = action
        self.label = label()
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if busy {
                    ProgressView().controlSize(.small)
                } else if let icon {
                    // The web's lucide icon: 20 on the medium button, 16 on the small.
                    LucideIcon(icon, size: size == .medium ? 20 : 16)
                } else if let systemImage {
                    Image(systemName: systemImage)
                }
                label
            }
            .font(size == .medium ? .body : .subheadline.weight(.semibold))
            .foregroundStyle(Theme.primary.color)
            .padding(.horizontal, size == .medium ? 18 : 14)
            // 44 points to touch, however small it is drawn.
            .frame(minHeight: size == .medium ? 44 : 36)
            .casyGlass()
            .contentShape(Capsule())
            .frame(minHeight: 44)
            .opacity(isEnabled && !busy ? 1 : 0.5)
        }
        .buttonStyle(PressStyle(scale: 0.95))
        .disabled(busy)
    }
}

/// The glass under every main button but the solid one.
private struct GlassUnlessSolid: ViewModifier {
    let solid: Bool

    func body(content: Content) -> some View {
        if solid { content } else { content.casyGlass() }
    }
}
