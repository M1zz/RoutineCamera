//
//  SettingsView.swift
//  RoutineCamera
//
//  설정 화면 — 두 단계 위계.
//  첫 화면: 요금제와 응원 → 기록(끼니 시간 · 알림 · 화면) → 사진(저장 · 날짜 도장 · 음식 분석)
//          → 계정 · 공유(iCloud 백업 · 식단 공유 · 잠금) → 지원 → 개발용.
//  줄마다 지금 값(켜짐 · 꺼짐 · 챙길 식사)이 오른쪽에 보이고, 세부 항목은 줄을 눌러 한 단계 안에서 고친다.
//  설명 글은 따로 줄을 차지하지 않고 바로 위 항목에 붙는다 (사이 구분선 없음).
//

import SwiftUI
import LeeoKit
import StoreKit
import RoutineCameraCore

struct SettingsView: View {
    @ObservedObject var notificationManager: NotificationManager
    @ObservedObject var goalManager: GoalManager
    @ObservedObject var mealStore: MealRecordStore
    @ObservedObject var settingsManager: SettingsManager
    @ObservedObject private var friendManager = FriendManager.shared
    @AppStorage("showsDayCheckIn") private var showsDayCheckIn = true // 홈 맨 위 '오늘 챙긴 것' 카드 (MomentsView 와 같은 값)
    @AppStorage(HabitStore.medicationEnabledKey) private var medicationEnabled = false // 복용 약 (기본 끔)
    @AppStorage("showsSnackLabel") private var showsSnackLabel = true // 순간 피드의 간식 기록에 "간식" 이름표 (MomentsView 와 같은 값)
    @ObservedObject private var subscription = SubscriptionManager.shared
    @ObservedObject private var locationProvider = MealLocationProvider.shared
    @Environment(\.dismiss) var dismiss
    @State private var showingPaywall = false
    @State private var paywallLead: ProFeature?
    @State private var showingManageSubscription = false
    @State private var isRestoring = false
    @State private var restoreMessage: String?

    @State private var showingSampleDataAlert = false
    @State private var showingClearDataAlert = false
    // 타이핑 중에는 로컬 값만 바꾸고 편집을 마칠 때 반영 (한 글자마다 iCloud에 올리지 않도록)
    @State private var nicknameDraft = ""
    @FocusState private var isNicknameFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                // 요금제 · 응원 · 선물을 한 칸에. 돈 이야기는 맨 위 여기에만 있다.
                planSection
                recordGroup
                photoGroup
                accountGroup
                supportSection
                #if DEBUG
                devSection
                #endif
            }
            .navigationTitle("설정")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("완료", systemImage: "checkmark") {
                        commitNickname()
                        dismiss()
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("완료", systemImage: "checkmark") {
                        commitNickname()
                        isNicknameFocused = false
                    }
                }
            }
            .onAppear { nicknameDraft = settingsManager.displayNickname }
            .onDisappear { commitNickname() }
        }
        // 시트 · 알림은 스택에 건다 — 안쪽 화면(알림 등)에 들어가 있어도 뜨게
        .proPaywall(isPresented: $showingPaywall, lead: paywallLead)
        .manageSubscriptionsSheet(isPresented: $showingManageSubscription)
        .alert("알림이 꺼져 있어요", isPresented: $friendManager.notificationsDenied) {
            Button("설정 열기") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            Button("닫기", role: .cancel) {}
        } message: {
            Text("설정 ▸ 세끼 ▸ 알림을 켜야 친구 소식을 받을 수 있어요.")
        }
    }

    // MARK: - 첫 화면의 묶음

    /// 기록: 언제 먹는지 · 무엇을 알릴지 · 어떻게 보일지
    @ViewBuilder private var recordGroup: some View {
        Section(header: Text("기록 설정", comment: "Settings group header: meal times, reminders and home screen layout")) {
            linkRow("끼니 시간", systemImage: "clock", value: caredMealsSummary) {
                caredMealsSection
                mealTimeSection
            }
            // 붙여 넣은 식단을 기억해 두고 끼니마다 알려 준다
            NavigationLink {
                DietGuideView()
            } label: {
                SettingsValueRow(title: "내 식단 가이드", systemImage: "list.clipboard", value: nil)
            }
            // 기본은 꺼져 있다 — 켠 사람만 홈에서 약을 챙긴다
            linkRow("복용 약", systemImage: "pills", value: onOff(medicationEnabled)) {
                MedicationSettingsSections()
            }
            linkRow("알림", systemImage: "bell",
                    value: onOff(notificationManager.notificationsEnabled && notificationManager.mealRemindersEnabled)) {
                notificationSection
            }
            linkRow("화면", systemImage: "rectangle.grid.1x2") {
                screenSection
                displaySection
                goalSection
            }
        }
    }

    /// 사진: 어디에 저장하고 무엇을 새기고 무엇을 알아볼지
    @ViewBuilder private var photoGroup: some View {
        Section(header: Text("사진"),
                footer: Text("사진 속 음식을 휴대폰 안에서 알아보고 기록에 이름표를 붙입니다. 사진은 밖으로 나가지 않아요.")) {
            linkRow("사진 저장", systemImage: "square.and.arrow.down") {
                photoSaveSection
            }
            linkRow("사진 날짜 도장", systemImage: "calendar", value: onOff(settingsManager.photoStampEnabled)) {
                photoStampSection
            }
            foodAnalysisRows
        }
    }

    /// 계정 · 공유: 내 기록이 어디에 보관되고 누구에게 보이는지
    @ViewBuilder private var accountGroup: some View {
        Section(header: Text("계정 · 공유")) {
            ICloudBackupRow()
            linkRow("내 식단 공유", systemImage: "person.2", value: onOff(settingsManager.shareMealsToCloud)) {
                accountSection
            }
            appLockToggle
        }
    }

    /// 안쪽 화면으로 들어가는 한 줄: 아이콘 · 이름 · (지금 값)
    private func linkRow<Content: View>(_ title: LocalizedStringKey, systemImage: String, value: Text? = nil,
                                        @ViewBuilder content: @escaping () -> Content) -> some View {
        NavigationLink {
            Form { content() }
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button("완료", systemImage: "checkmark") {
                            commitNickname()
                            isNicknameFocused = false
                        }
                    }
                }
        } label: {
            SettingsValueRow(title: title, systemImage: systemImage, value: value)
        }
    }

    private func onOff(_ isOn: Bool) -> Text {
        isOn ? Text("켜짐") : Text("꺼짐")
    }

    /// 챙기기로 한 끼니 이름 (아침 · 점심 · 저녁). 하나도 없으면 값 없이
    private var caredMealsSummary: Text? {
        let names = [MealType.breakfast, .lunch, .dinner]
            .filter { settingsManager.caredMeals.contains($0) }
            .map(\.displayName)
        guard !names.isEmpty else { return nil }
        return Text(names.joined(separator: String(localized: "·", comment: "Separator between meal names in a short list, e.g. 아침·점심")))
    }

    private func commitNickname() {
        settingsManager.commitNickname(nicknameDraft)
        nicknameDraft = settingsManager.displayNickname
    }

    // MARK: - 화면 & 기록 종류

    @ViewBuilder private var screenSection: some View {
        Section(header: Text("화면")) {
            Toggle("순간 피드", isOn: $settingsManager.useMomentsFeed)
            caption(settingsManager.useMomentsFeed
                    ? Text("빈 칸 없이 남긴 기록만 시간순으로 쌓이는 사진 일기 방식입니다.")
                    : Text("아침·점심·저녁 칸이 있는 기존 격자 방식입니다."))

            Toggle("운동 모드로 기록", isOn: Binding(
                get: { settingsManager.albumType == .exercise },
                set: { settingsManager.albumType = $0 ? .exercise : .diet }
            ))
            caption(settingsManager.albumType == .exercise
                    ? Text("운동 사진을 기록합니다. 식단과 운동은 별도로 저장돼요.")
                    : Text("식단 사진을 기록합니다. 켜면 운동 기록으로 전환돼요."))

            if settingsManager.albumType == .diet {
                Toggle("식후 사진 남기기", isOn: $settingsManager.useAfterPhoto)
                caption(settingsManager.useAfterPhoto
                        ? Text("식전·식후 두 장으로 기록합니다. 다 먹은 뒤 \"다 드셨어요?\" 알림을 받아요.")
                        : Text("식전 사진 한 장으로 기록이 끝납니다. 식후 촬영 안내와 알림을 받지 않아요."))
            }

            Toggle("헤더에 종류 전환 버튼", isOn: $settingsManager.showAlbumSwitcher)

        }
    }

    // 앱 잠금 — 내 기록을 누가 볼 수 있는지의 일이라 계정 · 공유 묶음에 둔다
    @ViewBuilder private var appLockToggle: some View {
        // 앱 잠금 — 프로가 아니면 켜려 할 때 페이월
        Toggle(isOn: Binding(
            get: { settingsManager.appLockEnabled && subscription.allows(.appLock) },
            set: { on in
                if on && !subscription.allows(.appLock) {
                    paywallLead = .appLock
                    showingPaywall = true
                } else {
                    settingsManager.appLockEnabled = on
                }
            }
        )) {
            Label("\(AppLockAuthenticator.biometryName) 잠금", systemImage: "lock.fill")
        }
    }

    // MARK: - 표시

    @ViewBuilder private var displaySection: some View {
        Section(header: Text("표시")) {
            if settingsManager.albumType == .diet {
                Toggle("간식 보이기", isOn: $settingsManager.writeSnack)
                // 오늘 챙긴 것 카드는 순간 피드에만 있다
                if settingsManager.useMomentsFeed {
                    Toggle("오늘 챙긴 것", isOn: $showsDayCheckIn)
                    caption("홈 맨 위에서 스탬프와 물 · 카페인을 바로 찍어요.")
                    Toggle("간식 이름표", isOn: $showsSnackLabel)
                    caption(showsSnackLabel
                            ? Text("끼니 사이에 남긴 기록에 \"간식\"이라고 표시해요.")
                            : Text("끼니 사이에 남긴 기록은 이름 없이 시각만 보여요."))
                }
                homeStickerToggle
                Toggle("열량 적어 두기", isOn: $settingsManager.recordCalories)
                caption("평소보다 열량이 높은 음식이나 간식을 먹었을 때 대략 적어 둬요. 적은 열량은 하루씩 더해 보여 주고, 목표는 세지 않아요.")
                calendarMetricsToggle
                if settingsManager.useAfterPhoto {
                    Toggle("식후 사진 알림 표시", isOn: $settingsManager.showRemainingPhotoCount)
                }
            }
            Toggle("사진에 메모와 응원 보기", isOn: $settingsManager.showMemoIcon)
        }
    }

    /// 홈 사진을 스티커로 — 플러스가 아니면 켜려 할 때 페이월
    @ViewBuilder private var homeStickerToggle: some View {
        Toggle("홈 사진을 스티커로 보기", isOn: Binding(
            get: { settingsManager.homeShowsSticker && subscription.allows(.cutout) },
            set: { on in
                if on && !subscription.allows(.cutout) {
                    paywallLead = .cutout
                    showingPaywall = true
                } else {
                    settingsManager.homeShowsSticker = on
                }
            }
        ))
        caption("홈에서 음식만 오려 흰 테두리를 두른 스티커로 보여요. 원본 사진은 그대로 남아요.")
    }

    /// 달력 칸에 몸무게 · 열량 — 프로가 아니면 켜려 할 때 페이월
    @ViewBuilder private var calendarMetricsToggle: some View {
        Toggle("달력에 몸무게 · 열량 보기", isOn: Binding(
            get: { settingsManager.calendarShowsMetrics && subscription.allows(.weightTrend) },
            set: { on in
                if on && !subscription.allows(.weightTrend) {
                    paywallLead = .weightTrend
                    showingPaywall = true
                } else {
                    settingsManager.calendarShowsMetrics = on
                }
            }
        ))
        caption("달력 칸마다 그날 적은 몸무게와 열량을 보여 줘서 한 달의 변화를 한눈에 봐요.")
    }

    // MARK: - 챙길 식사

    @ViewBuilder private var caredMealsSection: some View {
        Section(header: Text("챙길 식사"),
                footer: settingsManager.caredMeals.isEmpty
                    ? Text("선택한 식사가 없어 알림을 받지 않아요. 원할 때만 기록하세요.")
                    : Text("고른 식사만 리마인드 알림을 받아요.")) {
            MealCareSelector()
                .padding(.vertical, 4)
        }
    }

    // MARK: - 식사 시간

    /// 사진을 남길 때 어느 끼니로 넣을지 · 알림을 언제 보낼지 정하는 시각. 알림을 꺼도 늘 보인다.
    @ViewBuilder private var mealTimeSection: some View {
        Section(header: Text("끼니 시간"),
                footer: Text("사진을 남기면 이 시간에 맞춰 끼니를 골라요. 오후 4시가 첫 끼니라면 아침을 오후 4시로 두세요. 자정을 넘겨도 돼요. 알림도 이 시간에 맞춰 와요.")) {
            mealTimeRow("🌅 \(MealType.breakfast.displayName)", $notificationManager.breakfastTime)
            mealTimeRow("☀️ \(MealType.lunch.displayName)", $notificationManager.lunchTime)
            mealTimeRow("🌙 \(MealType.dinner.displayName)", $notificationManager.dinnerTime)
        }
    }

    // MARK: - 알림

    @ViewBuilder private var notificationSection: some View {
        Section(header: Text("알림")) {
            Toggle("식사 전 촬영 알림", isOn: Binding(
                get: { notificationManager.notificationsEnabled && notificationManager.mealRemindersEnabled },
                set: { newValue in
                    if newValue {
                        notificationManager.requestAuthorization { granted in
                            guard granted else { return }
                            notificationManager.mealRemindersEnabled = true
                            notificationManager.scheduleMealNotifications()
                        }
                    } else {
                        notificationManager.mealRemindersEnabled = false
                    }
                }
            ))

            if notificationManager.notificationsEnabled && notificationManager.mealRemindersEnabled {
                Picker("알림 시점", selection: $notificationManager.reminderLeadMinutes) {
                    ForEach(NotificationManager.leadMinuteOptions, id: \.self) { minutes in
                        (minutes == 0 ? Text("식사 시간 정각") : Text("\(minutes)분 전")).tag(minutes)
                    }
                }
                caption("이미 기록한 끼니는 알리지 않아요.")
            } else if !notificationManager.notificationsEnabled {
                caption("알림 권한이 꺼져 있어요. 설정 앱 → 세끼 → 알림에서 허용하면 켤 수 있어요.")
            }

            Toggle("기록 시간 배너 표시", isOn: $settingsManager.autoOpenCamera)

            friendPushRow

            friendMealPushRow
        }
    }

    /// 친구가 기록을 올리면 알림을 받을지. 켜면 친구마다 CloudKit 구독을 건다.
    @ViewBuilder private var friendMealPushRow: some View {
        Toggle("친구 기록 알림", isOn: $friendManager.notifyFriendMeals)
        if friendManager.notifyFriendMeals {
            switch friendManager.friendMealPushState {
            case .registering:
                HStack(spacing: 8) {
                    ProgressView().scaleEffect(0.7)
                    caption("친구마다 알림을 등록하는 중...")
                }
            case .failed(let reason):
                VStack(alignment: .leading, spacing: 6) {
                    caption(Text(reason))
                    Button("다시 등록") {
                        friendManager.syncFriendMealSubscriptions()
                    }
                    .font(.body)
                }
            case .ready, .unknown:
                caption("친구가 사진을 올리면 알려 드려요. 한 친구가 여러 끼를 한꺼번에 올려도 알림은 하나로 모아요.")
            }
        }
    }

    /// 친구 응원 푸시가 실제로 걸려 있는지 보여 주고, 안 걸렸으면 다시 시도하게 한다.
    ///
    /// 이 알림은 CloudKit 구독이 배달하는데, 등록이 실패해도 예전에는 아무 표시가 없어
    /// "왜 알림이 안 오지"를 확인할 방법이 없었다.
    @ViewBuilder private var friendPushRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("친구 응원 알림")
                Spacer()
                switch friendManager.pushSubscriptionState {
                case .ready:
                    Label("켜짐", systemImage: "checkmark.circle.fill")
                        .labelStyle(.titleAndIcon)
                        .font(.body)
                        .foregroundColor(.greens)
                case .registering:
                    ProgressView().scaleEffect(0.7)
                case .failed:
                    Label("꺼짐", systemImage: "exclamationmark.triangle.fill")
                        .labelStyle(.titleAndIcon)
                        .font(.body)
                        .foregroundColor(.gochujang)
                case .unknown:
                    Text("확인 중")
                        .font(.body)
                        .foregroundColor(.secondary)
                }
            }

            if case .failed(let reason) = friendManager.pushSubscriptionState {
                Text(reason)
                    .font(.body)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("다시 등록") {
                    friendManager.retryFeedbackSubscription()
                }
                .font(.body)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func mealTimeRow(_ label: String, _ time: Binding<Date>) -> some View {
        HStack {
            Text(label).lineLimit(1).minimumScaleFactor(0.7)
            Spacer()
            DatePicker("", selection: time, displayedComponents: .hourAndMinute)
                .labelsHidden()
                .fixedSize()
        }
    }

    // MARK: - 목표

    @ViewBuilder private var goalSection: some View {
        Section(header: Text("목표")) {
            Toggle("목표 활성화", isOn: $goalManager.goalEnabled)
            if goalManager.goalEnabled {
                HStack {
                    Text("목표: \(goalManager.goalDays)일")
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Spacer()
                    Stepper("", value: $goalManager.goalDays, in: 7...365, step: 1)
                        .labelsHidden()
                        .fixedSize()
                }
            }
        }
    }

    // MARK: - 사진 저장

    @ViewBuilder private var photoSaveSection: some View {
        Section(header: Text("사진 저장")) {
            Toggle("자동으로 사진앱에 저장", isOn: $settingsManager.autoSaveToPhotoLibrary)
            let albumName = settingsManager.albumType.photoAlbumName
            caption(settingsManager.autoSaveToPhotoLibrary
                    ? Text("촬영하면 사진앱 '\(albumName)' 앨범에 저장됩니다.")
                    : Text("앱 내부에만 저장합니다. 상세보기에서 개별 저장할 수 있어요."))

            Toggle("찍은 곳 함께 남기기", isOn: $settingsManager.recordPlace)
                .onChange(of: settingsManager.recordPlace) { _, isOn in
                    if isOn { locationProvider.requestAuthorizationIfNeeded() }
                }
            if settingsManager.recordPlace && locationProvider.isDenied {
                Text("위치 권한이 꺼져 있어 찍은 곳을 남기지 못해요.")
                    .font(.body)
                    .foregroundColor(.gochujang)
                    .fixedSize(horizontal: false, vertical: true)
                Button("설정 앱에서 위치 허용하기") {
                    MealLocationProvider.openAppSettings()
                }
            } else {
                Text("카메라로 찍을 때 어디서 먹었는지 기록해요. 사진앱에 저장한 사진에도 위치가 들어가고, 친구에게는 보이지 않아요.")
                    .font(.body)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - 사진 날짜 도장

    // 사진 왼쪽 아래에 새기는 날짜 · 시간. 기본값(켬 · 기본 글꼴 · 시간 포함)은 예전과 같은 모양이라
    // 아무것도 안 건드린 사용자의 사진은 그대로다. 바꾼 설정은 새로 찍는 사진부터 적용된다.
    @ViewBuilder private var photoStampSection: some View {
        Section(header: Text("사진 날짜 도장")) {
            Toggle("사진에 날짜 새기기", isOn: $settingsManager.photoStampEnabled)
            if settingsManager.photoStampEnabled {
                Toggle("시간도 함께 새기기", isOn: $settingsManager.photoStampShowsTime)
                Picker("글꼴", selection: $settingsManager.photoStampFont) {
                    ForEach(MealStampFont.choices) { font in
                        Text(font.displayName).font(font.font(size: 17)).tag(font)
                    }
                }
                MealStampPreview(style: MealStampStyle(isEnabled: settingsManager.photoStampEnabled,
                                                       font: settingsManager.photoStampFont,
                                                       showsTime: settingsManager.photoStampShowsTime))
                    .frame(height: 140)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
            }
            Text("새로 찍는 사진부터 적용돼요. 이미 찍은 사진은 상세 화면의 '날짜·시간 바꾸기'에서 다시 새길 수 있어요.")
                .font(.body)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 계정 · 공유

    @ViewBuilder private var accountSection: some View {
        Section(header: Text("계정 · 공유")) {
            Toggle("내 식단 공유", isOn: $settingsManager.shareMealsToCloud)
            caption("켜면 내 식단이 iCloud에 업로드되어 친구가 볼 수 있습니다.")

            HStack {
                Text("친구에게 보이는 이름")
                Spacer()
                TextField("이름 입력", text: $nicknameDraft)
                    .multilineTextAlignment(.trailing)
                    .foregroundColor(.secondary)
                    .focused($isNicknameFocused)
                    .submitLabel(.done)
                    .onSubmit { commitNickname() }
            }

            NavigationLink {
                MealBackfillView()
            } label: {
                Label("예전 기록 공유", systemImage: "icloud.and.arrow.up")
            }
            caption("폰에만 있는 지난 기록을 iCloud에 올려 친구도 볼 수 있게 합니다.")
        }
    }

    // MARK: - 요금제와 응원

    /// 요금제 → 개발자 응원하기 → 선물하기 → 구매 복원. 돈 이야기는 이 한 칸에 모여 있다.
    @ViewBuilder private var planSection: some View {
        Section {
            planRows
            // 개발자 응원하기 — 팁 상품이 App Store 에서 와야 줄이 선다. 응원한 사람에게는 지금 단계가 줄 안에 보인다.
            if let tipJar = subscription.tipJar {
                LeeoTipJarLink<RoutineCameraSpec>(tipJar: tipJar)
            }
            // 선물하기 — 누르면 선물 화면으로 들어간다
            if let gift = subscription.gift {
                GiftRow(gift: gift, last: subscription.gifts.last ?? gift, gifts: subscription.gifts)
            }
            restoreButton
        } header: {
            Text(LeeoTipText.planSection)
        } footer: {
            if !subscription.isPro {
                Text("기록, 위젯, 친구와 공유, 그룹 참여는 계속 무료예요.")
            }
        }
    }

    @ViewBuilder private var planRows: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                if let tier = subscription.tier {
                    Text("세끼 \(tier.name) 사용 중", comment: "Settings: current paid tier (tier name)")
                        .font(.headline)
                    caption(Text(subscription.isTopTier
                                 ? String(localized: "모든 기능을 쓸 수 있어요.")
                                 : String(localized: "프로로 올리면 식사 지도, 주간 리포트, 내보내기까지 써요.")))
                } else if subscription.hasGroupPro {
                    Text("그룹 덕분에 프로를 쓰고 있어요")
                        .font(.headline)
                    caption("그룹에 있는 동안 모든 기능을 쓸 수 있어요.")
                } else {
                    // 이름은 바로 아래 단추가 말한다 — 여기는 무엇을 얻는지만
                    caption("그룹 여러 개, 자세한 통계, Face ID 잠금, 식사 지도, 내보내기")
                }
            }
        } icon: {
            Image(systemName: "crown.fill").foregroundColor(.gochujang)
        }

        // 다음 칸이 있으면 꽉 찬 단추로 — 설정에서 가장 먼저 눈에 들어오는 길
        if !subscription.isTopTier {
            Button {
                paywallLead = nil
                showingPaywall = true
            } label: {
                Text(subscription.tier == nil
                     ? String(localized: "플러스 · 프로 보기", comment: "Settings: filled button opening the paywall (free user)")
                     : String(localized: "프로로 올리기"))
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .listRowSeparator(.hidden)
        }
        if subscription.tier != nil {
            Button("구독 관리") { showingManageSubscription = true }
        }
    }

    /// 구매 복원 — 다른 기기에서 샀거나 다시 설치했을 때 (심사 필수). 칸 끝에 둔다.
    @ViewBuilder private var restoreButton: some View {
        Button {
            Task {
                isRestoring = true
                let restored = await subscription.restore()
                isRestoring = false
                restoreMessage = restored
                    ? String(localized: "구매를 되찾았어요.", comment: "Settings: restore purchases succeeded")
                    : String(localized: "되찾을 구매가 없어요. 산 Apple 계정으로 로그인했는지 확인해 주세요.", comment: "Settings: restore purchases found nothing")
            }
        } label: {
            HStack {
                Label("구매 복원", systemImage: "arrow.clockwise")
                if isRestoring {
                    Spacer()
                    ProgressView()
                }
            }
        }
        .disabled(isRestoring)
        if let restoreMessage {
            caption(Text(restoreMessage))
        }
    }

    // MARK: - 음식 분석 (기기 안에서 무료)

    /// 토글 하나뿐이라 안쪽 화면 없이 첫 화면 사진 묶음에 바로 둔다 (설명은 묶음 아래 글로)
    @ViewBuilder private var foodAnalysisRows: some View {
        Toggle(isOn: $settingsManager.autoFoodAnalysis) {
            Label("찍으면 음식 자동 분석", systemImage: "sparkles")
        }
    }

    // MARK: - 지원

    @ViewBuilder private var supportSection: some View {
        Section(header: Text("지원")) {
            LeeoSupportSection<RoutineCameraSpec>()
            LeeoShareAppLink<RoutineCameraSpec>()
            NavigationLink(LeeoRoadmapText.entry) { RoadmapScreen() }
        }
    }

    // MARK: - 개발용

    #if DEBUG
    @ViewBuilder private var devSection: some View {
        Section(header: Text("개발용")) {
            Button("샘플 데이터 생성") { showingSampleDataAlert = true }
                .alert("샘플 데이터 생성", isPresented: $showingSampleDataAlert) {
                    Button("취소", role: .cancel) { }
                    Button("생성") {
                        mealStore.generateSampleData()
                        dismiss()
                    }
                } message: {
                    Text("과거 30일간의 샘플 기록을 생성합니다.")
                }

            Button("모든 데이터 삭제", role: .destructive) { showingClearDataAlert = true }
                .alert("모든 데이터 삭제", isPresented: $showingClearDataAlert) {
                    Button("취소", role: .cancel) { }
                    Button("삭제", role: .destructive) {
                        mealStore.clearAllData()
                        dismiss()
                    }
                } message: {
                    Text("모든 기록이 삭제됩니다. 되돌릴 수 없습니다.")
                }
        }
    }
    #endif

    // MARK: - 공용

    private func caption(_ key: LocalizedStringKey) -> some View {
        caption(Text(key))
    }

    private func caption(_ text: Text) -> some View {
        text
            .font(.body)
            .foregroundColor(.secondary)
            .fixedSize(horizontal: false, vertical: true)   // 길어도 줄여 자르지 않고 다 보이게
            .listRowSeparator(.hidden, edges: .top)         // 바로 위 항목의 설명 — 사이에 선을 긋지 않는다
    }
}

// MARK: - 선물하기

/// 설정의 선물하기 한 줄. 누르면 선물 화면(`SettingsGiftView`)으로 들어간다.
/// ⚠️ 선물 엔진은 따로 관찰한다 — 상품은 앱이 뜬 뒤에 오는데 그 변화가 `SubscriptionManager` 로 전해지지 않는다.
///    첫 선물과 마지막 선물을 지켜본다. 상품은 적힌 순서대로 불러오므로 마지막이 오면 다 온 것이다.
private struct GiftRow: View {
    @ObservedObject var gift: LeeoGiftStore
    @ObservedObject var last: LeeoGiftStore
    let gifts: [LeeoGiftStore]

    var body: some View {
        if SettingsGiftView.hasContent(gifts) {
            NavigationLink {
                SettingsGiftView(gift: gift, gifts: gifts)
            } label: {
                Label(String(localized: "선물하기", comment: "Settings: gift entry opening the gift page"), systemImage: "gift.fill")
            }
        }
    }
}

/// 설정 ▸ 선물하기. 들어가면 등급 · 기간(평생 프로, 플러스 · 프로 1개월 · 1년)을 고르고 바로 선물하는 화면이다
/// (LeeoKit `LeeoGiftPickerView`, 클립키보드와 같은 한 번 들어가기).
///
/// ⚠️ 상품이 App Store 에서 와야 보내기가 선다(`isAvailable`). 단, 이미 결제했거나 주고받은 선물이 있는 사람에게는
///    늘 보인다(코드를 다시 보거나 문의까지 갈 길이 있어야 한다).
/// ⚠️ 화면 문구는 LeeoKit 카탈로그(`LeeoGiftText`)에 24개 언어로 이미 있다.
private struct SettingsGiftView: View {
    @ObservedObject var gift: LeeoGiftStore
    let gifts: [LeeoGiftStore]
    @State private var showSupport = false

    /// 보낼 수 있는 선물 — 선물 판매가 열렸거나 보낸 · 보내는 중인 선물이 있는 것.
    /// 싼 것부터: 플러스 1개월 · 1년, 프로 1개월 · 1년 · 평생. 처음 골라 둔 줄은 맨 끝(프로 평생)이다.
    private static func senders(_ gifts: [LeeoGiftStore]) -> [LeeoGiftStore] {
        let terms: [LeeoGiftTerm] = [.month, .year, .lifetime]
        func rank(_ gift: LeeoGiftStore) -> Int {
            (gift.config.tierName == "Plus" ? 0 : 10) + (terms.firstIndex(of: gift.config.term) ?? 0)
        }
        return gifts
            .filter { $0.isAvailable || $0.pendingCount > 0 || !$0.sentGifts.isEmpty }
            .sorted { rank($0) < rank($1) }
    }
    /// 받은 선물 — 받는 사람은 보낸 링크를 누르면 끝이라 따로 받는 칸이 없다.
    /// 예전 방식(선물 코드)으로 이미 받은 사람에게만 그 기록을 보여 준다.
    private static func showsRedeem(_ gift: LeeoGiftStore) -> Bool { gift.redeemed != nil }

    /// 설정에 선물하기 줄을 세울지
    static func hasContent(_ gifts: [LeeoGiftStore]) -> Bool {
        !senders(gifts).isEmpty || gifts.first.map(showsRedeem) == true
    }

    var body: some View {
        Group {
            // 선물이 안 되면 결제 번호·코드를 붙여 문의하게 한다 — 막힌 사람을 놓치지 않게.
            let senders = Self.senders(gifts)
            if senders.isEmpty {
                LeeoGiftRedeemView<RoutineCameraSpec>(gift: gift, onContactSupport: { showSupport = true })
            } else {
                LeeoGiftPickerView<RoutineCameraSpec>(gifts: senders, showsRedeemLink: Self.showsRedeem(gift),
                                                      onContactSupport: { showSupport = true })
            }
        }
        .sheet(isPresented: $showSupport) {
            NavigationStack {
                LeeoFeedbackView<RoutineCameraSpec>(initialType: .bug, extraInfo: gifts.flatMap(\.supportLines),
                                                    initialCategory: .purchase)
            }
        }
    }
}

// MARK: - iCloud 백업

/// 첫 화면의 한 줄: 아이콘 · 이름 · 오른쪽에 지금 값
private struct SettingsValueRow: View {
    let title: LocalizedStringKey
    let systemImage: String
    let value: Text?

    var body: some View {
        LabeledContent {
            if let value {
                value.lineLimit(1)
            }
        } label: {
            Label(title, systemImage: systemImage)
        }
    }
}

/// 첫 화면의 iCloud 백업 줄 — 켜짐 · 꺼짐이 보이고, 누르면 백업 화면
private struct ICloudBackupRow: View {
    @ObservedObject private var sync = MealCloudSync.shared

    var body: some View {
        NavigationLink {
            Form { ICloudBackupSection() }
                .navigationTitle("iCloud 백업")
                .navigationBarTitleDisplayMode(.inline)
        } label: {
            SettingsValueRow(title: "iCloud 백업", systemImage: "icloud",
                             value: sync.isEnabled ? Text("켜짐") : Text("꺼짐"))
        }
    }
}

private struct ICloudBackupSection: View {
    @ObservedObject private var sync = MealCloudSync.shared

    var body: some View {
        Section {
            Toggle("기록과 사진을 iCloud에 보관", isOn: $sync.isEnabled)
            Text("앱을 지우거나 기기를 바꿔도 같은 iCloud 계정이면 기록이 돌아와요. iCloud 저장 공간을 사용하며, 친구에게는 보이지 않아요.")
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .listRowSeparator(.hidden, edges: .top)
            if let statusText {
                statusText
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var statusText: Text? {
        switch sync.status {
        case .off: return nil
        case .notSignedIn: return Text("iCloud에 로그인하면 백업이 시작돼요.")
        case .uploading(let count): return Text("백업할 기록 \(count)개")
        case .upToDate: return Text("모든 기록이 백업되었어요.")
        case .storageFull: return Text("iCloud 저장 공간이 부족해요. 공간을 확보하면 이어서 백업해요.")
        case .failed: return Text("지금은 백업하지 못했어요. 앱을 다시 열면 이어서 시도해요.")
        }
    }
}
