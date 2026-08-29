import SwiftUI

struct RootView: View {
    @StateObject private var model = GameViewModel()
    @State private var route: Route = .menu

    private enum Route {
        case menu
        case game
    }

    var body: some View {
        Group {
            switch route {
            case .menu:
                MainMenuView(model: model,
                             onResume: { route = .game },
                             onStart: { difficulty, length in
                                 model.newGame(difficulty: difficulty, length: length)
                                 route = .game
                             })
            case .game:
                if model.state.phase == .gameOver {
                    GameOverView(model: model,
                                 onPlayAgain: {
                                     model.newGame(difficulty: model.state.difficulty,
                                                   length: model.state.minimums.count == 2 ? .quick : .full)
                                 },
                                 onMenu: { route = .menu })
                } else {
                    GameView(model: model, onExit: { route = .menu })
                }
            }
        }
    }
}
