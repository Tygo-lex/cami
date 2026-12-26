import Foundation
import Observation

/// Meegeleverde en geïmporteerde stijlen.
@MainActor
@Observable
final class LookLibrary {
    private(set) var looks: [Look] = [.pure]
    @ObservationIgnored private var isLoaded = false

    private nonisolated static var folder: URL {
        URL.applicationSupportDirectory.appending(path: "Luts", directoryHint: .isDirectory)
    }

    func load() async {
        guard !isLoaded else { return }
        isLoaded = true
        let loaded = await Task.detached { Look.builtIn() + Self.imported() }.value
        looks = [.pure] + loaded
        // Pas na de stijlen, zodat de strook er niet op hoeft te wachten.
        Task.detached(priority: .utility) { FilmGrain.prepare() }
    }

    private nonisolated static func imported() -> [Look] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension.lowercased() == "cube" }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .compactMap { try? look(from: $0) }
    }

    private nonisolated static func look(from url: URL) throws -> Look {
        Look(id: "import/" + url.lastPathComponent, name: url.deletingPathExtension().lastPathComponent,
             lut: try CubeLut(contentsOf: url), file: url)
    }

    func add(_ url: URL) async throws -> Look {
        let look = try await Task.detached {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            // Eerst controleren, dan pas kopiëren.
            let data = try Data(contentsOf: url)
            _ = try CubeLut(data)
            let files = FileManager.default
            try files.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            let base = url.deletingPathExtension().lastPathComponent
            var target = Self.folder.appending(path: base + ".cube")
            var number = 2
            while files.fileExists(atPath: target.path) {
                target = Self.folder.appending(path: "\(base) \(number).cube")
                number += 1
            }
            try data.write(to: target, options: .atomic)
            return try Self.look(from: target)
        }.value
        looks.append(look)
        return look
    }

    func remove(_ look: Look) throws {
        guard let file = look.file else { return }
        try FileManager.default.removeItem(at: file)
        looks.removeAll { $0 == look }
    }
}
