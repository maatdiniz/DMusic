import SwiftUI
import AVFoundation
import UIKit
import Observation
import Darwin

// MARK: - Medições do processo

/// Leituras baratas do próprio processo (CPU e memória), para o modo nerd.
nonisolated enum ProcessStats {
    /// Uso de CPU do app em % (soma das threads; pode passar de 100 em vários núcleos).
    static func cpuPercent() -> Double {
        var threads: thread_act_array_t?
        var count = mach_msg_type_number_t(0)
        guard task_threads(mach_task_self_, &threads, &count) == KERN_SUCCESS, let threads else { return 0 }
        var total = 0.0
        for i in 0..<Int(count) {
            var info = thread_basic_info()
            var infoCount = mach_msg_type_number_t(THREAD_INFO_MAX)
            let kr = withUnsafeMutablePointer(to: &info) { ptr in
                ptr.withMemoryRebound(to: integer_t.self, capacity: Int(THREAD_INFO_MAX)) {
                    thread_info(threads[i], thread_flavor_t(THREAD_BASIC_INFO), $0, &infoCount)
                }
            }
            if kr == KERN_SUCCESS, info.flags & TH_FLAGS_IDLE == 0 {
                total += Double(info.cpu_usage) / Double(TH_USAGE_SCALE) * 100.0
            }
        }
        vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: threads)), vm_size_t(Int(count) * MemoryLayout<thread_t>.stride))
        return total
    }

    /// Memória física do app em MB (a mesma que o Xcode mostra).
    static func memoryMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return kr == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576.0 : 0
    }
}

/// Conta quadros por segundo pelo ritmo do display link (cai quando a thread principal engasga).
@MainActor
final class FPSMeter: NSObject {
    private var link: CADisplayLink?
    private var frames = 0
    private var last = CACurrentMediaTime()
    var onFPS: ((Double) -> Void)?

    func start() {
        guard link == nil else { return }
        last = CACurrentMediaTime()
        frames = 0
        let l = CADisplayLink(target: self, selector: #selector(tick))
        l.add(to: .main, forMode: .common)
        link = l
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func tick() {
        frames += 1
        let now = CACurrentMediaTime()
        if now - last >= 1.0 {
            onFPS?(Double(frames) / (now - last))
            frames = 0
            last = now
        }
    }
}

// MARK: - Modelo (amostragem a 2 Hz, só enquanto o modo nerd está ligado)

@Observable
@MainActor
final class NerdStatsModel {
    /// Uma só instância: o histórico dos gráficos sobrevive à troca entre capa e espectrograma.
    static let shared = NerdStatsModel()
    static let historyLength = 90

    private(set) var cpu: [Double] = []
    private(set) var fps: [Double] = []
    /// Memória física do app (MB) ao longo do tempo.
    private(set) var memory: [Double] = []
    private(set) var memoryMB: Double = 0
    private(set) var thermal: String = "—"
    private(set) var lowPower = false
    private(set) var battery: String = "—"
    private(set) var routeName: String = "—"
    private(set) var routeType: String = "—"
    private(set) var sessionSampleRate: Double = 0
    private(set) var ioBufferMs: Double = 0
    private(set) var outputLatencyMs: Double = 0
    private(set) var category: String = "—"
    private(set) var serverRTTms: Double?
    private(set) var gridSource: String = "—"

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let meter = FPSMeter()
    @ObservationIgnored private var lastRTT = Date.distantPast

    func start(player: AudioPlayerManager) {
        guard task == nil else { return }
        UIDevice.current.isBatteryMonitoringEnabled = true
        meter.onFPS = { [weak self] value in
            guard let self else { return }
            self.push(&self.fps, value)
        }
        meter.start()
        task = Task { [weak self] in
            while !Task.isCancelled {
                await self?.sample(player: player)
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    /// `clear`: apaga o histórico dos gráficos (ao desligar o modo nerd). Ao sair da tela ele é mantido.
    func stop(clear: Bool) {
        task?.cancel()
        task = nil
        meter.stop()
        UIDevice.current.isBatteryMonitoringEnabled = false
        if clear {
            cpu = []; fps = []; memory = []
        }
    }

    private func push(_ array: inout [Double], _ value: Double) {
        array.append(value)
        if array.count > Self.historyLength { array.removeFirst(array.count - Self.historyLength) }
    }

    private func sample(player: AudioPlayerManager) async {
        push(&cpu, ProcessStats.cpuPercent())
        memoryMB = ProcessStats.memoryMB()

        let snap = player.liveDeckSnapshot()
        push(&memory, memoryMB)

        switch ProcessInfo.processInfo.thermalState {
        case .nominal: thermal = "normal"
        case .fair: thermal = "morno"
        case .serious: thermal = "quente"
        case .critical: thermal = "crítico"
        @unknown default: thermal = "?"
        }
        lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        let dev = UIDevice.current
        let level = dev.batteryLevel >= 0 ? "\(Int(dev.batteryLevel * 100))%" : "?"
        let state: String
        switch dev.batteryState {
        case .charging: state = "carregando"
        case .full: state = "cheia"
        case .unplugged: state = "na bateria"
        default: state = "?"
        }
        battery = "\(level) • \(state)"

        let session = AVAudioSession.sharedInstance()
        if let out = session.currentRoute.outputs.first {
            routeName = out.portName
            routeType = Self.portLabel(out.portType)
        }
        sessionSampleRate = session.sampleRate
        ioBufferMs = session.ioBufferDuration * 1000
        category = session.categoryOptions.contains(.mixWithOthers) ? "playback + mixWithOthers" : "playback"

        let latency = await Task.detached(priority: .utility) { OutputLatency.read() }.value
        outputLatencyMs = latency.seconds * 1000

        if let id = snap.songIdA {
            let cached = await TrackGridCache.shared.hasGrid(for: id)
            gridSource = cached ? "servidor" : "local (reserva)"
        }

        // Latência até o servidor de mixagem, medida a cada 10 s
        if Date().timeIntervalSince(lastRTT) > 10, let client = player.mixClient {
            lastRTT = Date()
            let t0 = Date()
            if (try? await client.health()) != nil {
                serverRTTms = Date().timeIntervalSince(t0) * 1000
            } else {
                serverRTTms = nil
            }
        }
    }

    private static func portLabel(_ type: AVAudioSession.Port) -> String {
        switch type {
        case .bluetoothA2DP: return "Bluetooth A2DP"
        case .bluetoothLE: return "Bluetooth LE"
        case .bluetoothHFP: return "Bluetooth HFP"
        case .airPlay: return "AirPlay"
        case .builtInSpeaker: return "alto-falante"
        case .headphones: return "fones (cabo)"
        case .usbAudio: return "USB"
        case .carAudio: return "carro"
        case .builtInReceiver: return "receptor"
        default: return type.rawValue
        }
    }
}

// MARK: - Sobreposição

/// Posição do painel nerd na tela. A tela de reprodução a usa para não minimizar quando o toque começa dentro dele.
struct NerdStatsFrameKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}

/// Painel de depuração estilo "estatísticas para nerds" do YouTube: um véu escuro de 50% por cima da capa ou do
/// espectrograma (que continuam funcionando por trás), com gráficos ao vivo e números do motor, do áudio e do sistema.
struct NerdStatsOverlay: View {
    /// Altura fixa do véu: cobre o maior espectrograma (440 pt) e a capa, para não mudar ao trocar de visualização.
    static let fixedHeight: CGFloat = 440
    /// Informações do topo do véu (cobrindo também o cabeçalho do espectrograma, com o BPM da faixa A) até onde acaba a
    /// visualização do espectrograma, incluindo a barra de visão geral.
    private static let dataTopInset: CGFloat = 0
    private static let dataBottomInset: CGFloat = 0

    @Environment(AudioPlayerManager.self) private var player
    private let network = NetworkMonitor.shared
    private let model = NerdStatsModel.shared

    private let green = Color(red: 0.30, green: 0.95, blue: 0.55)
    private let blue = Color(red: 0.40, green: 0.75, blue: 1.0)
    private let amber = Color(red: 1.0, green: 0.74, blue: 0.25)

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.65)
            ScrollView(showsIndicators: false) {
                // Os números do motor mudam 2x por segundo
                TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                    content
                }
                // O véu vai de canto a canto; as informações ocupam só a largura da capa (recuo de 20 pt de cada lado)
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
            }
            .padding(.top, Self.dataTopInset)
            .padding(.bottom, Self.dataBottomInset)
        }
        .background(GeometryReader { geo in
            Color.clear.preference(key: NerdStatsFrameKey.self, value: geo.frame(in: .global))
        })
    }

    @ViewBuilder
    private var content: some View {
        let snap = player.liveDeckSnapshot()
        let song = player.currentSong
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("MODO NERD").font(.system(size: 10, weight: .heavy, design: .monospaced)).foregroundStyle(green)
                Spacer()
                Text(player.isPlaying ? "tocando" : "pausado")
                    .font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(.white.opacity(0.6))
            }

            // Gráficos ao vivo (últimos ~45 s)
            HStack(spacing: 8) {
                graph("CPU", model.cpu, unit: "%", color: green, minTop: 20)
                graph("FPS", model.fps, unit: "", color: blue, minTop: 60)
                graph("RAM", model.memory, unit: "MB", color: amber, minTop: 0, ranged: true)
            }
            .frame(height: 62)

            VStack(alignment: .leading, spacing: 1) {
                section("FAIXA")
                row("título", song?.title ?? "—")
                row("id", (song?.id).map { String($0.prefix(14)) } ?? "—")
                row("arquivo", song?.qualityText ?? "—")
                row("posição", "\(formatTime(player.currentTime)) / \(formatTime(player.duration))")
                row("bpm / tom", bpmKey(snap))
                row("grade", model.gridSource)

                section("MOTOR")
                row("modo", player.shouldUseAutomix ? "Dual-Deck (Automix)" : "Gapless")
                row("fase", snap.phase.rawValue + (snap.isPLLCorrecting ? " • PLL corrigindo" : ""))
                row("taxa A / B", String(format: "%.4f× / %.4f×", snap.rateA, snap.rateB))
                row("erro de fase", String(format: "%+.1f ms", snap.phaseErrorMs))
                if let plan = snap.plan {
                    row("plano", "\(plan.mix.bars ?? 0) comp • \(plan.mix.volumeCurve ?? "—")")
                    row("eq / filtro", "\(plan.mix.eqStyle ?? "—") • \(plan.mix.filterStyle ?? "—")")
                }
                row("fila", "\(player.currentIndex + 1)/\(player.queue.count)" + (player.shuffle ? " • aleatório" : ""))

                section("ÁUDIO")
                row("saída", "\(model.routeName) (\(model.routeType))")
                row("latência saída", String(format: "%.0f ms (compensada)", model.outputLatencyMs))
                row("buffer / taxa", String(format: "%.1f ms • %.0f Hz", model.ioBufferMs, model.sessionSampleRate))
                row("sessão", model.category)

                section("SISTEMA")
                row("cpu", String(format: "%.1f%%", model.cpu.last ?? 0))
                row("memória", String(format: "%.0f MB", model.memoryMB))
                row("quadros", String(format: "%.0f fps", model.fps.last ?? 0))
                row("térmico", model.thermal + (model.lowPower ? " • modo econômico" : ""))
                row("bateria", model.battery)
                row("rede", network.isOnline ? (network.isExpensive ? "celular/hotspot" : "wi-fi") : "offline")
                row("servidor mix", model.serverRTTms.map { String(format: "%.0f ms", $0) } ?? "sem resposta")
            }
        }
    }

    private func bpmKey(_ snap: AutomixAudioEngine.LiveDeckSnapshot) -> String {
        guard let id = snap.songIdA, let meta = player.analysisStore?.metadata(for: id) else { return "—" }
        return "\(meta.formattedBPM) • \(meta.camelot)"
    }

    private func section(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 9, weight: .heavy, design: .monospaced))
            .foregroundStyle(blue.opacity(0.9))
            .padding(.top, 5)
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(label)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.white.opacity(0.55))
                .frame(width: 92, alignment: .leading)
            Text(value)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(.white.opacity(0.95))
                .lineLimit(2)
            Spacer(minLength: 0)
        }
    }

    /// Gráfico de linha no estilo do YouTube: valor atual em cima, linha com preenchimento suave embaixo.
    private func graph(_ title: String, _ values: [Double], unit: String, color: Color, minTop: Double, centered: Bool = false, ranged: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 3) {
                Text(title).font(.system(size: 8.5, weight: .heavy, design: .monospaced)).foregroundStyle(color)
                Spacer(minLength: 0)
                Text(values.last.map { String(format: centered ? "%+.0f%@" : "%.0f%@", $0, unit) } ?? "—")
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced)).foregroundStyle(.white.opacity(0.85))
            }
            Canvas { ctx, size in
                guard values.count > 1 else { return }
                let peak = max(minTop, values.map { abs($0) }.max() ?? minTop)
                var lo = centered ? -peak : 0
                var hi = peak
                if ranged {
                    // Escala pela variação real (a memória fica numa faixa estreita e, de 0 a pico, a linha pareceria reta)
                    let minV = values.min() ?? 0, maxV = values.max() ?? 1
                    let pad = max(4, (maxV - minV) * 0.2)
                    lo = max(0, minV - pad)
                    hi = maxV + pad
                }
                func pt(_ i: Int) -> CGPoint {
                    let x = size.width * CGFloat(i) / CGFloat(NerdStatsModel.historyLength - 1)
                        + size.width * CGFloat(NerdStatsModel.historyLength - values.count) / CGFloat(NerdStatsModel.historyLength - 1)
                    let v = (values[i] - lo) / max(hi - lo, 0.001)
                    return CGPoint(x: x, y: size.height * (1 - CGFloat(min(max(v, 0), 1))))
                }
                if centered {
                    var zero = Path()
                    zero.move(to: CGPoint(x: 0, y: size.height / 2)); zero.addLine(to: CGPoint(x: size.width, y: size.height / 2))
                    ctx.stroke(zero, with: .color(.white.opacity(0.18)), lineWidth: 0.5)
                }
                var line = Path()
                line.move(to: pt(0))
                for i in 1..<values.count { line.addLine(to: pt(i)) }
                var fill = line
                fill.addLine(to: CGPoint(x: pt(values.count - 1).x, y: size.height))
                fill.addLine(to: CGPoint(x: pt(0).x, y: size.height))
                fill.closeSubpath()
                ctx.fill(fill, with: .color(color.opacity(0.16)))
                ctx.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 1.4, lineJoin: .round))
            }
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 3))
        }
        .frame(maxWidth: .infinity)
    }
}
