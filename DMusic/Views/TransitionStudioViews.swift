import SwiftUI

// MARK: - Editor de transição (estilo "modo de mixagem" do Spotify)

/// Predefinição de receita: aplica volume, EQ e filtro de uma vez.
struct StudioPreset: Identifiable {
    let id: String
    let title: String
    let volume: AutomixVolumeCurve
    let eq: AutomixEQStyle
    let filter: AutomixFilterStyle

    static let all: [StudioPreset] = [
        StudioPreset(id: "auto", title: "Automático", volume: .auto, eq: .auto, filter: .auto),
        StudioPreset(id: "overlap", title: "Sobrepor", volume: .overlap, eq: .centerBassSwap, filter: .none),
        StudioPreset(id: "fade", title: "Fade", volume: .smoothCrossfade, eq: .bassFadeOut, filter: .none),
        StudioPreset(id: "cut", title: "Corte seco", volume: .cutInOffbeatOut, eq: .instantBassSwap, filter: .none),
        StudioPreset(id: "dissolve", title: "Dissolver", volume: .smoothCrossfade, eq: .longBassCut, filter: .none),
        StudioPreset(id: "emerge", title: "Surgir", volume: .fadeInFadeOut, eq: .startBassSwap, filter: .none),
        StudioPreset(id: "crescendo", title: "Crescendo", volume: .fadeInCutOut, eq: .endBassSwap, filter: .none),
        StudioPreset(id: "center", title: "Corte central", volume: .centerCut, eq: .quickBassCut, filter: .none),
        StudioPreset(id: "quick", title: "Saída rápida", volume: .crossfadeQuickOut, eq: .quickBassCut, filter: .none)
    ]
}

struct StudioPresetBar: View {
    let volume: AutomixVolumeCurve
    let eq: AutomixEQStyle
    let filter: AutomixFilterStyle
    let onSelect: (StudioPreset) -> Void
    @Environment(\.appTheme) private var theme

    private var matched: StudioPreset? {
        StudioPreset.all.first { $0.volume == volume && $0.eq == eq && $0.filter == filter }
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Rectangle().fill(.white.opacity(0.12)).frame(height: 0.5)
                Text("Predefinições").font(.subheadline).foregroundStyle(theme.secondaryText)
                Rectangle().fill(.white.opacity(0.12)).frame(height: 0.5)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    chip("Personalizado", selected: matched == nil, systemImage: nil) {}
                    ForEach(StudioPreset.all) { preset in
                        chip(preset.title, selected: matched?.id == preset.id,
                             systemImage: preset.id == "auto" ? "sparkles" : nil) { onSelect(preset) }
                    }
                }
            }
        }
    }

    private func chip(_ title: String, selected: Bool, systemImage: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage { Image(systemName: systemImage).font(.footnote.weight(.semibold)) }
                Text(title).font(.footnote.weight(.medium))
            }
            .foregroundStyle(selected ? Color.black : Color.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(selected ? Color.white : Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// Parâmetros editáveis em folhas deslizantes (Volume, EQ, Filtrar, Efeitos).
enum StudioParam: Int, CaseIterable, Identifiable {
    case volume, eq, filter, effects
    var id: Int { rawValue }

    var title: String {
        switch self {
        case .volume: return "Volume"
        case .eq: return "EQ"
        case .filter: return "Filtrar"
        case .effects: return "Efeitos"
        }
    }

    /// Mesma cor da curva correspondente no gráfico (azul = volume, amarelo = EQ, rosa = filtro).
    var color: Color {
        switch self {
        case .volume: return Color(red: 0.36, green: 0.72, blue: 0.95)
        case .eq: return Color(red: 1.0, green: 0.80, blue: 0.22)
        case .filter: return Color(red: 0.90, green: 0.56, blue: 0.92)
        case .effects: return Color.white.opacity(0.8)
        }
    }
}

/// Linha de parâmetro com a cor da curva no gráfico. Toque abre a folha de opções.
struct StudioParamRow: View {
    let color: Color
    let title: String
    let valueLabel: String
    var enabled = true
    var badge: String? = nil
    var action: () -> Void = {}
    @Environment(\.appTheme) private var theme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Capsule().fill(color.opacity(enabled ? 1 : 0.4)).frame(width: 3, height: 18)
                Text(title).font(.subheadline).foregroundStyle(.white.opacity(enabled ? 1 : 0.4))
                if let badge {
                    Text(badge)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.5))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.white.opacity(0.08), in: Capsule())
                }
                Spacer()
                HStack(spacing: 6) {
                    Text(valueLabel).font(.subheadline.weight(.medium)).foregroundStyle(theme.secondaryText.opacity(enabled ? 1 : 0.5)).lineLimit(1)
                    if enabled {
                        Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(theme.secondaryText)
                    }
                }
            }
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

/// Folha de opções com um parâmetro por página; deslize para os lados para passar de Volume a EQ, Filtrar e Efeitos.
struct StudioParamSheet: View {
    @State var page: StudioParam
    @Binding var volume: AutomixVolumeCurve
    @Binding var eq: AutomixEQStyle
    @Binding var filter: AutomixFilterStyle
    @Binding var reverb: TransitionReverbChoice

    var body: some View {
        TabView(selection: $page) {
            ForEach(StudioParam.allCases) { param in
                paramPage(param).tag(param)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .always))
        .indexViewStyle(.page(backgroundDisplayMode: .never))
        .background(Color(white: 0.10).ignoresSafeArea())
        .presentationDetents([.height(440)])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
    }

    private func paramPage(_ param: StudioParam) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Capsule().fill(param.color).frame(width: 3, height: 18)
                Text(param.title).font(.headline)
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 26)
            .padding(.bottom, 8)
            Divider().opacity(0.4)
            ScrollView {
                switch param {
                case .volume: options(AutomixVolumeCurve.allCases.map { ($0, $0.title) }, selection: $volume)
                case .eq: options(AutomixEQStyle.allCases.map { ($0, $0.title) }, selection: $eq)
                case .filter: options(AutomixFilterStyle.allCases.map { ($0, $0.title) }, selection: $filter)
                case .effects: options(TransitionReverbChoice.allCases.map { ($0, $0.title) }, selection: $reverb)
                }
            }
            .padding(.bottom, 34)   // espaço para os pontos de página
        }
    }

    private func options<V: Hashable>(_ list: [(V, String)], selection: Binding<V>) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(list.enumerated()), id: \.offset) { _, option in
                Button {
                    selection.wrappedValue = option.0
                } label: {
                    HStack {
                        Text(option.1).font(.subheadline).foregroundStyle(.white)
                        Spacer()
                        if option.0 == selection.wrappedValue {
                            Image(systemName: "checkmark").font(.subheadline.weight(.semibold)).foregroundStyle(Color(red: 0.12, green: 0.88, blue: 0.42))
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 13)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Folha da duração: botões de 2, 4, 8 e 16 compassos (ou automático).
struct StudioDurationSheet: View {
    let choice: AutomixDurationChoice
    let onSelect: (AutomixDurationChoice) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(AutomixDurationChoice.allCases) { option in
                        Button {
                            onSelect(option)
                            dismiss()
                        } label: {
                            Text(option == .auto ? "Automático" : "\(option.rawValue) compassos")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(option == choice ? Color.black : Color.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 11)
                                .background(option == choice ? Color.white : Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
            }
            Text("Escolha a duração da transição das faixas.")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.55))
                .padding(.horizontal, 20)
        }
        .padding(.top, 28)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color(white: 0.10).ignoresSafeArea())
        .presentationDetents([.height(170)])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
    }
}

/// Cabeçalho de uma das faixas (capa, título, artistas, BPM, tom e duração).
struct StudioTrackRow: View {
    let coverArt: String?
    let title: String
    let artist: String
    let bpm: Double
    let camelot: String?
    let duration: Int?
    @Environment(\.appTheme) private var theme

    var body: some View {
        HStack(spacing: 14) {
            CoverArtView(coverArt: coverArt, size: 160, cornerRadius: 6)
                .frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                Text(artist).font(.footnote).foregroundStyle(theme.secondaryText).lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 5) {
                Text("\(Int(bpm.rounded())) BPM").font(.footnote.weight(.medium)).foregroundStyle(.white)
                HStack(spacing: 8) {
                    if let camelot, !camelot.isEmpty { CamelotBadge(camelot: camelot) }
                    if let duration { Text(formatTime(Double(duration))).font(.footnote.monospacedDigit()).foregroundStyle(theme.secondaryText) }
                }
            }
        }
    }
}

/// Faixas A (em cima) e B (embaixo) em espectro RGB ao redor da janela da transição, com as curvas da receita por cima:
/// volume (azul), graves/EQ (amarelo) e filtros (rosa). O botão central toca a transição.
struct TransitionStudioCanvas: View {
    let entry: TransitionAuditEntry
    let bars: Int
    let volume: AutomixVolumeCurve
    let eq: AutomixEQStyle
    let filter: AutomixFilterStyle
    let cutDb: Float
    let durationChoice: AutomixDurationChoice
    let onChooseDuration: (AutomixDurationChoice) -> Void
    /// Inicia a prévia (o canvas troca o botão por parar e mostra a agulha enquanto ela toca).
    let onPlay: (() -> Void)?
    /// Deslocamentos atuais (em compassos inteiros) do ponto de saída de A e do ponto de entrada de B, e a função que os
    /// altera quando você arrasta uma das ondas.
    var startOffsetBars: Int = 0
    var entryOffsetBars: Int = 0
    var onChangeOffsets: ((Int, Int) -> Void)? = nil

    @Environment(AudioPlayerManager.self) private var player
    @State private var spectralA: TrackSpectralData?
    @State private var spectralB: TrackSpectralData?
    @State private var missingFiles = false
    /// Etapa de preparação em andamento (baixando, analisando…); `nil` quando as faixas estão prontas.
    @State private var loadingText: String?
    @State private var showDurationSheet = false
    @State private var canvasWidth: CGFloat = 0
    /// Offsets no começo do arrasto e a onda arrastada (A em cima, B embaixo).
    @State private var dragBase: (a: Int, b: Int, lane: Int)?
    @State private var tracker = NeedleTracker()

    /// A prévia em andamento é desta transição (A → B)?
    private var previewActive: Bool {
        player.previewState != .idle && player.previewPair?.from == entry.fromSongId && player.previewPair?.to == entry.toSongId
    }

    /// Janela visível em progresso da transição: a transição é 0…1, o resto é contexto antes e depois.
    private let pMin: Double = -0.30
    private let pMax: Double = 1.30
    private let laneHeight: CGFloat = 150
    private let laneGap: CGFloat = 14

    private let blue = Color(red: 0.36, green: 0.72, blue: 0.95)
    private let yellow = Color(red: 1.0, green: 0.80, blue: 0.22)
    private let pink = Color(red: 0.90, green: 0.56, blue: 0.92)

    var body: some View {
        ZStack {
            Canvas { ctx, size in draw(ctx, size) }
                .frame(height: laneHeight * 2 + laneGap)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { canvasWidth = $0 }
                // Arrastar as ondas ajusta quando uma sai e a outra entra (simultâneo: a rolagem da tela continua valendo)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 8)
                        .onChanged { value in
                            guard abs(value.translation.width) > abs(value.translation.height) || dragBase != nil else { return }
                            handleDrag(value)
                        }
                        .onEnded { _ in dragBase = nil }
                )

            // Agulha da prévia: passa antes da zona da mixagem, pelas barras dela e segue com a faixa B até parar
            if previewActive, player.previewState == .playing {
                TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { _ in
                    Canvas { ctx, size in drawNeedle(ctx, size) }
                }
                .frame(height: laneHeight * 2 + laneGap)
                .allowsHitTesting(false)
            }

            if (onPlay != nil || previewActive) && loadingText == nil {
                Button {
                    if previewActive { player.stopTransitionPreview() } else { onPlay?() }
                } label: {
                    Group {
                        if previewActive, player.previewState == .loading {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: previewActive ? "stop.fill" : "play.fill")
                                .font(.system(size: 22, weight: .bold))
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(width: 64, height: 40)
                    .background(Color(white: 0.16).opacity(0.94), in: Capsule())
                }
                .buttonStyle(.plain)
            }

            VStack {
                Spacer()
                Button {
                    showDurationSheet = true
                } label: {
                    HStack(spacing: 6) {
                        Text("\(bars) compassos").font(.subheadline.weight(.medium))
                        Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color(white: 0.16).opacity(0.94), in: Capsule())
                }
                .buttonStyle(.plain)
                .offset(y: 18)
            }
        }
        .frame(height: laneHeight * 2 + laneGap)
        .overlay {
            if let loadingText {
                VStack(spacing: 8) {
                    ProgressView().tint(.white)
                    Text(loadingText).font(.footnote).foregroundStyle(.white.opacity(0.85))
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .background(Color.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .overlay(alignment: .top) {
            if missingFiles && loadingText == nil {
                Text("Baixe ou toque as faixas para ver o espectro")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.45))
                    .padding(.top, 6)
            }
        }
        .task(id: entry.id) { await loadSpectra() }
        .sheet(isPresented: $showDurationSheet) {
            StudioDurationSheet(choice: durationChoice, onSelect: onChooseDuration)
        }
        .onChange(of: previewActive) { _, active in if active { tracker.reset() } }
        .padding(.bottom, 14)
    }

    /// Prepara as duas faixas para editar: usa o que já está em cache; se faltar, baixa as duas para o cache; extrai as
    /// ondas em paralelo (com cache em disco) e, se o servidor ainda não tem os dados de uma faixa, roda a análise local.
    /// Tudo isso acontece aqui, uma vez, com um indicador na tela, e não durante a edição.
    private func loadSpectra() async {
        let keep: Set<String> = [entry.fromSongId, entry.toSongId]
        let songs = [entry.fromSong, entry.toSong].compactMap { $0 }

        // 1) Cache primeiro: só baixa o que ainda não está no aparelho
        let missing = songs.filter { player.localFileURL(for: $0.id) == nil }
        if !missing.isEmpty {
            loadingText = missing.count == 2 ? "Baixando as duas faixas…" : "Baixando a faixa…"
            for song in missing { _ = await player.ensureLocalFile(for: song, protecting: keep) }
        }

        // 2) Ondas das duas faixas em paralelo
        func spectrum(_ id: String, bpm: Double) async -> TrackSpectralData? {
            guard let url = player.localFileURL(for: id) else { return nil }
            if let cached = await SpectralWaveformExtractor.shared.cached(songId: id) { return cached }
            loadingText = "Analisando as ondas…"
            return await SpectralWaveformExtractor.shared.loadOrExtract(songId: id, fileURL: url, bpmHint: bpm, priority: .userInitiated)
        }
        async let a = spectrum(entry.fromSongId, bpm: entry.bpmA)
        async let b = spectrum(entry.toSongId, bpm: entry.bpmB)
        (spectralA, spectralB) = await (a, b)

        // 3) Motor local: análise no aparelho para a faixa que o servidor ainda não analisou
        if let store = player.analysisStore {
            for id in [entry.fromSongId, entry.toSongId] where store.metadata(for: id) == nil {
                if let url = player.localFileURL(for: id) {
                    loadingText = "Analisando a faixa…"
                    _ = await store.ensureAnalyzed(songId: id, localURL: url)
                }
            }
        }
        loadingText = nil
        missingFiles = (spectralA == nil || spectralB == nil)
    }

    // MARK: Pontos de saída/entrada (com os deslocamentos em compassos)

    private var barSecA: Double { 240.0 / max(entry.bpmA, 65.0) }
    private var barSecB: Double { 240.0 / max(entry.bpmB, 65.0) }
    /// Posição em A onde a mixagem começa (saída de A) e em B onde B entra, já com os deslocamentos.
    private var startA: Double { entry.mixStartSecA + Double(startOffsetBars) * barSecA }
    private var startB: Double { entry.entrySecB + Double(entryOffsetBars) * barSecB }

    /// Arrastar uma onda desloca o ponto de saída (A) ou de entrada (B) em compassos inteiros, encaixando na grade de
    /// batidas: o 1 de cada compasso sempre cai alinhado com o início da zona da mixagem.
    private func handleDrag(_ value: DragGesture.Value) {
        guard let onChangeOffsets, canvasWidth > 0 else { return }
        if dragBase == nil {
            let lane = value.startLocation.y < laneHeight + laneGap / 2 ? 0 : 1
            dragBase = (startOffsetBars, entryOffsetBars, lane)
        }
        guard let base = dragBase else { return }
        // Arrastar a onda para a direita mostra um trecho mais antigo na zona da mixagem (ponto mais cedo)
        let draggedBars = Double(value.translation.width / canvasWidth) * (pMax - pMin) * Double(bars)
        let delta = -Int(draggedBars.rounded())
        if base.lane == 0 {
            let minOffset = Int(ceil((2 * barSecA - entry.mixStartSecA) / barSecA))
            let maxOffset = Int(floor((Double(entry.fromSong?.duration ?? 600) - 8 - entry.mixStartSecA) / barSecA))
            let next = min(max(base.a + delta, minOffset), max(minOffset, maxOffset))
            if next != startOffsetBars {
                UISelectionFeedbackGenerator().selectionChanged()
                onChangeOffsets(next, entryOffsetBars)
            }
        } else {
            let minOffset = Int(ceil(-entry.entrySecB / barSecB))
            let maxOffset = Int(floor((Double(entry.toSong?.duration ?? 600) - 8 - entry.entrySecB) / barSecB))
            let next = min(max(base.b + delta, minOffset), max(minOffset, maxOffset))
            if next != entryOffsetBars {
                UISelectionFeedbackGenerator().selectionChanged()
                onChangeOffsets(startOffsetBars, next)
            }
        }
    }

    // MARK: Agulha da prévia

    /// Posição da agulha em progresso da transição (mesma escala da onda desenhada). Usa a posição de A enquanto ela é o
    /// deck principal; quando B assume, continua de onde a agulha estava pela posição de B (sem saltar). O movimento
    /// avança com a velocidade da faixa e só é corrigido de leve em direção à leitura do motor, que anda em degraus:
    /// a agulha sai contínua mesmo que a leitura oscile.
    private func needleProgress() -> Double? {
        guard let snap = player.previewSnapshot() else { return nil }
        let spanA = Double(bars) * barSecA
        let spanB = Double(bars) * barSecB
        let target: Double
        let velocity: Double          // progresso por segundo de relógio
        if snap.songIdA == entry.toSongId {
            if tracker.promoP == nil {
                tracker.promoP = tracker.displayed ?? 0
                tracker.promoTime = snap.timeA
            }
            target = (tracker.promoP ?? 0) + (snap.timeA - tracker.promoTime) / spanB
            velocity = Double(snap.rateA) / spanB
        } else {
            tracker.promoP = nil
            target = (snap.timeA - startA) / spanA
            velocity = Double(snap.rateA) / spanA
        }
        return tracker.advance(target: target, velocity: velocity, now: CACurrentMediaTime())
    }

    /// Agulha igual à do espectrograma da tela de reprodução, discreta e no azul do ícone do app: um fio fino com um
    /// pequeno marcador no topo, sem neon nem piscar (para não pesar nesta tela).
    private func drawNeedle(_ ctx: GraphicsContext, _ size: CGSize) {
        guard let p = needleProgress(), p <= pMax else { return }   // ao passar do fim da tela a agulha some e a faixa B segue
        let blue = Color(red: 0.23, green: 0.51, blue: 0.96)
        let x = CGFloat((max(p, pMin) - pMin) / (pMax - pMin)) * size.width
        var line = Path()
        line.move(to: CGPoint(x: x, y: 0))
        line.addLine(to: CGPoint(x: x, y: size.height))
        ctx.stroke(line, with: .color(blue), lineWidth: 2.0)
        var tri = Path()
        tri.move(to: CGPoint(x: x - 5, y: 0))
        tri.addLine(to: CGPoint(x: x + 5, y: 0))
        tri.addLine(to: CGPoint(x: x, y: 6))
        tri.closeSubpath()
        ctx.fill(tri, with: .color(blue))
    }

    // MARK: Desenho

    private func draw(_ ctx: GraphicsContext, _ size: CGSize) {
        let w = size.width
        func x(_ p: Double) -> CGFloat { CGFloat((p - pMin) / (pMax - pMin)) * w }

        // Faixa central (a transição propriamente dita)
        let card = CGRect(x: x(0), y: 0, width: x(1) - x(0), height: size.height)
        ctx.fill(Path(roundedRect: card, cornerRadius: 12), with: .color(Color(white: 0.17)))
        var grid = Path()
        let gridLines = max(bars, 2)
        for b in 1..<gridLines {
            let gx = x(Double(b) / Double(gridLines))
            grid.move(to: CGPoint(x: gx, y: 0)); grid.addLine(to: CGPoint(x: gx, y: size.height))
        }
        ctx.stroke(grid, with: .color(.white.opacity(0.07)), lineWidth: 0.6)

        let laneA = CGRect(x: 0, y: 0, width: w, height: laneHeight)
        let laneB = CGRect(x: 0, y: laneHeight + laneGap, width: w, height: laneHeight)

        let spanA = Double(bars) * barSecA
        let spanB = Double(bars) * barSecB
        let originA = startA, originB = startB
        drawWave(ctx, lane: laneA, data: spectralA) { p in originA + p * spanA }
        drawWave(ctx, lane: laneB, data: spectralB) { p in originB + p * spanB }

        // Curvas (só dentro da janela da transição)
        let cut = min(cutDb, -1)
        func curve(_ lane: CGRect, _ color: Color, _ value: (Float) -> Float?) {
            var path = Path()
            var started = false
            let steps = 120
            for i in 0...steps {
                let p = Float(i) / Float(steps)
                guard let v = value(p) else { started = false; continue }
                let pt = CGPoint(x: x(Double(p)), y: lane.minY + 6 + (lane.height - 12) * CGFloat(1 - min(max(v, 0), 1)))
                if started { path.addLine(to: pt) } else { path.move(to: pt); started = true }
            }
            ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
        }
        func filterNorm(_ f: Float?) -> Float? { f.map { log10($0 / 20) / 3 } }

        curve(laneA, blue) { TransitionShapes.volumes(progress: $0, curve: volume, bars: bars).a }
        curve(laneB, blue) { TransitionShapes.volumes(progress: $0, curve: volume, bars: bars).b }
        curve(laneA, yellow) { 1 - TransitionShapes.bassGains(progress: $0, style: eq, cutDb: cut).out / cut }
        curve(laneB, yellow) { 1 - TransitionShapes.bassGains(progress: $0, style: eq, cutDb: cut).inc / cut }
        curve(laneA, pink) { p in
            let f = TransitionShapes.filters(progress: p, style: filter)
            return filterNorm(f.outHP ?? f.outLP)
        }
        curve(laneB, pink) { p in
            let f = TransitionShapes.filters(progress: p, style: filter)
            return filterNorm(f.inHP ?? f.inLP)
        }

        // Limites da transição
        var edges = Path()
        for lane in [laneA, laneB] {
            edges.move(to: CGPoint(x: x(0), y: lane.minY)); edges.addLine(to: CGPoint(x: x(0), y: lane.maxY))
            edges.move(to: CGPoint(x: x(1), y: lane.minY)); edges.addLine(to: CGPoint(x: x(1), y: lane.maxY))
        }
        ctx.stroke(edges, with: .color(.white.opacity(0.18)), lineWidth: 0.8)
    }

    private func drawWave(_ ctx: GraphicsContext, lane: CGRect, data: TrackSpectralData?, timeAt: (Double) -> Double) {
        guard let data, !data.columns.isEmpty else {
            // Sem espectro: linha central discreta
            var mid = Path()
            mid.move(to: CGPoint(x: 0, y: lane.midY)); mid.addLine(to: CGPoint(x: lane.width, y: lane.midY))
            ctx.stroke(mid, with: .color(.white.opacity(0.12)), lineWidth: 1)
            return
        }
        let binW: CGFloat = 2
        let bins = Int(lane.width / binW)
        let cps = data.columnsPerSecond
        let half = lane.height * 0.46
        let lowColor = WavePalette.color(WavePalette.low)
        let midColor = WavePalette.color(WavePalette.mid)
        let highColor = WavePalette.color(WavePalette.high)
        let airColor = WavePalette.color(WavePalette.air)

        for b in 0..<bins {
            let p0 = pMin + (pMax - pMin) * Double(b) / Double(bins)
            let p1 = pMin + (pMax - pMin) * Double(b + 1) / Double(bins)
            let c0 = Int(timeAt(p0) * cps), c1 = Int(timeAt(p1) * cps)
            let lo = max(0, min(c0, c1)), hi = min(data.columns.count, max(c0, c1) + 1)
            if lo >= hi { continue }
            var l: UInt8 = 0, m: UInt8 = 0, h: UInt8 = 0, a: UInt8 = 0
            for k in lo..<hi {
                let c = data.columns[k]
                if c.low > l { l = c.low }
                if c.mid > m { m = c.mid }
                if c.high > h { h = c.high }
                if c.air > a { a = c.air }
            }
            let gx = CGFloat(b) * binW
            func bar(_ v: UInt8, _ scale: CGFloat, _ color: Color) {
                let hgt = max(1, CGFloat(v) / 255 * half * scale)
                ctx.fill(Path(CGRect(x: gx, y: lane.midY - hgt, width: binW - 0.4, height: hgt * 2)), with: .color(color))
            }
            bar(l, CGFloat(WavePalette.gains.low), lowColor)
            bar(m, CGFloat(WavePalette.gains.mid), midColor)
            bar(h, CGFloat(WavePalette.gains.high), highColor)
            bar(a, CGFloat(WavePalette.gains.air), airColor)
        }
    }
}


// MARK: - Barra superior plana (no lugar dos botões de vidro da barra de navegação do sistema)

/// Barra superior própria das telas de auditoria: voltar, título e ações, em botões planos do tema do app.
struct FlatTopBar<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: () -> Trailing
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme

    var body: some View {
        ZStack {
            Text(title).font(.headline).foregroundStyle(.white).lineLimit(1)
            HStack {
                FlatTopBarButton(systemImage: "chevron.left", tint: .white, accessibility: "Voltar") { dismiss() }
                Spacer()
                trailing()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 52)
    }
}

/// Botão circular plano (sem vidro): fundo do tema e contorno fino no modo OLED.
struct FlatTopBarButton: View {
    let systemImage: String
    var tint: Color = .white
    var accessibility: String
    let action: () -> Void
    @Environment(\.appTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(tint.opacity(isEnabled ? 1 : 0.35))
                .frame(width: 36, height: 36)
                .themedCircleControl(theme)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibility)
    }
}

/// Mantém o deslizar da borda para voltar mesmo com a barra de navegação escondida (o SwiftUI o desliga nesse caso).
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        viewControllers.count > 1
    }
}


/// Estado do cálculo da agulha entre quadros: ponto de entrega de A para B e suavização. É uma classe de propósito:
/// o desenho precisa guardar valores sem invalidar a tela.
final class NeedleTracker {
    var promoP: Double?
    var promoTime: Double = 0
    private(set) var displayed: Double?
    private var lastNow: CFTimeInterval = 0

    func reset() {
        promoP = nil
        promoTime = 0
        displayed = nil
    }

    /// Avança a posição mostrada com a velocidade informada e a aproxima de leve da medida (sem recuar). Se a medida
    /// se afasta muito (troca de faixa, seek), acompanha direto.
    func advance(target: Double, velocity: Double, now: CFTimeInterval) -> Double {
        guard let current = displayed else {
            displayed = target
            lastNow = now
            return target
        }
        let dt = min(max(now - lastNow, 0), 0.05)
        lastNow = now
        var next = current + velocity * dt
        next += (target - next) * min(1, 6 * dt)
        if abs(target - next) > 0.2 { next = target }
        displayed = max(current, next)
        return displayed ?? target
    }
}


// MARK: - Barras planas em todo o app (sem a barra de navegação de vidro do sistema)

private struct FlatNavigationBarModifier<Trailing: View>: ViewModifier {
    let title: String
    @ViewBuilder let trailing: () -> Trailing
    @Environment(\.appTheme) private var theme

    func body(content: Content) -> some View {
        content
            .navigationBarBackButtonHidden(true)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                FlatTopBar(title: title, trailing: trailing)
                    .background(theme.background)
            }
    }
}

/// Barra superior de uma folha (sheet): ação à esquerda e/ou à direita em botões planos de texto.
private struct FlatSheetBarModifier: ViewModifier {
    let title: String
    let leading: (title: String, action: () -> Void)?
    let trailing: (title: String, action: () -> Void)?
    @Environment(\.appTheme) private var theme

    func body(content: Content) -> some View {
        content
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                ZStack {
                    Text(title).font(.headline).foregroundStyle(.white).lineLimit(1)
                    HStack {
                        if let leading { textButton(leading.title, leading.action) }
                        Spacer()
                        if let trailing { textButton(trailing.title, trailing.action) }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(minHeight: 52)
                .background(theme.sheetBackground)
            }
    }

    private func textButton(_ text: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .frame(height: 36)
                .background(theme.circleButtonFill, in: Capsule())
                .overlay(Capsule().strokeBorder(theme.circleButtonStroke, lineWidth: theme.isOLED ? 0.8 : 0))
        }
        .buttonStyle(.plain)
    }
}

extension View {
    /// Voltar, título e ações em botões planos do app, no lugar da barra de navegação de vidro do sistema.
    func flatNavigationBar<Trailing: View>(_ title: String = "", @ViewBuilder trailing: @escaping () -> Trailing) -> some View {
        modifier(FlatNavigationBarModifier(title: title, trailing: trailing))
    }

    func flatNavigationBar(_ title: String = "") -> some View {
        modifier(FlatNavigationBarModifier(title: title, trailing: { EmptyView() }))
    }

    /// Barra superior plana para folhas, com botões de texto (ex.: Cancelar à esquerda, OK à direita).
    func flatSheetBar(_ title: String, leading: (title: String, action: () -> Void)? = nil,
                      trailing: (title: String, action: () -> Void)? = nil) -> some View {
        modifier(FlatSheetBarModifier(title: title, leading: leading, trailing: trailing))
    }
}
