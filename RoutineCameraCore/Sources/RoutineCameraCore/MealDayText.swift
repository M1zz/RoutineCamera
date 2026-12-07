//
//  MealDayText.swift
//  RoutineCameraCore
//
//  하루 식사를 글 몇 줄로 — Siri · 단축어 '오늘 먹은 것' 이 돌려주는 값. 다른 앱(메모 · 일기)으로 그대로 넘어간다.
//  끼니 이름 · 시각 글은 앱이 정한다(이름은 화면 말, 시각은 기기 형식).
//

import Foundation

public enum MealDayText {
    /// 먹은 순서대로 한 줄에 한 끼: "점심 12:30 · 김치찌개 · 회사 앞". 끝나지 않은 기록(빈 칸)은 뺀다.
    public static func lines(_ records: [MealRecord], name: (MealType) -> String, time: (Date) -> String) -> String {
        records
            .filter(\.isComplete)
            .sorted { $0.sortDate < $1.sortDate }
            .map { record in
                let head = [name(record.mealType), record.capturedAt.map(time)].compactMap { $0 }.joined(separator: " ")
                let details = (record.visionAnalysis?.foodItems ?? []) + [record.memo, record.place?.name].compactMap { $0 }
                let parts = [head] + details
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                return parts.joined(separator: " · ")
            }
            .joined(separator: "\n")
    }
}
