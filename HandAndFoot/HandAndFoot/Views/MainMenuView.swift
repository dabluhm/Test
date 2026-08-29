import SwiftUI

struct MainMenuView: View {
    @ObservedObject var model: GameViewModel
    var onResume: () -> Void
    var onStart: (Difficulty, MatchLength) -> Void

    @State private var difficulty: Difficulty = .standard
    @State private var length: MatchLength = .full
    @State private var showRules = false

    var body: some View {
        ZStack {
            Theme.felt.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 22) {
                    header
                    if model.hasResumableGame {
                        resumeCard
                    }
                    optionCard
                    startButton
                    Button("How to play") { showRules = true }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.gold)
                    footer
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 32)
            }
        }
        .sheet(isPresented: $showRules) { RulesView() }
    }

    private var header: some View {
        VStack(spacing: 10) {
            cardFan
            Text("Hand and Foot")
                .font(.system(size: 34, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.onFelt)
            Text("The canasta cousin, head to head against the machine.")
                .font(.system(size: 14))
                .foregroundStyle(Theme.onFeltDim)
                .multilineTextAlignment(.center)
        }
    }

    private struct FanCard: Identifiable {
        let id: Int
        let card: Card
        let angle: Double
        let lift: Double
    }

    private static let fan: [FanCard] = [
        FanCard(id: 0, card: Card(id: -1, rank: .ace, suit: .spades), angle: -11, lift: 6),
        FanCard(id: 1, card: Card(id: -2, rank: .ace, suit: .hearts), angle: -4, lift: 1),
        FanCard(id: 2, card: Card(id: -3, rank: .joker, suit: .hearts), angle: 4, lift: 1),
        FanCard(id: 3, card: Card(id: -4, rank: .king, suit: .clubs), angle: 11, lift: 6)
    ]

    private var cardFan: some View {
        HStack(spacing: -20) {
            ForEach(Self.fan) { entry in
                CardView(card: entry.card, metrics: .pile)
                    .rotationEffect(.degrees(entry.angle))
                    .offset(y: entry.lift)
            }
        }
        .padding(.bottom, 6)
        .accessibilityHidden(true)
    }

    private var resumeCard: some View {
        Button(action: onResume) {
            HStack(spacing: 12) {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(Theme.gold)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Resume game")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.onFelt)
                    Text("Round \(model.state.round) · you \(model.you.totalScore), them \(model.opponent.totalScore)")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.onFeltDim)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.panel.opacity(0.85)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.gold.opacity(0.6), lineWidth: 1))
        }
    }

    private var optionCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            OptionGroup(title: "Opponent") {
                ForEach(Difficulty.allCases) { option in
                    OptionRow(title: option.title,
                              detail: option.blurb,
                              isSelected: difficulty == option) {
                        difficulty = option
                    }
                }
            }
            OptionGroup(title: "Match") {
                ForEach(MatchLength.allCases) { option in
                    OptionRow(title: option.title,
                              detail: option.blurb,
                              isSelected: length == option) {
                        length = option
                    }
                }
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.panel.opacity(0.7)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.panelBorder, lineWidth: 1))
    }

    private var startButton: some View {
        Button {
            onStart(difficulty, length)
        } label: {
            Text(model.hasResumableGame ? "Start a new game" : "Deal")
                .font(.system(size: 17, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.cardInk)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.gold))
        }
    }

    private var footer: some View {
        Text("Three decks · 11 in the hand, 11 in the foot · books of seven")
            .font(.system(size: 11))
            .foregroundStyle(Theme.onFeltDim.opacity(0.8))
            .multilineTextAlignment(.center)
    }
}

private struct OptionGroup<Content: View>: View {
    let title: String
    let content: Content

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Theme.onFeltDim)
            VStack(spacing: 8) { content }
        }
    }
}

private struct OptionRow: View {
    let title: String
    let detail: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 17))
                    .foregroundStyle(isSelected ? Theme.gold : Theme.onFeltDim)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.onFelt)
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.onFeltDim)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}
