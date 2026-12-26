import AVFoundation
import CoreImage

enum Lens: String, Identifiable, CaseIterable {
    case ultraWide, wide, tele, front

    var id: String { rawValue }

    var label: String {
        switch self {
        case .ultraWide: "Ruim"
        case .wide: "Normaal"
        case .tele: "Tele"
        case .front: "Voor"
        }
    }

    // Losse fysieke lenzen: alleen die leveren Bayer-RAW en volledige handbediening.
    var device: AVCaptureDevice? {
        switch self {
        case .ultraWide: .default(.builtInUltraWideCamera, for: .video, position: .back)
        case .wide: .default(.builtInWideAngleCamera, for: .video, position: .back)
        case .tele: .default(.builtInTelephotoCamera, for: .video, position: .back)
        case .front: .default(.builtInWideAngleCamera, for: .video, position: .front)
        }
    }
}

/// Beheert de camerasessie. Alle sessie- en toesteltoegang loopt via `queue`.
final class CameraEngine: NSObject, @unchecked Sendable {
    /// Wordt aangeroepen op de videoqueue.
    var onFrame: ((CIImage) -> Void)?
    /// Worden aangeroepen op de hoofdthread.
    var onReading: ((CameraReading) -> Void)?
    var onRuntimeError: ((String) -> Void)?

    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "cami.session")
    private let videoQueue = DispatchQueue(label: "cami.video", qos: .userInteractive)
    private let photoOutput = AVCapturePhotoOutput()
    private let videoOutput = AVCaptureVideoDataOutput()
    private var device: AVCaptureDevice?
    private var rotation: AVCaptureDevice.RotationCoordinator?
    private var captures: [Int64: PhotoCapture] = [:]
    private var readingTimer: DispatchSourceTimer?
    private var wantsRunning = false

    override init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(runtimeError),
                                               name: AVCaptureSession.runtimeErrorNotification, object: session)
    }

    @objc private func runtimeError(_ note: Notification) {
        let error = note.userInfo?[AVCaptureSessionErrorKey] as? AVError
        queue.async {
            if error?.code == .mediaServicesWereReset, self.wantsRunning {
                self.session.startRunning()
            } else {
                let message = error?.localizedDescription ?? "De camera is gestopt."
                DispatchQueue.main.async { self.onRuntimeError?(message) }
            }
        }
    }

    func start() {
        queue.async {
            self.wantsRunning = true
            guard self.device != nil else { return }
            if !self.session.isRunning { self.session.startRunning() }
            self.startReadings()
        }
    }

    func stop() {
        queue.async {
            self.wantsRunning = false
            self.readingTimer?.cancel()
            self.readingTimer = nil
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    func select(_ lens: Lens) async throws -> LensCapabilities {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                continuation.resume(with: Result { try self.configure(lens) })
            }
        }
    }

    private func configure(_ lens: Lens) throws -> LensCapabilities {
        guard let device = lens.device else { throw CameraError.noCamera }
        let input = try AVCaptureDeviceInput(device: device)

        try attach(input)
        self.device = device
        rotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil)
        // Pas na het vastleggen kloppen het actieve formaat, de bereiken en de RAW-formaten.
        resetToAuto(device)
        return capabilities(of: device)
    }

    private func attach(_ input: AVCaptureDeviceInput) throws {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .photo

        let previous = session.inputs
        previous.forEach(session.removeInput)
        guard session.canAddInput(input) else {
            previous.filter(session.canAddInput).forEach(session.addInput)
            configureConnection()
            throw CameraError.notReady
        }
        session.addInput(input)

        if !session.outputs.contains(photoOutput) {
            videoOutput.alwaysDiscardsLateVideoFrames = true
            videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            videoOutput.setSampleBufferDelegate(self, queue: videoQueue)
            guard session.canAddOutput(photoOutput), session.canAddOutput(videoOutput) else {
                throw CameraError.notReady
            }
            session.addOutput(photoOutput)
            session.addOutput(videoOutput)
        }
        configureConnection()
    }

    private func configureConnection() {
        guard let connection = videoOutput.connection(with: .video) else { return }
        if connection.isVideoRotationAngleSupported(90) { connection.videoRotationAngle = 90 }
        if connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = (session.inputs.first as? AVCaptureDeviceInput)?.device.position == .front
        }
    }

    private func capabilities(of device: AVCaptureDevice) -> LensCapabilities {
        var scales: [CameraControl: ControlScale] = [:]
        let low = max(Double(device.minExposureTargetBias), -3)
        let high = min(Double(device.maxExposureTargetBias), 3)
        if low < high { scales[.bias] = ControlScale(range: low...high) }
        if device.isExposureModeSupported(.custom) {
            let format = device.activeFormat
            scales[.iso] = ControlScale(range: Double(format.minISO)...Double(format.maxISO), logarithmic: true)
            scales[.shutter] = ControlScale(
                range: format.minExposureDuration.seconds...min(format.maxExposureDuration.seconds, 1),
                logarithmic: true)
        }
        if device.isLockingFocusWithCustomLensPositionSupported {
            scales[.focus] = ControlScale(range: 0...1)
        }
        if device.isLockingWhiteBalanceWithCustomDeviceGainsSupported {
            scales[.whiteBalance] = ControlScale(range: 2500...9000)
        }
        return LensCapabilities(scales: scales,
                                supportsRAW: !photoOutput.availableRawPhotoPixelFormatTypes.isEmpty,
                                supportsFlash: device.hasFlash)
    }

    // MARK: Instellingen

    private func withDevice(_ change: @escaping (AVCaptureDevice) -> Void) {
        queue.async {
            guard let device = self.device, (try? device.lockForConfiguration()) != nil else { return }
            change(device)
            device.unlockForConfiguration()
        }
    }

    private func resetToAuto(_ device: AVCaptureDevice) {
        guard (try? device.lockForConfiguration()) != nil else { return }
        CameraControl.allCases.forEach { Self.setAuto($0, on: device) }
        device.unlockForConfiguration()
    }

    private static func setAuto(_ control: CameraControl, on device: AVCaptureDevice) {
        switch control {
        case .bias:
            device.setExposureTargetBias(0)
        case .iso, .shutter:
            if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
        case .focus:
            if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
        case .whiteBalance:
            if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                device.whiteBalanceMode = .continuousAutoWhiteBalance
            }
        }
    }

    func setAuto(_ control: CameraControl) {
        withDevice { Self.setAuto(control, on: $0) }
    }

    func setBias(_ value: Double) {
        withDevice {
            let bias = min(max(Float(value), $0.minExposureTargetBias), $0.maxExposureTargetBias)
            $0.setExposureTargetBias(bias)
        }
    }

    func setExposure(iso: Double, seconds: Double) {
        withDevice {
            guard $0.isExposureModeSupported(.custom) else { return }
            let format = $0.activeFormat
            let wanted = CMTime(seconds: seconds, preferredTimescale: 1_000_000_000)
            let duration = CMTimeClampToRange(wanted, range: CMTimeRange(start: format.minExposureDuration,
                                                                         end: format.maxExposureDuration))
            $0.setExposureModeCustom(duration: duration, iso: min(max(Float(iso), format.minISO), format.maxISO))
        }
    }

    func setFocus(_ position: Double) {
        withDevice {
            guard $0.isLockingFocusWithCustomLensPositionSupported else { return }
            $0.setFocusModeLocked(lensPosition: Float(min(max(position, 0), 1)))
        }
    }

    func setWhiteBalance(kelvin: Double) {
        withDevice {
            guard $0.isLockingWhiteBalanceWithCustomDeviceGainsSupported else { return }
            var gains = $0.deviceWhiteBalanceGains(for: .init(temperature: Float(kelvin), tint: 0))
            let limit = $0.maxWhiteBalanceGain
            gains.redGain = min(max(gains.redGain, 1), limit)
            gains.greenGain = min(max(gains.greenGain, 1), limit)
            gains.blueGain = min(max(gains.blueGain, 1), limit)
            $0.setWhiteBalanceModeLocked(with: gains)
        }
    }

    func aim(at point: CGPoint, adjustExposure: Bool) {
        withDevice {
            if $0.isFocusPointOfInterestSupported { $0.focusPointOfInterest = point }
            Self.setAuto(.focus, on: $0)
            if adjustExposure {
                if $0.isExposurePointOfInterestSupported { $0.exposurePointOfInterest = point }
                Self.setAuto(.iso, on: $0)
            }
        }
    }

    private func startReadings() {
        guard readingTimer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 0.25)
        timer.setEventHandler { [weak self] in
            guard let self, let device = self.device else { return }
            var reading = CameraReading()
            reading.values[.bias] = Double(device.exposureTargetBias)
            reading.values[.iso] = Double(device.iso)
            reading.values[.shutter] = device.exposureDuration.seconds
            reading.values[.focus] = Double(device.lensPosition)
            let gains = device.deviceWhiteBalanceGains
            let limit = device.maxWhiteBalanceGain
            // Buiten dit bereik gooit AVFoundation een exception.
            if [gains.redGain, gains.greenGain, gains.blueGain].allSatisfy({ $0 >= 1 && $0 <= limit }) {
                reading.values[.whiteBalance] = Double(device.temperatureAndTintValues(for: gains).temperature)
            }
            DispatchQueue.main.async { self.onReading?(reading) }
        }
        readingTimer = timer
        timer.resume()
    }

    // MARK: Foto

    /// Reeks korte opnames voor de stabiele stand. Samen vangen ze evenveel licht als één gewone.
    func captureBurst(count: Int) async throws -> [Data] {
        // Korter dan 1/250 heeft voor bewegingsonscherpte geen zin meer.
        let locked = await lockAutomatics { max($0 / Double(count), 1.0 / 250) }
        defer { restore(locked) }
        var shots: [Data] = []
        for _ in 0..<count {
            if let data = try await capture(raw: false, flash: false, fast: true).processed { shots.append(data) }
        }
        return shots
    }

    /// Lange belichting: zo veel mogelijk opnames achter elkaar gedurende `seconds`.
    /// Uit de hand blijft elke opname kort genoeg om scherp te zijn.
    func captureLong(seconds: Double, handheld: Bool, onProgress: @escaping (Double) -> Void) async throws -> [Data] {
        let locked = await lockAutomatics { handheld ? min($0, 1.0 / 15) : $0 }
        defer { restore(locked) }
        let clock = ContinuousClock(), start = clock.now
        var shots: [Data] = []
        while true {
            let elapsed = (clock.now - start) / .seconds(1)
            if elapsed >= seconds || shots.count >= Self.maxLongShots || Task.isCancelled { break }
            onProgress(seconds - elapsed)
            if let data = try await capture(raw: false, flash: false, fast: true).processed { shots.append(data) }
        }
        return shots
    }

    private static let maxLongShots = 60

    private struct Automatics {
        var exposure = false, whiteBalance = false, focus = false
    }

    /// Zet automatische belichting, kleur en scherpte vast, zodat alle opnames bij elkaar passen.
    /// Handmatige instellingen blijven zoals ze zijn.
    private func lockAutomatics(duration target: @escaping (Double) -> Double) async -> Automatics {
        await withCheckedContinuation { continuation in
            queue.async {
                var locked = Automatics()
                guard let device = self.device, (try? device.lockForConfiguration()) != nil else {
                    continuation.resume(returning: locked)
                    return
                }
                if device.whiteBalanceMode == .continuousAutoWhiteBalance, device.isWhiteBalanceModeSupported(.locked) {
                    device.whiteBalanceMode = .locked
                    locked.whiteBalance = true
                }
                if device.focusMode == .continuousAutoFocus, device.isFocusModeSupported(.locked) {
                    device.focusMode = .locked
                    locked.focus = true
                }
                guard device.exposureMode == .continuousAutoExposure, device.isExposureModeSupported(.custom) else {
                    device.unlockForConfiguration()
                    continuation.resume(returning: locked)
                    return
                }
                locked.exposure = true
                let format = device.activeFormat, seconds = device.exposureDuration.seconds
                // De ISO vangt de kortere tijd op, tot het maximum van de sensor.
                let factor = min(max(seconds / target(seconds), 1), max(1, Double(format.maxISO / device.iso)))
                let duration = CMTimeClampToRange(CMTime(seconds: seconds / factor, preferredTimescale: 1_000_000_000),
                                                  range: CMTimeRange(start: format.minExposureDuration,
                                                                     end: format.maxExposureDuration))
                let iso = min(max(device.iso * Float(factor), format.minISO), format.maxISO)
                device.setExposureModeCustom(duration: duration, iso: iso) { _ in continuation.resume(returning: locked) }
                device.unlockForConfiguration()
            }
        }
    }

    private func restore(_ locked: Automatics) {
        if locked.exposure { setAuto(.iso) }
        if locked.whiteBalance { setAuto(.whiteBalance) }
        if locked.focus { setAuto(.focus) }
    }

    func capture(raw: Bool, flash: Bool, fast: Bool = false) async throws -> CapturedPhoto {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                guard self.session.isRunning,
                      let connection = self.photoOutput.connection(with: .video), connection.isActive else {
                    continuation.resume(throwing: CameraError.notReady)
                    return
                }
                if let angle = self.rotation?.videoRotationAngleForHorizonLevelCapture,
                   connection.isVideoRotationAngleSupported(angle) {
                    connection.videoRotationAngle = angle
                }

                let codec: AVVideoCodecType = self.photoOutput.availablePhotoCodecTypes.contains(.hevc) ? .hevc : .jpeg
                let format: [String: Any] = [AVVideoCodecKey: codec]
                let settings: AVCapturePhotoSettings
                if raw, let rawType = self.photoOutput.availableRawPhotoPixelFormatTypes.first {
                    settings = AVCapturePhotoSettings(rawPixelFormatType: rawType, processedFormat: format)
                    // Verplicht bij Bayer-RAW.
                    settings.photoQualityPrioritization = .speed
                } else {
                    settings = AVCapturePhotoSettings(format: format)
                    if fast { settings.photoQualityPrioritization = .speed }
                }
                if flash, self.photoOutput.supportedFlashModes.contains(.on) { settings.flashMode = .on }

                let id = settings.uniqueID
                let capture = PhotoCapture { result in
                    self.queue.async { self.captures[id] = nil }
                    continuation.resume(with: result)
                }
                self.captures[id] = capture
                self.photoOutput.capturePhoto(with: settings, delegate: capture)
            }
        }
    }
}

extension CameraEngine: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        onFrame?(CIImage(cvPixelBuffer: buffer))
    }
}
