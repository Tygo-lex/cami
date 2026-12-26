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
        XCTAssertEqual(CameraControl.whiteBalance.label(for: 5210), "5200 K")
    }

    func testTapMapsToSensor() {
        XCTAssertEqual(PreviewPoint.devicePoint(x: 0, y: 0, mirrored: false), CGPoint(x: 0, y: 1))
        XCTAssertEqual(PreviewPoint.devicePoint(x: 0, y: 0, mirrored: true), CGPoint(x: 0, y: 0))
    }

    func testLooksKeepSizeAndGraphiteIsGray() throws {
        let rect = CGRect(x: 0, y: 0, width: 60, height: 80)
        let source = CIImage(color: CIColor(red: 0.8, green: 0.3, blue: 0.2)).cropped(to: rect)
        for look in Look.all { XCTAssertEqual(look.apply(to: source).extent, rect, look.name) }

        let pixel = try color(of: XCTUnwrap(Look.all.first { $0.id == "grafiet" }).apply(to: source))
        XCTAssertLessThanOrEqual(Int(pixel.max()!) - Int(pixel.min()!), 2)
        XCTAssertGreaterThan(pixel[0], 20)
        XCTAssertLessThan(pixel[0], 235)
    }

    func testRenderKeepsUprightSizeAndMetadata() throws {
        let rect = CGRect(x: 0, y: 0, width: 80, height: 60)
        let source = CIImage(color: .red).cropped(to: rect).settingProperties([
            kCGImagePropertyOrientation as String: 6,
            kCGImagePropertyExifDictionary as String: [kCGImagePropertyExifFNumber as String: 1.8],
        ])
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let input = try XCTUnwrap(CIContext().jpegRepresentation(of: source, colorSpace: space))
        XCTAssertEqual(try PhotoStore.render(input, look: .pure), input)

        let output = try PhotoStore.render(input, look: Look.all[1])
        let result = try XCTUnwrap(CIImage(data: output, options: [.applyOrientationProperty: true]))
        XCTAssertEqual(result.extent.size, CGSize(width: 60, height: 80))
        let exif = result.properties[kCGImagePropertyExifDictionary as String] as? [String: Any]
        XCTAssertEqual(try XCTUnwrap(exif?[kCGImagePropertyExifFNumber as String] as? Double), 1.8, accuracy: 0.01)
    }

    func testWheelFollowsFinger() throws {
        let wheel = WheelGeometry(radius: 150)
        let centered = try XCTUnwrap(wheel.offset(ofStep: 30, position: 0.5))
        XCTAssertEqual(centered.x, 0, accuracy: 1e-9)
        XCTAssertEqual(centered.facing, 1, accuracy: 1e-9)
        // Tien punten vegen naar links schuift de ribbel onder de vinger evenveel op.
        let moved = try XCTUnwrap(wheel.offset(ofStep: 30, position: 0.5 + 10 / wheel.travel))
        XCTAssertEqual(moved.x, -10, accuracy: 0.05)
        XCTAssertNil(wheel.offset(ofStep: 60, position: 0))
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
