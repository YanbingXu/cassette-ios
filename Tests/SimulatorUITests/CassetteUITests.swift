import XCTest

@MainActor
final class CassetteUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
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
        XCTAssertTrue(status.label.contains("PLAY") || playKey.value as? String == "已锁止")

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
        XCTAssertTrue(status.label.contains("PLAY"))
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
        mockToggle.tap()

        let searchBtn = app.buttons["am.searchButton"]
        XCTAssertTrue(searchBtn.exists)
        searchBtn.tap()

        let mockAlbum = app.buttons["am.album.mock-am-midnight-city"]
        XCTAssertTrue(mockAlbum.waitForExistence(timeout: 5))
        mockAlbum.tap()
    }
}
