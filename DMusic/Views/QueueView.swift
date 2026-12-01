import SwiftUI

struct QueueView: View {
    @Environment(AudioPlayerManager.self) private var player
    @Environment(TrackAnalysisStore.self) private var analysisStore
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var djMenu: ActionMenuRequest?
    @AppStorage("nerd_mode") private var nerdMode = false
    @State private var showAutomixStudio = false

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            List {
                if case .aiMix(let mixId, _)? = player.effectivePlaybackSource {
                    aiHistorySection(mixId: mixId)
                }
                if let current = player.currentSong {
                    let lockedNext = player.lockedNextSong
                    let lockedIdx = player.lockedNextIndex
                    Section {
                        nowPlayingCard(current, lockedNext: lockedNext, lockedIndex: lockedIdx)
                            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 10, trailing: 16))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    } header: {
                        HStack(spacing: 6) {
                            sectionHeader(lockedNext != nil ? "TOCANDO AGORA • MIX ENGATADO" : "TOCANDO AGORA")
                            Spacer()
                        }
                        .textCase(nil)
                    }
                }

                Section {
                    if player.upcoming.isEmpty {
                        emptyUpcomingState
                            .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    } else {
                        ForEach(player.upcoming, id: \.index) { item in
                            Button { player.jump(to: item.index) } label: {
                                upcomingRow(item.song)
                            }
                            .buttonStyle(.plain)
                            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                            .listRowBackground(Color.clear)
                            .listRowSeparatorTint(theme.divider)
                        }
                        .onDelete { offsets in
                            let items = player.upcoming
                            for i in offsets.sorted(by: >) { player.removeFromQueue(at: items[i].index) }
                        }
                        .onMove { source, destination in
                            let base = (player.upcoming.first?.index ?? 0)
                            player.moveInQueue(from: IndexSet(source.map { $0 + base }), to: destination + base)
                        }
                    }
                } header: {
                    HStack {
                        sectionHeader("A SEGUIR (\(player.upcoming.count))")
                        Spacer()
                        if !player.upcoming.isEmpty {
                            Button {
                                withAnimation(.easeOut(duration: 0.2)) {
                                    player.clearUpcoming()
                                }
                            } label: {
                                Text("Limpar")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.white.opacity(0.75))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(theme.isOLED ? Color.black : Color.white.opacity(0.09), in: Capsule())
                                    .overlay(
                                        Capsule().strokeBorder(theme.secondaryButtonStroke, lineWidth: theme.isOLED ? 0.75 : 0)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .textCase(nil)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .animation(.spring(duration: 0.34, bounce: 0.10), value: player.lockedNextSong?.id)
        }
        .background(theme.sheetBackground.ignoresSafeArea())
        .themedSheetBackground(theme, alwaysCustom: true)
        .preferredColorScheme(.dark)
        .actionMenuSheet($djMenu)
        .sheet(isPresented: $showAutomixStudio) {
            AutomixStudioSheet()
        }
    }

    /// Histórico do mix de IA em andamento: o que já tocou nele (da mais recente para a mais antiga), com gostei e não gostei.
    /// Tocar numa faixa recomeça o mix a partir dela.
    @ViewBuilder
    private func aiHistorySection(mixId: String) -> some View {
        let store = AIMixStore.shared
        let played = store.playedSongs(mixId: mixId).filter { $0.id != player.currentSong?.id }
        if !played.isEmpty, let entry = store.entry(mixId) {
            Section {
                ForEach(played.prefix(30)) { song in
                    HStack(spacing: 4) {
                        Button {
                            player.playAIMix(entry, startingAt: song.id, automix: player.automixEnabled)
                        } label: {
                            playedRow(song)
                        }
                        .buttonStyle(.plain)
                        AIMixRatingButtons(mixId: mixId, songId: song.id, size: 34)
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 8))
                    .listRowBackground(Color.clear)
                    .listRowSeparatorTint(theme.divider)
                }
            } header: {
                sectionHeader("JÁ TOCARAM NESTE MIX (\(played.count))").textCase(nil)
            }
        }
    }

    private func playedRow(_ song: Song) -> some View {
        HStack(spacing: 12) {
            CoverArtView(coverArt: song.coverArt, size: 100, cornerRadius: 8)
                .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
                Text(ArtistParser.displayString(for: song))
                    .font(.caption)
                    .foregroundStyle(Color.white.opacity(0.5))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }

    /// Opções do Modo DJ no painel padrão do app (apresentado localmente: a fila já é um painel).
    private func presentDJMenu() {
        let player = self.player
        var items: [ActionMenuItem] = [
            ActionMenuItem(title: "Nova ordenação inteligente", subtitle: "Reorganiza a fila a partir da música atual", systemImage: "wand.and.stars", style: .accent) {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                player.enableAutomixAndReorganizeFromCurrent()
            },
            ActionMenuItem(title: "Continuar com a mesma fila", systemImage: "arrow.right.circle") {
                if !player.automixEnabled { player.automixEnabled = true }
            },
        ]
        if let current = player.currentSong {
            let genreItems = player.genreFocusItems(for: current) { mode, fams in
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                player.enableAutomixAndReorganizeFromCurrent(focus: mode, families: fams)
            }
            items.insert(contentsOf: genreItems, at: 1)
        }
        if player.automixEnabled {
            items.append(ActionMenuItem(title: "Desativar Modo DJ", systemImage: "power", style: .destructive) {
                player.automixEnabled = false
            })
        }
        djMenu = ActionMenuRequest(
            title: "Modo DJ",
            message: "Deseja manter a fila atual ou gerar uma nova ordenação inteligente a partir da música que está tocando?",
            sections: [items]
        )
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            Text("Fila de Reprodução")
                .font(.headline.weight(.bold))
                .foregroundStyle(.white)
            Spacer()

            HStack(spacing: 5) {
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 12, weight: .bold))
                Text(player.automixEnabled ? "Modo DJ" : "Mix DJ")
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(player.automixEnabled ? .white : Color.white.opacity(0.65))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                player.automixEnabled
                    ? Color(red: 0.04, green: 0.52, blue: 1.0).opacity(0.88)
                    : (theme.isOLED ? Color.black : Color.white.opacity(0.09)),
                in: Capsule()
            )
            .overlay(
                Capsule().strokeBorder(
                    !player.automixEnabled && theme.isOLED ? theme.secondaryButtonStroke : Color.clear,
                    lineWidth: 0.8
                )
            )
            .contentShape(Capsule())
            .onTapGesture {
                presentDJMenu()
            }
            .onLongPressGesture(minimumDuration: 0.42) {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                showAutomixStudio = true
            }

            // Discreto de propósito: liga o modo nerd (estatísticas por cima da capa ou do espectrograma)
            Button { nerdMode.toggle() } label: {
                Image(systemName: "chart.xyaxis.line")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(nerdMode ? Color(red: 0.30, green: 0.95, blue: 0.55) : Color.white.opacity(0.28))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(nerdMode ? "Desligar modo nerd" : "Ligar modo nerd")

            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.85))
                    .frame(width: 30, height: 30)
                    .themedCircleControl(theme)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 10)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.caption2.weight(.bold))
            .tracking(0.8)
            .foregroundStyle(Color.white.opacity(0.48))
    }

    private var syncAccentColor: Color {
        if player.liveBPMTrend > 0 || (player.liveBPMTrend == 0 && player.stageRateA > 1.003 && player.automixBadge?.kind == .syncUp) {
            return Color(red: 0.72, green: 0.36, blue: 1.0) // Roxo = acelerando BPM
        }
        if player.liveBPMTrend < 0 || (player.liveBPMTrend == 0 && player.stageRateA < 0.997 && player.automixBadge?.kind == .syncDown) {
            return Color(red: 1.0, green: 0.34, blue: 0.38) // Coral = desacelerando BPM
        }
        return Color(red: 0.12, green: 0.88, blue: 0.42) // Verde = sincronizado/cravado
    }

    private var syncStatusLabel: String {
        if player.liveBPMTrend > 0 { return "ACELERANDO BPM • PRÓXIMA TRAVADA" }
        if player.liveBPMTrend < 0 { return "DESACELERANDO BPM • PRÓXIMA TRAVADA" }
        return "BPM SINCRONIZADO • PRÓXIMA TRAVADA"
    }

    private func nowPlayingCard(_ song: Song, lockedNext: Song?, lockedIndex: Int?) -> some View {
        let isGrouped = (lockedNext != nil)
        let accent = syncAccentColor

        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                CoverArtView(coverArt: song.coverArt, size: 120, cornerRadius: 8)
                    .frame(width: 50, height: 50)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        Text(song.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        if song.isExplicit { ExplicitBadge() }
                    }

                    Text(ArtistParser.displayString(for: song))
                        .font(.caption)
                        .foregroundStyle(Color.white.opacity(0.62))
                        .lineLimit(1)
                }

                Spacer()

                if let mix = analysisStore.metadata(for: song.id) {
                    QualityBadge(text: mix.formattedBPM)
                    CamelotBadge(camelot: mix.camelot)
                }

                Image(systemName: "waveform")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color(red: 0.12, green: 0.88, blue: 0.42))
            }
            .padding(10)

            if let lockedNext {
                HStack(spacing: 8) {
                    Rectangle()
                        .fill(accent.opacity(0.32))
                        .frame(height: 0.6)

                    HStack(spacing: 4) {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 8.5, weight: .bold))
                        Text(syncStatusLabel)
                            .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                            .tracking(0.4)
                    }
                    .foregroundStyle(accent)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(theme.isOLED ? Color.black : accent.opacity(0.12), in: Capsule())
                    .overlay(
                        Capsule()
                            .strokeBorder(accent.opacity(theme.isOLED ? 0.48 : 0.28), lineWidth: 0.7)
                    )
                    .fixedSize()

                    Rectangle()
                        .fill(accent.opacity(0.32))
                        .frame(height: 0.6)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 2)

                Button {
                    if let lockedIndex { player.jump(to: lockedIndex) }
                } label: {
                    HStack(spacing: 12) {
                        CoverArtView(coverArt: lockedNext.coverArt, size: 100, cornerRadius: 8)
                            .frame(width: 46, height: 46)

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 5) {
                                Text(lockedNext.title)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                if lockedNext.isExplicit { ExplicitBadge() }
                            }

                            Text(ArtistParser.displayString(for: lockedNext))
                                .font(.caption)
                                .foregroundStyle(Color.white.opacity(0.58))
                                .lineLimit(1)
                        }

                        Spacer()

                        if lockedNext.isHiRes { HiResTag() }
                        if let mix = analysisStore.metadata(for: lockedNext.id) {
                            QualityBadge(text: mix.formattedBPM)
                            CamelotBadge(camelot: mix.camelot)
                        }

                        Image(systemName: "lock.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(accent.opacity(0.9))
                            .frame(width: 22)
                    }
                    .padding(10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .background(theme.cardFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    isGrouped ? accent.opacity(theme.isOLED ? 0.62 : 0.48) : theme.cardStroke,
                    lineWidth: isGrouped ? 1.1 : theme.cardStrokeWidth
                )
        )
    }

    private func upcomingRow(_ song: Song) -> some View {
        HStack(spacing: 12) {
            CoverArtView(coverArt: song.coverArt, size: 100, cornerRadius: 8)
                .frame(width: 46, height: 46)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(song.title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if song.isExplicit { ExplicitBadge() }
                }

                Text(ArtistParser.displayString(for: song))
                    .font(.caption)
                    .foregroundStyle(Color.white.opacity(0.58))
                    .lineLimit(1)
            }

            Spacer()

            if song.isHiRes { HiResTag() }
            if let mix = analysisStore.metadata(for: song.id) {
                QualityBadge(text: mix.formattedBPM)
                CamelotBadge(camelot: mix.camelot)
            }
            Text(formatTime(Double(song.duration ?? 0)))
                .font(.caption.monospacedDigit())
                .foregroundStyle(Color.white.opacity(0.52))
                .frame(minWidth: 34, alignment: .trailing)

            Image(systemName: "line.3.horizontal")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.28))
        }
        .contentShape(Rectangle())
    }

    private var emptyUpcomingState: some View {
        let hasLockedNext = player.isNextTrackLocked
        return VStack(spacing: 8) {
            Image(systemName: hasLockedNext ? "lock.circle" : "music.note.list")
                .font(.title2)
                .foregroundStyle(Color.white.opacity(0.35))
            Text(hasLockedNext ? "Nenhuma faixa após a próxima" : "A fila está vazia")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.white.opacity(0.75))
            Text(hasLockedNext ? "Novas faixas adicionadas entram logo depois da próxima travada." : "Segure uma faixa e escolha “Adicionar à fila”.")
                .font(.caption)
                .foregroundStyle(Color.white.opacity(0.48))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .background(theme.cardFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(theme.isOLED ? theme.cardStroke : Color.clear, lineWidth: theme.cardStrokeWidth)
        )
    }
}
