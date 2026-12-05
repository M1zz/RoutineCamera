//
//  DietGuide.swift
//  RoutineCameraCore
//
//  내 식단 가이드: 의사 · 영양사에게 받은 "먹지 말 것 · 줄일 것 · 챙겨 먹을 것" 을 붙여 넣어 두면
//  앱이 기억해 두고 끼니마다 알려 준다 (피드백 "내가 먹어야 하는 걸 잊지 않게", 2026-12-02).
//
//  사람마다 받은 글의 모양이 다르다. 마크다운(## 제목 · - 목록 · | 표 | · **굵게**)을 알아보되,
//  아무 표시 없이 줄마다 쓴 글도 그대로 보인다. 원문은 고치지 않고 늘 원문에서 다시 읽는다.
//

import Foundation

public struct DietGuide: Equatable, Sendable {
    /// 맨 위 제목 (# 하나만 있고 그 아래 ## 들이 있을 때)
    public var title: String?
    public var sections: [Section]

    public init(title: String? = nil, sections: [Section]) {
        self.title = title
        self.sections = sections
    }

    /// 섹션의 성격 — 제목의 낱말 · 이모지로 알아본다. 화면의 색 · 아이콘과 알림에 쓸 줄을 고르는 데 쓴다.
    public enum Kind: String, Sendable, CaseIterable {
        case avoid      // 🚫 금지
        case limit      // ⬇️ 줄이기
        case eat        // ✅ 드세요
        case plan       // 🍽️ 하루 예시
        case schedule   // 📅 일정
        case warning    // ⚠️ 흔한 실수 · 주의
        case other
    }

    public struct Section: Equatable, Sendable, Identifiable {
        public var id: Int
        /// 화면에 보일 제목 (앞의 이모지는 뺀다 — 아이콘을 따로 그린다). 첫 제목 앞의 글이면 빈 문자열
        public var title: String
        public var kind: Kind
        /// 제목 앞에 붙어 있던 이모지 ("🐔 닭" → "🐔"). 알아본 성격이 없을 때 아이콘으로 쓴다
        public var emoji: String?
        public var blocks: [Block]
    }

    public enum Block: Equatable, Sendable {
        /// **매일** 처럼 굵은 글씨만 있는 줄, 또는 섹션보다 깊은 ### 제목
        case subheading(String)
        /// - 목록 한 줄
        case item(Item)
        /// **먼저 이것만**: … 처럼 굵은 머리말로 시작하는 문단 — 눈에 띄게 보여 준다
        case callout(Item)
        /// 그 밖의 문단 한 줄
        case text(String)
        /// > 인용 · 💡 도움말 — 본문과 떨어진 덧붙임 상자
        case note(String)
        case table(Table)
    }

    public struct Item: Equatable, Sendable {
        /// 굵은 머리말 (인라인 마크다운 그대로). 없으면 nil
        public var label: String?
        /// 머리말 뒤의 글 (인라인 마크다운 그대로)
        public var text: String
        /// "**단 음료**: 탄산음료" 처럼 머리말 뒤에 쌍점이 있었는지
        public var hasColon: Bool
        /// 줄 앞의 🟢 · 🟡 · 🔴 (자주 · 가끔 · 피하기). 없으면 nil
        public var grade: Kind?
        /// 번호 목록의 번호 ("1.")
        public var marker: String?

        public init(label: String?, text: String, hasColon: Bool, grade: Kind? = nil, marker: String? = nil) {
            self.label = label
            self.text = text
            self.hasColon = hasColon
            self.grade = grade
            self.marker = marker
        }

        /// 알림 · 홈 카드에 쓸 한 줄 (마크다운 기호 없이)
        public var plainText: String {
            let body = DietGuide.plain(text)
            guard let label else { return body }
            let head = DietGuide.plain(label)
            if body.isEmpty { return head }
            return hasColon ? "\(head): \(body)" : "\(head) \(body)"
        }
    }

    public struct Table: Equatable, Sendable {
        /// 머리글 줄 (구분선 |---| 이 없으면 빈 배열)
        public var headers: [String]
        public var rows: [[String]]
        /// 줄마다의 🟢 · 🟡 · 🔴 — "| 🟢 | 가슴살 | …" 의 등급 칸은 rows · headers 에서 빼고 여기에 둔다
        public var rowGrades: [Kind?]
        /// 칸마다의 등급 — "| 🟢 좋은 조리법 | 🔴 피할 조리법 |" 처럼 머리글에 붙은 것 (머리글에서는 뺀다)
        public var columnGrades: [Kind?]

        public init(headers: [String], rows: [[String]], rowGrades: [Kind?]? = nil, columnGrades: [Kind?]? = nil) {
            self.headers = headers
            self.rows = rows
            self.rowGrades = rowGrades ?? Array(repeating: nil, count: rows.count)
            self.columnGrades = columnGrades ?? Array(repeating: nil, count: headers.count)
        }

        /// 칸마다 좋고 나쁨을 나눈 비교표인가 (줄 등급은 없고 머리글에 등급이 있다)
        public var isComparison: Bool {
            rowGrades.allSatisfy { $0 == nil } && columnGrades.contains { $0 != nil }
        }

        /// 그 줄을 한 줄 글로 (알림 · 홈 카드용)
        public func plainLine(_ index: Int) -> String {
            rows[index].map(DietGuide.plain).filter { !$0.isEmpty }.joined(separator: " · ")
        }
    }

    public var isEmpty: Bool {
        sections.allSatisfy(\.blocks.isEmpty)
    }
}

// MARK: - 읽기

extension DietGuide {
    public static func parse(_ source: String) -> DietGuide {
        let lines = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }

        // 섹션을 나눌 제목 깊이: 가장 얕은 제목. 단, 맨 처음에 # 이 하나뿐이고 아래에 더 깊은 제목이 있으면 그건 문서 제목이다
        let headings = lines.compactMap(heading(in:))
        var title: String?
        var sectionLevel = headings.map(\.level).min() ?? 1
        if let first = headings.first, first.level == sectionLevel,
           headings.filter({ $0.level == sectionLevel }).count == 1,
           let deeper = headings.map(\.level).filter({ $0 > sectionLevel }).min() {
            title = first.text
            sectionLevel = deeper
        }

        var sections: [Section] = []
        var current = Section(id: 0, title: "", kind: .other, blocks: [])
        var tableLines: [String] = []
        var titleConsumed = false
        var lastWasQuote = false
        var spacedTableStart = false

        func flushTable() {
            guard !tableLines.isEmpty else { return }
            // 탭으로 된 표에는 구분선이 없다 — 첫 줄이 머리글처럼 생겼으면("영역 | 규칙") 머리글로 본다
            if spacedTableStart, tableLines.count >= 3, looksLikeHeader(cells(of: tableLines[0])) {
                tableLines.insert("|---|", at: 1)
            }
            spacedTableStart = false
            if let table = table(from: tableLines) { current.blocks.append(.table(table)) }
            tableLines.removeAll()
        }

        func startSection(_ text: String) {
            flushTable()
            if !current.blocks.isEmpty || !current.title.isEmpty { sections.append(current) }
            current = Section(id: sections.count, title: displayTitle(text), kind: kind(ofTitle: text),
                              emoji: leadingEmoji(text), blocks: [])
        }

        for rawLine in lines {
            var line = rawLine
            // > 인용: 이어진 줄은 한 상자로 묶는다
            let isQuote = line.hasPrefix(">")
            if isQuote {
                line = line.drop { $0 == ">" || $0 == " " }.description
                if line.isEmpty { continue }
                if lastWasQuote, case .note(let previous)? = current.blocks.last {
                    current.blocks[current.blocks.count - 1] = .note(previous + "\n" + line)
                } else {
                    flushTable()
                    current.blocks.append(.note(line))
                }
                lastWasQuote = true
                continue
            }
            lastWasQuote = false

            if line.hasPrefix("|") {
                tableLines.append(line)
                continue
            }
            // 표 계산 앱 · 메모에서 복사한 표: 칸 사이가 탭(또는 빈칸 여러 개)이다
            if heading(in: line) == nil, bulletBody(line) == nil, let cells = spacedCells(of: line) {
                if tableLines.isEmpty { spacedTableStart = true }
                tableLines.append("| " + cells.joined(separator: " | ") + " |")
                continue
            }
            flushTable()
            if line.isEmpty || isRule(line) { continue }
            // 틀에서 아직 안 채운 "- " 줄
            if ["-", "*", "+", "•", "·", "1.", "- [ ]"].contains(line) { continue }

            if let h = heading(in: line) {
                if title != nil, !titleConsumed, h.level < sectionLevel {
                    titleConsumed = true
                    continue
                }
                if h.level <= sectionLevel {
                    startSection(h.text)
                } else {
                    current.blocks.append(.subheading(plain(h.text)))
                }
                continue
            }

            if let bullet = bulletBody(line) {
                var parsed = item(from: bullet.body)
                parsed.marker = bullet.marker
                current.blocks.append(.item(parsed))
                continue
            }

            // 💡 도움말 한 줄
            if let first = line.unicodeScalars.first, ["💡", "ℹ", "📌", "📝"].contains(String(first)) {
                current.blocks.append(.note(line))
                continue
            }

            if let bold = boldOnly(line) {
                current.blocks.append(.subheading(bold))
                continue
            }

            let parsed = item(from: line)
            if parsed.label != nil, parsed.hasColon, parsed.grade == nil {
                current.blocks.append(.callout(parsed))
            } else {
                current.blocks.append(.text(line))
            }
        }
        flushTable()
        if !current.blocks.isEmpty || !current.title.isEmpty { sections.append(current) }

        // 아이디는 화면의 ForEach 용 — 순서대로 다시 매긴다
        for index in sections.indices { sections[index].id = index }
        return DietGuide(title: title.map(plain), sections: sections)
    }

    // MARK: 줄 하나 알아보기

    static func heading(in line: String) -> (level: Int, text: String)? {
        guard line.hasPrefix("#") else { return nil }
        let hashes = line.prefix { $0 == "#" }
        guard hashes.count <= 6 else { return nil }
        let rest = line.dropFirst(hashes.count)
        guard rest.first == " " else { return nil }
        var text = rest.trimmingCharacters(in: .whitespaces)
        while text.hasSuffix("#") { text.removeLast() }
        text = text.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        return (hashes.count, text)
    }

    private static func isRule(_ line: String) -> Bool {
        let compact = line.replacingOccurrences(of: " ", with: "")
        guard compact.count >= 3, let first = compact.first, "-*_".contains(first) else { return false }
        return compact.allSatisfy { $0 == first }
    }

    /// "- 술" · "* 술" · "• 술" → "술", "1. 술" · "1) 술" → 번호 "1." 과 "술"
    private static func bulletBody(_ line: String) -> (marker: String?, body: String)? {
        for marker in ["- ", "* ", "+ ", "• ", "· ", "– ", "▪ ", "◦ "] where line.hasPrefix(marker) {
            return (nil, String(line.dropFirst(marker.count)).trimmingCharacters(in: .whitespaces))
        }
        let digits = line.prefix { $0.isASCII && $0.isNumber }
        if !digits.isEmpty, digits.count <= 3 {
            let rest = line.dropFirst(digits.count)
            if rest.hasPrefix(". ") || rest.hasPrefix(") ") {
                return ("\(digits).", String(rest.dropFirst(2)).trimmingCharacters(in: .whitespaces))
            }
        }
        return nil
    }

    /// "**매일**" · "**매일**:" → "매일"
    private static func boldOnly(_ line: String) -> String? {
        var text = line
        if text.hasSuffix(":") || text.hasSuffix("：") { text.removeLast() }
        for mark in ["**", "__"] where text.hasPrefix(mark) && text.hasSuffix(mark) && text.count > mark.count * 2 {
            let inner = String(text.dropFirst(mark.count).dropLast(mark.count))
            guard !inner.contains(mark) else { return nil }
            return inner.trimmingCharacters(in: .whitespaces)
        }
        return nil
    }

    /// "**단 음료**: 탄산음료, 과일주스" → 머리말 "단 음료", 글 "탄산음료, 과일주스"
    static func item(from body: String) -> Item {
        var body = body
        for box in ["[ ] ", "[x] ", "[X] "] where body.hasPrefix(box) { body.removeFirst(box.count) }
        var grade: Kind?
        if let found = leadingGrade(body) {
            grade = found.grade
            body = found.rest
        }
        for mark in ["**", "__"] where body.hasPrefix(mark) {
            let afterOpen = body.dropFirst(mark.count)
            guard let close = afterOpen.range(of: mark) else { break }
            let label = String(afterOpen[afterOpen.startIndex..<close.lowerBound]).trimmingCharacters(in: .whitespaces)
            guard !label.isEmpty else { break }
            var rest = afterOpen[close.upperBound...].trimmingCharacters(in: .whitespaces)
            // 쌍점이 굵은 글씨 안에 있는 경우도 있다: "**아침:** 오트밀"
            var labelText = label
            var hasColon = false
            if labelText.hasSuffix(":") || labelText.hasSuffix("：") {
                labelText.removeLast()
                hasColon = true
            }
            if rest.hasPrefix(":") || rest.hasPrefix("：") {
                rest.removeFirst()
                rest = rest.trimmingCharacters(in: .whitespaces)
                hasColon = true
            }
            return Item(label: labelText.trimmingCharacters(in: .whitespaces), text: rest, hasColon: hasColon, grade: grade)
        }
        return Item(label: nil, text: body, hasColon: false, grade: grade)
    }

    private static func table(from lines: [String]) -> Table? {
        var rows = lines.map(cells(of:))
        var headers: [String] = []
        if rows.count >= 2, isSeparator(rows[1]) {
            headers = rows[0]
            rows.removeFirst(2)
        }
        rows.removeAll(where: isSeparator)
        rows.removeAll { $0.allSatisfy(\.isEmpty) }
        guard !rows.isEmpty || !headers.isEmpty else { return nil }

        // 등급 칸: 모든 줄에서 🟢 · 🟡 · 🔴 하나뿐인 칸 → 줄 등급으로 옮기고 칸은 뺀다
        var rowGrades: [Kind?] = Array(repeating: nil, count: rows.count)
        let width = rows.map(\.count).max() ?? 0
        if let column = (0..<width).first(where: { c in
            rows.allSatisfy { c < $0.count && grade(ofSymbol: $0[c]) != nil }
        }) {
            rowGrades = rows.map { grade(ofSymbol: $0[column]) }
            rows = rows.map { row in var r = row; r.remove(at: column); return r }
            if column < headers.count { headers.remove(at: column) }
        } else {
            // 첫 칸 앞에 붙은 등급: "| 🟢 가슴살 | …"
            for index in rows.indices {
                guard let first = rows[index].first, let found = leadingGrade(first) else { continue }
                rowGrades[index] = found.grade
                rows[index][0] = found.rest
            }
        }

        // 머리글의 등급: "| 🟢 좋은 조리법 | 🔴 피할 조리법 |"
        var columnGrades: [Kind?] = Array(repeating: nil, count: headers.count)
        for index in headers.indices {
            guard let found = leadingGrade(headers[index]) else { continue }
            columnGrades[index] = found.grade
            headers[index] = found.rest
        }
        return Table(headers: headers, rows: rows, rowGrades: rowGrades, columnGrades: columnGrades)
    }

    // MARK: 신호등 등급

    /// 🟢 자주 드세요 · 🟡 주 1~2회 · 🔴 피하세요
    public static func grade(ofSymbol text: String) -> Kind? {
        switch text.trimmingCharacters(in: .whitespaces) {
        case "🟢", "✅", "⭕", "○", "O": return .eat
        case "🟡", "🟠", "△", "🔶": return .limit
        case "🔴", "❌", "⛔", "🚫", "✕", "X": return .avoid
        default: return nil
        }
    }

    /// 글 앞의 등급 기호를 떼어 낸다: "🟢 **가슴살**" → (.eat, "**가슴살**")
    static func leadingGrade(_ text: String) -> (grade: Kind, rest: String)? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let first = trimmed.first, let grade = grade(ofSymbol: String(first)), !first.isLetter else { return nil }
        let rest = trimmed.dropFirst().trimmingCharacters(in: .whitespaces)
        guard !rest.isEmpty else { return nil }
        return (grade, rest)
    }

    /// "술\t0잔" · "술    0잔" → ["술", "0잔"]. 칸이 둘 이상일 때만
    static func spacedCells(of line: String) -> [String]? {
        guard line.contains("\t") || line.contains("   ") else { return nil }
        var cells: [String] = []
        var current = ""
        var spaces = 0
        for ch in line {
            if ch == "\t" {
                cells.append(current); current = ""; spaces = 0
            } else if ch == " " {
                spaces += 1
            } else {
                if spaces >= 3 { cells.append(current); current = "" }
                else if spaces > 0 { current += String(repeating: " ", count: spaces) }
                spaces = 0
                current.append(ch)
            }
        }
        cells.append(current)
        cells = cells.map { $0.trimmingCharacters(in: .whitespaces) }
        guard cells.count >= 2, cells.filter({ !$0.isEmpty }).count >= 2 else { return nil }
        return cells
    }

    /// 짧고 숫자가 없는 칸들 — "영역 | 규칙" · "Area | Rule"
    private static func looksLikeHeader(_ cells: [String]) -> Bool {
        !cells.isEmpty && cells.allSatisfy { cell in
            !cell.isEmpty && cell.count <= 12 && !cell.contains(where: \.isNumber)
        }
    }

    private static func cells(of line: String) -> [String] {
        var parts = line.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        if parts.first?.isEmpty == true { parts.removeFirst() }
        if parts.last?.isEmpty == true { parts.removeLast() }
        return parts
    }

    private static func isSeparator(_ cells: [String]) -> Bool {
        !cells.isEmpty && cells.allSatisfy { cell in
            let core = cell.trimmingCharacters(in: CharacterSet(charactersIn: ": "))
            return !core.isEmpty && core.allSatisfy { $0 == "-" }
        }
    }

    // MARK: 제목

    /// 제목의 성격. 앞의 이모지가 가장 확실하고, 없으면 낱말로 본다 (먹지 말 것을 먹을 것보다 먼저 본다)
    public static func kind(ofTitle title: String) -> Kind {
        let t = title.lowercased()
        // 영어 낱말은 낱말 머리에서만 ("Meat" 안의 "eat" 은 먹으라는 말이 아니다)
        func has(_ words: [String]) -> Bool {
            words.contains { word in
                guard let first = word.unicodeScalars.first, first.isASCII, CharacterSet.letters.contains(first) else {
                    return t.contains(word)
                }
                var searchStart = t.startIndex
                while let range = t.range(of: word, range: searchStart..<t.endIndex) {
                    if range.lowerBound == t.startIndex || !t[t.index(before: range.lowerBound)].isLetter { return true }
                    searchStart = range.upperBound
                }
                return false
            }
        }
        if has(["🚫", "⛔", "❌", "금지", "피하", "피할", "먹지 말", "안 돼", "avoid", "don't", "do not", "never", "forbidden", "禁止", "避け", "禁忌", "避免"]) { return .avoid }
        if has(["⚠", "❗", "주의", "실수", "조심", "caution", "warning", "mistake", "注意"]) { return .warning }
        if has(["⬇", "🔻", "📉", "줄이", "줄일", "제한", "적게", "limit", "reduce", "cut down", "cut back", "less", "moderat", "控え", "減ら", "减少", "限制"]) { return .limit }
        if has(["🍽", "예시", "식단표", "하루 식단", "하루 한 끼", "meal plan", "sample", "example", "a day", "献立", "示例"]) { return .plan }
        if has(["📅", "🗓", "📆", "일정", "주차", "단계", "계획", "schedule", "timeline", "roadmap", "phase", "week", "予定", "计划"]) { return .schedule }
        if has(["✅", "👍", "🥗", "드세요", "먹기", "먹을", "챙겨", "챙길", "추천", "권장", "좋은", "eat", "recommend", "include", "enjoy", "good", "食べ", "推荐"]) { return .eat }
        return .other
    }

    /// "🐔 닭" → "🐔". 앞에 이모지가 없으면 nil
    static func leadingEmoji(_ title: String) -> String? {
        let head = plain(title).prefix { ch in ch.isWhitespace || (!ch.isLetter && !ch.isNumber) }
        let emoji = head.trimmingCharacters(in: .whitespaces)
        guard let scalar = emoji.unicodeScalars.first, scalar.properties.isEmoji, scalar.value > 0x7F else { return nil }
        return emoji
    }

    /// "🚫 금지" → "금지". 글자 앞의 이모지 · 기호만 떼고, 다 떼면 원래 제목
    static func displayTitle(_ title: String) -> String {
        let text = plain(title)
        let trimmed = text.drop { ch in
            ch.isWhitespace || (!ch.isLetter && !ch.isNumber)
        }
        let result = String(trimmed).trimmingCharacters(in: .whitespaces)
        return result.isEmpty ? text : result
    }

    // MARK: 마크다운 기호 떼기

    /// 알림처럼 꾸밈을 쓸 수 없는 곳에 쓸 글 — 굵게 · 기울임 · 코드 · 취소선 기호를 뗀다
    public static func plain(_ text: String) -> String {
        var s = text
        for mark in ["**", "__", "~~", "`"] { s = s.replacingOccurrences(of: mark, with: "") }
        // 링크 [글](주소) → 글
        while let open = s.range(of: "["), let mid = s.range(of: "](", range: open.upperBound..<s.endIndex),
              let close = s.range(of: ")", range: mid.upperBound..<s.endIndex) {
            let label = s[open.upperBound..<mid.lowerBound]
            s.replaceSubrange(open.lowerBound..<close.upperBound, with: label)
        }
        return s.trimmingCharacters(in: .whitespaces)
    }
}

// MARK: - 끼니마다 알려 줄 것

extension DietGuide {
    /// 알림 · 홈 카드에 쓸 한 줄과 그 줄의 성격
    public struct Hint: Equatable, Sendable {
        public var text: String
        public var kind: Kind

        public init(text: String, kind: Kind) {
            self.text = text
            self.kind = kind
        }

        /// 조심할 것 (금지 · 줄이기 · 주의)
        public var isCaution: Bool { kind == .avoid || kind == .limit || kind == .warning }
    }

    /// 아침 · 점심 · 저녁 · 간식을 가리키는 말. 앱은 지금 언어의 끼니 이름을 더 넘긴다.
    static func builtinKeywords(for meal: MealType) -> [String] {
        switch meal {
        case .breakfast: return ["아침", "조식", "breakfast", "morning"]
        case .lunch: return ["점심", "lunch"]
        case .dinner: return ["저녁", "석식", "dinner", "supper", "evening"]
        default: return ["간식", "snack"]
        }
    }

    /// 머리말이 어느 끼니 이름인지 — "**아침**" → .breakfast (간식은 .snack1). 끼니 이름이 아니면 nil
    public static func meal(named label: String, extraKeywords: (MealType) -> [String] = { _ in [] }) -> MealType? {
        let t = plain(label).lowercased()
        for meal in [MealType.breakfast, .lunch, .dinner, .snack1] {
            let words = (builtinKeywords(for: meal) + extraKeywords(meal)).map { $0.lowercased() }.filter { !$0.isEmpty }
            if words.contains(where: { t.contains($0) && t.count <= $0.count + 2 }) { return meal }
        }
        return nil
    }

    /// 세 끼 모두를 가리키는 말 — "채소 | 두 주먹 | 끼니마다"
    static let everyMealKeywords = ["끼니마다", "매끼", "매 끼", "every meal", "each meal", "all meals", "with meals"]

    private static let connectors = ["이나", "또는", "혹은", "하고", "및", "or", "and", "&", "/", ",", "·", "+", "(", ")", ":", "-"]

    /// 그 끼니에 맞는 줄 — 하루 예시 → 드세요 → 그 밖 → 줄이기 → 금지 순.
    /// 일정 섹션은 뺀다 ("2주차: 아침을 오트밀로" 는 오늘 아침의 할 일이 아니다).
    /// - Parameter extraKeywords: 지금 언어의 끼니 이름 (예: "Frühstück")
    public func hints(for meal: MealType, extraKeywords: [String] = []) -> [Hint] {
        let mealWords = (Self.builtinKeywords(for: meal) + extraKeywords).map { $0.lowercased() }.filter { !$0.isEmpty }
        let everyWords = meal.isSnack ? [] : Self.everyMealKeywords
        let allWords = mealWords + everyWords
        // 칸이 "끼니 이름뿐인지" 볼 때는 다른 끼니 이름도 지운다 ("점심이나 저녁")
        let anyMealWords = ([MealType.breakfast, .lunch, .dinner, .snack1].flatMap(Self.builtinKeywords(for:))
                            + Self.everyMealKeywords + extraKeywords).map { $0.lowercased() }.filter { !$0.isEmpty }

        func mentions(_ text: String) -> Bool {
            let t = text.lowercased()
            return allWords.contains { t.contains($0) }
        }
        /// 끼니 이름(과 이음말)만 있는 칸인가 — "점심이나 저녁" · "아침"
        func isOnlyMealWords(_ text: String) -> Bool {
            var t = text.lowercased()
            for word in anyMealWords.sorted(by: { $0.count > $1.count }) {
                t = t.replacingOccurrences(of: word, with: " ")
            }
            for word in Self.connectors { t = t.replacingOccurrences(of: word, with: " ") }
            return t.trimmingCharacters(in: .whitespacesAndNewlines).count <= 1
        }

        var found: [(rank: Int, order: Int, hint: Hint)] = []
        func add(_ text: String, _ kind: Kind, rankBoost: Int = 0) {
            let line = text.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !found.contains(where: { $0.hint.text == line }) else { return }
            found.append((Self.rank(of: kind) + rankBoost, found.count, Hint(text: line, kind: kind)))
        }

        for section in sections where section.kind != .schedule {
            let kind = section.kind
            for block in section.blocks {
                switch block {
                case .item(let item), .callout(let item):
                    let itemKind = item.grade ?? kind
                    if let label = item.label, mentions(label), isOnlyMealWords(DietGuide.plain(label)) {
                        // "**아침**: 오트밀 + 두유" — 머리말이 곧 끼니
                        add(DietGuide.plain(item.text), itemKind == .other ? .plan : itemKind, rankBoost: -1)
                    } else if mentions(item.plainText) {
                        add(item.plainText, itemKind)
                    }
                case .text(let text):
                    if mentions(text) { add(DietGuide.plain(text), kind) }
                case .table(let table):
                    for (index, row) in table.rows.enumerated() where row.contains(where: mentions) {
                        let kept = row.filter { !(mentions($0) && isOnlyMealWords(DietGuide.plain($0))) }
                        add(kept.map(DietGuide.plain).filter { !$0.isEmpty }.joined(separator: " · "),
                            table.rowGrades[index] ?? kind)
                    }
                case .subheading, .note:
                    break
                }
            }
        }
        return found.sorted { ($0.rank, $0.order) < ($1.rank, $1.order) }.map(\.hint)
    }

    private static func rank(of kind: Kind) -> Int {
        switch kind {
        case .plan: return 1
        case .eat: return 2
        case .other: return 3
        case .limit: return 4
        case .avoid: return 5
        case .warning: return 5
        case .schedule: return 6
        }
    }

    /// 날마다 돌아가며 하나씩 꺼내 보여 줄 "기억할 것" — 굵은 머리말 문단(먼저 이것만 · 한 줄 요약 …),
    /// 그다음 조심할 것: 금지 · 줄이기 · 주의 섹션과, 어느 섹션이든 🔴 · 🟡 를 붙인 줄
    public var reminders: [Hint] {
        var callouts: [Hint] = []
        var cautions: [Hint] = []
        func caution(_ kind: Kind?) -> Kind? {
            guard let kind, kind == .avoid || kind == .limit || kind == .warning else { return nil }
            return kind
        }
        func addCaution(_ text: String, _ kind: Kind) {
            let line = text.trimmingCharacters(in: .whitespaces)
            if !line.isEmpty, !cautions.contains(where: { $0.text == line }) { cautions.append(Hint(text: line, kind: kind)) }
        }
        for section in sections {
            let sectionCaution = caution(section.kind)
            for block in section.blocks {
                switch block {
                case .callout(let item):
                    if let kind = caution(item.grade) {
                        addCaution(item.plainText, kind)
                    } else {
                        callouts.append(Hint(text: item.plainText, kind: section.kind == .schedule ? .other : section.kind))
                    }
                case .item(let item):
                    if let kind = caution(item.grade) ?? (item.grade == nil ? sectionCaution : nil) {
                        addCaution(item.plainText, kind)
                    }
                case .text(let text):
                    if let sectionCaution { addCaution(DietGuide.plain(text), sectionCaution) }
                case .table(let table):
                    if table.isComparison {
                        // "🔴 피할 조리법" 칸: "피할 조리법: 튀김, 전"
                        for (column, grade) in table.columnGrades.enumerated() {
                            guard let kind = caution(grade) else { continue }
                            let header = DietGuide.plain(table.headers[column])
                            for row in table.rows where column < row.count && !row[column].isEmpty {
                                addCaution("\(header): \(DietGuide.plain(row[column]))", kind)
                            }
                        }
                        continue
                    }
                    for index in table.rows.indices {
                        let rowGrade = table.rowGrades[index]
                        if let kind = caution(rowGrade) ?? (rowGrade == nil ? sectionCaution : nil) {
                            addCaution(table.plainLine(index), kind)
                        }
                    }
                case .subheading, .note:
                    break
                }
            }
        }
        return callouts + cautions
    }

    /// 그날 꺼낼 "기억할 것" — 날마다 다음 줄로 넘어간다
    public func reminder(forDayNumber day: Int) -> Hint? {
        let all = reminders
        guard !all.isEmpty else { return nil }
        return all[((day % all.count) + all.count) % all.count]
    }

    /// 1970-01-01 부터 며칠째인지 (그 달력의 자정 기준) — reminder(forDayNumber:) 에 넘긴다
    public static func dayNumber(of date: Date, calendar: Calendar = .current) -> Int {
        let start = calendar.startOfDay(for: date)
        let epoch = calendar.startOfDay(for: Date(timeIntervalSince1970: 0))
        return calendar.dateComponents([.day], from: epoch, to: start).day ?? 0
    }
}

// MARK: - 일정 (몇 주차인지)

extension DietGuide {
    /// "1주차" → 1...1, "3~4주차" → 3...4, "8~12주" → 8...12, "Week 2" · "Weeks 3-4" 도
    public static func weeks(in label: String) -> ClosedRange<Int>? {
        let text = plain(label)
        let patterns = [
            #"(\d+)\s*(?:[~\-–—]\s*(\d+))?\s*(?:주|週|周)"#,
            #"(?i)weeks?\s*(\d+)(?:\s*[~\-–—]\s*(\d+))?"#,
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let lowRange = Range(match.range(at: 1), in: text),
                  let low = Int(text[lowRange]) else { continue }
            var high = low
            if let highRange = Range(match.range(at: 2), in: text), let value = Int(text[highRange]) { high = value }
            return min(low, high)...max(low, high)
        }
        return nil
    }

    /// 시작한 날부터 오늘이 몇 주차인지 (시작한 주가 1주차)
    public static func week(since start: Date, now: Date, calendar: Calendar = .current) -> Int {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: now)).day ?? 0
        return max(0, days) / 7 + 1
    }
}
