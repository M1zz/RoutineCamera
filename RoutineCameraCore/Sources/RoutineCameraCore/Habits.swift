//
//  Habits.swift
//  RoutineCameraCore
//
//  열량을 세지 않고 스스로 식단을 조절하도록 돕는 기록.
//  - 스탬프: 내가 정한 습관. 챙길 것(연어, 채소…)은 먹은 날에, 줄일 것(설탕, 야식…)은 참은 날에 찍는다.
//  - 수분 · 카페인: 잔 수만 센다.
//  - 먹은 양: 끼니마다 다 / 절반 / 조금.
//  스탬프와 잔 수는 끼니가 아니라 하루에 붙는다 — 사진을 찍지 않은 날에도 남길 수 있다.
//

import Foundation

/// 스탬프 한 종류.
public struct Stamp: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// 챙길 것 — 먹은 날에 찍는다
        case more
        /// 줄일 것 — 참은 날에 찍는다
        case less
    }

    /// 기본 스탬프는 고정 id(예: "salmon"), 직접 만든 스탬프는 "custom-<UUID>".
    public let id: String
    public var symbol: String
    /// 직접 만든 스탬프의 이름. 기본 스탬프는 nil 이고 앱이 사용자 언어로 이름을 붙인다.
    public var name: String?
    public var kind: Kind
    /// 규칙의 내용 ("주 5~6일, 40분 이상"). 있으면 홈에서 이름 아래에 함께 보인다. 보통 스탬프는 nil
    public var detail: String?
    /// 한 주에 채울 날 수 ("주 5~6일" 의 5). nil 이면 날마다 하는 것
    public var weeklyGoal: Int?
    /// "주 5~6일" 의 6. 범위가 아니면 nil
    public var weeklyGoalMax: Int?
    /// 날마다 알릴 시각 (자정부터 분). "저녁 8시 이후 금식" → 1200
    public var remindAt: Int?

    public init(id: String, symbol: String, name: String? = nil, kind: Kind, detail: String? = nil,
                weeklyGoal: Int? = nil, weeklyGoalMax: Int? = nil, remindAt: Int? = nil) {
        self.id = id
        self.symbol = symbol
        self.name = name
        self.kind = kind
        self.detail = detail
        self.weeklyGoal = weeklyGoal
        self.weeklyGoalMax = weeklyGoalMax
        self.remindAt = remindAt
    }

    /// 가이드의 규칙표에서 만든 스탬프인가
    public var isRule: Bool { detail != nil && !isMedication }

    public var isCustom: Bool { id.hasPrefix(Self.customPrefix) }

    public static let customPrefix = "custom-"

    public static func custom(symbol: String, name: String, kind: Kind) -> Stamp {
        Stamp(id: customPrefix + UUID().uuidString, symbol: symbol, name: name, kind: kind)
    }

    // MARK: 복용 약

    /// 복용 약 스탬프의 아이디 머리. "custom-" 으로 시작해 적은 이름 그대로 보인다.
    public static let medicationPrefix = customPrefix + "med-"

    /// 복용 약인가 — 설정 > 복용 약에서 만들고, 먹은 날에 찍는다
    public var isMedication: Bool { id.hasPrefix(Self.medicationPrefix) }

    /// 약 하나 (하루에 여러 번 먹으면 먹는 때마다 하나씩). `minute` 은 먹는 시각 — 그때 알린다
    public static func medication(name: String, minute: Int) -> Stamp {
        Stamp(id: medicationPrefix + UUID().uuidString, symbol: "💊", name: name, kind: .more,
              remindAt: min(max(minute, 0), 24 * 60 - 1))
    }

    /// 처음 쓰는 사람에게 깔아 두는 스탬프. 순서대로 보인다.
    public static let defaults: [Stamp] = [
        Stamp(id: "vegetables", symbol: "🥗", kind: .more),
        Stamp(id: "fish", symbol: "🐟", kind: .more),
        Stamp(id: "avocado", symbol: "🥑", kind: .more),
        Stamp(id: "fruit", symbol: "🍎", kind: .more),
        Stamp(id: "nuts", symbol: "🥜", kind: .more),
        Stamp(id: "nosugar", symbol: "🍬", kind: .less),
        Stamp(id: "nolatesnack", symbol: "🌙", kind: .less),
        Stamp(id: "noalcohol", symbol: "🍺", kind: .less),
    ]

    /// 고를 수 있는 기본 스탬프 전부 (지운 것을 다시 넣을 때)
    public static let catalog: [Stamp] = defaults + [
        Stamp(id: "eggs", symbol: "🥚", kind: .more),
        Stamp(id: "beans", symbol: "🫘", kind: .more),
        Stamp(id: "wholegrain", symbol: "🍚", kind: .more),
        Stamp(id: "yogurt", symbol: "🥛", kind: .more),
        Stamp(id: "nofried", symbol: "🍟", kind: .less),
        Stamp(id: "noflour", symbol: "🍞", kind: .less),
        Stamp(id: "nosoda", symbol: "🥤", kind: .less),
        Stamp(id: "noovereating", symbol: "🍽️", kind: .less),
    ]
}

/// 하루의 기록. 저장 키는 DayKey(yyyy-MM-dd).
public struct DayLog: Codable, Equatable, Sendable {
    public var stamps: Set<String>
    public var water: Int
    public var caffeine: Int
    /// 그날 잰 몸무게(kg). 적지 않은 날은 nil
    public var weight: Double?

    public init(stamps: Set<String> = [], water: Int = 0, caffeine: Int = 0, weight: Double? = nil) {
        self.stamps = stamps
        self.water = water
        self.caffeine = caffeine
        self.weight = weight
    }

    public var isEmpty: Bool { stamps.isEmpty && water == 0 && caffeine == 0 && weight == nil }

    /// 잔 수를 바꾼다. 0 아래로 내려가지 않고, 잘못 눌러 끝없이 늘지 않게 하루 30잔에서 멈춘다.
    public static func clampedCups(_ value: Int) -> Int { min(max(value, 0), 30) }

    /// 사람이 잴 수 있는 몸무게(kg)만 받는다. 0.1kg 단위로 맞춘다 — 저울도 그만큼만 보인다.
    public static func validWeight(_ kg: Double) -> Double? {
        guard kg.isFinite, weightRange.contains(kg) else { return nil }
        return (kg * 10).rounded() / 10
    }

    public static let weightRange: ClosedRange<Double> = 2...400

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        stamps = try c.decodeIfPresent(Set<String>.self, forKey: .stamps) ?? []
        water = try c.decodeIfPresent(Int.self, forKey: .water) ?? 0
        caffeine = try c.decodeIfPresent(Int.self, forKey: .caffeine) ?? 0
        weight = try c.decodeIfPresent(Double.self, forKey: .weight)
    }

    private enum CodingKeys: String, CodingKey { case stamps, water, caffeine, weight }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        // 순서를 고정해 같은 내용이면 같은 바이트가 되게 한다 (동기화 지문)
        try c.encode(stamps.sorted(), forKey: .stamps)
        try c.encode(water, forKey: .water)
        try c.encode(caffeine, forKey: .caffeine)
        // 적은 날만 쓴다 — 몸무게가 없는 지난 기록은 바이트가 그대로라 다시 올라가지 않는다
        try c.encodeIfPresent(weight, forKey: .weight)
    }
}

/// 몸무게 흐름. 세끼에 적은 값과 건강 앱에서 읽은 값을 하루 하나로 모은다.
public enum WeightSeries {
    public struct Point: Equatable, Sendable {
        public let day: Date
        public let kg: Double
        public init(day: Date, kg: Double) { self.day = day; self.kg = kg }
    }

    /// - Parameters:
    ///   - logs: 날짜 키 → 하루 기록 (세끼에 적은 몸무게)
    ///   - health: 날짜 키 → 그날 건강 앱의 마지막 몸무게
    /// - Returns: 날짜 순. 같은 날은 세끼에 적은 값이 이긴다 — 사용자가 여기서 고친 값이 마지막 말이다.
    public static func merge(logs: [String: DayLog], health: [String: Double] = [:]) -> [Point] {
        var byDay = health
        for (key, log) in logs { if let kg = log.weight { byDay[key] = kg } }
        return byDay.compactMap { key, kg in
            DayKey.date(from: key).map { Point(day: $0, kg: kg) }
        }
        .sorted { $0.day < $1.day }
    }

    /// 기간 안의 첫 값에서 마지막 값까지 바뀐 양(kg). 두 번 이상 재야 말할 수 있다.
    public static func change(in points: [Point]) -> Double? {
        guard points.count >= 2, let first = points.first, let last = points.last else { return nil }
        return ((last.kg - first.kg) * 10).rounded() / 10
    }
}

/// 끼니 하나를 얼마나 먹었는지.
public enum MealPortion: String, Codable, CaseIterable, Sendable {
    case all
    case half
    case little
}

/// 스탬프 · 잔 수를 돌아보는 계산. 날짜 키(yyyy-MM-dd)로 된 기록을 받는다.
public enum HabitStats {
    /// 이 스탬프를 찍은 날 수 (기간 안)
    public static func count(of stampID: String, in logs: [String: DayLog], from start: Date, to end: Date) -> Int {
        let lower = DayKey.string(from: start), upper = DayKey.string(from: end)
        return logs.filter { $0.key >= lower && $0.key <= upper && $0.value.stamps.contains(stampID) }.count
    }

    /// 오늘(또는 어제)까지 이어서 찍은 날 수. 오늘 아직 안 찍었으면 어제까지를 센다 — 하루가 끝나기 전엔 끊긴 게 아니다.
    public static func currentStreak(of stampID: String, in logs: [String: DayLog],
                                     today: Date = Date(), calendar: Calendar = .current) -> Int {
        func stamped(_ date: Date) -> Bool { logs[DayKey.string(from: date)]?.stamps.contains(stampID) == true }
        var day = calendar.startOfDay(for: today)
        if !stamped(day) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: day) else { return 0 }
            day = yesterday
        }
        var streak = 0
        while stamped(day) {
            streak += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return streak
    }

    /// 그 날이 든 주에 찍은 날 수 (주의 첫날은 달력 설정을 따른다). 그 주 안에서 `day` 뒤의 날은 세지 않는다
    public static func weekCount(of stampID: String, in logs: [String: DayLog],
                                 weekOf day: Date = Date(), calendar: Calendar = .current) -> Int {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: day) else { return 0 }
        return count(of: stampID, in: logs, from: week.start, to: day)
    }

    /// 주 목표를 어디까지 왔는지
    public enum WeekPace: Equatable, Sendable {
        /// 이번 주 목표를 채웠다
        case done
        /// 아직 여유가 있다
        case onTrack
        /// 남은 날을 하루도 빠짐없이 해야 채운다
        case tight
        /// 남은 날을 다 해도 못 채운다
        case short
    }

    /// - Parameters:
    ///   - count: 이번 주에 찍은 날 수
    ///   - stampedToday: 그 날 이미 찍었는지 (찍었으면 그 날은 남은 날에서 뺀다)
    public static func weekPace(goal: Int, count: Int, stampedToday: Bool,
                                day: Date = Date(), calendar: Calendar = .current) -> WeekPace {
        if count >= goal { return .done }
        guard let week = calendar.dateInterval(of: .weekOfYear, for: day) else { return .onTrack }
        let passed = calendar.dateComponents([.day], from: week.start, to: calendar.startOfDay(for: day)).day ?? 0
        let left = max(0, 7 - passed - (stampedToday ? 1 : 0))
        let needed = goal - count
        if needed > left { return .short }
        return needed == left ? .tight : .onTrack
    }

    /// 가장 길게 이어서 찍은 날 수
    public static func longestStreak(of stampID: String, in logs: [String: DayLog], calendar: Calendar = .current) -> Int {
        let days = logs.filter { $0.value.stamps.contains(stampID) }
            .compactMap { DayKey.date(from: $0.key).map { calendar.startOfDay(for: $0) } }
            .sorted()
        var longest = 0, run = 0
        var previous: Date?
        for day in days {
            if let previous, calendar.dateComponents([.day], from: previous, to: day).day == 1 {
                run += 1
            } else {
                run = 1
            }
            longest = max(longest, run)
            previous = day
        }
        return longest
    }

    /// 기간 안에서 열량을 적어 둔 끼니 수 — 평소보다 많이 먹은 끼니가 몇 번이었는지.
    public static func calorieNoteCount(of records: [MealRecord]) -> Int {
        records.filter { $0.calories != nil }.count
    }

    /// 끼니에 직접 적어 둔 열량의 합. 하나도 적지 않았으면 nil — 0 을 보여 주지 않는다.
    /// 앱이 짐작한 숫자는 없다: 사람이 적은 것만 더한다.
    public static func calorieTotal(of records: [MealRecord]) -> Int? {
        let noted = records.compactMap(\.calories)
        return noted.isEmpty ? nil : noted.reduce(0, +)
    }

    /// 열량을 적은 날들의 하루 합계 평균. 적은 날이 없으면 nil — 안 적은 날을 0 으로 치지 않는다.
    public static func calorieDayAverage(of records: [MealRecord], calendar: Calendar = .current) -> Int? {
        let totals = Dictionary(grouping: records.filter { $0.calories != nil }) { calendar.startOfDay(for: $0.date) }
            .values.compactMap(calorieTotal(of:))
        guard !totals.isEmpty else { return nil }
        return Int((Double(totals.reduce(0, +)) / Double(totals.count)).rounded())
    }

    /// 기간 안 끼니들의 먹은 양 비율 — 양을 남긴 끼니만 센다.
    public static func portionCounts(of records: [MealRecord]) -> [MealPortion: Int] {
        records.reduce(into: [:]) { counts, record in
            if let portion = record.portion { counts[portion, default: 0] += 1 }
        }
    }
}
