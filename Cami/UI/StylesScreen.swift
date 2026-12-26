import CoreImage
import SwiftUI
import UniformTypeIdentifiers

private let previewRenderer = CIContext(options: [.cacheIntermediates: false])

/// Alle stijlen op het huidige beeld, met eigen LUT's erbij.
struct StylesScreen: View {
    let library: LookLibrary
    @Binding var selection: Look
    let frames: FrameStore

    @State private var previews: [String: CGImage] = [:]
    @State private var importsLut = false
    @State private var message: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Stijlen").font(.system(size: 22, weight: .bold))
                Spacer()
                Button("LUT toevoegen") { importsLut = true }.buttonStyle(KeyStyle(width: nil))
                Button("Klaar") { dismiss() }.buttonStyle(KeyStyle(isOn: true, width: nil))
            }
            .padding(16)
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 14) {
                    ForEach(library.looks) { look in tile(look) }
                }
                .padding(.horizontal, 16).padding(.bottom, 24)
            }
        }
        .foregroundStyle(Color.ivory)
        .background(Color.deck.ignoresSafeArea())
        .presentationDetents([.large])
        .preferredColorScheme(.dark)
        .task(id: library.looks.map(\.id)) {
            guard let image = frames.image else { return }
            let looks = library.looks
            previews = await Task.detached(priority: .userInitiated) { Self.render(image, looks: looks) }.value
        }
        .fileImporter(isPresented: $importsLut, allowedContentTypes: [.data]) { result in
            Task {
                do { selection = try await library.add(try result.get()) } catch { message = error.localizedDescription }
            }
        }
        .messageAlert($message)
    }

    private func tile(_ look: Look) -> some View {
        let isSelected = look == selection
        return Button {
            selection = look
            dismiss()
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Color.plate.aspectRatio(3 / 4, contentMode: .fit)
                    .overlay {
                        if let image = previews[look.id] { Image(decorative: image, scale: 1).resizable().scaledToFill() }
                    }
                    .clipShape(.rect(cornerRadius: 10, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(isSelected ? Color.signal : .clear, lineWidth: 3)
                    }
                Text(look.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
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

    private nonisolated static func render(_ image: CIImage, looks: [Look]) -> [String: CGImage] {
        let scale = 420 / image.extent.width
        let small = image.transformed(by: .init(scaleX: scale, y: scale))
        // Eén keer verkleinen, daarna alleen nog de stijl zelf.
        guard let base = previewRenderer.createCGImage(small, from: small.extent.integral.insetBy(dx: 1, dy: 1)) else { return [:] }
        let source = CIImage(cgImage: base)
        var result: [String: CGImage] = [:]
        for look in looks {
            result[look.id] = previewRenderer.createCGImage(EditRecipe(look: look).apply(to: source), from: source.extent)
        }
        return result
    }
}
