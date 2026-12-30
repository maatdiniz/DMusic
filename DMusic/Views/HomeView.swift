import SwiftUI

struct HomeView: View {
    @Environment(AuthViewModel.self) private var auth
    @Environment(HomeViewModel.self) private var vm
    @Environment(AudioPlayerManager.self) private var player
    @Environment(CacheSettings.self) private var settings
    @Environment(DownloadManager.self) private var downloads
    @Environment(RecentSongsCache.self) private var recents
    @Environment(\.appTheme) private var theme
    @State private var showSettings = false
    @State private var startingGenre = false
    @State private var genreNotice: String?

    private var shouldShowOfflineHome: Bool {
        settings.isOfflineActive
    }

    private var offlineBannerTitle: String {
        if settings.offlineMode { return "Modo Offline ativo" }
        if !NetworkMonitor.shared.isOnline { return "Sem conexão com a internet" }
        return "Servidor inacessível (modo offline)"
    }

    var body: some View {
        @Bindable var player = player
        NavigationStack(path: $player.homePath) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    HStack(alignment: .center) {
                        Text("Início")
                            .font(.largeTitle.bold())
                            .foregroundStyle(.white)
                        Spacer()
                        HStack(spacing: 8) {
                            Button {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    settings.offlineMode.toggle()
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: settings.isOfflineActive ? "wifi.slash" : "wifi")
                                        .font(.system(size: 12, weight: .semibold))
                                    if settings.offlineMode {
                                        Text("Offline")
                                            .font(.caption.weight(.bold))
                                    }
                                }
                                .foregroundStyle(settings.isOfflineActive ? Color.orange : Color.white.opacity(0.85))
                                .padding(.horizontal, settings.offlineMode ? 11 : 10)
                                .frame(height: 34)
                                .themedCapsuleControl(theme, highlighted: settings.offlineMode)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(settings.offlineMode ? "Desativar modo offline" : "Ativar modo offline")

                            Button { showSettings = true } label: {
                                Image(systemName: "gearshape.fill")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(Color.white.opacity(0.85))
                                    .frame(width: 34, height: 34)
                                    .themedCircleControl(theme)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 4)

                    if shouldShowOfflineHome {
                        offlineHomeContent
                    } else {
                        if let e = vm.errorMessage {
                            Text(e).foregroundStyle(.red).padding(.horizontal, 16)
                        }
                        genreEntry
                        carousel("Adicionados recentemente", vm.newest)
                        carousel("Tocados recentemente", vm.recent)
                        carousel("Descubra", vm.random)
                    }
                }
                .padding(.vertical, 12)
            }
            .background(theme.background.ignoresSafeArea())
            .overlay { if vm.isLoading && vm.newest.isEmpty && !shouldShowOfflineHome { ProgressView() } }
            .toolbar(.hidden, for: .navigationBar)
            .playerBottomSpace()
            .sheet(isPresented: $showSettings) { SettingsView() }
            .alert("Pool ampliado", isPresented: Binding(get: { genreNotice != nil }, set: { if !$0 { genreNotice = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(genreNotice ?? "") }
            .navigationDestination(for: Album.self) { AlbumDetailView(albumId: $0.id, fallback: $0) }
            .navigationDestination(for: Artist.self) { ArtistDetailView(artistId: $0.id, name: $0.name) }
            .navigationDestination(for: Playlist.self) { PlaylistDetailView(playlist: $0) }
            .refreshable {
                guard !settings.offlineMode, let c = auth.client else { return }
                let reachable = await NetworkMonitor.shared.checkReachability(client: c, timeout: 3.0)
                if reachable {
                    await vm.load(client: c)
                }
            }
            .task {
                guard !settings.offlineMode, let c = auth.client else { return }
                let reachable = await NetworkMonitor.shared.ensureInitialCheck(client: c)
                guard reachable else { return }
                await vm.loadIfNeeded(client: c)
            }
            .onChange(of: settings.isOfflineActive) { _, offline in
                if !offline, let c = auth.client {
                    Task { await vm.load(client: c) }
                }
            }
        }
        .miniPlayerInset()
    }

    @ViewBuilder
    private var offlineHomeContent: some View {
        let offlineSongs = OfflineLibrary.allSongs(downloads: downloads, recents: recents)
        let offlineAlbums = OfflineLibrary.albums(from: offlineSongs)
        let offlineSource = PlaybackSource.library(sectionRaw: LibrarySection.downloads.rawValue, title: "Modo Offline")

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "wifi.slash")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text(offlineBannerTitle)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                    Text("\(offlineSongs.count) músicas disponíveis • \(formatBytes(downloads.totalBytes + recents.usedBytes))")
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                }
                Spacer()
                if settings.offlineMode {
                    Button("Online") {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            settings.offlineMode = false
                        }
                    }
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .themedCapsuleControl(theme, highlighted: true)
                    .buttonStyle(.plain)
                } else {
                    Button {
                        Task {
                            await NetworkMonitor.shared.checkReachability(client: auth.client, timeout: 3.0)
                        }
                    } label: {
                        if NetworkMonitor.shared.isCheckingServer {
                            ProgressView().controlSize(.mini)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                        } else {
                            Text("Reconectar")
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                        }
                    }
                    .themedCapsuleControl(theme)
                    .buttonStyle(.plain)
                    .disabled(NetworkMonitor.shared.isCheckingServer)
                }
            }
            .padding(14)
            .background(theme.cardFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(theme.cardStroke, lineWidth: theme.cardStrokeWidth)
            )
        }
        .padding(.horizontal, 16)

        if offlineSongs.isEmpty {
            ContentUnavailableView(
                "Nenhuma música no aparelho",
                systemImage: "arrow.down.circle",
                description: Text("Baixe músicas ou reproduza faixas no modo online para armazená-las no cache local.")
            )
            .padding(.top, 24)
        } else {
            HStack(spacing: 10) {
                Button {
                    player.playAll(offlineSongs, source: offlineSource)
                } label: {
                    Label("Tocar", systemImage: "play.fill")
                        .font(.footnote.weight(.semibold))
                        .frame(maxWidth: .infinity).frame(height: 42)
                        .background(Color.accentColor, in: Capsule())
                        .foregroundStyle(.white)
                }
                Button {
                    player.automixEnabled = false
                    player.playAll(offlineSongs, shuffled: true, source: offlineSource)
                } label: {
                    Label("Aleatório", systemImage: "shuffle")
                        .font(.footnote.weight(.semibold))
                        .frame(maxWidth: .infinity).frame(height: 42)
                        .themedCapsuleControl(theme)
                }
                Button {
                    player.automixEnabled = true
                    player.playAll(offlineSongs, shuffled: true, source: offlineSource)
                } label: {
                    Label("DJ", systemImage: "waveform.path.ecg")
                        .font(.footnote.weight(.semibold))
                        .frame(maxWidth: .infinity).frame(height: 42)
                        .themedCapsuleControl(theme, highlighted: true)
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)

            carousel("Álbuns disponíveis offline", offlineAlbums)

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Músicas em cache e baixadas")
                        .font(.title3.bold())
                    Spacer()
                    NavigationLink {
                        LocalFilesView()
                    } label: {
                        Text("Arquivos")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)

                LazyVStack(spacing: 0) {
                    ForEach(Array(offlineSongs.enumerated()), id: \.element.id) { index, song in
                        SongRow(
                            song: song,
                            leading: .cover,
                            djContextSongs: offlineSongs,
                            djContextSource: offlineSource,
                            onPlay: {
                                player.play(songs: offlineSongs, startAt: index, source: offlineSource)
                            }
                        )
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var genreEntry: some View {
        if !vm.genres.isEmpty {
            let counts = GenreLibrary.familyCounts(vm.genres)
            VStack(alignment: .leading, spacing: 10) {
                Text("Mixes por gênero")
                    .font(.title3.bold())
                    .padding(.horizontal, 16)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(counts.prefix(6), id: \.family) { item in
                            NavigationLink {
                                GenreInventoryView(genres: vm.genres, library: vm.genreLibrary, only: item.family)
                            } label: {
                                GenreCoverTile(family: item.family, count: item.count,
                                               onPlay: { startGenre(item.family, automix: false) },
                                               onAutomix: { startGenre(item.family, automix: true) })
                            }
                            .buttonStyle(.plain)
                        }
                        NavigationLink {
                            GenreCoversView(genres: vm.genres, library: vm.genreLibrary,
                                            onStart: { startGenre($0, automix: $1) })
                        } label: {
                            GenreAllCoverTile()
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 16)
                }
            }
        }
    }

    private func startGenre(_ family: GenreFamily, automix: Bool) {
        guard let client = auth.client, !startingGenre else { return }
        Task {
            startingGenre = true
            defer { startingGenre = false }
            genreNotice = await vm.genreLibrary.startMix(title: family.rawValue, family: family, automix: automix,
                                                         client: client, player: player)
        }
    }

    @ViewBuilder
    private func carousel(_ title: String, _ albums: [Album]) -> some View {
        if !albums.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                NavigationLink {
                    HomeCategoryGridView(title: title, albums: albums)
                } label: {
                    HStack(spacing: 6) {
                        Text(title).font(.title3.bold()).foregroundStyle(.primary)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(albums.count)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(theme.isOLED ? Color.black : Color.white.opacity(0.08), in: Capsule())
                            .overlay(
                                Capsule().strokeBorder(theme.badgeStroke, lineWidth: theme.isOLED ? 0.7 : 0)
                            )
                    }
                    .padding(.horizontal, 16)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(albums) { album in
                            NavigationLink(value: album) { AlbumCard(album: album, width: 132) }.buttonStyle(.plain)
                        }
                    }.padding(.horizontal, 16)
                }
            }
        }
    }
}

private struct HomeCategoryGridView: View {
    let title: String
    let albums: [Album]
    @Environment(\.appTheme) private var theme

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 3)

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(albums) { album in
                    NavigationLink(value: album) {
                        AlbumCard(album: album)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .themedNavigationSurface(theme)
        .flatNavigationBar(title)
        .playerBottomSpace()
    }
}
