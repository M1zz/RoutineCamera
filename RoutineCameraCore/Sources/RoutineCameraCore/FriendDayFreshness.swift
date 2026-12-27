//
//  FriendDayFreshness.swift
//  RoutineCameraCore
//
//  받아 둔 친구의 하루를 다시 물어보지 않고 써도 되는지 정한다.
//  지난 날이라도 사진은 늦게 도착할 수 있다. 그날이 지나고 충분히 뒤에 받은 것만 굳은 것으로 본다.
//

import Foundation

public enum FriendDayFreshness {
    /// 기록이 있는 날은 사흘 넘게 지나서 받았으면 굳은 것으로 본다
    static let settledAfterDays = 3
    /// 빈 날은 늦게 채워질 수 있어 한 달 넘게 지나서 받은 것만 굳은 것으로 본다
    static let emptySettledAfterDays = 30

    /// - Parameters:
    ///   - cachedAt: 받아 온 때
    ///   - recordDate: 친구가 먹은 날
    ///   - isEmpty: 받아 왔을 때 기록이 하나도 없었는지
    public static func isFresh(cachedAt: Date, recordDate: Date, isEmpty: Bool,
                               now: Date = Date(), calendar: Calendar = .current) -> Bool {
        func daysAfterRecord(_ date: Date) -> Int {
            calendar.dateComponents([.day], from: calendar.startOfDay(for: recordDate),
                                    to: calendar.startOfDay(for: date)).day ?? 0
        }
        if daysAfterRecord(cachedAt) > (isEmpty ? emptySettledAfterDays : settledAfterDays) { return true }

        let age = now.timeIntervalSince(cachedAt)
        switch daysAfterRecord(now) {
        case ..<1:  return age < 15 * 60           // 오늘 — 15분
        case 1...3: return age < 6 * 60 * 60       // 최근 사흘 — 6시간
        default:    return age < 24 * 60 * 60      // 그 이전 — 하루에 한 번
        }
    }
}
