import AVFoundation
import Observation
import UIKit

enum ShootingMode: String, CaseIterable, Identifiable {
    case photo = "Foto", long = "Lang"
    var id: String { rawValue }
}

/// Bepaalt wanneer het donker genoeg is om meerdere opnames samen te voegen.
enum NightMode {
    /// Sluitertijd maal ISO: hoe hoger, hoe minder licht. 1/30 bij ISO 800 is ongeveer 27.
    static func isDark(iso: Double, seconds: Double, wasDark: Bool) -> Bool {
        // Twee grenzen, zodat de stand niet heen en weer springt.
        iso * seconds > (wasDark ? 18 : 27)
    }

    static func shots(iso: Double, seconds: Double) -> Int { iso * seconds > 80 ? 8 : 4 }
}

@MainActor
@Observable
final class CameraModel {
    enum Status: Equatable {
        case starting, ready, denied, failed(String)
    }

    private(set) var status = Status.starting
    private(set) var lenses: [Lens] = []
    private(set) var lens = Lens.wide
    private(set) var capabilities = LensCapabilities()
    private(set) var reading = CameraReading()
    /// Handmatig gekozen waarden. Ontbreekt een instelling, dan staat die op automatisch.
    private(set) var manual: [CameraControl: Double] = [:]
    private(set) var countdown: Int?
    private(set) var isCapturing = false
    /// Tekst in de zoeker tijdens een stabiele opname.
    private(set) var progress: String?
    private(set) var shutterCount = 0
    private(set) var thumbnail: UIImage?
    /// Laatste opname zonder stijl, voor de editor.
    private(set) var lastShot: EditorInput?
    var message: String?

    var look = Look.pure
    var control = CameraControl.bias
    var timerSeconds = 0
    var showsGrid = true
    var mode = ShootingMode.photo
    /// RAW en flits werken per losse opname en gelden dus alleen in de stand Foto.
    var wantsRAW = false
    /// Ruw: eigen ontwikkeling zonder ruisonderdrukking.
    var wantsRough = false
    var wantsFlash = false
    /// Duur van de lange belichting in seconden.
    var longSeconds = 4
    /// Nachtmodus gaat vanzelf aan, maar je kunt hem uitzetten.
    var allowsNight = true
    private(set) var isDark = false
    let library = LookLibrary()
    @ObservationIgnored let frames = FrameStore()
    @ObservationIgnored private let steadyGate = SteadyGate()
    @ObservationIgnored private let engine = CameraEngine()
    @ObservationIgnored private var countdownTask: Task<Void, Never>?
    @ObservationIgnored private var isPrepared = false
    @ObservationIgnored private var backLens = Lens.wide
    @ObservationIgnored private var isSwitching = false

    init() {
        let frames = frames
        engine.onFrame = { frames.image = $0 }
        engine.onReading = { [weak self] value in
            MainActor.assumeIsolated { self?.update(value) }
        }
        engine.onRuntimeError = { [weak self] text in
            MainActor.assumeIsolated { self?.status = .failed(text) }
        }
    }

    // MARK: Levenscyclus

    func activate() async {
        #if targetEnvironment(simulator)
        prepareDemo()
        #else
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            status = .denied
            return
        }
        if !isPrepared {
            isPrepared = true
            lenses = Lens.allCases.filter { $0.device != nil }
            guard let first = lenses.contains(.wide) ? .wide : lenses.first else {
                status = .failed(CameraError.noCamera.localizedDescription)
                return
            }
            await select(first)
        } else if status != .ready {
            await select(lens)
        }
        engine.start()
        #endif
    }

    func deactivate() {
        cancelCountdown()
        engine.stop()
    }

    #if targetEnvironment(simulator)
    /// De simulator heeft geen camera. Een getekend testbeeld maakt de interface wel bruikbaar.
    private func prepareDemo() {
        frames.image = DemoScene.image()
        lenses = Lens.allCases
        capabilities = LensCapabilities(scales: [
            .bias: ControlScale(range: -3...3),
            .iso: ControlScale(range: 50...3200, logarithmic: true),
            .shutter: ControlScale(range: 0.0001...1, logarithmic: true),
            .focus: ControlScale(range: 0...1),
            .whiteBalance: ControlScale(range: 2500...9000),
        ], supportsRAW: true, supportsFlash: true)
        reading.values = [.bias: 0, .iso: 100, .shutter: 1 / 125, .focus: 0.6, .whiteBalance: 5200]
        status = .ready
    }
    #endif

    /// Wisselt tussen de voorkant en de laatst gebruikte lens achterop.
    func flip() async {
        if lens == .front {
            await select(lenses.contains(backLens) ? backLens : .wide)
        } else {
            backLens = lens
            await select(.front)
        }
    }

    func select(_ newLens: Lens) async {
        guard !isSwitching, !isCapturing else { return }
        isSwitching = true
        defer { isSwitching = false }
        #if targetEnvironment(simulator)
        lens = newLens
        manual = [:]
        #else
        do {
            capabilities = try await engine.select(newLens)
            lens = newLens
            manual = [:]
            if capabilities.scales[control] == nil { control = .bias }
            status = .ready
        } catch {
            if status == .ready {
                message = error.localizedDescription
            } else {
                status = .failed(error.localizedDescription)
            }
        }
        #endif
    }

    // MARK: Nachtmodus

    /// Donker genoeg, en geen instelling die om één losse opname vraagt.
    var offersNight: Bool {
        mode == .photo && isDark && !isManual(.iso) && !(wantsFlash && capabilities.supportsFlash)
            && !(wantsRAW && capabilities.supportsRAW) && !usesRough
    }

    var offersRough: Bool { mode == .photo && capabilities.supportsRAW }
    var usesRough: Bool { offersRough && wantsRough }

    /// Wat de zoeker toont en de foto krijgt.
    var recipe: EditRecipe {
        EditRecipe(look: look, values: usesRough ? [.grain: EditRecipe.roughGrain] : [:])
    }

    private var usesNight: Bool { offersNight && allowsNight }

    private func update(_ value: CameraReading) {
        reading = value
        // Tijdens een opname staat de belichting anders ingesteld.
        guard !isCapturing, let iso = value.values[.iso], let seconds = value.values[.shutter] else { return }
        isDark = NightMode.isDark(iso: iso, seconds: seconds, wasDark: isDark)
    }

    #if targetEnvironment(simulator)
    func showNight() {
        var dark = reading
        dark.values[.iso] = 1600
        dark.values[.shutter] = 1.0 / 15
        update(dark)
    }
    #endif

    // MARK: Instellingen

    func isManual(_ control: CameraControl) -> Bool { manual[control] != nil }

    func value(of control: CameraControl) -> Double? {
        manual[control] ?? reading.values[control]
    }

    func set(_ control: CameraControl, position: Double) {
        guard let scale = capabilities.scales[control] else { return }
        let value = scale.value(at: position)
        switch control {
        case .bias:
            // Belichtingscorrectie werkt alleen bij automatische belichting.
            if isManual(.iso) { setAuto(.iso) }
            manual[.bias] = value
            engine.setBias(value)
        case .iso, .shutter:
            // iOS vergrendelt ISO en sluitertijd altijd samen.
            let other: CameraControl = control == .iso ? .shutter : .iso
            guard let otherValue = self.value(of: other) else { return }
            if isManual(.bias) { setAuto(.bias) }
            manual[control] = value
            manual[other] = otherValue
            engine.setExposure(iso: manual[.iso]!, seconds: manual[.shutter]!)
        case .focus:
            manual[.focus] = value
            engine.setFocus(value)
        case .whiteBalance:
            manual[.whiteBalance] = value
            engine.setWhiteBalance(kelvin: value)
        }
    }

    func setAuto(_ control: CameraControl) {
        manual[control] = nil
        if control == .iso { manual[.shutter] = nil }
        if control == .shutter { manual[.iso] = nil }
        engine.setAuto(control)
    }

    func aim(x: Double, y: Double) {
        manual[.focus] = nil
        engine.aim(at: PreviewPoint.devicePoint(x: x, y: y, mirrored: lens == .front),
                   adjustExposure: !isManual(.iso))
    }

    // MARK: Opname

    func shutterPressed() {
        if countdown != nil {
            cancelCountdown()
            return
        }
        guard status == .ready, !isCapturing, !isSwitching else { return }
        guard timerSeconds > 0 else {
            Task { await capture() }
            return
        }
        countdown = timerSeconds
        countdownTask = Task {
            while let left = countdown, left > 0 {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                countdown = left - 1
            }
            countdown = nil
            await capture()
        }
    }

    private func cancelCountdown() {
        countdownTask?.cancel()
        countdownTask = nil
        countdown = nil
    }

    private func capture() async {
        guard !isCapturing else { return }
        isCapturing = true
        defer {
            isCapturing = false
            progress = nil
        }
        let look = look, recipe = recipe, grain = usesRough ? EditRecipe.roughGrain : 0
        let night = usesNight
        if night || mode == .long {
            progress = "Houd stil"
            await steadyGate.wait()
        }
        shutterCount += 1
        do {
            let photo = try await takePhoto(night: night)
            guard let original = photo.processed else { throw CameraError.noPhotoData }
            let (data, preview) = try await Task.detached(priority: .userInitiated) {
                let data = try PhotoStore.render(original, recipe: recipe)
                let preview = UIImage(data: data)?.preparingThumbnail(of: CGSize(width: 160, height: 160))
                return (data, preview)
            }.value
            lastShot = EditorInput(data: original, look: look, grain: grain)
            thumbnail = preview
            try await PhotoStore.save(processed: data, raw: photo.raw)
        } catch {
            message = error.localizedDescription
        }
    }

    private func combine(_ work: @escaping @Sendable () throws -> StableMerge.Output) async throws -> CapturedPhoto {
        progress = "Samenvoegen"
        return CapturedPhoto(processed: try await Task.detached(priority: .userInitiated, operation: work).value.data)
    }

    private func takePhoto(night: Bool) async throws -> CapturedPhoto {
        #if targetEnvironment(simulator)
        return CapturedPhoto(processed: DemoScene.data())
        #else
        if mode == .long {
            let shots = try await engine.captureLong(seconds: Double(longSeconds)) { left in
                Task { @MainActor [weak self] in
                    self?.progress = "Houd stil, \(Int(left.rounded(.up))) s"
                }
            }
            return try await combine { try StableMerge.longExposure(shots) }
        }
        if night {
            let count = NightMode.shots(iso: reading.values[.iso] ?? 0, seconds: reading.values[.shutter] ?? 0)
            let shots = try await engine.captureBurst(count: count)
            return try await combine { try StableMerge.merge(shots) }
        }
        let rough = usesRough, keepsRAW = wantsRAW && capabilities.supportsRAW
        let photo = try await engine.capture(raw: rough || keepsRAW, flash: wantsFlash && capabilities.supportsFlash)
        guard rough else { return photo }
        guard let raw = photo.raw, let processed = photo.processed else { throw CameraError.rawFailed }
        progress = "Ontwikkelen"
        let developed = try await Task.detached(priority: .userInitiated) {
            try RawDevelop.develop(raw: raw, processed: processed)
        }.value
        return CapturedPhoto(processed: developed, raw: keepsRAW ? raw : nil)
        #endif
    }
}
