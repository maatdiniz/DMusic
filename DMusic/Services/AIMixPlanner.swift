import Foundation
import FoundationModels
import Observation

// Tudo que usa o Apple Intelligence (FoundationModels) fica neste arquivo e só é tocado pela tela "Mix por IA":
// nenhuma sessão, verificação ou pré-aquecimento acontece antes de ela ser aberta, e a sessão é descartada ao sair.

/// Gêneros que o modelo pode escolher (espelham `GenreFamily`, sem "Outros"). Limitar a um enum garante que a resposta
/// só traga gêneros que existem na biblioteca.
@Generable(description: "Gênero musical citado ou sugerido pelo pedido")
enum AIGenre: String, CaseIterable {
    case house, techno, trance, drumAndBass, bassDubstep, electronic, hipHopRap, funkBrasil, rnbSoul, pop, rock, latin

    var family: GenreFamily {
        switch self {
        case .house: return .house
        case .techno: return .techno
        case .trance: return .trance
        case .drumAndBass: return .drumAndBass
        case .bassDubstep: return .bass
        case .electronic: return .electronic
        case .hipHopRap: return .hipHop
        case .funkBrasil: return .funkBR
        case .rnbSoul: return .rnb
        case .pop: return .pop
        case .rock: return .rock
        case .latin: return .latin
        }
    }
}

/// Pedido de mix já traduzido pelo modelo para os parâmetros que o app entende.
@Generable(description: "Pedido de mix musical traduzido em parâmetros")
struct AIMixRequest {
    @Guide(description: "Título curto do mix em português do Brasil, no máximo 4 palavras")
    var title: String

    @Guide(description: "Gêneros pedidos ou que combinam com o pedido. Lista vazia se o pedido não indica estilo", .maximumCount(4))
    var genres: [AIGenre]

    @Guide(description: "Energia mínima desejada: 0 muito calma, 100 muito intensa", .range(0...100))
    var minEnergy: Int

    @Guide(description: "Energia máxima desejada: 0 muito calma, 100 muito intensa", .range(0...100))
    var maxEnergy: Int

    @Guide(description: "Uma frase curta em português explicando como o pedido foi interpretado")
    var summary: String
}

/// Resultado pronto para a interface e para montar o pool de músicas.
struct AIMixPlan: Equatable {
    var title: String
    var summary: String
    var families: [GenreFamily]
    var minEnergy: Double // 0…1
    var maxEnergy: Double // 0…1
}

@Observable
@MainActor
final class AIMixPlanner {
    enum State: Equatable {
        case checking
        case unavailable(String)
        case ready
        case thinking
        case failed(String)
    }

    private(set) var state: State = .checking
    private var session: LanguageModelSession?

    /// Chamado ao abrir a tela: confere a disponibilidade e aquece o modelo.
    func prepare() {
        switch SystemLanguageModel.default.availability {
        case .available:
            state = .ready
            let warm = makeSession()
            warm.prewarm()
            session = warm
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible:
                state = .unavailable("Este aparelho não é compatível com o Apple Intelligence.")
            case .appleIntelligenceNotEnabled:
                state = .unavailable("Ative o Apple Intelligence em Ajustes para usar o IA Mix.")
            case .modelNotReady:
                state = .unavailable("O modelo ainda está sendo baixado. Tente de novo em alguns minutos.")
            @unknown default:
                state = .unavailable("O Apple Intelligence não está disponível agora.")
            }
        }
    }

    /// Chamado ao sair da tela: solta a sessão e a memória do modelo.
    func release() {
        session = nil
    }

    private func makeSession() -> LanguageModelSession {
        LanguageModelSession(instructions: """
            The person's locale is pt_BR. You MUST respond in Brazilian Portuguese.
            Você interpreta pedidos de playlist de um app de música e os converte em parâmetros.
            Escolha gêneros apenas entre os valores permitidos; use lista vazia se o pedido não citar nem sugerir estilo.
            Energia vai de 0 (muito calma) a 100 (muito intensa). Exemplos: treino ou festa 65–100; relaxar, dormir ou \
            estudar 0–35; dirigir à noite 35–75; sem pista de energia 0–100. A energia mínima nunca passa da máxima.
            """)
    }

    /// Traduz o texto livre em um plano de mix. A sessão é de um turno só: a aquecida é usada uma vez e depois descartada.
    /// `tasteHint` resume as avaliações de gostei e não gostei anteriores: o modelo não guarda memória entre pedidos, então o histórico vai junto.
    func interpret(_ text: String, tasteHint: String? = nil) async -> AIMixPlan? {
        let request = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !request.isEmpty, state == .ready else { return nil }
        state = .thinking
        let current = session ?? makeSession()
        session = nil
        var prompt = "Pedido: \(request)"
        if let tasteHint {
            prompt += "\nPreferências anteriores (use só para desempatar, o pedido manda): \(tasteHint)"
        }
        do {
            let response = try await current.respond(to: prompt, generating: AIMixRequest.self)
            state = .ready
            session = makeSession() // pronta para o próximo pedido, sem herdar o contexto deste
            return Self.plan(from: response.content)
        } catch let error as LanguageModelError {
            if case .unsupportedLanguageOrLocale = error {
                state = .failed("O Apple Intelligence não entende o idioma desse pedido. Tente em português ou inglês.")
            } else {
                state = .failed("Não consegui interpretar esse pedido. Tente descrever de outro jeito.")
            }
            return nil
        } catch {
            state = .failed("Não consegui interpretar esse pedido. Tente descrever de outro jeito.")
            return nil
        }
    }

    func clearFailure() {
        if case .failed = state { state = .ready }
    }

    private static func plan(from request: AIMixRequest) -> AIMixPlan {
        var seen = Set<GenreFamily>()
        let families = request.genres.map(\.family).filter { seen.insert($0).inserted }
        let lo = Double(min(request.minEnergy, request.maxEnergy)) / 100
        let hi = Double(max(request.minEnergy, request.maxEnergy)) / 100
        let title = request.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return AIMixPlan(title: title.isEmpty ? "IA Mix" : title,
                         summary: request.summary.trimmingCharacters(in: .whitespacesAndNewlines),
                         families: families, minEnergy: lo, maxEnergy: hi)
    }
}

extension GenreLibrary {
    /// Máximo de faixas de uma playlist de IA (a amostra é sorteada quando o pool é maior).
    static let aiPlaylistLimit = 150

    /// Monta a playlist do plano (gêneros pedidos + faixa de energia), sem tocar. `excluding` fica de fora (faixas não curtidas ou
    /// já removidas) e `keeping` (faixas curtidas) entra sempre. Já vem em ordem de mixagem, sem artista/álbum repetido em seguida.
    /// `note` avisa quando foi preciso ampliar ou afrouxar algum critério.
    func buildAIPlaylist(_ plan: AIMixPlan, excluding: Set<String> = [], keeping: [Song] = [],
                         client: SubsonicClient, player: AudioPlayerManager) async -> (songs: [Song], note: String?) {
        if !loaded { await load(client: client) }
        var notes: [String] = []

        // 1. Gêneros: união dos pools (cada um já se amplia com vizinhos quando é pequeno); sem gêneros vale a biblioteca toda
        var ids = excluding
        var pool: [Song] = []
        let families = plan.families.isEmpty ? GenreFamily.allCases : plan.families
        for f in families {
            for s in self.pool(family: f).songs where ids.insert(s.id).inserted { pool.append(s) }
        }
        guard !pool.isEmpty else { return ([], "Nenhuma música encontrada para “\(plan.title)”.") }

        // 2. Energia: só se o pedido restringe; amplia uma vez e, se ainda faltar, mantém o pool sem filtro
        if plan.minEnergy > 0.02 || plan.maxEnergy < 0.98 {
            func within(_ margin: Double) -> [Song] {
                pool.filter { song in
                    guard let e = player.energy(of: song) else { return false }
                    return e >= plan.minEnergy - margin && e <= plan.maxEnergy + margin
                }
            }
            var filtered = within(0)
            if filtered.count < Self.minimumPool {
                filtered = within(0.10)
                notes.append("poucas faixas na energia pedida, faixa ampliada em ±10%")
            }
            if filtered.count >= 10 {
                pool = filtered
            } else {
                notes.append("poucas faixas analisadas na energia pedida; a energia foi ignorada")
            }
        }

        // 3. Amostra (as curtidas entram primeiro) e ordem de mixagem
        let keepIds = Set(keeping.map(\.id))
        var chosen = keeping
        let fresh = pool.filter { !keepIds.contains($0.id) }.shuffled()
        chosen += fresh.prefix(max(0, Self.aiPlaylistLimit - chosen.count))
        if pool.count + keeping.count > Self.aiPlaylistLimit {
            notes.append("de \(pool.count + keeping.count) faixas possíveis, entraram \(chosen.count)")
        }

        let metadata = player.analysisStore?.items ?? [:]
        let sample = chosen
        let ordered = await Task.detached(priority: .userInitiated) {
            SmartShuffler.smartShuffle(songs: sample, metadata: metadata)
        }.value
        return (ordered, notes.isEmpty ? nil : "“\(plan.title)”: \(notes.joined(separator: "; ")).")
    }
}
