// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import ObjectiveC
import XCTest

/// The test tool waits after each touch until nothing on the screen moves any more, and in Yield something always does. So it doesn't wait.
private enum Hurry {
    static let up: Void = {
        guard let c: AnyClass = NSClassFromString("XCUIApplicationProcess") else { return }
        for name in ["waitForQuiescenceIncludingAnimationsIdle:", "waitForQuiescenceIncludingAnimationsIdle:isPreEvent:"] {
            guard let m = class_getInstanceMethod(c, NSSelectorFromString(name)) else { continue }
            if name.hasSuffix("isPreEvent:") { let f: @convention(block) (AnyObject, Bool, Bool) -> Void = { _, _, _ in }; method_setImplementation(m, imp_implementationWithBlock(f)) }
            else { let f: @convention(block) (AnyObject, Bool) -> Void = { _, _ in }; method_setImplementation(m, imp_implementationWithBlock(f)) }
        }
    }()
}

/// A finger on the screen: what's swiped has to move and not open, what's tapped has to open, and the player has to come down from anywhere.
@MainActor final class TouchTests: XCTestCase {
    private var y = XCUIApplication()
    override func setUp() async throws { continueAfterFailure = true; Hurry.up }

    private func start(_ what: String) {
        y = XCUIApplication()
        y.launchArguments = ["-try", what]
        y.launch()
    }
    private func shot(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a) }
    private func thing(_ id: String) -> XCUIElement { y.descendants(matching: .any).matching(identifier: id).firstMatch }
    /// From one place on the screen to another (0...1), the way a thumb does it.
    private func swipe(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat, _ speed: XCUIGestureVelocity = .fast) {
        let w = y.windows.firstMatch
        w.coordinate(withNormalizedOffset: CGVector(dx: x0, dy: y0)).press(forDuration: 0.03, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: x1, dy: y1)), withVelocity: speed, thenHoldForDuration: 0)
    }
    private var isPage: Bool { thing("page").exists }

    func testTheDeckIsSwiped() {
        start("tab:explore")
        XCTAssertTrue(thing("deck").waitForExistence(timeout: 60), "Explore is there")
        sleep(2)
        var names = [thing("spot").label]
        for (from, to, speed) in [(0.62, 0.2, XCUIGestureVelocity.fast), (0.5, 0.3, .fast), (0.6, 0.15, .slow)] as [(CGFloat, CGFloat, XCUIGestureVelocity)] {
            swipe(from, 0.25, to, 0.26, speed)
            sleep(1)
            XCTAssertFalse(isPage, "swiped from \(from) to \(to), it doesn't open")
            names.append(thing("spot").label)
        }
        shot("deck")
        XCTAssertEqual(Set(names).count, 4, "each swipe brings another one: \(names)")
        swipe(0.2, 0.25, 0.7, 0.25)
        sleep(1)
        XCTAssertEqual(thing("spot").label, names[2], "and back")
        y.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.25)).tap()
        XCTAssertTrue(thing("page").waitForExistence(timeout: 5), "tapped, it opens")
        sleep(2)
        shot("deck-opened")
    }

    func testRowsRoll() {
        start("wait:1")
        let mix = y.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Discover Mix'")).firstMatch
        XCTAssertTrue(mix.waitForExistence(timeout: 60))
        let at = mix.frame.midY / y.windows.firstMatch.frame.height
        swipe(0.8, at, 0.15, at)
        sleep(1)
        XCTAssertFalse(isPage, "swiped, nothing opens")
        XCTAssertTrue(!mix.exists || mix.frame.maxX < 10, "one swipe goes on by more than a tile")
        shot("row")
        swipe(0.5, 0.75, 0.5, 0.3)
        sleep(1)
        XCTAssertFalse(isPage, "scrolled with the finger on a tile, nothing opens")
        shot("scrolled")
    }

    /// The button for other devices, on Home and in the player: it opens the list, and what's picked there is what the whole app shows.
    func testTheDevicesButton() {
        start("nearsync:48901,48902;tab:home;sync:x;wait:1")
        let b = y.buttons["devices"]
        XCTAssertTrue(b.waitForExistence(timeout: 60), "the button is on Home")
        sleep(2)
        b.tap()
        let pc = y.buttons["control Gaming PC"]
        XCTAssertTrue(pc.waitForExistence(timeout: 6), "a tap opens the list")
        sleep(1)
        shot("list")
        pc.tap()
        sleep(3)
        shot("home-controls")
        XCTAssertTrue(thing("mini").label.contains("Gaming PC"), "the small player says whose it is: \(thing("mini").label)")
        thing("mini").tap()
        XCTAssertTrue(thing("player").waitForExistence(timeout: 6))
        sleep(2)
        shot("player-controls")
        y.buttons["player devices"].tap()
        let own = y.buttons["control This phone"]
        XCTAssertTrue(own.waitForExistence(timeout: 6), "and the one in the player does, too")
        sleep(1)
        shot("player-list")
        own.tap()
        sleep(3)
        shot("player-own")
    }
    /// The player on the whole screen: it opens next to the lyrics' other buttons, lies down and stands up, and closes again.
    func testTheWholeScreen() {
        start("list:0;wait:2;player:1;wait:1")
        /// (The keys go by themselves while something plays: once they're gone, a tap brings them back for sure.)
        func press(_ b: XCUIElement, _ x: CGFloat, _ y1: CGFloat) {
            for _ in 0..<12 where b.exists { usleep(700_000) }
            y.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y1)).tap()
            XCTAssertTrue(b.waitForExistence(timeout: 4), "a tap brings the keys")
            usleep(600_000)
            b.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        let full = y.buttons["Full screen"]
        XCTAssertTrue(full.waitForExistence(timeout: 60), "the button is over the lyrics")
        y.terminate()
        start("list:0;wait:2;player:1;wait:1;full:;wait:1")
        XCTAssertTrue(thing("full player").waitForExistence(timeout: 60), "it opens")
        sleep(2)
        shot("full")
        press(y.buttons["turn full"], 0.5, 0.25)
        sleep(3)
        shot("full-wide")
        XCTAssertGreaterThan(y.windows.firstMatch.frame.width, y.windows.firstMatch.frame.height, "it lies down")
        press(y.buttons["close full"], 0.2, 0.3)
        sleep(4)
        shot("full-closed")
        XCTAssertFalse(thing("full player").exists, "it's closed")
        XCTAssertLessThan(y.windows.firstMatch.frame.width, y.windows.firstMatch.frame.height, "and the app stands again")
    }

    /// A notice was there, and is gone: what it lay over can be touched again. (It couldn't: the buttons of the player on the whole screen were
    /// dead, and the player couldn't be pulled down by its upper end.)
    func testNothingStaysOfANotice() {
        let says = "say:A notice that is about as wide as the screen"
        start("nearsync:48901,48902;sync:x;list:0;repeat:one;wait:2;full:;wait:1;\(says);wait:6")
        XCTAssertTrue(thing("full player").waitForExistence(timeout: 60))
        sleep(14)
        func press(_ b: XCUIElement) {
            for _ in 0..<12 where b.exists { usleep(700_000) }
            y.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
            XCTAssertTrue(b.waitForExistence(timeout: 4), "a tap brings the keys")
            usleep(600_000)
            b.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        let all = thing("full player"), pc = y.buttons["control Gaming PC"]
        press(all.buttons["Devices"])
        XCTAssertTrue(pc.waitForExistence(timeout: 5), "the devices open")
        shot("devices")
        swipe(0.5, 0.55, 0.5, 0.98)
        sleep(2)
        let words = all.buttons["Translate lyrics"]
        let was = words.exists ? words.isSelected : false
        press(words)
        sleep(2)
        shot("translated, was \(was)")
        press(y.buttons["turn full"])
        sleep(3)
        shot("turned")
        XCTAssertGreaterThan(y.windows.firstMatch.frame.width, y.windows.firstMatch.frame.height, "it lies down")
    }
    func testThePlayerComesDownAfterANotice() {
        start("list:0;repeat:one;wait:2;player:1;wait:1;say:A notice that is about as wide as the screen;wait:6")
        XCTAssertTrue(thing("player").waitForExistence(timeout: 60))
        sleep(14)
        swipe(0.5, 0.12, 0.5, 0.55)
        XCTAssertTrue(thing("player").waitForNonExistence(timeout: 8), "pulled down where the notice was, it closes")
        shot("closed")
    }

    /// A list is scrolled with the finger on its songs and none of them plays; tapped, one does. From the side it goes back.
    func testListsScroll() {
        start("mine:Late nights;wait:1")
        XCTAssertTrue(thing("page").waitForExistence(timeout: 60))
        sleep(2)
        let was = thing("mini").exists ? thing("mini").label : ""
        swipe(0.5, 0.78, 0.5, 0.4)
        sleep(1)
        shot("scrolled")
        swipe(0.4, 0.5, 0.4, 0.72, .slow)
        sleep(1)
        XCTAssertTrue(isPage, "it's still the same page")
        XCTAssertEqual(thing("mini").exists ? thing("mini").label : "", was, "scrolled there and back, nothing plays")
        y.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.7)).tap()
        sleep(1)
        XCTAssertTrue(thing("mini").exists && thing("mini").label != was, "tapped, it plays")
        shot("plays")
        swipe(0.01, 0.5, 0.8, 0.5)
        XCTAssertTrue(thing("page").waitForNonExistence(timeout: 8), "swiped from the side, it goes back")
    }

    /// (The song plays again and again, so that it only changes if somebody pressed something.)
    private func comesDown(_ places: [(String, CGFloat, CGFloat)], _ speed: XCUIGestureVelocity = .fast) {
        start("list:0;repeat:one;wait:2;player:0")
        XCTAssertTrue(thing("player").waitForExistence(timeout: 60))
        sleep(1)
        let was = thing("song").label
        for (name, x, from) in places {
            swipe(x, from, x, min(from + 0.42, 0.995), speed)
            XCTAssertTrue(thing("player").waitForNonExistence(timeout: 8), "pulled down from \(name), it closes")
            shot("closed from \(name)")
            thing("mini").tap()
            XCTAssertTrue(thing("player").waitForExistence(timeout: 5), "and a tap opens it again")
            sleep(1)
        }
        // What the finger was on wasn't pressed.
        XCTAssertTrue(y.buttons["Pause"].exists, "it plays on")
        XCTAssertEqual(thing("song").label, was, "it's still the same song")
        shot("still the same")
    }
    func testThePlayerComesDownFromAbove() { comesDown([("the cover", 0.5, 0.32), ("next to the title", 0.6, 0.655), ("the very top", 0.5, 0.09)]) }
    func testThePlayerComesDownFromBelow() { comesDown([("the play button", 0.5, 0.79), ("the skip button", 0.72, 0.79)]) }
    /// From the lowest row there's hardly any room to pull. (Slowly: the computers this runs on don't notice a pull that short when it's over
    /// in no time.)
    func testThePlayerComesDownFromTheTools() { comesDown([("the lyrics button", 0.14, 0.93), ("the sound button", 0.3, 0.93), ("the speakers", 0.5, 0.93), ("the timer", 0.7, 0.93), ("the queue button", 0.86, 0.93)], XCUIGestureVelocity(250)) }

    /// The lyrics are scrolled, up and down; above them it's the player that's pulled.
    func testTheLyricsScroll() {
        start("list:0;repeat:one;wait:2;player:1")
        XCTAssertTrue(thing("player").waitForExistence(timeout: 60))
        sleep(3)
        swipe(0.5, 0.6, 0.5, 0.25)
        sleep(1)
        shot("scrolled")
        swipe(0.5, 0.35, 0.5, 0.55)
        sleep(1)
        XCTAssertTrue(thing("player").exists, "scrolled back, they stay")
        shot("scrolled back")
        swipe(0.45, 0.125, 0.45, 0.55)
        XCTAssertTrue(thing("player").waitForNonExistence(timeout: 8), "pulled down from above them, it closes")
        shot("closed")
    }

    /// To the side it's the next song, and the player stays.
    func testTheCoverIsSwiped() {
        start("list:0;repeat:one;wait:2;player:0")
        XCTAssertTrue(thing("player").waitForExistence(timeout: 60))
        sleep(1)
        let was = thing("song").label
        swipe(0.75, 0.35, 0.2, 0.35)
        sleep(2)
        XCTAssertTrue(thing("player").exists)
        XCTAssertNotEqual(thing("song").label, was, "swiped to the side, it's another song")
        shot("next")
    }

    /// These two are there for their films: the lyrics while they're sung, and what the buttons do when they're pressed.
    func testTheLyricsAreSung() {
        start("list:0;repeat:one;wait:1;player:1;wait:1;seek:12")
        XCTAssertTrue(thing("player").waitForExistence(timeout: 60))
        sleep(18)
    }
    func testTheButtonsMorph() {
        start("list:0;repeat:one;wait:1;player:0")
        XCTAssertTrue(thing("player").waitForExistence(timeout: 60))
        sleep(1)
        let w = y.windows.firstMatch
        for x in [0.5, 0.5, 0.72, 0.28, 0.5, 0.5] { w.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.79)).tap(); usleep(900_000) }
        shot("after")
    }

    func testSettingsOpenAndClose() {
        start("wait:1")
        XCTAssertTrue(y.buttons["Settings"].waitForExistence(timeout: 60))
        y.buttons["Settings"].tap()
        let look = y.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Appearance'")).firstMatch
        XCTAssertTrue(look.waitForExistence(timeout: 5))
        look.tap()
        sleep(1)
        swipe(0.5, 0.8, 0.5, 0.3)
        sleep(1)
        shot("appearance")
        swipe(0.02, 0.5, 0.95, 0.5, XCUIGestureVelocity(900))
        XCTAssertTrue(look.waitForExistence(timeout: 8), "swiped from the side, it goes back")
    }

    /// Everything that can be done with a song, for its picture.
    func testTheMenu() {
        start("cut:clock;set:Look=glass;set:LightMode=dark;list:0;seek:87;mine:Late nights;wait:1")
        XCTAssertTrue(thing("page").waitForExistence(timeout: 60))
        sleep(5)
        y.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.62)).press(forDuration: 1.3)
        sleep(3)
        shot("menu")
    }

    /// The widget, put on the Home Screen by hand: it shows the playing song, and its keys work.
    func testTheWidget() {
        start("list:0;wait:3")
        XCTAssertTrue(thing("mini").waitForExistence(timeout: 60))
        sleep(4)
        XCUIDevice.shared.press(.home)
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        sleep(2)
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72)).press(forDuration: 2.2)
        sleep(1)
        shot("home-edit")
        let edit = home.buttons["Edit"]
        if edit.waitForExistence(timeout: 5) { edit.tap(); sleep(1) }
        let add = home.buttons["Add Widget"].exists ? home.buttons["Add Widget"] : home.buttons["Add widget"]
        XCTAssertTrue(add.waitForExistence(timeout: 5), "widgets can be added")
        add.tap()
        let find = home.searchFields.firstMatch
        XCTAssertTrue(find.waitForExistence(timeout: 8))
        find.tap()
        find.typeText("Yield")
        sleep(2)
        shot("widget-search")
        let mine = home.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Yield' AND elementType != %d AND elementType != %d", XCUIElement.ElementType.searchField.rawValue, XCUIElement.ElementType.icon.rawValue))
        for i in 0..<min(mine.count, 6) where mine.element(boundBy: i).isHittable { mine.element(boundBy: i).tap(); sleep(2); if home.buttons.matching(NSPredicate(format: "label CONTAINS 'Add Widget'")).firstMatch.exists { break } }
        shot("widget-small")
        home.swipeLeft()
        sleep(1)
        shot("widget-medium")
        home.swipeLeft()
        sleep(1)
        shot("widget-large")
        home.swipeRight()
        sleep(1)
        let put = home.buttons.matching(NSPredicate(format: "label CONTAINS 'Add Widget'")).firstMatch
        XCTAssertTrue(put.exists, "it's in the list of widgets")
        put.tap()
        sleep(2)
        if home.buttons["Done"].exists { home.buttons["Done"].tap() } else { XCUIDevice.shared.press(.home) }
        sleep(3)
        shot("widget-playing")
        for (key, name) in [("Play or pause", "widget-paused"), ("Play or pause", "widget-resumed"), ("Next song", "widget-next")] {
            let b = home.buttons[key].firstMatch
            XCTAssertTrue(b.waitForExistence(timeout: 5), "it has a key for \(key)")
            if b.exists { b.tap() }
            sleep(4)
            shot(name)
        }
    }
}
