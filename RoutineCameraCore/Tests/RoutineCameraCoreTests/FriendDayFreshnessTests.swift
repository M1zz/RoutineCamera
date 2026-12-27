import XCTest
@testable import RoutineCameraCore

/// 받아 둔 친구의 하루를 언제 다시 물어볼지
final class FriendDayFreshnessTests: XCTestCase {

    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return calendar
    }()
    private var recordDay: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 1))! }

    /// 먹은 날 0시에서 days 일 hours 시간 뒤
    private func at(_ days: Int, _ hours: Double = 12) -> Date {
        calendar.date(byAdding: .day, value: days, to: recordDay)!.addingTimeInterval(hours * 3600)
    }

    private func fresh(cached: Date, now: Date, isEmpty: Bool) -> Bool {
        FriendDayFreshness.isFresh(cachedAt: cached, recordDate: recordDay, isEmpty: isEmpty, now: now, calendar: calendar)
    }

    /// 사흘 지난 빈 날이 만료되지 않아, 늦게 올라온 사진이 당겨서 새로 고칠 때까지 안 보였다.
    func testRegression_oldEmptyDayIsAskedAgain() {
        XCTAssertFalse(fresh(cached: at(5), now: at(7), isEmpty: true))
        XCTAssertTrue(fresh(cached: at(5), now: at(5, 20), isEmpty: true), "하루에 한 번이면 된다")
    }

    /// 그날 점심에 받아 둔 것이 나흘 뒤부터 굳어, 저녁이 보이지 않았다.
    func testRegression_dayFetchedHalfwayIsAskedAgain() {
        XCTAssertFalse(fresh(cached: at(0), now: at(5), isEmpty: false))
    }

    func testDayWithRecordsFetchedLateIsSettled() {
        XCTAssertTrue(fresh(cached: at(4), now: at(300), isEmpty: false))
        XCTAssertFalse(fresh(cached: at(3), now: at(300), isEmpty: false))
    }

    func testEmptyDaySettlesAfterAMonth() {
        XCTAssertTrue(fresh(cached: at(31), now: at(300), isEmpty: true))
        XCTAssertFalse(fresh(cached: at(30), now: at(300), isEmpty: true))
    }

    func testRecentDaysExpireQuickly() {
        XCTAssertTrue(fresh(cached: at(0, 12), now: at(0, 12.2), isEmpty: false))
        XCTAssertFalse(fresh(cached: at(0, 12), now: at(0, 12.3), isEmpty: false))
        XCTAssertTrue(fresh(cached: at(2, 1), now: at(2, 6), isEmpty: false))
        XCTAssertFalse(fresh(cached: at(2, 1), now: at(2, 8), isEmpty: false))
    }
}
