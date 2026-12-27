import AVFoundation
import Observation
import UIKit

enum ShootingMode: String, CaseIterable, Identifiable {
    case photo = "Foto", long = "Lang", film = "Film"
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
    /// Deel van de lange belichting dat klaar is, 0...1.
    private(set) var exposed = 0.0
    /// Foto's die nog verwerkt of bewaard worden.
    private(set) var pending = 0
    /// Telt op als het beeld verandert na scherpstellen op een punt.
    private(set) var sceneChanges = 0
    /// Vergroting ten opzichte van de hoofdlens.
    private(set) var zoom = 1.0
    private(set) var teleFactor = 2.0
    private(set) var shutterCount = 0
    private(set) var thumbnail: UIImage?
    /// Laatste opname zonder stijl, voor de editor.
    private(set) var lastShot: EditorInput?
    /// Laatste film, als die nieuwer is dan de laatste foto.
    private(set) var lastFilm: FilmClip?
    /// Begin van de lopende film.
    private(set) var filmStart: Date?
    var film: FilmFormat { preferences.filmFormat }
    private(set) var hasSound = true
    private(set) var isLampOn = false
    var message: String?

    var preferences = Preferences.load() {
        didSet {
            guard preferences != oldValue else { return }
            preferences.save()
            shareRecipe()
        }
    }
    /// Toont in de zoeker de korrel die je aan het instellen bent.
    var grainPreview: GrainUse?
    var look = Look.pure {
        didSet {
            preferences.lookID = look.id
            shareRecipe()
        }
    }
    /// Extra filmkorrel tijdens het filmen.
    var wantsGrain: Bool {
        get { preferences.grainsFilm }
        set { preferences.grainsFilm = newValue }
    }
    var control = CameraControl.bias
    var timerSeconds = 0
    var showsGrid: Bool {
        get { preferences.showsGrid }
        set { preferences.showsGrid = newValue }
    }
    var showsLevel: Bool {
        get { preferences.showsLevel }
        set { preferences.showsLevel = newValue }
    }
    var mode = ShootingMode.photo { didSet { shareRecipe() } }
    /// RAW en flits werken per losse opname en gelden dus alleen in de stand Foto.
    var wantsRAW: Bool {
        get { preferences.wantsRAW }
        set { preferences.wantsRAW = newValue }
    }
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
    let attitude = Attitude()
    @ObservationIgnored private var darkroom: Task<Void, Never>?
    @ObservationIgnored private var captureID = 0
    @ObservationIgnored private let engine = CameraEngine()
    @ObservationIgnored private var countdownTask: Task<Void, Never>?
    @ObservationIgnored private var isPrepared = false
    @ObservationIgnored private var backZoom = 1.0
    @ObservationIgnored private var isSwitching = false

    init() {
        let frames = frames
        engine.onFrame = { frames.image = $0 }
        engine.onReading = { [weak self] value in
            MainActor.assumeIsolated { self?.update(value) }
        }
        engine.onSceneChange = { [weak self] in
            MainActor.assumeIsolated { self?.sceneChanges += 1 }
        }
        engine.onRuntimeError = { [weak self] text in
            MainActor.assumeIsolated {
                self?.endFilm()
                self?.status = .failed(text)
            }
        }
        engine.onFilmInterrupted = { [weak self] in
            MainActor.assumeIsolated { self?.endFilm() }
        }
        FilmRecorder.clean()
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
            if lenses.contains(.tele) { teleFactor = Lens.tele.magnification }
            guard let first = lenses.contains(.wide) ? .wide : lenses.first else {
                status = .failed(CameraError.noCamera.localizedDescription)
                return
            }
            await select(first)
        } else if status != .ready {
            await select(lens)
        }
        engine.start()
        attitude.start()
        #endif
    }

    func deactivate() {
        cancelCountdown()
        endFilm()
        isLampOn = false
        engine.stop()
        attitude.stop()
    }

    #if targetEnvironment(simulator)
    /// De simulator heeft geen camera. Een getekend testbeeld maakt de interface wel bruikbaar.
    private func prepareDemo() {
        frames.image = DemoScene.image()
        lenses = Lens.allCases
        teleFactor = 5
        capabilities = LensCapabilities(scales: [
            .bias: ControlScale(range: -3...3),
            .iso: ControlScale(range: 50...3200, logarithmic: true),
            .shutter: ControlScale(range: 0.0001...1, logarithmic: true),
            .focus: ControlScale(range: 0...1),
            .whiteBalance: ControlScale(range: 2500...9000),
        ], supportsRAW: true, supportsFlash: true, supports4K: true)
        reading.values = [.bias: 0, .iso: 100, .shutter: 1 / 125, .focus: 0.6, .whiteBalance: 5200]
        status = .ready
    }
    #endif

    /// Wisselt tussen de voorkant en de laatst gebruikte zoom achterop.
    func flip() async {
        if lens == .front {
            let zoom = backZoom
            await select(Zoom.lens(for: zoom, among: backLenses, tele: teleFactor))
            if lens != .front { applyZoom(zoom) }
        } else {
            backZoom = zoom
            await select(.front)
        }
    }

    // MARK: Zoom

    private var backLenses: [Lens] { lenses.filter { $0 != .front } }

    var zoomStops: [Double] { lens == .front ? [1, 2] : Zoom.stops(lenses: backLenses, tele: teleFactor) }

    /// Tijdens het knijpen zoomt de huidige lens mee. Pas bij `ends` wisselt de lens zo nodig.
    func setZoom(_ value: Double, ends: Bool) async {
        guard status == .ready, !isCapturing, !isSwitching else { return }
        let range = lens == .front ? 1...5 : Zoom.range(lenses: backLenses, tele: teleFactor)
        // Tijdens een film blijft de lens dezelfde, dus verder uitzoomen dan die lens kan niet.
        let wanted = min(max(value, isFilming ? lensFactor : range.lowerBound), range.upperBound)
        if ends, lens != .front, !isFilming {
            let best = Zoom.lens(for: wanted, among: backLenses, tele: teleFactor)
            if best != lens { await select(best) }
        }
        applyZoom(wanted)
    }

    private var lensFactor: Double {
        switch lens {
        case .ultraWide: 0.5
        case .tele: teleFactor
        case .wide, .front: 1
        }
    }

    private func applyZoom(_ value: Double) {
        zoom = value
        engine.setZoom(max(value / lensFactor, 1))
    }

    func select(_ newLens: Lens) async {
        guard !isSwitching, !isCapturing, !isFilming else { return }
        isSwitching = true
        defer { isSwitching = false }
        isLampOn = false
        #if targetEnvironment(simulator)
        if mode == .film { engine.playDemo(DemoScene.image(), fps: film.fps) } else {
            engine.playDemo(nil, fps: film.fps)
            frames.image = DemoScene.image()
        }
        lens = newLens
        manual = [:]
        zoom = lensFactor
        #else
        do {
            capabilities = try await engine.select(newLens, film: mode == .film ? film : nil)
            lens = newLens
            manual = [:]
            applyZoom(lensFactor)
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

    // MARK: Film

    var isFilming: Bool { filmStart != nil }

    /// Tijdens het filmen kun je van stijl en korrel wisselen, de film neemt dat over.
    private func shareRecipe() { engine.filmRecipe.value = recipe }

    /// Foto's en film vragen elk een andere instelling van de camera.
    func choose(_ new: ShootingMode) async {
        guard new != mode, status == .ready, !isSwitching, !isCapturing, !isFilming, countdown == nil else { return }
        guard new == .film || mode == .film else {
            mode = new
            return
        }
        #if !targetEnvironment(simulator)
        if new == .film {
            let isFirst = AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined
            hasSound = await AVCaptureDevice.requestAccess(for: .audio)
            if !hasSound, isFirst { message = "Zonder toegang tot de microfoon filmt Cami zonder geluid." }
        }
        #endif
        mode = new
        await reconfigure()
    }

    func setFilm(_ format: FilmFormat) async {
        guard mode == .film, format != film, status == .ready, !isSwitching, !isCapturing, !isFilming else { return }
        preferences.filmFormat = format
        await reconfigure()
    }

    private func reconfigure() async {
        let current = zoom
        await select(lens)
        applyZoom(current)
        if mode == .film { engine.allowHaptics() }
    }

    func toggleLamp() {
        isLampOn.toggle()
        engine.setTorch(isLampOn)
    }

    private func startFilm() async {
        guard !isCapturing, !isFilming else { return }
        isCapturing = true
        defer { isCapturing = false }
        do {
            // Vooraf vragen, zodat er geen film verloren gaat.
            try await PhotoStore.authorize()
            shareRecipe()
            try await engine.startFilm(fps: film.fps, upright: attitude.upright, isMirrored: lens == .front)
            filmStart = .now
            UIApplication.shared.isIdleTimerDisabled = true
        } catch {
            message = error.localizedDescription
        }
    }

    private func endFilm() {
        guard isFilming else { return }
        filmStart = nil
        UIApplication.shared.isIdleTimerDisabled = false
        pending += 1
        let background = UIApplication.shared.beginBackgroundTask(withName: "Film bewaren")
        Task {
            defer {
                pending -= 1
                UIApplication.shared.endBackgroundTask(background)
            }
            do {
                let url = try await engine.stopFilm()
                let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
                generator.appliesPreferredTrackTransform = true
                generator.maximumSize = CGSize(width: 240, height: 240)
                if let image = try? await generator.image(at: .zero).image { thumbnail = UIImage(cgImage: image) }
                lastFilm = FilmClip(url: url)
                try await PhotoStore.save(film: url)
                // Pas opruimen als er geen andere film meer onderweg is.
                if !isFilming, pending == 1 { FilmRecorder.clean(except: url) }
            } catch {
                message = error.localizedDescription
            }
        }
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
        let use = grainPreview ?? currentUse, grain = preferences[use]
        let isOff = use == .film && grainPreview == nil && !wantsGrain
        return EditRecipe(look: look, values: isOff ? [:] : grain.values, grainSize: grain.size,
                          usesLookGrain: preferences.usesLookGrain)
    }

    var currentUse: GrainUse { mode == .film ? .film : (usesRough ? .rough : .photo) }

    /// Opent met de stijl van de vorige keer. Pas aanroepen als de stijlen geladen zijn.
    func restoreLook() {
        if let last = library.looks.first(where: { $0.id == preferences.lookID }) { look = last }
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
        // De ring klikt op hele waarden: 1/80, niet 1/83.
        let value = min(max(control.nominal(scale.value(at: position)), scale.range.lowerBound), scale.range.upperBound)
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
        if isFilming {
            endFilm()
            return
        }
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

    /// Zoveel foto's mogen er tegelijk in de verwerking zitten.
    private static let maxPending = 6

    private func capture() async {
        if mode == .film {
            await startFilm()
            return
        }
        guard !isCapturing, pending < Self.maxPending else { return }
        isCapturing = true
        captureID += 1
        let id = captureID
        let recipe = recipe, night = usesNight
        if night || mode == .long {
            progress = "Houd stil"
            await attitude.waitUntilSteady()
        }
        shutterCount += 1
        do {
            let work = try await expose(night: night) { [weak self] in
                Task { @MainActor in self?.finishExposure(id) }
            }
            finishExposure(id)
            develop(work, recipe: recipe)
        } catch {
            finishExposure(id)
            message = error.localizedDescription
        }
    }

    /// De sluiter is dicht: de volgende foto mag, ook als deze nog verwerkt wordt.
    private func finishExposure(_ id: Int) {
        guard id == captureID else { return }
        isCapturing = false
        progress = nil
        exposed = 0
    }

    /// Verwerkt en bewaart foto's één voor één op de achtergrond.
    private func develop(_ work: @escaping Development, recipe: EditRecipe) {
        let previous = darkroom
        pending += 1
        // Geeft de verwerking tijd als je de app meteen sluit.
        let background = UIApplication.shared.beginBackgroundTask(withName: "Foto bewaren")
        darkroom = Task {
            await previous?.value
            defer {
                pending -= 1
                UIApplication.shared.endBackgroundTask(background)
            }
            do {
                let (photo, original, data, preview) = try await Task.detached(priority: .userInitiated) {
                    let photo = try work()
                    guard let original = photo.processed else { throw CameraError.noPhotoData }
                    let data = try PhotoStore.render(original, recipe: recipe)
                    let preview = UIImage(data: data)?.preparingThumbnail(of: CGSize(width: 180, height: 180))
                    return (photo, original, data, preview)
                }.value
                lastShot = EditorInput(data: original, recipe: recipe)
                lastFilm = nil
                thumbnail = preview
                try await PhotoStore.save(processed: data, raw: photo.raw)
            } catch {
                message = error.localizedDescription
            }
        }
    }

    private typealias Development = @Sendable () throws -> CapturedPhoto

    /// Maakt de opname. Het rekenwerk komt terug als taak voor de verwerking.
    private func expose(night: Bool, onExposed: @escaping () -> Void) async throws -> Development {
        #if targetEnvironment(simulator)
        return { CapturedPhoto(processed: DemoScene.data()) }
        #else
        if mode == .long {
            let total = Double(longSeconds)
            let shots = try await engine.captureLong(seconds: total) { left in
                Task { @MainActor [weak self] in
                    self?.progress = "Houd stil, \(Int(left.rounded(.up))) s"
                    self?.exposed = 1 - left / total
                }
            }
            return { CapturedPhoto(processed: try StableMerge.longExposure(shots).data) }
        }
        if night {
            let count = NightMode.shots(iso: reading.values[.iso] ?? 0, seconds: reading.values[.shutter] ?? 0)
            let shots = try await engine.captureBurst(count: count)
            return { CapturedPhoto(processed: try StableMerge.merge(shots).data) }
        }
        let rough = usesRough, keepsRAW = wantsRAW && capabilities.supportsRAW
        let photo = try await engine.capture(raw: rough || keepsRAW, flash: wantsFlash && capabilities.supportsFlash,
                                             onExposed: onExposed)
        return {
            guard let processed = photo.processed else { throw CameraError.noPhotoData }
            guard rough else {
                return CapturedPhoto(processed: try PhotoStore.cropped(processed, by: photo.crop), raw: photo.raw)
            }
            guard let raw = photo.raw else { throw CameraError.rawFailed }
            return CapturedPhoto(processed: try RawDevelop.develop(raw: raw, processed: processed, crop: photo.crop),
                                 raw: keepsRAW ? raw : nil)
        }
        #endif
    }
}
