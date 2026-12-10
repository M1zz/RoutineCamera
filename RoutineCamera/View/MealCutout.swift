//
//  MealCutout.swift
//  RoutineCamera
//
//  찍은 사진에서 음식만 남기고 배경을 지운다 (세끼 플러스).
//  피드백 "배경이 어지러워 한 주를 모아 볼 때 지저분하다 — 음식만 남기는 기능을 켜고 끌 수 있게"(2026-12-10).
//
//  사진은 JPEG 로 남아 투명한 곳을 둘 수 없으니, 지운 자리는 단색으로 채운다. 모양은 둘:
//  - 흰 배경: 음식만 흰 바탕 위에
//  - 스티커: 펀칭 스티커처럼 음식 모양을 따라 흰 테두리를 두르고 살짝 들뜬 그림자를 깔아 연한 바탕 위에 (기본)
//  틀(정사각형 · 크기 · 구도)은 그대로 두고 배경만 바꾼다 — 날짜 도장 · 띠가 같은 자리에 놓인다.
//  Vision 이 주인공을 찾지 못하거나 실패하면 nil — 부르는 쪽은 원본을 그대로 쓴다.
//

import UIKit
import Vision
import CoreImage

/// 배경을 지운 모양. rawValue 는 저장값이라 바꾸지 않는다.
nonisolated enum MealCutoutStyle: String, CaseIterable, Identifiable, StoredValue {
    case sticker
    case white

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .sticker: return String(localized: "스티커", comment: "Background removal style: die-cut sticker with a white outline")
        case .white: return String(localized: "흰 배경", comment: "Background removal style: food on a plain white background")
        }
    }
}

nonisolated enum MealCutout {
    /// 지금 찍는 사진에 쓸 배경 지우기 모양 — 설정에서 켰고 플러스 이상일 때만, 아니면 nil
    @MainActor static var style: MealCutoutStyle? {
        guard SettingsManager.shared.removeBackground, SubscriptionManager.shared.allows(.cutout) else { return nil }
        return SettingsManager.shared.cutoutStyle
    }

    private static let context = CIContext()

    /// 주인공(음식 · 그릇)만 남기고 배경을 지운 사진. 찾지 못하면 nil
    static func apply(to image: UIImage, style: MealCutoutStyle) -> UIImage? {
        guard let cgImage = upright(image).cgImage else { return nil }
        let handler = VNImageRequestHandler(cgImage: cgImage)
        let request = VNGenerateForegroundInstanceMaskRequest()
        do {
            try handler.perform([request])
            guard let observation = request.results?.first, !observation.allInstances.isEmpty else { return nil }
            let mask = try observation.generateScaledMaskForImage(forInstances: observation.allInstances, from: handler)
            let source = CIImage(cgImage: cgImage)
            let subject = gray(CIImage(cvPixelBuffer: mask))
            let output = switch style {
            case .white: blend(source, over: solid(.white, source.extent), mask: subject)
            case .sticker: sticker(source, subject: subject)
            }
            guard let result = context.createCGImage(output, from: source.extent) else { return nil }
            return UIImage(cgImage: result, scale: image.scale, orientation: .up)
        } catch {
            return nil
        }
    }

    // MARK: - 스티커

    /// 스티커 바탕 — 흰 테두리가 보이도록 아주 연한 미색
    private static let stickerBackdrop = CIColor(red: 0.93, green: 0.91, blue: 0.87)
    private static let stickerShadow = CIColor(red: 0.55, green: 0.5, blue: 0.44)

    /// 바탕 → 그림자 → 흰 테두리 → 음식 순서로 겹친다
    private static func sticker(_ source: CIImage, subject: CIImage) -> CIImage {
        let extent = source.extent
        let side = min(extent.width, extent.height)

        // 테두리: 주인공 모양을 사방으로 넓힌 것. 큰 반경은 느리니 1/4 로 줄여 넓히고 다시 키운다
        let small: CGFloat = 0.25
        let outline = subject
            .transformed(by: CGAffineTransform(scaleX: small, y: small))
            .applyingFilter("CIMorphologyMaximum", parameters: ["inputRadius": side * 0.028 * small])
            .clampedToExtent()
            .applyingGaussianBlur(sigma: 1.2)
            .transformed(by: CGAffineTransform(scaleX: 1 / small, y: 1 / small))
            .cropped(to: extent)
            .applyingFilter("CIColorMatrix", parameters: edge(contrast: 8))   // 흐린 가장자리를 칼선처럼 또렷하게
            .applyingFilter("CIColorClamp")

        // 그림자: 테두리를 흐리게 퍼뜨려 아래로 조금 내린 것 (Core Image 는 아래가 -y)
        let shadow = outline
            .clampedToExtent()
            .applyingGaussianBlur(sigma: side * 0.008)
            .transformed(by: CGAffineTransform(translationX: 0, y: -side * 0.006))
            .cropped(to: extent)

        var canvas = solid(stickerBackdrop, extent)
        canvas = blend(solid(stickerShadow, extent), over: canvas, mask: gray(shadow, strength: 0.6))
        canvas = blend(solid(.white, extent), over: canvas, mask: outline)
        return blend(source, over: canvas, mask: subject)
    }

    // MARK: - 조각

    private static func solid(_ color: CIColor, _ extent: CGRect) -> CIImage {
        CIImage(color: color).cropped(to: extent)
    }

    private static func blend(_ image: CIImage, over background: CIImage, mask: CIImage) -> CIImage {
        image.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: background, kCIInputMaskImageKey: mask])
    }

    /// Vision 마스크는 한 채널(R)뿐이라 회색조로 펴고, 세기를 곱한다
    private static func gray(_ mask: CIImage, strength: CGFloat = 1) -> CIImage {
        mask.applyingFilter("CIColorMatrix", parameters: matrix(scale: strength, bias: 0))
    }

    /// 0.5 를 가운데로 대비를 키운다 — 넓힌 마스크의 흐린 가장자리를 날카롭게
    private static func edge(contrast k: CGFloat) -> [String: Any] {
        matrix(scale: k, bias: 0.5 - 0.5 * k)
    }

    /// R 값을 RGB 셋에 똑같이 scale · bias 로 옮기는 색 행렬 (알파는 그대로)
    private static func matrix(scale: CGFloat, bias: CGFloat) -> [String: Any] {
        let r = CIVector(x: scale, y: 0, z: 0, w: 0)
        return ["inputRVector": r, "inputGVector": r, "inputBVector": r,
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                "inputBiasVector": CIVector(x: bias, y: bias, z: bias, w: 0)]
    }

    /// Vision 과 합성이 같은 방향을 보도록 사진을 똑바로 세운다
    private static func upright(_ image: UIImage) -> UIImage {
        guard image.imageOrientation != .up else { return image }
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        format.opaque = true
        return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
    }
}
