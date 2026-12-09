//
//  HabitStore.swift
//  RoutineCamera
//
//  하루에 붙는 기록(스탬프 · 수분 · 카페인)과 내 스탬프 목록을 보관한다.
//  끼니 기록과 따로 두어 사진 없이도 남길 수 있다. 크기가 작아 App Group 저장소에 JSON 으로 둔다.
//  iCloud 백업은 MealCloudSync 가 끼니 기록과 함께 맡는다.
//

import SwiftUI
import Combine
import RoutineCameraCore
import os

final class HabitStore: ObservableObject {
    static let shared = HabitStore()

    /// 내가 쓰는 스탬프 (보이는 순서)
    @Published private(set) var stamps: [Stamp]
    /// 날짜 키(yyyy-MM-dd) → 그날 기록. 빈 날은 두지 않는다.
    @Published private(set) var logs: [String: DayLog]

    /// 스탬프 목록을 마지막으로 고친 시각 (기기끼리 맞출 때 나중 것이 이긴다)
    private(set) var stampsModifiedAt: Date

    private let defaults: UserDefaults
    private static let stampsKey = "habitStamps_v1"
    private static let stampsModifiedKey = "habitStampsModifiedAt_v1"
    private static let logsKey = "habitDayLogs_v1"

    init(defaults: UserDefaults = AppGroup.defaults) {
        self.defaults = defaults
        var failed = false
        stamps = Self.load([Stamp].self, key: Self.stampsKey, from: defaults, failed: &failed) ?? Stamp.defaults
        logs = Self.load([String: DayLog].self, key: Self.logsKey, from: defaults, failed: &failed) ?? [:]
        failedToLoad = failed
        stampsModifiedAt = defaults.object(forKey: Self.stampsModifiedKey) as? Date ?? .distantPast
    }

    /// 저장값이 있는데 읽지 못했다. 이 상태의 빈 기록은 "다 지움" 이 아니다 —
    /// 동기화가 이것을 믿으면 iCloud 의 하루 기록까지 지운다 (MealCloudSync 가 시작하지 않는다).
    let failedToLoad: Bool

    // MARK: - 읽기

    func log(on date: Date) -> DayLog {
        logs[DayKey.string(from: date)] ?? DayLog()
    }

    /// 지운 스탬프라도 지난 기록에 남아 있으면 이름을 보여 줄 수 있게 기본 목록에서도 찾는다
    func stamp(id: String) -> Stamp? {
        stamps.first { $0.id == id } ?? Stamp.catalog.first { $0.id == id }
    }

    // MARK: - 하루 기록

    func toggle(_ stamp: Stamp, on date: Date) {
        update(date) { log in
            if log.stamps.remove(stamp.id) == nil { log.stamps.insert(stamp.id) }
        }
    }

    func addWater(_ delta: Int, on date: Date) {
        update(date) { $0.water = DayLog.clampedCups($0.water + delta) }
    }

    func addCaffeine(_ delta: Int, on date: Date) {
        update(date) { $0.caffeine = DayLog.clampedCups($0.caffeine + delta) }
    }

    /// 그날 몸무게(kg)를 적는다. nil 이면 지운다. 건강 앱 연동을 켰으면 거기에도 남긴다.
    func setWeight(_ kg: Double?, on date: Date) {
        let value = kg.flatMap(DayLog.validWeight)
        guard value != nil || kg == nil else { return }
        update(date) { $0.weight = value }
        Task { await HealthWeight.shared.save(kg: value, on: date) }
    }

    /// 세끼에 적은 값과 건강 앱 값을 합친 몸무게 흐름
    var weightSeries: [WeightSeries.Point] {
        WeightSeries.merge(logs: logs, health: HealthWeight.shared.byDay)
    }

    private func update(_ date: Date, _ change: (inout DayLog) -> Void) {
        let key = DayKey.string(from: date)
        var log = logs[key] ?? DayLog()
        change(&log)
        guard log != logs[key] ?? DayLog() else { return }
        logs[key] = log.isEmpty ? nil : log
        saveLogs()
    }

    // MARK: - 내 스탬프

    func setStamps(_ newValue: [Stamp]) {
        guard newValue != stamps else { return }
        stamps = newValue
        stampsModifiedAt = Date()
        saveStamps()
    }

    func add(_ stamp: Stamp) {
        guard !stamps.contains(where: { $0.id == stamp.id }) else { return }
        setStamps(stamps + [stamp])
    }

    func remove(_ stamp: Stamp) {
        setStamps(stamps.filter { $0.id != stamp.id })
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        var reordered = stamps
        reordered.move(fromOffsets: source, toOffset: destination)
        setStamps(reordered)
    }

    // MARK: - 규칙 (가이드의 규칙표에서 만든 스탬프)

    var rules: [Stamp] { stamps.filter(\.isRule) }

    /// 규칙을 맨 앞에 넣는다. 이름이 같은 규칙은 아이디가 같아 내용만 바뀌고 지난 기록은 이어진다.
    /// - Parameter replacingOthers: 지금 쓰는 스탬프를 빼고 규칙만 남길지
    /// 복용 약은 "지금 쓰는 스탬프 빼기" 에도 남는다 (설정 > 복용 약에서만 지운다).
    func importRules(_ rules: [Stamp], replacingOthers: Bool) {
        let ids = Set(rules.map(\.id))
        setStamps(rules + stamps.filter { !ids.contains($0.id) && (!replacingOthers || $0.isMedication) })
    }

    // MARK: - 복용 약

    /// 복용 약을 쓸지 (기본 끔). 설정 > 복용 약에서 켠다
    nonisolated static let medicationEnabledKey = "medicationEnabled"

    static var medicationEnabled: Bool { UserDefaults.standard.bool(forKey: medicationEnabledKey) }

    /// 먹는 시각 순
    var medications: [Stamp] {
        stamps.filter(\.isMedication).sorted { ($0.remindAt ?? 0, $0.id) < ($1.remindAt ?? 0, $1.id) }
    }

    /// 스탬프 하나의 이름 · 시각을 고친다 (아이디는 그대로 — 지난 기록이 이어진다)
    func update(_ stamp: Stamp) {
        setStamps(stamps.map { $0.id == stamp.id ? stamp : $0 })
    }

    /// 누를 때마다 뒤집지 않고 정한 값으로 둔다 — 알림의 "먹었어요" 를 두 번 눌러도 지워지지 않게
    func setStamp(id: String, on: Bool, date: Date) {
        update(date) { log in
            if on { log.stamps.insert(id) } else { log.stamps.remove(id) }
        }
    }

    // MARK: - iCloud 동기화

    /// 동기화할 문서: 날짜마다 하나, 스탬프 목록 하나. 값은 JSON.
    var syncDocuments: [String: Data] {
        var documents: [String: Data] = [:]
        for (day, log) in logs {
            documents[HabitSyncName.day(day)] = Self.encode(log)
        }
        if stampsModifiedAt != .distantPast {
            documents[HabitSyncName.stamps] = Self.encode(stamps)
        }
        return documents
    }

    /// 문서 하나만 (레코드를 하나씩 만들 때 — 전부 다시 만들지 않게)
    func syncDocument(named name: String) -> Data? {
        if let day = HabitSyncName.dayKey(of: name) { return logs[day].map { Self.encode($0) } }
        if name == HabitSyncName.stamps, stampsModifiedAt != .distantPast { return Self.encode(stamps) }
        return nil
    }

    /// 스탬프 목록은 고친 시각을 따로 기억한다 (날짜 기록은 nil — 동기화가 지금 시각을 쓴다)
    func syncModifiedAt(of name: String) -> Date? {
        name == HabitSyncName.stamps ? stampsModifiedAt : nil
    }

    /// 다른 기기 · iCloud 에서 받은 것을 반영한다. 다시 올라가지 않게 iCloud 에 알리지 않는다.
    func applySyncDocuments(saves: [String: Data], deletes: [String], stampsModifiedAt remoteStampsDate: Date?) {
        var newLogs = logs
        var logsChanged = false
        for name in deletes {
            if let day = HabitSyncName.dayKey(of: name), newLogs.removeValue(forKey: day) != nil { logsChanged = true }
        }
        for (name, data) in saves {
            if let day = HabitSyncName.dayKey(of: name) {
                guard let log = Self.decode(DayLog.self, data) else { continue }
                newLogs[day] = log.isEmpty ? nil : log
                logsChanged = true
            } else if name == HabitSyncName.stamps, let remote = Self.decode([Stamp].self, data) {
                stamps = remote
                stampsModifiedAt = remoteStampsDate ?? Date()
                saveStamps()
            }
        }
        if logsChanged {
            logs = newLogs
            persistLogs()
        }
        NotificationManager.shared.scheduleRuleReminders()
    }

    #if DEBUG
    /// 스크린샷용: 최근 며칠에 그럴듯한 스탬프 · 잔 수를 채운다 (기존 하루 기록은 지움)
    func seedForScreenshots(days: Int) {
        stamps = Stamp.defaults
        var seeded: [String: DayLog] = [:]
        let today = Calendar.current.startOfDay(for: Date())
        for offset in 0..<days {
            guard let day = Calendar.current.date(byAdding: .day, value: -offset, to: today) else { continue }
            var log = DayLog(water: 4 + (offset * 3) % 5, caffeine: 1 + offset % 2)
            if offset % 2 == 0 { log.stamps.insert("vegetables") }
            if offset % 3 == 0 { log.stamps.insert("fish") }
            if offset % 4 == 1 { log.stamps.insert("avocado") }
            if offset < 6 || offset % 3 != 2 { log.stamps.insert("nosugar") }
            if offset % 5 != 4 { log.stamps.insert("nolatesnack") }
            // 몸무게: 이틀에 한 번쯤, 조금씩 내려가는 흐름
            if offset % 2 == 0 || offset < 3 { log.weight = DayLog.validWeight(66.2 + Double(offset) * 0.09 + Double((offset * 7) % 5) * 0.08) }
            seeded[DayKey.string(from: day)] = log
        }
        logs = seeded
        persistLogs()
        saveStamps()
    }
    #endif

    // MARK: - 저장

    private func saveLogs() {
        persistLogs()
        MealCloudSync.shared.localRecordsChanged()
        // 오늘 해낸 것 · 먹은 약은 오늘 알림에서 빠진다
        NotificationManager.shared.scheduleRuleReminders()
    }

    private func persistLogs() {
        defaults.set(Self.encode(logs), forKey: Self.logsKey)
    }

    private func saveStamps() {
        defaults.set(Self.encode(stamps), forKey: Self.stampsKey)
        defaults.set(stampsModifiedAt, forKey: Self.stampsModifiedKey)
        MealCloudSync.shared.localRecordsChanged()
        NotificationManager.shared.scheduleRuleReminders()
    }

    private static func encode<T: Encodable>(_ value: T) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        do {
            return try encoder.encode(value)
        } catch {
            Log.store.fault("하루 기록을 JSON 으로 만들지 못함: \(String(describing: error))")
            return Data()
        }
    }

    private static func decode<T: Decodable>(_ type: T.Type, _ data: Data?) -> T? {
        guard let data else { return nil }
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            Log.store.error("받은 하루 기록을 읽지 못해 건너뜀: \(String(describing: error))")
            return nil
        }
    }

    /// 저장값을 읽는다. 값은 있는데 못 읽으면 원본을 옆 키에 남긴다 —
    /// 빈 기록으로 시작해 다음 저장이 덮어써도 되찾을 수 있게 (사진이 없는 작은 JSON 이라 같은 저장소에 둔다).
    private static func load<T: Decodable>(_ type: T.Type, key: String, from defaults: UserDefaults, failed: inout Bool) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            Log.store.fault("하루 기록(\(key, privacy: .public))을 읽지 못해 원본을 따로 남김: \(String(describing: error))")
            if defaults.object(forKey: key + ".unreadable") == nil { defaults.set(data, forKey: key + ".unreadable") }
            failed = true
            return nil
        }
    }
}

/// iCloud 레코드 이름. 끼니 칸(meal_…)과 겹치지 않는다.
enum HabitSyncName {
    static let stamps = "habit_stamps"
    private static let dayPrefix = "habit_day_"

    static func day(_ key: String) -> String { dayPrefix + key }

    static func dayKey(of name: String) -> String? {
        guard name.hasPrefix(dayPrefix) else { return nil }
        let key = String(name.dropFirst(dayPrefix.count))
        return DayKey.date(from: key) == nil ? nil : key
    }

    static func isHabit(_ name: String) -> Bool { name == stamps || dayKey(of: name) != nil }
}

// MARK: - 기본 스탬프 이름

extension Stamp {
    /// 화면에 보이는 이름. 기본 스탬프는 사용자 언어로, 직접 만든 스탬프는 적은 그대로.
    var displayName: String {
        if let name { return name }
        switch id {
        case "vegetables": return String(localized: "채소", comment: "Stamp: ate vegetables")
        case "fish": return String(localized: "생선", comment: "Stamp: ate fish such as salmon")
        case "avocado": return String(localized: "아보카도", comment: "Stamp: ate avocado")
        case "fruit": return String(localized: "과일", comment: "Stamp: ate fruit")
        case "nuts": return String(localized: "견과류", comment: "Stamp: ate nuts")
        case "eggs": return String(localized: "달걀", comment: "Stamp: ate eggs")
        case "beans": return String(localized: "콩", comment: "Stamp: ate beans or tofu")
        case "wholegrain": return String(localized: "잡곡", comment: "Stamp: ate whole grains")
        case "yogurt": return String(localized: "요거트", comment: "Stamp: ate yogurt")
        case "nosugar": return String(localized: "단 것 안 먹음", comment: "Stamp: went without sweets today")
        case "nolatesnack": return String(localized: "야식 안 먹음", comment: "Stamp: no late-night eating today")
        case "noalcohol": return String(localized: "술 안 마심", comment: "Stamp: no alcohol today")
        case "nofried": return String(localized: "튀김 안 먹음", comment: "Stamp: no fried food today")
        case "noflour": return String(localized: "밀가루 안 먹음", comment: "Stamp: no refined flour today")
        case "nosoda": return String(localized: "탄산 안 마심", comment: "Stamp: no soda today")
        case "noovereating": return String(localized: "과식 안 함", comment: "Stamp: did not overeat today")
        default: return symbol
        }
    }
}

extension Stamp.Kind {
    var title: String {
        switch self {
        case .more: return String(localized: "챙길 것", comment: "Stamp group: foods to eat more of")
        case .less: return String(localized: "줄일 것", comment: "Stamp group: things to cut down on")
        }
    }

    var hint: String {
        switch self {
        case .more: return String(localized: "먹은 날에 찍어요", comment: "Stamp group hint: stamp on days you ate it")
        case .less: return String(localized: "참은 날에 찍어요", comment: "Stamp group hint: stamp on days you went without it")
        }
    }

    var color: Color {
        switch self {
        case .more: return .greens
        case .less: return .gochujang
        }
    }
}

extension MealPortion {
    var title: String {
        switch self {
        case .all: return String(localized: "다", comment: "Portion: ate all of it")
        case .half: return String(localized: "절반", comment: "Portion: ate about half")
        case .little: return String(localized: "조금", comment: "Portion: ate a little")
        }
    }

    var tagTitle: String {
        switch self {
        case .all: return String(localized: "다 먹었어요", comment: "Meal tag: ate all of it")
        case .half: return String(localized: "절반 먹었어요", comment: "Meal tag: ate about half")
        case .little: return String(localized: "조금 먹었어요", comment: "Meal tag: ate a little")
        }
    }
}
