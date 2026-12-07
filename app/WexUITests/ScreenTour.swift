import XCTest

/// Walks the main screens against a wex-server on the host's loopback and keeps a
/// screenshot of each, for looking at layout and chrome on CI. The server address comes
/// from `WEX_TOUR_URL` (passed by xcodebuild as `TEST_RUNNER_WEX_TOUR_URL`). Steps that
/// find nothing to tap still take their screenshot; the tour records, it does not assert.
final class ScreenTour: XCTestCase {
    private var app: XCUIApplication!

    @MainActor
    func testTour() throws {
        let url = ProcessInfo.processInfo.environment["WEX_TOUR_URL"] ?? "http://127.0.0.1:7681"
        app = XCUIApplication()
        // User defaults take launch arguments as property-list values: the saved server
        // list, as JSON data.
        app.launchArguments = ["-savedHosts", Self.plistData(Self.hostsJSON(url: url))]
        app.launch()
        shot("01-servers")

        // Every server's sessions are on the home list; the host menu holds New Session.
        sleep(2)
        shot("02-server")

        tap(app.buttons["More actions for Tour"].firstMatch)
        shot("03-server-menu")
        tap(app.buttons["New Session"].firstMatch)
        sleep(2)
        shot("04-after-new-session")

        if !terminal.exists {
            tap(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'session-tab-'")).firstMatch)
            sleep(2)
        }
        shot("05-terminal")

        tap(terminal)
        sleep(1)
        // The keyboard's first-use sheet (swipe typing) covers the bar until dismissed.
        tap(app.buttons["Continue"].firstMatch)
        if terminal.exists { terminal.typeText("ls -la /\n") }
        sleep(1)
        shot("06-terminal-keyboard")

        tap(app.buttons["Command Palette"].firstMatch)
        sleep(1)
        shot("07-palette")
        tap(app.buttons["Close"].firstMatch)
        sleep(1)
        shot("08-palette-closed")

        tap(app.buttons["More"].firstMatch)
        shot("09-more-menu")
        tap(app.buttons["Split Pane"].firstMatch)
        tap(app.buttons["Split Right"].firstMatch)
        sleep(2)
        shot("10-two-panes")

        if terminal.isHittable { terminal.swipeDown() }
        sleep(1)
        shot("11-scrolled")

        tap(app.buttons["BackButton"].firstMatch)
        sleep(2)
        shot("12-home")

        tap(app.buttons["Activity"].firstMatch)
        sleep(1)
        shot("13-activity")
        tap(app.buttons["Activity"].firstMatch)
        sleep(1)

        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'session-tab-'")).firstMatch
        if row.waitForExistence(timeout: 3) {
            row.swipeLeft()
            sleep(1)
            shot("14-swipe-tray")
            row.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).tap()
            sleep(1)
        }

        tap(app.buttons["Search"].firstMatch)
        sleep(1)
        shot("15-search")
        tap(app.buttons["Dismiss search"].firstMatch)
        sleep(1)

        tap(app.buttons["Settings"].firstMatch)
        sleep(1)
        shot("16-settings")

        tap(app.buttons["Interface"].firstMatch, or: app.staticTexts["Interface"].firstMatch)
        sleep(1)
        shot("17-settings-interface")
        tap(app.navigationBars.buttons.element(boundBy: 0))
        sleep(1)
        tap(app.buttons["Terminal"].firstMatch, or: app.staticTexts["Terminal"].firstMatch)
        sleep(1)
        shot("18-settings-terminal")
    }

    /// The terminal on screen: a text view labelled "Terminal" (it takes keyboard input).
    /// Other panes' terminals wait off screen in the carousel.
    @MainActor private var terminal: XCUIElement {
        let all = app.textViews.matching(identifier: "Terminal")
        return all.allElementsBoundByIndex.first { $0.isHittable } ?? all.firstMatch
    }

    private func tap(_ element: XCUIElement, or fallback: XCUIElement? = nil) {
        if element.waitForExistence(timeout: 3) {
            element.tap()
        } else if let fallback, fallback.waitForExistence(timeout: 1) {
            fallback.tap()
        }
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private static func hostsJSON(url: String) -> Data {
        let host: [String: Any] = [
            "id": UUID().uuidString, "name": "Tour", "url": url, "viaTailnet": false, "startupCommand": "",
        ]
        return (try? JSONSerialization.data(withJSONObject: [host])) ?? Data()
    }

    /// Data in old-style property-list syntax: `<hex>`.
    private static func plistData(_ data: Data) -> String {
        "<" + data.map { String(format: "%02x", $0) }.joined() + ">"
    }
}
