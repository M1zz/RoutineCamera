//
//  HealthWeight.swift
//  RoutineCamera
//
//  Apple 건강 앱과 몸무게를 주고받는다 (설정은 몸무게 시트에서 켠다, 기본 끔).
//  - 쓰기: 세끼에 적은 몸무게를 건강 앱에도 남긴다. 같은 날 다시 적으면 세끼가 남긴 그날 값만 바꾼다.
//  - 읽기: 건강 앱의 몸무게(저울 · 다른 앱)를 흐름 카드에 함께 그린다.
//  건강 앱에서 읽은 값은 화면에만 쓰고 저장 · iCloud 로 보내지 않는다 (심사 지침 5.1.3 — 건강 데이터를 iCloud 에 두지 않는다).
//  맥 · 건강 앱이 없는 기기에서는 보이지 않는다.
//

import Foundation
import Combine
import HealthKit
import RoutineCameraCore
import os

final class HealthWeight: ObservableObject {
    static let shared = HealthWeight()

    static let enabledKey = "healthWeightEnabled"

    /// 이 기기에서 건강 앱을 쓸 수 있는가 (맥 · 일부 아이패드는 아니다)
    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    @Published private(set) var isEnabled: Bool
    /// 날짜 키 → 그날 건강 앱의 마지막 몸무게(kg). 화면에만 쓴다
    @Published private(set) var byDay: [String: Double] = [:]

    private let store = HKHealthStore()
    private let type = HKQuantityType(.bodyMass)
    private let log = Logger(subsystem: "com.ysoup.RoutineCamera", category: "health")

    private init() {
        isEnabled = Self.isAvailable && UserDefaults.standard.bool(forKey: Self.enabledKey)
    }

    // MARK: - 켜고 끄기

    /// 권한을 묻고 켠다. 읽기를 거절해도 켠 상태는 유지된다 — 건강 앱은 읽기 거절을 앱에 알려 주지 않는다.
    func setEnabled(_ on: Bool) async {
        guard Self.isAvailable else { return }
        if on {
            do {
                try await store.requestAuthorization(toShare: [type], read: [type])
            } catch {
                log.error("건강 앱 권한을 묻지 못함: \(String(describing: error))")
                return
            }
        }
        isEnabled = on
        UserDefaults.standard.set(on, forKey: Self.enabledKey)
        if on { await refresh() } else { byDay = [:] }
    }

    // MARK: - 읽기

    /// 지난 1년 몸무게를 하루 하나(그날 마지막 값)로 읽는다.
    func refresh() async {
        guard isEnabled else { return }
        let start = Calendar.current.date(byAdding: .year, value: -1, to: Date())
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: type, predicate: HKQuery.predicateForSamples(withStart: start, end: nil))],
            sortDescriptors: [SortDescriptor(\.startDate)])
        do {
            var days: [String: Double] = [:]
            for sample in try await descriptor.result(for: store) {
                days[DayKey.string(from: sample.startDate)] = sample.quantity.doubleValue(for: .gramUnit(with: .kilo))
            }
            byDay = days
        } catch {
            log.error("건강 앱 몸무게를 읽지 못함: \(String(describing: error))")
        }
    }

    // MARK: - 쓰기

    /// 그날 세끼가 남긴 값을 바꾼다. `kg` 가 nil 이면 지우기만 한다.
    func save(kg: Double?, on date: Date) async {
        guard isEnabled, store.authorizationStatus(for: type) == .sharingAuthorized else { return }
        let calendar = Calendar.current
        let dayStart = calendar.startOfDay(for: date)
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return }
        do {
            let ours = NSCompoundPredicate(andPredicateWithSubpredicates: [
                HKQuery.predicateForSamples(withStart: dayStart, end: dayEnd),
                HKQuery.predicateForObjects(from: .default()),
            ])
            let old = try await HKSampleQueryDescriptor(
                predicates: [.quantitySample(type: type, predicate: ours)], sortDescriptors: []).result(for: store)
            if !old.isEmpty { try await store.delete(old) }
            if let kg {
                // 오늘은 지금 시각, 지난 날은 그날 낮 12시로 남긴다
                let at = calendar.isDateInToday(date) ? Date() : calendar.date(byAdding: .hour, value: 12, to: dayStart) ?? dayStart
                let quantity = HKQuantity(unit: .gramUnit(with: .kilo), doubleValue: kg)
                try await store.save(HKQuantitySample(type: type, quantity: quantity, start: at, end: at))
            }
            await refresh()
        } catch {
            log.error("건강 앱에 몸무게를 남기지 못함: \(String(describing: error))")
        }
    }
}
