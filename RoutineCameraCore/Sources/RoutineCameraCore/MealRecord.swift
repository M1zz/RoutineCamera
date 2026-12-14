//
//  MealRecord.swift
//  RoutineCameraCore
//
//  한 끼 기록 모델 (순수 Foundation). 이미지는 Data로 보관.
//

import Foundation

// 사진 분석 결과 (기기 안 Vision). description 은 예전 버전이 남긴 설명 — 있으면 그대로 보인다
public struct VisionAnalysisData: Codable, Sendable {
    public let foodItems: [String]
    public let extractedText: [String]
    public let confidence: Float
    public let analyzedDate: Date
    public let description: String?

    public init(foodItems: [String], extractedText: [String], confidence: Float, analyzedDate: Date, description: String? = nil) {
        self.foodItems = foodItems
        self.extractedText = extractedText
        self.confidence = confidence
        self.analyzedDate = analyzedDate
        self.description = description
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        foodItems = try c.decode([String].self, forKey: .foodItems)
        extractedText = try c.decode([String].self, forKey: .extractedText)
        confidence = try c.decode(Float.self, forKey: .confidence)
        analyzedDate = try c.decode(Date.self, forKey: .analyzedDate)
        description = try c.decodeIfPresent(String.self, forKey: .description)
    }

    public var summary: String {
        var result = ""
        // 패키지엔 리소스가 없어 앱/위젯 번들(.main)의 카탈로그에서 찾는다
        if !foodItems.isEmpty {
            let foods = foodItems.joined(separator: ", ")
            result += "🍽️ " + String(localized: "음식: \(foods)", bundle: .main, comment: "Food analysis summary: detected foods") + "\n"
        }
        if let desc = description, !desc.isEmpty { result += "💬 \(desc)\n" }
        if !extractedText.isEmpty {
            let text = extractedText.joined(separator: " ")
            result += "📝 " + String(localized: "텍스트: \(text)", bundle: .main, comment: "Food analysis summary: text found in the photo")
        }
        return result.isEmpty ? String(localized: "분석 결과 없음", bundle: .main, comment: "Food analysis summary: nothing found") : result
    }
}

/// 사진을 찍은 곳. 이름은 찍은 뒤 기기에서 주소로 바꿔 둔 것 (못 바꿨으면 nil)
public struct MealPlace: Codable, Equatable, Sendable {
    public let latitude: Double
    public let longitude: Double
    public var name: String?

    public init(latitude: Double, longitude: Double, name: String? = nil) {
        self.latitude = latitude
        self.longitude = longitude
        self.name = name
    }
}

public struct MealRecord: Identifiable, Codable, Sendable {
    public let id: UUID
    public let date: Date
    public let mealType: MealType
    public var beforeImageData: Data?
    public var afterImageData: Data?
    /// 더 남긴 사진 (피드백 "한 기록에 사진을 두 장", 2026-12-06). 식전 · 식후와 달리 뜻이 없는 "한 장 더" 라
    /// 운동 기록이나 식후 사진을 쓰지 않는 설정에서도 붙는다. 넘겨 보는 순서대로.
    public var extraImageData: [Data]
    public var memo: String?
    public var recordedWithoutPhoto: Bool
    public var hidePhotoCountBadge: Bool
    public var visionAnalysis: VisionAnalysisData?
    public var capturedAt: Date?
    public var ateAll: Bool
    /// 찍은 곳 (설정에서 켰을 때만). 친구에게는 올리지 않는다
    public var place: MealPlace?
    /// 얼마나 먹었는지 (다 / 절반 / 조금). 남기지 않았으면 nil
    public var portion: MealPortion?
    /// 먹기 시작한 실제 시각 — 식전 사진을 그 자리에서 남겼을 때만. 나중에 채운 기록이면 nil
    /// (capturedAt 은 사용자가 고칠 수 있는 "먹은 시각" 이라 식사 시간을 재는 데 쓰지 않는다)
    public var startedAt: Date?
    /// 다 먹은 실제 시각 — 먹는 중이던 식사를 식후 사진이나 "다 먹음" 으로 마쳤을 때만
    public var finishedAt: Date?
    /// 대략의 열량(kcal). 평소보다 열량이 높은 음식 · 간식을 먹었을 때만 적어 두는 표시라
    /// 하루 합계나 목표는 세지 않는다 (피드백 "热量记录", 2026-12-07). 적지 않았으면 nil
    public var calories: Int?

    public init(id: UUID = UUID(), date: Date, mealType: MealType, beforeImageData: Data? = nil, afterImageData: Data? = nil, extraImageData: [Data] = [], memo: String? = nil, recordedWithoutPhoto: Bool = false, hidePhotoCountBadge: Bool = false, visionAnalysis: VisionAnalysisData? = nil, capturedAt: Date? = nil, ateAll: Bool = false, place: MealPlace? = nil, portion: MealPortion? = nil, startedAt: Date? = nil, finishedAt: Date? = nil, calories: Int? = nil) {
        self.id = id
        self.date = date
        self.mealType = mealType
        self.beforeImageData = beforeImageData
        self.afterImageData = afterImageData
        self.extraImageData = extraImageData
        self.memo = memo
        self.recordedWithoutPhoto = recordedWithoutPhoto
        self.hidePhotoCountBadge = hidePhotoCountBadge
        self.visionAnalysis = visionAnalysis
        self.capturedAt = capturedAt
        self.ateAll = ateAll
        self.place = place
        self.portion = portion
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.calories = calories
    }

    /// 적을 수 있는 가장 큰 열량 (kcal)
    public static let maxCalories = 9999

    /// 사람이 친 글자에서 열량을 읽는다. 숫자가 없거나 0 이면 nil(지움), 너무 크면 가장 큰 값으로.
    public static func calories(fromInput text: String) -> Int? {
        let value = text.compactMap(\.wholeNumberValue).prefix(6).reduce(0) { $0 * 10 + $1 }
        return value > 0 ? min(value, maxCalories) : nil
    }

    /// 같은 기록(id 유지)에 사진만 바꿔 끼운 사본 — 사진을 파일로 빼서 저장하고 다시 붙일 때 쓴다
    /// 더 남긴 사진은 `extras` 를 주지 않으면 그대로 둔다.
    public func replacingImages(before: Data?, after: Data?, extras: [Data]? = nil) -> MealRecord {
        var copy = self
        copy.beforeImageData = before
        copy.afterImageData = after
        if let extras { copy.extraImageData = extras }
        return copy
    }

    /// 한 기록에 더 남길 수 있는 사진 수 (식전 · 식후 말고)
    public static let maxExtraPhotos = 4

    /// 새로 남기는 사진(바꾸기가 아닌)을 식전 · 식후 칸 대신 "한 장 더" 로 붙여야 하는지.
    /// 식전 · 식후 칸이 다 차 있으면 그 칸에 넣는 순간 있던 사진이 사라진다 — 간식 칸이 다 찬 날의 다음 간식,
    /// 이미 남긴 끼니를 단축어로 또 남길 때. 식후 사진을 쓰지 않으면 식전 한 장으로 찬 것으로 본다.
    public func takesNewPhotoAsExtra(usesAfterPhoto: Bool) -> Bool {
        guard beforeImageData != nil else { return false }
        if usesAfterPhoto && afterImageData == nil { return false }
        return canAddExtraPhoto
    }

    /// 사진을 한 장 더 붙일 수 있는지 — 먼저 남긴 사진이 있고, 자리가 남았을 때
    public var canAddExtraPhoto: Bool {
        (beforeImageData != nil || afterImageData != nil) && extraImageData.count < Self.maxExtraPhotos
    }

    /// 이 기록의 사진 수 (식전 · 식후 · 더 남긴 사진)
    public var photoCount: Int {
        (beforeImageData != nil ? 1 : 0) + (afterImageData != nil ? 1 : 0) + extraImageData.count
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        date = try c.decode(Date.self, forKey: .date)
        mealType = try c.decode(MealType.self, forKey: .mealType)
        beforeImageData = try c.decodeIfPresent(Data.self, forKey: .beforeImageData)
        afterImageData = try c.decodeIfPresent(Data.self, forKey: .afterImageData)
        extraImageData = try c.decodeIfPresent([Data].self, forKey: .extraImageData) ?? []
        memo = try c.decodeIfPresent(String.self, forKey: .memo)
        recordedWithoutPhoto = try c.decodeIfPresent(Bool.self, forKey: .recordedWithoutPhoto) ?? false
        hidePhotoCountBadge = try c.decodeIfPresent(Bool.self, forKey: .hidePhotoCountBadge) ?? false
        visionAnalysis = try c.decodeIfPresent(VisionAnalysisData.self, forKey: .visionAnalysis)
        capturedAt = try c.decodeIfPresent(Date.self, forKey: .capturedAt)
        ateAll = try c.decodeIfPresent(Bool.self, forKey: .ateAll) ?? false
        place = try c.decodeIfPresent(MealPlace.self, forKey: .place)
        // 모르는 값(새 버전이 더한 양)이면 버리지 않고 비워 둔다 — 기록 전체를 못 읽게 되지 않게
        portion = (try? c.decodeIfPresent(MealPortion.self, forKey: .portion)) ?? nil
        startedAt = try c.decodeIfPresent(Date.self, forKey: .startedAt)
        finishedAt = try c.decodeIfPresent(Date.self, forKey: .finishedAt)
        calories = try c.decodeIfPresent(Int.self, forKey: .calories)
    }

    /// 밥 먹는 데 걸린 시간(분). 시작 · 끝을 둘 다 그 자리에서 남긴 식사만, 믿을 만한 길이일 때만
    public var eatingMinutes: Int? { MealPace.minutes(from: startedAt, to: finishedAt) }

    /// 썸네일용 (식후 우선, 없으면 식전)
    public var thumbnailImageData: Data? { afterImageData ?? beforeImageData ?? extraImageData.first }

    /// 사진 1장 이상 / 사진 없이 기록 / "다 먹음" 중 하나라도면 완료
    public var isComplete: Bool {
        beforeImageData != nil || afterImageData != nil || !extraImageData.isEmpty || recordedWithoutPhoto || ateAll
    }

    /// 정렬용 시각 (촬영 시각 있으면 그것, 없으면 그날 날짜)
    public var sortDate: Date { capturedAt ?? date }

    /// 순간 피드의 자리: 촬영 시각, 없으면 그날의 끼니 대표 시각.
    /// 같은 날 안에서도 아침(아래) → 저녁(위) 순으로 시간 흐름대로 놓인다.
    public func feedDate(calendar: Calendar = .current) -> Date {
        if let capturedAt { return capturedAt }
        let base = calendar.startOfDay(for: date)
        return calendar.date(byAdding: .hour, value: mealType.typicalHour, to: base) ?? base
    }
    public var feedDate: Date { feedDate() }

    /// 식전만 찍고 아직 식후/다먹음 신호가 없는 미마감 기록
    public var isEatingInProgress: Bool {
        beforeImageData != nil && afterImageData == nil && !ateAll && !recordedWithoutPhoto
    }

    /// "먹는 중"으로 볼 수 있는 상태 — 당일 기록에만 해당
    public var isEatingInProgressToday: Bool { isEatingInProgress(asOf: Date()) }

    /// 식전만 남긴 채 날이 지나간 기록 → 마무리 기록이 필요한 상태
    public var needsRecordCompletion: Bool { needsRecordCompletion(asOf: Date()) }

    /// 기준 시각과 같은 날의 미마감 기록인지
    public func isEatingInProgress(asOf now: Date, calendar: Calendar = .current) -> Bool {
        self.isEatingInProgress && calendar.isDate(sortDate, inSameDayAs: now)
    }

    /// 기준 시각보다 이전 날에 남긴 미마감 기록인지
    public func needsRecordCompletion(asOf now: Date, calendar: Calendar = .current) -> Bool {
        self.isEatingInProgress && !calendar.isDate(sortDate, inSameDayAs: now)
    }

    /// 식전·식후 둘 다 있어 식사가 마감된 기록
    public var hasBeforeAfterComparison: Bool {
        beforeImageData != nil && afterImageData != nil
    }

    /// 식후만 남기고 식전 사진이 비어 있는 기록 → 어떤 사진이 필요한지 화면에 그대로 표시하기 위함
    public var needsBeforePhoto: Bool {
        afterImageData != nil && beforeImageData == nil && !ateAll && !recordedWithoutPhoto
    }
}
