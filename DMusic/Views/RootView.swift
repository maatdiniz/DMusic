import SwiftUI

struct RootView: View {
    @Environment(AuthViewModel.self) private var auth
    @Environment(HomeViewModel.self) private var home
    @Environment(AudioPlayerManager.self) private var player
    @Environment(DownloadManager.self) private var downloads
    @Environment(RecentSongsCache.self) private var recents
    @Environment(CacheSettings.self) private var cacheSettings
    @Environment(ScrobbleManager.self) private var scrobbler
    @Environment(FavoritesStore.self) private var favorites
    @Environment(TrackAnalysisStore.self) private var analysisStore
    @Environment(\.scenePhase) private var scenePhase

    @State private var showSplash = true

    var body: some View {
        let theme = cacheSettings.appearance.theme
        ZStack {
            theme.background.ignoresSafeArea()

            Group {
                if auth.isLoggedIn { MainTabView() } else { LoginView() }
            }

            if showSplash {
                SplashView()
                    .transition(.opacity.combined(with: .scale(scale: 1.04)))
                    .zIndex(100)
            }
        }
        .environment(\.appTheme, theme)
        .preferredColorScheme(.dark)
        .onChange(of: scenePhase) { _, phase in
            NetworkMonitor.shared.setAppActive(phase == .active)
            if phase == .active {
                downloads.reconcileWithDisk()
                recents.reconcileWithDisk()
                SystemSettingsSummary.refresh(downloads: downloads, recents: recents, offlineMode: cacheSettings.offlineMode)
                if !cacheSettings.offlineMode {
                    Task {
                        if let client = auth.client {
                            let reachable = await NetworkMonitor.shared.checkReachability(client: client, timeout: 3.0)
                            if reachable {
                                await home.loadIfNeeded(client: client)
                                await scrobbler.flush()
                                await favorites.load()
                                await analysisStore.syncFromServerIfStale(mixClient: player.mixClient)
                            }
                        }
                    }
                }
            }
            if phase == .background { player.saveState(blocking: true) }
        }
        .onChange(of: cacheSettings.offlineMode) { _, offline in
            SystemSettingsSummary.refresh(downloads: downloads, recents: recents, offlineMode: offline)
            if offline {
                NetworkMonitor.shared.stopRecoveryLoop()
            } else if let client = auth.client {
                Task { _ = await NetworkMonitor.shared.checkReachability(client: client, timeout: 3.0) }
            }
        }
        .onChange(of: cacheSettings.isOfflineActive) { wasOffline, isOffline in
            if wasOffline && !isOffline && !cacheSettings.offlineMode {
                Task {
                    if let client = auth.client {
                        await home.load(client: client)
                    }
                    await scrobbler.flush()
                    await favorites.load()
                    await analysisStore.syncFromServerIfStale(mixClient: player.mixClient)
                }
            }
        }
        .task {
            AppServices.shared.syncClient()
            downloads.reconcileWithDisk()
            recents.reconcileWithDisk()
            guard showSplash else { return }

            async let minimumSplashDuration: Void = {
                try? await Task.sleep(for: .milliseconds(550))
            }()

            if let client = auth.client, !cacheSettings.offlineMode {
                let reachable = await NetworkMonitor.shared.ensureInitialCheck(client: client)
                if reachable {
                    await withTaskGroup(of: Void.self) { group in
                        group.addTask {
                            await home.loadIfNeeded(client: client)
                        }
                        group.addTask {
                            try? await Task.sleep(for: .milliseconds(2200))
                        }
                        _ = await group.next()
                        group.cancelAll()
                    }
                }
            }

            await minimumSplashDuration
            withAnimation(.easeOut(duration: 0.36)) {
                showSplash = false
            }
        }
        .onChange(of: auth.client?.serverURL) { _, _ in
            AppServices.shared.syncClient(force: true)
            if auth.client == nil { player.stop() }
        }
    }
}
