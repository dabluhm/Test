import Foundation

/// The four suits. Jokers are dealt a suit too, purely so one of each pair reads
/// red and the other black on the table; nothing in the rules looks at it.
enum Suit: String, Codable, CaseIterable, Sendable {
    case clubs
    case diamonds
    case hearts
    case spades

    var symbol: String {
        switch self {
        case .clubs: return "\u{2663}"
        case .diamonds: return "\u{2666}"
        case .hearts: return "\u{2665}"
        case .spades: return "\u{2660}"
        }
    }

    var isRed: Bool {
        return self == .diamonds || self == .hearts
    }
}

/// Ranks, ordered by their raw value. Jokers sit above the ace so that a single
/// `Int` orders everything.
enum Rank: Int, Codable, CaseIterable, Comparable, Sendable {
    case two = 2
    case three
    case four
    case five
    case six
    case seven
    case eight
    case nine
    case ten
    case jack
    case queen
    case king
    case ace
    case joker

    static func < (lhs: Rank, rhs: Rank) -> Bool {
        return lhs.rawValue < rhs.rawValue
    }

    /// Ranks that appear in a standard 52-card deck, low to high.
    static let standard: [Rank] = [
        .two, .three, .four, .five, .six, .seven, .eight,
        .nine, .ten, .jack, .queen, .king, .ace
    ]

    var label: String {
        switch self {
        case .two: return "2"
        case .three: return "3"
        case .four: return "4"
        case .five: return "5"
        case .six: return "6"
        case .seven: return "7"
        case .eight: return "8"
        case .nine: return "9"
        case .ten: return "10"
        case .jack: return "J"
        case .queen: return "Q"
        case .king: return "K"
        case .ace: return "A"
        case .joker: return "JK"
        }
    }

    var spokenName: String {
        switch self {
        case .two: return "two"
        case .three: return "three"
        case .four: return "four"
        case .five: return "five"
        case .six: return "six"
        case .seven: return "seven"
        case .eight: return "eight"
        case .nine: return "nine"
        case .ten: return "ten"
        case .jack: return "jack"
        case .queen: return "queen"
        case .king: return "king"
        case .ace: return "ace"
        case .joker: return "joker"
        }
    }
}

/// One physical card. `id` is unique across every deck in play, so identical
/// rank/suit pairs from different decks stay distinguishable to SwiftUI.
struct Card: Identifiable, Hashable, Codable, Sendable {
    let id: Int
    let rank: Rank
    let suit: Suit

    var isJoker: Bool { return rank == .joker }

    /// Jokers and twos substitute for any rank.
    var isWild: Bool { return rank == .joker || rank == .two }

    /// Threes are never melded: red ones are a penalty, black ones are dead weight.
    var isThree: Bool { return rank == .three }

    var isRedThree: Bool { return isThree && suit.isRed }

    var isBlackThree: Bool { return isThree && !suit.isRed }

    /// A card that can anchor a meld: neither wild nor a three.
    var isNatural: Bool { return !isWild && !isThree }

    var isRed: Bool { return suit.isRed }

    /// What the card is worth once it is face up in a meld.
    var meldValue: Int {
        switch rank {
        case .joker: return 50
        case .two, .ace: return 20
        case .eight, .nine, .ten, .jack, .queen, .king: return 10
        case .four, .five, .six, .seven: return 5
        case .three: return 0
        }
    }

    /// What the card costs you if it is still in your hand or foot when the round ends.
    var penaltyValue: Int {
        if isRedThree { return 300 }
        if isThree { return 5 }
        return meldValue
    }

    /// Sort order for a player's hand: naturals low to high, then threes, then wilds.
    var sortKey: Int {
        if isWild { return 3_000 + rank.rawValue }
        if isThree { return 2_000 }
        return 1_000 + rank.rawValue
    }

    var displayName: String {
        if isJoker { return "Joker" }
        return "\(rank.label)\(suit.symbol)"
    }

    var accessibilityName: String {
        if isJoker { return suit.isRed ? "red joker" : "black joker" }
        return "\(rank.spokenName) of \(suit.rawValue)"
    }
}

extension Card {
    /// Builds `deckCount` full decks, each 52 cards plus a red and a black joker.
    static func shoe(deckCount: Int) -> [Card] {
        var cards: [Card] = []
        cards.reserveCapacity(deckCount * 54)
        var nextID = 0
        for _ in 0 ..< deckCount {
            for suit in Suit.allCases {
                for rank in Rank.standard {
                    cards.append(Card(id: nextID, rank: rank, suit: suit))
                    nextID += 1
                }
            }
            cards.append(Card(id: nextID, rank: .joker, suit: .hearts))
            nextID += 1
            cards.append(Card(id: nextID, rank: .joker, suit: .spades))
            nextID += 1
        }
        return cards
    }
}
