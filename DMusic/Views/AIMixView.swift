import SwiftUI

/// Tela "Mix por IA": o Apple Intelligence (no aparelho) traduz um pedido em texto livre em gêneros e faixa de energia,
/// e o app monta o mix com o que já tem. O planejador só é criado e aquecido quando esta tela abre e é solto ao sair.
struct AIMixView: View {
    let library: GenreLibrary
    @Environment(AuthViewModel.self) private var auth
    @Environment(AudioPlayerManager.self) private var player
    @Environment(\.appTheme) private var theme
    @State private var planner = AIMixPlanner()
    @State private var text = ""
    @State private var plan: AIMixPlan?
    @State private var starting = false
    @State private var notice: String?
    @State private var lastPrompt = ""
    @State private var openedMixId: String?
    @State private var pendingDelete: AIMixEntry?
    @FocusState private var focused: Bool
    private let store = AIMixStore.shared

    private let examples = [
        "Animado pra treinar, sem pop",
        "Funk pra animar a festa",
        "Algo calmo pra relaxar à noite",
        "House pra dirigir de madrugada"
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                switch planner.state {
                case .checking:
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 24)
                case .unavailable(let message):
                    unavailableCard(message)
                case .ready, .thinking, .failed:
                    requestCard
                    if case .failed(let message) = planner.state {
                        Text(message).font(.footnote).foregroundStyle(Color(red: 1.0, green: 0.58, blue: 0.18))
                    }
                    if let plan { planCard(plan) }
                }
                if !store.entries.isEmpty { historySection }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .scrollDismissesKeyboard(.interactively)
        .themedNavigationSurface(theme)
        .flatNavigationBar("IA Mix beta")
        .playerBottomSpace()
        .task { planner.prepare() }
        .onDisappear { planner.release() }
        .navigationDestination(item: $openedMixId) { AIMixDetailView(mixId: $0, library: library) }
        .alert("Excluir este mix?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })) {
            Button("Excluir", role: .destructive) { if let e = pendingDelete { store.delete(e.id) }; pendingDelete = nil }
            Button("Cancelar", role: .cancel) { pendingDelete = nil }
        } message: { Text("“\(pendingDelete?.title ?? "")” e as notas dele serão apagados.") }
        .alert("Pool ajustado", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(notice ?? "") }
    }

    private var header: some View {
        HStack(spacing: 12) {
            DMusicMark(color: .appBlue)
                .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text("IA Mix").font(.title3.bold())
                    Text("BETA")
                        .font(.system(size: 9.5, weight: .heavy, design: .rounded)).tracking(0.6)
                        .foregroundStyle(Color.appBlue)
                        .padding(.vertical, 2).padding(.horizontal, 6)
                        .background(Color.appBlue.opacity(0.16), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.appBlue.opacity(0.45), lineWidth: 0.75))
                }
                Text("Descreva o mix. Interpretado no aparelho pelo Apple Intelligence.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func unavailableCard(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.triangle")
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.isOLED ? Color.black : Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var requestCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("Ex.: algo animado pra treinar, sem pop", text: $text, axis: .vertical)
                .lineLimit(2...4)
                .focused($focused)
                .padding(12)
                .background(theme.isOLED ? Color.black : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(theme.isOLED ? Color.white.opacity(0.2) : Color.clear, lineWidth: 0.75))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(examples, id: \.self) { example in
                        Button { text = example } label: {
                            Text(example).font(.caption.weight(.medium)).padding(.vertical, 6).padding(.horizontal, 10)
                                .themedCapsuleControl(theme)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Button {
                focused = false
                planner.clearFailure()
                lastPrompt = text.trimmingCharacters(in: .whitespacesAndNewlines)
                Task { plan = await planner.interpret(text, tasteHint: store.tasteHint()) }
            } label: {
                HStack(spacing: 8) {
                    if planner.state == .thinking { ProgressView().controlSize(.small) }
                    Image(systemName: "sparkles")
                    Text(planner.state == .thinking ? "Interpretando…" : "Interpretar pedido")
                }
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .aiMixPrimaryButton()
            }
            .buttonStyle(.plain)
            .disabled(planner.state == .thinking || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private func planCard(_ plan: AIMixPlan) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(plan.title).font(.headline)
            if !plan.summary.isEmpty {
                Text(plan.summary).font(.subheadline).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 8) {
                AIMixFactRow(icon: "guitars") { AIMixFamilyChips(families: plan.families) }
                AIMixFactRow(icon: "bolt.fill", tint: Color(red: 1.0, green: 0.78, blue: 0.20)) {
                    Text(aiMixEnergyText(min: plan.minEnergy, max: plan.maxEnergy)).font(.footnote.weight(.semibold))
                }
            }
            Button {
                buildPlaylist(plan)
            } label: {
                HStack(spacing: 8) {
                    if starting { ProgressView().controlSize(.small) }
                    Label(starting ? "Montando…" : "Montar playlist", systemImage: "music.note.list")
                }
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .aiMixPrimaryButton()
            }
            .buttonStyle(.plain)
            .disabled(starting)
            Text("A playlist fica salva abaixo: dá para ver as faixas, escolher por onde começar e avaliar com gostei e não gostei.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(14)
        .background(theme.isOLED ? Color.black : Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(theme.isOLED ? Color.white.opacity(0.2) : Color.clear, lineWidth: 0.75))
    }

    /// Monta a playlist do pedido, salva no histórico e abre por dentro (sem tocar).
    private func buildPlaylist(_ plan: AIMixPlan) {
        guard let client = auth.client, !starting else { return }
        Task {
            starting = true
            defer { starting = false }
            // Faixas que o usuário já marcou como "não gostei" em mixes anteriores não voltam
            let disliked = Set(store.entries.flatMap { $0.ratings.filter { $0.value < 0 }.keys })
            let result = await library.buildAIPlaylist(plan, excluding: disliked, client: client, player: player)
            guard !result.songs.isEmpty else { notice = result.note ?? "Nenhuma música encontrada para esse pedido."; return }
            let entry = store.add(plan: plan, prompt: lastPrompt.isEmpty ? plan.title : lastPrompt, songs: result.songs)
            self.plan = nil
            text = ""
            notice = result.note
            openedMixId = entry.id
        }
    }

    // MARK: Histórico de pedidos

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("SEUS MIXES (\(store.entries.count))", systemImage: "clock.arrow.circlepath")
                .font(.caption2.weight(.bold)).tracking(0.8)
                .foregroundStyle(Color.appBlue.opacity(0.9))
            ForEach(store.entries) { entry in
                HStack(spacing: 8) {
                    Button { openedMixId = entry.id } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text("“\(entry.prompt)”").font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            HStack(spacing: 10) {
                                Text("\(entry.songs.count) faixas").font(.caption2).foregroundStyle(.tertiary)
                                AIMixCounts(liked: entry.likedCount, disliked: entry.dislikedCount)
                                Text(entry.createdAt.formatted(date: .abbreviated, time: .omitted))
                                    .font(.caption2).foregroundStyle(.tertiary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Button { pendingDelete = entry } label: {
                        Image(systemName: "trash").font(.system(size: 14)).foregroundStyle(Color(red: 1.0, green: 0.36, blue: 0.38))
                            .frame(width: 34, height: 34).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Excluir mix")
                }
                .padding(12)
                .background(theme.isOLED ? Color.black : Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(theme.isOLED ? Color.white.opacity(0.2) : Color.clear, lineWidth: 0.75))
            }
        }
        .padding(.top, 6)
    }
}
