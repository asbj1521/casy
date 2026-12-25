// A screen's rows, for use inside a `List` (screens not yet redone in #281; the
// redone ones use CardList and CardRow, the web's own list): a choice, picking puts an
// orange tick at the end. At the largest text sizes the icon goes, so the words fit.

import SwiftUI

public enum RowTone: Sendable {
    /// `muted`: a row of something over (an event in Tidligere).
    case standard, danger, primary, muted

    var color: Color {
        switch self {
        case .standard: Theme.foreground.color
        case .muted: Theme.mutedForeground.color
        case .danger: Theme.red600.color
        case .primary: Theme.primary.color
        }
    }
}

private struct RowIcon: View {
    let systemImage: String?
    let color: Color
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        if let systemImage, !textSize.isAccessibilitySize {
            Image(systemName: systemImage)
                .foregroundStyle(color)
                .frame(width: 24)
                .accessibilityHidden(true)
        }
    }
}

private struct RowText: View {
    let label: String
    let detail: String?
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(color)
            if let detail {
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(Theme.mutedForeground.color)
            }
        }
    }
}

/// A choice: tap to pick it, an orange tick at the end when it is picked.
/// Disabled, it shows `value` instead of a tick.
public struct ListPickRow: View {
    private let label: String
    private let systemImage: String?
    private let detail: String?
    private let value: String?
    private let isSelected: Bool
    private let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    public init(
        _ label: String,
        isSelected: Bool,
        systemImage: String? = nil,
        detail: String? = nil,
        value: String? = nil,
        action: @escaping () -> Void
    ) {
        self.label = label
        self.isSelected = isSelected
        self.systemImage = systemImage
        self.detail = detail
        self.value = value
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                RowIcon(systemImage: systemImage, color: Theme.mutedForeground.color)
                RowText(label: label, detail: detail, color: Theme.foreground.color)
                Spacer(minLength: 8)
                if isEnabled {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.primary.color)
                        .opacity(isSelected ? 1 : 0)
                        .accessibilityHidden(true)
                } else if let value {
                    Text(value)
                        .font(.subheadline)
                        .foregroundStyle(Theme.mutedForeground.color)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
