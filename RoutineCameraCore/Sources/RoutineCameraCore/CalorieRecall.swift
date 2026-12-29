import Foundation

public extension MealRecord {
    /// 같은 음식을 먹었던 가장 최근 끼니에 **사람이 직접 적어 둔** 열량.
    ///
    /// 앱이 짐작한 숫자가 아니다 — 지난번에 적은 숫자를 다시 꺼낼 뿐이라, 적은 적이 없으면 nil 이다.
    /// "같은 음식" 은 사진에서 알아본 음식 이름이 모두 같은 끼니다(순서는 보지 않는다).
    /// 알아본 음식이 없는 끼니는 무엇과 같은지 알 수 없으니 꺼내지 않는다.
    static func recalledCalories(for record: MealRecord, in records: [MealRecord]) -> Int? {
        let foods = Set(record.visionAnalysis?.foodItems ?? [])
        guard !foods.isEmpty else { return nil }
        return records
            .filter { $0.id != record.id && $0.calories != nil && Set($0.visionAnalysis?.foodItems ?? []) == foods }
            .max { $0.date < $1.date }?
            .calories
    }
}
