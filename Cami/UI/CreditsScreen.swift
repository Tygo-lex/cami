import SwiftUI

/// Bronvermelding die de licentie van de filmlooks vereist.
struct CreditsScreen: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Bronnen").font(.title2.weight(.semibold))
                Spacer()
                Button("Klaar") { dismiss() }.buttonStyle(KeyStyle(isOn: true, width: nil))
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    source("Linnen, Zomer, Lente, Markt, Neon, Dia, Krant en Straat",
                           "Film simulations from GlassMeter by Glass Works (glass-works.ai).",
                           "https://github.com/TrondW/glassmeter-film-looks")
                    source("Amber, Vaal en Portret", "LUT's van slay (slaycamera.com).",
                           "https://github.com/slaycamera/luts")
                    VStack(alignment: .leading, spacing: 8) {
                        Link(destination: URL(string: "https://creativecommons.org/licenses/by/4.0/")!) {
                            Text("Licentie van beide: CC BY 4.0").underline()
                        }
                        .foregroundStyle(Color.signal)
                    }
                    source("Roze, Goud, Kruis, Zilver, Blauwdruk en Sepia", "Creative LUT Gallery van AsherEthan.",
                           "https://github.com/AsherEthan/creative-lut-gallery")
                    Text(verbatim: Self.mit).font(.caption).foregroundStyle(Color.dim)
                    Text("De LUT's zijn ongewijzigd en hebben in Cami een eigen naam. Korrel is door Cami toegevoegd.")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .tint(.signal)
        .padding(20)
        .foregroundStyle(Color.ivory)
        .background(Color.deck.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .presentationDetents([.large])
    }

    /// De MIT-licentie vraagt om deze tekst bij elke kopie.
    private static let mit = """
        MIT License

        Copyright (c) 2026 AsherEthan

        Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

        The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

        THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
        """

    private func source(_ looks: String, _ credit: String, _ address: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(looks).font(.headline)
            Text(credit)
            Link("Bronbestanden op GitHub", destination: URL(string: address)!)
                .foregroundStyle(Color.signal)
                .underline()
        }
    }
}
