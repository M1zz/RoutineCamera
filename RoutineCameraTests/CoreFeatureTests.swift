//
//  CoreFeatureTests.swift
//  RoutineCameraTests
//
//  "이게 안 되면 내면 안 되는 일" (docs/core-features.json). DeployBar 가 배포 전에 기능마다 돌린다.
//  앱이 실제로 쓰는 MealRecordStore 를 임시 저장소로 띄워 본다. 규칙 하나하나는 RoutineCameraCore 의 테스트가 지킨다.
//
//  이 타겟은 시뮬레이터에서만 돈다(SUPPORTED_PLATFORMS) — 맥 · 실기기에는 쓰는 사람의 진짜 기록이 있다.
//

import XCTest
import CloudKit
import UserNotifications
import RoutineCameraCore
@testable import RoutineCamera

/// 임시 저장소 위의 앱. relaunch() 는 앱을 껐다 켠 것과 같다 — 디스크에 남은 것만 다시 읽는다.
class CoreFeatureTestCase: XCTestCase {
    private var suiteName = ""
    private var imageRoot = URL(fileURLWithPath: "/")
    private(set) var defaults = UserDefaults.standard
    var store: MealRecordStore!

    private var savedAlbum = AlbumType.diet
    private var savedSharing = true
    private var savedSignedIn = false
    private var savedUserId = ""

    private(set) var today = Date()

    override func setUp() async throws {
        try await super.setUp()
        // 자정 직전이면 넘기고 시작한다 — 시험 도중 날이 바뀌면 "오늘" 이 어제가 된다
        let calendar = Calendar.current
        let midnight = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Date())))
        if midnight.timeIntervalSinceNow < 20 { try await Task.sleep(for: .seconds(midnight.timeIntervalSinceNow + 1)) }
        today = calendar.startOfDay(for: Date())

        suiteName = "core-feature-tests-\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defaults.set(true, forKey: "migratedToAppGroup_v1")  // 옛 저장소에서 옮겨 올 것이 없다
        imageRoot = FileManager.default.temporaryDirectory.appendingPathComponent(suiteName, isDirectory: true)

        savedAlbum = SettingsManager.shared.albumType
        savedSharing = SettingsManager.shared.shareMealsToCloud
        savedSignedIn = FriendManager.shared.isSignedIn
        savedUserId = FriendManager.shared.myUserId
        SettingsManager.shared.albumType = .diet
        SettingsManager.shared.shareMealsToCloud = false  // 시험 기록이 iCloud 로 나가지 않는다
        store = MealRecordStore(defaults: defaults, imageRoot: imageRoot)
    }

    override func tearDown() async throws {
        store.finishPendingWrites()
        store = nil
        SettingsManager.shared.albumType = savedAlbum
        SettingsManager.shared.shareMealsToCloud = savedSharing
        FriendManager.shared.isSignedIn = savedSignedIn
        FriendManager.shared.myUserId = savedUserId
        defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: imageRoot)
        try await super.tearDown()
    }

    func relaunch() {
        store.finishPendingWrites()
        store = MealRecordStore(defaults: defaults, imageRoot: imageRoot)
    }

    func day(_ offset: Int) -> Date { Calendar.current.date(byAdding: .day, value: offset, to: today)! }

    func time(_ hour: Int, on day: Date) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: day)!
    }

    /// 색이 다른 진짜 JPEG — 어느 사진인지 바이트로 가린다
    func photo(_ color: UIColor, width: CGFloat = 40, height: CGFloat = 30) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
            .jpegData(withCompressionQuality: 0.9) { context in
                color.setFill()
                context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            }
    }
}

/// 사진 한 장으로 끼니 남기기
final class PhotoLogTests: CoreFeatureTestCase {

    func testPhotoGoesToTheMealOfThatTimeAndShowsInTheFeed() throws {
        let noon = time(12, on: today)
        let picture = photo(.systemGreen)
        let slot = store.recordableMealType(at: noon)
        XCTAssertFalse(slot.isSnack, "아직 비어 있는 식사 시간대의 사진은 그 끼니에 들어간다")

        store.addOrUpdateMeal(date: today, mealType: slot, imageData: picture, isBefore: true, capturedAt: noon)

        XCTAssertEqual(store.getMeals(for: today)[slot]?.beforeImageData, picture)
        XCTAssertEqual(store.feedDays.first?.records.map(\.mealType), [slot])
    }

    func testAnotherPhotoInTheSameHoursDoesNotReplaceTheMeal() {
        let noon = time(12, on: today)
        let meal = store.recordableMealType(at: noon)
        store.addOrUpdateMeal(date: today, mealType: meal, imageData: photo(.red), isBefore: true, capturedAt: noon)

        let next = store.recordableMealType(at: noon)
        XCTAssertNotEqual(next, meal)
        store.addOrUpdateMeal(date: today, mealType: next, imageData: photo(.blue), isBefore: true, capturedAt: noon)

        XCTAssertEqual(store.getMeals(for: today)[meal]?.beforeImageData, photo(.red))
        XCTAssertEqual(store.getMeals(for: today)[next]?.beforeImageData, photo(.blue))
    }

    func testCameraPhotoIsReadableAndSquare() throws {
        let image = try XCTUnwrap(MealImageResizer.storedSquareImage(from: photo(.orange, width: 1600, height: 1200)))
        XCTAssertEqual(image.size.width, image.size.height, accuracy: 1)
        XCTAssertNil(MealImageResizer.storedSquareImage(from: Data("사진이 아님".utf8)))
    }
}

/// 앱을 껐다 켜도 기록과 사진이 그대로
final class KeepRecordsTests: CoreFeatureTestCase {

    func testPhotosAndNotesSurviveRelaunch() throws {
        let noon = time(12, on: day(-1))
        store.addOrUpdateMeal(date: day(-1), mealType: .lunch, imageData: photo(.red), isBefore: true, capturedAt: noon)
        store.addOrUpdateMeal(date: day(-1), mealType: .lunch, imageData: photo(.blue), isBefore: false)
        XCTAssertTrue(store.addExtraPhoto(date: day(-1), mealType: .lunch, imageData: photo(.green)))
        store.updateMemo(date: day(-1), mealType: .lunch, memo: "비빔밥")
        store.recordWithoutPhoto(date: today, mealType: .breakfast)

        relaunch()

        let lunch = try XCTUnwrap(store.getMeals(for: day(-1))[.lunch])
        XCTAssertEqual(lunch.beforeImageData, photo(.red))
        XCTAssertEqual(lunch.afterImageData, photo(.blue))
        XCTAssertEqual(lunch.extraImageData, [photo(.green)])
        XCTAssertEqual(lunch.memo, "비빔밥")
        XCTAssertEqual(lunch.capturedAt, noon)
        XCTAssertEqual(store.getMeals(for: today)[.breakfast]?.isComplete, true)
    }

    func testDeletedMealStaysDeletedAndOthersStay() {
        store.addOrUpdateMeal(date: today, mealType: .lunch, imageData: photo(.red), isBefore: true)
        store.addOrUpdateMeal(date: today, mealType: .dinner, imageData: photo(.blue), isBefore: true)
        store.deleteMeal(date: today, mealType: .lunch)

        relaunch()

        XCTAssertNil(store.getMeals(for: today)[.lunch])
        XCTAssertEqual(store.getMeals(for: today)[.dinner]?.beforeImageData, photo(.blue))
    }

    func testMealAndExerciseStayInTheirOwnAlbums() {
        store.addOrUpdateMeal(date: today, mealType: .lunch, imageData: photo(.red), isBefore: true)
        SettingsManager.shared.albumType = .exercise
        store.addOrUpdateMeal(date: today, mealType: .lunch, imageData: photo(.blue), isBefore: true)

        relaunch()

        XCTAssertEqual(store.dietMeals(for: today)[.lunch]?.beforeImageData, photo(.red))
        XCTAssertEqual(store.exerciseMeals(for: today)[.lunch]?.beforeImageData, photo(.blue))
    }
}

/// 앱을 열지 않고 위젯에서 보고 "다 먹음"
final class WidgetTests: CoreFeatureTestCase {

    private func snapshot() throws -> WidgetSnapshot {
        try JSONDecoder().decode(WidgetSnapshot.self, from: XCTUnwrap(defaults.data(forKey: AppGroup.widgetSnapshotKey)))
    }

    func testAteAllFromTheWidgetFinishesTheMealBeingEaten() throws {
        store.addOrUpdateMeal(date: today, mealType: .lunch, imageData: photo(.red), isBefore: true)
        XCTAssertEqual(try snapshot().inProgressMealType, MealType.lunch.rawValue)

        // 위젯 버튼은 대기열에만 쌓고, 앱이 다음에 켜질 때 기록이 된다
        let tap = PendingAteAll(mealType: MealType.lunch.rawValue, date: today.timeIntervalSince1970,
                                tappedAt: Date().timeIntervalSince1970)
        defaults.set(try JSONEncoder().encode([tap]), forKey: AppGroup.pendingAteAllKey)
        relaunch()

        let lunch = try XCTUnwrap(store.getMeals(for: today)[.lunch])
        XCTAssertTrue(lunch.ateAll)
        XCTAssertEqual(lunch.beforeImageData, photo(.red), "다 먹음을 눌러도 사진은 그대로다")
        XCTAssertEqual(store.getMeals(for: today).count, 1)
        XCTAssertNil(try snapshot().inProgressMealType)

        // 한 번 반영한 것을 다시 반영하지 않는다
        relaunch()
        XCTAssertNil(defaults.data(forKey: AppGroup.pendingAteAllKey))
        XCTAssertEqual(store.getMeals(for: today).count, 1)
    }

    func testWidgetShowsTodaysMeals() throws {
        XCTAssertEqual(try snapshot().todayCount, 0)
        store.recordWithoutPhoto(date: today, mealType: .breakfast)
        store.recordWithoutPhoto(date: day(-1), mealType: .dinner, capturedAt: time(18, on: day(-1)))
        XCTAssertEqual(try snapshot().todayCount, 1)
        XCTAssertEqual(try snapshot().recordedMealTypes, [MealType.breakfast.rawValue])

        store.deleteMeal(date: today, mealType: .breakfast)
        XCTAssertEqual(try snapshot().todayCount, 0)
    }
}

/// 남긴 기록이 친구에게 빠짐없이 간다
final class FriendShareTests: CoreFeatureTestCase {
    private let waitingKey = "pendingUploadDates_v1"
    private var waitingDays: Set<String> { Set(defaults.stringArray(forKey: waitingKey) ?? []) }

    /// 로그인은 됐지만 아직 올릴 수 없는 상태 — 서버에는 아무것도 보내지 않는다 (내 사용자 id 가 없으면 올리기를 미룬다)
    private func shareWithoutServer() {
        FriendManager.shared.myUserId = ""
        FriendManager.shared.isSignedIn = true
        SettingsManager.shared.shareMealsToCloud = true
    }

    func testDayWaitsForUploadAcrossRelaunch() {
        shareWithoutServer()
        store.addOrUpdateMeal(date: today, mealType: .lunch, imageData: photo(.red), isBefore: true)
        store.recordWithoutPhoto(date: day(-9), mealType: .dinner)
        let expected: Set = [DayKey.string(from: today), DayKey.string(from: day(-9))]
        XCTAssertEqual(waitingDays, expected)

        relaunch()
        store.updateMemo(date: today, mealType: .lunch, memo: "비빔밥")
        XCTAssertEqual(waitingDays, expected, "앱을 껐다 켜도 못 올린 날이 남아 있다")
    }

    func testOnlyTheChangedDayIsSentAgain() {
        shareWithoutServer()
        store.recordWithoutPhoto(date: today, mealType: .lunch)
        store.recordWithoutPhoto(date: day(-1), mealType: .lunch)
        defaults.removeObject(forKey: waitingKey)  // 둘 다 올라간 뒤
        relaunch()

        store.deleteMeal(date: day(-1), mealType: .lunch)
        XCTAssertEqual(waitingDays, [DayKey.string(from: day(-1))], "지운 날도 올려야 친구 화면에서 사라진다")
    }

    func testNothingWaitsWhenSharingIsOff() {
        shareWithoutServer()
        SettingsManager.shared.shareMealsToCloud = false
        store.recordWithoutPhoto(date: today, mealType: .lunch)
        XCTAssertTrue(waitingDays.isEmpty)
    }

    /// 올리는 도중 앱이 꺼지면 그날이 친구에게 영영 가지 않던 흠 (2026.52.3 에서 고침)
    func testDayBeingUploadedIsNotLostWhenTheAppQuits() {
        var queue = ShareUploadQueue(unsent: ["2026-12-01", "2026-12-02"])
        XCTAssertEqual(queue.begin().count, 2)
        queue.markSent("2026-12-01")
        XCTAssertEqual(queue.unsent, ["2026-12-02"])
    }

    /// 못 불러온 끼니를 "기록이 없다" 로 보여 주던 흠 (2026.52.3 에서 고침)
    func testFriendMealThatFailedToLoadIsNotTreatedAsEmpty() {
        XCTAssertTrue(FriendManager.failedToLoad(.failure(CKError(.networkUnavailable))))
        XCTAssertFalse(FriendManager.failedToLoad(.failure(CKError(.unknownItem))), "서버에 없는 것은 정말 안 남긴 것이다")
        XCTAssertFalse(FriendManager.failedToLoad(.success(CKRecord(recordType: "SharedMeal"))))
    }
}

/// 놓친 날이 있어도 줄지 않는 기록
final class StreakTests: CoreFeatureTestCase {

    func testOneMealADayKeepsTheStreak() {
        store.recordWithoutPhoto(date: day(-2), mealType: .breakfast)
        store.recordWithoutPhoto(date: day(-1), mealType: .snack1)
        XCTAssertEqual(store.getCurrentStreak(), 2, "오늘을 아직 안 남겼다고 끊기지 않는다")

        store.addOrUpdateMeal(date: today, mealType: .dinner, imageData: photo(.red), isBefore: true)
        relaunch()
        XCTAssertEqual(store.getCurrentStreak(), 3)
    }

    func testMissedDayBreaksTheStreakButNotTheTotal() {
        for offset in [-6, -5, -4, -1] { store.recordWithoutPhoto(date: day(offset), mealType: .lunch) }
        XCTAssertEqual(store.getCurrentStreak(), 1)
        XCTAssertEqual(store.getMaxStreak(), 3)
        XCTAssertEqual(store.getTotalRecordedDays(), 4)
    }
}

/// 챙길 끼니만, 먹기 전에 알림
final class MealReminderTests: CoreFeatureTestCase {
    private var savedCared: Set<MealType> = []
    private var savedEnabled = false
    private var savedReminders = true

    override func setUp() async throws {
        try await super.setUp()
        savedCared = SettingsManager.shared.caredMeals
        savedEnabled = NotificationManager.shared.notificationsEnabled
        savedReminders = NotificationManager.shared.mealRemindersEnabled
    }

    override func tearDown() async throws {
        SettingsManager.shared.caredMeals = savedCared
        NotificationManager.shared.notificationsEnabled = savedEnabled
        NotificationManager.shared.mealRemindersEnabled = savedReminders
        try await super.tearDown()
    }

    /// 시스템에 실제로 걸린 식사 전 알림. 다시 걸기는 뒤에서 차례로 돌므로 마지막 것이 끝난 뒤에 본다.
    private func scheduled() async -> [String] {
        await NotificationManager.shared.reminderRefreshTask?.value
        return await UNUserNotificationCenter.current().pendingNotificationRequests().map(\.identifier)
            .filter { $0.hasPrefix(MealReminderPlanner.identifierPrefix) }
    }

    /// 허락을 받은 직후에는 시스템이 아직 "권한 없음" 으로 거절한다 — 받아 줄 때까지 기다린다
    private func waitUntilSystemAcceptsNotifications() async throws {
        let center = UNUserNotificationCenter.current()
        let probe = UNNotificationRequest(identifier: "core-feature-probe", content: UNMutableNotificationContent(),
                                          trigger: UNTimeIntervalNotificationTrigger(timeInterval: 3600, repeats: false))
        for attempt in 1...50 {
            do {
                try await center.add(probe)
                center.removePendingNotificationRequests(withIdentifiers: [probe.identifier])
                return
            } catch {
                if attempt == 50 { throw error }
                try await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    func testRemindersAreReallyScheduledForChosenMealsOnly() async throws {
        // 조용한 알림 권한은 묻는 창 없이 바로 허락된다
        let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .provisional])
        try XCTSkipUnless(granted, "이 시뮬레이터에서 알림이 꺼져 있다")
        try await waitUntilSystemAcceptsNotifications()
        let manager = NotificationManager.shared
        manager.notificationsEnabled = true
        manager.mealRemindersEnabled = true
        SettingsManager.shared.caredMeals = [.lunch, .dinner]

        // 오늘 점심을 남겨도 내일 점심 알림은 그대로다 (한 번 남기면 다음 날부터 알림이 끊기던 흠)
        manager.scheduleMealNotifications(recordedToday: [.lunch])
        let ids = await scheduled()
        XCTAssertTrue(ids.contains(MealReminderPlanner.identifier(mealKey: "lunch", day: day(1))), "\(ids)")
        XCTAssertTrue(ids.contains(MealReminderPlanner.identifier(mealKey: "dinner", day: day(1))), "\(ids)")
        XCTAssertFalse(ids.contains(MealReminderPlanner.identifier(mealKey: "lunch", day: today)))
        XCTAssertFalse(ids.contains { $0.contains("breakfast") }, "고르지 않은 끼니는 알리지 않는다")

        manager.mealRemindersEnabled = false
        let off = await scheduled()
        XCTAssertTrue(off.isEmpty, "끄면 하나도 남지 않는다: \(off)")
    }

    func testReminderComesBeforeTheMealAndSkipsWhatIsAlreadyLogged() {
        let slots = [MealReminderSlot(mealKey: "lunch", hour: 12, minute: 0), MealReminderSlot(mealKey: "dinner", hour: 18, minute: 0)]
        let plan = MealReminderPlanner.plan(slots: slots, leadMinutes: 10, now: time(9, on: today), days: 2, recordedToday: ["lunch"])
        XCTAssertEqual(plan.map(\.mealKey), ["dinner", "lunch", "dinner"], "오늘 점심만 빠진다")
        XCTAssertEqual(plan.first?.fireDate, time(18, on: today).addingTimeInterval(-600))
    }
}
