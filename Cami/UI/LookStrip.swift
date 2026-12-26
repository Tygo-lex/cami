import CoreImage
import SwiftUI
import UniformTypeIdentifiers

private let stripRenderer = CIContext(options: [.cacheIntermediates: false])

/// Schuifbare strook met per stijl een klein voorbeeld van het huidige beeld.
struct LookStrip: View {
    let library: LookLibrary
    @Binding var selection: Look
    @Binding var message: String?
    let frames: FrameStore
    let isLive: Bool

    @State private var previews: [String: CGImage] = [:]
    @State private var importsLut = false

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(library.looks) { look in tile(look) }
                Button { importsLut = true } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "plus")
                            .frame(width: 60, height: 44)
                            .background(Color.well, in: .rect(cornerRadius: 5))
                        Text("LUT").font(.caption2).foregroundStyle(Color.muted)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("LUT importeren")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
        }
        .scrollIndicators(.hidden)
        .frame(height: 66)
        .task(id: library.looks.map(\.id)) { await refresh() }
        .fileImporter(isPresented: $importsLut, allowedContentTypes: [.data]) { result in
            Task {
                do {
                    selection = try await library.add(try result.get())
                } catch {
                    message = error.localizedDescription
                }
            }
        }
    }

    private func tile(_ look: Look) -> some View {
        let isSelected = look == selection
        return Button { selection = look } label: {
            VStack(spacing: 4) {
                Color.well
                    .overlay {
                        if let image = previews[look.id] {
                            Image(decorative: image, scale: 1).resizable().scaledToFill()
                        }
                    }
                    .frame(width: 60, height: 44)
                    .clipShape(.rect(cornerRadius: 5))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(isSelected ? Color.ink : .clear, lineWidth: 2)
                            .padding(-3)
                    }
                Text(look.name)
                    .font(.caption2.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Color.ink : .muted)
                    .lineLimit(1)
                    .frame(width: 60)
            }
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("Stijl \(look.name)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .contextMenu {
            if look.file != nil {
                Button("Verwijder LUT", systemImage: "trash", role: .destructive) {
                    do {
                        try library.remove(look)
                        if isSelected { selection = .pure }
                    } catch {
                        message = error.localizedDescription
                    }
                }
            }
        }
    }

    private func refresh() async {
        while !Task.isCancelled {
            if let image = frames.image {
                let looks = library.looks
                previews = await Task.detached(priority: .utility) { Self.render(image, looks: looks) }.value
                if !isLive { return }
            }
            try? await Task.sleep(for: .seconds(1))
        }
    }

    private nonisolated static func render(_ image: CIImage, looks: [Look]) -> [String: CGImage] {
        let scale = 180 / image.extent.width
        let small = image.transformed(by: .init(scaleX: scale, y: scale))
        // Eén keer verkleinen, daarna alleen nog de LUT per stijl.
        guard let base = stripRenderer.createCGImage(small, from: small.extent.integral.insetBy(dx: 1, dy: 1)) else { return [:] }
        let source = CIImage(cgImage: base)
        var result: [String: CGImage] = [:]
        for look in looks {
            result[look.id] = look.lut.map { stripRenderer.createCGImage($0.apply(to: source), from: source.extent) } ?? base
        }
        return result
    }
}
