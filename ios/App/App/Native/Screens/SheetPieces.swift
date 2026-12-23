import CasyUI
import SwiftUI

/// The web's `ListPickRow` in a `CardList`: a row that is picked by a tap,
/// its 20 point orange tick at the end while picked (room kept for it while
/// not). `value` instead of the tick for a row that can't be picked (someone
/// already invited).
struct PickRow<Leading: View>: View {
    let label: String
    var detail: String?
    let picked: Bool
    var value: String?
    /// The detail over several lines instead of cut short.
    var wrap = false
    let action: () -> Void
    @ViewBuilder let leading: () -> Leading

    var body: some View {
        Button(action: action) {
            CardRow(label, detail: detail, value: value, wrap: wrap, leading: leading) {
                if value == nil {
                    LucideIcon("check", size: 20)
                        .foregroundStyle(Theme.primary.color)
                        .opacity(picked ? 1 : 0)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.cardRow)
        .disabled(value != nil)
        .accessibilityAddTraits(picked ? .isSelected : [])
    }
}

extension PickRow where Leading == EmptyView {
    init(_ label: String, picked: Bool, action: @escaping () -> Void) {
        self.init(label: label, picked: picked, action: action, leading: { EmptyView() })
    }
}

extension View {
    /// The web's BottomSheet on a phone: as tall as what is in it (`content`,
    /// measured, plus the bar and the main button), never past 85 % of the
    /// screen, where it scrolls. Below full height iOS draws it in its glass.
    func sheetFits(_ content: CGFloat, chrome: CGFloat = 150) -> some View {
        presentationDetents([.height(sheetHeight(content + chrome))])
    }

    /// The same for a sheet whose content changes while it is open: it glides to its new
    /// height, where a new detent alone makes it jump. `most` is how much of the screen it may take.
    func sheetGlides(_ content: CGFloat, chrome: CGFloat, most: CGFloat = 0.85) -> some View {
        modifier(SheetGlide(height: sheetHeight(content + chrome, most: most)))
    }

    /// PictureButton's badge: 24, -bottom-0.5 -right-0.5, a 2 point ring in
    /// the card's colour, bg-secondary, a 14 point camera (a spinner while busy).
    func cameraBadge(busy: Bool = false) -> some View {
        overlay(alignment: .bottomTrailing) {
            ZStack {
                Circle().fill(Theme.secondary.color)
                Circle().strokeBorder(Theme.card.color, lineWidth: 2)
                Group {
                    if busy {
                        ProgressView().controlSize(.mini)
                    } else {
                        LucideIcon("camera", size: 14)
                    }
                }
                .foregroundStyle(Theme.foreground.color)
            }
            .frame(width: 24, height: 24)
            .offset(x: 2, y: 2)
        }
    }
}

/// As tall as asked for, and at most this much of the screen.
@MainActor private func sheetHeight(_ height: CGFloat, most: CGFloat = 0.85) -> CGFloat {
    let screen =
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen.bounds.height }
        .first ?? 844
    return min(height, screen * most)
}

/// iOS moves a sheet between two heights it may have, so it has both while it moves and
/// only the new one after: there is never a second height to drag it to.
private struct SheetGlide: ViewModifier {
    let height: CGFloat
    @State private var at: PresentationDetent
    @State private var heights: Set<PresentationDetent>
    /// Up and at rest: until then it is still finding its height, and rises to it.
    @State private var up = false

    init(height: CGFloat) {
        self.height = height
        _at = State(initialValue: .height(height))
        _heights = State(initialValue: [.height(height)])
    }

    func body(content: Content) -> some View {
        content
            .presentationDetents(heights, selection: $at)
            .presentationDragIndicator(.hidden)
            .task {
                try? await Task.sleep(for: .seconds(0.6))
                up = true
            }
            .task(id: height) {
                let next = PresentationDetent.height(height)
                guard next != at || heights != [next] else { return }
                if up {
                    heights = [at, next]
                    // The sheet learns it may be there before it is asked to go.
                    try? await Task.sleep(for: .milliseconds(20))
                    at = next
                    try? await Task.sleep(for: .seconds(0.5))
                    guard !Task.isCancelled else { return }
                }
                at = next
                heights = [next]
            }
    }
}
