// Blind date (#311): blindDates.ts. The app asks a group in secret whether they are to
// meet, and how its day and its counts are said.

/// The blind date an event came from: nobody suggested it, and its title is the group's
/// name until somebody writes what they will do (`named`).
public struct EventBlind: Codable, Sendable, Equatable {
    public var id: String
    public var named: Bool

    public init(id: String, named: Bool) {
        self.id = id
        self.named = named
    }
}

/// "fredag" within a week, else "fredag den 15." ("Friday", "Friday 15 January"), as the
/// notification says it.
public func blindDay(_ at: Int64, now: Int64, _ lang: Lang) -> String {
    let weekday = weekdayName(at, lang)
    if at - now < 561_600_000 { return weekday }  // six and a half days
    let day = localDate(at, appTimeZone).day
    return lang == .da ? "\(weekday) den \(day)." : "\(weekday) \(day) \(monthName(at, lang))"
}

/// A count in words up to twelve, then in figures: "Alle fem kan", "Tre er på".
public func countWord(_ n: Int, _ lang: Lang) -> String {
    let words =
        lang == .da
        ? ["nul", "en", "to", "tre", "fire", "fem", "seks", "syv", "otte", "ni", "ti", "elleve", "tolv"]
        : ["none", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"]
    return words.indices.contains(n) ? words[n] : "\(n)"
}
