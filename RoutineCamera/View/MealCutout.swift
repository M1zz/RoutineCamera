//
//  MealCutout.swift
//  RoutineCamera
//
//  찍은 사진에서 음식만 남기고 배경을 흰색으로 지운다 (세끼 플러스).
//  피드백 "배경이 어지러워 한 주를 모아 볼 때 지저분하다 — 음식만 남기는 기능을 켜고 끌 수 있게"(2026-12-10).
//
//  사진은 JPEG 로 남아 투명한 곳을 둘 수 없으니, 지운 자리는 흰색으로 채운다.
//  틀(정사각형 · 크기 · 구도)은 그대로 두고 배경만 바꾼다 — 날짜 도장 · 띠가 같은 자리에 놓인다.
//  Vision 이 주인공을 찾지 못하거나 실패하면 nil — 부르는 쪽은 원본을 그대로 쓴다.
//

import UIKit
import Vision
import CoreImage

nonisolated enum MealCutout {
    /// 지금 찍는 사진에 배경 지우기를 할지 — 설정에서 켰고 플러스 이상일 때
    @MainActor static var isEnabled: Bool {
        SettingsManager.shared.removeBackground && SubscriptionManager.shared.allows(.cutout)
    }

    private static let context = CIContext()

    /// 주인공(음식 · 그릇)만 남기고 배경을 흰색으로 채운 사진. 찾지 못하면 nil
    static func apply(to image: UIImage) -> UIImage? {
        guard let cgImage = upright(image).cgImage else { return nil }
        let handler = VNImageRequestHandler(cgImage: cgImage)
        let request = VNGenerateForegroundInstanceMaskRequest()
        do {
            try handler.perform([request])
            guard let observation = request.results?.first, !observation.allInstances.isEmpty else { return nil }
            let mask = try observation.generateScaledMaskForImage(forInstances: observation.allInstances, from: handler)
            let source = CIImage(cgImage: cgImage)
            let filter = CIFilter(name: "CIBlendWithMask", parameters: [
                kCIInputImageKey: source,
                kCIInputBackgroundImageKey: CIImage(color: .white).cropped(to: source.extent),
                kCIInputMaskImageKey: CIImage(cvPixelBuffer: mask),
            ])
            guard let output = filter?.outputImage,
                  let result = context.createCGImage(output, from: source.extent) else { return nil }
            return UIImage(cgImage: result, scale: image.scale, orientation: .up)
        } catch {
            return nil
        }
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
