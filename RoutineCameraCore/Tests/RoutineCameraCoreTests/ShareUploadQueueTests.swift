import XCTest
@testable import RoutineCameraCore

/// 친구 공유: 올라간 것이 확인된 날만 목록에서 빠진다.
final class ShareUploadQueueTests: XCTestCase {

    /// 올리기 전에 목록을 비워서, 올리는 도중 앱이 종료되면 그날이 친구에게 가지 않았다.
    func testRegression_daysStayUnsentWhileUploading() {
        var queue = ShareUploadQueue(unsent: ["2026-12-01", "2026-12-02"])
        XCTAssertEqual(queue.begin(), ["2026-12-01", "2026-12-02"])
        queue.markSent("2026-12-01")

        // 여기서 앱이 종료되고 다시 켜진 상황
        var relaunched = ShareUploadQueue(unsent: queue.unsent)
        XCTAssertEqual(relaunched.begin(), ["2026-12-02"])
    }

    func testFinish_failedDayWaitsWithoutImmediateRetry() {
        var queue = ShareUploadQueue(unsent: ["a", "b"])
        _ = queue.begin()
        queue.markSent("a")
        XCTAssertFalse(queue.finish(), "실패한 날만 남았으면 바로 되풀이하지 않는다")
        XCTAssertEqual(queue.waiting, ["b"])
        XCTAssertTrue(queue.uploading.isEmpty)
    }

    func testDayEditedDuringUpload_isUploadedAgain() {
        var queue = ShareUploadQueue(unsent: ["a"])
        _ = queue.begin()
        queue.add(["a"])
        queue.markSent("a")
        XCTAssertEqual(queue.unsent, ["a"])
        XCTAssertTrue(queue.finish())
        XCTAssertEqual(queue.begin(), ["a"])
    }

    func testBegin_doesNotOverlapUploads() {
        var queue = ShareUploadQueue(unsent: ["a"])
        _ = queue.begin()
        queue.add(["b"])
        XCTAssertTrue(queue.begin().isEmpty)
        XCTAssertEqual(queue.unsent, ["a", "b"])
    }

    func testAllSent_leavesNothing() {
        var queue = ShareUploadQueue(unsent: ["a"])
        _ = queue.begin()
        queue.markSent("a")
        XCTAssertFalse(queue.finish())
        XCTAssertTrue(queue.unsent.isEmpty)
    }
}
