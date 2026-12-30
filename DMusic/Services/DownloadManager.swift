import Foundation
import Observation

nonisolated struct DownloadedSong: Codable, Sendable {
    let song: Song
    var fileName: String
}

/// Mantém músicas baixadas em `Documents/Músicas Baixadas` (arquivo original, sem transcodificação),
/// mantendo `index.json` em Application Support.
/// Assim os arquivos locais aparecem na gestão de armazenamento dos Ajustes do iOS e no app Arquivos.
@Observable
@MainActor
final class DownloadManager {
    private(set) var entries: [DownloadedSong] = []
    private(set) var inProgress: Set<String> = []
    var errorMessage: String?
    var client: SubsonicClient?
    @ObservationIgnored var settings: CacheSettings?
    @ObservationIgnored var analysisStore: TrackAnalysisStore?

    var songs: [Song] { entries.map(\.song) }

    @ObservationIgnored private let dir: URL
    @ObservationIgnored private let legacyDir: URL
    @ObservationIgnored private var index: URL { legacyDir.appendingPathComponent("index.json") }

    init() {
        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        dir = docs.appendingPathComponent("Músicas Baixadas", isDirectory: true)
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        legacyDir = appSupport.appendingPathComponent("Downloads", isDirectory: true)

        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try? fm.createDirectory(at: legacyDir, withIntermediateDirectories: true)

        if let data = try? Data(contentsOf: index),
           let list = try? JSONDecoder().decode([DownloadedSong].self, from: data) {
            var migrated: [DownloadedSong] = []
            var didMigrate = false
            var usedNames = Set((try? fm.contentsOfDirectory(atPath: dir.path)) ?? [])

            for var entry in list {
                let docURL = dir.appendingPathComponent(entry.fileName)
                if fm.fileExists(atPath: docURL.path) {
                    migrated.append(entry)
                    continue
                }
                let oldURL = legacyDir.appendingPathComponent(entry.fileName)
                if fm.fileExists(atPath: oldURL.path) {
                    let ext = (entry.fileName as NSString).pathExtension.isEmpty
                        ? (entry.song.suffix ?? "mp3")
                        : (entry.fileName as NSString).pathExtension
                    let readable = RecentSongsCache.makeReadableFileName(for: entry.song, ext: ext, in: dir, usedNames: usedNames)
                    let newURL = dir.appendingPathComponent(readable)
                    if (try? fm.moveItem(at: oldURL, to: newURL)) != nil {
                        entry.fileName = readable
                        usedNames.insert(readable)
                        migrated.append(entry)
                        didMigrate = true
                    } else if (try? fm.moveItem(at: oldURL, to: docURL)) != nil {
                        usedNames.insert(entry.fileName)
                        migrated.append(entry)
                        didMigrate = true
                    }
                }
            }
            entries = migrated
            if didMigrate || migrated.count != list.count {
                save()
            }
        }
    }

    func isDownloaded(_ id: String) -> Bool { entries.contains { $0.song.id == id } }
    func isDownloading(_ id: String) -> Bool { inProgress.contains(id) }

    func localURL(for id: String) -> URL? {
        guard let entry = entries.first(where: { $0.song.id == id }) else { return nil }
        let url = dir.appendingPathComponent(entry.fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func fileName(for id: String) -> String? {
        entries.first { $0.song.id == id }?.fileName
    }

    func fileSize(for id: String) -> Int64 {
        guard let url = localURL(for: id) else { return 0 }
        return Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }

    var totalBytes: Int64 {
        entries.reduce(0) { $0 + fileSize(for: $1.song.id) }
    }

    /// Reconcilia o índice com os arquivos realmente presentes em disco (ex.: se o usuário apagou nos Ajustes do iOS ou no app Arquivos).
    func reconcileWithDisk() {
        let fm = FileManager.default
        let filtered = entries.filter { fm.fileExists(atPath: dir.appendingPathComponent($0.fileName).path) }
        if filtered.count != entries.count {
            entries = filtered
            save()
        }
    }

    func download(_ song: Song) async {
        if settings?.offlineMode == true {
            errorMessage = "Desative o Modo Offline para baixar novas músicas."
            return
        }
        guard let client, !isDownloaded(song.id), !inProgress.contains(song.id),
              let url = client.makeURL("download", ["id": song.id]) else { return }
        inProgress.insert(song.id)
        defer { inProgress.remove(song.id) }
        do {
            let (tmp, resp) = try await URLSession.shared.download(from: url)
            guard (resp as? HTTPURLResponse)?.statusCode == 200,
                  resp.mimeType?.contains("json") != true else {
                throw SubsonicError.badResponse
            }
            let ext = RecentSongsCache.resolveAudioExtension(songSuffix: song.suffix, response: resp)
            let name = RecentSongsCache.makeReadableFileName(for: song, ext: ext, in: dir)
            let dest = dir.appendingPathComponent(name)
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.moveItem(at: tmp, to: dest)
            // Arquivo vazio ou todo zerado: descarta em vez de salvar um download inutilizável
            if RecentSongsCache.isCorruptAudioFile(dest) {
                try? FileManager.default.removeItem(at: dest)
                throw SubsonicError.badResponse
            }
            if let cover = song.coverArt {   // guarda as capas em disco para uso offline
                for size in [100, 300, 600] { _ = await ImageCache.shared.image(id: cover, size: size, client: client) }
            }
            entries.append(DownloadedSong(song: song, fileName: name))
            save()
            analysisStore?.analyzeIfNeeded(songId: song.id, localURL: dest)
        } catch {
            errorMessage = "Falha ao baixar “\(song.title)”: \(error.localizedDescription)"
        }
    }

    func download(_ songs: [Song]) async {
        for s in songs { await download(s) }
    }

    func remove(_ song: Song) {
        guard let e = entries.first(where: { $0.song.id == song.id }) else { return }
        try? FileManager.default.removeItem(at: dir.appendingPathComponent(e.fileName))
        entries.removeAll { $0.song.id == song.id }
        save()
    }

    func remove(_ songs: [Song]) { songs.forEach(remove) }

    private func save() {
        if let data = try? JSONEncoder().encode(entries) { try? data.write(to: index, options: .atomic) }
        syncProtectedCovers()
    }

    func syncProtectedCovers() {
        let ids = Set(entries.compactMap(\.song.coverArt))
        Task { await ImageCache.shared.setProtected(ids) }
    }

    func analyzeExistingFiles() {
        guard let analysisStore else { return }
        for e in entries {
            analysisStore.analyzeIfNeeded(songId: e.song.id, localURL: dir.appendingPathComponent(e.fileName))
        }
    }
}
