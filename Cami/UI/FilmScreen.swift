import AVKit
import SwiftUI

struct FilmClip: Identifiable, Equatable {
    let url: URL
    var id: URL { url }
}

/// Speelt de laatste film af.
struct FilmScreen: View {
    @State private var player: AVPlayer
    @Environment(\.dismiss) private var dismiss

    init(clip: FilmClip) { _player = State(initialValue: AVPlayer(url: clip.url)) }

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Laatste film").font(.system(size: 22, weight: .bold))
                Spacer()
                Button("Klaar") { dismiss() }.buttonStyle(KeyStyle(isOn: true, width: nil))
            }
            .padding(.horizontal, 16).padding(.top, 8)
            VideoPlayer(player: player)
        }
        .foregroundStyle(Color.ivory)
        .background(Color.deck.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onAppear { player.play() }
        .onDisappear { player.pause() }
    }
}
