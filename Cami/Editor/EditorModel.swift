import CoreImage
import ImageIO
import Observation
import UIKit

/// Foto die in de editor geopend wordt, met de stijl waarmee die is gemaakt.
struct EditorInput: Identifiable {
    let id = UUID()
    /// Onbewerkte opname, zodat je achteraf nog van stijl kunt wisselen.
    let data: Data
    var look = Look.pure
    /// Korrel waarmee de foto is gemaakt, in de editor bij te stellen.
    var grain = 0.0

    var recipe: EditRecipe { EditRecipe(look: look, values: grain > 0 ? [.grain: grain] : [:]) }
}

@MainActor
@Observable
final class EditorModel {
    var recipe: EditRecipe
    private(set) var size: CGSize?
    private(set) var isSaving = false
    var message: String?

    @ObservationIgnored let frames = FrameStore()
    @ObservationIgnored private let input: EditorInput
    @ObservationIgnored private let initial: EditRecipe

    init(input: EditorInput) {
        self.input = input
        initial = input.recipe
        recipe = initial
    }

    var isChanged: Bool { recipe != initial }

    func load() async {
        guard size == nil else { return }
        let data = input.data
        let preview = await Task.detached { Self.preview(of: data) }.value
        guard let preview else {
            message = CameraError.noPhotoData.localizedDescription
            return
        }
        frames.image = preview
        size = preview.extent.size
    }

    nonisolated static func preview(of data: Data) -> CIImage? {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                       kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceThumbnailMaxPixelSize: 1800] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        return CIImage(cgImage: image)
    }

    func reset() {
        recipe = initial
    }

    /// Bewaart een nieuwe foto. Het origineel blijft ongemoeid.
    func save() async -> Bool {
        guard !isSaving else { return false }
        isSaving = true
        defer { isSaving = false }
        let data = input.data, recipe = recipe
        do {
            let output = try await Task.detached(priority: .userInitiated) {
                try PhotoStore.render(data, recipe: recipe)
            }.value
            try await PhotoStore.save(processed: output, raw: nil)
            return true
        } catch {
            message = error.localizedDescription
            return false
        }
    }
}
