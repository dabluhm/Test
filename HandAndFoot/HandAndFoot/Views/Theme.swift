import SwiftUI
import UIKit

/// One place for every colour and measurement, so the table, the menu and the
/// rules screen stay of a piece — and so light and dark are both designed
/// rather than one being a washed-out copy of the other.
enum Theme {
    static func adaptive(light: UInt32, dark: UInt32) -> Color {
        return Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light)
        })
    }

    static let feltTop = adaptive(light: 0x1E6B4C, dark: 0x0E3527)
    static let feltBottom = adaptive(light: 0x134A34, dark: 0x061C14)
    static let panel = adaptive(light: 0x0F3A29, dark: 0x0A241A)
    static let panelBorder = adaptive(light: 0x2F8461, dark: 0x1C5540)

    static let cardFace = adaptive(light: 0xFDFCF8, dark: 0xEDE9DF)
    static let cardBackTop = adaptive(light: 0x8E2F3C, dark: 0x6E2430)
    static let cardBackBottom = adaptive(light: 0x5E1D27, dark: 0x45151C)
    static let cardInk = adaptive(light: 0x1B1B1D, dark: 0x14140F)
    static let cardRed = adaptive(light: 0xB3202B, dark: 0x9E1B25)
    static let cardEdge = adaptive(light: 0xD8D3C6, dark: 0xB9B4A7)

    static let gold = adaptive(light: 0xE0B354, dark: 0xD3A648)
    static let goldDeep = adaptive(light: 0xA97C22, dark: 0x8C651A)
    static let onFelt = adaptive(light: 0xF4F7F4, dark: 0xE4EAE6)
    static let onFeltDim = adaptive(light: 0xB4CDBF, dark: 0x8FAA9C)
    static let danger = adaptive(light: 0xFFB4A8, dark: 0xF09A8C)
    static let good = adaptive(light: 0x8FE3B4, dark: 0x6FCB98)

    static var felt: LinearGradient {
        return LinearGradient(colors: [feltTop, feltBottom], startPoint: .top, endPoint: .bottom)
    }

    static var cardBack: LinearGradient {
        return LinearGradient(colors: [cardBackTop, cardBackBottom],
                              startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// The three sizes a card is drawn at: in your hand, in a meld, and in the
/// small stacks at the top of the table.
struct CardMetrics {
    let width: CGFloat
    let height: CGFloat
    let corner: CGFloat
    let rankSize: CGFloat
    let pipSize: CGFloat

    static let hand = CardMetrics(width: 50, height: 72, corner: 7, rankSize: 17, pipSize: 22)
    static let meld = CardMetrics(width: 32, height: 46, corner: 5, rankSize: 12, pipSize: 13)
    static let pile = CardMetrics(width: 44, height: 63, corner: 6, rankSize: 15, pipSize: 19)
}

extension UIColor {
    convenience init(hex: UInt32) {
        let red = CGFloat((hex >> 16) & 0xFF) / 255
        let green = CGFloat((hex >> 8) & 0xFF) / 255
        let blue = CGFloat(hex & 0xFF) / 255
        self.init(red: red, green: green, blue: blue, alpha: 1)
    }
}
