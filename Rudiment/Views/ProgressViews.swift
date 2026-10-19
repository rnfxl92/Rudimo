import SwiftUI
import RudimentAudio

/// Level, daily challenge and badges.
struct ProgressScreen: View {
    @Environment(UserLibrary.self) private var library
    @Environment(PracticeController.self) private var controller
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    LevelCard()
                    DailyChallengeCard {
                        dismiss()
                    }
                    badges
                }
                .padding()
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle(String(localized: "내 진행"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "완료")) { dismiss() }
                }
            }
        }
    }

    private var badges: some View {
        let facts = library.facts
        let earned = BadgeCatalog.all.filter { library.badges[$0.id] != nil }.count
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(String(localized: "배지")).font(.title3.bold())
                Spacer()
                Text("\(earned)/\(BadgeCatalog.all.count)").foregroundStyle(.secondary).monospacedDigit()
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12)], spacing: 12) {
                ForEach(BadgeCatalog.all) { badge in
                    BadgeTile(badge: badge, earnedAt: library.badges[badge.id], progress: badge.progress(facts))
                }
            }
        }
    }
}

struct LevelCard: View {
    @Environment(UserLibrary.self) private var library

    var body: some View {
        let level = library.level
        HStack(spacing: 18) {
            ZStack {
                Circle().stroke(Color.accentColor.opacity(0.2), lineWidth: 10)
                Circle()
                    .trim(from: 0, to: CGFloat(level.progress) / CGFloat(max(1, level.needed)))
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 0) {
                    Text("Lv").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                    Text("\(level.level)").font(.system(size: 30, weight: .heavy, design: .rounded))
                }
            }
            .frame(width: 88, height: 88)
            VStack(alignment: .leading, spacing: 6) {
                Text(String(localized: "레벨 \(level.level)")).font(.title3.bold())
                Text(String(localized: "다음 레벨까지 \(level.needed - level.progress) XP"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(String(localized: "연습 10초 · 챌린지 별 · 루틴 완주 · 오늘의 챌린지로 XP를 얻어요"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding()
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 20))
        .accessibilityElement(children: .combine)
    }
}

struct DailyChallengeCard: View {
    @Environment(UserLibrary.self) private var library
    @Environment(PracticeController.self) private var controller
    /// Called before the challenge starts (e.g. to dismiss a sheet).
    var onStart: () -> Void = {}

    var body: some View {
        let daily = library.dailyChallenge()
        let rudiment = library.rudiment(id: daily.rudimentID)
        let done = library.isTodayDailyDone
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(String(localized: "오늘의 챌린지"), systemImage: "calendar.badge.clock")
                    .font(.headline)
                Spacer()
                if done {
                    Label(String(localized: "완료"), systemImage: "checkmark.seal.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.green)
                }
            }
            Text(rudiment?.displayName ?? "")
                .font(.title3.bold())
            HStack(spacing: 6) {
                Text(String(localized: "\(daily.bpm) BPM 이상에서"))
                StarsView(stars: daily.goalStars, size: 13)
                Text(String(localized: "이상"))
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            Button {
                onStart()
                controller.selectedID = daily.rudimentID
                controller.startChallenge(bpm: daily.bpm)
            } label: {
                Label(done ? String(localized: "다시 도전") : String(localized: "도전하기 · +\(Leveling.dailyXP) XP"), systemImage: "play.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(rudiment == nil)
        }
        .padding()
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 20))
    }
}

private struct BadgeTile: View {
    let badge: Badge
    let earnedAt: Date?
    let progress: Double

    var body: some View {
        let earned = earnedAt != nil
        VStack(spacing: 6) {
            Image(systemName: badge.symbol)
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(earned ? Color.orange : Color.secondary.opacity(0.5))
                .frame(height: 34)
            Text(badge.title)
                .font(.caption.weight(.semibold))
                .multilineTextAlignment(.center)
                .lineLimit(2)
            if earned {
                Text(earnedAt!.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                ProgressView(value: progress)
                    .tint(.orange)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 116)
        .background(earned ? Color.orange.opacity(0.12) : Color.secondary.opacity(0.06),
                    in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(badge.title): \(badge.detail). \(earned ? String(localized: "획득") : String(localized: "진행 \(percentText(progress))"))")
    }
}

/// Banner for the oldest pending celebration; tap or wait to dismiss.
struct CelebrationBanner: View {
    @Environment(UserLibrary.self) private var library

    var body: some View {
        if let celebration = library.celebrations.first {
            HStack(spacing: 12) {
                Image(systemName: celebration.symbol)
                    .font(.title2)
                    .foregroundStyle(.orange)
                Text(celebration.title)
                    .font(.headline)
                Spacer(minLength: 0)
            }
            .padding()
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .shadow(radius: 8, y: 4)
            .padding(.horizontal)
            .frame(maxWidth: 520)
            .transition(.move(edge: .top).combined(with: .opacity))
            .id(celebration.id)
            .onTapGesture {
                if library.celebrations.first?.id == celebration.id { library.dismissCelebration() }
            }
            .task(id: celebration.id) {
                do {
                    try await Task.sleep(for: .seconds(3))
                } catch {
                    return  // Dismissed by a tap (or the view went away): don't touch the next one.
                }
                guard library.celebrations.first?.id == celebration.id else { return }
                withAnimation { library.dismissCelebration() }
            }
            .sensoryFeedback(.success, trigger: celebration.id)
        }
    }
}
