import Foundation

/// A pile of same-rank cards in front of a player. Wilds stand in for the rank.
struct Meld: Identifiable, Codable, Hashable, Sendable {
    /// Handed out by `GameState.nextMeldID` rather than generated, so that
    /// replaying the same moves from the same position always produces the same
    /// ids. The computer plans on a copy of the game and its moves are then
    /// applied to the real one; without this they would disagree about which
    /// meld a later move in the turn refers to.
    var id: Int
    /// The natural rank the meld is built on. Never a three, never a wild rank.
    var rank: Rank
    var cards: [Card]

    init(id: Int, rank: Rank, cards: [Card]) {
        self.id = id
        self.rank = rank
        self.cards = cards
    }

    var naturalCount: Int {
        return cards.reduce(0) { $0 + ($1.isWild ? 0 : 1) }
    }

    var wildCount: Int {
        return cards.reduce(0) { $0 + ($1.isWild ? 1 : 0) }
    }

    var count: Int { return cards.count }

    /// Seven cards: the meld is a book and takes no more cards.
    var isComplete: Bool { return cards.count >= Rules.bookSize }

    /// No wilds anywhere in the meld.
    var isClean: Bool { return wildCount == 0 }

    /// A finished book with no wilds — the 500-point one.
    var isCleanBook: Bool { return isComplete && isClean }

    /// A finished book that used at least one wild — the 300-point one.
    var isDirtyBook: Bool { return isComplete && !isClean }

    var bookBonus: Int {
        if !isComplete { return 0 }
        return isClean ? Rules.cleanBookValue : Rules.dirtyBookValue
    }

    /// Face value of the cards in the meld, before any book bonus.
    var cardValue: Int {
        return cards.reduce(0) { $0 + $1.meldValue }
    }

    var totalValue: Int { return cardValue + bookBonus }

    /// How many more cards the meld can take before it closes.
    var remainingCapacity: Int { return max(0, Rules.bookSize - cards.count) }

    /// How many more wilds the meld could accept, given its current size.
    func wildHeadroom(addingNaturals extraNaturals: Int = 0) -> Int {
        let naturals = naturalCount + extraNaturals
        var wilds = wildCount
        var headroom = 0
        while Rules.isLegalPartialMeld(naturals: naturals, wilds: wilds + 1) {
            wilds += 1
            headroom += 1
        }
        return headroom
    }

    /// Whether this batch of cards can be laid onto the meld in one go.
    func canAccept(_ incoming: [Card]) -> Bool {
        if incoming.isEmpty { return false }
        if isComplete { return false }
        var naturals = naturalCount
        var wilds = wildCount
        for card in incoming {
            if card.isThree { return false }
            if card.isWild {
                wilds += 1
            } else if card.rank == rank {
                naturals += 1
            } else {
                return false
            }
        }
        return Rules.isLegalPartialMeld(naturals: naturals, wilds: wilds)
    }

    mutating func add(_ incoming: [Card]) {
        cards.append(contentsOf: incoming)
        cards.sort { lhs, rhs in
            if lhs.isWild != rhs.isWild { return !lhs.isWild }
            return lhs.id < rhs.id
        }
    }

    /// Whether a loose set of cards forms a legal standalone meld.
    static func validate(_ cards: [Card]) -> Rank? {
        if cards.isEmpty { return nil }
        var rank: Rank?
        var naturals = 0
        var wilds = 0
        for card in cards {
            if card.isThree { return nil }
            if card.isWild {
                wilds += 1
            } else {
                if let existing = rank, existing != card.rank { return nil }
                rank = card.rank
                naturals += 1
            }
        }
        guard let anchor = rank else { return nil }
        guard Rules.isLegalMeld(naturals: naturals, wilds: wilds) else { return nil }
        return anchor
    }
}
