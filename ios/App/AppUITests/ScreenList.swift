import XCTest

extension XCUIApplication {
    /// The redone screens' scroll views (#281), deepest first.
    static let redoneLists = ["event.sheet", "invitation.screen", "report.screen", "editGroup.screen", "invite.screen", "newGroup.screen", "addFriend.screen", "category.screen", "update.screen", "push.screen", "aiConsent.screen", "blind.screen", "blindJoin.screen", "plan.screen", "trip.screen", "tour.screen", "accounts.screen", "calendars.screen", "vote.screen", "dated.screen", "events.list", "admin.screen", "account.screen", "mydata.list", "friends.list", "group.screen", "groups.list", "settings.list", "profile.list"]

    /// The open screen's list, to scroll it as a person would: a screen redone
    /// on CasyUI's CardList (#281) is a scroll view with its own identifier,
    /// one not yet redone a SwiftUI List (a collection view). Of several on
    /// the stack (Profil under Grupper), the one on top. Found by name each
    /// time, as an element found by its place moves as the lists change.
    var screenList: XCUIElement {
        if collectionViews.firstMatch.exists, collectionViews.firstMatch.isHittable {
            return collectionViews.firstMatch
        }
        for id in Self.redoneLists where scrollViews[id].exists && scrollViews[id].isHittable {
            return scrollViews[id]
        }
        return collectionViews.firstMatch
    }

    /// The scroll view on top that is none of the lists (a help page's).
    var pageScroll: XCUIElement {
        let pages = scrollViews.matching(NSPredicate(format: "NOT (identifier IN %@)", Self.redoneLists))
        for i in stride(from: pages.count - 1, through: 0, by: -1) where pages.element(boundBy: i).isHittable {
            return pages.element(boundBy: i)
        }
        return pages.firstMatch
    }
}

extension XCUIElement {
    /// Planlæg's swipe to find the day (#284): the handle from the left end
    /// dragged all the way across, as a thumb would.
    func swipeAcross() {
        let from = coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5))
        let to = coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5))
        from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .default, thenHoldForDuration: 0.1)
    }
}
