import AVKit
import PhotosUI
import SwiftUI

struct CameraScreen: View {
    @State private var model = CameraModel()
    @State private var turnsStyles = true
    @State private var press = 0.0
    @State private var blink = 0.0
    @State private var aim: Aim?
    @State private var pinchStart: Double?
    @State private var biasStart: Double?
    @State private var aimBias = false
    @State private var editor: EditorInput?
    @State private var picksPhoto = false
    @State private var showsCredits = false
    @State private var showsStyles = false
    @State private var playing: FilmClip?
    @State private var pickedPhoto: PhotosPickerItem?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    /// Punt in de zoeker waarop is scherpgesteld, 0...1.
    private struct Aim: Equatable {
        let x: Double, y: Double
        var isFresh = true
    }

    var body: some View {
        GeometryReader { proxy in
            let layout = DeckLayout(size: proxy.size)
            VStack(spacing: 0) {
                // Film is 9:16. Smaller tonen, zodat je precies ziet wat erop komt.
                finder.frame(width: model.mode == .film ? layout.photo.height * 9 / 16 : layout.photo.width,
                             height: layout.photo.height)
                readouts.frame(height: DeckLayout.row).padding(.horizontal, 8).padding(.top, DeckLayout.gap)
                deck(layout.dial)
                Spacer(minLength: 0)
            }
            .frame(width: proxy.size.width)
        }
        .background(Color.deck.ignoresSafeArea())
        .foregroundStyle(Color.ivory)
        .preferredColorScheme(.dark)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .onChange(of: model.shutterCount) {
            Tactile.shared.shutter()
        }
        .task(id: model.shutterCount) {
            // Kort en halfdoorzichtig: het onderwerp blijft altijd in beeld.
            guard model.shutterCount > 0 else { return }
            blink = 0.55
            try? await Task.sleep(for: .milliseconds(70))
            blink = 0
        }
        .onChange(of: model.sceneChanges) {
            aim = nil
            // De correctie hoorde bij het aangetikte punt.
            if aimBias { model.setAuto(.bias) }
            aimBias = false
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active:
                Tactile.shared.prepare()
                if editor == nil { Task { await model.activate() } }
            case .background: model.deactivate()
            default: break
            }
        }
        .task {
            await model.library.load()
            model.restoreLook()
            #if targetEnvironment(simulator)
            openDemoScreen()
            #endif
        }
        .photosPicker(isPresented: $picksPhoto, selection: $pickedPhoto, matching: .images)
        .onChange(of: pickedPhoto) { _, item in
            guard let item else { return }
            pickedPhoto = nil
            Task {
                do {
                    guard let data = try await item.loadTransferable(type: Data.self) else { throw CameraError.noPhotoData }
                    editor = EditorInput(data: data)
                } catch {
                    model.message = error.localizedDescription
                }
            }
        }
        .fullScreenCover(item: $editor) {
            Task { await model.activate() }
        } content: { input in
            EditorScreen(input: input, library: model.library, tab: editorTab)
                .onAppear { model.deactivate() }
        }
        .sheet(isPresented: $showsStyles) {
            StylesScreen(library: model.library, selection: $model.look, frames: model.frames)
        }
        .sheet(item: $playing) { FilmScreen(clip: $0) }
        .sheet(isPresented: Binding(get: { model.grainPreview != nil }, set: { if !$0 { model.grainPreview = nil } })) {
            GrainScreen(preferences: $model.preferences,
                        use: Binding(get: { model.grainPreview ?? .photo }, set: { model.grainPreview = $0 }))
        }
        .sheet(isPresented: $showsCredits) { CreditsScreen() }
        .messageAlert($model.message)
        .modifier(HardwareShutter(isEnabled: editor == nil && model.status == .ready) { model.shutterPressed() })
    }

    #if targetEnvironment(simulator)
    /// Opent een scherm via een opstartargument, voor schermafbeeldingen in de build.
    private var demo: String? { UserDefaults.standard.string(forKey: "scherm") }
    private var editorTab: EditorScreen.Tab {
        demo == "uitsnede" ? .crop : (demo == "aanpassen" ? .adjust : .style)
    }

    private func openDemoScreen() {
        func style(_ id: String) -> Look { model.library.looks.first { $0.id == id } ?? .pure }
        switch demo {
        case "lang": model.mode = .long
        case "film", "filmt":
            model.look = style("goud")
            Task {
                while model.status != .ready { try? await Task.sleep(for: .milliseconds(100)) }
                await model.choose(.film)
                guard demo == "filmt" else { return }
                try? await Task.sleep(for: .seconds(1))
                model.shutterPressed()
            }
        case "nacht": model.showNight()
        case "ruw":
            model.wantsRough = true
            model.look = style("straat")
        case "stijl": model.look = style("linnen")
        case "roze": model.look = style("roze")
        case "bronnen": showsCredits = true
        case "korrel":
            model.look = style("krant")
            model.grainPreview = .film
        case "stijlen":
            model.look = style("blauwdruk")
            showsStyles = true
        case "ring":
            turnsStyles = false
            model.control = .shutter
            model.set(.shutter, position: 0.52)
            aim = Aim(x: 0.5, y: 0.62)
        case "editor", "aanpassen", "uitsnede":
            guard let data = DemoScene.data() else { return }
            editor = EditorInput(data: data, recipe: EditRecipe(look: style("zomer")))
        default: break
        }
    }
    #else
    private var editorTab: EditorScreen.Tab { .style }
    #endif

    private var isBusy: Bool { model.isCapturing || model.countdown != nil }

    // MARK: Zoeker

    private var finder: some View {
        GeometryReader { proxy in
            ZStack {
                Color.black
                Viewfinder(frames: model.frames, recipe: model.recipe,
                           grainRate: model.mode == .film ? Double(model.film.fps) : 12)
                    .accessibilityLabel("Zoeker")
                if model.showsGrid { GridLines() }
                if model.showsLevel, let tilt = model.attitude.tilt, abs(tilt) < 10 {
                    LevelLine(tilt: tilt, upright: model.attitude.upright).frame(width: proxy.size.width * 0.36)
                }
                if let aim { reticle(aim).position(x: aim.x * proxy.size.width, y: aim.y * proxy.size.height) }
                Color.black.opacity(blink).allowsHitTesting(false)
                if let count = model.countdown {
                    Text("\(count)")
                        .font(.system(size: 132, weight: .semibold)).monospacedDigit()
                        .contentTransition(.numericText(countsDown: true))
                        .animation(.snappy, value: count)
                        .shadow(color: .black.opacity(0.5), radius: 10)
                        .allowsHitTesting(false)
                }
                if let progress = model.progress {
                    Text(progress)
                        .font(.system(size: 17, weight: .semibold)).monospacedDigit()
                        .padding(.horizontal, 18).frame(height: 44)
                        .background(Color.black.opacity(0.6), in: .capsule)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(.rect)
            .onTapGesture { point in
                guard model.status == .ready else { return }
                let spot = Aim(x: point.x / proxy.size.width, y: point.y / proxy.size.height)
                aim = spot
                Tactile.shared.keyDown()
                model.aim(x: spot.x, y: spot.y)
            }
            .gesture(brighten.simultaneously(with: pinch))
            .overlay { if model.status == .ready, !isBusy { finderControls } else { statusView } }
        }
        .foregroundStyle(.white)
        .clipShape(.rect(cornerRadius: 22, style: .continuous))
    }

    /// Knijpen zoomt.
    private var pinch: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let start = pinchStart ?? model.zoom
                pinchStart = start
                Task { await model.setZoom(start * value.magnification, ends: false) }
            }
            .onEnded { value in
                let start = pinchStart ?? model.zoom
                pinchStart = nil
                Task { await model.setZoom(start * value.magnification, ends: true) }
            }
    }

    /// Na een tik op het beeld maakt omhoog of omlaag vegen het lichter of donkerder.
    private var brighten: some Gesture {
        DragGesture(minimumDistance: 14)
            .onChanged { drag in
                guard aim != nil, pinchStart == nil, !model.isManual(.iso),
                      let scale = model.capabilities.scales[.bias] else { return }
                let start = biasStart ?? scale.position(of: model.manual[.bias] ?? 0)
                biasStart = start
                aimBias = true
                model.set(.bias, position: start - drag.translation.height / 700)
            }
            .onEnded { _ in biasStart = nil }
    }

    private func reticle(_ aim: Aim) -> some View {
        ZStack {
            Circle().stroke(Color.white, lineWidth: 1.5)
            if let bias = model.manual[.bias] {
                Text(CameraControl.bias.label(for: bias))
                    .font(.system(size: 13, weight: .semibold)).monospacedDigit()
            }
        }
        .frame(width: 68, height: 68)
        .shadow(color: .black.opacity(0.5), radius: 2)
        .opacity(aim.isFresh || biasStart != nil ? 1 : 0.45)
        .transition(.scale(scale: 1.4).combined(with: .opacity))
        .animation(.easeOut(duration: 0.2), value: aim.isFresh)
        .allowsHitTesting(false)
        .task(id: "\(aim.x) \(aim.y)") {
            try? await Task.sleep(for: .seconds(1.2))
            if !Task.isCancelled { self.aim?.isFresh = false }
        }
    }

    private var finderControls: some View {
        VStack {
            HStack(alignment: .top) {
                light
                Spacer()
                if let start = model.filmStart { filmClock(start) } else { moment }
                Spacer()
                // Even breed als de knop links, zodat de tijd in het midden blijft.
                if model.isFilming { Color.clear.frame(width: 44, height: 44) } else { settings }
            }
            Spacer()
            zoomRow
        }
        .padding(8)
    }

    @ViewBuilder private var light: some View {
        if model.mode == .film {
            Button { model.toggleLamp() } label: {
                Image(systemName: model.isLampOn ? "flashlight.on.fill" : "flashlight.off.fill").upright(model.attitude)
            }
            .buttonStyle(LensStyle(isOn: model.isLampOn))
            .disabled(!model.capabilities.supportsFlash)
            .accessibilityLabel("Lamp")
            .accessibilityValue(model.isLampOn ? "Aan" : "Uit")
        } else {
            Button { model.wantsFlash.toggle() } label: {
                Image(systemName: model.wantsFlash ? "bolt.fill" : "bolt.slash.fill").upright(model.attitude)
            }
            .buttonStyle(LensStyle(isOn: model.wantsFlash))
            .disabled(!model.capabilities.supportsFlash || model.mode != .photo)
            .accessibilityLabel("Flits")
            .accessibilityValue(model.wantsFlash ? "Aan" : "Uit")
        }
    }

    private func filmClock(_ start: Date) -> some View {
        HStack(spacing: 7) {
            Circle().fill(Color.signal).frame(width: 9, height: 9)
            Text(start, style: .timer).monospacedDigit()
            if !model.hasSound { Image(systemName: "mic.slash.fill").accessibilityLabel("Zonder geluid") }
        }
        .font(.system(size: 15, weight: .semibold))
        .fixedSize()
        .padding(.horizontal, 14).frame(height: 40)
        .background(Color.black.opacity(0.42), in: .capsule)
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("filmtijd")
    }

    /// Resolutie en beeldjes per seconde. Tikken wisselt.
    private var filmFormat: some View {
        let is4K = model.film.is4K && model.capabilities.supports4K
        return HStack(spacing: 0) {
            Button(is4K ? "4K" : "HD") {
                var next = model.film
                next.is4K = !is4K
                Task { await model.setFilm(next) }
            }
            .buttonStyle(LensStyle())
            .disabled(!model.capabilities.supports4K)
            .accessibilityLabel("Resolutie")
            .accessibilityValue(is4K ? "4K" : "HD")
            Button("\(model.film.fps)") {
                var next = model.film
                next.fps = next.fps == 24 ? 30 : 24
                Task { await model.setFilm(next) }
            }
            .buttonStyle(LensStyle())
            .accessibilityLabel("Beelden per seconde")
            .accessibilityValue("\(model.film.fps)")
        }
    }

    /// Wat er nu speelt: belichtingstijd, nachtmodus of een ingestelde timer.
    @ViewBuilder private var moment: some View {
        if model.mode == .film {
            filmFormat
        } else if model.mode == .long {
            HStack(spacing: 0) {
                ForEach([2, 4, 8], id: \.self) { seconds in
                    Button("\(seconds) s") { model.longSeconds = seconds }
                        .buttonStyle(LensStyle(isOn: seconds == model.longSeconds))
                        .accessibilityLabel("\(seconds) seconden belichten")
                        .accessibilityAddTraits(seconds == model.longSeconds ? .isSelected : [])
                }
            }
        } else if model.offersNight {
            Button { model.allowsNight.toggle() } label: {
                Label(model.allowsNight ? "Nacht" : "Nacht uit", systemImage: model.allowsNight ? "moon.fill" : "moon")
            }
            .buttonStyle(LensStyle(isOn: model.allowsNight))
            .accessibilityLabel("Nachtmodus")
            .accessibilityValue(model.allowsNight ? "Aan" : "Uit")
        } else if !activeNotes.isEmpty {
            Text(activeNotes).font(.system(size: 13, weight: .semibold))
                .shadow(color: .black.opacity(0.7), radius: 2)
                .frame(height: 44).allowsHitTesting(false)
        }
    }

    private var activeNotes: String {
        var notes: [String] = []
        if model.timerSeconds > 0 { notes.append("Timer \(model.timerSeconds) s") }
        if model.wantsRAW, model.capabilities.supportsRAW { notes.append("RAW") }
        return notes.joined(separator: "  ")
    }

    private var settings: some View {
        Menu {
            Picker("Timer", selection: $model.timerSeconds) {
                Text("Geen timer").tag(0)
                Text("Timer 3 seconden").tag(3)
                Text("Timer 10 seconden").tag(10)
            }
            Toggle("Raster", systemImage: "grid", isOn: $model.showsGrid)
            Toggle("Waterpas", systemImage: "level", isOn: $model.showsLevel)
            if model.capabilities.supportsRAW {
                Toggle("DNG meebewaren", isOn: $model.wantsRAW)
            }
            Button("Standaardkorrel", systemImage: "circle.dotted") { model.grainPreview = model.currentUse }
            Button("Alle stijlen", systemImage: "camera.filters") { showsStyles = true }
            Button("Bronnen", systemImage: "info.circle") { showsCredits = true }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 16, weight: .bold))
                .frame(width: 40, height: 40)
                .background(Color.black.opacity(0.42), in: .circle)
                .padding(2)
                .contentShape(.rect)
        }
        .accessibilityLabel("Instellingen")
    }

    private var zoomRow: some View {
        let stops = model.zoomStops
        let current = stops.last { $0 <= model.zoom + 0.001 } ?? stops[0]
        return HStack(spacing: 0) {
            ForEach(stops, id: \.self) { stop in
                Button { Task { await model.setZoom(stop, ends: true) } } label: {
                    Text(stop == current ? Zoom.label(model.zoom) + "×" : Zoom.label(stop)).upright(model.attitude)
                }
                .buttonStyle(LensStyle(isBare: stop != current))
                .accessibilityLabel("Zoom \(Zoom.label(stop))")
                .accessibilityAddTraits(stop == current ? .isSelected : [])
            }
        }
    }

    @ViewBuilder private var statusView: some View {
        switch model.status {
        case .ready:
            EmptyView()
        case .starting:
            ProgressView().tint(.white)
        case .denied:
            VStack(spacing: 16) {
                Text("Cami heeft toegang tot de camera nodig.")
                Button("Open Instellingen") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .buttonStyle(KeyStyle(isOn: true, width: nil))
            }
            .multilineTextAlignment(.center)
            .padding(24)
        case .failed(let text):
            VStack(spacing: 16) {
                Text(text).multilineTextAlignment(.center)
                Button("Probeer opnieuw") { Task { await model.activate() } }
                    .buttonStyle(KeyStyle(isOn: true, width: nil))
            }
            .padding(24)
        }
    }

    // MARK: Behuizing

    private var readouts: some View {
        HStack(spacing: 2) {
            Readout(title: "Stijl", value: model.look.name, isSelected: turnsStyles) {
                // Nog een keer tikken opent het overzicht.
                if turnsStyles { showsStyles = true } else { turnsStyles = true }
            }
            .accessibilityHint(turnsStyles ? "Opent alle stijlen" : "")
            ForEach(CameraControl.allCases.filter { model.capabilities.scales[$0] != nil }) { control in
                Readout(title: control.title,
                        value: model.value(of: control).map(control.label) ?? "Auto",
                        isSelected: !turnsStyles && control == model.control,
                        isManual: model.isManual(control)) {
                    // Nog een keer tikken zet de instelling terug op automatisch.
                    if !turnsStyles, control == model.control, model.isManual(control) { model.setAuto(control) }
                    model.control = control
                    turnsStyles = false
                }
                .accessibilityHint(model.isManual(control) ? "Tik nogmaals voor automatisch" : "")
            }
        }
    }

    private func deck(_ diameter: CGFloat) -> some View {
        dial(diameter)
            .overlay(alignment: .leading) {
                VStack(spacing: 0) {
                    modeKey(.film).accessibilityHint("Filmen met stijl en korrel")
                    modeKey(.long).accessibilityHint("Lange belichting uit de hand")
                    Spacer(minLength: 0)
                    album
                }
                .padding(.top, 34).padding(.leading, 18)
                .disabled(isBusy || model.isFilming)
            }
            .overlay(alignment: .trailing) {
                VStack {
                    if model.mode == .film {
                        Button("Korrel") { model.wantsGrain.toggle() }
                            .buttonStyle(KeyStyle(isOn: model.wantsGrain))
                            .accessibilityHint("Legt filmkorrel over de hele film")
                            .accessibilityAddTraits(model.wantsGrain ? .isSelected : [])
                    } else {
                        Button("Ruw") { model.wantsRough.toggle() }
                            .buttonStyle(KeyStyle(isOn: model.usesRough))
                            .disabled(!model.offersRough)
                            .accessibilityHint("Bewaart de ruis van de sensor en voegt filmkorrel toe")
                    }
                    Spacer()
                    Button { Task { await model.flip() } } label: {
                        Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 20, weight: .semibold))
                            .upright(model.attitude)
                            .frame(width: 54, height: 54)
                            .background(Color.plate, in: .circle)
                            .frame(width: 64)
                            .contentShape(.rect)
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel(model.lens == .front ? "Camera achterop" : "Camera voorop")
                    .disabled(!model.lenses.contains(.front) || model.isFilming)
                }
                .padding(.top, 34).padding(.trailing, 18)
                .disabled(isBusy)
            }
    }

    private func modeKey(_ mode: ShootingMode) -> some View {
        Button(mode.rawValue) { Task { await model.choose(model.mode == mode ? .photo : mode) } }
            .buttonStyle(KeyStyle(isOn: model.mode == mode))
            .accessibilityAddTraits(model.mode == mode ? .isSelected : [])
    }

    private func dial(_ diameter: CGFloat) -> some View {
        let looks = model.library.looks
        let scale = model.capabilities.scales[model.control]
        let value = model.value(of: model.control) ?? scale?.range.lowerBound ?? 0
        let index = looks.firstIndex(of: model.look) ?? 0
        let usesStyles = turnsStyles || scale == nil
        return Dial(track: usesStyles ? .choices(looks.map(\.name)) : model.control.track(on: scale!),
                    position: usesStyles ? Double(index) / Double(max(looks.count - 1, 1)) : scale!.position(of: value),
                    label: usesStyles ? "Stijl" : model.control.title,
                    valueText: usesStyles ? model.look.name : model.control.label(for: value),
                    diameter: diameter, press: press) { position in
            if usesStyles {
                model.look = looks[Int((position * Double(looks.count - 1)).rounded())]
            } else {
                model.set(model.control, position: position)
            }
        } center: {
            ShutterKey(press: $press, isStop: model.countdown != nil || model.isFilming, isFilm: model.mode == .film) { model.shutterPressed() }
                .disabled(model.status != .ready || model.isCapturing)
                .accessibilityIdentifier("sluiter")
                .accessibilityLabel(shutterLabel)
                .overlay {
                    Circle().trim(from: 0, to: model.exposed)
                        .stroke(Color.signal, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .padding(-diameter * 0.012)
                        .animation(.linear(duration: 0.3), value: model.exposed)
                        .allowsHitTesting(false)
                }
        }
        .disabled(isBusy && model.countdown == nil)
    }

    private var shutterLabel: String {
        if model.countdown != nil { return "Stop timer" }
        if model.isFilming { return "Stop film" }
        return model.mode == .film ? "Start film" : "Maak foto"
    }

    /// Opent de laatste opname, of de fotobibliotheek als die er niet is.
    private func openLast() {
        if let clip = model.lastFilm { playing = clip } else if let shot = model.lastShot { editor = shot } else { picksPhoto = true }
    }

    /// Tik voor de laatste foto, vasthouden voor de fotobibliotheek.
    private var album: some View {
        Menu {
            if let clip = model.lastFilm {
                Button("Laatste film bekijken", systemImage: "play") { playing = clip }
            }
            if let shot = model.lastShot {
                Button("Laatste foto bewerken", systemImage: "slider.horizontal.3") { editor = shot }
            }
            Button("Kies uit fotobibliotheek", systemImage: "photo.on.rectangle") { picksPhoto = true }
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.plate)
                if let thumbnail = model.thumbnail {
                    Image(uiImage: thumbnail).resizable().scaledToFill()
                } else {
                    Image(systemName: "photo.on.rectangle").font(.system(size: 19, weight: .semibold))
                }
                if model.pending > 0 {
                    Color.black.opacity(0.45)
                    ProgressView().tint(.white)
                }
            }
            .frame(width: 54, height: 54)
            .clipShape(.rect(cornerRadius: 12, style: .continuous))
            .upright(model.attitude)
            .frame(width: 64)
            .contentShape(.rect)
        } primaryAction: {
            openLast()
        }
        .menuStyle(.button)
        .buttonStyle(PressStyle())
        .accessibilityIdentifier("album")
        .accessibilityLabel(model.lastFilm != nil ? "Laatste film bekijken"
                            : (model.lastShot == nil ? "Foto kiezen" : "Laatste foto bewerken"))
    }
}

/// Verdeelt het scherm: de foto zo groot mogelijk, de ring nooit kleiner dan goed te draaien is.
struct DeckLayout {
    static let row: CGFloat = 44, gap: CGFloat = 6
    /// Ruimte onder de ring, ook op een iPhone zonder rand onderaan.
    static let margin: CGFloat = 8

    let photo: CGSize
    let dial: CGFloat

    init(size: CGSize) {
        let fixed = Self.row + Self.gap + 32 + Self.margin
        let height = max(0, min(size.width * 4 / 3, size.height - fixed - 156))
        photo = CGSize(width: height * 3 / 4, height: height)
        dial = min(max(size.height - height - fixed - 2, 150), 192)
    }
}

/// Waterpas: valt samen tot één lijn zodra de camera recht staat.
private struct LevelLine: View {
    let tilt: Double
    let upright: Double

    var body: some View {
        let isLevel = abs(tilt) < 0.75
        Capsule().fill(isLevel ? Color.signal : .white.opacity(0.8))
            .frame(height: isLevel ? 2 : 1)
            .rotationEffect(.degrees(isLevel ? 0 : -tilt))
            .rotationEffect(.degrees(upright))
            .shadow(color: .black.opacity(0.4), radius: 1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .sensoryFeedback(.alignment, trigger: isLevel) { _, now in now }
    }
}

private extension View {
    /// Draait mee als je de iPhone kantelt.
    func upright(_ attitude: Attitude) -> some View {
        rotationEffect(.degrees(attitude.upright)).animation(.spring(duration: 0.35), value: attitude.upright)
    }
}

/// Volumeknoppen en Camera Control maken een foto. Vereist iOS 18.
private struct HardwareShutter: ViewModifier {
    let isEnabled: Bool
    let action: () -> Void

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onCameraCaptureEvent(isEnabled: isEnabled) { event in
                if event.phase == .ended { action() }
            }
        } else {
            content
        }
    }
}
