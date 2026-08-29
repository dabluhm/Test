import XCTest
@testable import HandAndFoot

final class GameEngineTests: XCTestCase {

    // MARK: - Opening

    func testOpeningMeldMustClearTheRoundMinimumInOneAction() {
        let factory = CardFactory()
        let fives = factory.cards(.five, count: 3)
        var engine = TestBoard.engine(hand: fives, hasOpened: false, round: 1)

        // Three fives is 15, well short of the 50 that round one demands.
        XCTAssertThrowsError(try engine.play(cards: fives)) { error in
            guard case MoveError.openingRequirement(let needed, let offered) = error else {
                return XCTFail("expected an opening-requirement failure, got \(error)")
            }
            XCTAssertEqual(needed, 50)
            XCTAssertEqual(offered, 15)
        }
        XCTAssertFalse(engine.state.you.hasOpened)
        XCTAssertEqual(engine.state.you.hand.count, 3, "a rejected play must not take the cards")
    }

    func testOpeningWithSeveralMeldsInOneAction() {
        let factory = CardFactory()
        let aces = factory.cards(.ace, count: 3)      // 60
        let kings = factory.cards(.king, count: 3)    // 30
        var engine = TestBoard.engine(hand: aces + kings, hasOpened: false, round: 2)

        XCTAssertNoThrow(try engine.play(cards: aces + kings))
        XCTAssertTrue(engine.state.you.hasOpened)
        XCTAssertEqual(engine.state.you.melds.count, 2)
        XCTAssertEqual(engine.state.you.hand.count, 0 + Rules.footSize, "emptying the hand brings up the foot")
        XCTAssertTrue(engine.state.you.inFoot)
    }

    func testWildFillsTheMeldThatWouldOtherwiseBeIllegal() {
        let factory = CardFactory()
        let aces = factory.cards(.ace, count: 3)
        let queens = factory.cards(.queen, count: 2)
        let joker = factory.joker()
        var engine = TestBoard.engine(hand: aces + queens + [joker], hasOpened: false, round: 1)

        XCTAssertNoThrow(try engine.play(cards: aces + queens + [joker]))
        let queenMeld = engine.state.you.melds.first { $0.rank == .queen }
        XCTAssertEqual(queenMeld?.count, 3)
        XCTAssertEqual(queenMeld?.wildCount, 1, "the wild goes where it is needed, not where it scores most")
    }

    // MARK: - Melding

    func testThreesCanNeverBeMelded() {
        let factory = CardFactory()
        let threes = factory.cards(.three, count: 3, suit: .spades)
        var engine = TestBoard.engine(hand: threes)
        XCTAssertThrowsError(try engine.play(cards: threes)) { error in
            XCTAssertEqual(error as? MoveError, MoveError.threesCannotBeMelded)
        }
    }

    func testThirdWildIsRefused() {
        let factory = CardFactory()
        let sevens = factory.cards(.seven, count: 4)
        let wilds = [factory.joker(), factory.card(.two), factory.card(.two)]
        var engine = TestBoard.engine(hand: sevens + wilds)
        XCTAssertThrowsError(try engine.play(cards: sevens + wilds))
        // Two wilds against four naturals is fine.
        XCTAssertNoThrow(try engine.play(cards: sevens + Array(wilds.prefix(2))))
        XCTAssertEqual(engine.state.you.melds.first?.wildCount, 2)
    }

    func testMeldClosesAtSevenAndRefusesAnEighth() {
        let factory = CardFactory()
        let meld = factory.meld(.king, cards: factory.cards(.king, count: 6))
        let spare = factory.cards(.king, count: 2)
        var engine = TestBoard.engine(hand: spare, melds: [meld])

        XCTAssertNoThrow(try engine.play(cards: [spare[0]], targetMeldID: meld.id))
        XCTAssertTrue(engine.state.you.melds[0].isCleanBook)
        XCTAssertThrowsError(try engine.play(cards: [spare[1]], targetMeldID: meld.id))
    }

    func testLooseWildGoesToTheMeldNearestABook() {
        let factory = CardFactory()
        let small = factory.meld(.four, cards: factory.cards(.four, count: 3))
        let large = factory.meld(.nine, cards: factory.cards(.nine, count: 5))
        let joker = factory.joker()
        var engine = TestBoard.engine(hand: [joker], melds: [small, large])

        XCTAssertNoThrow(try engine.play(cards: [joker]))
        let nines = engine.state.you.melds.first { $0.rank == .nine }
        XCTAssertEqual(nines?.count, 6)
        XCTAssertEqual(engine.state.you.melds.first { $0.rank == .four }?.count, 3)
    }

    func testTappingAMeldSendsTheWildThere() {
        let factory = CardFactory()
        let small = factory.meld(.four, cards: factory.cards(.four, count: 3))
        let large = factory.meld(.nine, cards: factory.cards(.nine, count: 5))
        let joker = factory.joker()
        var engine = TestBoard.engine(hand: [joker], melds: [small, large])

        XCTAssertNoThrow(try engine.play(cards: [joker], targetMeldID: small.id))
        XCTAssertEqual(engine.state.you.melds.first { $0.rank == .four }?.count, 4)
    }

    // MARK: - The foot, and going out

    func testEmptyingTheHandBringsUpTheFoot() {
        let factory = CardFactory()
        let footCards = factory.cards(.six, count: Rules.footSize)
        let kings = factory.cards(.king, count: 3)
        var engine = TestBoard.engine(hand: kings, foot: footCards)

        XCTAssertNoThrow(try engine.play(cards: kings))
        XCTAssertTrue(engine.state.you.inFoot)
        XCTAssertEqual(engine.state.you.hand.count, Rules.footSize)
        XCTAssertTrue(engine.state.you.foot.isEmpty)
    }

    func testCannotPlayTheHandEmptyOnceInTheFoot() {
        let factory = CardFactory()
        let kings = factory.cards(.king, count: 3)
        var engine = TestBoard.engine(hand: kings, inFoot: true)
        XCTAssertThrowsError(try engine.play(cards: kings)) { error in
            XCTAssertEqual(error as? MoveError, MoveError.cannotEmptyHand)
        }
    }

    func testCannotStrandYourselfWithAnUndiscardableCard() {
        let factory = CardFactory()
        // Playing all three kings would leave one card that the go-out rule
        // forbids discarding, with no way to end the turn.
        let kings = factory.cards(.king, count: 3)
        let orphan = factory.card(.ace)
        var engine = TestBoard.engine(hand: kings + [orphan], inFoot: true)
        XCTAssertThrowsError(try engine.play(cards: kings)) { error in
            XCTAssertEqual(error as? MoveError, MoveError.wouldStrandLastCard)
        }
    }

    func testGoingOutNeedsACleanBookAndADirtyBook() {
        let factory = CardFactory()
        let clean = TestBoard.book(.king, clean: true, factory: factory)
        let lastCard = factory.card(.ace)
        var engine = TestBoard.engine(hand: [lastCard], melds: [clean], inFoot: true)

        XCTAssertFalse(engine.canDiscard(lastCard, for: .you))
        XCTAssertThrowsError(try engine.discard(lastCard)) { error in
            XCTAssertEqual(error as? MoveError, MoveError.cannotGoOutYet)
        }

        let dirty = TestBoard.book(.queen, clean: false, factory: factory)
        var ready = TestBoard.engine(hand: [lastCard], melds: [clean, dirty], inFoot: true)
        XCTAssertTrue(ready.isGoingOut(with: lastCard, for: .you))
        XCTAssertNoThrow(try ready.discard(lastCard))
        XCTAssertEqual(ready.state.phase, .roundOver)
        XCTAssertEqual(ready.state.lastResult?.wentOut, .you)
        XCTAssertEqual(ready.state.lastResult?.line(for: .you).goingOutBonus, Rules.goingOutBonus)
    }

    // MARK: - The discard pile

    func testTakingThePileNeedsTwoNaturalsAndAnOpening() {
        let factory = CardFactory()
        let topCard = factory.card(.king, .hearts)
        let buried = factory.filler(6)
        let kings = factory.cards(.king, count: 2)

        var unopened = TestBoard.engine(hand: kings, hasOpened: false, phase: .draw,
                                        discardPile: buried + [topCard])
        XCTAssertNil(unopened.pileTakeNaturals(for: .you), "the pile is closed until you are on the board")
        XCTAssertThrowsError(try unopened.takeDiscardPile(using: kings))

        var opened = TestBoard.engine(hand: kings, hasOpened: true, phase: .draw,
                                      discardPile: buried + [topCard])
        let claim = opened.pileTakeNaturals(for: .you)
        XCTAssertEqual(claim?.count, 2)
        XCTAssertNoThrow(try opened.takeDiscardPile(using: kings))
        XCTAssertEqual(opened.state.discardPile.count, 0, "seven cards come off a seven-card pile")
        XCTAssertEqual(opened.state.you.hand.count, 6, "the top card and the two naturals went into a meld")
        XCTAssertEqual(opened.state.you.melds.first?.rank, .king)
        XCTAssertEqual(opened.state.phase, .play)
    }

    func testAFailedPileClaimLeavesTheTableUntouched() {
        let factory = CardFactory()
        let topCard = factory.card(.king, .hearts)
        var engine = TestBoard.engine(hand: factory.cards(.queen, count: 2), hasOpened: true,
                                      phase: .draw, discardPile: [topCard])
        let before = engine.state
        XCTAssertThrowsError(try engine.takeDiscardPile(using: factory.cards(.king, count: 2)))
        XCTAssertEqual(engine.state.discardPile.count, before.discardPile.count)
        XCTAssertEqual(engine.state.you.hand.count, before.you.hand.count)
        XCTAssertEqual(engine.state.phase, .draw)
    }

    // MARK: - Turn and round boundaries

    func testDrawingTakesTwoAndOpensThePlayPhase() {
        let factory = CardFactory()
        var engine = TestBoard.engine(hand: factory.filler(5), phase: .draw, stock: factory.filler(10))
        XCTAssertTrue(engine.canDraw)
        XCTAssertNoThrow(try engine.drawFromStock())
        XCTAssertEqual(engine.state.you.hand.count, 7)
        XCTAssertEqual(engine.state.stock.count, 8)
        XCTAssertEqual(engine.state.phase, .play)
        XCTAssertThrowsError(try engine.drawFromStock(), "you only draw once")
    }

    func testRoundEndsWhenTheStockCannotCoverADraw() {
        let factory = CardFactory()
        let hand = factory.filler(3)
        var engine = TestBoard.engine(hand: hand, stock: factory.filler(1))
        XCTAssertNoThrow(try engine.discard(hand[0]))
        XCTAssertEqual(engine.state.phase, .roundOver)
        XCTAssertEqual(engine.state.lastResult?.stockExhausted, true)
        XCTAssertNil(engine.state.lastResult?.wentOut)
    }

    func testScoringAddsBooksAndCardsAndSubtractsWhatIsLeft() {
        let factory = CardFactory()
        let clean = TestBoard.book(.king, clean: true, factory: factory)   // 500 + 70
        let dirty = TestBoard.book(.queen, clean: false, factory: factory) // 300 + 60 + 50
        let lastCard = factory.card(.ace)
        // The opponent is left holding a red three and an ace.
        let leftovers = [factory.card(.three, .hearts), factory.card(.ace)]
        var engine = TestBoard.engine(hand: [lastCard], melds: [clean, dirty], inFoot: true,
                                      opponentHand: leftovers)
        XCTAssertNoThrow(try engine.discard(lastCard))

        let yours = engine.state.lastResult?.line(for: .you)
        XCTAssertEqual(yours?.bookPoints, Rules.cleanBookValue + Rules.dirtyBookValue)
        XCTAssertEqual(yours?.cardPoints, 70 + 60 + 50)
        XCTAssertEqual(yours?.goingOutBonus, Rules.goingOutBonus)
        XCTAssertEqual(yours?.penaltyPoints, 0)
        XCTAssertEqual(yours?.total, 500 + 300 + 180 + 100)

        let theirs = engine.state.lastResult?.line(for: .opponent)
        // A red three costs 300, the ace 20, plus the eleven nines in their foot.
        XCTAssertEqual(theirs?.penaltyPoints, 300 + 20 + (10 * Rules.footSize))
        XCTAssertEqual(theirs?.total, -(300 + 20 + 10 * Rules.footSize))
    }

    // MARK: - Dealing and persistence

    func testDealGivesEachPlayerAHandAndAFootAndTurnsAPlayableCard() {
        let engine = GameEngine.newGame(difficulty: .standard, seed: 42)
        for seat in Seat.allCases {
            XCTAssertEqual(engine.state.player(seat).hand.count, Rules.handSize)
            XCTAssertEqual(engine.state.player(seat).foot.count, Rules.footSize)
            XCTAssertFalse(engine.state.player(seat).inFoot)
        }
        XCTAssertEqual(engine.state.topDiscard?.isNatural, true, "the starter card must be claimable")
        let dealt = 2 * (Rules.handSize + Rules.footSize)
        XCTAssertEqual(engine.state.stock.count + engine.state.discardPile.count + dealt,
                       Rules.deckCount * 54)
    }

    func testTheSameSeedDealsTheSameGame() {
        let first = GameEngine.newGame(difficulty: .standard, seed: 7)
        let second = GameEngine.newGame(difficulty: .standard, seed: 7)
        let third = GameEngine.newGame(difficulty: .standard, seed: 8)
        XCTAssertEqual(first.state.you.hand.map(\.id), second.state.you.hand.map(\.id))
        XCTAssertNotEqual(first.state.you.hand.map(\.id), third.state.you.hand.map(\.id))
    }

    func testGameStateSurvivesEncodingAndDecoding() throws {
        var engine = GameEngine.newGame(difficulty: .sharp, length: .quick, seed: 99)
        try engine.drawFromStock()
        let data = try JSONEncoder().encode(engine.state)
        let restored = try JSONDecoder().decode(GameState.self, from: data)
        XCTAssertEqual(restored.you.hand.map(\.id), engine.state.you.hand.map(\.id))
        XCTAssertEqual(restored.phase, engine.state.phase)
        XCTAssertEqual(restored.minimums, engine.state.minimums)
        XCTAssertEqual(restored.difficulty, .sharp)
    }

    func testQuickMatchIsTwoRounds() {
        var engine = GameEngine.newGame(difficulty: .standard, length: .quick, seed: 3)
        XCTAssertEqual(engine.state.roundCount, 2)
        XCTAssertEqual(engine.state.minimumToOpen, 50)
        engine = GameEngine(state: {
            var state = engine.state
            state.round = 2
            state.phase = .roundOver
            return state
        }())
        engine.advanceRound()
        XCTAssertEqual(engine.state.phase, .gameOver)
    }
}
