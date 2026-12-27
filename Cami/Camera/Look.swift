import Foundation

/// Een kleurstijl: een LUT met eventueel korrel en vignet.
struct Look: Identifiable, Equatable {
    let id: String
    let name: String
    var lut: CubeLut?
    var grain = 0.0
    var vignette = 0.0
    /// Alleen gevuld bij zelf geïmporteerde LUT's.
    var file: URL?

    static func == (a: Look, b: Look) -> Bool { a.id == b.id }

    static let pure = Look(id: "puur", name: "Puur")

    /// Leest de meegeleverde LUT's. Rekent even, dus niet op de hoofdthread aanroepen.
    static func builtIn(in bundle: Bundle = .main) -> [Look] {
        // Herkomst en licenties staan in THIRD_PARTY.md en in CreditsScreen.
        [("linnen", "Linnen", 0.018, 0), ("zomer", "Zomer", 0.022, 0), ("lente", "Lente", 0.02, 0),
         ("markt", "Markt", 0.03, 0), ("neon", "Neon", 0.035, 0), ("dia", "Dia", 0.01, 0),
         ("amber", "Amber", 0.015, 0), ("vaal", "Vaal", 0.025, 0), ("portret", "Portret", 0.01, 0),
         ("krant", "Krant", 0.045, 0), ("straat", "Straat", 0.06, 0),
         ("roze", "Roze", 0.03, 0), ("goud", "Goud", 0.04, 0), ("kruis", "Kruis", 0.03, 0),
         ("zilver", "Zilver", 0.04, 0), ("blauwdruk", "Blauwdruk", 0.03, 0), ("sepia", "Sepia", 0.035, 0)].compactMap { id, name, grain, vignette in
            guard let url = bundle.url(forResource: id, withExtension: "cube"),
                  let lut = try? CubeLut(contentsOf: url) else { return nil }
            return Look(id: id, name: name, lut: lut, grain: grain, vignette: vignette)
        }
    }
}
