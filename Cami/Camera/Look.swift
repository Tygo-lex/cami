import CoreImage
import CoreImage.CIFilterBuiltins

/// Een kleurstijl. Zoeker en foto gebruiken dezelfde bewerking.
struct Look: Identifiable, Equatable {
    let id: String
    let name: String
    var saturation: Float = 1
    var contrast: Float = 1
    /// Hoeveel het zwart wordt opgetild.
    var fade: CGFloat = 0
    /// Kleine verschuiving van rood, groen en blauw.
    var tint: (r: CGFloat, g: CGFloat, b: CGFloat) = (0, 0, 0)
    var grain: CGFloat = 0
    var vignette: Float = 0

    static func == (a: Look, b: Look) -> Bool { a.id == b.id }

    static let pure = Look(id: "puur", name: "Puur")

    static let all: [Look] = [
        pure,
        Look(id: "klei", name: "Klei", saturation: 0.85, contrast: 1.04, fade: 0.05,
             tint: (0.035, 0.005, -0.03), grain: 0.05, vignette: 0.25),
        Look(id: "polder", name: "Polder", saturation: 0.9, contrast: 1.02, fade: 0.03,
             tint: (-0.02, 0.02, -0.005), grain: 0.03),
        Look(id: "mist", name: "Mist", saturation: 0.6, contrast: 0.92, fade: 0.1,
             tint: (-0.01, 0.005, 0.025), grain: 0.02),
        Look(id: "kermis", name: "Kermis", saturation: 1.35, contrast: 1.08,
             tint: (0.02, -0.01, 0.015), vignette: 0.2),
        Look(id: "grafiet", name: "Grafiet", saturation: 0, contrast: 1.12, fade: 0.02,
             grain: 0.1, vignette: 0.35),
    ]

    func apply(to source: CIImage) -> CIImage {
        guard self != .pure, !source.extent.isInfinite, !source.extent.isEmpty else { return source }
        let extent = source.extent

        let color = CIFilter.colorControls()
        color.inputImage = source
        color.saturation = saturation
        color.contrast = contrast
        color.brightness = 0
        var image = color.outputImage ?? source

        let matrix = CIFilter.colorMatrix()
        matrix.inputImage = image
        matrix.biasVector = CIVector(x: tint.r, y: tint.g, z: tint.b, w: 0)
        image = matrix.outputImage ?? image

        if fade > 0 {
            let curve = CIFilter.toneCurve()
            curve.inputImage = image
            curve.point0 = CGPoint(x: 0, y: fade)
            curve.point1 = CGPoint(x: 0.25, y: 0.25 + fade * 0.5)
            curve.point2 = CGPoint(x: 0.5, y: 0.5)
            curve.point3 = CGPoint(x: 0.75, y: 0.75)
            curve.point4 = CGPoint(x: 1, y: 1 - fade * 0.3)
            image = curve.outputImage ?? image
        }

        if vignette > 0 {
            let effect = CIFilter.vignetteEffect()
            effect.inputImage = image
            effect.center = CGPoint(x: extent.midX, y: extent.midY)
            effect.radius = Float(max(extent.width, extent.height) * 0.62)
            effect.intensity = vignette
            effect.falloff = 0.6
            image = effect.outputImage ?? image
        }

        if grain > 0, let noise = CIFilter.randomGenerator().outputImage {
            // Schaalt mee met het beeld, zodat korrel in zoeker en foto gelijk oogt.
            let scale = max(1, min(extent.width, extent.height) / 1000)
            let gray = CIFilter.colorMatrix()
            gray.inputImage = noise.transformed(by: .init(scaleX: scale, y: scale))
            let weight = CIVector(x: grain, y: 0, z: 0, w: 0)
            gray.rVector = weight
            gray.gVector = weight
            gray.bVector = weight
            gray.aVector = CIVector(x: 0, y: 0, z: 0, w: 0)
            gray.biasVector = CIVector(x: 0.5 - grain / 2, y: 0.5 - grain / 2, z: 0.5 - grain / 2, w: 1)
            let blend = CIFilter.overlayBlendMode()
            blend.inputImage = gray.outputImage?.cropped(to: extent)
            blend.backgroundImage = image
            image = blend.outputImage ?? image
        }
        return image.cropped(to: extent)
    }
}
