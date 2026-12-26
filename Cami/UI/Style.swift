import SwiftUI

/// Zwarte behuizing met ivoren opdruk. Rood is er voor één ding: wat jij zelf hebt ingesteld.
extension Color {
    static let deck = Color(red: 0.043, green: 0.043, blue: 0.047)
    static let plate = Color(red: 0.11, green: 0.11, blue: 0.118)
    static let ivory = Color(red: 0.937, green: 0.925, blue: 0.894)
    static let dim = Color(red: 0.6, green: 0.588, blue: 0.565)
    static let signal = Color(red: 1, green: 0.353, blue: 0.212)
}

/// Dimt bij het indrukken, met klik en trilling.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { PressBody(configuration: configuration) }
}

/// Eigen view, zodat de aan/uit-stand ook doorkomt als een andere stijl hierop voortbouwt.
private struct PressBody: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .opacity(!isEnabled ? 0.35 : (configuration.isPressed ? 0.6 : 1))
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, pressed in
                if pressed { Tactile.shared.keyDown() } else { Tactile.shared.keyUp() }
            }
    }
}

/// Toets op de behuizing. Aan is ivoor.
struct KeyStyle: ButtonStyle {
    var isOn = false
    var width: CGFloat? = 64

    func makeBody(configuration: Configuration) -> some View {
        PressStyle().makeBody(configuration: configuration)
            .font(.system(size: 14, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, width == nil ? 16 : 4)
            .frame(width: width, height: 40)
            .foregroundStyle(isOn ? Color.deck : .ivory)
            .background(isOn ? Color.ivory : .plate, in: .rect(cornerRadius: 12))
            .padding(.vertical, 2)
            .contentShape(.rect)
    }
}

/// Ronde knop over het zoekerbeeld.
struct LensStyle: ButtonStyle {
    var isOn = false
    var isBare = false

    func makeBody(configuration: Configuration) -> some View {
        PressStyle().makeBody(configuration: configuration)
            .font(.system(size: 14, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(isOn ? Color.deck : .white)
            .shadow(color: .black.opacity(isBare ? 0.7 : 0), radius: 2)
            .padding(.horizontal, 10)
            .frame(minWidth: 40, minHeight: 40)
            .background(isOn ? Color.ivory : .black.opacity(isBare ? 0 : 0.42), in: .capsule)
            .padding(2)
            .contentShape(.rect)
    }
}

/// Naam met waarde. Rood betekent: door jou ingesteld.
struct Readout: View {
    let title: String
    let value: String
    let isSelected: Bool
    var isManual = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Text(title).font(.system(size: 11, weight: .medium))
                    .foregroundStyle(isSelected ? Color.ivory : .dim)
                Text(value).font(.system(size: 15, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(isManual ? Color.signal : (isSelected ? .white : .ivory.opacity(0.75)))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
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
            context.stroke(path, with: .color(.white.opacity(0.28)), lineWidth: 0.5)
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
