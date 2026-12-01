import SwiftUI

extension Color {
    /// Azul padrão do app (mesmo da Modo DJ, do carregamento e da abertura).
    static let appBlue = Color(red: 0.04, green: 0.52, blue: 1.0)
}

/// Gêneros do plano como etiquetas coloridas com a cor de cada família.
struct AIMixFamilyChips: View {
    let families: [GenreFamily]

    var body: some View {
        if families.isEmpty {
            chip("Qualquer gênero", tint: .appBlue)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 6)], alignment: .leading, spacing: 6) {
                ForEach(families) { chip($0.rawValue, tint: $0.tint) }
            }
        }
    }

    private func chip(_ title: String, tint: Color) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(tint)
            .lineLimit(1)
            .padding(.vertical, 4).padding(.horizontal, 9)
            .background(tint.opacity(0.16), in: Capsule())
            .overlay(Capsule().strokeBorder(tint.opacity(0.4), lineWidth: 0.75))
    }
}

/// Linha de informação com ícone discreto colorido.
struct AIMixFactRow<Content: View>: View {
    let icon: String
    var tint: Color = .appBlue
    @ViewBuilder var content: () -> Content

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 18)
            content()
        }
    }
}

/// Faixa de energia pedida, em texto.
func aiMixEnergyText(min lo: Double, max hi: Double) -> String {
    if lo <= 0.02 && hi >= 0.98 { return "Qualquer energia" }
    return "Energia de \(Int((lo * 100).rounded())) a \(Int((hi * 100).rounded())) em 100"
}

/// Contagem de avaliações e faixas já tocadas, com ícones no lugar de símbolos de texto.
struct AIMixCounts: View {
    let liked: Int
    let disliked: Int
    var played: Int? = nil

    var body: some View {
        HStack(spacing: 10) {
            count("hand.thumbsup.fill", liked, tint: Color(red: 0.14, green: 0.84, blue: 0.46), label: "gostei")
            count("hand.thumbsdown.fill", disliked, tint: Color(red: 1.0, green: 0.46, blue: 0.20), label: "não gostei")
            if let played { count("play.circle.fill", played, tint: .appBlue, label: "tocadas") }
        }
    }

    private func count(_ symbol: String, _ value: Int, tint: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(tint)
            Text("\(value)").font(.caption.monospacedDigit().weight(.semibold))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(value) \(label)")
    }
}

/// Botão principal das telas de IA: azul do app com texto branco.
struct AIMixPrimaryButtonStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .foregroundStyle(.white)
            .background(Color.appBlue, in: Capsule())
    }
}

extension View {
    func aiMixPrimaryButton() -> some View { modifier(AIMixPrimaryButtonStyle()) }
}
