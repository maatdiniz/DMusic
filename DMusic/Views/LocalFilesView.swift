import SwiftUI

/// Lista os arquivos de áudio salvos localmente (`Documents/Músicas Baixadas` e `Documents/Cache de Músicas`),
/// permitindo reproduzir ou apagar arquivos individuais diretamente do app.
struct LocalFilesView: View {
    @Environment(DownloadManager.self) private var downloads
    @Environment(RecentSongsCache.self) private var recents
    @Environment(AudioPlayerManager.self) private var player
    @Environment(CacheSettings.self) private var settings
    @Environment(\.appTheme) private var theme

    private var sortedRecents: [RecentEntry] {
        recents.entries.sorted { $0.lastPlayed > $1.lastPlayed }
    }

    private var totalLocalBytes: Int64 {
        downloads.totalBytes + recents.usedBytes
    }

    var body: some View {
        List {
            Section {
                LabeledContent("Músicas disponíveis", value: "\(OfflineLibrary.allSongs(downloads: downloads, recents: recents).count)")
                LabeledContent("Downloads manuais", value: "\(downloads.entries.count) (\(formatBytes(downloads.totalBytes)))")
                LabeledContent("Cache recente", value: "\(recents.entries.count) (\(formatBytes(recents.usedBytes)))")
                LabeledContent("Total ocupado", value: formatBytes(totalLocalBytes))
            } header: {
                Text("Resumo")
            } footer: {
                Text("Os arquivos ficam salvos com nomes legíveis em Documentos (`Músicas Baixadas` e `Cache de Músicas`) e também aparecem em Ajustes → Geral → Armazenamento do iPhone → DMusic e no app Arquivos.")
            }
            .themedListRow(theme)

            Section {
                if downloads.entries.isEmpty {
                    Text("Nenhuma música baixada manualmente.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    let dlSongs = downloads.songs
                    ForEach(Array(downloads.entries.enumerated()), id: \.element.song.id) { index, entry in
                        localFileRow(
                            song: entry.song,
                            fileName: entry.fileName,
                            size: downloads.fileSize(for: entry.song.id),
                            isDownloaded: true
                        ) {
                            player.play(
                                songs: dlSongs,
                                startAt: index,
                                source: .library(sectionRaw: LibrarySection.downloads.rawValue, title: "Baixadas")
                            )
                        } onDelete: {
                            downloads.remove(entry.song)
                            refreshSummary()
                        }
                    }
                    .onDelete { offsets in
                        for index in offsets {
                            let entry = downloads.entries[index]
                            downloads.remove(entry.song)
                        }
                        refreshSummary()
                    }
                }
            } header: {
                Text("Músicas Baixadas (\(downloads.entries.count))")
            }
            .themedListRow(theme)

            Section {
                if sortedRecents.isEmpty {
                    Text("Nenhuma música no cache recente.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    let recentSongs = sortedRecents.map(\.song)
                    ForEach(Array(sortedRecents.enumerated()), id: \.element.song.id) { index, entry in
                        localFileRow(
                            song: entry.song,
                            fileName: entry.fileName,
                            size: entry.size,
                            isDownloaded: false
                        ) {
                            player.play(
                                songs: recentSongs,
                                startAt: index,
                                source: .library(sectionRaw: LibrarySection.downloads.rawValue, title: "Cache recente")
                            )
                        } onDelete: {
                            recents.evict(id: entry.song.id)
                            refreshSummary()
                        }
                    }
                    .onDelete { offsets in
                        let snapshot = sortedRecents
                        for index in offsets {
                            recents.evict(id: snapshot[index].song.id)
                        }
                        refreshSummary()
                    }
                }
            } header: {
                Text("Cache de Músicas Recentes (\(sortedRecents.count))")
            }
            .themedListRow(theme)
        }
        .themedListSurface(theme)
        .flatNavigationBar("Arquivos Locais") {
            if !recents.entries.isEmpty {
                FlatTopBarButton(
                    systemImage: "trash",
                    tint: Color(red: 1.0, green: 0.36, blue: 0.38),
                    accessibility: "Limpar cache recente"
                ) {
                    let playing: Set<String> = player.currentSong.map { [$0.id] } ?? []
                    recents.clear(protecting: playing)
                    refreshSummary()
                }
            }
        }
        .onAppear {
            downloads.reconcileWithDisk()
            recents.reconcileWithDisk()
            refreshSummary()
        }
    }

    private func localFileRow(
        song: Song,
        fileName: String,
        size: Int64,
        isDownloaded: Bool,
        onPlay: @escaping () -> Void,
        onDelete: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 10) {
            Button(action: onPlay) {
                HStack(spacing: 10) {
                    CoverArtView(coverArt: song.coverArt, size: 100, cornerRadius: 4)
                        .frame(width: 40, height: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(song.title)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(player.currentSong?.id == song.id ? Color.accentColor : .primary)
                            .lineLimit(1)
                        Text(fileName)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    VStack(alignment: .trailing, spacing: 2) {
                        Image(systemName: isDownloaded ? "arrow.down.circle.fill" : "internaldrive.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(isDownloaded ? Color.accentColor : Color.secondary)
                        Text(formatBytes(size))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(role: .destructive, action: onDelete) {
                Image(systemName: "trash")
                    .font(.system(size: 13))
                    .foregroundStyle(Color(red: 1.0, green: 0.36, blue: 0.38))
                    .frame(width: 30, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Apagar \(fileName)")
        }
        .padding(.vertical, 2)
    }

    private func refreshSummary() {
        SystemSettingsSummary.refresh(downloads: downloads, recents: recents, offlineMode: settings.offlineMode)
    }
}
