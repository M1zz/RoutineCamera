//
//  MealLoggingIntents.swift
//  RoutineCamera
//
//  앱을 열지 않고 기록하는 App Intents — 액션버튼/단축어/시리로 "다 먹음" 한 탭.
//  Phase 2에서 잠금화면/홈 위젯 버튼도 이 인텐트를 재사용한다.
//
//  식단 기록은 Siri · Spotlight 가 알아보게 색인한다(iOS 18+). 메모 · 음식 · 찍은 곳으로 찾고, 누르면 그 기록이 열린다.
//
//  "세끼에 점심 기록해줘" — 끼니 · 메모 · 사진을 받아 앱을 열지 않고 남긴다. 사진은 다른 앱 · 단축어에서 넘겨받는다.
//  "세끼 오늘 뭐 먹었어" — 오늘 남긴 끼니를 글로 돌려준다(메모 · 일기 앱으로 이어진다).
//

import AppIntents
import CoreSpotlight
import CoreTransferable
import Foundation
import UIKit
import UniformTypeIdentifiers
import RoutineCameraCore

/// "다 먹음" 기록 — 가장 최근 '먹는 중'(식전만 찍은) 기록에 다먹음 신호를 붙이고,
/// 없으면 현재 시각으로 추론한 끼니에 사진 없이 다먹음 기록을 남긴다.
struct LogAteAllIntent: AppIntent {
    static var title: LocalizedStringResource = "다 먹음 기록"
    static var description = IntentDescription("방금 먹은 걸 '다 먹음'으로 남깁니다. 앱을 열지 않아도 돼요.")
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = MealRecordStore.shared
        let mealType: MealType
        let date: Date
        if let inProgress = store.latestEatingInProgress() {
            mealType = inProgress.mealType
            date = inProgress.date
        } else {
            mealType = MealType.inferred()
            date = Date()
        }
        // 단축어·시리의 '다 먹음'도 식단 기록이다 — 운동 앨범을 보고 있어도 식단에 남긴다
        var saved = mealType
        store.inDietAlbum { saved = store.recordAteAllAsNew(date: date, mealType: mealType) }
        return .result(dialog: "\(saved.displayName) 다 먹음으로 남겼어요.")
    }
}

// MARK: - 끼니 골라 기록

/// Siri 가 말로 고르는 끼니. 간식은 하루 여러 칸 중 빈 칸에 들어간다.
enum MealKind: String, AppEnum {
    case breakfast, lunch, dinner, snack

    static let typeDisplayRepresentation = TypeDisplayRepresentation(
        name: LocalizedStringResource("끼니", comment: "Siri: which meal (breakfast, lunch, dinner, snack)")
    )
    static let caseDisplayRepresentations: [MealKind: DisplayRepresentation] = [
        .breakfast: DisplayRepresentation(title: LocalizedStringResource("아침"), image: .init(systemName: "sunrise.fill")),
        .lunch: DisplayRepresentation(title: LocalizedStringResource("점심"), image: .init(systemName: "sun.max.fill")),
        .dinner: DisplayRepresentation(title: LocalizedStringResource("저녁"), image: .init(systemName: "moon.stars.fill")),
        .snack: DisplayRepresentation(title: LocalizedStringResource("간식"), image: .init(systemName: "cup.and.saucer.fill"))
    ]

    /// 오늘 이 끼니가 들어갈 칸. 간식은 오늘 비어 있는 첫 간식 칸(다 찼으면 마지막 칸).
    func slot(takenToday taken: Set<MealType>) -> MealType {
        switch self {
        case .breakfast: .breakfast
        case .lunch: .lunch
        case .dinner: .dinner
        case .snack: MealType.snacks.first { !taken.contains($0) } ?? MealType.snacks.last ?? .snack1
        }
    }
}

/// 끼니를 골라 남긴다. 사진을 받으면 그 사진으로, 없으면 사진 없이. 메모는 함께 적는다.
/// 이미 남긴 끼니면 지우거나 덮지 않고 사진 · 메모만 더한다.
struct LogMealIntent: AppIntent {
    static let title = LocalizedStringResource("식사 기록하기", comment: "Siri: log a meal")
    static let description = IntentDescription(
        LocalizedStringResource("끼니를 골라 사진이나 메모와 함께 남깁니다. 앱을 열지 않아도 돼요.", comment: "Siri: log meal description")
    )

    @Parameter(title: LocalizedStringResource("끼니"),
               description: LocalizedStringResource("비워 두면 지금 시각에 맞는 끼니", comment: "Siri: meal defaults to the current time"))
    var meal: MealKind?

    @Parameter(title: LocalizedStringResource("메모"))
    var memo: String?

    @Parameter(title: LocalizedStringResource("intent.photo", defaultValue: "사진", comment: "Siri/Shortcuts: one meal photo (singular)"),
               supportedContentTypes: [.image])
    var photo: IntentFile?

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$meal) 기록하기") {
            \.$memo
            \.$photo
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<MealRecordEntity> & ProvidesDialog {
        let store = MealRecordStore.shared
        let now = Date()
        let taken = Set(store.dietMeals(for: now).values.filter(\.isComplete).map(\.mealType))
        let slot = meal?.slot(takenToday: taken) ?? store.recordableMealType(at: now)

        // 넘겨받은 사진은 카메라로 찍은 사진과 같은 크기 · 형식으로 줄여서 남긴다. 무거운 일은 메인 밖에서.
        var imageData: Data?
        if let photo {
            let raw = photo.data
            imageData = await Task.detached(priority: .userInitiated) {
                MealImageResizer.storedSquareImage(from: raw)?.jpegData(compressionQuality: 0.8)
            }.value
            guard imageData != nil else { throw MealIntentError.unreadablePhoto }
        }

        let note = memo?.trimmingCharacters(in: .whitespacesAndNewlines)
        store.inDietAlbum {
            // 이미 사진이 다 찬 끼니(간식 칸이 다 찬 날 · 이미 남긴 점심을 또 남길 때)는 덮지 않고 한 장 더 붙인다
            if let imageData,
               store.dietMeals(for: now)[slot]?.takesNewPhotoAsExtra(usesAfterPhoto: SettingsManager.shared.useAfterPhoto) == true {
                _ = store.addExtraPhoto(date: now, mealType: slot, imageData: imageData)
            } else if let imageData {
                store.addOrUpdateMeal(date: now, mealType: slot, imageData: imageData, isBefore: true, capturedAt: now)
                // 넘겨받은 사진 한 장이 곧 한 끼다 — '먹는 중' 으로 남겨 두지 않는다(식사 시간은 재지 않는다).
                store.recordAteAll(date: now, mealType: slot, finishedAt: nil)
            } else {
                store.recordWithoutPhoto(date: now, mealType: slot, capturedAt: now)
            }
            if let note, !note.isEmpty {
                let old = store.dietMeals(for: now)[slot]?.memo?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                store.updateMemo(date: now, mealType: slot, memo: old.isEmpty ? note : old + "\n" + note)
            }
        }
        guard let saved = store.dietMeals(for: now)[slot] else { throw MealIntentError.notSaved }
        return .result(
            value: MealRecordEntity(saved),
            dialog: IntentDialog(LocalizedStringResource("\(slot.displayName)을 남겼어요.", comment: "Siri: meal logged. Argument is the meal name"))
        )
    }
}

/// 오늘 남긴 끼니를 글로. "아침 8:10 · 토스트" 처럼 한 줄에 한 끼.
struct TodayMealsIntent: AppIntent {
    static let title = LocalizedStringResource("오늘 먹은 것", comment: "Siri: what I ate today")
    static let description = IntentDescription(
        LocalizedStringResource("오늘 남긴 식사를 끼니 · 시각 · 음식 · 메모와 함께 글로 알려 줍니다.", comment: "Siri: today's meals description")
    )

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let records = MealRecordStore.shared.dietMeals(for: Date()).values.filter(\.isComplete)
            .sorted { $0.sortDate < $1.sortDate }
        guard !records.isEmpty else {
            return .result(value: "", dialog: IntentDialog(LocalizedStringResource("오늘은 아직 남긴 식사가 없어요.", comment: "Siri: nothing logged today")))
        }
        let text = MealDayText.lines(records, name: \.displayName) { $0.formatted(date: .omitted, time: .shortened) }
        let names = records.map(\.mealType.displayName).joined(separator: ", ")
        return .result(
            value: text,
            dialog: IntentDialog(LocalizedStringResource("오늘은 \(names)을 남겼어요.", comment: "Siri: meals logged today. Argument is a comma-separated list of meal names"))
        )
    }
}

enum MealIntentError: Error, CustomLocalizedStringResourceConvertible {
    case unreadablePhoto
    case notSaved

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .unreadablePhoto: LocalizedStringResource("사진을 읽지 못했어요. 다른 사진으로 해 주세요.", comment: "Siri: the passed image could not be read")
        case .notSaved: LocalizedStringResource("기록을 남기지 못했어요. 앱을 열어 확인해 주세요.", comment: "Siri: the meal could not be saved")
        }
    }
}

// MARK: - 식사 기록

/// 열어 달라는 식사 기록. ContentView 가 그 기록의 사진 화면을 띄우고 비운다.
@MainActor @Observable
final class MealRouter {
    static let shared = MealRouter()
    var recordID: UUID?
}

struct MealRecordEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(
        name: LocalizedStringResource("식사 기록", comment: "Siri/Spotlight: one logged meal")
    )
    static let defaultQuery = MealRecordQuery()

    let id: UUID
    let mealName: String
    let day: String
    /// 메모 · 음식 이름 · 찍은 곳. 검색 · 색인에 쓴다.
    let text: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(mealName)", subtitle: "\(day)")
    }

    init(_ record: MealRecord) {
        id = record.id
        mealName = record.mealType.displayName
        day = record.date.formatted(date: .abbreviated, time: .omitted)
        text = record.searchText
    }

    @MainActor private static var indexedRevision: Int?

    /// 식단 앨범의 기록 — 최근 것부터.
    @MainActor
    static func all() -> [MealRecordEntity] {
        MealRecordStore.shared.dietMeals.filter(\.isComplete)
            .sorted { $0.sortDate > $1.sortDate }
            .map(MealRecordEntity.init)
    }

    /// Spotlight 에 싣는 기록을 지금 것에 맞춘다. 앱을 열 때와 뒤로 보낼 때 부른다.
    /// 지난번에 싣은 뒤로 식단 기록이 그대로면 건너뛴다 — 앞뒤로 오갈 때마다 전부 다시 싣지 않게.
    @MainActor
    static func reindex() async {
        let revision = MealRecordStore.shared.dietRevision
        guard revision != indexedRevision else { return }
        indexedRevision = revision
        let entities = all()
        let index = CSSearchableIndex.default()
        try? await index.deleteAppEntities(ofType: MealRecordEntity.self)
        try? await index.indexAppEntities(entities)
    }
}

/// 단축어에서 글을 받는 동작으로 넘기면 "점심 · 6월 3일" 과 메모 · 음식이 간다.
extension MealRecordEntity: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation { [$0.mealName + " · " + $0.day, $0.text].filter { !$0.isEmpty }.joined(separator: "\n") }
    }
}

extension MealRecordEntity: IndexedEntity {
    var attributeSet: CSSearchableItemAttributeSet {
        let set = defaultAttributeSet
        set.textContent = text
        return set
    }
}

struct MealRecordQuery: EntityStringQuery {
    func entities(for identifiers: [UUID]) async throws -> [MealRecordEntity] {
        let wanted = Set(identifiers)
        return await MealRecordEntity.all().filter { wanted.contains($0.id) }
    }

    /// 메모 · 음식 · 찍은 곳 · 끼니 이름에서 찾는다.
    func entities(matching string: String) async throws -> [MealRecordEntity] {
        await MealRecordEntity.all().filter {
            $0.text.localizedCaseInsensitiveContains(string) || $0.mealName.localizedCaseInsensitiveContains(string)
        }
    }

    func suggestedEntities() async throws -> [MealRecordEntity] {
        Array(await MealRecordEntity.all().prefix(20))
    }
}

/// 식사 기록을 연다. Spotlight · Siri 결과를 누르면 여기로 온다.
struct OpenMealRecordIntent: OpenIntent {
    static let title = LocalizedStringResource("식사 기록 열기", comment: "Siri/Spotlight: open a logged meal")
    static let description = IntentDescription(
        LocalizedStringResource("남긴 식사 기록의 사진과 메모를 엽니다.", comment: "Siri: open meal record description")
    )

    @Parameter(title: LocalizedStringResource("식사 기록", comment: "Siri: meal record parameter"),
               description: LocalizedStringResource("열어 볼 식사 기록", comment: "Siri: meal record parameter description"))
    var target: MealRecordEntity

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        MealRouter.shared.recordID = target.id
        return .result()
    }
}

/// 시리/단축어 자동 노출 문구.
struct MealLoggingShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogAteAllIntent(),
            phrases: [
                "\(.applicationName)에 다 먹었다고 기록해 줘",
                "\(.applicationName)에 다 먹음 기록",
                "\(.applicationName) 다 먹었어"
            ],
            shortTitle: "다 먹음",
            systemImageName: "checkmark.circle.fill"
        )
        AppShortcut(
            intent: LogMealIntent(),
            phrases: [
                "\(.applicationName)에 식사 기록할래",
                "\(.applicationName)에 \(\.$meal) 기록해줘",
                "\(.applicationName)에 \(\.$meal) 먹었다고 남겨줘",
                "\(.applicationName)에 식사 기록해줘"
            ],
            shortTitle: "식사 기록하기",
            systemImageName: "fork.knife"
        )
        AppShortcut(
            intent: TodayMealsIntent(),
            phrases: [
                "\(.applicationName)에서 오늘 식사 보여 줘",
                "\(.applicationName) 오늘 뭐 먹었어",
                "\(.applicationName)에서 오늘 먹은 거 알려줘"
            ],
            shortTitle: "오늘 먹은 것",
            systemImageName: "list.bullet.rectangle"
        )
    }
}
