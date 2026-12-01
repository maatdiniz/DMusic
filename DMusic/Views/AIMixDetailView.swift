import SwiftUI

/// A playlist de um mix de IA, por dentro: pedido, o que o modelo entendeu, todas as faixas (com BPM, tom e energia),
/// avaliações de gostei e não gostei, histórico do que já tocou e edição (remover, reordenar, renomear, gerar de novo). Dá para começar de
/// qualquer faixa.
struct AIMixDetailView: View {
    let mixId: String
    let library: GenreLibrary
    @Environment(AuthViewModel.self) private var auth
    @Environment(AudioPlayerManager.self) private var player
    @Environment(TrackAnalysisStore.self) private var analysisStore
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var automix = false
    @State private var showOptions = false
    @State private var renaming = false
    @State private var newTitle = ""
    @State private var confirmDelete = false
    @State private var working = false
    @State private var notice: String?
    @State private var editMode: EditMode = .inactive
    private let store = AIMixStore.shared

    var body: some View {
        Group {
            if let entry = store.entry(mixId) {
                content(entry)
            } else {
                Color.clear.onAppear { dismiss() }
            }
        }
        .themedNavigationSurface(theme)
        .flatNavigationBar(store.entry(mixId)?.title ?? "IA Mix") {
            FlatTopBarButton(systemImage: "ellipsis", accessibility: "Mais opções") { showOptions = true }
        }
        .playerBottomSpace()
        .environment(\.editMode, $editMode)
        .confirmationDialog("IA Mix", isPresented: $showOptions, titleVisibility: .hidden) {
            Button("Renomear") { newTitle = store.entry(mixId)?.title ?? ""; renaming = true }
            Button("Gerar de novo") { regenerate() }
            Button(editMode == .active ? "Concluir edição" : "Reordenar faixas") {
                withAnimation { editMode = editMode == .active ? .inactive : .active }
            }
            Button("Limpar histórico de reprodução") { store.clearHistory(mixId: mixId) }
            Button("Limpar avaliações") { store.clearRatings(mixId: mixId) }
            Button("Excluir mix", role: .destructive) { confirmDelete = true }
            Button("Cancelar", role: .cancel) {}
        }
        .alert("Renomear mix", isPresented: $renaming) {
            TextField("Título", text: $newTitle)
            Button("Salvar") { store.rename(mixId, to: newTitle) }
            Button("Cancelar", role: .cancel) {}
        }
        .alert("Excluir este mix?", isPresented: $confirmDelete) {
            Button("Excluir", role: .destructive) { store.delete(mixId); dismiss() }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("A playlist e o histórico de notas dela serão apagados.") }
        .alert("Aviso", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(notice ?? "") }
        .overlay { if working { ProgressView().controlSize(.large) } }
    }

    // MARK: Conteúdo

    private func content(_ entry: AIMixEntry) -> some View {
        let playedIds = Set(entry.played)
        let nowId = player.currentSong?.id
        return List {
            Section {
                header(entry)
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 10, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            Section {
                if entry.songs.isEmpty {
                    Text("Nenhuma faixa. Use “Gerar de novo” no menu ⋯.")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .listRowBackground(Color.clear)
                }
                ForEach(Array(entry.songs.enumerated()), id: \.element.id) { offset, song in
                    songRow(entry, song, number: offset + 1, played: playedIds.contains(song.id), isNow: song.id == nowId)
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 8))
                        .listRowBackground(Color.clear)
                        .listRowSeparatorTint(theme.divider)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                store.removeSong(mixId: mixId, songId: song.id)
                            } label: { Label("Remover", systemImage: "minus.circle") }
                        }
                }
                .onMove { store.moveSongs(mixId: mixId, from: $0, to: $1) }
            } header: {
                Label("\(entry.songs.count) FAIXAS  ·  TOQUE PARA COMEÇAR DAQUI", systemImage: "list.number")
                    .font(.caption2.weight(.bold)).tracking(0.8)
                    .foregroundStyle(Color.appBlue.opacity(0.9))
                    .textCase(nil)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private func header(_ entry: AIMixEntry) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            AIMixFactRow(icon: "text.quote") {
                Text(entry.prompt).font(.subheadline.italic()).foregroundStyle(.secondary)
            }
            if !entry.summary.isEmpty {
                AIMixFactRow(icon: "sparkles") { Text(entry.summary).font(.footnote) }
            }
            AIMixFactRow(icon: "guitars") { AIMixFamilyChips(families: entry.families) }
            AIMixFactRow(icon: "bolt.fill", tint: Color(red: 1.0, green: 0.78, blue: 0.20)) {
                Text(aiMixEnergyText(min: entry.minEnergy, max: entry.maxEnergy)).font(.footnote.weight(.semibold))
            }
            AIMixFactRow(icon: "hand.thumbsup") {
                AIMixCounts(liked: entry.likedCount, disliked: entry.dislikedCount, played: Set(entry.played).count)
            }
            Picker("Modo", selection: $automix) {
                Text("Ordem da lista").tag(false)
                Text("Automix").tag(true)
            }
            .pickerStyle(.segmented)
            HStack(spacing: 10) {
                Button {
                    player.playAIMix(entry, automix: automix)
                } label: {
                    Label("Tocar do início", systemImage: "play.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity).padding(.vertical, 11)
                        .aiMixPrimaryButton()
                }
                .buttonStyle(.plain)
                .disabled(entry.songs.isEmpty)
                Button {
                    // Começa de uma faixa aleatória (Automix reordena a partir dela)
                    player.playAIMix(entry, startingAt: entry.songs.randomElement()?.id, automix: automix)
                } label: {
                    Label("Aleatório", systemImage: "dice")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity).padding(.vertical, 11)
                        .themedCapsuleControl(theme)
                }
                .buttonStyle(.plain)
                .disabled(entry.songs.isEmpty)
            }
        }
        .padding(14)
        .background(theme.isOLED ? Color.black : Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(theme.isOLED ? Color.white.opacity(0.2) : Color.clear, lineWidth: 0.75))
    }

    private func songRow(_ entry: AIMixEntry, _ song: Song, number: Int, played: Bool, isNow: Bool) -> some View {
        let rating = entry.ratings[song.id] ?? 0
        return HStack(spacing: 4) {
            Button {
                player.playAIMix(entry, startingAt: song.id, automix: automix)
            } label: {
                HStack(spacing: 10) {
                    Text("\(number)")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        .frame(width: 24)
                    CoverArtView(coverArt: song.coverArt, size: 100, cornerRadius: 6)
                        .frame(width: 40, height: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Text(song.title).font(.subheadline.weight(.medium))
                                .foregroundStyle(isNow ? Color.accentColor : (rating < 0 ? Color.white.opacity(0.4) : .primary))
                                .strikethrough(rating < 0)
                                .lineLimit(1)
                            if played { Circle().fill(Color.accentColor.opacity(0.8)).frame(width: 5, height: 5) }
                        }
                        HStack(spacing: 6) {
                            Text(ArtistParser.displayString(for: song)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                    if let mix = analysisStore.metadata(for: song.id) {
                        VStack(alignment: .trailing, spacing: 2) {
                            HStack(spacing: 4) {
                                QualityBadge(text: mix.formattedBPM)
                                CamelotBadge(camelot: mix.camelot)
                            }
                            if let e = mix.energy {
                                Text("energia \(Int((e * 100).rounded()))").font(.system(size: 9.5, weight: .medium)).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            AIMixRatingButtons(mixId: entry.id, songId: song.id, size: 32)
        }
        .contextMenu {
            Button { player.playAIMix(entry, startingAt: song.id, automix: automix) } label: { Label("Tocar daqui", systemImage: "play.fill") }
            Button { player.playNext(song) } label: { Label("Tocar a seguir", systemImage: "text.insert") }
            Button { player.addToQueue(song) } label: { Label("Adicionar à fila", systemImage: "text.append") }
            Button(role: .destructive) { store.removeSong(mixId: mixId, songId: song.id) } label: { Label("Remover do mix", systemImage: "minus.circle") }
        }
    }

    // MARK: Gerar de novo

    /// Refaz a playlist com o mesmo pedido: mantém as faixas curtidas, tira as não curtidas e as já removidas, e completa com faixas novas.
    private func regenerate() {
        guard let entry = store.entry(mixId), let client = auth.client, !working else { return }
        working = true
        Task {
            defer { working = false }
            let plan = AIMixPlan(title: entry.title, summary: entry.summary, families: entry.families,
                                 minEnergy: entry.minEnergy, maxEnergy: entry.maxEnergy)
            let liked = entry.songs.filter { (entry.ratings[$0.id] ?? 0) > 0 }
            let disliked = Set(entry.ratings.filter { $0.value < 0 }.keys)
            let current = Set(entry.songs.map(\.id))
            // Evita repetir exatamente a lista anterior: as faixas atuais não curtidas saem para dar lugar a novas
            let result = await library.buildAIPlaylist(plan, excluding: disliked.union(current.subtracting(liked.map(\.id))),
                                                       keeping: liked, client: client, player: player)
            if result.songs.count >= 10 {
                store.replaceSongs(mixId: mixId, with: result.songs)
                notice = result.note
            } else {
                notice = "Não há faixas novas suficientes para este pedido; a playlist foi mantida."
            }
        }
    }
}
