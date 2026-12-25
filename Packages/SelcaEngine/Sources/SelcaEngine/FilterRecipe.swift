import Foundation

/// フィルター 1 つ分の色づくりの設定。すべて 0(または空)なら元の色のまま。
public struct FilterRecipe: Equatable, Sendable {
    /// 露出(段)。
    public var exposure: Float
    /// 中間調の持ち上げ。正で明るく、負で暗く。
    public var midtones: Float
    /// -1...1。正で S 字、負でフラット。
    public var contrast: Float
    /// 黒を持ち上げて、くすませる量。0...1。
    public var fade: Float
    /// -1 でモノクロ、0 でそのまま。
    public var saturation: Float
    /// 正で暖色、負で寒色。
    public var temperature: Float
    /// 正でピンク、負で緑。
    public var tint: Float
    /// 暗部に足す色。
    public var shadows: Toning?
    /// 明部に足す色。
    public var highlights: Toning?
    /// 特定の色相だけの調整。肌や葉の色づくりに使う。
    public var hues: [HueAdjustment]

    public init(
        exposure: Float = 0,
        midtones: Float = 0,
        contrast: Float = 0,
        fade: Float = 0,
        saturation: Float = 0,
        temperature: Float = 0,
        tint: Float = 0,
        shadows: Toning? = nil,
        highlights: Toning? = nil,
        hues: [HueAdjustment] = []
    ) {
        self.exposure = exposure
        self.midtones = midtones
        self.contrast = contrast
        self.fade = fade
        self.saturation = saturation
        self.temperature = temperature
        self.tint = tint
        self.shadows = shadows
        self.highlights = highlights
        self.hues = hues
    }

    /// 明るさを変えずに色味だけを足す設定。
    public struct Toning: Equatable, Sendable {
        public var color: RGB
        public var amount: Float

        public init(_ color: RGB, amount: Float) {
            self.color = color
            self.amount = amount
        }
    }

    public struct HueAdjustment: Equatable, Sendable {
        /// 対象の中心色相(度)。
        public var center: Float
        /// 効果が 0 になるまでの幅(度)。
        public var width: Float
        public var shift: Float
        public var saturation: Float
        public var lightness: Float

        public init(center: Float, width: Float, shift: Float = 0, saturation: Float = 0, lightness: Float = 0) {
            self.center = center
            self.width = width
            self.shift = shift
            self.saturation = saturation
            self.lightness = lightness
        }

        /// 肌の色相。`shift` を負にすると赤みが増す。
        public static func skin(shift: Float = 0, saturation: Float = 0, lightness: Float = 0) -> HueAdjustment {
            HueAdjustment(center: 22, width: 32, shift: shift, saturation: saturation, lightness: lightness)
        }

        /// 唇や赤い服。肌より狭い範囲だけを動かす。
        public static func reds(shift: Float = 0, saturation: Float = 0, lightness: Float = 0) -> HueAdjustment {
            HueAdjustment(center: 2, width: 26, shift: shift, saturation: saturation, lightness: lightness)
        }

        public static func greens(shift: Float = 0, saturation: Float = 0, lightness: Float = 0) -> HueAdjustment {
            HueAdjustment(center: 105, width: 65, shift: shift, saturation: saturation, lightness: lightness)
        }

        public static func blues(shift: Float = 0, saturation: Float = 0, lightness: Float = 0) -> HueAdjustment {
            HueAdjustment(center: 215, width: 55, shift: shift, saturation: saturation, lightness: lightness)
        }
    }

    public func apply(to input: RGB) -> RGB {
        var c = input

        if temperature != 0 || tint != 0 {
            c.r *= 1 + 0.12 * temperature + 0.05 * tint
            c.g *= 1 + 0.02 * temperature - 0.07 * tint
            c.b *= 1 - 0.16 * temperature + 0.05 * tint
        }
        c = c.clamped
        if exposure != 0 {
            c = expose(c)
        }
        if midtones != 0 {
            let exponent = exp2f(-midtones)
            c = c.map { powf($0, exponent) }
        }
        if contrast != 0 {
            c = c.map { Self.contrast($0, amount: contrast) }
        }
        if saturation != 0 {
            let gray = c.luma
            c = RGB(gray, gray, gray).mixed(with: c, amount: 1 + saturation).clamped
        }
        for hue in hues {
            c = Self.adjust(c, with: hue)
        }
        c = tone(c)
        if fade != 0 {
            let lift = 0.22 * fade
            c = c.map { lift + $0 * (1 - lift) }
        }
        return c.clamped
    }

    private func tone(_ c: RGB) -> RGB {
        let luma = c.luma
        var out = c
        func add(_ toning: Toning, weight: Float) {
            let gray = toning.color.luma
            let strength = toning.amount * weight
            out.r += (toning.color.r - gray) * strength
            out.g += (toning.color.g - gray) * strength
            out.b += (toning.color.b - gray) * strength
        }
        if let shadows {
            add(shadows, weight: (1 - luma) * (1 - luma))
        }
        if let highlights {
            // 真っ白は白のまま残したいので、上端で効果を弱める。
            add(highlights, weight: smoothstep(0.25, 0.8, luma) * (1 - 0.6 * smoothstep(0.85, 1, luma)))
        }
        return out.clamped
    }

    /// 露出を変える。明るくするときは、白飛びしないよう明部をなだらかに圧縮する。
    private func expose(_ c: RGB) -> RGB {
        let gain = exp2f(exposure)
        let exposed = c.map { linearToSRGB(srgbToLinear($0) * gain) }
        let white = linearToSRGB(gain)
        let knee: Float = 0.7
        guard white > 1 else { return exposed }
        let steepness = (white - knee) / (1 - knee)
        return exposed.map { v in
            guard v > knee else { return v }
            let t = min((v - knee) / (white - knee), 1)
            return knee + (1 - knee) * (1 - powf(1 - t, steepness))
        }
    }

    private static func contrast(_ v: Float, amount: Float) -> Float {
        if amount > 0 {
            let curve = v < 0.5 ? 2 * v * v : 1 - 2 * (1 - v) * (1 - v)
            return v + (curve - v) * amount
        }
        return v + (0.5 - v) * 0.5 * -amount
    }

    private static func adjust(_ c: RGB, with hue: HueAdjustment) -> RGB {
        var hsv = HSV(c)
        var distance = abs(hsv.h - hue.center)
        if distance > 180 { distance = 360 - distance }
        guard distance < hue.width else { return c }
        // 無彩色に近い色は色相が不安定なので、彩度に応じて効かせる。
        let weight = 0.5 * (1 + cosf(.pi * distance / hue.width)) * smoothstep(0.02, 0.25, hsv.s)
        guard weight > 0 else { return c }

        hsv.h += hue.shift * weight
        hsv.s = min(max(hsv.s * (1 + hue.saturation * weight), 0), 1)
        let shifted = hsv.rgb
        let target: RGB = hue.lightness >= 0 ? RGB(1, 1, 1) : RGB(0, 0, 0)
        return shifted.mixed(with: target, amount: min(abs(hue.lightness) * weight, 1))
    }
}
