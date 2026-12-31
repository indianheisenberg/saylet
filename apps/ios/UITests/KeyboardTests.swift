import XCTest

/// The keyboard in another app, as a person would use it: turned on in Settings, then used in Safari's address field.
final class KeyboardTests: XCTestCase {
    private let app = XCUIApplication()
    private let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
    private let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")

    override func setUp() { continueAfterFailure = false }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func start(_ languages: String, more: [String] = []) throws {
        app.launchArguments = ["-testAudio", try XCTUnwrap(Bundle(for: Self.self).path(forResource: "jfk", ofType: "wav")), "-testLanguages", languages] + more
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
    }

    private func tap(_ e: XCUIElement, _ what: String) {
        if !e.waitForExistence(timeout: 10) {
            shot("missing \(what)")
            XCTFail("\(what) is missing:\n\(XCUIApplication(bundleIdentifier: "com.apple.Preferences").debugDescription.prefix(6000))")
        }
        e.tap()
    }

    private func turnOnKeyboard() {
        settings.launch()
        for name in ["General", "Keyboard", "Keyboards"] {
            // "Keyboards, 2" once inside; not "Keyboard" on the way there
            let row = settings.cells.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", name, name + ",")).firstMatch
            let button = settings.buttons.matching(NSPredicate(format: "label == %@", name)).firstMatch
            if name != "Keyboards" {
                for _ in 0..<4 where !button.waitForExistence(timeout: 3) || !button.isHittable { settings.swipeUp() }
                tap(button, name)
                continue
            }
            tap(row, name)
        }
        shot("keyboards")
        let mine = settings.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Saylet'")).firstMatch
        if !mine.waitForExistence(timeout: 3) {
            tap(settings.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Add New Keyboard'")).firstMatch, "Add New Keyboard")
            for _ in 0..<3 where !mine.waitForExistence(timeout: 3) { settings.swipeUp() }
            tap(mine, "Saylet in the list")
            sleep(1)
        }
        tap(mine, "Saylet")
        let full = settings.switches.firstMatch
        XCTAssertTrue(full.waitForExistence(timeout: 10))
        if full.value as? String != "1" {
            full.switches.firstMatch.exists ? full.switches.firstMatch.tap() : full.tap()
            let allow = settings.alerts.buttons["Allow"]
            if allow.waitForExistence(timeout: 5) { allow.tap() }
        }
        shot("full access")
        XCTAssertEqual(full.value as? String, "1")
    }

    private func openSafariWithKeyboard() -> XCUIElement {
        safari.launch()
        let field = safari.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20))
        field.tap()
        let talk = safari.descendants(matching: .any)["talk"]
        for _ in 0..<4 where !talk.waitForExistence(timeout: 4) {
            shot("looking for the keyboard")
            for name in ["Continue", "Next keyboard", "Next Keyboard"] where safari.buttons[name].firstMatch.exists { safari.buttons[name].firstMatch.tap(); break }
        }
        shot("keyboard")
        XCTAssertTrue(talk.exists, safari.debugDescription)
        return talk
    }

    func testDictatesInsideTheKeyboard() throws {
        try start("en")
        turnOnKeyboard()
        let talk = openSafariWithKeyboard()
        talk.tap()
        sleep(3)
        shot("listening")
        talk.tap()
        let field = safari.textFields.firstMatch
        let typed = expectation(for: NSPredicate { _, _ in (field.value as? String ?? "").lowercased().contains("ask not what your country") }, evaluatedWith: nil)
        let r = XCTWaiter().wait(for: [typed], timeout: 20)
        shot("typed")
        XCTAssertEqual(r, .completed, "\(field.value ?? "nothing")")
        // again, holding the button this time; the first text stays
        talk.press(forDuration: 4)
        let twice = expectation(for: NSPredicate { _, _ in (field.value as? String ?? "").lowercased().components(separatedBy: "ask not what your country").count == 3 }, evaluatedWith: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [twice], timeout: 20), .completed, "\(field.value ?? "nothing")")
        XCTAssertEqual(safari.state, .runningForeground)
        XCTAssertNotEqual(app.state, .runningForeground)
    }

    /// When the keyboard can't have the microphone: it opens the app, the person goes back, and the text still arrives.
    func testTheAppRecordsWhenTheKeyboardCant() throws {
        try start("en", more: ["-testNoKeyboardMicrophone", "YES"])
        turnOnKeyboard()
        let talk = openSafariWithKeyboard()
        talk.tap()
        let opened = app.wait(for: .runningForeground, timeout: 10)
        shot("the app was opened")
        XCTAssertTrue(opened, XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.debugDescription)
        XCTAssertTrue(app.staticTexts["Listening"].waitForExistence(timeout: 10))
        shot("app records")
        safari.activate()
        XCTAssertTrue(talk.waitForExistence(timeout: 10))
        sleep(1)
        shot("back in Safari")
        talk.tap()
        let field = safari.textFields.firstMatch
        let typed = expectation(for: NSPredicate { _, _ in (field.value as? String ?? "").lowercased().contains("ask not what your country") }, evaluatedWith: nil)
        let r = XCTWaiter().wait(for: [typed], timeout: 20)
        shot("typed by the app")
        XCTAssertEqual(r, .completed, "\(field.value ?? "nothing")")
    }

    func testHeights() throws {
        try start("en")
        turnOnKeyboard()
        _ = openSafariWithKeyboard()
        for v in 0...6 {
            try start("en", more: ["-testLayout", "\(v)"])
            _ = openSafariWithKeyboard()
            sleep(6)
            shot("variant \(v)")
        }
    }

    func testScreens() throws {
        try start("en,hi")
        shot("home, not set up")
        app.buttons["talk-in-app"].tap()
        sleep(1)
        shot("home, listening")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'ask not what your country'")).firstMatch.waitForExistence(timeout: 20))
        shot("home, with history")
        for tab in ["Dictionary", "Snippets", "Settings"] {
            app.tabBars.buttons[tab].tap()
            shot(tab)
        }
        app.staticTexts["Languages"].firstMatch.tap()
        sleep(1)
        shot("Languages")
    }
}
