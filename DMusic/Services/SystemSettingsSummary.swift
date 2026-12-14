import Foundation

/// Resumo do armazenamento mostrado no painel do DMusic no app Ajustes do iOS (Ajustes → Apps → DMusic, definido em
/// `Settings.bundle`). O iOS só lê valores do UserDefaults ali (não dá para listar faixa por faixa), então o app grava
/// contagens e tamanhos. Atualizado ao abrir e ao ir para o segundo plano (quando o usuário pode abrir os Ajustes).
@MainActor
enum SystemSettingsSummary {
    static func refresh(downloads: DownloadManager, recents: RecentSongsCache) {
        let defaults = UserDefaults.standard
        let downloadURLs = downloads.entries.compactMap { downloads.localURL(for: $0.song.id) }
        let last = downloads.entries.last.map { e in
            [e.song.title, e.song.displayArtist ?? e.song.artist].compactMap { $0 }.joined(separator: " — ")
        }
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
