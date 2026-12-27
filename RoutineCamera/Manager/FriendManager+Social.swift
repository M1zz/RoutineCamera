//
//  FriendManager+Social.swift
//  RoutineCamera
//
//  친구 요청 → 수락(양방향) + 그룹
//
//  공개 DB는 "누구나 읽기, 생성자만 수정"이라 남의 레코드에 상태를 쓸 수 없다.
//  그래서 관계는 각자 자기 레코드만 만들고, 양쪽 레코드의 존재로 판정한다.
//  (Feedback이 "보내는 사람이 만들고 받는 사람이 쿼리"하는 것과 같은 패턴)
//
//  - FriendLink  : link_<내ID>_<상대ID> — 내가 만든 내 쪽 링크. 양쪽에 링크가 있으면 친구
//  - RCGroup     : group_<uuid> — 방장이 생성. 초대 코드로 검색
//  - GroupMember : member_<그룹ID>_<내ID> — 가입은 각자 자기 멤버 레코드를 만드는 셀프 등록
//
//  ⚠️ 공개 DB에는 읽기 제한이 없다. 수락·가입은 "앱 화면에 무엇을 보여줄지"를 정하는 UX 장치이고,
//     상대 userId를 아는 사람이 레코드를 읽는 것 자체를 막지는 못한다.
//

import Foundation
import CloudKit
import LeeoKit
import Combine
import RoutineCameraCore
import os

// MARK: - 모델

enum FriendLinkState: String {
    case requested  // 요청 보냄
    case accepted   // 수락함
    case rejected   // 거절함
}

/// 내가 받은 친구 요청
struct FriendRequest: Identifiable, Equatable, Codable {
    let id: String      // 보낸 사람 userId
    let code: String
    let name: String
    let createdAt: Date
}

/// 내가 보낸 요청 (상대 수락 대기 중이거나 거절당함)
struct PendingFriend: Identifiable, Equatable, Codable {
    let id: String      // 상대 userId
    let code: String
    let name: String
    let sentAt: Date
    let isRejected: Bool
}

/// 그룹에서 서로에게 무엇까지 보여줄지 (방장이 정한다)
enum GroupVisibility: String, CaseIterable, Identifiable, Codable {
    /// 기록을 올렸는지 여부만 — 사진·메모는 보이지 않는다
    case record
    /// 사진·메모까지 전부
    case full

    var id: String { rawValue }

    var title: String {
        switch self {
        case .record: return String(localized: "기록 여부만", comment: "Group visibility option: members see only whether a meal was logged")
        case .full: return String(localized: "먹은 것까지", comment: "Group visibility option: members see photos and notes")
        }
    }

    var summary: String {
        switch self {
        case .record: return String(localized: "누가 어떤 끼니를 기록했는지만 보여줍니다. 사진과 메모는 서로 보이지 않아요.", comment: "Group visibility summary: record only")
        case .full: return String(localized: "사진과 메모까지 그대로 보여줍니다. 무엇을 얼마나 먹었는지 서로 확인할 수 있어요.", comment: "Group visibility summary: full")
        }
    }

    var symbolName: String {
        switch self {
        case .record: return "checklist"
        case .full: return "photo.on.rectangle"
        }
    }
}

struct FriendGroup: Identifiable, Equatable, Codable {
    let id: String      // recordName: group_<uuid>
    let name: String
    let ownerId: String
    let inviteCode: String
    let createdAt: Date
    /// 예전에 만든 그룹에는 이 값이 없다 — 기존 동작(전체 공개)을 유지한다
    var visibility: GroupVisibility = .full
    var memberCount: Int = 0
    /// 방장이 프로라 그룹 사람들도 프로인 날 (`GroupPro`)
    var ownerProUntil: Date?
}

struct GroupMemberInfo: Identifiable, Equatable {
    let id: String      // userId
    let nickname: String
    let joinedAt: Date
}

/// FriendLink 레코드 한 건의 내부 표현
private struct FriendLinkRecord {
    let ownerId: String
    let otherId: String
    let ownerCode: String
    let otherCode: String
    let ownerNickname: String
    let otherNickname: String
    let state: FriendLinkState
    let isLegacy: Bool      // friendsJSON에서 이관된 관계 (상대가 아직 구버전일 수 있음)
    let createdAt: Date
}

@MainActor
extension FriendManager {

    // MARK: - 레코드 타입

    static let friendLinkRecordType = "FriendLink"
    static let groupRecordType = "RCGroup"
    static let groupMemberRecordType = "GroupMember"
    static let friendLinkSubscriptionKey = "friendLinkSubscriptionUserId"

    static func friendLinkName(owner: String, other: String) -> String {
        "link_\(owner)_\(other)"
    }

    static func groupMemberName(groupId: String, userId: String) -> String {
        "member_\(groupId)_\(userId)"
    }

    // MARK: - 친구 요청 / 수락

    /// 친구 요청 보내기. 상대가 수락해야 서로의 기록이 보인다.
    /// 상대가 이미 나에게 요청을 보내둔 상태라면 곧바로 수락 처리된다.
    func sendFriendRequest(code rawCode: String) async throws {
        let code = rawCode.uppercased()

        guard code.count == 6 else {
            throw NSError(domain: "FriendManager", code: -1,
                          userInfo: [NSLocalizedDescriptionKey: String(localized: "6자리 코드를 입력해주세요.", comment: "Error: friend code must be 6 characters")])
        }
        guard code != myUserCode else {
            throw NSError(domain: "FriendManager", code: -2,
                          userInfo: [NSLocalizedDescriptionKey: String(localized: "자신의 코드는 추가할 수 없습니다.", comment: "Error: tried to add own friend code")])
        }
        guard !myUserId.isEmpty else {
            throw NSError(domain: "FriendManager", code: -5,
                          userInfo: [NSLocalizedDescriptionKey: String(localized: "iCloud 계정을 확인할 수 없습니다.", comment: "Error: iCloud account unavailable")])
        }

        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            guard let record = try await findUserRecord(byCode: code) else {
                throw NSError(domain: "FriendManager", code: -3,
                              userInfo: [NSLocalizedDescriptionKey: String(localized: "존재하지 않는 코드입니다. 친구 앱에 지금 표시된 코드가 맞는지, 서로 같은 경로(TestFlight/앱스토어)로 설치한 앱인지 확인해주세요.", comment: "Error: friend code not found")])
            }

            let friendId = String(record.recordID.recordName.dropFirst("user_".count))
            guard friendId != myUserId else {
                throw NSError(domain: "FriendManager", code: -2,
                              userInfo: [NSLocalizedDescriptionKey: String(localized: "자신의 코드는 추가할 수 없습니다.", comment: "Error: tried to add own friend code")])
            }
            if friends.contains(where: { $0.id == friendId }) {
                throw NSError(domain: "FriendManager", code: -4,
                              userInfo: [NSLocalizedDescriptionKey: String(localized: "이미 추가된 친구입니다.", comment: "Error: already friends")])
            }
            if pendingFriends.contains(where: { $0.id == friendId && !$0.isRejected }) {
                throw NSError(domain: "FriendManager", code: -6,
                              userInfo: [NSLocalizedDescriptionKey: String(localized: "이미 요청을 보냈어요. 상대의 수락을 기다리는 중입니다.", comment: "Error: friend request already sent")])
            }

            let nickname = (record["nickname"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "friend.fallbackName", defaultValue: "친구", comment: "Fallback name for a friend without a nickname")
            // 상대가 먼저 보낸 요청이 있으면 바로 성사
            let alreadyRequestedByThem = incomingRequests.contains { $0.id == friendId }
            let state: FriendLinkState = alreadyRequestedByThem ? .accepted : .requested

            try await saveMyLink(otherId: friendId, otherCode: code, otherNickname: nickname, state: state)
            // 차단했던 사람을 코드로 다시 추가하면 차단을 푼다
            unblock(friendId)
            // 저장이 끝났으면 화면에 바로 반영하고, 전체 새로고침(iCloud 왕복 2번)은 뒤에서 한다
            if alreadyRequestedByThem {
                incomingRequests.removeAll { $0.id == friendId }
                friends.insert(Friend(id: friendId, code: code, name: nickname, addedDate: Date()), at: 0)
            } else {
                pendingFriends.removeAll { $0.id == friendId }
                pendingFriends.insert(PendingFriend(id: friendId, code: code, name: nickname,
                                                    sentAt: Date(), isRejected: false), at: 0)
            }
            _Concurrency.Task { await self.refreshSocialGraph() }

            Log.friends.info("친구 요청 \(alreadyRequestedByThem ? "수락(맞요청)" : "전송"): \(nickname) (\(code))")
        } catch {
            errorMessage = error.localizedDescription
            throw error
        }
    }

    // MARK: - 이름 바꾸기

    /// 내 이름이 적힌 곳(친구 연결의 ownerNickname, 그룹 멤버의 nickname)을 새 이름으로.
    /// 실패해도 다음에 이름을 바꿀 때 다시 맞춰지므로 조용히 넘어간다.
    func propagateMyNickname(_ nickname: String) async {
        guard !myUserId.isEmpty else { return }
        var changed: [CKRecord] = []

        let links = (try? await fetchAll(query: CKQuery(recordType: Self.friendLinkRecordType,
                                                        predicate: NSPredicate(format: "ownerId == %@", myUserId)))) ?? []
        for link in links where link["ownerNickname"] as? String != nickname {
            link["ownerNickname"] = nickname
            changed.append(link)
        }
        let memberships = (try? await fetchAll(query: CKQuery(recordType: Self.groupMemberRecordType,
                                                              predicate: NSPredicate(format: "userId == %@", myUserId)))) ?? []
        for member in memberships where member["nickname"] as? String != nickname {
            member["nickname"] = nickname
            changed.append(member)
        }
        guard !changed.isEmpty else { return }

        for start in stride(from: 0, to: changed.count, by: 100) {
            let chunk = Array(changed[start..<min(start + 100, changed.count)])
            _ = try? await database.modifyRecords(saving: chunk, deleting: [], savePolicy: .changedKeys, atomically: false)
        }
        Log.friends.info("새 이름을 친구·그룹 \(changed.count)곳에 반영")
    }

    // MARK: - 차단 · 신고 (다른 사람이 올린 글·사진을 보는 앱이라 꼭 있어야 한다)

    private static let blockedUsersKey = "blockedUserIds_v1"

    /// 차단한 사람 — 그 사람의 댓글·반응을 보이지 않게 하고, 요청도 다시 뜨지 않는다 (이 기기 기준)
    var blockedUserIds: Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: Self.blockedUsersKey) ?? [])
    }

    func isBlocked(_ userId: String) -> Bool {
        blockedUserIds.contains(userId)
    }

    /// 차단 — 끊음(거절) 링크를 남겨 서로 친구가 아니게 하고, 그 사람의 글을 숨긴다.
    func blockUser(id userId: String, code: String, name: String) async throws {
        isLoading = true
        defer { isLoading = false }

        try await saveMyLink(otherId: userId, otherCode: code, otherNickname: name, state: .rejected)
        var blocked = blockedUserIds
        blocked.insert(userId)
        UserDefaults.standard.set(Array(blocked), forKey: Self.blockedUsersKey)
        objectWillChange.send()
        await refreshSocialGraph()
        Log.friends.info("차단: \(name)")
    }

    func unblock(_ userId: String) {
        var blocked = blockedUserIds
        guard blocked.remove(userId) != nil else { return }
        UserDefaults.standard.set(Array(blocked), forKey: Self.blockedUsersKey)
        objectWillChange.send()
    }

    /// 신고 — 개발자에게 바로 전달된다 (FeedbackHub). 무엇을 왜 신고했는지 함께 보낸다.
    func reportUser(id userId: String, name: String, reason: String, content: String? = nil) async throws {
        var lines = [
            "[사용자 신고]",
            "사유: \(reason)",
            "신고 대상: \(name) (\(userId))",
            "신고한 사람: \(myUserId)",
        ]
        if let content, !content.isEmpty { lines.append("내용: \(content)") }
        try await LeeoFeedbackService(spec: RoutineCameraSpec.self)
            .submit(type: LeeoFeedbackType.other.rawValue, message: lines.joined(separator: "\n"), deviceInfo: "")
    }

    /// 받은 요청 수락 → 내 쪽 링크 생성으로 양방향 성립
    func acceptFriendRequest(_ request: FriendRequest) async throws {
        isLoading = true
        defer { isLoading = false }

        try await saveMyLink(otherId: request.id, otherCode: request.code,
                             otherNickname: request.name, state: .accepted)
        await refreshSocialGraph()
        Log.friends.info("친구 요청 수락: \(request.name)")
    }

    /// 받은 요청 거절 (거절 링크를 남겨 같은 요청이 다시 뜨지 않게 한다)
    func rejectFriendRequest(_ request: FriendRequest) async throws {
        isLoading = true
        defer { isLoading = false }

        try await saveMyLink(otherId: request.id, otherCode: request.code,
                             otherNickname: request.name, state: .rejected)
        await refreshSocialGraph()
        Log.friends.info("친구 요청 거절: \(request.name)")
    }

    /// 내가 보낸 요청 취소 / 거절당한 요청 정리
    func cancelFriendRequest(_ pending: PendingFriend) async throws {
        isLoading = true
        defer { isLoading = false }

        try await deleteMyLink(otherId: pending.id)
        await refreshSocialGraph()
        Log.friends.info("보낸 요청 취소: \(pending.name)")
    }

    /// 내 쪽 링크 저장 (내가 만든 레코드이므로 덮어쓰기 가능 — 거절 후 재요청도 같은 레코드를 갱신)
    func saveMyLink(otherId: String, otherCode: String, otherNickname: String,
                            state: FriendLinkState, isLegacy: Bool = false) async throws {
        guard !myUserId.isEmpty else {
            throw NSError(domain: "FriendManager", code: -5,
                          userInfo: [NSLocalizedDescriptionKey: String(localized: "iCloud 계정을 확인할 수 없습니다.", comment: "Error: iCloud account unavailable")])
        }

        let recordID = CKRecord.ID(recordName: Self.friendLinkName(owner: myUserId, other: otherId))
        let record = CKRecord(recordType: Self.friendLinkRecordType, recordID: recordID)
        record["ownerId"] = myUserId
        record["otherId"] = otherId
        record["ownerCode"] = myUserCode
        record["otherCode"] = otherCode
        record["ownerNickname"] = SettingsManager.shared.nickname
        record["otherNickname"] = otherNickname
        record["state"] = state.rawValue
        record["isLegacy"] = isLegacy ? 1 : 0
        record["createdAtTS"] = Date().timeIntervalSince1970

        let (saveResults, _) = try await database.modifyRecords(
            saving: [record], deleting: [], savePolicy: .allKeys, atomically: false
        )
        for (_, result) in saveResults {
            _ = try result.get()
        }
    }

    func deleteMyLink(otherId: String) async throws {
        guard !myUserId.isEmpty else { return }
        let recordID = CKRecord.ID(recordName: Self.friendLinkName(owner: myUserId, other: otherId))
        _ = try? await database.deleteRecord(withID: recordID)
    }

    /// 양방향 링크를 모두 읽어 친구·받은 요청·보낸 요청을 갱신.
    /// 조회에 실패하면 기존 목록(구버전 friendsJSON 포함)을 그대로 유지한다.
    func refreshSocialGraph() async {
        guard !myUserId.isEmpty else { return }

        isLoadingSocial = true
        defer { isLoadingSocial = false }

        do {
            // 보낸 쪽·받은 쪽 조회는 서로 기다릴 필요가 없어 동시에 보낸다
            let userId = myUserId
            async let outgoingLinks = queryLinks(field: "ownerId", value: userId)
            async let incomingLinks = queryLinks(field: "otherId", value: userId)
            let (outgoing, incoming) = try await (outgoingLinks, incomingLinks)
            // 기다리는 사이 계정이 바뀌었으면(캐시로 띄운 계정 ≠ 실제 계정) 이전 계정 결과는 버린다
            guard userId == myUserId else { return }

            var mine: [String: FriendLinkRecord] = [:]
            for link in outgoing { mine[link.otherId] = link }
            var theirs: [String: FriendLinkRecord] = [:]
            for link in incoming { theirs[link.ownerId] = link }

            var accepted: [Friend] = []
            var pending: [PendingFriend] = []

            for (otherId, link) in mine where link.state != .rejected {
                let reverse = theirs[otherId]
                let reverseAlive = reverse != nil && reverse?.state != .rejected
                // 구버전에서 이관된 관계는 상대가 아직 업데이트하지 않았을 수 있으므로 그대로 인정
                let isMutual = reverseAlive || link.isLegacy
                let displayName = reverse?.ownerNickname.isEmpty == false
                    ? reverse!.ownerNickname
                    : (link.otherNickname.isEmpty ? String(localized: "friend.fallbackName", defaultValue: "친구", comment: "Fallback name for a friend without a nickname") : link.otherNickname)

                if isMutual {
                    accepted.append(Friend(id: otherId, code: link.otherCode,
                                           name: displayName, addedDate: link.createdAt))
                } else {
                    pending.append(PendingFriend(id: otherId, code: link.otherCode,
                                                 name: displayName, sentAt: link.createdAt,
                                                 isRejected: reverse?.state == .rejected))
                }
            }

            var requests: [FriendRequest] = []
            for (ownerId, link) in theirs where link.state != .rejected {
                guard mine[ownerId] == nil else { continue } // 내가 이미 응답한 요청
                requests.append(FriendRequest(id: ownerId,
                                              code: link.ownerCode,
                                              name: link.ownerNickname.isEmpty ? String(localized: "friend.fallbackName", defaultValue: "친구", comment: "Fallback name for a friend without a nickname") : link.ownerNickname,
                                              createdAt: link.createdAt))
            }

            friends = accepted.sorted { $0.addedDate > $1.addedDate }
            pendingFriends = pending.sorted { $0.sentAt > $1.sentAt }
            incomingRequests = requests.sorted { $0.createdAt > $1.createdAt }

            socialError = nil
            Log.friends.info("친구 \(self.friends.count)명 / 받은 요청 \(self.incomingRequests.count)건 / 보낸 요청 \(self.pendingFriends.count)건")
            // 친구가 늘거나 줄면 친구 기록 알림 구독도 따라간다
            syncFriendMealSubscriptions()
        } catch {
            socialError = Self.readableMessage(for: error)
            Log.friends.error("친구 관계 조회 실패(기존 목록 유지): \(error.localizedDescription)")
        }
    }

    private func queryLinks(field: String, value: String) async throws -> [FriendLinkRecord] {
        let query = CKQuery(recordType: Self.friendLinkRecordType,
                            predicate: NSPredicate(format: "\(field) == %@", value))
        return try await fetchAll(query: query).compactMap { Self.parseLink($0) }
    }

    private static func parseLink(_ record: CKRecord) -> FriendLinkRecord? {
        guard let ownerId = record["ownerId"] as? String,
              let otherId = record["otherId"] as? String else { return nil }

        let stateRaw = record["state"] as? String ?? FriendLinkState.requested.rawValue
        return FriendLinkRecord(
            ownerId: ownerId,
            otherId: otherId,
            ownerCode: record["ownerCode"] as? String ?? "",
            otherCode: record["otherCode"] as? String ?? "",
            ownerNickname: record["ownerNickname"] as? String ?? "",
            otherNickname: record["otherNickname"] as? String ?? "",
            state: FriendLinkState(rawValue: stateRaw) ?? .requested,
            isLegacy: (record["isLegacy"] as? NSNumber)?.intValue == 1,
            createdAt: Date(timeIntervalSince1970: record["createdAtTS"] as? TimeInterval ?? 0)
        )
    }

    /// 구버전 friendsJSON 친구를 FriendLink로 이관 (계정당 1회).
    /// 이미 서로 추가한 사이라면 양쪽이 업데이트하는 순간 자연스럽게 상호 링크가 된다.
    func migrateLegacyFriendsIfNeeded() async {
        guard !myUserId.isEmpty else { return }

        let key = "friendLinkMigrated_\(myUserId)"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        guard !friends.isEmpty else {
            UserDefaults.standard.set(true, forKey: key)
            return
        }

        for friend in friends {
            do {
                try await saveMyLink(otherId: friend.id, otherCode: friend.code,
                                     otherNickname: friend.name, state: .accepted, isLegacy: true)
            } catch {
                // 다음 실행에서 재시도 (플래그를 세우지 않음)
                Log.friends.error("친구 이관 실패(\(friend.code)): \(error.localizedDescription)")
                return
            }
        }

        UserDefaults.standard.set(true, forKey: key)
        Log.friends.info("기존 친구 \(self.friends.count)명 → FriendLink 이관 완료")
    }

    /// 나에게 온 친구 요청·수락 푸시 구독
    func ensureFriendLinkSubscription() {
        guard !myUserId.isEmpty else { return }
        if UserDefaults.standard.string(forKey: Self.friendLinkSubscriptionKey) == myUserId { return }

        let userId = myUserId
        _Concurrency.Task {
            do {
                let subscription = CKQuerySubscription(
                    recordType: Self.friendLinkRecordType,
                    predicate: NSPredicate(format: "otherId == %@", userId),
                    subscriptionID: "friendlink-sub-\(userId)",
                    options: [.firesOnRecordCreation]
                )

                let info = CKSubscription.NotificationInfo()
                info.title = String(localized: "친구 소식이 있어요 👋", comment: "Push title: friend request or acceptance")
                info.alertBody = String(localized: "친구 요청이 오거나 보낸 요청이 수락됐어요. 친구 화면에서 확인해 보세요!", comment: "Push body: friend request or acceptance")
                info.soundName = "default"
                subscription.notificationInfo = info

                _ = try await database.save(subscription)
                UserDefaults.standard.set(userId, forKey: Self.friendLinkSubscriptionKey)
                Log.friends.info("친구 요청 푸시 구독 등록 완료")
            } catch {
                // 거절됐다고 "이미 있음" 으로 단정하지 않는다 — 서버에 정말 있는지 확인한 뒤에만 도장을 찍는다.
                // (스키마 인덱스가 없을 때도 같은 오류가 와서, 예전엔 친구 요청 알림이 영영 안 왔다)
                if (try? await database.subscription(for: "friendlink-sub-\(userId)")) != nil {
                    UserDefaults.standard.set(userId, forKey: Self.friendLinkSubscriptionKey)
                    Log.friends.info("친구 요청 구독이 이미 서버에 있음")
                } else {
                    Log.friends.error("친구 요청 구독 등록 실패 (다음 실행에 다시 시도): \(error.localizedDescription)")
                }
            }
        }
    }

    // MARK: - 친구 기록 알림

    nonisolated static let friendMealSubscriptionPrefix = "friendmeal-sub-"
    nonisolated static let notifyFriendMealsKey = "notifyFriendMeals"

    /// 친구가 기록을 올리면 오는 푸시 구독을 지금 친구 목록·설정에 맞춘다.
    ///
    /// 친구마다 구독 하나(`ownerId == 친구`)를 둔다 — 알림 제목에 친구 이름을 넣을 수 있고,
    /// 이미 Queryable 인 `Meal.ownerId` 만 써서 운영 스키마를 건드리지 않는다.
    /// 로컬 도장 대신 서버의 구독 목록을 직접 읽어 맞추므로, 한 번 실패해도 다음 호출에 되살아난다.
    func syncFriendMealSubscriptions() {
        let previous = friendMealSyncTask
        friendMealSyncTask = _Concurrency.Task {
            await previous?.value
            await performFriendMealSubscriptionSync()
        }
    }

    private func performFriendMealSubscriptionSync() async {
        guard !myUserId.isEmpty else { return }

        let enabled = notifyFriendMeals
        let targets = enabled ? friends : []
        let prefix = "\(Self.friendMealSubscriptionPrefix)\(myUserId)-"
        if enabled { friendMealPushState = .registering }

        do {
            var existingTitles: [CKSubscription.ID: String] = [:]
            for subscription in try await database.allSubscriptions() where subscription.subscriptionID.hasPrefix(prefix) {
                existingTitles[subscription.subscriptionID] = subscription.notificationInfo?.title ?? ""
            }

            var toSave: [CKSubscription] = []
            var wantedIDs = Set<CKSubscription.ID>()
            for friend in targets {
                let subscription = Self.friendMealSubscription(id: prefix + friend.id, friend: friend)
                wantedIDs.insert(subscription.subscriptionID)
                // 이미 같은 제목(=같은 이름)으로 걸려 있으면 그대로 둔다
                if existingTitles[subscription.subscriptionID] != subscription.notificationInfo?.title {
                    toSave.append(subscription)
                }
            }

            // 친구에서 빠진 사람 + 이름이 바뀌어 다시 만들 구독은 먼저 지운다
            let savingIDs = Set(toSave.map(\.subscriptionID))
            let toDelete = existingTitles.keys.filter { !wantedIDs.contains($0) || savingIDs.contains($0) }

            if !toDelete.isEmpty {
                let (_, deleteResults) = try await database.modifySubscriptions(saving: [], deleting: Array(toDelete))
                for (_, result) in deleteResults {
                    if case .failure(let error) = result { throw error }
                }
            }
            if !toSave.isEmpty {
                let (saveResults, _) = try await database.modifySubscriptions(saving: toSave, deleting: [])
                for (_, result) in saveResults {
                    if case .failure(let error) = result { throw error }
                }
            }

            friendMealPushState = enabled ? .ready : .unknown
            Log.friends.info("친구 기록 알림 구독 맞춤: 등록 \(toSave.count) / 삭제 \(toDelete.count) / 대상 \(targets.count)명")
        } catch {
            friendMealPushState = enabled ? .failed(Self.readableMessage(for: error)) : .unknown
            Log.friends.error("친구 기록 알림 구독 실패: \(error.localizedDescription)")
        }
    }

    private static func friendMealSubscription(id: CKSubscription.ID, friend: Friend) -> CKQuerySubscription {
        let subscription = CKQuerySubscription(
            recordType: mealRecordType,
            predicate: NSPredicate(format: "ownerId == %@", friend.id),
            subscriptionID: id,
            options: [.firesOnRecordCreation]
        )

        let info = CKSubscription.NotificationInfo()
        info.title = String(localized: "\(friend.name)님이 새 기록을 올렸어요 📸", comment: "Push title: friend posted a new meal; argument is the friend's name")
        info.alertBody = String(localized: "친구 화면에서 사진을 보고 응원해 보세요", comment: "Push body: friend posted a new meal")
        info.soundName = "default"
        // 예전 기록을 한꺼번에 올려도 알림이 줄줄이 쌓이지 않게, 같은 친구의 알림은 하나로 합친다
        info.collapseIDKey = "ownerId"
        subscription.notificationInfo = info
        return subscription
    }

    // MARK: - 그룹

    /// 내가 멤버로 등록된 그룹 목록
    func loadMyGroups() async {
        guard !myUserId.isEmpty else { return }

        isLoadingGroups = true
        defer { isLoadingGroups = false }
        let userId = myUserId

        do {
            let memberRecords = try await fetchAll(
                query: CKQuery(recordType: Self.groupMemberRecordType,
                               predicate: NSPredicate(format: "userId == %@", myUserId))
            )
            guard userId == myUserId else { return }  // 기다리는 사이 계정이 바뀌었다
            let groupIds = memberRecords.compactMap { $0["groupId"] as? String }
            guard !groupIds.isEmpty else {
                groups = []
                groupsError = nil
                receiveGroupPro()
                return
            }

            let results = try await database.records(for: groupIds.map { CKRecord.ID(recordName: $0) })
            let found = results.values.compactMap { (try? $0.get()).flatMap(Self.parseGroup) }
            let owners = found.isEmpty ? [:] : try await database.records(for: found.map {
                CKRecord.ID(recordName: Self.groupMemberName(groupId: $0.id, userId: $0.ownerId))
            })

            var loaded: [FriendGroup] = []
            for groupId in groupIds {
                switch results[CKRecord.ID(recordName: groupId)] {
                case .success(let record):
                    if var group = Self.parseGroup(record) {
                        let owner = owners[CKRecord.ID(recordName: Self.groupMemberName(groupId: groupId, userId: group.ownerId))]
                        group.ownerProUntil = (try? owner?.get()).flatMap(Self.proUntil)
                        loaded.append(group)
                    }
                default:
                    // 방장이 없앤 그룹 — 남아 있는 내 멤버 레코드를 정리
                    _ = try? await database.deleteRecord(
                        withID: CKRecord.ID(recordName: Self.groupMemberName(groupId: groupId, userId: myUserId))
                    )
                }
            }

            guard userId == myUserId else { return }  // 기다리는 사이 계정이 바뀌었다
            groups = loaded.sorted { $0.createdAt > $1.createdAt }
            groupsError = nil
            Log.friends.info("내 그룹 \(self.groups.count)개")
            receiveGroupPro()
            await shareMyPro(memberRecords)
        } catch {
            groupsError = Self.readableMessage(for: error)
            Log.friends.error("그룹 조회 실패: \(error.localizedDescription)")
        }
    }

    /// 방장이 프로인 그룹에 있으면 나도 프로
    private func receiveGroupPro() {
        SubscriptionManager.shared.receiveGroupPro(
            until: GroupPro.received(from: groups.map { ($0.ownerId, $0.ownerProUntil) }, me: myUserId, now: Date()))
    }

    /// 내가 직접 가진 프로를 내 멤버 기록에 적는다. 방장 것은 그룹 사람들에게 프로를 열고(`GroupPro.received`),
    /// 누구 것이든 그룹 인원 한도를 셀 때 쓴다(`GroupPro.capacity`). 기록은 본인만 고칠 수 있어 남이 켤 수 없다.
    private func shareMyPro(_ memberships: [CKRecord]) async {
        await SubscriptionManager.shared.refresh()
        let ownsPro = SubscriptionManager.shared.isTopTier
        let renewed = memberships.filter { record in
            guard let until = GroupPro.renewal(ownsPro: ownsPro, current: Self.proUntil(record), now: Date()) else { return false }
            record["proUntilTS"] = until.timeIntervalSince1970
            return true
        }
        guard !renewed.isEmpty else { return }
        do {
            let (results, _) = try await database.modifyRecords(
                saving: renewed, deleting: [], savePolicy: .changedKeys, atomically: false)
            for (_, result) in results { _ = try result.get() }
        } catch {
            // 다음에 그룹을 읽을 때 다시 적는다
            Log.friends.error("멤버 기록에 프로 적기 실패: \(error.localizedDescription)")
        }
    }

    private static func proUntil(_ record: CKRecord) -> Date? {
        (record["proUntilTS"] as? TimeInterval).map(Date.init(timeIntervalSince1970:))
    }

    /// 자리가 없으면 왜 없는지 말하며 막는다. 이미 들어와 있는 사람은 건드리지 않는다.
    private func checkRoom(in group: FriendGroup) async throws {
        let others = try await fetchAll(query: CKQuery(recordType: Self.groupMemberRecordType,
                                                       predicate: NSPredicate(format: "groupId == %@", group.id)))
            .filter { $0["userId"] as? String != myUserId }
        let pros = others.filter { GroupPro.isLive(Self.proUntil($0), now: Date()) }.count
            + (SubscriptionManager.shared.isTopTier ? 1 : 0)
        guard others.count >= GroupPro.capacity(proCount: pros) else { return }
        let message = others.count >= GroupPro.largeCapacity
            ? String(localized: "그룹이 가득 찼어요. 한 그룹에는 10명까지 들어올 수 있어요.")
            : String(localized: "그룹이 가득 찼어요. 6명까지 들어올 수 있고, 프로를 쓰는 사람이 2명이면 10명까지 늘어나요.")
        throw NSError(domain: "FriendManager", code: -10, userInfo: [NSLocalizedDescriptionKey: message])
    }

    /// 그룹 만들기 (만든 사람이 방장, 초대 코드 자동 발급)
    @discardableResult
    func createGroup(name: String, visibility: GroupVisibility = .full) async throws -> FriendGroup {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw NSError(domain: "FriendManager", code: -1,
                          userInfo: [NSLocalizedDescriptionKey: String(localized: "그룹 이름을 입력해주세요.", comment: "Error: group name empty")])
        }
        guard !myUserId.isEmpty else {
            throw NSError(domain: "FriendManager", code: -5,
                          userInfo: [NSLocalizedDescriptionKey: String(localized: "iCloud 계정을 확인할 수 없습니다.", comment: "Error: iCloud account unavailable")])
        }

        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let inviteCode = try await makeUniqueInviteCode()
            let groupId = "group_\(UUID().uuidString)"
            let now = Date()

            func makeRecord(includeVisibility: Bool) -> CKRecord {
                let record = CKRecord(recordType: Self.groupRecordType,
                                      recordID: CKRecord.ID(recordName: groupId))
                record["name"] = trimmed
                record["ownerId"] = myUserId
                record["inviteCode"] = inviteCode
                record["createdAtTS"] = now.timeIntervalSince1970
                if includeVisibility { record["visibility"] = visibility.rawValue }
                return record
            }

            var savedVisibility = visibility
            do {
                _ = try await database.save(makeRecord(includeVisibility: true))
            } catch where Self.isUnknownField(error, named: "visibility") {
                // 운영 스키마에 visibility 필드가 아직 배포되지 않은 경우.
                // 값이 없는 그룹은 전체 공개로 읽히므로, 사용자가 "기록 여부만"을 골랐다면
                // 조용히 더 많이 공개해버리는 대신 만들지 않고 알린다.
                guard visibility == .full else {
                    throw NSError(domain: "FriendManager", code: -8, userInfo: [
                        NSLocalizedDescriptionKey: String(localized: "지금은 '기록 여부만' 그룹을 만들 수 없어요. iCloud 설정이 업데이트될 때까지 '먹은 것까지'로 만들어주세요.", comment: "Error: record-only group not available yet")
                    ])
                }
                _ = try await database.save(makeRecord(includeVisibility: false))
                savedVisibility = .full
                Log.friends.warning("visibility 필드가 운영 스키마에 없어 전체 공개로 저장")
            }

            try await saveMyMembership(groupId: groupId)
            await loadMyGroups()

            Log.friends.info("그룹 생성: \(trimmed) (\(inviteCode), \(savedVisibility.rawValue))")
            return FriendGroup(id: groupId, name: trimmed, ownerId: myUserId,
                               inviteCode: inviteCode, createdAt: now,
                               visibility: savedVisibility, memberCount: 1)
        } catch {
            let message = Self.readableMessage(for: error)
            errorMessage = message
            throw NSError(domain: "FriendManager", code: -9,
                          userInfo: [NSLocalizedDescriptionKey: message])
        }
    }

    /// 초대 코드로 그룹 참여 (내 멤버 레코드만 만드는 셀프 등록)
    @discardableResult
    func joinGroup(inviteCode rawCode: String) async throws -> FriendGroup {
        let code = rawCode.uppercased()

        guard code.count == 6 else {
            throw NSError(domain: "FriendManager", code: -1,
                          userInfo: [NSLocalizedDescriptionKey: String(localized: "6자리 그룹 코드를 입력해주세요.", comment: "Error: group code must be 6 characters")])
        }
        guard !myUserId.isEmpty else {
            throw NSError(domain: "FriendManager", code: -5,
                          userInfo: [NSLocalizedDescriptionKey: String(localized: "iCloud 계정을 확인할 수 없습니다.", comment: "Error: iCloud account unavailable")])
        }

        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            guard let record = try await findGroupRecord(byInviteCode: code),
                  let group = Self.parseGroup(record) else {
                throw NSError(domain: "FriendManager", code: -3,
                              userInfo: [NSLocalizedDescriptionKey: String(localized: "존재하지 않는 그룹 코드입니다. 코드가 맞는지, 서로 같은 경로(TestFlight/앱스토어)로 설치한 앱인지 확인해주세요.", comment: "Error: group code not found")])
            }
            guard !groups.contains(where: { $0.id == group.id }) else {
                throw NSError(domain: "FriendManager", code: -4,
                              userInfo: [NSLocalizedDescriptionKey: String(localized: "이미 참여 중인 그룹입니다.", comment: "Error: already in group")])
            }

            try await checkRoom(in: group)
            try await saveMyMembership(groupId: group.id)
            await loadMyGroups()

            Log.friends.info("그룹 참여: \(group.name)")
            return group
        } catch {
            errorMessage = error.localizedDescription
            throw error
        }
    }

    /// 그룹 나가기. 방장이 나가면 그룹 자체를 없앤다
    /// (남의 멤버 레코드는 지울 수 없지만, 그룹이 사라지면 각자 화면에서 정리된다)
    func leaveGroup(_ group: FriendGroup) async throws {
        guard !myUserId.isEmpty else { return }

        isLoading = true
        defer { isLoading = false }

        _ = try? await database.deleteRecord(
            withID: CKRecord.ID(recordName: Self.groupMemberName(groupId: group.id, userId: myUserId))
        )

        if group.ownerId == myUserId {
            _ = try? await database.deleteRecord(withID: CKRecord.ID(recordName: group.id))
            Log.friends.info("방장이 나가 그룹 삭제: \(group.name)")
        }

        await loadMyGroups()
    }

    /// 그룹 공개 범위 변경. 공개 DB는 생성자만 수정할 수 있어 방장 외에는 서버에서도 막힌다.
    @discardableResult
    func updateGroupVisibility(_ group: FriendGroup, to visibility: GroupVisibility) async throws -> FriendGroup {
        guard group.ownerId == myUserId else {
            throw NSError(domain: "FriendManager", code: -7,
                          userInfo: [NSLocalizedDescriptionKey: String(localized: "그룹을 만든 사람만 공개 범위를 바꿀 수 있어요.", comment: "Error: only the group owner can change visibility")])
        }
        guard group.visibility != visibility else { return group }

        isLoading = true
        defer { isLoading = false }

        do {
            let record = try await database.record(for: CKRecord.ID(recordName: group.id))
            record["visibility"] = visibility.rawValue

            let (saveResults, _) = try await database.modifyRecords(
                saving: [record], deleting: [], savePolicy: .changedKeys, atomically: false
            )
            for (_, result) in saveResults {
                _ = try result.get()
            }

            await loadMyGroups()
            Log.friends.info("그룹 공개 범위 변경: \(group.name) → \(visibility.rawValue)")

            var updated = group
            updated.visibility = visibility
            return updated
        } catch where Self.isUnknownField(error, named: "visibility") {
            throw NSError(domain: "FriendManager", code: -8, userInfo: [
                NSLocalizedDescriptionKey: String(localized: "아직 공개 범위를 바꿀 수 없어요. iCloud 설정이 업데이트된 뒤 다시 시도해주세요.", comment: "Error: visibility change not available yet")
            ])
        } catch let error as CKError {
            throw Self.lookupError(from: error)
        }
    }

    /// 멤버별로 "그 날 어떤 끼니를 기록했는지"만 조회.
    /// `desiredKeys`에 사진 필드를 넣지 않아 이미지를 내려받지 않는다 (기록 여부만 공개하는 그룹용).
    func loadGroupMealStatus(userIds: [String], date: Date) async throws -> [String: Set<MealType>] {
        guard !userIds.isEmpty else { return [:] }

        let dateString = DayKey.string(from: date)
        var owners: [CKRecord.ID: (userId: String, mealType: MealType)] = [:]

        // 음식과 운동 둘 다 센다. 운동만 하는 멤버가 "미기록"으로 보이면 안 된다 —
        // 그룹 화면이 답해야 하는 건 "오늘 뭐라도 남겼나"이지 "밥을 먹었나"가 아니다.
        for userId in userIds {
            for album in AlbumType.allCases {
                for mealType in MealType.allCases {
                    let id = CKRecord.ID(recordName: Self.mealRecordName(
                        userId: userId, dateString: dateString, mealType: mealType, album: album))
                    owners[id] = (userId, mealType)
                }
            }
        }

        var result: [String: Set<MealType>] = [:]
        let ids = Array(owners.keys)

        for start in stride(from: 0, to: ids.count, by: 100) {
            let chunk = Array(ids[start..<min(start + 100, ids.count)])
            let fetched = try await database.records(for: chunk, desiredKeys: ["mealType"])
            for (id, outcome) in fetched {
                guard case .success = outcome, let owner = owners[id] else { continue }
                result[owner.userId, default: []].insert(owner.mealType)
            }
        }

        Log.friends.debug("그룹 기록 여부 조회: \(dateString) — \(userIds.count)명 (사진 미포함)")
        return result
    }

    /// 그룹 멤버 목록 (가입 순)
    func loadGroupMembers(groupId: String) async throws -> [GroupMemberInfo] {
        let records = try await fetchAll(
            query: CKQuery(recordType: Self.groupMemberRecordType,
                           predicate: NSPredicate(format: "groupId == %@", groupId))
        )

        return records.compactMap { record -> GroupMemberInfo? in
            guard let userId = record["userId"] as? String else { return nil }
            return GroupMemberInfo(
                id: userId,
                nickname: (record["nickname"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "멤버", comment: "Fallback name for a group member without a nickname"),
                joinedAt: Date(timeIntervalSince1970: record["joinedAtTS"] as? TimeInterval ?? 0)
            )
        }.sorted { $0.joinedAt < $1.joinedAt }
    }

    /// 그룹 멤버 전원의 특정 날짜 식단을 한 번에 조회.
    /// (사람 × 끼니) 레코드 ID를 묶어서 요청하므로 쿼리 인덱스가 필요 없고, 사람 수만큼 왕복하지도 않는다.
    func loadGroupMeals(userIds: [String], date: Date) async throws -> [String: [MealType: MealRecord]] {
        let dateString = DayKey.string(from: date)
        // 음식·운동을 섞은 결과라 친구 화면(음식만)과 캐시 키를 나눈다.
        // 같은 키를 쓰면 그룹을 본 뒤 친구의 음식 타임라인에 운동 기록이 섞여 보였다.
        let cacheDateKey = dateString + "_group"
        var out: [String: [MealType: MealRecord]] = [:]
        var missing: [String] = []

        // 1. 그룹 캐시 먼저
        for userId in userIds {
            let cacheKey = "\(userId)_\(cacheDateKey)" as NSString
            if let cached = memoryCache.object(forKey: cacheKey) {
                out[userId] = cached.meals
            } else if let disk = loadFromDiskCache(friendId: userId, dateString: cacheDateKey, date: date) {
                rememberMeals(disk, forKey: cacheKey)
                out[userId] = disk
            } else {
                missing.append(userId)
            }
        }
        guard !missing.isEmpty else { return out }

        // 2. 남은 사람들의 레코드 ID를 100개씩 묶어 조회 (음식·운동 모두)
        var recordIDs: [CKRecord.ID] = []
        for userId in missing {
            for album in AlbumType.allCases {
                for mealType in MealType.allCases {
                    recordIDs.append(CKRecord.ID(recordName: Self.mealRecordName(
                        userId: userId, dateString: dateString, mealType: mealType, album: album)))
                }
            }
        }

        let fetched = try await fetchRecordsInChunks(recordIDs)

        // 3. 사람별로 정리 + 캐시 저장
        //    한 끼니 자리에는 하나만 담을 수 있어 음식을 우선하고, 없으면 운동으로 채운다.
        //    (운동만 하는 멤버의 하루가 통째로 비어 보이지 않게)
        for userId in missing {
            var meals: [MealType: MealRecord] = [:]
            var isComplete = true
            for album in [AlbumType.diet, .exercise] {
                for mealType in MealType.allCases where meals[mealType] == nil {
                    let id = CKRecord.ID(recordName: Self.mealRecordName(
                        userId: userId, dateString: dateString, mealType: mealType, album: album))
                    if Self.failedToLoad(fetched[id]) { isComplete = false }
                    guard case .success(let record)? = fetched[id] else { continue }
                    meals[mealType] = Self.mealRecord(from: record, date: date, mealType: mealType)
                }
            }
            out[userId] = meals
            // 덜 받은 하루는 보여 주기만 하고 남기지 않는다
            if isComplete { cacheMeals(meals, friendId: userId, dateString: cacheDateKey) }
        }

        Log.friends.debug("그룹 식단 조회: \(dateString) — 캐시 \(userIds.count - missing.count)명 / 신규 \(missing.count)명")
        return out
    }

    /// 한 친구의 여러 날짜 식단을 한 번에 조회.
    /// 기록이 없는 날도 빈 값으로 돌려주므로, 화면에서 "없는 날"을 숨기면서도 같은 날을 다시 요청하지 않는다.
    /// 끼니 하나라도 받지 못한 날은 결과에서 빠진다 — 빈 값은 "없음", 빠진 날은 "모름" 이다.
    func loadFriendMealsBatch(friendId: String, dates: [Date],
                              album: AlbumType = .diet) async throws -> [Date: [MealType: MealRecord]] {
        var out: [Date: [MealType: MealRecord]] = [:]
        var missing: [Date] = []

        for date in dates {
            // 캐시 키에 앨범을 섞는다 — 음식 탭이 받아 둔 것을 운동 탭이 쓰면 안 된다
            let cacheDateKey = DayKey.string(from: date) + album.recordSuffix
            let cacheKey = "\(friendId)_\(cacheDateKey)" as NSString
            if let cached = memoryCache.object(forKey: cacheKey) {
                out[date] = cached.meals
            } else if let disk = loadFromDiskCache(friendId: friendId, dateString: cacheDateKey, date: date) {
                rememberMeals(disk, forKey: cacheKey)
                out[date] = disk
            } else {
                missing.append(date)
            }
        }
        guard !missing.isEmpty else { return out }

        var recordIDs: [CKRecord.ID] = []
        for date in missing {
            let dateString = DayKey.string(from: date)
            for mealType in MealType.allCases {
                recordIDs.append(CKRecord.ID(recordName: Self.mealRecordName(
                    userId: friendId, dateString: dateString, mealType: mealType, album: album)))
            }
        }

        let fetched = try await fetchRecordsInChunks(recordIDs)

        for date in missing {
            let dateString = DayKey.string(from: date)
            var meals: [MealType: MealRecord] = [:]
            var isComplete = true
            for mealType in MealType.allCases {
                let id = CKRecord.ID(recordName: Self.mealRecordName(
                    userId: friendId, dateString: dateString, mealType: mealType, album: album))
                if Self.failedToLoad(fetched[id]) { isComplete = false }
                guard case .success(let record)? = fetched[id] else { continue }
                meals[mealType] = Self.mealRecord(from: record, date: date, mealType: mealType)
            }
            guard isComplete else { continue }
            out[date] = meals
            cacheMeals(meals, friendId: friendId, dateString: dateString + album.recordSuffix)
        }

        Log.friends.debug("친구 식단 배치 조회: 캐시 \(dates.count - missing.count)일 / 신규 \(missing.count)일")
        return out
    }

    /// 받지 못한 기록인지. 서버에 원래 없는 것(unknownItem)은 "없음" 이라 실패가 아니다.
    private static func failedToLoad(_ result: Result<CKRecord, Error>?) -> Bool {
        guard case .failure(let error)? = result else { return false }
        return (error as? CKError)?.code != .unknownItem
    }

    /// 레코드 ID를 100개씩 끊어서 조회 (CloudKit 요청 크기 제한 대응)
    private func fetchRecordsInChunks(_ recordIDs: [CKRecord.ID]) async throws -> [CKRecord.ID: Result<CKRecord, Error>] {
        var fetched: [CKRecord.ID: Result<CKRecord, Error>] = [:]
        for start in stride(from: 0, to: recordIDs.count, by: 100) {
            let chunk = Array(recordIDs[start..<min(start + 100, recordIDs.count)])
            let results = try await database.records(for: chunk)
            fetched.merge(results) { current, _ in current }
        }
        return fetched
    }

    private func saveMyMembership(groupId: String) async throws {
        let recordID = CKRecord.ID(recordName: Self.groupMemberName(groupId: groupId, userId: myUserId))
        let record = CKRecord(recordType: Self.groupMemberRecordType, recordID: recordID)
        record["groupId"] = groupId
        record["userId"] = myUserId
        record["nickname"] = SettingsManager.shared.nickname
        record["joinedAtTS"] = Date().timeIntervalSince1970

        let (saveResults, _) = try await database.modifyRecords(
            saving: [record], deleting: [], savePolicy: .allKeys, atomically: false
        )
        for (_, result) in saveResults {
            _ = try result.get()
        }
    }

    private func findGroupRecord(byInviteCode code: String) async throws -> CKRecord? {
        let query = CKQuery(recordType: Self.groupRecordType,
                            predicate: NSPredicate(format: "inviteCode == %@", code))
        do {
            let (results, _) = try await database.records(matching: query, resultsLimit: 1)
            return try results.first?.1.get()
        } catch let error as CKError {
            throw Self.lookupError(from: error)
        }
    }

    /// 이미 쓰이는 초대 코드를 피해서 발급 (최대 3회 시도)
    private func makeUniqueInviteCode() async throws -> String {
        for _ in 0..<3 {
            let candidate = generateRandomCode()
            do {
                if try await findGroupRecord(byInviteCode: candidate) == nil { return candidate }
            } catch {
                // 첫 그룹이라 스키마가 아직 없는 경우 등 — 중복 검사 없이 진행
                return candidate
            }
        }
        return generateRandomCode()
    }

    private static func parseGroup(_ record: CKRecord) -> FriendGroup? {
        guard let name = record["name"] as? String,
              let ownerId = record["ownerId"] as? String,
              let inviteCode = record["inviteCode"] as? String else { return nil }

        return FriendGroup(
            id: record.recordID.recordName,
            name: name,
            ownerId: ownerId,
            inviteCode: inviteCode,
            createdAt: Date(timeIntervalSince1970: record["createdAtTS"] as? TimeInterval ?? 0),
            visibility: (record["visibility"] as? String).flatMap(GroupVisibility.init(rawValue:)) ?? .full
        )
    }

    // MARK: - 공용 헬퍼

    /// 커서를 따라 전체 결과를 모아 반환
    func fetchAll(query: CKQuery) async throws -> [CKRecord] {
        var out: [CKRecord] = []
        var cursor: CKQueryOperation.Cursor?

        repeat {
            let (results, nextCursor): ([(CKRecord.ID, Result<CKRecord, Error>)], CKQueryOperation.Cursor?)
            if let existing = cursor {
                (results, nextCursor) = try await database.records(continuingMatchFrom: existing)
            } else {
                (results, nextCursor) = try await database.records(matching: query)
            }
            out.append(contentsOf: results.compactMap { try? $0.1.get() })
            cursor = nextCursor
        } while cursor != nil

        return out
    }

    /// 운영(Production) 스키마에 아직 배포되지 않은 필드 때문에 저장이 막혔는지.
    /// CloudKit은 개발 환경에서만 필드를 자동으로 만들어 준다.
    static func isUnknownField(_ error: Error, named field: String) -> Bool {
        var messages = [error.localizedDescription]
        if let partials = (error as? CKError)?.partialErrorsByItemID {
            messages.append(contentsOf: partials.values.map { $0.localizedDescription })
        }
        return messages.contains { $0.contains("'\(field)'") && $0.contains("schema") }
    }


    /// 운영 스키마에 레코드 타입·필드가 아직 배포되지 않아 저장이 막힌 경우인지.
    /// (Development 환경에서만 스키마가 자동 생성된다)
    static func isProductionSchemaError(_ error: Error) -> Bool {
        var messages = [error.localizedDescription]
        if let partials = (error as? CKError)?.partialErrorsByItemID {
            messages.append(contentsOf: partials.values.map { $0.localizedDescription })
        }
        return messages.contains { $0.contains("production schema") }
    }

    /// 조회 실패를 사용자에게 보여줄 문구로 (CKError는 원인별 안내, 그 외는 원문)
    static func readableMessage(for error: Error) -> String {
        if isProductionSchemaError(error) {
            // 사용자가 할 수 있는 일이 없다 — 원문 대신 상황만 알리고 로그에 원인을 남긴다
            Log.friends.error("운영 스키마 미배포: \(error.localizedDescription)")
            return String(localized: "iCloud 저장소 준비가 아직 끝나지 않았어요. 잠시 후 다시 시도해주세요.", comment: "Error: iCloud schema not ready")
        }
        if let ckError = error as? CKError {
            return lookupError(from: ckError).localizedDescription
        }
        return error.localizedDescription
    }

    /// Meal 레코드 → MealRecord (친구 화면·그룹 화면 공용)
    static func mealRecord(from record: CKRecord, date: Date, mealType: MealType) -> MealRecord {
        let beforeData = (record["beforeImage"] as? CKAsset).flatMap { asset in
            asset.fileURL.flatMap { try? Data(contentsOf: $0) }
        }
        let afterData = (record["afterImage"] as? CKAsset).flatMap { asset in
            asset.fileURL.flatMap { try? Data(contentsOf: $0) }
        }

        // timestamp에는 상대가 실제로 기록한 시각이 들어있다.
        // (그 날 안의 시각일 때만 신뢰 — 예전 버전은 업로드 시각을 넣었다)
        var capturedAt: Date?
        if let ts = record["timestamp"] as? Double {
            let t = Date(timeIntervalSince1970: ts)
            if Calendar.current.isDate(t, inSameDayAs: date) { capturedAt = t }
        }

        return MealRecord(
            date: date,
            mealType: mealType,
            beforeImageData: beforeData,
            afterImageData: afterData,
            memo: record["memo"] as? String,
            recordedWithoutPhoto: false,
            hidePhotoCountBadge: false,
            capturedAt: capturedAt
        )
    }
}
