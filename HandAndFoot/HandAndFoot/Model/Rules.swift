import Foundation

/// Every tunable number in the ruleset, in one place. The in-app rules screen is
/// generated from these values so the two can never drift apart.
enum Rules {
    /// Head-to-head uses three decks: 156 cards plus six jokers.
    static let deckCount = 3

    /// Eleven cards to the hand, eleven face down to the foot.
    static let handSize = 11
    static let footSize = 11

    /// A meld is closed once it reaches seven cards.
    static let bookSize = 7

    /// Smallest legal meld.
    static let minimumMeldSize = 3

    /// A meld may never hold more than two wild cards, and never more wilds than
    /// naturals. That makes a three- or four-card meld good for one wild and a
    /// five-card-or-longer meld good for two.
    static let maximumWildsPerMeld = 2

    /// Points a first meld must be worth, by round.
    static let roundMinimums = [50, 90, 120, 150]

    static let cleanBookValue = 500
    static let dirtyBookValue = 300
    static let goingOutBonus = 100

    /// To go out you need at least this many finished books, and you must be in
    /// your foot with an empty hand after a final discard.
    static let cleanBooksToGoOut = 1
    static let dirtyBooksToGoOut = 1

    /// How many cards you draw at the top of a turn.
    static let drawCount = 2

    /// How many cards you scoop up when you take the discard pile.
    static let pileTakeCount = 7

    /// Naturals from your hand that must join the top discard when you take the pile.
    static let pileTakeNaturals = 2

    /// Whether a finished pile of cards is a legal meld.
    static func isLegalMeld(naturals: Int, wilds: Int) -> Bool {
        let total = naturals + wilds
        if total < minimumMeldSize || total > bookSize { return false }
        if wilds > maximumWildsPerMeld { return false }
        return naturals > wilds
    }

    /// Whether a meld can still legally grow to `naturals + wilds`. Same test as
    /// `isLegalMeld` minus the lower bound, because a meld is built up over turns.
    static func isLegalPartialMeld(naturals: Int, wilds: Int) -> Bool {
        let total = naturals + wilds
        if total > bookSize { return false }
        if wilds > maximumWildsPerMeld { return false }
        return naturals > wilds
    }
}
