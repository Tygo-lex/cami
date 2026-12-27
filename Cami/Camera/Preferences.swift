import Foundation

struct GrainSetting: Codable, Equatable {
    /// Sterkte op de schaal van de editor, 0...100.
    var amount: Double
    /// Korrelgrootte, 1 is het fijnst.
    var size: Double

    static let sizes = 1.0...3.0

    var values: [Adjustment: Double] { amount > 0 ? [.grain: amount] : [:] }
}

/// Waarvoor een korrelinstelling geldt.
enum GrainUse: String, CaseIterable, Identifiable {
    case photo = "Foto", rough = "Ruw", film = "Film"
    var id: String { rawValue }
}

/// Eigen standaardinstellingen. Cami bewaart ze op de iPhone en opent er de volgende keer mee.
struct Preferences: Codable, Equatable {
    var photo = GrainSetting(amount: 0, size: 1)
    var rough = GrainSetting(amount: EditRecipe.roughGrain, size: 1)
    var film = GrainSetting(amount: EditRecipe.roughGrain, size: 1.5)
    /// Korrel die bij een stijl hoort.
    var usesLookGrain = true
    var grainsFilm = true
    var lookID = Look.pure.id
    var filmFormat = FilmFormat()
    var showsGrid = true
    var showsLevel = true
    var wantsRAW = false

    subscript(use: GrainUse) -> GrainSetting {
        get {
            switch use {
            case .photo: photo
            case .rough: rough
            case .film: film
            }
        }
        set {
            switch use {
            case .photo: photo = newValue
            case .rough: rough = newValue
            case .film: film = newValue
            }
        }
    }

    /// Zet alleen de korrel terug, niet de stijl of het raster.
    mutating func resetGrain() {
        let fresh = Preferences()
        photo = fresh.photo
        rough = fresh.rough
        film = fresh.film
        usesLookGrain = fresh.usesLookGrain
    }

    var hasStandardGrain: Bool {
        var copy = self
        copy.resetGrain()
        return copy == self
    }

    // MARK: Opslag

    private static let key = "voorkeuren"

    static func load(from store: UserDefaults = .standard) -> Preferences {
        #if targetEnvironment(simulator)
        // Tests en schermafbeeldingen beginnen altijd schoon.
        if store.string(forKey: "scherm") != nil || store.bool(forKey: "schoon") { return Preferences() }
        #endif
        guard let data = store.data(forKey: key) else { return Preferences() }
        return (try? JSONDecoder().decode(Preferences.self, from: data)) ?? Preferences()
    }

    func save(to store: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { store.set(data, forKey: Self.key) }
    }
}
