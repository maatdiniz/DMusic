import Foundation

/// k-NN sobre os vereditos do usuário: transições marcadas como Perfeita (+) ou Revisar (−) viram exemplos; um par novo
/// ganha ou perde alguns pontos conforme os exemplos mais parecidos. O peso é pequeno e encolhe com poucos vizinhos, então
/// com poucos exemplos a fila quase não muda. As características espelham `pair_features` do servidor.
nonisolated final class TransitionPrior: @unchecked Sendable {
    static let shared = TransitionPrior()

    struct Example: Sendable {
        let aId: String
        let bId: String
        let sign: Double // +1 perfeita, −1 revisar
        let diffPct: Double
        let cScore: Double
        let energyA: Double
        let energyB: Double
        let bpmA: Double
        let vibeCos: Double?
    }

    /// Exemplos prontos para consulta: lista para o k-NN e mapa A→B para pares já julgados.
    private final class Snapshot {
        let examples: [Example]
        let exact: [String: [String: Double]]
        init(examples: [Example]) {
            self.examples = examples
            var map: [String: [String: Double]] = [:]
            for e in examples { map[e.aId, default: [:]][e.bId] = e.sign }
            self.exact = map
        }
    }

    private let lock = NSLock()
    private var snapshot = Snapshot(examples: [])

    private static let neighbors = 5
    private static let maxDistance = 0.18
    private static let shrink = 1.5      // equivale a 1,5 vizinho "neutro": poucos exemplos pesam pouco
    private static let maxPoints = 8.0   // vizinhos
    private static let exactPoints = 10.0 // o próprio par já julgado

    private func current() -> Snapshot {
        lock.lock(); defer { lock.unlock() }
        return snapshot
    }

    func replace(with examples: [Example]) {
        let snap = Snapshot(examples: examples)
        lock.lock(); snapshot = snap; lock.unlock()
    }

    /// Baixa os exemplos do servidor. Falhas (servidor antigo, sem rede) mantêm o que já havia.
    func refresh(from client: MixServerClient) async {
        guard let list = try? await client.fetchFeedbackExamples() else { return }
        replace(with: list.compactMap { raw -> Example? in
            guard raw.verdict == "approved" || raw.verdict == "needs_work",
                  let f = raw.features else { return nil }
            return Example(aId: raw.aId, bId: raw.bId, sign: raw.verdict == "approved" ? 1 : -1,
                           diffPct: f.diffPct, cScore: f.cScore, energyA: f.energyA, energyB: f.energyB,
                           bpmA: f.bpmA, vibeCos: f.vibeCos)
        })
    }

    /// Pontos (positivos ou negativos) para somar à pontuação do par A→B. Zero sem exemplos.
    func adjustment(from a: SmartShuffler.TrackMeta, to b: SmartShuffler.TrackMeta) -> Double {
        let snap = current()
        guard !snap.examples.isEmpty else { return 0 }
        if let sign = snap.exact[a.id]?[b.id] { return sign * Self.exactPoints }

        let f = Self.features(a, b)
        let k = Self.neighbors
        var bestD = [Double](repeating: .infinity, count: k)
        var bestS = [Double](repeating: 0, count: k)
        for e in snap.examples {
            let d = Self.distance(f, e)
            guard d < bestD[k - 1] else { continue }
            var i = k - 1
            while i > 0 && d < bestD[i - 1] {
                bestD[i] = bestD[i - 1]; bestS[i] = bestS[i - 1]; i -= 1
            }
            bestD[i] = d; bestS[i] = e.sign
        }
        var weightSum = 0.0, voteSum = 0.0
        for i in 0..<k where bestD[i] < Self.maxDistance {
            let w = 1 - bestD[i] / Self.maxDistance
            weightSum += w
            voteSum += w * bestS[i]
        }
        guard weightSum > 0 else { return 0 }
        return Self.maxPoints * voteSum / (weightSum + Self.shrink)
    }

    // MARK: Características e distância (mesmas fórmulas do servidor)

    private struct Features {
        let diffPct: Double, cScore: Double, energyA: Double, energyB: Double, bpmA: Double, vibeCos: Double?
    }

    private static func features(_ a: SmartShuffler.TrackMeta, _ b: SmartShuffler.TrackMeta) -> Features {
        let bpmA = a.bpm
        var effB = b.bpm
        if bpmA > 0 {
            for c in [b.bpm, b.bpm * 2, b.bpm * 0.5] where abs(c - bpmA) < abs(effB - bpmA) { effB = c }
        }
        return Features(diffPct: abs(effB - bpmA) / max(bpmA, 1e-6), cScore: serverCamelot(a.camelot, b.camelot),
                        energyA: a.energy, energyB: b.energy, bpmA: bpmA,
                        vibeCos: SmartShuffler.vibeCosine(a.vibe, b.vibe))
    }

    /// Escala de `_camelot_score` do servidor (a do app é um pouco diferente), para casar com os exemplos gravados.
    private static func serverCamelot(_ a: CamelotKey, _ b: CamelotKey) -> Double {
        let raw = abs(a.number - b.number)
        let circ = min(raw, 12 - raw)
        let same = a.letter == b.letter
        if circ == 0 && same { return 35 }
        if (circ == 0 && !same) || (circ == 1 && same) { return 30 }
        if circ == 2 && same { return 20 }
        return 0
    }

    private static func distance(_ f: Features, _ e: Example) -> Double {
        // Sem alocação: roda dentro do laço de pontuação de todos os pares da fila
        var total = 0.90
        var sum = 0.30 * min(abs(f.diffPct - e.diffPct) / 0.05, 1)
            + 0.20 * (abs(f.cScore - e.cScore) / 35)
            + 0.15 * abs(f.energyA - e.energyA)
            + 0.15 * abs(f.energyB - e.energyB)
            + 0.10 * min(abs(f.bpmA - e.bpmA) / 30, 1)
        if let v1 = f.vibeCos, let v2 = e.vibeCos {
            sum += 0.20 * min(abs(v1 - v2) / 0.5, 1)
            total += 0.20
        }
        return sum / total
    }
}
