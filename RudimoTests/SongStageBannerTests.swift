import SwiftUI
import XCTest
@testable import Rudimo

final class SongStageBannerTests: XCTestCase {
    private let languages = ["ko", "en", "ja", "zh-Hans", "zh-Hant", "es", "fr", "de", "pt-BR", "ru"]

    private func strings(_ language: String) throws -> Bundle {
        let url = try XCTUnwrap(Bundle.main.url(forResource: language, withExtension: "lproj"), language)
        return try XCTUnwrap(Bundle(url: url), language)
    }

    // MARK: The band's picture

    func testTheBannerShowsTheWholeBandAtEveryDisplayScale() {
        for scale: CGFloat in [1, 2, 3] {
            let size = SongStageBanner.artSize(displayScale: scale)
            let pixel = PixelBandView.pixel(in: size, displayScale: scale)
            // Where the players are drawn (PixelBandView's rooftop): the bass player's body starts 91
            // columns left of the middle, the keyboard ends 94 columns right of it.
            XCTAssertGreaterThanOrEqual(size.width / 2 / pixel, 94, "columns each side of the middle at \(scale)x")
            // The stage's 78 rows, from the lamps over it to the edge of its floor.
            XCTAssertGreaterThanOrEqual(size.height / pixel, 78, "rows at \(scale)x")
        }
    }

    func testTheBannerShowsTheSamePartOfThePictureOnEveryScreen() {
        for scale: CGFloat in [1, 2, 3] {
            let size = SongStageBanner.artSize(displayScale: scale)
            let pixel = PixelBandView.pixel(in: size, displayScale: scale)
            XCTAssertEqual(size.width / pixel, CGFloat(PixelBandView.bandSize.columns), accuracy: 0.001, "\(scale)x")
            XCTAssertEqual(size.height / pixel, CGFloat(PixelBandView.bandSize.rows), accuracy: 0.001, "\(scale)x")
            // A whole number of device pixels per pixel of the picture, and for the picture as a whole.
            XCTAssertEqual((pixel * scale).rounded(), pixel * scale, accuracy: 0.001, "\(scale)x")
            XCTAssertEqual((size.width * scale).rounded(), size.width * scale, accuracy: 0.001, "\(scale)x")
            XCTAssertEqual((size.height * scale).rounded(), size.height * scale, accuracy: 0.001, "\(scale)x")
        }
        XCTAssertEqual(SongStageBanner.artSize(displayScale: 2), CGSize(width: 96, height: 42))
    }

    // MARK: The caption

    private func caption(_ songs: Int, _ language: String) throws -> String {
        SongStageBanner.caption(songs: songs, bundle: try strings(language), locale: Locale(identifier: language))
    }

    func testTheCaptionCountsItsSongs() throws {
        XCTAssertEqual(try caption(8, "ko"), "루디먼트로 만든 8곡을 리듬 게임으로")
        XCTAssertEqual(try caption(8, "en"), "8 songs built from rudiments, played as a rhythm game")
        XCTAssertEqual(try caption(1, "en"), "1 song built from rudiments, played as a rhythm game")
        XCTAssertEqual(try caption(1, "de"), "1 Song aus Rudiments als Rhythmusspiel")
        XCTAssertEqual(try caption(8, "de"), "8 Songs aus Rudiments als Rhythmusspiel")
        XCTAssertEqual(try caption(1, "es"), "1 canción basada en rudimentos, en un juego de ritmo")
        XCTAssertEqual(try caption(8, "es"), "8 canciones basadas en rudimentos, en un juego de ritmo")
        XCTAssertEqual(try caption(1, "fr"), "1 morceau composé de rudiments, façon jeu de rythme")
        XCTAssertEqual(try caption(8, "fr"), "8 morceaux composés de rudiments, façon jeu de rythme")
        XCTAssertEqual(try caption(1, "pt-BR"), "1 música baseada em rudimentos, em um jogo de ritmo")
        XCTAssertEqual(try caption(8, "pt-BR"), "8 músicas baseadas em rudimentos, em um jogo de ritmo")
    }

    /// Russian has three forms: 1 and 21 take one, 2 to 4 and 22 another, 5 to 20 a third.
    func testTheRussianCaptionFollowsTheNumber() throws {
        let rest = " из рудиментов в формате ритм-игры"
        XCTAssertEqual(try caption(1, "ru"), "1 композиция" + rest)
        XCTAssertEqual(try caption(3, "ru"), "3 композиции" + rest)
        XCTAssertEqual(try caption(8, "ru"), "8 композиций" + rest)
        XCTAssertEqual(try caption(11, "ru"), "11 композиций" + rest)
        XCTAssertEqual(try caption(21, "ru"), "21 композиция" + rest)
        XCTAssertEqual(try caption(22, "ru"), "22 композиции" + rest)
    }

    // MARK: The band next to the words

    /// The banner as it is drawn, this wide: its pixels.
    private struct Rendered {
        let width: Int, height: Int
        private let context: CGContext

        init(_ image: CGImage) throws {
            width = image.width
            height = image.height
            // The context owns its pixels; they are read while it is alive.
            context = try XCTUnwrap(CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                              bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }

        func isColor(_ rgb: UInt32, x: Int, y: Int, within: Int = 3) -> Bool {
            guard let data = context.data, (0..<width).contains(x), (0..<height).contains(y) else { return false }
            let at = data.assumingMemoryBound(to: UInt8.self) + (y * width + x) * 4
            return abs(Int(at[0]) - Int(rgb >> 16 & 0xff)) <= within && abs(Int(at[1]) - Int(rgb >> 8 & 0xff)) <= within
                && abs(Int(at[2]) - Int(rgb & 0xff)) <= within
        }

        func count(of rgb: UInt32, within: Int = 3) -> Int {
            var found = 0
            for y in 0..<height { for x in 0..<width where isColor(rgb, x: x, y: y, within: within) { found += 1 } }
            return found
        }
    }

    @MainActor
    private func render(width: CGFloat, _ language: String, size: DynamicTypeSize = .large, scale: CGFloat = 2) throws -> Rendered {
        let locale = Locale(identifier: language)
        let banner = SongStageBanner(title: String(localized: "곡 스테이지", bundle: try strings(language), locale: locale),
                                     caption: try caption(8, language))
            .frame(width: width)
            .environment(\.locale, locale)
            .environment(\.dynamicTypeSize, size)
            .environment(\.displayScale, scale)
        let renderer = ImageRenderer(content: banner)
        renderer.scale = scale
        return try Rendered(try XCTUnwrap(renderer.cgImage, language))
    }

    /// The columns of the rendered banner that hold the band's picture, in pixels; empty when the
    /// banner shows no band. The picture has a purple sky, 0x45324e, a color nothing else in the
    /// banner has, and the sky runs across all of its width.
    @MainActor
    private func bandColumns(width: CGFloat, _ language: String, size: DynamicTypeSize = .large,
                             scale: CGFloat = 2) throws -> Range<Int> {
        let image = try render(width: width, language, size: size, scale: scale)
        let columns = (0..<image.width).filter { x in (0..<image.height).filter { image.isColor(0x45324e, x: x, y: $0) }.count >= 4 }
        guard let first = columns.first, let last = columns.last else { return 0..<0 }
        return first..<(last + 1)
    }

    @MainActor
    private func showsBand(width: CGFloat, _ language: String, size: DynamicTypeSize = .large,
                           scale: CGFloat = 2) throws -> Bool {
        try !bandColumns(width: width, language, size: size, scale: scale).isEmpty
    }

    /// The picture on screen, not only the size it is asked for: as wide as `artSize` says, which is
    /// the 192 columns with both outer players. (Fixed at 96 points, a 3x screen showed 144.)
    @MainActor
    func testTheRenderedBandIsAsWideAsItsWholePicture() throws {
        for (scale, width) in [(CGFloat(2), CGFloat(282)), (3, 384)] {
            let columns = try bandColumns(width: width, "en", scale: scale)
            let expected = SongStageBanner.artSize(displayScale: scale).width * scale
            // Three pixels of leeway: the picture's rounded corners take the sky off its outermost columns.
            XCTAssertEqual(CGFloat(columns.count), expected, accuracy: 3, "\(scale)x")
            let pixel = PixelBandView.pixel(in: SongStageBanner.artSize(displayScale: scale), displayScale: scale) * scale
            XCTAssertEqual(CGFloat(columns.count) / pixel, CGFloat(PixelBandView.bandSize.columns), accuracy: 3, "\(scale)x")
        }
    }

    /// The two outer players themselves, not only a picture of the right width: the bass player's
    /// instrument left of the drummer and the keyboard right of him, where the rooftop draws them
    /// (PixelBandView's `bandmate`: the bass body around column -87, row 49; the keys' top at
    /// columns 72 to 91, row 47).
    @MainActor
    func testBothOuterPlayersAreInTheRenderedBand() throws {
        for (scale, width) in [(CGFloat(2), CGFloat(282)), (3, 384)] {
            let image = try render(width: width, "en", scale: scale)
            let art = SongStageBanner.artSize(displayScale: scale)
            let pixel = Int((PixelBandView.pixel(in: art, displayScale: scale) * scale).rounded())
            // The picture is the first thing in the banner, 10 points in, and centered in its height.
            let left = Int(10 * scale), top = (image.height - Int(art.height * scale)) / 2
            func at(column: Int, row: Int) -> (x: Int, y: Int) {
                // Column 0 of the picture is 96 left of its middle; the stage's row 0 is 3 rows down.
                (left + (column + 96) * pixel + pixel / 2, top + (row + 3) * pixel + pixel / 2)
            }
            let bass = at(column: -87, row: 49), keys = at(column: 75, row: 47)
            XCTAssertTrue(image.isColor(0xb47771, x: bass.x, y: bass.y), "bass at \(scale)x")
            XCTAssertTrue(image.isColor(0xcb9d8b, x: keys.x, y: keys.y), "keys at \(scale)x")
        }
    }

    /// Without the band, at the accessibility sizes, the words are still there.
    @MainActor
    func testTheWordsShowAtAccessibilitySizes() throws {
        for language in ["en", "ru", "ja"] {
            let image = try render(width: 384, language, size: .accessibility3, scale: 3)
            XCTAssertGreaterThan(image.count(of: 0xffffff, within: 12), 400, "title, \(language)")
            XCTAssertGreaterThan(image.count(of: 0x66f0d6, within: 12), 400, "caption (mint), \(language)")
            XCTAssertEqual(image.count(of: 0x45324e), 0, "no band, \(language)")
        }
    }

    /// The card in the iPad's sidebar is about 282 points wide. Without the band the banner is one
    /// more dark row there.
    @MainActor
    func testTheBandShowsInTheIPadSidebarInEveryLanguage() throws {
        for language in languages {
            XCTAssertTrue(try showsBand(width: 282, language), language)
        }
    }

    /// 319 points: the banner on the narrowest 3x phones, 375 points wide, where the band is wider.
    @MainActor
    func testTheBandShowsOnEveryPhoneInEveryLanguage() throws {
        for language in languages {
            XCTAssertTrue(try showsBand(width: 319, language, scale: 3), language)
            XCTAssertTrue(try showsBand(width: 384, language, scale: 3), language)
        }
    }

    /// Next to the band the words had 92 points, whatever they were: "Музыкальная" was cut where
    /// they ended. At the largest regular text size one more point of width brought the band back
    /// and broke the title that had just fitted.
    @MainActor
    func testTheBandGivesWayBeforeAWordIsCut() throws {
        XCTAssertFalse(try showsBand(width: 265, "ru", size: .xxxLarge))
        XCTAssertFalse(try showsBand(width: 266, "ru", size: .xxxLarge))
        // 266 points at the default size: room for the band and 92 points of words.
        XCTAssertFalse(try showsBand(width: 266, "ru"))
        XCTAssertTrue(try showsBand(width: 266, "en"))
        XCTAssertFalse(try showsBand(width: 265, "en"))
    }

    /// "楽曲ステージ" has no space to break at, and the system breaks it before its last character
    /// when it is short of room by any amount. Next to the band it stays on one line, or the band
    /// goes: where the words get their 92 points and no more, the title is two thirds of a point
    /// wider than that.
    @MainActor
    func testTheBandGivesWayBeforeAJapaneseTitleIsBroken() throws {
        XCTAssertTrue(try showsBand(width: 282, "ja"))
        XCTAssertFalse(try showsBand(width: 266, "ja"))
        XCTAssertTrue(try showsBand(width: 267, "ja"))
        XCTAssertTrue(try showsBand(width: 266, "zh-Hans"))
    }

    /// With larger text the words need more room than the 92 points they get at the default size.
    @MainActor
    func testTheBandGivesWayToLargerText() throws {
        for language in languages {
            XCTAssertFalse(try showsBand(width: 282, language, size: .xxxLarge), language)
            XCTAssertFalse(try showsBand(width: 384, language, size: .accessibility1, scale: 3), language)
        }
    }

    // MARK: Words that stay whole

    private func words(_ text: String) -> [String]? {
        WrappingWords.words(in: text)?.map { ($0.glued ? "+" : "") + $0.text }
    }

    func testTextBreaksAtSpaces() {
        XCTAssertEqual(words("곡 스테이지"), ["곡", "스테이지"])
        XCTAssertEqual(words("Музыкальная сцена"), ["Музыкальная", "сцена"])
        XCTAssertEqual(words("8 songs built from rudiments, played"), ["8", "songs", "built", "from", "rudiments,", "played"])
        XCTAssertEqual(words("  two   spaces\nand a line "), ["two", "spaces", "and", "a", "line"])
        XCTAssertEqual(words(""), [])
    }

    /// A line may end after a hyphen that is already there; what follows it sits against it.
    func testTextBreaksAfterAHyphen() {
        XCTAssertEqual(words("Song-Bühne"), ["Song-", "+Bühne"])
        XCTAssertEqual(words("в формате ритм-игры"), ["в", "формате", "ритм-", "+игры"])
        XCTAssertEqual(words("-5 re- a-b-c"), ["-5", "re-", "a-", "+b-", "+c"])
    }

    /// "90 %" in French is written with a space that must not end a line.
    func testTextStaysTogetherAcrossANoBreakSpace() {
        XCTAssertEqual(words("Précision 90\u{202F}%"), ["Précision", "90\u{202F}%"])
        XCTAssertEqual(words("9\u{00A0}Std. 7\u{00A0}Min."), ["9\u{00A0}Std.", "7\u{00A0}Min."])
    }

    /// Chinese and Japanese have no spaces between words and break between characters: the system
    /// wraps them.
    func testChineseAndJapaneseAreLeftToTheSystem() {
        XCTAssertNil(words("楽曲ステージ"))
        XCTAssertNil(words("ルーディメンツで作った8曲をリズムゲームで"))
        XCTAssertNil(words("在节奏游戏中演奏 8 首由基本功编成的歌曲"))
        XCTAssertNil(words("歌曲舞台"))
        XCTAssertNotNil(words("루디먼트로 만든 8곡을 리듬 게임으로"))
    }

    func testEveryLanguagesBannerWordsAreKnown() throws {
        // The strings the banner shows, in every language of the catalog: either words or left whole.
        for language in languages {
            let text = try caption(8, language)
            let split = WrappingWords.words(in: text)
            if ["ja", "zh-Hans", "zh-Hant"].contains(language) {
                XCTAssertNil(split, language)
            } else {
                let words = try XCTUnwrap(split, language)
                XCTAssertGreaterThan(words.count, 3, language)
                XCTAssertEqual(words.map(\.text).joined().count, text.filter { !$0.isWhitespace }.count, language)
            }
        }
    }

    func testLinesBreakOnlyBetweenWords() {
        // Three words of 50, 30 and 40 points with 4 points between them.
        let widths: [CGFloat] = [50, 30, 40], gaps: [CGFloat] = [4, 4, 4]
        XCTAssertEqual(WordFlow.lines(widths: widths, gaps: gaps, limit: 200), [0..<3])
        XCTAssertEqual(WordFlow.lines(widths: widths, gaps: gaps, limit: 128), [0..<3])
        XCTAssertEqual(WordFlow.lines(widths: widths, gaps: gaps, limit: 127), [0..<2, 2..<3])
        XCTAssertEqual(WordFlow.lines(widths: widths, gaps: gaps, limit: 84), [0..<2, 2..<3])
        XCTAssertEqual(WordFlow.lines(widths: widths, gaps: gaps, limit: 83), [0..<1, 1..<3])
        XCTAssertEqual(WordFlow.lines(widths: widths, gaps: gaps, limit: 60), [0..<1, 1..<2, 2..<3])
        XCTAssertEqual(WordFlow.lines(widths: [], gaps: [], limit: 60), [])
    }

    /// A word wider than the line keeps a line to itself; it is never dropped or cut by the layout.
    func testAWordWiderThanTheLineGetsItsOwnLine() {
        XCTAssertEqual(WordFlow.lines(widths: [120, 20, 20], gaps: [4, 4, 4], limit: 100), [0..<1, 1..<3])
        XCTAssertEqual(WordFlow.lines(widths: [20, 120, 20], gaps: [4, 4, 4], limit: 100), [0..<1, 1..<2, 2..<3])
        XCTAssertEqual(WordFlow.lines(widths: [20, 20], gaps: [4, 4], limit: 0), [0..<1, 1..<2])
    }

    /// The halves of a hyphenated word have no space between them.
    func testGluedWordsTakeNoGap() {
        XCTAssertEqual(WordFlow.lines(widths: [40, 30, 30], gaps: [4, 4, 0], limit: 104), [0..<3])
        XCTAssertEqual(WordFlow.lines(widths: [40, 30, 30], gaps: [4, 4, 0], limit: 103), [0..<2, 2..<3])
    }
}
