import AVFoundation
import CoreImage

struct FilmFormat: Codable, Equatable {
    var is4K = false
    var fps = 24

    var preset: AVCaptureSession.Preset { is4K ? .hd4K3840x2160 : .hd1920x1080 }

    /// Korrel is fijn detail. Met een gewone videobitrate poetst de compressie die weg.
    static func bitRate(size: CGSize, fps: Int) -> Int {
        let pixels = size.width * size.height
        return Int(pixels * Double(fps) * (pixels > 4_000_000 ? 0.45 : 0.6))
    }
}

/// Waarde die de hoofdthread zet en de videoqueue leest.
final class Shared<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value

    init(_ value: Value) { stored = value }

    var value: Value {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}

/// Schrijft beelden met stijl en korrel naar een videobestand. Gebruik altijd dezelfde queue.
final class FilmRecorder: @unchecked Sendable {
    struct Setup {
        var size: CGSize
        var fps: Int
        /// Hoek waarmee knoppen rechtop blijven. Zo komt een liggend gefilmde video ook liggend binnen.
        var upright = 0.0
        /// De zoeker voorop is een spiegel, de film niet.
        var isMirrored = false
        /// Instellingen voor het geluid, nil is zonder geluid.
        var sound: [String: Any]?
    }

    let url: URL
    private(set) var frames = 0
    private let setup: Setup
    private let writer: AVAssetWriter
    private let video: AVAssetWriterInput
    private let audio: AVAssetWriterInput?
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private var start = CMTime.invalid
    private var last = CMTime.invalid

    private static let context = CIContext(options: [.cacheIntermediates: false])
    /// Rec. 709 zoals iOS video afspeelt. Met `itur_709` wordt de film lichter dan de zoeker.
    private static let space: CGColorSpace = {
        let tags = [
            kCVImageBufferColorPrimariesKey as String: kCVImageBufferColorPrimaries_ITU_R_709_2 as String,
            kCVImageBufferTransferFunctionKey as String: kCVImageBufferTransferFunction_ITU_R_709_2 as String,
            kCVImageBufferYCbCrMatrixKey as String: kCVImageBufferYCbCrMatrix_ITU_R_709_2 as String,
        ]
        return CVImageBufferCreateColorSpaceFromAttachments(tags as CFDictionary)?.takeRetainedValue()
            ?? CGColorSpace(name: CGColorSpace.itur_709)!
    }()

    var hasFailed: Bool { writer.status == .failed }

    init(_ setup: Setup) throws {
        self.setup = setup
        url = Self.folder.appending(path: "\(UUID().uuidString).mov")
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        writer = try AVAssetWriter(outputURL: url, fileType: .mov)

        #if targetEnvironment(simulator)
        let codec = AVVideoCodecType.h264
        #else
        let codec = AVVideoCodecType.hevc
        #endif
        video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: codec,
            AVVideoWidthKey: Int(setup.size.width),
            AVVideoHeightKey: Int(setup.size.height),
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: FilmFormat.bitRate(size: setup.size, fps: setup.fps),
                AVVideoExpectedSourceFrameRateKey: setup.fps,
            ],
        ])
        video.expectsMediaDataInRealTime = true
        video.transform = Self.transform(upright: setup.upright, isMirrored: setup.isMirrored)
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(setup.size.width),
            kCVPixelBufferHeightKey as String: Int(setup.size.height),
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ])
        audio = setup.sound.map { AVAssetWriterInput(mediaType: .audio, outputSettings: $0) }
        audio?.expectsMediaDataInRealTime = true

        guard writer.canAdd(video) else { throw CameraError.filmFailed }
        writer.add(video)
        if let audio, writer.canAdd(audio) { writer.add(audio) }
        guard writer.startWriting() else { throw writer.error ?? CameraError.filmFailed }
    }

    /// Draait bij het afspelen wat in de zoeker rechtop stond ook echt rechtop.
    static func transform(upright: Double, isMirrored: Bool) -> CGAffineTransform {
        CGAffineTransform(rotationAngle: (isMirrored ? upright : -upright) * .pi / 180)
    }

    func append(_ image: CIImage, at time: CMTime, recipe: EditRecipe) {
        guard writer.status == .writing, !last.isValid || time > last,
              video.isReadyForMoreMediaData, let pool = adaptor.pixelBufferPool else { return }
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        guard let buffer else { return }

        // Elk beeldje krijgt een eigen korrelpatroon, zoals op echte film.
        var frame = recipe.apply(to: image, seed: frames)
        if setup.isMirrored { frame = frame.transformed(by: .init(scaleX: -1, y: 1)) }
        frame = frame.transformed(by: .init(translationX: -frame.extent.minX, y: -frame.extent.minY))
        Self.context.render(frame, to: buffer, bounds: CGRect(origin: .zero, size: setup.size), colorSpace: Self.space)

        if !start.isValid {
            writer.startSession(atSourceTime: time)
            start = time
        }
        if adaptor.append(buffer, withPresentationTime: time) {
            last = time
            frames += 1
        }
    }

    func append(sound: CMSampleBuffer) {
        guard let audio, writer.status == .writing, start.isValid, audio.isReadyForMoreMediaData,
              CMSampleBufferGetPresentationTimeStamp(sound) >= start else { return }
        audio.append(sound)
    }

    func finish(_ completion: @escaping (Result<URL, Error>) -> Void) {
        guard frames > 0, writer.status == .writing else {
            let error = writer.error ?? CameraError.filmFailed
            if writer.status == .writing { writer.cancelWriting() }
            completion(.failure(error))
            return
        }
        video.markAsFinished()
        audio?.markAsFinished()
        writer.endSession(atSourceTime: last + CMTime(value: 1, timescale: CMTimeScale(setup.fps)))
        writer.finishWriting { [self] in
            completion(writer.status == .completed ? .success(url) : .failure(writer.error ?? CameraError.filmFailed))
        }
    }

    // MARK: Bestanden

    private static var folder: URL { FileManager.default.temporaryDirectory.appending(path: "Films", directoryHint: .isDirectory) }

    /// Ruimt eerdere films op. Die staan dan al in de fotobibliotheek.
    static func clean(except keep: URL? = nil) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.lastPathComponent != keep?.lastPathComponent {
            try? FileManager.default.removeItem(at: file)
        }
    }
}
