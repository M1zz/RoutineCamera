//
//  MacSupport.swift
//  RoutineCamera
//
//  Mac(Catalyst) 판의 뼈대 — 사이드바 · 메뉴 막대 명령.
//  아이폰 화면을 창에 늘려 놓지 않는다: 화면 이동은 사이드바, 기록은 도구 막대 + 와 ⌘N, 설정은 ⌘, 다.
//

import SwiftUI
import Observation

enum Platform {
    #if targetEnvironment(macCatalyst)
    static let isMac = true
    #else
    static let isMac = false
    #endif
}

/// Mac 사이드바에 서는 화면
enum MacSection: String, CaseIterable, Identifiable {
    case stats, meals, photos, calendar, friends

    var id: MacSection { self }

    var title: LocalizedStringKey {
        switch self {
        case .meals: "식단"
        case .photos: "사진"
        case .calendar: "달력"
        case .stats: "통계"
        case .friends: "친구"
        }
    }

    var symbol: String {
        switch self {
        case .meals: "fork.knife"
        case .photos: "square.grid.2x2"
        case .calendar: "calendar"
        case .stats: "chart.bar"
        case .friends: "person.2"
        }
    }
}

/// 메뉴 막대 · 단축키가 화면에 말을 거는 곳 (Mac).
@Observable
final class MacCommandCenter {
    static let shared = MacCommandCenter()
    var section: MacSection = .stats   // Mac 은 지난 기록을 돌아보는 곳이라 통계가 첫 화면이다
    /// ⌘N — 기록 화면이 받아서 연다
    var wantsNewRecord = false
    /// ⌘, — 설정 시트
    var showingSettings = false
}

/// 메뉴 막대: 파일 ▸ 새 기록, 앱 ▸ 설정…, 보기 ▸ 화면들
struct MacCommands: Commands {
    private let center = MacCommandCenter.shared

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("새 기록") {
                if center.section != .meals && center.section != .photos { center.section = .meals }
                center.wantsNewRecord = true
            }
            .keyboardShortcut("n")
        }
        CommandGroup(replacing: .appSettings) {
            Button("설정…") { center.showingSettings = true }
                .keyboardShortcut(",")
        }
        CommandGroup(before: .sidebar) {
            ForEach(Array(MacSection.allCases.enumerated()), id: \.element) { index, section in
                Button(section.title) { center.section = section }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
            }
            Divider()
        }
    }
}

extension View {
    /// Mac 에서 시트를 내용에 맞는 넉넉한 크기로 연다 (아이폰용 좁은 시트가 창 가운데 작게 뜨지 않게). 아이폰에선 아무 일도 하지 않는다.
    @ViewBuilder
    func macSheet(width: CGFloat, height: CGFloat) -> some View {
        if Platform.isMac {
            frame(idealWidth: width, idealHeight: height).presentationSizing(.fitted).buttonStyle(.borderless)
        } else {
            self
        }
    }

    /// Mac 의 넓은 창에서 읽는 글이 끝까지 늘어지지 않게 가운데 한 단으로 모은다. 아이폰에선 아무 일도 하지 않는다.
    @ViewBuilder
    func macReadableColumn(_ maxWidth: CGFloat = 720) -> some View {
        if Platform.isMac {
            frame(maxWidth: maxWidth).frame(maxWidth: .infinity)
        } else {
            self
        }
    }
}
