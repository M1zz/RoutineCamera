//
//  RuleReminders.swift
//  RoutineCamera
//
//  챙김 알림: 감시가 아니라 때맞춰 먼저 알려 주는 알림 (사용자 결정 2026-12-05).
//  - 시각이 적힌 규칙("저녁 8시 이후 금식")은 날마다 그 시각에
//  - 오늘 챙길 것: 하루에 한 번 (기본 아침 8시). 못 한 것을 세거나 따지지 않는다 — 이미 해낸 것은 빼고 알린다
//  - 복용 약(설정에서 켠 사람만): 먹는 시각에, 그리고 아직 남기지 않았으면 한 시간 뒤 한 번 더.
//    알림의 "먹었어요" 를 누르면 앱을 열지 않고 남는다
//  날짜별로 며칠 치를 건다 — 오늘 이미 해낸 것은 오늘 알림에서 빠진다.
//  스탬프를 찍을 때 · 규칙이나 약이 바뀔 때 · 앱이 앞으로 올 때 다시 맞춘다.
//

import Foundation
import UserNotifications
import RoutineCameraCore
import os

extension NotificationManager {
    /// 규칙 알림을 받을지 (기본 켬). 화면은 같은 키를 @AppStorage 로 쓴다
    nonisolated static let ruleRemindersEnabledKey = "ruleRemindersEnabled"
    /// "오늘 챙길 것" 알림 시각 (자정부터 분, 기본 08:00)
    nonisolated static let careNoteMinuteKey = "careNoteMinute"
    nonisolated static let defaultCareNoteMinute = 8 * 60
    /// 규칙 알림의 userInfo["kind"]
    nonisolated static let ruleReminderKind = "ruleReminder"
    /// 복용 약 알림의 userInfo["kind"] · 카테고리 · "먹었어요" 액션
    nonisolated static let medicationReminderKind = "medicationReminder"
    nonisolated static let medicationCategoryID = "MEDICATION_REMINDER"
    nonisolated static let medicationTakenActionID = "MARK_MEDICATION_TAKEN"
    private static let ruleIDPrefix = "rule-"
    private static let careNoteDays = 7
    /// 약 알림을 며칠 치 걸지 — iOS 는 앱당 대기 알림을 64개까지만 둔다
    private static let medicationDays = 4
    /// 먹는 시각에서 몇 분 뒤에 한 번 더 알릴지 (오늘 · 내일만)
    private static let medicationAgainMinutes = 60

    private struct PlannedRuleReminder {
        let id: String
        let title: String
        let body: String
        let components: DateComponents
        let repeats: Bool
        var category: String?
        var userInfo: [String: Any] = ["kind": NotificationManager.ruleReminderKind]
    }

    /// 겹쳐 돌면 앞선 작업이 방금 지운 알림을 도로 걸 수 있어 한 줄로 세운다
    private static var ruleRefreshTask: _Concurrency.Task<Void, Never>?

    func scheduleRuleReminders(now: Date = Date()) {
        let planned = plannedRuleReminders(now: now)
        let previous = Self.ruleRefreshTask
        Self.ruleRefreshTask = _Concurrency.Task {
            await previous?.value
            let center = UNUserNotificationCenter.current()
            let stale = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(Self.ruleIDPrefix) }
            center.removePendingNotificationRequests(withIdentifiers: stale)
            for reminder in planned {
                let content = UNMutableNotificationContent()
                content.title = reminder.title
                content.body = reminder.body
                content.sound = .default
                content.threadIdentifier = "rule-reminder"
                content.userInfo = reminder.userInfo
                if let category = reminder.category { content.categoryIdentifier = category }
                let trigger = UNCalendarNotificationTrigger(dateMatching: reminder.components, repeats: reminder.repeats)
                do {
                    try await center.add(UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger))
                } catch {
                    Log.notification.error("규칙 알림 예약 실패 (\(reminder.id)): \(error.localizedDescription)")
                }
            }
            Log.notification.debug("규칙 알림 \(planned.count)건 예약 (이전 \(stale.count)건 교체)")
        }
    }

    private func plannedRuleReminders(now: Date) -> [PlannedRuleReminder] {
        guard notificationsEnabled else { return [] }
        let defaults = UserDefaults.standard
        let habits = HabitStore.shared
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let log = habits.log(on: now)
        var planned: [PlannedRuleReminder] = []

        func day(_ offset: Int) -> Date? { calendar.date(byAdding: .day, value: offset, to: today) }
        func dated(_ date: Date) -> DateComponents {
            calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        }

        // 복용 약 — 먹는 시각에, 아직이면 한 시간 뒤 한 번 더. 오늘 이미 먹은 약은 오늘 알림에서 뺀다
        if HabitStore.medicationEnabled {
            for pill in habits.medications.prefix(6) {
                guard let minute = pill.remindAt else { continue }
                for offset in 0..<Self.medicationDays {
                    guard let day = day(offset), !(offset == 0 && log.stamps.contains(pill.id)),
                          let fire = calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day) else { continue }
                    let key = DayKey.string(from: day)
                    let info: [String: Any] = ["kind": Self.medicationReminderKind, "stampID": pill.id, "day": key]
                    let title = "💊 " + String(localized: "\(pill.displayName) 먹을 시간이에요",
                                              comment: "Medication reminder title; argument is the medication name the user typed")
                    if fire > now {
                        planned.append(PlannedRuleReminder(
                            id: Self.ruleIDPrefix + "med-\(pill.id)-\(key)", title: title,
                            body: String(localized: "먹고 나서 눌러 두면 나중에 헷갈리지 않아요.",
                                         comment: "Medication reminder body: mark it as taken so you won't wonder later"),
                            components: dated(fire), repeats: false, category: Self.medicationCategoryID, userInfo: info))
                    }
                    let again = fire.addingTimeInterval(Double(Self.medicationAgainMinutes) * 60)
                    if offset <= 1, again > now {
                        planned.append(PlannedRuleReminder(
                            id: Self.ruleIDPrefix + "med-\(pill.id)-\(key)-again", title: title,
                            body: String(localized: "아직이라면 지금 챙겨요. 이미 먹었다면 눌러서 남겨 두세요.",
                                         comment: "Medication follow-up reminder body, one hour later if not marked as taken"),
                            components: dated(again), repeats: false, category: Self.medicationCategoryID, userInfo: info))
                    }
                }
            }
        }

        let rules = habits.rules
        guard !rules.isEmpty, defaults.object(forKey: Self.ruleRemindersEnabledKey) as? Bool ?? true else { return planned }

        // 시각이 적힌 규칙 — 날마다 그 시각에
        for rule in rules {
            guard let minute = rule.remindAt, let detail = rule.detail else { continue }
            planned.append(PlannedRuleReminder(
                id: Self.ruleIDPrefix + "time-" + rule.id,
                title: "\(rule.symbol) \(rule.displayName)", body: detail,
                components: DateComponents(hour: minute / 60, minute: minute % 60), repeats: true))
        }

        // 오늘 챙길 것 — 하루에 한 번. 오늘 이미 해낸 것과 이번 주를 다 채운 것은 빼고, 남은 게 없으면 보내지 않는다
        let noteMinute = defaults.object(forKey: Self.careNoteMinuteKey) as? Int ?? Self.defaultCareNoteMinute
        for offset in 0..<Self.careNoteDays {
            guard let day = day(offset),
                  let fire = calendar.date(bySettingHour: noteMinute / 60, minute: noteMinute % 60, second: 0, of: day),
                  fire > now else { continue }
            var items = rules
            if offset == 0 {
                items = rules.filter { rule in
                    if log.stamps.contains(rule.id) { return false }
                    guard let goal = rule.weeklyGoal else { return true }
                    return HabitStats.weekCount(of: rule.id, in: habits.logs, weekOf: now, calendar: calendar) < goal
                }
                if items.isEmpty { continue }
            }
            planned.append(PlannedRuleReminder(
                id: Self.ruleIDPrefix + "note-" + DayKey.string(from: day),
                title: String(localized: "오늘 챙길 것", comment: "Daily note notification title: what to look after today"),
                body: items.map { "\($0.symbol) \($0.displayName)" }.joined(separator: " · "),
                components: dated(fire), repeats: false))
        }
        return planned
    }
}
