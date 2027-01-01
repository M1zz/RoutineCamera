//
//  RoutineCameraApp.swift
//  RoutineCamera
//
//  Created by hyunho lee on 11/11/25.
//

import SwiftUI
import UserNotifications
import CloudKit
import LeeoKit
import RoutineCameraCore
import os

@main
struct RoutineCameraApp: App {

    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // 사용량 기록 · 크래시 진단 · 익명 사용 통계. 실패해도 앱 동작에는 영향이 없다.
        LeeoKit.bootstrap(RoutineCameraSpec.self)
        // 3D 장면 셋: 팁 감사 · 등급 승급 · 베타 초대 (LeeoKit 4.8). 나머지 순간은 예전 화면 그대로다.
        LeeoStageSwitch.scenes = [.tipThanks, .gradeUp, .betaWelcome]
        // 세끼 프로 — 시작할 때 스토어를 띄워 구독 권한과 갱신(환불·만료·다른 기기 구매)을 계속 따라간다
        _ = SubscriptionManager.shared
        // 앱 잠금 문구의 생체 인증 이름 — 잠금 화면이 메인에서 시스템에 묻지 않게 미리
        AppLockAuthenticator.warmUp()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .leeoSatisfactionCheck(RoutineCameraSpec.self)
                // 개발자가 보낸 의견에 답장하면, 앱이 앞으로 올 때 답장을 시트로 보여 준다 (LeeoKit).
                .leeoFeedbackReplyNotice(RoutineCameraSpec.self)
                // 유료가 되면 축하, 모든 사용자가 한 번은 감사를 받는다 (LeeoKit).
                .leeoCelebrations(appName: RoutineCameraSpec.appName)
                .appLockOverlay()
                // 창 크기로 접힘을 재서 아래로 흘린다. 시트 · 알림창도 접힌 선을 비킨다 (LeeoKit Fold).
                .foldAware()
        }
        #if targetEnvironment(macCatalyst)
        .defaultSize(width: 1040, height: 720)
        .commands { MacCommands() }
        #endif
        .onChange(of: scenePhase) { _, phase in
            if phase == .active || phase == .background {
                Task { await MealRecordEntity.reindex() }
            }
            if phase == .active {
                MealCheerCache.shared.reset()
                Task {
                    await SubscriptionManager.shared.refresh()
                    await HealthWeight.shared.refresh()
                    NotificationManager.shared.scheduleWeeklyReport()
                }
                // 받은 친구 요청 점이 앱을 다시 열 때마다 맞도록
                Task { await FriendManager.shared.refreshSocialGraph() }
                MealCloudSync.shared.appBecameActive()
                // 챙김 알림 · 약 알림은 며칠 치만 걸려 있다 — 열 때마다 다시 채운다
                NotificationManager.shared.scheduleRuleReminders()
            }
        }
    }
}

class AppDelegate: NSObject, UIApplicationDelegate {

  func application(_ application: UIApplication,
                   didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey : Any]? = nil) -> Bool {

    // CloudKit 피드백 푸시 수신용 원격 알림 등록
    // (CloudKit 구독 푸시는 APNs 키 업로드·서버 없이 Apple이 배달)
    application.registerForRemoteNotifications()

    // 포그라운드에서도 알림 배너 표시 (로컬 식사 리마인드에도 적용)
    UNUserNotificationCenter.current().delegate = self

    #if DEBUG
    if var dir = ProcessInfo.processInfo.environment["SEED_SCREENSHOT_DIR"] {
        // 실기기에서는 앱 폴더 안의 상대 경로로 준다 (예: Documents/seed — devicectl copy to 로 넣은 자리)
        if !dir.hasPrefix("/") { dir = (NSHomeDirectory() as NSString).appendingPathComponent(dir) }
        SettingsManager.shared.albumType = .exercise
        MealRecordStore.shared.clearAllData()
        SettingsManager.shared.albumType = .diet
        MealRecordStore.shared.generateScreenshotData(photoDirectory: dir)
    }
    #endif

    // 내 기록 iCloud 백업 · 기기 간 동기화 (위의 시드 데이터 생성이 끝난 뒤 시작).
    // 시작할 때 모든 기록을 한 번 비교하므로 첫 화면이 뜬 뒤로 미룬다. 그 사이 바뀐 기록도 시작하면서 함께 잡힌다.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { MealCloudSync.shared.start() }

    return true
  }

  func application(_ application: UIApplication,
                   didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
    Log.notification.info("원격 알림 등록 완료")
  }

  func application(_ application: UIApplication,
                   didFailToRegisterForRemoteNotificationsWithError error: Error) {
    Log.notification.error("원격 알림 등록 실패: \(error.localizedDescription)")
  }
}

// MARK: - 포그라운드에서도 푸시 배너 표시
extension AppDelegate: UNUserNotificationCenterDelegate {
  func userNotificationCenter(_ center: UNUserNotificationCenter,
                              willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
    return [.banner, .sound, .badge]
  }

  func userNotificationCenter(_ center: UNUserNotificationCenter,
                              didReceive response: UNNotificationResponse) async {
    let info = response.notification.request.content.userInfo

    if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
      // 친구 기록 알림(CloudKit 푸시)을 누르면 친구 화면으로
      if let notification = CKNotification(fromRemoteNotificationDictionary: info),
         notification.subscriptionID?.hasPrefix(FriendManager.friendMealSubscriptionPrefix) == true {
        await MainActor.run { NotificationManager.shared.requestedFriendsScreen = true }
        return
      }

      // 주간 리포트 알림을 누르면 리포트를 연다
      if info["kind"] as? String == NotificationManager.weeklyReportKind {
        await MainActor.run { NotificationManager.shared.requestedWeeklyReport = true }
        return
      }

      // 식사 전 알림을 누르면 그 끼니 카메라를 바로 연다
      if info["kind"] as? String == NotificationManager.mealReminderKind,
         let raw = info["mealType"] as? String, let mealType = MealType(rawValue: raw) {
        await MainActor.run { NotificationManager.shared.requestedCameraMeal = mealType }
        return
      }
    }

    // 식후 알림 본문이나 "식후 사진 찍기" 를 누르면 그 끼니 카메라를 연다 — 식전 사진이 있어 식후로 열린다.
    // 예전 버전이 걸어 둔 알림에는 kind 가 없어 카테고리로도 알아본다.
    let isAfterPhotoReminder = info["kind"] as? String == NotificationManager.afterPhotoReminderKind
      || response.notification.request.content.categoryIdentifier == NotificationManager.ateAllCategoryID
    if isAfterPhotoReminder,
       response.actionIdentifier == UNNotificationDefaultActionIdentifier
        || response.actionIdentifier == NotificationManager.afterPhotoActionID,
       let raw = info["mealType"] as? String, let mealType = MealType(rawValue: raw) {
      await MainActor.run { NotificationManager.shared.requestedCameraMeal = mealType }
      return
    }

    // 복용 약 알림의 "먹었어요" — 앱을 열지 않고 그 날에 남긴다 (두 번 눌러도 지워지지 않는다)
    if response.actionIdentifier == NotificationManager.medicationTakenActionID {
      guard let stampID = info["stampID"] as? String else { return }
      let day = (info["day"] as? String).flatMap(DayKey.date(from:)) ?? Date()
      await MainActor.run { HabitStore.shared.setStamp(id: stampID, on: true, date: day) }
      return
    }

    // 알림의 "다 먹음" 액션 처리 — 앱을 열지 않고 기록만 남긴다
    guard response.actionIdentifier == NotificationManager.ateAllActionID else { return }
    guard let raw = info["mealType"] as? String, let mealType = MealType(rawValue: raw) else { return }
    let date = (info["date"] as? TimeInterval).map { Date(timeIntervalSince1970: $0) } ?? Date()
    await MainActor.run {
      let store = MealRecordStore.shared
      // 알림이 온 뒤 언제 눌렀는지로는 식사가 끝난 시각을 알 수 없다 — 식사 시간을 재지 않는다
      store.inDietAlbum { store.recordAteAll(date: date, mealType: mealType, finishedAt: nil) }
    }
  }
}
