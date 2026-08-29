import SwiftUI

struct GameView: View {
    @ObservedObject var model: GameViewModel
    var onExit: () -> Void

    var body: some View {
        ZStack {
            Theme.felt.ignoresSafeArea()
            VStack(spacing: 8) {
                ScoreHeader(model: model, onExit: onExit)
                OpponentStrip(model: model)
                TableCenter(model: model)
                MessageBar(model: model)
                YourMeldsSection(model: model)
                Spacer(minLength: 0)
                HandStrip(model: model)
                ActionBar(model: model)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 6)
        }
        .onAppear { model.startOpponentTurnIfNeeded() }
        .sheet(item: $model.activeSheet) { sheet in
            switch sheet {
            case .roundSummary:
                RoundSummaryView(model: model)
            case .rules:
                RulesView(minimums: model.state.minimums)
            }
        }
    }
}

// MARK: - Header

private struct ScoreHeader: View {
    @ObservedObject var model: GameViewModel
    var onExit: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onExit) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.onFelt)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(Theme.panel.opacity(0.7)))
            }
            .accessibilityLabel("Back to the menu")

            VStack(alignment: .leading, spacing: 1) {
                Text("Round \(model.state.round) of \(model.state.roundCount)")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.onFelt)
                Text(model.you.hasOpened ? "You are on the board" : "Open with \(model.state.minimumToOpen)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(model.you.hasOpened ? Theme.onFeltDim : Theme.gold)
            }

            Spacer(minLength: 0)

            ScoreChip(title: "You", value: model.you.totalScore, isLeading: model.you.totalScore >= model.opponent.totalScore)
            ScoreChip(title: "Them", value: model.opponent.totalScore, isLeading: model.opponent.totalScore >= model.you.totalScore)

            Button {
                model.activeSheet = .rules
            } label: {
                Image(systemName: "questionmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.onFelt)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(Theme.panel.opacity(0.7)))
            }
            .accessibilityLabel("Rules")
        }
    }
}

private struct ScoreChip: View {
    let title: String
    let value: Int
    let isLeading: Bool

    var body: some View {
        VStack(spacing: 0) {
            Text(title.uppercased())
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(Theme.onFeltDim)
            Text("\(value)")
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .foregroundStyle(isLeading ? Theme.gold : Theme.onFelt)
        }
        .frame(minWidth: 46)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.panel.opacity(0.7)))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Opponent

private struct OpponentStrip: View {
    @ObservedObject var model: GameViewModel

    private var status: String {
        let player = model.opponent
        let location = player.inFoot ? "in the foot" : "in the hand"
        return "\(player.hand.count) cards \(location) · \(player.cleanBooks) clean · \(player.dirtyBooks) dirty"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: "cpu")
                    .font(.system(size: 12, weight: .semibold))
                Text("Opponent")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                Text(status)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.onFeltDim)
                Spacer(minLength: 0)
                if model.isOpponentThinking {
                    ProgressView()
                        .tint(Theme.gold)
                        .scaleEffect(0.7)
                }
            }
            .foregroundStyle(Theme.onFelt)

            MeldRow(melds: model.opponent.melds, emptyText: "No melds yet.")
        }
    }
}

// MARK: - Centre of the table

private struct TableCenter: View {
    @ObservedObject var model: GameViewModel

    var body: some View {
        HStack(spacing: 18) {
            VStack(spacing: 4) {
                if model.state.stock.isEmpty {
                    CardSlotView(caption: "empty")
                } else {
                    CardBackView()
                }
                Text("Stock \(model.state.stock.count)")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Theme.onFeltDim)
            }

            VStack(spacing: 4) {
                if let top = model.state.topDiscard {
                    CardView(card: top, metrics: .pile)
                } else {
                    CardSlotView(caption: "empty")
                }
                Text("Pile \(model.state.discardPile.count)")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Theme.onFeltDim)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(model.isYourTurn ? "Your turn" : "Opponent's turn")
                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                    .foregroundStyle(model.isYourTurn ? Theme.gold : Theme.onFeltDim)
                Text(model.you.inFoot ? "You are in your foot." : "Foot: \(model.you.foot.count) cards, face down.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.onFeltDim)
                Text("\(model.you.cleanBooks) clean · \(model.you.dirtyBooks) dirty book\(model.you.dirtyBooks == 1 ? "" : "s")")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.onFeltDim)
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Message line

private struct MessageBar: View {
    @ObservedObject var model: GameViewModel

    private var text: String {
        if let message = model.message { return message }
        if !model.isYourTurn { return "Watching the opponent play." }
        switch model.state.phase {
        case .draw:
            return "Draw two cards, or claim the pile if you can."
        case .play:
            if model.selection.isEmpty {
                return "Tap cards to select, then lay them down or discard one."
            }
            if let value = model.selectionValue {
                return "Selected: \(value) points."
            }
            return "That selection does not form a meld."
        default:
            return ""
        }
    }

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(model.messageIsError ? Theme.danger : Theme.onFeltDim)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 16)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .animation(.easeInOut(duration: 0.2), value: text)
    }
}

// MARK: - Your melds

private struct YourMeldsSection: View {
    @ObservedObject var model: GameViewModel

    private var tappable: Set<Int> {
        guard !model.selection.isEmpty else { return [] }
        var ids: Set<Int> = []
        for meld in model.you.melds where model.canPlaySelection(into: meld) {
            ids.insert(meld.id)
        }
        return ids
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "person.fill")
                    .font(.system(size: 12, weight: .semibold))
                Text("Your melds")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                Spacer(minLength: 0)
                if !tappable.isEmpty {
                    Text("Tap a highlighted meld to add")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.gold)
                }
            }
            .foregroundStyle(Theme.onFelt)

            MeldRow(melds: model.you.melds,
                    emptyText: "Nothing down yet. Your opening meld must be worth \(model.state.minimumToOpen).",
                    tappableMeldIDs: tappable,
                    onTap: { meld in model.playSelection(into: meld) })
        }
    }
}

// MARK: - Hand

private struct HandStrip: View {
    @ObservedObject var model: GameViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(model.you.inFoot ? "Your foot" : "Your hand")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                Text("\(model.you.hand.count) cards")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.onFeltDim)
                Spacer(minLength: 0)
                if !model.selection.isEmpty {
                    Button("Clear") { model.clearSelection() }
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.gold)
                }
            }
            .foregroundStyle(Theme.onFelt)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: -18) {
                    ForEach(model.you.hand) { card in
                        CardView(card: card,
                                 metrics: .hand,
                                 isSelected: model.selection.contains(card.id))
                            .offset(y: model.selection.contains(card.id) ? -10 : 0)
                            .onTapGesture { model.toggle(card) }
                            .zIndex(model.selection.contains(card.id) ? 1 : 0)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 12)
                .padding(.bottom, 4)
                .animation(.spring(response: 0.25, dampingFraction: 0.75), value: model.selection)
            }
            .frame(height: 96)
        }
    }
}

// MARK: - Actions

private struct ActionBar: View {
    @ObservedObject var model: GameViewModel

    var body: some View {
        HStack(spacing: 8) {
            if !model.isYourTurn || model.isOpponentThinking {
                Text("Opponent is playing…")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.onFeltDim)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
            } else if model.state.phase == .draw {
                TableButton(title: "Draw two", systemImage: "square.stack.3d.up.fill", kind: .primary,
                            isEnabled: model.canDraw) {
                    model.draw()
                }
                if let claim = model.pileClaim, let anchor = claim.first {
                    TableButton(title: "Take pile (\(model.state.discardPile.count))",
                                systemImage: "tray.and.arrow.up.fill",
                                kind: .secondary,
                                isEnabled: true) {
                        model.takePile()
                    }
                    .accessibilityHint("Melds the top card with your two \(anchor.rank.spokenName)s")
                }
            } else {
                TableButton(title: layDownTitle, systemImage: "rectangle.stack.badge.plus", kind: .primary,
                            isEnabled: model.canPlaySelection) {
                    model.playSelection()
                }
                TableButton(title: model.isGoingOutNext ? "Go out" : "Discard",
                            systemImage: model.isGoingOutNext ? "flag.checkered" : "arrow.down.circle.fill",
                            kind: model.isGoingOutNext ? .primary : .secondary,
                            isEnabled: model.canDiscardSelection) {
                    model.discardSelection()
                }
            }
        }
        .frame(height: 46)
    }

    private var layDownTitle: String {
        if let value = model.selectionValue, model.canPlaySelection {
            return "Lay down \(value)"
        }
        return "Lay down"
    }
}

private struct TableButton: View {
    enum Kind { case primary, secondary }

    let title: String
    let systemImage: String
    let kind: Kind
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: .semibold))
                Text(title)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .foregroundStyle(kind == .primary ? Theme.cardInk : Theme.onFelt)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(kind == .primary ? Theme.gold : Theme.panel.opacity(0.85))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(kind == .primary ? Color.clear : Theme.panelBorder, lineWidth: 1)
            )
        }
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.4)
    }
}
