import XCTest

/// Walks the app as a person does, against the live site, and keeps a picture of each screen: the App Store shows them too.
final class ScreensTests: XCTestCase {
    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUp() { continueAfterFailure = false }

    /// What stood on the screen when a test failed.
    override func tearDown() {
        if (testRun?.failureCount ?? 0) > 0 { keep("90-failed-\(name.split(separator: " ").last?.prefix(5) ?? "")") }
    }

    private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// The tabs are along the bottom of an iPhone and along the top of an iPad.
    private func openTab(_ name: String) {
        let bottom = app.tabBars.buttons[name].firstMatch
        (bottom.exists ? bottom : app.buttons[name].firstMatch).tap()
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
        openTab("Alerts")
        sleep(1)
        keep("5-alerts")
        openTab("For you")
        let role = app.cells.containing(.staticText, identifier: "Remote").firstMatch
        (role.exists ? role : app.cells.element(boundBy: 1)).tap()
        XCTAssertTrue(app.buttons["apply"].firstMatch.waitForExistence(timeout: 10))
        keep("4-role")
        // What else fits is under the role, and opens the same way.
        let more = app.staticTexts.matching(NSPredicate(format: "label ==[c] %@", "More roles to look at")).firstMatch
        for _ in 0..<4 where !(more.exists && more.isHittable) { app.swipeUp() }
        XCTAssertTrue(more.exists, "other roles that fit are listed under this one")
        app.swipeUp()
        sleep(1)
        keep("4b-more-roles")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        openTab("All jobs")
        XCTAssertTrue(app.cells.element(boundBy: 3).waitForExistence(timeout: 60), "the whole board is listed")
        sleep(1)
        keep("6-all-jobs")
        openTab("About")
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
        // Back from the first role nothing is asked; back from the second the App Store's own rating question comes.
        app.activate()
        sleep(4)
        keep("13-back-from-one")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.cells.element(boundBy: 3).tap()
        XCTAssertTrue(app.buttons["apply"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["apply"].firstMatch.tap()
        XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 30))
        sleep(3)
        app.activate()
        sleep(5)
        keep("14-back-from-two")
    }

    /// The words each specialist page of the App Store opens the app with (store-apps/listing/fields.json).
    private let fields = [
        ("coding", "Software engineer"), ("medicine", "Physician or nurse"), ("law", "Attorney or paralegal"),
        ("finance", "Accountant or financial analyst"), ("science", "Biologist, chemist, physicist or mathematician"),
        ("languages", "Translator or linguist"),
    ]

    private func link(_ place: String, _ name: String, _ value: String) -> URL {
        var parts = URLComponents(string: "aitrainingjobs://\(place)")!
        parts.queryItems = [URLQueryItem(name: name, value: value)]
        return parts.url!
    }

    /// Each specialist page's link lands a new person on the roles of their field, and its pictures are taken there.
    /// `-watch none`: this start of the app holds no words yet, whatever an earlier test said.
    private func walk(_ some: ArraySlice<(String, String)>) {
        for (field, words) in some {
            app.launchArguments = ["-watch", "none"]
            app.launch()
            XCTAssertTrue(app.descendants(matching: .any)["said"].firstMatch.waitForExistence(timeout: 30), "a new person is asked what they do")
            app.open(link("for-you", "say", words))
            XCTAssertTrue(app.staticTexts[words].firstMatch.waitForExistence(timeout: 60), "\(field): the words of the link are read")
            XCTAssertTrue(app.cells.element(boundBy: 3).waitForExistence(timeout: 60), "\(field): roles are listed")
            sleep(1)
            keep("20-\(field)-you")
            let role = app.cells.containing(.staticText, identifier: "Remote").firstMatch
            (role.exists ? role : app.cells.element(boundBy: 2)).tap()
            XCTAssertTrue(app.buttons["apply"].firstMatch.waitForExistence(timeout: 10))
            sleep(1)
            keep("20-\(field)-role")
            app.navigationBars.buttons.element(boundBy: 0).tap()
            app.buttons["change"].firstMatch.tap()
            XCTAssertTrue(app.descendants(matching: .any)["said"].firstMatch.waitForExistence(timeout: 10))
            sleep(1)
            keep("20-\(field)-say")
            app.buttons["Cancel"].firstMatch.tap()
            openTab("Alerts")
            sleep(1)
            keep("20-\(field)-alerts")
        }
    }

    func test4SpecialistLinksOne() { walk(fields[0..<3]) }
    func test5SpecialistLinksTwo() { walk(fields[3..<6]) }

    /// The link of an App Store event opens the roles first listed since a day; the filter comes off again. Someone who has
    /// said what they do keeps their own words, whatever a link says.
    func test6NewRolesLinkAndOwnWordsKept() {
        app.launch()
        let day = Date(timeIntervalSinceNow: -7 * 86_400).formatted(Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day())
        app.open(link("new", "since", day))
        let heading = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "First listed since")).firstMatch
        XCTAssertTrue(heading.waitForExistence(timeout: 30), "the board says since when")
        XCTAssertTrue(app.cells.element(boundBy: 4).waitForExistence(timeout: 60), "new roles are listed")
        sleep(1)
        keep("30-new-roles")
        app.buttons["Show all"].firstMatch.tap()
        XCTAssertTrue(heading.waitForNonExistence(timeout: 20), "and every role is back")
        app.open(link("new", "since", "2099-01-01"))
        let early = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Roles first listed from January 1")).firstMatch
        XCTAssertTrue(early.waitForExistence(timeout: 60), "opened before its first day, the link says when it starts")
        keep("31-before-the-first-day")
        app.buttons["Show all"].firstMatch.tap()
        XCTAssertTrue(app.cells.element(boundBy: 4).waitForExistence(timeout: 60), "every role is listed again")
        app.open(link("new", "since", "not-a-day"))
        sleep(2)
        XCTAssertFalse(heading.exists, "a link that names no day changes nothing")
        openTab("For you")
        let said = app.descendants(matching: .any)["said"].firstMatch
        if said.waitForExistence(timeout: 4) { app.open(link("for-you", "say", "ICU nurse, 8 years")) }
        XCTAssertTrue(app.buttons["change"].firstMatch.waitForExistence(timeout: 60))
        app.open(link("for-you", "say", "Forklift driver"))
        sleep(4)
        XCTAssertFalse(app.staticTexts["Forklift driver"].exists, "the person's own words stay")
    }
}
