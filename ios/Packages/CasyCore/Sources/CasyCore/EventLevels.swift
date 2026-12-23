// How much one of your own events takes (#310), for what the app draws: the
// owner's own choice, what the AI guessed an all-day event takes, or its
// calendar's level. The server plans with the same rules (`levelOf` and
// `daytimeOf` in supabase/functions/_shared/eventPriority.ts).

/// The hours a day "Optaget om dagen" takes, in Danish time (the server's `DAYTIME`).
public let daytimeFrom = 8.0
public let daytimeTo = 17.0

/// The level that counts. A guess only ever speaks for a calendar its owner has left at normal;
/// in one they would skip anyway only a plain note is less than that.
public func eventLevel(own: String?, guess: String?, calendar: String) -> String {
    if let own { return own }
    if let guess, calendar == "normal" { return guess }
    return guess == "free" && calendar == "skip" ? "free" : calendar
}

/// The working hours of each day in [start, end).
public func daytime(_ start: Int64, _ end: Int64) -> [InstantSpan] {
    var out: [InstantSpan] = []
    var day = startOfDay(start, appTimeZone)
    while day < end {
        let from = max(start, atHour(day, daytimeFrom, appTimeZone))
        let to = min(end, atHour(day, daytimeTo, appTimeZone))
        if to > from { out.append(InstantSpan(start: from, end: to)) }
        day = addDays(day, 1, appTimeZone)
    }
    return out
}
