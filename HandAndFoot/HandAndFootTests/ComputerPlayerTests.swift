import XCTest
@testable import HandAndFoot

final class ComputerPlayerTests: XCTestCase {

    func testATurnAlwaysStartsWithADrawAndEndsWithADiscard() {
        for difficulty in Difficulty.allCases {
            var engine = GameEngine.newGame(difficulty: difficulty, seed: 2024)
            let planner = ComputerPlayer(difficulty: difficulty)
            for _ in 0 ..< 12 {
                guard engine.state.phase == .draw else { break }
                let moves = planner.planTurn(from: engine)
                XCTAssertTrue(moves.first?.isDrawPhaseMove == true,
                              "\(difficulty) must draw or claim the pile first")
                if case .discard = moves.last {
                    // Expected.
                } else {
                    XCTFail("\(difficulty) ended a turn without discarding: \(moves)")
                }
                for move in moves {
                    XCTAssertNoThrow(try engine.apply(move), "\(difficulty) planned an illegal \(move)")
                    if engine.state.phase == .roundOver { break }
                }
                if engine.state.phase == .roundOver { break }
            }
        }
    }

    func testTheOpponentNeverMeldsAThree() {
        var engine = GameEngine.newGame(difficulty: .sharp, seed: 555)
        let planner = ComputerPlayer(difficulty: .sharp)
        var guardRail = 0
        while engine.state.phase == .draw && guardRail < 200 {
            guardRail += 1
            for move in planner.planTurn(from: engine) {
                try? engine.apply(move)
                if engine.state.phase == .roundOver { break }
            }
            for seat in Seat.allCases {
                for meld in engine.state.player(seat).melds {
                    XCTAssertFalse(meld.cards.contains(where: \.isThree))
                }
            }
            if engine.state.phase == .roundOver { break }
        }
    }

    func testCasualLeavesTheDiscardPileAlone() {
        var engine = GameEngine.newGame(difficulty: .casual, seed: 31)
        let planner = ComputerPlayer(difficulty: .casual)
        var guardRail = 0
        while engine.state.phase == .draw && guardRail < 200 {
            guardRail += 1
            for move in planner.planTurn(from: engine) {
                if case .takePile = move {
                    XCTFail("the casual opponent should never claim the pile")
                }
                try? engine.apply(move)
                if engine.state.phase == .roundOver { break }
            }
            if engine.state.phase == .roundOver { break }
        }
    }

    func testPlanningDoesNotMutateTheGame() {
        let engine = GameEngine.newGame(difficulty: .standard, seed: 12)
        let before = try? JSONEncoder().encode(engine.state)
        _ = ComputerPlayer(difficulty: .standard).planTurn(from: engine)
        let after = try? JSONEncoder().encode(engine.state)
        XCTAssertEqual(before, after, "the planner must work on a copy")
    }
}

/// Plays complete games between two computer players and checks, after every
/// single move, that the table is still a legal Hand and Foot position. This is
/// the test that would catch a rules bug that only shows up in a real game.
final class FullGameInvariantTests: XCTestCase {

    func testEveryMoveOfManyGamesLeavesALegalTable() throws {
        let pairings: [(Difficulty, Difficulty)] = [
            (.standard, .standard), (.casual, .sharp), (.sharp, .standard)
        ]
        for (index, pairing) in pairings.enumerated() {
            for game in 0 ..< 6 {
                let seed = UInt64(1 + index * 100 + game) &* 2_654_435_761
                try playOneGame(seed: seed, you: pairing.0, opponent: pairing.1)
            }
        }
    }

    private func playOneGame(seed: UInt64, you: Difficulty, opponent: Difficulty) throws {
        var engine = GameEngine.newGame(difficulty: opponent, seed: seed)
        let planners: [Seat: ComputerPlayer] = [
            .you: ComputerPlayer(difficulty: you),
            .opponent: ComputerPlayer(difficulty: opponent)
        ]
        try assertLegalTable(engine, note: "deal for seed \(seed)")

        var turns = 0
        while engine.state.phase != .gameOver {
            if engine.state.phase == .roundOver {
                assertScoresAddUp(engine, seed: seed)
                engine.advanceRound()
                if engine.state.phase != .gameOver {
                    try assertLegalTable(engine, note: "deal for round \(engine.state.round)")
                }
                continue
            }
            turns += 1
            XCTAssertLessThan(turns, 1_000, "seed \(seed) did not finish")
            if turns >= 1_000 { return }

            let seat = engine.state.turn
            guard let planner = planners[seat] else { return }
            let moves = planner.planTurn(from: engine)
            XCTAssertFalse(moves.isEmpty, "seat \(seat) produced no moves at seed \(seed)")
            if moves.isEmpty { return }

            for move in moves {
                try engine.apply(move)
                try assertLegalTable(engine, note: "after \(move) at seed \(seed)")
                if engine.state.phase == .roundOver { break }
            }
            XCTAssertNotEqual(engine.state.phase, .play,
                              "seat \(seat) left its turn open at seed \(seed)")
        }
        XCTAssertEqual(engine.state.players[0].roundScores.count, engine.state.roundCount)
    }

    private func assertLegalTable(_ engine: GameEngine, note: String) throws {
        let state = engine.state
        var ids: [Int] = state.stock.map(\.id) + state.discardPile.map(\.id)
        for player in state.players {
            ids += player.hand.map(\.id)
            ids += player.foot.map(\.id)
            for meld in player.melds {
                ids += meld.cards.map(\.id)
            }

            XCTAssertEqual(player.inFoot, player.foot.isEmpty, "\(note): foot state is inconsistent")
            XCTAssertEqual(player.hasOpened, !player.melds.isEmpty, "\(note): melds without an opening")

            for meld in player.melds {
                XCTAssertTrue((Rules.minimumMeldSize ... Rules.bookSize).contains(meld.count),
                              "\(note): meld of \(meld.count)")
                XCTAssertLessThanOrEqual(meld.wildCount, Rules.maximumWildsPerMeld, "\(note): too many wilds")
                XCTAssertGreaterThan(meld.naturalCount, meld.wildCount, "\(note): wilds outnumber naturals")
                for card in meld.cards {
                    XCTAssertFalse(card.isThree, "\(note): a three was melded")
                    XCTAssertTrue(card.isWild || card.rank == meld.rank, "\(note): rank mismatch")
                }
            }
            let openRanks = player.melds.filter { !$0.isComplete }.map(\.rank)
            XCTAssertEqual(Set(openRanks).count, openRanks.count, "\(note): two open melds of one rank")
        }

        XCTAssertEqual(Set(ids).count, Rules.deckCount * 54, "\(note): cards were lost or duplicated")

        if state.phase == .play {
            let player = state.current
            XCTAssertFalse(player.inFoot && player.hand.isEmpty, "\(note): in the foot with nothing in hand")
            if player.inFoot && player.hand.count == 1 {
                XCTAssertTrue(player.meetsBookRequirement, "\(note): stranded with an undiscardable card")
            }
        }
    }

    private func assertScoresAddUp(_ engine: GameEngine, seed: UInt64) {
        guard let result = engine.state.lastResult else { return XCTFail("no result recorded") }
        for seat in Seat.allCases {
            let line = result.line(for: seat)
            XCTAssertEqual(line.total,
                           line.bookPoints + line.cardPoints + line.goingOutBonus - line.penaltyPoints,
                           "seed \(seed): score line does not add up")
            XCTAssertEqual(line.bookPoints,
                           line.cleanBooks * Rules.cleanBookValue + line.dirtyBooks * Rules.dirtyBookValue,
                           "seed \(seed): book points do not match the books")
        }
    }
}
