import AVFoundation
import CoreImage
import Photos

struct CapturedPhoto {
    var processed: Data?
    var raw: Data?
    /// Zoom die nog uitgesneden moet worden, 1 is niets.
    var crop = 1.0
}

enum CameraError: LocalizedError {
    case noCamera, notReady, noPhotoData, libraryDenied, rawFailed, filmFailed

    var errorDescription: String? {
        switch self {
        case .noCamera: "Geen camera gevonden op dit toestel."
        case .notReady: "De camera is nog niet klaar."
        case .noPhotoData: "De foto kon niet worden verwerkt."
        case .rawFailed: "De RAW-opname kon niet worden ontwikkeld. Zet Ruw uit en probeer opnieuw."
        case .filmFailed: "De film kon niet worden opgenomen."
        case .libraryDenied: "Geef Cami in Instellingen toegang om foto's en films toe te voegen."
        }
    }
}

/// Verzamelt de resultaten van een opname, eventueel HEIC en RAW samen.
final class PhotoCapture: NSObject, AVCapturePhotoCaptureDelegate {
    private var result = CapturedPhoto()
    private var firstError: Error?
    private let completion: (Result<CapturedPhoto, Error>) -> Void
    private let onExposed: (() -> Void)?

    init(onExposed: (() -> Void)? = nil, completion: @escaping (Result<CapturedPhoto, Error>) -> Void) {
        self.onExposed = onExposed
        self.completion = completion
    }

    func photoOutput(_ output: AVCapturePhotoOutput,
                     didCapturePhotoFor resolvedSettings: AVCaptureResolvedPhotoSettings) {
        onExposed?()
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        if let error {
            firstError = firstError ?? error
        } else if photo.isRawPhoto {
            result.raw = photo.fileDataRepresentation()
        } else {
            result.processed = photo.fileDataRepresentation()
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        if let error = error ?? firstError {
            completion(.failure(error))
        } else if result.processed == nil {
            completion(.failure(CameraError.noPhotoData))
        } else {
            completion(.success(result))
        }
    }
}

enum PhotoStore {
    private static let context = CIContext(options: [.cacheIntermediates: false])

    /// Past de bewerking toe op volle resolutie en behoudt de opnamegegevens.
    static func render(_ data: Data, recipe: EditRecipe) throws -> Data {
        if recipe.isNeutral { return data }
        guard let source = CIImage(data: data, options: [.applyOrientationProperty: true]) else {
            throw CameraError.noPhotoData
        }
        return try encode(recipe.apply(to: source), like: source,
                          quality: recipe.grain > 0 ? 0.96 : 0.92)
    }

    /// Middelste deel van het beeld, voor zoom die de camera niet zelf kon toepassen.
    static func cropped(_ image: CIImage, by factor: Double) -> CIImage {
        guard factor > 1 else { return image }
        let extent = image.extent
        let area = extent.insetBy(dx: extent.width * (1 - 1 / factor) / 2, dy: extent.height * (1 - 1 / factor) / 2)
            .integral.intersection(extent)
        return image.cropped(to: area).transformed(by: .init(translationX: -area.minX, y: -area.minY))
    }

    static func cropped(_ data: Data, by factor: Double) throws -> Data {
        guard factor > 1 else { return data }
        guard let source = CIImage(data: data, options: [.applyOrientationProperty: true]) else { throw CameraError.noPhotoData }
        return try encode(cropped(source, by: factor), like: source, quality: 0.95)
    }

    /// Schrijft HEIC met de opnamegegevens en kleurruimte van `source`.
    static func encode(_ image: CIImage, like source: CIImage, quality: Double) throws -> Data {
        var properties = source.properties
        properties[kCGImagePropertyOrientation as String] = 1
        if var tiff = properties[kCGImagePropertyTIFFDictionary as String] as? [String: Any] {
            tiff[kCGImagePropertyTIFFOrientation as String] = 1
            properties[kCGImagePropertyTIFFDictionary as String] = tiff
        }
        if var exif = properties[kCGImagePropertyExifDictionary as String] as? [String: Any] {
            // Kloppen niet meer na uitsnijden.
            exif[kCGImagePropertyExifPixelXDimension as String] = nil
            exif[kCGImagePropertyExifPixelYDimension as String] = nil
            properties[kCGImagePropertyExifDictionary as String] = exif
        }
        let image = image.settingProperties(properties)
        let space = source.colorSpace ?? CGColorSpace(name: CGColorSpace.displayP3)!
        let qualityKey = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        // Tien bits per kleur geeft gladde luchten. Lukt dat niet, dan acht.
        if let output = try? context.heif10Representation(of: image, colorSpace: space, options: [qualityKey: quality]) {
            return output
        }
        guard let output = context.heifRepresentation(of: image, format: .RGBA8, colorSpace: space,
                                                      options: [qualityKey: quality]) else {
            throw CameraError.noPhotoData
        }
        return output
    }

    static func authorize() async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw CameraError.libraryDenied }
    }

    static func save(film: URL) async throws {
        try await authorize()
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: film, options: nil)
        }
    }

    static func save(processed: Data, raw: Data?) async throws {
        try await authorize()
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, data: processed, options: nil)
            if let raw {
                request.addResource(with: .alternatePhoto, data: raw, options: nil)
            }
        }
    }
}
