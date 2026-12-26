import SwiftUI

extension Color {
    static let bottle = Color(red: 0.055, green: 0.125, blue: 0.115)
    static let moss = Color(red: 0.105, green: 0.195, blue: 0.18)
    static let chalk = Color(red: 0.945, green: 0.937, blue: 0.89)
    static let tangerine = Color(red: 1, green: 0.48, blue: 0.24)
    static let wheelBand = Color(red: 0.13, green: 0.235, blue: 0.215)
    static let wheelLight = Color(red: 0.38, green: 0.5, blue: 0.47)
    static let wheelDark = Color(red: 0.06, green: 0.13, blue: 0.12)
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

/// Tekst- of pictogramknop. Aan is een lichte vulling.
struct FlatStyle: ButtonStyle {
    var isOn = false
    var padding: CGFloat = 16

    func makeBody(configuration: Configuration) -> some View {
        PressStyle().makeBody(configuration: configuration)
            .font(.subheadline.weight(.medium))
            .lineLimit(1)
            .padding(.horizontal, padding)
            .frame(minWidth: 44, minHeight: 44)
            .foregroundStyle(isOn ? Color.bottle : .chalk)
            .background(isOn ? Color.chalk : .clear, in: .rect(cornerRadius: 8))
            .contentShape(.rect)
    }
}

/// De ontspanknop: een holle kap die echt in zijn sokkel zakt.
struct ShutterStyle: ButtonStyle {
    private let depth: CGFloat = 8

    func makeBody(configuration: Configuration) -> some View {
        let sink = configuration.isPressed ? depth : 0
        configuration.label
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background {
                Capsule().fill(Color.tangerine)
                    .overlay {
                        Capsule()
                            .fill(LinearGradient(colors: [.black.opacity(0.2), .black.opacity(0.04)],
                                                 startPoint: .top, endPoint: .bottom))
                            .padding(8)
                    }
            }
            .offset(y: sink)
            .padding(.bottom, depth)
            .background {
                Capsule().fill(Color.tangerine)
                    .overlay { Capsule().fill(Color.black.opacity(0.5)) }
                    .padding(.top, depth)
            }
            .contentShape(.capsule)
            .animation(.easeOut(duration: 0.08), value: sink)
            .onChange(of: configuration.isPressed) { _, pressed in
                if pressed { Tactile.shared.keyDown() } else { Tactile.shared.keyUp() }
            }
    }
}

/// Naam met waarde. Oranje betekent: door jou ingesteld.
struct Readout: View {
    let title: String
    let value: String
    let isSelected: Bool
    var isManual = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Text(title).font(.caption)
                Text(value)
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(isManual ? Color.tangerine : .chalk)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(isSelected ? Color.moss : .clear, in: .rect(cornerRadius: 8))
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
