//
//  VisionAnalyzer.swift
//  RoutineCamera
//
//  Vision Framework를 사용한 식단 분석 (이미지 분류 + OCR)
//

import Foundation
import Vision
import UIKit
import os

// 분석 결과 모델
nonisolated struct FoodAnalysisResult: Sendable {
    let foodItems: [String] // 인식된 음식 종류
    let extractedText: [String] // 추출된 텍스트
    let confidence: Float // 신뢰도 (0.0 ~ 1.0)

    var summary: String {
        var result = ""

        if !foodItems.isEmpty {
            result += String(localized: "🍽️ 음식: \(foodItems.joined(separator: ", "))", comment: "Analysis summary line listing recognized foods") + "\n"
        }

        if !extractedText.isEmpty {
            result += String(localized: "📝 텍스트: \(extractedText.joined(separator: " "))", comment: "Analysis summary line with text read from the photo")
        }

        return result.isEmpty ? String(localized: "분석 결과 없음", comment: "Shown when photo analysis found nothing") : result
    }
}

/// 메인 액터에 묶지 않는다 — 분석은 백그라운드 큐에서 돈다(프로젝트 기본 격리가 MainActor 다).
nonisolated final class VisionAnalyzer: Sendable {
    static let shared = VisionAnalyzer()

    private init() {}

    /// Vision 이름표 → 음식 이름. **여기 있는 이름표만 음식으로 친다.**
    ///
    /// Vision 분류기는 사진에 보이는 것을 다 말한다(table · chopsticks · wood_natural …).
    /// 예전에는 그걸 그대로 적어서 식단에 "테이블, 젓가락, 나무" 가 남았다. 음식만 남긴다.
    /// 이름표는 `VNClassifyImageRequest().supportedIdentifiers()` 가 내는 것 그대로다.
    private let foodNames: [String: String] = {
        let groups: [(name: String, labels: [String])] = [
            (String(localized: "밥", comment: "Food name recognized in a meal photo"), ["rice", "risotto", "paella", "biryani"]),
            (String(localized: "빵", comment: "Food name recognized in a meal photo"), ["bread", "white_bread", "baked_goods", "pastry", "naan", "pita", "tortilla", "biscuit", "scone"]),
            (String(localized: "베이글", comment: "Food name recognized in a meal photo"), ["bagel"]),
            (String(localized: "크루아상", comment: "Food name recognized in a meal photo"), ["croissant"]),
            (String(localized: "파스타", comment: "Food name recognized in a meal photo"), ["pasta", "spaghetti"]),
            (String(localized: "라면", comment: "Food name recognized in a meal photo"), ["ramen"]),
            (String(localized: "피자", comment: "Food name recognized in a meal photo"), ["pizza"]),
            (String(localized: "샌드위치", comment: "Food name recognized in a meal photo"), ["sandwich"]),
            (String(localized: "햄버거", comment: "Food name recognized in a meal photo"), ["hamburger"]),
            (String(localized: "핫도그", comment: "Food name recognized in a meal photo"), ["hotdog"]),
            (String(localized: "타코", comment: "Food name recognized in a meal photo"), ["taco"]),
            (String(localized: "부리또", comment: "Food name recognized in a meal photo"), ["burrito"]),
            (String(localized: "초밥", comment: "Food name recognized in a meal photo"), ["sushi"]),
            (String(localized: "고기", comment: "Food name recognized in a meal photo"), ["meat"]),
            (String(localized: "소고기", comment: "Food name recognized in a meal photo"), ["beef"]),
            (String(localized: "스테이크", comment: "Food name recognized in a meal photo"), ["steak"]),
            (String(localized: "갈비", comment: "Food name recognized in a meal photo"), ["spareribs"]),
            (String(localized: "베이컨", comment: "Food name recognized in a meal photo"), ["bacon"]),
            (String(localized: "소시지", comment: "Food name recognized in a meal photo"), ["sausage", "salami", "pepperoni"]),
            (String(localized: "햄", comment: "Food name recognized in a meal photo"), ["ham"]),
            (String(localized: "미트볼", comment: "Food name recognized in a meal photo"), ["meatball"]),
            (String(localized: "꼬치", comment: "Food name recognized in a meal photo"), ["kebab", "satay", "souvlaki"]),
            (String(localized: "후라이드 치킨", comment: "Food name recognized in a meal photo"), ["fried_chicken"]),
            (String(localized: "닭고기", comment: "Food name recognized in a meal photo"), ["grilled_chicken", "poultry"]),
            (String(localized: "생선", comment: "Food name recognized in a meal photo"), ["fish", "mackerel", "sardine", "anchovy", "trout", "seabass", "snapper"]),
            (String(localized: "연어", comment: "Food name recognized in a meal photo"), ["salmon"]),
            (String(localized: "참치", comment: "Food name recognized in a meal photo"), ["tuna"]),
            (String(localized: "해산물", comment: "Food name recognized in a meal photo"), ["seafood", "shellfish", "shellfish_prepared", "lobster"]),
            (String(localized: "게", comment: "Food name recognized in a meal photo"), ["crab"]),
            (String(localized: "굴", comment: "Food name recognized in a meal photo"), ["oyster"]),
            (String(localized: "조개", comment: "Food name recognized in a meal photo"), ["clam", "mussel", "scallop"]),
            (String(localized: "해조류", comment: "Food name recognized in a meal photo"), ["seaweed"]),
            (String(localized: "튀김", comment: "Food name recognized in a meal photo"), ["tempura"]),
            (String(localized: "볶음", comment: "Food name recognized in a meal photo"), ["stir_fry"]),
            (String(localized: "카레", comment: "Food name recognized in a meal photo"), ["curry"]),
            (String(localized: "수프", comment: "Food name recognized in a meal photo"), ["soup"]),
            (String(localized: "만두", comment: "Food name recognized in a meal photo"), ["dumpling", "gyoza", "wonton", "pierogi"]),
            (String(localized: "스프링롤", comment: "Food name recognized in a meal photo"), ["springroll"]),
            (String(localized: "감자튀김", comment: "Food name recognized in a meal photo"), ["fries"]),
            (String(localized: "계란", comment: "Food name recognized in a meal photo"), ["egg", "fried_egg", "scrambled_eggs", "yolk"]),
            (String(localized: "오믈렛", comment: "Food name recognized in a meal photo"), ["omelet"]),
            (String(localized: "팬케이크", comment: "Food name recognized in a meal photo"), ["pancake", "crepe"]),
            (String(localized: "와플", comment: "Food name recognized in a meal photo"), ["waffle"]),
            (String(localized: "치즈", comment: "Food name recognized in a meal photo"), ["cheese"]),
            (String(localized: "요거트", comment: "Food name recognized in a meal photo"), ["yogurt"]),
            (String(localized: "시리얼", comment: "Food name recognized in a meal photo"), ["cereal"]),
            (String(localized: "오트밀", comment: "Food name recognized in a meal photo"), ["oatmeal"]),
            (String(localized: "샐러드", comment: "Food name recognized in a meal photo"), ["salad", "coleslaw", "caprese", "tabbouleh"]),
            (String(localized: "채소", comment: "Food name recognized in a meal photo"), ["vegetable", "arugula", "asparagus", "artichoke", "beet", "cauliflower", "celery", "daikon", "green_beans", "leek", "radish", "kohlrabi", "bell_pepper", "pepper_veggie", "garlic", "bean", "edamame", "pea"]),
            (String(localized: "토마토", comment: "Food name recognized in a meal photo"), ["tomato"]),
            (String(localized: "감자", comment: "Food name recognized in a meal photo"), ["potato"]),
            (String(localized: "당근", comment: "Food name recognized in a meal photo"), ["carrot"]),
            (String(localized: "양파", comment: "Food name recognized in a meal photo"), ["onion"]),
            (String(localized: "상추", comment: "Food name recognized in a meal photo"), ["lettuce"]),
            (String(localized: "브로콜리", comment: "Food name recognized in a meal photo"), ["broccoli"]),
            (String(localized: "오이", comment: "Food name recognized in a meal photo"), ["cucumber"]),
            (String(localized: "옥수수", comment: "Food name recognized in a meal photo"), ["corn"]),
            (String(localized: "버섯", comment: "Food name recognized in a meal photo"), ["mushroom"]),
            (String(localized: "호박", comment: "Food name recognized in a meal photo"), ["pumpkin", "zucchini"]),
            (String(localized: "시금치", comment: "Food name recognized in a meal photo"), ["spinach"]),
            (String(localized: "가지", comment: "Food name recognized in a meal photo"), ["eggplant"]),
            (String(localized: "아보카도", comment: "Food name recognized in a meal photo"), ["avocado"]),
            (String(localized: "과일", comment: "Food name recognized in a meal photo"), ["fruit", "apricot", "berry", "blackberry", "raspberry", "cranberry", "citrus_fruit", "grapefruit", "lime", "fig", "plum", "nectarine", "pomegranate", "papaya", "guava", "lychee", "coconut", "passionfruit", "starfruit", "durian", "mangosteen", "rambutan"]),
            (String(localized: "사과", comment: "Food name recognized in a meal photo"), ["apple"]),
            (String(localized: "바나나", comment: "Food name recognized in a meal photo"), ["banana"]),
            (String(localized: "오렌지", comment: "Food name recognized in a meal photo"), ["oranges"]),
            (String(localized: "귤", comment: "Food name recognized in a meal photo"), ["mandarine"]),
            (String(localized: "딸기", comment: "Food name recognized in a meal photo"), ["strawberry"]),
            (String(localized: "포도", comment: "Food name recognized in a meal photo"), ["grape"]),
            (String(localized: "수박", comment: "Food name recognized in a meal photo"), ["watermelon"]),
            (String(localized: "복숭아", comment: "Food name recognized in a meal photo"), ["peach"]),
            (String(localized: "배", comment: "Food name recognized in a meal photo"), ["pear"]),
            (String(localized: "망고", comment: "Food name recognized in a meal photo"), ["mango"]),
            (String(localized: "파인애플", comment: "Food name recognized in a meal photo"), ["pineapple"]),
            (String(localized: "키위", comment: "Food name recognized in a meal photo"), ["kiwi"]),
            (String(localized: "레몬", comment: "Food name recognized in a meal photo"), ["lemon"]),
            (String(localized: "체리", comment: "Food name recognized in a meal photo"), ["cherry"]),
            (String(localized: "블루베리", comment: "Food name recognized in a meal photo"), ["blueberry"]),
            (String(localized: "멜론", comment: "Food name recognized in a meal photo"), ["melon", "cantaloupe", "honeydew"]),
            (String(localized: "감", comment: "Food name recognized in a meal photo"), ["persimmon"]),
            (String(localized: "견과류", comment: "Food name recognized in a meal photo"), ["nut", "almond", "cashew", "peanut", "pecan", "pistachio", "macadamia", "chestnut"]),
            (String(localized: "커피", comment: "Food name recognized in a meal photo"), ["coffee"]),
            (String(localized: "차", comment: "Food name recognized in a meal photo"), ["tea_drink"]),
            (String(localized: "버블티", comment: "Food name recognized in a meal photo"), ["bubble_tea", "tapioca_pearls"]),
            (String(localized: "주스", comment: "Food name recognized in a meal photo"), ["juice"]),
            (String(localized: "스무디", comment: "Food name recognized in a meal photo"), ["smoothie"]),
            (String(localized: "밀크셰이크", comment: "Food name recognized in a meal photo"), ["milkshake"]),
            (String(localized: "탄산음료", comment: "Food name recognized in a meal photo"), ["soda"]),
            (String(localized: "맥주", comment: "Food name recognized in a meal photo"), ["beer"]),
            (String(localized: "와인", comment: "Food name recognized in a meal photo"), ["wine", "red_wine", "white_wine", "sparkling_wine"]),
            (String(localized: "칵테일", comment: "Food name recognized in a meal photo"), ["cocktail", "margarita", "martini", "mojito", "sangria"]),
            (String(localized: "술", comment: "Food name recognized in a meal photo"), ["liquor", "tequila"]),
            (String(localized: "케이크", comment: "Food name recognized in a meal photo"), ["cake", "cake_regular", "birthday_cake", "wedding_cake", "cheesecake", "fruitcake", "cupcake"]),
            (String(localized: "쿠키", comment: "Food name recognized in a meal photo"), ["cookie", "biscotti", "gingerbread"]),
            (String(localized: "아이스크림", comment: "Food name recognized in a meal photo"), ["ice_cream", "frozen_dessert", "popsicle"]),
            (String(localized: "초콜릿", comment: "Food name recognized in a meal photo"), ["chocolate", "chocolate_chip"]),
            (String(localized: "사탕", comment: "Food name recognized in a meal photo"), ["candy", "candy_other", "candy_cane", "lollipop", "caramel", "taffy", "marshmallow"]),
            (String(localized: "파이", comment: "Food name recognized in a meal photo"), ["pie", "strudel"]),
            (String(localized: "도넛", comment: "Food name recognized in a meal photo"), ["donut"]),
            (String(localized: "머핀", comment: "Food name recognized in a meal photo"), ["muffin"]),
            (String(localized: "팝콘", comment: "Food name recognized in a meal photo"), ["popcorn"]),
            (String(localized: "디저트", comment: "Food name recognized in a meal photo"), ["dessert", "pudding", "flan", "jello", "souffle", "baklava", "tiramisu", "brownie"]),
            (String(localized: "간식", comment: "Food name recognized in a meal photo"), ["nachos", "pretzel"]),
            (String(localized: "요리", comment: "Food name recognized in a meal photo"), ["casserole", "quesadilla", "falafel", "hummus", "guacamole", "shawarma", "antipasti", "tapas", "bruschetta", "fondue", "teriyaki", "samosa"]),
        ]
        return groups.reduce(into: [:]) { map, group in
            group.labels.forEach { map[$0] = group.name }
        }
    }()

    /// 더 자세한 이름이 함께 잡히면 빼는 큰 갈래 — "과일, 사과" 가 아니라 "사과".
    private let broadLabels: Set<String> = [
        "meat", "fish", "seafood", "vegetable", "fruit", "nut", "bread", "baked_goods", "dessert", "liquor"
    ]

    /// 믿을 만한 이름표 가운데 음식만, 같은 이름은 한 번만, 많아야 다섯 개.
    func foodItems(from labels: [(identifier: String, confidence: Float)]) -> [String] {
        let foods = labels.filter { $0.confidence > 0.25 && foodNames[$0.identifier] != nil }
        let specific = foods.filter { !broadLabels.contains($0.identifier) }
        var seen = Set<String>()
        return (specific.isEmpty ? foods : specific)
            .compactMap { foodNames[$0.identifier] }
            .filter { seen.insert($0).inserted }
            .prefix(5)
            .map { $0 }
    }

    // 음식 + 텍스트 종합 분석
    /// 분석은 백그라운드에서 돌고, completion 은 메인에서 불린다.
    ///
    /// 1.2.2 에서 여기서 앱이 죽었다(libdispatch, 짝 없는 dispatch_group_leave).
    /// Vision 은 요청이 실패하면 요청의 완료 콜백을 에러로 부르고 **그와 함께** `perform` 도
    /// throw 한다. 콜백과 catch 가 둘 다 completion 을 불러 그룹을 두 번 떠났다.
    /// 그래서 요청에 콜백을 달지 않는다 — `perform` 이 끝나면 `results` 를 읽는다. 한 길뿐이다.
    /// 정확도 OCR 은 무거워 메인에서 돌면 화면이 멈추므로 백그라운드 큐에서 돌린다.
    func analyzeFoodImage(_ image: UIImage,
                          completion: @escaping @MainActor @Sendable (Result<FoodAnalysisResult, Error>) -> Void) {
        guard let cgImage = image.cgImage else {
            let error = NSError(domain: "VisionAnalyzer", code: -1, userInfo: [NSLocalizedDescriptionKey: String(localized: "이미지 변환 실패", comment: "Error: the photo could not be read for analysis")])
            DispatchQueue.main.async { completion(.failure(error)) }
            return
        }

        DispatchQueue.global(qos: .userInitiated).async {
            let objects = self.classifyObjects(cgImage: cgImage)
            let texts = self.extractText(cgImage: cgImage)
            let result = FoodAnalysisResult(
                foodItems: objects.items,
                extractedText: texts.items,
                confidence: max(objects.confidence, texts.confidence)
            )
            DispatchQueue.main.async { completion(.success(result)) }
        }
    }

    // 이미지 분류 (음식 관련 항목 추출)
    private func classifyObjects(cgImage: CGImage) -> (items: [String], confidence: Float) {
        let request = VNClassifyImageRequest()
        do {
            try VNImageRequestHandler(cgImage: cgImage, options: [:]).perform([request])
        } catch {
            Log.analysis.error("이미지 분류 오류: \(error.localizedDescription)")
            return ([], 0)
        }
        let observations = request.results ?? []

        let items = foodItems(from: observations.map { ($0.identifier, $0.confidence) })
        let confidence = observations.first?.confidence ?? 0

        Log.analysis.info("이미지 분류 결과: \(items.joined(separator: ", ")) (신뢰도: \(confidence))")
        return (items, confidence)
    }

    // 텍스트 추출 (OCR)
    private func extractText(cgImage: CGImage) -> (items: [String], confidence: Float) {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["ko-KR", "en-US"] // 한글 + 영어
        request.usesLanguageCorrection = true
        do {
            try VNImageRequestHandler(cgImage: cgImage, options: [:]).perform([request])
        } catch {
            Log.analysis.error("텍스트 추출 오류: \(error.localizedDescription)")
            return ([], 0)
        }
        let candidates = (request.results ?? []).compactMap { $0.topCandidates(1).first }

        let texts = candidates.filter { $0.confidence > 0.5 }.map(\.string)
        let confidence = candidates.map(\.confidence).max() ?? 0

        Log.analysis.info("텍스트 추출 결과: \(texts.joined(separator: " ")) (신뢰도: \(confidence))")
        return (texts, confidence)
    }
}
