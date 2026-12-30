//
//  SubscriptionManager.swift
//  RoutineCamera
//
//  세끼 플러스 · 프로 — 두 등급, 등급마다 월간 · 연간 구독과 평생 이용권.
//  플러스는 나 혼자 쓰는 기능, 프로는 플러스 전부에 기록을 지도 · 리포트 · 파일로 꺼내는 기능을 더한다.
//  StoreKit 2 엔진(상품 로드·구매·복원·권한 추적·트랜잭션 리스너·오프라인 캐시)은 LeeoKit 의 LeeoStore 가 맡고,
//  여기서는 앱 시작 때 스토어를 띄워 두고 "이 기능을 지금 쓸 수 있나" 만 답한다.
//  무엇이 무료이고 무엇이 프로인지는 RoutineCameraSpec 의 gate 한 곳에 있다.
//

import SwiftUI
import Combine
import StoreKit
import LeeoKit
import RoutineCameraCore

/// 유료로 여는 기능. rawValue 는 RoutineCameraSpec 의 gate 키와 같다.
/// 어느 등급이 여는지는 `plusFeatures` · `proFeatures` 한 곳에 있다.
enum ProFeature: String, LeeoProFeature, CaseIterable, Identifiable {
    var id: String { rawValue }

    // 플러스
    case groupCreate   // 그룹 여러 개 만들기 (무료 1개)
    case insights      // 자세한 통계 — 전후 비교, 자주 먹은 음식
    case appLock       // Face ID 잠금
    case habitHistory  // 지난 달의 스탬프 · 물 · 카페인, 스탬프별 이어 온 날과 횟수 (달력을 넘겨 먹은 사진을 보는 것은 무료)
    case customStamps  // 나만의 스탬프 만들기 (기본 스탬프는 무료)
    case cutout        // 사진을 탭하면 음식만 펀칭 스티커처럼 (사용자 결정으로 플러스, 2026-12-10)
    // 프로
    case groupPro      // 내가 만든 그룹 사람들도 프로 (사용자 결정 2026-12-19) — 규칙은 GroupPro
    case mealMap       // 찍은 곳을 지도에 모아 보기
    case weeklyReport  // 지난 주를 한 장으로 + 월요일 알림
    case pdfExport     // 기간을 골라 PDF 로 내보내기
    case bulkSave      // 기간을 골라 사진앱에 한꺼번에 저장
    case weightTrend   // 몸무게 흐름을 식사 · 운동과 나란히 (몸무게 적기는 무료 — 사용자 결정 2026-12-09)

    static let plusFeatures: [ProFeature] = [.groupCreate, .insights, .appLock, .habitHistory, .customStamps, .cutout]
    static let proFeatures: [ProFeature] = [.groupPro, .mealMap, .weeklyReport, .pdfExport, .bulkSave, .weightTrend]

    /// 통계 화면의 '기록 꺼내 보기' 줄 — 프로 기능 중 열어 볼 화면이 있는 것
    static let recordTools = proFeatures.filter { $0 != .groupPro }

    /// 이 기능을 여는 등급 이름 (배지 · 안내용)
    var tierName: String {
        Self.plusFeatures.contains(self)
            ? String(localized: "플러스", comment: "Paid tier name (lower)")
            : String(localized: "프로", comment: "Paid tier name (higher)")
    }

    var leeoTitle: String {
        switch self {
        case .groupCreate: return String(localized: "그룹을 여러 개 만들어요")
        case .insights:    return String(localized: "자세한 통계를 봐요")
        case .appLock:     return String(localized: "Face ID로 잠가요")
        case .habitHistory: return String(localized: "지난 달 스탬프 기록을 돌아봐요")
        case .customStamps: return String(localized: "나만의 스탬프를 만들어요")
        case .cutout:       return String(localized: "음식 사진을 스티커처럼 봐요")
        case .groupPro:     return String(localized: "그룹 사람들도 프로를 함께 써요")
        case .mealMap:      return String(localized: "어디서 먹었는지 지도로 봐요")
        case .weeklyReport: return String(localized: "지난 주를 한 장으로 받아 봐요")
        case .pdfExport:    return String(localized: "기록을 PDF로 내보내요")
        case .bulkSave:     return String(localized: "사진을 한꺼번에 저장해요")
        case .weightTrend:  return String(localized: "몸무게 흐름을 봐요")
        }
    }

    var leeoDetail: String {
        switch self {
        case .groupCreate: return String(localized: "가족, 회사, 운동 모임처럼 함께 먹는 사람마다 그룹을 따로 둘 수 있어요.")
        case .insights:    return String(localized: "몇 주 전과 지금의 식사를 나란히 보고, 자주 먹은 음식을 모아 봐요.")
        case .appLock:     return String(localized: "앱을 열 때 Face ID나 Touch ID로 내 식단 기록을 지켜요.")
        case .habitHistory: return String(localized: "지난 달에 찍은 스탬프를 달력으로 보고, 스탬프마다 몇 번 찍었는지와 며칠째 이어 가는지 봐요.")
        case .customStamps: return String(localized: "기본 스탬프에 없는 음식이나 습관을 이모지와 이름으로 만들어 찍어요.")
        case .cutout:       return String(localized: "사진을 탭하면 음식만 오려 흰 테두리를 두른 스티커로 바뀌어요. 다시 탭하면 원본이에요.")
        case .groupPro:     return String(localized: "내가 만든 그룹에 들어온 사람은 그룹에 있는 동안 모든 기능을 무료로 써요.")
        case .mealMap:      return String(localized: "찍은 곳을 남긴 기록을 지도 위에 모아 봐요.")
        case .weeklyReport: return String(localized: "월요일 아침마다 지난 주에 언제 무엇을 먹었는지 정리해 알려 드려요.")
        case .pdfExport:    return String(localized: "기간을 골라 사진, 시각, 메모를 PDF로 만들어 영양사나 트레이너에게 보내요.")
        case .bulkSave:     return String(localized: "기간을 골라 그동안 찍은 사진을 사진앱에 한 번에 저장해요.")
        case .weightTrend:  return String(localized: "몸무게가 바뀌는 모습을 식사, 운동 기록과 나란히 봐요.")
        }
    }

    var leeoIcon: String {
        switch self {
        case .groupCreate: return "person.3.fill"
        case .insights:    return "chart.bar.xaxis"
        case .appLock:     return "faceid"
        case .habitHistory: return "calendar"
        case .customStamps: return "seal.fill"
        case .cutout:       return "wand.and.stars"
        case .groupPro:     return "person.2.badge.plus"
        case .mealMap:      return "map.fill"
        case .weeklyReport: return "calendar.badge.clock"
        case .pdfExport:    return "doc.richtext"
        case .bulkSave:     return "square.and.arrow.down.on.square"
        case .weightTrend:  return "scalemass.fill"
        }
    }
}

@MainActor
final class SubscriptionManager: ObservableObject {
    static let shared = SubscriptionManager()

    // 상품 ID — App Store Connect 에 등록한 뒤로는 절대 바꾸지 않는다 (한 번 쓴 ID 는 다시 못 쓴다).
    // 구독 넷은 한 구독 그룹(Sekki Pro)에 넣고 프로를 플러스보다 위 레벨로 둔다 — 올리고 내릴 때 App Store 가 정산한다.
    // 평생은 비소모성. 1.2.3 까지 판 프로 상품(pro.*)은 그대로 프로다 — 이미 산 사람은 계속 모든 기능을 쓴다.
    static let plusYearlyID = "com.ysoup.routinecamera.plus.yearly"
    static let plusMonthlyID = "com.ysoup.routinecamera.plus.monthly"
    static let plusLifetimeID = "com.ysoup.routinecamera.plus.lifetime"
    static let yearlySubscriptionID = "com.ysoup.routinecamera.pro.yearly"
    static let monthlySubscriptionID = "com.ysoup.routinecamera.pro.monthly"
    static let lifetimeID = "com.ysoup.routinecamera.pro.lifetime"

    /// 등급별 상품. 결제 화면에 보이는 순서 = 이 순서, 첫 상품이 기본 선택 —
    /// 연간을 맨 위 · 기본으로 두고 평생은 맨 아래에 둬서 구독 쪽으로 이끈다.
    static let plusProductIDs = [plusYearlyID, plusMonthlyID, plusLifetimeID]
    static let proProductIDs = [yearlySubscriptionID, monthlySubscriptionID, lifetimeID]
    static let productIDs = plusProductIDs + proProductIDs

    /// 프로 선물 — 소모성 상품. 받는 사람은 평생(`lifetimeID`)을 산 것과 같아진다(`RoutineCameraSpec.monetization`).
    /// ⚠️ `productIDs` 에 넣지 않는다. 넣으면 선물을 산 사람 자신이 프로가 된다.
    static let giftProductID = "com.ysoup.routinecamera.gift.pro"

    /// 구독 선물 — 등급(플러스 · 프로) × 기간(1개월 · 1년)마다 소모성 상품 하나. 받는 사람은 그 구독의
    /// 무료 기간 오퍼 코드를 받는다(LeeoKit `LeeoGiftConfig.term`). 값은 같은 구독보다 20% 싸다(2026-12-15 결정).
    /// ⚠️ 이것도 `productIDs` 에 넣지 않는다.
    static let subscriptionGifts: [(giftID: String, grantsID: String, tier: String, term: LeeoGiftTerm)] = [
        ("com.ysoup.routinecamera.gift.plus.monthly", plusMonthlyID, "Plus", .month),
        ("com.ysoup.routinecamera.gift.plus.yearly", plusYearlyID, "Plus", .year),
        ("com.ysoup.routinecamera.gift.pro.monthly", monthlySubscriptionID, "Pro", .month),
        ("com.ysoup.routinecamera.gift.pro.yearly", yearlySubscriptionID, "Pro", .year),
    ]

    /// 팁(개발자 응원하기) — 소모성 상품 셋, 작은 것부터. 기능을 열지 않는다.
    /// ⚠️ `productIDs` 에 넣지 않는다. 넣으면 팁을 낸 사람이 프로가 된다.
    static let tipProductIDs = [
        "com.ysoup.routinecamera.tip.small",
        "com.ysoup.routinecamera.tip.medium",
        "com.ysoup.routinecamera.tip.large",
    ]

    let store: LeeoStore
    private var cancellable: AnyCancellable?

    private init() {
        #if DEBUG
        // 시뮬레이터 검증 · 스크린샷용: UNLOCK_PRO_FOR_TEST=1 이면 프로(모든 기능)로 연다
        if ProcessInfo.processInfo.environment["UNLOCK_PRO_FOR_TEST"] == "1" {
            store = LeeoStore(config: RoutineCameraSpec.paywall!, unlockOverride: { true })
        } else {
            store = LeeoStore(config: RoutineCameraSpec.paywall!)
        }
        #else
        store = LeeoStore(config: RoutineCameraSpec.paywall!)
        #endif
        // 선물 상품은 앱이 뜬 뒤에 하나씩 온다. 함께 지켜봐야 설정의 선물하기 줄이 다 온 것을 안다.
        cancellable = Publishers.MergeMany([store.objectWillChange] + store.gifts.map(\.objectWillChange)).sink { [weak self] _ in
            self?.objectWillChange.send()
        }
    }

    /// 파는 등급 이름, 낮은 것부터 (플러스, 프로)
    static let tierNames = RoutineCameraSpec.paywall?.gate.tiers.map(\.name) ?? []

    /// 플러스든 프로든 유료 등급이 하나라도 있는지
    var isPro: Bool { store.hasPro }

    /// 가진 등급 (없으면 nil)
    var tier: LeeoTier? { store.currentTier }

    /// 가장 높은 등급(프로)인지
    var isTopTier: Bool { store.gate.isUnlocked }

    /// 그룹 방장에게서 받은 프로가 언제까지인지 (없거나 지났으면 닫힘). 내 그룹 목록을 읽을 때마다 새로 정해진다.
    /// 기기에 적어 두어 인터넷이 없어도 그날까지 열린다. 산 것이 아니므로 `isPro` · `tier` 에는 섞지 않는다.
    @Published private(set) var groupProUntil = UserDefaults.standard.object(forKey: "groupProUntil") as? Date

    var hasGroupPro: Bool { (groupProUntil ?? .distantPast) > Date() }

    func receiveGroupPro(until date: Date?) {
        guard date != groupProUntil else { return }
        groupProUntil = date
        UserDefaults.standard.set(date, forKey: "groupProUntil")
    }

    /// 설정에서 권하는 선물, 싼 것부터: 플러스 1개월 · 1년, 프로 1개월 · 1년 · 평생. 처음 골라 둔 줄은 맨 끝(프로 평생)이다.
    var giftsForSale: [LeeoGiftStore] {
        let terms: [LeeoGiftTerm] = [.month, .year, .lifetime]
        func rank(_ gift: LeeoGiftStore) -> Int {
            (gift.config.tierName == "Plus" ? 0 : 10) + (terms.firstIndex(of: gift.config.term) ?? 0)
        }
        return store.gifts.sorted { rank($0) < rank($1) }
    }

    /// 팁 엔진. 상품 로드·결제 갱신은 LeeoStore 가 맡는다.
    var tipJar: LeeoTipJar? { store.tipJar }

    /// 개수 제한이 있는 기능 — current 는 지금까지 쓴 개수
    func evaluate(_ feature: ProFeature, current: Int = 0) -> LeeoGateDecision {
        hasGroupPro ? .allowed : store.gate.evaluate(feature.rawValue, current: current)
    }

    func allows(_ feature: ProFeature) -> Bool {
        hasGroupPro || store.gate.allows(feature.rawValue)
    }

    /// 하나 더 써도 되는지 (개수 제한 기능) — current 는 지금까지 쓴 개수
    func allows(_ feature: ProFeature, current: Int) -> Bool {
        evaluate(feature, current: current).isAllowed
    }

    /// 다른 기기 · 다시 설치한 뒤 산 것을 되찾는다. 되찾은 등급이 있으면 true
    func restore() async -> Bool {
        await store.restore()
        return store.hasPro
    }

    /// 앱이 다시 앞으로 올 때 — 다른 기기 구매·환불·만료를 반영한다
    func refresh() async {
        await store.refreshEntitlements()
    }
}

extension View {
    /// 세끼 플러스 · 프로 페이월. lead 가 있으면 "방금 막힌 그 기능" 과 그 기능을 여는 등급을 앞세운다.
    func proPaywall(isPresented: Binding<Bool>, lead: ProFeature? = nil) -> some View {
        sheet(isPresented: isPresented) { SekkiPaywall(lead: lead) }
    }
}

/// 세끼 페이월. LeeoKit 페이월(머리말 없이 기능 그림을 넘겨 본다. 고른 등급의 장만, 막힌 기능이 맨 앞) 아래에
/// 두 가지를 적는다: 한도에 막혔을 때 돈을 내지 않고 계속 쓰는 길, 그리고 받을 수 있는 첫 구독 할인.
/// 페이월이 떴다는 기록(`paywallShown`, 이유 = 막힌 기능 키 · 없으면 "open")은 LeeoKit 이 남긴다. 여기서 또 남기지 않는다.
struct SekkiPaywall: View {
    var lead: ProFeature?

    @ObservedObject private var subscription = SubscriptionManager.shared
    @State private var introOffers: [String] = []

    var body: some View {
        LeeoPaywallView<RoutineCameraSpec>(leadFeature: lead, showcases: ProFeature.showcases(leading: lead))
            // 돈을 내지 않는 길은 맨 위에, 본문 색으로. 맨 아래 옅은 글씨로는 눈에 띄지 않는다.
            .safeAreaInset(edge: .top, spacing: 0) {
                if let freeWay {
                    Text(freeWay)
                        .font(.body)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 20)
                        .padding(.top, 10)
                        .padding(.bottom, 4)
                        .background(.bar)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !introOffers.isEmpty {
                    VStack(spacing: 4) {
                        ForEach(introOffers, id: \.self) { Text($0) }
                    }
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 6)
                    .background(.bar)
                }
            }
            .task { await loadIntroOffers() }
    }

    /// 한도에 막혔을 때 돈을 내지 않고 계속 쓰는 길.
    /// 그룹은 지금 내가 만든 그룹 수로 센다(GroupsView). 내가 만든 그룹에서 나가면 그룹이 없어져 자리가 난다.
    private var freeWay: String? {
        lead == .groupCreate && !subscription.isPro
            ? String(localized: "다른 사람이 만든 그룹에 참여하는 건 계속 무료예요. 내가 만든 그룹에서 나가면 새 그룹을 만들 수 있어요.",
                     comment: "Paywall note when the free limit of one created group is hit: joining stays free, and leaving (which deletes) your own group frees the slot")
            : nil
    }

    /// 연 구독의 첫 구독 할인(먼저 내는 한 기간). App Store 가 그 할인을 주고 이 사람이 받을 수 있을 때만 적는다.
    /// 값은 StoreKit 이 준 그대로다. 할인이 없으면 아무것도 보이지 않는다.
    private func loadIntroOffers() async {
        guard !subscription.isTopTier else { return }
        let store = subscription.store
        if store.products.isEmpty { await store.loadProducts() }
        var found: [String] = []
        for tier in RoutineCameraSpec.paywall?.gate.tiers ?? [] {
            for product in store.products where tier.productIDs.contains(product.id) {
                guard let info = product.subscription, info.subscriptionPeriod.unit == .year,
                      let offer = info.introductoryOffer, offer.paymentMode == .payUpFront,
                      await info.isEligibleForIntroOffer else { continue }
                found.append("\(tier.name): " + String(format: LeeoLadderText.introFormat, offer.displayPrice))
            }
        }
        introOffers = found
    }
}

// MARK: - 회원 카드 화면에 넘길 지금 요금제 (→ LeeoPlanLink)

extension SubscriptionManager {
    /// 산 등급이 없으면 nil (그룹 덕분에 쓰는 프로는 산 것이 아니다). 새로 열린 것부터, 플러스에서 열린 것까지 적는다.
    var plan: LeeoPlan? {
        tier.map { tier in
            LeeoPlan(id: tier.id, name: tier.name,
                     features: ((tier.id == "pro" ? ProFeature.proFeatures : []) + ProFeature.plusFeatures).map { .init($0) })
        }
    }
}
