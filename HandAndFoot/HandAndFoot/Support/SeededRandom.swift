import Foundation

/// SplitMix64. Small, fast and — the point here — reproducible, so a game can be
/// replayed from its seed and the tests can drive deterministic deals.
struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        self.state = seed == 0 ? 0x9E3779B97F4A7C15 : seed
    }

    mutating func next() -> UInt64 {
        state = state &+ 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    static func newSeed() -> UInt64 {
        return UInt64.random(in: 1 ... UInt64.max)
    }
}
