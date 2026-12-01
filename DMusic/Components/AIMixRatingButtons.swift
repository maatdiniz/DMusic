import SwiftUI

/// Joinhas de gostei e não gostei de uma faixa dentro de um mix de IA. Tocar de novo no mesmo botão limpa a nota.
struct AIMixRatingButtons: View {
    let mixId: String
    let songId: String
    var size: CGFloat = 40
    private let store = AIMixStore.shared

    var body: some View {
        let rating = store.rating(mixId: mixId, songId: songId)
        HStack(spacing: 0) {
            thumb(value: -1, symbol: "hand.thumbsdown", selected: rating < 0, tint: Color(red: 1.0, green: 0.46, blue: 0.20))
            thumb(value: 1, symbol: "hand.thumbsup", selected: rating > 0, tint: Color(red: 0.14, green: 0.84, blue: 0.46))
        }
    }

    private func thumb(value: Int, symbol: String, selected: Bool, tint: Color) -> some View {
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            store.rate(mixId: mixId, songId: songId, value: value)
        } label: {
            Image(systemName: selected ? "\(symbol).fill" : symbol)
                .font(.system(size: size * 0.45, weight: .semibold))
                .foregroundStyle(selected ? tint : Color.white.opacity(0.62))
                .frame(width: size, height: size)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(value > 0 ? "Gostei" : "Não gostei")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
