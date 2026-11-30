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

/// Linha de parâmetro com a cor da curva correspondente no gráfico (azul = volume, amarelo = EQ, rosa = filtro).
struct StudioParamRow<Value: Hashable>: View {
    let color: Color
    let title: String
    @Binding var selection: Value
    let valueLabel: String
    let options: [(value: Value, label: String)]
    @Environment(\.appTheme) private var theme

    var body: some View {
        HStack(spacing: 12) {
            Capsule().fill(color).frame(width: 3, height: 18)
            Text(title).font(.subheadline).foregroundStyle(.white)
            Spacer()
            Menu {
                ForEach(options, id: \.value) { opt in
                    Button {
                        selection = opt.value
                    } label: {
                        if opt.value == selection { Label(opt.label, systemImage: "checkmark") } else { Text(opt.label) }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(valueLabel).font(.subheadline.weight(.medium)).foregroundStyle(theme.secondaryText).lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(theme.secondaryText)
                }
            }
        }
        .padding(.vertical, 9)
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

    @Environment(AudioPlayerManager.self) private var player
    @State private var spectralA: TrackSpectralData?
    @State private var spectralB: TrackSpectralData?
    @State private var missingFiles = false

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

            // Agulha da prévia: passa antes da zona da mixagem, pelas barras dela e segue com a faixa B até parar
            if previewActive, player.previewState == .playing {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { _ in
                    Canvas { ctx, size in drawNeedle(ctx, size) }
                }
                .frame(height: laneHeight * 2 + laneGap)
                .allowsHitTesting(false)
            }

            if onPlay != nil || previewActive {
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
                Menu {
                    ForEach(AutomixDurationChoice.allCases) { choice in
                        Button {
                            onChooseDuration(choice)
                        } label: {
                            if choice == durationChoice { Label(choice.title, systemImage: "checkmark") } else { Text(choice.title) }
                        }
                    }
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
                .offset(y: 18)
            }
        }
        .frame(height: laneHeight * 2 + laneGap)
        .overlay(alignment: .top) {
            if missingFiles {
                Text("Baixe ou toque as faixas para ver o espectro")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.45))
                    .padding(.top, 6)
            }
        }
        .task(id: entry.id) { await loadSpectra() }
        .padding(.bottom, 14)
    }

    private func loadSpectra() async {
        func load(_ id: String, bpm: Double) async -> TrackSpectralData? {
            guard let url = player.localFileURL(for: id) else { return nil }
            return await SpectralWaveformExtractor.shared.loadOrExtract(songId: id, fileURL: url, bpmHint: bpm)
        }
        spectralA = await load(entry.fromSongId, bpm: entry.bpmA)
        spectralB = await load(entry.toSongId, bpm: entry.bpmB)
        missingFiles = (spectralA == nil || spectralB == nil)
    }

    // MARK: Agulha da prévia

    private func drawNeedle(_ ctx: GraphicsContext, _ size: CGSize) {
        guard let snap = player.previewSnapshot() else { return }
        let barSecA = 240.0 / max(entry.bpmA, 65.0)
        let barSecB = 240.0 / max(entry.bpmB, 65.0)
        let spanA = Double(bars) * barSecA
        let spanB = Double(bars) * barSecB
        // Mesma escala da onda desenhada: A até a faixa B assumir o deck principal; depois a posição de B
        let p = snap.songIdA == entry.toSongId
            ? (snap.timeA - entry.entrySecB) / spanB
            : (snap.timeA - entry.mixStartSecA) / spanA
        let clamped = min(max(p, pMin), pMax)
        let x = CGFloat((clamped - pMin) / (pMax - pMin)) * size.width
        var line = Path()
        line.move(to: CGPoint(x: x, y: 0))
        line.addLine(to: CGPoint(x: x, y: size.height))
        for (width, alpha) in [(10.0, 0.10), (6.0, 0.22), (3.5, 0.45)] {
            ctx.stroke(line, with: .color(.white.opacity(alpha)), style: StrokeStyle(lineWidth: width, lineCap: .round))
        }
        ctx.stroke(line, with: .color(.white), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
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

        let barSecA = 240.0 / max(entry.bpmA, 65.0)
        let barSecB = 240.0 / max(entry.bpmB, 65.0)
        let spanA = Double(bars) * barSecA
        let spanB = Double(bars) * barSecB
        drawWave(ctx, lane: laneA, data: spectralA) { p in entry.mixStartSecA + p * spanA }
        drawWave(ctx, lane: laneB, data: spectralB) { p in entry.entrySecB + p * spanB }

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
