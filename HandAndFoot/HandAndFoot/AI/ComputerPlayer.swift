import Foundation

/// Plans a whole turn on a throwaway copy of the game and hands back the moves
/// that produced it, so the table can replay them at a watchable pace and never
/// has to trust the planner: every move was legal when it was made.
struct ComputerPlayer {
    let difficulty: Difficulty

    init(difficulty: Difficulty) {
        self.difficulty = difficulty
    }

    func planTurn(from engine: GameEngine) -> [Move] {
        var sim = engine
        let seat = sim.state.turn
        var moves: [Move] = []

        guard sim.state.phase == .draw else { return moves }

        if difficulty.takesDiscardPile,
           let naturals = sim.pileTakeNaturals(for: seat),
           wantsPile(in: sim, seat: seat),
           (try? sim.takeDiscardPile(using: naturals)) != nil {
            moves.append(.takePile(naturals: naturals))
        } else {
            guard (try? sim.drawFromStock()) != nil else { return moves }
            moves.append(.draw)
        }

        // Bounded so a planner bug can never hang a turn.
        var steps = 0
        while steps < 40, sim.state.phase == .play {
            steps += 1
            guard let move = nextPlay(in: sim, seat: seat) else { break }
            guard (try? sim.apply(move)) != nil else { break }
            moves.append(move)
        }

        if sim.state.phase == .play, let card = chooseDiscard(in: sim, seat: seat) {
            if (try? sim.discard(card)) != nil {
                moves.append(.discard(card))
            }
        }
        return moves
    }

    // MARK: - Taking the pile

    private func wantsPile(in engine: GameEngine, seat: Seat) -> Bool {
        guard let top = engine.state.topDiscard else { return false }
        let player = engine.state.player(seat)
        // Racing to go out, or too late to use them: seven more cards is a
        // liability rather than a prize.
        if player.inFoot && player.meetsBookRequirement { return false }
        if player.inFoot && player.hand.count <= 6 { return false }
        if engine.state.stock.count < 12 { return false }
        if engine.state.discardPile.count >= difficulty.pileThreshold { return true }
        if let open = player.openMeld(for: top.rank), open.count + 3 >= Rules.bookSize { return true }
        return false
    }

    // MARK: - Melding

    private func nextPlay(in engine: GameEngine, seat: Seat) -> Move? {
        let player = engine.state.player(seat)
        if !player.hasOpened {
            return openingPlay(in: engine, seat: seat)
        }
        return followUpPlay(in: engine, seat: seat)
    }

    /// Ranks in hand that could anchor a meld, most cards first.
    private func naturalGroups(_ hand: [Card]) -> [(rank: Rank, cards: [Card])] {
        var grouped: [Rank: [Card]] = [:]
        for card in hand where card.isNatural {
            grouped[card.rank, default: []].append(card)
        }
        return grouped
            .map { (rank: $0.key, cards: $0.value) }
            .sorted { lhs, rhs in
                if lhs.cards.count != rhs.cards.count { return lhs.cards.count > rhs.cards.count }
                return lhs.rank.rawValue > rhs.rank.rawValue
            }
    }

    private func wilds(_ hand: [Card]) -> [Card] {
        return hand.filter { $0.isWild }.sorted { $0.meldValue < $1.meldValue }
    }

    /// The opening lay-down has to clear the round minimum in one action, so it is
    /// assembled whole: natural melds first, then wild-assisted pairs if needed.
    private func openingPlay(in engine: GameEngine, seat: Seat) -> Move? {
        let player = engine.state.player(seat)
        let target = engine.state.minimumToOpen
        let groups = naturalGroups(player.hand)
        var spareWilds = wilds(player.hand)

        var chosen: [Card] = []
        var value = 0

        // Whole natural sets, richest first.
        let naturalCandidates = groups
            .filter { $0.cards.count >= Rules.minimumMeldSize }
            .sorted { lhs, rhs in
                let lv = lhs.cards.prefix(Rules.bookSize).reduce(0) { $0 + $1.meldValue }
                let rv = rhs.cards.prefix(Rules.bookSize).reduce(0) { $0 + $1.meldValue }
                if lv != rv { return lv > rv }
                return lhs.rank.rawValue > rhs.rank.rawValue
            }
        for candidate in naturalCandidates where value < target {
            let cards = Array(candidate.cards.prefix(Rules.bookSize))
            chosen.append(contentsOf: cards)
            value += cards.reduce(0) { $0 + $1.meldValue }
        }

        if value < target {
            let pairs = groups
                .filter { $0.cards.count == 2 }
                .sorted { $0.rank.rawValue > $1.rank.rawValue }
            for pair in pairs where value < target {
                guard !spareWilds.isEmpty else { break }
                let wild = spareWilds.removeFirst()
                chosen.append(contentsOf: pair.cards)
                chosen.append(wild)
                value += pair.cards.reduce(0) { $0 + $1.meldValue } + wild.meldValue
            }
            // Still short: throw a spare wild onto a set that is already going down.
            while value < target, !spareWilds.isEmpty, !chosen.isEmpty {
                let wild = spareWilds.removeFirst()
                let trial = chosen + [wild]
                guard engine.canPlay(cards: trial, for: seat) else { break }
                chosen = trial
                value += wild.meldValue
            }
        }

        guard value >= target, !chosen.isEmpty else { return nil }
        guard engine.canPlay(cards: chosen, for: seat) else { return nil }
        return .play(cards: chosen, targetMeldID: nil)
    }

    /// A play the planner is considering, with a score that ranks it against the
    /// others available this turn.
    private struct PlayCandidate {
        let cards: [Card]
        let target: Int?
        let score: Int
    }

    /// One improvement at a time, best first, so each is re-checked against the
    /// board it actually lands on.
    private func followUpPlay(in engine: GameEngine, seat: Seat) -> Move? {
        let player = engine.state.player(seat)
        let hand = player.hand
        let groups = naturalGroups(hand)
        let spareWilds = wilds(hand)
        // Wilds are worth hoarding early and worth spending once the foot is in
        // play or the stock is nearly gone: a wild left in hand scores nothing.
        var reserve = difficulty.wildReserve
        if player.inFoot && player.hand.count <= 10 { reserve = 0 }
        if engine.state.stock.count < 25 { reserve = 0 }
        let needsDirtyBook = player.dirtyBooks < Rules.dirtyBooksToGoOut
        let needsCleanBook = player.cleanBooks < Rules.cleanBooksToGoOut

        var candidates: [PlayCandidate] = []

        for meld in player.melds where !meld.isComplete {
            let matching = hand.filter { !$0.isWild && $0.rank == meld.rank }
            if !matching.isEmpty {
                let room = meld.remainingCapacity
                let take = Array(matching.prefix(room))
                let completes = meld.count + take.count >= Rules.bookSize
                var score = take.reduce(0) { $0 + $1.meldValue }
                if completes {
                    score += meld.isClean ? 900 : 700
                } else {
                    score += 60
                }
                candidates.append(PlayCandidate(cards: take, target: meld.id, score: score))

                // Finishing a book is worth so much that a partial lay-off which
                // leaves the meld one short is worth considering separately.
                if take.count > 1 && !completes {
                    candidates.append(PlayCandidate(cards: Array(take.prefix(1)), target: meld.id, score: score - 30))
                }
            }

            // Wilds go down to close a book, or to steer a meld towards the dirty
            // book that going out requires.
            let usableWilds = max(0, spareWilds.count - reserve)
            if usableWilds > 0 {
                let needed = meld.remainingCapacity
                let wildsToClose = min(needed, meld.wildHeadroom())
                let naturalsAvailable = hand.filter { !$0.isWild && $0.rank == meld.rank }.count
                if wildsToClose > 0 && wildsToClose <= usableWilds && wildsToClose == needed {
                    // Never turn a book that could still close clean into a dirty
                    // one, unless a dirty book is the piece we are missing.
                    let wasteful = meld.isClean && (naturalsAvailable >= needed || !needsDirtyBook)
                    if !wasteful {
                        let pick = Array(spareWilds.prefix(wildsToClose))
                        let bonus = 650 + pick.reduce(0) { $0 + $1.meldValue }
                        candidates.append(PlayCandidate(cards: pick, target: meld.id, score: bonus))
                    }
                } else if needsDirtyBook && !meld.isClean && meld.count >= 4 && meld.wildHeadroom() > 0 {
                    let pick = Array(spareWilds.prefix(1))
                    if !pick.isEmpty {
                        candidates.append(PlayCandidate(cards: pick, target: meld.id, score: 120))
                    }
                }
            }
        }

        for group in groups {
            guard player.openMeld(for: group.rank) == nil else { continue }
            if group.cards.count >= Rules.minimumMeldSize {
                let cards = Array(group.cards.prefix(Rules.bookSize))
                var score = cards.reduce(0) { $0 + $1.meldValue } + 80
                if cards.count >= Rules.bookSize { score += needsCleanBook ? 900 : 500 }
                candidates.append(PlayCandidate(cards: cards, target: nil, score: score))
            } else if group.cards.count == 2, spareWilds.count > reserve {
                var cards = group.cards
                cards.append(spareWilds[0])
                let score = cards.reduce(0) { $0 + $1.meldValue } - 40
                candidates.append(PlayCandidate(cards: cards, target: nil, score: score))
            }
        }

        let ordered = candidates.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.cards.count > rhs.cards.count
        }
        for candidate in ordered where !candidate.cards.isEmpty {
            if engine.canPlay(cards: candidate.cards, targetMeldID: candidate.target, for: seat) {
                return .play(cards: candidate.cards, targetMeldID: candidate.target)
            }
        }
        return nil
    }

    // MARK: - Discarding

    private func chooseDiscard(in engine: GameEngine, seat: Seat) -> Card? {
        let player = engine.state.player(seat)
        let opponent = engine.state.player(seat.other)
        let legal = player.hand.filter { engine.canDiscard($0, for: seat) }
        guard !legal.isEmpty else { return nil }

        var counts: [Rank: Int] = [:]
        for card in player.hand where !card.isWild {
            counts[card.rank, default: 0] += 1
        }

        let endgame = engine.state.stock.count < 20
        var best: Card?
        var bestScore = Int.min

        for card in legal {
            var score = 0
            if card.isRedThree {
                score = 100_000
            } else if card.isBlackThree {
                score = 50_000
            } else if card.isWild {
                score = -100_000
            } else {
                let count = counts[card.rank] ?? 0
                switch count {
                case 0, 1: score += 400
                case 2: score += 120
                default: score -= 400
                }
                if player.openMeld(for: card.rank) != nil {
                    score -= 600
                }
                // Cards of a rank already booked are dead weight worth shedding.
                if player.melds.contains(where: { $0.rank == card.rank && $0.isComplete }) {
                    score += 150
                }
                if opponent.openMeld(for: card.rank) != nil {
                    score -= 250
                }
                // Late in the round, dump what would hurt most if left behind.
                score += endgame ? card.penaltyValue : -card.meldValue
            }
            if score > bestScore || (score == bestScore && card.id < (best?.id ?? Int.max)) {
                bestScore = score
                best = card
            }
        }
        return best ?? legal.first
    }
}
