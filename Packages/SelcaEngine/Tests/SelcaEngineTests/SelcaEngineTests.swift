import XCTest
@testable import SelcaEngine

final class FilterRecipeTests: XCTestCase {
    private let samples: [RGB] = [
        RGB(0, 0, 0), RGB(1, 1, 1), RGB(0.5, 0.5, 0.5), RGB(1, 0, 0), RGB(0, 1, 0), RGB(0, 0, 1),
        RGB(0.87, 0.68, 0.58), RGB(0.55, 0.36, 0.27), RGB(0.2, 0.45, 0.25), RGB(0.35, 0.6, 0.9),
    ]

    func testEmptyRecipeKeepsColors() {
        for color in samples {
            assertEqual(FilterRecipe().apply(to: color), color, accuracy: 1e-5)
        }
    }

    func testOutputStaysInRangeForEveryFilter() {
        for filter in PhotoFilter.all {
            for value in ColorCube(recipe: filter.recipe, dimension: 17).values {
                XCTAssert(value.isFinite && (0...1).contains(value), "\(filter.id): \(value)")
            }
        }
    }

    /// 明るい入力ほど明るく出ること。崩れると、肌や空の階調に縞や反転が出る。
    func testGrayRampStaysMonotonicForEveryFilter() {
        for filter in PhotoFilter.all {
            var previous: Float = -1
            for step in 0...255 {
                let v = Float(step) / 255
                let luma = filter.recipe.apply(to: RGB(v, v, v)).luma
                XCTAssertGreaterThanOrEqual(luma, previous - 1e-4, "\(filter.id) at \(step)")
                previous = luma
            }
        }
    }

    /// 隣り合う色が急に飛ばないこと。LUT の補間でも滑らかに見える条件になる。
    func testNeighboringColorsStayCloseForEveryFilter() {
        let n = 33
        for filter in PhotoFilter.all {
            let v = ColorCube(recipe: filter.recipe, dimension: n).values
            var largest: Float = 0
            for b in 0..<n {
                for g in 0..<n {
                    for r in 0..<(n - 1) {
                        let i = ((b * n + g) * n + r) * 4
                        for channel in 0..<3 {
                            largest = max(largest, abs(v[i + 4 + channel] - v[i + channel]))
                        }
                    }
                }
            }
            XCTAssertLessThan(largest, 0.16, filter.id)
        }
    }

    func testMonoRemovesColor() {
        let mono = PhotoFilter.find("mono")!.recipe
        for color in samples {
            let out = mono.apply(to: color)
            XCTAssertEqual(out.r, out.g, accuracy: 1e-4)
            XCTAssertEqual(out.g, out.b, accuracy: 1e-4)
        }
    }

    func testHSVRoundTrip() {
        for color in samples {
            assertEqual(HSV(color).rgb, color, accuracy: 1e-4)
        }
    }

    private func assertEqual(_ a: RGB, _ b: RGB, accuracy: Float, line: UInt = #line) {
        XCTAssertEqual(a.r, b.r, accuracy: accuracy, line: line)
        XCTAssertEqual(a.g, b.g, accuracy: accuracy, line: line)
        XCTAssertEqual(a.b, b.b, accuracy: accuracy, line: line)
    }
}

final class PhotoFilterTests: XCTestCase {
    func testCatalogHasTwelveUniqueFilters() {
        XCTAssertEqual(PhotoFilter.all.count, 12)
        XCTAssertEqual(Set(PhotoFilter.all.map(\.id)).count, 12)
        XCTAssertEqual(Set(PhotoFilter.all.map(\.name)).count, 12)
    }
}

final class ColorCubeTests: XCTestCase {
    func testLayoutMatchesCoreImage() {
        let cube = ColorCube(recipe: FilterRecipe(), dimension: 5)
        XCTAssertEqual(cube.values.count, 5 * 5 * 5 * 4)
        // 2 番目の要素は赤だけが 1 段進んだ色。
        XCTAssertEqual(Array(cube.values[4..<8]), [0.25, 0, 0, 1])
        XCTAssertEqual(cube.data.count, cube.values.count * 4)
    }

    func testBlendGoesFromOriginalToFull() {
        let identity = ColorCube(recipe: FilterRecipe(), dimension: 9)
        let full = ColorCube(recipe: PhotoFilter.all[0].recipe, dimension: 9)
        for (a, b) in zip(full.blended(intensity: 0).values, identity.values) {
            XCTAssertEqual(a, b, accuracy: 1e-5)
        }
        XCTAssertEqual(full.blended(intensity: 1), full)
        for (i, value) in full.blended(intensity: 0.5).values.enumerated() {
            XCTAssertEqual(value, (identity.values[i] + full.values[i]) / 2, accuracy: 1e-5)
        }
    }
}

final class LookTests: XCTestCase {
    func testSurvivesSaving() throws {
        var look = Look(filterID: "snow", intensity: 72)
        look.effects[.grain] = 30
        look.effects[.brightness] = -12
        let restored = try JSONDecoder().decode(Look.self, from: JSONEncoder().encode(look))
        XCTAssertEqual(restored, look)
    }

    func testRestoresFromUnknownOrBrokenValues() throws {
        let json = #"{"filterID":"removed","intensity":900,"effects":{"soft":-5,"glow":40}}"#
        let look = try JSONDecoder().decode(Look.self, from: Data(json.utf8))
        XCTAssertNil(look.filterID)
        XCTAssertEqual(look.intensity, 100)
        XCTAssertEqual(look.effects, Look.Effects(soft: 0, glow: 40))
    }

    func testIsOriginal() {
        XCTAssertTrue(Look.original.isOriginal)
        XCTAssertTrue(Look(filterID: "snow", intensity: 0).isOriginal)
        XCTAssertFalse(Look(filterID: "snow").isOriginal)
        XCTAssertFalse(Look(effects: .init(glow: 1)).isOriginal)
    }

    func testEffectValuesAreClamped() {
        var effects = Look.Effects()
        effects[.brightness] = -80
        effects[.soft] = -80
        XCTAssertEqual(effects.brightness, -50)
        XCTAssertEqual(effects.soft, 0)
    }
}

final class PresetListTests: XCTestCase {
    private let ichigo = Look(filterID: "ichigo", intensity: 80, effects: .init(glow: 40))
    private let snow = Look(filterID: "snow")

    func testKeepsUpToFiveInOrder() {
        var list = PresetList()
        for intensity in 1...7 {
            XCTAssertEqual(list.add(Look(filterID: "snow", intensity: intensity)), intensity <= PresetList.limit)
        }
        XCTAssertEqual(list.looks.map(\.intensity), [1, 2, 3, 4, 5])
        XCTAssert(list.isFull)
        XCTAssertEqual(PresetList(list.looks + [ichigo]).looks.count, PresetList.limit)
    }

    func testRejectsOriginalAndDuplicates() {
        var list = PresetList([ichigo])
        XCTAssertFalse(list.add(.original))
        XCTAssertFalse(list.add(Look(filterID: "snow", intensity: 0)))
        XCTAssertFalse(list.add(ichigo))
        XCTAssertEqual(list.looks, [ichigo])
    }

    func testReplaceKeepsPosition() {
        let mono = Look(filterID: "mono")
        var list = PresetList([ichigo, snow])
        XCTAssert(list.replace(ichigo, with: mono))
        XCTAssertEqual(list.looks, [mono, snow])
        // 別の枠と同じ設定にはできない。
        XCTAssertFalse(list.replace(mono, with: snow))
        list.remove(mono)
        XCTAssertEqual(list.looks, [snow])
    }
}

final class CaptureGeometryTests: XCTestCase {
    func testCropKeepsRatioAndStaysCentered() {
        for aspect in AspectRatio.allCases {
            let crop = aspect.crop(width: 1440, height: 1920)
            XCTAssertEqual(crop.width / crop.height, aspect.widthOverHeight, accuracy: 1e-9)
            XCTAssertEqual(crop.x * 2 + crop.width, 1440, accuracy: 1e-9)
            XCTAssertEqual(crop.y * 2 + crop.height, 1920, accuracy: 1e-9)
        }
    }

    func testPortraitNeedsNoRotation() {
        XCTAssertEqual(CaptureGeometry.uprightRotation(captureAngle: 90, mirrored: false), 0)
        XCTAssertEqual(CaptureGeometry.uprightRotation(captureAngle: 90, mirrored: true), 0)
    }

    func testMirroredRotationGoesTheOtherWay() {
        XCTAssertEqual(CaptureGeometry.uprightRotation(captureAngle: 0, mirrored: false), 270)
        XCTAssertEqual(CaptureGeometry.uprightRotation(captureAngle: 0, mirrored: true), 90)
        XCTAssertEqual(CaptureGeometry.uprightRotation(captureAngle: 180, mirrored: true), 270)
        XCTAssertEqual(CaptureGeometry.uprightRotation(captureAngle: 270, mirrored: true), 180)
    }

    func testLabelsTurnAgainstTheImage() {
        // 端末の上側を左に倒すと、文字の上は画面の右側になる。前後どちらのカメラでも同じ。
        let back = CaptureGeometry.uprightRotation(captureAngle: 0, mirrored: false)
        let front = CaptureGeometry.uprightRotation(captureAngle: 180, mirrored: true)
        XCTAssertEqual(CaptureGeometry.labelTilt(uprightRotation: back, from: 0), 90)
        XCTAssertEqual(CaptureGeometry.labelTilt(uprightRotation: front, from: 0), 90)
        XCTAssertEqual(CaptureGeometry.labelTilt(uprightRotation: 90, from: 0), -90)
    }

    func testLabelsTurnTheShortWay() {
        XCTAssertEqual(CaptureGeometry.labelTilt(uprightRotation: 270, from: 90), 90)
        XCTAssertEqual(CaptureGeometry.labelTilt(uprightRotation: 0, from: 90), 0)
        XCTAssertEqual(CaptureGeometry.labelTilt(uprightRotation: 90, from: 180), 270)
        XCTAssertEqual(CaptureGeometry.labelTilt(uprightRotation: 0, from: 270), 360)
        XCTAssertEqual(CaptureGeometry.labelTilt(uprightRotation: 0, from: -270), -360)
    }

    func testFocusPointFollowsMirroring() {
        // 画面の左上をタップした場合。
        XCTAssert(CaptureGeometry.focusPoint(x: 0, y: 0, mirrored: false) == (0, 1))
        XCTAssert(CaptureGeometry.focusPoint(x: 0, y: 0, mirrored: true) == (0, 0))
        XCTAssert(CaptureGeometry.focusPoint(x: 0.5, y: 0.5, mirrored: true) == (0.5, 0.5))
    }

    func testAspectRatioCycles() {
        XCTAssertEqual(AspectRatio.portrait4x3.next, .square)
        XCTAssertEqual(AspectRatio.portrait16x9.next, .portrait4x3)
    }
}

final class CaptureSettingsTests: XCTestCase {
    /// 4K は 30fps まで、フルHD は 60fps まで出せるカメラ。
    private let camera = CameraSupport(formats: [
        CameraFormat(width: 640, height: 480, frameRates: [1...60], photoPixels: 12_000_000),
        CameraFormat(width: 1440, height: 1080, frameRates: [1...60], photoPixels: 3_000_000),
        CameraFormat(width: 1920, height: 1440, frameRates: [1...60], photoPixels: 3_000_000),
        CameraFormat(width: 1920, height: 1440, frameRates: [1...30], photoPixels: 12_000_000),
        CameraFormat(width: 4032, height: 3024, frameRates: [1...30], photoPixels: 12_000_000),
    ])

    func testVideoSize() {
        let sizes = VideoQuality.allCases.map { quality in
            AspectRatio.allCases.map { quality.size(for: $0) }.map { "\($0.width)x\($0.height)" }
        }
        XCTAssertEqual(sizes, [
            ["960x1280", "960x960", "720x1280"],
            ["1440x1920", "1440x1440", "1080x1920"],
            ["2160x2880", "2160x2160", "2160x3840"],
        ])
    }

    func testPicksLightestFormatThatFits() {
        XCTAssertEqual(camera.bestIndex(for: .photo(silent: true, quality: .standard)), 3)
        XCTAssertEqual(camera.bestIndex(for: .photo(silent: true, quality: .high)), 4)
        XCTAssertEqual(camera.bestIndex(for: .photo(silent: false, quality: .high)), 3)
        XCTAssertEqual(camera.bestIndex(for: .video(VideoFormat(quality: .fullHD, frameRate: .fps60))), 2)
        XCTAssertEqual(camera.bestIndex(for: .video(VideoFormat(quality: .uhd, frameRate: .fps24))), 4)
    }

    func testFallsBackToWhatCameraSupports() {
        XCTAssertFalse(camera.supports(VideoFormat(quality: .uhd, frameRate: .fps60)))
        XCTAssertEqual(
            camera.resolve(VideoFormat(quality: .uhd, frameRate: .fps60)), VideoFormat(quality: .uhd, frameRate: .fps30)
        )
        let small = CameraSupport(formats: [
            CameraFormat(width: 1920, height: 1440, frameRates: [1...60], photoPixels: 7_000_000),
        ])
        XCTAssertFalse(small.supports(.uhd))
        XCTAssertFalse(small.hasHighSilentPhoto)
        XCTAssertEqual(
            small.resolve(VideoFormat(quality: .uhd, frameRate: .fps60)), VideoFormat(quality: .fullHD, frameRate: .fps60)
        )
        XCTAssertEqual(CameraSupport().resolve(VideoFormat(quality: .uhd, frameRate: .fps60)), VideoFormat())
    }

    func testSilentPhotoSize() throws {
        XCTAssert(camera.hasHighSilentPhoto)
        let standard = try XCTUnwrap(camera.silentPhotoSize(.standard, aspect: .portrait4x3))
        XCTAssertEqual([standard.width, standard.height], [1440, 1920])
        let high = try XCTUnwrap(camera.silentPhotoSize(.high, aspect: .square))
        XCTAssertEqual([high.width, high.height], [3024, 3024])
    }

    func testVideoCapacityGrowsWithQualityAndFrameRate() {
        XCTAssertEqual(VideoFormat().megabytesPerMinute(for: .portrait4x3), 125)
        for aspect in AspectRatio.allCases {
            for rate in FrameRate.allCases {
                let sizes = VideoQuality.allCases.map {
                    VideoFormat(quality: $0, frameRate: rate).bitsPerSecond(for: aspect)
                }
                XCTAssertEqual(sizes, sizes.sorted())
            }
            for quality in VideoQuality.allCases {
                let sizes = FrameRate.allCases.map {
                    VideoFormat(quality: quality, frameRate: $0).bitsPerSecond(for: aspect)
                }
                XCTAssertEqual(sizes, sizes.sorted())
            }
        }
    }
}
