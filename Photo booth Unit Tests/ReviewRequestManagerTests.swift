import XCTest
@testable import Photo_Booth

@MainActor
final class ReviewRequestManagerTests: XCTestCase {
    func testReviewBecomesEligibleOnThirdSuccessfulAction() {
        let defaults = makeDefaults()
        let clock = MutableClock(Date(timeIntervalSince1970: 1_700_000_000))
        let manager = ReviewRequestManager(defaults: defaults, now: { clock.now }, appVersion: { "1.3" })

        XCTAssertFalse(manager.isEligible)
        XCTAssertFalse(manager.recordSuccessfulAction())
        XCTAssertFalse(manager.recordSuccessfulAction())
        XCTAssertTrue(manager.recordSuccessfulAction())
        XCTAssertEqual(manager.successfulActionCount, 3)

        XCTAssertFalse(manager.markRequestMade(presentationAllowed: false), "A modal or purchase flow must defer the request.")
        XCTAssertTrue(manager.isEligible, "Deferring must not consume the one-per-version request.")
        XCTAssertTrue(manager.markRequestMade(presentationAllowed: true))
        XCTAssertFalse(manager.isEligible)
    }

    func testCooldownAndOncePerVersionRules() {
        let defaults = makeDefaults()
        let clock = MutableClock(Date(timeIntervalSince1970: 1_700_000_000))
        let firstVersion = ReviewRequestManager(defaults: defaults, now: { clock.now }, appVersion: { "1.3" })

        for _ in 0..<ReviewRequestManager.minimumSuccessfulActions {
            firstVersion.recordSuccessfulAction()
        }
        XCTAssertTrue(firstVersion.markRequestMade(presentationAllowed: true))

        clock.advance(seconds: ReviewRequestManager.requestCooldown - 1)
        let updatedVersionDuringCooldown = ReviewRequestManager(
            defaults: defaults,
            now: { clock.now },
            appVersion: { "1.4" }
        )
        XCTAssertFalse(updatedVersionDuringCooldown.isEligible, "A version change does not bypass the cooldown.")
        XCTAssertFalse(firstVersion.isEligible, "The same app version must not be prompted twice.")

        clock.advance(seconds: 1)
        let updatedVersionAfterCooldown = ReviewRequestManager(
            defaults: defaults,
            now: { clock.now },
            appVersion: { "1.4" }
        )
        XCTAssertTrue(updatedVersionAfterCooldown.isEligible)
        XCTAssertTrue(updatedVersionAfterCooldown.markRequestMade(presentationAllowed: true))
        XCTAssertFalse(updatedVersionAfterCooldown.isEligible)
    }

    func testLegacyRequestStateIsMigratedWithoutRepeatingPrompt() {
        let defaults = makeDefaults()
        defaults.set(true, forKey: "has_rated")
        let clock = MutableClock(Date(timeIntervalSince1970: 1_700_000_000))
        let manager = ReviewRequestManager(defaults: defaults, now: { clock.now }, appVersion: { "1.3" })

        for _ in 0..<ReviewRequestManager.minimumSuccessfulActions {
            manager.recordSuccessfulAction()
        }
        XCTAssertFalse(manager.isEligible)

        clock.advance(days: 31)
        XCTAssertFalse(manager.isEligible, "The migrated prompt counts as requested for this app version.")
    }

    private func makeDefaults() -> UserDefaults {
        let suiteName = "ReviewRequestManagerTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    private final class MutableClock {
        var now: Date

        init(_ now: Date) {
            self.now = now
        }

        func advance(days: Int) {
            now.addTimeInterval(TimeInterval(days * 24 * 60 * 60))
        }

        func advance(seconds: TimeInterval) {
            now.addTimeInterval(seconds)
        }
    }
}
