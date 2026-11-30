import SwiftUI

/// Opção de aparência selecionável em Ajustes.
nonisolated enum AppAppearance: String, CaseIterable, Identifiable, Sendable {
    /// Interface escura original do DMusic (fundo ambiente no player, cartões elevados e superfícies grafite).
    case standard = "standard"
    /// Preto absoluto (#000000) exclusivo para telas OLED: pixels do fundo totalmente apagados,
    /// sem desfoque ambiente, cartões e controles com contorno fino de alto contraste.
    case oled = "oled"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: return "Escuro Padrão"
        case .oled: return "Preto Absoluto"
        }
    }

    var badge: String? {
        switch self {
        case .standard: return nil
        case .oled: return "OLED"
        }
    }

    var subtitle: String {
        switch self {
        case .standard: return "Interface atual"
        case .oled: return "Somente OLED"
        }
    }

    var footerNote: String {
        switch self {
        case .standard:
            return "Interface escura padrão do DMusic, com fundo ambiente desfocado da capa no player e cartões elevados."
        case .oled:
            return "Preto absoluto (#000000) feito para telas OLED: pixels de fundo totalmente apagados em todas as telas, player sem desfoque ambiente, espectrograma puro e contornos sutis."
        }
    }
}

/// Paleta semântica completa do app, resolvida a partir da `AppAppearance` ativa.
/// No modo `.standard`, preserva 100% das cores originais da interface.
/// No modo `.oled`, converte todas as superfícies para `#000000` (`Color.black`) com hairlines nítidos.
struct AppTheme: Equatable, Sendable {
    let appearance: AppAppearance

    var isOLED: Bool { appearance == .oled }

    // MARK: - Superfícies principais

    /// Fundo base das telas principais e da janela raiz.
    let background: Color
    /// Fundo de painéis/sheets (`Settings`, `Queue`, `ActionMenu`, `AutomixStudio`, `TransitionAudit`).
    let sheetBackground: Color
    /// Fundo da barra de abas inferior (`MainTabView`).
    let tabBarBackground: Color
    /// Borda superior da barra de abas.
    let tabBarDivider: Color

    // MARK: - Cartões e linhas

    /// Preenchimento de cartões agrupados (`DarkCardSection`, `ActionMenu`, `QueueView`, `TransitionAuditView`).
    let cardFill: Color
    /// Contorno de cartões agrupados.
    let cardStroke: Color
    /// Largura do contorno dos cartões.
    let cardStrokeWidth: CGFloat
    /// Divisor interno de cartões e linhas de lista.
    let divider: Color

    // MARK: - Controles, botões secundários e pílulas

    /// Fundo de botões circulares de topo (`gear`, `xmark`, `chevron.down`, `ellipsis`, `AirPlay`).
    let circleButtonFill: Color
    /// Contorno de botões circulares (`.clear` no padrão; hairline nítido no OLED).
    let circleButtonStroke: Color
    /// Fundo de botões/pílulas secundários (`Aleatório`, `Baixar`, chips inativos, `Limpar`).
    let secondaryButtonFill: Color
    /// Fundo de botões secundários com destaque leve (`DJ`).
    let highlightedSecondaryFill: Color
    /// Contorno de botões/pílulas secundários.
    let secondaryButtonStroke: Color
    /// Fundo de badges neutros (`QualityBadge`, `CamelotBadge`, contadores de seção).
    let badgeFill: Color
    /// Contorno de badges neutros.
    let badgeStroke: Color
    /// Fundo de campos de texto (`LoginView`).
    let inputFill: Color
    /// Contorno de campos de texto.
    let inputStroke: Color

    // MARK: - MiniPlayer & Overlays

    let miniPlayerFill: Color
    let miniPlayerStroke: Color
    let miniPlayerStrokeWidth: CGFloat
    let busyCardFill: Color
    let busyCardStroke: Color

    // MARK: - Espectrograma & Console

    let spectrogramStage: Color
    let spectrogramHeader: Color
    let spectrogramOverview: Color
    let consoleToolbar: Color
    let consoleBackground: Color

    // MARK: - Tipografia secundária

    let headerText: Color
    let footerText: Color
    let secondaryText: Color

    // MARK: - Capas e Player

    /// Se o `NowPlayingView` desenha o fundo desfocado da capa (true no padrão, false no OLED puro).
    let showAmbientNowPlayingBlur: Bool
    /// Se o `SplashView` desenha o halo azul radial atrás do logo.
    let showSplashGlow: Bool
    /// Contorno sutil ao redor de capas (ajuda capas totalmente pretas a não sumirem no OLED).
    let coverOutline: Color

    // MARK: - Paletas predefinidas

    static let standard = AppTheme(
        appearance: .standard,
        background: .black,
        sheetBackground: Color(red: 0.055, green: 0.058, blue: 0.068),
        tabBarBackground: Color(red: 0.06, green: 0.06, blue: 0.07),
        tabBarDivider: Color.white.opacity(0.08),
        cardFill: Color.white.opacity(0.06),
        cardStroke: Color.white.opacity(0.08),
        cardStrokeWidth: 0.7,
        divider: Color.white.opacity(0.07),
        circleButtonFill: Color.white.opacity(0.10),
        circleButtonStroke: .clear,
        secondaryButtonFill: Color.white.opacity(0.12),
        highlightedSecondaryFill: Color.white.opacity(0.16),
        secondaryButtonStroke: .clear,
        badgeFill: Color.white.opacity(0.09),
        badgeStroke: .clear,
        inputFill: Color.white.opacity(0.08),
        inputStroke: .clear,
        miniPlayerFill: Color(red: 0.095, green: 0.10, blue: 0.118),
        miniPlayerStroke: Color.white.opacity(0.09),
        miniPlayerStrokeWidth: 0.7,
        busyCardFill: Color(red: 0.10, green: 0.10, blue: 0.12).opacity(0.94),
        busyCardStroke: Color.white.opacity(0.09),
        spectrogramStage: Color(red: 0.04, green: 0.045, blue: 0.06),
        spectrogramHeader: Color(red: 0.075, green: 0.082, blue: 0.105),
        spectrogramOverview: Color(red: 0.055, green: 0.06, blue: 0.08),
        consoleToolbar: Color(uiColor: .secondarySystemBackground),
        consoleBackground: Color(red: 0.07, green: 0.08, blue: 0.10),
        headerText: Color.white.opacity(0.48),
        footerText: Color.white.opacity(0.46),
        secondaryText: Color.white.opacity(0.58),
        showAmbientNowPlayingBlur: true,
        showSplashGlow: true,
        coverOutline: .clear
    )

    static let oled = AppTheme(
        appearance: .oled,
        background: .black,
        sheetBackground: .black,
        tabBarBackground: .black,
        tabBarDivider: Color.white.opacity(0.13),
        cardFill: .black,
        cardStroke: Color.white.opacity(0.16),
        cardStrokeWidth: 0.8,
        divider: Color.white.opacity(0.11),
        circleButtonFill: .black,
        circleButtonStroke: Color.white.opacity(0.18),
        secondaryButtonFill: .black,
        highlightedSecondaryFill: .black,
        secondaryButtonStroke: Color.white.opacity(0.20),
        badgeFill: .black,
        badgeStroke: Color.white.opacity(0.17),
        inputFill: .black,
        inputStroke: Color.white.opacity(0.20),
        miniPlayerFill: .black,
        miniPlayerStroke: Color.white.opacity(0.19),
        miniPlayerStrokeWidth: 0.85,
        busyCardFill: .black,
        busyCardStroke: Color.white.opacity(0.22),
        spectrogramStage: .black,
        spectrogramHeader: .black,
        spectrogramOverview: .black,
        consoleToolbar: .black,
        consoleBackground: .black,
        headerText: Color.white.opacity(0.54),
        footerText: Color.white.opacity(0.48),
        secondaryText: Color.white.opacity(0.62),
        showAmbientNowPlayingBlur: false,
        showSplashGlow: false,
        coverOutline: Color.white.opacity(0.09)
    )
}

extension AppAppearance {
    var theme: AppTheme {
        switch self {
        case .standard: return .standard
        case .oled: return .oled
        }
    }
}

// MARK: - Environment

private struct AppThemeKey: EnvironmentKey {
    static let defaultValue: AppTheme = .oled
}

extension EnvironmentValues {
    var appTheme: AppTheme {
        get { self[AppThemeKey.self] }
        set { self[AppThemeKey.self] = newValue }
    }
}

// MARK: - View Modifiers reutilizáveis para modo OLED

extension View {
    /// Aplica fundo preto absoluto + barra de navegação preta pura quando o tema OLED está ativo.
    /// No modo padrão, mantém exatamente o comportamento nativo original.
    @ViewBuilder
    func themedNavigationSurface(_ theme: AppTheme) -> some View {
        if theme.isOLED {
            self
                .background(Color.black.ignoresSafeArea())
                .toolbarBackground(Color.black, for: .navigationBar)
        } else {
            self
        }
    }

    /// Aplica fundo preto absoluto a `List` / `Form` (removendo o fundo cinza elevado do sistema no modo OLED).
    @ViewBuilder
    func themedListSurface(_ theme: AppTheme) -> some View {
        if theme.isOLED {
            self
                .scrollContentBackground(.hidden)
                .background(Color.black.ignoresSafeArea())
                .toolbarBackground(Color.black, for: .navigationBar)
        } else {
            self
        }
    }

    /// Estiliza células/seções de `List` e `Form` com preto puro `#000000` e divisores finos no modo OLED.
    @ViewBuilder
    func themedListRow(_ theme: AppTheme) -> some View {
        if theme.isOLED {
            self
                .listRowBackground(Color.black)
                .listRowSeparatorTint(Color.white.opacity(0.14))
        } else {
            self
        }
    }

    /// Aplica fundo de apresentação (`presentationBackground`) consistente com o tema da sheet.
    @ViewBuilder
    func themedSheetBackground(_ theme: AppTheme, alwaysCustom: Bool = false) -> some View {
        if alwaysCustom || theme.isOLED {
            self.presentationBackground(theme.sheetBackground)
        } else {
            self
        }
    }

    /// Pílula/botão secundário (ex.: Aleatório, DJ, Baixar, chips) com contorno sutil no modo OLED.
    func themedCapsuleControl(_ theme: AppTheme, highlighted: Bool = false) -> some View {
        let fill = highlighted ? theme.highlightedSecondaryFill : theme.secondaryButtonFill
        let stroke = theme.isOLED
            ? (highlighted ? Color.white.opacity(0.32) : theme.secondaryButtonStroke)
            : Color.clear
        return self
            .background(fill, in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(stroke, lineWidth: theme.isOLED ? 0.85 : 0)
            )
    }

    /// Botão circular translúcido no modo padrão / preto puro com hairline no OLED.
    func themedCircleControl(_ theme: AppTheme) -> some View {
        self
            .background(theme.circleButtonFill, in: Circle())
            .overlay(
                Circle()
                    .strokeBorder(theme.circleButtonStroke, lineWidth: theme.isOLED ? 0.8 : 0)
            )
    }
}
