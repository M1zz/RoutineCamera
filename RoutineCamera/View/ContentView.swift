//
//  ContentView.swift
//  RoutineCamera
//
//  Created by hyunho lee on 11/11/25.
//

import SwiftUI
import AVFoundation
import Photos
import LeeoKit
import RoutineCameraCore

struct ContentView: View {
    @StateObject private var mealStore = MealRecordStore.shared
    @StateObject private var notificationManager = NotificationManager.shared
    @StateObject private var goalManager = GoalManager.shared
    @StateObject private var settingsManager = SettingsManager.shared
    @Environment(\.foldLayout) private var fold
    @AppStorage("showsMealRhythm") private var showsRhythm = false // 끼니 피드 위 7일 리듬 카드
    @AppStorage("feedShowsPhotoGrid") private var showsPhotoGrid = false // 끼니 피드를 사진 격자로 보기
    @Bindable private var mac = MacCommandCenter.shared   // Mac: 사이드바에서 고른 화면 · 메뉴 막대 명령
    @State private var macSelection: MacSection? = MacCommandCenter.shared.section   // 사이드바에서 고른 줄 (mac.section 과 같이 움직인다)
    @State private var showingPaywallForTest = false   // DEBUG 훅 · App Store 세일 링크
    @State private var showingSettings = false
    @State private var showingFriends = false
    @State private var showingStatistics = false
    @State private var showingHabitCalendar = false
    @State private var showingDietGuide = false   // 내 식단 가이드
    @State private var showingSearch = false      // 지난 기록 찾기
    /// 시트로 연 프로 기능 화면 (주간 리포트 알림 등)
    @State private var openedProTool: ProFeature?
    @State private var openedInvite: ClipInvite? // 초대 링크나 앱 클립이 넘긴 초대
    @State private var showingCaredMealsPrompt = false // 첫 실행: 챙길 식사 물어보기
    @AppStorage("hasSeenOnboarding") private var hasSeenOnboarding = false // 첫 실행 안내를 봤는가 (기존 사용자는 본 것으로)
    @State private var showingOnboarding = false
    @State private var promptsAfterCamera = false // 안내에서 바로 찍으러 갔으면 카메라를 닫은 뒤 알림 · 챙길 식사를 묻는다
    @State private var didStartFirstRunPrompts = false // 알림 · 챙길 식사 묻기는 한 번 열 때 한 번만
    @State private var showingUpgradeNudge = false // 일곱 끼째에 한 번: 자세한 통계로 돌아보기 (→ MealRecordStore.upgradeNudge)
    @State private var autoOpenMealType: MealType? = nil // 자동으로 열 식사 타입
    @State private var openedMealRecord: MealRecord? = nil // Siri · Spotlight 에서 누른 식사 기록
    @State private var autoOpenPhotoType: MealPhotoView.PhotoType = .before // 자동으로 열 사진 타입

    // 오늘 날짜와 날짜 리스트 초기화
    @State private var todayDate: Date = Calendar.current.startOfDay(for: Date())
    @State private var dateList: [Date] = []
    @State private var loadedPastDays = 30 // 로드된 과거 일수
    @State private var isLoadingPast = false // 과거 날짜 로딩 중인지
    @State private var scrollToTodayTrigger = false // 오늘 날짜로 스크롤 트리거
    @State private var currentVisibleDate: Date = Calendar.current.startOfDay(for: Date()) // 현재 보이는 날짜

    // 보이스오버 커스텀 로터용 네임스페이스
    @Namespace private var rotorNamespace

    // 날짜 라벨 (로터 항목 낭독용, 지역 맞춤 표기)
    private func rotorDateLabel(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("MMMMdEEEE")
        return formatter.string(from: date)
    }

    // 거른 날 목록 (과거 + 필수 끼니 미기록) — "거른 날" 로터에 사용
    private var missedDates: [Date] {
        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: Date())
        let startDay = calendar.startOfDay(for: mealStore.startDate)
        let isExerciseMode = SettingsManager.shared.albumType == .exercise
        return dateList.filter { date in
            guard date < startOfToday, date >= startDay else { return false }
            let meals = mealStore.getMeals(for: date)
            if isExerciseMode {
                // 운동은 어느 시간대에 했든 그날 기록이 하나라도 있으면 거른 날이 아니다
                return !meals.values.contains { $0.isComplete }
            } else {
                return MealType.allCases.contains { !$0.isSnack && meals[$0] == nil }
            }
        }
    }

    private func initializeDateList() {
        let calendar = Calendar.current
        todayDate = calendar.startOfDay(for: Date())

        // 항상 최소 7일의 과거 날짜 표시 (과거 기록 가능하도록)
        loadedPastDays = 7
        dateList = ((-loadedPastDays)...0).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: todayDate)
        }.reversed() // 최신순 정렬 (오늘 -> 과거)
    }

    private func loadMorePastDates() {
        guard !isLoadingPast else { return }

        isLoadingPast = true

        let calendar = Calendar.current
        // 30일씩 추가로 로드
        let newPastDays = loadedPastDays + 30
        let additionalDates = ((-newPastDays)...(-loadedPastDays-1)).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: todayDate)
        }.reversed() // 최신순 정렬
        dateList = dateList + additionalDates // 배열 끝에 추가 (과거 방향)
        loadedPastDays = newPastDays

        // 로딩 완료 후 플래그 해제
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            isLoadingPast = false
        }
    }

    // 식사 시간이 지났는데 아직 기록하지 않은 가장 최근 끼니 (기록 유도 배너용, 식단 모드 전용)
    // 카메라를 강제로 열지 않고, 배너를 탭했을 때만 연다
    private var pendingMealType: MealType? {
        guard settingsManager.autoOpenCamera, settingsManager.albumType == .diet else { return nil }

        let calendar = Calendar.current
        let now = Date()
        let currentMinutes = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        let todayMeals = mealStore.getMeals(for: calendar.startOfDay(for: now))

        func minutes(of time: Date) -> Int {
            calendar.component(.hour, from: time) * 60 + calendar.component(.minute, from: time)
        }

        if currentMinutes >= minutes(of: notificationManager.dinnerTime), todayMeals[.dinner] == nil {
            return .dinner
        }
        if currentMinutes >= minutes(of: notificationManager.lunchTime), todayMeals[.lunch] == nil {
            return .lunch
        }
        if currentMinutes >= minutes(of: notificationManager.breakfastTime), todayMeals[.breakfast] == nil {
            return .breakfast
        }
        return nil
    }

    /// 통계 · 친구 · 달력 · 설정을 연다. 아이폰은 시트(친구는 밀어 넣기), Mac 은 사이드바의 그 화면(설정은 시트).
    private enum Screen { case friends, stats, calendar, settings }
    private func show(_ screen: Screen) {
        if Platform.isMac {
            switch screen {
            case .friends: mac.section = .friends
            case .stats: mac.section = .stats
            case .calendar: mac.section = .calendar
            case .settings: mac.showingSettings = true
            }
            return
        }
        switch screen {
        case .friends: showingFriends = true
        case .stats: showingStatistics = true
        case .calendar: showingHabitCalendar = true
        case .settings: showingSettings = true
        }
    }

    /// 설정이 열려 있는가 (닫힐 때 날짜 목록을 새로 만든다)
    private var settingsOpen: Bool { Platform.isMac ? mac.showingSettings : showingSettings }

    // 운동 앨범은 보기 설정과 상관없이 3열 사진 격자로 보여준다
    private var showsExerciseGrid: Bool {
        settingsManager.albumType == .exercise
    }

    // 끼니 피드 — 목표 진행률 바 없이 피드부터 보인다
    private var showsMomentsFeed: Bool {
        !showsExerciseGrid && settingsManager.useMomentsFeed
    }

    // 네이티브 내비게이션 바 타이틀
    private var navTitle: String {
        if showsExerciseGrid { return AlbumType.exercise.displayName }
        if Platform.isMac, mac.section == .photos { return String(localized: "사진", comment: "Mac sidebar: meal photos as a grid") }
        if showsMomentsFeed { return AlbumType.diet.displayName }
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("MMMdE")
        return f.string(from: currentVisibleDate)
    }

    // 내비게이션 바 트레일링: 모드 전환 + 통계/친구/설정 메뉴
    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if settingsManager.showAlbumSwitcher {
                Button {
                    withAnimation {
                        settingsManager.albumType = settingsManager.albumType == .diet ? .exercise : .diet
                    }
                } label: {
                    Label(settingsManager.albumType.displayName, systemImage: settingsManager.albumType.symbolName)
                }
            }
            // 끼니 피드를 목록 ↔ 사진 격자로 바꿔 본다 (Mac 은 사이드바의 식단 · 사진)
            if showsMomentsFeed, !Platform.isMac {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { showsPhotoGrid.toggle() }
                } label: {
                    Image(systemName: showsPhotoGrid ? "list.bullet" : "square.grid.2x2")
                }
                .accessibilityLabel(showsPhotoGrid
                                    ? Text("목록으로 보기", comment: "Toolbar button: show the meal feed as a list")
                                    : Text("사진 격자로 보기", comment: "Toolbar button: show the meal feed as a photo grid"))
            }
            // 스탬프 · 물 · 카페인 · 먹은 양을 달력으로 돌아본다 (식단만)
            if settingsManager.albumType == .diet, !Platform.isMac {
                Button { show(.calendar) } label: {
                    Image(systemName: "calendar")
                }
                .accessibilityLabel(Text("달력", comment: "Title: habit calendar"))
            }
            // 친구는 메뉴에 숨기지 않는다 — 받은 요청이 있으면 점으로 알린다
            if !Platform.isMac {
                FriendsToolbarButton { show(.friends) }
            }
            // Mac 은 통계 · 설정이 사이드바와 메뉴 막대에 있어, 남는 것은 리듬 카드 하나다
            if Platform.isMac {
                Button { showingSearch = true } label: { searchLabel }
                    .keyboardShortcut("f")
                if showsMomentsFeed {
                    Toggle(isOn: $showsRhythm.animation(.easeInOut(duration: 0.25))) {
                        Label("최근 7일 식사 리듬", systemImage: "circle.grid.3x3")
                    }
                    .help(Text("최근 7일 식사 리듬"))
                }
            } else {
            Menu {
                Button { showingSearch = true } label: { searchLabel }
                // 끼니 피드의 7일 리듬 카드 — 기본은 숨김, 고르면 꺼낸다
                if showsMomentsFeed {
                    Toggle(isOn: $showsRhythm.animation(.easeInOut(duration: 0.25))) {
                        Label("최근 7일 식사 리듬", systemImage: "circle.grid.3x3")
                    }
                }
                // 아이폰 듀오를 펴면 통계는 결과 쪽 판에 늘 서 있다
                if !fold.isUnfolded {
                    Button { show(.stats) } label: { Label("통계", systemImage: "chart.bar.fill") }
                }
                if settingsManager.albumType == .diet {
                    Button { showingDietGuide = true } label: {
                        Label { Text("내 식단 가이드") } icon: { Image(systemName: "list.clipboard") }
                    }
                }
                Button { show(.settings) } label: { Label("설정", systemImage: "gearshape.fill") }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .accessibilityLabel("더 보기")
            }
        }
    }

    private var searchLabel: some View {
        Label { Text("기록 찾기", comment: "Title: search past meal records") } icon: { Image(systemName: "magnifyingglass") }
    }

    // 목표 진행률 바 (켠 경우에만, 네이티브 바 아래 얇게)
    @ViewBuilder
    private var goalProgressBar: some View {
        if goalManager.goalEnabled, !showsMomentsFeed {
            let recordedDays = mealStore.getTotalRecordedDays()
            let progress = goalManager.getProgress(currentStreak: recordedDays)
            let achieved = goalManager.isGoalAchieved(currentStreak: recordedDays)
            HStack(spacing: 10) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color(.systemGray5)).frame(height: 6)
                        Capsule().fill(achieved ? Color.greens : Color.accentColor)
                            .frame(width: geo.size.width * CGFloat(progress), height: 6)
                            // 슬로 모션: 목표에 닿는 마지막 한 칸만 느리게 찬다
                            .animation(achieved ? .leeoSlowFinish : nil, value: progress)
                    }
                }
                .frame(height: 6)
                Text("\(recordedDays)/\(goalManager.goalDays)일")
                    .scaledFont(size: 17, weight: .medium)
                    .leeoRolling(recordedDays)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(.bar)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("목표 진행률")
            .accessibilityValue("\(goalManager.goalDays)일 목표 중 \(recordedDays)일 기록")
        }
    }

    var body: some View {
        if Platform.isMac { macRoot } else { phoneRoot }
    }

    // MARK: - Mac: 사이드바 + 고른 화면

    private var macSections: [MacSection] {
        // 운동 앨범은 늘 사진 격자라 '사진' 이 따로 없다
        MacSection.allCases.filter { showsExerciseGrid ? $0 != .photos && $0 != .calendar : true }
    }

    private var macRoot: some View {
        NavigationSplitView {
            List(selection: $macSelection) {
                ForEach(macSections) { section in
                    if section == .meals {
                        Label(settingsManager.albumType.displayName, systemImage: settingsManager.albumType.symbolName)
                    } else {
                        Label(section.title, systemImage: section.symbol)
                    }
                }
            }
            .listStyle(.sidebar)
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .navigationSplitViewColumnWidth(min: 170, ideal: 200, max: 260)
        } detail: {
            switch mac.section {
            case .meals, .photos: mealScreen
            case .calendar: NavigationStack { HabitCalendarView(mealStore: mealStore) }
            case .stats: StatisticsView(mealStore: mealStore, showsDone: false)
            case .friends: NavigationStack { FriendsView() }
            }
        }
        .frame(minWidth: 760, minHeight: 520)
        // Mac 은 모양을 따로 정하지 않은 버튼에 테두리 상자를 두른다. 이 앱의 버튼은 제 모양(카드 · 칩)을 그리므로 상자를 벗긴다
        .buttonStyle(.borderless)
        .onChange(of: macSelection) { _, picked in
            if let picked, picked != mac.section { mac.section = picked }
        }
        #if DEBUG
        // 검증용 훅은 식단 화면에 산다 — Mac 의 첫 화면은 통계라, 훅이 걸려 있으면 그 화면으로 먼저 간다
        .onAppear {
            let env = ProcessInfo.processInfo.environment
            switch env["OPEN_SCREEN_FOR_TEST"] {
            case "settings": mac.showingSettings = true
            case "friends": mac.section = .friends
            case "calendar": mac.section = .calendar
            case "grid": mac.section = .photos
            case "feed": mac.section = .meals
            default: break
            }
            if env["OPEN_CAMERA_SHEET_FOR_TEST"] == "1" || env["OPEN_FIRST_DETAIL_FOR_TEST"] == "1" { mac.section = .meals }
        }
        #endif
        // 사이드바의 식단 · 사진이 곧 목록 ↔ 격자다
        .onChange(of: mac.section, initial: true) { _, section in
            if macSelection != section { macSelection = section }
            if section == .meals { showsPhotoGrid = false }
            if section == .photos { showsPhotoGrid = true }
        }
        .onChange(of: settingsManager.albumType) { _, _ in
            if !macSections.contains(mac.section) { mac.section = .meals }
        }
        // 알림을 눌러 들어온 기록 · 리포트는 식단 화면이 받는다
        .onReceive(notificationManager.$requestedCameraMeal) { if $0 != nil { mac.section = .meals } }
        .onReceive(notificationManager.$requestedWeeklyReport) { if $0 { mac.section = .meals } }
        .onChange(of: MealRouter.shared.recordID) { _, id in if id != nil { mac.section = .meals } }
        .sheet(isPresented: $mac.showingSettings) {
            SettingsView(notificationManager: notificationManager, goalManager: goalManager, mealStore: mealStore, settingsManager: settingsManager)
                .macSheet(width: 600, height: 680)
        }
    }

    // MARK: - 아이폰

    @ViewBuilder
    private var phoneRoot: some View {
        // 아이폰 듀오를 펴면 고르는 쪽(가로면 왼쪽, 세로면 아래)에 끼니 기록, 결과 쪽(오른쪽, 위)에 통계.
        // 접혀 있거나 보통 아이폰이면 기록 화면만 — 지금 화면 그대로.
        FoldSplitView {
            mealScreen
        } result: {
            StatisticsView(mealStore: mealStore, showsDone: false)
                .environment(\.foldLayout, .single)
        }
    }

    private var mealScreen: some View {
        NavigationStack {
        ScrollViewReader { proxy in
            ZStack {
                // 배경색 (safe area까지 확장)
                Color(uiColor: .systemBackground)
                    .ignoresSafeArea()

                // 메인 콘텐츠 (상단은 네이티브 내비게이션 바)
                VStack(spacing: 0) {
                    // 기록 유도 배너: 식사 시간이 지났는데 미기록이면 표시 (격자 모드에서만)
                    if !settingsManager.useMomentsFeed, !showsExerciseGrid, let pending = pendingMealType {
                        RecordNowBanner(mealType: pending) {
                            autoOpenPhotoType = .before
                            autoOpenMealType = pending
                        }
                    }
                    // 고마운 순간의 응원 부탁 — 프로 사용자에게만, 기록이 쌓인 숫자를 보여 줄 때 드물게
                    TipAskBanner(mealStore: mealStore)
                    // 쓰는 요령: 찍은 곳 함께 남기기를 어쩌다 한 번 알려 준다
                    PlaceTipBanner(mealStore: mealStore)
                    // 내 식단 가이드: 지금 끼니에 챙길 것 (가이드를 넣은 사람만)
                    DietGuideCard { showingDietGuide = true }

                    if showsExerciseGrid {
                        // 운동: 인스타그램 피드처럼 날짜+사진 3열 격자
                        ExerciseGridView(mealStore: mealStore)
                    } else if settingsManager.useMomentsFeed {
                        // 순간 컬렉션 피드 (슬롯 없는 사진 일기)
                        MomentsView(mealStore: mealStore, openCalendar: { show(.calendar) })
                    } else {
                    ScrollView {
                        LazyVStack(spacing: 0, pinnedViews: []) {
                            ForEach(dateList, id: \.self) { date in
                                DailySectionView(
                                    date: date,
                                    mealStore: mealStore
                                )
                                .id(date)
                                .accessibilityRotorEntry(id: date, in: rotorNamespace)
                                .background(
                                    GeometryReader { geometry in
                                        Color.clear.preference(
                                            key: DatePositionPreferenceKey.self,
                                            value: [date: geometry.frame(in: .named("scroll")).minY]
                                        )
                                    }
                                )
                                .onAppear {
                                    // 마지막 날짜(가장 과거)가 보이면 더 과거 날짜 로드
                                    if date == dateList.last && loadedPastDays > 0 {
                                        loadMorePastDates()
                                    }
                                }
                            }
                        }
                        .onPreferenceChange(DatePositionPreferenceKey.self) { positions in
                            // 최상단에 가장 가까운 날짜 찾기 (Y 값이 0에 가까운 것)
                            if let topDate = positions.min(by: { abs($0.value) < abs($1.value) })?.key {
                                if currentVisibleDate != topDate {
                                    currentVisibleDate = topDate
                                }
                            }
                        }
                    }
                    .coordinateSpace(name: "scroll")
                    // 보이스오버 커스텀 로터: 긴 스크롤에서 바로 점프
                    .modifier(MealListRotors(
                        todayDate: todayDate,
                        missedDates: missedDates,
                        namespace: rotorNamespace,
                        dateLabel: rotorDateLabel
                    ))
                    .onChange(of: scrollToTodayTrigger) { _, _ in
                        // 설정 창에서 돌아올 때 오늘 날짜로 스크롤
                        withAnimation {
                            proxy.scrollTo(todayDate, anchor: .top)
                        }
                    }
                    } // end else (격자 모드)
                }
                .zIndex(0)
                #if DEBUG
                .onReceive(NotificationCenter.default.publisher(for: SekkiDemo.step)) { note in
                    if note.object as? String == "stats" { show(.stats) }
                }
                #endif
                .onAppear {
                    #if DEBUG
                    // UI 검증용: 환경변수로 카메라 시트 자동 오픈 (시뮬레이터 스크린샷 검증에 사용)
                    // 심사용 스크린샷: 세끼 프로 결제 화면 바로 열기 (Xcode 실행 + Config/SekkiPro.storekit 이어야 상품이 뜬다)
                    if ProcessInfo.processInfo.environment["OPEN_PAYWALL_FOR_TEST"] == "1" {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { showingPaywallForTest = true }
                    }
                    // 스크린샷용: OPEN_SCREEN_FOR_TEST=stats|settings|friends 로 그 화면을 바로 연다
                    switch ProcessInfo.processInfo.environment["OPEN_SCREEN_FOR_TEST"] {
                    case "stats": DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { show(.stats) }
                    case "settings": DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { show(.settings) }
                    case "friends": DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { show(.friends) }
                    case "grid": if Platform.isMac { mac.section = .photos } else { showsPhotoGrid = true }
                    case "calendar": DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { show(.calendar) }
                    case "search": DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { showingSearch = true }
                    case "dietGuide": DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { showingDietGuide = true }
                    // 프로 기능 화면: OPEN_SCREEN_FOR_TEST=mealMap|weeklyReport|pdfExport|bulkSave
                    case let raw?: if let tool = ProFeature(rawValue: raw) {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { openedProTool = tool }
                    }
                    default: break
                    }
                    // "1" 이면 점심, "snack" 이면 간식으로 연다 (먹은 시각이 지금을 따르는 경우를 볼 때)
                    if let meal = ProcessInfo.processInfo.environment["OPEN_CAMERA_SHEET_FOR_TEST"], meal == "1" || meal == "snack" {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                            autoOpenMealType = meal == "snack" ? .snack1 : .lunch
                        }
                    }
                    // 시뮬레이터 검증용: 기록이 비어 있으면 샘플 30일치를 만든다 (날짜 도장 · 원본 띠 포함)
                    if ProcessInfo.processInfo.environment["GENERATE_SAMPLE_DATA_FOR_TEST"] == "1", mealStore.records.isEmpty {
                        mealStore.generateSampleData()
                    }
                    #endif

                    // 날짜 리스트 초기화
                    if dateList.isEmpty {
                        initializeDateList()

                        // 즉시 오늘 날짜로 스크롤 (딜레이 없이) — 격자 모드만.
                        // 피드는 맨 위가 오늘이고, 오늘 위에 '오늘 챙긴 것' 카드가 있어 건너뛰면 가려진다
                        if !settingsManager.useMomentsFeed {
                            DispatchQueue.main.async {
                                proxy.scrollTo(todayDate, anchor: .top)
                            }
                        }

                    }

                    // 처음 연 아이폰이면 안내부터, 아니면 알림 권한 · 챙길 식사를 묻는다
                    presentOnboardingOrFirstRunPrompts()
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                    // 앱으로 돌아올 때마다 권한·오늘 기록을 다시 보고 식사 전 알림을 새로 건다
                    notificationManager.checkNotificationStatus()
                }
                .onReceive(notificationManager.$requestedCameraMeal) { meal in
                    // 식사 전 · 식후 알림을 눌러 들어오면 그 끼니 카메라를 바로 연다 (식전 사진이 있으면 카메라가 식후로 연다)
                    guard let meal else { return }
                    notificationManager.requestedCameraMeal = nil
                    guard settingsManager.albumType == .diet else { return }
                    autoOpenPhotoType = .before
                    autoOpenMealType = meal
                }
                .onReceive(notificationManager.$requestedWeeklyReport) { requested in
                    // 주간 리포트 알림을 눌러 들어오면 리포트를 연다
                    guard requested else { return }
                    notificationManager.requestedWeeklyReport = false
                    // 그 사이 구독이 끝났으면 열지 않는다
                    if SubscriptionManager.shared.allows(.weeklyReport) { openedProTool = .weeklyReport }
                }
                .onReceive(notificationManager.$requestedFriendsScreen) { requested in
                    // 친구 기록 알림을 눌러 들어오면 친구 화면을 연다
                    guard requested else { return }
                    notificationManager.requestedFriendsScreen = false
                    show(.friends)
                }
                .onChange(of: MealRouter.shared.recordID, initial: true) { _, id in
                    // Siri · Spotlight 에서 식사 기록을 누르면 그 기록을 연다 (식단 기록이라 식단 앨범으로)
                    guard let id else { return }
                    MealRouter.shared.recordID = nil
                    guard let record = mealStore.dietMeals.first(where: { $0.id == id }) else { return }
                    settingsManager.albumType = .diet
                    openedMealRecord = record
                }

                // 과거를 보고 있을 때 오늘로 바로 돌아가는 플로팅 버튼 (격자 모드 전용)
                if !settingsManager.useMomentsFeed && !showsExerciseGrid && !Calendar.current.isDate(currentVisibleDate, inSameDayAs: todayDate) {
                    VStack {
                        Spacer()
                        HStack {
                            Spacer()
                            Button {
                                withAnimation {
                                    proxy.scrollTo(todayDate, anchor: .top)
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "arrow.up")
                                        .scaledFont(size: 13, weight: .semibold)
                                    Text("오늘")
                                        .scaledFont(size: 17, weight: .semibold)
                                }
                                .foregroundColor(.onGochujang)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .background(Capsule().fill(Color.accentColor))
                                .shadow(color: .black.opacity(0.15), radius: 5, y: 2)
                            }
                            .padding(.trailing, 16)
                            .padding(.bottom, 24)
                            .accessibilityLabel("오늘로 이동")
                            .accessibilityInputLabels([Text("오늘"), Text("오늘로 이동")])
                            .accessibilityHint("두 번 탭하여 오늘 날짜로 스크롤")
                        }
                    }
                    .zIndex(1)
                    .transition(.opacity)
                }
            }
            .safeAreaInset(edge: .top) { goalProgressBar }
            .navigationTitle(navTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .animation(.easeInOut(duration: 0.2), value: Calendar.current.isDate(currentVisibleDate, inSameDayAs: todayDate))
            .sheet(isPresented: $showingSettings) {
                SettingsView(notificationManager: notificationManager, goalManager: goalManager, mealStore: mealStore, settingsManager: settingsManager)
            }
            .navigationDestination(isPresented: $showingFriends) {
                FriendsView()
            }
            .onChange(of: settingsOpen) { oldValue, newValue in
                // 설정 창이 닫힐 때 dateList 재초기화
                if oldValue == true && newValue == false {
                    // 상태 초기화
                    isLoadingPast = false
                    dateList = []

                    // 다시 초기화
                    DispatchQueue.main.async {
                        initializeDateList()
                        // dateList가 업데이트된 후 스크롤 (약간의 딜레이)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            scrollToTodayTrigger.toggle()
                        }
                    }
                }
            }
            .onChange(of: dateList.count) { oldCount, newCount in
                // dateList가 초기화된 직후 스크롤
                if oldCount == 0 && newCount > 0 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        scrollToTodayTrigger.toggle()
                    }
                }
            }
            .sheet(isPresented: $showingHabitCalendar) {
                NavigationStack {
                    HabitCalendarView(mealStore: mealStore)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("완료", systemImage: "checkmark") { showingHabitCalendar = false }
                            }
                        }
                }
            }
            .sheet(isPresented: $showingSearch) { MealSearchView(mealStore: mealStore) }
            .sheet(isPresented: $showingDietGuide) {
                NavigationStack {
                    DietGuideView()
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("완료", systemImage: "checkmark") { showingDietGuide = false }
                            }
                        }
                }
            }
            .sheet(isPresented: $showingStatistics) {
                StatisticsView(mealStore: mealStore)
            }
            .sheet(item: $openedProTool) { feature in
                NavigationStack {
                    ProToolScreen(feature: feature, mealStore: mealStore)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("완료", systemImage: "checkmark") { openedProTool = nil }
                            }
                        }
                }
            }
            // OPEN_PAYWALL_LEAD_FOR_TEST=insights 처럼 기능을 주면 그 기능의 등급(플러스)을 먼저 보여 준다
            .proPaywall(isPresented: $showingPaywallForTest,
                        lead: ProcessInfo.processInfo.environment["OPEN_PAYWALL_LEAD_FOR_TEST"].flatMap(ProFeature.init(rawValue:)))
            // App Store 이벤트의 링크(<번들 ID>://paywall)로 열리면 요금제를 띄운다 (LeeoKit).
            .leeoPaywallLink(isPresented: $showingPaywallForTest)
            // 일곱 끼째 — 카메라가 닫힌 뒤에 띄운다(시트 위에 시트를 올리지 않게).
            // 식사 시간을 묻는 창이 떠 있으면 카메라가 남아 있으니, 그 물음이 끝난 뒤에 띄운다.
            .onChange(of: mealStore.upgradeNudge) { _, _ in presentUpgradeNudgeIfDue() }
            .onChange(of: mealStore.paceToConfirm == nil) { _, _ in presentUpgradeNudgeIfDue() }
            .proPaywall(isPresented: $showingUpgradeNudge, lead: .insights)
            .sheet(isPresented: $showingCaredMealsPrompt) {
                CaredMealsPromptView()
            }
            // 초대 링크 — 앱이 깔려 있으면 바로, 앱 클립에서 왔으면 처음 열 때 코드를 채워 보여 준다 (→ ClipInvite.swift)
            .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                if let invite = ClipInvite(url: activity.webpageURL) { openedInvite = invite }
            }
            .sheet(item: $openedInvite, onDismiss: presentOnboardingOrFirstRunPrompts) { invite in
                switch invite.kind {
                case .group: JoinGroupSheet(code: invite.code) { try await FriendManager.shared.joinGroup(inviteCode: $0) }
                case .friend: AddFriendSheet(friendCode: invite.code) { try await FriendManager.shared.sendFriendRequest(code: $0) }
                }
            }
            .sheet(item: $openedMealRecord) { record in
                PhotoDetailView(date: record.date, mealType: record.mealType, mealRecord: record, mealStore: mealStore)
            }
            .fullScreenCover(isPresented: $showingOnboarding) {
                OnboardingView(nextMeal: mealStore.recordableMealType(at: Date()), onFinish: finishOnboarding)
            }
            // 새로 깐 기기에 iCloud 기록이 내려오면 이미 쓰던 사람이다 — 안내를 거두고 평소처럼
            .onChange(of: mealStore.records.isEmpty) { _, isEmpty in
                guard showingOnboarding, !isEmpty, !Self.forcesOnboarding else { return }
                hasSeenOnboarding = true
                showingOnboarding = false
                startFirstRunPrompts()
            }
            .sheet(item: $autoOpenMealType, onDismiss: {
                guard promptsAfterCamera else { return }
                promptsAfterCamera = false
                startFirstRunPrompts()
            }) { mealType in
                CameraPickerView(
                    date: todayDate,
                    mealType: mealType,
                    mealStore: mealStore,
                    selectedPhotoType: $autoOpenPhotoType
                )
                .macSheet(width: 640, height: 640)
            }
            // 위젯 · 단축어로 마친 식사가 길게 재졌으면 앱을 열 때 묻는다
            .mealPaceConfirmation(mealStore)
            // Mac ⌘N — 끼니 피드는 제 버튼과 같은 길로 받고(MomentsView), 격자 · 운동 화면은 여기서 지금 시각의 칸으로 연다
            .onChange(of: mac.wantsNewRecord, initial: true) { _, wants in
                guard wants, showsExerciseGrid || !settingsManager.useMomentsFeed else { return }
                mac.wantsNewRecord = false
                autoOpenPhotoType = .before
                autoOpenMealType = mealStore.recordableMealType(at: Date())
            }
        }
        }
    }

    // MARK: - 첫 실행

    /// 기록이 없는 아이폰의 첫 실행이면 안내를 띄운다. 이미 쓰던 사람(기록이 있거나 챙길 식사를 고른 적 있음)은 본 것으로 둔다.
    /// Mac 은 아이폰에서 찍은 기록을 이어 보는 쪽이라 띄우지 않는다.
    private func presentOnboardingOrFirstRunPrompts() {
        // 안내가 떠 있거나 안내에서 찍으러 간 사이에 화면이 다시 보여도 끼어들지 않는다
        guard !showingOnboarding, !promptsAfterCamera, openedInvite == nil else { return }
        // 앱 클립에서 찍어 둔 첫 끼를 기록으로 옮긴다. 기록이 생기므로 아래에서 안내를 건너뛴다.
        let clip = ClipHandoff()
        if let shot = clip.takePhoto() {
            mealStore.addOrUpdateMeal(date: Calendar.current.startOfDay(for: shot.date), mealType: mealStore.recordableMealType(at: shot.date),
                                      imageData: shot.data, isBefore: true, capturedAt: shot.date)
        }
        if let invite = clip.takeInvite() {
            openedInvite = invite
            return
        }
        if Self.forcesOnboarding {
            if !hasSeenOnboarding { showingOnboarding = true }
            return
        }
        if !hasSeenOnboarding, Platform.isMac || !mealStore.records.isEmpty || settingsManager.hasConfiguredCaredMeals {
            hasSeenOnboarding = true
        }
        #if DEBUG
        // 스크린샷 · UI 검증 실행은 안내 없이 바로 화면으로
        if ProcessInfo.processInfo.environment.keys.contains(where: { $0.hasSuffix("_FOR_TEST") || $0 == "SEED_SCREENSHOT_DIR" }) {
            hasSeenOnboarding = true
        }
        #endif
        if hasSeenOnboarding {
            startFirstRunPrompts()
        } else {
            showingOnboarding = true
        }
    }

    /// `-ForceOnboarding`: 쓰던 사람이어도 안내를 띄운다. 출시 빌드에는 없다.
    private static var forcesOnboarding: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-ForceOnboarding")
        #else
        false
        #endif
    }

    private func finishOnboarding(_ outcome: OnboardingView.Outcome) {
        hasSeenOnboarding = true
        showingOnboarding = false
        LeeoAnalyticsCenter.track(.custom(name: outcome == .skipped ? "onboarding_skipped" : "onboarding_completed", parameters: [:]))
        guard outcome == .camera else {
            startFirstRunPrompts()
            return
        }
        // 첫 끼니를 찍고 카메라를 닫으면 그때 알림 · 챙길 식사를 묻는다 (→ 카메라 시트 onDismiss)
        promptsAfterCamera = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            autoOpenPhotoType = .before
            autoOpenMealType = mealStore.recordableMealType(at: Date())
        }
    }

    /// 알림 권한 요청과 "챙길 식사" 묻기. 앱을 열 때 한 번, 이미 정한 것은 다시 묻지 않는다.
    private func startFirstRunPrompts() {
        guard !didStartFirstRunPrompts else { return }
        didStartFirstRunPrompts = true
        // 알림 권한 요청 — 이미 정해졌으면 묻지 않고 바로 답이 온다.
        // 허용돼 있으면 식사 전 알림을 앞으로 며칠 치 새로 건다.
        var skipNotificationPrompt = false
        #if DEBUG
        // UI 검증용: 시뮬레이터 스크린샷에서 권한 창이 화면을 가리지 않게
        skipNotificationPrompt = ProcessInfo.processInfo.environment["SKIP_NOTIFICATION_PROMPT_FOR_TEST"] == "1"
        #endif
        if !skipNotificationPrompt {
            notificationManager.requestAuthorization { granted in
                if granted {
                    notificationManager.scheduleMealNotifications()
                }
            }
        }

        // 첫 실행: "챙길 식사"를 아직 안 골랐으면 물어보기 (삼시세끼 전부 알림 스트레스 완화)
        if !settingsManager.hasConfiguredCaredMeals {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                showingCaredMealsPrompt = true
            }
        }
    }

    private func presentUpgradeNudgeIfDue() {
        guard mealStore.upgradeNudge, mealStore.paceToConfirm == nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            guard mealStore.upgradeNudge, mealStore.paceToConfirm == nil else { return }
            mealStore.markUpgradeNudgeShown()
            showingUpgradeNudge = true
        }
    }
}

// 보이스오버 커스텀 로터 (타입 체크 부담 분리를 위해 별도 ViewModifier로 추출)
struct MealListRotors: ViewModifier {
    let todayDate: Date
    let missedDates: [Date]
    let namespace: Namespace.ID
    let dateLabel: (Date) -> String

    func body(content: Content) -> some View {
        content
            .accessibilityRotor("오늘") {
                AccessibilityRotorEntry(Text("오늘, \(dateLabel(todayDate))"), id: todayDate, in: namespace)
            }
            .accessibilityRotor("거른 날") {
                ForEach(missedDates, id: \.self) { date in
                    AccessibilityRotorEntry(Text(dateLabel(date)), id: date, in: namespace)
                }
            }
    }
}

// 기록 유도 배너: 식사 시간이 지났는데 미기록일 때 홈 상단에 표시.
// 카메라를 강제로 열지 않고, 탭했을 때만 연다.
struct RecordNowBanner: View {
    let mealType: MealType
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 8) {
                Image(systemName: "camera.fill")
                    .scaledFont(size: 14, weight: .semibold)
                Text("\(mealType.displayName) 기록할 시간이에요")
                    .scaledFont(size: 17, weight: .semibold)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                Spacer()
                Image(systemName: "chevron.forward")
                    .scaledFont(size: 13, weight: .semibold)
                    .opacity(0.7)
            }
            .foregroundColor(.onGochujang)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.accentColor))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .accessibilityLabel("\(mealType.displayName) 기록할 시간이에요")
        .accessibilityHint("두 번 탭하여 카메라 열기")
    }
}

struct DatePositionPreferenceKey: PreferenceKey {
    typealias Value = [Date: CGFloat]

    static var defaultValue: [Date: CGFloat] = [:]

    static func reduce(value: inout [Date: CGFloat], nextValue: () -> [Date: CGFloat]) {
        value.merge(nextValue()) { (_, new) in new }
    }
}

// 날짜별 섹션 뷰 (한 줄 형태)

/// 위쪽 바의 친구 버튼. 친구 정보(받은 요청 등)는 이 버튼만 지켜본다 —
/// 메인 화면 전체가 친구 쪽 변경(목록 · 불러오는 중 표시 등)마다 다시 그려지지 않게.
private struct FriendsToolbarButton: View {
    @ObservedObject private var friendManager = FriendManager.shared
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "person.2")
                .overlay(alignment: .topTrailing) {
                    if !friendManager.incomingRequests.isEmpty {
                        Circle().fill(Color.red).frame(width: 8, height: 8).offset(x: 3, y: -2)
                    }
                }
        }
        .accessibilityLabel(friendManager.incomingRequests.isEmpty
                            ? String(localized: "친구", comment: "Toolbar button: friends")
                            : String(localized: "친구, 받은 요청 \(friendManager.incomingRequests.count)건",
                                     comment: "Toolbar friends button with pending request count (VoiceOver)"))
        .accessibilityInputLabels([Text("친구")])
    }
}
