import XCTest

@MainActor
final class CassetteUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-CASSETTE_TEST_LIBRARY", "-CASSETTE_SKIP_ANIM"]
        app.launch()
    }

    func test01_ColdLaunchDirect3DKeysAndNoDefaultMock() throws {
        let playKey = app.buttons["deck.key.play"]
        XCTAssertTrue(playKey.waitForExistence(timeout: 8), "3D PLAY key must exist")
        XCTAssertTrue(app.buttons["deck.key.pause"].exists)
        XCTAssertTrue(app.buttons["deck.key.stop"].exists)
        XCTAssertTrue(app.buttons["deck.key.eject"].exists)

        // Default shelf must show real built-in album and hide silent Mock albums
        XCTAssertTrue(app.buttons["shelf.card.demo-tape-builtin"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["shelf.card.mock-am-midnight-city"].exists)
    }

    func test02_PlayPauseStopAndSelectTrackAutoPlay() throws {
        let playKey = app.buttons["deck.key.play"]
        XCTAssertTrue(playKey.waitForExistence(timeout: 8))
        // Wait for async built-in tape prep to reach READY
        let status = app.staticTexts["deck.status"]
        XCTAssertTrue(status.waitForExistence(timeout: 8))
        sleep(2)

        playKey.tap()
        XCTAssertTrue(status.label.hasPrefix("PLAY") || playKey.value as? String == "已锁止")

        app.buttons["deck.key.pause"].tap()
        XCTAssertTrue(status.label.contains("PAUSE"))

        app.buttons["deck.key.stop"].tap()
        XCTAssertTrue(status.label.contains("READY"))

        // Open Tracks and tap track #2 -> must auto-play!
        app.buttons["deck.btn.tracks"].tap()
        let track2 = app.buttons["tracks.row.1"]
        XCTAssertTrue(track2.waitForExistence(timeout: 5))
        track2.tap()
        sleep(1)
        XCTAssertTrue(status.label.hasPrefix("PLAY"))
    }

    func test03_SimulateJamAutoWindAccessibleAndRecover() throws {
        let jamBtn = app.buttons["deck.btn.jam"]
        XCTAssertTrue(jamBtn.waitForExistence(timeout: 8))
        sleep(2)
        jamBtn.tap()

        let autoWind = app.buttons["deck.btn.autowind"]
        XCTAssertTrue(autoWind.waitForExistence(timeout: 5), "Auto-Wind button must be accessible when jammed")
        autoWind.tap()

        let status = app.staticTexts["deck.status"]
        XCTAssertTrue(status.label.contains("READY"))
    }

    func test04_LiveDSPTogglesAndAppleMusicBrowser() throws {
        let settingsBtn = app.buttons["deck.btn.settings"]
        XCTAssertTrue(settingsBtn.waitForExistence(timeout: 8))
        settingsBtn.tap()

        let dspToggle = app.switches["settings.toggle.dsp"]
        XCTAssertTrue(dspToggle.waitForExistence(timeout: 5))
        dspToggle.tap()

        let hissToggle = app.switches["settings.toggle.hiss"]
        XCTAssertTrue(hissToggle.exists)
        hissToggle.tap()

        app.navigationBars.buttons.firstMatch.tap()

        // Open Shelf -> formal Apple Music Browser (S05)
        app.buttons["deck.btn.shelf"].tap()
        let amBtn = app.buttons["shelf.btn.applemusic"]
        XCTAssertTrue(amBtn.waitForExistence(timeout: 5))
        amBtn.tap()

        let mockToggle = app.switches["am.mockToggle"]
        XCTAssertTrue(mockToggle.waitForExistence(timeout: 5))
        // Tap the right-hand switch control reliably in SwiftUI List
        mockToggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()

        let searchBtn = app.buttons["am.searchButton"]
        if searchBtn.waitForExistence(timeout: 2) {
            searchBtn.tap()
        }

        let mockAlbum = app.buttons["am.album.mock-am-midnight-city"]
        XCTAssertTrue(mockAlbum.waitForExistence(timeout: 8))
        mockAlbum.tap()
    }

    func test05_SideABFlipRitualUpdatesSideLabel() throws {
        let flipBtn = app.buttons["deck.btn.flip"]
        XCTAssertTrue(flipBtn.waitForExistence(timeout: 8), "Side A/B flip button must exist")
        sleep(2)
        XCTAssertTrue(flipBtn.label.contains("SIDE A") || flipBtn.staticTexts["SIDE A"].exists)

        flipBtn.tap()
        sleep(1)
        XCTAssertTrue(flipBtn.label.contains("SIDE B") || flipBtn.staticTexts["SIDE B"].exists)

        flipBtn.tap()
        sleep(1)
        XCTAssertTrue(flipBtn.label.contains("SIDE A") || flipBtn.staticTexts["SIDE A"].exists)
    }

    func test06_FocusModeEnterAndExit() throws {
        let focusBtn = app.buttons["deck.btn.focus"]
        XCTAssertTrue(focusBtn.waitForExistence(timeout: 8), "Focus mode button must exist")
        focusBtn.tap()

        let exitBtn = app.buttons["deck.btn.focus.exit"]
        XCTAssertTrue(exitBtn.waitForExistence(timeout: 5), "Focus mode exit pill must appear")
        exitBtn.tap()

        XCTAssertTrue(app.buttons["deck.btn.shelf"].waitForExistence(timeout: 5), "Shelf button must return after exiting Focus mode")
    }

    func test07_CassetteStudioEditorAndMixtapeTab() throws {
        let customBtn = app.buttons["deck.btn.customize"]
        XCTAssertTrue(customBtn.waitForExistence(timeout: 8), "Customize Cassette button must exist")
        sleep(2)
        customBtn.tap()

        let photoBtn = app.buttons["editor.btn.pickphoto"]
        XCTAssertTrue(photoBtn.waitForExistence(timeout: 5), "PhotosPicker custom cover button must exist")

        // Switch to Mixtape tab via segmented control
        let mixSegment = app.segmentedControls.buttons.element(boundBy: 1)
        XCTAssertTrue(mixSegment.waitForExistence(timeout: 5))
        mixSegment.tap()

        // Close sheet cleanly
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["deck.key.play"].waitForExistence(timeout: 5))
    }
}
