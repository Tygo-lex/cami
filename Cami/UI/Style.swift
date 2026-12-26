import SwiftUI

extension Color {
    static let bottle = Color(red: 0.055, green: 0.165, blue: 0.15)
    static let moss = Color(red: 0.11, green: 0.255, blue: 0.23)
    static let chalk = Color(red: 0.945, green: 0.937, blue: 0.89)
    static let tangerine = Color(red: 1, green: 0.48, blue: 0.24)
}

/// Knop in de bovenbalk met een duidelijke aan-stand.
struct ToggleChip: View {
    let title: String
    let symbol: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .labelStyle(.titleAndIcon)
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(isOn ? Color.bottle : .chalk)
                .background(isOn ? Color.chalk : .moss, in: .rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
