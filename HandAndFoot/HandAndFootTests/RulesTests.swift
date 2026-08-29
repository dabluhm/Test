import XCTest
@testable import HandAndFoot

final class RulesTests: XCTestCase {

    func testShoeComposition() {
        let shoe = Card.shoe(deckCount: Rules.deckCount)
        XCTAssertEqual(shoe.count, Rules.deckCount * 54)
        XCTAssertEqual(Set(shoe.map(\.id)).count, shoe.count, "every card must be individually identifiable")
        XCTAssertEqual(shoe.filter(\.isJoker).count, Rules.deckCount * 2)
        XCTAssertEqual(shoe.filter { $0.rank == .ace }.count, Rules.deckCount * 4)
        XCTAssertEqual(shoe.filter(\.isRedThree).count, Rules.deckCount * 2)
        XCTAssertEqual(shoe.filter(\.isWild).count, Rules.deckCount * 6)
    }

    func testCardValues() {
        let factory = CardFactory()
        XCTAssertEqual(factory.joker().meldValue, 50)
        XCTAssertEqual(factory.card(.two).meldValue, 20)
        XCTAssertEqual(factory.card(.ace).meldValue, 20)
        XCTAssertEqual(factory.card(.king).meldValue, 10)
        XCTAssertEqual(factory.card(.eight).meldValue, 10)
        XCTAssertEqual(factory.card(.seven).meldValue, 5)
        XCTAssertEqual(factory.card(.four).meldValue, 5)
        XCTAssertEqual(factory.card(.three, .hearts).penaltyValue, 300)
        XCTAssertEqual(factory.card(.three, .spades).penaltyValue, 5)
    }

    func testWildCeilingByMeldSize() {
        // Never more than two wilds, and never more wilds than naturals.
        XCTAssertTrue(Rules.isLegalMeld(naturals: 2, wilds: 1))
        XCTAssertFalse(Rules.isLegalMeld(naturals: 1, wilds: 2))
        XCTAssertFalse(Rules.isLegalMeld(naturals: 2, wilds: 2))
        XCTAssertTrue(Rules.isLegalMeld(naturals: 3, wilds: 2))
        XCTAssertFalse(Rules.isLegalMeld(naturals: 5, wilds: 3))
        XCTAssertFalse(Rules.isLegalMeld(naturals: 2, wilds: 0), "a meld needs three cards")
        XCTAssertFalse(Rules.isLegalMeld(naturals: 6, wilds: 2), "a meld cannot exceed a book")
    }

    func testMeldValidationRejectsMixedRanksAndThrees() {
        let factory = CardFactory()
        XCTAssertNil(Meld.validate([factory.card(.king), factory.card(.queen), factory.card(.king)]))
        XCTAssertNil(Meld.validate(factory.cards(.three, count: 3, suit: .spades)))
        XCTAssertEqual(Meld.validate(factory.cards(.king, count: 3)), .king)
    }

    func testBookBonusesAndCleanliness() {
        let factory = CardFactory()
        let clean = TestBoard.book(.king, clean: true, factory: factory)
        let dirty = TestBoard.book(.queen, clean: false, factory: factory)
        XCTAssertTrue(clean.isCleanBook)
        XCTAssertEqual(clean.bookBonus, Rules.cleanBookValue)
        XCTAssertTrue(dirty.isDirtyBook)
        XCTAssertEqual(dirty.bookBonus, Rules.dirtyBookValue)
        XCTAssertEqual(clean.cardValue, 70)
    }
}
