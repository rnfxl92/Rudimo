import AVFAudio
import XCTest
@testable import Rudimo
@testable import RudimoAudio

@MainActor
final class StageSnareTests: XCTestCase {
    func testSameHandDoubleKeepsTheFirstStrokesTail() throws {
        let gap = 2_880 // 60 ms at 48 kHz
        let accent = try render([(0, true, false)], frames: 9_600)
        let second = try render([(gap, false, false)], frames: 9_600)
        let double = try render([(0, true, false), (gap, false, false)], frames: 9_600)
        let overlap = gap..<6_000
        XCTAssertGreaterThan(rms(accent[overlap]), 0.001)
        XCTAssertGreaterThan(rms(second[overlap]), 0.001)
        let error = overlap.map { double[$0] - accent[$0] - second[$0] }
        XCTAssertLessThan(rms(error[...]), 0.0001)
    }

    func testDynamicsUseDistinctRecordingsAndRespondOnTouch() throws {
        for flam in [false, true] {
            let count = flam ? 3 : 4
            let stride = 24_000
            func takes(accent: Bool) throws -> [[Float]] {
                let hits = (0..<count).map { ($0 * stride, accent, flam) }
                let audio = try render(hits, frames: count * stride)
                return (0..<count).map { index in
                    let start = index * stride
                    return Array(audio[start..<start + 4_800])
                }
            }
            let regular = try takes(accent: false)
            let accents = try takes(accent: true)
            for group in [regular, accents] {
                for (index, hit) in group.enumerated() {
                    XCTAssertGreaterThan(hit.prefix(48).map(abs).max() ?? 0, 0.001)
                    for earlier in group.prefix(index) {
                        let dot = zip(hit, earlier).reduce(Float(0)) { $0 + $1.0 * $1.1 }
                        let similarity = dot / (Float(hit.count) * rms(hit[...]) * rms(earlier[...]))
                        XCTAssertLessThan(abs(similarity), 0.98)
                    }
                }
            }
            let strongestRegular = try XCTUnwrap(regular.map { rms($0[...]) }.max())
            let weakestAccent = try XCTUnwrap(accents.map { rms($0[...]) }.min())
            XCTAssertGreaterThan(weakestAccent, 1.45 * strongestRegular)
            if flam {
                for hit in regular + accents {
                    XCTAssertGreaterThan(rms(hit[0..<480]), 0.001)
                    let peak = try XCTUnwrap(hit.indices.max { abs(hit[$0]) < abs(hit[$1]) })
                    XCTAssertTrue((480..<960).contains(peak), "Main flam strike should follow the grace within 20 ms")
                }
            }
        }
    }

    func testOnlyMatchedStrokesInheritFlamsAndAccents() throws {
        let chart = try SongChart(take: StageSong.snareParadiddle.first)
        let note = try XCTUnwrap(chart.expectedNotes().first {
            $0.accent && chart.notes[$0.strokeIndex].stroke.ornament == .flam
        })
        for grade in [Grade.perfect, .good, .ok] {
            let stroke = chart.playedStroke(for: Judgment(grade: grade, offsetMs: 0, note: note))
            XCTAssertEqual(stroke?.ornament, .flam)
            XCTAssertEqual(stroke?.accent, true)
        }
        XCTAssertNil(chart.playedStroke(for: Judgment(grade: .wrongHand, offsetMs: 0, note: note)))
        XCTAssertNil(chart.playedStroke(for: nil))
    }

    func testRestartClearsPadTailsOnA44100HzOutput() throws {
        let engine = AVAudioEngine()
        let snare = try StageSnare(in: engine)
        let output = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2))
        try engine.enableManualRenderingMode(.offline, format: output, maximumFrameCount: 1_024)
        let block = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: output, frameCapacity: 1_024))
        func peak() throws -> Float {
            let status = try engine.renderOffline(1_024, to: block)
            XCTAssertEqual(status, .success)
            let channel = try XCTUnwrap(block.floatChannelData?[0])
            return UnsafeBufferPointer(start: channel, count: Int(block.frameLength)).map(abs).max() ?? 0
        }
        try engine.start()
        defer { engine.stop() }
        snare.hit(.right, accent: true, flam: false)
        XCTAssertGreaterThan(try peak(), 0.01)
        engine.stop()
        snare.stop()
        try engine.start()
        _ = try peak() // Drain the sample-rate converter.
        XCTAssertLessThan(try peak(), 0.0001)
        snare.hit(.left, accent: false, flam: false)
        XCTAssertGreaterThan(try peak(), 0.01)
    }

    private func rms(_ samples: ArraySlice<Float>) -> Float {
        sqrt(samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count))
    }

    private func render(_ hits: [(frame: Int, accent: Bool, flam: Bool)], frames: Int) throws -> [Float] {
        let engine = AVAudioEngine()
        let snare = try StageSnare(in: engine)
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2))
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 1_024)
        let block = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1_024))
        try engine.start()
        defer { snare.stop(); engine.stop() }
        var result: [Float] = []
        func advance(to end: Int) throws {
            while result.count < end {
                let length = min(Int(block.frameCapacity), end - result.count)
                let status = try engine.renderOffline(AVAudioFrameCount(length), to: block)
                guard status == .success, block.frameLength == AVAudioFrameCount(length) else {
                    throw CocoaError(.fileReadUnknown)
                }
                let channel = try XCTUnwrap(block.floatChannelData?[0])
                result.append(contentsOf: UnsafeBufferPointer(start: channel, count: length))
            }
        }
        for hit in hits {
            try advance(to: hit.frame)
            snare.hit(.left, accent: hit.accent, flam: hit.flam)
        }
        try advance(to: frames)
        return result
    }
}
