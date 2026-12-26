import CoreImage
import Foundation

/// Ruw: ontwikkelt de sensordata zelf, zonder ruisonderdrukking, verscherping of lokale toonaanpassing.
/// De natuurlijke ruis van de sensor blijft staan en een filmkromme bewaart de hoge lichten.
enum RawDevelop {
    private static let context = CIContext(options: [.cacheIntermediates: false])

    /// `processed` levert de opnamegegevens, de stand en de helderheid waar de foto op uit moet komen.
    static func develop(raw: Data, processed: Data, crop: Double = 1) throws -> Data {
        guard let reference = CIImage(data: processed, options: [.applyOrientationProperty: true]),
              var image = negative(raw) else { throw CameraError.rawFailed }
        // Vangnet voor het geval dat de RAW-decoder de stand niet toepast.
        if (image.extent.width > image.extent.height) != (reference.extent.width > reference.extent.height),
           let value = CIImage(data: processed)?.properties[kCGImagePropertyOrientation as String] as? UInt32,
           let orientation = CGImagePropertyOrientation(rawValue: value) {
            image = image.oriented(orientation)
        }
        image = image.transformed(by: .init(translationX: -image.extent.minX, y: -image.extent.minY))
        let gain = matchingGain(for: luminances(of: image), target: mean(luminances(of: reference).map { encode(Double($0)) }))
        let developed = PhotoStore.cropped(tone(image, gain: gain), by: crop)
        return try PhotoStore.encode(developed, like: reference, quality: 0.95)
    }

    /// Lineair beeld uit de RAW, met alle automatische verbetering uit.
    static func negative(_ raw: Data) -> CIImage? {
        guard let filter = CIRAWFilter(imageData: raw, identifierHint: "com.adobe.raw-image") else { return nil }
        filter.boostAmount = 0
        filter.boostShadowAmount = 0
        filter.isGamutMappingEnabled = true
        if filter.isLuminanceNoiseReductionSupported { filter.luminanceNoiseReductionAmount = 0 }
        // Een beetje kleurruis dempen: korrel is mooi, groene en paarse vlekken niet.
        if filter.isColorNoiseReductionSupported { filter.colorNoiseReductionAmount = 0.3 }
        if filter.isSharpnessSupported { filter.sharpnessAmount = 0 }
        if filter.isDetailSupported { filter.detailAmount = 0 }
        if filter.isContrastSupported { filter.contrastAmount = 0 }
        if filter.isLocalToneMapSupported { filter.localToneMapAmount = 0 }
        guard let image = filter.outputImage, !image.extent.isEmpty, !image.extent.isInfinite else { return nil }
        return image
    }

    // MARK: Belichting

    /// Helderheid van een klein raster uit het beeld, lineair.
    static func luminances(of image: CIImage) -> [Float] {
        let side = 64
        let small = image.transformed(by: .init(translationX: -image.extent.minX, y: -image.extent.minY))
            .transformed(by: .init(scaleX: Double(side) / image.extent.width, y: Double(side) / image.extent.height),
                         highQualityDownsample: true)
        var pixels = [Float](repeating: 0, count: side * side * 4)
        context.render(small, toBitmap: &pixels, rowBytes: side * 16, bounds: CGRect(x: 0, y: 0, width: side, height: side),
                       format: .RGBAf, colorSpace: CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!)
        return stride(from: 0, to: pixels.count, by: 4).map {
            max(0, 0.2126 * pixels[$0] + 0.7152 * pixels[$0 + 1] + 0.0722 * pixels[$0 + 2])
        }
    }

    private static func mean(_ values: [Double]) -> Double { values.reduce(0, +) / Double(max(values.count, 1)) }

    /// Zoekt de versterking waarmee de foto na de filmkromme even licht is als die van de camera zelf.
    static func matchingGain(for luminances: [Float], target: Double) -> Double {
        var low = -2.0, high = 3.0
        for _ in 0..<16 {
            let middle = (low + high) / 2, gain = pow(2, middle)
            if mean(luminances.map { encode(film(Double($0) * gain)) }) < target { low = middle } else { high = middle }
        }
        return pow(2, (low + high) / 2)
    }

    // MARK: Filmkromme

    /// Zoveel keer wit past er nog in de hoge lichten.
    static let headroom = 8.0

    /// Lineair licht naar lineair licht. Middengrijs blijft gelijk, schaduwen krijgen diepte
    /// en alles boven wit rolt zacht af in plaats van dicht te lopen.
    static func film(_ x: Double) -> Double {
        func curve(_ v: Double) -> Double { let p = pow(v, 1.3); return p / (p + 0.51) }
        return curve(min(max(x, 0), headroom)) / curve(headroom)
    }

    static func encode(_ y: Double) -> Double { y <= 0.0031308 ? y * 12.92 : 1.055 * pow(y, 1 / 2.4) - 0.055 }
    private static func decode(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }

    private static let curve = CubeLut(size: 64) { encode(film(decode($0) * headroom)) }

    static func tone(_ image: CIImage, gain: Double) -> CIImage {
        let level = CIFilter(name: "CIColorMatrix")!
        let weight = gain / headroom
        level.setValue(image, forKey: kCIInputImageKey)
        level.setValue(CIVector(x: weight, y: 0, z: 0, w: 0), forKey: "inputRVector")
        level.setValue(CIVector(x: 0, y: weight, z: 0, w: 0), forKey: "inputGVector")
        level.setValue(CIVector(x: 0, y: 0, z: weight, w: 0), forKey: "inputBVector")
        return curve.apply(to: level.outputImage ?? image)
    }
}
