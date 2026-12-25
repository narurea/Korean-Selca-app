import XCTest

/// 撮影から編集までを、使う人と同じ順に通す。シミュレータでは描いた絵がカメラの代わりになる。
final class SelcaUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
    }

    func testShootRestoreAndEdit() {
        launchWithDefaultSettings()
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
        relaunch()
        button("panel.filters").tap()
        XCTAssert(button("filter.snow").waitForExistence(timeout: 20))
        XCTAssert(button("filter.snow").isSelected)
        XCTAssertEqual(ruler.value as? String, intensity)
        button("panel.close").tap()

        // アルバムから開いて編集し、別の写真として保存する。
        button("tab.album").tap()
        XCTAssert(waitAllowingPhotoAccess(for: latest("photo")))
        attachScreenshot("5-album")
        latest("photo").tap()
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
        launchWithDefaultSettings()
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

    /// 登録、呼び出し、上書き、削除、再起動後の復元、編集画面での利用。
    func testPresets() {
        launchWithDefaultSettings()
        XCTAssert(button("camera.shutter").waitForExistence(timeout: 20))
        XCTAssertFalse(button("preset.0").exists)

        pickFilter("ichigo")
        button("preset.add").tap()
        XCTAssert(button("preset.0").waitForExistence(timeout: 5))
        XCTAssert(button("preset.0").isSelected)
        XCTAssertFalse(button("preset.1").exists)

        pickFilter("snow")
        XCTAssertFalse(button("preset.0").isSelected)
        button("preset.add").tap()
        XCTAssert(button("preset.1").waitForExistence(timeout: 5))

        button("preset.0").tap()
        XCTAssert(button("preset.0").isSelected)
        XCTAssertFalse(button("preset.1").isSelected)
        attachScreenshot("10-presets")
        button("preset.0").tap()
        XCTAssertFalse(button("preset.0").isSelected)

        pickFilter("custard")
        choose("今の設定で上書き", fromMenuOf: "preset.1")
        XCTAssert(button("preset.1").label.contains("custard"))

        relaunch()
        XCTAssert(button("preset.1").waitForExistence(timeout: 20))
        XCTAssert(button("preset.0").label.contains("ichigo"))
        XCTAssert(button("preset.1").isSelected)
        choose("削除", fromMenuOf: "preset.1")
        XCTAssert(button("preset.1").waitForNonExistence(timeout: 5))

        button("tab.album").tap()
        XCTAssert(waitAllowingPhotoAccess(for: latest("photo")))
        latest("photo").tap()
        // 写真を読み込むまでは、操作部を押せない。
        XCTAssert(app.descendants(matching: .any)["editor.photo"].firstMatch.waitForExistence(timeout: 20))
        button("editor.presets").tap()
        XCTAssert(button("preset.0").waitForExistence(timeout: 5))
        button("preset.0").tap()
        XCTAssert(button("editor.save").isEnabled)
        attachScreenshot("11-editor-presets")
    }

    /// 動画を撮り、アルバムで再生する。録画中もフィルターを替えられる。
    func testRecordVideo() {
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .portrait
        launchWithDefaultSettings()
        let shutter = button("camera.shutter")
        XCTAssert(shutter.waitForExistence(timeout: 20))
        button("tab.video").tap()
        XCTAssert(button("camera.microphone").waitForExistence(timeout: 5))
        attachScreenshot("13-video")

        shutter.tap()
        let timer = app.descendants(matching: .any)["camera.timer"].firstMatch
        XCTAssert(waitAllowingPhotoAccess(for: timer))
        // 録画を中断させるボタンは、録画中は出さない。
        for hidden in ["tab.album", "camera.aspect", "camera.microphone", "camera.flip"] {
            XCTAssertFalse(button(hidden).exists, hidden)
        }
        pickFilter("ichigo")
        let hasSeconds = NSPredicate { _, _ in (timer.value as? String).map { $0 != "0秒" } ?? false }
        wait(for: [XCTNSPredicateExpectation(predicate: hasSeconds, object: nil)], timeout: 20)
        attachScreenshot("14-recording")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(1)
        attachScreenshot("15-recording-sideways")
        XCUIDevice.shared.orientation = .portrait

        shutter.tap()
        XCTAssert(waitAllowingPhotoAccess(for: button("camera.saved")))
        attachScreenshot("16-saved-video")
        button("tab.album").tap()
        XCTAssert(waitAllowingPhotoAccess(for: latest("video")), app.debugDescription)
        attachScreenshot("17-album-video")
        latest("video").tap()
        XCTAssert(app.descendants(matching: .any)["video.player"].firstMatch.waitForExistence(timeout: 20))
        sleep(1)
        attachScreenshot("18-player")
        button("video.back").tap()
        XCTAssert(button("tab.photo").waitForExistence(timeout: 5))
    }

    /// 写真のままシャッターを長押しすると、動画に切り替わって録り始める。離しても続き、押すと止まる。
    func testHoldShutterToRecord() {
        launchWithDefaultSettings()
        let shutter = button("camera.shutter")
        let timer = app.descendants(matching: .any)["camera.timer"].firstMatch
        let saved = button("camera.saved")
        XCTAssert(shutter.waitForExistence(timeout: 20))

        shutter.press(forDuration: 1.5)
        XCTAssert(waitAllowingPhotoAccess(for: timer))
        sleep(1)
        XCTAssert(timer.exists)
        XCTAssertFalse(saved.exists)
        attachScreenshot("19-hold-recording")
        shutter.tap()
        XCTAssert(waitAllowingPhotoAccess(for: saved))
        XCTAssertEqual(saved.label, "保存した動画をアルバムで見る")
        XCTAssert(button("tab.video").isSelected)

        // 写真に戻して短く押せば、これまでどおり写真を撮る。
        button("tab.photo").tap()
        XCTAssert(saved.waitForNonExistence(timeout: 10))
        shutter.tap()
        XCTAssert(waitAllowingPhotoAccess(for: saved))
        XCTAssertEqual(saved.label, "保存した写真をアルバムで見る")

        // フィルターを開いたままでも録れる。指がボタンの外へずれて離れても、次の一押しで止まる。
        button("panel.filters").tap()
        XCTAssert(button("panel.close").waitForExistence(timeout: 5))
        XCTAssert(saved.waitForNonExistence(timeout: 10))
        shutter.press(forDuration: 1.5, thenDragTo: app.descendants(matching: .any)["camera.preview"].firstMatch)
        XCTAssert(timer.waitForExistence(timeout: 10))
        sleep(1)
        XCTAssert(timer.exists)
        shutter.tap()
        XCTAssert(waitAllowingPhotoAccess(for: saved))
        XCTAssertEqual(saved.label, "保存した動画をアルバムで見る")
    }

    /// 画質とコマ数を選べて、使えない組み合わせは選べず、次に開いても残っている。
    func testChangeQuality() {
        launchWithDefaultSettings()
        XCTAssert(button("camera.settings").waitForExistence(timeout: 20))
        button("camera.settings").tap()
        XCTAssert(button("settings.video.uhd").waitForExistence(timeout: 5))
        XCTAssert(button("settings.video.fullHD").isSelected)
        XCTAssert(button("settings.fps.30").isSelected)
        XCTAssert(button("settings.photo.standard").isSelected)
        attachScreenshot("20-settings")

        // 前面のカメラの 4K は 30fps まで。フルHD に戻せば、選んでおいた 60fps になる。
        button("settings.fps.60").tap()
        button("settings.video.uhd").tap()
        XCTAssert(button("settings.video.uhd").isSelected)
        XCTAssert(button("settings.fps.30").isSelected)
        XCTAssertFalse(button("settings.fps.60").isEnabled)
        XCTAssert(app.staticTexts["settings.video.summary"].label.hasPrefix("2160 × 2880・30fps"))
        button("settings.photo.high").tap()
        XCTAssert(app.staticTexts["settings.photo.summary"].label.hasPrefix("3024 × 4032・約1200万画素"))
        attachScreenshot("21-settings-4k")
        button("settings.video.fullHD").tap()
        XCTAssert(button("settings.fps.60").isSelected)
        button("settings.done").tap()

        relaunch()
        XCTAssert(button("camera.settings").waitForExistence(timeout: 20))
        button("camera.settings").tap()
        XCTAssert(button("settings.fps.60").waitForExistence(timeout: 5))
        XCTAssert(button("settings.fps.60").isSelected)
        XCTAssert(button("settings.photo.high").isSelected)
        button("settings.done").tap()

        // 選んだ画質のまま、写真も動画も撮れる。
        let shutter = button("camera.shutter"), saved = button("camera.saved")
        shutter.tap()
        XCTAssert(waitAllowingPhotoAccess(for: saved))
        XCTAssertEqual(saved.label, "保存した写真をアルバムで見る")
        attachScreenshot("22-high-quality-photo")
        XCTAssert(saved.waitForNonExistence(timeout: 10))
        shutter.press(forDuration: 1.5)
        XCTAssert(app.descendants(matching: .any)["camera.timer"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(button("camera.settings").exists)
        sleep(1)
        shutter.tap()
        XCTAssert(waitAllowingPhotoAccess(for: saved))
        XCTAssertEqual(saved.label, "保存した動画をアルバムで見る")
    }

    /// アルバムの中でいちばん新しい写真(photo)か動画(video)。
    private func latest(_ kind: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "album.\(kind).")).firstMatch
    }

    private func launchWithDefaultSettings() {
        app.launchArguments = ["-resetSettings"]
        app.launch()
    }

    /// 設定を残したまま開き直す。
    private func relaunch() {
        app.terminate()
        app.launchArguments = []
        app.launch()
    }

    /// 一覧の先頭近くにある、スクロールせずに押せるフィルターを選ぶ。
    private func pickFilter(_ id: String) {
        button("panel.filters").tap()
        let cell = button("filter.\(id)")
        XCTAssert(cell.waitForExistence(timeout: 5))
        cell.tap()
        button("panel.close").tap()
        XCTAssert(button("preset.add").waitForExistence(timeout: 5))
    }

    private func choose(_ item: String, fromMenuOf identifier: String) {
        let action = app.buttons[item].firstMatch
        // CI(iOS 26.5)では、長押しに反応しないことがある。iOS 27.3 では再現せず、原因は分かっていない。
        // 頻度を追えるようにログに残して、押し直す。
        for attempt in 1...3 {
            button(identifier).press(forDuration: 3)
            if action.waitForExistence(timeout: 5) { break }
            print("MISSED LONG PRESS \(identifier) attempt \(attempt)")
        }
        XCTAssert(action.exists, app.debugDescription)
        if item == "今の設定で上書き" { attachScreenshot("12-preset-menu") }
        action.tap()
        XCTAssert(action.waitForNonExistence(timeout: 5))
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
        // 遅い環境では、許可の画面が出るまでに 40 秒ほどかかることがある。
        let deadline = Date().addingTimeInterval(90)
        while Date() < deadline {
            if element.exists { return true }
            guard alerts.firstMatch.exists else { continue }
            if let label = labels.first(where: { alerts.buttons[$0].firstMatch.exists }) {
                alerts.buttons[label].firstMatch.tap()
            }
        }
        // 遅い環境でだけ起きる失敗の原因を、ログから追えるようにする。
        print("TIMED OUT WAITING FOR \(element)\n\(app.debugDescription)")
        return false
    }

    private func attachScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
