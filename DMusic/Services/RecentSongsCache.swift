import Foundation
import Observation

nonisolated struct RecentEntry: Codable, Sendable {
    let song: Song
    var fileName: String
    var lastPlayed: Date
    let size: Int64
}

/// Guarda em Documentos (`Documents/Cache de Músicas`) o arquivo das músicas tocadas recentemente
/// (limite em MB, remoção LRU), mantendo `index.json` em Application Support.
/// Assim os arquivos locais também aparecem na gestão de armazenamento dos Ajustes do iOS e no app Arquivos.
@Observable
@MainActor
final class RecentSongsCache {
    private(set) var entries: [RecentEntry] = []
    private(set) var inProgress: Set<String> = []
    var client: SubsonicClient?
    @ObservationIgnored var settings: CacheSettings?
    @ObservationIgnored var analysisStore: TrackAnalysisStore?
    @ObservationIgnored private var inFlightTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private let dir: URL
    @ObservationIgnored private let legacyDir: URL
    @ObservationIgnored private var index: URL { legacyDir.appendingPathComponent("index.json") }

    var usedBytes: Int64 { entries.reduce(0) { $0 + $1.size } }
    /// Mais recentes primeiro.
    var songs: [Song] { entries.sorted { $0.lastPlayed > $1.lastPlayed }.map(\.song) }

    init() {
        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        dir = docs.appendingPathComponent("Cache de Músicas", isDirectory: true)
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        legacyDir = appSupport.appendingPathComponent("RecentSongs", isDirectory: true)

        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try? fm.createDirectory(at: legacyDir, withIntermediateDirectories: true)

        if let data = try? Data(contentsOf: index),
           let list = try? JSONDecoder().decode([RecentEntry].self, from: data) {
            var migrated: [RecentEntry] = []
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
                    let readable = Self.makeReadableFileName(for: entry.song, ext: ext, in: dir, usedNames: usedNames)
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

    func localURL(for id: String) -> URL? {
        guard let entry = entries.first(where: { $0.song.id == id }) else { return nil }
        let url = dir.appendingPathComponent(entry.fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func fileName(for id: String) -> String? {
        entries.first { $0.song.id == id }?.fileName
    }

    func fileSize(for id: String) -> Int64 {
        entries.first { $0.song.id == id }?.size ?? 0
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

    /// Remove do cache uma faixa cujo arquivo não pode ser usado (ex.: corrompido) ou foi excluído manualmente pelo usuário.
    func evict(id: String) {
        guard let e = entries.first(where: { $0.song.id == id }) else { return }
        remove(e)
        save()
    }

    /// `true` quando o arquivo está vazio ou os primeiros 64 KB são só zeros (sem cabeçalho de áudio).
    nonisolated static func isCorruptAudioFile(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return true }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: 64 * 1024), !head.isEmpty else { return true }
        return !head.contains { $0 != 0 }
    }

    func touch(_ id: String) {
        guard let i = entries.firstIndex(where: { $0.song.id == id }) else { return }
        entries[i].lastPlayed = Date()
        save()
    }

    /// Baixa a música em segundo plano para o cache (se habilitado e online). `protecting` = ids que não podem ser removidos agora.
    /// Quando `forceForAutomix` é `true`, baixa mesmo em conexão marcada como `isExpensive` (ex.: Tailscale/VPN/Celular) para garantir que a próxima música esteja 100% pronta e analisada localmente antes do mix.
    /// Se outro fluxo (ex.: lookahead) já iniciou o download desta faixa, aguarda o mesmo `Task` terminar em vez de retornar cedo sem arquivo local!
    func cache(_ song: Song, protecting: Set<String>, forceForAutomix: Bool = false) async {
        if localURL(for: song.id) != nil { return }
        if settings?.offlineMode == true || !NetworkMonitor.shared.isConnectedToServer { return }
        if let existing = inFlightTasks[song.id] {
            await existing.value
            return
        }
        let limit = settings?.recentLimitMB ?? 1000
        if !forceForAutomix, settings?.cacheOnlyWifi == true, NetworkMonitor.shared.isExpensive { return }
        let effectiveLimit = max(limit, forceForAutomix ? 500 : 0)
        guard effectiveLimit > 0, let client,
              let url = client.makeURL("download", ["id": song.id]) else { return }

        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let (tmp, resp) = try await URLSession.shared.download(from: url)
                guard (resp as? HTTPURLResponse)?.statusCode == 200, resp.mimeType?.contains("json") != true else { return }
                let ext = Self.resolveAudioExtension(songSuffix: song.suffix, response: resp)
                let name = Self.makeReadableFileName(for: song, ext: ext, in: self.dir)
                let dest = self.dir.appendingPathComponent(name)
                try? FileManager.default.removeItem(at: dest)
                try FileManager.default.moveItem(at: tmp, to: dest)
                // Descarta downloads corrompidos (ex.: arquivo do tamanho certo mas todo zerado) para não envenenar o cache
                if Self.isCorruptAudioFile(dest) {
                    try? FileManager.default.removeItem(at: dest)
                    print("[CACHE] Download corrompido descartado: \(song.title) (\(name))")
                    return
                }
                if let cover = song.coverArt {
                    _ = await ImageCache.shared.image(id: cover, size: 300, client: client)
                }
                let size = (try? dest.resourceValues(forKeys: [.fileSizeKey]).fileSize).flatMap { $0 }.map(Int64.init) ?? 0
                if self.localURL(for: song.id) == nil {
                    self.entries.append(RecentEntry(song: song, fileName: name, lastPlayed: Date(), size: size))
                }
                self.trim(protecting: protecting.union([song.id]))
                self.save()
                self.analysisStore?.analyzeIfNeeded(songId: song.id, localURL: dest)
            } catch {}
        }

        inFlightTasks[song.id] = task
        inProgress.insert(song.id)
        defer {
            inFlightTasks.removeValue(forKey: song.id)
            inProgress.remove(song.id)
        }
        await task.value
    }

    func trim(protecting: Set<String> = []) {
        let limit = Int64(settings?.recentLimitMB ?? 0) * 1024 * 1024
        var total = usedBytes
        for e in entries.sorted(by: { $0.lastPlayed < $1.lastPlayed }) where total > limit && !protecting.contains(e.song.id) {
            remove(e)
            total -= e.size
        }
        save()
    }

    func clear(protecting: Set<String> = []) {
        for e in entries where !protecting.contains(e.song.id) { remove(e) }
        save()
    }

    private func remove(_ e: RecentEntry) {
        try? FileManager.default.removeItem(at: dir.appendingPathComponent(e.fileName))
        entries.removeAll { $0.song.id == e.song.id }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(entries) { try? data.write(to: index, options: .atomic) }
    }

    func analyzeExistingFiles() {
        guard let analysisStore else { return }
        for e in entries {
            analysisStore.analyzeIfNeeded(songId: e.song.id, localURL: dir.appendingPathComponent(e.fileName))
        }
    }

    /// Gera um nome de arquivo legível (`Artista - Título.ext`) seguro para o sistema de arquivos do iOS,
    /// garantindo unicidade quando houver duas faixas com o mesmo nome.
    nonisolated static func makeReadableFileName(
        for song: Song,
        ext: String,
        in directory: URL,
        usedNames: Set<String> = []
    ) -> String {
        let rawArtist = (song.displayArtist ?? song.artist ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let rawTitle = song.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawBase = rawArtist.isEmpty ? rawTitle : "\(rawArtist) - \(rawTitle)"
        let cleanExt = ext.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let finalExt = cleanExt.isEmpty ? "mp3" : cleanExt

        let invalid = CharacterSet(charactersIn: "/\\:*?\"<>|\0\n\r\t")
        let sanitizedParts = rawBase.components(separatedBy: invalid).joined(separator: " ")
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
        var base = sanitizedParts.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        if base.isEmpty {
            base = song.id.replacingOccurrences(of: "/", with: "_")
        }
        if base.count > 100 {
            base = String(base.prefix(100)).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let fm = FileManager.default
        let primary = "\(base).\(finalExt)"
        if !usedNames.contains(primary), !fm.fileExists(atPath: directory.appendingPathComponent(primary).path) {
            return primary
        }
        let shortId = String(song.id.replacingOccurrences(of: "/", with: "_").prefix(6))
        let withId = "\(base) [\(shortId)].\(finalExt)"
        if !usedNames.contains(withId), !fm.fileExists(atPath: directory.appendingPathComponent(withId).path) {
            return withId
        }
        var n = 2
        while true {
            let candidate = "\(base) [\(shortId)-\(n)].\(finalExt)"
            if !usedNames.contains(candidate), !fm.fileExists(atPath: directory.appendingPathComponent(candidate).path) {
                return candidate
            }
            n += 1
        }
    }

    static func resolveAudioExtension(songSuffix: String?, response: URLResponse) -> String {
        if let s = songSuffix?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !s.isEmpty {
            return s
        }
        if let suggested = response.suggestedFilename {
            let ext = (suggested as NSString).pathExtension.lowercased()
            if !ext.isEmpty { return ext }
        }
        let mime = (response.mimeType ?? "").lowercased()
        if mime.contains("flac") { return "flac" }
        if mime.contains("mp4") || mime.contains("m4a") || mime.contains("aac") { return "m4a" }
        if mime.contains("wav") { return "wav" }
        if mime.contains("ogg") { return "ogg" }
        if mime.contains("opus") { return "opus" }
        return "mp3"
    }
}
