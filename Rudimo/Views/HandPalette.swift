import SwiftUI
import RudimoAudio

/// The two hand colors, the same in notation, on the highway and on the pads: mint for the left hand
/// and apricot for the right, as on the song stage.
enum HandPalette {
    /// The left hand on a dark background.
    static let mint = Color(red: 0.40, green: 0.94, blue: 0.84)
    /// The right hand on a dark background.
    static let apricot = Color(red: 1, green: 0.64, blue: 0.43)

    // Mint and apricot wash out on a light background (letters fall under 2:1 on white), so the same
    // hues are deepened there until small letters reach 4.5:1 on the cards' light grey as well.
    static let left = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 0.40, green: 0.94, blue: 0.84, alpha: 1)
            : UIColor(red: 0.00, green: 0.48, blue: 0.43, alpha: 1)
    })
    static let right = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 1, green: 0.64, blue: 0.43, alpha: 1)
            : UIColor(red: 0.75, green: 0.27, blue: 0.05, alpha: 1)
    })
}

extension Hand {
    var color: Color { self == .left ? HandPalette.left : HandPalette.right }
}
