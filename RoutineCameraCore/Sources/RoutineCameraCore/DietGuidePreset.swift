//
//  DietGuidePreset.swift
//  RoutineCameraCore
//
//  추천 식단: 받아 온 식단이 없어도 목표만 고르면 시작할 수 있게 (요청 "기본값을 좀 제공해줘", 2026-12-02).
//  모두 일반적인 건강 식단 지침 수준이다 — 화면에서 "병원에서 받은 지시가 먼저" 라고 함께 알린다.
//  글은 붙여 넣은 식단과 같은 마크다운이라 같은 화면 · 홈 카드 · 알림을 그대로 탄다.
//  본문은 한국어 · 영어 두 벌 (그 밖의 언어는 영어).
//

import Foundation

public struct DietGuidePreset: Identifiable, Sendable {
    public let id: String
    public let emoji: String
    private let ko: Text
    private let en: Text

    struct Text: Sendable {
        let title: String
        let summary: String
        let body: String
    }

    /// 앱이 쓰는 언어 코드("ko", "en", "ja" …) 로 고른다. 한국어가 아니면 영어
    private func text(_ language: String) -> Text {
        language.hasPrefix("ko") ? ko : en
    }

    public func title(language: String) -> String { text(language).title }
    public func summary(language: String) -> String { text(language).summary }
    /// 붙여 넣은 식단과 같은 마크다운 본문
    public func body(language: String) -> String { text(language).body }
}

extension DietGuidePreset {
    public static let all: [DietGuidePreset] = [lipids, bloodSugar, bloodPressure, weightLoss, protein, gentleStomach]

    // MARK: 중성지방 · 콜레스테롤

    static let lipids = DietGuidePreset(
        id: "lipids", emoji: "🩸",
        ko: Text(title: "중성지방 · 콜레스테롤 관리",
                 summary: "술 · 단 음료 · 가공육을 끊고 오트밀 · 생선 · 콩을 챙겨요",
                 body: """
## 🚫 금지
- **술** (특히 맥주, 막걸리)
- **단 음료**: 탄산음료, 과일주스, 믹스커피, 시럽 라떼
- **가공육**: 햄, 소시지, 베이컨, 스팸
- **트랜스지방**: 마가린, 쇼트닝 들어간 과자와 빵

## ⬇️ 줄이기
| 식품 | 허용 기준 |
|---|---|
| 삼겹살, 갈비, 차돌박이 | 주 1회 이하 |
| 치킨, 튀김, 라면 | 주 1회 이하 |
| 빵, 과자, 떡, 국수 | 주 1~2회 |
| 흰밥 | 2/3공기, 잡곡으로 바꾸기 |
| 야식 | 저녁 8시 이후 먹지 않기 |

## ✅ 드세요
| 식품 | 양 | 언제 |
|---|---|---|
| 오트밀 | 마른 것 50~70g | 아침 |
| 두부나 무가당 두유 | 1/3모 또는 1팩 | 점심이나 저녁 |
| 견과류 (아몬드, 호두) | 한 줌 | 간식 |
| 채소 (나물, 브로콜리) | 두 주먹 | 끼니마다 |
| 등푸른 생선 (고등어, 연어) | 한 토막, 주 2~3회 | 점심이나 저녁 |

## 🍽️ 하루 예시
- **아침**: 오트밀 + 무가당 두유 + 사과 반 개
- **점심**: 잡곡밥 2/3 + 생선이나 두부 + 나물 두 가지
- **간식**: 아몬드 한 줌
- **저녁**: 닭가슴살이나 두부 + 쌈채소 + 된장국 (국물은 반만)
- **먹는 순서**: 채소 → 단백질 → 탄수화물

**먼저 이것만**: ① 술과 단 음료 끊기 ② 가공육과 튀김 줄이기 ③ 아침은 오트밀
"""),
        en: Text(title: "Triglycerides & Cholesterol",
                 summary: "Cut alcohol, sugary drinks and processed meat; add oats, fish and beans",
                 body: """
## 🚫 Avoid
- **Alcohol** (especially beer)
- **Sugary drinks**: soda, fruit juice, sweetened coffee
- **Processed meat**: ham, sausage, bacon, luncheon meat
- **Trans fats**: margarine, shortening in snacks and pastries

## ⬇️ Cut Down
| Food | Limit |
|---|---|
| Pork belly, ribs, marbled beef | once a week or less |
| Fried chicken, fried food, instant noodles | once a week or less |
| Bread, cookies, rice cakes, noodles | 1–2 times a week |
| White rice | 2/3 bowl, switch to whole grains |
| Late-night snacks | nothing after 8 pm |

## ✅ Eat
| Food | Amount | When |
|---|---|---|
| Oatmeal | 50–70 g dry | Breakfast |
| Tofu or unsweetened soy milk | 1/3 block or 1 carton | Lunch or dinner |
| Nuts (almonds, walnuts) | a handful | Snack |
| Vegetables | two fistfuls | every meal |
| Oily fish (mackerel, salmon) | one piece, 2–3 times a week | Lunch or dinner |

## 🍽️ A Day of Meals
- **Breakfast**: oatmeal + unsweetened soy milk + half an apple
- **Lunch**: 2/3 bowl mixed-grain rice + fish or tofu + two vegetable sides
- **Snack**: a handful of almonds
- **Dinner**: chicken breast or tofu + leafy greens + soybean-paste soup (half the broth)
- **Eating order**: vegetables → protein → carbs

**Start here**: ① quit alcohol and sugary drinks ② cut processed meat and fried food ③ oatmeal for breakfast
"""))

    // MARK: 혈당

    static let bloodSugar = DietGuidePreset(
        id: "bloodSugar", emoji: "🍬",
        ko: Text(title: "혈당 관리",
                 summary: "단 음료와 흰 탄수화물을 줄이고, 채소부터 먹어요",
                 body: """
## 🚫 금지
- **단 음료**: 탄산음료, 과일주스, 믹스커피, 버블티
- **디저트**: 케이크, 도넛, 아이스크림, 사탕
- **식후 바로 눕기**

## ⬇️ 줄이기
| 식품 | 허용 기준 |
|---|---|
| 흰밥, 흰빵, 국수, 떡 | 흰밥은 2/3공기, 잡곡으로 바꾸기 |
| 과일 | 하루 한 번 주먹 하나 (주스 말고 통째로) |
| 감자, 고구마, 옥수수 | 밥 대신일 때만 |
| 라면, 짜장면 같은 한 그릇 면 | 주 1회 이하 |

## ✅ 드세요
| 식품 | 양 | 언제 |
|---|---|---|
| 채소 (나물, 쌈채소) | 두 주먹, 가장 먼저 | 끼니마다 |
| 단백질 (생선, 두부, 달걀, 닭가슴살) | 손바닥 하나 | 끼니마다 |
| 잡곡밥 (현미, 귀리) | 2/3공기 | 점심이나 저녁 |
| 무가당 플레인 요거트 | 1컵 | 간식 |
| 견과류 | 한 줌 | 간식 |

## 🍽️ 하루 예시
- **아침**: 삶은 달걀 2개 + 방울토마토 + 통밀빵 한 쪽
- **점심**: 잡곡밥 2/3 + 생선구이 + 나물 두 가지
- **간식**: 플레인 요거트 + 호두 몇 알
- **저녁**: 두부부침 + 쌈채소 + 된장국 (밥은 반 공기)
- **먹는 순서**: 채소 → 단백질 → 탄수화물

💡 식후 10~15분 걷기만 해도 혈당이 덜 오릅니다.

**먼저 이것만**: ① 단 음료를 물이나 차로 ② 채소부터 먹기 ③ 밥은 2/3공기
"""),
        en: Text(title: "Blood Sugar",
                 summary: "Cut sugary drinks and white carbs, and eat vegetables first",
                 body: """
## 🚫 Avoid
- **Sugary drinks**: soda, fruit juice, sweetened coffee, bubble tea
- **Desserts**: cake, doughnuts, ice cream, candy
- **Lying down right after eating**

## ⬇️ Cut Down
| Food | Limit |
|---|---|
| White rice, white bread, noodles | 2/3 bowl of rice, switch to whole grains |
| Fruit | one fist-sized serving a day (whole, not juice) |
| Potatoes, sweet potatoes, corn | only in place of rice |
| Big bowls of noodles | once a week or less |

## ✅ Eat
| Food | Amount | When |
|---|---|---|
| Vegetables | two fistfuls, first | every meal |
| Protein (fish, tofu, eggs, chicken) | one palm | every meal |
| Whole grains (brown rice, oats) | 2/3 bowl | Lunch or dinner |
| Plain unsweetened yogurt | 1 cup | Snack |
| Nuts | a handful | Snack |

## 🍽️ A Day of Meals
- **Breakfast**: 2 boiled eggs + cherry tomatoes + 1 slice whole-wheat bread
- **Lunch**: 2/3 bowl mixed-grain rice + grilled fish + two vegetable sides
- **Snack**: plain yogurt + a few walnuts
- **Dinner**: pan-fried tofu + leafy greens + soybean-paste soup (half a bowl of rice)
- **Eating order**: vegetables → protein → carbs

💡 A 10–15 minute walk after meals blunts the blood sugar spike.

**Start here**: ① swap sugary drinks for water or tea ② vegetables first ③ 2/3 bowl of rice
"""))

    // MARK: 혈압

    static let bloodPressure = DietGuidePreset(
        id: "bloodPressure", emoji: "🧂",
        ko: Text(title: "혈압 관리 (싱겁게)",
                 summary: "국물 · 젓갈 · 라면을 줄이고 채소 · 과일 · 저지방 유제품을 챙겨요",
                 body: """
## 🚫 금지
- **국물 다 마시기** (찌개, 라면, 국밥)
- **짠 반찬**: 젓갈, 장아찌, 자반
- **가공육과 즉석식품**: 햄, 소시지, 컵라면, 냉동 만두
- **과음**

## ⬇️ 줄이기
| 식품 | 허용 기준 |
|---|---|
| 김치 | 한 끼 반 접시 |
| 라면, 짬뽕 | 주 1회 이하, 스프 절반 |
| 간장, 고추장, 쌈장 | 찍지 말고 조금 얹기 |
| 외식 | 간을 싱겁게 해 달라고 하기 |
| 커피 | 하루 1~2잔 |

## ✅ 드세요
| 식품 | 양 | 언제 |
|---|---|---|
| 채소 (시금치, 브로콜리, 토마토) | 두 주먹 | 끼니마다 |
| 과일 (바나나, 키위, 사과) | 하루 1~2번 | 간식 |
| 저지방 우유나 플레인 요거트 | 하루 1~2컵 | 아침 |
| 콩, 두부, 생선 | 손바닥 하나 | 점심이나 저녁 |
| 잡곡밥 | 2/3공기 | 점심이나 저녁 |

## 🍽️ 하루 예시
- **아침**: 귀리 우유 + 바나나 + 삶은 달걀
- **점심**: 잡곡밥 + 생선구이 + 나물 (국은 건더기만)
- **간식**: 키위 2개
- **저녁**: 두부조림 (싱겁게) + 쌈채소 + 토마토

💡 칼륨이 많은 채소 · 과일은 소금을 몸 밖으로 내보냅니다. 신장 질환이 있으면 칼륨은 의사와 상의하세요.

**먼저 이것만**: ① 국물은 남기기 ② 젓갈 · 장아찌 끊기 ③ 끼니마다 채소 두 주먹
"""),
        en: Text(title: "Blood Pressure (Low Salt)",
                 summary: "Cut broth, salty sides and instant food; add vegetables, fruit and low-fat dairy",
                 body: """
## 🚫 Avoid
- **Finishing the broth** (stews, ramen, soups)
- **Salty sides**: pickles, salted fish, cured foods
- **Processed and instant food**: ham, sausage, cup noodles, frozen dumplings
- **Heavy drinking**

## ⬇️ Cut Down
| Food | Limit |
|---|---|
| Kimchi | half a plate per meal |
| Ramen, spicy noodle soup | once a week or less, half the seasoning |
| Soy sauce, chili paste, dips | a little on top, no dipping |
| Eating out | ask for less salt |
| Coffee | 1–2 cups a day |

## ✅ Eat
| Food | Amount | When |
|---|---|---|
| Vegetables (spinach, broccoli, tomato) | two fistfuls | every meal |
| Fruit (banana, kiwi, apple) | 1–2 times a day | Snack |
| Low-fat milk or plain yogurt | 1–2 cups a day | Breakfast |
| Beans, tofu, fish | one palm | Lunch or dinner |
| Whole grains | 2/3 bowl | Lunch or dinner |

## 🍽️ A Day of Meals
- **Breakfast**: oats with milk + banana + boiled egg
- **Lunch**: mixed-grain rice + grilled fish + vegetable sides (eat the soup, leave the broth)
- **Snack**: 2 kiwis
- **Dinner**: lightly seasoned braised tofu + leafy greens + tomato

💡 Potassium-rich vegetables and fruit help flush out salt. With kidney disease, ask your doctor about potassium.

**Start here**: ① leave the broth ② quit pickles and salted fish ③ two fistfuls of vegetables every meal
"""))

    // MARK: 체중 감량

    static let weightLoss = DietGuidePreset(
        id: "weightLoss", emoji: "⚖️",
        ko: Text(title: "체중 감량",
                 summary: "굶지 말고, 단백질 · 채소로 배를 채우고 간식 · 야식을 줄여요",
                 body: """
## 🚫 금지
- **단 음료와 술**: 마시는 칼로리는 배가 안 부릅니다
- **끼니 거르기**: 다음 끼니에 몰아 먹게 됩니다
- **먹으면서 화면 보기**

## ⬇️ 줄이기
| 식품 | 허용 기준 |
|---|---|
| 튀김, 치킨, 피자 | 주 1회 이하 |
| 빵, 과자, 떡 | 주 1~2회 |
| 밥 | 2/3공기 |
| 소스, 드레싱 | 따로 받아 찍어 먹기 |
| 야식 | 잠들기 3시간 전부터 안 먹기 |

## ✅ 드세요
| 식품 | 양 | 언제 |
|---|---|---|
| 채소 | 접시의 절반 | 끼니마다 |
| 단백질 (닭가슴살, 생선, 두부, 달걀) | 손바닥 하나 | 끼니마다 |
| 물 | 하루 1.5~2L, 식전 한 컵 | 끼니마다 |
| 그릭요거트나 삶은 달걀 | 1개 | 간식 |

## 🍽️ 하루 예시
- **아침**: 그릭요거트 + 베리 + 견과류 조금
- **점심**: 잡곡밥 2/3 + 닭가슴살이나 생선 + 채소 반 접시
- **간식**: 삶은 달걀 1개나 방울토마토
- **저녁**: 두부나 생선 + 쌈채소 듬뿍 (밥은 반 공기)
- **먹는 순서**: 채소 → 단백질 → 탄수화물

💡 한 끼에 20분 이상 천천히 먹으면 덜 먹어도 배가 부릅니다.

**먼저 이것만**: ① 단 음료를 물로 ② 접시 절반은 채소 ③ 야식 끊기
"""),
        en: Text(title: "Weight Loss",
                 summary: "Don't starve: fill up on protein and vegetables, cut snacks and late-night eating",
                 body: """
## 🚫 Avoid
- **Sugary drinks and alcohol**: liquid calories don't fill you up
- **Skipping meals**: you overeat at the next one
- **Eating in front of a screen**

## ⬇️ Cut Down
| Food | Limit |
|---|---|
| Fried food, fried chicken, pizza | once a week or less |
| Bread, cookies, rice cakes | 1–2 times a week |
| Rice | 2/3 bowl |
| Sauces, dressings | on the side, dip instead of pour |
| Late-night eating | nothing 3 hours before bed |

## ✅ Eat
| Food | Amount | When |
|---|---|---|
| Vegetables | half the plate | every meal |
| Protein (chicken breast, fish, tofu, eggs) | one palm | every meal |
| Water | 1.5–2 L a day, a glass before eating | every meal |
| Greek yogurt or a boiled egg | 1 | Snack |

## 🍽️ A Day of Meals
- **Breakfast**: Greek yogurt + berries + a few nuts
- **Lunch**: 2/3 bowl mixed-grain rice + chicken breast or fish + half a plate of vegetables
- **Snack**: 1 boiled egg or cherry tomatoes
- **Dinner**: tofu or fish + plenty of leafy greens (half a bowl of rice)
- **Eating order**: vegetables → protein → carbs

💡 Taking 20 minutes or more per meal helps you feel full on less.

**Start here**: ① swap sugary drinks for water ② half the plate vegetables ③ no late-night eating
"""))

    // MARK: 단백질

    static let protein = DietGuidePreset(
        id: "protein", emoji: "💪",
        ko: Text(title: "단백질 챙기기 (운동)",
                 summary: "기름 적은 부위로 끼니마다 단백질을 채워요",
                 body: """
> 🟢 자주 드세요 · 🟡 주 1~2회 · 🔴 피하세요

## 🥩 고기와 생선
| 등급 | 식품 | 이유 |
|---|---|---|
| 🟢 | **닭가슴살, 닭안심** | 지방이 가장 적은 단백질 |
| 🟢 | **돼지 안심 · 뒷다리, 소 우둔 · 사태** | 기름 적은 살코기 |
| 🟢 | **고등어, 연어, 대구, 참치(물에 담긴 캔)** | 생선은 지방이 적거나 좋은 지방 |
| 🟡 | 목살, 앞다리살, 소 안심 | 기름을 떼고 먹기 |
| 🔴 | **삼겹살, 차돌박이, 꽃등심** | 포화지방이 많습니다 |
| 🔴 | 치킨, 돈가스, 너겟 | 튀김옷과 기름 |

## 🥚 달걀 · 유제품 · 콩
| 등급 | 식품 | 이유 |
|---|---|---|
| 🟢 | **달걀** (흰자는 더 먹어도) | 값싸고 흡수가 잘 됩니다 |
| 🟢 | **그릭요거트, 저지방 우유** | 단백질이 많고 지방이 적습니다 |
| 🟢 | **두부, 두유(무가당), 콩** | 식물성 단백질 + 섬유 |
| 🔴 | 가당 요거트, 바나나우유 | 설탕 |

## 🍽️ 하루 예시
- **아침**: 달걀 2개 + 그릭요거트 + 통밀빵
- **점심**: 잡곡밥 + 닭가슴살이나 생선 + 채소
- **간식**: 두유 1팩이나 삶은 달걀
- **저녁**: 돼지 안심 수육이나 두부 + 쌈채소

## 🍳 조리법
| 🟢 좋은 조리법 | 🔴 피할 조리법 |
|---|---|
| 삶기, 수육, 찜 | 튀김, 전 |
| 에어프라이어, 그릴 | 버터 구이 |

**하루 단백질 양**: 운동을 한다면 **체중 1kg당 1.2~1.6g**, 한 끼에 손바닥 크기 1~1.5개쯤입니다.

💡 신장 질환이 있다면 고단백 식단 전에 의사와 상의하세요.
"""),
        en: Text(title: "Protein (Training)",
                 summary: "Get protein at every meal from lean cuts",
                 body: """
> 🟢 often · 🟡 1–2 times a week · 🔴 avoid

## 🥩 Meat & Fish
| Grade | Food | Why |
|---|---|---|
| 🟢 | **Chicken breast, tenderloin** | the leanest protein |
| 🟢 | **Pork tenderloin, lean beef round** | lean cuts |
| 🟢 | **Mackerel, salmon, cod, tuna (in water)** | little fat, or the good kind |
| 🟡 | Pork shoulder, beef tenderloin | trim the fat |
| 🔴 | **Pork belly, marbled beef** | high in saturated fat |
| 🔴 | Fried chicken, cutlets, nuggets | batter and oil |

## 🥚 Eggs, Dairy & Soy
| Grade | Food | Why |
|---|---|---|
| 🟢 | **Eggs** (extra whites are fine) | cheap and well absorbed |
| 🟢 | **Greek yogurt, low-fat milk** | high protein, low fat |
| 🟢 | **Tofu, unsweetened soy milk, beans** | plant protein + fiber |
| 🔴 | Sweetened yogurt, flavored milk | sugar |

## 🍽️ A Day of Meals
- **Breakfast**: 2 eggs + Greek yogurt + whole-wheat toast
- **Lunch**: mixed-grain rice + chicken breast or fish + vegetables
- **Snack**: soy milk or a boiled egg
- **Dinner**: boiled pork tenderloin or tofu + leafy greens

## 🍳 Cooking
| 🟢 Good | 🔴 Avoid |
|---|---|
| Boiling, steaming | Deep-frying |
| Air fryer, grill | Pan-frying in butter |

**Daily protein**: if you train, **1.2–1.6 g per kg of body weight**, about 1–1.5 palm-sized portions per meal.

💡 If you have kidney disease, talk to your doctor before a high-protein diet.
"""))

    // MARK: 속 편한

    static let gentleStomach = DietGuidePreset(
        id: "gentleStomach", emoji: "🌿",
        ko: Text(title: "속 편한 식단 (위염 · 역류)",
                 summary: "자극적인 것과 늦은 식사를 피하고, 조금씩 천천히 먹어요",
                 body: """
## 🚫 금지
- **먹고 바로 눕기**: 2~3시간은 앉거나 서 있기
- **술, 담배**
- **아주 맵거나 짠 음식**: 불닭, 마라, 짬뽕

## ⬇️ 줄이기
| 식품 | 허용 기준 |
|---|---|
| 커피, 탄산음료 | 하루 1잔, 빈속에는 마시지 않기 |
| 튀김, 기름진 고기 | 주 1회 이하 |
| 초콜릿, 박하 | 가끔 |
| 신 과일 (오렌지, 레몬) · 토마토 | 속이 쓰리면 피하기 |
| 저녁 식사 | 잠들기 3시간 전에 끝내기 |

## ✅ 드세요
| 식품 | 양 | 언제 |
|---|---|---|
| 죽, 부드러운 밥 | 평소의 2/3 | 아침 |
| 흰살생선, 두부, 달걀찜 | 손바닥 하나 | 점심이나 저녁 |
| 익힌 채소 (양배추, 애호박, 브로콜리) | 한 주먹 | 끼니마다 |
| 바나나, 사과(익힌 것) | 하나 | 간식 |

## 🍽️ 하루 예시
- **아침**: 야채죽이나 오트밀 + 바나나
- **점심**: 밥 2/3 + 흰살생선 + 양배추 · 애호박 볶음
- **간식**: 바나나나 플레인 요거트
- **저녁**: 두부 · 달걀찜 + 익힌 채소 (잠들기 3시간 전까지)

💡 배부르기 전, 80%쯤에서 수저를 놓으세요. 증상이 계속되면 병원에 가 보세요.

**먼저 이것만**: ① 먹고 바로 눕지 않기 ② 빈속 커피 끊기 ③ 저녁은 일찍 조금
"""),
        en: Text(title: "Gentle on the Stomach (Gastritis · Reflux)",
                 summary: "Skip spicy food and late meals; eat small and slow",
                 body: """
## 🚫 Avoid
- **Lying down after eating**: stay upright for 2–3 hours
- **Alcohol and smoking**
- **Very spicy or salty food**

## ⬇️ Cut Down
| Food | Limit |
|---|---|
| Coffee, fizzy drinks | 1 a day, never on an empty stomach |
| Fried food, fatty meat | once a week or less |
| Chocolate, mint | now and then |
| Citrus and tomatoes | skip if they burn |
| Dinner | finish 3 hours before bed |

## ✅ Eat
| Food | Amount | When |
|---|---|---|
| Porridge, soft rice | 2/3 of your usual | Breakfast |
| White fish, tofu, steamed egg | one palm | Lunch or dinner |
| Cooked vegetables (cabbage, zucchini, broccoli) | a fistful | every meal |
| Banana, baked apple | one | Snack |

## 🍽️ A Day of Meals
- **Breakfast**: vegetable porridge or oatmeal + banana
- **Lunch**: 2/3 bowl rice + white fish + sautéed cabbage and zucchini
- **Snack**: banana or plain yogurt
- **Dinner**: tofu or steamed egg + cooked vegetables (3 hours before bed)

💡 Stop at about 80% full. If symptoms continue, see a doctor.

**Start here**: ① don't lie down after eating ② no coffee on an empty stomach ③ an early, light dinner
"""))
}
