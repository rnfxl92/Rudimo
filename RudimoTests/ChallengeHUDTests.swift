import SwiftUI
import XCTest
@testable import Rudimo

@MainActor
final class ChallengeHUDTests: XCTestCase {
    /// How tall the lines under the progress bar get in a stage this wide.
    private func height(_ width: CGFloat, accuracy: Double = 0.97, bpm: Int = 120, note: String?,
                        size: DynamicTypeSize = .large) -> CGFloat {
        let stats = HUDStats(accuracy: accuracy, bpm: bpm, note: note).environment(\.dynamicTypeSize, size)
        return UIHostingController(rootView: stats).sizeThatFits(in: CGSize(width: width, height: 10_000)).height
    }

    /// The longest of the translations, French.
    private let note = "Micro · sans distinction des mains"

    func testTheMicrophoneNoteSharesTheLineWhereThereIsRoom() {
        XCTAssertEqual(height(900, note: note), height(900, note: nil), accuracy: 0.5)
    }

    /// Next to accuracy, tempo and stars the note used to be shrunk and then cut with an ellipsis
    /// on a phone. It goes under them instead, whole.
    func testTheMicrophoneNoteGoesUnderTheNumbersWhereItDoesNotFit() {
        let line = height(900, note: nil)
        XCTAssertEqual(height(300, note: nil), line, accuracy: 0.5)
        XCTAssertGreaterThan(height(300, note: note), line * 1.8)
        // Narrower still, the note takes the lines it needs.
        XCTAssertGreaterThan(height(110, note: note), height(300, note: note) + line * 0.8)
    }

    /// The numbers are arranged by their own width. A note too long for one line used to count with
    /// that line's width in every arrangement and threw out the ones the numbers fitted in: the
    /// numbers then stood a line each for no reason.
    func testALongNoteDoesNotBreakUpTheNumbers() {
        let line = height(900, note: nil)
        let long = "Micro · sans distinction entre la main gauche et la main droite"
        XCTAssertEqual(height(260, note: nil), line, accuracy: 0.5)
        XCTAssertGreaterThan(height(260, note: long), line * 2.5)   // the note needs two lines here
        XCTAssertLessThan(height(260, note: long), line * 3.5)      // under one line of numbers
    }

    /// The numbers are drawn over hidden texts that hold their width: the texts on top must be there.
    func testTheNumbersAreDrawn() throws {
        let stats = HUDStats(accuracy: 0.97, bpm: 120, note: nil)
            .frame(width: 400)
            .background(Color.black)
            .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: stats)
        renderer.scale = 2
        let image = try XCTUnwrap(renderer.cgImage)
        let context = try XCTUnwrap(CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                              bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        // Text in the left half, where accuracy and tempo are; the stars are on the right.
        var lit = 0
        for y in 0..<image.height {
            for x in 0..<(image.width / 2) where bytes[(y * image.width + x) * 4] > 90 { lit += 1 }
        }
        XCTAssertGreaterThan(lit, 300)
    }

    /// At the largest text size "Accuracy 100%", the tempo and the stars are wider than a phone.
    /// On one line they were shrunk to 70% and then cut; they get a line each instead.
    func testTheNumbersGetALineEachWhereOneLineIsTooNarrow() {
        let line = height(4000, note: nil, size: .accessibility5)
        XCTAssertGreaterThan(height(300, note: nil, size: .accessibility5), line * 2.2)
        XCTAssertGreaterThan(height(300, note: note, size: .accessibility5), height(300, note: nil, size: .accessibility5) + line * 0.8)
    }

    /// The note must not jump between the two places while the accuracy's digits change mid-run.
    func testTheLayoutDoesNotDependOnTheAccuracyShown() {
        for width in stride(from: CGFloat(200), through: 520, by: 4) {
            let full = height(width, accuracy: 1, note: note)
            XCTAssertEqual(height(width, accuracy: 0.97, note: note), full, accuracy: 0.5, "\(width) pt, 97%")
            XCTAssertEqual(height(width, accuracy: 0.05, note: note), full, accuracy: 0.5, "\(width) pt, 5%")
        }
    }

    /// The first moment of a run shows a tempo of 0; the real one then has two or three digits.
    func testTheLayoutDoesNotDependOnTheTempoShown() {
        for width in stride(from: CGFloat(200), through: 520, by: 4) {
            let full = height(width, bpm: 240, note: note)
            XCTAssertEqual(height(width, bpm: 0, note: note), full, accuracy: 0.5, "\(width) pt, 0 BPM")
            XCTAssertEqual(height(width, bpm: 90, note: note), full, accuracy: 0.5, "\(width) pt, 90 BPM")
        }
    }
}
