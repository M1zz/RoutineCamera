//
//  CalendarMetricCard.swift
//  RoutineCamera
//
//  달력에서 열량 · 몸무게 칩을 골랐을 때 달력 아래에 오는 카드: 그 달의 흐름을 그래프로 본다.
//  몸무게는 선(달의 첫 기록에서 마지막 기록까지 얼마나 바뀌었는지), 열량은 날마다의 막대와 적은 날 평균.
//  피드백 "달력에서 섭취와 체중을 골라 전체 변화를 보고 싶다" (2026-12-19). 누구나 쓴다.
//

import SwiftUI
import Charts
import RoutineCameraCore

struct CalendarMetricCard: View {
    enum Metric { case calories, weight }

    struct Point: Identifiable {
        let day: Date
        /// 열량은 kcal, 몸무게는 kg
        let value: Double
        var id: Date { day }
    }

    let metric: Metric
    /// 날짜 순, 그 달에 적은 날만
    let points: [Point]
    /// 그래프의 날짜 축 (그 달의 첫날 ... 다음 달 첫날)
    let domain: ClosedRange<Date>

    private let unit = WeightUnit.current

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            (metric == .weight
             ? Text("몸무게", comment: "Check-in row: body weight")
             : Text("열량", comment: "Label: rough calories of this meal"))
                .font(.headline)

            if points.isEmpty {
                (metric == .weight
                 ? Text("몸무게를 적으면 여기에 흐름이 그려져요.", comment: "Weight trend card: empty state")
                 : Text("열량을 적으면 여기에 흐름이 그려져요.", comment: "Calendar calorie chart: empty state"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                headline
                chart
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - 한 줄 요약

    @ViewBuilder private var headline: some View {
        switch metric {
        case .weight:
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let last = points.last {
                    Text(unit.text(last.value))
                        .font(.title2.weight(.semibold).monospacedDigit())
                }
                // 달의 첫 기록에서 마지막 기록까지 바뀐 양
                if let change = WeightSeries.change(in: points.map { WeightSeries.Point(day: $0.day, kg: $0.value) }) {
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
        case .calories:
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(MealRecord.caloriesLabel(average))
                    .font(.title2.weight(.semibold).monospacedDigit())
                Text("열량 (적은 날 평균)", comment: "Stat: average of the daily calorie totals on days the user noted calories")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var average: Int {
        Int((points.map(\.value).reduce(0, +) / Double(max(points.count, 1))).rounded())
    }

    // MARK: - 그래프

    private var chart: some View {
        Chart {
            switch metric {
            case .weight:
                ForEach(points) { point in
                    LineMark(x: .value("날짜", point.day, unit: .day), y: .value("몸무게", unit.display(point.value)))
                        .interpolationMethod(.monotone)
                    PointMark(x: .value("날짜", point.day, unit: .day), y: .value("몸무게", unit.display(point.value)))
                        .symbolSize(28)
                }
            case .calories:
                ForEach(points) { point in
                    BarMark(x: .value("날짜", point.day, unit: .day), y: .value("열량", point.value))
                        .foregroundStyle(Color.orange.opacity(0.75))
                }
                RuleMark(y: .value("평균", average))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .foregroundStyle(Color.secondary)
            }
        }
        .chartXScale(domain: domain)
        .chartYScale(domain: yDomain)
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: 7)) {
                AxisGridLine()
                AxisValueLabel(format: .dateTime.day())
            }
        }
        .frame(height: 150)
        .accessibilityLabel(metric == .weight
            ? Text("몸무게", comment: "Check-in row: body weight")
            : Text("열량", comment: "Label: rough calories of this meal"))
    }

    /// 몸무게는 값 둘레만 보여야 변화가 보인다. 열량은 0 부터.
    private var yDomain: ClosedRange<Double> {
        let values = points.map { metric == .weight ? unit.display($0.value) : $0.value }
        let low = values.min() ?? 0, high = values.max() ?? 0
        return metric == .weight ? (low - 1)...(high + 1) : 0...max(high * 1.1, 1)
    }
}
