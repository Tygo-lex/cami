import Accelerate
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

/// Filmkorrel: fijne en iets grovere korrels door elkaar, bijna zonder kleur.
/// Sterkst in de middentonen, zacht in wit en zwart, net als op film.
enum FilmGrain {
    /// Beeldpunten per zijde van de tegel. De randen sluiten op elkaar aan.
    private static let side = 1024
    /// Zoveel standaardafwijkingen past in de helft van het 8-bits bereik.
    private static let span = 3.5

    /// `amount` is de spreiding van de korrel. `scale` is de korrelgrootte, `seed` verschuift het patroon.
    static func apply(to image: CIImage, extent: CGRect, scale: Double, amount: Double, seed: Int = 0) -> CIImage {
        guard amount > 0, let tile else { return image }
        let shift = CGAffineTransform(translationX: Double((seed &* 397) % side), y: Double((seed &* 251) % side))
        let affine = CIFilter.affineTile()
        affine.inputImage = tile
        affine.transform = shift.concatenating(.init(scaleX: scale, y: scale))

        let level = CIFilter.colorMatrix()
        level.inputImage = affine.outputImage?.cropped(to: extent)
        // Vergroten middelt naburige korrels en kost een vijfde van de sterkte.
        let gain = scale > 1.02 ? 1.25 : 1
        let weight = amount * gain * span * 2, base = 0.5 - weight / 2
        level.rVector = CIVector(x: weight, y: 0, z: 0, w: 0)
        level.gVector = CIVector(x: 0, y: weight, z: 0, w: 0)
        level.bVector = CIVector(x: 0, y: 0, z: weight, w: 0)
        level.aVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        level.biasVector = CIVector(x: base, y: base, z: base, w: 1)

        let blend = CIFilter.overlayBlendMode()
        blend.inputImage = level.outputImage
        blend.backgroundImage = image
        return blend.outputImage?.cropped(to: extent) ?? image
    }

    /// Eén keer berekend, daarna hergebruikt door zoeker, editor en opslag.
    private static let tile: CIImage? = {
        var random = Random(state: 0x9E37_79B9_7F4A_7C15)
        let shared = layer(&random)
        let tints = (0..<3).map { _ in layer(&random) }
        var pixels = [UInt8](repeating: 255, count: side * side * 4)
        pixels.withUnsafeMutableBufferPointer { out in
            for channel in 0..<3 {
                tints[channel].withUnsafeBufferPointer { tint in
                    shared.withUnsafeBufferPointer { gray in
                        for i in 0..<side * side {
                            let value = 0.5 + (0.98 * gray[i] + 0.2 * tint[i]) / Float(2 * span)
                            out[i * 4 + channel] = UInt8(min(max(value, 0), 1) * 255 + 0.5)
                        }
                    }
                }
            }
        }
        // Zonder kleurruimte: de waarden zijn een patroon, geen kleur.
        return CIImage(bitmapData: Data(pixels), bytesPerRow: side * 4, size: CGSize(width: side, height: side),
                       format: .RGBA8, colorSpace: nil)
    }()

    private static func layer(_ random: inout Random) -> [Float] {
        let fine = soft(random.normals(side * side), sigma: 0.5), coarse = soft(random.normals(side * side), sigma: 1)
        return vDSP.add(multiplication: (fine, 0.88), multiplication: (coarse, 0.47))
    }

    /// Vervaagt met doorlopende randen en herstelt daarna de spreiding naar 1.
    private static func soft(_ input: [Float], sigma: Double) -> [Float] {
        let raw = (-3...3).map { exp(-Double($0 * $0) / (2 * sigma * sigma)) }
        let kernel = raw.map { Float($0 / raw.reduce(0, +)) }
        // Elke richting verkleint de spreiding met de wortel uit de som van de kwadraten.
        let gain = 1 / kernel.reduce(0) { $0 + $1 * $1 }
        /// Telt verschoven kopieën op. Het patroon loopt aan het eind door naar het begin.
        func pass(_ source: [Float], step: Int) -> [Float] {
            let margin = 3 * step
            let padded = Array(source.suffix(margin)) + source + Array(source.prefix(margin))
            var output = [Float](repeating: 0, count: source.count)
            for k in 0..<7 {
                let start = k * step
                output = vDSP.add(multiplication: (padded[start..<start + source.count], kernel[k]), output)
            }
            return output
        }
        return vDSP.multiply(gain, pass(pass(input, step: 1), step: side))
    }

    /// Vast begin, zodat dezelfde foto altijd dezelfde korrel krijgt.
    private struct Random {
        var state: UInt64

        mutating func unit() -> Float {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return (Float(state >> 40) + 1) / 16_777_216
        }

        mutating func normals(_ count: Int) -> [Float] {
            var values = [Float]()
            values.reserveCapacity(count + 1)
            while values.count < count {
                let radius = (-2 * log(unit())).squareRoot(), angle = 2 * Float.pi * unit()
                values.append(radius * cos(angle))
                values.append(radius * sin(angle))
            }
            return Array(values.prefix(count))
        }
    }

    /// Rekent de tegel vast uit, zodat de zoeker niet hapert bij de eerste stijl met korrel.
    static func prepare() { _ = tile }
}
