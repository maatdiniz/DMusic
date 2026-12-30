import SwiftUI

struct LibraryView: View {
    @Environment(AuthViewModel.self) private var auth
    @Environment(AudioPlayerManager.self) private var player
    @Environment(DownloadManager.self) private var downloads
    @Environment(RecentSongsCache.self) private var recents
    @Environment(CacheSettings.self) private var settings
    @Environment(FavoritesStore.self) private var favorites
    @Environment(TrackAnalysisStore.self) private var analysisStore
    @Environment(\.appTheme) private var theme
    @State private var vm = LibraryViewModel()
    @State private var loadingFullLibrary = false
    private let columns = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

    private var isOffline: Bool { settings.isOfflineActive }
    private var offlineStatusText: String {
        if settings.offlineMode { return "Modo Offline • \(offlineSongs.count) músicas locais" }
        if !NetworkMonitor.shared.isOnline { return "Sem internet • \(offlineSongs.count) músicas locais" }
        return "Servidor inacessível • \(offlineSongs.count) músicas locais"
    }
    private var offlineSongs: [Song] { OfflineLibrary.allSongs(downloads: downloads, recents: recents) }
    private var displayedAlbums: [Album] { isOffline ? OfflineLibrary.albums(from: offlineSongs) : vm.albums }
    private var displayedArtists: [Artist] { isOffline ? OfflineLibrary.artists(from: offlineSongs) : vm.artists }
    private var displayedSongs: [Song] { isOffline ? offlineSongs : vm.songs }
    private var displayedFavorites: [Song] {
        isOffline
            ? favorites.songs.filter { OfflineLibrary.isLocallyAvailable($0.id, downloads: downloads, recents: recents) }
            : favorites.songs
    }

    var body: some View {
        @Bindable var vm = vm
        @Bindable var player = player
        NavigationStack(path: $player.libraryPath) {
            ScrollView {
                VStack(spacing: 16) {
                    chips
                    if isOffline {
                        HStack(spacing: 8) {
                            Image(systemName: "wifi.slash")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.orange)
                            Text(offlineStatusText)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(theme.secondaryText)
                            Spacer()
                            if !settings.offlineMode {
                                Button {
                                    Task {
                                        await NetworkMonitor.shared.checkReachability(client: auth.client, timeout: 3.0)
                                    }
                                } label: {
                                    if NetworkMonitor.shared.isCheckingServer {
                                        ProgressView().controlSize(.mini)
                                    } else {
                                        Text("Reconectar")
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(Color.accentColor)
                                    }
                                }
                                .buttonStyle(.plain)
                                .disabled(NetworkMonitor.shared.isCheckingServer)
                            }
                        }
                        .padding(.horizontal, 16)
                    } else if let e = vm.errorMessage {
                        Text(e).foregroundStyle(.red).padding(.horizontal)
                    }
                    content
                }
                .padding(.vertical)
            }
            .themedNavigationSurface(theme)
            .overlay { if vm.isLoading && isEmptyLoading && !isOffline { ProgressView() } }
            .navigationTitle("Biblioteca")
            .playerBottomSpace()
            .navigationDestination(for: Album.self) { AlbumDetailView(albumId: $0.id, fallback: $0) }
            .navigationDestination(for: Artist.self) { ArtistDetailView(artistId: $0.id, name: $0.name) }
            .navigationDestination(for: Playlist.self) { PlaylistDetailView(playlist: $0) }
            .onChange(of: player.requestedLibrarySection) { _, sec in
                if let sec { vm.section = sec; player.requestedLibrarySection = nil }
            }
            .refreshable {
                guard !settings.offlineMode, let c = auth.client else { return }
                let reachable = await NetworkMonitor.shared.checkReachability(client: c, timeout: 3.0)
                guard reachable else { return }
                if vm.section == .favorites { await favorites.load() }
                await vm.load(client: c)
            }
            .task(id: vm.section) {
                guard !settings.offlineMode, let c = auth.client else { return }
                let reachable = await NetworkMonitor.shared.ensureInitialCheck(client: c)
                guard reachable else { return }
                if vm.section == .favorites { await favorites.load() }
                await vm.load(client: c)
            }
            .onChange(of: isOffline) { _, offline in
                guard !offline, let c = auth.client else { return }
                Task {
                    if vm.section == .favorites { await favorites.load() }
                    await vm.load(client: c)
                }
            }
        }
        .miniPlayerInset()
    }

    private var isEmptyLoading: Bool {
        switch vm.section {
        case .albums: return vm.albums.isEmpty
        case .artists: return vm.artists.isEmpty
        case .songs: return vm.songs.isEmpty
        case .playlists: return vm.playlists.isEmpty
        default: return false
        }
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(LibrarySection.allCases) { s in
                    Button { vm.section = s } label: {
                        Text(s.rawValue).font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).padding(.vertical, 7)
                            .background(vm.section == s ? Color.accentColor : theme.secondaryButtonFill, in: Capsule())
                            .overlay(
                                Capsule().strokeBorder(
                                    vm.section == s ? Color.clear : theme.secondaryButtonStroke,
                                    lineWidth: theme.isOLED ? 0.85 : 0
                                )
                            )
                            .foregroundStyle(.white)
                    }.buttonStyle(.plain)
                }
            }.padding(.horizontal)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch vm.section {
        case .albums:
            if displayedAlbums.isEmpty && isOffline {
                ContentUnavailableView("Sem álbuns offline", systemImage: "square.stack",
                    description: Text("Baixe músicas ou reproduza faixas no modo online para vê-las aqui."))
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 14) {
                    ForEach(displayedAlbums) { album in
                        NavigationLink(value: album) { AlbumCard(album: album) }.buttonStyle(.plain)
                    }
                }.padding(.horizontal, 16)
            }
        case .artists:
            if displayedArtists.isEmpty && isOffline {
                ContentUnavailableView("Sem artistas offline", systemImage: "music.mic",
                    description: Text("Baixe músicas ou reproduza faixas no modo online para vê-las aqui."))
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(displayedArtists) { artist in
                        NavigationLink(value: artist) {
                            HStack(spacing: 12) {
                                CoverArtView(coverArt: artist.coverArt, size: 100, cornerRadius: 28).frame(width: 56, height: 56)
                                VStack(alignment: .leading) {
                                    Text(artist.name)
                                    if let c = artist.albumCount { Text("\(c) álbuns").font(.caption).foregroundStyle(.secondary) }
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                            }.padding(.horizontal).padding(.vertical, 6)
                        }.buttonStyle(.plain)
                    }
                }
            }
        case .songs:
            songsList
        case .playlists:
            if isOffline && vm.playlists.isEmpty {
                ContentUnavailableView("Playlists indisponíveis offline", systemImage: "wifi.slash",
                    description: Text("Acesse suas músicas locais em Álbuns, Artistas, Músicas ou Baixadas."))
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(vm.playlists) { pl in
                        HStack(spacing: 0) {
                            NavigationLink(value: pl) {
                                HStack(spacing: 12) {
                                    CoverArtView(coverArt: pl.coverArt, size: 100).frame(width: 56, height: 56)
                                    VStack(alignment: .leading) {
                                        Text(pl.name)
                                        Text("\(pl.songCount ?? 0) músicas").font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                }
                                .padding(.leading).padding(.vertical, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            if !isOffline {
                                Button {
                                    presentPlaylistMenu(pl)
                                } label: {
                                    Image(systemName: "ellipsis")
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 44, height: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Mais opções da playlist \(pl.name)")
                                .padding(.trailing, 6)
                            }
                        }
                    }
                }
            }
        case .favorites:
            if displayedFavorites.isEmpty {
                ContentUnavailableView("Sem favoritas", systemImage: "heart",
                    description: Text(isOffline ? "Nenhuma faixa favorita está salva offline no aparelho." : "Toque no coração no player ou segure uma faixa para favoritar."))
            } else {
                let favSource = PlaybackSource.library(sectionRaw: LibrarySection.favorites.rawValue, title: "Favoritas")
                playButtons(displayedFavorites, source: favSource)
                songRows(displayedFavorites, source: favSource)
            }
        case .downloads:
            let allLocal = offlineSongs
            if downloads.songs.isEmpty && recents.songs.isEmpty {
                ContentUnavailableView("Nada salvo", systemImage: "arrow.down.circle",
                    description: Text("Segure uma faixa ou use o botão de download no álbum."))
            } else {
                let localSource = PlaybackSource.library(sectionRaw: LibrarySection.downloads.rawValue, title: "Baixadas e Cache")
                HStack(spacing: 10) {
                    Button { player.playAll(allLocal, source: localSource) } label: {
                        Label("Tocar", systemImage: "play.fill").font(.footnote.weight(.semibold))
                            .frame(maxWidth: .infinity).frame(height: 42)
                            .background(Color.accentColor, in: Capsule()).foregroundStyle(.white)
                    }
                    Button {
                        player.automixEnabled = false
                        player.playAll(allLocal, shuffled: true, source: localSource)
                    } label: {
                        Label("Aleatório", systemImage: "shuffle").font(.footnote.weight(.semibold))
                            .frame(maxWidth: .infinity).frame(height: 42)
                            .themedCapsuleControl(theme)
                    }
                    Button {
                        player.automixEnabled = true
                        player.playAll(allLocal, shuffled: true, source: localSource)
                    } label: {
                        Label("DJ", systemImage: "waveform.path.ecg").font(.footnote.weight(.semibold))
                            .frame(maxWidth: .infinity).frame(height: 42)
                            .themedCapsuleControl(theme, highlighted: true)
                    }
                }
                .buttonStyle(.plain)
                .disabled(allLocal.isEmpty)
                .padding(.horizontal)

                if !downloads.songs.isEmpty {
                    offlineList("Baixadas (\(downloads.songs.count) • \(formatBytes(downloads.totalBytes)))", downloads.songs,
                                source: .library(sectionRaw: LibrarySection.downloads.rawValue, title: "Baixadas"))
                }
                if !recents.songs.isEmpty {
                    offlineList("Tocadas recentemente — Cache (\(recents.songs.count) • \(formatBytes(recents.usedBytes)))", recents.songs,
                                source: .library(sectionRaw: LibrarySection.downloads.rawValue, title: "Tocadas recentemente"))
                }
                NavigationLink {
                    LocalFilesView()
                } label: {
                    Label("Gerenciar arquivos locais no aparelho", systemImage: "folder.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                        .themedCapsuleControl(theme)
                }
                .buttonStyle(.plain)
                .padding(.horizontal)
            }
        }
    }

    /// Menu da playlist; a exclusão pede confirmação num segundo passo (submenu).
    private func presentPlaylistMenu(_ pl: Playlist) {
        let client = auth.client
        let vm = self.vm
        player.actionMenu = ActionMenuRequest(
            header: ActionMenuHeader(title: pl.name, subtitle: "\(pl.songCount ?? 0) músicas", coverArt: pl.coverArt),
            sections: [[
                ActionMenuItem(
                    title: "Excluir playlist",
                    systemImage: "trash",
                    style: .destructive,
                    children: [
                        ActionMenuItem(title: "Confirmar exclusão", subtitle: "Isso não pode ser desfeito", systemImage: "trash.fill", style: .destructive) {
                            Task {
                                try? await client?.deletePlaylist(id: pl.id)
                                if let client { await vm.refreshPlaylists(client: client) }
                            }
                        }
                    ]
                )
            ]]
        )
    }

    private var songsList: some View {
        let songsSource = PlaybackSource.library(sectionRaw: LibrarySection.songs.rawValue, title: isOffline ? "Músicas Offline" : "Todas as Músicas")
        let currentSongs = displayedSongs
        return VStack(spacing: 12) {
            if isOffline && currentSongs.isEmpty {
                ContentUnavailableView("Sem músicas offline", systemImage: "music.note",
                    description: Text("Baixe músicas ou reproduza faixas online para guardá-las em cache."))
            } else {
                HStack(spacing: 10) {
                    Button {
                        if isOffline {
                            player.playAll(currentSongs, source: songsSource)
                            return
                        }
                        guard !loadingFullLibrary, let c = auth.client else {
                            player.playAll(vm.songs, source: songsSource)
                            return
                        }
                        loadingFullLibrary = true
                        let busyToken = player.beginBusy("Carregando a biblioteca completa")
                        Task {
                            let all = await vm.loadAllSongs(client: c)
                            loadingFullLibrary = false
                            player.endBusy(busyToken)
                            if !all.isEmpty {
                                player.playAll(all, source: songsSource)
                            }
                        }
                    } label: {
                        Label("Tocar", systemImage: "play.fill").frame(maxWidth: .infinity).frame(height: 42)
                            .background(Color.accentColor, in: Capsule()).foregroundStyle(.white).fontWeight(.semibold)
                    }
                    Button {
                        if isOffline {
                            player.automixEnabled = false
                            player.playAll(currentSongs, shuffled: true, source: songsSource)
                            return
                        }
                        guard !loadingFullLibrary, let c = auth.client else { return }
                        loadingFullLibrary = true
                        let busyToken = player.beginBusy("Carregando a biblioteca completa")
                        Task {
                            let all = await vm.loadAllSongs(client: c)
                            loadingFullLibrary = false
                            player.endBusy(busyToken)
                            player.automixEnabled = false
                            if !all.isEmpty {
                                player.playAll(all, shuffled: true, source: songsSource)
                            } else if let s = try? await c.randomSongs(size: 100), !s.isEmpty {
                                player.playAll(s, shuffled: true, source: songsSource)
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "shuffle")
                            Text("Aleatório")
                        }
                        .font(.footnote.weight(.semibold))
                        .frame(maxWidth: .infinity).frame(height: 42)
                        .themedCapsuleControl(theme)
                    }

                    Button {
                        if isOffline {
                            player.automixEnabled = true
                            player.playAll(currentSongs, shuffled: true, source: songsSource)
                            return
                        }
                        guard !loadingFullLibrary, let c = auth.client else { return }
                        loadingFullLibrary = true
                        let busyToken = player.beginBusy("Carregando a biblioteca completa")
                        Task {
                            async let allTask = vm.loadAllSongs(client: c)
                            async let syncTask: Void = analysisStore.syncFromServerIfStale(mixClient: player.mixClient)
                            let all = await allTask
                            _ = await syncTask
                            loadingFullLibrary = false
                            player.endBusy(busyToken)
                            player.automixEnabled = true
                            if !all.isEmpty {
                                player.playAll(all, shuffled: true, source: songsSource)
                            } else if let s = try? await c.randomSongs(size: 100), !s.isEmpty {
                                player.playAll(s, shuffled: true, source: songsSource)
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            if loadingFullLibrary {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "waveform.path.ecg")
                            }
                            Text(loadingFullLibrary ? "..." : "DJ")
                        }
                        .font(.footnote.weight(.semibold))
                        .frame(maxWidth: .infinity).frame(height: 42)
                        .themedCapsuleControl(theme, highlighted: true)
                    }
                }
                .buttonStyle(.plain).disabled(currentSongs.isEmpty || loadingFullLibrary).padding(.horizontal)
                LazyVStack(spacing: 0) {
                    ForEach(Array(currentSongs.enumerated()), id: \.element.id) { i, s in
                        SongRow(song: s, leading: .cover, djContextSongs: currentSongs, djContextSource: songsSource, onPlay: {
                            if !isOffline && player.shuffle && !vm.hasLoadedAllSongs, let c = auth.client {
                                guard !loadingFullLibrary else { return }
                                loadingFullLibrary = true
                                let busyToken = player.beginBusy("Carregando a biblioteca completa")
                                Task {
                                    async let allTask = vm.loadAllSongs(client: c)
                                    async let syncTask: Void = analysisStore.syncFromServerIfStale(mixClient: player.mixClient)
                                    let all = await allTask
                                    _ = await syncTask
                                    loadingFullLibrary = false
                                    player.endBusy(busyToken)
                                    let idx = all.firstIndex(where: { $0.id == s.id }) ?? i
                                    player.play(songs: all, startAt: idx, source: songsSource)
                                }
                            } else {
                                player.play(songs: currentSongs, startAt: i, source: songsSource)
                            }
                        })
                        .padding(.horizontal).padding(.vertical, 6)
                        .task { if !isOffline, let c = auth.client { await vm.loadMoreIfNeeded(current: s, client: c) } }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func playButtons(_ songs: [Song], source: PlaybackSource) -> some View {
        HStack(spacing: 10) {
            Button { player.playAll(songs, source: source) } label: {
                Label("Tocar", systemImage: "play.fill").frame(maxWidth: .infinity).frame(height: 42)
                    .background(Color.accentColor, in: Capsule()).foregroundStyle(.white).fontWeight(.semibold)
            }
            Button { player.playAll(songs, shuffled: true, source: source) } label: {
                Label("Aleatório", systemImage: "shuffle").frame(maxWidth: .infinity).frame(height: 42)
                    .themedCapsuleControl(theme)
            }
        }.buttonStyle(.plain).padding(.horizontal)
    }

    private func songRows(_ songs: [Song], source: PlaybackSource) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(songs.enumerated()), id: \.element.id) { i, s in
                SongRow(song: s, leading: .cover, djContextSongs: songs, djContextSource: source, onPlay: {
                    player.play(songs: songs, startAt: i, source: source)
                })
                .padding(.horizontal).padding(.vertical, 6)
            }
        }
    }

    @ViewBuilder
    private func offlineList(_ title: String, _ songs: [Song], source: PlaybackSource) -> some View {
        Text(title).font(.title3.bold()).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal)
        songRows(songs, source: source)
    }
}
