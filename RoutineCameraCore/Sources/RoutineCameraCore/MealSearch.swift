//
//  MealSearch.swift
//  RoutineCameraCore
//
//  기록에서 글자로 찾기. 앱 안 찾기 화면과 아이폰 검색(Spotlight) · Siri 가 같은 글자를 본다.
//

import Foundation

extension MealRecord {
    /// 찾을 때 보는 글자: 메모 · 찍은 곳 · 음식 이름.
    public var searchText: String {
        ([memo, place?.name] + (visionAnalysis?.foodItems ?? []))
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// 띄어 쓴 낱말이 모두 들어 있으면 찾은 것이다("김치 회사" → 회사에서 먹은 김치찌개). 빈 글은 모든 기록.
    /// - Parameter mealName: 화면에 보이는 끼니 이름 — "점심" 으로도 찾게 한다
    public func matches(_ query: String, mealName: String = "") -> Bool {
        let text = searchText + "\n" + mealName
        return query.split(whereSeparator: \.isWhitespace).allSatisfy { text.localizedStandardContains($0) }
    }
}
