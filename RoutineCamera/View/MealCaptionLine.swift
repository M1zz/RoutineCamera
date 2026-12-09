//
//  MealCaptionLine.swift
//  RoutineCamera
//
//  끼니 옆 한 줄: 가장 최근 받은 응원, 없으면 내 메모 (피드백 2026-12-09 "응원글이나 메모가 메뉴 사진과 같이 보였으면").
//  홈 피드 · 맥 하루 줄이 쓴다. 격자 칸(MealPhotoView)은 사진 위에 같은 규칙으로 얹는다.
//  설정 ▸ "사진에 메모와 응원 보기" 로 끈다.
//

import SwiftUI
import RoutineCameraCore

struct MealCaptionLine: View {
    let record: MealRecord
    @ObservedObject private var settings = SettingsManager.shared
    @State private var cheer: String?

    private var album: AlbumType { settings.albumType }
    private var memo: String? {
        let text = record.memo?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? nil : text.replacingOccurrences(of: "\n", with: " ")
    }

    var body: some View {
        Group {
            if settings.showMemoIcon, let line = cheer.map({ ("bubble.left.fill", $0) }) ?? memo.map({ ("note.text", $0) }) {
                Label {
                    Text(verbatim: line.1).lineLimit(1)
                } icon: {
                    Image(systemName: line.0).scaledFont(size: 10)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .task(id: record.id) {
            guard settings.showMemoIcon else { return }
            cheer = await MealCheerCache.shared.latest(date: record.date, mealType: record.mealType, album: album)
        }
    }
}

/// 끼니마다 가장 최근 받은 응원. 피드를 스크롤할 때마다 iCloud 에 다시 묻지 않게 앱이 켜져 있는 동안 기억한다.
final class MealCheerCache {
    static let shared = MealCheerCache()
    private var lines: [String: String?] = [:]

    func latest(date: Date, mealType: MealType, album: AlbumType) async -> String? {
        let key = "\(DayKey.string(from: date))|\(FriendManager.feedbackMealKey(mealType, album: album))"
        if let known = lines[key] { return known }
        let feedbacks = (try? await FriendManager.shared.getMyFeedbacks(date: date, mealType: mealType, album: album)) ?? []
        // 최신순으로 온다 — 맨 앞이 가장 최근 응원
        let line = feedbacks.first.map { "\($0.authorNickname): \($0.content)" }
        lines[key] = line
        return line
    }

    /// 앱을 다시 열 때 — 그사이 온 응원을 읽게
    func reset() { lines = [:] }

    /// 새 응원이 왔을 때 (알림 · 상세 화면을 닫을 때) 그 끼니를 다시 읽게 한다
    func store(_ line: String?, date: Date, mealType: MealType, album: AlbumType) {
        lines["\(DayKey.string(from: date))|\(FriendManager.feedbackMealKey(mealType, album: album))"] = line
    }
}
