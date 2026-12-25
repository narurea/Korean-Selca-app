import Foundation

/// sRGB でエンコードされた色。各成分は 0...1。
public struct RGB: Equatable, Sendable {
    public var r: Float
    public var g: Float
    public var b: Float

    public init(_ r: Float, _ g: Float, _ b: Float) {
        self.r = r
        self.g = g
        self.b = b
    }

    var luma: Float { 0.2126 * r + 0.7152 * g + 0.0722 * b }

    var clamped: RGB { map { min(max($0, 0), 1) } }

    func map(_ transform: (Float) -> Float) -> RGB {
        RGB(transform(r), transform(g), transform(b))
    }

    func mixed(with other: RGB, amount: Float) -> RGB {
        RGB(
            r + (other.r - r) * amount,
            g + (other.g - g) * amount,
            b + (other.b - b) * amount
        )
    }
}

func smoothstep(_ edge0: Float, _ edge1: Float, _ x: Float) -> Float {
    let t = min(max((x - edge0) / (edge1 - edge0), 0), 1)
    return t * t * (3 - 2 * t)
}

func srgbToLinear(_ v: Float) -> Float {
    v <= 0.04045 ? v / 12.92 : powf((v + 0.055) / 1.055, 2.4)
}

func linearToSRGB(_ v: Float) -> Float {
    v <= 0.0031308 ? v * 12.92 : 1.055 * powf(v, 1 / 2.4) - 0.055
}

/// 色相は度(0..<360)、彩度と明度は 0...1。
struct HSV {
    var h: Float
    var s: Float
    var v: Float

    init(_ c: RGB) {
        let hi = max(c.r, c.g, c.b)
        let lo = min(c.r, c.g, c.b)
        let delta = hi - lo
        v = hi
        s = hi > 0 ? delta / hi : 0
        guard delta > 0 else {
            h = 0
            return
        }
        var sector: Float
        if hi == c.r {
            sector = (c.g - c.b) / delta
        } else if hi == c.g {
            sector = (c.b - c.r) / delta + 2
        } else {
            sector = (c.r - c.g) / delta + 4
        }
        if sector < 0 { sector += 6 }
        h = sector * 60
    }

    var rgb: RGB {
        var hue = h.truncatingRemainder(dividingBy: 360)
        if hue < 0 { hue += 360 }
        let sector = hue / 60
        let chroma = v * s
        let x = chroma * (1 - abs(sector.truncatingRemainder(dividingBy: 2) - 1))
        let m = v - chroma
        switch sector {
        case ..<1: return RGB(chroma + m, x + m, m)
        case ..<2: return RGB(x + m, chroma + m, m)
        case ..<3: return RGB(m, chroma + m, x + m)
        case ..<4: return RGB(m, x + m, chroma + m)
        case ..<5: return RGB(x + m, m, chroma + m)
        default: return RGB(chroma + m, m, x + m)
        }
    }
}
