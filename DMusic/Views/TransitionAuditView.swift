import SwiftUI

/// Tela principal de Auditoria de Transições (Histórico de mixagens executadas + Receitas salvas por par).
struct TransitionAuditView: View {
    @Environment(TransitionAuditStore.self) private var auditStore
    @Environment(AudioPlayerManager.self) private var player
    @Environment(\.appTheme) private var theme
    @State private var selectedTab = 0
    @State private var confirmClearHistory = false
    @State private var confirmClearOverrides = false

    var body: some View {
        VStack(spacing: 0) {
            FlatTopBar(title: "Auditoria de Mix") {
                FlatTopBarButton(systemImage: "trash", tint: Color(red: 1.0, green: 0.36, blue: 0.38), accessibility: "Limpar") {
                    if selectedTab == 0 { confirmClearHistory = true } else { confirmClearOverrides = true }
                }
                .disabled(selectedTab == 0 ? auditStore.history.isEmpty : auditStore.overrides.isEmpty)
            }

            Picker("Seção", selection: $selectedTab) {
                Text("Histórico (\(auditStore.history.count))").tag(0)
                Text("Receitas (\(auditStore.overrides.count))").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            if selectedTab == 0 {
                historyListView
            } else {
                overridesListView
            }
        }
        .background(theme.sheetBackground.ignoresSafeArea())
        .themedNavigationSurface(theme)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .confirmationDialog(
            "Limpar histórico de transições?",
            isPresented: $confirmClearHistory,
            titleVisibility: .visible
        ) {
            Button("Limpar histórico", role: .destructive) {
                auditStore.clearHistory()
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Suas receitas personalizadas salvas não serão apagadas.")
        }
        .confirmationDialog(
            "Remover todas as receitas salvas?",
            isPresented: $confirmClearOverrides,
            titleVisibility: .visible
        ) {
            Button("Remover receitas", role: .destructive) {
                auditStore.clearOverrides()
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Todas as transições voltarão a seguir o planejamento automático.")
        }
    }

    @ViewBuilder
    private var historyListView: some View {
        if auditStore.history.isEmpty {
            ScrollView {
                VStack(spacing: 14) {
                    Image(systemName: "waveform.badge.magnifyingglass")
                        .font(.system(size: 40, weight: .light))
                        .foregroundStyle(Color.white.opacity(0.35))
                        .padding(.top, 56)
                    Text("Nenhuma transição registrada ainda")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text("Sempre que o Automix executar uma transição entre duas faixas, todos os parâmetros usados aparecem aqui para você auditar e ajustar como prefere na próxima vez.")
                        .font(.subheadline)
                        .foregroundStyle(theme.secondaryText)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                }
                .frame(maxWidth: .infinity)
            }
        } else {
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(auditStore.history) { entry in
                        let savedOverride = auditStore.override(from: entry.fromSongId, to: entry.toSongId)
                        NavigationLink {
                            TransitionAuditDetailView(entry: entry)
                        } label: {
                            TransitionHistoryCard(entry: entry, savedOverride: savedOverride)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button {
                                UINotificationFeedbackGenerator().notificationOccurred(.success)
                                player.markTransitionPerfect(entry)
                            } label: {
                                Label("Marcar como Perfeita", systemImage: "star.fill")
                            }
                            Button {
                                UINotificationFeedbackGenerator().notificationOccurred(.warning)
                                player.markTransitionNeedsWork(entry)
                            } label: {
                                Label("Marcar para Revisar", systemImage: "exclamationmark.triangle.fill")
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 28)
            }
        }
    }

    @ViewBuilder
    private var overridesListView: some View {
        let items = auditStore.sortedOverrides
        if items.isEmpty {
            ScrollView {
                VStack(spacing: 14) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 40, weight: .light))
                        .foregroundStyle(Color.white.opacity(0.35))
                        .padding(.top, 56)
                    Text("Nenhuma receita salva")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text("Selecione uma transição no Histórico e salve os ajustes desejados. Quando esse par tocar novamente, o Automix aplicará sua preferência automaticamente.")
                        .font(.subheadline)
                        .foregroundStyle(theme.secondaryText)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                }
                .frame(maxWidth: .infinity)
            }
        } else {
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(items) { item in
                        NavigationLink {
                            TransitionAuditDetailView(overrideItem: item)
                        } label: {
                            TransitionOverrideCard(item: item)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 28)
            }
        }
    }
}

// MARK: - Cards da Lista

private struct TransitionHistoryCard: View {
    let entry: TransitionAuditEntry
    let savedOverride: TransitionOverride?
    @Environment(\.appTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                DualMiniCovers(coverA: entry.fromCoverArt, coverB: entry.toCoverArt)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text(entry.fromTitle)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Image(systemName: "arrow.right")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color.white.opacity(0.45))
                        Text(entry.toTitle)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }

                    Text("\(entry.fromArtist) → \(entry.toArtist)")
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        Text(Self.relativeTimestamp(entry.timestamp))
                            .font(.caption2)
                            .foregroundStyle(Color.white.opacity(0.42))
                        Text("•")
                            .font(.caption2)
                            .foregroundStyle(Color.white.opacity(0.3))
                        Text("\(AuditFormat.mmss(entry.mixStartSecA)) → \(AuditFormat.mmss(entry.entrySecB))")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(Color.white.opacity(0.55))
                    }
                }

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.32))
            }

            HStack(spacing: 6) {
                AuditPill(
                    text: entry.sourceLabel.uppercased(),
                    tint: entry.appliedOverride
                        ? Color(red: 0.16, green: 0.62, blue: 1.0)
                        : (entry.source == "allin1" ? Color(red: 0.14, green: 0.82, blue: 0.48) : Color.white.opacity(0.55))
                )
                AuditPill(text: "\(entry.bars) COMP.", tint: Color.white.opacity(0.75))
                AuditPill(text: entry.volumeCurveEnum.shortLabel, tint: Color.white.opacity(0.7))
                AuditPill(text: entry.eqStyleEnum.shortLabel, tint: Color.white.opacity(0.7))

                Spacer(minLength: 0)

                if let verdict = savedOverride?.verdict ?? entry.verdict {
                    VerdictBadge(verdict: verdict)
                }
            }
        }
        .padding(12)
        .background(theme.cardFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    savedOverride?.hasParameterCustomizations == true
                        ? Color(red: 0.16, green: 0.62, blue: 1.0).opacity(theme.isOLED ? 0.50 : 0.35)
                        : theme.cardStroke,
                    lineWidth: 0.8
                )
        )
    }

    private static func relativeTimestamp(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "pt_BR")
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}

private struct TransitionOverrideCard: View {
    let item: TransitionOverride
    @Environment(\.appTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                DualMiniCovers(coverA: item.fromCoverArt, coverB: item.toCoverArt)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text(item.fromTitle)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Image(systemName: "arrow.right")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color.white.opacity(0.45))
                        Text(item.toTitle)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                    Text("\(item.fromArtist) → \(item.toArtist)")
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                VerdictBadge(verdict: item.verdict)
            }

            let tags = item.summaryTags
            if !tags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(tags, id: \.self) { tag in
                            AuditPill(text: tag, tint: Color(red: 0.22, green: 0.66, blue: 1.0))
                        }
                    }
                }
            } else {
                Text("Mantém os parâmetros automáticos (somente avaliação salva)")
                    .font(.caption2)
                    .foregroundStyle(Color.white.opacity(0.45))
            }

            if !item.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("“\(item.note)”")
                    .font(.caption)
                    .foregroundStyle(Color.white.opacity(0.68))
                    .lineLimit(2)
            }
        }
        .padding(12)
        .background(theme.cardFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(theme.cardStroke, lineWidth: theme.cardStrokeWidth)
        )
    }
}

// MARK: - Tela de Detalhe, Julgamento e Ajuste da Próxima Transição

struct TransitionAuditDetailView: View {
    @Environment(TrackAnalysisStore.self) private var analysisStore
    @Environment(TransitionAuditStore.self) private var auditStore
    @Environment(AudioPlayerManager.self) private var player
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    let entry: TransitionAuditEntry?
    let initialOverride: TransitionOverride?

    @State private var verdict: TransitionVerdict = .adjusted
    @State private var durationChoice: AutomixDurationChoice = .auto
    @State private var volumeCurve: AutomixVolumeCurve = .auto
    @State private var eqStyle: AutomixEQStyle = .auto
    @State private var filterStyle: AutomixFilterStyle = .auto
    @State private var reverbChoice: TransitionReverbChoice = .auto
    @State private var mixStartOffsetBars: Int = 0
    @State private var entryOffsetBars: Int = 0
    @State private var note: String = ""
    @State private var didLoadInitialState = false
    @State private var showSavedBanner = false
    @State private var bannerText = "Preferência salva para a próxima mixagem"
    @State private var beatMatch = true
    @State private var paramSheet: StudioParam?

    init(entry: TransitionAuditEntry) {
        self.entry = entry
        self.initialOverride = nil
    }

    init(overrideItem: TransitionOverride) {
        self.entry = nil
        self.initialOverride = overrideItem
    }

    private var fromSongId: String { entry?.fromSongId ?? initialOverride?.fromSongId ?? "" }
    private var toSongId: String { entry?.toSongId ?? initialOverride?.toSongId ?? "" }
    private var fromTitle: String { entry?.fromTitle ?? initialOverride?.fromTitle ?? "" }
    private var fromArtist: String { entry?.fromArtist ?? initialOverride?.fromArtist ?? "" }
    private var fromCoverArt: String? { entry?.fromCoverArt ?? initialOverride?.fromCoverArt }
    private var toTitle: String { entry?.toTitle ?? initialOverride?.toTitle ?? "" }
    private var toArtist: String { entry?.toArtist ?? initialOverride?.toArtist ?? "" }
    private var toCoverArt: String? { entry?.toCoverArt ?? initialOverride?.toCoverArt }
    private var fromSong: Song? { entry?.fromSong ?? initialOverride?.fromSong }
    private var toSong: Song? { entry?.toSong ?? initialOverride?.toSong }
    private var pairKey: String { TransitionOverride.pairKey(from: fromSongId, to: toSongId) }
    private var existingOverride: TransitionOverride? { auditStore.override(from: fromSongId, to: toSongId) }

    var body: some View {
        VStack(spacing: 0) {
        FlatTopBar(title: "Auditar Transição") {
            Button { saveCurrentRecipe() } label: {
                Text("Salvar")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .background(Color(red: 0.04, green: 0.52, blue: 1.0), in: Capsule())
            }
            .buttonStyle(.plain)
        }
        ScrollView {
            VStack(spacing: 18) {
                if let entry {
                    studioSection(entry)
                    perfectCard(entry)
                    verdictCard
                    nextTimeRecipeCard(includePickers: false)
                    executedParametersCard(entry)
                } else {
                    pairHeaderCard
                    verdictCard
                    nextTimeRecipeCard(includePickers: true)
                }
                actionsSection
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 32)
        }
        }
        .background(theme.sheetBackground.ignoresSafeArea())
        .themedNavigationSurface(theme)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear(perform: loadInitialValuesIfNeeded)
        .sheet(item: $paramSheet) { start in
            StudioParamSheet(page: start, volume: $volumeCurve, eq: $eqStyle, filter: $filterStyle, reverb: $reverbChoice)
        }
        .onDisappear { player.stopTransitionPreview() }
        .overlay(alignment: .bottom) {
            if showSavedBanner {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color(red: 0.14, green: 0.86, blue: 0.46))
                    Text(bannerText)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background {
                    if theme.isOLED {
                        Capsule().fill(Color.black)
                    } else {
                        Capsule().fill(.ultraThinMaterial)
                    }
                }
                .overlay(Capsule().strokeBorder(Color.white.opacity(theme.isOLED ? 0.24 : 0.14), lineWidth: 0.8))
                .padding(.bottom, 18)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    // MARK: - Seções

    private var pairHeaderCard: some View {
        DarkCardSection("Par de Faixas") {
            HStack(spacing: 12) {
                VStack(spacing: 6) {
                    CoverArtView(coverArt: fromCoverArt, size: 200, cornerRadius: 10)
                        .frame(width: 68, height: 68)
                    Text(fromTitle)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                    Text(fromArtist)
                        .font(.caption2)
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)

                VStack(spacing: 4) {
                    Image(systemName: "arrow.right.circle.fill")
                        .font(.title3)
                        .foregroundStyle(Color(red: 0.18, green: 0.62, blue: 1.0))
                    if let entry {
                        Text("\(Int(entry.bpmA.rounded()))→\(Int(entry.bpmB.rounded()))")
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .foregroundStyle(Color.white.opacity(0.65))
                        Text("BPM")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Color.white.opacity(0.4))
                    }
                }

                VStack(spacing: 6) {
                    CoverArtView(coverArt: toCoverArt, size: 200, cornerRadius: 10)
                        .frame(width: 68, height: 68)
                    Text(toTitle)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                    Text(toArtist)
                        .font(.caption2)
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
            }
            .padding(14)
        }
    }

    private func executedParametersCard(_ entry: TransitionAuditEntry) -> some View {
        let pct = (entry.targetRateA - 1.0) * 100.0
        let pitchText = abs(pct) < 0.2 ? "Cravado (0%)" : String(format: "%+.1f%%", pct)
        let secA = entry.sectionA.map { " (\($0))" } ?? ""
        let secB = entry.sectionB.map { " (\($0))" } ?? ""
        let modeText = entry.transitionType == "beatmatch" ? "Beatmatch" : "Crossfade"

        return DarkCardSection(
            "Parâmetros usados nesta transição",
            footer: "Estes foram os valores exatos executados pelo motor de áudio naquela passagem."
        ) {
            DarkLabeledRow(title: "Origem", value: "\(entry.sourceLabel) • \(modeText)")
            DarkCardDivider()
            DarkLabeledRow(title: "Duração", value: "\(entry.bars) compassos (\(String(format: "%.1fs", entry.durationSec)))")
            DarkCardDivider()
            DarkLabeledRow(title: "Saída da Faixa A", value: "\(AuditFormat.mmss(entry.mixStartSecA))\(secA)")
            DarkCardDivider()
            DarkLabeledRow(title: "Entrada da Faixa B", value: "\(AuditFormat.mmss(entry.entrySecB))\(secB)")
            DarkCardDivider()
            DarkLabeledRow(title: "Sincronia de BPM", value: pitchText)
            DarkCardDivider()
            DarkLabeledRow(title: "Curva de Volume", value: entry.volumeCurveEnum.title)
            DarkCardDivider()
            DarkLabeledRow(title: "Estilo de EQ", value: "\(entry.eqStyleEnum.title) (\(Int(entry.bassCutDb)) dB)")
            DarkCardDivider()
            DarkLabeledRow(title: "Filtro Adicional", value: entry.filterStyleEnum.title)
            DarkCardDivider()
            DarkLabeledRow(title: "Reverb na Saída", value: entry.reverbTail ? "Ativo" : "Desligado")
        }
    }

    private var verdictCard: some View {
        DarkCardSection("Seu Julgamento") {
            HStack(spacing: 8) {
                ForEach(TransitionVerdict.allCases) { option in
                    let isSelected = verdict == option
                    let accent = verdictColor(option)
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            verdict = option
                        }
                    } label: {
                        VStack(spacing: 5) {
                            Image(systemName: option.icon)
                                .font(.system(size: 16, weight: .semibold))
                            Text(option.title)
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(isSelected ? .white : Color.white.opacity(0.62))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(
                            isSelected ? accent.opacity(theme.isOLED ? 0.22 : 0.28) : (theme.isOLED ? Color.black : Color.white.opacity(0.03)),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(isSelected ? accent : theme.cardStroke, lineWidth: isSelected ? 1.2 : 0.7)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(12)
        }
    }

    private func nextTimeRecipeCard(includePickers: Bool) -> some View {
        let previewOutA: String? = entry.map { e in
            let barSec = 4.0 * 60.0 / max(e.bpmA, 65.0)
            let shifted = max(0.0, e.mixStartSecA + Double(mixStartOffsetBars) * barSec)
            return AuditFormat.mmss(shifted)
        }
        let previewInB: String? = entry.map { e in
            let barSec = 4.0 * 60.0 / max(e.bpmB, 65.0)
            let shifted = max(0.0, e.entrySecB + Double(entryOffsetBars) * barSec)
            return AuditFormat.mmss(shifted)
        }

        return DarkCardSection(
            "Como aplicar na próxima vez (A → B)",
            footer: "Deixe em \"Automático\" o que quiser manter no padrão do algoritmo. Tudo o que você alterar aqui terá prioridade máxima quando essas faixas voltarem a se encontrar."
        ) {
            if includePickers {
                TransitionPreviewChart(
                    bars: durationChoice != .auto ? durationChoice.rawValue : (entry?.bars ?? 8),
                    volume: volumeCurve != .auto ? volumeCurve : (entry?.volumeCurveEnum ?? .overlap),
                    eq: eqStyle != .auto ? eqStyle : (entry?.eqStyleEnum ?? .centerBassSwap),
                    filter: filterStyle != .auto ? filterStyle : (entry?.filterStyleEnum ?? .hpInHpOut),
                    cutDb: min(entry?.bassCutDb ?? -24, -20)
                )
                DarkCardDivider()
                DarkMenuPickerRow(
                    title: "Duração",
                    selection: $durationChoice,
                    valueLabel: durationChoice.title,
                    options: AutomixDurationChoice.allCases.map { ($0, $0.title) }
                )
                DarkCardDivider()
                DarkMenuPickerRow(
                    title: "Curva de Volume",
                    selection: $volumeCurve,
                    valueLabel: volumeCurve.title,
                    options: AutomixVolumeCurve.allCases.map { ($0, $0.title) }
                )
                DarkCardDivider()
                DarkMenuPickerRow(
                    title: "Estilo de EQ",
                    selection: $eqStyle,
                    valueLabel: eqStyle.title,
                    options: AutomixEQStyle.allCases.map { ($0, $0.title) }
                )
                DarkCardDivider()
                DarkMenuPickerRow(
                    title: "Filtro Adicional",
                    selection: $filterStyle,
                    valueLabel: filterStyle.title,
                    options: AutomixFilterStyle.allCases.map { ($0, $0.title) }
                )
                DarkCardDivider()
                DarkMenuPickerRow(
                    title: "Reverb na Saída",
                    selection: $reverbChoice,
                    valueLabel: reverbChoice.title,
                    options: TransitionReverbChoice.allCases.map { ($0, $0.title) }
                )
                DarkCardDivider()
            }
            BarOffsetRow(
                title: "Ponto de Saída (Faixa A)",
                subtitle: previewOutA.map { "Novo ponto estimado: \($0)" },
                bars: $mixStartOffsetBars
            )
            DarkCardDivider()
            BarOffsetRow(
                title: "Ponto de Entrada (Faixa B)",
                subtitle: previewInB.map { "Novo ponto estimado: \($0)" },
                bars: $entryOffsetBars
            )
            DarkCardDivider()
            VStack(alignment: .leading, spacing: 6) {
                Text("Observação (opcional)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(theme.secondaryText)
                TextField("Ex: Grave embolou no refrão, antecipar saída...", text: $note, axis: .vertical)
                    .font(.subheadline)
                    .foregroundStyle(.white)
                    .lineLimit(2...4)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
        }
    }

    private var actionsSection: some View {
        VStack(spacing: 10) {
            Button {
                saveCurrentRecipe()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.seal.fill")
                    Text("Salvar para a próxima vez")
                        .font(.subheadline.weight(.bold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Color(red: 0.04, green: 0.52, blue: 1.0), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)

            if let sA = fromSong, let sB = toSong {
                Button {
                    saveCurrentRecipe()
                    player.startTransitionPreview(from: sA, to: sB)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "play.circle.fill")
                        Text("Salvar e ouvir a prévia")
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(theme.isOLED ? Color.black : Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.white.opacity(theme.isOLED ? 0.22 : 0.14), lineWidth: 0.85)
                    )
                }
                .buttonStyle(.plain)
            }

            if existingOverride != nil {
                Button(role: .destructive) {
                    auditStore.deleteOverride(pairKey: pairKey)
                    player.reprepareCurrentPairIfMatching(from: fromSongId, to: toSongId)
                    if entry == nil {
                        dismiss()
                    } else {
                        resetToDefaults()
                    }
                } label: {
                    Text("Remover receita salva (voltar ao automático)")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color(red: 1.0, green: 0.36, blue: 0.38))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Estúdio (estilo Spotify)

    private func studioSection(_ entry: TransitionAuditEntry) -> some View {
        let effBars = durationChoice != .auto ? durationChoice.rawValue : entry.bars
        let effVolume = volumeCurve != .auto ? volumeCurve : entry.volumeCurveEnum
        let effEQ = eqStyle != .auto ? eqStyle : entry.eqStyleEnum
        let effFilter = filterStyle != .auto ? filterStyle : entry.filterStyleEnum
        return VStack(spacing: 16) {
            StudioTrackRow(
                coverArt: entry.fromCoverArt, title: entry.fromTitle, artist: entry.fromArtist,
                bpm: entry.bpmA, camelot: analysisStore.metadata(for: entry.fromSongId)?.camelot,
                duration: entry.fromSong?.duration
            )
            TransitionStudioCanvas(
                entry: entry,
                bars: effBars,
                volume: effVolume,
                eq: effEQ,
                filter: effFilter,
                cutDb: min(entry.bassCutDb, -20),
                durationChoice: durationChoice,
                onChooseDuration: { durationChoice = $0 },
                // A prévia toca a receita salva: salva o que está na tela e abre a transição no ponto da mixagem
                onPlay: (fromSong != nil && toSong != nil) ? {
                    saveCurrentRecipe(banner: "Receita salva — tocando a prévia")
                    if let a = fromSong, let b = toSong { player.startTransitionPreview(from: a, to: b) }
                } : nil,
                // Arrastar as ondas ajusta quando A sai e quando B entra (em compassos inteiros, encaixados na grade)
                startOffsetBars: mixStartOffsetBars,
                entryOffsetBars: entryOffsetBars,
                onChangeOffsets: { a, b in
                    mixStartOffsetBars = a
                    entryOffsetBars = b
                }
            )
            StudioTrackRow(
                coverArt: entry.toCoverArt, title: entry.toTitle, artist: entry.toArtist,
                bpm: entry.bpmB, camelot: analysisStore.metadata(for: entry.toSongId)?.camelot,
                duration: entry.toSong?.duration
            )
            StudioPresetBar(volume: volumeCurve, eq: eqStyle, filter: filterStyle) { preset in
                volumeCurve = preset.volume
                eqStyle = preset.eq
                filterStyle = preset.filter
            }
            .padding(.top, 4)
            VStack(spacing: 0) {
                StudioParamRow(color: StudioParam.volume.color, title: "Volume",
                               valueLabel: volumeCurve == .auto ? effVolume.title : volumeCurve.title) { paramSheet = .volume }
                StudioParamRow(color: StudioParam.eq.color, title: "EQ",
                               valueLabel: eqStyle == .auto ? effEQ.title : eqStyle.title) { paramSheet = .eq }
                StudioParamRow(color: StudioParam.filter.color, title: "Filtrar",
                               valueLabel: filterStyle == .auto ? effFilter.title : filterStyle.title) { paramSheet = .filter }
                StudioParamRow(color: StudioParam.effects.color, title: "Efeitos",
                               valueLabel: reverbChoice.title) { paramSheet = .effects }
                // Loop ainda não existe no motor de áudio: fica em cinza, como lembrete
                StudioParamRow(color: Color.orange, title: "Loop", valueLabel: "Em breve", enabled: false, badge: "Futuro")
                Toggle(isOn: $beatMatch) {
                    Text("Match de beats").font(.subheadline).foregroundStyle(.white)
                }
                .tint(Color(red: 0.12, green: 0.88, blue: 0.42))
                .padding(.vertical, 8)
                Text(beatMatch
                     ? "Acerta o andamento das duas faixas (beatmatch) quando o BPM permite."
                     : "Desligado: as faixas se misturam sem acertar o andamento, só com crossfade.")
                    .font(.caption)
                    .foregroundStyle(theme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 6)
            }
            .padding(.horizontal, 4)
        }
    }

    // MARK: - Perfeita (aprendizado)

    private func perfectCard(_ entry: TransitionAuditEntry) -> some View {
        let green = Color(red: 0.14, green: 0.84, blue: 0.46)
        let alreadyPerfect = existingOverride?.verdict == .approved
        // Aviso quando o que tocou tinha filtro (abafa a entrada/saída): será repetido se for marcado assim
        let filterWarning: String? = entry.filterStyleEnum == .none
            ? nil
            : "Esta transição tocou com filtro (\(entry.filterStyleEnum.title)). Se não quiser repetir o filtro, escolha \"Sem filtro adicional\" em Filtro Adicional, mais abaixo, antes de marcar."
        return VStack(alignment: .leading, spacing: 10) {
            Button(action: markPerfect) {
                HStack(spacing: 8) {
                    Image(systemName: alreadyPerfect ? "star.circle.fill" : "star.fill")
                    Text(alreadyPerfect ? "Perfeita — atualizar com estes ajustes" : "Marcar como Perfeita e aprender")
                        .font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(green)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(theme.isOLED ? Color.black : green.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(green.opacity(0.55), lineWidth: 0.9))
            }
            .buttonStyle(.plain)
            Text("Trava exatamente o que tocou (duração, volume, EQ, filtro e reverb) para este par e ensina o servidor a repetir a receita em pares parecidos.")
                .font(.caption)
                .foregroundStyle(theme.secondaryText)
            if let filterWarning {
                Text(filterWarning)
                    .font(.caption)
                    .foregroundStyle(Color(red: 1.0, green: 0.72, blue: 0.3))
            }
        }
    }

    private func markPerfect() {
        guard let entry else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        verdict = .approved
        if durationChoice == .auto { durationChoice = AutomixDurationChoice(rawValue: entry.bars) ?? .auto }
        if volumeCurve == .auto { volumeCurve = entry.volumeCurveEnum }
        if eqStyle == .auto { eqStyle = entry.eqStyleEnum }
        if filterStyle == .auto { filterStyle = entry.filterStyleEnum }
        if reverbChoice == .auto { reverbChoice = entry.reverbTail ? .on : .off }
        saveCurrentRecipe(banner: "Perfeita! O Automix vai aprender com esta transição")
        player.sendTransitionFeedback(
            entry: entry,
            verdict: .approved,
            bars: durationChoice != .auto ? durationChoice.rawValue : entry.bars,
            volume: volumeCurve,
            eq: eqStyle,
            filter: filterStyle,
            reverb: reverbChoice == .on
        )
    }

    // MARK: - Helpers

    private func loadInitialValuesIfNeeded() {
        guard !didLoadInitialState else { return }
        didLoadInitialState = true

        if let saved = existingOverride ?? initialOverride {
            verdict = saved.verdict
            durationChoice = saved.durationChoice
            volumeCurve = saved.volumeCurve
            eqStyle = saved.eqStyle
            filterStyle = saved.filterStyle
            reverbChoice = saved.reverbChoice
            beatMatch = saved.beatMatch != false
            mixStartOffsetBars = saved.mixStartOffsetBars
            entryOffsetBars = saved.entryOffsetBars
            note = saved.note
        } else if let entry {
            verdict = entry.verdict ?? .adjusted
            durationChoice = .auto
            volumeCurve = .auto
            eqStyle = .auto
            filterStyle = .auto
            reverbChoice = .auto
            mixStartOffsetBars = 0
            entryOffsetBars = 0
            note = ""
        }
    }

    private func resetToDefaults() {
        verdict = .adjusted
        durationChoice = .auto
        volumeCurve = .auto
        eqStyle = .auto
        filterStyle = .auto
        reverbChoice = .auto
        beatMatch = true
        mixStartOffsetBars = 0
        entryOffsetBars = 0
        note = ""
    }

    private func saveCurrentRecipe(banner: String = "Preferência salva para a próxima mixagem") {
        bannerText = banner
        let model = TransitionOverride(
            pairKey: pairKey,
            fromSongId: fromSongId,
            toSongId: toSongId,
            fromTitle: fromTitle,
            fromArtist: fromArtist,
            fromCoverArt: fromCoverArt,
            toTitle: toTitle,
            toArtist: toArtist,
            toCoverArt: toCoverArt,
            fromSong: fromSong,
            toSong: toSong,
            verdict: verdict,
            durationChoice: durationChoice,
            volumeCurve: volumeCurve,
            eqStyle: eqStyle,
            filterStyle: filterStyle,
            reverbChoice: reverbChoice,
            mixStartOffsetBars: mixStartOffsetBars,
            entryOffsetBars: entryOffsetBars,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            updatedAt: Date(),
            beatMatch: beatMatch ? nil : false
        )
        let previousVerdict = auditStore.override(from: fromSongId, to: toSongId)?.verdict
        auditStore.saveOverride(model, entryId: entry?.id)
        player.reprepareCurrentPairIfMatching(from: fromSongId, to: toSongId)
        // "Revisar" é o exemplo negativo do k-NN da fila; ao sair dele o servidor também precisa saber
        if let entry, verdict == .needsWork || (previousVerdict == .needsWork && verdict != .approved) {
            player.sendTransitionFeedback(
                entry: entry,
                verdict: verdict,
                bars: durationChoice != .auto ? durationChoice.rawValue : entry.bars,
                volume: volumeCurve,
                eq: eqStyle,
                filter: filterStyle,
                reverb: reverbChoice == .on
            )
        }

        withAnimation(.easeOut(duration: 0.22)) {
            showSavedBanner = true
        }
        Task {
            try? await Task.sleep(for: .seconds(2.0))
            withAnimation(.easeIn(duration: 0.25)) {
                showSavedBanner = false
            }
        }
    }

    private func verdictColor(_ v: TransitionVerdict) -> Color {
        switch v {
        case .approved: return Color(red: 0.14, green: 0.84, blue: 0.46)
        case .adjusted: return Color(red: 0.14, green: 0.58, blue: 1.0)
        case .needsWork: return Color(red: 1.0, green: 0.58, blue: 0.18)
        }
    }
}

// MARK: - Componentes Visuais Auxiliares

private struct BarOffsetRow: View {
    let title: String
    let subtitle: String?
    @Binding var bars: Int
    @Environment(\.appTheme) private var theme

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(.white)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(theme.secondaryText)
                }
            }

            Spacer()

            HStack(spacing: 8) {
                Button {
                    bars = max(-16, bars - 2)
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 28)
                        .background(theme.isOLED ? Color.black : Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(theme.secondaryButtonStroke, lineWidth: theme.isOLED ? 0.8 : 0)
                        )
                }
                .buttonStyle(.plain)
                .disabled(bars <= -16)

                Text(offsetLabel)
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(bars == 0 ? theme.secondaryText : Color(red: 0.22, green: 0.66, blue: 1.0))
                    .frame(minWidth: 58)

                Button {
                    bars = min(16, bars + 2)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 28)
                        .background(theme.isOLED ? Color.black : Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(theme.secondaryButtonStroke, lineWidth: theme.isOLED ? 0.8 : 0)
                        )
                }
                .buttonStyle(.plain)
                .disabled(bars >= 16)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var offsetLabel: String {
        if bars == 0 { return "Padrão" }
        return bars > 0 ? "+\(bars) comp." : "\(bars) comp."
    }
}

private struct DualMiniCovers: View {
    let coverA: String?
    let coverB: String?
    @Environment(\.appTheme) private var theme

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            CoverArtView(coverArt: coverA, size: 120, cornerRadius: 6)
                .frame(width: 36, height: 36)
                .offset(x: -7, y: -5)
            CoverArtView(coverArt: coverB, size: 120, cornerRadius: 6)
                .frame(width: 36, height: 36)
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(theme.sheetBackground, lineWidth: 1.5)
                )
                .offset(x: 7, y: 5)
        }
        .frame(width: 52, height: 48)
    }
}

private struct AuditPill: View {
    let text: String
    let tint: Color

    var body: some View {
        Text(text)
            .font(.system(size: 9.5, weight: .bold))
            .foregroundStyle(tint)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(tint.opacity(0.14), in: Capsule())
    }
}

private struct VerdictBadge: View {
    let verdict: TransitionVerdict

    private var color: Color {
        switch verdict {
        case .approved: return Color(red: 0.14, green: 0.84, blue: 0.46)
        case .adjusted: return Color(red: 0.18, green: 0.64, blue: 1.0)
        case .needsWork: return Color(red: 1.0, green: 0.58, blue: 0.18)
        }
    }

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: verdict.icon)
                .font(.system(size: 10, weight: .bold))
            Text(verdict.title)
                .font(.system(size: 10, weight: .bold))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(color.opacity(0.16), in: Capsule())
    }
}

private enum AuditFormat {
    static func mmss(_ seconds: Double) -> String {
        let clamped = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", clamped / 60, clamped % 60)
    }
}


/// Prévia visual da receita escolhida: volume, graves e filtros de A (verde) e B (âmbar) ao longo da transição.
/// Atualiza ao trocar qualquer opção; "Automático" usa o que o algoritmo aplicou nessa transição.
private struct TransitionPreviewChart: View {
    let bars: Int
    let volume: AutomixVolumeCurve
    let eq: AutomixEQStyle
    let filter: AutomixFilterStyle
    let cutDb: Float

    private let green = Color(red: 0.12, green: 0.88, blue: 0.42)
    private let amber = Color(red: 1.0, green: 0.62, blue: 0.12)
    private let samples = 160

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text("Prévia da transição").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.85))
                Spacer()
                legend("A", green)
                legend("B", amber)
            }
            Canvas { ctx, size in draw(ctx, size) }
                .frame(height: 168)
            HStack {
                Text("Entrada de B")
                Spacer()
                Text("\(bars) compassos")
                Spacer()
                Text("Fim")
            }
            .font(.system(size: 9, weight: .medium))
            .foregroundStyle(.white.opacity(0.45))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private func legend(_ text: String, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Capsule().fill(color).frame(width: 12, height: 3)
            Text(text).font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.7))
        }
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize) {
        let gap: CGFloat = 8
        let laneH = (size.height - gap * 2) / 3
        let titles = ["Volume", "Graves", "Filtros"]
        for lane in 0..<3 {
            let top = CGFloat(lane) * (laneH + gap)
            let rect = CGRect(x: 0, y: top, width: size.width, height: laneH)
            ctx.fill(Path(roundedRect: rect, cornerRadius: 6), with: .color(.white.opacity(0.05)))
            // Linhas de compasso
            if bars <= 16 {
                var grid = Path()
                for b in 1..<bars {
                    let x = size.width * CGFloat(b) / CGFloat(bars)
                    grid.move(to: CGPoint(x: x, y: top)); grid.addLine(to: CGPoint(x: x, y: top + laneH))
                }
                ctx.stroke(grid, with: .color(.white.opacity(0.06)), lineWidth: 0.5)
            }
            ctx.draw(Text(titles[lane]).font(.system(size: 9, weight: .semibold)).foregroundColor(.white.opacity(0.4)),
                     at: CGPoint(x: 6, y: top + 8), anchor: .leading)
        }

        func line(_ lane: Int, _ value: (Float) -> Float?, _ color: Color, dash: [CGFloat] = []) {
            let top = CGFloat(lane) * (laneH + gap)
            var path = Path()
            var started = false
            for i in 0...samples {
                let p = Float(i) / Float(samples)
                guard let v = value(p) else { started = false; continue }
                let pt = CGPoint(x: size.width * CGFloat(p), y: top + 3 + (laneH - 6) * CGFloat(1 - min(max(v, 0), 1)))
                if started { path.addLine(to: pt) } else { path.move(to: pt); started = true }
            }
            ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: dash))
        }

        // Volume
        line(0, { TransitionShapes.volumes(progress: $0, curve: volume, bars: bars).a }, green)
        line(0, { TransitionShapes.volumes(progress: $0, curve: volume, bars: bars).b }, amber)

        // Graves: 0 dB no topo, corte máximo embaixo
        let cut = min(cutDb, -1)
        line(1, { 1 - TransitionShapes.bassGains(progress: $0, style: eq, cutDb: cut).out / cut }, green)
        line(1, { 1 - TransitionShapes.bassGains(progress: $0, style: eq, cutDb: cut).inc / cut }, amber)

        // Filtros: frequência em escala logarítmica de 20 Hz (embaixo) a 20 kHz (em cima)
        func norm(_ f: Float?) -> Float? { f.map { log10($0 / 20) / 3 } }
        let anyFilter = (0...samples).contains { i in
            let f = TransitionShapes.filters(progress: Float(i) / Float(samples), style: filter)
            return f.outHP != nil || f.outLP != nil || f.inHP != nil || f.inLP != nil
        }
        if anyFilter {
            line(2, { norm(TransitionShapes.filters(progress: $0, style: filter).outHP) }, green)
            line(2, { norm(TransitionShapes.filters(progress: $0, style: filter).outLP) }, green, dash: [4, 3])
            line(2, { norm(TransitionShapes.filters(progress: $0, style: filter).inHP) }, amber)
            line(2, { norm(TransitionShapes.filters(progress: $0, style: filter).inLP) }, amber, dash: [4, 3])
        } else {
            ctx.draw(Text("sem filtro").font(.system(size: 10)).foregroundColor(.white.opacity(0.35)),
                     at: CGPoint(x: size.width / 2, y: 2 * (laneH + gap) + laneH / 2))
        }
    }
}
