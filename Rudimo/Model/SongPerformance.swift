import AVFAudio
import Combine
import Foundation
import Observation
import QuartzCore
import RudimoAudio

@MainActor @Observable
final class SongPerformance {
    enum Phase {
        case selection, padPractice, playing, result

        var usesAudio: Bool { self == .padPractice || self == .playing }
    }

    enum AudioStop {
        case interruption, outputChanged

        var message: String {
            switch self {
            case .interruption: String(localized: "오디오가 중단됐어요. 곡을 다시 시작해 주세요.")
            case .outputChanged: String(localized: "오디오 장치가 바뀌어서 재생을 멈췄어요. 다시 재생해 주세요.")
            }
        }
    }

    private(set) var phase = Phase.selection
    private(set) var take = SongTake.first
    private(set) var padStep = FirstCountTutorial.PadStep.left
    private(set) var chart: SongChart?
    private(set) var score = ScoreKeeper(sampleRate: 1000)
    private(set) var elapsed: TimeInterval = 0
    private(set) var duration: TimeInterval = 0
    private(set) var firstVisible = 0
    private(set) var nextNote = 0
    private(set) var playedNotes: Set<Int> = []
    struct Strike {
        static let lifetime: TimeInterval = 0.28
        let hand: Hand
        /// Audible song position when the user pressed, before input calibration.
        let time: TimeInterval
        let judgment: Judgment?

        /// A matched note is ahead of the receiver for an early tap and centered for an on-time tap.
        var secondsToNote: TimeInterval { -(judgment?.offsetMs ?? 0) / 1000 }
    }

    private(set) var recentStrikes: [Strike] = []
    private(set) var lastGrade: Grade?
    private(set) var judgmentTime = -Double.infinity
    var errorMessage: String?

    @ObservationIgnored private var audio: SongAudioPlayer?
    @ObservationIgnored private var inputOffset: TimeInterval = 0
    /// How long after a note crosses the line on screen a hit still counts for it.
    var lateHitSeconds: TimeInterval { score.windows.ok }
    /// The song position the stage shows: later than the song by the input offset. A hit is judged
    /// that much earlier than it lands, so a note is on the judgment line exactly when a hit on it is
    /// on time (and, with earphones that play late, when it is heard).
    var displayElapsed: TimeInterval { elapsed - inputOffset }
    @ObservationIgnored private var audioStops: AnyCancellable?
    private let onFinish: (SongTake, Int, Double) -> Void

    init(notificationCenter: NotificationCenter = .default,
         onFinish: @escaping (SongTake, Int, Double) -> Void = { _, _, _ in }) {
        self.onFinish = onFinish
        let interruptions = notificationCenter.publisher(for: AVAudioSession.interruptionNotification)
        let disconnections = notificationCenter.publisher(for: AVAudioSession.routeChangeNotification)
        audioStops = interruptions.merge(with: disconnections)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                if note.name == AVAudioSession.interruptionNotification,
                   (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue {
                    self?.stopForAudioIssue(.interruption)
                } else if note.name == AVAudioSession.routeChangeNotification,
                          (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt) == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                    self?.stopForAudioIssue(.outputChanged)
                }
            }
    }

    func openTutorial(sound: Bool) {
        leave()
        take = .firstCount
        padStep = .left
        score = ScoreKeeper(sampleRate: 1000)
        phase = .padPractice
        guard sound else { return }
        do {
            let player = try SongAudioPlayer(url: take.resource("mp3"))
            try player.preparePads()
            audio = player
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func practicePad(_ hand: Hand) {
        guard phase == .padPractice else { return }
        if let audio, !audio.isRunning { stopForAudioIssue(.outputChanged); return }
        audio?.hit(hand, accent: false)
        padStep.press(hand)
    }

    func start(_ take: SongTake, offsetMs: Double) {
        leave()
        do {
            let chart = try SongChart(take: take)
            let player = try SongAudioPlayer(url: take.resource("mp3"))
            var keeper = ScoreKeeper(sampleRate: 1000)
            keeper.add(chart.expectedNotes())
            try player.start(beatDuration: chart.initialBeatDuration, firstBeat: chart.firstBeat)
            self.take = take
            self.chart = chart
            audio = player
            duration = player.duration
            inputOffset = offsetMs / 1000
            score = keeper
            firstVisible = 0
            nextNote = 0
            playedNotes = []
            lastGrade = nil
            judgmentTime = -.infinity
            elapsed = player.position(at: CACurrentMediaTime())
            phase = .playing
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func update(at hostTime: TimeInterval) {
        guard phase == .playing, let audio, let chart else { return }
        guard audio.isRunning else { stopForAudioIssue(.outputChanged); return }
        elapsed = audio.position(at: hostTime)
        if let first = recentStrikes.first, elapsed - first.time >= Strike.lifetime {
            recentStrikes.removeAll { elapsed - $0.time >= Strike.lifetime }
        }
        // What is drawn and what counts as the next note go by the position the stage shows.
        let ms = displayElapsed * 1000
        // A note is drawn until it has fallen out of the highway, and while it can still be hit.
        while firstVisible < chart.notes.count
                && Double(chart.notes[firstVisible].millisecond) < ms - max(240, lateHitSeconds * 1000) {
            firstVisible += 1
        }
        while nextNote < chart.notes.count && Double(chart.notes[nextNote].millisecond) < ms {
            nextNote += 1
        }
        let compensated = displayElapsed * 1000
        if let first = score.pending.first, Double(first.time) < compensated - score.windows.ok * 1000 {
            if let missed = score.expire(before: compensated).last {
                lastGrade = missed.grade
                judgmentTime = elapsed
            }
        }
        // Notes close to EOF keep their calibrated late window after the backing track ends.
        if elapsed >= duration, score.pending.isEmpty {
            elapsed = duration
            audio.stop()
            self.audio = nil
            phase = .result
            onFinish(take, score.score, score.accuracy)
        }
    }

    func tap(_ hand: Hand, at hostTime: TimeInterval, sound: Bool) {
        guard phase == .playing, let audio else { return }
        let time = audio.position(at: hostTime)
        let judgment = score.tap(hand: hand, at: (time - inputOffset) * 1000)
        recentStrikes.append(Strike(hand: hand, time: time, judgment: judgment))
        if sound {
            let stroke = chart?.playedStroke(for: judgment)
            audio.hit(hand, accent: stroke?.accent == true, flam: stroke?.ornament == .flam)
        }
        if let judgment {
            playedNotes.insert(judgment.note.strokeIndex)
            lastGrade = judgment.grade
            judgmentTime = time
        }
    }

    func leave() {
        audio?.stop()
        audio = nil
        chart = nil
        recentStrikes.removeAll(keepingCapacity: true)
        errorMessage = nil
        phase = .selection
    }

    func stopForAudioIssue(_ reason: AudioStop) {
        guard phase.usesAudio, audio != nil else { return }
        leave()
        errorMessage = reason.message
    }
}
