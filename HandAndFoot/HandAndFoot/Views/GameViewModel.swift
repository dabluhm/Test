import Foundation
import SwiftUI

/// The two things that can cover the table.
enum GameSheet: String, Identifiable {
    case roundSummary
    case rules

    var id: String { return rawValue }
}

/// Owns the game, drives the opponent's turn at a watchable pace, and holds the
/// small amount of state that belongs to the table rather than the rules:
/// what is selected, what the last message was, whether a sheet is up.
@MainActor
final class GameViewModel: ObservableObject {
    @Published private(set) var engine: GameEngine
    @Published private(set) var selection: Set<Int> = []
    @Published private(set) var isOpponentThinking = false
    @Published var message: String?
    @Published var messageIsError = false
    @Published var activeSheet: GameSheet?
    /// True when there is a game worth going back to, so the menu can offer it.
    @Published private(set) var hasResumableGame: Bool

    private let store: GameStore
    private var opponentTask: Task<Void, Never>?

    /// How long the table pauses between the opponent's moves so they can be
    /// followed. Zero makes the opponent play its whole turn instantly.
    var moveDelay: UInt64 = 700_000_000

    init(store: GameStore = GameStore()) {
        self.store = store
        if let saved = store.load(), saved.phase != .gameOver {
            self.engine = GameEngine(state: saved)
            self.hasResumableGame = true
        } else {
            self.engine = GameEngine.newGame(difficulty: .standard)
            self.hasResumableGame = false
        }
    }

    // MARK: - Derived reads for the table

    var state: GameState { return engine.state }
    var you: PlayerState { return engine.state.you }
    var opponent: PlayerState { return engine.state.opponent }
    var isYourTurn: Bool { return engine.state.turn == .you }
    var selectedCards: [Card] {
        return you.hand.filter { selection.contains($0.id) }
    }

    var canDraw: Bool {
        return isYourTurn && engine.state.phase == .draw && !isOpponentThinking && engine.canDraw
    }

    var pileClaim: [Card]? {
        guard isYourTurn, !isOpponentThinking else { return nil }
        return engine.pileTakeNaturals(for: .you)
    }

    var canPlaySelection: Bool {
        guard isYourTurn, !selection.isEmpty else { return false }
        return engine.canPlay(cards: selectedCards, for: .you)
    }

    var canDiscardSelection: Bool {
        guard isYourTurn, selection.count == 1, let card = selectedCards.first else { return false }
        return engine.canDiscard(card, for: .you)
    }

    var selectionValue: Int? {
        guard !selection.isEmpty else { return nil }
        return engine.previewValue(of: selectedCards, for: .you)
    }

    var isGoingOutNext: Bool {
        guard selection.count == 1, let card = selectedCards.first else { return false }
        return engine.isGoingOut(with: card, for: .you)
    }

    /// Whether tapping this meld would add the current selection to it.
    func canPlaySelection(into meld: Meld) -> Bool {
        guard isYourTurn, !selection.isEmpty else { return false }
        return engine.canPlay(cards: selectedCards, targetMeldID: meld.id, for: .you)
    }

    // MARK: - Selection

    func toggle(_ card: Card) {
        if selection.contains(card.id) {
            selection.remove(card.id)
        } else {
            selection.insert(card.id)
        }
        message = nil
    }

    func clearSelection() {
        selection.removeAll()
    }

    // MARK: - Your moves

    func draw() {
        perform { try $0.drawFromStock() }
    }

    func takePile() {
        guard let naturals = engine.pileTakeNaturals(for: .you) else {
            show("The pile is not yours to take right now.", isError: true)
            return
        }
        perform { try $0.takeDiscardPile(using: naturals) }
    }

    func playSelection(into meld: Meld? = nil) {
        let cards = selectedCards
        guard !cards.isEmpty else {
            show("Select the cards you want to lay down.", isError: true)
            return
        }
        let target = meld?.id
        if let error = engine.rejection(for: cards, targetMeldID: target, seat: .you) {
            show(error.errorDescription ?? "That is not a legal play.", isError: true)
            return
        }
        perform { try $0.play(cards: cards, targetMeldID: target) }
    }

    func discardSelection() {
        guard let card = selectedCards.first, selection.count == 1 else {
            show("Select exactly one card to discard.", isError: true)
            return
        }
        perform { try $0.discard(card) }
    }

    /// Every move runs against a copy first, so a rejected move leaves both the
    /// game and the table exactly as they were.
    private func perform(_ body: (inout GameEngine) throws -> Void) {
        var updated = engine
        let wasInFoot = you.inFoot
        do {
            try body(&updated)
            engine = updated
            selection.removeAll()
            messageIsError = false
            message = (!wasInFoot && you.inFoot) ? "Your hand is clear — you have picked up your foot." : nil
            afterMove()
        } catch let error as MoveError {
            show(error.errorDescription ?? "That move is not allowed.", isError: true)
        } catch {
            show(error.localizedDescription, isError: true)
        }
    }

    private func afterMove() {
        store.save(engine.state)
        if engine.state.phase == .roundOver {
            activeSheet = .roundSummary
            return
        }
        startOpponentTurnIfNeeded()
    }

    private func show(_ text: String, isError: Bool) {
        message = text
        messageIsError = isError
    }

    // MARK: - The opponent

    func startOpponentTurnIfNeeded() {
        guard opponentTask == nil, !isOpponentThinking else { return }
        guard engine.state.turn == .opponent else { return }
        guard engine.state.phase == .draw || engine.state.phase == .play else { return }
        isOpponentThinking = true
        opponentTask = Task { [weak self] in
            await self?.runOpponentTurn()
            self?.opponentTask = nil
            self?.isOpponentThinking = false
        }
    }

    private func runOpponentTurn() async {
        await pause(moveDelay)
        let planner = ComputerPlayer(difficulty: engine.state.difficulty)
        let moves = planner.planTurn(from: engine)
        for move in moves {
            var updated = engine
            do {
                try updated.apply(move)
            } catch {
                break
            }
            engine = updated
            show(narration(for: move), isError: false)
            store.save(engine.state)
            if engine.state.phase == .roundOver { break }
            await pause(moveDelay)
        }
        // A planner that somehow stops short would leave the table waiting on a
        // player who is not going to move, so the turn is always closed here.
        if engine.state.phase == .play {
            forceOpponentDiscard()
        }
        if engine.state.phase == .roundOver {
            await pause(moveDelay)
            activeSheet = .roundSummary
        }
    }

    private func forceOpponentDiscard() {
        let hand = engine.state.opponent.hand
        guard let card = hand.first(where: { engine.canDiscard($0, for: .opponent) }) else { return }
        var updated = engine
        guard (try? updated.discard(card)) != nil else { return }
        engine = updated
        show(narration(for: .discard(card)), isError: false)
        store.save(engine.state)
    }

    private func pause(_ nanoseconds: UInt64) async {
        guard nanoseconds > 0 else { return }
        try? await Task.sleep(nanoseconds: nanoseconds)
    }

    private func narration(for move: Move) -> String {
        switch move {
        case .draw:
            return "Opponent drew two."
        case .takePile(let naturals):
            let rank = naturals.first?.rank.spokenName ?? "a rank"
            return "Opponent took the pile on the \(rank)s."
        case .play(let cards, _):
            let ranks = Set(cards.filter { !$0.isWild }.map { $0.rank.spokenName })
            if ranks.isEmpty { return "Opponent added a wild card." }
            return "Opponent laid down \(ranks.sorted().joined(separator: " and "))."
        case .discard(let card):
            return "Opponent discarded \(card.displayName)."
        }
    }

    // MARK: - Round and game boundaries

    func continueAfterRound() {
        activeSheet = nil
        var updated = engine
        updated.advanceRound()
        engine = updated
        hasResumableGame = engine.state.phase != .gameOver
        selection.removeAll()
        message = nil
        store.save(engine.state)
        startOpponentTurnIfNeeded()
    }

    func newGame(difficulty: Difficulty, length: MatchLength) {
        opponentTask?.cancel()
        opponentTask = nil
        isOpponentThinking = false
        engine = GameEngine.newGame(difficulty: difficulty, length: length)
        hasResumableGame = true
        selection.removeAll()
        message = nil
        activeSheet = nil
        store.save(engine.state)
        startOpponentTurnIfNeeded()
    }
}
