import XCTest
@testable import RoutineCameraCore

final class DietGuideTests: XCTestCase {

    /// 피드백으로 받은 실제 식단 (2026-12-02)
    private let sample = """
    ## 🚫 금지
    - **술** (특히 맥주, 막걸리)
    - **단 음료**: 탄산음료, 과일주스, 이온음료, 믹스커피, 시럽 라떼
    - **가공육**: 햄, 소시지, 베이컨, 스팸
    - **코코넛 오일, 팜유**

    ## ⬇️ 줄이기

    | 식품 | 허용 기준 |
    |---|---|
    | 삼겹살, 갈비, 차돌박이 | 주 1회 이하 |
    | 흰밥 | 2/3공기, 잡곡으로 교체 |
    | 야식 | 저녁 8시 이후 금식 |

    ## ✅ 드세요

    **매일**

    | 식품 | 양 | 언제 |
    |---|---|---|
    | 오트밀 | 마른 것 60~80g | 아침 |
    | 두부나 무가당 두유 | 1/3모 또는 1팩 | 점심이나 저녁 |
    | 견과류 (아몬드, 호두) | 30g (한 줌) | 간식 |
    | 채소 (나물, 가지, 브로콜리) | 두 주먹 | 끼니마다 |

    **주 단위**

    | 식품 | 빈도 |
    |---|---|
    | 고등어, 연어, 꽁치 (구이나 조림) | 주 2~3회, 한 토막 |

    ## 🍽️ 하루 예시
    - **아침**: 오트밀 + 무가당 두유 + 사과 + 호두
    - **점심**: 잡곡밥 2/3 + 생선이나 두부 + 나물 두 가지. 튀김은 빼고 국물은 반만
    - **간식**: 아몬드 한 줌
    - **저녁**: 식전 차전자피 → 고등어구이나 닭가슴살 + 쌈채소 + 된장국
    - **먹는 순서**: 채소 → 단백질 → 탄수화물

    ## 📅 일정
    | 기간 | 할 일 |
    |---|---|
    | 1주차 | 금지 목록부터 끊기 |
    | 2주차 | 아침을 오트밀로, 간식을 견과류로. 차전자피는 반 큰술부터 |
    | 8~12주 | 공복 재검사 → 목표에 못 미치면 약 상담 |

    **먼저 이것만**: ① 술과 단 음료 끊기 ② 가공육과 튀김 끊기 ③ 아침은 오트밀
    """

    func testSectionsAndKinds() {
        let guide = DietGuide.parse(sample)
        XCTAssertNil(guide.title)
        XCTAssertEqual(guide.sections.map(\.title), ["금지", "줄이기", "드세요", "하루 예시", "일정"])
        XCTAssertEqual(guide.sections.map(\.kind), [.avoid, .limit, .eat, .plan, .schedule])
    }

    func testItemsTablesAndSubheadings() {
        let guide = DietGuide.parse(sample)
        XCTAssertEqual(guide.sections[0].blocks.first, .item(.init(label: "술", text: "(특히 맥주, 막걸리)", hasColon: false)))
        XCTAssertEqual(guide.sections[0].blocks.last, .item(.init(label: "코코넛 오일, 팜유", text: "", hasColon: false)))

        guard case .table(let limit) = guide.sections[1].blocks.first else { return XCTFail("표가 없다") }
        XCTAssertEqual(limit.headers, ["식품", "허용 기준"])
        XCTAssertEqual(limit.rows.count, 3)

        let eat = guide.sections[2].blocks
        XCTAssertEqual(eat.first, .subheading("매일"))
        XCTAssertEqual(eat[2], .subheading("주 단위"))

        guard case .callout(let first) = guide.sections[4].blocks.last else { return XCTFail("먼저 이것만이 없다") }
        XCTAssertEqual(first.label, "먼저 이것만")
        XCTAssertTrue(first.plainText.hasPrefix("먼저 이것만: ① 술과"))
    }

    func testMealHints() {
        let guide = DietGuide.parse(sample)

        let breakfast = guide.hints(for: .breakfast).map(\.text)
        XCTAssertEqual(breakfast.first, "오트밀 + 무가당 두유 + 사과 + 호두")
        XCTAssertTrue(breakfast.contains("오트밀 · 마른 것 60~80g"))
        XCTAssertTrue(breakfast.contains("채소 (나물, 가지, 브로콜리) · 두 주먹"))
        // 일정의 "2주차: 아침을 오트밀로" 는 오늘 아침 할 일이 아니다
        XCTAssertFalse(breakfast.contains { $0.contains("2주차") || $0.contains("반 큰술") })

        let lunch = guide.hints(for: .lunch).map(\.text)
        XCTAssertTrue(lunch.first!.hasPrefix("잡곡밥 2/3"))
        XCTAssertTrue(lunch.contains("두부나 무가당 두유 · 1/3모 또는 1팩"))

        let dinner = guide.hints(for: .dinner)
        XCTAssertTrue(dinner.first!.text.hasPrefix("식전 차전자피"))
        // 조심할 것은 뒤에, 끼니 이름이 든 칸도 뜻이 있으면 남긴다
        XCTAssertEqual(dinner.last, .init(text: "야식 · 저녁 8시 이후 금식", kind: .limit))

        let snack = guide.hints(for: .snack2).map(\.text)
        XCTAssertEqual(snack.first, "아몬드 한 줌")
        XCTAssertTrue(snack.contains("견과류 (아몬드, 호두) · 30g (한 줌)"))
        XCTAssertFalse(snack.contains { $0.contains("두 주먹") })   // 끼니마다는 간식이 아니다
    }

    func testExtraKeywordsForOtherLanguages() {
        let guide = DietGuide.parse("""
        ## ✅ Essen
        - **Frühstück**: Haferflocken
        """)
        XCTAssertEqual(guide.hints(for: .breakfast, extraKeywords: ["Frühstück"]).first?.text, "Haferflocken")
        XCTAssertTrue(guide.hints(for: .breakfast).isEmpty)
    }

    func testRemindersRotateDaily() {
        let guide = DietGuide.parse(sample)
        let reminders = guide.reminders
        XCTAssertEqual(reminders.first?.text, "먼저 이것만: ① 술과 단 음료 끊기 ② 가공육과 튀김 끊기 ③ 아침은 오트밀")
        XCTAssertTrue(reminders.contains(.init(text: "단 음료: 탄산음료, 과일주스, 이온음료, 믹스커피, 시럽 라떼", kind: .avoid)))
        XCTAssertTrue(reminders.contains(.init(text: "삼겹살, 갈비, 차돌박이 · 주 1회 이하", kind: .limit)))
        XCTAssertFalse(reminders.contains { $0.kind == .eat })
        XCTAssertEqual(guide.reminder(forDayNumber: reminders.count), reminders.first)
        XCTAssertEqual(guide.reminder(forDayNumber: -1), reminders.last)
    }

    func testPlainLinesWithoutMarkdown() {
        let guide = DietGuide.parse("술 끊기\n아침은 오트밀\n\n저녁 8시 이후 금식")
        XCTAssertEqual(guide.sections.count, 1)
        XCTAssertEqual(guide.sections[0].kind, .other)
        XCTAssertEqual(guide.sections[0].blocks.count, 3)
        XCTAssertEqual(guide.hints(for: .breakfast).first?.text, "아침은 오트밀")
        XCTAssertFalse(guide.isEmpty)
        XCTAssertTrue(DietGuide.parse("  \n\n").isEmpty)
    }

    func testDocumentTitleAndDeeperHeadings() {
        let guide = DietGuide.parse("""
        # 내 식단
        ## 피하기
        - 술
        ### 특히
        - 맥주
        ## Eat more
        1. Oatmeal
        """)
        XCTAssertEqual(guide.title, "내 식단")
        XCTAssertEqual(guide.sections.map(\.kind), [.avoid, .eat])
        XCTAssertEqual(guide.sections[0].blocks[1], .subheading("특히"))
        XCTAssertEqual(guide.sections[1].blocks.first, .item(.init(label: nil, text: "Oatmeal", hasColon: false, marker: "1.")))
    }

    func testWeeks() {
        XCTAssertEqual(DietGuide.weeks(in: "1주차"), 1...1)
        XCTAssertEqual(DietGuide.weeks(in: "3~4주차"), 3...4)
        XCTAssertEqual(DietGuide.weeks(in: "8~12주"), 8...12)
        XCTAssertEqual(DietGuide.weeks(in: "Weeks 3-4"), 3...4)
        XCTAssertEqual(DietGuide.weeks(in: "**Week 2**"), 2...2)
        XCTAssertNil(DietGuide.weeks(in: "먼저"))

        let cal = Calendar(identifier: .gregorian)
        let start = cal.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 22))!
        XCTAssertEqual(DietGuide.week(since: start, now: start, calendar: cal), 1)
        XCTAssertEqual(DietGuide.week(since: start, now: cal.date(byAdding: .day, value: 6, to: start)!, calendar: cal), 1)
        XCTAssertEqual(DietGuide.week(since: start, now: cal.date(byAdding: .day, value: 7, to: start)!, calendar: cal), 2)
    }

    // MARK: 신호등(🟢🟡🔴) 표 · 인용 · 비교표 (피드백 "단백질 위주 식단도 소화 가능했으면", 2026-12-02)

    private let protein = """
    단백질 위주 식단은 **중성지방에는 아주 유리합니다**.

    > 🟢 자주 드세요 · 🟡 주 1~2회 · 🔴 피하세요
    > (지방량은 생고기 100g 기준 대략적인 값입니다)

    ## 🐔 닭

    | 등급 | 부위 | 지방 | 이유 |
    |---|---|---|---|
    | 🟢 | **가슴살** | 약 1~2g | 지방이 가장 적은 단백질 |
    | 🟡 | 다리살 (껍질째), 날개 | 약 10~15g | 지방 대부분이 **껍질**에 있습니다 |
    | 🔴 | **닭껍질**, 치킨, 닭강정 | 높음 | 튀김옷과 기름이 더해집니다 |

    💡 한우 **1++ 등급일수록 마블링이 많습니다**.

    ## 🚫 가공육은 부위와 상관없이 피하세요
    햄, 소시지, 베이컨, 스팸, 육포(가당), 미트볼

    ## 🥤 프로틴 보충제
    - 🟢 **무가당이나 저당** 웨이 프로틴, 식물성 프로틴
    - 🔴 당이 많은 **게이너**나 맛을 낸 프로틴 음료 → 중성지방을 올립니다
    - 성분표에서 **당류 5g 이하**인 제품을 고르세요

    ---

    ## 🍳 같은 부위라도 조리법이 중요합니다

    | 🟢 좋은 조리법 | 🔴 피할 조리법 |
    |---|---|
    | 수육, 삶기 (기름이 물로 빠집니다) | 튀김, 전 |
    | 찜, 에어프라이어 | 버터 구이 |

    ## ⚠️ 단백질 위주 식단에서 흔한 실수
    1. **고기만 늘리고 섬유질을 빼는 것**: 중성지방은 내려가는데 **LDL이 오르는** 대표적인 패턴입니다
    2. **신장 질환이 있다면** 고단백 식단 전에 의사와 상의하세요

    **한 줄 요약**: **닭가슴살, 생선, 두부**를 중심으로 하세요.
    """

    func testTrafficLightTables() {
        let guide = DietGuide.parse(protein)
        XCTAssertEqual(guide.sections.map(\.title), ["", "닭", "가공육은 부위와 상관없이 피하세요", "프로틴 보충제", "같은 부위라도 조리법이 중요합니다", "단백질 위주 식단에서 흔한 실수"])
        XCTAssertEqual(guide.sections.map(\.kind), [.other, .other, .avoid, .other, .other, .warning])
        XCTAssertEqual(guide.sections[1].emoji, "🐔")
        XCTAssertEqual(guide.sections[3].emoji, "🥤")

        // 맨 앞 인용 두 줄은 상자 하나
        XCTAssertEqual(guide.sections[0].blocks.last, .note("🟢 자주 드세요 · 🟡 주 1~2회 · 🔴 피하세요\n(지방량은 생고기 100g 기준 대략적인 값입니다)"))

        guard case .table(let chicken) = guide.sections[1].blocks.first else { return XCTFail("닭 표가 없다") }
        XCTAssertEqual(chicken.headers, ["부위", "지방", "이유"])   // 등급 칸은 빠진다
        XCTAssertEqual(chicken.rowGrades, [.eat, .limit, .avoid])
        XCTAssertEqual(chicken.rows[0], ["**가슴살**", "약 1~2g", "지방이 가장 적은 단백질"])
        XCTAssertFalse(chicken.isComparison)
        XCTAssertEqual(guide.sections[1].blocks.last, .note("💡 한우 **1++ 등급일수록 마블링이 많습니다**."))

        let protein = guide.sections[3].blocks
        guard case .item(let good) = protein[0], case .item(let bad) = protein[1], case .item(let plain) = protein[2] else { return XCTFail() }
        XCTAssertEqual(good.grade, .eat)
        XCTAssertEqual(good.label, "무가당이나 저당")
        XCTAssertEqual(bad.grade, .avoid)
        XCTAssertNil(plain.grade)

        guard case .table(let cooking) = guide.sections[4].blocks.first else { return XCTFail("조리법 표가 없다") }
        XCTAssertTrue(cooking.isComparison)
        XCTAssertEqual(cooking.headers, ["좋은 조리법", "피할 조리법"])
        XCTAssertEqual(cooking.columnGrades, [.eat, .avoid])

        guard case .item(let mistake) = guide.sections[5].blocks.first else { return XCTFail() }
        XCTAssertEqual(mistake.marker, "1.")
        XCTAssertEqual(mistake.label, "고기만 늘리고 섬유질을 빼는 것")
    }

    func testTrafficLightReminders() {
        let reminders = DietGuide.parse(protein).reminders
        XCTAssertEqual(reminders.first?.text, "한 줄 요약: 닭가슴살, 생선, 두부를 중심으로 하세요.")
        let texts = reminders.map(\.text)
        XCTAssertTrue(texts.contains("닭껍질, 치킨, 닭강정 · 높음 · 튀김옷과 기름이 더해집니다"))
        XCTAssertTrue(texts.contains("다리살 (껍질째), 날개 · 약 10~15g · 지방 대부분이 껍질에 있습니다"))
        XCTAssertFalse(texts.contains { $0.hasPrefix("가슴살") })            // 🟢 는 조심할 것이 아니다
        XCTAssertTrue(texts.contains("햄, 소시지, 베이컨, 스팸, 육포(가당), 미트볼"))
        XCTAssertTrue(texts.contains("당이 많은 게이너나 맛을 낸 프로틴 음료 → 중성지방을 올립니다"))
        XCTAssertFalse(texts.contains { $0.contains("당류 5g") })            // 등급 없는 줄은 그대로 둔다
        XCTAssertTrue(texts.contains("피할 조리법: 튀김, 전"))
        XCTAssertFalse(texts.contains { $0.hasPrefix("좋은 조리법") })
        XCTAssertTrue(reminders.contains { $0.kind == .warning && $0.text.hasPrefix("고기만 늘리고") })
        XCTAssertFalse(texts.contains { $0.contains("자주 드세요") })        // 인용 상자는 기억할 것이 아니다
    }

    func testGradeSymbols() {
        XCTAssertEqual(DietGuide.grade(ofSymbol: " 🟢 "), .eat)
        XCTAssertEqual(DietGuide.grade(ofSymbol: "🟡"), .limit)
        XCTAssertEqual(DietGuide.grade(ofSymbol: "🔴"), .avoid)
        XCTAssertNil(DietGuide.grade(ofSymbol: "가슴살"))
        // "X로 시작하는 글" 은 등급이 아니다
        XCTAssertNil(DietGuide.leadingGrade("Xylitol 껌"))
    }

    // MARK: 추천 식단 (요청 "기본값을 좀 제공해줘", 2026-12-02)

    func testPresetsGiveSomethingForEveryMeal() {
        XCTAssertEqual(Set(DietGuidePreset.all.map(\.id)).count, DietGuidePreset.all.count)
        for preset in DietGuidePreset.all {
            for language in ["ko", "en", "ja"] {
                let name = "\(preset.id)/\(language)"
                let guide = DietGuide.parse(preset.body(language: language))
                XCTAssertFalse(guide.isEmpty, name)
                XCTAssertFalse(preset.title(language: language).isEmpty, name)
                for meal in [MealType.breakfast, .lunch, .dinner, .snack1] {
                    let hint = guide.hints(for: meal).first(where: { !$0.isCaution })
                    XCTAssertNotNil(hint, "\(name) \(meal)")
                }
                XCTAssertFalse(guide.reminders.isEmpty, name)
                XCTAssertFalse(guide.sections.contains { $0.blocks.isEmpty }, name)
            }
        }
    }

    func testPresetSectionKinds() {
        let ko = DietGuide.parse(DietGuidePreset.all[0].body(language: "ko"))
        XCTAssertEqual(ko.sections.map(\.kind), [.avoid, .limit, .eat, .plan])
        let en = DietGuide.parse(DietGuidePreset.all[0].body(language: "en"))
        XCTAssertEqual(en.sections.map(\.kind), [.avoid, .limit, .eat, .plan])
        // 영어 낱말 머리: "Meat" 은 먹으라는 섹션이 아니다
        XCTAssertEqual(DietGuide.kind(ofTitle: "🥩 Meat & Fish"), .other)
        XCTAssertEqual(DietGuide.kind(ofTitle: "Eat more"), .eat)
        XCTAssertEqual(DietGuide.kind(ofTitle: "Unless"), .other)
    }
}
