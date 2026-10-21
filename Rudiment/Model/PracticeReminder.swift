import Foundation
import RudimentAudio
import UserNotifications

/// Daily practice reminders as local notifications. Instead of one repeating notification, the next
/// days are scheduled one by one so a day that already has practice can be skipped. Thirty days stay
/// well below iOS's limit of 64 pending notifications and keep reminding even if the app isn't opened.
@MainActor
enum PracticeReminder {
    private static let prefix = "practice-reminder-"
    static let daysAhead = 30
    /// Scheduling operations run one after another so an older one can't re-add stale reminders.
    private static var lastOperation: Task<Void, Never>?

    /// Requests permission (once) and reschedules; returns false if notifications are not allowed.
    @discardableResult
    static func enable() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        return granted
    }

    static func authorizationDenied() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    static func reschedule(settings: PracticeSettings, library: UserLibrary) {
        let center = UNUserNotificationCenter.current()
        let requests = plannedRequests(settings: settings, library: library, now: Date())
        let previous = lastOperation
        lastOperation = Task {
            await previous?.value
            let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
            center.removePendingNotificationRequests(withIdentifiers: pending)
            for request in requests {
                try? await center.add(request)
            }
        }
    }

    /// The reminders that should exist right now (pure apart from the calendar; used by tests).
    static func plannedRequests(settings: PracticeSettings, library: UserLibrary, now: Date,
                                calendar: Calendar = .current) -> [UNNotificationRequest] {
        guard settings.reminderEnabled else { return [] }
        let today = calendar.startOfDay(for: now)
        let practicedToday = library.todaySeconds >= 60
        var result: [UNNotificationRequest] = []
        for offset in 0..<daysAhead {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let fire = calendar.date(bySettingHour: settings.reminderHour, minute: settings.reminderMinute,
                                           second: 0, of: day),
                  fire > now else { continue }
            if offset == 0 && practicedToday { continue }
            let content = UNMutableNotificationContent()
            content.title = String(localized: "연습할 시간이에요")
            // Practicing today extends the streak, unless today already counts towards it.
            let streak = library.streakDays + (library.todaySeconds >= 1 ? 0 : 1)
            let daily = library.dailyChallenge(for: day)
            let name = library.rudiment(id: daily.rudimentID)?.name ?? ""
            if offset == 0 && library.streakDays > 0 {
                content.body = String(localized: "연속 \(streak)일째에 도전해 보세요. 오늘의 챌린지: \(name)")
            } else {
                content.body = String(localized: "오늘의 챌린지: \(name) · \(daily.bpm) BPM")
            }
            content.sound = .default
            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            result.append(UNNotificationRequest(identifier: prefix + UserLibrary.dayKey(day), content: content,
                                                trigger: trigger))
        }
        return result
    }
}
