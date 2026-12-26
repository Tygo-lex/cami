import SwiftUI

struct CameraScreen: View {
    @State private var model = CameraModel()
    @State private var aimPoint: CGPoint?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 14) {
            options
            finder
            looks
            controls
            Spacer(minLength: 0)
            bottomBar
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .foregroundStyle(Color.chalk)
        .background {
            LinearGradient(colors: [Color(red: 0.08, green: 0.21, blue: 0.19), .bottle],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .onChange(of: model.shutterCount) { Tactile.shared.shutter() }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active:
                Tactile.shared.prepare()
                Task { await model.activate() }
            case .background: model.deactivate()
            default: break
            }
        }
        .alert("Cami", isPresented: Binding(get: { model.message != nil },
                                            set: { if !$0 { model.message = nil } })) {
            Button("Oké", role: .cancel) {}
        } message: {
            Text(model.message ?? "")
        }
    }

    // MARK: Bovenbalk

    private var options: some View {
        HStack(spacing: 8) {
            if model.capabilities.supportsFlash {
                LatchKey(title: "Flits", symbol: "bolt.fill", isOn: model.wantsFlash) { model.wantsFlash.toggle() }
            }
            LatchKey(title: model.timerSeconds == 0 ? "Timer" : "\(model.timerSeconds) s",
                       symbol: "timer", isOn: model.timerSeconds > 0) {
                model.timerSeconds = [0: 3, 3: 10][model.timerSeconds] ?? 0
            }
            LatchKey(title: "Raster", symbol: "grid", isOn: model.showsGrid) { model.showsGrid.toggle() }
            if model.capabilities.supportsRAW {
                LatchKey(title: "RAW", symbol: "square.stack.3d.up", isOn: model.wantsRAW) { model.wantsRAW.toggle() }
            }
        }
    }

    // MARK: Zoeker

    private var finder: some View {
        Color.black
            .aspectRatio(3 / 4, contentMode: .fit)
            .overlay {
                GeometryReader { geometry in
                    ZStack {
                        Viewfinder(frames: model.frames, look: model.look)
                            .onTapGesture { point in
                                guard model.status == .ready else { return }
                                aimPoint = point
                                model.aim(x: point.x / geometry.size.width, y: point.y / geometry.size.height)
                            }
                            .accessibilityLabel("Zoeker")
                        if model.showsGrid { GridLines().allowsHitTesting(false) }
                        if let aimPoint {
                            Circle()
                                .stroke(Color.tangerine, lineWidth: 2)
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
                                .font(.system(size: 120, weight: .bold))
                                .monospacedDigit()
                                .shadow(radius: 12)
                                .allowsHitTesting(false)
                        }
                        Color.black
                            .opacity(model.isCapturing ? 0.5 : 0)
                            .allowsHitTesting(false)
                        statusView
                    }
                }
            }
            .clipShape(.rect(cornerRadius: 22))
            .padding(5)
            .background(Color.black.opacity(0.5), in: .rect(cornerRadius: 27))
            .overlay {
                RoundedRectangle(cornerRadius: 27)
                    .strokeBorder(LinearGradient(colors: [.black.opacity(0.6), .chalk.opacity(0.22)],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: 1.5)
            }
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
                .buttonStyle(.borderedProminent)
                .tint(.tangerine)
                .foregroundStyle(Color.bottle)
            }
            .multilineTextAlignment(.center)
            .padding(24)
        case .failed(let text):
            VStack(spacing: 16) {
                Text(text).multilineTextAlignment(.center)
                Button("Probeer opnieuw") { Task { await model.activate() } }
                    .buttonStyle(.bordered)
            }
            .padding(24)
        }
    }

    // MARK: Stijlen

    private var looks: some View {
        // Als de toetsenrij van een oude radio: één toets blijft ingedrukt.
        HStack(spacing: 4) {
            ForEach(Look.all) { look in
                LatchKey(title: look.name, isOn: look == model.look) { model.look = look }
            }
        }
    }

    // MARK: Handbediening

    private var controls: some View {
        VStack(spacing: 10) {
            HStack(spacing: 4) {
                ForEach(CameraControl.allCases.filter { model.capabilities.scales[$0] != nil }) { control in
                    controlButton(control)
                }
            }
            if let scale = model.capabilities.scales[model.control] {
                let value = model.value(of: model.control) ?? scale.range.lowerBound
                HStack(spacing: 10) {
                    ThumbWheel(label: model.control.title,
                          valueText: model.control.label(for: value),
                          position: scale.position(of: value),
                          isActive: model.isManual(model.control)) {
                        model.set(model.control, position: $0)
                    }
                    .id(model.control)
                    Button { model.setAuto(model.control) } label: {
                        VStack(spacing: 6) {
                            Text("Auto").font(.footnote.weight(.semibold))
                            Lamp(isOn: !model.isManual(model.control))
                        }
                        .frame(width: 54, height: 50)
                    }
                        .buttonStyle(KeyStyle(latched: !model.isManual(model.control)))
                        .disabled(!model.isManual(model.control))
                }
            }
        }
    }

    private func controlButton(_ control: CameraControl) -> some View {
        let selected = control == model.control
        return Button {
            Tactile.shared.keyDown()
            model.control = control
        } label: {
            VStack(spacing: 2) {
                Text(control.title).font(.caption)
                Text(model.value(of: control).map(control.label) ?? "Auto")
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(model.isManual(control) ? Color.tangerine : .chalk)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(selected ? Color.black.opacity(0.4) : .clear, in: .rect(cornerRadius: 12))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Onderbalk

    private var bottomBar: some View {
        HStack(spacing: 16) {
            Group {
                if let thumbnail = model.thumbnail {
                    Image(uiImage: thumbnail).resizable().scaledToFill()
                        .accessibilityLabel("Laatste foto, bewaard")
                } else {
                    Color.moss.accessibilityHidden(true)
                }
            }
            .frame(width: 64, height: 64)
            .clipShape(.rect(cornerRadius: 14))

            Button { model.shutterPressed() } label: {
                // Holle kap waar je duim in valt.
                Capsule()
                    .fill(LinearGradient(colors: [.black.opacity(0.22), .white.opacity(0.18)],
                                         startPoint: .top, endPoint: .bottom))
                    .padding(9)
                    .overlay {
                        if model.countdown != nil {
                            Text("Stop").font(.headline).foregroundStyle(Color.bottle)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 62)
            }
            .buttonStyle(KeyStyle(cap: .tangerine, ink: .bottle, depth: 11, radius: 31))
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
                    Text(model.lens.label).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                }
                .frame(width: 64, height: 64)
            }
            .menuStyle(.button)
            .buttonStyle(KeyStyle(radius: 14))
            .accessibilityLabel("Lens, \(model.lens.label)")
            .disabled(model.lenses.isEmpty)
        }
    }
}

private struct GridLines: View {
    var body: some View {
        Canvas { context, size in
            var path = Path()
            for i in 1...2 {
                let x = size.width * CGFloat(i) / 3, y = size.height * CGFloat(i) / 3
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(path, with: .color(.white.opacity(0.35)), lineWidth: 0.75)
        }
        .accessibilityHidden(true)
    }
}
