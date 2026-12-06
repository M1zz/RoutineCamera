import XCTest
@testable import RoutineCameraCore

final class LifeRulesTests: XCTestCase {

    /// 요청으로 받은 실제 규칙표 (2026-12-05). 메모에서 복사해 칸 사이가 빈칸 넷이다
    private let sample = """
    영역    규칙
    술    0잔
    당    단 음료, 디저트 0. 과일 하루 1개
    탄수화물    밥 2/3공기, 잡곡. 면, 빵, 떡은 주 1회 이하
    식사 시간    저녁 8시 이후 금식
    단백질    매 끼 손바닥 크기 1개
    섬유    오트밀 + 차전자피 + 채소 매일
    유산소    주 5~6일, 40분 이상. 그중 2회는 인터벌
    근력    주 2~3회
    생활    식후 15분 걷기, 1시간마다 일어나기
    수면    7시간 이상, 같은 시간에 취침
    """

    func testSpacedTableBecomesTableWithHeader() {
        for text in [sample, sample.replacingOccurrences(of: "    ", with: "\t")] {
            let guide = DietGuide.parse(text)
            XCTAssertEqual(guide.sections.count, 1)
            guard case .table(let table)? = guide.sections.first?.blocks.first else { return XCTFail("표가 아님") }
            XCTAssertEqual(table.headers, ["영역", "규칙"])
            XCTAssertEqual(table.rows.count, 10)
            XCTAssertEqual(table.rows[0], ["술", "0잔"])
        }
    }

    func testRulesFromSample() {
        let rules = DietGuide.parse(sample).rules
        XCTAssertEqual(rules.map(\.name), ["술", "당", "탄수화물", "식사 시간", "단백질", "섬유", "유산소", "근력", "생활", "수면"])
        XCTAssertEqual(rules.map(\.symbol), ["🍺", "🍬", "🍚", "🌙", "🍗", "🥬", "🏃", "🏋️", "🚶", "😴"])
        XCTAssertEqual(rules.map(\.kind), [.less, .less, .more, .less, .more, .more, .more, .more, .more, .more])
        XCTAssertTrue(rules.allSatisfy { $0.isRule && $0.isCustom })
        XCTAssertEqual(rules[0].detail, "0잔")
    }

    func testWeeklyGoalOnlyFromFirstSentence() {
        let rules = DietGuide.parse(sample).rules
        let byName = Dictionary(uniqueKeysWithValues: rules.map { ($0.name ?? "", $0) })
        XCTAssertEqual(byName["유산소"]?.weeklyGoal, 5)
        XCTAssertEqual(byName["유산소"]?.weeklyGoalMax, 6)
        XCTAssertEqual(byName["근력"]?.weeklyGoal, 2)
        XCTAssertEqual(byName["근력"]?.weeklyGoalMax, 3)
        // "면, 빵, 떡은 주 1회 이하" 는 뒤 문장이고 "이하" 다 — 탄수화물은 날마다 본다
        XCTAssertNil(byName["탄수화물"]?.weeklyGoal)
        XCTAssertNil(byName["술"]?.weeklyGoal)
        XCTAssertEqual(LifeRules.weeklyGoal(in: "3 times a week"), 3...3)
        XCTAssertEqual(LifeRules.weeklyGoal(in: "4-5x/week, 30 min"), 4...5)
        XCTAssertNil(LifeRules.weeklyGoal(in: "주 1회 이하"))
        XCTAssertNil(LifeRules.weeklyGoal(in: "주 7일"))
        // 7 을 넘는 아래 끝은 8...7 을 만들다 죽었다
        XCTAssertNil(LifeRules.weeklyGoal(in: "주 8~9회"))
        XCTAssertNil(LifeRules.weeklyGoal(in: "9 times a week"))
    }

    func testRemindMinute() {
        let rules = DietGuide.parse(sample).rules
        XCTAssertEqual(rules.first { $0.name == "식사 시간" }?.remindAt, 20 * 60)
        // "7시간 이상" · "1시간마다" 는 시각이 아니다
        XCTAssertNil(rules.first { $0.name == "수면" }?.remindAt)
        XCTAssertNil(rules.first { $0.name == "생활" }?.remindAt)
        XCTAssertEqual(LifeRules.remindMinute(in: "오전 7시 30분 기상"), 450)
        XCTAssertEqual(LifeRules.remindMinute(in: "11시 취침"), 23 * 60)
        XCTAssertEqual(LifeRules.remindMinute(in: "밤 10시 반에 눕기"), 22 * 60 + 30)
        XCTAssertEqual(LifeRules.remindMinute(in: "No food after 8 pm"), 20 * 60)
        XCTAssertEqual(LifeRules.remindMinute(in: "Lights out 22:30"), 22 * 60 + 30)
        XCTAssertNil(LifeRules.remindMinute(in: "40분 이상"))
    }

    func testLessDetection() {
        XCTAssertTrue(LifeRules.isLess(name: "간식", detail: "디저트 0"))
        XCTAssertFalse(LifeRules.isLess(name: "유산소", detail: "주 5~6일, 40분 이상"))
        XCTAssertFalse(LifeRules.isLess(name: "물", detail: "하루 2.0L"))
        XCTAssertFalse(LifeRules.isLess(name: "걷기", detail: "10분"))
        XCTAssertTrue(LifeRules.isLess(name: "Alcohol", detail: "0 drinks"))
    }

    func testSameNameKeepsSameID() {
        let a = LifeRules.stamp(name: "유산소", detail: "주 5~6일")
        let b = LifeRules.stamp(name: "**유산소** (달리기)", detail: "주 3회")
        XCTAssertNotNil(a)
        XCTAssertEqual(a?.id, b?.id)
        XCTAssertNotEqual(a?.id, LifeRules.stamp(name: "근력", detail: "주 2~3회")?.id)
    }

    func testRulesFromSectionsSkipScheduleAndWideTables() {
        let guide = DietGuide.parse("""
        ## ⬇️ 줄이기
        | 식품 | 허용 기준 |
        |---|---|
        | 삼겹살, 갈비 | 주 1회 이하 |

        ## ✅ 드세요
        | 식품 | 양 | 언제 |
        |---|---|---|
        | 오트밀 | 60g | 아침 |

        | 식품 | 빈도 |
        |---|---|
        | 고등어, 연어 (구이나 조림) | 주 2~3회, 한 토막 |

        ## 📅 일정
        | 기간 | 할 일 |
        |---|---|
        | 1주차 | 금지 목록부터 끊기 |
        """)
        let rules = guide.rules
        XCTAssertEqual(rules.map(\.name), ["삼겹살, 갈비", "고등어, 연어"])
        XCTAssertEqual(rules.map(\.kind), [.less, .more])
        XCTAssertEqual(rules[1].weeklyGoal, 2)
    }

    func testProseWithoutWideGapsIsNotATable() {
        let guide = DietGuide.parse("아침은 오트밀로 바꾸고  점심은 평소대로 드세요")
        XCTAssertEqual(guide.sections.first?.blocks, [.text("아침은 오트밀로 바꾸고  점심은 평소대로 드세요")])
    }

    func testStampWithoutRuleFieldsEncodesAsBefore() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let json = String(decoding: try encoder.encode(Stamp(id: "fish", symbol: "🐟", kind: .more)), as: UTF8.self)
        XCTAssertEqual(json, #"{"id":"fish","kind":"more","symbol":"🐟"}"#)
        let old = try JSONDecoder().decode(Stamp.self, from: Data(json.utf8))
        XCTAssertFalse(old.isRule)
    }

    func testMedicationStamp() {
        let pill = Stamp.medication(name: "아침 약", minute: 8 * 60)
        XCTAssertTrue(pill.isMedication)
        XCTAssertTrue(pill.isCustom)
        XCTAssertFalse(pill.isRule)
        XCTAssertEqual(pill.remindAt, 480)
        XCTAssertEqual(pill.kind, .more)
        XCTAssertEqual(Stamp.medication(name: "약", minute: 5000).remindAt, 1439)
        XCTAssertFalse(Stamp.defaults.contains(where: \.isMedication))
        XCTAssertFalse(DietGuide.parse(sample).rules.contains(where: \.isMedication))
    }

    func testWeekCountAndPace() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        calendar.firstWeekday = 2   // 월요일
        func day(_ d: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: 11, day: d, hour: 12))! }
        func key(_ d: Int) -> String { DayKey.string(from: day(d)) }
        // 2026-11-30 은 월요일
        let logs: [String: DayLog] = [
            key(29): DayLog(stamps: ["run"]),   // 지난 주 일요일
            key(30): DayLog(stamps: ["run"]),
        ]
        let wed = calendar.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 12))!
        XCTAssertEqual(HabitStats.weekCount(of: "run", in: logs, weekOf: wed, calendar: calendar), 1)
        // 수요일, 안 찍음: 남은 날 5(수~일), 4번 더 → 여유
        XCTAssertEqual(HabitStats.weekPace(goal: 5, count: 1, stampedToday: false, day: wed, calendar: calendar), .onTrack)
        // 오늘 찍고 나면 2번, 남은 날 4, 3번 더 → 여유
        XCTAssertEqual(HabitStats.weekPace(goal: 5, count: 2, stampedToday: true, day: wed, calendar: calendar), .onTrack)
        XCTAssertEqual(HabitStats.weekPace(goal: 6, count: 1, stampedToday: false, day: wed, calendar: calendar), .tight)
        XCTAssertEqual(HabitStats.weekPace(goal: 6, count: 0, stampedToday: false, day: wed, calendar: calendar), .short)
        XCTAssertEqual(HabitStats.weekPace(goal: 2, count: 2, stampedToday: true, day: wed, calendar: calendar), .done)
    }
}
