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
        XCTAssert(waitAllowingPhotoAccess(for: button("camera.saved")))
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
        XCTAssert(waitAllowingPhotoAccess(for: button("album.photo.0")))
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

    /// 横に持つと、ボタンの位置はそのままで文字だけが回る。
    func testLabelsTurnWithDevice() {
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        let shutter = button("camera.shutter")
        let album = button("tab.album")
        XCTAssert(shutter.waitForExistence(timeout: 20))
        let shutterFrame = shutter.frame
        XCTAssertLessThan(album.frame.height, album.frame.width)

        XCUIDevice.shared.orientation = .landscapeLeft
        let turned = NSPredicate { _, _ in album.frame.height > album.frame.width }
        wait(for: [XCTNSPredicateExpectation(predicate: turned, object: nil)], timeout: 10)
        XCTAssertEqual(shutter.frame, shutterFrame)
        attachScreenshot("7-sideways")

        button("panel.filters").tap()
        button("filter.ichigo").tap()
        attachScreenshot("8-sideways-filters")
        button("panel.close").tap()
        button("panel.effects").tap()
        attachScreenshot("9-sideways-effects")
    }

    private func button(_ identifier: String) -> XCUIElement {
        app.buttons[identifier].firstMatch
    }

    /// 目的の表示が出るまで待つ。途中で写真へのアクセス許可を求められたら許可する。
    ///
    /// 許可は初回にしか出ず、保存後の表示は数秒で消えるので、両方を同時に見張る。
    private func waitAllowingPhotoAccess(for element: XCUIElement) -> Bool {
        let alerts = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts
        let labels = ["フルアクセスを許可", "許可", "Allow Full Access", "Allow"]
        let deadline = Date().addingTimeInterval(30)
        while Date() < deadline {
            if element.exists { return true }
            guard alerts.firstMatch.exists else { continue }
            if let label = labels.first(where: { alerts.buttons[$0].firstMatch.exists }) {
                alerts.buttons[label].firstMatch.tap()
            }
        }
        return false
    }

    private func attachScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
