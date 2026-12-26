import SwiftUI

/// Neutrale behuizing: een gekleurde rand zou vertekenen hoe je de kleuren in een foto ziet.
extension Color {
    static let bodyHigh = adaptive(0xDCDEDC, 0x2A2C2B)
    static let bodyLow = adaptive(0xC6C9C7, 0x1C1E1D)
    static let ink = adaptive(0x161817, 0xECEEEC)
    static let muted = adaptive(0x505552, 0x9DA39F)
    static let well = adaptive(0xB0B4B1, 0x101211)
    static let cap = adaptive(0xF3F4F2, 0x474B49)
    /// Ontspanknop.
    static let cobalt = Color(red: 0.16, green: 0.3, blue: 0.88)
    /// Zelf ingestelde waarden.
    static let accent = adaptive(0x1A3CC2, 0x8FA8FF)

    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        func color(_ hex: UInt32) -> UIColor {
            UIColor(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                    blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? color(dark) : color(light) })
    }
}

struct BodyBackground: View {
    var body: some View {
        LinearGradient(colors: [.bodyHigh, .bodyLow], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
    }
}

/// Vlakke bediening die je voelt in plaats van ziet: klik en trilling bij het indrukken.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { PressBody(configuration: configuration) }
}

/// Eigen view, zodat de aan/uit-stand ook doorkomt als een andere stijl hierop voortbouwt.
private struct PressBody: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .opacity(!isEnabled ? 0.4 : (configuration.isPressed ? 0.6 : 1))
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, pressed in
                if pressed { Tactile.shared.keyDown() } else { Tactile.shared.keyUp() }
            }
    }
}

/// Tekst- of pictogramknop. De hoofdactie krijgt een vulling.
struct FlatStyle: ButtonStyle {
    var isOn = false
    var padding: CGFloat = 16

    func makeBody(configuration: Configuration) -> some View {
        PressStyle().makeBody(configuration: configuration)
            .font(.subheadline.weight(.medium))
            .lineLimit(1)
            .padding(.horizontal, padding)
            .frame(minWidth: 44, minHeight: 40)
            .foregroundStyle(isOn ? Color.bodyHigh : .ink)
            .background(isOn ? Color.ink : .clear, in: .rect(cornerRadius: 10))
            .contentShape(.rect)
    }
}

/// Keuze in een rij: de gekozen optie is donker en iets zwaarder.
struct ChoiceStyle: ButtonStyle {
    let isOn: Bool

    func makeBody(configuration: Configuration) -> some View {
        PressStyle().makeBody(configuration: configuration)
            .font(.subheadline.weight(isOn ? .semibold : .regular))
            .monospacedDigit()
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(minHeight: 44)
            .foregroundStyle(isOn ? Color.ink : .muted)
            .contentShape(.rect)
    }
}

/// Keuze die over het zoekerbeeld ligt.
struct ChipStyle: ButtonStyle {
    let isOn: Bool

    func makeBody(configuration: Configuration) -> some View {
        PressStyle().makeBody(configuration: configuration)
            .font(.footnote.weight(.medium))
            .monospacedDigit()
            .padding(.horizontal, 12)
            .frame(minHeight: 32)
            .foregroundStyle(isOn ? Color.black : .white)
            .background(isOn ? Color.white : .black.opacity(0.4), in: .capsule)
            .padding(.vertical, 6)
            .contentShape(.rect)
    }
}

/// Schuifschakelaar: tik een stand aan of sleep de schuif erheen.
struct SlideSwitch<Option: Identifiable & Equatable>: View {
    let options: [Option]
    @Binding var selection: Option
    let title: (Option) -> String

    var body: some View {
        GeometryReader { proxy in
            let width = (proxy.size.width - 6) / CGFloat(options.count)
            let index = CGFloat(options.firstIndex(of: selection) ?? 0)
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.well.shadow(.inner(color: .black.opacity(0.35), radius: 1.5, y: 1)))
                RoundedRectangle(cornerRadius: 7)
                    .fill(Color.cap)
                    .shadow(color: .black.opacity(0.35), radius: 1, y: 1)
                    .frame(width: width)
                    .padding(.vertical, 3)
                    .offset(x: 3 + index * width)
                    .animation(.easeOut(duration: 0.14), value: index)
                HStack(spacing: 0) {
                    ForEach(options) { option in
                        Text(title(option))
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .foregroundStyle(option == selection ? Color.ink : .ink.opacity(0.72))
                            .frame(width: width)
                            .accessibilityElement()
                            .accessibilityLabel(title(option))
                            .accessibilityAddTraits(option == selection ? [.isButton, .isSelected] : .isButton)
                            .accessibilityAction { choose(option) }
                    }
                }
                .padding(.horizontal, 3)
            }
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let place = Int((drag.location.x - 3) / width)
                choose(options[min(max(place, 0), options.count - 1)])
            })
        }
        .frame(height: 38)
    }

    private func choose(_ option: Option) {
        guard option != selection else { return }
        Tactile.shared.keyDown()
        selection = option
    }
}

/// De ontspanknop: een kobaltblauwe kap die in zijn ring zakt.
struct ShutterStyle: ButtonStyle {
    private let depth: CGFloat = 5

    func makeBody(configuration: Configuration) -> some View {
        let sink = configuration.isPressed ? depth : 0
        ZStack {
            Circle().fill(Color.well.shadow(.inner(color: .black.opacity(0.5), radius: 2, y: 2)))
            // Zijkant van de kap.
            Circle().fill(Color.cobalt).overlay { Circle().fill(.black.opacity(0.45)) }
                .padding(7)
                .offset(y: 2.5)
            Circle()
                .fill(LinearGradient(colors: [.black.opacity(0.22), .clear], startPoint: .top, endPoint: .bottom))
                .background(Color.cobalt, in: .circle)
                .overlay { configuration.label }
                .padding(7)
                .offset(y: sink - 2.5)
        }
        .frame(width: 80, height: 80)
        .contentShape(.circle)
        .animation(.easeOut(duration: 0.08), value: sink)
        .onChange(of: configuration.isPressed) { _, pressed in
            if pressed { Tactile.shared.keyDown() } else { Tactile.shared.keyUp() }
        }
    }
}

/// Naam met waarde. Blauw betekent: door jou ingesteld.
struct Readout: View {
    let title: String
    let value: String
    let isSelected: Bool
    var isManual = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Text(title)
                    .font(.caption.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Color.ink : .muted)
                Text(value)
                    .font(.subheadline.weight(isSelected ? .semibold : .medium))
                    .monospacedDigit()
                    .foregroundStyle(isManual ? Color.accent : (isSelected ? .ink : .muted))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

struct GridLines: View {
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
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension View {
    func messageAlert(_ message: Binding<String?>) -> some View {
        alert("Cami", isPresented: Binding(get: { message.wrappedValue != nil },
                                           set: { if !$0 { message.wrappedValue = nil } })) {
            Button("Oké", role: .cancel) {}
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}
