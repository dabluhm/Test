import Foundation
@testable import HandAndFoot

/// Hands out cards with unique ids so removal-by-id in the engine behaves the
/// way it does with a real shoe.
final class CardFactory {
    private var nextID: Int

    init(startingAt id: Int = 10_000) {
        self.nextID = id
    }

    func card(_ rank: Rank, _ suit: Suit = .spades) -> Card {
        defer { nextID += 1 }
        return Card(id: nextID, rank: rank, suit: suit)
    }

    func cards(_ rank: Rank, count: Int, suit: Suit = .spades) -> [Card] {
        return (0 ..< count).map { _ in card(rank, suit) }
    }

    func joker() -> Card {
        return card(.joker, .hearts)
    }

    private var nextMeldID = 0

    /// Melds need distinct ids, the same as they get from the game state.
    func meld(_ rank: Rank, cards: [Card]) -> Meld {
        defer { nextMeldID += 1 }
        return Meld(id: nextMeldID, rank: rank, cards: cards)
    }

    /// Filler cards that are never wild and never threes, for stocks and feet.
    func filler(_ count: Int) -> [Card] {
        return (0 ..< count).map { _ in card(.nine, .clubs) }
    }
}

enum TestBoard {
    /// A game positioned mid-turn so a single move can be exercised in isolation.
    static func engine(hand: [Card],
                       melds: [Meld] = [],
                       hasOpened: Bool = true,
                       inFoot: Bool = false,
                       foot: [Card]? = nil,
                       phase: TurnPhase = .play,
                       stock: [Card]? = nil,
                       discardPile: [Card] = [],
                       round: Int = 1,
                       opponentHand: [Card]? = nil) -> GameEngine {
        let factory = CardFactory(startingAt: 90_000)
        var state = GameState()
        state.round = round
        state.phase = phase
        state.hasDrawnThisTurn = (phase == .play)
        state.turn = .you
        state.stock = stock ?? factory.filler(40)
        state.discardPile = discardPile
        state.nextMeldID = (melds.map(\.id).max() ?? -1) + 1

        var you = PlayerState(seat: .you)
        you.hand = hand
        you.melds = melds
        you.hasOpened = hasOpened
        you.inFoot = inFoot
        you.foot = inFoot ? [] : (foot ?? factory.filler(Rules.footSize))

        var them = PlayerState(seat: .opponent)
        them.hand = opponentHand ?? factory.filler(11)
        them.foot = factory.filler(Rules.footSize)

        state.players = [you, them]
        return GameEngine(state: state)
    }

    /// A finished book of the given rank, clean or dirty.
    static func book(_ rank: Rank, clean: Bool, factory: CardFactory) -> Meld {
        if clean {
            return factory.meld(rank, cards: factory.cards(rank, count: Rules.bookSize))
        }
        var cards = factory.cards(rank, count: Rules.bookSize - 1)
        cards.append(factory.joker())
        return factory.meld(rank, cards: cards)
    }
}
