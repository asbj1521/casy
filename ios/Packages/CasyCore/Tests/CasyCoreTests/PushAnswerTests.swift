import Testing

@testable import CasyCore

@Suite struct PushAnswerTests {
    private func carried(_ kind: String, _ more: [String: Any] = [:]) -> [String: Any] {
        ["kind": kind, "who": "p-mia", "event": "ev-1"].merging(more) { $1 }
    }

    @Test func aVotesThreeAnswers() {
        let one = carried("vote", ["dates": ["d-1"]])
        for button in PushButton.allCases {
            #expect(
                PushAnswer(button: button.rawValue, carried: one)?.what
                    == .dates(event: "ev-1", ["d-1"], button))
        }
        #expect(PushAnswer(button: "yes", carried: one)?.who == "p-mia")
    }

    @Test func aReadyYesGoesToEveryDateAndIsOnlyAYes() {
        let ready = carried("ready", ["dates": ["d-1", "d-2"]])
        #expect(PushAnswer(button: "yes", carried: ready)?.what == .dates(event: "ev-1", ["d-1", "d-2"], .yes))
        #expect(PushAnswer(button: "no", carried: ready) == nil)
    }

    @Test func theOthers() {
        let blind: [String: Any] = ["kind": "blind", "who": "p-mia", "blind": "b-1"]
        #expect(PushAnswer(button: "no", carried: blind)?.what == .blind("b-1", yes: false))
        #expect(PushAnswer(button: "yes", carried: carried("ask"))?.what == .ask(event: "ev-1", yes: true))
        #expect(PushAnswer(button: "yes", carried: carried("clash"))?.what == .keep(event: "ev-1"))
    }

    @Test func nothingIsGuessedAt() {
        // Two dates and one answer: which one was meant is anybody's guess.
        #expect(PushAnswer(button: "yes", carried: carried("vote", ["dates": ["d-1", "d-2"]])) == nil)
        #expect(PushAnswer(button: "yes", carried: carried("vote")) == nil)
        #expect(PushAnswer(button: "yes", carried: carried("later", ["dates": ["d-1"]])) == nil)
        #expect(PushAnswer(button: "later", carried: carried("ask")) == nil)
        #expect(PushAnswer(button: "yes", carried: ["kind": "ask", "event": "ev-1"]) == nil)
        #expect(PushAnswer(button: "yes", carried: ["kind": "blind", "who": "p-mia"]) == nil)
        #expect(PushAnswer(button: "yes", carried: [:]) == nil)
    }
}
