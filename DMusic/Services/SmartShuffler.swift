import Foundation

/// Algoritmo Smart Shuffle e cálculo de compatibilidade (BPM + Vibe/Timbre + Roda de Camelot + Energia)
/// seguindo pontuação 0–100 e multi-start com limite de tempo.
nonisolated enum SmartShuffler {
    struct TrackMeta: Sendable {
        let id: String
        let titleKey: String // Título normalizado para nunca enfileirar versões repetidas da mesma música
        let bpm: Double
        let camelot: CamelotKey
        let energy: Double // 0.0 a 1.0
        let vibe: [Float]? // Vetor 24D Z-score L2 (timbre, bandas, harmonia/percussão, groove)
        let genre: String? // Gênero normalizado (Navidrome) para desempate sutil
        // Foco de gênero: famílias da faixa (já com os ajustes do usuário) e as da faixa âncora do mix
        var families: Set<GenreFamily> = []
        var anchorFamilies: Set<GenreFamily> = []
        var genreWeight: Double = 0 // 0 = variar entre gêneros; 1 = priorizar a família da âncora
        // Foco de energia: energia da faixa âncora e peso (0 = sem foco)
        var anchorEnergy: Double? = nil
        var energyWeight: Double = 0
        // Para não tocar o mesmo artista ou o mesmo álbum em seguida
        var artistKeys: Set<String> = []
        var albumKey: String = ""
    }

    /// Chaves de artista (individuais, minúsculas) e de álbum de uma faixa, usadas no espaçamento da fila.
    static func spacingKeys(for song: Song) -> (artists: Set<String>, album: String) {
        let names = ArtistParser.artists(for: song).map { $0.name.lowercased() }
        let album = song.albumId ?? song.album?.lowercased() ?? ""
        return (Set(names), album)
    }

    /// Penalidade por tocar o mesmo álbum (−30) ou o mesmo artista (−22) em seguida.
    static func spacingPenalty(from a: TrackMeta, to b: TrackMeta) -> Double {
        if !a.albumKey.isEmpty, a.albumKey == b.albumKey { return -30 }
        if !a.artistKeys.isEmpty, !a.artistKeys.isDisjoint(with: b.artistKeys) { return -22 }
        return 0
    }

    /// Como a fila deve tratar gênero ao começar um Mix DJ a partir de uma faixa.
    enum MixFocus: String, Sendable, CaseIterable {
        case variety      // só som (BPM, tom, vibe, energia): comportamento antigo
        case genre        // prioriza o(s) gênero(s) da faixa inicial, mas deixa vizinhos entrarem
        case strictGenre  // só faixas do(s) gênero(s) da faixa inicial (ampliando com vizinhos se faltar)
        case energy       // prioriza faixas com energia parecida com a da faixa inicial
        case strictEnergy // só faixas com energia parecida com a da faixa inicial
    }

    struct GenreFocus: Sendable {
        var weight: Double
        var anchorFamilies: Set<GenreFamily>
        var energyWeight: Double = 0
        var anchorEnergy: Double? = nil
        static let none = GenreFocus(weight: 0, anchorFamilies: [])

        /// `families` escolhe explicitamente quais famílias focar; sem ele vale o conjunto de gêneros da âncora. Nos
        /// modos de energia vale `energy` (a energia da faixa inicial, 0…1).
        static func make(anchor: Song?, mode: MixFocus, families: Set<GenreFamily>? = nil, energy: Double? = nil) -> GenreFocus {
            switch mode {
            case .variety:
                return .none
            case .energy, .strictEnergy:
                guard let energy else { return .none }
                return GenreFocus(weight: 0, anchorFamilies: [], energyWeight: 1, anchorEnergy: energy)
            case .genre, .strictGenre:
                let base = families ?? anchor.map { Set(GenreTaxonomy.tags(for: $0).map(\.family)) } ?? []
                let fams = base.subtracting([.other])
                return fams.isEmpty ? .none : GenreFocus(weight: 1, anchorFamilies: fams)
            }
        }
    }

    /// 1 = mesma família; 0,4 = famílias vizinhas; 0 = sem relação; 0,35 = gênero desconhecido (neutro).
    static func genreAffinity(_ x: Set<GenreFamily>, _ y: Set<GenreFamily>) -> Double {
        let x = x.subtracting([.other]), y = y.subtracting([.other])
        if x.isEmpty || y.isEmpty { return 0.35 }
        if !x.isDisjoint(with: y) { return 1 }
        for f in x where f.neighbors.contains(where: { y.contains($0) }) { return 0.4 }
        return 0
    }

    /// Ajuste de pontos pelo foco de energia: de +15 (mesma energia) a −15 (a 0,35 ou mais de distância da faixa inicial).
    static func energyFocusAdjustment(to b: TrackMeta) -> Double {
        guard b.energyWeight > 0, let e0 = b.anchorEnergy else { return 0 }
        let affinity = max(0, 1 - abs(b.energy - e0) / 0.35)
        return b.energyWeight * (30.0 * affinity - 15.0)
    }

    /// Ajuste de pontos pelo foco de gênero: de +12 (mesma família) a −22 (sem relação). Peso 0 não muda nada.
    static func genreAdjustment(from a: TrackMeta, to b: TrackMeta) -> Double {
        let w = b.genreWeight
        guard w > 0 else { return 0 }
        let pair = genreAffinity(a.families, b.families)
        let anchor = b.anchorFamilies.isEmpty ? pair : genreAffinity(b.anchorFamilies, b.families)
        let aff = 0.6 * pair + 0.4 * anchor
        return w * (34.0 * aff - 22.0)
    }

    /// Normaliza o título para detectar duplicatas/versões da mesma música
    /// (ex.: "Control Freak", "Schacke - Control Freak", "Control Freak (Mixed)",
    /// "01. PETERBLUE - Latin Lovers (Sufriendo Por Ella)" vs "Sufriendo Por Ella").
    static func normalizedTitleKey(_ raw: String, artist: String? = nil) -> String {
        let keys = normalizedTitleKeys(raw, artist: artist)
        return keys.first ?? ""
    }

    /// Retorna todas as chaves canônicas de título de uma faixa (incluindo subtítulo entre parênteses
    /// quando não for tag de edição) para capturar duplicatas como `"01. PETERBLUE - Latin Lovers (Sufriendo Por Ella)"`
    /// e `"Sufriendo Por Ella"`.
    static func normalizedTitleKeys(_ raw: String, artist: String? = nil) -> [String] {
        var s = raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // 1. Remove numeração inicial de faixa: "01. ", "02 - ", "1. ", etc.
        if let numMatch = s.range(of: #"^\d{1,3}\s*[\.\-\)]\s*"#, options: .regularExpression) {
            s = String(s[numMatch.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // 2. Remove prefixo "Artista - Título" se presente
        if let dashRange = s.range(of: " - ") {
            let suffix = String(s[dashRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if suffix.count >= 3 {
                s = suffix
            }
        }

        // 3. Remove sufixos "featuring ...", "feat. ...", "ft. ..."
        for featToken in [" featuring ", " feat. ", " feat ", " ft. ", " ft "] {
            if let r = s.range(of: featToken) {
                let prefix = String(s[..<r.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                if prefix.count >= 2 {
                    s = prefix
                }
            }
        }

        // 4. Extrai ou remove sufixos entre parênteses/colchetes:
        //    - Se for tag de edição ((Mixed), (Edit), (Original Mix), (Bootleg), etc.), descarta.
        //    - Se for um subtítulo real da música (ex.: "Latin Lovers (Sufriendo Por Ella)"), guarda AMBOS
        //      (o título principal e o subtítulo) para que nenhuma cópia com o subtítulo toque em seguida!
        let editionTokens = [
            "mixed", "edit", "mastered", "remaster", "remastered", "original mix",
            "extended", "radio", "clean", "explicit", "version", "mix", "bootleg",
            "remix", "vip", "dub", "club", "instrumental", "acapella", "rework", "flip"
        ]
        var altKeys: [String] = []
        while let open = s.lastIndex(where: { $0 == "(" || $0 == "[" }),
              let close = s[open...].firstIndex(where: { $0 == ")" || $0 == "]" }),
              close == s.index(before: s.endIndex) {
            let inner = s[s.index(after: open)..<close].trimmingCharacters(in: .whitespacesAndNewlines)
            let before = String(s[..<open]).trimmingCharacters(in: .whitespacesAndNewlines)
            if editionTokens.contains(where: { inner.contains($0) }) {
                s = before
            } else {
                let innerClean = cleanAlphanumeric(inner)
                if innerClean.count >= 4 {
                    altKeys.append(innerClean)
                }
                s = before
            }
        }

        let mainClean = cleanAlphanumeric(s)
        var out: [String] = []
        if !mainClean.isEmpty { out.append(mainClean) }
        for k in altKeys where !out.contains(k) {
            out.append(k)
        }
        return out
    }

    private static func cleanAlphanumeric(_ str: String) -> String {
        let cleaned = str.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        return String(cleaned).split(separator: " ").joined(separator: " ")
    }

    struct ScoreBreakdown: Sendable {
        let bpmPoints: Double
        let camelotPoints: Double
        let energyPoints: Double
        let vibePoints: Double
        let vibeSimilarity: Double?
        let total: Double
    }

    /// Cosseno entre dois vetores de vibe L2-normalizados (`-1.0 ... +1.0`).
    static func vibeCosine(_ a: [Float]?, _ b: [Float]?) -> Double? {
        guard let a, let b, !a.isEmpty, a.count == b.count else { return nil }
        var dot: Double = 0
        for i in 0..<a.count {
            dot += Double(a[i]) * Double(b[i])
        }
        return min(1.0, max(-1.0, dot))
    }

    /// Calcula pontuação detalhada de 0 a 100 entre duas faixas (com consciência de Vibe/Emoção).
    static func scoreBreakdown(from a: TrackMeta, to b: TrackMeta) -> ScoreBreakdown {
        // Nunca pontua bem duas versões/cópias da mesma música seguidas
        if !a.titleKey.isEmpty && a.titleKey == b.titleKey {
            return ScoreBreakdown(
                bpmPoints: 0,
                camelotPoints: 0,
                energyPoints: 0,
                vibePoints: 0,
                vibeSimilarity: 0,
                total: 0
            )
        }

        let hasVibe = (a.vibe?.isEmpty == false) && (b.vibe?.isEmpty == false) && a.vibe?.count == b.vibe?.count
        let sameGenre: Bool = {
            guard let ga = a.genre, let gb = b.genre, !ga.isEmpty, !gb.isEmpty else { return false }
            return ga == gb
        }()

        if hasVibe, let cos = vibeCosine(a.vibe, b.vibe) {
            // Modo Vibe-Aware (total 100 pts):
            //   BPM: 36 pts | Vibe/Clima/Timbre: 36 pts | Camelot: 20 pts | Energia: 8 pts
            let bpmPts = bpmScore(bpmA: a.bpm, bpmB: b.bpm) * (36.0 / 50.0)
            let camPts = camelotScore(keyA: a.camelot, keyB: b.camelot) * (20.0 / 35.0)
            let engPts = energyScore(energyA: a.energy, energyB: b.energy) * (8.0 / 15.0)

            // Mapeia cosseno [-0.15 ... +0.92] -> [0 ... 1] com curva que premia fortemente mesma atmosfera/timbre
            let simNorm = min(1.0, max(0.0, (cos + 0.15) / 1.07))
            var vibePts = 36.0 * pow(simNorm, 1.45)
            // Penalidade severa de choque de clima (evita misturar eletrônica/techno com reggaeton/funk)
            if cos < 0.28 {
                let clash = min(1.0, (0.28 - cos) / 0.55)
                vibePts -= 30.0 * clash
            }
            let genreBonus = sameGenre ? 4.0 : 0.0
            let base = bpmPts + camPts + engPts + vibePts + genreBonus + genreAdjustment(from: a, to: b) + energyFocusAdjustment(to: b)
                + spacingPenalty(from: a, to: b)
            let total = min(100.0, max(0.0, base + priorAdjustment(base: base, from: a, to: b)))
            return ScoreBreakdown(
                bpmPoints: bpmPts,
                camelotPoints: camPts,
                energyPoints: engPts,
                vibePoints: max(0.0, vibePts),
                vibeSimilarity: simNorm,
                total: total
            )
        } else {
            // Fallback sem vetor de vibe: teto de 75 pts para nunca roubar lugar de uma faixa com Vibe IA confirmada
            let bpmPts = bpmScore(bpmA: a.bpm, bpmB: b.bpm)
            let camPts = camelotScore(keyA: a.camelot, keyB: b.camelot)
            let engPts = energyScore(energyA: a.energy, energyB: b.energy)
            let genreBonus = sameGenre ? 5.0 : 0.0
            let base = (bpmPts + camPts + engPts + genreBonus) * 0.75 + (genreAdjustment(from: a, to: b) + energyFocusAdjustment(to: b)) * 0.75
                + spacingPenalty(from: a, to: b)
            let total = min(75.0, max(0.0, base + priorAdjustment(base: base, from: a, to: b)))
            return ScoreBreakdown(
                bpmPoints: bpmPts,
                camelotPoints: camPts,
                energyPoints: engPts,
                vibePoints: 0.0,
                vibeSimilarity: nil,
                total: total
            )
        }
    }

    /// k-NN dos vereditos do usuário (`TransitionPrior`). Só consulta pares que já têm chance de entrar na fila, para não
    /// pesar nos milhares de pares claramente incompatíveis.
    @inline(__always)
    private static func priorAdjustment(base: Double, from a: TrackMeta, to b: TrackMeta) -> Double {
        base >= 40 ? TransitionPrior.shared.adjustment(from: a, to: b) : 0
    }

    /// Calcula a compatibilidade de 0 a 100 entre duas faixas.
    static func compatibilityScore(from a: TrackMeta, to b: TrackMeta) -> Double {
        scoreBreakdown(from: a, to: b).total
    }

    /// Peso máximo: 50 pontos (com Dual-Deck Tempo Bridge aceita até ±15% de diferença de BPM para beatmatch).
    /// Prefere fortemente mesmo andamento real (1:1) em vez de saltos de metade/dobro do tempo (2:1 / 1:2).
    static func bpmScore(bpmA: Double, bpmB: Double) -> Double {
        guard bpmA > 0, bpmB > 0 else { return 0 }
        let d1 = abs(1.0 - (bpmB / bpmA))
        let d2 = abs(1.0 - ((bpmB * 2.0) / bpmA)) + 0.045
        let d3 = abs(1.0 - ((bpmB * 0.5) / bpmA)) + 0.045
        let minDiff = min(d1, min(d2, d3))
        let maxAllowedDiff = 0.15
        if minDiff > maxAllowedDiff {
            return 0.0
        }
        return 50.0 * pow(1.0 - (minDiff / maxAllowedDiff), 1.35)
    }

    /// Retorna o fator de ajuste alvo (`target_rate_a`) e `initial_rate_b` dividindo grandes diferenças entre os 2 decks.
    static func bestDualRates(bpmA: Double, bpmB: Double) -> (rateA: Float, rateB: Float) {
        guard bpmA > 0, bpmB > 0 else { return (1.0, 1.0) }
        let ratios = [
            bpmB / bpmA,
            (bpmB * 2.0) / bpmA,
            (bpmB * 0.5) / bpmA
        ]
        guard let best = ratios.min(by: { abs(1.0 - $0) < abs(1.0 - $1) }) else { return (1.0, 1.0) }
        let diff = abs(1.0 - best)
        if diff > 0.15 { return (1.0, 1.0) }
        if diff <= 0.08 {
            return (Float(min(max(best, 0.92), 1.08)), 1.0)
        }
        // Divide a ponte de BPM entre Deck A (até ±8%) e Deck B (resto até ±7%)
        let clampedA = min(max(best, 0.92), 1.08)
        let rateB = clampedA / best
        return (Float(clampedA), Float(min(max(rateB, 0.93), 1.07)))
    }

    /// Peso máximo: 35 pontos.
    static func camelotScore(keyA: CamelotKey, keyB: CamelotKey) -> Double {
        let rawDiff = abs(keyA.number - keyB.number)
        let circularDiff = min(rawDiff, 12 - rawDiff)
        let sameLetter = keyA.letter == keyB.letter

        if circularDiff == 0 && sameLetter { return 35.0 } // Mesmo tom (ex.: 8A -> 8A)
        if circularDiff == 1 && sameLetter { return 30.0 } // Vizinho na roda (ex.: 8A -> 9A / 7A)
        if circularDiff == 0 && !sameLetter { return 28.0 } // Relativo maior/menor (ex.: 8A -> 8B)
        if circularDiff == 2 && sameLetter { return 15.0 } // Salto de energia (+2 na roda)
        return 0.0
    }

    /// Peso máximo: 15 pontos.
    static func energyScore(energyA: Double, energyB: Double) -> Double {
        let diff = abs(energyA - energyB)
        return 15.0 * max(0.0, 1.0 - diff)
    }

    private static func normalizedGenre(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return clean.isEmpty ? nil : clean
    }

    private static func toTrackMeta(_ meta: TrackMixMetadata, title: String = "", artist: String? = nil, genre: String? = nil,
                                    families: Set<GenreFamily> = [], focus: GenreFocus = .none, song: Song? = nil) -> TrackMeta? {
        guard let cam = CamelotKey(code: meta.camelot) else { return nil }
        let spacing = song.map { spacingKeys(for: $0) }
        return TrackMeta(
            id: meta.songId,
            titleKey: normalizedTitleKey(title, artist: artist),
            bpm: meta.effectiveBPM,
            camelot: cam,
            energy: meta.energy ?? 0.5,
            vibe: meta.vibe,
            genre: normalizedGenre(genre),
            families: families,
            anchorFamilies: focus.anchorFamilies,
            genreWeight: focus.weight,
            anchorEnergy: focus.anchorEnergy,
            energyWeight: focus.energyWeight,
            artistKeys: spacing?.artists ?? [],
            albumKey: spacing?.album ?? ""
        )
    }

    /// Passada final em toda a fila (inclusive faixas sem análise): se duas faixas seguidas são do mesmo álbum ou artista,
    /// troca a segunda pela vizinha mais próxima (até 12 posições à frente) que não crie outro conflito. A primeira faixa
    /// nunca sai do lugar. Se não houver troca possível (ex.: pool de um artista só), deixa como está.
    static func spreadSameArtistAndAlbum(_ queue: [Song]) -> [Song] {
        let n = queue.count
        guard n > 2 else { return queue }
        var items = queue
        var keys = items.map { spacingKeys(for: $0) }

        func conflict(_ x: Int, _ y: Int) -> Bool {
            if !keys[x].album.isEmpty, keys[x].album == keys[y].album { return true }
            return !keys[x].artists.isEmpty && !keys[x].artists.isDisjoint(with: keys[y].artists)
        }

        for i in 1..<n where conflict(i - 1, i) {
            for j in (i + 1)..<min(n, i + 13) {
                // Depois da troca: j fica ao lado de i-1 e (j+1 não existe ou não conflita com i); i vai para a posição j
                let okAtI = !conflict(i - 1, j) && (i + 1 == j ? !conflict(j, i) : !conflict(j, i + 1))
                let okAtJ = !conflict(j - 1 == i ? j : j - 1, i) && (j + 1 >= n || !conflict(i, j + 1))
                if okAtI && okAtJ {
                    items.swapAt(i, j)
                    keys.swapAt(i, j)
                    break
                }
            }
        }
        return items
    }

    /// Remove duplicatas de mesmo título na fila do Smart Shuffle (ex.: mesma música em MP3 e FLAC ou versões repetidas),
    /// mantendo sempre a faixa âncora e, entre duplicatas, preferindo a analisada por IA (`allin1` com vibe) e de maior qualidade.
    private static func deduplicateSameTitles(
        songs: [Song],
        metadata: [String: TrackMixMetadata],
        anchor: Song?
    ) -> [Song] {
        func qualityRank(_ song: Song) -> Int {
            var score = 0
            if let m = metadata[song.id] {
                if m.analyzer == "allin1" { score += 10_000 }
                if m.vibe?.isEmpty == false { score += 5_000 }
            }
            if song.isHiRes { score += 2_000 }
            let suffix = (song.suffix ?? "").lowercased()
            if suffix == "flac" || suffix == "alac" || suffix == "wav" || suffix == "aiff" { score += 1_000 }
            score += min(song.bitRate ?? 0, 999)
            return score
        }

        var bestByGroup: [String: Song] = [:]
        var keyToGroup: [String: String] = [:]
        var orderGroups: [String] = []

        if let anchor {
            let aKeys = normalizedTitleKeys(anchor.title, artist: anchor.artist)
            let gId = aKeys.first ?? "__id_\(anchor.id)"
            bestByGroup[gId] = anchor
            orderGroups.append(gId)
            for k in aKeys { keyToGroup[k] = gId }
        }

        for song in songs {
            if let anchor, song.id == anchor.id { continue }
            let keys = normalizedTitleKeys(song.title, artist: song.artist)
            guard let primaryKey = keys.first, !primaryKey.isEmpty else {
                let gId = "__id_\(song.id)"
                bestByGroup[gId] = song
                orderGroups.append(gId)
                continue
            }

            if let matchedGroup = keys.compactMap({ keyToGroup[$0] }).first,
               let existing = bestByGroup[matchedGroup] {
                for k in keys { keyToGroup[k] = matchedGroup }
                if let anchor, existing.id == anchor.id { continue }
                if qualityRank(song) > qualityRank(existing) {
                    bestByGroup[matchedGroup] = song
                }
            } else {
                bestByGroup[primaryKey] = song
                orderGroups.append(primaryKey)
                for k in keys { keyToGroup[k] = primaryKey }
            }
        }
        return orderGroups.compactMap { bestByGroup[$0] }
    }

    /// Executa algoritmo guloso com consciência de escassez de BPM + Top K controlado + Multi-Start
    /// seguido de reparo global (Relocação Or-Opt-1 + 2-Opt Reversal) para manter a qualidade de mixagem
    /// mesmo em bibliotecas grandes (300–750+ faixas) do início até a última música da fila.
    static func smartShuffle(
        songs: [Song],
        metadata: [String: TrackMixMetadata],
        startingWith anchor: Song? = nil,
        maxAttempts: Int = 6,
        maxDurationSec: TimeInterval = 0.28,
        topK: Int = 3,
        genreFocus: GenreFocus = .none
    ) -> [Song] {
        guard songs.count > 1 else { return songs }

        // Deduplica versões repetidas do mesmo título antes de montar a fila
        let uniqueSongs = deduplicateSameTitles(songs: songs, metadata: metadata, anchor: anchor)
        guard uniqueSongs.count > 1 else { return uniqueSongs }

        // Separa em: analisadas no servidor `allin1` (com beatgrid + vetor Vibe 24D), analisadas só localmente e sem análise.
        // Mantém sempre o bloco `allin1` separado na frente para evitar que faixas `MIX LOCAL` (sem Vibe e sem beatgrid)
        // furem a fila e causem saltos de estilo (ex.: eletrônica -> reggaeton) ou batidas desalinhadas.
        var serverEntries: [(song: Song, meta: TrackMeta)] = []
        var localEntries: [(song: Song, meta: TrackMeta)] = []
        var unanalyzedSongs: [Song] = []
        for s in uniqueSongs {
            if let raw = metadata[s.id], let tm = toTrackMeta(raw, title: s.title, artist: s.artist, genre: s.genre,
                                                         families: genreFocus.weight > 0 ? Set(GenreTaxonomy.tags(for: s).map(\.family)) : [],
                                                         focus: genreFocus, song: s) {
                if raw.analyzer == "allin1" {
                    serverEntries.append((s, tm))
                } else {
                    localEntries.append((s, tm))
                }
            } else {
                unanalyzedSongs.append(s)
            }
        }

        var finalQueue: [Song] = []
        finalQueue.reserveCapacity(uniqueSongs.count)

        let anchorInServer = anchor.map { anc in serverEntries.contains(where: { $0.song.id == anc.id }) } ?? false
        let anchorInLocal = anchor.map { anc in localEntries.contains(where: { $0.song.id == anc.id }) } ?? false

        if let anchor, !anchorInServer {
            finalQueue.append(anchor)
        }
        let orderedServer = bestMixOrder(
            for: serverEntries,
            anchorId: anchorInServer ? anchor?.id : nil,
            maxAttempts: maxAttempts,
            maxDurationSec: maxDurationSec,
            topK: topK
        )
        finalQueue.append(contentsOf: orderedServer)

        let remainingLocal = (anchor != nil && !anchorInServer && anchorInLocal)
            ? localEntries.filter { $0.song.id != anchor?.id }
            : localEntries
        let orderedLocal = bestMixOrder(
            for: remainingLocal,
            anchorId: nil,
            maxAttempts: maxAttempts,
            maxDurationSec: maxDurationSec,
            topK: topK
        )
        finalQueue.append(contentsOf: orderedLocal)

        let remUnanalyzed = (anchor != nil && !anchorInServer && !anchorInLocal)
            ? unanalyzedSongs.filter { $0.id != anchor?.id }
            : unanalyzedSongs
        finalQueue.append(contentsOf: remUnanalyzed.shuffled())

        return spreadSameArtistAndAlbum(finalQueue)
    }

    /// Monta o relatório detalhado (`SmartShuffleRunLog`) cobrindo TODA a fila (sem corte de 100 faixas).
    static func buildShuffleReport(
        orderedSongs: [Song],
        metadata: [String: TrackMixMetadata]
    ) -> SmartShuffleRunLog {
        var aiCount = 0
        var localCount = 0
        var unCount = 0
        for s in orderedSongs {
            if let m = metadata[s.id] {
                if m.analyzer == "allin1" { aiCount += 1 }
                else { localCount += 1 }
            } else {
                unCount += 1
            }
        }

        var steps: [SmartShuffleStepLog] = []
        steps.reserveCapacity(max(0, orderedSongs.count - 1))
        var sumScore = 0.0
        var minScore = Double.infinity
        var beatmatchPairs = 0
        var scoredPairs = 0

        for i in 1..<orderedSongs.count {
            let prev = orderedSongs[i - 1]
            let cur = orderedSongs[i]
            let mA = metadata[prev.id]
            let mB = metadata[cur.id]
            let tmA = mA.flatMap { toTrackMeta($0, title: prev.title, artist: prev.artist, genre: prev.genre) }
            let tmB = mB.flatMap { toTrackMeta($0, title: cur.title, artist: cur.artist, genre: cur.genre) }

            let bpmPts: Double
            let camPts: Double
            let engPts: Double
            let vibePts: Double
            let vibeSim: Double?
            let pairTotal: Double
            if let a = tmA, let b = tmB {
                let bd = scoreBreakdown(from: a, to: b)
                bpmPts = bd.bpmPoints
                camPts = bd.camelotPoints
                engPts = bd.energyPoints
                vibePts = bd.vibePoints
                vibeSim = bd.vibeSimilarity
                pairTotal = bd.total
                sumScore += pairTotal
                if pairTotal < minScore { minScore = pairTotal }
                if bpmPts > 0 { beatmatchPairs += 1 }
                scoredPairs += 1
            } else {
                bpmPts = 0
                camPts = 0
                engPts = 0
                vibePts = 0
                vibeSim = nil
                pairTotal = 0
            }

            let tag: String
            if mB?.analyzer == "allin1" { tag = "IA allin1" }
            else if mB != nil { tag = "Local" }
            else { tag = "Sem análise" }

            steps.append(
                SmartShuffleStepLog(
                    position: i + 1,
                    fromTitle: prev.title,
                    toTitle: cur.title,
                    toArtist: cur.artist ?? "",
                    bpmFrom: mA?.effectiveBPM ?? 0,
                    bpmTo: mB?.effectiveBPM ?? 0,
                    camelotFrom: mA?.camelot ?? "—",
                    camelotTo: mB?.camelot ?? "—",
                    energyFrom: mA?.energy ?? 0,
                    energyTo: mB?.energy ?? 0,
                    bpmPoints: bpmPts,
                    camelotPoints: camPts,
                    energyPoints: engPts,
                    vibePoints: vibePts,
                    vibeSimilarity: vibeSim,
                    totalScore: pairTotal,
                    sourceTag: tag
                )
            )
        }

        let avg = scoredPairs > 0 ? (sumScore / Double(scoredPairs)) : 0
        let resolvedMin = (scoredPairs > 0 && minScore.isFinite) ? minScore : 0
        return SmartShuffleRunLog(
            timestamp: Date(),
            totalTracks: orderedSongs.count,
            aiAnalyzedCount: aiCount,
            localAnalyzedCount: localCount,
            unanalyzedCount: unCount,
            beatmatchPairs: beatmatchPairs,
            minScore: resolvedMin,
            averageScore: avg,
            steps: steps
        )
    }

    private static func bestMixOrder(
        for entries: [(song: Song, meta: TrackMeta)],
        anchorId: String?,
        maxAttempts: Int,
        maxDurationSec: TimeInterval,
        topK: Int
    ) -> [Song] {
        guard entries.count >= 2 else { return entries.map(\.song) }

        let n = entries.count
        let metas = entries.map(\.meta)
        let fixedIdx = anchorId.flatMap { aid in entries.firstIndex(where: { $0.song.id == aid }) }

        // Normaliza BPMs para uma oitava [80, 160) e calcula densidade de vizinhos em O(N log N)
        var obpms = [Double](repeating: 120.0, count: n)
        for i in 0..<n {
            var b = max(metas[i].bpm, 20.0)
            while b < 80.0 { b *= 2.0 }
            while b >= 160.0 { b *= 0.5 }
            obpms[i] = b
        }
        let sortedOct = obpms.sorted()

        func lowerBound(_ target: Double) -> Int {
            var lo = 0, hi = n
            while lo < hi {
                let mid = (lo + hi) >> 1
                if sortedOct[mid] < target { lo = mid + 1 } else { hi = mid }
            }
            return lo
        }

        func upperBound(_ target: Double) -> Int {
            var lo = 0, hi = n
            while lo < hi {
                let mid = (lo + hi) >> 1
                if sortedOct[mid] <= target { lo = mid + 1 } else { hi = mid }
            }
            return lo
        }

        var scarcity = [Double](repeating: 0.0, count: n)
        for i in 0..<n {
            let ob = obpms[i]
            let lo = lowerBound(ob * 0.92)
            let hi = upperBound(ob * 1.08)
            let neighborCnt = max(1, hi - lo)
            scarcity[i] = min(5.0, 80.0 / Double(neighborCnt))
        }

        let startTime = Date()
        let attempts = max(1, maxAttempts)
        var bestSeq: [Int] = []
        var bestRawScore = -Double.infinity
        // Todas as tentativas e o reparo leem pontuações já calculadas (uma vez por par) em vez de recalcular
        let table = EdgeTable(metas: metas)

        for _ in 0..<attempts {
            let attempt = generateSingleIndexSequence(
                table: table,
                scarcity: scarcity,
                fixedFirst: fixedIdx,
                topK: topK
            )
            if attempt.rawScore > bestRawScore {
                bestRawScore = attempt.rawScore
                bestSeq = attempt.sequence
            }
            if Date().timeIntervalSince(startTime) >= maxDurationSec { break }
        }

        if bestSeq.count >= 3 {
            bestSeq = repairWeakSeams(sequence: bestSeq, table: table)
            bestSeq = refineWindows(sequence: bestSeq, table: table)
        }
        return bestSeq.map { entries[$0].song }
    }

    /// Monta sequência em O(N²) sem alocações nem sorts por passo, tecendo faixas de BPM raro antes do fim da fila.
    private static func generateSingleIndexSequence(
        table: EdgeTable,
        scarcity: [Double],
        fixedFirst: Int?,
        topK: Int
    ) -> (sequence: [Int], rawScore: Double) {
        let n = table.n
        guard n > 0 else { return ([], 0) }
        var pool = Array(0..<n)
        var result: [Int] = []
        result.reserveCapacity(n)
        var totalRawScore = 0.0

        var current: Int
        if let f = fixedFirst, f < pool.count {
            pool[f] = pool[pool.count - 1]
            pool.removeLast()
            current = f
        } else {
            let r = Int.random(in: 0..<pool.count)
            current = pool[r]
            pool[r] = pool[pool.count - 1]
            pool.removeLast()
        }
        result.append(current)

        let kLimit = max(1, min(topK, 5))
        var topEff = [Double](repeating: -Double.infinity, count: kLimit)
        var topRaw = [Double](repeating: 0.0, count: kLimit)
        var topPos = [Int](repeating: 0, count: kLimit)

        while !pool.isEmpty {
            let poolCount = pool.count
            let activeK = min(kLimit, poolCount)
            for s in 0..<activeK { topEff[s] = -Double.infinity }

            for pos in 0..<poolCount {
                let candIdx = pool[pos]
                let (raw, bridgeable) = table.pair(current, candIdx)
                let eff = raw + (bridgeable ? scarcity[candIdx] : 0.0)

                if eff > topEff[activeK - 1] {
                    var ins = activeK - 1
                    while ins > 0 && eff > topEff[ins - 1] {
                        topEff[ins] = topEff[ins - 1]
                        topRaw[ins] = topRaw[ins - 1]
                        topPos[ins] = topPos[ins - 1]
                        ins -= 1
                    }
                    topEff[ins] = eff
                    topRaw[ins] = raw
                    topPos[ins] = pos
                }
            }

            // Só sorteia entre candidatos realmente próximos do melhor (dentro de 6 pts) para nunca escolher um choque de clima
            var eligibleK = 1
            while eligibleK < activeK && (topEff[0] - topEff[eligibleK]) <= 6.0 {
                eligibleK += 1
            }
            let pickSlot = Int.random(in: 0..<eligibleK)
            let chosenPos = topPos[pickSlot]
            totalRawScore += topRaw[pickSlot]
            current = pool[chosenPos]
            pool[chosenPos] = pool[poolCount - 1]
            pool.removeLast()
            result.append(current)
        }

        return (result, totalRawScore)
    }

    /// Pontuação de cada par A→B calculada uma única vez (n² entradas) e consultada por todas as tentativas e pelo reparo.
    /// Acima de `maxCached` faixas a tabela seria grande demais e a pontuação volta a ser calculada na hora.
    private struct EdgeTable {
        static let maxCached = 1200
        let n: Int
        private let metas: [TrackMeta]
        private let scores: [Float]
        private let bridgeable: [Bool] // BPM encaixa e a vibe combina: vale o bônus de escassez

        init(metas: [TrackMeta]) {
            self.n = metas.count
            self.metas = metas
            guard metas.count <= Self.maxCached else {
                scores = []
                bridgeable = []
                return
            }
            var sc = [Float](repeating: 0, count: n * n)
            var br = [Bool](repeating: false, count: n * n)
            for i in 0..<n {
                for j in 0..<n where i != j {
                    let bd = SmartShuffler.scoreBreakdown(from: metas[i], to: metas[j])
                    sc[i * n + j] = Float(bd.total)
                    br[i * n + j] = bd.bpmPoints >= 18.0 && (bd.vibeSimilarity ?? 0.6) >= 0.45
                }
            }
            scores = sc
            bridgeable = br
        }

        @inline(__always)
        func edge(_ i: Int, _ j: Int) -> Double {
            if !scores.isEmpty { return Double(scores[i * n + j]) }
            return SmartShuffler.scoreBreakdown(from: metas[i], to: metas[j]).total
        }

        @inline(__always)
        func pair(_ i: Int, _ j: Int) -> (score: Double, bridgeable: Bool) {
            if !scores.isEmpty { return (Double(scores[i * n + j]), bridgeable[i * n + j]) }
            let bd = SmartShuffler.scoreBreakdown(from: metas[i], to: metas[j])
            return (bd.total, bd.bpmPoints >= 18.0 && (bd.vibeSimilarity ?? 0.6) >= 0.45)
        }
    }

    /// Programação dinâmica por janelas (Held-Karp): em janelas deslizantes de 9 faixas livres, acha a ordem ótima entre a
    /// faixa fixa que abre a janela e a que vem depois dela. O reparo acima move uma faixa por vez; aqui toda a janela
    /// é reordenada de uma vez. A posição das janelas é sorteada para não repetir sempre a mesma fila.
    private static func refineWindows(sequence: [Int], table: EdgeTable, window: Int = 9, passes: Int = 2) -> [Int] {
        var seq = sequence
        let n = seq.count
        guard n >= 4 else { return seq }
        let maxFree = min(window, n - 1)
        var dp = [Double](repeating: -.infinity, count: (1 << maxFree) * maxFree)
        var parent = [Int8](repeating: -1, count: (1 << maxFree) * maxFree)
        let step = max(1, maxFree / 2)

        for _ in 0..<passes {
            var s = Int.random(in: 0..<step)
            while s + 2 < n {
                let m = min(maxFree, n - 1 - s)
                defer { s += step }
                guard m >= 2 else { continue }

                let first = seq[s]
                let nodes = Array(seq[(s + 1)...(s + m)])
                let exit: Int? = (s + m + 1 < n) ? seq[s + m + 1] : nil
                let size = 1 << m

                for i in 0..<(size * m) { dp[i] = -.infinity }
                for j in 0..<m { dp[(1 << j) * m + j] = table.edge(first, nodes[j]) }
                for mask in 1..<size {
                    for j in 0..<m where mask & (1 << j) != 0 {
                        let cur = dp[mask * m + j]
                        if cur == -.infinity { continue }
                        for k in 0..<m where mask & (1 << k) == 0 {
                            let next = mask | (1 << k)
                            let v = cur + table.edge(nodes[j], nodes[k])
                            if v > dp[next * m + k] {
                                dp[next * m + k] = v
                                parent[next * m + k] = Int8(j)
                            }
                        }
                    }
                }

                let full = size - 1
                var bestEnd = 0
                var bestVal = -Double.infinity
                for j in 0..<m {
                    let v = dp[full * m + j] + (exit.map { table.edge(nodes[j], $0) } ?? 0)
                    if v > bestVal { bestVal = v; bestEnd = j }
                }

                var currentVal = table.edge(first, nodes[0])
                for j in 1..<m { currentVal += table.edge(nodes[j - 1], nodes[j]) }
                if let exit { currentVal += table.edge(nodes[m - 1], exit) }
                guard bestVal > currentVal + 0.5 else { continue }

                var order: [Int] = []
                var mask = full
                var j = bestEnd
                while mask != 0 {
                    order.append(nodes[j])
                    let p = Int(parent[mask * m + j])
                    mask ^= 1 << j
                    j = p
                }
                for (offset, node) in order.reversed().enumerated() { seq[s + 1 + offset] = node }
            }
        }
        return seq
    }

    /// Passos rápidos de busca local (Or-Opt-1 Relocação + 2-Opt Reversal) eliminando quebras na cauda da fila.
    private static func repairWeakSeams(sequence: [Int], table: EdgeTable) -> [Int] {
        var seq = sequence
        let n = seq.count
        guard n >= 3 else { return seq }

        func edge(_ a: Int, _ b: Int) -> Double {
            table.edge(a, b)
        }

        // 1. Relocação Or-Opt-1 nas piores junções (nunca move o índice 0)
        for _ in 0..<160 {
            var worstIdx = 1
            var worstScore = edge(seq[0], seq[1])
            for i in 2..<seq.count {
                let s = edge(seq[i - 1], seq[i])
                if s < worstScore {
                    worstScore = s
                    worstIdx = i
                }
            }
            if worstScore >= 72.0 { break }

            var moved = false
            let candidates = worstIdx > 1 ? [worstIdx, worstIdx - 1] : [worstIdx]
            for candIdx in candidates {
                let node = seq[candIdx]
                let oldPrev = seq[candIdx - 1]
                let hasOldNext = (candIdx + 1) < seq.count
                let removedCost = edge(oldPrev, node)
                    + (hasOldNext ? edge(node, seq[candIdx + 1]) - edge(oldPrev, seq[candIdx + 1]) : 0.0)

                var rest = seq
                rest.remove(at: candIdx)
                let restCount = rest.count
                var bestPos = -1
                var bestNet = 0.5

                for j in 1...restCount {
                    let a = rest[j - 1]
                    let hasB = j < restCount
                    let oldE = hasB ? edge(a, rest[j]) : 0.0
                    let newE = edge(a, node) + (hasB ? edge(node, rest[j]) : 0.0)
                    let net = (newE - oldE) - removedCost
                    if net > bestNet {
                        bestNet = net
                        bestPos = j
                    }
                }

                if bestPos >= 1 {
                    rest.insert(node, at: bestPos)
                    seq = rest
                    moved = true
                    break
                }
            }
            if !moved { break }
        }

        // 2. 2-Opt Reversal para juntar blocos compatíveis que ficaram distantes
        for _ in 0..<60 {
            var didSwap = false
            for i in 1..<(seq.count - 1) {
                let a = seq[i - 1]
                let b = seq[i]
                let curAB = edge(a, b)
                if curAB >= 68.0 { continue }

                var bestGain = 1.0
                var bestJ = -1
                for j in (i + 1)..<seq.count {
                    let c = seq[j]
                    let hasD = (j + 1) < seq.count
                    let curCD = hasD ? edge(c, seq[j + 1]) : 0.0
                    let newAC = edge(a, c)
                    let newBD = hasD ? edge(b, seq[j + 1]) : 0.0
                    let gain = (newAC + newBD) - (curAB + curCD)
                    if gain > bestGain {
                        bestGain = gain
                        bestJ = j
                    }
                }

                if bestJ > i {
                    // Verifica ganho real total considerando pequena assimetria b/a vs a/b na inversão
                    var beforeSlice = curAB + ((bestJ + 1 < seq.count) ? edge(seq[bestJ], seq[bestJ + 1]) : 0.0)
                    for k in i..<bestJ { beforeSlice += edge(seq[k], seq[k + 1]) }

                    var afterSlice = edge(seq[i - 1], seq[bestJ]) + ((bestJ + 1 < seq.count) ? edge(seq[i], seq[bestJ + 1]) : 0.0)
                    for k in stride(from: bestJ, to: i, by: -1) { afterSlice += edge(seq[k], seq[k - 1]) }

                    if afterSlice > beforeSlice + 0.5 {
                        seq[i...bestJ].reverse()
                        didSwap = true
                        break
                    }
                }
            }
            if !didSwap { break }
        }

        return seq
    }

    /// Fallback local offline caso o servidor :4534 não responda a tempo para `/api/transition`.
    /// Ponto da grade `anchor + n·step` (n inteiro) mais próximo de `t` dentro de [lower, upper], ou `nil` se nenhum couber.
    static func snapToGrid(_ t: Double, anchor: Double, step: Double, lower: Double, upper: Double) -> Double? {
        guard step > 0.05, upper >= lower else { return nil }
        let n = ((t - anchor) / step).rounded()
        for k in [n, n - 1, n + 1] {
            let candidate = anchor + k * step
            if candidate >= lower && candidate <= upper { return candidate }
        }
        return nil
    }

    static func buildLocalTransitionPlan(
        idA: String,
        metaA: TrackMixMetadata?,
        idB: String,
        metaB: TrackMixMetadata?,
        durationA: Double
    ) -> TransitionPlan {
        let safeDurA = max(durationA, 15.0)
        guard let mA = metaA, let mB = metaB,
              let tmA = toTrackMeta(mA), let tmB = toTrackMeta(mB) else {
            let mixDur = min(8.0, max(3.5, safeDurA * 0.22))
            let fallbackStart = safeDurA > 90.0 ? safeDurA * 0.78 : max(1.0, safeDurA - mixDur - 0.5)
            let mixStart = min(max(safeDurA * 0.50, fallbackStart), max(1.0, safeDurA - mixDur - 0.4))
            return TransitionPlan(
                transitionType: "fade",
                source: "local",
                trackA: TrackATiming(id: idA, bpm: metaA?.effectiveBPM ?? 120.0, rampStartSec: mixStart, mixStartSec: mixStart, mixEndSec: min(safeDurA - 0.1, mixStart + mixDur)),
                trackB: TrackBTiming(id: idB, bpm: metaB?.effectiveBPM ?? 120.0, entrySec: metaB?.cueIn ?? 0.0),
                sync: SyncConfig(targetRateA: 1.0, initialRateB: 1.0, rampDurationSec: 0.0),
                mix: MixConfig(
                    durationSec: mixDur,
                    bars: 4,
                    volumeCurve: AutomixVolumeCurve.overlap.rawValue,
                    eqStyle: AutomixEQStyle.centerBassSwap.rawValue,
                    filterStyle: AutomixFilterStyle.hpInHpOut.rawValue,
                    reverbTail: false,
                    eqSwap: EQSwapConfig(bassSwapAtProgress: 0.5, bassCutDb: -24.0)
                )
            )
        }

        let bpmPts = bpmScore(bpmA: tmA.bpm, bpmB: tmB.bpm)
        let isBeatmatch = bpmPts > 0

        if !isBeatmatch {
            let mixDur = 8.0
            let rawStart = (mA.cueOut >= safeDurA * 0.70 && mA.cueOut <= safeDurA * 0.89)
                ? mA.cueOut
                : (safeDurA > 90.0 ? safeDurA * 0.79 : safeDurA - mixDur - 0.5)
            let mixStart = min(max(safeDurA * 0.66, rawStart), max(safeDurA * 0.66, safeDurA - mixDur - 0.4))
            let safeEntryB = min(max(0.0, mB.cueIn), 36.0)
            return TransitionPlan(
                transitionType: "fade",
                source: "local",
                trackA: TrackATiming(id: idA, bpm: mA.effectiveBPM, rampStartSec: mixStart, mixStartSec: mixStart, mixEndSec: min(safeDurA - 0.1, mixStart + mixDur)),
                trackB: TrackBTiming(id: idB, bpm: mB.effectiveBPM, entrySec: safeEntryB),
                sync: SyncConfig(targetRateA: 1.0, initialRateB: 1.0, rampDurationSec: 0.0),
                mix: MixConfig(
                    durationSec: mixDur,
                    bars: 4,
                    volumeCurve: AutomixVolumeCurve.crossfadeQuickOut.rawValue,
                    eqStyle: AutomixEQStyle.centerBassSwap.rawValue,
                    filterStyle: AutomixFilterStyle.finalNoiseOut.rawValue,
                    reverbTail: true,
                    eqSwap: EQSwapConfig(bassSwapAtProgress: 0.5, bassCutDb: -24.0)
                )
            )
        }

        let dual = bestDualRates(bpmA: mA.effectiveBPM, bpmB: mB.effectiveBPM)
        let targetRate = dual.rateA
        let barSecA = (60.0 / max(mA.effectiveBPM, 60.0)) * 4.0
        var barsCount = (mA.effectiveBPM < 105.0 || safeDurA < 130.0) ? 4 : 8
        // Mix sempre com número inteiro de compassos no tempo de arquivo de A (dobra se ficar curta demais em BPM alto)
        if barSecA * Double(barsCount) < 6.0 { barsCount *= 2 }
        let mixSpanA = barSecA * Double(barsCount)
        let maxMixStart = max(safeDurA * 0.52, safeDurA - mixSpanA - 0.6)
        let loPct: Double = safeDurA >= 210.0 ? 0.54 : (safeDurA >= 140.0 ? 0.62 : 0.68)
        let fallbackFrac: Double = safeDurA >= 210.0 ? 0.68 : 0.78
        let cueOutUsable = mA.cueOut >= safeDurA * loPct && mA.cueOut <= safeDurA * 0.89
        let preferredOut = cueOutUsable
            ? mA.cueOut
            : (safeDurA > 90.0 ? safeDurA * fallbackFrac : safeDurA - mixSpanA - 0.6)
        let rawMixStart = min(maxMixStart, max(safeDurA * loPct, preferredOut))

        // Alinha a saída à grade de A (o 1º beat `cueIn` é tomado como tempo 1 do compasso 1):
        // - ponto da análise intacto → compasso mais próximo (preserva a seção detectada);
        // - ponto estimado por porcentagem → início de frase de 8 compassos (32 batidas) mais próximo, como no rekordbox.
        let snapLower = safeDurA * 0.45
        let phraseSnapped: Double = {
            if cueOutUsable && abs(rawMixStart - mA.cueOut) < 0.001 {
                return snapToGrid(rawMixStart, anchor: mA.cueIn, step: barSecA, lower: snapLower, upper: maxMixStart)
            }
            return snapToGrid(rawMixStart, anchor: mA.cueIn, step: barSecA * 8.0, lower: snapLower, upper: maxMixStart)
                ?? snapToGrid(rawMixStart, anchor: mA.cueIn, step: barSecA, lower: snapLower, upper: maxMixStart)
        }() ?? rawMixStart
        let mixStart = phraseSnapped

        let rateDelta = Double(abs(targetRate - 1.0))
        let totalLeadBars: Double
        if rateDelta < 0.003 {
            totalLeadBars = 0.0
        } else if rateDelta < 0.020 {
            totalLeadBars = 16.0
        } else if rateDelta < 0.045 {
            totalLeadBars = 24.0
        } else {
            totalLeadBars = 32.0
        }

        let rampStart: Double
        let rampDur: Double
        if totalLeadBars <= 0.0 {
            rampStart = mixStart
            rampDur = 0.0
        } else {
            let minRampT = safeDurA * 0.30
            let maxLead = max(0.0, mixStart - minRampT)
            let desiredLead = min(barSecA * totalLeadBars, maxLead >= 6.0 * barSecA ? maxLead : max(2.0, mixStart - 2.0))
            rampStart = max(0.0, mixStart - desiredLead)
            rampDur = desiredLead >= 8.0 * barSecA ? desiredLead * 0.50 : desiredLead
        }

        // Entrada de B no 1º beat; se ele vier depois de 36 s, recua em compassos inteiros de B (continua no tempo 1)
        let barSecB = mB.beatPeriod * 4.0
        let firstBeatB = max(0.0, mB.cueIn)
        let safeEntryB = firstBeatB <= 36.0
            ? firstBeatB
            : max(0.0, firstBeatB - ceil((firstBeatB - 36.0) / barSecB) * barSecB)
        let mixEnd = min(safeDurA - 0.15, mixStart + mixSpanA)

        return TransitionPlan(
            transitionType: "beatmatch",
            source: "local",
            trackA: TrackATiming(id: idA, bpm: mA.effectiveBPM, rampStartSec: rampStart, mixStartSec: mixStart, mixEndSec: mixEnd),
            trackB: TrackBTiming(id: idB, bpm: mB.effectiveBPM, entrySec: safeEntryB),
            sync: SyncConfig(targetRateA: targetRate, initialRateB: dual.rateB, rampDurationSec: rampDur),
            mix: MixConfig(
                durationSec: max(2.0, (mixEnd - mixStart) / Double(targetRate)),
                bars: barsCount,
                volumeCurve: AutomixVolumeCurve.overlap.rawValue,
                eqStyle: AutomixEQStyle.threeBandTransition.rawValue,
                filterStyle: AutomixFilterStyle.hpInHpOut.rawValue,
                reverbTail: false,
                eqSwap: EQSwapConfig(bassSwapAtProgress: 0.5, bassCutDb: -24.0)
            )
        )
    }
}
