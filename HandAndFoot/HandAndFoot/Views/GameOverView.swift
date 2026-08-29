import SwiftUI

struct GameOverView: View {
    @ObservedObject var model: GameViewModel
    var onPlayAgain: () -> Void
    var onMenu: () -> Void

    private var youWon: Bool { return model.you.totalScore > model.opponent.totalScore }
    private var isDraw: Bool { return model.you.totalScore == model.opponent.totalScore }

    var body: some View {
        ZStack {
            Theme.felt.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 20) {
                    Image(systemName: isDraw ? "equal.circle.fill" : (youWon ? "crown.fill" : "cpu"))
                        .font(.system(size: 48))
                        .foregroundStyle(Theme.gold)
                        .padding(.top, 40)

                    Text(headline)
                        .font(.system(size: 30, weight: .heavy, design: .rounded))
                        .foregroundStyle(Theme.onFelt)

                    Text("\(model.you.totalScore) — \(model.opponent.totalScore)")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.onFeltDim)

                    roundTable

                    VStack(spacing: 10) {
                        Button(action: onPlayAgain) {
                            Text("Play again")
                                .font(.system(size: 16, weight: .heavy, design: .rounded))
                                .foregroundStyle(Theme.cardInk)
                                .frame(maxWidth: .infinity)
                                .frame(height: 50)
                                .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Theme.gold))
                        }
                        Button(action: onMenu) {
                            Text("Back to the menu")
                                .font(.system(size: 15, weight: .semibold, design: .rounded))
                                .foregroundStyle(Theme.onFelt)
                                .frame(maxWidth: .infinity)
                                .frame(height: 46)
                                .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Theme.panel.opacity(0.8)))
                        }
                    }
                }
                .padding(24)
            }
        }
    }

    private var headline: String {
        if isDraw { return "Dead heat" }
        return youWon ? "You win" : "The machine wins"
    }

    private var roundTable: some View {
        VStack(spacing: 8) {
            HStack {
                Text("ROUND").frame(width: 60, alignment: .leading)
                Spacer(minLength: 0)
                Text("YOU").frame(width: 66, alignment: .trailing)
                Text("THEM").frame(width: 66, alignment: .trailing)
            }
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(Theme.onFeltDim)

            ForEach(Array(model.you.roundScores.indices), id: \.self) { index in
                HStack {
                    Text("\(index + 1)").frame(width: 60, alignment: .leading)
                    Spacer(minLength: 0)
                    Text("\(model.you.roundScores[index])").frame(width: 66, alignment: .trailing)
                    Text("\(scoreForOpponent(at: index))").frame(width: 66, alignment: .trailing)
                }
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.onFelt)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.panel.opacity(0.7)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.panelBorder, lineWidth: 1))
    }

    private func scoreForOpponent(at index: Int) -> Int {
        let scores = model.opponent.roundScores
        guard index < scores.count else { return 0 }
        return scores[index]
    }
}
