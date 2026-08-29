import Foundation

enum Seat: Int, Codable, CaseIterable, Sendable {
    case you = 0
    case opponent = 1

    var other: Seat { return self == .you ? .opponent : .you }

    var name: String { return self == .you ? "You" : "Opponent" }
}

enum TurnPhase: String, Codable, Sendable {
    /// The player still owes themselves a draw or a pile pickup.
    case draw
    /// Cards have been drawn; melds and the closing discard are open.
    case play
    /// The round is over and the summary is showing.
    case roundOver
    /// Four rounds are done.
    case gameOver
}

struct PlayerState: Codable, Sendable {
    var seat: Seat
    var hand: [Card] = []
    var foot: [Card] = []
    /// True once the foot has been picked up and become the hand.
    var inFoot: Bool = false
    var melds: [Meld] = []
    /// True once this player has met the round's opening requirement.
    var hasOpened: Bool = false
    /// Points banked in previous rounds.
    var roundScores: [Int] = []

    var totalScore: Int {
        return roundScores.reduce(0, +)
    }

    var cleanBooks: Int {
        return melds.reduce(0) { $0 + ($1.isCleanBook ? 1 : 0) }
    }

    var dirtyBooks: Int {
        return melds.reduce(0) { $0 + ($1.isDirtyBook ? 1 : 0) }
    }

    /// The books requirement for going out, ignoring where the cards are.
    var meetsBookRequirement: Bool {
        return cleanBooks >= Rules.cleanBooksToGoOut && dirtyBooks >= Rules.dirtyBooksToGoOut
    }

    /// The open (unfinished) meld for a rank, if there is one.
    func openMeld(for rank: Rank) -> Meld? {
        return melds.first { $0.rank == rank && !$0.isComplete }
    }

    func index(ofMeld id: Int) -> Int? {
        return melds.firstIndex { $0.id == id }
    }

    /// What the cards still in hand and foot would cost at this moment.
    var penaltyValue: Int {
        let inHand = hand.reduce(0) { $0 + $1.penaltyValue }
        let inFootPile = foot.reduce(0) { $0 + $1.penaltyValue }
        return inHand + inFootPile
    }
}

/// How the round finished, for the summary screen.
struct RoundResult: Codable, Sendable {
    var round: Int
    var wentOut: Seat?
    var stockExhausted: Bool
    var lines: [Seat.RawValue: ScoreLine]

    func line(for seat: Seat) -> ScoreLine {
        return lines[seat.rawValue] ?? ScoreLine()
    }
}

struct ScoreLine: Codable, Sendable {
    var cleanBooks: Int = 0
    var dirtyBooks: Int = 0
    var bookPoints: Int = 0
    var cardPoints: Int = 0
    var goingOutBonus: Int = 0
    var penaltyPoints: Int = 0

    var total: Int {
        return bookPoints + cardPoints + goingOutBonus - penaltyPoints
    }
}

struct GameState: Codable, Sendable {
    var round: Int = 1
    var stock: [Card] = []
    var discardPile: [Card] = []
    var players: [PlayerState] = [PlayerState(seat: .you), PlayerState(seat: .opponent)]
    var turn: Seat = .you
    var phase: TurnPhase = .draw
    /// True once the current player has drawn or taken the pile this turn.
    var hasDrawnThisTurn: Bool = false
    var difficulty: Difficulty = .standard
    /// The opening requirement for each round; its length is the match length.
    var minimums: [Int] = Rules.roundMinimums
    var results: [RoundResult] = []
    /// Seeded so a game can be replayed exactly; also what the tests drive.
    var seed: UInt64 = 0
    /// The next id to hand to a meld. See `Meld.id`.
    var nextMeldID: Int = 0

    var roundCount: Int { return minimums.count }

    var minimumToOpen: Int {
        let index = max(0, min(minimums.count - 1, round - 1))
        return minimums[index]
    }

    var you: PlayerState { return players[Seat.you.rawValue] }
    var opponent: PlayerState { return players[Seat.opponent.rawValue] }

    func player(_ seat: Seat) -> PlayerState {
        return players[seat.rawValue]
    }

    var current: PlayerState { return players[turn.rawValue] }

    var topDiscard: Card? { return discardPile.last }

    var isOver: Bool { return phase == .gameOver }

    var lastResult: RoundResult? { return results.last }
}
