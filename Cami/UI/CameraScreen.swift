import PhotosUI
import SwiftUI

struct CameraScreen: View {
    @State private var model = CameraModel()
    @State private var showsStyles = true
    @State private var aimPoint: CGPoint?
    @State private var editor: EditorInput?
    @State private var picksPhoto = false
    @State private var pickedPhoto: PhotosPickerItem?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    var body: some View {
        GeometryReader { proxy in
            VStack(spacing: 8) {
                options.padding(.horizontal, 12)
                finder
                readouts.padding(.horizontal, 12)
                slot.frame(height: 62)
                Spacer(minLength: 0)
                bottomBar.padding(.horizontal, 16)
            }
            // Met een thuisbalk mag de onderste rij iets zakken, dat geeft de zoeker ruimte.
            .padding(.bottom, proxy.safeAreaInsets.bottom > 20 ? -12 : 8)
        }
        .foregroundStyle(Color.chalk)
        .background(Color.bottle.ignoresSafeArea())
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
        .messageAlert($model.message)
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
            model.cycleLong()
            model.cycleLong()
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

    private var options: some View {
        HStack(spacing: 4) {
            if model.capabilities.supportsFlash {
                option("Flits", isOn: model.wantsFlash) { model.toggleFlash() } label: {
                    Image(systemName: model.wantsFlash ? "bolt.fill" : "bolt.slash")
                }
            }
            option(model.timerSeconds == 0 ? "Timer uit" : "Timer \(model.timerSeconds) seconden",
                   isOn: model.timerSeconds > 0) {
                model.timerSeconds = [0: 3, 3: 10][model.timerSeconds] ?? 0
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "timer")
                    if model.timerSeconds > 0 { Text("\(model.timerSeconds) s").monospacedDigit() }
                }
            }
            option("Raster", isOn: model.showsGrid) { model.showsGrid.toggle() } label: {
                Image(systemName: "grid")
            }
            option(model.longSeconds == 0 ? "Lange belichting uit" : "Lange belichting \(model.longSeconds) seconden",
                   isOn: model.longSeconds > 0) { model.cycleLong() } label: {
                Text(model.longSeconds == 0 ? "Lang" : "Lang \(model.longSeconds) s").monospacedDigit()
            }
            option("Stabiel", isOn: model.wantsStable) { model.toggleStable() } label: { Text("Stabiel") }
            Spacer(minLength: 0)
            if model.capabilities.supportsRAW {
                option("RAW", isOn: model.wantsRAW) { model.toggleRAW() } label: { Text("RAW") }
            }
        }
    }

    private func option(_ name: String, isOn: Bool, action: @escaping () -> Void,
                        @ViewBuilder label: () -> some View) -> some View {
        Button(action: action, label: label)
            .buttonStyle(FlatStyle(isOn: isOn, padding: 8))
            .accessibilityLabel(name)
            .accessibilityAddTraits(isOn ? .isSelected : [])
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
                                .stroke(Color.chalk, lineWidth: 1.5)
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
                                .background(Color.bottle.opacity(0.85), in: .rect(cornerRadius: 8))
                                .allowsHitTesting(false)
                        }
                        statusView
                    }
                }
            }
            .clipped()
            .layoutPriority(1)
    }

    @ViewBuilder private var statusView: some View {
        switch model.status {
        case .ready:
            EmptyView()
        case .starting:
            ProgressView().tint(.chalk)
        case .denied:
            VStack(spacing: 16) {
                Text("Cami heeft toegang tot de camera nodig.")
                Button("Open Instellingen") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .buttonStyle(FlatStyle(isOn: true))
            }
            .multilineTextAlignment(.center)
            .padding(24)
        case .failed(let text):
            VStack(spacing: 16) {
                Text(text).multilineTextAlignment(.center)
                Button("Probeer opnieuw") { Task { await model.activate() } }
                    .buttonStyle(FlatStyle(isOn: true))
            }
            .padding(24)
        }
    }

    // MARK: Instellingen

    private var readouts: some View {
        HStack(spacing: 4) {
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
            HStack(spacing: 8) {
                ThumbWheel(label: model.control.title,
                           valueText: model.control.label(for: value),
                           position: scale.position(of: value),
                           marks: model.control.marks(on: scale),
                           isActive: model.isManual(model.control)) {
                    model.set(model.control, position: $0)
                }
                .id(model.control)
                Button("Auto") { model.setAuto(model.control) }
                    .buttonStyle(FlatStyle(padding: 8))
                    .disabled(!model.isManual(model.control))
            }
            .padding(.leading, 16)
            .padding(.trailing, 8)
        }
    }

    // MARK: Onderbalk

    private var bottomBar: some View {
        HStack(spacing: 16) {
            Menu {
                if let shot = model.lastShot {
                    Button("Laatste foto bewerken", systemImage: "slider.horizontal.3") { editor = shot }
                }
                Button("Kies uit fotobibliotheek", systemImage: "photo.on.rectangle") { picksPhoto = true }
            } label: {
                Group {
                    if let thumbnail = model.thumbnail {
                        Image(uiImage: thumbnail).resizable().scaledToFill()
                    } else {
                        VStack(spacing: 4) {
                            Image(systemName: "slider.horizontal.3").font(.title3)
                            Text("Bewerk").font(.caption2)
                        }
                    }
                }
                .frame(width: 60, height: 60)
                .clipShape(.rect(cornerRadius: 8))
                .contentShape(.rect)
            }
            .accessibilityLabel("Foto bewerken")
            .disabled(model.isCapturing || model.countdown != nil)

            Button { model.shutterPressed() } label: {
                Text(model.countdown == nil ? "" : "Stop").font(.headline).foregroundStyle(Color.bottle)
            }
            .buttonStyle(ShutterStyle())
            .disabled(model.status != .ready || model.isCapturing)
            .accessibilityLabel(model.countdown == nil ? "Maak foto" : "Stop timer")

            Menu {
                ForEach(model.lenses) { lens in
                    Button { Task { await model.select(lens) } } label: {
                        if lens == model.lens {
                            Label(lens.label, systemImage: "checkmark")
                        } else {
                            Text(lens.label)
                        }
                    }
                }
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: "camera.aperture").font(.title3)
                    Text(model.lens.label).font(.caption2).lineLimit(1)
                }
                .frame(width: 60, height: 60)
                .contentShape(.rect)
            }
            .accessibilityLabel("Lens, \(model.lens.label)")
            .disabled(model.lenses.isEmpty)
        }
    }
}
