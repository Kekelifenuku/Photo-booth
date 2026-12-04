import XCTest

final class PhotoBoothNavigationTests: XCTestCase {
    @MainActor
    func testGalleryAndPrivacyPolicyNavigation() {
        let app = XCUIApplication()
        app.launch()

        let skipButton = app.buttons["Skip"]
        if skipButton.waitForExistence(timeout: 12) {
            skipButton.tap()
        }
        dismissCameraPermissionIfNeeded()

        let galleryButton = app.buttons["Open your photo strips"]
        XCTAssertTrue(galleryButton.waitForExistence(timeout: 12), "The camera screen should be reachable after onboarding.")
        galleryButton.tap()

        XCTAssertTrue(app.navigationBars["Your strips"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["Your first strip starts here"].waitForExistence(timeout: 6))
        app.buttons["Done"].tap()

        let settingsButton = app.buttons["Camera settings"]
        XCTAssertTrue(settingsButton.waitForExistence(timeout: 6))
        settingsButton.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 6))

        let feedbackButton = app.buttons["sendFeedbackButton"]
        XCTAssertTrue(feedbackButton.waitForExistence(timeout: 6))
        feedbackButton.tap()
        let mailUnavailableAlert = app.alerts["Mail isn’t set up"]
        if mailUnavailableAlert.waitForExistence(timeout: 3) {
            XCTAssertTrue(mailUnavailableAlert.buttons["Copy feedback email"].exists)
            mailUnavailableAlert.buttons["Cancel"].tap()
        }

        let privacyButton = app.buttons["privacyPolicyButton"]
        XCTAssertTrue(privacyButton.waitForExistence(timeout: 6))
        privacyButton.tap()
        XCTAssertTrue(app.navigationBars["Privacy Policy"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["Your photos belong to you."].exists)
    }

    @MainActor
    private func dismissCameraPermissionIfNeeded() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let cameraPrompt = springboard.alerts.firstMatch
        guard cameraPrompt.waitForExistence(timeout: 3) else { return }

        let denyButton = cameraPrompt.buttons["Don’t Allow"]
        if denyButton.exists {
            denyButton.tap()
        } else if cameraPrompt.buttons["Don't Allow"].exists {
            cameraPrompt.buttons["Don't Allow"].tap()
        }
    }
}
