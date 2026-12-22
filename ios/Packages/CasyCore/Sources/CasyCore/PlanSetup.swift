// What your own rules fill in when a plan is begun (#299): "football is always
// two hours at the pitch". The server keeps and says such rules
// (supabase/functions/_shared/setups.ts); which of them a plan is about, and
// what it changes, is worked out here, on the phone alone. Only what nobody has
// set is filled in, and all of it can be taken back.

import Foundation

/// The parts of a plan a rule can fill in.
public enum PlanPart: CaseIterable, Sendable, Hashable { case days, starts, lasts, place }

/// What a rule fills in; nil for what it doesn't say.
public struct PlanSetup: Sendable, Equatable {
    /// 0 = Sunday, as the plan's own.
    public var days: [Int]?
    public var hour: Int?
    public var minutes: Int?
    public var place: String?

    public init(days: [Int]? = nil, hour: Int? = nil, minutes: Int? = nil, place: String? = nil) {
        self.days = days
        self.hour = hour
        self.minutes = minutes
        self.place = place
    }

    public var parts: Set<PlanPart> {
        var parts: Set<PlanPart> = []
        if days != nil { parts.insert(.days) }
        if hour != nil { parts.insert(.starts) }
        if minutes != nil { parts.insert(.lasts) }
        if place != nil { parts.insert(.place) }
        return parts
    }

    /// With what this one doesn't say from another.
    func or(_ other: PlanSetup) -> PlanSetup {
        PlanSetup(
            days: days ?? other.days, hour: hour ?? other.hour, minutes: minutes ?? other.minutes,
            place: place ?? other.place)
    }
}

/// A rule that fills in: one of its lists must be all true.
public struct SetupRule: Sendable, Equatable {
    public enum Test: Sendable, Equatable {
        case groups([String])
        /// One of these stands in the plan's name.
        case words([String])
    }

    public var any: [[Test]]
    public var setup: PlanSetup

    public init(any: [[Test]], setup: PlanSetup) {
        self.any = any
        self.setup = setup
    }

    /// Whether it is about this plan: 2 by its name, 1 only by its group, nil when it isn't.
    func fit(_ group: String?, _ name: String) -> Int? {
        any.filter { all in
            !all.isEmpty
                && all.allSatisfy {
                    switch $0 {
                    case .groups(let ids): group.map(ids.contains) ?? false
                    case .words(let words): words.contains { hasWord($0, in: name) }
                    }
                }
        }
        .map { all in all.contains { if case .words = $0 { true } else { false } } ? 2 : 1 }.max()
    }
}

/// What your rules say of a plan with this group and name. What is said of its
/// name goes before what is said of its group; else the first said.
public func planSetup(_ rules: [SetupRule], group: String?, name: String) -> PlanSetup? {
    let fits = rules.map { (rule: $0, fit: $0.fit(group, name)) }
    let setup = [2, 1].flatMap { n in fits.filter { $0.fit == n } }
        .reduce(PlanSetup()) { $0.or($1.rule.setup) }
    return setup.parts.isEmpty ? nil : setup
}

/// Where a plan stands with your rules: what you have set yourself, what a rule
/// filled in, and what you took back.
public struct PlanFilling: Sendable, Equatable {
    /// Set by you, or by what you told the AI: no rule touches it.
    public private(set) var yours: Set<PlanPart>
    /// What is filled in now, and what stood there before.
    public private(set) var setup: PlanSetup?
    private var parts: Set<PlanPart> = []
    private var before: SchedulerSettings?
    private var placeBefore = ""
    private var refused: PlanSetup?

    public init(yours: Set<PlanPart> = []) { self.yours = yours }

    /// Everything is as someone chose it: a shortcut, a vote searched again.
    public static let off = PlanFilling(yours: Set(PlanPart.allCases))

    /// What a rule filled in that still stands.
    public var filled: Set<PlanPart> { parts }

    /// You changed these: they are yours from now on.
    public mutating func take(_ changed: Set<PlanPart>) {
        yours.formUnion(changed)
        parts.subtract(changed)
        if parts.isEmpty { setup = nil }
    }

    /// The parts that differ between two settings.
    public static func changed(_ a: SchedulerSettings, _ b: SchedulerSettings) -> Set<PlanPart> {
        var parts: Set<PlanPart> = []
        if a.dows != b.dows { parts.insert(.days) }
        if a.startHour != b.startHour || a.anyTime != b.anyTime || a.startWindow != b.startWindow { parts.insert(.starts) }
        if a.durationMinutes != b.durationMinutes { parts.insert(.lasts) }
        return parts
    }

    /// The plan as these rules have it: what an earlier one filled in is put
    /// back first, so another group never keeps the last one's place. A trip
    /// has no hours or weekdays to fill in.
    public mutating func fit(_ found: PlanSetup?, _ settings: inout SchedulerSettings, place: inout String) {
        putBack(&settings, &place)
        guard let found, found != refused else { return }
        let open = found.parts.subtracting(yours).intersection(settings.multiDay ? [.place] : Set(PlanPart.allCases))
        guard !open.isEmpty else { return }
        (setup, parts, before, placeBefore) = (found, open, settings, place)
        if open.contains(.days), let days = found.days { settings.dows = allDows.filter(days.contains) }
        if open.contains(.starts), let hour = found.hour {
            settings.startHour = Double(hour)
            settings.anyTime = false
            settings.startWindow = nil
        }
        if open.contains(.lasts), let minutes = found.minutes { settings.durationMinutes = minutes }
        if open.contains(.place), let set = found.place { place = set }
    }

    /// Fortryd: as it was, and the same isn't filled in again.
    public mutating func undo(_ settings: inout SchedulerSettings, place: inout String) {
        refused = setup
        putBack(&settings, &place)
    }

    private mutating func putBack(_ settings: inout SchedulerSettings, _ place: inout String) {
        if let before {
            if parts.contains(.days) { settings.dows = before.dows }
            if parts.contains(.starts) {
                settings.startHour = before.startHour
                settings.anyTime = before.anyTime
                settings.startWindow = before.startWindow
            }
            if parts.contains(.lasts) { settings.durationMinutes = before.durationMinutes }
            if parts.contains(.place) { place = placeBefore }
        }
        (setup, parts, before) = (nil, [], nil)
    }
}

/// What the AI read from your own words, and so is yours; what it only guessed a rule may set.
public func partsSaid(_ plan: PlanSettings, assumed: [String] = []) -> Set<PlanPart> {
    var parts: Set<PlanPart> = []
    if plan.weekdays != nil, !assumed.contains("weekdays") { parts.insert(.days) }
    let starts = [(plan.startHour != nil, "startHour"), (plan.anyTime != nil, "anyTime"), (plan.startWindow != nil, "startWindow")]
    if starts.contains(where: { $0.0 && !assumed.contains($0.1) }) { parts.insert(.starts) }
    if plan.durationMinutes != nil, !assumed.contains("durationMinutes") { parts.insert(.lasts) }
    return parts
}
