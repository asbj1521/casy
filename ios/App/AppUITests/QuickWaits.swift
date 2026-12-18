import XCTest

/// XCTest's own `waitForExistence` and `waitForNonExistence` let a second pass before
/// their first look, and look once a second after that: a third of the suite's time
/// went to it (measured on 18 Dec 2026), most of it for something already there.
///
/// These have the same names, so every test in this target gets them instead: they look
/// at once, then five times a second, for as long as XCTest's would. Something found is
/// then given the time to stop moving (a second at most): XCTest's second hid that the
/// pile's buttons slide in, and a tap aimed at Send on its way up hit the one under it.
extension XCUIElement {
    func waitForExistence(timeout: TimeInterval) -> Bool {
        guard look(for: true, timeout) else { return false }
        settle()
        return true
    }

    func waitForNonExistence(timeout: TimeInterval) -> Bool { look(for: false, timeout) }

    /// Until two looks a tenth of a second apart find it in the same place. A snapshot's
    /// frame, as `frame` itself fails the test when the element has just gone.
    private func settle() {
        let end = Date(timeIntervalSinceNow: 1)
        var last = try? snapshot().frame
        while Date() < end {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
            let now = try? snapshot().frame
            if now == last { return }
            last = now
        }
    }

    private func look(for wanted: Bool, _ timeout: TimeInterval) -> Bool {
        let end = Date(timeIntervalSinceNow: timeout)
        while exists != wanted {
            if Date() >= end { return false }
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.2))
        }
        return true
    }
}
