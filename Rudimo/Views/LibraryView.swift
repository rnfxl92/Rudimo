import SwiftUI
import RudimoAudio

struct LibraryView: View {
    @Environment(UserLibrary.self) private var library
    @Environment(PracticeController.self) private var controller
    @Binding var selection: String?
    @Binding var sheet: SheetKind?
    let openSongStage: () -> Void
    @State private var query = ""
    @State private var pendingDelete: Rudiment?
    @AppStorage("librarySort") private var sort: LibrarySort = .standard

    private var filtered: [Rudiment] {
        var all = library.allRudiments
        if sort == .leastPracticed {
            // Stable, so equally practised rudiments keep the library order.
            all = all.enumerated().sorted {
                let a = library.stats(for: $0.element.id).practiceSeconds
                let b = library.stats(for: $1.element.id).practiceSeconds
                return a != b ? a < b : $0.offset < $1.offset
            }.map(\.element)
        }
        guard !query.isEmpty else { return all }
        return all.filter {
            $0.name.localizedCaseInsensitiveContains(query)
                || $0.number.map { String($0) == query } == true
                || $0.stickingText.replacingOccurrences(of: " ", with: "")
                    .localizedCaseInsensitiveContains(query.replacingOccurrences(of: " ", with: ""))
        }
    }

    var body: some View {
        let rudiments = filtered
        let favorites = rudiments.filter { library.stats(for: $0.id).favorite }
        List(selection: $selection) {
            if query.isEmpty {
                summarySection
            }
            if query.isEmpty {
                routineSection
            }
            if !favorites.isEmpty {
                Section(String(localized: "즐겨찾기")) {
                    ForEach(favorites) { row($0) }
                }
            }
            ForEach(RudimentCategory.allCases) { category in
                let items = rudiments.filter { $0.category == category }
                if !items.isEmpty || (category == .custom && query.isEmpty) {
                    Section {
                        ForEach(items) { row($0) }
                        if category == .custom && query.isEmpty {
                            Button {
                                sheet = .editor(nil)
                            } label: {
                                Label(String(localized: "새 루디먼트 만들기"), systemImage: "plus.circle")
                            }
                        }
                    } header: {
                        Label(category.title, systemImage: category.symbol)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .searchable(text: $query, prompt: String(localized: "이름 또는 스티킹 (예: RLRR)"))
        .navigationTitle(String(localized: "루디먼트"))
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    sheet = .editor(nil)
                } label: {
                    Label(String(localized: "새 루디먼트"), systemImage: "square.and.pencil")
                }
                Menu {
                    Picker(String(localized: "정렬"), selection: $sort) {
                        ForEach(LibrarySort.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.menu)
                    Button { sheet = .progress } label: { Label(String(localized: "내 진행 · 배지"), systemImage: "rosette") }
                    Button { sheet = .routineEditor(nil) } label: { Label(String(localized: "새 루틴"), systemImage: "list.bullet.rectangle") }
                    Button { sheet = .stats } label: { Label(String(localized: "연습 기록"), systemImage: "chart.bar") }
                    Button { sheet = .legend } label: { Label(String(localized: "기호 설명"), systemImage: "questionmark.circle") }
                    Button { sheet = .settings } label: { Label(String(localized: "설정"), systemImage: "gearshape") }
                } label: {
                    Label(String(localized: "더 보기"), systemImage: "ellipsis.circle")
                }
            }
        }
        .confirmationDialog(String(localized: "이 루디먼트를 삭제할까요?"), isPresented: Binding(
            get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }
        ), presenting: pendingDelete) { rudiment in
            Button(String(localized: "삭제"), role: .destructive) {
                if selection == rudiment.id { selection = RudimentLibrary.all.first?.id }
                library.deleteCustom(id: rudiment.id)
            }
        }
    }

    private var summarySection: some View {
        Section {
            // Eight points around the dividers: in the iPad's sidebar every point goes to the numbers.
            HStack(spacing: 8) {
                LibrarySummaryItem(title: String(localized: "오늘"), value: formatDuration(library.todaySeconds))
                Divider()
                LibrarySummaryItem(title: String(localized: "연속"), value: String(localized: "\(library.streakDays)일"))
                Divider()
                LibrarySummaryItem(title: String(localized: "전체"), value: formatDuration(library.totalSeconds))
                Divider()
                LibrarySummaryItem(title: String(localized: "별"), value: "★ \(library.totalStars)")
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
            .onTapGesture { sheet = .stats }

            Button(action: openSongStage) { SongStageBanner() }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8))
                .accessibilityIdentifier("song-stages")

            Button {
                sheet = .progress
            } label: {
                let level = library.level
                HStack(spacing: 12) {
                    Text("Lv \(level.level)")
                        .font(.headline.monospacedDigit())
                        // Never the one to give way: a long label would break it after "Lv".
                        .fixedSize()
                    ProgressView(value: Double(level.progress), total: Double(max(1, level.needed)))
                        .frame(minWidth: 44)
                    Spacer(minLength: 4)
                    // Whole words: in the iPad's sidebar "Ежедневное испытание" was hyphenated. The
                    // label is laid out first, on one line where the row has room for it next to a
                    // bar of 44 points and a word per line where it has not; the bar takes the rest.
                    Label {
                        WrappingWords(text: library.isTodayDailyDone ? String(localized: "오늘 완료") : String(localized: "오늘의 챌린지"))
                    } icon: {
                        Image(systemName: library.isTodayDailyDone ? "checkmark.seal.fill" : "calendar.badge.clock")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(library.isTodayDailyDone ? .green : .orange)
                    .layoutPriority(1)
                }
            }
            .buttonStyle(.plain)
        }
    }

    private var routineSection: some View {
        Section {
            // ForEach's id becomes the row's selection value (it wins over `.tag`), so key it by the
            // prefixed selection key that tells a routine apart from a rudiment.
            ForEach(library.allRoutines, id: \.selectionKey) { routine in
                HStack {
                    Image(systemName: "list.bullet.rectangle")
                        .foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(routine.name).font(.body.weight(.medium))
                        let minutes = Int((routine.duration(using: library.rudiment(id:)) / 60).rounded())
                        Text(String(localized: "\(routine.steps.count)단계 · 약 \(max(1, minutes))분"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .contextMenu {
                    if !routine.isBuiltIn {
                        Button { sheet = .routineEditor(routine) } label: { Label(String(localized: "편집"), systemImage: "pencil") }
                        Button(role: .destructive) {
                            if selection == routine.selectionKey { selection = RudimentLibrary.all.first?.id }
                            library.deleteRoutine(id: routine.id)
                        } label: { Label(String(localized: "삭제"), systemImage: "trash") }
                    }
                }
            }
            Button {
                sheet = .routineEditor(nil)
            } label: {
                Label(String(localized: "새 루틴 만들기"), systemImage: "plus.circle")
            }
        } header: {
            Label(String(localized: "루틴"), systemImage: "list.bullet.rectangle")
        }
    }

    private func row(_ rudiment: Rudiment) -> some View {
        let stats = library.stats(for: rudiment.id)
        return HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(rudiment.displayName)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                // The time badge shares the sticking line, which may truncate, so the name keeps its room.
                HStack(spacing: 6) {
                    Text(rudiment.stickingText)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if stats.practiceSeconds >= 1 {
                        PracticeTimeBadge(seconds: stats.practiceSeconds)
                            .fixedSize()
                    }
                }
            }
            Spacer(minLength: 4)
            if let stars = stats.bestStars, stars > 0 {
                StarsView(stars: stars, size: 10)
            }
            if let best = stats.bestBPM {
                Text("\(best)")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.tint.opacity(0.15), in: Capsule())
                    .accessibilityLabel(String(localized: "최고 \(best) BPM"))
            }
            if stats.favorite {
                Image(systemName: "star.fill")
                    .foregroundStyle(.yellow)
                    .imageScale(.small)
            }
        }
        .tag(Optional(rudiment.id))
        .contextMenu {
            Button {
                library.toggleFavorite(rudiment.id)
            } label: {
                Label(stats.favorite ? String(localized: "즐겨찾기 해제") : String(localized: "즐겨찾기"), systemImage: stats.favorite ? "star.slash" : "star")
            }
            Button {
                sheet = .editor(copyForEditing(rudiment))
            } label: {
                Label(rudiment.category == .custom ? String(localized: "편집") : String(localized: "복사해서 편집"), systemImage: "pencil")
            }
            if rudiment.category == .custom {
                Button(role: .destructive) {
                    pendingDelete = rudiment
                } label: {
                    Label(String(localized: "삭제"), systemImage: "trash")
                }
            }
        }
        .swipeActions(edge: .leading) {
            Button {
                library.toggleFavorite(rudiment.id)
            } label: {
                Label(String(localized: "즐겨찾기"), systemImage: stats.favorite ? "star.slash" : "star")
            }
            .tint(.yellow)
        }
    }

    /// Built-in rudiments are copied into a new custom rudiment; custom ones are edited in place.
    private func copyForEditing(_ rudiment: Rudiment) -> Rudiment {
        guard rudiment.category != .custom else { return rudiment }
        var copy = rudiment
        copy.id = "custom.\(UUID().uuidString)"
        copy.number = nil
        copy.name = rudiment.name + String(localized: " (사본)")
        copy.category = .custom
        copy.subdivision = RudimentEditorModel.bestSubdivision(for: rudiment.strokes)
        return copy
    }
}

enum LibrarySort: String, CaseIterable, Identifiable {
    case standard, leastPracticed

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: String(localized: "기본 순서")
        case .leastPracticed: String(localized: "덜 연습한 순")
        }
    }
}

/// A rudiment's practice time, tinted from grey (barely touched) through green and yellow to red
/// (hours of work), so neglected rudiments stand out in the list.
struct PracticeTimeBadge: View {
    let seconds: Double

    /// Upper bounds in seconds for each tint, then red beyond the last.
    nonisolated static func tint(for seconds: Double) -> Color {
        switch seconds {
        case ..<60: .gray
        case ..<600: .green
        case ..<1800: .yellow
        case ..<3600: .orange
        default: .red
        }
    }

    /// One rounded-down unit ("34분", "1시간") so the badge fits the narrow iPad sidebar; the tint
    /// already tells the tier and VoiceOver reads the full time. Spelled in the app's language, which
    /// can differ from the system's.
    nonisolated static func compactTitle(for seconds: Double,
                                         locale: Locale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")) -> String {
        Duration.seconds(Int64(seconds)).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .narrow,
                                                         maximumUnitCount: 1, fractionalPart: .hide(rounded: .down))
            .locale(locale))
    }

    var body: some View {
        let tint = Self.tint(for: seconds)
        Text(Self.compactTitle(for: seconds))
            .font(.caption2.monospacedDigit().weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(tint.opacity(0.22), in: Capsule())
            .overlay { Capsule().strokeBorder(tint.opacity(0.6), lineWidth: 1) }
            .accessibilityLabel(String(localized: "연습 시간 \(formatDuration(seconds))"))
    }
}

func formatDuration(_ seconds: Double) -> String {
    let total = Int(seconds)
    let hours = total / 3600
    let minutes = (total % 3600) / 60
    if hours > 0 { return String(localized: "\(hours)시간 \(minutes)분") }
    if minutes > 0 { return String(localized: "\(minutes)분") }
    return String(localized: "\(total % 60)초")
}

/// Locale-aware whole percent, e.g. "90%" or "90 %".
func percentText(_ fraction: Double) -> String {
    fraction.formatted(.percent.precision(.fractionLength(0)))
}

/// "12:34", or "1:02:03" from an hour on: the short form keeps the transport readout narrow on phones.
func formatClock(_ seconds: Double) -> String {
    let total = Int(seconds)
    if total < 3600 { return String(format: "%02d:%02d", total / 60, total % 60) }
    return String(format: "%d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
}

/// One of the four numbers at the top of the library. In the iPad's sidebar each has about 50 points
/// of width: a label a few points wider was hyphenated onto two lines ("Сего-дня", "Ge-samt"), and
/// "9 Std. 7 Min." stood in four lines, a word each. The number keeps to two lines and the label to
/// whole words, smaller where they have to be: "Aujourd'hui" is shown small rather than cut short.
struct LibrarySummaryItem: View {
    let title: String
    let value: String
    @Environment(\.dynamicTypeSize) private var textSize

    /// A time of two parts ("9 Std. 7 Min.") with each number tied to its unit by a no-break space:
    /// in two lines it then reads "9 Std." over "7 Min.", not "9 Std. 7" over "Min.". A value with
    /// one number keeps its space, so that it can still break in a narrow column.
    nonisolated static func bound(_ value: String) -> String {
        guard value.split(whereSeparator: { !$0.isNumber }).count >= 2 else { return value }
        let characters = Array(value)
        return String(characters.indices.map { index -> Character in
            let tied = characters[index] == " " && index > 0 && characters[index - 1].isNumber
                && index + 1 < characters.count && !characters[index + 1].isNumber
            return tied ? "\u{00A0}" : characters[index]
        })
    }

    var body: some View {
        VStack(spacing: 2) {
            Text(Self.bound(value))
                .font(.headline.monospacedDigit())
                // At the accessibility sizes two lines cannot hold it at any size: there it wraps
                // as it needs to, as before, and is not cut short.
                .lineLimit(textSize.isAccessibilitySize ? nil : 2)
                .minimumScaleFactor(textSize.isAccessibilitySize ? 1 : 0.7)
            WrappingWords(text: title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

/// The way into the song stage, drawn like the stage (its band, its dark panel, its colors) so that
/// it reads as the game it opens rather than as one more row of the list.
struct SongStageBanner: View {
    var title = String(localized: "곡 스테이지")
    var caption = Self.caption(songs: StageSong.all.count)
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.displayScale) private var displayScale
    /// The least room the words get next to the band: with less, the caption turns into a column of
    /// single words. It grows with the text. At the default size, with the band at 2x, the play
    /// circle and the spacing it comes to 246 points, which the iPad's sidebar (about 260 inside
    /// the card) still has.
    @ScaledMetric(relativeTo: .caption) private var wordsFloor: CGFloat = 92

    /// The size of the band's picture next to the words. Every screen shows the same part of it, the
    /// three players, with each of its pixels a whole number of device pixels and as near to half a
    /// point as that allows: 96 by 42 points at 2x and 128 by 56 at 3x. (At 96 by 42 a 3x screen
    /// showed a smaller part, with the two outer players cut off.)
    nonisolated static func artSize(displayScale: CGFloat) -> CGSize {
        let pixel = max(1, (displayScale / 2).rounded()) / displayScale
        return CGSize(width: CGFloat(PixelBandView.bandSize.columns) * pixel,
                      height: CGFloat(PixelBandView.bandSize.rows) * pixel)
    }

    /// The line under the title: how many songs there are and that they are a game.
    nonisolated static func caption(songs: Int, bundle: Bundle = .main, locale: Locale = .current) -> String {
        String(localized: "루디먼트로 만든 \(songs)곡을 리듬 게임으로", bundle: bundle, locale: locale)
    }

    var body: some View {
        Group {
            if textSize.isAccessibilitySize {
                row(art: false)
            } else {
                // The band shows wherever the words still fit next to it (see `row`).
                ViewThatFits(in: .horizontal) {
                    row(art: true)
                    row(art: false)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HighwayPaint.backdrop, in: RoundedRectangle(cornerRadius: 14))
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }

    private func row(art: Bool) -> some View {
        HStack(spacing: 12) {
            if art {
                let size = Self.artSize(displayScale: displayScale)
                PixelBandView(beat: 0, lastHand: nil, hitAge: .infinity, take: 1)
                    .frame(width: size.width, height: size.height)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 3) {
                // Both break between words only (see `WrappingWords`).
                WrappingWords(text: title, staysWhole: true)
                    .font(.headline)
                    .foregroundStyle(.white)
                WrappingWords(text: caption)
                    .font(.caption)
                    .foregroundStyle(HandPalette.mint)
            }
            // `ViewThatFits` goes by ideal widths. Next to the band the words ask for the width of
            // their widest word, so that none has to be cut, and for `wordsFloor` at least; they
            // wrap in whatever they get. With less than that left, the row without the band is used.
            .frame(minWidth: art ? wordsFloor : nil, maxWidth: .infinity, alignment: .leading)
            // A sign, not text: it keeps its size inside the circle at every text size.
            Image(systemName: "play.fill")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(HighwayPaint.backdrop)
                .frame(width: 34, height: 34)
                .background(HandPalette.apricot, in: Circle())
                .accessibilityHidden(true)
        }
    }

}
