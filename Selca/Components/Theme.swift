import SwiftUI

enum Theme {
    static let background = Color(red: 1, green: 0.992, blue: 0.984)
    static let surface = Color(red: 0.965, green: 0.945, blue: 0.929)
    static let ink = Color(red: 0.24, green: 0.21, blue: 0.22)
    /// 白地でも読める濃さ(コントラスト比 4.5 以上)にしておく。
    static let muted = Color(red: 0.45, green: 0.41, blue: 0.41)
    static let accent = Color(red: 0.93, green: 0.55, blue: 0.47)
    /// 録画のボタンと印だけに使う赤。
    static let record = Color(red: 0.91, green: 0.27, blue: 0.27)
}

extension Int {
    /// 秒数を「1:05」の形にする。
    var asPlaybackTime: String {
        Duration.seconds(self).formatted(.time(pattern: .minuteSecond))
    }
}

/// 調査用: 起動時の引数で作りを替える。
enum Probe {
    static func has(_ name: String) -> Bool { CommandLine.arguments.contains("probe=\(name)") }
}

extension View {
    @ViewBuilder
    func probeHaptics(@ViewBuilder _ add: (Self) -> some View) -> some View {
        if Probe.has("noHaptics") { self } else { add(self) }
    }

    /// 場所は空けたまま隠す。まわりのボタンを動かさないため。
    ///
    /// 透明にするだけでは、録画の後に反応しないボタンが残ることがある。隠すたびに作り直して防ぐ。
    @ViewBuilder
    func hiddenInPlace(_ isHidden: Bool) -> some View {
        if isHidden { hidden() } else { self }
    }
}

/// 映像の上に置くアイコンボタン。明るい映像でも見えるよう、半透明の下地を敷く。
struct OverlayButtonLabel: View {
    var systemImage: String?
    var text: String?
    var isOn = false

    var body: some View {
        Group {
            if let systemImage {
                Image(systemName: systemImage).font(.system(size: 17, weight: .medium))
            } else if let text {
                Text(verbatim: text).font(.system(size: 13, weight: .semibold))
            }
        }
        .foregroundStyle(isOn ? Theme.ink : .white)
        .turnsWithDevice()
        .frame(width: 44, height: 44)
        .background(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.black.opacity(0.28)), in: Circle())
        .contentShape(Circle())
    }
}
