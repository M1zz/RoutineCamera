//
//  MomentsView.swift
//  RoutineCamera
//
//  "순간 컬렉션" 메인 화면 — 아침/점심/저녁 슬롯을 없애고, 남긴 기록만 시간순으로 쌓는
//  사진 일기 피드. 빈 칸이 존재하지 않아 "채워야 한다"는 완벽주의 압박이 원천 제거된다.
//  List 기반이라 스와이프 삭제 지원, 상세는 네비게이션 스택으로 push.
//

import SwiftUI
import Combine
import LeeoKit
import RoutineCameraCore

struct MomentsView: View {
    @ObservedObject var mealStore: MealRecordStore
    /// 7일 사진 띠를 누르면 달력을 연다
    var openCalendar: () -> Void = {}
    @ObservedObject private var settingsManager = SettingsManager.shared
    @ObservedObject private var notificationManager = NotificationManager.shared

    // 기록(카메라) 시트
    @State private var recordingMealType: MealType?
    @State private var recordingPhotoType: MealPhotoView.PhotoType = .before

    // 고스트 셀이 시간이 지나면 스스로 사라지도록 주기적으로 현재 시각을 갱신한다
    @State private var now: Date = Date()
    #if DEBUG
    // 스크린샷용: OPEN_FIRST_DETAIL_FOR_TEST=1 이면 오늘 아침 기록 상세를 바로 연다
    @State private var testDetailRecord: MealRecord?
    #endif
    // 7일 리듬 카드는 기본으로 숨기고, 위쪽 바의 버튼으로 꺼내 본다 (ContentView 와 같은 값)
    @AppStorage("showsMealRhythm") private var showsRhythm = false
    // 오늘 챙긴 것 카드는 설정에서 끌 수 있다 (SettingsView 와 같은 값)
    @AppStorage("showsDayCheckIn") private var showsCheckIn = true
    // 목록 대신 사진 격자로 보기 — 위쪽 바의 버튼으로 바꾼다 (ContentView 와 같은 값)
    @AppStorage("feedShowsPhotoGrid") private var showsGrid = false
    // 간식 기록에 "간식" 이름표를 붙일지 (SettingsView 와 같은 값). 끄면 시각만 보인다
    @AppStorage("showsSnackLabel") private var showsSnackLabel = true
    private let clock = Timer.publish(every: 60, on: .main, in: .common).autoconnect()

    private var isExercise: Bool { settingsManager.albumType == .exercise }

    /// 오늘 챙기기로 한 끼니를 다 남겼는가 — 조명 변화(따뜻한 빛)에 쓴다
    private var todayIsComplete: Bool {
        let cared = settingsManager.caredMeals
        guard !isExercise, !cared.isEmpty else { return false }
        return cared.isSubset(of: mealStore.getMeals(for: now).values.filter(\.isComplete).map(\.mealType))
    }

    // 고스트 셀이 떠 있는 구간: 식사 시각 1시간 전 ~ 2시간 후.
    // 지나가면 사라진다 — 기록 안 한 과거를 빈 칸으로 남겨 압박하지 않기 위함.
    private let ghostLeadTime: TimeInterval = -60 * 60
    private let ghostGraceTime: TimeInterval = 2 * 60 * 60

    /// 오늘 곧 다가오는(또는 진행 중인) 끼니. 이미 기록했거나 시간대가 아니면 nil.
    private var ghost: (mealType: MealType, at: Date)? {
        guard !isExercise else { return nil }   // 운동은 정해진 시각이 없다
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let recordedToday = Set(mealStore.getMeals(for: now).values.filter(\.isComplete).map(\.mealType))

        let schedule: [(MealType, Date)] = [
            (.breakfast, notificationManager.breakfastTime),
            (.lunch, notificationManager.lunchTime),
            (.dinner, notificationManager.dinnerTime)
        ]

        // 창이 열려 있는 끼니 중 가장 이른 것 하나만 (한 번에 하나의 고스트)
        return schedule.compactMap { meal, time -> (MealType, Date)? in
            guard !recordedToday.contains(meal) else { return nil }
            let comps = cal.dateComponents([.hour, .minute], from: time)
            guard let at = cal.date(bySettingHour: comps.hour ?? 0, minute: comps.minute ?? 0, second: 0, of: today) else { return nil }
            let elapsed = now.timeIntervalSince(at)
            guard elapsed >= ghostLeadTime, elapsed <= ghostGraceTime else { return nil }
            return (meal, at)
        }
        .min { $0.1 < $1.1 }
        .map { (mealType: $0.0, at: $0.1) }
    }

    // 지금 찍으면 들어갈 칸 — 이미 기록한 끼니는 덮어쓰지 않고 간식 칸으로 (now 의존으로 분 단위 갱신)
    private var nextMealType: MealType { mealStore.recordableMealType(at: now) }

    // 식전 사진만 남기고 나갔다 오면, 다음에 남길 것은 새 끼니가 아니라 그 끼니의 식후다.
    // 다음 끼니 때가 됐거나(아직 안 남긴 아침·점심·저녁) 식전을 남긴 지 오래됐으면 물러난다 —
    // 식후를 건너뛰는 날에도 버튼이 하루 종일 식후에 묶이지 않게.
    private let afterPromptWindow: TimeInterval = 4 * 60 * 60
    private var pendingAfterMeal: MealType? {
        guard !isExercise, settingsManager.useAfterPhoto,
              let record = mealStore.latestEatingInProgress(),
              record.isEatingInProgress(asOf: now),
              now.timeIntervalSince(record.sortDate) < afterPromptWindow,
              nextMealType.isSnack else { return nil }
        return record.mealType
    }

    // 버튼에 "무엇으로 기록될지" 미리 표시 (운동, 식후를 기다리는 끼니, 또는 현재 시각 기준 끼니)
    private var recordButtonTitle: String {
        if isExercise { return String(localized: "운동 기록하기", comment: "Button: log a workout") }
        if let meal = pendingAfterMeal {
            // 간식 이름표를 끈 사람에게는 간식이라는 말을 붙이지 않는다
            if meal.isSnack && !showsSnackLabel {
                return String(localized: "식후 기록하기", comment: "Button: log the after-meal photo of the meal in progress")
            }
            return String(localized: "\(meal.displayName) 식후 기록하기",
                          comment: "Button: log the after-meal photo of the meal in progress; argument is the meal name (Breakfast, Lunch…)")
        }
        if nextMealType.isSnack && !showsSnackLabel {
            return String(localized: "지금 기록하기")
        }
        return String(localized: "\(nextMealType.displayName) 기록하기", comment: "Button: log a meal; argument is the meal name (Breakfast, Lunch…)")
    }

    /// 피드 한 줄 — 남긴 기록, 또는 곧 다가올 끼니의 자리를 미리 잡아두는 고스트
    private enum FeedRow: Identifiable {
        case record(MealRecord)
        case ghost(MealType, Date)

        var mealRecord: MealRecord? {
            if case .record(let r) = self { return r }
            return nil
        }

        var id: String {
            switch self {
            case .record(let r): return r.id.uuidString
            case .ghost(let meal, _): return "ghost-\(meal.rawValue)"
            }
        }
    }

    // 일자별 그룹 (최신 날 먼저), 각 날 안에서도 최신순 — 정렬은 저장소가 기록이 바뀔 때만 한다.
    // 오늘 그룹에는 고스트 셀을 "기록되면 생길 그 자리"에 끼워 넣는다.
    private func dayGroups(ghost: (mealType: MealType, at: Date)?) -> [(day: Date, rows: [FeedRow], recordCount: Int)] {
        var groups = mealStore.feedDays.map { (day: $0.day, rows: $0.records.map(FeedRow.record), recordCount: $0.records.count) }
        guard let ghost else { return groups }
        let today = Calendar.current.startOfDay(for: now)
        let ghostRow = FeedRow.ghost(ghost.mealType, ghost.at)
        if let index = groups.firstIndex(where: { $0.day == today }) {
            let records = mealStore.feedDays[index].records
            let at = records.firstIndex { $0.feedDate < ghost.at } ?? records.count
            groups[index].rows.insert(ghostRow, at: at)
        } else {
            groups.insert((day: today, rows: [ghostRow], recordCount: 0), at: 0)
        }
        return groups
    }

    var body: some View {
        Group {
            let ghost = ghost
            if mealStore.feedDays.isEmpty && ghost == nil {
                VStack(spacing: 0) {
                    if !isExercise && showsCheckIn {
                        DayCheckInCard(date: now)
                            .padding(.horizontal, 16)
                            .padding(.top, 8)
                    }
                    emptyState
                }
            } else {
                VStack(spacing: 0) {
                    // 피드는 남긴 것만 보여주므로, 끼니를 규칙적으로 챙기는지는 맨 위 리듬 카드로 본다.
                    // 목록 밖에 두어 꺼냈을 때 바 밑에 숨지 않게 한다.
                    if !isExercise && showsRhythm {
                        MealRhythmCard(mealStore: mealStore, now: now)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    if showsGrid && MealPhotoGrid<EmptyView>.hasRecords(in: mealStore) {
                        // 사진 격자: 같은 띠와 카드를 위에 두고 함께 스크롤한다
                        MealPhotoGrid(mealStore: mealStore) {
                            VStack(spacing: 12) {
                                if !isExercise {
                                    WeekPhotoStrip(mealStore: mealStore, now: now, action: openCalendar)
                                    if showsCheckIn { DayCheckInCard(date: now) }
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                        }
                    } else if Platform.isMac && !isExercise {
                        macMealTable
                    } else {
                        List {
                            // 최근 7일 사진 띠 — 어제 사진 옆에 오늘 자리가 보인다. 누르면 달력
                            if !isExercise {
                                Section {
                                    WeekPhotoStrip(mealStore: mealStore, now: now, action: openCalendar)
                                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
                                        .listRowSeparator(.hidden)
                                }
                            }
                            // 오늘 챙긴 것 (스탬프 · 물 · 카페인) — 피드와 함께 스크롤된다
                            if !isExercise && showsCheckIn {
                                Section {
                                    DayCheckInCard(date: now)
                                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                                        .listRowSeparator(.hidden)
                                }
                            }
                            ForEach(dayGroups(ghost: ghost), id: \.day) { group in
                                Section {
                                    ForEach(group.rows) { row in
                                        switch row {
                                        case .record(let record):
                                            NavigationLink {
                                                PhotoDetailView(
                                                    date: record.date,
                                                    mealType: record.mealType,
                                                    mealRecord: record,
                                                    mealStore: mealStore,
                                                    embedInNavigation: false
                                                )
                                            } label: {
                                                momentRow(record)
                                            }
                                            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                                            .swipeActions(edge: .trailing) {
                                                Button(role: .destructive) {
                                                    mealStore.deleteMeal(date: record.date, mealType: record.mealType)
                                                } label: {
                                                    Label("삭제", systemImage: "trash")
                                                }
                                            }
                                        case .ghost(let meal, let at):
                                            ghostRow(meal, at: at)
                                                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                                        }
                                    }
                                } header: {
                                    dayHeader(group.day, count: group.recordCount, calories: calorieTotal(group.rows.compactMap(\.mealRecord)))
                                }
                            }
                        }
                        .listStyle(.plain)
                    }
                }
            }
        }
        .leeoWarmth(todayIsComplete)
        .onReceive(clock) { now = $0 }
        // 나갔다 돌아오면 멈춰 있던 시계를 바로 맞춘다 (버튼 · 고스트가 옛 시각으로 남지 않게)
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in now = Date() }
        #if DEBUG
        // 스크린샷용 상세: 이 화면 구조에선 프로그램으로 push 가 먹지 않아, 같은 모양(뒤로 버튼 + 상세)을 전체 화면으로 띄운다
        .fullScreenCover(item: $testDetailRecord) { record in
            NavigationStack {
                PhotoDetailView(date: record.date, mealType: record.mealType, mealRecord: record,
                                mealStore: mealStore, embedInNavigation: false)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarLeading) {
                            Button { testDetailRecord = nil } label: { Image(systemName: "chevron.backward") }
                        }
                    }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: SekkiDemo.step)) { note in
            switch note.object as? String {
            case "snap":
                if let meal = SekkiDemo.pendingMeal {
                    SekkiDemo.pendingMeal = nil
                    withAnimation(.spring(duration: 0.5)) { mealStore.records = mealStore.records + [meal] }
                }
            case "detail":
                let moments = mealStore.feedDays.flatMap(\.records)
                testDetailRecord = moments.first { Calendar.current.isDateInToday($0.date) && $0.mealType == .breakfast }
                    ?? moments.first
            case "undetail":
                testDetailRecord = nil
            default: break
            }
        }
        .onAppear {
            SekkiDemo.start()
            guard ProcessInfo.processInfo.environment["OPEN_FIRST_DETAIL_FOR_TEST"] == "1" else { return }
            // 기록을 불러오는 데 시간이 걸릴 수 있어, 기록이 보일 때까지 몇 번 더 본다
            func openFirst(_ attempt: Int) {
                DispatchQueue.main.asyncAfter(deadline: .now() + (attempt == 0 ? 1.5 : 0.8)) {
                    let moments = mealStore.feedDays.flatMap(\.records)
                    testDetailRecord = moments.first { Calendar.current.isDateInToday($0.date) && $0.mealType == .breakfast }
                        ?? moments.first
                    if testDetailRecord == nil && attempt < 8 { openFirst(attempt + 1) }
                }
            }
            openFirst(0)
        }
        #endif
        // 기록 버튼은 하단 고정 (스크롤해도 항상 보임)
        // Mac 은 화면 아래 큰 버튼 대신 도구 막대의 + 와 ⌘N 이다
        .safeAreaInset(edge: .bottom) {
            if !Platform.isMac {
                recordButton
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 6)
                    .background(.bar)
            }
        }
        .toolbar {
            if Platform.isMac {
                ToolbarItem(placement: .primaryAction) {
                    Button(action: startRecording) {
                        Label(recordButtonTitle, systemImage: "plus")
                    }
                    .help(Text(verbatim: recordButtonTitle))
                }
            }
        }
        .onChange(of: MacCommandCenter.shared.wantsNewRecord, initial: true) { _, wants in
            guard wants else { return }
            MacCommandCenter.shared.wantsNewRecord = false
            startRecording()
        }
        .sheet(item: $recordingMealType) { mealType in
            CameraPickerView(
                date: Date(),
                mealType: mealType,
                mealStore: mealStore,
                selectedPhotoType: $recordingPhotoType
            )
            .macSheet(width: 640, height: 640)
        }
    }

    // MARK: - 기록하기 버튼

    private func startRecording() {
        // 식전만 남긴 끼니가 기다리고 있으면 그 끼니의 식후로 연다
        if let meal = pendingAfterMeal {
            recordingPhotoType = .after
            recordingMealType = meal
            return
        }
        recordingPhotoType = .before
        // 식단·운동 모두 "지금 시각"으로 슬롯을 정한다.
        // (운동을 늘 .breakfast에 넣던 탓에 저녁 운동도 아침 칸에 들어가고 하루 한 번만 기록됐다)
        recordingMealType = nextMealType
    }

    private var recordButton: some View {
        Button(action: startRecording) {
            HStack(spacing: 10) {
                Image(systemName: isExercise ? "figure.run" : "camera.fill")
                    .scaledFont(size: 17, weight: .semibold)
                Text(recordButtonTitle)
                    .scaledFont(size: 17, weight: .semibold)
                Spacer()
            }
            .foregroundColor(.onGochujang)
            .padding(.vertical, 16)
            .padding(.horizontal, 18)
            .background(isExercise ? Color.solidGreen : Color.accentColor)
            .cornerRadius(16)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(recordButtonTitle)
        .accessibilityHint("두 번 탭하여 사진으로 기록")
    }

    // MARK: - Mac: 끼니 표
    //
    // 넓은 창에서는 날짜가 한 줄, 그 안에 아침 · 점심 · 저녁 · 간식이 늘 같은 자리에 선다 — 어느 끼니인지는 자리로 안다.
    // 남기지 않은 끼니는 그냥 비워 둔다(빈 칸 표시로 압박하지 않는다).

    private static let macDayWidth: CGFloat = 92
    private static let macMeals: [MealType] = [.breakfast, .lunch, .dinner]

    private var macMealTable: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                VStack(spacing: 12) {
                    WeekPhotoStrip(mealStore: mealStore, now: now, action: openCalendar)
                    if showsCheckIn { DayCheckInCard(date: now) }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)

                Section {
                    ForEach(mealStore.feedDays, id: \.day) { day in
                        macDayRow(day.day, records: day.records)
                        Divider().padding(.leading, 16)
                    }
                } header: {
                    macColumnHeader
                }
            }
        }
    }

    private var macColumnHeader: some View {
        HStack(spacing: 12) {
            Color.clear.frame(width: Self.macDayWidth, height: 1)
            ForEach(Self.macMeals + [.snack1], id: \.self) { meal in
                Label(meal.displayName, systemImage: meal.symbolName)
                    .font(.body.weight(.bold))
                    .foregroundColor(meal.symbolColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
        .accessibilityHidden(true)   // 칸마다 끼니 이름을 따로 읽어 준다
    }

    private func macDayRow(_ day: Date, records: [MealRecord]) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(dayLabel(day))
                    .font(.headline)
                if let calories = calorieTotal(records) {
                    tag(LocalizedStringKey(MealRecord.caloriesLabel(calories)), system: "flame.fill", color: .orange)
                }
            }
            .frame(width: Self.macDayWidth, alignment: .leading)
            ForEach(Self.macMeals, id: \.self) { meal in
                VStack(spacing: 8) {
                    if let record = records.first(where: { $0.mealType == meal }) { macMealCell(record) }
                }
                .frame(maxWidth: .infinity, alignment: .top)
            }
            // 간식은 하루에 여러 번일 수 있다 — 이른 것부터 아래로 쌓는다
            VStack(spacing: 8) {
                ForEach(records.filter { $0.mealType.isSnack }.reversed()) { macMealCell($0) }
            }
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func macMealCell(_ record: MealRecord) -> some View {
        NavigationLink {
            PhotoDetailView(date: record.date, mealType: record.mealType, mealRecord: record,
                            mealStore: mealStore, embedInNavigation: false)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Color(.tertiarySystemBackground)
                    .aspectRatio(4 / 3, contentMode: .fit)
                    .overlay {
                        if let data = record.thumbnailImageData {
                            MealThumbnail(id: record.id, data: data, maxPixel: 640, sticker: settingsManager.showsHomeSticker) { Color(.tertiarySystemBackground) }
                        } else {
                            Image(systemName: record.ateAll ? "checkmark.circle.fill" : record.mealType.symbolName)
                                .scaledFont(size: 26)
                                .foregroundColor(record.ateAll ? .greens : record.mealType.symbolColor.opacity(0.6))
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                HStack(spacing: 6) {
                    if let t = record.capturedAt {
                        Text(timeLabel(t)).font(.body).foregroundColor(.secondary)
                    }
                    if let portion = record.portion, portion != .all {
                        tag(LocalizedStringKey(portion.tagTitle), system: "chart.pie.fill", color: .purple)
                    }
                    if let calories = record.calories, settingsManager.recordCalories {
                        tag(LocalizedStringKey(MealRecord.caloriesLabel(calories)), system: "flame.fill", color: .orange)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                MealCaptionLine(record: record)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(role: .destructive) {
                mealStore.deleteMeal(date: record.date, mealType: record.mealType)
            } label: {
                Label("삭제", systemImage: "trash")
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(dayLabel(record.date)), \(record.mealType.displayName)"))
    }

    // MARK: - 일자 헤더

    /// 그날 직접 적어 둔 열량의 합 — 열량 적어 두기를 켠 식단에서만, 적은 것이 있을 때만.
    private func calorieTotal(_ records: [MealRecord]) -> Int? {
        guard !isExercise, settingsManager.recordCalories else { return nil }
        return HabitStats.calorieTotal(of: records)
    }

    private func dayHeader(_ day: Date, count: Int, calories: Int?) -> some View {
        HStack(spacing: 8) {
            Text(dayLabel(day))
                .font(.headline)
                .foregroundColor(.primary)
                .textCase(nil)
            Text("· \(count)개")
                .font(.body)
                .foregroundColor(.secondary)
                .textCase(nil)
            Spacer()
            if let calories {
                tag(LocalizedStringKey(MealRecord.caloriesLabel(calories)), system: "flame.fill", color: .orange)
                    .textCase(nil)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func dayLabel(_ day: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(day) { return String(localized: "오늘", comment: "Date label: today") }
        if cal.isDateInYesterday(day) { return String(localized: "어제", comment: "Date label: yesterday") }
        let fmt = DateFormatter()
        fmt.setLocalizedDateFormatFromTemplate("MMMdE")
        return fmt.string(from: day)
    }

    // MARK: - 순간 행 (NavigationLink label)

    private func momentRow(_ record: MealRecord) -> some View {
        HStack(spacing: 12) {
            thumbnail(record)

            VStack(alignment: .leading, spacing: 6) {
                // 간식 이름표를 끄면 간식 기록은 시각이 제목 자리에 선다 (시각이 없는 옛 기록은 이름표를 그대로 둔다)
                let hidesSnackLabel = !isExercise && !showsSnackLabel && record.mealType.isSnack && record.capturedAt != nil
                HStack(spacing: 6) {
                    if !hidesSnackLabel {
                        Image(systemName: isExercise ? "figure.run" : record.mealType.symbolName)
                            .scaledFont(size: 13)
                            .foregroundColor(isExercise ? .greens : record.mealType.symbolColor)
                        Text(isExercise ? AlbumType.exercise.displayName : record.mealType.displayName)
                            .font(.body.weight(.semibold))
                            .foregroundColor(.primary)
                    }
                    if let t = record.capturedAt {
                        Text(timeLabel(t))
                            .font(hidesSnackLabel ? .body.weight(.semibold) : .body)
                            .foregroundColor(hidesSnackLabel ? .primary : .secondary)
                    }
                }

                // 피드에 있다는 것이 곧 남겼다는 뜻이라 "완료" 는 적지 않는다 — 남은 일 · 줄인 양 · 메모만 말한다.
                let pending = pendingWork(record)
                // 양은 줄인 끼니만 표시한다
                let portion: MealPortion? = isExercise || record.portion == .all ? nil : record.portion
                // 열량은 적어 둔 끼니만 (켠 사람만)
                let calories: Int? = isExercise || !SettingsManager.shared.recordCalories ? nil : record.calories
                if pending != nil || portion != nil || calories != nil {
                    HStack(spacing: 6) {
                        switch pending {
                        case .afterPhotoToday:
                            // 식전만 찍힌 오늘 기록 — 무엇이 비었는지 그대로 말해준다
                            tag("식후 사진 필요", system: "hourglass", color: .gochujang)
                        case .afterPhoto:
                            tag("식후 사진 필요", system: "pencil.circle", color: .gray)
                        case .beforePhoto:
                            tag("식전 사진 필요", system: "pencil.circle", color: .gray)
                        case nil:
                            EmptyView()
                        }
                        if let portion {
                            tag(LocalizedStringKey(portion.tagTitle), system: "chart.pie.fill", color: .purple)
                        }
                        if let calories {
                            tag(LocalizedStringKey(MealRecord.caloriesLabel(calories)), system: "flame.fill", color: .orange)
                        }
                    }
                    // 좁은 화면에서 표시가 "…" 로 잘리지 않게 한 줄에 맞춰 줄인다
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                }
                // "메모" 딱지 대신 글 자체를 — 받은 응원이 있으면 그것을 먼저
                MealCaptionLine(record: record)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }

    private enum PendingWork { case afterPhotoToday, afterPhoto, beforePhoto }

    /// 이 기록에 남은 일. 마친 기록(식전 · 식후 비교, 다 먹음, 식후 사진을 쓰지 않는 설정)과 운동은 남은 일이 없다.
    private func pendingWork(_ record: MealRecord) -> PendingWork? {
        guard !isExercise, !record.hasBeforeAfterComparison, !record.ateAll,
              SettingsManager.shared.useAfterPhoto else { return nil }
        if record.isEatingInProgressToday { return .afterPhotoToday }
        if record.needsRecordCompletion { return .afterPhoto }
        if record.needsBeforePhoto { return .beforePhoto }
        return nil
    }

    // MARK: - 고스트 셀 (곧 다가올 끼니의 자리)

    // 기록하면 셀이 생길 바로 그 자리에 미리 자리를 잡아둔다.
    // 실제 기록 행과 같은 레이아웃(썸네일 + 제목 + 시각)이라 기록되면 그대로 채워지는 느낌.
    private func ghostRow(_ meal: MealType, at: Date) -> some View {
        Button {
            recordingPhotoType = .before
            recordingMealType = meal
        } label: {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .foregroundColor(meal.symbolColor.opacity(0.45))
                    .frame(width: 72, height: 72)
                    .overlay(
                        Image(systemName: "camera")
                            .scaledFont(size: 22)
                            .foregroundColor(meal.symbolColor.opacity(0.5))
                    )

                HStack(spacing: 6) {
                    Image(systemName: meal.symbolName)
                        .scaledFont(size: 13)
                        .foregroundColor(meal.symbolColor.opacity(0.6))
                    Text(meal.displayName)
                        .font(.body.weight(.semibold))
                        .foregroundColor(.secondary)
                    Text(timeLabel(at))
                        .font(.body)
                        .foregroundColor(.secondary.opacity(0.7))
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(meal.displayName), 아직 기록 전")
        .accessibilityHint("두 번 탭하여 지금 기록")
    }

    @ViewBuilder
    private func thumbnail(_ record: MealRecord) -> some View {
        let size: CGFloat = 72
        // 원본 크기로 풀지 않고 칸 크기에 맞춰 작게, 메인 밖에서 푼다
        if let data = record.thumbnailImageData {
            MealThumbnail(id: record.id, data: data, maxPixel: size * 3, sticker: SettingsManager.shared.showsHomeSticker) { Color(.tertiarySystemBackground) }
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: 10))
        } else {
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(.tertiarySystemBackground))
                .frame(width: size, height: size)
                .overlay(
                    Image(systemName: isExercise ? "figure.run" : (record.ateAll ? "checkmark.circle.fill" : record.mealType.symbolName))
                        .scaledFont(size: 26)
                        .foregroundColor(isExercise ? .greens : (record.ateAll ? .greens : record.mealType.symbolColor.opacity(0.6)))
                )
        }
    }

    private func tag(_ text: LocalizedStringKey, system: String, color: Color) -> some View {
        HStack(spacing: 3) {
            Image(systemName: system)
                .scaledFont(size: 10)
            Text(text)
                .scaledFont(size: 17, weight: .medium)
        }
        .foregroundColor(color)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(color.opacity(0.12))
        .clipShape(Capsule())
    }

    private func timeLabel(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    // MARK: - 빈 상태

    private var emptyState: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: isExercise ? "figure.run.circle" : "fork.knife.circle")
                .font(.system(size: 56))
                .foregroundColor(.secondary.opacity(0.5))
            VStack(spacing: 6) {
                Text("아직 기록이 없어요")
                    .font(.title3.weight(.semibold))
                (isExercise
                     ? Text("운동한 순간을 사진으로 툭 남겨보세요.\n채워야 할 칸은 없어요.")
                     : Text("먹은 순간을 사진으로 툭 남겨보세요.\n채워야 할 칸은 없어요."))
                    .font(.body)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
            Spacer()
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
    }
}
