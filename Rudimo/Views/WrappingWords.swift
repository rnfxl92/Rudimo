import SwiftUI

/// Text that breaks only between its words.
///
/// The system hyphenates German and Russian as soon as a text wraps, and cuts a word that is a point
/// too wide for its column wherever the column ends. In a title that reads as a mistake. Here every
/// word is laid out whole, and one that is wider than its line shrinks rather than breaks.
///
/// The ideal width is that of the widest word, less a squeeze nobody sees: `ViewThatFits` then takes
/// a layout in which the words have to wrap, and passes one over in which a word would be cut.
///
/// Chinese and Japanese have no spaces to break at and are not hyphenated. They stay one `Text`,
/// wrapped by the system, which breaks between any two characters: a caption asks for no width of its
/// own, and a title (`staysWhole`) for all of its width, so that it is not broken where there is a
/// choice.
///
/// At the accessibility text sizes a single word can be wider than the screen. There every language
/// is left to the system, which wraps and hyphenates as it has to.
struct WrappingWords: View {
    let text: String
    /// For a text the system wraps: prefer a layout that has it on one line.
    var staysWhole = false
    @Environment(\.dynamicTypeSize) private var textSize

    /// How far a word wider than its line shrinks before it is cut short.
    nonisolated static let smallestScale: CGFloat = 0.5

    struct Word: Equatable {
        var text: String
        /// Follows the word before it without a space: the second half of "Song-Bühne".
        var glued = false
    }

    /// The words of a text, or `nil` for a text the system has to wrap (Chinese, Japanese). A line
    /// may end at a space and after a hyphen; a no-break space keeps what it joins together.
    nonisolated static func words(in text: String) -> [Word]? {
        guard !text.unicodeScalars.contains(where: breaksAnywhere) else { return nil }
        var words: [Word] = []
        for token in text.split(whereSeparator: { $0.isWhitespace && !noBreakSpaces.contains($0) }) {
            let last = token.count - 1
            var part = "", glued = false
            for (offset, character) in token.enumerated() {
                part.append(character)
                // "-5" starts with its hyphen and "re-" ends with it: neither is two words.
                if character == "-" || character == "\u{2010}", part.count > 1, offset < last {
                    words.append(Word(text: part, glued: glued))
                    part = ""
                    glued = true
                }
            }
            if !part.isEmpty { words.append(Word(text: part, glued: glued)) }
        }
        return words
    }

    /// No-break space, narrow no-break space ("90 %" in French) and figure space.
    private nonisolated static let noBreakSpaces: Set<Character> = ["\u{00A0}", "\u{202F}", "\u{2007}"]

    /// Kana and Han: written without spaces, a line ends between any two characters.
    private nonisolated static func breaksAnywhere(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x3040...0x30FF, 0x31F0...0x31FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x2FA1F: true
        default: false
        }
    }

    var body: some View {
        if !textSize.isAccessibilitySize, let words = Self.words(in: text) {
            WordFlow {
                // Rulers: what the first is wider than the second by is a space in this font.
                Text(verbatim: "x x").lineLimit(1).hidden()
                Text(verbatim: "xx").lineLimit(1).hidden()
                ForEach(Array(words.enumerated()), id: \.offset) { _, word in
                    Text(verbatim: word.text)
                        .lineLimit(1)
                        .minimumScaleFactor(Self.smallestScale)
                        .layoutValue(key: WordFlow.Glued.self, value: word.glued)
                }
            }
            // One text to VoiceOver, not a word at a time.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: text))
        } else {
            Text(verbatim: text)
                .fixedSize(horizontal: false, vertical: true)
                .frame(idealWidth: staysWhole || textSize.isAccessibilitySize ? nil : 0, alignment: .leading)
        }
    }
}

/// Lays words out in lines that break only between them. Its first two subviews are rulers, "x x"
/// and "xx", for the width of a space; the words follow.
struct WordFlow: Layout {
    /// True for a word that follows the one before it without a space.
    struct Glued: LayoutValueKey {
        static let defaultValue = false
    }

    /// How far below the width of its widest word the ideal width goes. A word squeezed this little
    /// does not look squeezed, and a layout that leaves the words a little less room is still taken.
    nonisolated static let squeeze: CGFloat = 0.95

    /// Which words go on which line when lines are `limit` wide: as many as fit, and a word wider
    /// than the line on a line of its own. `gaps[i]` is the space between word `i` and the one
    /// before it.
    nonisolated static func lines(widths: [CGFloat], gaps: [CGFloat], limit: CGFloat) -> [Range<Int>] {
        var lines: [Range<Int>] = []
        var start = 0
        var used: CGFloat = 0
        for index in widths.indices {
            if index == start {
                used = widths[index]
            } else if used + gaps[index] + widths[index] <= limit + 0.01 {
                used += gaps[index] + widths[index]
            } else {
                lines.append(start..<index)
                start = index
                used = widths[index]
            }
        }
        if start < widths.count { lines.append(start..<widths.count) }
        return lines
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        // The rulers are hidden; they only have to be somewhere.
        for ruler in subviews.prefix(2) {
            ruler.place(at: bounds.origin, proposal: .unspecified)
        }
        let frames = arrange(subviews, width: bounds.width).frames
        for (word, frame) in zip(subviews.dropFirst(2), frames) {
            word.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                       proposal: ProposedViewSize(width: frame.width, height: frame.height))
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat?) -> (size: CGSize, frames: [CGRect]) {
        guard subviews.count > 2 else { return (.zero, []) }
        let space = max(0, subviews[0].sizeThatFits(.unspecified).width - subviews[1].sizeThatFits(.unspecified).width)
        let words = Array(subviews.dropFirst(2))
        let ideal = words.map { $0.sizeThatFits(.unspecified).width }
        let widest = ideal.max() ?? 0
        // With no width proposed, the ideal: the widest word, a little squeezed. In a width that is
        // proposed the words fit themselves: lines break in it and a wider word shrinks to it, down
        // to where it would be cut short. Less than that is not taken, so that a stack knows the
        // least it can give.
        let limit = width.map { max($0, widest * WrappingWords.smallestScale) } ?? widest * Self.squeeze
        // A word wider than the line is offered the line's width and shrinks to it.
        let sizes = words.indices.map { index -> ViewDimensions in
            words[index].dimensions(in: ProposedViewSize(width: min(ideal[index], limit), height: nil))
        }
        let gaps = words.map { $0[Glued.self] ? 0 : space }
        var frames = [CGRect](repeating: .zero, count: words.count)
        var size = CGSize.zero
        for line in Self.lines(widths: sizes.map(\.width), gaps: gaps, limit: limit) {
            // Words of one line sit on one baseline, also when one of them was shrunk.
            let ascent = line.map { sizes[$0][.firstTextBaseline] }.max() ?? 0
            var x: CGFloat = 0
            var height: CGFloat = 0
            for index in line {
                if index > line.lowerBound { x += gaps[index] }
                let top = ascent - sizes[index][.firstTextBaseline]
                frames[index] = CGRect(x: x, y: size.height + top, width: sizes[index].width, height: sizes[index].height)
                x += sizes[index].width
                height = max(height, top + sizes[index].height)
            }
            size.width = max(size.width, x)
            size.height += height
        }
        return (size, frames)
    }
}
