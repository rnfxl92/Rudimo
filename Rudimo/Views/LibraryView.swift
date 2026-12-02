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
            HStack(spacing: 16) {
                summaryItem(title: String(localized: "오늘"), value: formatDuration(library.todaySeconds))
                Divider()
                summaryItem(title: String(localized: "연속"), value: String(localized: "\(library.streakDays)일"))
                Divider()
                summaryItem(title: String(localized: "전체"), value: formatDuration(library.totalSeconds))
                Divider()
                summaryItem(title: String(localized: "별"), value: "★ \(library.totalStars)")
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
                    ProgressView(value: Double(level.progress), total: Double(max(1, level.needed)))
                    Spacer(minLength: 4)
                    Label(library.isTodayDailyDone ? String(localized: "오늘 완료") : String(localized: "오늘의 챌린지"),
                          systemImage: library.isTodayDailyDone ? "checkmark.seal.fill" : "calendar.badge.clock")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(library.isTodayDailyDone ? .green : .orange)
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

    private func summaryItem(title: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.headline.monospacedDigit())
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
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

/// The way into the song stage, drawn like the stage (its band, its dark panel, its colors) so that
/// it reads as the game it opens rather than as one more row of the list.
struct SongStageBanner: View {
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        Group {
            if textSize.isAccessibilitySize {
                row(art: false)
            } else {
                // A narrow sidebar leaves the words too little room next to the band: it goes first.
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
                PixelBandView(beat: 0, lastHand: nil, hitAge: .infinity, take: 1)
                    .frame(width: 96, height: 42)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(String(localized: "곡 스테이지"))
                    .font(.headline)
                    .foregroundStyle(.white)
                Text(String(localized: "루디먼트로 만든 \(StageSong.all.count)곡을 리듬 게임으로"))
                    .font(.caption)
                    .foregroundStyle(HandPalette.mint)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // `ViewThatFits` goes by ideal widths, and a line of text would ideally not wrap at all:
            // with the band the words ask for this much and take what is left, wrapping in it. With
            // less than that left, the row without the band is used.
            // 92 points: with the band, the play circle and the spacing that is 246, which the iPad's
            // sidebar (about 260 inside the card) still has.
            .frame(minWidth: art ? 92 : nil, idealWidth: art ? 92 : nil, maxWidth: .infinity, alignment: .leading)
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
