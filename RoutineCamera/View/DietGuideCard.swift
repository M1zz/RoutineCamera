//
//  DietGuideCard.swift
//  RoutineCamera
//
//  홈 맨 위 한 장: 내 식단 가이드에서 지금 끼니에 챙길 것 한 줄과, 조심할 것 한 줄.
//  조심할 것은 그 끼니에 맞는 것이 없으면 날마다 돌아가며 하나씩 ("먼저 이것만" · 금지 · 줄이기).
//
//  ⚠️ 모달이 아니다. 목록 위에 얹힐 뿐이고, 닫으면 오늘 하루는 다시 뜨지 않는다.
//

import SwiftUI
import RoutineCameraCore

struct DietGuideCard: View {
    @ObservedObject private var store = DietGuideStore.shared
    @ObservedObject private var settings = SettingsManager.shared
    @AppStorage("dietGuide.hiddenOn") private var hiddenOn = ""   // 닫은 날 (DayKey)
    let open: () -> Void

    var body: some View {
        // 끼니가 바뀌면 카드도 바뀌게 — 1분마다 다시 본다
        SwiftUI.TimelineView(.everyMinute) { context in
            if let content = content(now: context.date) {
                card(content)
            }
        }
    }

    private struct Content {
        let meal: MealType?
        let main: DietGuide.Hint
        let caution: DietGuide.Hint?
    }

    private func content(now: Date) -> Content? {
        guard store.hasGuide, store.showsOnHome, settings.albumType == .diet,
              hiddenOn != DayKey.string(from: now) else { return nil }
        let meal = DietGuideClock.currentMeal(store: store, now: now)
        let hints = store.hints(for: meal)
        let daily = store.guide.reminder(forDayNumber: DietGuide.dayNumber(of: now))

        if let main = hints.first(where: { !$0.isCaution }) {
            let caution = hints.first(where: \.isCaution) ?? daily.flatMap { $0.text == main.text ? nil : $0 }
            return Content(meal: meal, main: main, caution: caution)
        }
        // 이 끼니에 맞는 줄이 없으면 오늘 기억할 것 하나만
        if let daily { return Content(meal: nil, main: daily, caution: nil) }
        return nil
    }

    private func card(_ content: Content) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Button(action: open) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: content.meal?.symbolName ?? "list.clipboard")
                        .font(.title3)
                        .foregroundStyle(content.meal?.symbolColor ?? Color.accentColor)
                        .frame(width: 28)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Group {
                            if let meal = content.meal {
                                Text("\(meal.displayName)에 챙길 것", comment: "Home card title from the diet guide; argument is the meal name (Breakfast, Lunch…)")
                            } else {
                                Text("오늘 기억할 것", comment: "Home card title from the diet guide when there is nothing for this meal")
                            }
                        }
                        .font(.headline)
                        Text(content.main.text)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                        if let caution = content.caution {
                            HintRow(hint: caution)
                                .foregroundStyle(caution.kind.tint)
                                .lineLimit(2)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text("내 식단 가이드를 열어요", comment: "Accessibility hint: opens the diet guide"))

            Button {
                withAnimation { hiddenOn = DayKey.string(from: Date()) }
            } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("오늘은 그만 보기", comment: "Home card close button: hide the diet guide card for today"))
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(.secondarySystemBackground)))
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }
}
