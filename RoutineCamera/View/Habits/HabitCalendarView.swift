//
//  HabitCalendarView.swift
//  RoutineCamera
//
//  달력으로 돌아보기: 먹은 날은 그날 사진으로 채워지고, 날마다 찍은 스탬프 · 물 · 카페인을 한 달 단위로 본다.
//  스탬프 하나를 고르면 그 스탬프를 찍은 날만 크게 보이고, 몇 번 · 며칠째인지 알려 준다.
//  열량 · 몸무게를 고르면 날마다 그 숫자가 보이고, 아래에 그 달의 흐름이 그래프로 온다 (누구나).
//  달력을 넘겨 먹은 사진을 보는 것은 모두 무료. 지난 달의 스탬프 · 물 · 카페인과 이어 온 날 수는 플러스(habitHistory).
//

import SwiftUI
import LeeoKit
import RoutineCameraCore

struct HabitCalendarView: View {
    @ObservedObject var mealStore: MealRecordStore
    @ObservedObject private var habits = HabitStore.shared
    @ObservedObject private var subscription = SubscriptionManager.shared
    @ObservedObject private var settings = SettingsManager.shared

    @State private var month = Calendar.current.dateInterval(of: .month, for: Date())?.start ?? Date()
    @State private var filter: Filter?
    @State private var selectedDay: SelectedDay?
    @State private var showingPaywall = false

    /// 달력에서 하나만 골라 보기
    private enum Filter: Hashable {
        case calories, weight, stamp(String)
        var stampID: String? { if case .stamp(let id) = self { id } else { nil } }
    }

    private struct SelectedDay: Identifiable {
        let date: Date
        var id: Date { date }
    }

    private var calendar: Calendar { .current }
    private var thisMonth: Date { calendar.dateInterval(of: .month, for: Date())?.start ?? Date() }
    private var historyUnlocked: Bool { subscription.allows(.habitHistory) }
    /// 이 달의 스탬프 · 물 · 카페인을 보여 줄지 — 이번 달은 누구나, 지난 달은 플러스
    private var showsHabits: Bool { historyUnlocked || month == thisMonth }
    private let cellHeight: CGFloat = 64
    private let unit = WeightUnit.current
    private var monthEnd: Date { calendar.date(byAdding: DateComponents(month: 1, day: -1), to: month) ?? month }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                monthHeader
                filterBar
                grid
                summary
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .leeoDepth(selectedDay != nil)   // 피사계 심도: 고른 날의 시트가 앞, 달력이 뒤
        .navigationTitle(Text("달력", comment: "Title: habit calendar"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selectedDay) { day in
            NavigationStack { HabitDayView(date: day.date, mealStore: mealStore, showsCheckIn: showsHabits) }
                .presentationDetents([.medium, .large])
        }
        .proPaywall(isPresented: $showingPaywall, lead: .habitHistory)
        #if DEBUG
        // 시뮬레이터 검증용: CALENDAR_MONTH_OFFSET_FOR_TEST=-1 이면 지난 달을 연다
        .onAppear {
            if let offset = ProcessInfo.processInfo.environment["CALENDAR_MONTH_OFFSET_FOR_TEST"].flatMap(Int.init) {
                shiftMonth(offset)
            }
            // CALENDAR_FILTER_FOR_TEST=weight | calories 이면 그 칩을 고른 채로 연다
            switch ProcessInfo.processInfo.environment["CALENDAR_FILTER_FOR_TEST"] {
            case "weight": filter = .weight
            case "calories": filter = .calories
            default: break
            }
            // CALENDAR_OPEN_DAY_FOR_TEST=2 이면 이틀 전 날을 연다
            if let back = ProcessInfo.processInfo.environment["CALENDAR_OPEN_DAY_FOR_TEST"].flatMap(Int.init),
               let day = calendar.date(byAdding: .day, value: -back, to: calendar.startOfDay(for: Date())) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { selectedDay = SelectedDay(date: day) }
            }
        }
        #endif
    }

    // MARK: - 달 넘기기

    private var monthHeader: some View {
        HStack {
            Button { shiftMonth(-1) } label: {
                Image(systemName: "chevron.backward")
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(Text("지난 달", comment: "VoiceOver: previous month"))

            Spacer()
            VStack(spacing: 2) {
                Text(month.formatted(.dateTime.year().month(.wide)))
                    .font(.headline)
                if !showsHabits {
                    ProBadge(feature: .habitHistory)
                        .onTapGesture { showingPaywall = true }
                }
            }
            Spacer()

            Button { shiftMonth(1) } label: {
                Image(systemName: "chevron.forward")
                    .frame(width: 44, height: 44)
            }
            .disabled(month >= thisMonth)
            .accessibilityLabel(Text("다음 달", comment: "VoiceOver: next month"))
        }
    }

    private func shiftMonth(_ delta: Int) {
        guard let next = calendar.date(byAdding: .month, value: delta, to: month), next <= thisMonth else { return }
        // 지난 달 스탬프가 잠겨 있으면 스탬프 하나만 보기는 풀고 넘어간다
        if !historyUnlocked && next != thisMonth && filter?.stampID != nil { filter = nil }
        withAnimation(.easeInOut(duration: 0.2)) { month = next }
    }

    // MARK: - 스탬프 고르기

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterChip(nil, label: String(localized: "전체", comment: "Calendar filter: all stamps"))
                // 열량은 적어 두기를 켠 사람, 몸무게는 한 번이라도 적은 사람에게만 — 안 쓰는 사람의 달력은 그대로
                if settings.recordCalories {
                    filterChip(.calories, label: "🔥 " + String(localized: "열량", comment: "Label: rough calories of this meal"))
                }
                if !habits.weightSeries.isEmpty {
                    filterChip(.weight, label: "⚖️ " + String(localized: "몸무게", comment: "Check-in row: body weight"))
                }
                ForEach(habits.stamps) { stamp in
                    filterChip(.stamp(stamp.id), label: "\(stamp.symbol) \(stamp.displayName)")
                }
            }
        }
        .scrollClipDisabled()
    }

    private func filterChip(_ id: Filter?, label: String) -> some View {
        let selected = filter == id
        return Button {
            if id?.stampID != nil && !showsHabits { showingPaywall = true; return }
            withAnimation(.snappy(duration: 0.2)) { filter = id }
        } label: {
            Text(label)
                .font(.body.weight(selected ? .semibold : .regular))
                .lineLimit(1)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .background(Capsule().fill(selected ? Color.accentColor : Color(.secondarySystemGroupedBackground)))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: - 달력 칸

    private var weekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    /// 이 달의 칸들. 첫 주 앞의 빈 칸은 nil.
    private var days: [Date?] {
        guard let range = calendar.range(of: .day, in: .month, for: month) else { return [] }
        let leading = (calendar.component(.weekday, from: month) - calendar.firstWeekday + 7) % 7
        let dates = range.compactMap { calendar.date(byAdding: .day, value: $0 - 1, to: month) }
        return Array(repeating: nil, count: leading) + dates.map { Optional($0) }
    }

    private var grid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)
        let weights = weightByDay
        return VStack(spacing: 6) {
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(Array(days.enumerated()), id: \.offset) { _, day in
                    if let day { dayCell(day, kg: weights[DayKey.string(from: day)]) } else { Color.clear.frame(height: cellHeight) }
                }
            }
        }
        .padding(10)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    /// 날짜 키 → 그날 몸무게 (세끼에 적은 값 + 건강 앱)
    private var weightByDay: [String: Double] {
        Dictionary(habits.weightSeries.map { (DayKey.string(from: $0.day), $0.kg) }) { _, last in last }
    }

    /// 그날 직접 적은 열량의 합 (열량 적어 두기를 켠 사람만)
    private func calories(on day: Date) -> Int? {
        guard settings.recordCalories else { return nil }
        return HabitStats.calorieTotal(of: Array(mealStore.dietMeals(for: day).values))
    }

    private func dayCell(_ day: Date, kg: Double?) -> some View {
        let calories = calories(on: day)
        let log = showsHabits ? habits.log(on: day) : DayLog()
        let isToday = calendar.isDateInToday(day)
        let isFuture = day > Date()
        let ateSomething = mealStore.dietMeals(for: day).values.contains { $0.isComplete }
        let shown = log.stamps.compactMap(habits.stamp(id:)).sorted { order($0) < order($1) }
        // 먹은 날은 그날 사진이 칸을 채운다 (스탬프 하나를 골라 볼 때는 그 스탬프만 보이게 사진을 뺀다)
        let cover = filter == nil ? mealStore.coverMeal(on: day) : nil
        let stampFilter = filter?.stampID
        // 열량 · 몸무게를 골라 볼 때 이 칸에 적을 숫자 (단위는 아래 그래프 카드에)
        let metric: String? = switch filter {
        case .calories?: calories.map { $0.formatted() }
        case .weight?: kg.map { unit.display($0).formatted(.number.precision(.fractionLength(0...1))) }
        default: nil
        }

        return Button {
            selectedDay = SelectedDay(date: day)
        } label: {
            VStack(spacing: 2) {
                Text("\(calendar.component(.day, from: day))")
                    .font(.footnote.weight(isToday ? .bold : .regular).monospacedDigit())
                    .foregroundStyle(isToday || cover != nil ? Color.white : (isFuture ? Color.secondary : Color.primary))
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(isToday ? Color.accentColor : Color.clear))
                    .shadow(color: .black.opacity(cover != nil && !isToday ? 0.6 : 0), radius: 2)

                if let stampFilter {
                    let stamped = log.stamps.contains(stampFilter)
                    Text(habits.stamp(id: stampFilter)?.symbol ?? "")
                        .font(.title3)
                        .opacity(stamped ? 1 : 0)
                } else if filter != nil {
                    Text(metric ?? " ")
                        .font(.system(size: 13, weight: .bold).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.horizontal, 2)
                        .frame(height: 26)
                } else {
                    Text(shown.prefix(3).map(\.symbol).joined())
                        .font(.caption2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(height: 14)
                    HStack(spacing: 2) {
                        if log.water > 0 { Image(systemName: "drop.fill").foregroundStyle(.water) }
                        if log.caffeine > 0 { Image(systemName: "cup.and.saucer.fill").foregroundStyle(.brown) }
                        if ateSomething && cover == nil { Circle().fill(Color.secondary.opacity(0.5)).frame(width: 4, height: 4) }
                    }
                    .font(.system(size: 7))
                    .frame(height: 8)
                }
            }
            .frame(maxWidth: .infinity, minHeight: cellHeight, alignment: .top)
            .padding(.top, 4)
            .background {
                if let cover, let data = cover.thumbnailImageData {
                    // 위아래를 살짝 어둡게 해 날짜와 스탬프가 사진 위에서도 읽히게 한다
                    MealThumbnail(id: cover.id, data: data, maxPixel: 200) { Color(.tertiarySystemFill) }
                        .overlay(LinearGradient(colors: [.black.opacity(0.35), .clear, .black.opacity(0.3)],
                                                startPoint: .top, endPoint: .bottom))
                } else {
                    if let stampFilter, log.stamps.contains(stampFilter) {
                        (habits.stamp(id: stampFilter)?.kind.color ?? .greens).opacity(0.15)
                    } else if metric != nil {
                        (filter == .calories ? Color.orange : Color.accentColor).opacity(0.15)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // 스탬프가 잠긴 지난 달에서도 열린다 — 사진을 남기지 못한 끼니를 그날 화면에서 바로 채울 수 있게
        .disabled(isFuture)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.formatted(.dateTime.month().day().weekday(.wide)))
        .accessibilityValue(accessibilityValue(log, ateSomething: ateSomething, kg: kg, calories: calories))
    }

    private func order(_ stamp: Stamp) -> Int {
        habits.stamps.firstIndex { $0.id == stamp.id } ?? Int.max
    }

    private func accessibilityValue(_ log: DayLog, ateSomething: Bool, kg: Double?, calories: Int?) -> String {
        var parts = log.stamps.compactMap(habits.stamp(id:)).map(\.displayName)
        if log.water > 0 { parts.append(String(localized: "물 \(log.water)잔", comment: "VoiceOver: glasses of water")) }
        if log.caffeine > 0 { parts.append(String(localized: "카페인 \(log.caffeine)잔", comment: "VoiceOver: caffeinated drinks")) }
        if ateSomething { parts.append(String(localized: "식사 기록 있음", comment: "VoiceOver: day has meal entries")) }
        if let kg { parts.append(WeightUnit.current.text(kg)) }
        if let calories { parts.append(MealRecord.caloriesLabel(calories)) }
        return parts.isEmpty ? String(localized: "기록 없음", comment: "VoiceOver: nothing recorded on this day") : parts.formatted()
    }

    // MARK: - 요약

    @ViewBuilder
    private var summary: some View {
        if let id = filter?.stampID, let stamp = habits.stamp(id: id) {
            stampSummary(stamp)
        } else if filter == .weight {
            CalendarMetricCard(metric: .weight, points: monthWeights.map { .init(day: $0.day, value: $0.kg) }, domain: monthDomain)
        } else if filter == .calories {
            CalendarMetricCard(metric: .calories, points: monthCalories, domain: monthDomain)
        } else {
            monthSummary
        }
    }

    private func stampSummary(_ stamp: Stamp) -> some View {
        let count = HabitStats.count(of: stamp.id, in: habits.logs, from: month, to: monthEnd)
        return VStack(alignment: .leading, spacing: 12) {
            Text("\(stamp.symbol) \(stamp.displayName)")
                .font(.headline)
            statRow(String(localized: "이번 달 찍은 날", comment: "Stat: days stamped in the shown month"),
                    value: String(localized: "\(count)일", comment: "Number of days"))
            if historyUnlocked {
                statRow(String(localized: "지금 이어 가는 날", comment: "Stat: current streak"),
                        value: String(localized: "\(HabitStats.currentStreak(of: stamp.id, in: habits.logs))일", comment: "Number of days"))
                statRow(String(localized: "가장 길게 이은 날", comment: "Stat: longest streak"),
                        value: String(localized: "\(HabitStats.longestStreak(of: stamp.id, in: habits.logs))일", comment: "Number of days"))
            } else {
                Button { showingPaywall = true } label: {
                    HStack {
                        Text("며칠째 이어 가는지 보기", comment: "Locked stat: see streaks")
                        Spacer()
                        ProBadge(feature: .habitHistory)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var monthSummary: some View {
        let monthLogs = habits.logs.filter { key, _ in
            guard showsHabits, let date = DayKey.date(from: key) else { return false }
            return date >= month && date <= monthEnd.addingTimeInterval(86_399)
        }.map(\.value)
        let stampCounts = (showsHabits ? habits.stamps : [])
            .map { ($0, HabitStats.count(of: $0.id, in: habits.logs, from: month, to: monthEnd)) }
            .filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }
        let waterDays = monthLogs.filter { $0.water > 0 }
        let caffeineDays = monthLogs.filter { $0.caffeine > 0 }
        let monthMeals = mealsInMonth
        let portions = HabitStats.portionCounts(of: monthMeals)
        let calorieNotes = settings.recordCalories ? HabitStats.calorieNoteCount(of: monthMeals) : 0
        let monthWeights = self.monthWeights
        let calorieAverage = settings.recordCalories ? HabitStats.calorieDayAverage(of: monthMeals, calendar: calendar) : nil
        let recordedDays = Set(monthMeals.filter(\.isComplete).map { calendar.startOfDay(for: $0.date) }).count

        return VStack(alignment: .leading, spacing: 12) {
            Text("이번 달", comment: "Summary card title: the shown month")
                .font(.headline)

            if recordedDays > 0 {
                statRow(String(localized: "기록한 날"), value: String(localized: "\(recordedDays)일", comment: "Number of days"))
            }
            if !showsHabits {
                // 지난 달의 스탬프 · 물 · 카페인은 플러스
                Button { showingPaywall = true } label: {
                    HStack {
                        Text(ProFeature.habitHistory.leeoTitle)
                            .multilineTextAlignment(.leading)
                        Spacer()
                        ProBadge(feature: .habitHistory)
                    }
                    .font(.body)
                }
                .buttonStyle(.plain)
            } else if recordedDays == 0 && stampCounts.isEmpty && waterDays.isEmpty && caffeineDays.isEmpty && portions.isEmpty && calorieNotes == 0 && monthWeights.isEmpty {
                Text("스탬프를 찍거나 물을 마실 때마다 여기에 모여요.", comment: "Calendar summary empty state")
                    .font(.body)
                    .foregroundStyle(.secondary)
            }

            ForEach(stampCounts, id: \.0.id) { stamp, count in
                statRow("\(stamp.symbol) \(stamp.displayName)", value: String(localized: "\(count)일", comment: "Number of days"))
            }
            if !waterDays.isEmpty {
                statRow(String(localized: "물 (기록한 날 평균)", comment: "Stat: average glasses of water on logged days"),
                        value: String(localized: "\(average(waterDays.map(\.water)))잔", comment: "Number of cups/glasses"))
            }
            if !caffeineDays.isEmpty {
                statRow(String(localized: "카페인 (기록한 날 평균)", comment: "Stat: average caffeinated drinks on logged days"),
                        value: String(localized: "\(average(caffeineDays.map(\.caffeine)))잔", comment: "Number of cups/glasses"))
            }
            if let first = monthWeights.first, let last = monthWeights.last {
                // 달의 첫 기록 → 마지막 기록. 한 번만 쟀으면 그 값만
                statRow(String(localized: "몸무게", comment: "Check-in row: body weight"),
                        value: monthWeights.count > 1
                            ? "\(WeightUnit.current.text(first.kg)) → \(WeightUnit.current.text(last.kg))"
                            : WeightUnit.current.text(last.kg))
            }
            if let calorieAverage {
                statRow(String(localized: "열량 (적은 날 평균)", comment: "Stat: average of the daily calorie totals on days the user noted calories"),
                        value: MealRecord.caloriesLabel(calorieAverage))
            }
            if calorieNotes > 0 {
                statRow(String(localized: "열량을 적은 끼니", comment: "Stat: number of meals with a calorie note this month"),
                        value: String(localized: "\(calorieNotes)끼", comment: "Number of meals"))
            }
            if !portions.isEmpty {
                Divider()
                Text("먹은 양", comment: "Stat group: how much was eaten")
                    .font(.body.weight(.semibold))
                ForEach(MealPortion.allCases, id: \.self) { portion in
                    if let count = portions[portion] {
                        statRow(portion.tagTitle, value: String(localized: "\(count)끼", comment: "Number of meals"))
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - 한 달의 열량 · 몸무게

    private var monthDomain: ClosedRange<Date> {
        month...(calendar.date(byAdding: .month, value: 1, to: month) ?? monthEnd)
    }

    private var monthWeights: [WeightSeries.Point] {
        habits.weightSeries.filter { $0.day >= month && $0.day <= monthEnd.addingTimeInterval(86_399) }
    }

    /// 열량을 적은 날마다 그날 합계
    private var monthCalories: [CalendarMetricCard.Point] {
        days.compactMap { $0 }.compactMap { day in
            calories(on: day).map { .init(day: day, value: Double($0)) }
        }
    }

    private var mealsInMonth: [MealRecord] {
        guard let range = calendar.range(of: .day, in: .month, for: month) else { return [] }
        return range.compactMap { calendar.date(byAdding: .day, value: $0 - 1, to: month) }
            .flatMap { mealStore.dietMeals(for: $0).values }
    }

    /// 소수점 한 자리 평균 (예: 6.5)
    private func average(_ values: [Int]) -> String {
        let value = Double(values.reduce(0, +)) / Double(max(values.count, 1))
        return value.formatted(.number.precision(.fractionLength(0...1)))
    }

    private func statRow(_ title: String, value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .fontWeight(.semibold)
                .monospacedDigit()
        }
        .font(.body)
        .accessibilityElement(children: .combine)
    }
}

/// 달력에서 고른 하루: 스탬프 · 잔 수를 고치고, 그날 끼니를 얼마나 먹었는지 보고,
/// 사진을 아직 남기지 않은 끼니는 여기서 바로 카메라 · 사진앨범으로 채운다.
struct HabitDayView: View {
    let date: Date
    @ObservedObject var mealStore: MealRecordStore
    /// 스탬프 · 물 · 카페인 카드를 보일지 (플러스가 아니면 지난 달에서는 끼니만 보인다)
    var showsCheckIn = true
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var settings = SettingsManager.shared

    private struct AddingMeal: Identifiable {
        let mealType: MealType
        var id: String { mealType.rawValue }
    }
    @State private var addingMeal: AddingMeal?
    @State private var addingPhotoType: MealPhotoView.PhotoType = .before

    private var meals: [MealRecord] {
        mealStore.dietMeals(for: date).values.filter(\.isComplete).sorted { $0.feedDate < $1.feedDate }
    }

    /// 홈과 같게, 사진이 덜 찍힌 끼니에 적은 열량도 더한다
    private var calorieTotal: Int? {
        guard SettingsManager.shared.recordCalories else { return nil }
        return HabitStats.calorieTotal(of: Array(mealStore.dietMeals(for: date).values))
    }

    /// 사진을 남길 수 있는 빈 끼니: 아침 · 점심 · 저녁, 간식을 쓰면 빈 간식 칸 하나.
    /// 오늘은 끼니 시각이 지난 것만 (아직 오지 않은 저녁을 미리 내밀지 않는다). 운동 모드에서는 식단 기록을 만들지 않으므로 없음.
    private var emptyMeals: [MealType] {
        guard settings.albumType == .diet else { return [] }
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: date)
        let today = calendar.startOfDay(for: Date())
        guard day <= today else { return [] }
        let recorded = mealStore.dietMeals(for: date)
        var candidates: [MealType] = [.breakfast, .lunch, .dinner]
        if settings.writeSnack, let snack = MealType.snacks.first(where: { recorded[$0]?.isComplete != true }) {
            candidates.append(snack)
        }
        let hour = calendar.component(.hour, from: Date())
        return candidates.filter { type in
            recorded[type]?.isComplete != true && (day < today || type.isSnack || type.typicalHour <= hour)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // 끼니가 먼저 — 날짜를 눌러 들어온 사람은 대개 그날 사진을 보거나 채우러 온다
                if !emptyMeals.isEmpty { addPhotoSection }

                if !meals.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("이날 먹은 끼니", comment: "Section: meals on this day")
                                .font(.body.weight(.semibold))
                            Spacer()
                            // 직접 적은 열량의 하루 합계 — 홈 날짜 줄과 같은 숫자 (켠 사람만, 적은 날만)
                            if let calorieTotal {
                                Label(MealRecord.caloriesLabel(calorieTotal), systemImage: "flame.fill")
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(Color("OrangeText"))
                            }
                        }
                        ForEach(meals) { meal in
                            HStack(spacing: 10) {
                                // 사진과 이름을 누르면 그 끼니를 크게 본다
                                NavigationLink {
                                    PhotoDetailView(date: meal.date, mealType: meal.mealType, mealRecord: meal,
                                                    mealStore: mealStore, embedInNavigation: false)
                                } label: {
                                    HStack(spacing: 10) {
                                        if let data = meal.thumbnailImageData {
                                            MealThumbnail(id: meal.id, data: data, maxPixel: 180) { Color(.tertiarySystemBackground) }
                                                .frame(width: 56, height: 56)
                                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                        }
                                        Text(meal.mealType.displayName)
                                    }
                                }
                                .buttonStyle(.plain)
                                Spacer()
                                PortionPicker(portion: meal.portion) { portion in
                                    mealStore.updatePortion(date: meal.date, mealType: meal.mealType, portion: portion)
                                }
                            }
                        }
                    }
                    .padding(14)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                }

                if showsCheckIn { DayCheckInCard(date: date, wrapsStamps: true) }
            }
            .padding(16)
        }
        .sheet(item: $addingMeal) { meal in
            // 지난 날은 이미 찍어 둔 사진을 고르는 일이 많아 사진앨범부터 연다
            CameraPickerView(date: date, mealType: meal.mealType, mealStore: mealStore,
                             selectedPhotoType: $addingPhotoType,
                             startsInAlbum: !Calendar.current.isDateInToday(date))
        }
        #if DEBUG
        // 시뮬레이터 검증용: OPEN_DAY_ADD_PHOTO_FOR_TEST=1 이면 첫 빈 끼니의 카메라 · 앨범을 바로 연다
        .onAppear {
            if ProcessInfo.processInfo.environment["OPEN_DAY_ADD_PHOTO_FOR_TEST"] == "1", let first = emptyMeals.first {
                addingMeal = AddingMeal(mealType: first)
            }
        }
        #endif
        .navigationTitle(date.formatted(.dateTime.month().day().weekday(.wide)))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(String(localized: "완료"), systemImage: "checkmark") { dismiss() }
            }
        }
    }

    /// 빈 끼니마다 한 줄 — 누르면 그 날짜 · 끼니로 카메라 · 사진앨범이 열린다
    private var addPhotoSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("사진 남기기", comment: "Section in a calendar day: meals on that day that have no photo yet, each with a button to add one")
                .font(.body.weight(.semibold))
            ForEach(emptyMeals, id: \.self) { type in
                Button {
                    addingPhotoType = .before
                    addingMeal = AddingMeal(mealType: type)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "camera.fill")
                            .font(.body)
                            .foregroundStyle(type.symbolColor)
                            .frame(width: 56, height: 56)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Color(.tertiarySystemBackground)))
                        Text(type.displayName)
                            .foregroundStyle(Color.primary)
                        Spacer()
                        Text("사진 추가")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("\(type.displayName) 사진 추가", comment: "VoiceOver: add a photo for this meal (e.g. 'Lunch photo'), in a calendar day"))
                .accessibilityAddTraits(.isButton)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

/// 얼마나 먹었는지 고르기 — 다 / 절반 / 조금. 고른 것을 다시 누르면 지운다.
struct PortionPicker: View {
    let portion: MealPortion?
    let change: (MealPortion?) -> Void

    var body: some View {
        HStack(spacing: 6) {
            ForEach(MealPortion.allCases, id: \.self) { option in
                let selected = option == portion
                Button {
                    change(selected ? nil : option)
                } label: {
                    Text(option.title)
                        .font(.body.weight(selected ? .semibold : .regular))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .foregroundStyle(selected ? Color.white : Color.primary)
                        .background(Capsule().fill(selected ? Color.accentColor : Color(.tertiarySystemBackground)))
                }
                .buttonStyle(.plain)
                .sensoryFeedback(.selection, trigger: selected)
                .accessibilityLabel(option.tagTitle)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}

/// 대략의 열량 적기 — 평소보다 열량이 높은 음식 · 간식을 먹었을 때만. 누르면 숫자를 적고, 비우면 지운다.
struct CalorieNoteButton: View {
    let calories: Int?
    /// 같은 음식에 지난번 직접 적은 열량 — 빈 칸을 열 때만 찾아 미리 채운다. 저장을 눌러야 기록된다
    var recall: () -> Int? = { nil }
    let change: (Int?) -> Void
    @State private var editing = false
    @State private var input = ""
    @State private var recalled = false

    var body: some View {
        Button {
            let remembered = calories == nil ? recall() : nil
            input = (calories ?? remembered).map(String.init) ?? ""
            recalled = remembered != nil
            editing = true
        } label: {
            Group {
                if let calories {
                    Text(MealRecord.caloriesLabel(calories))
                } else {
                    Image(systemName: "plus")
                }
            }
            .font(.body.weight(calories == nil ? .regular : .semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .foregroundStyle(calories == nil ? Color.primary : Color.white)
            .background(Capsule().fill(calories == nil ? Color(.tertiarySystemBackground) : Color.accentColor))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("열량", comment: "Label: rough calories of this meal"))
        .accessibilityValue(calories.map(MealRecord.caloriesLabel) ?? "")
        .alert(Text("열량", comment: "Label: rough calories of this meal"), isPresented: $editing) {
            TextField(String("kcal"), text: $input)
                .keyboardType(.numberPad)
            Button("저장") { change(MealRecord.calories(fromInput: input)) }
            if calories != nil {
                Button("지우기", role: .destructive) { change(nil) }
            }
            Button("취소", role: .cancel) {}
        } message: {
            if recalled {
                Text("지난번 같은 음식에 적은 숫자예요. 맞으면 저장하세요.", comment: "Calorie note alert: the field is prefilled with the number the user typed last time for the same food")
            } else {
                Text("평소보다 열량이 높은 음식이나 간식을 먹었을 때 대략 적어 둬요. 적은 열량은 하루씩 더해 보여 주고, 목표는 세지 않아요.")
            }
        }
    }
}

extension MealRecord {
    /// "650kcal" — 단위는 그 언어의 표기를 따른다
    nonisolated static func caloriesLabel(_ calories: Int) -> String {
        Measurement(value: Double(calories), unit: UnitEnergy.kilocalories)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided))
    }
}
