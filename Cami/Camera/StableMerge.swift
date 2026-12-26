import CoreImage
import CoreImage.CIFilterBuiltins
import Vision

/// Voegt een reeks korte opnames samen tot één foto met minder bewegingsonscherpte en ruis.
enum StableMerge {
    struct Output {
        let data: Data
        /// Aantal opnames dat goed genoeg uit te lijnen was.
        let used: Int
    }

    private static let context = CIContext(options: [.cacheIntermediates: false])
    private static let analysisSize = 1024.0

    static func merge(_ shots: [Data]) throws -> Output {
        guard let first = shots.first else { throw CameraError.noPhotoData }
        guard shots.count > 1 else { return Output(data: first, used: 1) }
        let images = try shots.map { data in
            guard let image = CIImage(data: data, options: [.applyOrientationProperty: true]) else {
                throw CameraError.noPhotoData
            }
            return image
        }
        let (image, reference, used) = merge(images)
        if used == 1 { return Output(data: shots[reference], used: 1) }
        return Output(data: try PhotoStore.encode(image, like: images[reference], quality: 0.95), used: used)
    }

    /// De scherpste opname is de basis, de rest wordt daarop uitgelijnd.
    static func merge(_ images: [CIImage]) -> (image: CIImage, reference: Int, used: Int) {
        let small = images.map(analysisImage)
        let sharpness = small.map { $0.map(detail) ?? 0 }
        let index = sharpness.indices.max { sharpness[$0] < sharpness[$1] } ?? 0
        let reference = images[index]
        guard let smallReference = small[index] else { return (reference, index, 1) }

        var result = reference
        var used = 1
        for i in images.indices where i != index {
            guard images[i].extent.size == reference.extent.size, let floating = small[i],
                  let corners = align(floating, to: smallReference) else { continue }
            let aligned = warp(images[i], corners).composited(over: reference).cropped(to: reference.extent)
            used += 1
            let mix = CIFilter.mix()
            mix.inputImage = withoutGhosts(aligned, reference)
            mix.backgroundImage = result
            mix.amount = 1 / Float(used)
            result = mix.outputImage?.cropped(to: reference.extent) ?? result
        }
        return (result, index, used)
    }

    // MARK: Lange belichting

    /// Middelt alle opnames. Wat stilstaat blijft scherp, wat beweegt vervaagt zoals bij één lange belichting.
    static func longExposure(_ shots: [Data], aligned: Bool) throws -> Output {
        guard let first = shots.first else { throw CameraError.noPhotoData }
        guard shots.count > 1 else { return Output(data: first, used: 1) }
        let images = shots.compactMap { CIImage(data: $0, options: [.applyOrientationProperty: true]) }
        guard !images.isEmpty else { throw CameraError.noPhotoData }
        let (image, reference, used) = longExposure(images, aligned: aligned)
        return Output(data: try PhotoStore.encode(image, like: images[reference], quality: 0.95), used: used)
    }

    static func longExposure(_ images: [CIImage], aligned: Bool) -> (image: CIImage, reference: Int, used: Int) {
        let index = aligned ? steadiest(of: images) : 0
        let reference = images[index], extent = reference.extent
        let small = aligned ? analysisImage(reference) : nil
        // Tussenstand op volle resolutie, zodat nooit meer dan één opname tegelijk uitgepakt is.
        guard let sum = CIImageAccumulator(extent: extent, format: .RGBAh, colorSpace: linear) else {
            return (reference, index, 1)
        }
        sum.setImage(reference)
        var used = 1
        for i in images.indices where i != index && images[i].extent.size == extent.size {
            autoreleasepool {
                var frame = images[i]
                if aligned {
                    guard let small, let floating = analysisImage(frame),
                          let corners = align(floating, to: small) else { return }
                    frame = warp(frame, corners).composited(over: reference).cropped(to: extent)
                }
                used += 1
                let mix = CIFilter.mix()
                mix.inputImage = frame
                mix.backgroundImage = sum.image()
                mix.amount = 1 / Float(used)
                if let next = mix.outputImage { sum.setImage(next.cropped(to: extent)) }
            }
        }
        return (sum.image(), index, used)
    }

    private static let linear = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!

    /// Scherpste opname uit het midden van de reeks: daar is de verschuiving naar begin en eind het kleinst.
    private static func steadiest(of images: [CIImage]) -> Int {
        let third = images.count / 3
        let middle = third..<max(third + 1, images.count - third)
        return middle.map { ($0, analysisImage(images[$0]).map(detail) ?? 0) }.max { $0.1 < $1.1 }?.0 ?? 0
    }

    // MARK: Uitlijnen

    /// Hoekpunten (0...1) waar het beeld naartoe moet: linksonder, rechtsonder, linksboven, rechtsboven.
    private static func align(_ floating: CGImage, to reference: CGImage) -> [CGPoint]? {
        let request = VNHomographicImageRegistrationRequest(targetedCGImage: floating)
        try? VNImageRequestHandler(cgImage: reference).perform([request])
        guard let matrix = request.results?.first?.warpTransform else { return nil }

        let width = Float(floating.width), height = Float(floating.height)
        let unit: [CGPoint] = [.init(x: 0, y: 0), .init(x: 1, y: 0), .init(x: 0, y: 1), .init(x: 1, y: 1)]
        var corners: [CGPoint] = []
        for point in unit {
            let p = matrix * SIMD3<Float>(Float(point.x) * width, Float(point.y) * height, 1)
            guard p.z.isFinite, abs(p.z) > 1e-6 else { return nil }
            let mapped = CGPoint(x: Double(p.x / p.z / width), y: Double(p.y / p.z / height))
            // Een hand trilt enkele procenten. Een grotere sprong is een mislukte uitlijning.
            guard abs(mapped.x - point.x) < 0.12, abs(mapped.y - point.y) < 0.12 else { return nil }
            corners.append(mapped)
        }

        // Alleen gebruiken als het beeld er aantoonbaar beter door past.
        let a = CIImage(cgImage: reference), b = CIImage(cgImage: floating)
        let before = difference(a, b), after = difference(a, warp(b, corners))
        return after <= before * 1.02 ? corners : nil
    }

    private static func warp(_ image: CIImage, _ corners: [CGPoint]) -> CIImage {
        let e = image.extent
        let p = corners.map { CGPoint(x: e.minX + $0.x * e.width, y: e.minY + $0.y * e.height) }
        let filter = CIFilter.perspectiveTransform()
        filter.inputImage = image
        filter.bottomLeft = p[0]
        filter.bottomRight = p[1]
        filter.topLeft = p[2]
        filter.topRight = p[3]
        return filter.outputImage ?? image
    }

    /// Waar een opname sterk afwijkt, bewoog er iets. Daar blijft de basis staan.
    private static func withoutGhosts(_ image: CIImage, _ reference: CIImage) -> CIImage {
        let difference = CIFilter.differenceBlendMode()
        // Eerst elk beeld vervagen, dan pas vergelijken: zo valt ruis weg en blijft alleen echte beweging over.
        difference.inputImage = softened(image)
        difference.backgroundImage = softened(reference)
        let gain = CIFilter.colorMatrix()
        gain.inputImage = difference.outputImage
        let weight = CIVector(x: 6, y: 6, z: 6, w: 0)
        gain.rVector = weight
        gain.gVector = weight
        gain.bVector = weight
        gain.aVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        gain.biasVector = CIVector(x: -0.6, y: -0.6, z: -0.6, w: 1)
        let clamp = CIFilter.colorClamp()
        clamp.inputImage = gain.outputImage
        let blend = CIFilter.blendWithMask()
        blend.inputImage = reference
        blend.backgroundImage = image
        blend.maskImage = clamp.outputImage?.cropped(to: reference.extent)
        return blend.outputImage ?? reference
    }

    private static func softened(_ image: CIImage) -> CIImage {
        let blur = CIFilter.gaussianBlur()
        blur.inputImage = image.clampedToExtent()
        blur.radius = Float(max(4, min(image.extent.width, image.extent.height) / 250))
        return blur.outputImage?.cropped(to: image.extent) ?? image
    }

    // MARK: Meten

    private static func analysisImage(_ image: CIImage) -> CGImage? {
        let scale = min(1, analysisSize / max(image.extent.width, image.extent.height))
        let scaled = image.transformed(by: .init(translationX: -image.extent.minX, y: -image.extent.minY))
            .transformed(by: .init(scaleX: scale, y: scale))
        let rect = CGRect(x: 0, y: 0, width: scaled.extent.width.rounded(.down), height: scaled.extent.height.rounded(.down))
        return context.createCGImage(scaled, from: rect)
    }

    /// Gemiddeld verschil (0...1) in het midden van twee beelden.
    static func difference(_ a: CIImage, _ b: CIImage) -> Double {
        let filter = CIFilter.differenceBlendMode()
        filter.inputImage = b
        filter.backgroundImage = a
        return average(filter.outputImage, a.extent.insetBy(dx: a.extent.width * 0.14, dy: a.extent.height * 0.14))
    }

    private static func detail(_ image: CGImage) -> Double {
        let source = CIImage(cgImage: image)
        let edges = CIFilter.edges()
        edges.inputImage = source.clampedToExtent()
        edges.intensity = 1
        return average(edges.outputImage, source.extent)
    }

    private static func average(_ image: CIImage?, _ rect: CGRect) -> Double {
        let filter = CIFilter.areaAverage()
        filter.inputImage = image
        filter.extent = rect
        guard let output = filter.outputImage else { return .infinity }
        var pixel = [Float](repeating: 0, count: 4)
        context.render(output, toBitmap: &pixel, rowBytes: 16, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                       format: .RGBAf, colorSpace: nil)
        return Double(pixel[0] + pixel[1] + pixel[2]) / 3
    }
}
