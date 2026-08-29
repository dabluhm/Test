import SwiftUI

/// The rules as this app enforces them. Every number is read from `Rules`, so the
/// page cannot drift away from the engine.
struct RulesView: View {
    /// The opening requirements of the match being played, so the page describes
    /// the game in front of you rather than the default one.
    var minimums: [Int] = Rules.roundMinimums

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    ForEach(RulesView.sections(minimums: minimums)) { section in
                        RuleSectionView(section: section)
                    }
                    Text("House rules vary a great deal. These are the ones this app plays by.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)
                }
                .padding(20)
            }
            .navigationTitle("How to play")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    struct RuleSection: Identifiable {
        let id: String
        let title: String
        let lines: [String]
    }

    static func sections(minimums: [Int]) -> [RuleSection] {
        let ladder = minimums.map(String.init).joined(separator: ", ")
        let rounds = minimums.count
        return [
            RuleSection(id: "goal", title: "The goal", lines: [
                "Collect sets of matching cards, build them into books of \(Rules.bookSize), and be the first to empty both your hand and your foot.",
                "You play a match of \(rounds) rounds. The higher total after the last round wins."
            ]),
            RuleSection(id: "deal", title: "The deal", lines: [
                "\(Rules.deckCount) decks including jokers, shuffled together.",
                "You get \(Rules.handSize) cards as your hand and \(Rules.footSize) more face down as your foot.",
                "Play the hand first. When it is empty, the foot becomes your hand."
            ]),
            RuleSection(id: "turn", title: "Your turn", lines: [
                "Draw \(Rules.drawCount) cards from the stock.",
                "Or, once you are on the board, claim the discard pile: take the top \(Rules.pileTakeCount) cards and immediately meld the top card with \(Rules.pileTakeNaturals) matching natural cards from your hand.",
                "Lay down as much as you like.",
                "Discard one card to end your turn."
            ]),
            RuleSection(id: "melds", title: "Melds and books", lines: [
                "A meld is \(Rules.minimumMeldSize) or more cards of the same rank. Suits do not matter.",
                "Jokers and twos are wild. A meld may hold at most \(Rules.maximumWildsPerMeld) wilds and must always have more natural cards than wild ones.",
                "At \(Rules.bookSize) cards a meld becomes a book and is closed. A book with no wilds is clean; one with wilds is dirty.",
                "Threes can never be melded."
            ]),
            RuleSection(id: "opening", title: "Getting on the board", lines: [
                "Your first lay-down of a round must be worth at least the round's minimum, counted in card points, and it must be made in one go.",
                "Round minimums: \(ladder).",
                "Until you are on the board you cannot claim the discard pile."
            ]),
            RuleSection(id: "out", title: "Going out", lines: [
                "You must be in your foot, hold at least \(Rules.cleanBooksToGoOut) clean book and \(Rules.dirtyBooksToGoOut) dirty book, play everything but one card, and discard that last card.",
                "Going out is worth \(Rules.goingOutBonus) and ends the round for both players.",
                "If the stock runs out first, the round ends there and nobody gets the bonus."
            ]),
            RuleSection(id: "scoring", title: "Scoring", lines: [
                "Clean book \(Rules.cleanBookValue) · dirty book \(Rules.dirtyBookValue) · going out \(Rules.goingOutBonus).",
                "Melded cards count for you: joker 50, two 20, ace 20, king down to eight 10, seven down to four 5.",
                "Cards left in your hand or foot count against you at the same values.",
                "A red three left behind costs 300. A black three costs 5."
            ])
        ]
    }
}

private struct RuleSectionView: View {
    let section: RulesView.RuleSection

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(section.title)
                .font(.system(size: 18, weight: .bold, design: .rounded))
            ForEach(Array(section.lines.indices), id: \.self) { index in
                HStack(alignment: .top, spacing: 8) {
                    Circle()
                        .fill(Theme.goldDeep)
                        .frame(width: 5, height: 5)
                        .padding(.top, 7)
                    Text(section.lines[index])
                        .font(.system(size: 14))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
