import Charts
import RudimentAudio
import SwiftUI

/// Timing breakdown shown on the challenge result screen.
struct TimingAnalysisView: View {
    let analysis: TimingAnalysis
    let rudiment: Rudiment?
    /// Microphone input can't tell hands apart, so per-hand numbers are hidden.
    var showHands = true

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(String(localized: "타이밍 분석")).font(.headline)

            HStack(spacing: 10) {
                stat(String(localized: "평균"), Self.offsetText(analysis.meanMs), tint: Self.tint(analysis.meanMs))
                stat(String(localized: "안정도"), "±\(Int(analysis.spreadMs.rounded())) ms",
                     tint: analysis.spreadMs < 25 ? .green : analysis.spreadMs < 45 ? .orange : .red)
            }

            Chart(analysis.histogram) { bin in
                BarMark(x: .value(String(localized: "오차"), bin.lowerMs + TimingAnalysis.binWidthMs / 2),
                        y: .value(String(localized: "타수"), bin.count),
                        width: .ratio(0.85))
                    .foregroundStyle(abs(bin.lowerMs + TimingAnalysis.binWidthMs / 2) <= 35 ? Color.green : Color.orange)
                RuleMark(x: .value("0", 0)).foregroundStyle(.secondary).lineStyle(StrokeStyle(lineWidth: 1, dash: [3]))
            }
            .chartXScale(domain: -TimingAnalysis.rangeMs...TimingAnalysis.rangeMs)
            .chartXAxis {
                AxisMarks(values: [-100, -50, 0, 50, 100]) { value in
                    AxisGridLine()
                    AxisValueLabel { Text("\(value.as(Int.self) ?? 0)") }
                }
            }
            .frame(height: 120)
            .accessibilityLabel(String(localized: "빠름 \(analysis.early) · 정확 \(analysis.onTime) · 느림 \(analysis.late)"))

            HStack {
                Label(String(localized: "빠름 \(analysis.early)"), systemImage: "arrow.left")
                Spacer()
                Text(String(localized: "정확 \(analysis.onTime)"))
                Spacer()
                Label(String(localized: "느림 \(analysis.late)"), systemImage: "arrow.right")
                    .labelStyle(TrailingIconLabelStyle())
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)

            if showHands, !analysis.hands.isEmpty {
                HStack(spacing: 10) {
                    ForEach([Hand.right, .left], id: \.self) { hand in
                        if let stats = analysis.hands[hand] {
                            stat(hand == .right ? String(localized: "오른손") : String(localized: "왼손"),
                                 "\(Self.offsetText(stats.meanMs)) · ±\(Int(stats.spreadMs.rounded()))",
                                 tint: hand.color)
                        }
                    }
                }
            }

            if let index = analysis.weakestStroke, let rudiment, rudiment.strokes.indices.contains(index) {
                HStack(spacing: 10) {
                    StrokeGlyph(stroke: rudiment.strokes[index], size: 22)
                    Text(String(localized: "\(index + 1)번째 음에서 가장 많이 흔들렸어요. 이 음만 따로 천천히 연습해 보세요."))
                        .font(.subheadline)
                }
            }
        }
        .padding()
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16))
    }

    static func offsetText(_ ms: Double) -> String {
        let value = Int(ms.rounded())
        if abs(value) < 3 { return String(localized: "정확") }
        return value < 0 ? String(localized: "빠름 \(-value)ms") : String(localized: "느림 \(value)ms")
    }

    private static func tint(_ ms: Double) -> Color {
        abs(ms) < 10 ? .green : abs(ms) < 25 ? .orange : .red
    }

    private func stat(_ title: String, _ value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.subheadline.monospacedDigit().weight(.semibold)).foregroundStyle(tint)
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.title
            configuration.icon
        }
    }
}

/// Accuracy and tempo over past challenges of one rudiment.
struct ChallengeHistoryView: View {
    @Environment(UserLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    let rudiment: Rudiment

    var body: some View {
        let records = library.challengeHistory[rudiment.id] ?? []
        NavigationStack {
            List {
                if records.isEmpty {
                    Text(String(localized: "아직 챌린지 기록이 없어요."))
                        .foregroundStyle(.secondary)
                } else {
                    Section(String(localized: "정확도")) {
                        Chart(Array(records.enumerated()), id: \.offset) { index, record in
                            LineMark(x: .value(String(localized: "회차"), index + 1),
                                     y: .value(String(localized: "정확도"), record.accuracy * 100))
                            PointMark(x: .value(String(localized: "회차"), index + 1),
                                      y: .value(String(localized: "정확도"), record.accuracy * 100))
                                .foregroundStyle(record.accuracy >= ScoreKeeper.ladderPassAccuracy ? .green : .orange)
                        }
                        .chartYScale(domain: 0...100)
                        .frame(height: 160)
                    }
                    Section(String(localized: "템포")) {
                        Chart(Array(records.enumerated()), id: \.offset) { index, record in
                            LineMark(x: .value(String(localized: "회차"), index + 1),
                                     y: .value("BPM", record.bpm))
                                .interpolationMethod(.stepEnd)
                        }
                        .frame(height: 140)
                    }
                    Section(String(localized: "최근 기록")) {
                        ForEach(records.reversed()) { record in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(record.date.formatted(date: .abbreviated, time: .shortened))
                                    Text("\(record.bpm) BPM · \(percentText(record.accuracy)) · \(TimingAnalysisView.offsetText(record.meanMs))")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if record.microphone { Image(systemName: "mic.fill").foregroundStyle(.secondary) }
                                StarsView(stars: record.stars, size: 11)
                            }
                        }
                    }
                }
            }
            .navigationTitle(rudiment.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "완료")) { dismiss() }
                }
            }
        }
    }
}
