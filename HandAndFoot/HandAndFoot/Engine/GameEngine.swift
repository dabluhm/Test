import Foundation

/// The rules of Hand and Foot, with no opinion about who is playing or how the
/// table is drawn. Every mutation goes through `apply(_:)`, which either changes
/// the state or throws and leaves it untouched.
struct GameEngine: Sendable {
    private(set) var state: GameState

    init(state: GameState) {
        self.state = state
    }

    // MARK: - Setting up

    static func newGame(difficulty: Difficulty,
                        length: MatchLength = .full,
                        seed: UInt64 = SeededRandom.newSeed()) -> GameEngine {
        var state = GameState()
        state.difficulty = difficulty
        state.minimums = length.minimums
        state.seed = seed
        var engine = GameEngine(state: state)
        engine.beginRound()
        return engine
    }

    /// Shuffles a fresh shoe and deals a hand and a foot to each player.
    mutating func beginRound() {
        var rng = SeededRandom(seed: state.seed &+ UInt64(state.round &* 7919))
        var shoe = Card.shoe(deckCount: Rules.deckCount)
        shoe.shuffle(using: &rng)

        for index in state.players.indices {
            var player = state.players[index]
            player.hand = Array(shoe.prefix(Rules.handSize))
            shoe.removeFirst(Rules.handSize)
            player.foot = Array(shoe.prefix(Rules.footSize))
            shoe.removeFirst(Rules.footSize)
            player.hand.sort { $0.sortKey < $1.sortKey }
            player.inFoot = false
            player.melds = []
            player.hasOpened = false
            state.players[index] = player
        }

        state.discardPile = []
        // The starter card has to be something a player could actually take, so
        // wilds and threes get buried underneath it.
        while let card = shoe.first {
            shoe.removeFirst()
            state.discardPile.append(card)
            if card.isNatural { break }
        }

        state.stock = shoe
        // The lead alternates so neither player always gets the first draw.
        state.turn = state.round % 2 == 1 ? .you : .opponent
        state.phase = .draw
        state.hasDrawnThisTurn = false
    }

    /// Moves on after a round summary has been read.
    mutating func advanceRound() {
        guard state.phase == .roundOver else { return }
        if state.round >= state.roundCount {
            state.phase = .gameOver
            return
        }
        state.round += 1
        beginRound()
    }

    // MARK: - Applying moves

    mutating func apply(_ move: Move) throws {
        switch move {
        case .draw:
            try drawFromStock()
        case .takePile(let naturals):
            try takeDiscardPile(using: naturals)
        case .play(let cards, let target):
            try play(cards: cards, targetMeldID: target)
        case .discard(let card):
            try discard(card)
        }
    }

    // MARK: - Drawing

    var canDraw: Bool {
        return state.phase == .draw && !state.hasDrawnThisTurn && state.stock.count >= Rules.drawCount
    }

    mutating func drawFromStock() throws {
        guard state.phase == .draw else {
            throw state.hasDrawnThisTurn ? MoveError.alreadyDrew : MoveError.roundNotInPlay
        }
        guard state.stock.count >= Rules.drawCount else { throw MoveError.stockExhausted }

        let drawn = Array(state.stock.prefix(Rules.drawCount))
        state.stock.removeFirst(Rules.drawCount)
        var player = state.players[state.turn.rawValue]
        player.hand.append(contentsOf: drawn)
        player.hand.sort { $0.sortKey < $1.sortKey }
        state.players[state.turn.rawValue] = player

        state.hasDrawnThisTurn = true
        state.phase = .play
    }

    // MARK: - Taking the discard pile

    /// The two natural cards in `seat`'s hand that would legally claim the pile,
    /// or nil when the pile is not available.
    func pileTakeNaturals(for seat: Seat) -> [Card]? {
        guard state.turn == seat, state.phase == .draw, !state.hasDrawnThisTurn else { return nil }
        guard state.stock.count >= Rules.drawCount else { return nil }
        let player = state.player(seat)
        guard player.hasOpened else { return nil }
        guard let top = state.topDiscard, top.isNatural else { return nil }

        let matches = player.hand.filter { !$0.isWild && $0.rank == top.rank }
        guard matches.count >= Rules.pileTakeNaturals else { return nil }
        let chosen = Array(matches.prefix(Rules.pileTakeNaturals))

        // The top card plus those two naturals have to have somewhere to land.
        if let open = player.openMeld(for: top.rank) {
            guard open.canAccept([top] + chosen) else { return nil }
        }
        return chosen
    }

    var canTakeDiscardPile: Bool {
        return pileTakeNaturals(for: state.turn) != nil
    }

    mutating func takeDiscardPile(using naturals: [Card]) throws {
        guard state.phase == .draw else {
            throw state.hasDrawnThisTurn ? MoveError.alreadyDrew : MoveError.roundNotInPlay
        }
        guard state.stock.count >= Rules.drawCount else { throw MoveError.stockExhausted }

        let seat = state.turn
        let player = state.player(seat)
        guard player.hasOpened else {
            throw MoveError.pileUnavailable("Make your opening meld before you take the pile.")
        }
        guard let top = state.topDiscard else {
            throw MoveError.pileUnavailable("The discard pile is empty.")
        }
        guard top.isNatural else {
            throw MoveError.pileUnavailable("You can only take the pile on a natural card.")
        }
        guard naturals.count == Rules.pileTakeNaturals else {
            throw MoveError.pileUnavailable("Take the pile with exactly two matching naturals from your hand.")
        }
        for card in naturals {
            guard !card.isWild, card.rank == top.rank else {
                throw MoveError.pileUnavailable("Both cards must be natural \(top.rank.spokenName)s.")
            }
            guard player.hand.contains(where: { $0.id == card.id }) else {
                throw MoveError.cardNotInHand
            }
        }
        if let open = player.openMeld(for: top.rank), !open.canAccept([top] + naturals) {
            throw MoveError.meldFull(top.rank)
        }

        let takeCount = min(Rules.pileTakeCount, state.discardPile.count)
        let taken = Array(state.discardPile.suffix(takeCount))
        state.discardPile.removeLast(takeCount)

        var updated = state.players[seat.rawValue]
        updated.hand.append(contentsOf: taken)
        updated.hand.sort { $0.sortKey < $1.sortKey }
        state.players[seat.rawValue] = updated

        state.hasDrawnThisTurn = true
        state.phase = .play

        do {
            try play(cards: [top] + naturals, targetMeldID: nil)
        } catch {
            // Undo the pickup so a rejected claim never leaves the table wrong.
            var reverted = state.players[seat.rawValue]
            for card in taken {
                if let index = reverted.hand.firstIndex(where: { $0.id == card.id }) {
                    reverted.hand.remove(at: index)
                }
            }
            state.players[seat.rawValue] = reverted
            state.discardPile.append(contentsOf: taken)
            state.hasDrawnThisTurn = false
            state.phase = .draw
            throw error
        }

    }

    // MARK: - Melding

    /// Where a batch of cards is headed: an existing meld or a brand new one.
    private struct Slot {
        var meldIndex: Int?
        var rank: Rank
        var baseNaturals: Int
        var baseWilds: Int
        var naturals: [Card]
        var wilds: [Card]

        var isNew: Bool { return meldIndex == nil }
        var totalNaturals: Int { return baseNaturals + naturals.count }
        var totalWilds: Int { return baseWilds + wilds.count }
        var total: Int { return totalNaturals + totalWilds }
        var addedCount: Int { return naturals.count + wilds.count }

        var canTakeWild: Bool {
            return Rules.isLegalPartialMeld(naturals: totalNaturals, wilds: totalWilds + 1)
        }
    }

    /// Points a selection would be worth if it were laid down right now, or nil
    /// if it is not a legal play. Used by the UI to light up the Play button.
    func previewValue(of cards: [Card], targetMeldID: Int? = nil, for seat: Seat) -> Int? {
        guard let slots = try? buildSlots(cards: cards, targetMeldID: targetMeldID, seat: seat) else {
            return nil
        }
        var value = 0
        for slot in slots {
            for card in slot.naturals { value += card.meldValue }
            for card in slot.wilds { value += card.meldValue }
        }
        return value
    }

    /// Runs the play against a throwaway copy of the game, so the button in the UI
    /// and the rule that would reject it can never disagree.
    func canPlay(cards: [Card], targetMeldID: Int? = nil, for seat: Seat) -> Bool {
        guard state.turn == seat, state.phase == .play else { return false }
        var trial = self
        do {
            try trial.play(cards: cards, targetMeldID: targetMeldID)
            return true
        } catch {
            return false
        }
    }

    /// The reason a play would be rejected, for the message under the table.
    func rejection(for cards: [Card], targetMeldID: Int? = nil, seat: Seat) -> MoveError? {
        guard state.turn == seat, state.phase == .play else { return MoveError.mustDrawFirst }
        var trial = self
        do {
            try trial.play(cards: cards, targetMeldID: targetMeldID)
            return nil
        } catch let error as MoveError {
            return error
        } catch {
            return MoveError.emptySelection
        }
    }

    /// Groups a selection into melds, assigns the wilds, and checks the result.
    private func buildSlots(cards: [Card], targetMeldID: Int?, seat: Seat) throws -> [Slot] {
        guard !cards.isEmpty else { throw MoveError.emptySelection }

        let player = state.player(seat)
        var seen = Set<Int>()
        for card in cards {
            guard seen.insert(card.id).inserted else { throw MoveError.cardNotInHand }
            guard player.hand.contains(where: { $0.id == card.id }) else { throw MoveError.cardNotInHand }
            guard !card.isThree else { throw MoveError.threesCannotBeMelded }
        }

        let wildCards = cards.filter { $0.isWild }
        let naturalCards = cards.filter { !$0.isWild }

        var grouped: [Rank: [Card]] = [:]
        for card in naturalCards {
            grouped[card.rank, default: []].append(card)
        }

        var slots: [Slot] = []
        for rank in grouped.keys.sorted() {
            let group = grouped[rank] ?? []
            if let index = player.melds.firstIndex(where: { $0.rank == rank && !$0.isComplete }) {
                let meld = player.melds[index]
                guard meld.count + group.count <= Rules.bookSize else { throw MoveError.meldFull(rank) }
                slots.append(Slot(meldIndex: index,
                                  rank: rank,
                                  baseNaturals: meld.naturalCount,
                                  baseWilds: meld.wildCount,
                                  naturals: group,
                                  wilds: []))
            } else {
                slots.append(Slot(meldIndex: nil,
                                  rank: rank,
                                  baseNaturals: 0,
                                  baseWilds: 0,
                                  naturals: group,
                                  wilds: []))
            }
        }

        // Open melds that got no naturals this time can still take a loose wild.
        var extraSlots: [Slot] = []
        for (index, meld) in player.melds.enumerated() where !meld.isComplete {
            if slots.contains(where: { $0.meldIndex == index }) { continue }
            extraSlots.append(Slot(meldIndex: index,
                                   rank: meld.rank,
                                   baseNaturals: meld.naturalCount,
                                   baseWilds: meld.wildCount,
                                   naturals: [],
                                   wilds: []))
        }

        var pending = wildCards

        // A brand new meld of only two naturals is illegal until a wild joins it,
        // so those claims come first.
        for index in slots.indices where slots[index].isNew {
            let needed = max(0, Rules.minimumMeldSize - slots[index].totalNaturals)
            guard slots[index].totalNaturals >= 2 else {
                throw MoveError.meldTooSmall(slots[index].rank)
            }
            for _ in 0 ..< needed {
                guard !pending.isEmpty, slots[index].canTakeWild else {
                    throw MoveError.meldTooSmall(slots[index].rank)
                }
                slots[index].wilds.append(pending.removeFirst())
            }
        }

        // Whatever is left goes where the player pointed, then to whichever meld
        // is closest to becoming a book.
        while let wild = pending.first {
            var chosen: Int?
            if let targetID = targetMeldID,
               let targetIndex = player.index(ofMeld: targetID) {
                if let existing = slots.firstIndex(where: { $0.meldIndex == targetIndex }),
                   slots[existing].canTakeWild {
                    chosen = existing
                } else if let spare = extraSlots.firstIndex(where: { $0.meldIndex == targetIndex }),
                          extraSlots[spare].canTakeWild {
                    slots.append(extraSlots.remove(at: spare))
                    chosen = slots.count - 1
                }
            }
            if chosen == nil {
                var best: Int?
                for index in slots.indices where slots[index].canTakeWild {
                    if let current = best, slots[current].total >= slots[index].total { continue }
                    best = index
                }
                if best == nil {
                    var bestSpare: Int?
                    for index in extraSlots.indices where extraSlots[index].canTakeWild {
                        if let current = bestSpare, extraSlots[current].total >= extraSlots[index].total { continue }
                        bestSpare = index
                    }
                    if let spare = bestSpare {
                        slots.append(extraSlots.remove(at: spare))
                        best = slots.count - 1
                    }
                }
                chosen = best
            }
            guard let target = chosen else { throw MoveError.wildHasNowhereToGo }
            slots[target].wilds.append(wild)
            pending.removeFirst()
        }

        return slots.filter { $0.addedCount > 0 }
    }

    private func validatedSlots(cards: [Card], targetMeldID: Int?, seat: Seat) throws -> [Slot] {
        let slots = try buildSlots(cards: cards, targetMeldID: targetMeldID, seat: seat)
        guard !slots.isEmpty else { throw MoveError.emptySelection }

        for slot in slots {
            guard slot.total <= Rules.bookSize else { throw MoveError.meldFull(slot.rank) }
            guard slot.totalWilds <= Rules.maximumWildsPerMeld else { throw MoveError.tooManyWilds }
            guard slot.totalNaturals > slot.totalWilds else { throw MoveError.tooManyWilds }
            if slot.isNew {
                guard slot.total >= Rules.minimumMeldSize else { throw MoveError.meldTooSmall(slot.rank) }
            }
        }

        let player = state.player(seat)
        if !player.hasOpened {
            var value = 0
            for slot in slots {
                for card in slot.naturals { value += card.meldValue }
                for card in slot.wilds { value += card.meldValue }
            }
            let needed = state.minimumToOpen
            guard value >= needed else {
                throw MoveError.openingRequirement(needed: needed, offered: value)
            }
        }
        return slots
    }

    mutating func play(cards: [Card], targetMeldID: Int? = nil) throws {
        guard state.phase == .play else { throw MoveError.mustDrawFirst }
        let seat = state.turn
        let slots = try validatedSlots(cards: cards, targetMeldID: targetMeldID, seat: seat)

        var player = state.players[seat.rawValue]
        var nextMeldID = state.nextMeldID
        for slot in slots {
            let cardsToAdd = slot.naturals + slot.wilds
            if let index = slot.meldIndex {
                player.melds[index].add(cardsToAdd)
            } else {
                let meld = Meld(id: nextMeldID, rank: slot.rank, cards: cardsToAdd.sorted { lhs, rhs in
                    if lhs.isWild != rhs.isWild { return !lhs.isWild }
                    return lhs.id < rhs.id
                })
                nextMeldID += 1
                player.melds.append(meld)
            }
            for card in cardsToAdd {
                if let index = player.hand.firstIndex(where: { $0.id == card.id }) {
                    player.hand.remove(at: index)
                }
            }
        }

        if !player.hasOpened {
            player.hasOpened = true
        }
        player.melds.sort { $0.rank.rawValue < $1.rank.rawValue }

        // Emptying the hand while still in the hand means the foot comes up now
        // and the turn continues with it.
        if player.hand.isEmpty && !player.inFoot {
            player.inFoot = true
            player.hand = player.foot
            player.foot = []
            player.hand.sort { $0.sortKey < $1.sortKey }
        }

        // Going out needs a final discard, so the hand can never be stripped bare
        // once the foot is in play...
        if player.inFoot && player.hand.isEmpty {
            throw MoveError.cannotEmptyHand
        }
        // ...and it must not be left holding a single card that the go-out rule
        // would then forbid discarding, which would strand the turn.
        if player.inFoot && player.hand.count == 1 && !player.meetsBookRequirement {
            throw MoveError.wouldStrandLastCard
        }

        state.players[seat.rawValue] = player
        state.nextMeldID = nextMeldID
    }

    // MARK: - Discarding

    func canDiscard(_ card: Card, for seat: Seat) -> Bool {
        guard state.phase == .play, state.turn == seat else { return false }
        let player = state.player(seat)
        guard player.hand.contains(where: { $0.id == card.id }) else { return false }
        if player.hand.count == 1 && player.inFoot {
            return player.meetsBookRequirement
        }
        return true
    }

    /// Whether the seat is one discard away from going out.
    func isGoingOut(with card: Card, for seat: Seat) -> Bool {
        let player = state.player(seat)
        guard player.inFoot, player.hand.count == 1 else { return false }
        guard player.hand.first?.id == card.id else { return false }
        return player.meetsBookRequirement
    }

    mutating func discard(_ card: Card) throws {
        guard state.phase == .play else { throw MoveError.mustDrawFirst }
        let seat = state.turn
        var player = state.players[seat.rawValue]
        guard let index = player.hand.firstIndex(where: { $0.id == card.id }) else {
            throw MoveError.cardNotInHand
        }
        if player.hand.count == 1 && player.inFoot && !player.meetsBookRequirement {
            throw MoveError.cannotGoOutYet
        }

        player.hand.remove(at: index)
        state.discardPile.append(card)

        var wentOut = false
        if player.hand.isEmpty {
            if player.inFoot {
                wentOut = true
            } else {
                player.inFoot = true
                player.hand = player.foot
                player.foot = []
                player.hand.sort { $0.sortKey < $1.sortKey }
            }
        }
        state.players[seat.rawValue] = player

        if wentOut {
            finishRound(wentOut: seat, stockExhausted: false)
        } else {
            endTurn()
        }
    }

    // MARK: - Turn and round boundaries

    private mutating func endTurn() {
        state.turn = state.turn.other
        state.phase = .draw
        state.hasDrawnThisTurn = false
        if state.stock.count < Rules.drawCount {
            finishRound(wentOut: nil, stockExhausted: true)
        }
    }

    private mutating func finishRound(wentOut: Seat?, stockExhausted: Bool) {
        var lines: [Seat.RawValue: ScoreLine] = [:]
        for seat in Seat.allCases {
            var line = ScoreLine()
            let player = state.player(seat)
            line.cleanBooks = player.cleanBooks
            line.dirtyBooks = player.dirtyBooks
            line.bookPoints = player.melds.reduce(0) { $0 + $1.bookBonus }
            line.cardPoints = player.melds.reduce(0) { $0 + $1.cardValue }
            line.goingOutBonus = (wentOut == seat) ? Rules.goingOutBonus : 0
            line.penaltyPoints = player.penaltyValue
            lines[seat.rawValue] = line
        }

        for seat in Seat.allCases {
            var player = state.players[seat.rawValue]
            player.roundScores.append(lines[seat.rawValue]?.total ?? 0)
            state.players[seat.rawValue] = player
        }

        state.results.append(RoundResult(round: state.round,
                                         wentOut: wentOut,
                                         stockExhausted: stockExhausted,
                                         lines: lines))
        state.phase = .roundOver
        if let seat = wentOut {
        } else {
        }
    }

}
