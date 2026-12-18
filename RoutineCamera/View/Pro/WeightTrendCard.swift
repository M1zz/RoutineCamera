//
//  WeightTrendCard.swift
//  RoutineCamera
//
//  통계 ▸ 몸무게 흐름 (세끼 프로). 위는 몸무게 선, 아래는 같은 날짜 축에 그날 끼니 수와 운동한 날.
//  "먹은 것과 운동이 몸무게에 어떻게 이어지나" 를 한눈에 보게 한다 (피드백 2026-12-09).
//  세끼에 적은 값과 건강 앱 값을 함께 그린다 — 같은 날은 세끼 값.
//

import SwiftUI
import Charts
import RoutineCameraCore

struct WeightTrendCard: View {
    @ObservedObject var mealStore: MealRecordStore
    @ObservedObject private var habits = HabitStore.shared
    @ObservedObject private var health = HealthWeight.shared
    @State private var range: Range = .month

    enum Range: Int, CaseIterable, Identifiable {
        case month = 30, quarter = 90
        var id: Int { rawValue }
        var title: String {
            switch self {
            case .month: return String(localized: "30일", comment: "Weight chart range: last 30 days")
            case .quarter: return String(localized: "90일", comment: "Weight chart range: last 90 days")
            }
        }
    }

    private let unit = WeightUnit.current
    private var calendar: Calendar { .current }
    private var today: Date { calendar.startOfDay(for: Date()) }
    private var start: Date { calendar.date(byAdding: .day, value: -(range.rawValue - 1), to: today) ?? today }
    private var domain: ClosedRange<Date> { start...(calendar.date(byAdding: .day, value: 1, to: today) ?? today) }

    private var points: [WeightSeries.Point] {
        WeightSeries.merge(logs: habits.logs, health: health.byDay).filter { $0.day >= start }
    }

    private struct DayActivity: Identifiable {
        let day: Date
        let meals: Int
        let exercised: Bool
        var id: Date { day }
    }

    private var activity: [DayActivity] {
        (0..<range.rawValue).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { return nil }
            return DayActivity(day: day, meals: mealStore.dietMeals(for: day).count,
                               exercised: !mealStore.exerciseMeals(for: day).isEmpty)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("몸무게 흐름", comment: "Stats card title: body weight trend")
                    .font(.headline)
                Spacer()
                Picker(String(localized: "기간", comment: "Picker label: date range"), selection: $range) {
                    ForEach(Range.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }

            if points.isEmpty {
                Text("몸무게를 적으면 여기에 흐름이 그려져요.",
                     comment: "Weight trend card: empty state")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                summary
                weightChart
                activityChart
                legend
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(.systemBackground))
        .cornerRadius(16)
        .shadow(color: .black.opacity(0.05), radius: 5, y: 2)
    }

    @ViewBuilder private var summary: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let last = points.last {
                Text(unit.text(last.kg))
                    .font(.title2.weight(.semibold).monospacedDigit())
            }
            if let change = WeightSeries.change(in: points) {
                let shown = unit.display(abs(change)) * (change < 0 ? -1 : 1)
                Text(shown.formatted(.number.precision(.fractionLength(1)).sign(strategy: .always(includingZero: false)))
                     + " " + unit.symbol)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(change < 0
                        ? String(localized: "\(unit.text(abs(change))) 줄었어요", comment: "VoiceOver: weight went down by an amount over the selected range")
                        : String(localized: "\(unit.text(abs(change))) 늘었어요", comment: "VoiceOver: weight went up by an amount over the selected range"))
            }
        }
    }

    private var weightChart: some View {
        let values = points.map { unit.display($0.kg) }
        let low = (values.min() ?? 0) - 1, high = (values.max() ?? 0) + 1
        return Chart(points, id: \.day) { point in
            LineMark(x: .value("날짜", point.day, unit: .day), y: .value("몸무게", unit.display(point.kg)))
                .interpolationMethod(.monotone)
            PointMark(x: .value("날짜", point.day, unit: .day), y: .value("몸무게", unit.display(point.kg)))
                .symbolSize(points.count > 30 ? 12 : 28)
        }
        .chartXScale(domain: domain)
        .chartYScale(domain: low...high)
        .chartXAxis(.hidden)
        .frame(height: 140)
        .accessibilityLabel(Text("몸무게 흐름", comment: "Stats card title: body weight trend"))
    }

    /// 같은 날짜 축: 막대는 그날 기록한 끼니 수, 아래 점은 운동한 날
    private var activityChart: some View {
        Chart(activity) { day in
            if day.meals > 0 {
                BarMark(x: .value("날짜", day.day, unit: .day), y: .value("끼니", day.meals))
                    .foregroundStyle(Color.orange.opacity(0.7))
            }
            if day.exercised {
                PointMark(x: .value("날짜", day.day, unit: .day), y: .value("끼니", -0.8))
                    .symbol { Image(systemName: "figure.run").font(.system(size: 9, weight: .bold)).foregroundStyle(.green) }
            }
        }
        .chartXScale(domain: domain)
        .chartYScale(domain: -1.5...5)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: range == .month ? 7 : 30)) {
                AxisValueLabel(format: .dateTime.month(.defaultDigits).day())
            }
        }
        .frame(height: 64)
        .accessibilityHidden(true)
    }

    private var legend: some View {
        HStack(spacing: 14) {
            Label(String(localized: "기록한 끼니", comment: "Chart legend: meals logged that day"), systemImage: "fork.knife")
                .foregroundStyle(Color("OrangeText"))
            Label(String(localized: "운동한 날", comment: "Chart legend: days with a workout"), systemImage: "figure.run")
                .foregroundStyle(.green)
        }
        .font(.caption)
        .labelStyle(.titleAndIcon)
    }
}
