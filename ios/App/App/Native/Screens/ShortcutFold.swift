import CasyAPI
import CasyUI
import SwiftUI
import UIKit

/// A saved genvej folding into its square in Genveje (#341): the editor as it stood shrinks to the
/// square, its name coming out as it gets there. Ours, as iOS's own zoom makes a glass sheet
/// disappear while it runs (filmed on 28 Dec 2026).
struct ShortcutFold {
    /// The editor as it was on screen, and where, in the window.
    let picture: UIImage
    let from: CGRect
    /// The genvej's place in the grid, which outlives its id: a new one gets its own from the server.
    let place: Int
    let shortcut: Shortcut
    /// Its square, once the grid is there.
    var to: CGRect?

    /// The window's own drawing of `frame`; nil where nothing is to move.
    @MainActor static func picture(of frame: CGRect) -> UIImage? {
        guard !UIAccessibility.isReduceMotionEnabled, UIView.areAnimationsEnabled, !frame.isEmpty,
            let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first
        else { return nil }
        return UIGraphicsImageRenderer(size: frame.size).image { _ in
            window.drawHierarchy(
                in: CGRect(origin: CGPoint(x: -frame.minX, y: -frame.minY), size: window.bounds.size),
                afterScreenUpdates: false)
        }
    }
}

extension View {
    /// Over a sheet with Genveje in it: where the fold is drawn.
    func foldsShortcuts() -> some View { overlay { FoldLayer().allowsHitTesting(false).accessibilityHidden(true) } }
}

private struct FoldLayer: View {
    private let model = ShortcutsModel.shared
    @State private var progress: CGFloat = 0

    var body: some View {
        GeometryReader { box in
            if let fold = model.fold {
                // The sheet is drawn a little smaller than it is laid out: the window's
                // measures are put in this layer's.
                let window = box.frame(in: .global)
                let scale = window.width > 0 ? box.size.width / window.width : 1
                let from = local(fold.from, window, scale)
                FoldingCard(
                    fold: fold, from: from, to: fold.to.map { local($0, window, scale) } ?? from, progress: progress)
            }
        }
        .ignoresSafeArea()
        .onChange(of: model.fold?.to) { _, to in
            guard to != nil, progress == 0 else { return }
            withAnimation(.spring(response: 0.5, dampingFraction: 0.86)) {
                progress = 1
            } completion: {
                model.fold = nil
                progress = 0
            }
        }
    }

    private func local(_ r: CGRect, _ window: CGRect, _ scale: CGFloat) -> CGRect {
        CGRect(
            x: (r.minX - window.minX) * scale, y: (r.minY - window.minY) * scale, width: r.width * scale,
            height: r.height * scale)
    }
}

/// One moment of it: the picture as wide as the card, cut off below, giving way to the square's face.
private struct FoldingCard: View, @MainActor Animatable {
    let fold: ShortcutFold
    let from: CGRect
    let to: CGRect
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    private func between(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * progress }

    var body: some View {
        let width = max(1, between(from.width, to.width))
        let height = max(1, between(from.height, to.height))
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        // The picture is gone by the time its rows are too small to read.
        let faded = min(1, max(0, (progress - 0.25) / 0.45))
        ZStack {
            Theme.card.color.opacity(min(1, progress * 3))
            Image(uiImage: fold.picture)
                .resizable()
                .scaledToFill()
                .frame(width: width, height: height, alignment: .top)
                .opacity(1 - faded)
            ShortcutFace(shortcut: fold.shortcut, size: 17)
                .frame(width: max(1, to.width), height: max(1, to.height))
                .opacity(faded)
        }
        .frame(width: width, height: height)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Theme.border.color.opacity(min(1, progress * 3)), lineWidth: 1) }
        .position(x: between(from.midX, to.midX), y: between(from.midY, to.midY))
    }
}
