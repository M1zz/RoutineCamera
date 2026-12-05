#if DEBUG
import Foundation
import RoutineCameraCore

/// 미리보기 영상 한 바퀴 (DEBUG 전용). `SIMCTL_CHILD_DEMO_FOR_TEST=1` 이면 손 대신 정해진 시각에 화면을 바꾼다.
/// 시뮬레이터를 조작할 도구 없이 언어마다 **같은 동작**을 녹화하려는 것이다 (→ scripts/take_demo_video.sh).
/// 시각을 바꾸면 scripts/make_preview_video.py 의 SCENES 도 같이 바꾼다.
///
///   0     식단 피드 (SEED_SCREENSHOT_DIR 사진으로 채운 21일, 오늘 저녁만 비어 있다)
///   1.5   오늘 저녁이 방금 찍은 것처럼 맨 앞에 들어온다
///   4.5   오늘 아침 기록 상세: 사진 · 먹은 시각 · 메모
///   9.0   상세를 닫고 9.6 에 식사 통계: 이어 온 날
enum SekkiDemo {
    static let step = Notification.Name("SekkiDemo.step")
    static var isOn: Bool { ProcessInfo.processInfo.environment["DEMO_FOR_TEST"] == "1" }
    /// 시드에서 빼 둔 오늘 저녁 (MealRecordStore.generateScreenshotData)
    static var pendingMeal: MealRecord?

    static let timeline: [(TimeInterval, String)] = [
        (1.5, "snap"), (4.5, "detail"), (9.0, "undetail"), (9.6, "stats"),
    ]

    private static var started = false

    /// 피드가 뜬 순간을 0초로 한 바퀴를 건다. 녹화본과 맞추려고 그 시각을 tmp/demo-t0 에 적는다.
    static func start() {
        guard isOn, !started else { return }
        started = true
        let t0 = String(Date().timeIntervalSince1970)
        try? t0.write(to: FileManager.default.temporaryDirectory.appendingPathComponent("demo-t0"),
                      atomically: true, encoding: .utf8)
        for (delay, name) in timeline {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                NotificationCenter.default.post(name: step, object: name)
            }
        }
    }
}
#endif
