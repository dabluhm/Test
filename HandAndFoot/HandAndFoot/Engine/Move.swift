import Foundation

/// Everything a player can do on their turn. The human taps them out; the
/// computer plans a whole turn's worth and the table replays them one by one.
enum Move: Equatable, Sendable {
    /// Take the top two cards of the stock.
    case draw
    /// Take the top seven of the discard pile, melding the top card with these
    /// two naturals from hand.
    case takePile(naturals: [Card])
    /// Lay cards down: new melds, additions to open melds, or both.
    case play(cards: [Card], targetMeldID: Int?)
    /// Close the turn.
    case discard(Card)

    var isDrawPhaseMove: Bool {
        switch self {
        case .draw, .takePile: return true
        case .play, .discard: return false
        }
    }
}

enum MoveError: Error, LocalizedError, Equatable {
    case notYourTurn
    case roundNotInPlay
    case alreadyDrew
    case mustDrawFirst
    case stockExhausted
    case cardNotInHand
    case emptySelection
    case threesCannotBeMelded
    case meldTooSmall(Rank)
    case tooManyWilds
    case wildHasNowhereToGo
    case meldFull(Rank)
    case openingRequirement(needed: Int, offered: Int)
    case cannotEmptyHand
    case wouldStrandLastCard
    case cannotGoOutYet
    case pileUnavailable(String)

    var errorDescription: String? {
        switch self {
        case .notYourTurn:
            return "It is not your turn."
        case .roundNotInPlay:
            return "The round is not in play."
        case .alreadyDrew:
            return "You have already drawn this turn."
        case .mustDrawFirst:
            return "Draw two cards first."
        case .stockExhausted:
            return "The stock is empty."
        case .cardNotInHand:
            return "That card is not in your hand."
        case .emptySelection:
            return "Select some cards first."
        case .threesCannotBeMelded:
            return "Threes can never be melded."
        case .meldTooSmall(let rank):
            return "A meld of \(rank.spokenName)s needs three cards, and at least two of them natural."
        case .tooManyWilds:
            return "A meld can hold at most two wild cards, and never more wilds than naturals."
        case .wildHasNowhereToGo:
            return "There is no meld that wild card can join."
        case .meldFull(let rank):
            return "The \(rank.spokenName)s are already a finished book."
        case .openingRequirement(let needed, let offered):
            return "Your first meld this round must be worth \(needed). That is worth \(offered)."
        case .cannotEmptyHand:
            return "Keep a card back to discard — you cannot play your hand empty."
        case .wouldStrandLastCard:
            return "Play one fewer card. You would be left holding a card you are not yet allowed to discard."
        case .cannotGoOutYet:
            return "You need a clean book and a dirty book before you can go out."
        case .pileUnavailable(let reason):
            return reason
        }
    }
}
