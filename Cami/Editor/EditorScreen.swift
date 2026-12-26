import SwiftUI

struct EditorScreen: View {
    enum Tab: String, CaseIterable, Identifiable {
        case style = "Stijl", adjust = "Beeld", crop = "Kader"
        var id: String { rawValue }
    }

    let library: LookLibrary
    @State private var model: EditorModel
    @State private var tab: Tab
    @State private var adjustment = Adjustment.exposure
    @State private var turnsStrength = false
    @State private var showsStyles = false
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
        GeometryReader { proxy in
            let layout = DeckLayout(size: CGSize(width: proxy.size.width, height: proxy.size.height - 48))
            VStack(spacing: 0) {
                topBar.frame(height: 48)
                picture.frame(maxWidth: .infinity, maxHeight: .infinity)
                choices.frame(height: DeckLayout.row).padding(.top, DeckLayout.gap)
                deck(layout.dial).padding(.bottom, DeckLayout.margin)
            }
        }
        .foregroundStyle(Color.ivory)
        .background(Color.deck.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .task { await model.load() }
        .interactiveDismissDisabled()
        .sheet(isPresented: $showsStyles) {
            StylesScreen(library: library, selection: $model.recipe.look, frames: model.frames)
        }
        .confirmationDialog("Bewerking weggooien?", isPresented: $asksToDiscard, titleVisibility: .visible) {
            Button("Weggooien", role: .destructive) { dismiss() }
            Button("Verder bewerken", role: .cancel) {}
        }
        .messageAlert($model.message)
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            Button("Sluit") { if model.isChanged { asksToDiscard = true } else { dismiss() } }
                .buttonStyle(KeyStyle(width: nil))
            Spacer()
            Button {
                Task { if await model.save() { dismiss() } }
            } label: {
                if model.isSaving { ProgressView().tint(.deck) } else { Text("Bewaar kopie") }
            }
            .buttonStyle(KeyStyle(isOn: true, width: nil))
            .disabled(model.size == nil || model.isSaving)
        }
        .padding(.horizontal, 12)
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
            .clipShape(.rect(cornerRadius: 10, style: .continuous))
            .accessibilityElement()
            .accessibilityLabel("Foto")
            .accessibilityHint(tab == .crop ? "Sleep om de uitsnede te verschuiven" : "Houd vast om het origineel te zien")
        } else if model.message == nil {
            ProgressView().tint(.ivory)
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

    // MARK: Keuzes

    @ViewBuilder private var choices: some View {
        switch tab {
        case .style:
            HStack {
                Readout(title: "Stijl", value: model.recipe.look.name, isSelected: !turnsStrength) {
                    if turnsStrength { turnsStrength = false } else { showsStyles = true }
                }
                Readout(title: "Sterkte", value: "\(Int((model.recipe.strength * 100).rounded()))%", isSelected: turnsStrength,
                        isManual: model.recipe.strength < 1) { turnsStrength = true }
                    .disabled(model.recipe.look == .pure)
            }
            .padding(.horizontal, 64)
        case .adjust:
            ScrollViewReader { scroll in
                ScrollView(.horizontal) {
                    HStack(spacing: 0) {
                        ForEach(Adjustment.allCases) { item in
                            let value = model.recipe.values[item] ?? 0
                            Readout(title: item.title, value: Self.text(value), isSelected: item == adjustment,
                                    isManual: value.rounded() != 0) {
                                adjustment = item
                                withAnimation { scroll.scrollTo(item, anchor: .center) }
                            }
                            .frame(width: 78)
                            .id(item)
                        }
                    }
                    .padding(.horizontal, 8)
                }
                .scrollIndicators(.hidden)
            }
        case .crop:
            HStack(spacing: 0) {
                ForEach(CropRatio.allCases) { ratio in
                    let isOn = ratio == model.recipe.framing.ratio
                    Button {
                        model.recipe.framing.ratio = ratio
                        model.recipe.framing.offset = .zero
                    } label: {
                        Text(ratio.title).font(.system(size: 15, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(isOn ? Color.white : .dim)
                            .frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            .padding(.horizontal, 8)
        }
    }

    // MARK: Behuizing

    private func deck(_ diameter: CGFloat) -> some View {
        dial(diameter)
            .overlay(alignment: .leading) {
                VStack(spacing: 6) {
                    ForEach(Tab.allCases) { item in
                        Button(item.rawValue) { tab = item }
                            .buttonStyle(KeyStyle(isOn: item == tab))
                            .accessibilityAddTraits(item == tab ? .isSelected : [])
                    }
                }
                .padding(.top, 34).padding(.leading, 18)
            }
            .overlay(alignment: .trailing) {
                VStack {
                    if tab == .crop {
                        Button {
                            model.recipe.framing.quarterTurns = (model.recipe.framing.quarterTurns + 1) % 4
                            model.recipe.framing.offset = .zero
                        } label: { Image(systemName: "rotate.right") }
                            .buttonStyle(KeyStyle())
                            .accessibilityLabel("Kwartslag draaien")
                    }
                    Spacer()
                    Button("Herstel") { model.reset() }
                        .buttonStyle(KeyStyle())
                        .disabled(!model.isChanged)
                }
                .padding(.top, 34).padding(.trailing, 18)
            }
    }

    /// Wat de ring nu verdraait.
    private struct Turning {
        var track: DialTrack
        var position: Double
        var title: String
        var text: String
        var isManual = false
        var set: (Double) -> Void
        var reset: () -> Void
    }

    private var turning: Turning {
        switch tab {
        case .style where !turnsStrength || model.recipe.look == .pure:
            let looks = library.looks, last = Double(max(looks.count - 1, 1))
            return Turning(track: .choices(looks.map(\.name)),
                           position: Double(looks.firstIndex(of: model.recipe.look) ?? 0) / last,
                           title: "Stijl", text: model.recipe.look.name,
                           set: { model.recipe.look = looks[Int(($0 * last).rounded())] },
                           reset: { showsStyles = true })
        case .style:
            let scale = ControlScale(range: 0...100), value = model.recipe.strength * 100
            return Turning(track: Self.track(on: scale), position: scale.position(of: value), title: "Sterkte",
                           text: "\(Int(value.rounded()))%", isManual: value < 100,
                           set: { model.recipe.strength = scale.value(at: $0) / 100 },
                           reset: { model.recipe.strength = 1 })
        case .adjust:
            let item = adjustment, value = model.recipe.values[item] ?? 0
            return Turning(track: Self.track(on: item.scale), position: item.scale.position(of: value), title: item.title,
                           text: Self.text(value), isManual: value.rounded() != 0,
                           // Bij nul even vasthouden, zodat je makkelijk terugkeert.
                           set: { let new = item.scale.value(at: $0); model.recipe.values[item] = abs(new) < 1.5 ? 0 : new },
                           reset: { model.recipe.values[item] = 0 })
        case .crop:
            let scale = ControlScale(range: -15...15), value = model.recipe.framing.angle
            let marks = stride(from: -15.0, through: 15, by: 3).map { DialMark(position: scale.position(of: $0), text: "\(Int($0))°") }
            return Turning(track: DialTrack(sweep: 230, marks: marks, divisions: 3, notch: 23.0 / 3),
                           position: scale.position(of: value), title: "Kantelen", text: Self.degrees(value), isManual: value != 0,
                           set: { let new = scale.value(at: $0); model.recipe.framing.angle = abs(new) < 0.2 ? 0 : new },
                           reset: { model.recipe.framing.angle = 0 })
        }
    }

    private func dial(_ diameter: CGFloat) -> some View {
        let turning = turning
        return Dial(track: turning.track, position: turning.position, label: turning.title, valueText: turning.text,
                    diameter: diameter, isCup: true, onTurn: turning.set) {
            Button(action: turning.reset) {
                VStack(spacing: 1) {
                    Text(turning.text).font(.system(size: 23, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(turning.isManual ? Color.signal : .ivory)
                    Text(turning.title).font(.system(size: 11, weight: .medium)).foregroundStyle(Color.dim)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(10)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(.circle)
            }
            .buttonStyle(PressStyle())
            .accessibilityHint(tab == .style && !turnsStrength ? "Opent alle stijlen" : "Zet terug op de beginwaarde")
        }
    }

    /// 1,4 graden draaien per punt, met een klik om de vijf.
    private static func track(on scale: ControlScale) -> DialTrack {
        let low = scale.range.lowerBound, high = scale.range.upperBound
        return DialTrack(sweep: (high - low) * 1.4, marks: stride(from: low, through: high, by: 20).map {
            DialMark(position: scale.position(of: $0), text: text($0))
        }, divisions: 4, notch: 7)
    }

    private static func text(_ value: Double) -> String {
        let number = Int(value.rounded())
        return number > 0 ? "+\(number)" : "\(number)"
    }

    private static func degrees(_ value: Double) -> String {
        String(format: "%.1f°", value).replacingOccurrences(of: ".", with: ",")
    }
}
