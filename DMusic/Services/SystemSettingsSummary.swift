import Foundation

/// Resumo do armazenamento mostrado no painel do DMusic no app Ajustes do iOS (`Settings.bundle`).
/// Também reconcilia os arquivos em `Documents/Músicas Baixadas` e `Documents/Cache de Músicas` caso o usuário
/// tenha apagado faixas pela gestão de armazenamento do iPhone (`Ajustes → Geral → Armazenamento do iPhone → DMusic`)
/// ou pelo app Arquivos.
@MainActor
enum SystemSettingsSummary {
    static func refresh(downloads: DownloadManager, recents: RecentSongsCache, offlineMode: Bool = CacheSettings.isManualOfflineEnabled) {
        downloads.reconcileWithDisk()
        recents.reconcileWithDisk()

        let defaults = UserDefaults.standard
        let downloadURLs = downloads.entries.compactMap { downloads.localURL(for: $0.song.id) }
        let last = downloads.entries.last.map { e in
            [e.song.title, e.song.displayArtist ?? e.song.artist].compactMap { $0 }.joined(separator: " — ")
        }
        defaults.set(offlineMode ? "Ativado" : "Desativado", forKey: "system_settings_offline_mode")
        defaults.set("\(downloads.entries.count)", forKey: "system_settings_downloads_count")
        defaults.set(last ?? "—", forKey: "system_settings_downloads_last")
        defaults.set("\(recents.entries.count)", forKey: "system_settings_recents_count")
        defaults.set(format(recents.usedBytes), forKey: "system_settings_recents_size")
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        defaults.set("\(version) (\(build))", forKey: "system_settings_version")

        // Tamanhos que exigem ler o disco: fora da thread principal e com prioridade baixa (nunca compete com o áudio)
        Task.detached(priority: .utility) {
            let downloadBytes = downloadURLs.reduce(Int64(0)) { total, url in
                total + Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
            let coverBytes = await ImageCache.shared.usage()
            UserDefaults.standard.set(format(downloadBytes), forKey: "system_settings_downloads_size")
            UserDefaults.standard.set(format(coverBytes), forKey: "system_settings_covers_size")
        }
    }

    nonisolated private static func format(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
