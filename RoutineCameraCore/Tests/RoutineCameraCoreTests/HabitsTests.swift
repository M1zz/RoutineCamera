import XCTest
@testable import RoutineCameraCore

final class HabitsTests: XCTestCase {
    private let cal = Calendar.current

    private func day(_ offset: Int, from base: Date = Date()) -> Date {
        cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: base))!
    }

    private func logs(_ offsets: [Int], stamp: String = "fish") -> [String: DayLog] {
        Dictionary(uniqueKeysWithValues: offsets.map { (DayKey.string(from: day($0)), DayLog(stamps: [stamp])) })
    }

    func testDefaults_haveUniqueIDsAndAreInCatalog() {
        XCTAssertEqual(Set(Stamp.catalog.map(\.id)).count, Stamp.catalog.count)
        XCTAssertTrue(Stamp.defaults.allSatisfy { d in Stamp.catalog.contains(d) })
        XCTAssertFalse(Stamp.defaults.contains { $0.isCustom })
    }

    func testCustomStamp_isMarkedCustom() {
        let stamp = Stamp.custom(symbol: "🍣", name: "초밥", kind: .more)
        XCTAssertTrue(stamp.isCustom)
        XCTAssertEqual(stamp.name, "초밥")
    }

    func testDayLog_roundTripsAndEncodesStably() throws {
        let log = DayLog(stamps: ["nuts", "fish", "avocado"], water: 6, caffeine: 2)
        // 앱(HabitStore)과 같은 인코더 — 키 순서는 .sortedKeys 가, 스탬프 순서는 DayLog 가 고정한다
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let a = try encoder.encode(log)
        let b = try encoder.encode(DayLog(stamps: ["avocado", "nuts", "fish"], water: 6, caffeine: 2))
        XCTAssertEqual(a, b, "같은 내용은 같은 바이트여야 동기화 지문이 흔들리지 않는다")
        XCTAssertEqual(try JSONDecoder().decode(DayLog.self, from: a), log)
    }

    func testDayLog_decodesMissingFields() throws {
        let log = try JSONDecoder().decode(DayLog.self, from: Data(#"{"water":3}"#.utf8))
        XCTAssertEqual(log, DayLog(water: 3))
    }

    func testDayLog_weightRoundTripsAndOldLogsKeepTheirBytes() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        // 몸무게가 없는 기록은 예전과 같은 바이트여야 한다 — 바뀌면 모든 지난 기록이 다시 올라간다
        let old = try encoder.encode(DayLog(stamps: ["fish"], water: 2))
        XCTAssertEqual(String(decoding: old, as: UTF8.self), #"{"caffeine":0,"stamps":["fish"],"water":2}"#)
        let withWeight = DayLog(water: 1, weight: 63.4)
        XCTAssertEqual(try JSONDecoder().decode(DayLog.self, from: encoder.encode(withWeight)), withWeight)
        XCTAssertFalse(DayLog(weight: 63.4).isEmpty, "몸무게만 적은 날도 남긴다")
    }

    func testValidWeight() {
        XCTAssertEqual(DayLog.validWeight(63.44), 63.4)
        XCTAssertNil(DayLog.validWeight(0))
        XCTAssertNil(DayLog.validWeight(1200))
        XCTAssertNil(DayLog.validWeight(.nan))
    }

    func testWeightSeries_mergesHealthAndPrefersAppEntry() {
        let logs = ["2026-12-01": DayLog(weight: 70.0), "2026-12-03": DayLog(water: 2)]
        let health = ["2026-12-01": 71.5, "2026-12-02": 69.8]
        let points = WeightSeries.merge(logs: logs, health: health)
        XCTAssertEqual(points.map(\.kg), [70.0, 69.8], "같은 날은 세끼 값, 몸무게 없는 날은 빠진다")
        XCTAssertEqual(points.map { DayKey.string(from: $0.day) }, ["2026-12-01", "2026-12-02"])
        XCTAssertEqual(WeightSeries.change(in: points), -0.2)
        XCTAssertNil(WeightSeries.change(in: Array(points.prefix(1))))
    }

    func testClampedCups() {
        XCTAssertEqual(DayLog.clampedCups(-1), 0)
        XCTAssertEqual(DayLog.clampedCups(8), 8)
        XCTAssertEqual(DayLog.clampedCups(99), 30)
    }

    func testCurrentStreak_countsThroughToday() {
        XCTAssertEqual(HabitStats.currentStreak(of: "fish", in: logs([0, -1, -2, -4])), 3)
    }

    func testCurrentStreak_todayNotYetStamped_countsFromYesterday() {
        XCTAssertEqual(HabitStats.currentStreak(of: "fish", in: logs([-1, -2])), 2)
    }

    func testCurrentStreak_brokenYesterday_isZero() {
        XCTAssertEqual(HabitStats.currentStreak(of: "fish", in: logs([-2, -3])), 0)
        XCTAssertEqual(HabitStats.currentStreak(of: "nuts", in: logs([0, -1])), 0)
    }

    func testLongestStreak() {
        XCTAssertEqual(HabitStats.longestStreak(of: "fish", in: logs([0, -3, -4, -5, -6, -9, -10])), 4)
        XCTAssertEqual(HabitStats.longestStreak(of: "fish", in: [:]), 0)
    }

    func testCount_onlyInsideRange() {
        let all = logs([0, -1, -5, -40])
        XCTAssertEqual(HabitStats.count(of: "fish", in: all, from: day(-6), to: day(0)), 3)
    }

    func testPortionCounts_ignoresUnmarkedMeals() {
        let records = [
            MealRecord(date: day(0), mealType: .lunch, portion: .half),
            MealRecord(date: day(0), mealType: .dinner, portion: .half),
            MealRecord(date: day(-1), mealType: .lunch, portion: .all),
            MealRecord(date: day(-1), mealType: .dinner),
        ]
        XCTAssertEqual(HabitStats.portionCounts(of: records), [.half: 2, .all: 1])
    }

    func testCalories_inputIsRoughAndBounded() {
        XCTAssertEqual(MealRecord.calories(fromInput: "650"), 650)
        XCTAssertEqual(MealRecord.calories(fromInput: " 1,200 kcal"), 1200)
        XCTAssertEqual(MealRecord.calories(fromInput: "٦٥٠"), 650)
        XCTAssertEqual(MealRecord.calories(fromInput: "123456789"), MealRecord.maxCalories)
        XCTAssertNil(MealRecord.calories(fromInput: "0"))
        XCTAssertNil(MealRecord.calories(fromInput: ""))
    }

    func testCalories_dayTotalAddsOnlyWhatWasNoted() {
        let lunch = MealRecord(date: day(0), mealType: .lunch, calories: 650)
        let snack = MealRecord(date: day(0), mealType: .snack1, calories: 1200)
        let plain = MealRecord(date: day(0), mealType: .dinner)
        XCTAssertEqual(HabitStats.calorieTotal(of: [lunch, snack, plain]), 1850)
        XCTAssertNil(HabitStats.calorieTotal(of: [plain]))
        XCTAssertNil(HabitStats.calorieTotal(of: []))
    }

    func testCalories_dayAverageCountsOnlyDaysWithANote() {
        let records = [
            MealRecord(date: day(0), mealType: .lunch, calories: 600),
            MealRecord(date: day(0), mealType: .dinner, calories: 1000),
            MealRecord(date: day(1), mealType: .lunch, calories: 1201),
            MealRecord(date: day(2), mealType: .lunch),
        ]
        // 1600 과 1201 의 평균 — 안 적은 날은 0 으로 치지 않는다
        XCTAssertEqual(HabitStats.calorieDayAverage(of: records), 1401)
        XCTAssertNil(HabitStats.calorieDayAverage(of: [MealRecord(date: day(2), mealType: .lunch)]))
        XCTAssertNil(HabitStats.calorieDayAverage(of: []))
    }

    func testCalories_recallBringsBackWhatWasNotedForTheSameFood() {
        func meal(_ offset: Int, _ foods: [String], _ calories: Int?) -> MealRecord {
            MealRecord(date: day(offset), mealType: .lunch,
                       visionAnalysis: VisionAnalysisData(foodItems: foods, extractedText: [], confidence: 1, analyzedDate: day(offset)),
                       calories: calories)
        }
        let old = meal(-5, ["면", "고기"], 700)
        let recent = meal(-2, ["고기", "면"], 650)      // 순서가 달라도 같은 음식
        let other = meal(-1, ["면"], 400)               // 일부만 같으면 다른 음식
        let unnoted = meal(-1, ["면", "고기"], nil)     // 적지 않은 끼니는 꺼낼 것이 없다
        let today = meal(0, ["면", "고기"], nil)
        let all = [old, recent, other, unnoted, today]

        XCTAssertEqual(MealRecord.recalledCalories(for: today, in: all), 650)
        XCTAssertEqual(MealRecord.recalledCalories(for: meal(0, ["면"], nil), in: all), 400)
        // 적은 적이 없는 음식 · 알아본 음식이 없는 끼니는 숫자를 지어내지 않는다
        XCTAssertNil(MealRecord.recalledCalories(for: meal(0, ["피자"], nil), in: all))
        XCTAssertNil(MealRecord.recalledCalories(for: meal(0, [], nil), in: all + [meal(-1, [], 500)]))
        XCTAssertNil(MealRecord.recalledCalories(for: MealRecord(date: day(0), mealType: .lunch), in: all))
        // 자기 자신에게서 꺼내지 않는다
        XCTAssertNil(MealRecord.recalledCalories(for: recent, in: [recent]))
    }

    func testCalories_roundTripAndOldRecordsStayEmpty() throws {
        let record = MealRecord(date: day(0), mealType: .lunch, calories: 650)
        let decoded = try JSONDecoder().decode(MealRecord.self, from: JSONEncoder().encode(record))
        XCTAssertEqual(decoded.calories, 650)

        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(record)) as? [String: Any])
        json["calories"] = nil
        let old = try JSONDecoder().decode(MealRecord.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(old.calories)

        XCTAssertNotEqual(MealSyncPlanner.fingerprint(of: record), MealSyncPlanner.fingerprint(of: old))
        XCTAssertEqual(HabitStats.calorieNoteCount(of: [record, old]), 1)
    }

    func testMealRecord_portionRoundTripsAndUnknownValueIsDropped() throws {
        let record = MealRecord(date: day(0), mealType: .lunch, ateAll: true, portion: .little)
        let decoded = try JSONDecoder().decode(MealRecord.self, from: JSONEncoder().encode(record))
        XCTAssertEqual(decoded.portion, .little)
        XCTAssertEqual(record.replacingImages(before: nil, after: nil).portion, .little)

        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(record)) as? [String: Any])
        json["portion"] = "quarter"
        let future = try JSONDecoder().decode(MealRecord.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(future.portion)
        XCTAssertTrue(future.ateAll, "모르는 양 때문에 기록 전체를 버리지 않는다")
    }
}
