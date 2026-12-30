//
//  StatisticsView.swift
//  RoutineCamera
//
//  Created by hyunho lee on 11/11/25.
//

import SwiftUI
import LeeoKit
import RoutineCameraCore

struct StatisticsView: View {
    @ObservedObject var mealStore: MealRecordStore
    /// 아이폰 듀오를 펴서 결과 쪽 판에 늘 서 있을 때는 닫을 것이 없다.
    var showsDone = true
    @Environment(\.dismiss) var dismiss
    @ObservedObject private var subscription = SubscriptionManager.shared
    @State private var showingBeforeAfterComparison = false
    @State private var showingPaywall = false
    @State private var paywallLead: ProFeature = .insights

    // 자세한 통계(전후 비교·자주 먹은 음식)는 세끼 프로
    private var insightsUnlocked: Bool { subscription.allows(.insights) }

    private var navigationTitle: String {
        SettingsManager.shared.albumType == .exercise
            ? String(localized: "운동 통계", comment: "Stats screen title (workouts album)")
            : String(localized: "식단 통계", comment: "Stats screen title (meals album)")
    }

    // MARK: - 카드 (아이폰 한 줄 · Mac 여러 단이 같은 카드를 쓴다)

    private var isDiet: Bool { SettingsManager.shared.albumType == .diet }

    // Before/After 비교 버튼 (식단 모드에서만)
    @ViewBuilder private var beforeAfterCard: some View {
        if isDiet {
            BeforeAfterComparisonButton(isLocked: !insightsUnlocked) {
                if insightsUnlocked {
                    showingBeforeAfterComparison = true
                } else {
                    paywallLead = .insights
                    showingPaywall = true
                }
            }
        }
    }

    // 식사 속도 — 천천히 먹는 습관 (식단 모드에서만)
    @ViewBuilder private var paceCard: some View {
        if isDiet { MealPaceCard(mealStore: mealStore) }
    }

    // 식사별 통계 (식단 모드에서만)
    @ViewBuilder private var mealTypeCard: some View {
        if isDiet { MealTypeStatsView(mealStore: mealStore) }
    }

    // 음식 소비 통계 (식단 모드에서만)
    @ViewBuilder private var foodCard: some View {
        if isDiet {
            if insightsUnlocked {
                FoodConsumptionStatsView(mealStore: mealStore)
            } else {
                ProLockedStatsCard(title: "자주 먹은 음식",
                                   detail: "이번 주, 이번 달에 많이 먹은 음식을 모아 봐요.") {
                    paywallLead = .insights
                    showingPaywall = true
                }
            }
        }
    }

    // 몸무게 흐름 — 식사 · 운동과 나란히 (세끼 프로. 몸무게 적기는 무료)
    @ViewBuilder private var weightCard: some View {
        if subscription.allows(.weightTrend) {
            WeightTrendCard(mealStore: mealStore)
        } else {
            ProLockedStatsCard(title: "몸무게 흐름",
                               detail: "몸무게가 바뀌는 모습을 식사, 운동 기록과 나란히 봐요.",
                               feature: .weightTrend) {
                paywallLead = .weightTrend
                showingPaywall = true
            }
        }
    }

    // 기록 꺼내 보기 — 지도 · 주간 리포트 · PDF · 사진 한꺼번에 저장 (세끼 프로)
    private var proToolsCard: some View {
        ProToolsCard(mealStore: mealStore) { feature in
            paywallLead = feature
            showingPaywall = true
        }
    }

    /// 아이폰: 위에서 아래로 한 줄
    private var phoneColumn: some View {
        VStack(spacing: 16) {
            // 컷의 호흡: 쌓인 숫자 → 배지 → 나머지 순서로 드러난다
            StreakAndGoalView(mealStore: mealStore).leeoStagger(0)
            AchievementsSectionView().leeoStagger(1)
            Group {
                beforeAfterCard
                paceCard
                weightCard
                WeeklyStatsView(mealStore: mealStore)
                MonthlyStatsView(mealStore: mealStore)
                mealTypeCard
                foodCard
                proToolsCard
            }
            .leeoStagger(2)
        }
    }

    /// Mac: 지난 기록을 돌아보는 화면이다. 맨 위에 쌓인 숫자, 그 아래 두 단 —
    /// 왼쪽은 흐름(이번 주 · 이번 달 · 식사 속도), 오른쪽은 무엇을 먹었나와 꺼내 보는 도구.
    private var macDashboard: some View {
        VStack(spacing: 16) {
            StreakAndGoalView(mealStore: mealStore)
            HStack(alignment: .top, spacing: 16) {
                VStack(spacing: 16) {
                    WeeklyStatsView(mealStore: mealStore)
                    MonthlyStatsView(mealStore: mealStore)
                    paceCard
                    weightCard
                    AchievementsSectionView()
                }
                .frame(maxWidth: .infinity)
                VStack(spacing: 16) {
                    mealTypeCard
                    foodCard
                    beforeAfterCard
                    proToolsCard
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(maxWidth: 1080)
        .frame(maxWidth: .infinity)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                Group {
                    if Platform.isMac { macDashboard } else { phoneColumn }
                }
                .padding(.horizontal, Platform.isMac ? 20 : 12)
                .padding(.vertical, 16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if showsDone {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("완료", systemImage: "checkmark") {
                            dismiss()
                        }
                    }
                }
            }
            .sheet(isPresented: $showingBeforeAfterComparison) {
                BeforeAfterComparisonView(mealStore: mealStore)
            }
            .proPaywall(isPresented: $showingPaywall, lead: paywallLead)
        }
    }
}

/// 세끼 프로 기능 네 가지로 들어가는 카드. 잠겨 있으면 누를 때 그 기능을 앞세운 결제 안내를 연다.
struct ProToolsCard: View {
    @ObservedObject var mealStore: MealRecordStore
    @ObservedObject private var subscription = SubscriptionManager.shared
    let onLocked: (ProFeature) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("기록 꺼내 보기")
                .font(.headline)
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 4)
            ForEach(ProFeature.recordTools, id: \.self) { feature in
                if feature != ProFeature.recordTools.first { Divider().padding(.leading, 52) }
                row(feature)
            }
        }
        .background(Color(.systemBackground))
        .cornerRadius(16)
        .shadow(color: .black.opacity(0.05), radius: 5, y: 2)
    }

    @ViewBuilder
    private func row(_ feature: ProFeature) -> some View {
        if subscription.allows(feature) {
            NavigationLink { ProToolScreen(feature: feature, mealStore: mealStore) } label: { label(feature, locked: false) }
                .buttonStyle(.plain)
        } else {
            Button { onLocked(feature) } label: { label(feature, locked: true) }
                .buttonStyle(.plain)
        }
    }

    private func label(_ feature: ProFeature, locked: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: feature.leeoIcon)
                .font(.title3)
                .foregroundStyle(.gochujang)
                .frame(width: 28)
            Text(feature.leeoTitle)
                .foregroundColor(.primary)
            Spacer()
            if locked { ProBadge(feature: feature) }
            Image(systemName: "chevron.forward")
                .font(.footnote.weight(.semibold))
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .contentShape(Rectangle())
    }

}

/// 프로 기능 화면 하나 (통계 카드 · 주간 리포트 알림이 함께 쓴다)
struct ProToolScreen: View {
    let feature: ProFeature
    @ObservedObject var mealStore: MealRecordStore

    var body: some View {
        switch feature {
        case .mealMap:      MealMapView(mealStore: mealStore)
        case .weeklyReport: WeeklyReportView(mealStore: mealStore)
        case .pdfExport:    MealExportView(kind: .pdf, mealStore: mealStore)
        case .bulkSave:     MealExportView(kind: .photos, mealStore: mealStore)
        default:            EmptyView()
        }
    }
}

// 주간 통계 뷰
struct WeeklyStatsView: View {
    @ObservedObject var mealStore: MealRecordStore

    // "3끼 기준 달성률" 대신 "며칠 기록했나 / 몇 번 남겼나"를 긍정적으로 센다.
    // days = 이번 주 한 번이라도 기록한 날, meals = 총 기록 수, daysSoFar = 오늘까지 지난 날 수
    private var weeklyStats: (days: Int, meals: Int, daysSoFar: Int) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let startOfWeek = calendar.date(from: calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: Date()))!
        let isExerciseMode = SettingsManager.shared.albumType == .exercise

        var days = 0, meals = 0, daysSoFar = 0
        for day in 0..<7 {
            guard let date = calendar.date(byAdding: .day, value: day, to: startOfWeek) else { continue }
            if calendar.startOfDay(for: date) <= today { daysSoFar += 1 }
            let dayMeals = mealStore.getMeals(for: date)
            let count = isExerciseMode
                ? ((dayMeals[.breakfast]?.isComplete ?? false) ? 1 : 0)
                : dayMeals.values.filter { $0.isComplete }.count
            meals += count
            if count > 0 { days += 1 }
        }
        return (days, meals, max(daysSoFar, 1))
    }

    var body: some View {
        let stats = weeklyStats
        return VStack(alignment: .leading, spacing: 12) {
            Text("이번 주 기록")
                .font(.title3)
                .fontWeight(.bold)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            VStack(alignment: .leading, spacing: 8) {
                Text("\(stats.days)일")
                    .font(.title2)
                    .fontWeight(.bold)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)

                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color(.systemGray5))
                            .frame(height: 12)

                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.accentColor)
                            .frame(width: geometry.size.width * CGFloat(Double(stats.days) / Double(stats.daysSoFar)), height: 12)
                    }
                }
                .frame(height: 12)

                Text(SettingsManager.shared.albumType == .exercise
                     ? String(localized: "이번 주 \(stats.meals)번 기록했어요", comment: "Weekly stats: workouts logged this week")
                     : String(localized: "이번 주 \(stats.meals)끼 기록했어요", comment: "Weekly stats: meals logged this week"))
                    .font(.body)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("이번 주 기록")
            .accessibilityValue("\(stats.days)일 기록, 총 \(stats.meals)회")
        }
        .padding(16)
        .background(Color(.systemBackground))
        .cornerRadius(16)
        .shadow(color: .black.opacity(0.05), radius: 5, y: 2)
    }
}

// 월간 통계 뷰
struct MonthlyStatsView: View {
    @ObservedObject var mealStore: MealRecordStore

    // 주간과 동일 철학: 달성률(%)이 아니라 "이번 달 며칠·몇 번 기록"을 센다.
    private var monthlyStats: (days: Int, meals: Int, daysSoFar: Int) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let range = calendar.range(of: .day, in: .month, for: Date())!
        let startOfMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: Date()))!
        let isExerciseMode = SettingsManager.shared.albumType == .exercise

        var days = 0, meals = 0, daysSoFar = 0
        for day in 0..<range.count {
            guard let date = calendar.date(byAdding: .day, value: day, to: startOfMonth) else { continue }
            if calendar.startOfDay(for: date) <= today { daysSoFar += 1 }
            let dayMeals = mealStore.getMeals(for: date)
            let count = isExerciseMode
                ? ((dayMeals[.breakfast]?.isComplete ?? false) ? 1 : 0)
                : dayMeals.values.filter { $0.isComplete }.count
            meals += count
            if count > 0 { days += 1 }
        }
        return (days, meals, max(daysSoFar, 1))
    }

    var body: some View {
        let stats = monthlyStats
        return VStack(alignment: .leading, spacing: 12) {
            Text("이번 달 기록")
                .font(.title3)
                .fontWeight(.bold)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            VStack(alignment: .leading, spacing: 8) {
                Text("\(stats.days)일")
                    .font(.title2)
                    .fontWeight(.bold)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)

                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color(.systemGray5))
                            .frame(height: 12)

                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.greens)
                            .frame(width: geometry.size.width * CGFloat(Double(stats.days) / Double(stats.daysSoFar)), height: 12)
                    }
                }
                .frame(height: 12)

                Text(SettingsManager.shared.albumType == .exercise
                     ? String(localized: "이번 달 \(stats.meals)번 기록했어요", comment: "Monthly stats: workouts logged this month")
                     : String(localized: "이번 달 \(stats.meals)끼 기록했어요", comment: "Monthly stats: meals logged this month"))
                    .font(.body)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("이번 달 기록")
            .accessibilityValue("\(stats.days)일 기록, 총 \(stats.meals)회")
        }
        .padding(16)
        .background(Color(.systemBackground))
        .cornerRadius(16)
        .shadow(color: .black.opacity(0.05), radius: 5, y: 2)
    }
}

// 식사별 통계 뷰
struct MealTypeStatsView: View {
    @ObservedObject var mealStore: MealRecordStore

    // 기록률(%)·신호등 색을 없애고 "이번 달 몇 번 남겼나"만 센다.
    // ratio는 막대 길이용(오늘까지 지난 날 기준)이지 사용자에게 %로 보여주지 않는다.
    private func getMealTypeStats(mealType: MealType) -> (recorded: Int, daysSoFar: Int, ratio: Double) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let startOfMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: Date()))!
        let range = calendar.range(of: .day, in: .month, for: Date())!

        var recorded = 0, daysSoFar = 0
        for day in 0..<range.count {
            guard let date = calendar.date(byAdding: .day, value: day, to: startOfMonth) else { continue }
            if calendar.startOfDay(for: date) <= today { daysSoFar += 1 }
            if let meal = mealStore.getMeals(for: date)[mealType], meal.isComplete {
                recorded += 1
            }
        }
        let denom = max(daysSoFar, 1)
        return (recorded, denom, min(Double(recorded) / Double(denom), 1.0))
    }

    /// 한 줄 = 한 끼니. 간식1 · 2 · 3… 은 저장용 구분이라 화면에서는 "간식" 한 줄로 모은다
    /// (예전엔 똑같은 "간식" 줄이 셋 나왔다).
    private var rows: [(meal: MealType, recorded: Int, ratio: Double)] {
        var rows = [MealType.breakfast, .lunch, .dinner].map { meal -> (meal: MealType, recorded: Int, ratio: Double) in
            let stats = getMealTypeStats(mealType: meal)
            return (meal, stats.recorded, stats.ratio)
        }
        let snacks = MealType.snacks.map { getMealTypeStats(mealType: $0) }
        let snackCount = snacks.reduce(0) { $0 + $1.recorded }
        let days = max(snacks.first?.daysSoFar ?? 1, 1)
        rows.append((.snack1, snackCount, min(Double(snackCount) / Double(days), 1.0)))
        return rows
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("식사별 기록 (이번 달)")
                .font(.title3)
                .fontWeight(.bold)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            ForEach(rows, id: \.meal) { row in
                let mealType = row.meal

                HStack(spacing: 12) {
                    // 끼니마다 제 색 동그라미 — 글자를 읽기 전에 어느 끼니인지 보인다
                    Image(systemName: mealType.symbolName)
                        .font(.body.weight(.semibold))
                        .foregroundColor(.white)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(mealType.symbolColor))

                    VStack(spacing: 6) {
                        HStack {
                            Text(mealType.displayName)
                                .font(.headline)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                            Spacer()
                            Text("\(row.recorded)번")
                                .fontWeight(.semibold)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }

                        GeometryReader { geometry in
                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(.systemGray5))
                                    .frame(height: 8)

                                // 신호등(빨강/주황/초록) 대신 식사 고유색으로 중립 표시
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(mealType.symbolColor.opacity(0.7))
                                    .frame(width: geometry.size.width * CGFloat(row.ratio), height: 8)
                            }
                        }
                        .frame(height: 8)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(mealType.displayName)
                .accessibilityValue("이번 달 \(row.recorded)번 기록")
            }
        }
        .padding(16)
        .background(Color(.systemBackground))
        .cornerRadius(16)
        .shadow(color: .black.opacity(0.05), radius: 5, y: 2)
    }
}

// 연속 기록 및 목표 뷰
struct StreakAndGoalView: View {
    @ObservedObject var mealStore: MealRecordStore

    private var currentStreak: Int { mealStore.getCurrentStreak() }
    private var totalDays: Int { mealStore.getTotalRecordedDays() }

    // 회복 프레임: 끊김을 실패로 두지 않고 '다시 시작'을 격려하는 한 줄
    // 3일 넘게 이어지는 중이면 위 숫자가 이미 말하므로 한 줄을 더 얹지 않는다
    private var encouragement: String? {
        if totalDays == 0 {
            return String(localized: "오늘 한 끼만 남겨도 시작이에요 🌱", comment: "Stats encouragement: no records yet")
        } else if currentStreak == 0 {
            return String(localized: "괜찮아요. 한 끼만 남기면 다시 이어져요 🌱", comment: "Stats encouragement: streak broken")
        } else if currentStreak < 3 {
            return String(localized: "좋아요, 다시 이어가는 중이에요", comment: "Stats encouragement: short streak")
        } else {
            return nil
        }
    }

    var body: some View {
        VStack(spacing: 14) {
            // 연속 기록 + 누적 기록일
            HStack(spacing: 20) {
                VStack(spacing: 8) {
                    HStack(spacing: 4) {
                        Text("🔥")
                            .font(.title)
                        Text("\(currentStreak)")
                            .font(.system(size: 36, weight: .bold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                    }
                    Text("현재 연속")
                        .font(.body)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("현재 연속 기록")
                .accessibilityValue("\(currentStreak)일")

                Divider()
                    .frame(height: 60)

                // '최고 연속'(경쟁·리셋되는 숫자) 대신 절대 줄지 않는 누적 기록일
                VStack(spacing: 8) {
                    HStack(spacing: 4) {
                        Text("📸")
                            .font(.title)
                        Text("\(totalDays)")
                            .font(.system(size: 36, weight: .bold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                    }
                    Text("기록한 날")
                        .font(.body)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("지금까지 기록한 날")
                .accessibilityValue("\(totalDays)일")
            }

            // 회복 프레임: 끊겨도 자책 없이 다시 시작하도록 격려
            if let encouragement {
                Text(encouragement)
                    .font(.body)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(16)
        .background(Color(.systemBackground))
        .cornerRadius(16)
        .shadow(color: .black.opacity(0.05), radius: 5, y: 2)
    }
}

// 업적 섹션 뷰
struct AchievementsSectionView: View {
    @StateObject private var achievementManager = AchievementManager.shared
    @State private var showingAllAchievements = false

    private var unlockedCount: Int {
        achievementManager.achievements.filter { $0.isUnlocked }.count
    }

    private var recentAchievements: [Achievement] {
        achievementManager.achievements
            .filter { $0.isUnlocked }
            .sorted { ($0.unlockedDate ?? Date.distantPast) > ($1.unlockedDate ?? Date.distantPast) }
            .prefix(3)
            .map { $0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("업적")
                    .font(.title3)
                    .fontWeight(.bold)
                Spacer()
                Text("\(unlockedCount)/\(achievementManager.achievements.count)")
                    .font(.body)
                    .foregroundColor(.secondary)
            }

            // 진행도 바
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(.systemGray5))
                        .frame(height: 12)

                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.gochujang)
                        .frame(width: geometry.size.width * CGFloat(unlockedCount) / CGFloat(achievementManager.achievements.count), height: 12)
                }
            }
            .frame(height: 12)

            // 최근 달성 업적
            if !recentAchievements.isEmpty {
                VStack(spacing: 8) {
                    ForEach(recentAchievements) { achievement in
                        HStack {
                            Text(achievement.icon)
                                .font(.title2)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(achievement.title)
                                    .font(.body)
                                    .fontWeight(.semibold)
                                Text(achievement.description)
                                    .font(.body)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                        }
                        .padding(8)
                        .background(Color(.systemGray6))
                        .cornerRadius(8)
                    }
                }
            }

            Button(action: {
                showingAllAchievements = true
            }) {
                Text("모든 업적 보기")
                    .font(.body)
                    .foregroundColor(.accentColor)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
        }
        .padding(16)
        .background(Color(.systemBackground))
        .cornerRadius(16)
        .shadow(color: .black.opacity(0.05), radius: 5, y: 2)
        .sheet(isPresented: $showingAllAchievements) {
            AllAchievementsView()
        }
    }
}

// 모든 업적 뷰
struct AllAchievementsView: View {
    @StateObject private var achievementManager = AchievementManager.shared
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(achievementManager.achievements) { achievement in
                        HStack(spacing: 12) {
                            Text(achievement.icon)
                                .font(.system(size: 40))
                                .opacity(achievement.isUnlocked ? 1.0 : 0.3)

                            VStack(alignment: .leading, spacing: 4) {
                                Text(achievement.title)
                                    .font(.headline)
                                    .foregroundColor(achievement.isUnlocked ? .primary : .secondary)

                                Text(achievement.description)
                                    .font(.body)
                                    .foregroundColor(.secondary)

                                if let date = achievement.unlockedDate {
                                    Text(date, style: .date)
                                        .font(.body)
                                        .foregroundColor(.greens)
                                }
                            }

                            Spacer()

                            if achievement.isUnlocked {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(.greens)
                                    .font(.title3)
                                    .accessibilityHidden(true)
                            } else {
                                Image(systemName: "lock.fill")
                                    .foregroundColor(.gray)
                                    .font(.title3)
                                    .accessibilityHidden(true)
                            }
                        }
                        .padding(16)
                        .background(Color(.systemBackground))
                        .cornerRadius(12)
                        .shadow(color: .black.opacity(0.05), radius: 3, y: 1)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(achievement.isUnlocked
                            ? String(localized: "\(achievement.title), 달성함", comment: "VoiceOver: achievement name, unlocked")
                            : String(localized: "\(achievement.title), 잠김", comment: "VoiceOver: achievement name, locked"))
                        .accessibilityValue(achievement.description)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("모든 업적")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("완료", systemImage: "checkmark") {
                        dismiss()
                    }
                }
            }
        }
    }
}

// Before/After 비교 버튼
struct BeforeAfterComparisonButton: View {
    var isLocked = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.title3)
                Text("Before/After 비교")
                    .font(.headline)
                Spacer()
                if isLocked {
                    ProBadge(feature: .insights)
                }
                Image(systemName: "chevron.forward")
                    .foregroundColor(.secondary)
            }
            .padding(16)
            .background(Color(.systemBackground))
            .foregroundColor(.primary)
            .cornerRadius(16)
            .shadow(color: .black.opacity(0.05), radius: 5, y: 2)
        }
    }
}

// Before/After 비교 뷰
struct BeforeAfterComparisonView: View {
    @ObservedObject var mealStore: MealRecordStore
    @Environment(\.dismiss) var dismiss
    @State private var selectedPeriod: ComparisonPeriod = .oneWeek

    enum ComparisonPeriod: String, CaseIterable {
        case oneWeek = "1주 전"
        case twoWeeks = "2주 전"
        case oneMonth = "1개월 전"

        /// 화면에 보이는 이름 (rawValue 는 식별용)
        var title: String {
            switch self {
            case .oneWeek: return String(localized: "1주 전", comment: "Comparison period: one week ago")
            case .twoWeeks: return String(localized: "2주 전", comment: "Comparison period: two weeks ago")
            case .oneMonth: return String(localized: "1개월 전", comment: "Comparison period: one month ago")
            }
        }

        var daysAgo: Int {
            switch self {
            case .oneWeek: return 7
            case .twoWeeks: return 14
            case .oneMonth: return 30
            }
        }
    }

    private func getMealsForDate(_ date: Date) -> [MealType: MealRecord] {
        mealStore.getMeals(for: date)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // 기간 선택
                    Picker("기간", selection: $selectedPeriod) {
                        ForEach(ComparisonPeriod.allCases, id: \.self) { period in
                            Text(period.title).tag(period)
                        }
                    }
                    .pickerStyle(SegmentedPickerStyle())
                    .padding(.horizontal)

                    let beforeDate = Calendar.current.date(byAdding: .day, value: -selectedPeriod.daysAgo, to: Date())!
                    let todayDate = Date()
                    // 옆으로 돌리기: 기간을 바꾸면 바뀌는 것(그날 · 비교 숫자)만 그 차례 쪽에서 들어온다
                    let periodIndex = ComparisonPeriod.allCases.firstIndex(of: selectedPeriod) ?? 0

                    // Before
                    ComparisonDayView(
                        title: String(localized: "Before (\(selectedPeriod.title))", comment: "Comparison card title: the earlier day, e.g. Before (1 week ago)"),
                        date: beforeDate,
                        meals: getMealsForDate(beforeDate)
                    )
                    .leeoPan(periodIndex)

                    // After (오늘)
                    ComparisonDayView(
                        title: String(localized: "After (오늘)", comment: "Comparison card title: today"),
                        date: todayDate,
                        meals: getMealsForDate(todayDate)
                    )

                    // 통계 비교
                    ComparisonStatsView(
                        mealStore: mealStore,
                        beforeDate: beforeDate,
                        afterDate: todayDate
                    )
                    .leeoPan(periodIndex)
                }
                .padding(.vertical)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Before/After 비교")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("완료", systemImage: "checkmark") {
                        dismiss()
                    }
                }
            }
        }
    }
}

// 비교 날짜 뷰
struct ComparisonDayView: View {
    let title: String
    let date: Date
    let meals: [MealType: MealRecord]

    private var dateFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("MMMdEEE")
        return formatter
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                Text(dateFormatter.string(from: date))
                    .font(.body)
                    .foregroundColor(.secondary)
            }

            // 끼니 6칸을 3열로 — 한 줄에 100pt 고정 6칸을 늘어놓으면 화면 밖으로 잘렸다
            // 세 번 넘게 먹은 간식은 남긴 것만 뒤에 붙인다
            let extraSnacks = MealType.snacks.dropFirst(3).filter { meals[$0]?.isComplete == true }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 12) {
                ForEach(MealType.standardCases + extraSnacks, id: \.self) { mealType in
                    VStack(spacing: 6) {
                        Color(.systemGray6)
                            .aspectRatio(1, contentMode: .fit)
                            .overlay {
                                if let meal = meals[mealType], meal.isComplete {
                                    if let photoData = meal.thumbnailImageData {
                                        MealThumbnail(id: meal.id, data: photoData, maxPixel: 300) { Color(.systemGray6) }
                                    } else {
                                        Text("📷")
                                            .scaledFont(size: 32)
                                    }
                                } else {
                                    Text("기록 없음")
                                        .font(.body)
                                        .foregroundColor(.secondary)
                                        .multilineTextAlignment(.center)
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 12))

                        Text(mealType.displayName)
                            .font(.body)
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .padding(16)
        .background(Color(.systemBackground))
        .cornerRadius(16)
        .shadow(color: .black.opacity(0.05), radius: 5, y: 2)
        .padding(.horizontal)
    }
}

// 통계 비교 뷰
struct ComparisonStatsView: View {
    @ObservedObject var mealStore: MealRecordStore
    let beforeDate: Date
    let afterDate: Date

    private func getWeeklyRecordCount(from date: Date) -> Int {
        let calendar = Calendar.current
        var count = 0

        for i in 0..<7 {
            if let checkDate = calendar.date(byAdding: .day, value: -i, to: date) {
                let meals = mealStore.getMeals(for: checkDate)
                count += meals.values.filter { $0.isComplete }.count
            }
        }

        return count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("주간 기록 비교")
                .font(.headline)

            HStack {
                VStack(spacing: 8) {
                    Text("Before")
                        .font(.body)
                        .foregroundColor(.secondary)
                    Text("\(getWeeklyRecordCount(from: beforeDate))")
                        .font(.title)
                        .fontWeight(.bold)
                    Text("기록")
                        .font(.body)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)

                Image(systemName: "arrow.forward")
                    .foregroundColor(.accentColor)
                    .font(.title2)

                VStack(spacing: 8) {
                    Text("After")
                        .font(.body)
                        .foregroundColor(.secondary)
                    Text("\(getWeeklyRecordCount(from: afterDate))")
                        .font(.title)
                        .fontWeight(.bold)
                        .foregroundColor(.accentColor)
                    Text("기록")
                        .font(.body)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
            }

            let difference = getWeeklyRecordCount(from: afterDate) - getWeeklyRecordCount(from: beforeDate)
            if difference > 0 {
                Text("✨ \(difference)회 더 기록했어요!")
                    .font(.body)
                    .foregroundColor(.greens)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 8)
            } else if difference < 0 {
                Text("💪 조금만 더 힘내세요!")
                    .font(.body)
                    .foregroundColor(.gochujang)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 8)
            } else {
                Text("동일한 기록을 유지하고 있어요")
                    .font(.body)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 8)
            }
        }
        .padding(16)
        .background(Color(.systemBackground))
        .cornerRadius(16)
        .shadow(color: .black.opacity(0.05), radius: 5, y: 2)
        .padding(.horizontal)
    }
}

// 음식 소비 통계 뷰
struct FoodConsumptionStatsView: View {
    @ObservedObject var mealStore: MealRecordStore
    @State private var selectedPeriod: ConsumptionPeriod = .week

    enum ConsumptionPeriod: String, CaseIterable {
        case week = "이번 주"
        case month = "이번 달"

        /// 화면에 보이는 이름 (rawValue 는 식별용)
        var title: String {
            switch self {
            case .week: return String(localized: "이번 주", comment: "Period picker: this week")
            case .month: return String(localized: "이번 달", comment: "Period picker: this month")
            }
        }
    }

    // 기간별 음식 데이터 가져오기 (음식별 식사 횟수)
    private func getFoodConsumption(period: ConsumptionPeriod) -> [(food: String, mealCount: Int)] {
        let calendar = Calendar.current
        let today = Date()
        let startDate: Date

        switch period {
        case .week:
            startDate = calendar.date(from: calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: today))!
        case .month:
            startDate = calendar.date(from: calendar.dateComponents([.year, .month], from: today))!
        }

        // 각 음식이 어떤 식사들에서 나왔는지 추적
        var foodToMeals: [String: Set<String>] = [:] // "음식명": Set(["2025-11-19-breakfast", "2025-11-19-lunch", ...])

        for record in mealStore.records {
            // 기간 내의 기록만 처리
            guard record.date >= startDate, record.date <= today else { continue }

            // Vision 분석이 있고 음식 항목이 있는 경우만 처리
            if let analysis = record.visionAnalysis, !analysis.foodItems.isEmpty {
                // 고유 식사 ID 생성 (날짜-식사타입)
                let mealId = "\(DayKey.string(from: record.date))-\(record.mealType.rawValue)"

                // 이 식사의 모든 음식 태그에 대해
                for food in analysis.foodItems {
                    if foodToMeals[food] == nil {
                        foodToMeals[food] = []
                    }
                    // 이 음식이 이 식사에 포함되어 있음을 기록
                    foodToMeals[food]?.insert(mealId)
                }
            }
        }

        // 음식별 식사 횟수로 변환 및 정렬 (많이 먹은 순서대로)
        let result = foodToMeals.map { (food: $0.key, mealCount: $0.value.count) }
            .sorted { $0.mealCount > $1.mealCount }

        return result
    }

    private var foodConsumption: [(food: String, mealCount: Int)] {
        getFoodConsumption(period: selectedPeriod)
    }

    private var totalMealsWithAnalysis: Int {
        let calendar = Calendar.current
        let today = Date()
        let startDate: Date

        switch selectedPeriod {
        case .week:
            startDate = calendar.date(from: calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: today))!
        case .month:
            startDate = calendar.date(from: calendar.dateComponents([.year, .month], from: today))!
        }

        return mealStore.records.filter { record in
            record.date >= startDate &&
            record.date <= today &&
            record.visionAnalysis != nil &&
            !record.visionAnalysis!.foodItems.isEmpty
        }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 제목과 기간 선택을 위아래로 — 옆에 두면 좁은 화면에서 제목이 "음식 소…" 로 잘렸다
            Text("자주 먹은 음식")
                .font(.title3)
                .fontWeight(.bold)
            Picker("기간", selection: $selectedPeriod) {
                ForEach(ConsumptionPeriod.allCases, id: \.self) { period in
                    Text(period.title).tag(period)
                }
            }
            .pickerStyle(SegmentedPickerStyle())

            if foodConsumption.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "fork.knife.circle")
                        .font(.system(size: 48))
                        .foregroundColor(.secondary)
                    Text("분석된 음식 데이터가 없습니다")
                        .font(.body)
                        .foregroundColor(.secondary)
                    Text("식사 사진을 촬영하고 분석하면\n먹은 음식들을 여기서 확인할 수 있어요")
                        .font(.body)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            } else {
                VStack(spacing: 4) {
                    Text("총 \(totalMealsWithAnalysis)개 식사 분석됨")
                        .font(.body)
                        .foregroundColor(.secondary)
                    Text("\(foodConsumption.count)가지 음식 섭취")
                        .font(.body)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 8)

                Divider()

                // 음식 목록 (상위 10개만 표시)
                VStack(spacing: 10) {
                    ForEach(Array(foodConsumption.prefix(10).enumerated()), id: \.element.food) { index, item in
                        HStack {
                            // 순위
                            Text("#\(index + 1)")
                                .font(.body)
                                .fontWeight(.bold)
                                // 메달 바탕 위 글자 — 바탕이 밝아지는 다크 모드에선 어두운 글자
                                .foregroundColor(.onGochujang)
                                .frame(width: 28, height: 28)
                                .background(
                                    Circle()
                                        .fill(index < 3 ?
                                            (index == 0 ? Color.barley : index == 1 ? Color.gray : Color.yolk) :
                                            Color.accentColor
                                        )
                                )

                            // 음식명
                            Text(item.food)
                                .font(.body)
                                .lineLimit(1)

                            Spacer()

                            // 식사 횟수
                            // 숫자와 단위를 한 문구로 — 영어는 1 meal / 2 meals 로 단위가 숫자를 따라간다
                            Text("\(item.mealCount)끼")
                                .font(.body)
                                .fontWeight(.bold)
                                .foregroundColor(.accentColor)
                        }
                        .padding(.vertical, 4)
                    }
                }

                if foodConsumption.count > 10 {
                    Text("외 \(foodConsumption.count - 10)가지 더 있음")
                        .font(.body)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.top, 8)
                }
            }
        }
        .padding(16)
        .background(Color(.systemBackground))
        .cornerRadius(16)
        .shadow(color: .black.opacity(0.05), radius: 5, y: 2)
    }
}

// MARK: - 세끼 프로 잠금 표시

/// 작은 "프로" 표시
struct ProBadge: View {
    let feature: ProFeature

    var body: some View {
        Label(feature.tierName, systemImage: "crown.fill")
            .font(.body.weight(.semibold))
            .foregroundColor(.gochujang)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.gochujang.opacity(0.15)))
            .accessibilityLabel(Text("세끼 \(feature.tierName) 기능", comment: "VoiceOver: badge for a paid tier feature (tier name)"))
    }
}

/// 잠긴 통계 카드 — 누르면 세끼 프로 안내
struct ProLockedStatsCard: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    var feature: ProFeature = .insights
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title)
                        .font(.headline)
                    Spacer()
                    ProBadge(feature: feature)
                }
                Text(detail)
                    .font(.body)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Color(.systemBackground))
            .foregroundColor(.primary)
            .cornerRadius(16)
            .shadow(color: .black.opacity(0.05), radius: 5, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("두 번 탭하면 세끼 \(feature.tierName) 안내를 엽니다", comment: "VoiceOver hint: opens the paywall for a tier (tier name)"))
    }
}
