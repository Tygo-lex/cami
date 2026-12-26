import CoreImage
import CoreImage.CIFilterBuiltins

enum Adjustment: String, CaseIterable, Identifiable {
    case exposure, contrast, highlights, shadows, warmth, saturation, sharpness, grain, vignette

    var id: String { rawValue }

    var title: String {
        switch self {
        case .exposure: "Licht"
        case .contrast: "Contrast"
        case .highlights: "Hoge tonen"
        case .shadows: "Schaduwen"
        case .warmth: "Warmte"
        case .saturation: "Verzadiging"
        case .sharpness: "Scherpte"
        case .grain: "Korrel"
        case .vignette: "Vignet"
        }
    }

    /// Bereik in de interface. Nul is altijd onbewerkt.
    var scale: ControlScale {
        switch self {
        case .sharpness, .grain, .vignette: ControlScale(range: 0...100)
        default: ControlScale(range: -100...100)
        }
    }
}

enum CropRatio: String, CaseIterable, Identifiable {
    case original, square, fourFive, sixteenNine, nineSixteen

    var id: String { rawValue }

    var title: String {
        switch self {
        case .original: "Origineel"
        case .square: "1:1"
        case .fourFive: "4:5"
        case .sixteenNine: "16:9"
        case .nineSixteen: "9:16"
        }
    }

    func value(for size: CGSize) -> Double {
        switch self {
        case .original: size.width / size.height
        case .square: 1
        case .fourFive: 4.0 / 5
        case .sixteenNine: 16.0 / 9
        case .nineSixteen: 9.0 / 16
        }
    }
}

/// Uitsnede, kanteling en draaiing. De uitsnede blijft altijd binnen het beeld.
struct Framing: Equatable {
    var quarterTurns = 0
    /// Graden, positief is met de klok mee.
    var angle = 0.0
    var ratio = CropRatio.original
    /// Verschuiving binnen de vrije ruimte, -1...1 per as.
    var offset = CGPoint.zero

    func turned(_ size: CGSize) -> CGSize {
        quarterTurns % 2 == 0 ? size : CGSize(width: size.height, height: size.width)
    }

    private var sines: (cos: Double, sin: Double) {
        let radians = abs(angle) * .pi / 180
        return (cos(radians), sin(radians))
    }

    /// Grootste uitsnede met deze verhouding die in het gekantelde beeld past.
    func cropSize(in source: CGSize) -> CGSize {
        let size = turned(source), aspect = ratio.value(for: size), (c, s) = sines
        let height = min(size.width / (aspect * c + s), size.height / (aspect * s + c))
        return CGSize(width: aspect * height, height: height)
    }

    /// Ruimte waarover de uitsnede kan schuiven.
    func slack(in source: CGSize) -> CGSize {
        let size = turned(source), crop = cropSize(in: source), (c, s) = sines
        return CGSize(width: max(0, size.width - crop.width * c - crop.height * s),
                      height: max(0, size.height - crop.width * s - crop.height * c))
    }

    /// Schuift het beeld mee met de vinger. `delta` is in beeldpunten van de bron, y naar beneden.
    func moved(from start: CGPoint, by delta: CGSize, in source: CGSize) -> CGPoint {
        let slack = slack(in: source)
        func shift(_ value: Double, _ change: Double, _ room: Double) -> Double {
            room < 1 ? value : min(max(value + change / (room / 2), -1), 1)
        }
        return CGPoint(x: shift(start.x, -delta.width, slack.width), y: shift(start.y, delta.height, slack.height))
    }

    func apply(to source: CIImage) -> CIImage {
        guard self != Framing() else { return source }
        let turns: [CGImagePropertyOrientation] = [.up, .right, .down, .left]
        var image = source.oriented(turns[((quarterTurns % 4) + 4) % 4])
        image = image.transformed(by: .init(translationX: -image.extent.minX, y: -image.extent.minY))
        let size = image.extent.size, crop = cropSize(in: source.extent.size), slack = slack(in: source.extent.size)
        let center = CGPoint(x: size.width / 2 + offset.x * slack.width / 2,
                             y: size.height / 2 + offset.y * slack.height / 2)
        let width = max(1, crop.width.rounded(.down)), height = max(1, crop.height.rounded(.down))
        return image.clampedToExtent()
            .transformed(by: .init(translationX: -center.x, y: -center.y))
            .transformed(by: .init(rotationAngle: -angle * .pi / 180))
            .transformed(by: .init(translationX: width / 2, y: height / 2))
            .cropped(to: CGRect(x: 0, y: 0, width: width, height: height))
    }
}

/// Alle bewerkingen op een foto. Zoeker, editor en opgeslagen bestand gebruiken dezelfde stappen.
struct EditRecipe: Equatable {
    var look = Look.pure
    var strength = 1.0
    var values: [Adjustment: Double] = [:]
    var framing = Framing()

    var isNeutral: Bool {
        (look == .pure || strength == 0) && values.values.allSatisfy { $0 == 0 } && framing == Framing()
    }

    private func amount(_ adjustment: Adjustment) -> Double { (values[adjustment] ?? 0) / 100 }

    func apply(to source: CIImage) -> CIImage {
        guard !isNeutral, !source.extent.isInfinite, !source.extent.isEmpty else { return source }
        var image = framing.apply(to: source)
        let extent = image.extent
        // Korrel en verscherping schalen mee, zodat voorbeeld en foto gelijk ogen.
        let scale = max(1, min(extent.width, extent.height) / 1000)

        if amount(.exposure) != 0 {
            let filter = CIFilter.exposureAdjust()
            filter.inputImage = image
            filter.ev = Float(amount(.exposure) * 2)
            image = filter.outputImage ?? image
        }
        if amount(.warmth) != 0 {
            let filter = CIFilter.temperatureAndTint()
            filter.inputImage = image
            filter.neutral = CIVector(x: 6500 + amount(.warmth) * 2500, y: 0)
            filter.targetNeutral = CIVector(x: 6500, y: 0)
            image = filter.outputImage ?? image
        }
        if amount(.highlights) != 0 || amount(.shadows) != 0 || amount(.contrast) != 0 {
            let contrast = amount(.contrast) * 0.08
            let curve = CIFilter.toneCurve()
            curve.inputImage = image
            curve.point0 = CGPoint(x: 0, y: 0)
            curve.point1 = CGPoint(x: 0.25, y: 0.25 + amount(.shadows) * 0.1 - contrast)
            curve.point2 = CGPoint(x: 0.5, y: 0.5)
            curve.point3 = CGPoint(x: 0.75, y: 0.75 + amount(.highlights) * 0.1 + contrast)
            curve.point4 = CGPoint(x: 1, y: 1)
            image = curve.outputImage ?? image
        }
        if amount(.saturation) != 0 {
            let filter = CIFilter.colorControls()
            filter.inputImage = image
            filter.saturation = Float(1 + amount(.saturation))
            filter.contrast = 1
            filter.brightness = 0
            image = filter.outputImage ?? image
        }
        if let lut = look.lut, strength > 0 {
            let graded = lut.apply(to: image)
            if strength < 1 {
                let mix = CIFilter.mix()
                mix.inputImage = graded
                mix.backgroundImage = image
                mix.amount = Float(strength)
                image = mix.outputImage ?? graded
            } else {
                image = graded
            }
        }
        if amount(.sharpness) > 0 {
            let filter = CIFilter.unsharpMask()
            filter.inputImage = image.clampedToExtent()
            filter.radius = Float(1.5 * scale)
            filter.intensity = Float(amount(.sharpness))
            image = filter.outputImage?.cropped(to: extent) ?? image
        }
        image = Self.vignette(image, extent, look.vignette * strength + amount(.vignette))
        image = Self.grain(image, extent, scale, look.grain * strength + amount(.grain) * 0.2)
        return image.cropped(to: extent)
    }

    private static func vignette(_ image: CIImage, _ extent: CGRect, _ amount: Double) -> CIImage {
        guard amount > 0 else { return image }
        let filter = CIFilter.vignetteEffect()
        filter.inputImage = image
        filter.center = CGPoint(x: extent.midX, y: extent.midY)
        filter.radius = Float(max(extent.width, extent.height) * 0.62)
        filter.intensity = Float(min(amount, 1))
        filter.falloff = 0.6
        return filter.outputImage ?? image
    }

    private static func grain(_ image: CIImage, _ extent: CGRect, _ scale: Double, _ amount: Double) -> CIImage {
        guard amount > 0, let noise = CIFilter.randomGenerator().outputImage else { return image }
        let gray = CIFilter.colorMatrix()
        // De ruisgenerator vult ook alfa willekeurig. Zonder dekkend beeld geeft dat witte spikkels.
        gray.inputImage = noise.transformed(by: .init(scaleX: scale, y: scale)).settingAlphaOne(in: extent)
        let weight = CIVector(x: amount, y: 0, z: 0, w: 0), base = 0.5 - amount / 2
        gray.rVector = weight
        gray.gVector = weight
        gray.bVector = weight
        gray.aVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        gray.biasVector = CIVector(x: base, y: base, z: base, w: 1)
        let blend = CIFilter.overlayBlendMode()
        blend.inputImage = gray.outputImage?.cropped(to: extent)
        blend.backgroundImage = image
        return blend.outputImage ?? image
    }
}
