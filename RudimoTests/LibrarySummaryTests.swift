import SwiftUI
import XCTest
@testable import Rudimo

@MainActor
final class LibrarySummaryTests: XCTestCase {
    private let languages = ["ko", "en", "ja", "zh-Hans", "zh-Hant", "es", "fr", "de", "pt-BR", "ru"]

    /// The width of one of the four numbers in the iPad's sidebar: a row of about 250 points, less
    /// three dividers with 8 points on either side, in four.
    private let sidebarColumn: CGFloat = 49

    /// How tall one of the four numbers gets in a column this wide.
    private func height(title: String, value: String, language: String, width: CGFloat) -> CGFloat {
        let item = LibrarySummaryItem(title: title, value: value).environment(\.locale, Locale(identifier: language))
        return UIHostingController(rootView: item).sizeThatFits(in: CGSize(width: width, height: 10_000)).height
    }

    /// "Сего-дня", "Звёз-ды" and "Ge-samt": labels a few points wider than the column were
    /// hyphenated onto two lines.
    func testALabelStaysOnOneLine() {
        // A label that is made smaller to fit is a little less tall than one that is not.
        let oneLine = height(title: "Вс", value: "26", language: "ru", width: sidebarColumn)
        for (title, language) in [("Сегодня", "ru"), ("Звёзды", "ru"), ("Gesamt", "de"), ("Aujourd'hui", "fr"), ("Sequência", "pt-BR")] {
            let tall = height(title: title, value: "26", language: language, width: sidebarColumn)
            XCTAssertLessThanOrEqual(tall, oneLine + 0.5, title)
            XCTAssertGreaterThan(tall, oneLine - 6, title)
        }
    }

    /// A label is made smaller to fit its column, down to half its size; below that it would be cut
    /// short ("Aujourd'…"). The layout says what it needs: no label of any language may need more
    /// than the sidebar's column has, at the default text size and three sizes up.
    func testNoLabelIsCutShortInTheSidebar() throws {
        for language in languages {
            let url = try XCTUnwrap(Bundle.main.url(forResource: language, withExtension: "lproj"), language)
            let strings = try XCTUnwrap(Bundle(url: url), language)
            for key in ["오늘", "연속", "전체", "별"] {
                let title = strings.localizedString(forKey: key, value: nil, table: nil)
                for size in [DynamicTypeSize.large, .xLarge, .xxLarge, .xxxLarge] {
                    let label = WrappingWords(text: title)
                        .font(.caption)
                        .environment(\.locale, Locale(identifier: language))
                        .environment(\.dynamicTypeSize, size)
                    let needed = UIHostingController(rootView: label).sizeThatFits(in: CGSize(width: sidebarColumn, height: 10_000)).width
                    XCTAssertLessThanOrEqual(needed, sidebarColumn + 0.5, "\(language) \(title) at \(size)")
                }
            }
        }
    }

    /// A word is said to fit a width only down to half its size. Narrower than that it would be cut
    /// short, and the layout says what it needs instead.
    func testAWordIsNotSaidToFitWhereItWouldBeCut() {
        func width(_ offered: CGFloat) -> CGFloat {
            let word = WrappingWords(text: "Музыкальная").font(.headline).environment(\.locale, Locale(identifier: "ru"))
            return UIHostingController(rootView: word).sizeThatFits(in: CGSize(width: offered, height: 10_000)).width
        }
        let whole = width(1000)
        XCTAssertGreaterThan(whole, 90)
        XCTAssertEqual(width(whole * 0.7), whole * 0.7, accuracy: 1)
        // At half its size the word measures a little under half its width.
        XCTAssertGreaterThan(width(20), whole * 0.4)
        XCTAssertLessThanOrEqual(width(20), whole * WrappingWords.smallestScale + 1)
    }

    /// At the accessibility sizes four columns cannot hold a time in two lines at any size worth
    /// reading: it wraps as it did, in as many lines as it takes, and is not cut short.
    func testATimeIsNotCutShortAtAccessibilitySizes() {
        func tall(_ value: String) -> CGFloat {
            let item = LibrarySummaryItem(title: "x", value: value)
                .environment(\.locale, Locale(identifier: "de"))
                .environment(\.dynamicTypeSize, .accessibility3)
            return UIHostingController(rootView: item).sizeThatFits(in: CGSize(width: sidebarColumn, height: 10_000)).height
        }
        XCTAssertGreaterThan(tall("9 Std. 7 Min."), tall("9\n7") * 1.5)
    }

    /// "9 Std. 7 Min." in two lines reads "9 Std." over "7 Min.", not "9 Std. 7" over "Min.": in a
    /// time of two parts a number and its unit stay together.
    func testATimeBreaksBetweenItsPartsNotInsideOne() {
        XCTAssertEqual(LibrarySummaryItem.bound("9 Std. 7 Min."), "9\u{00A0}Std. 7\u{00A0}Min.")
        XCTAssertEqual(LibrarySummaryItem.bound("9 小时 7 分钟"), "9\u{00A0}小时 7\u{00A0}分钟")
        XCTAssertEqual(LibrarySummaryItem.bound("9 ч 7 мин"), "9\u{00A0}ч 7\u{00A0}мин")
        // One part may still break after its number, where the column is narrow; nothing else has spaces to tie.
        XCTAssertEqual(LibrarySummaryItem.bound("26 Min."), "26 Min.")
        XCTAssertEqual(LibrarySummaryItem.bound("12 days"), "12 days")
        XCTAssertEqual(LibrarySummaryItem.bound("9시간 7분"), "9시간 7분")
        XCTAssertEqual(LibrarySummaryItem.bound("★ 26"), "★ 26")
    }

    /// "9 Std. 7 Min." stood in four lines, a word each.
    func testATimeTakesTwoLinesAtMost() {
        let twoLines = height(title: "x", value: "9\n7", language: "de", width: sidebarColumn)
        XCTAssertLessThanOrEqual(height(title: "x", value: "9 Std. 7 Min.", language: "de", width: sidebarColumn), twoLines + 0.5)
        XCTAssertLessThanOrEqual(height(title: "x", value: "9 ч 7 мин", language: "ru", width: sidebarColumn), twoLines + 0.5)
        XCTAssertLessThanOrEqual(height(title: "x", value: "12 jours", language: "fr", width: sidebarColumn), twoLines + 0.5)
    }

    /// On a phone a column is about 70 points wide: the short numbers and labels keep one line each,
    /// at their full size.
    func testAPhoneColumnShowsShortTextsOnOneLine() {
        let oneLine = height(title: "x", value: "9", language: "en", width: 70)
        XCTAssertEqual(height(title: "Stars", value: "★ 26", language: "en", width: 70), oneLine, accuracy: 0.5)
        XCTAssertEqual(height(title: "Сегодня", value: "26 мин", language: "ru", width: 70), oneLine, accuracy: 0.5)
        XCTAssertEqual(height(title: "Aujourd'hui", value: "26 min", language: "fr", width: 70), oneLine, accuracy: 0.5)
    }
}
