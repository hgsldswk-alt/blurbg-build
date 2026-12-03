import XCTest

final class FlowUITests: XCTestCase {
    private var app = XCUIApplication()
    private let timeout: TimeInterval = 30

    override func setUp() {
        continueAfterFailure = false
        executionTimeAllowance = 900
    }

    private func launch(_ extra: [String] = [], language: String = "en") {
        self.app = XCUIApplication()
        let locale = ["en": "en_US", "zh-Hans": "zh_CN", "zh-Hant": "zh_TW", "ja": "ja_JP"][language] ?? "en_US"
        self.app.launchArguments = ["-seed", "-AppleLanguages", "(\(language))", "-AppleLocale", locale] + extra
        self.app.launch()
    }

    private func element(_ id: String) -> XCUIElement {
        self.app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func tap(_ id: String) {
        let target = self.element(id)
        XCTAssertTrue(target.waitForExistence(timeout: self.timeout), "缺少 \(id)")
        if !target.isHittable { self.app.swipeUp() }
        target.tap()
    }

    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 1.2)
        let attachment = XCTAttachment(screenshot: self.app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        self.add(attachment)
    }

    private func waitPreview() {
        XCTAssertTrue(self.element("editor.preview").waitForExistence(timeout: self.timeout))
        Thread.sleep(forTimeInterval: 1.5)
    }

    func testStoreScreenshots() {
        for language in ["en", "zh-Hans", "zh-Hant", "ja"] {
            self.launch(["-screenshots"], language: language)
            XCTAssertTrue(self.element("home.pick").waitForExistence(timeout: self.timeout))
            self.shot("store-\(language)-01-home")
            self.tap("home.sample")
            self.waitPreview()
            self.shot("store-\(language)-02-editor")
            self.tap("mode.mono")
            self.waitPreview()
            self.shot("store-\(language)-03-mono")
            self.tap("mode.silhouette")
            self.waitPreview()
            self.shot("store-\(language)-04-silhouette")
            self.tap("mode.blur")
            self.waitPreview()
            self.tap("editor.save")
            XCTAssertTrue(self.element("done.saved").waitForExistence(timeout: self.timeout))
            self.shot("store-\(language)-05-done")
            self.app.terminate()
        }
    }

    func testFirstOpenPaywallClosesToHome() {
        self.launch(["-offer"])
        XCTAssertTrue(self.element("paywall.buy").waitForExistence(timeout: self.timeout))
        XCTAssertTrue(self.element("paywall.price").exists)
        self.shot("paid-01-paywall")
        self.tap("paywall.close")
        XCTAssertTrue(self.element("home.pick").waitForExistence(timeout: self.timeout))
    }

    func testFreeBlurSavesRepeatedly() {
        self.launch()
        for _ in 0..<2 {
            self.tap("home.sample")
            self.waitPreview()
            self.tap("editor.save")
            XCTAssertTrue(self.element("done.saved").waitForExistence(timeout: self.timeout))
            XCTAssertTrue(self.element("done.size").label.contains("×"))
            self.tap("done.again")
        }
        XCTAssertTrue(self.element("home.recent").waitForExistence(timeout: self.timeout))
    }

    func testPremiumModeFreeOnceThenPaywall() {
        self.launch()
        self.tap("home.sample")
        self.waitPreview()
        self.tap("mode.mono")
        self.waitPreview()
        self.tap("editor.save")
        XCTAssertTrue(self.element("done.saved").waitForExistence(timeout: self.timeout))
        self.tap("done.again")
        self.tap("home.sample")
        self.waitPreview()
        self.tap("mode.mono")
        self.waitPreview()
        self.tap("editor.save")
        XCTAssertTrue(self.element("paywall.buy").waitForExistence(timeout: self.timeout))
        self.tap("paywall.close")
        self.tap("mode.blur")
        self.waitPreview()
        self.tap("editor.save")
        XCTAssertTrue(self.element("done.saved").waitForExistence(timeout: self.timeout))
    }

    func testRefineBrushFreeOnce() {
        self.launch()
        for round in 0..<2 {
            self.tap("home.sample")
            self.waitPreview()
            let toggle = self.element("editor.refine")
            XCTAssertTrue(toggle.waitForExistence(timeout: self.timeout))
            if !toggle.isHittable { self.app.swipeUp() }
            toggle.switches.firstMatch.exists ? toggle.switches.firstMatch.tap() : toggle.tap()
            XCTAssertTrue(self.element("editor.undo").waitForExistence(timeout: self.timeout))
            let canvas = self.element("editor.preview")
            canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3))
                .press(forDuration: 0.1, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.4)))
            XCTAssertTrue(self.element("editor.undo").isEnabled)
            self.tap("editor.save")
            if round == 0 {
                XCTAssertTrue(self.element("done.saved").waitForExistence(timeout: self.timeout))
                self.tap("done.again")
            } else {
                XCTAssertTrue(self.element("paywall.buy").waitForExistence(timeout: self.timeout))
            }
        }
    }

    func testPetPhotoWithoutPersonUsesTapFocus() {
        self.launch(["-vision-only"])
        self.tap("home.samplePet")
        self.waitPreview()
        if self.element("status.message").waitForExistence(timeout: 5) {
            self.element("editor.preview").tap()
            Thread.sleep(forTimeInterval: 1)
        }
        self.tap("editor.save")
        XCTAssertTrue(self.element("done.saved").waitForExistence(timeout: self.timeout))
    }

    func testDeniedPhotosOffersFiles() {
        self.launch(["-denyPhotos"])
        self.tap("home.sample")
        self.waitPreview()
        self.tap("editor.save")
        let filesApp = XCUIApplication(bundleIdentifier: "com.apple.DocumentsApp")
        let names = ["Save", "Move", "Cancel", "保存", "移动", "取消"]
        let predicate = NSPredicate(format: "label IN %@ OR identifier IN %@", names, names)
        let deadline = Date().addingTimeInterval(25)
        var shown = false
        while Date() < deadline, !shown {
            shown = self.app.buttons.matching(predicate).firstMatch.exists
                || filesApp.buttons.matching(predicate).firstMatch.exists
            if !shown { Thread.sleep(forTimeInterval: 0.5) }
        }
        XCTAssertTrue(shown, "没弹出存到文件：\(self.app.debugDescription)")
    }

    func testBokehShapePicker() {
        self.launch(["-pro"])
        self.tap("home.sample")
        self.waitPreview()
        self.tap("mode.bokeh")
        self.tap("shape.1")
        self.waitPreview()
        XCTAssertTrue(self.element("shape.1").isSelected)
        self.tap("editor.save")
        XCTAssertTrue(self.element("done.saved").waitForExistence(timeout: self.timeout))
    }

    func testSettingsFeedbackAndPresetPaste() {
        self.launch()
        self.tap("settings.open")
        XCTAssertTrue(self.element("settings.feedback").waitForExistence(timeout: self.timeout))
        XCTAssertTrue(self.app.staticTexts["2522855586@qq.com"].exists)
        XCTAssertTrue(self.element("settings.paste").exists)
    }
}
