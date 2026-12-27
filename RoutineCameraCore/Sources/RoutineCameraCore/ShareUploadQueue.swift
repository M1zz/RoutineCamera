//
//  ShareUploadQueue.swift
//  RoutineCameraCore
//
//  친구 공유로 올릴 날짜 목록. 날짜는 **올라간 것이 확인된 뒤에만** 목록에서 빠진다.
//  예전에는 올리기 전에 목록을 비워서, 올리는 도중 앱이 종료되면 그날이 친구에게 영영 가지 않았다.
//

import Foundation

public struct ShareUploadQueue: Equatable, Sendable {
    /// 다음 차례를 기다리는 날
    public private(set) var waiting: Set<String>
    /// 지금 올리는 중인 날 (아직 확인되지 않음)
    public private(set) var uploading: Set<String> = []

    /// 기기에 남겨 둘 목록 — 올리는 중인 날도 들어간다
    public var unsent: Set<String> { waiting.union(uploading) }

    public init(unsent: Set<String> = []) {
        waiting = unsent
    }

    public mutating func add(_ days: Set<String>) {
        waiting.formUnion(days)
    }

    /// 올리기를 시작한다. 이미 올리는 중이거나 올릴 날이 없으면 빈 목록 — 같은 날을 두 번 겹쳐 올리면
    /// 먼저 떠난 옛 내용이 나중에 도착해 새 내용을 덮을 수 있다.
    public mutating func begin() -> Set<String> {
        guard uploading.isEmpty else { return [] }
        uploading = waiting
        waiting = []
        return uploading
    }

    /// 올라간 것이 확인된 날. 올리는 사이 또 바뀐 날은 waiting 에 따로 남아 있다.
    public mutating func markSent(_ day: String) {
        uploading.remove(day)
    }

    /// 올리기를 끝낸다. 확인되지 않은 날은 다시 기다린다.
    /// - Returns: 올리는 사이 새로 바뀐 날이 있어 바로 한 번 더 올려야 하는지 (실패한 날만 남았으면 false)
    public mutating func finish() -> Bool {
        let hasNewChanges = !waiting.isEmpty
        waiting.formUnion(uploading)
        uploading = []
        return hasNewChanges
    }
}
