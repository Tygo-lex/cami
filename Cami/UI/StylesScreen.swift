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
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 14) {
                        ForEach(library.looks) { look in tile(look) }
                    }
                    .padding(.horizontal, 16).padding(.bottom, 24)
                }
                .onAppear { scroll.scrollTo(selection.id, anchor: .center) }
            }
        }
        .foregroundStyle(Color.ivory)
        .background(Color.deck.ignoresSafeArea())
        .presentationDetents([.large])
        .preferredColorScheme(.dark)
        .task(id: library.looks.map(\.id)) {
            guard let image = frames.image else { return }
            let looks = library.looks
            // Eén keer verkleinen. Daarna verschijnt elk voorbeeld zodra het klaar is.
            guard let base = await Task.detached(operation: { Self.shrink(image) }).value else { return }
            for look in looks where !Task.isCancelled {
                previews[look.id] = await Task.detached { Self.render(base, look: look) }.value
            }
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

    private nonisolated static func shrink(_ image: CIImage) -> CGImage? {
        let scale = 360 / image.extent.width
        let small = image.transformed(by: .init(scaleX: scale, y: scale))
        return previewRenderer.createCGImage(small, from: small.extent.integral.insetBy(dx: 1, dy: 1))
    }

    private nonisolated static func render(_ base: CGImage, look: Look) -> CGImage? {
        guard let lut = look.lut else { return base }
        let source = CIImage(cgImage: base)
        return previewRenderer.createCGImage(lut.apply(to: source), from: source.extent)
    }
}
