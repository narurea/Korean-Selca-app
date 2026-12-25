import XCTest

/// 撮影から編集までを、使う人と同じ順に通す。シミュレータでは描いた絵がカメラの代わりになる。
final class SelcaUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
    }

    func testShootRestoreAndEdit() {
        app.launch()
        XCTAssert(button("camera.shutter").waitForExistence(timeout: 20))
        attachScreenshot("1-camera")

        // フィルターを選び、強さを変える。
        button("panel.filters").tap()
        XCTAssert(button("filter.snow").waitForExistence(timeout: 5))
        button("filter.snow").tap()
        XCTAssert(button("filter.snow").isSelected)
        attachScreenshot("2-filters")
        let ruler = app.descendants(matching: .any)["ruler"].firstMatch
        ruler.swipeRight(velocity: .slow)
        let intensity = ruler.value as? String
        XCTAssertNotEqual(intensity, "100")
        button("panel.close").tap()

        // エフェクトを足す。
        button("panel.effects").tap()
        button("effect.glow").tap()
        ruler.swipeLeft(velocity: .slow)
        XCTAssertNotEqual(ruler.value as? String, "0")
        attachScreenshot("3-effects")
        button("panel.close").tap()

        // 撮って保存する。
        button("camera.shutter").tap()
        allowPhotoAccess()
        XCTAssert(button("camera.saved").waitForExistence(timeout: 20))
        attachScreenshot("4-saved")

        // 開き直しても、最後のフィルターと強さが残っている。
        app.terminate()
        app.launch()
        button("panel.filters").tap()
        XCTAssert(button("filter.snow").waitForExistence(timeout: 20))
        XCTAssert(button("filter.snow").isSelected)
        XCTAssertEqual(ruler.value as? String, intensity)
        button("panel.close").tap()

        // アルバムから開いて編集し、別の写真として保存する。
        button("tab.album").tap()
        allowPhotoAccess()
        XCTAssert(button("album.photo.0").waitForExistence(timeout: 20))
        attachScreenshot("5-album")
        button("album.photo.0").tap()
        XCTAssert(app.descendants(matching: .any)["editor.photo"].firstMatch.waitForExistence(timeout: 20))
        XCTAssertFalse(button("editor.save").isEnabled)
        button("filter.custard").tap()
        attachScreenshot("6-editor")
        XCTAssert(button("editor.save").isEnabled)
        button("editor.save").tap()
        XCTAssert(button("tab.album").waitForExistence(timeout: 20))
    }

    private func button(_ identifier: String) -> XCUIElement {
        app.buttons[identifier].firstMatch
    }

    /// 写真へのアクセス許可。2 回目以降の実行では出ないので、出なければ何もしない。
    private func allowPhotoAccess() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        guard springboard.alerts.firstMatch.waitForExistence(timeout: 6) else { return }
        let labels = ["フルアクセスを許可", "すべての写真へのアクセスを許可", "許可", "Allow Full Access", "Allow Access to All Photos", "Allow", "OK"]
        for label in labels where springboard.alerts.buttons[label].exists {
            springboard.alerts.buttons[label].tap()
            return
        }
        XCTFail("許可のボタンが見つかりません: \(springboard.alerts.buttons.allElementsBoundByIndex.map(\.label))")
    }

    private func attachScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
