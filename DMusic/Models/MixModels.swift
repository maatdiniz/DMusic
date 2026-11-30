import Foundation

nonisolated struct CamelotKey: Codable, Hashable, Sendable {
    let number: Int // 1 a 12
    let letter: Character // "A" (menor) ou "B" (maior)

    var code: String { "\(number)\(letter)" }

    init(number: Int, letter: Character) {
        self.number = number
        self.letter = letter
    }

    init?(code: String) {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard let last = trimmed.last, last == "A" || last == "B",
              let num = Int(trimmed.dropLast()), (1...12).contains(num) else {
            return nil
        }
        self.number = num
        self.letter = last
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard let parsed = CamelotKey(code: raw) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid Camelot key: \(raw)")
        }
        self = parsed
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(code)
    }
}

nonisolated struct ServerTrackMixInfo: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let bpm: Double
    let camelot: String
    let musicalKey: String?
    let energy: Double
    let mixInSec: Double
    let mixOutSec: Double
    let duration: Double?
    let analyzer: String?
    let vibe: [Float]?

    enum CodingKeys: String, CodingKey {
        case id, bpm, camelot, energy, duration, analyzer, vibe
        case musicalKey = "musical_key"
        case mixInSec = "mix_in_sec"
        case mixOutSec = "mix_out_sec"
    }
}

nonisolated struct MixServerTracksResponse: Codable, Sendable {
    let tracks: [ServerTrackMixInfo]
}

nonisolated struct MixServerHealth: Codable, Sendable {
    let status: String
    let totalNavidrome: Int
    let analyzed: Int
    let scanning: Bool
    let analyzer: String

    enum CodingKeys: String, CodingKey {
        case status, analyzed, scanning, analyzer
        case totalNavidrome = "total_navidrome"
    }
}

// MARK: - Catálogo Completo de Efeitos de Mixagem (Volume, EQ, Filtros, Duração)

nonisolated enum AutomixDurationChoice: Int, Codable, CaseIterable, Identifiable, Sendable {
    case auto = 0
    case bars2 = 2
    case bars4 = 4
    case bars8 = 8
    case bars16 = 16

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .auto: return "Automático (IA)"
        case .bars2: return "2 compassos"
        case .bars4: return "4 compassos"
        case .bars8: return "8 compassos"
        case .bars16: return "16 compassos"
        }
    }
}

nonisolated enum AutomixVolumeCurve: String, Codable, CaseIterable, Identifiable, Sendable {
    case auto = "auto"
    case overlap = "overlap"
    case smoothCrossfade = "smooth_crossfade"
    case fadeInFadeOut = "fade_in_fade_out"
    case cutInFadeOut = "cut_in_fade_out"
    case fadeInCutOut = "fade_in_cut_out"
    case centerCut = "center_cut"
    case crossfadeQuickOut = "crossfade_quick_out"
    case fadeIn1BarCutOut = "fade_in_1bar_cut_out"
    case overlap1BarCutOut = "overlap_1bar_cut_out"
    /// Corte seco na entrada (B já em volume cheio, encaixada na batida) e saída de A num fade curto entre duas batidas.
    case cutInOffbeatOut = "cut_in_offbeat_out"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Automático (Priorizar Sobrepor)"
        case .overlap: return "Sobrepor"
        case .smoothCrossfade: return "Fade cruzado suave"
        case .fadeInFadeOut: return "Fade in fade out"
        case .cutInFadeOut: return "Corte na entrada com fade out"
        case .fadeInCutOut: return "Fade in com corte na saída"
        case .centerCut: return "Corte central"
        case .crossfadeQuickOut: return "Fade cruzado (Fade in com saída rápida)"
        case .fadeIn1BarCutOut: return "Fade in de 1 compasso com corte na saída"
        case .overlap1BarCutOut: return "Sobreposição de 1 compasso com corte na saída"
        case .cutInOffbeatOut: return "Corte seco na entrada, saída fora da batida"
        }
    }

    var shortLabel: String {
        switch self {
        case .auto, .overlap: return "SOBREPOR"
        case .smoothCrossfade: return "FADE SUAVE"
        case .fadeInFadeOut: return "FADE IN/OUT"
        case .cutInFadeOut: return "CORTE IN"
        case .fadeInCutOut: return "CORTE OUT"
        case .centerCut: return "CORTE CENTRAL"
        case .crossfadeQuickOut: return "SAÍDA RÁPIDA"
        case .fadeIn1BarCutOut: return "FADE 1C + CORTE"
        case .overlap1BarCutOut: return "SOBREP. 1C"
        case .cutInOffbeatOut: return "CORTE SECO"
        }
    }
}

nonisolated enum AutomixEQStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case auto = "auto"
    case centerBassSwap = "center_bass_swap"
    case endBassSwap = "end_bass_swap"
    case startBassSwap = "start_bass_swap"
    case threeBandTransition = "three_band"
    case quickBassCut = "quick_bass_cut"
    case longBassCut = "long_bass_cut"
    case bassFadeOut = "bass_fade_out"
    /// Troca de graves em ~1/8 de compasso, logo na entrada de B (par do corte seco).
    case instantBassSwap = "instant_bass_swap"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Automático (EQ no meio da transição)"
        case .centerBassSwap: return "Troca de Grave central"
        case .endBassSwap: return "Fim da troca de graves"
        case .startBassSwap: return "Início da troca de graves"
        case .threeBandTransition: return "Transição de 3 bandas"
        case .quickBassCut: return "Corte rápido de graves"
        case .longBassCut: return "Corte longo de graves"
        case .bassFadeOut: return "Fade out de graves"
        case .instantBassSwap: return "Troca de graves instantânea"
        }
    }

    var shortLabel: String {
        switch self {
        case .auto, .centerBassSwap: return "EQ CENTRAL"
        case .endBassSwap: return "EQ FIM"
        case .startBassSwap: return "EQ INÍCIO"
        case .threeBandTransition: return "EQ 3 BANDAS"
        case .quickBassCut: return "CORTE GRAVE"
        case .longBassCut: return "GRAVE LONGO"
        case .bassFadeOut: return "FADE GRAVE"
        case .instantBassSwap: return "TROCA SECA"
        }
    }
}

nonisolated enum AutomixFilterStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case auto = "auto"
    case none = "none"
    case lpOut = "lp_out"
    case lpIn = "lp_in"
    case lpInLpOut = "lp_in_lp_out"
    case lpInHpOut = "lp_in_hp_out"
    case hpOut = "hp_out"
    case hpIn = "hp_in"
    case hpInHpOut = "hp_in_hp_out"
    case hpInLpOut = "hp_in_lp_out"
    case partialHpOut = "partial_hp_out"
    case finalNoiseOut = "final_noise_out"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Automático (IA)"
        case .none: return "Sem filtro adicional"
        case .lpOut: return "Filtro passa-baixa na saída"
        case .lpIn: return "Filtro passa-baixa na entrada"
        case .lpInLpOut: return "Passa-baixa na entrada + passa-baixa na saída"
        case .lpInHpOut: return "Passa-baixa na entrada + passa-alta na saída"
        case .hpOut: return "Filtro passa-alta na saída"
        case .hpIn: return "Filtro passa-alta na entrada"
        case .hpInHpOut: return "Passa-alta na entrada + passa-alta na saída"
        case .hpInLpOut: return "Passa-alta na entrada + passa-baixa na saída"
        case .partialHpOut: return "Filtro passa-alta parcial na saída"
        case .finalNoiseOut: return "Saída de ruído final (Wash Out)"
        }
    }

    var shortLabel: String {
        switch self {
        case .auto: return "FILTRO IA"
        case .none: return ""
        case .lpOut: return "LP SAÍDA"
        case .lpIn: return "LP ENTRADA"
        case .lpInLpOut: return "LP IN/OUT"
        case .lpInHpOut: return "LP IN • HP OUT"
        case .hpOut: return "HP SAÍDA"
        case .hpIn: return "HP ENTRADA"
        case .hpInHpOut: return "HP IN/OUT"
        case .hpInLpOut: return "HP IN • LP OUT"
        case .partialHpOut: return "HP PARCIAL"
        case .finalNoiseOut: return "WASH OUT"
        }
    }
}

// MARK: - Indicador Discreto de SYNC / MIX e Relatório do Smart Shuffle

nonisolated enum CoverStageMode: Equatable, Sendable {
    case idle       // Capa normal (currentSong)
    case ramping    // Ajuste de BPM da Faixa A: capa inteira com filete de luz correndo pela borda
    case mixing     // Mixando: meias capas de borda a borda (Faixa A à esquerda e Faixa B entrando pela direita)
    case settling   // Fim do mix: Capa A sai pela esquerda e Capa B desliza até o centro
}

nonisolated struct AutomixIndicatorBadge: Equatable, Sendable {
    enum Kind: String, Equatable, Sendable {
        case armed          // Transição armada / aguardando
        case syncUp         // Aumentando BPM (SYNC ↑)
        case syncDown       // Abaixando BPM (SYNC ↓)
        case syncSteady     // BPM já cravado (SYNC •)
        case mixOverlap     // Mixando com Sobrepor + EQ Central
        case mixThreeBand   // Mixando com EQ 3 Bandas
        case mixQuickCut    // Mixando com Corte / Saída Rápida
        case mixFilterWash  // Mixando com Filtro / Wash Out
        case mixFade        // Mixando com Fade
    }

    let text: String
    let icon: String?
    let kind: Kind
}

nonisolated struct SmartShuffleStepLog: Identifiable, Hashable, Sendable {
    let id = UUID()
    let position: Int
    let fromTitle: String
    let toTitle: String
    let toArtist: String
    let bpmFrom: Double
    let bpmTo: Double
    let camelotFrom: String
    let camelotTo: String
    let energyFrom: Double
    let energyTo: Double
    let bpmPoints: Double
    let camelotPoints: Double
    let energyPoints: Double
    let vibePoints: Double
    let vibeSimilarity: Double? // 0.0 a 1.0 (nil quando alguma faixa ainda não tem vetor de vibe)
    let totalScore: Double
    let sourceTag: String // "IA allin1", "Local", "Aleatório"
}

nonisolated struct SmartShuffleRunLog: Identifiable, Hashable, Sendable {
    let id = UUID()
    let timestamp: Date
    let totalTracks: Int
    let aiAnalyzedCount: Int
    let localAnalyzedCount: Int
    let unanalyzedCount: Int
    let beatmatchPairs: Int
    let minScore: Double
    let averageScore: Double
    let steps: [SmartShuffleStepLog]
}

// MARK: - TransitionPlan JSON (Servidor -> App) conforme especificação

nonisolated struct TransitionPlan: Codable, Sendable {
    var transitionType: String
    var source: String? = nil
    var trackA: TrackATiming
    var trackB: TrackBTiming
    var sync: SyncConfig
    var mix: MixConfig

    enum CodingKeys: String, CodingKey {
        case transitionType = "transition_type"
        case source
        case trackA = "track_a"
        case trackB = "track_b"
        case sync, mix
    }
}

nonisolated struct TrackATiming: Codable, Sendable {
    let id: String
    let bpm: Double
    var rampStartSec: Double
    var mixStartSec: Double
    var mixEndSec: Double
    var section: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, bpm, section
        case rampStartSec = "ramp_start_sec"
        case mixStartSec = "mix_start_sec"
        case mixEndSec = "mix_end_sec"
    }
}

nonisolated struct TrackBTiming: Codable, Sendable {
    let id: String
    let bpm: Double
    var entrySec: Double
    var section: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, bpm, section
        case entrySec = "entry_sec"
    }
}

nonisolated struct SyncConfig: Codable, Sendable {
    var targetRateA: Float
    var initialRateB: Float? = nil
    var rampDurationSec: Double

    enum CodingKeys: String, CodingKey {
        case targetRateA = "target_rate_a"
        case initialRateB = "initial_rate_b"
        case rampDurationSec = "ramp_duration_sec"
    }
}

nonisolated struct MixConfig: Codable, Sendable {
    var durationSec: Double
    var bars: Int? = nil
    var volumeCurve: String? = nil
    var eqStyle: String? = nil
    var filterStyle: String? = nil
    var reverbTail: Bool? = nil
    var eqSwap: EQSwapConfig

    enum CodingKeys: String, CodingKey {
        case durationSec = "duration_sec"
        case bars
        case volumeCurve = "volume_curve"
        case eqStyle = "eq_style"
        case filterStyle = "filter_style"
        case reverbTail = "reverb_tail"
        case eqSwap = "eq_swap"
    }
}

nonisolated struct EQSwapConfig: Codable, Sendable {
    var bassSwapAtProgress: Double
    var bassCutDb: Float

    enum CodingKeys: String, CodingKey {
        case bassSwapAtProgress = "bass_swap_at_progress"
        case bassCutDb = "bass_cut_db"
    }
}


/// Formas das curvas de uma transição (volume, graves e filtros em função do progresso 0…1).
/// O volume é usado pelo motor e pela prévia do auditor; graves e filtros espelham o que o motor aplica, só para a prévia.
nonisolated enum TransitionShapes {
    /// Volumes (A, B) em 0…1. As faixas se somam: não há compensação de potência (o limiter do master protege).
    static func volumes(progress p: Float, curve: AutomixVolumeCurve, bars: Int) -> (a: Float, b: Float) {
        let totalBeats = Float(max(bars, 2) * 4)
        let oneBarFrac = min(max(1.0 / Float(max(bars, 2)), 0.10), 0.45)
        let halfPi = Float.pi / 2.0
        switch curve {
        case .auto, .overlap:
            // Fase 1 (0..0.22): B sobe até 100%. Fase 2 (0.22..0.74): as duas em 100%. Fase 3: A sai em cosseno.
            let vB: Float = p < 0.22 ? sin((p / 0.22) * halfPi) : 1.0
            let vA: Float = p < 0.74 ? 1.0 : cos(((p - 0.74) / 0.26) * halfPi)
            return (vA, vB)
        case .smoothCrossfade:
            let vB: Float = p < 0.32 ? sin((p / 0.32) * halfPi) : 1.0
            let vA: Float = p < 0.60 ? 1.0 : cos(((p - 0.60) / 0.40) * halfPi)
            return (vA, vB)
        case .fadeInFadeOut:
            let vB = min(p / 0.28, 1.0)
            let vA: Float = p < 0.64 ? 1.0 : max(0.0, 1.0 - ((p - 0.64) / 0.36))
            return (vA, vB)
        case .cutInFadeOut:
            let vB = min(p / 0.025, 1.0)
            let vA: Float = p < 0.66 ? 1.0 : cos(((p - 0.66) / 0.34) * halfPi)
            return (vA, vB)
        case .fadeInCutOut:
            let vB = min(p / 0.25, 1.0)
            let vA: Float = p < 0.82 ? 1.0 : cos(((p - 0.82) / 0.18) * halfPi)
            return (vA, vB)
        case .centerCut:
            let vB: Float = p < 0.30 ? min(p / 0.25, 1.0) : 1.0
            let vA: Float = p < 0.50 ? 1.0 : cos(((min(p, 0.68) - 0.50) / 0.18) * halfPi) * (p >= 0.68 ? 0.0 : 1.0)
            return (vA, vB)
        case .crossfadeQuickOut:
            let vB = min(p / 0.25, 1.0)
            let vA: Float = p < 0.65 ? 1.0 : cos(((p - 0.65) / 0.35) * halfPi)
            return (vA, vB)
        case .fadeIn1BarCutOut:
            let vB = min(p / oneBarFrac, 1.0)
            let tailFrac = max(0.16, oneBarFrac * 0.85)
            let startOut = 1.0 - tailFrac
            let vA: Float = p < startOut ? 1.0 : cos(((p - startOut) / tailFrac) * halfPi)
            return (vA, vB)
        case .overlap1BarCutOut:
            let startB = max(0.0, 1.0 - oneBarFrac)
            let vB: Float = p < startB ? 0.0 : min((p - startB) / 0.025, 1.0)
            let vA: Float = p < 0.84 ? 1.0 : cos(((p - 0.84) / 0.16) * halfPi)
            return (vA, vB)
        case .cutInOffbeatOut:
            // B entra de uma vez (rampa de ~15 ms só para não estalar) e as duas se somam. A sai num fade de 2 batidas
            // que termina 0,2 batida antes de um bumbo: o bumbo de A nunca é cortado nem toca cheio logo antes de sumir.
            let fadeStart = (totalBeats - 4.2) / totalBeats
            let fadeEnd = (totalBeats - 2.2) / totalBeats
            let vB = min(p / 0.004, 1.0)
            let vA: Float = p < fadeStart ? 1.0 : (p >= fadeEnd ? 0.0 : cos(((p - fadeStart) / (fadeEnd - fadeStart)) * halfPi))
            return (vA, vB)
        }
    }

    /// Ganho de graves em dB (A saindo, B entrando) para a prévia.
    static func bassGains(progress p: Float, style: AutomixEQStyle, cutDb: Float) -> (out: Float, inc: Float) {
        func window(_ center: Float, _ width: Float) -> (Float, Float) {
            let lo = max(0, center - width / 2), hi = min(1, center + width / 2)
            let s: Float = p <= lo ? 0 : (p >= hi ? 1 : (p - lo) / max(hi - lo, 0.001))
            return (cutDb * s, cutDb * (1 - s))
        }
        switch style {
        case .auto, .centerBassSwap, .threeBandTransition: return window(0.55, 0.12)
        case .startBassSwap: return window(0.38, 0.10)
        case .endBassSwap: return window(0.65, 0.12)
        case .quickBassCut: return window(0.55, 0.03)
        case .instantBassSwap: return window(0.012, 0.024)
        case .longBassCut: return window(0.55, 0.40)
        case .bassFadeOut:
            let sA = min(max((p - 0.20) / 0.50, 0), 1), sB = min(max((p - 0.35) / 0.35, 0), 1)
            return (cutDb * sA, cutDb * (1 - sB))
        }
    }

    /// Frequências (Hz) dos filtros ativos em cada ponto, para a prévia. `nil` = filtro desligado.
    struct FilterSweep {
        var outHP: Float?
        var outLP: Float?
        var inHP: Float?
        var inLP: Float?
    }

    static func filters(progress p: Float, style: AutomixFilterStyle) -> FilterSweep {
        func exp(_ f0: Float, _ f1: Float, _ t: Float) -> Float { f0 * pow(f1 / f0, min(max(t, 0), 1)) }
        let inSweep = min(max(p / 0.24, 0), 1)
        let outSweep = min(max((p - 0.70) / 0.30, 0), 1)
        var f = FilterSweep()
        switch style {
        case .none: break
        case .lpOut: f.outLP = exp(18_000, 280, outSweep)
        case .lpIn: f.inLP = exp(380, 18_000, inSweep)
        case .lpInLpOut: f.inLP = exp(380, 18_000, inSweep); f.outLP = exp(18_000, 280, outSweep)
        case .lpInHpOut: f.inLP = exp(380, 18_000, inSweep); f.outHP = exp(25, 2_600, outSweep)
        case .hpOut: f.outHP = exp(25, 2_600, outSweep)
        case .hpIn: f.inHP = exp(1_100, 20, inSweep)
        case .auto, .hpInHpOut: f.inHP = exp(1_000, 20, inSweep); f.outHP = exp(25, 2_600, outSweep)
        case .hpInLpOut: f.inHP = exp(1_000, 20, inSweep); f.outLP = exp(18_000, 280, outSweep)
        case .partialHpOut: f.outHP = exp(25, 1_650, outSweep)
        case .finalNoiseOut: f.outHP = exp(25, 2_800, outSweep); f.inHP = exp(800, 20, inSweep)
        }
        // Mesmos limiares do motor: abaixo/acima deles o filtro fica em bypass
        if let h = f.outHP, h <= 28 { f.outHP = nil }
        if let h = f.inHP, h <= 28 { f.inHP = nil }
        if let l = f.outLP, l >= 17_500 { f.outLP = nil }
        if let l = f.inLP, l >= 17_500 { f.inLP = nil }
        return f
    }
}
