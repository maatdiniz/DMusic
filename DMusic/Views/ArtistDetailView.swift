import SwiftUI

struct ArtistDetailView: View {
    let artistId: String
    let name: String
    @Environment(AuthViewModel.self) private var auth
    @Environment(AudioPlayerManager.self) private var player
    @Environment(DownloadManager.self) private var downloads
    @Environment(RecentSongsCache.self) private var recents
    @Environment(CacheSettings.self) private var settings
    @Environment(\.appTheme) private var theme
    @State private var albums: [Album] = []
    @State private var songs: [Song] = []
    @State private var coverArt: String?
    @State private var loading = true
    private let columns = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

    private var isOffline: Bool { settings.isOfflineActive }
    private var playableSongs: [Song] {
        isOffline
            ? songs.filter { OfflineLibrary.isLocallyAvailable($0.id, downloads: downloads, recents: recents) }
            : songs
    }

    private var artistSource: PlaybackSource {
        .artist(Artist(id: artistId, name: name, coverArt: coverArt))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header

                if !albums.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("Álbuns e Participações")
                                .font(.title3.bold())
                            Spacer()
                            Text("\(albums.count)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(theme.isOLED ? Color.black : Color.white.opacity(0.08), in: Capsule())
                                .overlay(Capsule().strokeBorder(theme.badgeStroke, lineWidth: theme.isOLED ? 0.7 : 0))
                        }
                        .padding(.horizontal, 16)

                        LazyVGrid(columns: columns, spacing: 16) {
                            ForEach(albums) { album in
                                NavigationLink(value: album) {
                                    AlbumCard(album: album, badge: isParticipation(album) ? "Participação" : nil)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }

                if !songs.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Músicas")
                                .font(.title3.bold())
                            Spacer()
                            Text("\(songs.count)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(theme.isOLED ? Color.black : Color.white.opacity(0.08), in: Capsule())
                                .overlay(Capsule().strokeBorder(theme.badgeStroke, lineWidth: theme.isOLED ? 0.7 : 0))
                        }
                        .padding(.horizontal, 16)

                        LazyVStack(spacing: 0) {
                            ForEach(Array(songs.enumerated()), id: \.element.id) { i, s in
                                SongRow(song: s, leading: .cover, djContextSongs: songs, djContextSource: artistSource, onPlay: {
                                    player.play(songs: songs, startAt: i, source: artistSource)
                                })
                                .padding(.horizontal, 16)
                                .padding(.vertical, 6)
                            }
                        }
                    }
                }
            }
            .padding(.vertical, 12)
        }
        .themedNavigationSurface(theme)
        .overlay {
            if loading {
                ProgressView()
            } else if albums.isEmpty && songs.isEmpty {
                ContentUnavailableView("Nenhum álbum encontrado", systemImage: "music.mic")
            }
        }
        .flatNavigationBar(name)
        .playerBottomSpace()
        .onAppear { player.visibleDetailId = "artist:\(name.lowercased())" }
        .onDisappear { if player.visibleDetailId == "artist:\(name.lowercased())" { player.visibleDetailId = nil } }
        .task(id: "\(artistId)-\(name)-\(isOffline)") {
            let offline = OfflineLibrary.artistDiscography(
                artistId: artistId,
                name: name,
                downloads: downloads,
                recents: recents
            )
            if isOffline {
                albums = offline.albums
                songs = offline.songs
                coverArt = offline.coverArt
                loading = false
                return
            }
            guard let c = auth.client else {
                albums = offline.albums
                songs = offline.songs
                coverArt = offline.coverArt
                loading = false
                return
            }
            loading = true
            let disc = await c.artistDiscography(artistId: artistId, name: name)
            if disc.albums.isEmpty && disc.songs.isEmpty && (!offline.albums.isEmpty || !offline.songs.isEmpty) {
                albums = offline.albums
                songs = offline.songs
                coverArt = offline.coverArt
            } else {
                albums = disc.albums
                songs = disc.songs
                coverArt = disc.coverArt
            }
            loading = false
        }
    }

    private var header: some View {
        VStack(spacing: 14) {
            HStack(spacing: 16) {
                CoverArtView(coverArt: coverArt, size: 300, cornerRadius: 38)
                    .frame(width: 76, height: 76)
                    .shadow(color: .black.opacity(0.4), radius: 10, y: 4)

                VStack(alignment: .leading, spacing: 4) {
                    Text(name)
                        .font(.title2.bold())
                        .lineLimit(2)
                    Text(summaryText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 16)

            if !playableSongs.isEmpty {
                HStack(spacing: 10) {
                    Button {
                        player.playAll(playableSongs, source: artistSource)
                    } label: {
                        Label("Tocar Tudo", systemImage: "play.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity).frame(height: 40)
                            .background(Color.accentColor, in: Capsule())
                            .foregroundStyle(.white)
                    }
                    Button {
                        player.playAll(playableSongs, shuffled: true, source: artistSource)
                    } label: {
                        Label("Aleatório", systemImage: "shuffle")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity).frame(height: 40)
                            .themedCapsuleControl(theme)
                    }
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
            }
        }
    }

    private var summaryText: String {
        var parts: [String] = []
        if !albums.isEmpty { parts.append("\(albums.count) \(albums.count == 1 ? "álbum" : "álbuns")") }
        if !songs.isEmpty { parts.append("\(songs.count) \(songs.count == 1 ? "música" : "músicas")") }
        return parts.joined(separator: " • ")
    }

    private func isParticipation(_ album: Album) -> Bool {
        let primary = ArtistParser.splitNames(from: album.artist ?? "").first ?? ""
        guard !primary.isEmpty else { return false }
        return primary.caseInsensitiveCompare(name) != .orderedSame
    }
}
