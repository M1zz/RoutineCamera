import Foundation

/// 방장이 프로면 그룹 사람들도 프로 (사용자 결정 2026-12-19).
///
/// 방장 앱이 자기 그룹 레코드에 "언제까지 프로"(`RCGroup.proUntilTS`)를 적고, 멤버 앱은 그 날짜만 읽는다.
/// 방장이 프로를 그만두면 날짜를 더 늘리지 않으므로 늦어도 `span` 안에 저절로 닫힌다 — 따로 거두는 일이 없다.
public enum GroupPro {
    /// 한 번 적으면 이만큼 열린다. 방장이 앱을 안 여는 동안에도 멤버 것이 바로 닫히지 않을 길이.
    public static let span: TimeInterval = 30 * 86_400
    /// 남은 날이 이보다 짧아지면 다시 적는다 (열 때마다 쓰지 않게).
    static let renewWhenLeft: TimeInterval = 23 * 86_400

    /// 방장이 자기 그룹에 새로 적을 날짜. 적을 필요가 없으면 nil.
    /// - Parameter ownsPro: 방장이 **직접 가진** 프로. 다른 그룹에서 받은 프로는 넘겨주지 않는다.
    public static func renewal(ownsPro: Bool, current: Date?, now: Date) -> Date? {
        guard ownsPro else { return nil }
        if let current, current.timeIntervalSince(now) > renewWhenLeft { return nil }
        return now.addingTimeInterval(span)
    }

    /// 남이 만든 그룹들에서 내가 받는 프로가 언제까지인지. 없으면 nil.
    /// 너무 먼 날짜(시계가 틀어진 기기)는 `span` 까지만 믿는다.
    public static func received(from groups: [(ownerID: String, proUntil: Date?)], me: String, now: Date) -> Date? {
        groups.filter { $0.ownerID != me }
            .compactMap(\.proUntil)
            .filter { $0 > now }
            .max()
            .map { min($0, now.addingTimeInterval(span)) }
    }
}
