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

    public init(displayed: [OverviewBlock] = [], synced: [OverviewBlock] = []) {
        for block in displayed {
            if let span = Span(block) { sources[span.calendar, default: []].append((span, block)) }
        }
        for block in synced where block.eventPriority != nil {
            set(block.eventPriority, for: block)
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
            if found != nil { return nil }
            found = i
        }
        guard let found else { return nil }
        let span = rows[found].span
        var block = rows[found].block
        // Sync merges adjoining phone events. Exclude the selected row by
        // index, never by comparing its mutable fields with the phone's copy.
        if block.details != nil {
            for i in rows.indices where i != found {
                let other = rows[i].span
                if other.start <= span.end && other.end >= span.start { return nil }
            }
        }
        block.eventPriority = levels[span]
        return block
    }
}
