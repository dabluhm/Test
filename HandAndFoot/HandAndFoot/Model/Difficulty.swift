import Foundation

/// The three settings differ in three measured ways: whether they raid the
/// discard pile, how long they sit on wild cards, and how cheaply they will
/// claim the pile. Those knobs were tuned by simulation until the ladder came
/// out monotonic — sharp beats standard about two games in three, and standard
/// beats casual about six in seven.
enum Difficulty: String, Codable, CaseIterable, Identifiable, Sendable {
    case casual
    case standard
    case sharp

    var id: String { return rawValue }

    var title: String {
        switch self {
        case .casual: return "Casual"
        case .standard: return "Standard"
        case .sharp: return "Sharp"
        }
    }

    var blurb: String {
        switch self {
        case .casual:
            return "Never takes the discard pile and sits on its wild cards far too long."
        case .standard:
            return "Takes a worthwhile pile, spends wilds to finish books, and races you to go out."
        case .sharp:
            return "Claims the pile on the slightest excuse and spends every wild where it scores."
        }
    }

    /// Whether the opponent will claim the discard pile at all.
    var takesDiscardPile: Bool {
        return self != .casual
    }

    /// How many cards the pile must hold before the claim is worth making.
    var pileThreshold: Int {
        switch self {
        case .casual: return .max
        case .standard: return 5
        case .sharp: return 3
        }
    }

    /// Wild cards held back rather than spent on a meld that is not yet a book.
    /// Hoarding measurably loses games, so only the weak setting does much of it.
    var wildReserve: Int {
        switch self {
        case .casual: return 2
        case .standard: return 1
        case .sharp: return 0
        }
    }
}
