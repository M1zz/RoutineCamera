//
//  MealCutout.swift
//  RoutineCamera
//
//  사진을 펀칭 스티커처럼 — 음식만 오려 흰 칼선 테두리 · 살짝 들뜬 그림자를 두르고 연한 바탕 위에 올린다 (세끼 플러스).
//  피드백 "배경이 어지러워 한 주를 모아 볼 때 지저분하다"(2026-12-10).
//
//  저장은 예전처럼 원본 그대로다. 상세 화면에서 사진을 탭하면 스티커로 보이고, 다시 탭하면 원본으로 돌아온다
//  (사용자 결정 2026-12-10). 보여 줄 때만 만들고 기억해 둔다 — 저장 공간 · 동기화 · 친구 공유는 그대로.
//  Vision 이 주인공을 찾지 못하거나 실패하면 nil.
//

import SwiftUI
import Vision
import CoreImage

nonisolated enum MealCutout {
    private static let context = CIContext()

    /// 주인공(음식 · 그릇)만 오린 스티커 사진. 찾지 못하거나 실패하면 nil
    static func sticker(from image: UIImage) -> UIImage? {
        (try? make(from: image)) ?? nil
    }

    /// 찾지 못하면 nil, Vision 이 실패하면 던진다 — "이 사진엔 음식이 없다" 와 "이번엔 못 만들었다" 를 가른다
    static func make(from image: UIImage) throws -> UIImage? {
        guard let cgImage = upright(image).cgImage else { return nil }
        let handler = VNImageRequestHandler(cgImage: cgImage)
        let request = VNGenerateForegroundInstanceMaskRequest()
        try handler.perform([request])
        guard let observation = request.results?.first, !observation.allInstances.isEmpty else { return nil }
        let mask = try observation.generateScaledMaskForImage(forInstances: observation.allInstances, from: handler)
        let source = CIImage(cgImage: cgImage)
        let subject = gray(CIImage(cvPixelBuffer: mask))
        let output = sticker(source, subject: subject)
        guard let result = context.createCGImage(output, from: source.extent) else { return nil }
        return UIImage(cgImage: result, scale: image.scale, orientation: .up)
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

// MARK: - 만든 스티커 보관

/// 홈 칸에 보일 스티커를 한 번에 하나씩 만들고 디스크(Caches)에 남긴다.
/// 홈은 수십 장을 한꺼번에 띄우므로, 열 때마다 · 여러 장을 동시에 Vision 에 돌리면 느리고 뜨거워진다.
/// 음식을 찾지 못한 사진은 빈 파일로 적어 두어 다시 찾지 않는다.
actor MealStickerStore {
    static let shared = MealStickerStore()

    private let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("MealStickers", isDirectory: true)

    func sticker(named name: String, from image: UIImage) -> UIImage? {
        guard !Task.isCancelled else { return nil }   // 기다리는 사이 화면 밖으로 나간 칸
        let file = folder.appendingPathComponent(name.replacingOccurrences(of: "/", with: "_") + ".jpg")
        if let saved = try? Data(contentsOf: file) {
            return UIImage(data: saved)?.preparingForDisplay()
        }
        let made: UIImage?
        do { made = try MealCutout.make(from: image) } catch { return nil }   // 실패는 적지 않는다 — 다음에 다시
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? (made?.jpegData(compressionQuality: 0.85) ?? Data()).write(to: file, options: .atomic)
        return made
    }
}

// MARK: - 탭하면 스티커

/// 사진 한 장. 탭하면 스티커로, 다시 탭하면 원본으로 (플러스 — 아니면 onLocked)
struct MealStickerTapPhoto: View {
    let id: String
    let data: Data
    let maxPixel: CGFloat
    let onLocked: () -> Void

    @State private var sticker: UIImage?
    @State private var showsSticker = false
    @State private var isMaking = false
    @State private var notFound = false

    /// 한 번 만든 스티커는 화면을 오가도 다시 만들지 않는다
    private static let cache = NSCache<NSString, UIImage>()
    private var key: NSString { "\(id)-\(data.count)" as NSString }

    var body: some View {
        ZStack {
            MealThumbnail(id: id, data: data, maxPixel: maxPixel, contentMode: .fit) { Color(.systemGray6) }
                .opacity(showsSticker ? 0 : 1)
            if showsSticker, let sticker {
                Image(uiImage: sticker)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .transition(.opacity)
            }
            if isMaking {
                ProgressView().controlSize(.large)
            }
            if notFound {
                Text("음식을 찾지 못했어요")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
                    .transition(.opacity)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: toggle)
        // 홈을 스티커로 보는 사람은 여기서도 스티커부터 본다 (못 찾으면 조용히 원본)
        .task { if SettingsManager.shared.showsHomeSticker, !showsSticker { show(announcesMiss: false) } }
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(showsSticker ? Text("두 번 탭하면 원본 사진으로 봐요") : Text("두 번 탭하면 음식만 스티커처럼 봐요"))
    }

    private func toggle() {
        guard !isMaking else { return }
        if showsSticker {
            withAnimation(.easeInOut(duration: 0.25)) { showsSticker = false }
            return
        }
        guard SubscriptionManager.shared.allows(.cutout) else { onLocked(); return }
        show(announcesMiss: true)
    }

    private func show(announcesMiss: Bool) {
        guard !isMaking else { return }
        if let made = sticker ?? Self.cache.object(forKey: key) {
            sticker = made
            withAnimation(.easeInOut(duration: 0.25)) { showsSticker = true }
            return
        }
        isMaking = true
        let (data, maxPixel, key) = (data, maxPixel, key)
        Task {
            // 큰 사진을 풀고 Vision 을 돌리는 일이라 메인 밖에서
            let made = await Task.detached(priority: .userInitiated) {
                MealImageResizer.downsampledImage(from: data, maxPixel: maxPixel).flatMap(MealCutout.sticker(from:))
            }.value
            isMaking = false
            guard let made else {
                guard announcesMiss else { return }
                withAnimation { notFound = true }
                try? await Task.sleep(for: .seconds(1.5))
                withAnimation { notFound = false }
                return
            }
            Self.cache.setObject(made, forKey: key)
            sticker = made
            withAnimation(.easeInOut(duration: 0.25)) { showsSticker = true }
        }
    }
}
