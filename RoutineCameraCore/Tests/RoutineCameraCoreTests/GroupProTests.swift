import XCTest
@testable import RoutineCameraCore

final class GroupProTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func days(_ n: Double) -> Date { now.addingTimeInterval(n * 86_400) }

    func testOwnerWithProOpensAndRenewsBeforeItRunsOut() {
        XCTAssertEqual(GroupPro.renewal(ownsPro: true, current: nil, now: now), days(30))
        XCTAssertEqual(GroupPro.renewal(ownsPro: true, current: days(-3), now: now), days(30))
        XCTAssertEqual(GroupPro.renewal(ownsPro: true, current: days(10), now: now), days(30))
        XCTAssertNil(GroupPro.renewal(ownsPro: true, current: days(29), now: now))
    }

    func testOwnerWithoutProNeverExtends() {
        XCTAssertNil(GroupPro.renewal(ownsPro: false, current: nil, now: now))
        XCTAssertNil(GroupPro.renewal(ownsPro: false, current: days(1), now: now))
    }

    func testMemberReceivesTheLongestLivingPro() {
        let groups: [(ownerID: String, proUntil: Date?)] = [("a", days(5)), ("b", days(20)), ("c", nil), ("d", days(-1))]
        XCTAssertEqual(GroupPro.received(from: groups, me: "me", now: now), days(20))
    }

    func testClosedWhenExpiredOrLeftOrOnlyMyOwnGroup() {
        XCTAssertNil(GroupPro.received(from: [], me: "me", now: now))
        XCTAssertNil(GroupPro.received(from: [("a", days(-1))], me: "me", now: now))
        XCTAssertNil(GroupPro.received(from: [("me", days(20))], me: "me", now: now))
    }

    func testGroupGrowsToTenOnlyWithTwoPros() {
        XCTAssertEqual(GroupPro.capacity(proCount: 0), 6)
        XCTAssertEqual(GroupPro.capacity(proCount: 1), 6)
        XCTAssertEqual(GroupPro.capacity(proCount: 2), 10)
        XCTAssertEqual(GroupPro.capacity(proCount: 5), 10)
    }

    func testExpiredProDoesNotCount() {
        XCTAssertTrue(GroupPro.isLive(days(1), now: now))
        XCTAssertFalse(GroupPro.isLive(days(-1), now: now))
        XCTAssertFalse(GroupPro.isLive(nil, now: now))
    }

    func testFarFutureDateIsTrustedOnlyForOneSpan() {
        XCTAssertEqual(GroupPro.received(from: [("a", days(9999))], me: "me", now: now), days(30))
    }
}
