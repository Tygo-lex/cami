import AVFoundation
import CoreImage
import XCTest
@testable import Cami

final class CamiTests: XCTestCase {
    func testScalesRoundTrip() {
        for scale in [ControlScale(range: -3...3), ControlScale(range: 50...3200, logarithmic: true)] {
            for position in [0, 0.25, 0.5, 1] {
                XCTAssertEqual(scale.position(of: scale.value(at: position)), position, accuracy: 1e-9)
            }
            XCTAssertEqual(scale.value(at: 2), scale.range.upperBound, accuracy: 1e-9)
        }
        XCTAssertEqual(ControlScale(range: 100...400, logarithmic: true).value(at: 0.5), 200, accuracy: 1e-9)
    }

    func testLabels() {
        XCTAssertEqual(CameraControl.shutter.label(for: 1.0 / 125), "1/125")
        XCTAssertEqual(CameraControl.shutter.label(for: 0.5), "0,5 s")
        XCTAssertEqual(CameraControl.bias.label(for: -1.25), "-1,3")
        XCTAssertEqual(CameraControl.bias.label(for: 0.01), "0")
        XCTAssertEqual(CameraControl.whiteBalance.label(for: 5210), "5200")
        // Gangbare waarden, geen 1/83 of ISO 97.
        XCTAssertEqual(CameraControl.shutter.label(for: 1.0 / 83), "1/80")
        XCTAssertEqual(CameraControl.iso.label(for: 97), "100")
        XCTAssertEqual(CameraControl.bias.nominal(-0.7), -2.0 / 3, accuracy: 1e-9)
    }

    func testTapMapsToSensor() {
        XCTAssertEqual(PreviewPoint.devicePoint(x: 0, y: 0, mirrored: false), CGPoint(x: 0, y: 1))
        XCTAssertEqual(PreviewPoint.devicePoint(x: 0, y: 0, mirrored: true), CGPoint(x: 0, y: 0))
    }

    // MARK: LUT's

    private func cube(size: Int = 2, header: String = "", _ map: (Double, Double, Double) -> (Double, Double, Double)) -> Data {
        var text = "# test\r\nTITLE \"Proef\"\r\n\(header)LUT_3D_SIZE \(size)\r\n"
        let top = Double(size - 1)
        for b in 0..<size { for g in 0..<size { for r in 0..<size {
            let c = map(Double(r) / top, Double(g) / top, Double(b) / top)
            text += "\(c.0) \(c.1) \(c.2)\r\n"
        } } }
        return Data(text.utf8)
    }

    private let orange = CIImage(color: CIColor(red: 0.8, green: 0.4, blue: 0.2, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)!)
        .cropped(to: CGRect(x: 0, y: 0, width: 60, height: 80))

    func testCubeAppliesChannelsInOrder() throws {
        let lut = try CubeLut(cube { r, g, b in (g, b, r) })
        XCTAssertEqual(lut.title, "Proef")
        assertColor(lut.apply(to: orange), [102, 51, 204])
    }

    func testCubeResamplesDomainAndLargeSizes() throws {
        // Bereik 0...2 met identieke uitvoer halveert dus elke waarde.
        let wide = try CubeLut(cube(size: 5, header: "DOMAIN_MIN 0 0 0\r\nDOMAIN_MAX 2 2 2\r\n") { ($0, $1, $2) })
        assertColor(wide.apply(to: orange), [102, 51, 26])
        let large = try CubeLut(cube(size: 65) { ($0, $1, $2) })
        XCTAssertEqual(large.size, 64)
        assertColor(large.apply(to: orange), [204, 102, 51])
    }

    func testCubeRejectsBadFiles() {
        func check(_ text: String, _ expected: CubeError) {
            XCTAssertThrowsError(try CubeLut(Data(text.utf8))) { XCTAssertEqual($0 as? CubeError, expected) }
        }
        check("hallo", .unreadable)
        check("LUT_1D_SIZE 2\n0 0 0\n1 1 1", .oneDimensional)
        check("LUT_3D_SIZE 2\n0 0 0", .wrongCount)
        check("LUT_3D_SIZE 900", .badSize)
        check("LUT_3D_SIZE 2\n0 0", .unreadable)
    }

    func testBuiltInLooks() throws {
        let looks = Look.builtIn()
        XCTAssertEqual(looks.map(\.id), ["linnen", "zomer", "lente", "markt", "neon", "dia",
                                          "amber", "vaal", "portret", "krant", "straat",
                                          "roze", "goud", "kruis", "zilver", "blauwdruk", "sepia"])
        for look in looks {
            XCTAssertEqual(EditRecipe(look: look).apply(to: orange).extent, orange.extent, look.name)
        }
        let pixel = color(of: try XCTUnwrap(looks.first { $0.id == "krant" }?.lut).apply(to: orange))
        XCTAssertLessThanOrEqual(Int(pixel.max()!) - Int(pixel.min()!), 2)
    }

    func testPreferencesSurviveRestart() throws {
        let store = try XCTUnwrap(UserDefaults(suiteName: "cami.proef"))
        defer { store.removePersistentDomain(forName: "cami.proef") }
        XCTAssertEqual(Preferences.load(from: store), Preferences())
        var mine = Preferences()
        mine[.film] = GrainSetting(amount: 80, size: 2.2)
        mine.lookID = "goud"
        mine.filmFormat = FilmFormat(is4K: true, fps: 30)
        mine.save(to: store)
        XCTAssertEqual(Preferences.load(from: store), mine)
        XCTAssertFalse(mine.hasStandardGrain)
        mine.resetGrain()
        XCTAssertTrue(mine.hasStandardGrain)
        XCTAssertEqual(mine.lookID, "goud")
    }

    func testLookGrainCanBeSwitchedOff() {
        let look = Look(id: "proef", name: "Proef", grain: 0.05)
        XCTAssertEqual(EditRecipe(look: look).grain, 0.05, accuracy: 1e-9)
        XCTAssertEqual(EditRecipe(look: look, usesLookGrain: false).grain, 0)
    }

    // MARK: Film

    /// Neemt een korte film op en geeft het derde beeldje terug, gedraaid zoals een speler het toont.
    private func film(_ image: CIImage, _ setup: FilmRecorder.Setup, _ recipe: EditRecipe) async throws -> (AVURLAsset, CIImage) {
        let recorder = try FilmRecorder(setup)
        for i in 0..<12 {
            recorder.append(image, at: CMTime(value: CMTimeValue(1000 + i), timescale: 24), recipe: recipe)
            try await Task.sleep(for: .milliseconds(40))
        }
        XCTAssertGreaterThan(recorder.frames, 6)
        let url: URL = try await withCheckedThrowingContinuation { done in recorder.finish { done.resume(with: $0) } }
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .positiveInfinity
        return (asset, CIImage(cgImage: try await generator.image(at: CMTime(value: 2, timescale: 24)).image))
    }

    /// Standaardafwijking van groen in een vlak van 256 bij 256.
    private func spread(of image: CIImage) -> Double {
        let side = 256
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        CIContext().render(image, toBitmap: &bytes, rowBytes: side * 4, bounds: CGRect(x: 200, y: 200, width: side, height: side),
                           format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        let greens = stride(from: 1, to: bytes.count, by: 4).map { Double(bytes[$0]) }
        let mean = greens.reduce(0, +) / Double(greens.count)
        return (greens.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(greens.count)).squareRoot()
    }

    private func plain(_ level: Double, _ size: CGSize) -> CIImage {
        CIImage(color: CIColor(red: level, green: level, blue: level, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)!)
            .cropped(to: CGRect(origin: .zero, size: size))
    }

    func testFilmHasStyleGrainAndLength() async throws {
        let size = CGSize(width: 1080, height: 1920), gray = plain(0.5, size)
        let (asset, clean) = try await film(gray, .init(size: size, fps: 24), EditRecipe())
        XCTAssertEqual(clean.extent.size, size)
        let duration = try await asset.load(.duration).seconds
        XCTAssertEqual(duration, 0.5, accuracy: 0.05)
        for value in color(of: clean).prefix(3) { XCTAssertEqual(Double(value), 128, accuracy: 6) }

        // De korrel moet de compressie overleven.
        let grainy = try await film(gray, .init(size: size, fps: 24), EditRecipe(values: [.grain: EditRecipe.roughGrain], grainSize: 1.5)).1
        let before = spread(of: clean), after = spread(of: grainy)
        print("RUIS film zonder \(before) met \(after)")
        XCTAssertLessThan(before, 1.5)
        XCTAssertGreaterThan(after, 4)

        let gold = try XCTUnwrap(Look.builtIn().first { $0.id == "goud" })
        let styled = color(of: try await film(gray, .init(size: size, fps: 24), EditRecipe(look: gold)).1)
        XCTAssertGreaterThan(Int(styled[0]), Int(styled[2]) + 40, "\(styled)")
    }

    func testSidewaysFilmPlaysUpright() async throws {
        // Knoppen een kwartslag met de klok mee: in de zoeker ligt boven dan rechts.
        let size = CGSize(width: 360, height: 640)
        let scene = plain(0.9, CGSize(width: 180, height: 640)).transformed(by: .init(translationX: 180, y: 0))
            .composited(over: plain(0.1, size))
        for isMirrored in [false, true] {
            let result = try await film(scene, .init(size: size, fps: 24, upright: 90, isMirrored: isMirrored), EditRecipe()).1
            XCTAssertEqual(result.extent.size, CGSize(width: 640, height: 360))
            let bottom = result, top = result.transformed(by: .init(translationX: 0, y: -250))
            XCTAssertGreaterThan(color(of: top)[0], 180, "gespiegeld: \(isMirrored)")
            XCTAssertLessThan(color(of: bottom)[0], 80, "gespiegeld: \(isMirrored)")
        }
    }

    // MARK: Ruw

    func testFilmCurveIsSmoothAndKeepsEnds() {
        XCTAssertEqual(RawDevelop.film(0), 0)
        XCTAssertEqual(RawDevelop.film(RawDevelop.headroom), 1, accuracy: 1e-9)
        XCTAssertEqual(RawDevelop.film(0.18), 0.18, accuracy: 0.005)
        // Wit houdt ruimte over voor nog lichtere delen.
        XCTAssertLessThan(RawDevelop.film(1), 0.75)
        let values = stride(from: 0.0, through: 8, by: 0.05).map(RawDevelop.film)
        XCTAssertTrue(zip(values, values.dropFirst()).allSatisfy { $0 < $1 })
    }

    /// Zelfgemaakte Bayer-DNG met een verloop en bekende ruis.
    func testRoughKeepsSensorNoise() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "ruis", withExtension: "dng"))
        let raw = try Data(contentsOf: url)
        let rough = try XCTUnwrap(RawDevelop.negative(raw))
        XCTAssertGreaterThan(rough.extent.width, 600)

        let filter = try XCTUnwrap(CIRAWFilter(imageData: raw, identifierHint: "com.adobe.raw-image"))
        filter.boostAmount = 0
        filter.boostShadowAmount = 0
        filter.luminanceNoiseReductionAmount = 1
        filter.colorNoiseReductionAmount = 1
        let smooth = try XCTUnwrap(filter.outputImage)
        func noise(_ image: CIImage) -> Double {
            let flat = flatten(image, image.extent.insetBy(dx: 40, dy: 40))
            let soft = flat.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: ["inputRadius": 3]).cropped(to: flat.extent)
            return StableMerge.difference(flat, soft)
        }
        let kept = noise(rough), reduced = noise(smooth)
        print("RUIS ruw \(kept) onderdrukt \(reduced)")
        XCTAssertGreaterThan(kept, 0.002)
        XCTAssertGreaterThan(kept, reduced * 1.1)

        let processed = try XCTUnwrap(CIContext().jpegRepresentation(of: rough, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!))
        let developed = try XCTUnwrap(CIImage(data: RawDevelop.develop(raw: raw, processed: processed)))
        XCTAssertEqual(developed.extent.size, rough.extent.size)
        func brightness(_ image: CIImage) -> Double {
            RawDevelop.luminances(of: image).reduce(0) { $0 + RawDevelop.encode(Double($1)) } / 4096
        }
        let wanted = brightness(try XCTUnwrap(CIImage(data: processed)))
        XCTAssertEqual(brightness(developed), wanted, accuracy: 0.03)
    }

    // MARK: Korrel

    /// Spreiding in 8-bits stappen van het groene kanaal van een egaal vlak.
    private func grain(_ recipe: EditRecipe, on gray: Double) -> (mean: Double, spread: Double) {
        let side = 256, space = CGColorSpace(name: CGColorSpace.sRGB)!
        let flat = CIImage(color: CIColor(red: gray, green: gray, blue: gray, colorSpace: space)!)
            .cropped(to: CGRect(x: 0, y: 0, width: side, height: side))
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        CIContext().render(recipe.apply(to: flat), toBitmap: &bytes, rowBytes: side * 4, bounds: flat.extent,
                           format: .RGBA8, colorSpace: space)
        let greens = stride(from: 1, to: bytes.count, by: 4).map { Double(bytes[$0]) }
        let mean = greens.reduce(0, +) / Double(greens.count)
        return (mean, (greens.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(greens.count)).squareRoot())
    }

    func testRoughGrainIsClearlyVisible() {
        let rough = EditRecipe(values: [.grain: EditRecipe.roughGrain])
        let middle = grain(rough, on: 0.5), white = grain(rough, on: 0.97), black = grain(rough, on: 0.04)
        print("RUIS korrel midden \(middle) wit \(white) zwart \(black)")
        XCTAssertGreaterThan(middle.spread, 4)
        XCTAssertLessThan(middle.spread, 16)
        XCTAssertEqual(middle.mean, 127.5, accuracy: 3)
        XCTAssertLessThan(white.spread, middle.spread / 2)
        XCTAssertLessThan(black.spread, middle.spread / 2)
        XCTAssertEqual(grain(EditRecipe(), on: 0.5).spread, 0, accuracy: 0.5)
    }

    // MARK: Editor

    func testStrengthBlendsLook() throws {
        let look = Look(id: "proef", name: "Proef", lut: try CubeLut(cube { _, _, _ in (0, 0, 0) }))
        XCTAssertTrue(EditRecipe(look: look, strength: 0).isNeutral)
        assertColor(EditRecipe(look: look).apply(to: orange), [0, 0, 0])
        let half = color(of: EditRecipe(look: look, strength: 0.5).apply(to: orange))
        XCTAssertGreaterThan(half[0], 80)
        XCTAssertLessThan(half[0], 200)
    }

    func testAdjustmentsMoveInTheRightDirection() {
        let before = color(of: orange)
        let bright = color(of: EditRecipe(values: [.exposure: 50]).apply(to: orange))
        XCTAssertGreaterThan(bright[1], before[1])
        let warm = color(of: EditRecipe(values: [.warmth: 100]).apply(to: orange))
        XCTAssertLessThan(Double(warm[2]) / Double(warm[0]), Double(before[2]) / Double(before[0]))
        let gray = color(of: EditRecipe(values: [.saturation: -100]).apply(to: orange))
        XCTAssertLessThanOrEqual(Int(gray.max()!) - Int(gray.min()!), 2)
    }

    func testCropAlwaysStaysInsidePhoto() {
        let source = CGSize(width: 3000, height: 4000)
        for ratio in CropRatio.allCases {
            for angle in [-15.0, 0, 7] {
                for turns in 0...1 {
                    let framing = Framing(quarterTurns: turns, angle: angle, ratio: ratio)
                    let size = framing.turned(source), crop = framing.cropSize(in: source), slack = framing.slack(in: source)
                    XCTAssertEqual(crop.width / crop.height, ratio.value(for: size), accuracy: 1e-6)
                    let t = angle * .pi / 180
                    for (sx, sy) in [(1.0, 1.0), (1, -1), (-1, 1), (-1, -1)] {
                        let x = size.width / 2 + slack.width / 2 + (sx * crop.width * cos(t) - sy * crop.height * sin(t)) / 2
                        let y = size.height / 2 - slack.height / 2 + (sx * crop.width * sin(t) + sy * crop.height * cos(t)) / 2
                        XCTAssertTrue((-0.01...size.width + 0.01).contains(x) && (-0.01...size.height + 0.01).contains(y))
                    }
                }
            }
        }
        let square = Framing(ratio: .square)
        XCTAssertEqual(square.moved(from: .zero, by: CGSize(width: 50, height: 250), in: source), CGPoint(x: 0, y: 0.5))
        let turned = Framing(quarterTurns: 1).apply(to: orange)
        XCTAssertEqual(turned.extent, CGRect(x: 0, y: 0, width: 80, height: 60))
    }

    // MARK: Nacht en lange belichting

    func testNightModeOnlyInTheDark() {
        XCTAssertFalse(NightMode.isDark(iso: 100, seconds: 1.0 / 125, wasDark: false))
        XCTAssertTrue(NightMode.isDark(iso: 1600, seconds: 1.0 / 30, wasDark: false))
        // Rond de grens blijft de stand zoals hij was.
        XCTAssertFalse(NightMode.isDark(iso: 640, seconds: 1.0 / 30, wasDark: false))
        XCTAssertTrue(NightMode.isDark(iso: 640, seconds: 1.0 / 30, wasDark: true))
        XCTAssertEqual(NightMode.shots(iso: 1600, seconds: 1.0 / 30), 4)
        XCTAssertEqual(NightMode.shots(iso: 3200, seconds: 1.0 / 15), 8)
    }

    private let photo = CGRect(x: 0, y: 0, width: 900, height: 1200)

    /// Willekeurige maar vaste vlakken, met genoeg herkenningspunten om op uit te lijnen.
    private lazy var scene: CIImage = {
        var seed: UInt64 = 7
        func next(_ limit: Double) -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 33) / Double(1 << 31) * limit
        }
        var image = CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5))
        for _ in 0..<120 {
            image = CIImage(color: CIColor(red: next(1), green: next(1), blue: next(1)))
                .cropped(to: CGRect(x: next(1000) - 80, y: next(1300) - 80, width: 20 + next(120), height: 20 + next(120)))
                .composited(over: image)
        }
        return flatten(image, photo.insetBy(dx: -60, dy: -60)).transformed(by: .init(translationX: -60, y: -60))
    }()

    private let moves = [(0.0, 0.0, 0.0), (9.0, -6.0, 0.3), (-12.0, 5.0, -0.4), (4.0, 11.0, 0.2)]

    private func flatten(_ image: CIImage, _ rect: CGRect) -> CIImage {
        CIImage(cgImage: CIContext().createCGImage(image, from: rect)!)
    }

    private func shot(_ index: Int, of image: CIImage, noise: Double) -> CIImage {
        let move = moves[index]
        let grain = CIFilter(name: "CIRandomGenerator")!.outputImage!
            .transformed(by: .init(translationX: -Double(index * 97), y: -Double(index * 61)))
            .settingAlphaOne(in: photo)
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: noise, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: noise, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: noise, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            ])
        let moved = image.transformed(by: CGAffineTransform(rotationAngle: move.2 * .pi / 180).translatedBy(x: move.0, y: move.1))
        return flatten(moved.applyingFilter("CIAdditionCompositing", parameters: ["inputBackgroundImage": grain]), photo)
    }

    func testStableMergeAlignsAndReducesNoise() {
        let shots = moves.indices.map { shot($0, of: scene, noise: 0.12) }
        let merged = StableMerge.merge(shots)
        XCTAssertEqual(merged.used, 4)
        XCTAssertEqual(merged.image.extent, photo)

        // De ruis is alleen positief, dus vergelijk met een schone opname plus een vaste opslag.
        let clean = shot(merged.reference, of: scene, noise: 0)
        func error(_ image: CIImage) -> Double { StableMerge.difference(clean, image) }
        let single = error(shots[merged.reference]), combined = error(merged.image)
        XCTAssertLessThan(combined, single * 1.05, "enkel \(single), samengevoegd \(combined)")
        let singleNoise = roughness(shots[merged.reference], clean), mergedNoise = roughness(merged.image, clean)
        XCTAssertGreaterThan(singleNoise, 0.001)
        XCTAssertLessThan(mergedNoise, singleNoise * 0.8, "enkel \(singleNoise), samengevoegd \(mergedNoise)")
        print("RUIS enkel \(singleNoise) samengevoegd \(mergedNoise)")
    }

    func testLongExposureKeepsStillsSharpAndBlursMotion() {
        // Een wit blok dat per opname verschuift, over een stilstaande achtergrond.
        let shots = moves.indices.map { i in
            let block = CIImage(color: .white).cropped(to: CGRect(x: 380 + Double(i) * 40, y: 580, width: 40, height: 40))
            return shot(i, of: block.composited(over: scene), noise: 0)
        }
        let aligned = StableMerge.longExposure(shots, aligned: true)
        let loose = StableMerge.longExposure(shots, aligned: false)
        XCTAssertEqual(aligned.used, 4)
        XCTAssertEqual(loose.used, 4)
        XCTAssertEqual(aligned.image.extent, photo)
        let sharp = StableMerge.difference(shots[aligned.reference], aligned.image)
        let blurred = StableMerge.difference(shots[loose.reference], loose.image)
        XCTAssertLessThan(sharp, blurred * 0.5, "uitgelijnd \(sharp), los \(blurred)")

        // Waar het blok stond, is in het resultaat nog maar een deel ervan over.
        let i = Double(aligned.reference), move = moves[aligned.reference]
        let center = CGPoint(x: 400 + i * 40, y: 600)
            .applying(CGAffineTransform(rotationAngle: move.2 * .pi / 180).translatedBy(x: move.0, y: move.1))
        let spot = CIImage(color: .white).cropped(to: CGRect(x: center.x - 5, y: center.y - 5, width: 10, height: 10))
        let still = scene.transformed(by: CGAffineTransform(rotationAngle: move.2 * .pi / 180).translatedBy(x: move.0, y: move.1))
            .cropped(to: spot.extent)
        let fromWhite = StableMerge.difference(spot, aligned.image.cropped(to: spot.extent))
        XCTAssertGreaterThan(fromWhite, StableMerge.difference(spot, still) * 0.5)
    }

    /// Verschil met de schone opname nadat het vaste deel van de ruis eraf is.
    private func roughness(_ image: CIImage, _ clean: CIImage) -> Double {
        // Trekt de invoer af van de achtergrond: opname min schoon.
        let noise = clean.applyingFilter("CISubtractBlendMode", parameters: ["inputBackgroundImage": image])
        let soft = noise.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: ["inputRadius": 4]).cropped(to: photo)
        return StableMerge.difference(flatten(noise, photo), flatten(soft, photo))
    }

    func testRenderKeepsUprightSizeAndMetadata() throws {
        let source = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 80, height: 60)).settingProperties([
            kCGImagePropertyOrientation as String: 6,
            kCGImagePropertyExifDictionary as String: [kCGImagePropertyExifFNumber as String: 1.8],
        ])
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let input = try XCTUnwrap(CIContext().jpegRepresentation(of: source, colorSpace: space))
        XCTAssertEqual(try PhotoStore.render(input, recipe: EditRecipe()), input)
        XCTAssertEqual(EditorModel.preview(of: input)?.extent.size, CGSize(width: 60, height: 80))

        let output = try PhotoStore.render(input, recipe: EditRecipe(look: XCTUnwrap(Look.builtIn().first)))
        let result = try XCTUnwrap(CIImage(data: output, options: [.applyOrientationProperty: true]))
        XCTAssertEqual(result.extent.size, CGSize(width: 60, height: 80))
        let exif = result.properties[kCGImagePropertyExifDictionary as String] as? [String: Any]
        XCTAssertEqual(try XCTUnwrap(exif?[kCGImagePropertyExifFNumber as String] as? Double), 1.8, accuracy: 0.01)
    }

    private func assertColor(_ image: CIImage, _ expected: [Int], line: UInt = #line) {
        for (a, b) in zip(color(of: image), expected) {
            XCTAssertLessThanOrEqual(abs(Int(a) - b), 3, "\(color(of: image))", line: line)
        }
    }

    func testRingFollowsFinger() throws {
        let center = CGPoint(x: 100, y: 100)
        // Van boven naar rechts is een kwartslag met de klok mee, ook over de naad links.
        XCTAssertEqual(DialTrack.rotation(from: CGPoint(x: 100, y: 0), to: CGPoint(x: 200, y: 100), around: center), 90, accuracy: 1e-9)
        XCTAssertEqual(DialTrack.rotation(from: CGPoint(x: 0, y: 101), to: CGPoint(x: 0, y: 99), around: center), 1.146, accuracy: 0.01)

        let looks = DialTrack.choices(["Puur", "Linnen", "Een heel lange naam"])
        XCTAssertEqual(looks.sweep, 68)
        XCTAssertEqual(looks.marks.map(\.text), ["Puur", "Linnen", "Een heel…"])
        XCTAssertEqual(looks.detent(at: 50), 1)
        XCTAssertEqual(looks.detent(at: 52), 2)

        // Eén stop is altijd dezelfde draaiing.
        let iso = CameraControl.iso.track(on: ControlScale(range: 50...3200, logarithmic: true))
        XCTAssertEqual(iso.sweep, 23 * 6, accuracy: 1e-9)
    }

    func testZoomPicksTheRightLens() {
        let all: [Lens] = [.ultraWide, .wide, .tele]
        XCTAssertEqual(Zoom.lens(for: 0.7, among: all, tele: 5), .ultraWide)
        XCTAssertEqual(Zoom.lens(for: 1, among: all, tele: 5), .wide)
        XCTAssertEqual(Zoom.lens(for: 4.9, among: all, tele: 5), .wide)
        XCTAssertEqual(Zoom.lens(for: 5, among: all, tele: 5), .tele)
        XCTAssertEqual(Zoom.lens(for: 0.5, among: [.wide], tele: 2), .wide)
        XCTAssertEqual(Zoom.stops(lenses: all, tele: 5), [0.5, 1, 2, 5])
        XCTAssertEqual(Zoom.stops(lenses: [.wide], tele: 2), [1, 2])
        // Beeldhoeken van ongeveer 26 en 77 millimeter.
        XCTAssertEqual(Zoom.teleFactor(wide: atan(18.0 / 26), tele: atan(18.0 / 77)), 3)
        XCTAssertEqual(Zoom.label(0.5), "0,5")
        XCTAssertEqual(Zoom.label(2.04), "2")
    }

    func testZoomCropKeepsTheMiddle() {
        let image = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 400, height: 300))
        let dot = CIImage(color: .blue).cropped(to: CGRect(x: 100, y: 75, width: 200, height: 150)).composited(over: image)
        let crop = PhotoStore.cropped(dot, by: 2)
        XCTAssertEqual(crop.extent, CGRect(x: 0, y: 0, width: 200, height: 150))
        assertColor(crop, [0, 0, 255])
    }

    func testAttitude() throws {
        let straight = Attitude.read(x: 0, y: -1, z: 0, upright: 0)
        XCTAssertEqual(try XCTUnwrap(straight.tilt), 0)
        XCTAssertEqual(straight.upright, 0)
        // Met de klok mee op zijn kant: de knoppen draaien terug.
        let side = Attitude.read(x: 1, y: 0, z: 0, upright: 0)
        XCTAssertEqual(try XCTUnwrap(side.tilt), 0)
        XCTAssertEqual(side.upright, -90)
        // Halverwege blijft de vorige stand staan, plat is er geen waterpas.
        XCTAssertEqual(Attitude.read(x: 0.69, y: -0.72, z: 0, upright: 0).upright, 0)
        XCTAssertNil(Attitude.read(x: 0, y: -0.1, z: -0.99, upright: 90).tilt)
    }

    func testDeckFitsEveryScreen() {
        for size in [CGSize(width: 375, height: 647), CGSize(width: 393, height: 759), CGSize(width: 402, height: 778),
                     CGSize(width: 440, height: 860)] {
            let layout = DeckLayout(size: size)
            let used = layout.photo.height + DeckLayout.row + DeckLayout.gap + 32 + layout.dial
            XCTAssertLessThanOrEqual(used, size.height, "\(size)")
            XCTAssertLessThanOrEqual(layout.photo.width, size.width)
            XCTAssertGreaterThanOrEqual(layout.dial, 150)
        }
    }

    func testClickSoundIsValidWav() {
        let data = ClickSound.wav(frequency: 1000, duration: 0.01, volume: 0.3)
        XCTAssertEqual(data.count, 44 + 441 * 2)
        XCTAssertEqual(String(decoding: data.prefix(4), as: UTF8.self), "RIFF")
    }

    private func color(of image: CIImage) -> [UInt8] {
        var pixel = [UInt8](repeating: 0, count: 4)
        CIContext().render(image, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 30, y: 40, width: 1, height: 1),
                           format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        return Array(pixel.prefix(3))
    }
}
