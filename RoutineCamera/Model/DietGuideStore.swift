//
//  DietGuideStore.swift
//  RoutineCamera
//
//  내 식단 가이드를 기억해 두는 곳. 붙여 넣은 글을 그대로 두고, 볼 때마다 RoutineCameraCore 의 DietGuide 로 읽는다.
//  홈 카드와 끼니 알림이 여기서 "지금 끼니에 챙길 것" 을 꺼내 간다.
//

import Foundation
import Combine
import RoutineCameraCore

final class DietGuideStore: ObservableObject {
    static let shared = DietGuideStore()

    nonisolated static let textKey = "dietGuide.text"
    nonisolated static let inRemindersKey = "dietGuide.inReminders"
    private static let showsOnHomeKey = "dietGuide.showsOnHome"
    private static let startedAtKey = "dietGuide.startedAt"

    /// 붙여 넣은 원문
    @Published private(set) var text: String
    @Published private(set) var guide: DietGuide
    /// 가이드를 처음 넣은 날 — 일정 표의 "몇 주차" 를 센다
    @Published private(set) var startedAt: Date?

    /// 홈 맨 위에 지금 끼니에 챙길 것을 보여 줄지 (기본 켬)
    @Published var showsOnHome: Bool {
        didSet { UserDefaults.standard.set(showsOnHome, forKey: Self.showsOnHomeKey) }
    }

    /// 끼니 알림에 그 끼니에 먹을 것을 함께 적어 보낼지 (기본 켬)
    @Published var inReminders: Bool {
        didSet {
            UserDefaults.standard.set(inReminders, forKey: Self.inRemindersKey)
            NotificationManager.shared.scheduleMealNotifications()
        }
    }

    private init() {
        let defaults = UserDefaults.standard
        let saved = defaults.string(forKey: Self.textKey) ?? ""
        text = saved
        guide = DietGuide.parse(saved)
        startedAt = defaults.object(forKey: Self.startedAtKey) as? Date
        showsOnHome = defaults.object(forKey: Self.showsOnHomeKey) as? Bool ?? true
        inReminders = defaults.object(forKey: Self.inRemindersKey) as? Bool ?? true
    }

    var hasGuide: Bool { !guide.isEmpty }

    /// 고친 글을 저장한다. 비어 있으면 가이드를 지운다.
    func save(_ newText: String) {
        let trimmed = newText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { delete(); return }
        text = trimmed
        guide = DietGuide.parse(trimmed)
        UserDefaults.standard.set(trimmed, forKey: Self.textKey)
        if startedAt == nil { restartWeeks() }
        NotificationManager.shared.scheduleMealNotifications()
    }

    func delete() {
        text = ""
        guide = DietGuide.parse("")
        startedAt = nil
        UserDefaults.standard.removeObject(forKey: Self.textKey)
        UserDefaults.standard.removeObject(forKey: Self.startedAtKey)
        NotificationManager.shared.scheduleMealNotifications()
    }

    /// 오늘부터 1주차로 다시 센다
    func restartWeeks() {
        let now = Date()
        startedAt = now
        UserDefaults.standard.set(now, forKey: Self.startedAtKey)
    }

    /// 일정 표 기준 오늘이 몇 주차인지 (시작한 날이 없으면 nil)
    func currentWeek(now: Date = Date()) -> Int? {
        startedAt.map { DietGuide.week(since: $0, now: now) }
    }

    /// 그 끼니에 챙길 것 — 지금 언어의 끼니 이름도 알아본다 ("Breakfast" · "朝食" …)
    func hints(for meal: MealType) -> [DietGuide.Hint] {
        Self.hints(in: guide, for: meal)
    }

    nonisolated private static func hints(in guide: DietGuide, for meal: MealType) -> [DietGuide.Hint] {
        guide.hints(for: meal, extraKeywords: [meal.displayName])
    }

    /// 끼니 알림에 함께 적을 한 줄. 그 끼니에 맞는 줄이 없으면 그날의 "기억할 것" 하나.
    /// 알림은 앞으로 며칠 치를 한꺼번에 걸므로, 날마다 다른 줄이 가도록 그 날을 받는다.
    nonisolated static func reminderLine(for meal: MealType, day: Date) -> String? {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: inRemindersKey) as? Bool ?? true,
              let text = defaults.string(forKey: textKey), !text.isEmpty else { return nil }
        let guide = DietGuide.parse(text)
        if let hint = hints(in: guide, for: meal).first(where: { !$0.isCaution }) {
            return hint.text
        }
        return guide.reminder(forDayNumber: DietGuide.dayNumber(of: day))?.text
    }
}
