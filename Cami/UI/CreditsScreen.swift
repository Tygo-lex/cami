import SwiftUI

/// Bronvermelding die de licentie van de filmlooks vereist.
struct CreditsScreen: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Bronnen").font(.title2.weight(.semibold))
                Spacer()
                Button("Klaar") { dismiss() }.buttonStyle(FlatStyle(isOn: true))
            }
            Text("Linnen, Zomer, Lente, Neon, Dia en Krant")
                .font(.headline)
            Text("Film simulations from GlassMeter by Glass Works (glass-works.ai). De LUT's zijn ongewijzigd en hebben in Cami een eigen naam.")
            Link("Bronbestanden op GitHub", destination: URL(string: "https://github.com/TrondW/glassmeter-film-looks")!)
            Link("Licentie: CC BY 4.0", destination: URL(string: "https://creativecommons.org/licenses/by/4.0/")!)
            Spacer()
        }
        .tint(.accent)
        .padding(20)
        .foregroundStyle(Color.ink)
        .background(BodyBackground())
        .presentationDetents([.medium, .large])
    }
}
