import SwiftUI

struct EditorScreen: View {
    enum Tab: String, CaseIterable, Identifiable {
        case style = "Stijl", adjust = "Aanpassen", crop = "Uitsnede"
        var id: String { rawValue }
    }

    let library: LookLibrary
    @State private var model: EditorModel
    @State private var tab: Tab
    @State private var adjustment = Adjustment.exposure
    @State private var showsOriginal = false
    @State private var dragStart: CGPoint?
    @State private var asksToDiscard = false
    @Environment(\.dismiss) private var dismiss

    init(input: EditorInput, library: LookLibrary, tab: Tab = .style) {
        self.library = library
        _model = State(initialValue: EditorModel(input: input))
        _tab = State(initialValue: tab)
    }

    var body: some View {
        VStack(spacing: 12) {
            topBar
            picture.frame(maxWidth: .infinity, maxHeight: .infinity)
            panel.frame(height: 132, alignment: .bottom)
            tabs
        }
        .padding(.bottom, 8)
        .foregroundStyle(Color.chalk)
        .background(Color.bottle.ignoresSafeArea())
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .task { await model.load() }
        .interactiveDismissDisabled()
        .confirmationDialog("Bewerking weggooien?", isPresented: $asksToDiscard, titleVisibility: .visible) {
            Button("Weggooien", role: .destructive) { dismiss() }
            Button("Verder bewerken", role: .cancel) {}
        }
        .messageAlert($model.message)
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            Button("Sluiten") { if model.isChanged { asksToDiscard = true } else { dismiss() } }
                .buttonStyle(FlatStyle())
            Spacer()
            Button("Herstel") { model.reset() }
                .buttonStyle(FlatStyle())
                .disabled(!model.isChanged)
            Button {
                Task { if await model.save() { dismiss() } }
            } label: {
                if model.isSaving { ProgressView().tint(.bottle) } else { Text("Bewaar kopie") }
            }
            .buttonStyle(FlatStyle(isOn: true))
            .disabled(model.size == nil || model.isSaving)
        }
        .padding(.horizontal, 16)
    }

    // MARK: Foto

    @ViewBuilder private var picture: some View {
        if let size = model.size {
            let recipe = shownRecipe
            let crop = recipe.framing.cropSize(in: size)
            GeometryReader { proxy in
                Viewfinder(frames: model.frames, recipe: recipe, isLive: false)
                    .overlay { if tab == .crop { GridLines() } }
                    .gesture(pictureDrag(size: size, scale: crop.width / max(proxy.size.width, 1)))
            }
            .aspectRatio(crop.width / crop.height, contentMode: .fit)
            .accessibilityElement()
            .accessibilityLabel("Foto")
            .accessibilityHint(tab == .crop ? "Sleep om de uitsnede te verschuiven" : "Houd vast om het origineel te zien")
        } else if model.message == nil {
            ProgressView().tint(.chalk)
        }
    }

    private var shownRecipe: EditRecipe {
        showsOriginal ? EditRecipe(framing: model.recipe.framing) : model.recipe
    }

    /// In de uitsnede verschuif je het beeld, daarbuiten toont vasthouden het origineel.
    private func pictureDrag(size: CGSize, scale: Double) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { drag in
                guard tab == .crop else {
                    showsOriginal = true
                    return
                }
                let start = dragStart ?? model.recipe.framing.offset
                dragStart = start
                let delta = CGSize(width: drag.translation.width * scale, height: drag.translation.height * scale)
                model.recipe.framing.offset = model.recipe.framing.moved(from: start, by: delta, in: size)
            }
            .onEnded { _ in
                showsOriginal = false
                dragStart = nil
            }
    }

    // MARK: Bediening

    @ViewBuilder private var panel: some View {
        switch tab {
        case .style:
            VStack(spacing: 8) {
                LookStrip(library: library, selection: $model.recipe.look, message: $model.message,
                          frames: model.frames, isLive: false)
                    .id(model.size == nil)
                wheel("Sterkte", ControlScale(range: 0...100), value: model.recipe.strength * 100) {
                    model.recipe.strength = $0 / 100
                }
                .disabled(model.recipe.look == .pure)
                .opacity(model.recipe.look == .pure ? 0.4 : 1)
            }
        case .adjust:
            VStack(spacing: 8) {
                ScrollView(.horizontal) {
                    HStack(spacing: 4) {
                        ForEach(Adjustment.allCases) { item in
                            let value = model.recipe.values[item] ?? 0
                            Readout(title: item.title, value: Self.text(value), isSelected: item == adjustment,
                                    isManual: value.rounded() != 0) { adjustment = item }
                                .frame(minWidth: 72)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .scrollIndicators(.hidden)
                wheel(adjustment.title, adjustment.scale, value: model.recipe.values[adjustment] ?? 0) {
                    // Bij nul even vasthouden, zodat je makkelijk terugkeert.
                    model.recipe.values[adjustment] = abs($0) < 1 ? 0 : $0
                }
                .id(adjustment)
            }
        case .crop:
            VStack(spacing: 8) {
                HStack(spacing: 4) {
                    ForEach(CropRatio.allCases) { ratio in
                        Button(ratio.title) {
                            model.recipe.framing.ratio = ratio
                            model.recipe.framing.offset = .zero
                        }
                        .buttonStyle(FlatStyle(isOn: ratio == model.recipe.framing.ratio, padding: 8))
                        .accessibilityAddTraits(ratio == model.recipe.framing.ratio ? .isSelected : [])
                    }
                    Spacer(minLength: 0)
                    Button {
                        model.recipe.framing.quarterTurns = (model.recipe.framing.quarterTurns + 1) % 4
                        model.recipe.framing.offset = .zero
                    } label: {
                        Image(systemName: "rotate.right")
                    }
                    .buttonStyle(FlatStyle(padding: 12))
                    .accessibilityLabel("Kwartslag draaien")
                }
                .padding(.horizontal, 16)
                let scale = ControlScale(range: -15...15)
                ThumbWheel(label: "Kantelen", valueText: Self.degrees(model.recipe.framing.angle),
                           position: scale.position(of: model.recipe.framing.angle),
                           marks: stride(from: -15.0, through: 15, by: 5).map {
                               WheelMark(position: scale.position(of: $0), text: "\(Int($0))°")
                           }, isActive: model.recipe.framing.angle != 0) {
                    let value = scale.value(at: $0)
                    model.recipe.framing.angle = abs(value) < 0.15 ? 0 : value
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func wheel(_ title: String, _ scale: ControlScale, value: Double,
                       onChange: @escaping (Double) -> Void) -> some View {
        ThumbWheel(label: title, valueText: Self.text(value), position: scale.position(of: value),
                   marks: stride(from: scale.range.lowerBound, through: scale.range.upperBound, by: 25).map {
                       WheelMark(position: scale.position(of: $0), text: Self.text($0))
                   }, isActive: value.rounded() != 0) { onChange(scale.value(at: $0)) }
            .padding(.horizontal, 16)
    }

    private static func text(_ value: Double) -> String {
        let number = Int(value.rounded())
        return number > 0 ? "+\(number)" : "\(number)"
    }

    private static func degrees(_ value: Double) -> String {
        String(format: "%.1f°", value).replacingOccurrences(of: ".", with: ",")
    }

    private var tabs: some View {
        HStack(spacing: 4) {
            ForEach(Tab.allCases) { item in
                Button { tab = item } label: { Text(item.rawValue).frame(maxWidth: .infinity) }
                    .buttonStyle(FlatStyle(isOn: item == tab))
                    .accessibilityAddTraits(item == tab ? .isSelected : [])
            }
        }
        .padding(.horizontal, 16)
    }
}
