import XCTest

/// Bedient de app zoals een hand dat doet: draaien, knijpen, tikken en doorschieten.
final class HandsOnTests: XCTestCase {
    private let app = XCUIApplication()
    /// Onder de editor ligt het camerascherm met zijn eigen ring.
    private var ringName = "ring"
    private var ring: XCUIElement { app.descendants(matching: .any)[ringName].firstMatch }
    private var value: String { ring.value as? String ?? "" }

    override func setUp() {
        continueAfterFailure = false
        app.launchArguments = ["-schoon", "1"]
        app.launch()
        XCTAssertTrue(ring.waitForExistence(timeout: 20))
    }

    /// Draait de ring een kwartslag, van boven naar links of naar rechts.
    private func turn(left: Bool) {
        let frame = ring.frame, scale = 32.0, diameter = frame.height - scale
        func point(_ x: Double, _ y: Double) -> XCUICoordinate {
            ring.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: frame.width / 2 + x * diameter, dy: scale + diameter / 2 + y * diameter))
        }
        point(0, -0.44).press(forDuration: 0.05, thenDragTo: point(left ? -0.44 : 0.44, 0), withVelocity: .slow, thenHoldForDuration: 0.2)
    }

    private func readout(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name + ",")).firstMatch
    }

    private func wait(_ text: String, until condition: @escaping () -> Bool) {
        let done = expectation(for: NSPredicate { _, _ in condition() }, evaluatedWith: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [done], timeout: 20), .completed, text)
    }

    func testRingTurnsStylesAndSettings() {
        XCTAssertEqual(value, "Puur")
        turn(left: true)
        wait("De ring kiest een stijl") { self.value != "Puur" }
        let style = value
        turn(left: false)
        wait("Terugdraaien geeft een eerdere stijl") { self.value != style }

        readout("ISO").tap()
        wait("De ring bedient ISO") { self.ring.label == "ISO" }
        let iso = value
        turn(left: true)
        wait("De ring verandert ISO") { (Int(self.value) ?? 0) > (Int(iso) ?? 0) }
    }

    func testZoomByPinching() {
        let finder = app.descendants(matching: .any)["Zoeker"].firstMatch
        XCTAssertTrue(finder.waitForExistence(timeout: 5))
        finder.pinch(withScale: 3, velocity: 2)
        wait("Knijpen zoomt in") { !self.app.buttons["Zoom 1"].isSelected }
        app.buttons["Zoom 0,5"].tap()
        wait("Tikken kiest de groothoek") { self.app.buttons["Zoom 0,5"].isSelected }
    }

    func testShootThreeTimesAndEdit() {
        let shutter = app.buttons["sluiter"]
        for _ in 0..<3 { shutter.tap() }
        let album = app.descendants(matching: .any)["album"].firstMatch
        wait("De foto is verwerkt") { album.label == "Laatste foto bewerken" }
        album.tap()
        XCTAssertTrue(app.buttons["Bewaar kopie"].waitForExistence(timeout: 20))
        app.buttons["Beeld"].tap()
        ringName = "bewerkring"
        turn(left: true)
        wait("De ring bewerkt de foto") { self.app.buttons["Herstel"].isEnabled }
        app.buttons["Herstel"].tap()
        wait("Herstel zet alles terug") { !self.app.buttons["Herstel"].isEnabled }
        app.buttons["Sluit"].tap()
        XCTAssertTrue(shutter.waitForExistence(timeout: 10))
    }

    func testPickStyleFromOverview() {
        readout("Stijl").tap()
        let neon = app.buttons["Stijl Neon"]
        XCTAssertTrue(neon.waitForExistence(timeout: 20))
        neon.tap()
        wait("De gekozen stijl staat op de ring") { self.value == "Neon" }
    }

    func testFilmWithStyleAndPlayBack() {
        app.buttons["Film"].tap()
        wait("Film staat aan") { self.app.buttons["Korrel"].isSelected }
        let shutter = app.buttons["sluiter"]
        wait("De knop start een film") { shutter.label == "Start film" && shutter.isEnabled }
        shutter.tap()
        wait("De film loopt") { shutter.label == "Stop film" }
        turn(left: true)
        wait("De stijl wisselt tijdens het filmen") { self.value != "Puur" }
        shutter.tap()
        let album = app.descendants(matching: .any)["album"].firstMatch
        wait("De film is bewaard") { album.label == "Laatste film bekijken" && album.isEnabled }
        album.tap()
        XCTAssertTrue(app.staticTexts["Laatste film"].waitForExistence(timeout: 10))
        app.buttons["Klaar"].tap()
        app.buttons["Film"].tap()
        wait("Terug naar foto's") { shutter.label == "Maak foto" }
    }

    func testOwnGrainIsRemembered() {
        app.buttons["Instellingen"].tap()
        app.buttons["Standaardkorrel"].tap()
        let film = app.buttons["korrel-Film"], amount = app.sliders["Sterkte"]
        XCTAssertTrue(film.waitForExistence(timeout: 10))
        film.tap()
        wait("Film begint op 50") { amount.value as? String == "50" }
        amount.adjust(toNormalizedSliderPosition: 0.9)
        wait("De korrel is sterker") { (Int(amount.value as? String ?? "") ?? 0) > 70 }
        let chosen = amount.value as? String
        app.buttons["Klaar"].tap()

        app.launchArguments = []
        app.launch()
        XCTAssertTrue(ring.waitForExistence(timeout: 20))
        app.buttons["Instellingen"].tap()
        app.buttons["Standaardkorrel"].tap()
        XCTAssertTrue(film.waitForExistence(timeout: 10))
        film.tap()
        wait("De instelling is onthouden") { amount.value as? String == chosen }
        app.buttons["korrel-herstel"].tap()
        wait("Herstel geeft weer 50") { amount.value as? String == "50" }
    }
}
