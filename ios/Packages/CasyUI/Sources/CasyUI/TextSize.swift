// The app follows the iPhone's text size (#216, #331), as src/lib/textSize.ts does
// for the website's page: every size is written as drawn at the normal setting
// (`.casy(size: 15)`) and grows with the phone's body text, up to 1.35 times (past
// that the month's seven columns have no room left), never smaller than drawn. Text
// under 12, a calendar's tiny labels, stays as drawn.

import Observation
import SwiftUI

#if canImport(UIKit)
    import UIKit
#endif

/// Read while a view draws itself, so SwiftUI draws the view again when the setting changes.
@Observable
public final class TextSize: @unchecked Sendable {
    static let shared = TextSize()

    /// Set on the main thread only, as iOS says the setting has changed.
    private var scale: CGFloat = TextSize.phones

    private init() {
        #if canImport(UIKit)
            NotificationCenter.default.addObserver(
                forName: UIContentSizeCategory.didChangeNotification, object: nil, queue: .main
            ) { [weak self] _ in self?.scale = TextSize.phones }
        #endif
    }

    /// iOS's body text now against its 17 at the normal setting.
    private static var phones: CGFloat {
        #if canImport(UIKit)
            min(1.35, max(1, UIFont.preferredFont(forTextStyle: .body).pointSize / 17))
        #else
            1
        #endif
    }

    /// A size as drawn, at the phone's text size.
    public static func scaled(_ size: CGFloat) -> CGFloat {
        size < 12 ? size : size * shared.scale
    }

    /// Large enough that decoration goes so the words fit: a row's icon, a group's
    /// faces (the web's `large-text:`).
    public static var isLarge: Bool { shared.scale >= 1.15 }
}

extension Font {
    /// The system font at `size` as drawn, grown with the phone's text size.
    public static func casy(size: CGFloat, weight: Font.Weight? = nil, design: Font.Design? = nil) -> Font {
        .system(size: TextSize.scaled(size), weight: weight, design: design)
    }
}
