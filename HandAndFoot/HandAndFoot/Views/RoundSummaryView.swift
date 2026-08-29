import SwiftUI

struct RoundSummaryView: View {
    @ObservedObject var model: GameViewModel

    private var result: RoundResult? { return model.state.lastResult }

    var body: some View {
        VStack(spacing: 0) {
            header
            if let result = result {
                ScrollView {
                    VStack(spacing: 14) {
                        ScoreCard(title: "You", line: result.line(for: .you), wentOut: result.wentOut == .you)
                        ScoreCard(title: "Opponent", line: result.line(for: .opponent), wentOut: result.wentOut == .opponent)
                        runningTotals
                    }
                    .padding(20)
                }
            }
            continueButton
        }
        .background(Theme.felt.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(true)
    }

    private var header: some View {
        VStack(spacing: 4) {
            Text("Round \(result?.round ?? model.state.round)")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Theme.onFeltDim)
            Text(headline)
                .font(.system(size: 22, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.onFelt)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 24)
        .padding(.horizontal, 20)
    }

    private var headline: String {
        guard let result = result else { return "Round over" }
        if result.stockExhausted { return "The stock ran out" }
        switch result.wentOut {
        case .you: return "You went out"
        case .opponent: return "The opponent went out"
        case nil: return "Round over"
        }
    }

    private var runningTotals: some View {
        HStack {
            Text("Match")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Theme.onFeltDim)
            Spacer(minLength: 0)
            Text("You \(model.you.totalScore)")
                .foregroundStyle(model.you.totalScore >= model.opponent.totalScore ? Theme.gold : Theme.onFelt)
            Text("·").foregroundStyle(Theme.onFeltDim)
            Text("Them \(model.opponent.totalScore)")
                .foregroundStyle(model.opponent.totalScore >= model.you.totalScore ? Theme.gold : Theme.onFelt)
        }
        .font(.system(size: 15, weight: .bold, design: .rounded))
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.panel.opacity(0.7)))
    }

    private var continueButton: some View {
        Button {
            model.continueAfterRound()
        } label: {
            Text(model.state.round >= model.state.roundCount ? "See the final result" : "Next round")
                .font(.system(size: 16, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.cardInk)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Theme.gold))
        }
        .padding(20)
    }
}

private struct ScoreCard: View {
    let title: String
    let line: ScoreLine
    let wentOut: Bool

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(title)
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.onFelt)
                if wentOut {
                    Text("went out")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Theme.cardInk)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Theme.gold))
                }
                Spacer(minLength: 0)
                Text("\(line.total)")
                    .font(.system(size: 20, weight: .heavy, design: .rounded))
                    .foregroundStyle(line.total >= 0 ? Theme.good : Theme.danger)
            }
            row("Books", "\(line.cleanBooks) clean · \(line.dirtyBooks) dirty", line.bookPoints)
            row("Cards melded", nil, line.cardPoints)
            if line.goingOutBonus > 0 {
                row("Going out", nil, line.goingOutBonus)
            }
            row("Left in hand and foot", nil, -line.penaltyPoints)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.panel.opacity(0.7)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.panelBorder, lineWidth: 1))
    }

    private func row(_ label: String, _ detail: String?, _ value: Int) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(Theme.onFeltDim)
            if let detail = detail {
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.onFeltDim.opacity(0.8))
            }
            Spacer(minLength: 0)
            Text(value > 0 ? "+\(value)" : "\(value)")
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(value < 0 ? Theme.danger : Theme.onFelt)
        }
    }
}
