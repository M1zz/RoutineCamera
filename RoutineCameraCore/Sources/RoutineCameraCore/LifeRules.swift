//
//  LifeRules.swift
//  RoutineCameraCore
//
//  가이드에 든 규칙표("영역 | 규칙")를 날마다 체크하는 스탬프로 바꾼다
//  (요청 "이런 생활을 기록하면서 해야 하는데 앱이 가이딩 해 주기를", 2026-12-05).
//
//  줄 하나가 스탬프 하나: 이름은 첫 칸, 내용은 둘째 칸. 내용에서 세 가지를 알아본다.
//  - 줄일 것인가 ("0잔" · "금식" · "주 1회 이하") — 참은 날에 찍는다
//  - 한 주에 며칠인가 ("주 5~6일" · "3 times a week") — 날마다가 아니라 이번 주 몇 번째인지 센다
//  - 몇 시인가 ("저녁 8시 이후 금식") — 그 시각에 알린다
//

import Foundation

public enum LifeRules {
    /// 규칙 스탬프의 아이디 머리. "custom-" 으로 시작해 직접 만든 스탬프처럼 이름을 적은 그대로 보인다.
    public static let idPrefix = Stamp.customPrefix + "rule-"

    /// 이름이 같으면 아이디도 같다 — 규칙표를 고쳐 다시 넣어도 지난 기록이 이어진다
    public static func id(forName name: String) -> String {
        var hasher = StableHasher()
        hasher.combine(name.lowercased().filter { !$0.isWhitespace })
        return idPrefix + String(UInt64(bitPattern: Int64(hasher.finalize())), radix: 16)
    }

    /// 표의 한 줄 → 스탬프
    /// - Parameter caution: 금지 · 줄이기 섹션(또는 🔴 · 🟡 줄)에 있던 줄인가
    public static func stamp(name rawName: String, detail rawDetail: String, caution: Bool = false) -> Stamp? {
        let name = String(cleanName(rawName).prefix(20))
        let detail = DietGuide.plain(rawDetail)
        guard !name.isEmpty, !detail.isEmpty else { return nil }
        let kind: Stamp.Kind = caution || isLess(name: name, detail: detail) ? .less : .more
        let weekly = kind == .more ? weeklyGoal(in: detail) : nil
        return Stamp(id: id(forName: name), symbol: symbol(name: name, detail: detail), name: name, kind: kind,
                     detail: detail, weeklyGoal: weekly?.lowerBound,
                     weeklyGoalMax: weekly.flatMap { $0.upperBound > $0.lowerBound ? $0.upperBound : nil },
                     remindAt: remindMinute(in: detail))
    }

    /// "고등어, 연어 (구이나 조림)" → "고등어, 연어"
    static func cleanName(_ text: String) -> String {
        var name = DietGuide.plain(text)
        while let open = name.firstIndex(where: { $0 == "(" || $0 == "（" }),
              let close = name[open...].firstIndex(where: { $0 == ")" || $0 == "）" }) {
            name.removeSubrange(open...close)
        }
        return name.trimmingCharacters(in: .whitespaces)
    }

    /// 내용의 첫 문장 — "밥 2/3공기, 잡곡. 면, 빵, 떡은 주 1회 이하" 의 뒤 문장은 그 줄 전체의 횟수가 아니다
    static func firstSentence(of detail: String) -> String {
        for mark in [". ", "。", "; "] {
            if let range = detail.range(of: mark) { return String(detail[..<range.lowerBound]) }
        }
        return detail
    }

    // MARK: 줄일 것

    private static let lessNames: Set<String> = ["술", "당", "담배"]
    private static let lessNameWords = ["음주", "알코올", "설탕", "야식", "흡연", "alcohol", "sugar", "smoking", "drinking"]
    private static let lessWords = ["금식", "금지", "금주", "금연", "끊", "안 먹", "안 마", "먹지", "마시지", "이하",
                                    "avoid", "never", "fasting", "quit", "zero", "none", "at most", "or less"]

    static func isLess(name: String, detail: String) -> Bool {
        let n = name.lowercased()
        if lessNames.contains(n) || lessNameWords.contains(where: n.contains) { return true }
        let first = firstSentence(of: detail).lowercased()
        if lessWords.contains(where: first.contains) || first.hasPrefix("no ") { return true }
        // 홀로 선 0: "0잔" · "디저트 0" (10분 · 0.5 는 아니다)
        return matches(#"(?<![\d.,/~])0(?![\d,/~]|\.\d)"#, in: first) != nil
    }

    // MARK: 한 주에 며칠

    /// "주 5~6일" → 5...6, "주 3회" → 3...3. 날마다(7)거나 "이하" 면 nil
    public static func weeklyGoal(in detail: String) -> ClosedRange<Int>? {
        let sentence = firstSentence(of: detail)
        let lower = sentence.lowercased()
        guard !["이하", "이내", "미만", "at most", "or less", "up to", "max"].contains(where: lower.contains) else { return nil }
        let patterns = [
            #"주\s*(\d)\s*(?:[~\-–—]\s*(\d))?\s*(?:일|회|번)"#,
            #"週\s*(\d)\s*(?:[~\-–—〜]\s*(\d))?\s*(?:日|回)"#,
            #"(?i)(\d)(?:\s*[~\-–—]\s*(\d))?\s*(?:x|times|days|sessions)?\s*(?:a|per|/|each)\s*(?:week|wk)"#,
        ]
        for pattern in patterns {
            guard let groups = matches(pattern, in: sentence), let low = groups[1].flatMap({ Int($0) }) else { continue }
            let high = groups[2].flatMap { Int($0) } ?? low
            // 아래 끝을 먼저 본다 — "주 8~9회" 처럼 7 을 넘으면 8...7 을 만들다 죽는다
            let lowest = min(low, high)
            guard lowest >= 1, lowest <= 6 else { return nil }
            return lowest...min(max(low, high), 7)
        }
        return nil
    }

    // MARK: 몇 시

    /// "저녁 8시 이후 금식" → 1200, "오전 7시 30분" → 450, "10:30 pm" → 1350. "7시간" 은 시각이 아니다
    public static func remindMinute(in detail: String) -> Int? {
        if let g = matches(#"(오전|오후|아침|저녁|밤|낮|새벽)?\s*(\d{1,2})시(?!간)(?:\s*(\d{1,2})분|\s*(반))?"#, in: detail),
           var hour = g[2].flatMap({ Int($0) }), hour <= 24 {
            let minute = g[3].flatMap { Int($0) } ?? (g[4] != nil ? 30 : 0)
            let marker = g[1] ?? ""
            let night = ["취침", "잠", "금식", "야식"].contains(where: detail.contains)
            if ["오후", "저녁", "밤", "낮"].contains(marker), hour < 12 {
                // "밤 1시" 는 새벽이다
                if !(marker == "밤" && hour <= 4) { hour += 12 }
            } else if marker.isEmpty, night, (6...11).contains(hour) {
                hour += 12
            }
            guard minute < 60 else { return nil }
            return (hour % 24) * 60 + minute
        }
        if let g = matches(#"(?i)\b(\d{1,2})(?::(\d{2}))?\s*(a\.?m\.?|p\.?m\.?)"#, in: detail),
           var hour = g[1].flatMap({ Int($0) }), (1...12).contains(hour) {
            let minute = g[2].flatMap { Int($0) } ?? 0
            let pm = (g[3] ?? "").lowercased().hasPrefix("p")
            hour = hour % 12 + (pm ? 12 : 0)
            guard minute < 60 else { return nil }
            return hour * 60 + minute
        }
        if let g = matches(#"(?<![\d:])([01]?\d|2[0-3]):([0-5]\d)(?![\d:])"#, in: detail),
           let hour = g[1].flatMap({ Int($0) }), let minute = g[2].flatMap({ Int($0) }) {
            return hour * 60 + minute
        }
        return nil
    }

    // MARK: 모양

    private static let exactSymbols: [String: String] = ["술": "🍺", "당": "🍬", "물": "💧", "잠": "😴", "밥": "🍚"]
    private static let symbolWords: [(words: [String], symbol: String)] = [
        (["음주", "알코올", "맥주", "alcohol", "drinking", "beer", "wine"], "🍺"),
        (["설탕", "당류", "디저트", "단 음료", "단것", "단 것", "sugar", "sweet", "dessert"], "🍬"),
        (["탄수", "잡곡", "공기", "carb", "rice", "grain"], "🍚"),
        (["식사 시간", "금식", "야식", "fasting", "meal tim", "late"], "🌙"),
        (["단백", "protein"], "🍗"),
        (["섬유", "채소", "야채", "나물", "fiber", "fibre", "vegetable", "veggie"], "🥬"),
        (["유산소", "달리기", "러닝", "조깅", "자전거", "수영", "cardio", "aerobic", "running", "run"], "🏃"),
        (["근력", "웨이트", "헬스", "strength", "weight", "lifting", "gym"], "🏋️"),
        (["수면", "취침", "sleep", "bedtime"], "😴"),
        (["수분", "water", "hydrat"], "💧"),
        (["걷기", "산책", "생활", "습관", "walk", "lifestyle", "habit", "steps"], "🚶"),
        (["과일", "fruit"], "🍎"),
        (["생선", "고등어", "연어", "fish", "salmon"], "🐟"),
        (["견과", "아몬드", "호두", "nut"], "🥜"),
        (["커피", "카페인", "coffee", "caffeine"], "☕️"),
        (["고기", "삼겹", "갈비", "가공육", "meat"], "🥩"),
        (["튀김", "fried"], "🍟"),
        (["운동", "exercise", "workout"], "💪"),
    ]

    /// 이름에서 먼저, 없으면 내용에서 고른다
    static func symbol(name: String, detail: String) -> String {
        let n = name.lowercased()
        if let exact = exactSymbols[n] { return exact }
        for text in [n, detail.lowercased()] {
            if let found = symbolWords.first(where: { $0.words.contains(where: text.contains) }) { return found.symbol }
        }
        return "✅"
    }

    // MARK: 정규식

    /// 첫 매치의 묶음들 (0 은 전체). 묶음이 비면 nil
    private static func matches(_ pattern: String, in text: String) -> [String?]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<match.numberOfRanges).map { index in
            Range(match.range(at: index), in: text).map { String(text[$0]) }
        }
    }
}

extension DietGuide {
    /// 가이드에 든 규칙 — 칸이 둘인 표의 줄마다 하나 (일정 · 하루 예시 섹션과 비교표는 뺀다)
    public var rules: [Stamp] {
        var found: [Stamp] = []
        for section in sections where section.kind != .schedule && section.kind != .plan {
            let sectionCaution = section.kind == .avoid || section.kind == .limit
            for case .table(let table) in section.blocks where !table.isComparison {
                for (index, row) in table.rows.enumerated() where row.count == 2 {
                    let grade = table.rowGrades[index]
                    let caution = grade.map { $0 == .avoid || $0 == .limit } ?? sectionCaution
                    guard let stamp = LifeRules.stamp(name: row[0], detail: row[1], caution: caution),
                          !found.contains(where: { $0.id == stamp.id }) else { continue }
                    found.append(stamp)
                }
            }
        }
        return found
    }
}
