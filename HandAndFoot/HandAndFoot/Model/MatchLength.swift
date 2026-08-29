import Foundation

/// A full match is the traditional four rounds. A quick match keeps the shape —
/// an easy opening round and a demanding one — in half the time.
enum MatchLength: String, Codable, CaseIterable, Identifiable, Sendable {
    case quick
    case full

    var id: String { return rawValue }

    var minimums: [Int] {
        switch self {
        case .quick: return [Rules.roundMinimums[0], Rules.roundMinimums[2]]
        case .full: return Rules.roundMinimums
        }
    }

    var title: String {
        switch self {
        case .quick: return "Quick"
        case .full: return "Full"
        }
    }

    var blurb: String {
        switch self {
        case .quick: return "Two rounds, opening at 50 then 120."
        case .full: return "Four rounds, opening at 50, 90, 120 then 150."
        }
    }
}
