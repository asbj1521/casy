/// The phone supplies details, the server supplies the priority. Match the
/// original occurrence before decorating it with a saved or pending choice.
public struct EventOccurrences: Sendable {
    private struct Span: Sendable, Hashable {
        let calendar: String
        let start: Int64
        let end: Int64

        init?(_ block: OverviewBlock) {
            guard let start = parseInstant(block.start), let end = parseInstant(block.end) else { return nil }
            calendar = block.calendarId
            self.start = start
            self.end = end
        }
    }

    private var sources: [String: [(span: Span, block: OverviewBlock)]] = [:]
    private var levels: [Span: String] = [:]
    /// The events the server keeps apart from the rest, with what the AI took them for (#310).
    private var guesses: [Span: String] = [:]

    public init(displayed: [OverviewBlock] = [], synced: [OverviewBlock] = []) {
        for block in displayed {
            if let span = Span(block) { sources[span.calendar, default: []].append((span, block)) }
        }
        for block in synced {
            if block.eventPriority != nil { set(block.eventPriority, for: block) }
            if let guess = block.guess, let span = Span(block) { guesses[span] = guess }
        }
    }

    public mutating func set(_ level: String?, for block: OverviewBlock) {
        if let span = Span(block) { levels[span] = level }
    }

    public func occurrence(_ segment: DaySegment) -> OverviewBlock? {
        guard let rows = sources[segment.calendarId] else { return nil }
        var found: Int?
        for i in rows.indices {
            let span = rows[i].span
            guard segment.continuesBefore ? span.start < segment.start : span.start == segment.start,
                  segment.continuesAfter ? span.end > segment.end : span.end == segment.end else { continue }
            // Two over the same days are told apart by which event it is, where the phone says.
            if let ref = segment.details?.ref, let other = rows[i].block.details?.ref, ref != other,
                rows.contains(where: { $0.block.details?.ref == ref && $0.span != span })
            { continue }
            if found != nil { return nil }
            found = i
        }
        guard let found else { return nil }
        let span = rows[found].span
        var block = rows[found].block
        // Sync merges adjoining phone events, all but the all-day ones the AI has guessed about.
        // Exclude the selected row by index, never by comparing its mutable fields with the
        // phone's copy.
        if block.details != nil, guesses[span] == nil {
            for i in rows.indices where i != found {
                let other = rows[i].span
                if guesses[other] != nil { continue }
                if other.start <= span.end && other.end >= span.start { return nil }
            }
        }
        block.eventPriority = levels[span]
        block.guess = guesses[span]
        return block
    }
}
