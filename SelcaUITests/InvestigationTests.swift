import XCTest

/// 調査用。CI(iOS 26.5)でだけ起きる 2 つの失敗の原因を切り分ける。結果が出たら消す。
final class InvestigationTests: XCTestCase {
    private let app = XCUIApplication()
    private func button(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }

    /// 開き直した直後に長押しして、メニューが開いた回数を、2 つの作りで比べる。
    func testPresetMenu() {
        for style in [[], ["-presetMenu"]] {
            let name = style.isEmpty ? "contextMenu" : "Menu"
            app.launchArguments = ["-resetSettings"] + style
            app.launch()
            for filter in ["ichigo", "snow"] {
                XCTAssert(button("panel.filters").waitForExistence(timeout: 20))
                button("panel.filters").tap()
                XCTAssert(button("filter.\(filter)").waitForExistence(timeout: 10))
                button("filter.\(filter)").tap()
                button("panel.close").tap()
                XCTAssert(button("preset.add").waitForExistence(timeout: 10))
                button("preset.add").tap()
            }
            XCTAssert(button("preset.1").waitForExistence(timeout: 10))
            var opened = 0
            for round in 1...12 {
                app.terminate()
                app.launchArguments = style
                app.launch()
                XCTAssert(button("preset.1").waitForExistence(timeout: 20))
                if opensMenu() {
                    opened += 1
                    continue
                }
                // 開かなかったとき、何なら反応するかを順に試す。
                let before = button("preset.1").isSelected
                button("preset.1").tap()
                print("PROBE \(name) round \(round) MISSED, tap changed selection: \(before != button("preset.1").isSelected)")
                print("PROBE \(name) round \(round) after tap: \(opensMenu())")
                if button("削除").exists { continue }
                button("panel.filters").tap()
                button("panel.close").tap()
                XCTAssert(button("preset.1").waitForExistence(timeout: 10))
                print("PROBE \(name) round \(round) after rebuilding the bar: \(opensMenu())")
            }
            print("PROBE RESULT \(name) opened \(opened)/12")
        }
    }

    /// 録画を繰り返し、保存の表示が出るかと、以前の方法で画像を作れたかを残す。
    func testRecordings() {
        app.launchArguments = ["-resetSettings"]
        app.launch()
        XCTAssert(button("tab.video").waitForExistence(timeout: 20))
        button("tab.video").tap()
        let timer = app.descendants(matching: .any)["camera.timer"].firstMatch
        let saved = button("camera.saved")
        for round in 1...12 {
            button("camera.shutter").tap()
            let access = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
            if round == 1, access.waitForExistence(timeout: 5) {
                for label in ["許可", "Allow"] where access.buttons[label].exists { access.buttons[label].tap() }
            }
            _ = timer.waitForExistence(timeout: 20)
            sleep(2)
            let value = timer.value as? String ?? "-"
            button("camera.shutter").tap()
            let isShown = saved.waitForExistence(timeout: 15)
            let detail = isShown ? saved.value as? String ?? "" : app.alerts.firstMatch.label
            print("PROBE recording \(round) timer \(value) saved \(isShown) \(detail)")
            _ = saved.waitForNonExistence(timeout: 10)
            if app.alerts.firstMatch.exists { app.alerts.buttons.firstMatch.tap() }
        }
    }

    private func opensMenu() -> Bool {
        button("preset.1").press(forDuration: 3)
        return button("削除").waitForExistence(timeout: 4)
    }
}
