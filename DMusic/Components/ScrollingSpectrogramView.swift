import SwiftUI
import AVFoundation

// MARK: - Modelo de canais (animação das trocas de faixa)

/// Mantém um canal por faixa (`songId`) e anima a posição/altura/opacidade de cada um a cada quadro.
/// Assim a troca de deck (o B vira o A) vira um deslizamento contínuo, e não uma troca brusca de dados:
/// - 1 → 2 decks: o canal da faixa B sobe de baixo enquanto o A encolhe para a metade de cima;
/// - promoção (fim do mix): o canal de B sobe e cresce até ocupar tudo, e o de A sai por cima e some;
/// - pulo de faixa: o canal antigo some e o novo aparece (cruzamento suave);
/// - a onda de uma faixa recém-extraída entra em fade, sem "estourar" na tela.
@MainActor
final class SpectrogramLaneModel {
    enum Role { case top, bottom, exiting }

    struct Lane: Identifiable {
        var id: String
        var role: Role
        var y: Double, h: Double, alpha: Double, waveAlpha: Double
        var targetY: Double, targetH: Double, targetAlpha: Double
        var time: Double
        var rate: Double
        /// `false` no deck B que espera parado embaixo (o tempo dele não anda): sem piscar de batida.
        var playing: Bool = true
    }

    private(set) var lanes: [Lane] = []
    private(set) var overviewId: String?
    private(set) var overviewPrevId: String?
    private(set) var overviewBlend: Double = 1
    private var lastDate: Date?
    /// Atraso de saída suavizado: acompanha a medição devagar (no máximo 20 ms por segundo), então a onda se adianta ou
    /// se atrasa aos poucos conforme a medição do momento, sem saltos visíveis.
    private var smoothLatency: Double?
    /// Última medição do atraso de saída (escrita fora da thread principal pela tela; lida pelo `update`).
    var measuredLatency: Double = 0
    /// Atraso que está de fato sendo aplicado (suavizado).
    var appliedLatency: Double { smoothLatency ?? measuredLatency }
    /// Troca de rota de saída: o atraso novo vale já no próximo quadro.
    func resetLatencySmoothing() { smoothLatency = nil }

    /// `latency`: atraso entre o áudio sair do app e chegar ao ouvido (Bluetooth chega a 150–250 ms). A onda rola esse
    /// tempo atrás da posição do motor, para as batidas cruzarem a agulha junto com o som que se ouve.
    func update(now: Date, snap: AutomixAudioEngine.LiveDeckSnapshot, dual: Bool, latency: Double, hasData: (String) -> Bool) {
        let isFirstFrame = (lastDate == nil)
        let dt = lastDate.map { min(max(now.timeIntervalSince($0), 0), 0.1) } ?? 0
        lastDate = now
        if let current = smoothLatency {
            var step = (latency - current) * (1 - exp(-dt / 4.0))
            // No máximo 20 ms por segundo mais um décimo do erro: ajustes pequenos são lentos (sem saltos visíveis) e os
            // grandes (AirPlay, ~2 s) convergem em alguns segundos
            let maxStep = (0.02 + 0.1 * abs(latency - current)) * dt
            step = min(max(step, -maxStep), maxStep)
            smoothLatency = current + step
        } else {
            smoothLatency = latency
        }
        let latency = smoothLatency ?? latency
        let move = isFirstFrame ? 1.0 : 1 - exp(-dt * 11)
        let fade = isFirstFrame ? 1.0 : 1 - exp(-dt * 8)
        let wave = isFirstFrame ? 1.0 : 1 - exp(-dt * 4.5)

        let topId = snap.songIdA
        let bottomId = dual ? snap.songIdB : nil
        let timeB = snap.hasStartedIncoming ? snap.timeB : (snap.plan?.trackB.entrySec ?? snap.timeB)
        let topH = bottomId != nil ? 0.5 : 1.0
        var promoted = false

        func timing(_ id: String) -> (time: Double, rate: Double) {
            if id == snap.songIdA { return (max(0, snap.timeA - latency * Double(max(snap.rateA, 0.5))), Double(max(snap.rateA, 0.5))) }
            if id == snap.songIdB {
                // A mesma compensação de A (o mesmo atraso em segundos de relógio, já suavizado), mesmo antes de B começar:
                // assim B não dá um salto ao entrar e os dois canais nunca têm compensações diferentes ao mesmo tempo.
                let rateB = Double(max(snap.rateB, 0.5))
                return (max(0, timeB - latency * rateB), rateB)
            }
            return (0, 1)
        }

        for (id, role) in [(topId, Role.top), (bottomId, Role.bottom)] {
            guard let id else { continue }
            let t = timing(id)
            let ty = role == .top ? 0.0 : 0.5
            let th = role == .top ? topH : 0.5
            if let i = lanes.firstIndex(where: { $0.id == id }) {
                if role == .top && lanes[i].role == .bottom { promoted = true }
                lanes[i].role = role
                lanes[i].targetY = ty
                lanes[i].targetH = th
                lanes[i].targetAlpha = 1
                lanes[i].time = t.time
                lanes[i].rate = t.rate
                lanes[i].playing = role == .top || snap.hasStartedIncoming
            } else {
                var lane = Lane(
                    id: id, role: role,
                    y: ty, h: th, alpha: isFirstFrame ? 1 : 0, waveAlpha: isFirstFrame && hasData(id) ? 1 : 0,
                    targetY: ty, targetH: th, targetAlpha: 1,
                    time: t.time, rate: t.rate,
                    playing: role == .top || snap.hasStartedIncoming
                )
                if !isFirstFrame && role == .bottom { lane.y = 1.0; lane.h = 0.5 } // sobe de baixo
                lanes.append(lane)
            }
        }

        for i in lanes.indices where lanes[i].id != topId && lanes[i].id != bottomId {
            if lanes[i].role != .exiting {
                if promoted && lanes[i].role == .top { lanes[i].targetY = -lanes[i].h } // sai deslizando por cima
                lanes[i].role = .exiting
                lanes[i].targetAlpha = 0
            }
            lanes[i].time += dt * lanes[i].rate // continua rolando enquanto some
        }

        for i in lanes.indices {
            lanes[i].y += (lanes[i].targetY - lanes[i].y) * move
            lanes[i].h += (lanes[i].targetH - lanes[i].h) * move
            lanes[i].alpha += (lanes[i].targetAlpha - lanes[i].alpha) * fade
            let waveTarget = hasData(lanes[i].id) ? 1.0 : 0.0
            lanes[i].waveAlpha += (waveTarget - lanes[i].waveAlpha) * wave
        }
        lanes.removeAll { $0.role == .exiting && $0.alpha < 0.02 }

        // Barra de visão geral: cruza entre a faixa anterior e a atual
        let overviewTarget = snap.hasStartedIncoming ? snap.songIdB : snap.songIdA
        if overviewTarget != overviewId {
            overviewPrevId = overviewId
            overviewId = overviewTarget
            overviewBlend = isFirstFrame ? 1 : 0
        }
        overviewBlend = min(1, overviewBlend + dt / 0.45)
    }
}

extension GraphicsContext {
    /// Desenha com opacidade `opacity`. Totalmente opaco desenha direto num contexto copiado (sem camada fora da tela, que
    /// custava 4 passadas extras por quadro com dois canais); só durante um fade usa a camada.
    mutating func drawWithOpacity(_ opacity: Double, _ body: (inout GraphicsContext) -> Void) {
        if opacity >= 0.995 {
            var copy = self
            body(&copy)
        } else {
            drawLayer { layer in
                layer.opacity = opacity
                body(&layer)
            }
        }
    }
}

/// Atraso entre o áudio sair do app e chegar ao ouvido, para atrasar a onda do espectrograma. No Bluetooth o iOS informa um
/// valor razoável; no AirPlay o áudio passa por um buffer de ~2 s que o sistema não informa direito, então vale o maior
/// entre o informado e o ajuste "Atraso do AirPlay" dos Ajustes (padrão 2000 ms).
nonisolated enum OutputLatency {
    static let airPlayKey = "airplay_delay_ms"
    static let airPlayDefaultMs = 2000

    struct Reading: Sendable {
        let seconds: Double
        /// Identifica a rota de saída: quando muda (fones, AirPlay…), o atraso novo vale na hora, sem suavização.
        let route: String
        let isAirPlay: Bool
    }

    /// Chamar fora da thread principal: ler a sessão de áudio é uma chamada ao sistema que pode demorar.
    static func read() -> Reading {
        let session = AVAudioSession.sharedInstance()
        let system = session.outputLatency + session.ioBufferDuration
        let out = session.currentRoute.outputs.first
        let route = "\(out?.portType.rawValue ?? "")|\(out?.uid ?? "")"
        if out?.portType == .airPlay {
            let configured = Double(UserDefaults.standard.object(forKey: airPlayKey) as? Int ?? airPlayDefaultMs) / 1000.0
            return Reading(seconds: min(max(max(system, configured), 0), 4.0), route: route, isAirPlay: true)
        }
        return Reading(seconds: min(max(system, 0), 1.0), route: route, isAirPlay: false)
    }
}

/// Lanterna do iPhone piscando nas batidas (opção escondida: toque longo no raio do espectrograma). Usa a mesma grade e o
/// mesmo tempo compensado (Bluetooth/AirPlay) do piscar da agulha, então pisca junto com o que se ouve. Todas as batidas
/// piscam iguais, na intensidade escolhida nos Ajustes (padrão: média). Mexer na lanterna é uma chamada ao sistema que
/// pode levar alguns ms, então tudo roda numa fila própria, fora da thread principal.
@MainActor
final class BeatTorch {
    static let enabledKey = "spectrogram_beat_torch"
    /// Intensidade da lanterna (0,1–1,0), igual em todas as batidas.
    static let levelKey = "spectrogram_beat_torch_level"
    static let defaultLevel = 0.5
    /// Quanto tempo a lanterna fica acesa em cada batida.
    private static let pulseDuration = 0.08

    /// A lanterna leva alguns ms para acender de verdade: dispara um pouco antes da batida.
    private static let ignitionLead = 0.03
    private let queue = DispatchQueue(label: "dmusic.beat-torch", qos: .userInteractive)
    /// Só é mexida dentro de `queue` (o `AVCaptureDevice` não é Sendable).
    private nonisolated(unsafe) static let device: AVCaptureDevice? = {
        let d = AVCaptureDevice.default(for: .video)
        return (d?.hasTorch ?? false) ? d : nil
    }()
    private let hasTorch = BeatTorch.device != nil
    private var lastBeatKey: String?
    /// Cada pulso tem um número; o "apagar" agendado só vale se nenhum pulso novo começou depois dele.
    private var pulseSerial = 0
    private var isLit = false

    var isAvailable: Bool { hasTorch }

    /// Chamar a cada quadro com o tempo compensado da faixa que está tocando.
    func tick(songId: String, time: Double, rate: Double, beats: [Double], level: Double) {
        guard hasTorch, !beats.isEmpty else { return }
        let t = time + Self.ignitionLead * rate
        var lo = 0, hi = beats.count
        while lo < hi { let mid = (lo + hi) / 2; if beats[mid] < t { lo = mid + 1 } else { hi = mid } }
        let idx = lo - 1
        guard idx >= 0 else { return }
        let key = "\(songId)#\(idx)"
        guard key != lastBeatKey else { return }
        lastBeatKey = key
        // Só pisca se a batida acabou de passar (num pulo de posição ou retomada, não acende "atrasado")
        let since = (t - beats[idx]) / max(rate, 0.05)
        guard since >= 0, since < 0.08 else { return }
        pulse(level: Float(min(max(level, 0.1), 1.0)), duration: Self.pulseDuration)
    }

    /// Apaga a lanterna na hora (pausa, opção desligada, tela fechada).
    func off() {
        lastBeatKey = nil
        pulseSerial += 1
        guard isLit else { return }
        isLit = false
        queue.async { Self.set(level: 0) }
    }

    private func pulse(level: Float, duration: Double) {
        guard hasTorch else { return }
        pulseSerial += 1
        let serial = pulseSerial
        isLit = true
        queue.async { Self.set(level: level) }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard let self, self.pulseSerial == serial else { return }
            self.isLit = false
            self.queue.async { Self.set(level: 0) }
        }
    }

    private nonisolated static func set(level: Float) {
        guard let device else { return }
        do {
            try device.lockForConfiguration()
            if level > 0 {
                try device.setTorchModeOn(level: min(level, AVCaptureDevice.maxAvailableTorchLevel))
            } else {
                device.torchMode = .off
            }
            device.unlockForConfiguration()
        } catch {}
    }
}

/// Contagem de compassos e batidas de uma faixa (1.1, 1.2, 1.3, 1.4, 2.1 …). Não existe compasso 0: se a faixa começa
/// com batidas antes do primeiro compasso inteiro (anacruse), elas formam o compasso 1 e o primeiro compasso inteiro é o 2.
nonisolated enum BarCounting {
    /// 1 quando há batidas antes do primeiro downbeat (o compasso 1 é a anacruse), senão 0.
    static func barOffset(beats: [Double], downbeats: [Double]) -> Int {
        guard let d0 = downbeats.first, let b0 = beats.first else { return 0 }
        return b0 < d0 - 0.02 ? 1 : 0
    }

    /// Primeiro índice de `array` (ordenado) com valor > `x`.
    private static func upperBound(_ array: [Double], _ x: Double) -> Int {
        var lo = 0, hi = array.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if array[mid] <= x { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }

    /// (compasso, batida) em `time` segundos da faixa; `nil` antes da primeira batida.
    static func position(beats: [Double], downbeats: [Double], at time: Double) -> (bar: Int, beat: Int)? {
        guard !beats.isEmpty else { return nil }
        let bi = upperBound(beats, time + 0.0005) - 1
        guard bi >= 0 else { return nil }
        let off = barOffset(beats: beats, downbeats: downbeats)
        let di = upperBound(downbeats, time + 0.02) - 1
        if di < 0 {
            // Anacruse: as batidas antes do primeiro compasso inteiro ocupam o fim do compasso 1
            let n = max(1, upperBound(beats, (downbeats.first ?? 0) - 0.02))
            return (1, min(4, max(1, 4 - n + bi + 1)))
        }
        let beatOfDown = max(0, upperBound(beats, downbeats[di] - 0.02))
        return (di + 1 + off, ((bi - beatOfDown) % 4 + 4) % 4 + 1)
    }
}

/// Paleta própria das 4 bandas da onda (graves, médios, presença e ar): um degradê frio e coeso, bem diferente das cores dos programas de DJ conhecidos.
/// As camadas se sobrepõem da maior (graves) para a menor (ar).
nonisolated enum WavePalette {
    // Degradê frio e coeso, do mais profundo ao mais claro: índigo → azul → turquesa → quase branco
    static let low = (0.30, 0.34, 0.92)     // índigo
    static let mid = (0.16, 0.56, 0.98)     // azul
    static let high = (0.20, 0.84, 0.86)    // turquesa
    static let air = (0.92, 0.98, 1.00)     // gelo
    static let gains: (low: Double, mid: Double, high: Double, air: Double) = (1.0, 0.80, 0.60, 0.40)

    static func color(_ rgb: (Double, Double, Double)) -> Color { Color(red: rgb.0, green: rgb.1, blue: rgb.2) }
}

// MARK: - Onda pré-desenhada (o espectrograma só desloca imagens a cada quadro)

/// Onda e visão geral de uma faixa já desenhadas em imagens, feitas uma única vez por faixa fora da thread principal.
/// Antes cada quadro redesenhava ~500 retângulos coloridos por canal (e a barra de visão geral percorria todas as
/// colunas da faixa); agora cada quadro só posiciona 1–3 imagens.
nonisolated final class WaveBitmaps: @unchecked Sendable {
    static let colsPerTile = 1024
    static let tileHeight = 64
    let tiles: [CGImage]
    let overview: CGImage?

    private init(tiles: [CGImage], overview: CGImage?) {
        self.tiles = tiles
        self.overview = overview
    }


    /// Média móvel (janela 2·raio+1): o contorno vira uma linha contínua de nível, não uma barra por coluna.
    private static func smoothed(_ v: [Float], radius: Int) -> [Float] {
        guard radius > 0, v.count > 1 else { return v }
        var prefix = [Float](repeating: 0, count: v.count + 1)
        for i in 0..<v.count { prefix[i + 1] = prefix[i] + v[i] }
        return (0..<v.count).map { i in
            let lo = max(0, i - radius), hi = min(v.count - 1, i + radius)
            return (prefix[hi + 1] - prefix[lo]) / Float(hi - lo + 1)
        }
    }

    static func build(from data: TrackSpectralData) -> WaveBitmaps? {
        let n = data.columns.count
        guard n > 0 else { return nil }
        // Níveis por banda (0…1), suavizados em ~100 ms
        let low = smoothed(data.columns.map { Float($0.low) / 255 }, radius: 2)
        let mid = smoothed(data.columns.map { Float($0.mid) / 255 }, radius: 2)
        let high = smoothed(data.columns.map { Float($0.high) / 255 }, radius: 2)
        let air = smoothed(data.columns.map { Float($0.air) / 255 }, radius: 2)

        let space = CGColorSpaceCreateDeviceRGB()
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        let th = Double(tileHeight)
        let half = th / 2 * 0.98
        let tileCount = (n + colsPerTile - 1) / colsPerTile
        var tiles: [CGImage] = []
        tiles.reserveCapacity(tileCount)

        for t in 0..<tileCount {
            guard let ctx = CGContext(data: nil, width: colsPerTile, height: tileHeight, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space, bitmapInfo: info) else { return nil }
            ctx.setShouldAntialias(true)
            let base = t * colsPerTile
            /// Preenche o contorno espelhado de uma banda (uma só forma, sem barras). Uma coluna a mais de cada lado
            /// mantém a linha contínua na emenda entre as imagens.
            func fillBand(_ levels: [Float], gain: Float, rgb: (Double, Double, Double)) {
                func amp(_ c: Int) -> Double {
                    let idx = base + c
                    guard idx >= 0, idx < n else { return 0 }
                    return max(Double(levels[idx] * gain), 0.03)
                }
                let path = CGMutablePath()
                path.move(to: CGPoint(x: -0.5, y: th / 2 + amp(-1) * half))
                for c in 0...colsPerTile { path.addLine(to: CGPoint(x: Double(c) + 0.5, y: th / 2 + amp(c) * half)) }
                for c in stride(from: colsPerTile, through: -1, by: -1) {
                    path.addLine(to: CGPoint(x: Double(c) + 0.5, y: th / 2 - amp(c) * half))
                }
                path.closeSubpath()
                ctx.addPath(path)
                ctx.setFillColor(red: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1)
                ctx.fillPath()
            }
            fillBand(low, gain: Float(WavePalette.gains.low), rgb: WavePalette.low)
            fillBand(mid, gain: Float(WavePalette.gains.mid), rgb: WavePalette.mid)
            fillBand(high, gain: Float(WavePalette.gains.high), rgb: WavePalette.high)
            fillBand(air, gain: Float(WavePalette.gains.air), rgb: WavePalette.air)
            guard let image = ctx.makeImage() else { return nil }
            tiles.append(image)
        }

        // Barra de visão geral: a faixa inteira em ~600 pontos, com as mesmas 4 camadas, apoiadas na base
        let bins = 600, ovH = 60
        var overview: CGImage?
        if let ctx = CGContext(data: nil, width: bins, height: ovH, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info) {
            ctx.setShouldAntialias(true)
            let per = max(1, n / bins)
            func binned(_ v: [Float]) -> [Float] {
                var out = [Float](repeating: 0, count: bins)
                for b in 0..<bins {
                    let s0 = b * per, e0 = min(n, s0 + per)
                    if s0 >= e0 { break }
                    var peak: Float = 0
                    for k in s0..<e0 where v[k] > peak { peak = v[k] }
                    out[b] = peak
                }
                return smoothed(out, radius: 1)
            }
            func fillOverview(_ levels: [Float], gain: Float, rgb: (Double, Double, Double)) {
                let path = CGMutablePath()
                path.move(to: CGPoint(x: 0, y: 2))
                for b in 0..<bins {
                    path.addLine(to: CGPoint(x: Double(b) + 0.5, y: 2 + max(Double(levels[b] * gain), 0.03) * Double(ovH - 4)))
                }
                path.addLine(to: CGPoint(x: Double(bins), y: 2))
                path.closeSubpath()
                ctx.addPath(path)
                ctx.setFillColor(red: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1)
                ctx.fillPath()
            }
            fillOverview(binned(low), gain: Float(WavePalette.gains.low), rgb: WavePalette.low)
            fillOverview(binned(mid), gain: Float(WavePalette.gains.mid), rgb: WavePalette.mid)
            fillOverview(binned(high), gain: Float(WavePalette.gains.high), rgb: WavePalette.high)
            fillOverview(binned(air), gain: Float(WavePalette.gains.air), rgb: WavePalette.air)
            overview = ctx.makeImage()
        }
        return WaveBitmaps(tiles: tiles, overview: overview)
    }
}

/// Visualizador Espectrograma / Waveform RGB rolante a 60 FPS inspirado no Pioneer Rekordbox.
/// - Ocupa a largura inteira da tela (sem moldura nem cantos arredondados).
/// - Bandas RGB (Vermelho = Graves/Bumbo, Verde/Amarelo = Médios/Vocais, Azul/Ciano = Agudos).
/// - A grade de batidas e compassos é a do servidor (a mesma que o motor usa para mixar).
/// - Cada faixa tem seu canal; as trocas de faixa e de deck são animadas (ver `SpectrogramLaneModel`).
struct ScrollingSpectrogramView: View {
    @Environment(AudioPlayerManager.self) private var player
    @Environment(TrackAnalysisStore.self) private var analysisStore
    @Environment(\.appTheme) private var theme

    /// Cache indexado por `songId` para nunca apagar a onda do Deck A quando `currentSong` muda para a Faixa B no início do mix.
    @State private var spectralCache: [String: TrackSpectralData] = [:]
    /// Onda pré-desenhada por faixa (ver `WaveBitmaps`).
    @State private var waveBitmaps: [String: WaveBitmaps] = [:]
    /// Faixas cuja grade veio do servidor. As demais usam a grade reserva do aparelho (andamento fixo e menos precisa).
    @State private var serverGridIds: Set<String> = []
    @State private var model = SpectrogramLaneModel()
    /// Zoom em compassos (a janela de tempo acompanha o BPM, então a grade fica sempre do mesmo tamanho na tela)
    @State private var windowBars: Double = 6.0
    /// Piscar na agulha a cada batida que passa por ela (maior no 1 do compasso).
    @AppStorage("spectrogram_beat_flash") private var beatFlash = true
    /// Opção escondida (toque longo no raio): a lanterna do iPhone pisca junto com a agulha.
    @AppStorage(BeatTorch.enabledKey) private var beatTorchOn = false
    @AppStorage(BeatTorch.levelKey) private var beatTorchLevel = BeatTorch.defaultLevel
    @State private var torch = BeatTorch()
    /// Com "Reduzir Movimento" ligado no iOS o piscar nunca é desenhado (labirintite, fotossensibilidade).
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let zoomBarSteps: [Double] = [4.0, 6.0, 10.0]
    private static let deckAColor = Color(red: 0.16, green: 0.86, blue: 0.48)
    private static let deckBColor = Color(red: 1.0, green: 0.68, blue: 0.16)
    /// Só a agulha tem cor (laranja suave); a grade de batidas e compassos é toda branca.
    private static let playheadColor = Color(red: 1.0, green: 0.46, blue: 0.20)
    private static let playheadFraction: CGFloat = 0.35

    /// Há dois decks em cena (mixagem armada, rampa ou em andamento)?
    private static func isDual(_ snap: AutomixAudioEngine.LiveDeckSnapshot) -> Bool {
        snap.songIdB != nil && (snap.plan != nil || snap.hasStartedIncoming || snap.phase == .ramping || snap.phase == .mixing)
    }

    var body: some View {
        let snap = player.liveDeckSnapshot()
        let activeIdA = snap.songIdA ?? player.currentSong?.id
        let activeIdB = snap.songIdB ?? player.activeTransitionPlan?.trackB.id ?? player.nextSongInQueue?.id
        // Chaves reativas: re-disparam a extração assim que `prepareIncomingAutomix` termina de baixar/armar a faixa B em cache!
        let extractKeyA = "\(activeIdA ?? "")|\(player.currentSong?.id ?? "")"
        let extractKeyB = "\(activeIdB ?? "")|\(player.activeTransitionPlan?.trackB.id ?? "")|\(player.preparedMixHint ?? "")"

        VStack(spacing: 0) {
            // Cabeçalho: textos e etiquetas mudam poucas vezes por segundo, então não precisam acompanhar cada quadro da onda
            TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                let headSnap = player.liveDeckSnapshot()
                rekordboxHeader(snap: headSnap, showDual: Self.isDual(headSnap))
            }

            Divider().background(Color.white.opacity(0.12))

            // Canais de onda (toda a largura da tela). 30 fps basta para a onda rolar com um deck só (≈1,5 px por quadro);
            // 60 fps durante a mixagem e com o piscar ligado
            TimelineView(.animation(minimumInterval: (player.coverStageMode != .idle || ((beatFlash || beatTorchOn) && !reduceMotion)) ? 1.0 / 60.0 : 1.0 / 30.0, paused: !player.isPlaying)) { timeline in
                let liveSnap = player.liveDeckSnapshot()
                let cache = spectralCache
                let bitmaps = waveBitmaps
                let _ = model.update(now: timeline.date, snap: liveSnap, dual: Self.isDual(liveSnap), latency: model.measuredLatency, hasData: { cache[$0] != nil })
                let lanes = model.lanes
                let _ = driveTorch(lanes: lanes, cache: cache)
                let plan = liveSnap.plan
                // Janela em segundos = compassos visíveis × duração de um compasso de A (no andamento atual, com o pitch)
                let bpmA = liveSnap.nominalBPMA > 0 ? liveSnap.nominalBPMA
                    : (plan?.trackA.bpm ?? liveSnap.songIdA.flatMap { analysisStore.metadata(for: $0)?.effectiveBPM } ?? 124.0)
                let window = windowBars * 240.0 / (max(bpmA, 60.0) * Double(max(liveSnap.rateA, 0.5)))
                Canvas { ctx, size in
                    Self.drawLanes(ctx: &ctx, size: size, lanes: lanes, cache: cache, bitmaps: bitmaps, plan: plan, window: window, flash: beatFlash && !reduceMotion && player.isPlaying)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(theme.spectrogramStage)

            Divider().background(Color.white.opacity(theme.isOLED ? 0.15 : 0.12))

            // Barra de visão geral da faixa ativa (cruza suavemente quando a faixa muda). A agulha anda ~1,5 px por
            // segundo, então 5 atualizações por segundo bastam.
            TimelineView(.periodic(from: .now, by: 0.2)) { _ in
                let ovSnap = player.liveDeckSnapshot()
                let cache = spectralCache
                let bitmaps = waveBitmaps
                let ovId = model.overviewId
                let ovPrev = model.overviewPrevId
                let ovBlend = model.overviewBlend
                let ovTime = ovSnap.hasStartedIncoming ? ovSnap.timeB : ovSnap.timeA
                let ovDuration = max(ovSnap.hasStartedIncoming ? ovSnap.durationB : ovSnap.durationA, 1.0)
                let ovPlan = ovSnap.hasStartedIncoming ? nil : ovSnap.plan
                Canvas { ctx, size in
                    Self.drawOverview(
                        ctx: &ctx, size: size,
                        current: ovId.flatMap { cache[$0] },
                        currentImage: ovId.flatMap { bitmaps[$0]?.overview },
                        previous: ovBlend < 1 ? ovPrev.flatMap { cache[$0] } : nil,
                        previousImage: ovBlend < 1 ? ovPrev.flatMap { bitmaps[$0]?.overview } : nil,
                        blend: ovBlend, currentTime: ovTime, duration: ovDuration, plan: ovPlan
                    )
                }
            }
            .frame(height: 30)
            .background(theme.spectrogramOverview)
        }
        .frame(maxWidth: .infinity)
        .task {
            // Mede o atraso de saída a cada 2 s FORA da thread principal: ler a sessão de áudio é uma chamada ao sistema
            // que chegava a travar a tela por 70–80 ms a cada leitura (quadros perdidos de segundo em segundo).
            // O modelo aplica o valor suavizado (ver `smoothLatency`).
            var lastRoute = ""
            while !Task.isCancelled {
                let reading = await Task.detached(priority: .utility) { OutputLatency.read() }.value
                model.measuredLatency = reading.seconds
                if reading.route != lastRoute {
                    lastRoute = reading.route
                    model.resetLatencySmoothing()
                }
                try? await Task.sleep(for: .seconds(2))
            }
        }
        .onChange(of: player.isPlaying) { _, playing in
            if !playing { torch.off() }
        }
        .onChange(of: beatTorchOn) { _, on in
            if !on { torch.off() }
        }
        .onDisappear { torch.off() }
        .task(id: extractKeyA) {
            await ensureExtracted(songId: activeIdA)
        }
        .task(id: extractKeyB) {
            await ensureExtracted(songId: activeIdB)
        }
    }

    /// Lanterna na batida: segue o canal de cima (A) e, quando ele não está mais tocando, o de baixo (B). Respeita
    /// "Reduzir Movimento" como o piscar da agulha.
    private func driveTorch(lanes: [SpectrogramLaneModel.Lane], cache: [String: TrackSpectralData]) {
        guard beatTorchOn, !reduceMotion, player.isPlaying else { return }
        let lane = lanes.first { l in l.role == .top && l.playing && (cache[l.id].map { l.time < $0.duration } ?? false) }
            ?? lanes.first { $0.role == .bottom && $0.playing }
        guard let lane, let data = cache[lane.id] else { return }
        torch.tick(songId: lane.id, time: lane.time, rate: lane.rate, beats: data.beats, level: beatTorchLevel)
    }

    // MARK: - Cabeçalho Estilo Rekordbox (Decks A e B • BPM ao vivo + Pitch % + Zoom)

    @ViewBuilder
    private func rekordboxHeader(snap: AutomixAudioEngine.LiveDeckSnapshot, showDual: Bool) -> some View {
        let baseBPMA = snap.nominalBPMA > 0
            ? snap.nominalBPMA
            : (snap.songIdA.flatMap { analysisStore.metadata(for: $0)?.effectiveBPM } ?? 0)
        let liveBPMA = baseBPMA > 0 ? baseBPMA * Double(snap.rateA) : 0
        let pitchPctA = (Double(snap.rateA) - 1.0) * 100.0

        // Posição na faixa em compasso.batida (1.1, 1.2, 1.3, 1.4, 2.1 …)
        let barPosition: (bar: Int, beat: Int)? = snap.songIdA.flatMap { spectralCache[$0] }.flatMap { data in
            BarCounting.position(beats: data.beats, downbeats: data.downbeats,
                                 at: max(0, snap.timeA - model.appliedLatency * Double(snap.rateA)))
        }

        let baseBPMB = snap.nominalBPMB > 0
            ? snap.nominalBPMB
            : (snap.songIdB.flatMap { analysisStore.metadata(for: $0)?.effectiveBPM } ?? 0)
        let liveBPMB = baseBPMB > 0 ? baseBPMB * Double(snap.rateB) : 0
        let pitchPctB = (Double(snap.rateB) - 1.0) * 100.0

        VStack(spacing: 5) {
            HStack(spacing: 8) {
                // Deck A
                HStack(spacing: 5) {
                    Text("A")
                        .font(.system(size: 10, weight: .black, design: .rounded))
                        .foregroundStyle(.black)
                        .frame(width: 16, height: 16)
                        .background(Self.deckAColor, in: RoundedRectangle(cornerRadius: 4, style: .continuous))

                    if liveBPMA > 0 {
                        Text(String(format: "%.2f", liveBPMA))
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundStyle(abs(pitchPctA) >= 0.3 ? (pitchPctA > 0 ? Color(red: 0.78, green: 0.48, blue: 1.0) : Color(red: 1.0, green: 0.42, blue: 0.45)) : .white)
                            .monospacedDigit()
                        Text("BPM")
                            .font(.system(size: 8.5, weight: .bold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.5))
                    }

                    // Aviso quando a grade de batidas é a reserva do aparelho (o servidor não respondeu para esta faixa)
                    if let idA = snap.songIdA, spectralCache[idA] != nil, !serverGridIds.contains(idA) {
                        Text("GRADE LOCAL")
                            .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                            .foregroundStyle(Color(red: 1.0, green: 0.68, blue: 0.16))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Color(red: 1.0, green: 0.68, blue: 0.16).opacity(0.16), in: Capsule())
                    }

                    if abs(pitchPctA) >= 0.1 {
                        Text(String(format: "%+.1f%%", pitchPctA))
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(pitchPctA > 0 ? Color(red: 0.78, green: 0.48, blue: 1.0) : Color(red: 1.0, green: 0.42, blue: 0.45))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(theme.isOLED ? Color.black : Color.white.opacity(0.08), in: Capsule())
                            .overlay(
                                Capsule().strokeBorder(theme.isOLED ? Color.white.opacity(0.18) : Color.clear, lineWidth: 0.6)
                            )
                    }
                }

                Spacer(minLength: 4)

                // Estado da fase (SYNC / MIX)
                if snap.phase == .ramping {
                    Text(pitchPctA > 0.2 ? "SYNC ↑" : (pitchPctA < -0.2 ? "SYNC ↓" : "SYNC"))
                        .font(.system(size: 9.5, weight: .black, design: .rounded))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color(red: 1.0, green: 0.68, blue: 0.16), in: Capsule())
                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
                } else if snap.phase == .mixing {
                    HStack(spacing: 4) {
                        Text("MIX")
                            .font(.system(size: 9.5, weight: .black, design: .rounded))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Self.deckAColor, in: Capsule())

                        let absErr = abs(snap.phaseErrorMs)
                        let lockText = absErr < 3.0 ? "SYNC 0ms" : String(format: "AUTO %+.0fms", snap.phaseErrorMs)
                        let lockCol: Color = absErr < 3.0 ? Self.deckAColor : Color(red: 1.0, green: 0.68, blue: 0.16)
                        Text(lockText)
                            .font(.system(size: 9.0, weight: .bold, design: .monospaced))
                            .foregroundStyle(lockCol)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(lockCol.opacity(0.16), in: Capsule())
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }

                // Piscar a cada batida na agulha (toque liga/desliga). Escondido: toque longo liga/desliga a lanterna
                // do iPhone piscando nas batidas (o raio ganha um ponto amarelo quando ela está ligada)
                HStack(spacing: 3) {
                    Image(systemName: beatFlash ? "bolt.fill" : "bolt.slash")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(beatFlash ? Color(red: 1.0, green: 0.30, blue: 0.25) : .white.opacity(0.55))
                    if beatTorchOn && torch.isAvailable {
                        Circle()
                            .fill(Color.yellow)
                            .frame(width: 4, height: 4)
                    }
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(theme.isOLED ? Color.black : Color.white.opacity(0.10), in: Capsule())
                .overlay(
                    Capsule().strokeBorder(theme.isOLED ? Color.white.opacity(0.20) : Color.clear, lineWidth: 0.7)
                )
                .contentShape(Capsule())
                .onTapGesture { beatFlash.toggle() }
                .onLongPressGesture(minimumDuration: 0.8) {
                    guard torch.isAvailable else { return }
                    beatTorchOn.toggle()
                    UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
                }
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(beatFlash ? "Desligar o piscar das batidas" : "Ligar o piscar das batidas")
                .accessibilityAction { beatFlash.toggle() }

                // Zoom cíclico (4 / 6 / 10 compassos)
                Button {
                    if let idx = zoomBarSteps.firstIndex(of: windowBars) {
                        windowBars = zoomBarSteps[(idx + 1) % zoomBarSteps.count]
                    } else {
                        windowBars = 6.0
                    }
                } label: {
                    Text("\(Int(windowBars)) BARS")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.8))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(theme.isOLED ? Color.black : Color.white.opacity(0.10), in: Capsule())
                        .overlay(
                            Capsule().strokeBorder(theme.isOLED ? Color.white.opacity(0.20) : Color.clear, lineWidth: 0.7)
                        )
                }
                .buttonStyle(.plain)
            }

            // Com um deck só, a contagem fica numa linha própria abaixo do raio e do seletor de compassos. Na mixagem ela vai
            // na linha de B (ver abaixo), para os dados de A e de B continuarem juntos.
            if !showDual, let pos = barPosition {
                HStack { Spacer(); barCounter(pos) }
            }

            if showDual, let idB = snap.songIdB {
                let titleB = player.queue.first(where: { $0.id == idB })?.title ?? "Próxima faixa"
                HStack(spacing: 5) {
                    Text("B")
                        .font(.system(size: 10, weight: .black, design: .rounded))
                        .foregroundStyle(.black)
                        .frame(width: 16, height: 16)
                        .background(Self.deckBColor, in: RoundedRectangle(cornerRadius: 4, style: .continuous))

                    if liveBPMB > 0 {
                        Text(String(format: "%.2f", liveBPMB))
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(Self.deckBColor)
                            .monospacedDigit()
                    }

                    if abs(pitchPctB) >= 0.1 {
                        Text(String(format: "%+.1f%%", pitchPctB))
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(Self.deckBColor)
                    }

                    if !snap.hasStartedIncoming {
                        Text("CUE")
                            .font(.system(size: 8.5, weight: .black, design: .rounded))
                            .foregroundStyle(Self.deckBColor)
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 1)
                            .background(Self.deckBColor.opacity(0.18), in: Capsule())
                    }

                    Text(titleB)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.62))
                        .lineLimit(1)

                    Spacer(minLength: 0)

                    // A transição é contada em compassos e batidas (compasso.batida: 1.1, 1.2, 1.3, 1.4, 2.1 … N.4), não em segundos
                    if let plan = snap.plan, plan.trackA.bpm > 0 {
                        let beatSec = 60.0 / plan.trackA.bpm
                        let total = Self.mixBars(plan)
                        if snap.hasStartedIncoming {
                            let doneBeats = min(max((snap.timeA - plan.trackA.mixStartSec) / beatSec, 0), Double(total * 4) - 0.001)
                            let n = Int(doneBeats)
                            barsPill("\(n / 4 + 1).\(n % 4 + 1)/\(total) BARS", color: Self.deckAColor)
                        } else {
                            // Contagem regressiva no mesmo formato compasso.batida, de 4.4, 4.3, 4.2, 4.1, 3.4 … até 1.1
                            // (a última batida antes da mixagem); nunca mostra 0.
                            let leftBeats = (plan.trackA.mixStartSec - snap.timeA) / beatSec
                            // Só nos 4 últimos compassos antes da mixagem (antes aparecia a até 99 compassos, logo no início da música)
                            if leftBeats > 0, leftBeats <= 4 * 4 {
                                let r = Int(ceil(leftBeats)) - 1   // 0 = última batida
                                barsPill("MIX EM \(r / 4 + 1).\(r % 4 + 1)", color: Self.deckBColor)
                            }
                        }
                    }

                    // A contagem de compassos fica fixa no canto direito; a etiqueta do mix ocupa o espaço ao lado dela, à esquerda
                    if let pos = barPosition { barCounter(pos) }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(theme.spectrogramHeader)
        .animation(.easeInOut(duration: 0.30), value: showDual)
        .animation(.easeInOut(duration: 0.22), value: snap.phase)
    }

    /// Compassos da mixagem: o valor do plano ou, na falta dele, a duração convertida pelo BPM de A.
    private static func mixBars(_ plan: TransitionPlan) -> Int {
        if let bars = plan.mix.bars, bars > 0 { return bars }
        guard plan.trackA.bpm > 0 else { return 1 }
        return max(1, Int(((plan.trackA.mixEndSec - plan.trackA.mixStartSec) * plan.trackA.bpm / 240.0).rounded()))
    }

    private func barCounter(_ pos: (bar: Int, beat: Int)) -> some View {
        HStack(spacing: 4) {
            Text("BAR")
                .font(.system(size: 8.5, weight: .bold, design: .rounded))
                .foregroundStyle(.white.opacity(0.5))
            Text("\(pos.bar).\(pos.beat)")
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(.white)
        }
        .frame(width: 66, alignment: .trailing)
    }

    private func barsPill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
            .monospacedDigit()
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.16), in: Capsule())
    }

    // MARK: - Desenho dos canais (estático e sem estado: não depende de isolamento de ator)

    private static func drawLanes(
        ctx: inout GraphicsContext,
        size: CGSize,
        lanes: [SpectrogramLaneModel.Lane],
        cache: [String: TrackSpectralData],
        bitmaps: [String: WaveBitmaps],
        plan: TransitionPlan?,
        window: Double,
        flash: Bool
    ) {
        // Canais que estão saindo ficam por baixo dos que estão entrando
        for lane in lanes.sorted(by: { ($0.role == .exiting ? 0 : 1) < ($1.role == .exiting ? 0 : 1) }) {
            let rect = CGRect(x: 0, y: size.height * lane.y, width: size.width, height: max(0, size.height * lane.h))
            guard rect.height > 1, lane.alpha > 0.01 else { continue }
            drawLane(ctx: &ctx, rect: rect, lane: lane, data: cache[lane.id], tiles: bitmaps[lane.id]?.tiles, plan: plan, window: window, flash: flash)
            if lane.role == .bottom {
                ctx.fill(Path(CGRect(x: 0, y: rect.minY, width: size.width, height: 1)), with: .color(.white.opacity(0.18 * lane.alpha)))
            }
        }

        // Agulha fixa (estilo Rekordbox, em 35% da largura)
        let playheadX = size.width * playheadFraction
        var ph = Path()
        ph.move(to: CGPoint(x: playheadX, y: 0))
        ph.addLine(to: CGPoint(x: playheadX, y: size.height))
        ctx.stroke(ph, with: .color(playheadColor), lineWidth: 2.0)
        var tri = Path()
        tri.move(to: CGPoint(x: playheadX - 5, y: 0))
        tri.addLine(to: CGPoint(x: playheadX + 5, y: 0))
        tri.addLine(to: CGPoint(x: playheadX, y: 6))
        tri.closeSubpath()
        ctx.fill(tri, with: .color(playheadColor))
    }

    /// Primeiro índice de `array` (ordenado) com valor >= `x`.
    private static func lowerBound(_ array: [Double], _ x: Double) -> Int {
        var lo = 0, hi = array.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if array[mid] < x { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }

    private static func drawLane(
        ctx: inout GraphicsContext,
        rect: CGRect,
        lane: SpectrogramLaneModel.Lane,
        data: TrackSpectralData?,
        tiles: [CGImage]?,
        plan: TransitionPlan?,
        window: Double,
        flash: Bool
    ) {
        ctx.drawWithOpacity(lane.alpha) { layer in
            layer.clip(to: Path(rect))

            let currentTime = lane.time
            let rate = lane.rate
            let playheadX = rect.minX + rect.width * playheadFraction
            let pxPerWallSec = Double(rect.width) / window
            let midY = rect.midY
            let maxAmp = rect.height * 0.44

            var centerLine = Path()
            centerLine.move(to: CGPoint(x: rect.minX, y: midY))
            centerLine.addLine(to: CGPoint(x: rect.maxX, y: midY))
            layer.stroke(centerLine, with: .color(.white.opacity(0.08)), lineWidth: 0.75)

            guard let data, !data.columns.isEmpty else {
                // Onda ainda sendo extraída: aviso discreto em vez de canal vazio
                let text = layer.resolve(Text("Analisando forma de onda…").font(.system(size: 11, weight: .medium)).foregroundColor(.white.opacity(0.32)))
                layer.draw(text, at: CGPoint(x: rect.midX, y: midY), anchor: .center)
                return
            }

            func xForTrackTime(_ t: Double) -> CGFloat {
                playheadX + CGFloat((t - currentTime) / rate * pxPerWallSec)
            }

            let visWallLeft = Double(playheadX - rect.minX) / pxPerWallSec
            let visWallRight = Double(rect.maxX - playheadX) / pxPerWallSec
            let tMin = max(0.0, currentTime - visWallLeft * rate - 0.1)
            let tMax = min(data.duration, currentTime + visWallRight * rate + 0.1)

            // Legenda da zona, em compassos
            func tag(_ text: String, x: CGFloat, color: Color) {
                let t = layer.resolve(Text(text).font(.system(size: 9.5, weight: .heavy, design: .monospaced)).foregroundColor(color.opacity(0.9)))
                layer.draw(t, at: CGPoint(x: x, y: rect.minY + 5), anchor: .topLeading)
            }

            // 1. Zona de mixagem e de rampa de BPM planejadas
            if let plan {
                let bars = mixBars(plan)
                if plan.trackA.id == lane.id {
                    let xMix0 = xForTrackTime(plan.trackA.mixStartSec)
                    let xMix1 = xForTrackTime(plan.trackA.mixEndSec)
                    if xMix1 > rect.minX && xMix0 < rect.maxX {
                        let r = CGRect(x: max(rect.minX, xMix0), y: rect.minY, width: min(rect.maxX, xMix1) - max(rect.minX, xMix0), height: rect.height)
                        layer.fill(Path(r), with: .color(deckAColor.opacity(0.10)))
                        if r.width > 56 { tag("\(bars) BARS", x: r.minX + 6, color: deckAColor) }
                    }
                    if plan.trackA.rampStartSec < plan.trackA.mixStartSec - 0.2 && abs(plan.sync.targetRateA - 1.0) >= 0.003 {
                        let xR0 = xForTrackTime(plan.trackA.rampStartSec)
                        let xR1 = xForTrackTime(min(plan.trackA.mixStartSec, plan.trackA.rampStartSec + plan.sync.rampDurationSec))
                        if xR1 > rect.minX && xR0 < rect.maxX {
                            let color: Color = plan.sync.targetRateA > 1.0 ? Color(red: 0.72, green: 0.36, blue: 1.0) : Color(red: 1.0, green: 0.34, blue: 0.38)
                            let r = CGRect(x: max(rect.minX, xR0), y: rect.minY, width: min(rect.maxX, xR1) - max(rect.minX, xR0), height: rect.height)
                            layer.fill(Path(r), with: .color(color.opacity(0.10)))
                            let rampBars = max(1, Int(((min(plan.trackA.mixStartSec, plan.trackA.rampStartSec + plan.sync.rampDurationSec) - plan.trackA.rampStartSec) * plan.trackA.bpm / 240.0).rounded()))
                            if r.width > 70 { tag("SYNC \(rampBars) BARS", x: r.minX + 6, color: color) }
                        }
                    }
                } else if plan.trackB.id == lane.id {
                    // A zona de B tem o mesmo número de compassos da mixagem (em segundos do arquivo de B: compassos × 240 / BPM de B)
                    let bBpm = plan.trackB.bpm > 0 ? plan.trackB.bpm : max(plan.trackA.bpm, 60)
                    let xIn0 = xForTrackTime(plan.trackB.entrySec)
                    let xIn1 = xForTrackTime(plan.trackB.entrySec + Double(bars) * 240.0 / bBpm)
                    if xIn1 > rect.minX && xIn0 < rect.maxX {
                        let r = CGRect(x: max(rect.minX, xIn0), y: rect.minY, width: min(rect.maxX, xIn1) - max(rect.minX, xIn0), height: rect.height)
                        layer.fill(Path(r), with: .color(deckBColor.opacity(0.10)))
                        if r.width > 56 { tag("\(bars) BARS", x: r.minX + 6, color: deckBColor) }
                    }
                }
            }

            // 2. Colunas RGB espectrais (a onda entra em fade quando a extração termina)
            layer.drawWithOpacity(lane.waveAlpha) { waveLayer in
                let startIdx = max(0, Int(floor(tMin * data.columnsPerSecond)))
                let endIdx = min(data.columns.count - 1, Int(ceil(tMax * data.columnsPerSecond)))
                guard startIdx <= endIdx else { return }
                if let tiles, !tiles.isEmpty {
                    // Caminho rápido: só posiciona as imagens pré-desenhadas (cada uma cobre 1024 colunas ≈ 20 s)
                    let perTile = WaveBitmaps.colsPerTile
                    let pxPerColumn = CGFloat((1.0 / data.columnsPerSecond) / rate * pxPerWallSec)
                    let firstTile = max(0, startIdx / perTile)
                    let lastTile = min(tiles.count - 1, endIdx / perTile)
                    if firstTile <= lastTile {
                        for ti in firstTile...lastTile {
                            let x0 = xForTrackTime(Double(ti * perTile) / data.columnsPerSecond)
                            let r = CGRect(x: x0, y: midY - maxAmp, width: pxPerColumn * CGFloat(perTile), height: maxAmp * 2)
                            waveLayer.draw(Image(decorative: tiles[ti], scale: 1), in: r)
                        }
                    }
                    return
                }
                // Reserva (as imagens ainda estão sendo feitas): uma barra por coluna
                let colW = max(1.6, CGFloat((1.0 / data.columnsPerSecond) / rate * pxPerWallSec) + 0.4)
                for idx in startIdx...endIdx {
                    let col = data.columns[idx]
                    let x = xForTrackTime(Double(idx) / data.columnsPerSecond)
                    if x + colW < rect.minX || x > rect.maxX { continue }
                    let l = Double(col.low) / 255.0
                    let m = Double(col.mid) / 255.0
                    let h = Double(col.high) / 255.0
                    let amp = max(l, max(m * 0.92, h * 0.85))
                    let barH = max(1.5, CGFloat(amp) * maxAmp * 2.0)
                    let color = Color(red: min(1.0, l * 1.15 + m * 0.45), green: min(1.0, m * 0.95 + h * 0.55 + l * 0.18), blue: min(1.0, h * 1.20 + m * 0.15))
                    waveLayer.fill(Path(CGRect(x: x, y: midY - barH * 0.5, width: colW, height: barH)), with: .color(color.opacity(0.92)))
                }
            }

            // 3. Grade de batidas e compassos: SEMPRE a do servidor (não a do plano nem a detectada no aparelho)
            let beatColor = Color.white.opacity(0.32)
            let downbeatColor = Color.white
            var i = lowerBound(data.beats, tMin)
            while i < data.beats.count, data.beats[i] <= tMax {
                let x = xForTrackTime(data.beats[i])
                var line = Path()
                line.move(to: CGPoint(x: x, y: rect.minY))
                line.addLine(to: CGPoint(x: x, y: rect.maxY))
                layer.stroke(line, with: .color(beatColor), lineWidth: 0.9)
                i += 1
            }
            var j = lowerBound(data.downbeats, tMin)
            while j < data.downbeats.count, data.downbeats[j] <= tMax {
                let x = xForTrackTime(data.downbeats[j])
                var line = Path()
                line.move(to: CGPoint(x: x, y: rect.minY))
                line.addLine(to: CGPoint(x: x, y: rect.maxY))
                layer.stroke(line, with: .color(downbeatColor.opacity(0.92)), lineWidth: 1.8)
                layer.fill(Path(CGRect(x: x - 3, y: rect.minY, width: 6, height: 4)), with: .color(downbeatColor))
                j += 1
            }

            // 3b. Piscar neon branco atrás da agulha vermelha, em cada batida que passa por ela. É estreito e intenso:
            // o brilho todo fica colado na agulha (a vermelha continua por cima). O 1 do compasso pisca mais largo,
            // mais forte e dura um pouco mais. Cada canal usa a própria grade (A e B piscam separados) e só o deck que
            // está tocando pisca.
            if flash, lane.playing, rate > 0.05 {
                let idx = lowerBound(data.beats, currentTime + 0.0005) - 1
                if idx >= 0 {
                    let beatTime = data.beats[idx]
                    let since = (currentTime - beatTime) / rate   // segundos reais desde a batida
                    let k = lowerBound(data.downbeats, beatTime - 0.03)
                    let isDown = k < data.downbeats.count && abs(data.downbeats[k] - beatTime) < 0.03
                    let tau = isDown ? 0.13 : 0.07
                    if since >= 0, since < tau * 6 {
                        let f = exp(-since / tau)
                        // Camadas de brilho (de fora para dentro) + núcleo branco
                        let halos: [(width: CGFloat, alpha: Double)] = isDown
                            ? [(26, 0.14), (17, 0.28), (10, 0.55)]
                            : [(13, 0.12), (8, 0.26), (5, 0.5)]
                        var column = Path()
                        column.move(to: CGPoint(x: playheadX, y: rect.minY))
                        column.addLine(to: CGPoint(x: playheadX, y: rect.maxY))
                        for halo in halos {
                            layer.stroke(column, with: .color(.white.opacity(halo.alpha * f)),
                                         style: StrokeStyle(lineWidth: halo.width, lineCap: .round))
                        }
                        layer.stroke(column, with: .color(.white.opacity(min(1, f * 1.1))),
                                     style: StrokeStyle(lineWidth: isDown ? 4.5 : 3.0, lineCap: .round))
                    }
                }
            }

            // 4. Marcadores de ponto de mixagem (saída de A / entrada de B)
            if let plan {
                let cue: (time: Double, color: Color)? =
                    plan.trackA.id == lane.id ? (plan.trackA.mixStartSec, deckAColor)
                    : (plan.trackB.id == lane.id ? (plan.trackB.entrySec, deckBColor) : nil)
                if let cue {
                    let x = xForTrackTime(cue.time)
                    if x >= rect.minX - 4 && x <= rect.maxX + 4 {
                        var line = Path()
                        line.move(to: CGPoint(x: x, y: rect.minY))
                        line.addLine(to: CGPoint(x: x, y: rect.maxY))
                        layer.stroke(line, with: .color(cue.color), lineWidth: 2.0)
                    }
                }
            }
        }
    }

    // MARK: - Barra de visão geral (base)

    private static func drawOverview(
        ctx: inout GraphicsContext,
        size: CGSize,
        current: TrackSpectralData?,
        currentImage: CGImage?,
        previous: TrackSpectralData?,
        previousImage: CGImage?,
        blend: Double,
        currentTime: Double,
        duration: Double,
        plan: TransitionPlan?
    ) {
        let safeDur = max(duration, 1.0)
        if let plan, plan.trackA.mixStartSec > 2 {
            let x0 = CGFloat(min(max(plan.trackA.mixStartSec / safeDur, 0), 1)) * size.width
            let x1 = CGFloat(min(max(plan.trackA.mixEndSec / safeDur, 0), 1)) * size.width
            ctx.fill(Path(CGRect(x: x0, y: 0, width: max(2, x1 - x0), height: size.height)), with: .color(deckAColor.opacity(0.22)))
        }
        func bars(_ data: TrackSpectralData, opacity: Double) {
            guard !data.columns.isEmpty, opacity > 0.01 else { return }
            let bins = max(60, Int(size.width / 2.0))
            let colsPerBin = max(1, data.columns.count / bins)
            let binW = size.width / CGFloat(bins)
            for b in 0..<bins {
                let s = b * colsPerBin
                let e = min(data.columns.count, s + colsPerBin)
                if s >= e { break }
                var maxL: UInt8 = 0, maxM: UInt8 = 0, maxH: UInt8 = 0
                for k in s..<e {
                    let c = data.columns[k]
                    if c.low > maxL { maxL = c.low }
                    if c.mid > maxM { maxM = c.mid }
                    if c.high > maxH { maxH = c.high }
                }
                let l = Double(maxL) / 255.0, m = Double(maxM) / 255.0, h = Double(maxH) / 255.0
                let barH = max(2, CGFloat(max(l, max(m, h))) * (size.height - 4))
                let color = Color(red: min(1, l * 1.1 + m * 0.4), green: min(1, m * 0.9 + h * 0.5), blue: min(1, h * 1.15))
                ctx.fill(
                    Path(CGRect(x: CGFloat(b) * binW, y: size.height - barH - 2, width: max(1.2, binW - 0.5), height: barH)),
                    with: .color(color.opacity(0.85 * opacity))
                )
            }
        }
        func image(_ img: CGImage, opacity: Double) {
            guard opacity > 0.01 else { return }
            ctx.drawLayer { layer in
                layer.opacity = opacity
                layer.draw(Image(decorative: img, scale: 1), in: CGRect(x: 0, y: 0, width: size.width, height: size.height))
            }
        }
        if let previousImage { image(previousImage, opacity: 1 - blend) } else if let previous { bars(previous, opacity: 1 - blend) }
        if let currentImage { image(currentImage, opacity: blend) } else if let current { bars(current, opacity: blend) }

        let curX = CGFloat(min(max(currentTime / safeDur, 0), 1)) * size.width
        var p = Path()
        p.move(to: CGPoint(x: curX, y: 0))
        p.addLine(to: CGPoint(x: curX, y: size.height))
        ctx.stroke(p, with: .color(.white), lineWidth: 1.8)
    }

    // MARK: - Extração & Cache por songId

    private func ensureExtracted(songId: String?) async {
        guard let songId, spectralCache[songId] == nil else { return }
        guard let url = player.localFileURL(for: songId) else { return }
        let bpmHint = analysisStore.metadata(for: songId)?.effectiveBPM ?? 124.0
        guard var extracted = await SpectralWaveformExtractor.shared.loadOrExtract(
            songId: songId,
            fileURL: url,
            bpmHint: bpmHint
        ) else { return }

        // A grade vem do servidor (a mesma que decide e executa a mixagem). A detectada no aparelho só serve de reserva offline.
        if let grid = await TrackGridCache.shared.grid(for: songId, client: player.mixClient) {
            extracted = TrackSpectralData(
                songId: extracted.songId,
                duration: extracted.duration,
                columnsPerSecond: extracted.columnsPerSecond,
                columns: extracted.columns,
                beats: grid.beats,
                downbeats: grid.downbeats
            )
            serverGridIds.insert(songId)
        }

        // Limita o cache local a 8 faixas, sem nunca descartar as que estão tocando ou prestes a tocar
        if spectralCache.count >= 8 {
            let snap = player.liveDeckSnapshot()
            let keep = Set([snap.songIdA, snap.songIdB, player.currentSong?.id, player.nextSongInQueue?.id].compactMap { $0 })
            if let victim = spectralCache.keys.first(where: { !keep.contains($0) }) {
                spectralCache.removeValue(forKey: victim)
                waveBitmaps.removeValue(forKey: victim)
            }
        }
        spectralCache[songId] = extracted
        // Desenha a onda e a visão geral uma vez, fora da thread principal; até ficarem prontas vale o desenho por coluna
        let snapshot = extracted
        if let built = await Task.detached(priority: .utility, operation: { WaveBitmaps.build(from: snapshot) }).value {
            waveBitmaps[songId] = built
        }
    }
}
