import XCTest
@testable import RoutineCameraCore

final class MealSearchTests: XCTestCase {
    private let day = Date(timeIntervalSince1970: 1_790_000_000)

    private func meal(memo: String? = nil, foods: [String] = [], place: String? = nil) -> MealRecord {
        MealRecord(date: day, mealType: .lunch, memo: memo,
                   visionAnalysis: foods.isEmpty ? nil : VisionAnalysisData(foodItems: foods, extractedText: [], confidence: 1, analyzedDate: day),
                   place: place.map { MealPlace(latitude: 0, longitude: 0, name: $0) })
    }

    func testFindsByMemoFoodPlaceAndMealName() {
        let record = meal(memo: "엄마가 끓여 준", foods: ["김치찌개"], place: "Café Seoul")
        for query in ["끓여", "김치", "cafe", "점심", "  김치  엄마 "] {
            XCTAssertTrue(record.matches(query, mealName: "점심"), query)
        }
    }

    /// 낱말 하나라도 없으면 찾지 않는다. 사진만 남긴 기록도 끼니 이름이 아니면 걸리지 않는다.
    func testEveryWordMustBeThere() {
        XCTAssertFalse(meal(memo: "김치찌개").matches("김치 라면", mealName: "점심"))
        XCTAssertFalse(meal().matches("김치", mealName: "점심"))
    }

    func testBlankQueryKeepsEverything() {
        XCTAssertTrue(meal().matches("  "))
    }
}
