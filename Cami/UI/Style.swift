import SwiftUI

extension Color {
    static let bottle = Color(red: 0.055, green: 0.165, blue: 0.15)
    static let moss = Color(red: 0.11, green: 0.255, blue: 0.23)
    static let chalk = Color(red: 0.945, green: 0.937, blue: 0.89)
    static let tangerine = Color(red: 1, green: 0.48, blue: 0.24)
    static let wheelLight = Color(red: 0.4, green: 0.55, blue: 0.51)
    static let wheelDark = Color(red: 0.07, green: 0.16, blue: 0.145)
}

/// Fysieke toets: een kap die in een sokkel zakt. Een vergrendelde toets blijft half ingedrukt.
struct KeyStyle: ButtonStyle {
    var cap = Color.moss
    var ink = Color.chalk
    var latched = false
    var depth: CGFloat = 6
    var radius: CGFloat = 12
    var usesFeedback = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let sink = configuration.isPressed ? depth : (latched ? depth * 0.7 : 0)
        let shape = RoundedRectangle(cornerRadius: radius)
        configuration.label
            .foregroundStyle(ink)
            .background {
                shape.fill(cap)
                    .overlay {
                        shape.fill(LinearGradient(colors: [.white.opacity(latched ? 0.02 : 0.16), .clear, .black.opacity(0.14)],
                                                  startPoint: .top, endPoint: .bottom))
                    }
                    .overlay {
                        shape.strokeBorder(LinearGradient(colors: [.white.opacity(latched ? 0.08 : 0.35), .clear],
                                                          startPoint: .top, endPoint: .center), lineWidth: 1)
                    }
            }
            .offset(y: sink)
            .padding(.bottom, depth)
            .background {
                // De sokkel blijft staan, zodat de slag zichtbaar is.
                shape.fill(cap)
                    .overlay { shape.fill(Color.black.opacity(0.5)) }
                    .padding(.top, depth)
                    .shadow(color: .black.opacity(0.45), radius: 3, y: 2)
            }
            .contentShape(.rect)
            .animation(reduceMotion ? nil : .spring(duration: 0.18, bounce: 0.35), value: sink)
            .onChange(of: configuration.isPressed) { _, pressed in
                guard usesFeedback else { return }
                if pressed { Tactile.shared.keyDown() } else { Tactile.shared.keyUp() }
            }
    }
}

/// Lampje dat laat zien of een toets aan staat.
struct Lamp: View {
    let isOn: Bool

    var body: some View {
        Capsule()
            .fill(isOn ? Color.tangerine : .black.opacity(0.4))
            .frame(width: 16, height: 4)
            .shadow(color: isOn ? .tangerine.opacity(0.9) : .clear, radius: 4)
    }
}

/// Toets met lampje die ingedrukt blijft zolang de functie aan staat.
struct LatchKey: View {
    let title: String
    var symbol: String?
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                HStack(spacing: 5) {
                    if let symbol { Image(systemName: symbol) }
                    Text(title)
                }
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                Lamp(isOn: isOn)
            }
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: 46)
        }
        .buttonStyle(KeyStyle(latched: isOn))
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
