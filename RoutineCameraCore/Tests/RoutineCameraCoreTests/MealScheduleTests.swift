import XCTest
@testable import RoutineCameraCore

final class MealScheduleTests: XCTestCase {

    private let cal = Calendar(identifier: .gregorian)

    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 11, day: 20, hour: hour, minute: minute))!
    }

    private func m(_ hour: Int, _ minute: Int = 0) -> Int { hour * 60 + minute }

    /// 아침 7시 · 점심 12시 · 저녁 6시: 아침 5~10시, 점심 10~16시, 저녁 16~22시, 그 밖은 간식
    func testTypicalSchedule() {
        let s = MealSchedule(breakfast: m(7), lunch: m(12), dinner: m(18))
        XCTAssertEqual(s.mainMeal(atMinute: m(4, 59)), nil)
        XCTAssertEqual(s.mainMeal(atMinute: m(5)), .breakfast)
        XCTAssertEqual(s.mainMeal(atMinute: m(9, 59)), .breakfast)
        XCTAssertEqual(s.mainMeal(atMinute: m(10)), .lunch)
        XCTAssertEqual(s.mainMeal(atMinute: m(15, 59)), .lunch)
        XCTAssertEqual(s.mainMeal(atMinute: m(16)), .dinner)
        XCTAssertEqual(s.mainMeal(atMinute: m(21, 59)), .dinner)
        XCTAssertEqual(s.mainMeal(atMinute: m(22)), nil)
    }

    /// 오후 4시가 첫 끼니인 사람 — 4시 사진은 저녁이 아니라 아침, 자정 넘긴 저녁도 저녁
    func testLateScheduleWrapsPastMidnight() {
        let s = MealSchedule(breakfast: m(16), lunch: m(20), dinner: m(1))
        XCTAssertEqual(MealType.inferred(at: at(16), calendar: cal, schedule: s), .breakfast)
        XCTAssertEqual(MealType.inferred(at: at(14, 30), calendar: cal, schedule: s), .breakfast)
        XCTAssertEqual(MealType.inferred(at: at(19), calendar: cal, schedule: s), .lunch)
        XCTAssertEqual(MealType.inferred(at: at(23, 30), calendar: cal, schedule: s), .dinner)
        XCTAssertEqual(MealType.inferred(at: at(1), calendar: cal, schedule: s), .dinner)
        XCTAssertEqual(MealType.inferred(at: at(8), calendar: cal, schedule: s), .snack1)
        XCTAssertEqual(s.currentOrNextMainMeal(atMinute: m(8)), .breakfast)
    }

    /// 끼니가 가까우면 두 시각의 가운데에서 나뉜다
    func testCloseMealsSplitAtMidpoint() {
        let s = MealSchedule(breakfast: m(10), lunch: m(11), dinner: m(19))
        XCTAssertEqual(s.mainMeal(atMinute: m(10, 29)), .breakfast)
        XCTAssertEqual(s.mainMeal(atMinute: m(10, 30)), .lunch)
    }

    func testSuggestedTimeUsesSchedule() {
        let s = MealSchedule(breakfast: m(16), lunch: m(20), dinner: m(1))
        let yesterday = cal.date(byAdding: .day, value: -1, to: at(12))!
        let suggested = MealTimeSuggestion.capturedAt(day: yesterday, mealType: .breakfast, now: at(12),
                                                      calendar: cal, schedule: s)
        XCTAssertEqual(cal.component(.hour, from: suggested), 16)
    }

    func testNoScheduleKeepsLegacyWindows() {
        XCTAssertEqual(MealType.inferred(at: at(10, 30), calendar: cal, schedule: nil), .breakfast)
        XCTAssertEqual(MealType.inferred(at: at(16), calendar: cal, schedule: nil), .dinner)
    }

    func testRoundTripsThroughDefaults() {
        let defaults = UserDefaults(suiteName: "MealScheduleTests")!
        defaults.removePersistentDomain(forName: "MealScheduleTests")
        XCTAssertNil(MealSchedule.load(from: defaults))
        let s = MealSchedule(breakfast: m(16), lunch: m(20), dinner: m(1))
        s.save(to: defaults)
        XCTAssertEqual(MealSchedule.load(from: defaults), s)
    }
}
