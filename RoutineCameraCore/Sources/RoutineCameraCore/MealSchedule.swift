//
//  MealSchedule.swift
//  RoutineCameraCore
//
//  사용자가 정한 아침 · 점심 · 저녁 시각. 사진을 남길 때 어느 끼니로 넣을지, "먹은 시각"을 무엇으로 미리 채울지 정한다.
//  누구나 아침 7시 · 점심 12시 · 저녁 6시에 먹지는 않는다 (오후 4시가 첫 끼니인 사람도 있다).
//
//  설정에서 한 번도 시각을 고치지 않은 사람은 저장된 값이 없고, 예전처럼 고정 시간대(아침 5~10시 …)를 쓴다.
//  앱과 위젯이 같은 App Group 저장소에서 읽는다 — 위젯 "다 먹음" 도 같은 끼니로 들어가게.
//

import Foundation

public struct MealSchedule: Codable, Equatable, Sendable {
    /// 자정부터 몇 분 (0..<1440)
    public var breakfast: Int
    public var lunch: Int
    public var dinner: Int

    public init(breakfast: Int, lunch: Int, dinner: Int) {
        self.breakfast = Self.wrap(breakfast)
        self.lunch = Self.wrap(lunch)
        self.dinner = Self.wrap(dinner)
    }

    // MARK: - 저장

    public static let appGroupID = "group.com.ysoup.RoutineCamera"
    public static let storageKey = "mealSchedule"

    /// 사용자가 정한 시각. 정한 적이 없으면 nil — 예전 고정 시간대를 쓴다.
    public static var saved: MealSchedule? {
        load(from: UserDefaults(suiteName: appGroupID) ?? .standard)
    }

    public static func load(from defaults: UserDefaults) -> MealSchedule? {
        guard let data = defaults.data(forKey: storageKey) else { return nil }
        return try? JSONDecoder().decode(MealSchedule.self, from: data)
    }

    public func save(to defaults: UserDefaults = UserDefaults(suiteName: MealSchedule.appGroupID) ?? .standard) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.storageKey)
    }

    // MARK: - 끼니 시간대

    /// 끼니 시각보다 이만큼 앞서부터 그 끼니로 본다 (앞 끼니와 가까우면 두 시각의 가운데부터)
    static let leadMinutes = 120
    /// 마지막 끼니는 이만큼 뒤까지. 그 뒤부터 첫 끼니 전까지는 간식
    static let trailMinutes = 240
    private static let day = 24 * 60

    public func minutes(of mealType: MealType) -> Int? {
        switch mealType {
        case .breakfast: return breakfast
        case .lunch: return lunch
        case .dinner: return dinner
        default: return nil
        }
    }

    /// 아침 시각부터 하루를 한 바퀴 돌며 놓은 세 끼니 (자정을 넘긴 저녁도 아침 뒤에 온다)
    private var ring: [(meal: MealType, offset: Int)] {
        [(MealType.breakfast, 0),
         (.lunch, Self.wrap(lunch - breakfast)),
         (.dinner, Self.wrap(dinner - breakfast))]
            .sorted { $0.1 < $1.1 }
    }

    /// 그 시각(자정부터 분)에 먹으면 어느 끼니인지. 끼니 시간대 밖이면 nil (간식)
    public func mainMeal(atMinute minute: Int) -> MealType? {
        let ring = ring
        let x = Self.wrap(minute - breakfast)
        let last = ring[ring.count - 1]
        let firstLead = min(Self.leadMinutes, (Self.day - last.offset) / 2)
        if x >= Self.day - firstLead { return ring[0].meal }

        // 각 끼니가 열리는 때 (아침 시각 기준 분)
        var opens = [0]
        for i in 1..<ring.count {
            let gap = ring[i].offset - ring[i - 1].offset
            opens.append(ring[i].offset - min(Self.leadMinutes, gap / 2))
        }
        guard let index = opens.lastIndex(where: { $0 <= x }) else { return ring[0].meal }
        if index == ring.count - 1 {
            let close = last.offset + min(Self.trailMinutes, Self.day - last.offset - firstLead)
            if x >= close { return nil }
        }
        return ring[index].meal
    }

    /// 끼니 시간대 밖(간식)일 때 들어갈 간식 칸 — 점심 전 · 저녁 전 · 그 뒤
    public func snackSlot(atMinute minute: Int) -> MealType {
        let x = Self.wrap(minute - breakfast)
        if x < Self.wrap(lunch - breakfast) { return .snack1 }
        if x < Self.wrap(dinner - breakfast) { return .snack2 }
        return .snack3
    }

    /// 지금 챙길 끼니 — 끼니 시간대면 그 끼니, 간식 시간이면 다음에 올 끼니
    public func currentOrNextMainMeal(atMinute minute: Int) -> MealType {
        if let meal = mainMeal(atMinute: minute) { return meal }
        let x = Self.wrap(minute - breakfast)
        return ring.first { $0.offset > x }?.meal ?? .breakfast
    }

    public static func minute(of date: Date, calendar: Calendar) -> Int {
        let hm = calendar.dateComponents([.hour, .minute], from: date)
        return (hm.hour ?? 0) * 60 + (hm.minute ?? 0)
    }

    private static func wrap(_ minutes: Int) -> Int {
        ((minutes % day) + day) % day
    }
}
