import SwiftUI

/// Standaardkorrel voor foto, Ruw en film. De zoeker erboven laat meteen het resultaat zien.
struct GrainScreen: View {
    @Binding var preferences: Preferences
    @Binding var use: GrainUse
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Standaardkorrel").font(.system(size: 22, weight: .bold))
                Spacer()
                Button("Klaar") { dismiss() }.buttonStyle(KeyStyle(isOn: true, width: nil))
            }
            HStack(spacing: 8) {
                ForEach(GrainUse.allCases) { item in
                    Button(item.rawValue) { use = item }
                        .buttonStyle(KeyStyle(isOn: item == use))
                        .accessibilityIdentifier("korrel-\(item.rawValue)")
                        .accessibilityAddTraits(item == use ? .isSelected : [])
                }
                Spacer()
                Button("Herstel") { preferences.resetGrain() }
                    .buttonStyle(KeyStyle(width: nil))
                    .disabled(preferences.hasStandardGrain)
                    .accessibilityIdentifier("korrel-herstel")
            }
            slider("Sterkte", value: $preferences[use].amount, range: 0...100, step: 1,
                   text: preferences[use].amount == 0 ? "Uit" : "\(Int(preferences[use].amount))")
            slider("Grootte", value: $preferences[use].size, range: GrainSetting.sizes, step: 0.1,
                   text: preferences[use].size.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "nl_NL"))) + "×")
                .disabled(preferences[use].amount == 0 && !preferences.usesLookGrain)
            Toggle("Korrel van de stijl meenemen", isOn: $preferences.usesLookGrain)
                .font(.system(size: 15, weight: .medium)).tint(.signal)
        }
        .padding(16)
        .frame(maxHeight: .infinity, alignment: .top)
        .foregroundStyle(Color.ivory)
        .background(Color.deck.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .presentationDetents([.height(300)])
        // Niet dimmen: je moet de korrel kunnen beoordelen.
        .presentationBackgroundInteraction(.enabled(upThrough: .height(300)))
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double,
                        text: String) -> some View {
        HStack(spacing: 12) {
            Text(title).font(.system(size: 15, weight: .medium)).frame(width: 66, alignment: .leading)
            Slider(value: value, in: range, step: step).tint(.signal)
                .accessibilityLabel(title).accessibilityValue(text)
            Text(text).font(.system(size: 15, weight: .semibold)).monospacedDigit()
                .frame(width: 44, alignment: .trailing).accessibilityHidden(true)
        }
    }
}
