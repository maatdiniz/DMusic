import Foundation
import Observation
import SwiftUI // IndexSet.move(fromOffsets:toOffset:)

/// Um pedido do "Mix por IA" já transformado em playlist: o texto, o que o modelo entendeu, as faixas, as avaliações de gostei e não gostei e o
/// histórico do que já tocou. Fica salvo para o usuário reabrir, auditar e tocar quando quiser.
nonisolated struct AIMixEntry: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var createdAt: Date
    var prompt: String
    var title: String
    var summary: String
    var familyNames: [String]   // `GenreFamily.rawValue`
    var minEnergy: Double       // 0…1
    var maxEnergy: Double       // 0…1
    var songs: [Song]           // a playlist, na ordem em que vai tocar
    var ratings: [String: Int]  // songId → +1 (gostei) ou −1 (não gostei)
    var played: [String]        // songIds na ordem em que tocaram neste mix (mais antigo primeiro)
    var lastPlayedAt: Date?

    var families: [GenreFamily] { familyNames.compactMap { GenreFamily(rawValue: $0) } }
    var likedCount: Int { ratings.values.filter { $0 > 0 }.count }
    var dislikedCount: Int { ratings.values.filter { $0 < 0 }.count }
}

@Observable
@MainActor
final class AIMixStore {
    static let shared = AIMixStore()

    private(set) var entries: [AIMixEntry] = []
    @ObservationIgnored private let fileURL: URL
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    private static let maxPlayedHistory = 500

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("AIMixes", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("ai_mixes.json")
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([AIMixEntry].self, from: data) {
            entries = saved
        }
    }

    // MARK: Consulta

    func entry(_ id: String) -> AIMixEntry? { entries.first { $0.id == id } }

    func rating(mixId: String, songId: String) -> Int { entry(mixId)?.ratings[songId] ?? 0 }

    /// Faixas já tocadas neste mix, da mais recente para a mais antiga (sem repetir).
    func playedSongs(mixId: String) -> [Song] {
        guard let e = entry(mixId) else { return [] }
        let byId = Dictionary(e.songs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var seen = Set<String>()
        return e.played.reversed().compactMap { id in seen.insert(id).inserted ? byId[id] : nil }
    }

    /// Resumo das notas de TODOS os mixes (gêneros curtidos e evitados) para entrar no pedido ao modelo. O Apple
    /// Intelligence não aprende sozinho: a memória é nossa e vai junto no prompt. `nil` com menos de 3 notas.
    func tasteHint() -> String? {
        var liked: [GenreFamily: Int] = [:], disliked: [GenreFamily: Int] = [:]
        var total = 0
        for e in entries {
            let byId = Dictionary(e.songs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            for (songId, value) in e.ratings {
                guard let song = byId[songId] else { continue }
                total += 1
                for f in Set(GenreTaxonomy.tags(for: song).map(\.family)).subtracting([.other]) {
                    if value > 0 { liked[f, default: 0] += 1 } else { disliked[f, default: 0] += 1 }
                }
            }
        }
        guard total >= 3 else { return nil }
        func top(_ d: [GenreFamily: Int]) -> String {
            d.sorted { $0.value > $1.value }.prefix(3).map(\.key.rawValue).joined(separator: ", ")
        }
        var parts: [String] = []
        if !liked.isEmpty { parts.append("Gêneros que a pessoa mais curtiu: \(top(liked))") }
        if !disliked.isEmpty { parts.append("Gêneros que a pessoa mais evitou: \(top(disliked))") }
        return parts.isEmpty ? nil : parts.joined(separator: ". ") + "."
    }

    // MARK: Edição

    @discardableResult
    func add(plan: AIMixPlan, prompt: String, songs: [Song]) -> AIMixEntry {
        let e = AIMixEntry(id: UUID().uuidString, createdAt: Date(), prompt: prompt, title: plan.title, summary: plan.summary,
                           familyNames: plan.families.map(\.rawValue), minEnergy: plan.minEnergy, maxEnergy: plan.maxEnergy,
                           songs: songs, ratings: [:], played: [], lastPlayedAt: nil)
        entries.insert(e, at: 0)
        save()
        return e
    }

    func delete(_ id: String) {
        entries.removeAll { $0.id == id }
        save()
    }

    func rename(_ id: String, to title: String) {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        update(id) { $0.title = clean }
    }

    func removeSong(mixId: String, songId: String) {
        update(mixId) { $0.songs.removeAll { $0.id == songId } }
    }

    func moveSongs(mixId: String, from source: IndexSet, to destination: Int) {
        update(mixId) { $0.songs.move(fromOffsets: source, toOffset: destination) }
    }

    func replaceSongs(mixId: String, with songs: [Song]) {
        update(mixId) { e in
            e.songs = songs
            let keep = Set(songs.map(\.id))
            e.ratings = e.ratings.filter { keep.contains($0.key) }
        }
    }

    /// Alterna a nota: tocar de novo no mesmo botão limpa a nota.
    func rate(mixId: String, songId: String, value: Int) {
        update(mixId) { e in
            if e.ratings[songId] == value { e.ratings[songId] = nil } else { e.ratings[songId] = value }
        }
    }

    func recordPlayed(mixId: String, songId: String) {
        update(mixId) { e in
            e.played.append(songId)
            if e.played.count > Self.maxPlayedHistory { e.played.removeFirst(e.played.count - Self.maxPlayedHistory) }
            e.lastPlayedAt = Date()
        }
    }

    func clearHistory(mixId: String) {
        update(mixId) { $0.played = [] }
    }

    func clearRatings(mixId: String) {
        update(mixId) { $0.ratings = [:] }
    }

    private func update(_ id: String, _ change: (inout AIMixEntry) -> Void) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        change(&entries[i])
        save()
    }

    // MARK: Disco

    /// Grava fora da thread principal e junta várias alterações seguidas numa gravação só.
    private func save() {
        let snapshot = entries
        let url = fileURL
        saveTask?.cancel()
        saveTask = Task.detached(priority: .utility) {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }
}
