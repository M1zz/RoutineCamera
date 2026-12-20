//
//  ClipInvite.swift
//  RoutineCamera · SekkiClip
//
//  초대 링크 하나로 앱 없이 첫 끼를 찍고, 앱을 받으면 그 사진과 초대 코드가 그대로 들어온다.
//  링크는 Apple 이 앱 클립마다 주는 기본 주소다. 앱이 깔려 있으면 앱이, 없으면 앱 클립이 열린다.
//

import Foundation

struct ClipInvite: Codable, Equatable, Identifiable {
    /// 주소에 쓰는 이름이라 바꾸지 않는다.
    enum Kind: String, Codable { case group = "g", friend = "f" }

    let kind: Kind
    let code: String
    var id: String { kind.rawValue + code }

    init(kind: Kind, code: String) {
        self.kind = kind
        self.code = code
    }

    init?(url: URL?) {
        guard let url, let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        for item in items {
            guard let kind = Kind(rawValue: item.name), let code = item.value?.uppercased(),
                  code.count == 6, code.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { continue }
            self.init(kind: kind, code: code)
            return
        }
        return nil
    }

    var url: URL {
        URL(string: "https://appclip.apple.com/id?p=com.ysoup.RoutineCamera.Clip&\(kind.rawValue)=\(code)")!
    }
}

/// 앱 클립이 담아 두고 앱이 한 번 꺼내 가는 것.
struct ClipHandoff {
    private static let inviteKey = "clipInvite"
    private static let shotAtKey = "clipShotAt"
    private let defaults: UserDefaults
    private let photoURL: URL?

    init(defaults: UserDefaults? = UserDefaults(suiteName: "group.com.ysoup.RoutineCamera"),
         folder: URL? = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.ysoup.RoutineCamera")) {
        self.defaults = defaults ?? .standard
        photoURL = folder?.appendingPathComponent("clip-first-meal.jpg")
    }

    func keep(_ invite: ClipInvite) {
        defaults.set(try? JSONEncoder().encode(invite), forKey: Self.inviteKey)
    }

    @discardableResult func keep(photo: Data, at date: Date = .now) -> Bool {
        guard let photoURL, (try? photo.write(to: photoURL, options: .atomic)) != nil else { return false }
        defaults.set(date, forKey: Self.shotAtKey)
        return true
    }

    func takeInvite() -> ClipInvite? {
        defer { defaults.removeObject(forKey: Self.inviteKey) }
        return defaults.data(forKey: Self.inviteKey).flatMap { try? JSONDecoder().decode(ClipInvite.self, from: $0) }
    }

    func takePhoto() -> (data: Data, date: Date)? {
        guard let date = defaults.object(forKey: Self.shotAtKey) as? Date else { return nil }
        defaults.removeObject(forKey: Self.shotAtKey)
        guard let photoURL, let data = try? Data(contentsOf: photoURL) else { return nil }
        try? FileManager.default.removeItem(at: photoURL)
        return (data, date)
    }
}
