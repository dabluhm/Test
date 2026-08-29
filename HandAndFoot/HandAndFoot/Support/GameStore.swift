import Foundation

/// Saves the game to a JSON file so closing the app mid-round costs nothing.
struct GameStore {
    private let fileManager = FileManager.default
    private let filename: String

    init(filename: String = "hand-and-foot-game.json") {
        self.filename = filename
    }

    private var url: URL? {
        guard let directory = try? fileManager.url(for: .applicationSupportDirectory,
                                                   in: .userDomainMask,
                                                   appropriateFor: nil,
                                                   create: true) else { return nil }
        return directory.appendingPathComponent(filename)
    }

    func save(_ state: GameState) {
        guard let url = url else { return }
        guard state.phase != .gameOver else {
            clear()
            return
        }
        do {
            let data = try JSONEncoder().encode(state)
            try data.write(to: url, options: .atomic)
        } catch {
            // A game that cannot be saved is not worth interrupting play over.
        }
    }

    func load() -> GameState? {
        guard let url = url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(GameState.self, from: data)
    }

    func clear() {
        guard let url = url else { return }
        try? fileManager.removeItem(at: url)
    }

    var hasSavedGame: Bool {
        guard let url = url else { return false }
        return fileManager.fileExists(atPath: url.path)
    }
}
