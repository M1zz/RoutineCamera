//
//  AccessibilitySupport.swift
//  RoutineCamera
//

import SwiftUI

// MARK: - 더 큰 텍스트

extension View {
    /// `.font(.system(size:))` 와 같은 모양이되, 설정 ▸ 손쉬운 사용 ▸ 더 큰 텍스트를 따라 함께 커진다.
    /// 기본 크기(Large)에서는 지정한 size 그대로라 디자인이 바뀌지 않는다.
    func scaledFont(size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> some View {
        modifier(ScaledSystemFont(size: size, weight: weight, design: design))
    }
}

private struct ScaledSystemFont: ViewModifier {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let size: CGFloat
    let weight: Font.Weight
    let design: Font.Design

    func body(content: Content) -> some View {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(dynamicTypeSize))
        let scaled = UIFontMetrics.default.scaledValue(for: size, compatibleWith: traits)
        content.font(.system(size: scaled, weight: weight, design: design))
    }
}

// MARK: - 충분한 대비

/// 세끼 팔레트 — 밥상 색. 모두 Assets 의 colorset(기본 · 고대비 · 다크 · 다크 고대비)이라
/// 글자는 실제 바탕과 4.5:1, 고대비에서는 7:1 이상으로 읽힌다. 이름은 Xcode 가 colorset 에서 만든다:
/// `.onGochujang`(꽉 찬 단추 위 글자) · 끼니 색 `.yolk`(아침) `.barley`(점심) `.nightSky`(저녁) `.greens`(간식 · 다 먹음) · `.water`(물)
extension ShapeStyle where Self == Color {
    /// 고추장 — 앱 색(아이콘의 주황). 단추 · 링크 · 강조 · 주의 글자. AccentColor 그 자체
    static var gochujang: Color { .accentColor }
    /// `.onGochujang` 글자를 얹는 꽉 찬 바탕
    static var solidGreen: Color { .greens }
    static var solidOrange: Color { .accentColor }
}
