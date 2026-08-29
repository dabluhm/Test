import SwiftUI

struct CardView: View {
    let card: Card
    var metrics: CardMetrics = .hand
    var isSelected: Bool = false
    var isDimmed: Bool = false

    private var ink: Color {
        return card.isRed ? Theme.cardRed : Theme.cardInk
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: metrics.corner, style: .continuous)
                .fill(Theme.cardFace)
            RoundedRectangle(cornerRadius: metrics.corner, style: .continuous)
                .strokeBorder(borderColor, lineWidth: isSelected || card.isWild ? 2 : 1)
            face
        }
        .frame(width: metrics.width, height: metrics.height)
        .opacity(isDimmed ? 0.45 : 1)
        .shadow(color: .black.opacity(isSelected ? 0.4 : 0.22),
                radius: isSelected ? 7 : 2, x: 0, y: isSelected ? 4 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(card.accessibilityName)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private var borderColor: Color {
        if isSelected { return Theme.gold }
        if card.isWild { return Theme.goldDeep.opacity(0.7) }
        return Theme.cardEdge
    }

    @ViewBuilder
    private var face: some View {
        if card.isJoker {
            VStack(spacing: 1) {
                Text("JK")
                    .font(.system(size: metrics.rankSize * 0.8, weight: .heavy, design: .rounded))
                Image(systemName: "star.fill")
                    .font(.system(size: metrics.pipSize * 0.7))
            }
            .foregroundStyle(ink)
        } else {
            VStack(spacing: 0) {
                HStack {
                    Text(card.rank.label)
                        .font(.system(size: metrics.rankSize, weight: .bold, design: .rounded))
                    Spacer(minLength: 0)
                }
                Spacer(minLength: 0)
                HStack {
                    Spacer(minLength: 0)
                    Text(card.suit.symbol)
                        .font(.system(size: metrics.pipSize))
                }
            }
            .foregroundStyle(ink)
            .padding(.horizontal, metrics.width * 0.11)
            .padding(.vertical, metrics.height * 0.06)
        }
    }
}

/// A face-down card, used for the stock and for the opponent's hand and foot.
struct CardBackView: View {
    var metrics: CardMetrics = .pile

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: metrics.corner, style: .continuous)
                .fill(Theme.cardBack)
            RoundedRectangle(cornerRadius: metrics.corner, style: .continuous)
                .strokeBorder(Theme.cardFace.opacity(0.55), lineWidth: 1.5)
                .padding(3)
        }
        .frame(width: metrics.width, height: metrics.height)
        .shadow(color: .black.opacity(0.25), radius: 2, x: 0, y: 1)
    }
}

/// An empty slot, so the stock and discard positions never collapse.
struct CardSlotView: View {
    var metrics: CardMetrics = .pile
    var caption: String?

    var body: some View {
        RoundedRectangle(cornerRadius: metrics.corner, style: .continuous)
            .strokeBorder(Theme.onFeltDim.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            .frame(width: metrics.width, height: metrics.height)
            .overlay {
                if let caption = caption {
                    Text(caption)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Theme.onFeltDim)
                }
            }
    }
}
