//
//  SekkiWidget.swift
//  SekkiWidget (위젯 익스텐션 타깃)
//
//  홈 화면/잠금화면 위젯 — 오늘 챙긴 끼니(아침·점심·저녁 체크) + 앱 안 열고 "다 먹음" 원탭(인터랙티브 버튼).
//  오늘 식전만 찍어둔 끼니가 있으면 "○○ 먹는 중"으로 보여주고, 버튼이 그 기록을 마감한다.
//

import WidgetKit
import SwiftUI
import AppIntents
import RoutineCameraCore

struct SekkiEntry: TimelineEntry {
    let date: Date
    let todayCount: Int
    let inProgressMeal: String?   // 오늘 "먹는 중"인 끼니 (없으면 nil)
    var caredMeals: [String] = WidgetStateResolver.defaultCaredMeals  // 체크로 보여줄 끼니
    var recordedMeals: Set<String> = []                               // 오늘 기록한 끼니
    var snackCount = 0

    var isEating: Bool { inProgressMeal != nil }

    /// 화면에 보일 끼니 이름 — 간식1·2·3 은 "간식"
    static func displayName(_ meal: String) -> String {
        switch MealType(rawValue: meal) {
        case .breakfast: return String(localized: "아침", comment: "Meal name: breakfast")
        case .lunch:     return String(localized: "점심", comment: "Meal name: lunch")
        case .dinner:    return String(localized: "저녁", comment: "Meal name: dinner")
        case nil:        return meal
        default:         return String(localized: "간식", comment: "Meal name: snack")
        }
    }
    var caredDoneCount: Int { caredMeals.filter { recordedMeals.contains($0) }.count }
    var missingMeals: [String] { caredMeals.filter { !recordedMeals.contains($0) } }

    /// 잠금화면 한 줄/직사각 첫 줄에 쓰는 짧은 문구
    var shortLabel: String {
        if let meal = inProgressMeal {
            return String(localized: "\(Self.displayName(meal)) 먹는 중", comment: "Widget: currently eating this meal; argument is the meal name")
        }
        if missingMeals.isEmpty { return String(localized: "오늘 끼니 다 챙김", comment: "Widget: all of today's meals are logged") }
        let names = missingMeals.map(Self.displayName).joined(separator: "·")
        return String(localized: "남은 끼니 \(names)", comment: "Widget: meals not yet logged today; argument is a list of meal names")
    }

    /// VoiceOver 용 — 어떤 끼니를 챙겼고 무엇이 남았는지
    var mealsAccessibilityLabel: String {
        let done = caredMeals.filter { recordedMeals.contains($0) }.map(Self.displayName).joined(separator: ", ")
        let missing = missingMeals.map(Self.displayName).joined(separator: ", ")
        var parts = [done.isEmpty
                     ? String(localized: "오늘 챙긴 끼니 없음", comment: "Widget VoiceOver: no meals logged today")
                     : String(localized: "\(done) 챙김", comment: "Widget VoiceOver: these meals are logged; argument is a list of meal names")]
        if !missing.isEmpty {
            parts.append(String(localized: "\(missing) 기록 안 함", comment: "Widget VoiceOver: these meals are not logged; argument is a list of meal names"))
        }
        if snackCount > 0 {
            parts.append(String(localized: "간식 \(snackCount)번", comment: "Widget VoiceOver: number of snacks logged today"))
        }
        return parts.joined(separator: ", ")
    }
}

struct SekkiProvider: TimelineProvider {
    func placeholder(in context: Context) -> SekkiEntry {
        SekkiEntry(date: Date(), todayCount: 0, inProgressMeal: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (SekkiEntry) -> Void) {
        completion(entryNow())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SekkiEntry>) -> Void) {
        // 다음 갱신은 한 시간 뒤 또는 자정 중 이른 쪽 — 자정에 "오늘 N개"가 0으로 리셋돼야 한다.
        let now = Date()
        let nextHour = now.addingTimeInterval(3600)
        let midnight = Calendar.current.nextDate(after: now,
                                                 matching: DateComponents(hour: 0, minute: 0),
                                                 matchingPolicy: .nextTime) ?? nextHour
        completion(Timeline(entries: [entryNow()], policy: .after(min(nextHour, midnight))))
    }

    private func entryNow() -> SekkiEntry {
        let state = SekkiWidgetStore.currentState()
        return SekkiEntry(date: Date(),
                          todayCount: state.todayCount,
                          inProgressMeal: state.inProgressMeal,
                          caredMeals: state.caredMeals,
                          recordedMeals: state.recordedMeals,
                          snackCount: state.snackCount)
    }
}

/// 끼니 하나: 기록했으면 채운 체크, 안 했으면 빈 원. 이름은 본문 크기로 들어갈 때만 붙인다(→ MealCheckRow)
private struct MealCheckMark: View {
    let meal: String
    let done: Bool
    var showsName = true

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(done ? Color.green : Color.secondary.opacity(0.6))
            if showsName {
                Text(SekkiEntry.displayName(meal))
                    .font(.body.weight(done ? .semibold : .regular))
                    .foregroundStyle(done ? .primary : .secondary)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .frame(maxWidth: showsName ? nil : .infinity)
    }
}

/// 아침 · 점심 · 저녁 체크 한 줄. 이름이 긴 언어나 끼니가 많을 때는 글자를 줄이지 않고 이름을 뺀다(순서가 끼니를 말한다).
private struct MealCheckRow: View {
    let entry: SekkiEntry

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                ForEach(entry.caredMeals, id: \.self) { meal in
                    if meal != entry.caredMeals.first { Spacer(minLength: 6) }
                    MealCheckMark(meal: meal, done: entry.recordedMeals.contains(meal))
                }
            }
            HStack(spacing: 4) {
                ForEach(entry.caredMeals, id: \.self) { meal in
                    MealCheckMark(meal: meal, done: entry.recordedMeals.contains(meal), showsName: false)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.mealsAccessibilityLabel)
    }
}

struct SekkiWidgetEntryView: View {
    @Environment(\.widgetFamily) var family
    var entry: SekkiEntry

    var body: some View {
        switch family {
        case .accessoryCircular:
            // 잠금화면 원형 — 챙길 끼니 중 몇 끼를 챙겼는지 (먹는 중이면 모래시계)
            Gauge(value: Double(entry.caredDoneCount), in: 0...Double(max(entry.caredMeals.count, 1))) {
                Image(systemName: entry.isEating ? "hourglass" : "fork.knife")
            } currentValueLabel: {
                Text("\(entry.caredDoneCount)/\(entry.caredMeals.count)")
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .widgetAccessibilityLabel(entry.mealsAccessibilityLabel)

        case .accessoryInline:
            // 잠금화면 한 줄 — 버튼을 넣을 수 없으므로 상태만 (탭하면 앱 열림)
            Label(entry.shortLabel, systemImage: entry.isEating ? "hourglass" : "fork.knife")

        case .accessoryRectangular:
            // 잠금화면 직사각 — 상태 + 다 먹음 버튼
            // 글자를 줄이지 않는다. 체크에는 끼니 이름을 붙이지 않는다(남은 끼니는 상태 글이 말한다).
            // 상태 글이 길어 체크와 함께 들어가지 않는 언어에서는 체크를 빼고 글을 세 줄까지 쓴다
            HStack {
                ViewThatFits(in: .vertical) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.shortLabel)
                            .font(.headline)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 6) {
                            ForEach(entry.caredMeals, id: \.self) { meal in
                                Image(systemName: entry.recordedMeals.contains(meal) ? "checkmark.circle.fill" : "circle")
                                    .font(.body)
                                    .foregroundStyle(entry.recordedMeals.contains(meal) ? .primary : .secondary)
                            }
                        }
                    }
                    Text(entry.shortLabel)
                        .font(.headline)
                        .lineLimit(3)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(entry.shortLabel + ", " + entry.mealsAccessibilityLabel)
                Spacer(minLength: 4)
                Button(intent: LogAteAllWidgetIntent()) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title2)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("다 먹음 기록")
            }

        default: // systemSmall (홈 화면)
            let title = entry.inProgressMeal.map { String(localized: "\(SekkiEntry.displayName($0)) 먹는 중", comment: "Widget: currently eating this meal; argument is the meal name") }
                ?? String(localized: "오늘 식사", comment: "Widget title: today's meals")
            // 제목이 두 줄로 접혀도 들어가면 그대로, 가장 작은 위젯처럼 모자라면 한 줄로
            ViewThatFits(in: .vertical) {
                smallBody(title, titleLines: 2)
                smallBody(title, titleLines: 1)
            }
        }
    }

    private func smallBody(_ title: String, titleLines: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            // 제목이 주인공. 간식 수는 자리가 남을 때만, 긴 언어는 그림도 뺀다
            ViewThatFits(in: .horizontal) {
                if entry.snackCount > 0 {
                    smallHeader(title, showsIcon: true, showsSnack: true)
                }
                smallHeader(title, showsIcon: true, showsSnack: false)
                smallHeader(title, showsIcon: false, showsSnack: false, lines: titleLines)
            }
            // 아침·점심·저녁 — 챙긴 끼니는 체크, 아직 기록 안 한 끼니는 빈 원
            MealCheckRow(entry: entry)
            Spacer(minLength: 0)
            Button(intent: LogAteAllWidgetIntent()) {
                // 글이 긴 언어에서는 그림을 빼고, 그래도 길면 그림만 둔다
                ViewThatFits(in: .horizontal) {
                    ateAllLabel(showsIcon: true, showsText: true)
                    ateAllLabel(showsIcon: false, showsText: true)
                    ateAllLabel(showsIcon: true, showsText: false)
                }
                .font(.body)
                .padding(.vertical, 6)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity)
                .background(Color.green.opacity(0.2))
                .foregroundStyle(.green)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("다 먹음 기록")
        }
    }

    private func ateAllLabel(showsIcon: Bool, showsText: Bool) -> some View {
        HStack(spacing: 6) {
            if showsIcon {
                Image(systemName: "checkmark.circle.fill")
            }
            if showsText {
                Text("다 먹음")
                    .fontWeight(.semibold)
                    .lineLimit(1)
                    .fixedSize()
                Spacer(minLength: 0)
            }
        }
    }

    private func smallHeader(_ title: String, showsIcon: Bool, showsSnack: Bool, lines: Int = 1) -> some View {
        HStack(spacing: 6) {
            if showsIcon {
                Image(systemName: entry.isEating ? "hourglass" : "fork.knife")
                    .foregroundStyle(entry.isEating ? .orange : .secondary)
            }
            Text(title)
                .font(.headline)
                .lineLimit(lines)
                .fixedSize(horizontal: false, vertical: lines > 1)
            Spacer(minLength: 0)
            if showsSnack {
                Text("간식 \(entry.snackCount)")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
    }
}

private extension View {
    // 잠금화면 원형처럼 텍스트가 짧을 때 VoiceOver 문구를 보강
    func widgetAccessibilityLabel(_ label: String) -> some View {
        accessibilityElement(children: .ignore).accessibilityLabel(label)
    }
}

struct SekkiWidget: Widget {
    let kind = "SekkiWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SekkiProvider()) { entry in
            SekkiWidgetEntryView(entry: entry)
                // 자리가 정해진 위젯이라 글자가 더 커지면 '다 먹음' 버튼이 밀려 잘린다. 모든 글을 본문 크기 이상으로 두고 기본 크기에 묶는다
                .dynamicTypeSize(.large)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("세끼")
        .description("오늘 챙긴 끼니와 '다 먹음' 원탭")
        .supportedFamilies([.systemSmall, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

// MARK: - 제어 센터 · 잠금 화면 · 동작 버튼

/// 버튼 하나로 "다 먹음". 위젯 버튼과 같은 인텐트라 앱 없이 대기열에 쌓이고, 앱이 다음에 열릴 때 기록이 된다.
struct SekkiAteAllControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.ysoup.RoutineCamera.ateAllControl") {
            ControlWidgetButton(action: LogAteAllWidgetIntent()) {
                Label("다 먹음", systemImage: "checkmark.circle.fill")
            }
        }
        .displayName("다 먹음")
        .description("제어 센터, 잠금 화면, 동작 버튼에서 방금 먹은 끼니를 '다 먹음'으로 남겨요.")
    }
}
