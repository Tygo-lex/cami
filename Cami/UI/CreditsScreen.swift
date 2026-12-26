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
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    source("Linnen, Zomer, Lente, Markt, Neon, Dia, Krant en Straat",
                           "Film simulations from GlassMeter by Glass Works (glass-works.ai).",
                           "https://github.com/TrondW/glassmeter-film-looks")
                    source("Amber, Vaal en Portret", "LUT's van slay (slaycamera.com).",
                           "https://github.com/slaycamera/luts")
                    VStack(alignment: .leading, spacing: 8) {
                        Text("De LUT's zijn ongewijzigd en hebben in Cami een eigen naam. Korrel is door Cami toegevoegd.")
                        Link("Licentie: CC BY 4.0", destination: URL(string: "https://creativecommons.org/licenses/by/4.0/")!)
                            .foregroundStyle(Color.accent)
                            .underline()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .tint(.accent)
        .padding(20)
        .foregroundStyle(Color.ink)
        .background(BodyBackground())
        .presentationDetents([.medium, .large])
    }

    private func source(_ looks: String, _ credit: String, _ address: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(looks).font(.headline)
            Text(credit)
            Link("Bronbestanden op GitHub", destination: URL(string: address)!)
                .foregroundStyle(Color.accent)
                .underline()
        }
    }
}
