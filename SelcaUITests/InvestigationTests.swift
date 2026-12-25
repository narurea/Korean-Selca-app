import XCTest

/// 調査用。CI(iOS 26.5)で、起動直後にボタンが反応しないことがある原因を切り分ける。結果が出たら消す。
final class InvestigationTests: XCTestCase {
    private let app = XCUIApplication()
    private func button(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }

    func testButtonsRightAfterLaunch() {
        for variant in ["baseline", "noHaptics", "rebuild"] {
            app.launchArguments = ["-resetSettings", "probe=\(variant)"]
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
            var taps = 0, menus = 0, shots = 0
            for round in 1...14 {
                app.terminate()
                app.launchArguments = ["probe=\(variant)"]
                app.launch()
                XCTAssert(button("preset.1").waitForExistence(timeout: 20))
                let before = button("preset.1").isSelected
                button("preset.1").tap()
                let tapped = before != button("preset.1").isSelected
                button("camera.shutter").tap()
                if variant == "baseline", round == 1 { allowSaving() }
                let shot = button("camera.saved").waitForExistence(timeout: 6)
                button("preset.1").press(forDuration: 2)
                let menu = button("削除").waitForExistence(timeout: 3)
                taps += tapped ? 1 : 0
                menus += menu ? 1 : 0
                shots += shot ? 1 : 0
                if !(tapped && shot && menu) {
                    print("PROBE \(variant) round \(round) tap \(tapped) shutter \(shot) menu \(menu)")
                }
            }
            print("PROBE RESULT \(variant) tap \(taps)/14 shutter \(shots)/14 menu \(menus)/14")
        }
    }

    private func allowSaving() {
        let access = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        guard access.waitForExistence(timeout: 20) else { return }
        for label in ["許可", "Allow"] where access.buttons[label].exists { access.buttons[label].tap() }
    }
}
