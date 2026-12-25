import Foundation

/// `CIColorCube` にそのまま渡せる 3D LUT。赤が最も速く変化し、RGBA の Float32 が並ぶ。
public struct ColorCube: Equatable, Sendable {
    public static let defaultDimension = 33

    public let dimension: Int
    public let values: [Float]

    public init(recipe: FilterRecipe, dimension: Int = ColorCube.defaultDimension) {
        self.dimension = dimension
        let scale = 1 / Float(dimension - 1)
        var values = [Float]()
        values.reserveCapacity(dimension * dimension * dimension * 4)
        for b in 0..<dimension {
            for g in 0..<dimension {
                for r in 0..<dimension {
                    let out = recipe.apply(to: RGB(Float(r) * scale, Float(g) * scale, Float(b) * scale))
                    values.append(out.r)
                    values.append(out.g)
                    values.append(out.b)
                    values.append(1)
                }
            }
        }
        self.values = values
    }

    private init(dimension: Int, values: [Float]) {
        self.dimension = dimension
        self.values = values
    }

    /// 元の色との間を補間した LUT。`intensity` は 0...1。
    public func blended(intensity: Float) -> ColorCube {
        let amount = min(max(intensity, 0), 1)
        guard amount < 1 else { return self }
        let n = dimension
        let scale = 1 / Float(n - 1)
        let blended = [Float](unsafeUninitializedCapacity: values.count) { buffer, count in
            values.withUnsafeBufferPointer { source in
                var i = 0
                for b in 0..<n {
                    let blue = Float(b) * scale
                    for g in 0..<n {
                        let green = Float(g) * scale
                        for r in 0..<n {
                            let red = Float(r) * scale
                            buffer[i] = red + (source[i] - red) * amount
                            buffer[i + 1] = green + (source[i + 1] - green) * amount
                            buffer[i + 2] = blue + (source[i + 2] - blue) * amount
                            buffer[i + 3] = 1
                            i += 4
                        }
                    }
                }
            }
            count = values.count
        }
        return ColorCube(dimension: n, values: blended)
    }

    public var data: Data {
        values.withUnsafeBufferPointer { Data(buffer: $0) }
    }
}
