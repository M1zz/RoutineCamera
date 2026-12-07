import XCTest
@testable import RoutineCameraCore

final class MealDayTextTests: XCTestCase {

    func test_먹은_순서대로_한_줄에_한_끼() {
        let day = Date(timeIntervalSince1970: 1_800_000_000)
        let lunch = MealRecord(date: day, mealType: .lunch, memo: " 회사 앞 ", recordedWithoutPhoto: true,
                               visionAnalysis: VisionAnalysisData(foodItems: ["김치찌개"], extractedText: [], confidence: 1, analyzedDate: day),
                               capturedAt: day.addingTimeInterval(4 * 3600))
        let breakfast = MealRecord(date: day, mealType: .breakfast, capturedAt: day.addingTimeInterval(3600), ateAll: true)
        let empty = MealRecord(date: day, mealType: .dinner, memo: "아직")
        let text = MealDayText.lines([lunch, empty, breakfast], name: { $0.rawValue }, time: { _ in "T" })
        XCTAssertEqual(text, "아침 T\n점심 T · 김치찌개 · 회사 앞")
    }

    func test_시각이_없으면_이름만() {
        let record = MealRecord(date: Date(), mealType: .snack1, ateAll: true)
        XCTAssertEqual(MealDayText.lines([record], name: { _ in "간식" }, time: { _ in "T" }), "간식")
    }
}
