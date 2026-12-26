import AVKit
import PhotosUI
import SwiftUI

struct CameraScreen: View {
    @State private var model = CameraModel()
    @State private var showsStyles = true
    @State private var aimPoint: CGPoint?
    @State private var editor: EditorInput?
    @State private var picksPhoto = false
    @State private var showsCredits = false
    @State private var pickedPhoto: PhotosPickerItem?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 0) {
            topBar.padding(.horizontal, 12)
            finder.padding(.horizontal, 12).padding(.top, 10)
            readouts.padding(.horizontal, 12).padding(.top, 10)
            slot.frame(height: 66).padding(.top, 6)
            Spacer(minLength: 8)
            bottomBar.padding(.horizontal, 28)
            Spacer(minLength: 4)
        }
        .foregroundStyle(Color.ink)
        .background(BodyBackground())
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .onChange(of: model.shutterCount) { Tactile.shared.shutter() }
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
        switch demo {
        case "lang":
            model.mode = .long
        case "nacht":
            model.showNight()
        case "ruw":
            model.wantsRough = true
            model.look = model.library.looks.first { $0.id == "linnen" } ?? .pure
        case "bronnen":
            showsCredits = true
        case "wiel":
            showsStyles = false
            model.control = .shutter
            model.set(.shutter, position: 0.52)
        case "editor", "aanpassen", "uitsnede":
            guard let data = DemoScene.data() else { return }
            editor = EditorInput(data: data, look: model.library.looks.first { $0.id == "polder" } ?? .pure)
        default:
            break
        }
    }
    #else
    private var editorTab: EditorScreen.Tab { .style }
    #endif

    // MARK: Bovenbalk

    private var topBar: some View {
        HStack {
            Button { model.wantsFlash.toggle() } label: {
                Image(systemName: model.wantsFlash ? "bolt.fill" : "bolt.slash").font(.title3)
            }
            .buttonStyle(FlatStyle(padding: 0))
            .disabled(!model.capabilities.supportsFlash || model.mode != .photo)
            .accessibilityLabel("Flits")
            .accessibilityValue(model.wantsFlash ? "Aan" : "Uit")
            Spacer()
            SlideSwitch(options: ShootingMode.allCases, selection: $model.mode, title: \.rawValue)
                .frame(width: 168)
                .disabled(isBusy)
            Spacer()
            Menu {
                Picker("Timer", selection: $model.timerSeconds) {
                    Text("Geen timer").tag(0)
                    Text("Timer 3 seconden").tag(3)
                    Text("Timer 10 seconden").tag(10)
                }
                Toggle("Raster", systemImage: "grid", isOn: $model.showsGrid)
                if model.capabilities.supportsRAW {
                    Toggle("RAW bewaren (stand Foto)", isOn: $model.wantsRAW)
                }
                Button("Bronnen", systemImage: "info.circle") { showsCredits = true }
            } label: {
                Image(systemName: "slider.horizontal.3").font(.title3).frame(width: 44, height: 44).contentShape(.rect)
            }
            .accessibilityLabel("Instellingen")
        }
        .frame(height: 44)
    }

    private var isBusy: Bool { model.isCapturing || model.countdown != nil }

    /// Wat er aan staat zonder dat je het menu hoeft te openen.
    private var activeNotes: String {
        var notes: [String] = []
        if model.timerSeconds > 0 { notes.append("Timer \(model.timerSeconds) s") }
        if model.wantsRAW, model.capabilities.supportsRAW, model.mode == .photo { notes.append("RAW") }
        return notes.joined(separator: "  ")
    }

    // MARK: Zoeker

    private var finder: some View {
        Color.black
            .aspectRatio(3 / 4, contentMode: .fit)
            .overlay {
                GeometryReader { geometry in
                    ZStack {
                        Viewfinder(frames: model.frames, recipe: EditRecipe(look: model.look))
                            .onTapGesture { point in
                                guard model.status == .ready else { return }
                                aimPoint = point
                                model.aim(x: point.x / geometry.size.width, y: point.y / geometry.size.height)
                            }
                            .accessibilityLabel("Zoeker")
                        if model.showsGrid { GridLines() }
                        if let aimPoint {
                            Circle()
                                .stroke(Color.white, lineWidth: 1.5)
                                .frame(width: 64, height: 64)
                                .position(aimPoint)
                                .allowsHitTesting(false)
                                .task(id: "\(aimPoint)") {
                                    try? await Task.sleep(for: .seconds(1.2))
                                    if !Task.isCancelled { self.aimPoint = nil }
                                }
                        }
                        if let count = model.countdown {
                            Text("\(count)")
                                .font(.system(size: 120, weight: .medium))
                                .monospacedDigit()
                                .shadow(color: .black.opacity(0.4), radius: 8)
                                .allowsHitTesting(false)
                        }
                        Color.black
                            .opacity(model.isCapturing && model.progress == nil ? 0.5 : 0)
                            .allowsHitTesting(false)
                        if let progress = model.progress {
                            Text(progress)
                                .font(.headline.monospacedDigit())
                                .padding(.horizontal, 16)
                                .frame(height: 44)
                                .background(Color.black.opacity(0.6), in: .capsule)
                                .allowsHitTesting(false)
                        }
                        if model.status == .ready, !isBusy { finderChoices }
                        statusView
                    }
                }
            }
            .clipShape(.rect(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).stroke(Color.black, lineWidth: 2) }
            .foregroundStyle(.white)
            .layoutPriority(1)
    }

    private var finderChoices: some View {
        VStack {
            if model.mode == .long {
                HStack(spacing: 4) {
                    ForEach([2, 4, 8], id: \.self) { seconds in
                        Button("\(seconds) s") { model.longSeconds = seconds }
                            .buttonStyle(ChipStyle(isOn: seconds == model.longSeconds))
                            .accessibilityLabel("\(seconds) seconden belichten")
                            .accessibilityAddTraits(seconds == model.longSeconds ? .isSelected : [])
                    }
                }
            }
            if model.mode == .photo {
                HStack(spacing: 4) {
                    if model.offersNight {
                        Button { model.allowsNight.toggle() } label: {
                            Label(model.allowsNight ? "Nacht" : "Nacht uit", systemImage: model.allowsNight ? "moon.fill" : "moon")
                        }
                        .buttonStyle(ChipStyle(isOn: model.allowsNight))
                        .accessibilityLabel("Nachtmodus")
                        .accessibilityValue(model.allowsNight ? "Aan" : "Uit")
                    }
                    if model.offersRough {
                        Button("Ruw") { model.wantsRough.toggle() }
                            .buttonStyle(ChipStyle(isOn: model.wantsRough))
                            .accessibilityHint("Bewaart de natuurlijke ruis van de sensor")
                            .accessibilityAddTraits(model.wantsRough ? .isSelected : [])
                    }
                }
            }
            if !activeNotes.isEmpty {
                Text(activeNotes).font(.footnote.weight(.medium)).shadow(color: .black.opacity(0.6), radius: 2)
                    .padding(.top, model.mode == .long || model.offersRough || model.offersNight ? 0 : 10)
                    .allowsHitTesting(false)
            }
            Spacer()
            if model.lens != .front {
                HStack(spacing: 4) {
                    ForEach(model.lenses.filter { $0 != .front }) { lens in
                        Button(lens.label) { Task { await model.select(lens) } }
                            .buttonStyle(ChipStyle(isOn: lens == model.lens))
                            .accessibilityLabel("Lens \(lens.label)")
                            .accessibilityAddTraits(lens == model.lens ? .isSelected : [])
                    }
                }
            }
        }
        .padding(6)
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
                .buttonStyle(ChipStyle(isOn: true))
            }
            .multilineTextAlignment(.center)
            .padding(24)
        case .failed(let text):
            VStack(spacing: 16) {
                Text(text).multilineTextAlignment(.center)
                Button("Probeer opnieuw") { Task { await model.activate() } }
                    .buttonStyle(ChipStyle(isOn: true))
            }
            .padding(24)
        }
    }

    // MARK: Instellingen

    private var readouts: some View {
        HStack(spacing: 2) {
            Readout(title: "Stijl", value: model.look.name, isSelected: showsStyles) { showsStyles = true }
            ForEach(CameraControl.allCases.filter { model.capabilities.scales[$0] != nil }) { control in
                Readout(title: control.title,
                        value: model.value(of: control).map(control.label) ?? "Auto",
                        isSelected: !showsStyles && control == model.control,
                        isManual: model.isManual(control)) {
                    model.control = control
                    showsStyles = false
                }
            }
        }
    }

    /// Eén plek voor de stijlen of het wiel, zodat de zoeker groot blijft.
    @ViewBuilder private var slot: some View {
        if showsStyles {
            LookStrip(library: model.library, selection: $model.look, message: $model.message,
                      frames: model.frames, isLive: true)
        } else if let scale = model.capabilities.scales[model.control] {
            let value = model.value(of: model.control) ?? scale.range.lowerBound
            ThumbWheel(label: model.control.title,
                       valueText: model.control.label(for: value),
                       position: scale.position(of: value),
                       marks: model.control.marks(on: scale),
                       divisions: model.control.divisions,
                       clearTrailing: model.isManual(model.control) ? 64 : 0,
                       isActive: model.isManual(model.control)) {
                model.set(model.control, position: $0)
            }
            .id(model.control)
            .overlay(alignment: .topTrailing) {
                if model.isManual(model.control) {
                    Button("Auto") { model.setAuto(model.control) }
                        .buttonStyle(ChoiceStyle(isOn: true))
                        .padding(.trailing, 8)
                        .offset(y: -13)
                }
            }
        }
    }

    // MARK: Onderbalk

    private var bottomBar: some View {
        HStack {
            Menu {
                if let shot = model.lastShot {
                    Button("Laatste foto bewerken", systemImage: "slider.horizontal.3") { editor = shot }
                }
                Button("Kies uit fotobibliotheek", systemImage: "photo.on.rectangle") { picksPhoto = true }
            } label: {
                Group {
                    if let thumbnail = model.thumbnail {
                        Image(uiImage: thumbnail).resizable().scaledToFill()
                            .frame(width: 50, height: 50)
                            .clipShape(.rect(cornerRadius: 8))
                            .overlay { RoundedRectangle(cornerRadius: 8).stroke(Color.black.opacity(0.6), lineWidth: 1.5) }
                    } else {
                        Image(systemName: "photo.on.rectangle").font(.title2)
                    }
                }
                .frame(width: 50, height: 50)
                .contentShape(.rect)
            }
            .accessibilityLabel("Foto bewerken")
            .disabled(isBusy)
            Spacer()
            Button { model.shutterPressed() } label: {
                if model.countdown != nil {
                    RoundedRectangle(cornerRadius: 4).fill(.white).frame(width: 22, height: 22)
                }
            }
            .buttonStyle(ShutterStyle())
            .disabled(model.status != .ready || model.isCapturing)
            .accessibilityLabel(model.countdown == nil ? "Maak foto" : "Stop timer")
            Spacer()
            Button { Task { await model.flip() } } label: {
                Image(systemName: "arrow.triangle.2.circlepath").font(.title2).frame(width: 50, height: 50)
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel(model.lens == .front ? "Camera achterop" : "Camera voorop")
            .disabled(isBusy || !model.lenses.contains(.front))
        }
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
