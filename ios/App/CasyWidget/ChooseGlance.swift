import AppIntents
import CasyCore

/// What it shows, chosen by holding the widget and pressing Rediger widget (#345). iOS draws
/// that sheet itself, in the phone's language, from this target's own Localizable.xcstrings.
struct ChooseGlance: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "choice.title"
    /// Only the widget's: nothing to find in Shortcuts.
    static let isDiscoverable = false

    @Parameter(title: "choice.show", default: .automatic)
    var show: GlanceShow
}

enum GlanceShow: String, AppEnum {
    case automatic, event, vote
    /// The name it had when it was a month, so one set to it stays.
    case calendar = "month"

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "choice.show"
    static let caseDisplayRepresentations: [GlanceShow: DisplayRepresentation] = [
        .automatic: "choice.automatic", .event: "choice.event", .vote: "choice.vote", .calendar: "choice.calendar",
    ]

    var choice: GlanceChoice { GlanceChoice(rawValue: rawValue) ?? .automatic }
}
