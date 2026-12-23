import XCTest

/// Walks the app as a person does, against the live site, and keeps a picture of each screen: the App Store shows them too.
final class ScreensTests: XCTestCase {
    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUp() { continueAfterFailure = false }

    private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func sayWhatIDo() {
        let field = app.descendants(matching: .any)["said"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20))
        keep("1-what-do-you-do")
        for _ in 0..<5 where (field.value(forKey: "hasKeyboardFocus") as? Bool) != true { field.tap(); sleep(2) }
        field.typeText("ICU nurse, 8 years")
        app.buttons["show"].firstMatch.tap()
        XCTAssertTrue(app.cells.element(boundBy: 3).waitForExistence(timeout: 60), "roles are listed")
        sleep(1)
    }

    func test1RolesThatFitThenAlertsThenApply() {
        app.launch()
        sayWhatIDo()
        keep("2-for-you-offer")
        app.buttons["turn-on"].firstMatch.tap()
        let allow = springboard.buttons["Allow"]
        if allow.waitForExistence(timeout: 10) { allow.tap() }
        sleep(4)
        keep("3-for-you")
        app.tabBars.buttons["Alerts"].tap()
        sleep(1)
        keep("5-alerts")
        app.tabBars.buttons["For you"].tap()
        let role = app.cells.containing(.staticText, identifier: "Remote").firstMatch
        (role.exists ? role : app.cells.element(boundBy: 1)).tap()
        XCTAssertTrue(app.buttons["apply"].firstMatch.waitForExistence(timeout: 10))
        keep("4-role")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.tabBars.buttons["All jobs"].tap()
        XCTAssertTrue(app.cells.element(boundBy: 3).waitForExistence(timeout: 60), "the whole board is listed")
        sleep(1)
        keep("6-all-jobs")
        app.tabBars.buttons["About"].tap()
        sleep(1)
        keep("7-about")
    }

    /// scripts/steps.sh sends the notification our server writes to the simulator while this waits on the home screen.
    func test2ANotificationOpensItsRole() {
        app.launch()
        sleep(3)
        XCUIDevice.shared.press(.home)
        sleep(1)
        springboard.swipeRight() // the first home screen, without the test's own icon
        let banner = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "New role for you")).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 90), "the notification arrived")
        keep("8-notification")
        banner.tap()
        XCTAssertTrue(app.buttons["apply"].firstMatch.waitForExistence(timeout: 20), "its role is open in the app")
        sleep(1)
        keep("9-notification-opened")
    }

    /// The same for several roles: they are listed first, whatever page the app was left on.
    func test2bANotificationAboutSeveralOpensThem() {
        app.launch()
        XCTAssertTrue(app.cells.element(boundBy: 3).waitForExistence(timeout: 60))
        app.swipeUp()
        app.cells.element(boundBy: 2).tap()
        XCTAssertTrue(app.buttons["apply"].firstMatch.waitForExistence(timeout: 10))
        XCUIDevice.shared.press(.home)
        sleep(1)
        springboard.swipeRight()
        let banner = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "new roles fit what you do")).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 90), "the notification arrived")
        keep("11-several-notification")
        banner.tap()
        let heading = app.staticTexts.matching(NSPredicate(format: "label MATCHES[c] %@", "[0-9]+ new roles? fits?")).firstMatch
        XCTAssertTrue(heading.waitForExistence(timeout: 40), "the new roles are listed first")
        XCTAssertTrue(heading.isHittable, "and are on screen")
        sleep(1)
        keep("12-several-opened")
    }

    /// The role's page opens in the phone's own browser.
    func test3ApplyOpensTheRolePage() {
        app.launch()
        XCTAssertTrue(app.cells.element(boundBy: 3).waitForExistence(timeout: 60))
        app.cells.element(boundBy: 2).tap()
        app.buttons["apply"].firstMatch.tap()
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 30))
        sleep(12)
        keep("10-role-page")
    }
}
