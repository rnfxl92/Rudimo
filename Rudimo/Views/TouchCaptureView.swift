import SwiftUI
import UIKit
import RudimoAudio

/// Capture touches at their hardware timestamp for both the challenge and song stages.
struct TouchCaptureView: UIViewRepresentable {
    let onTap: (Hand, TimeInterval) -> Void

    func makeUIView(context: Context) -> TouchView {
        let view = TouchView()
        view.onTap = onTap
        return view
    }

    func updateUIView(_ view: TouchView, context: Context) {
        view.onTap = onTap
    }

    final class TouchView: UIView {
        var onTap: ((Hand, TimeInterval) -> Void)?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isMultipleTouchEnabled = true
            backgroundColor = .clear
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            for touch in touches {
                let hand: Hand = touch.location(in: self).x < bounds.midX ? .left : .right
                onTap?(hand, touch.timestamp)
            }
        }
    }
}
