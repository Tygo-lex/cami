import CoreImage
import Foundation

/// Ruw: ontwikkelt de sensordata zelf, zonder ruisonderdrukking, verscherping of lokale toonaanpassing.
/// De natuurlijke ruis van de sensor blijft staan en een zachte filmkromme bewaart de hoge lichten.
enum RawDevelop {
    private static let context = CIContext(options: [.cacheIntermediates: false])

    /// `processed` levert de opnamegegevens en de stand van de foto.
    static func develop(raw: Data, processed: Data) throws -> Data {
        guard let reference = CIImage(data: processed, options: [.applyOrientationProperty: true]),
              var image = negative(raw) else { throw CameraError.rawFailed }
        // Vangnet voor het geval dat de RAW-decoder de stand niet toepast.
        if (image.extent.width > image.extent.height) != (reference.extent.width > reference.extent.height),
           let value = reference.properties[kCGImagePropertyOrientation as String] as? UInt32
            ?? CIImage(data: processed)?.properties[kCGImagePropertyOrientation as String] as? UInt32,
           let orientation = CGImagePropertyOrientation(rawValue: value) {
            image = image.oriented(orientation)
        }
        image = image.transformed(by: .init(translationX: -image.extent.minX, y: -image.extent.minY))
        return try PhotoStore.encode(curve.apply(to: image), like: reference, quality: 0.95)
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

    // MARK: Filmkromme

    /// Lineair licht (0...1) naar lineair licht: middentonen iets op, hoge lichten rollen zacht af.
    static func film(_ x: Double) -> Double {
        let gain = 1.3, v = min(max(x, 0), 1)
        return (v * gain + v * v) / (1 + v * gain)
    }

    /// De kromme als LUT, met een lichte S-vorm voor diepte in de schaduwen.
    static let curve: CubeLut = {
        func tone(_ encoded: Double) -> Double {
            let linear = encoded <= 0.04045 ? encoded / 12.92 : pow((encoded + 0.055) / 1.055, 2.4)
            let y = film(linear)
            let out = y <= 0.0031308 ? y * 12.92 : 1.055 * pow(y, 1 / 2.4) - 0.055
            let s = out * out * (3 - 2 * out)
            return out + (s - out) * 0.25
        }
        return CubeLut(size: 64) { tone($0) }
    }()
}
