import SwiftUI

struct SongStageView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(PracticeController.self) private var practice
    private let library: UserLibrary
    @State private var game: SongPerformance
    @State private var averageBPMs: [SongTake: Int] = [:]
    @State private var showsTouchCalibration = false
    private let backdrop = Color(red: 0.045, green: 0.055, blue: 0.10)

    init(library: UserLibrary) {
        self.library = library
        _game = State(initialValue: SongPerformance(onFinish: library.recordSong))
    }

    var body: some View {
        VStack(spacing: 10) {
            header
            switch game.phase {
            case .selection: selection
            case .padPractice:
                FirstCountWarmupView(step: game.padStep, onPad: game.practicePad) { start(.firstCount) }
            case .playing:
                if let chart = game.chart {
                    SongPlayfield(game: game, chart: chart) { hand, timestamp in
                        game.tap(hand, at: timestamp, sound: practice.settings.gameSounds)
                    }
                }
            case .result: result
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .frame(maxWidth: 1000)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(backdrop.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showsTouchCalibration) {
            CalibrationView(touchOnly: true)
        }
        .task {
            averageBPMs = await SongChart.averageBPMs.value
        }
        .task(id: game.phase) {
            guard game.phase == .playing else { return }
            while !Task.isCancelled, game.phase == .playing {
                game.update(at: CACurrentMediaTime())
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active, game.phase.usesAudio { game.leave() }
        }
        .onChange(of: game.phase) { _, phase in
            UIApplication.shared.isIdleTimerDisabled = phase == .playing && practice.settings.keepScreenOn
        }
        .onDisappear {
            if game.phase == .playing { UIApplication.shared.isIdleTimerDisabled = false }
            game.leave()
        }
        .alert(String(localized: "오디오 오류"), isPresented: Binding(get: { game.errorMessage != nil },
                                                           set: { if !$0 { game.errorMessage = nil } })) {
            Button(String(localized: "확인"), role: .cancel) { }
        } message: { Text(game.errorMessage ?? "") }
    }

    private var header: some View {
        HStack(spacing: 12) {
            if game.phase != .selection {
                Button { game.leave() } label: {
                    Image(systemName: "chevron.left").frame(width: 42, height: 44)
                }
                .accessibilityLabel(String(localized: "곡 선택"))
                .accessibilityIdentifier("song-stage-back")
            }
            VStack(alignment: .leading, spacing: 2) {
                if game.phase == .selection {
                    Text(String(localized: "곡 스테이지")).font(.headline)
                    Text(verbatim: "rnfxl92 / Suno").font(.caption.monospaced()).foregroundStyle(SongPlayfield.mint)
                } else {
                    Text(verbatim: game.take.title).font(.headline)
                    HStack(spacing: 8) {
                        Text(verbatim: game.take.label).foregroundStyle(.secondary)
                        if let bpm = headerBPM {
                            Text("\(bpm) BPM").foregroundStyle(SongPlayfield.mint).layoutPriority(1)
                        }
                    }
                    .font(.caption.monospaced()).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer()
            if game.phase == .playing {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(game.score.score, format: .number)
                        .font(.system(.headline, design: .monospaced, weight: .bold))
                        .accessibilityLabel(String(localized: "점수 \(game.score.score)"))
                    Text(verbatim: "\(clock(min(game.elapsed, game.duration))) / \(clock(game.duration))")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            } else {
                Button { dismiss() } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }
                    .accessibilityLabel(String(localized: "닫기"))
            }
        }
        .foregroundStyle(.white)
    }

    private var selection: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 2) {
                    ForEach(StageSong.snareParadiddle.takes) { take in
                        PixelBandView(beat: 0, lastHand: nil, hitAge: .infinity, take: take.number)
                            .aspectRatio(2.3, contentMode: .fit).clipped()
                    }
                }
                Button { game.openTutorial(sound: practice.settings.gameSounds) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "metronome").font(.title2)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: SongTake.firstCount.title).font(.headline)
                            Text(SongTake.firstCount.label).font(.subheadline)
                            if let best = bestText(for: .firstCount) {
                                Text(verbatim: best).font(.caption.monospacedDigit())
                            }
                        }
                        Spacer()
                        Text(verbatim: takeDetails(.firstCount)).font(.caption.monospacedDigit())
                        Image(systemName: "chevron.right")
                    }
                    .padding(12).frame(maxWidth: .infinity, minHeight: 52)
                    .foregroundStyle(SongPlayfield.mint).background(SongPlayfield.mint.opacity(0.14))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("song-tutorial-first-count")
                Button { showsTouchCalibration = true } label: {
                    HStack {
                        Label(String(localized: "화면 패드 지연 보정"), systemImage: "slider.horizontal.3")
                        Spacer()
                        Text(verbatim: "\(Int(practice.settings.inputOffsetMs)) ms").monospacedDigit()
                        Image(systemName: "chevron.right").accessibilityHidden(true)
                    }
                    .font(.subheadline).padding(.horizontal, 12)
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("song-touch-calibration")
                Label(String(localized: "네 번의 카운트 뒤에 왼쪽(L)·오른쪽(R) 패드로 연주하세요."),
                      systemImage: "metronome")
                    .font(.subheadline).foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 18)],
                          alignment: .leading, spacing: 20) {
                    ForEach(StageSong.all) { song in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(verbatim: song.title).font(.headline)
                                Spacer(minLength: 0)
                                Text(song.difficulty.title).font(.subheadline).foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityAddTraits(.isHeader)
                            HStack(spacing: 8) {
                                ForEach(song.takes) { take in
                                    takeButton(take, song: song)
                                }
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .frame(maxWidth: 780, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
    }

    private func takeButton(_ take: SongTake, song: StageSong) -> some View {
        let color = take.number == 1 ? SongPlayfield.mint : SongPlayfield.apricot
        let details = takeDetails(take)
        let best = bestText(for: take)
        return Button { start(take) } label: {
            HStack(spacing: 8) {
                Image(systemName: "play.fill").font(.caption.bold())
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: take.label).font(.subheadline.monospaced().bold())
                    Text(verbatim: details).font(.caption.monospacedDigit())
                    if let best {
                        Text(verbatim: best).font(.caption.monospacedDigit())
                    }
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 52, maxHeight: .infinity, alignment: .leading)
            .foregroundStyle(color)
            .background(color.opacity(0.14))
            .overlay(alignment: .bottom) { Rectangle().fill(color).frame(height: 2) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "\(song.title) · \(take.label)"))
        .accessibilityValue(Text(verbatim: best.map { "\(details), \($0)" } ?? details))
        .accessibilityIdentifier(song.id == StageSong.snareParadiddle.id ? "song-take-\(take.number)" : "song-take-\(take.id)")
    }

    private var result: some View {
        ScrollView {
            VStack(spacing: 18) {
                PixelBandView(beat: 0, lastHand: nil, hitAge: .infinity, take: game.take.number)
                    .aspectRatio(3.4, contentMode: .fit).clipped()
                if game.take == .firstCount, let chart = game.chart {
                    FirstCountResultsView(lessons: FirstCountTutorial.results(chart: chart, score: game.score))
                    bestResult
                    firstSongButton
                    replayButton.buttonStyle(.bordered).tint(SongPlayfield.mint)
                } else {
                    Text(String(localized: "챌린지 결과")).font(.title2.bold())
                    let rank = ChallengeRank(accuracy: game.score.accuracy)
                    Text(verbatim: rank.rawValue)
                        .font(.system(size: 64, weight: .black, design: .monospaced)).foregroundStyle(rank.color)
                    HStack {
                        resultValue(String(localized: "점수"), game.score.score.formatted())
                        resultValue(String(localized: "정확도"), percentText(game.score.accuracy))
                        resultValue(String(localized: "최대 콤보"), game.score.maxCombo.formatted())
                    }
                    bestResult
                    replayButton.buttonStyle(.borderedProminent).tint(SongPlayfield.mint).foregroundStyle(.black)
                }
                Button(String(localized: "곡 선택")) { game.leave() }
            }
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .padding(.vertical)
        }
    }

    private var firstSongButton: some View {
        let take = StageSong.backbeatSteps.first
        return Button { start(take) } label: {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "첫 곡 연주하기")).font(.headline)
                    Text(verbatim: "\(take.title) · \(take.label)").font(.subheadline)
                }
            } icon: {
                Image(systemName: "play.fill")
            }
            .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.borderedProminent).tint(SongPlayfield.mint).foregroundStyle(.black)
        .accessibilityIdentifier("tutorial-next-song")
    }

    private var replayButton: some View {
        Button { start(game.take) } label: {
            Label(String(localized: "다시 도전"), systemImage: "arrow.clockwise")
                .frame(maxWidth: .infinity).padding(8)
        }
    }

    private func resultValue(_ label: String, _ value: String) -> some View {
        VStack(spacing: 5) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.headline.monospacedDigit())
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var bestResult: some View {
        if let best = bestText(for: game.take) {
            Label(best, systemImage: "trophy").font(.subheadline.monospacedDigit())
        }
    }

    private func bestText(for take: SongTake) -> String? {
        guard let best = library.songBest(for: take) else { return nil }
        let scoreText = best.score.formatted()
        let rankText = best.rank.rawValue
        return String(localized: "최고 \(scoreText)점 · \(rankText)등급")
    }

    private func start(_ take: SongTake) {
        game.start(take, offsetMs: practice.settings.inputOffsetMs)
    }

    private var headerBPM: Int? {
        if game.phase == .playing, let chart = game.chart { return chart.bpm(at: game.elapsed) }
        return averageBPMs[game.take]
    }

    private func takeDetails(_ take: SongTake) -> String {
        let duration = clock(take.duration)
        guard let bpm = averageBPMs[take] else { return duration }
        let tempo = String(localized: "\(bpm) BPM")
        return "\(tempo) · \(duration)"
    }

    private func clock(_ seconds: TimeInterval) -> String {
        Duration.seconds(max(0, seconds).rounded(.down)).formatted(.time(pattern: .minuteSecond))
    }
}
