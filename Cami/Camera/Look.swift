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
        [("klei", "Klei", 0.05, 0.25), ("polder", "Polder", 0.03, 0), ("mist", "Mist", 0.02, 0),
         ("kermis", "Kermis", 0, 0.2), ("grafiet", "Grafiet", 0.1, 0.35)].compactMap { id, name, grain, vignette in
            guard let url = bundle.url(forResource: id, withExtension: "cube"),
                  let lut = try? CubeLut(contentsOf: url) else { return nil }
            return Look(id: id, name: name, lut: lut, grain: grain, vignette: vignette)
        }
    }
}
