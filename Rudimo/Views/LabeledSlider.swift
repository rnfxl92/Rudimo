import SwiftUI

struct LabeledSlider: View {
    enum Unit {
        /// 0…1 shown as a percentage.
        case percent
        /// Latency offset, -200…300 ms in 5 ms steps.
        case milliseconds
    }

    let title: String
    @Binding var value: Double
    var unit = Unit.percent

    private var text: String {
        switch unit {
        case .percent: "\(Int((value * 100).rounded()))%"
        case .milliseconds: "\(Int(value))ms"
        }
    }

    /// VoiceOver reads "ms" letter by letter, so the spoken value spells the unit out.
    private var spokenText: String {
        switch unit {
        case .percent: text
        case .milliseconds: String(localized: "\(Int(value))밀리초")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // The slider carries the title and value for VoiceOver; this row would only repeat them.
            LabeledContent(title, value: text)
                .accessibilityHidden(true)
            slider
                .accessibilityLabel(title)
                .accessibilityValue(spokenText)
        }
    }

    @ViewBuilder
    private var slider: some View {
        switch unit {
        case .percent: Slider(value: $value, in: 0...1) { Text(title) }
        case .milliseconds: Slider(value: $value, in: -200...300, step: 5) { Text(title) }
        }
    }
}
