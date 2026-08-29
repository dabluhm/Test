import SwiftUI

/// A meld as a fanned stack with a caption that says at a glance how close it is
/// to being a book and whether it is still clean.
struct MeldView: View {
    let meld: Meld
    var isTappable: Bool = false
    var isHighlighted: Bool = false
    var action: (() -> Void)?

    private var statusText: String {
        if meld.isComplete { return meld.isClean ? "Clean book 500" : "Dirty book 300" }
        return "\(meld.count)/\(Rules.bookSize)\(meld.isClean ? " clean" : "")"
    }

    private var statusColor: Color {
        if meld.isCleanBook { return Theme.good }
        if meld.isDirtyBook { return Theme.gold }
        return Theme.onFeltDim
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: -CardMetrics.meld.width * 0.52) {
                ForEach(meld.cards) { card in
                    CardView(card: card, metrics: .meld)
                }
            }
            Text(statusText)
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(statusColor)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Theme.panel.opacity(isHighlighted ? 0.95 : 0.55))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isHighlighted ? Theme.gold : Theme.panelBorder.opacity(0.7),
                              lineWidth: isHighlighted ? 2 : 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onTapGesture {
            if isTappable { action?() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(meld.rank.spokenName)s, \(meld.count) cards, \(statusText)")
        .accessibilityAddTraits(isTappable ? [.isButton] : [])
    }
}

/// The row of melds in front of a player, or a line of text when there are none.
struct MeldRow: View {
    let melds: [Meld]
    var emptyText: String
    var tappableMeldIDs: Set<Int> = []
    var onTap: ((Meld) -> Void)?

    var body: some View {
        if melds.isEmpty {
            HStack {
                Text(emptyText)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.onFeltDim)
                Spacer(minLength: 0)
            }
            .frame(height: 74)
            .padding(.horizontal, 4)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(melds) { meld in
                        MeldView(meld: meld,
                                 isTappable: tappableMeldIDs.contains(meld.id),
                                 isHighlighted: tappableMeldIDs.contains(meld.id),
                                 action: { onTap?(meld) })
                    }
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
            }
            .frame(height: 74)
        }
    }
}
