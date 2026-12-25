import SwiftUI

extension EnvironmentValues {
    /// 文字とアイコンを回す角度(時計回り、度)。端末を縦に持っているときは 0。
    @Entry var labelTilt = 0
}

extension Int {
    /// `labelTilt` が横持ちの角度なら true。
    var isSideways: Bool { self % 180 != 0 }
}

extension View {
    /// 置き場所は変えずに、持ち方に合わせてその場で回す。
    func turnsWithDevice() -> some View {
        modifier(TurnsWithDevice())
    }
}

private struct TurnsWithDevice: ViewModifier {
    @Environment(\.labelTilt) private var tilt

    func body(content: Content) -> some View {
        content
            .rotationEffect(.degrees(Double(tilt)))
            .animation(.easeInOut(duration: 0.25), value: tilt)
    }
}
