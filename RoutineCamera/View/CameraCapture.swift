//
//  CameraCapture.swift
//  RoutineCamera
//

import SwiftUI
import AVFoundation
import Photos
import ImageIO
import CoreLocation

// MARK: - 사진 크기 줄이기

/// 기록에 담는 사진 크기와, 화면에 그릴 때 원본보다 작게 푸는 도구.
/// 48MP 원본을 그대로 담으면 한 장이 10MB 가까이 되고, 찍고·저장하고·그릴 때마다
/// 메모리가 수백 MB 씩 치솟아 앱이 종료됐다.
/// 카메라 콜백(백그라운드 큐)에서도 부르므로 메인 액터에 묶지 않는다.
nonisolated enum MealImageResizer {
    /// 기록에 저장하는 정사각형 사진의 한 변 (px)
    static let storedSide: CGFloat = 2048

    /// JPEG/HEIC 바이트를 긴 변이 maxPixel 이하인 이미지로 바로 푼다 (원본 크기로 풀지 않음)
    static func downsampledImage(from data: Data, maxPixel: CGFloat) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return nil
        }
        return downsampledImage(from: source, maxPixel: maxPixel)
    }

    /// 촬영 원본 바이트 → 가운데를 자른 정사각형, 한 변 storedSide 이하
    static func storedSquareImage(from data: Data) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return nil
        }
        // 짧은 변이 storedSide 가 되도록 긴 변 한도를 잡는다
        var maxPixel = storedSide
        if let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
           let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
           min(width, height) > 0 {
            maxPixel = (storedSide * CGFloat(max(width, height) / min(width, height))).rounded(.up)
        }
        guard let image = downsampledImage(from: source, maxPixel: maxPixel) else { return nil }
        return squareImage(image)
    }

    /// 가운데를 정사각형으로 자르고 한 변을 storedSide 이하로 줄인다 (사진 방향 반영)
    static func squareImage(_ image: UIImage) -> UIImage {
        let side = min(image.size.width, image.size.height)
        guard side > 0 else { return image }

        // 사진앨범의 큰 원본은 먼저 작게 풀어 두고 그린다
        var source = image
        let sidePixels = side * image.scale
        if sidePixels > storedSide {
            let ratio = storedSide / sidePixels
            let thumbnailSize = CGSize(width: image.size.width * image.scale * ratio,
                                       height: image.size.height * image.scale * ratio)
            source = image.preparingThumbnail(of: thumbnailSize) ?? image
        }

        let sourceSide = min(source.size.width, source.size.height)
        let targetSide = min(sourceSide * source.scale, storedSide)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: targetSide, height: targetSide), format: format)
        return renderer.image { _ in
            let scale = targetSide / sourceSide
            let drawSize = CGSize(width: source.size.width * scale, height: source.size.height * scale)
            let origin = CGPoint(x: (targetSide - drawSize.width) / 2, y: (targetSide - drawSize.height) / 2)
            source.draw(in: CGRect(origin: origin, size: drawSize))
        }
    }

    private static func downsampledImage(from source: CGImageSource, maxPixel: CGFloat) -> UIImage? {
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ] as CFDictionary
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}

// MARK: - "세끼" 앨범에 저장

/// 사진을 사진앱의 이름 붙은 앨범(없으면 만든다)에 넣는다.
/// Photos 의 권한·변경 콜백은 백그라운드 큐에서 오는데, 화면(View) 안에 클로저를 쓰면
/// 메인 액터 격리를 물려받아 그 큐에서 불리는 순간 격리 검사에 걸려 앱이 종료됐다
/// (찍고 "사용하기" 를 누르면 죽던 문제). 그래서 메인 액터에 묶지 않는다.
nonisolated enum MealAlbumSaver {
    /// completion 은 메인에서 불린다 (권한 없음·실패는 false)
    /// location 이 있으면 사진앱에서도 찍은 곳이 보이게 사진에 붙인다
    static func save(_ image: UIImage, toAlbum albumName: String, location: CLLocation? = nil, completion: (@MainActor @Sendable (Bool) -> Void)? = nil) {
        save(.image(image), toAlbum: albumName, location: location, completion: completion)
    }

    /// 이미 JPEG 로 가진 사진은 풀지 않고 그대로 넣는다 (여러 장을 한꺼번에 저장할 때 — 메모리 · 화질)
    /// creationDate 를 주면 사진앱에서 그날 사진으로 놓인다 (지난 끼니를 여울로 넘길 때 — 여울이 그날 사진을 찾는다)
    static func save(_ data: Data, toAlbum albumName: String, location: CLLocation? = nil, creationDate: Date? = nil,
                     completion: (@MainActor @Sendable (Bool) -> Void)? = nil) {
        save(.data(data), toAlbum: albumName, location: location, creationDate: creationDate, completion: completion)
    }

    /// 사진앱에 넣을 것: 화면에서 막 찍은 그림, 또는 저장해 둔 JPEG
    private enum Photo: @unchecked Sendable {
        case image(UIImage)
        case data(Data)
    }

    private static func save(_ image: Photo, toAlbum albumName: String, location: CLLocation?, creationDate: Date? = nil,
                             completion: (@MainActor @Sendable (Bool) -> Void)?) {
        let finish: @Sendable (Bool) -> Void = { success in
            DispatchQueue.main.async { completion?(success) }
        }

        // 권한 묻기부터 메인 밖에서 한다. requestAuthorization 은 콜백형이어도 부르는 스레드에서
        // 사진 서비스와 동기로 왕복해, "사용하기" 를 누른 순간 메인이 막혀 워치독에 죽었다(1.2.2).
        DispatchQueue.global(qos: .utility).async {
            requestAuthorizationAndSave(image, toAlbum: albumName, location: location, creationDate: creationDate, finish: finish)
        }
    }

    private static func requestAuthorizationAndSave(_ image: Photo, toAlbum albumName: String, location: CLLocation?,
                                                    creationDate: Date?, finish: @escaping @Sendable (Bool) -> Void) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                Log.camera.info("사진 라이브러리 접근 권한이 없습니다.")
                finish(false)
                return
            }

            // 먼저 앨범이 있는지 확인
            let fetchOptions = PHFetchOptions()
            fetchOptions.predicate = NSPredicate(format: "title = %@", albumName)
            if let album = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: fetchOptions).firstObject {
                add(image, to: album, location: location, creationDate: creationDate, finish: finish)
                return
            }

            // 새 앨범 생성 후 이미지 추가
            var albumIdentifier: String?
            PHPhotoLibrary.shared().performChanges({
                albumIdentifier = PHAssetCollectionChangeRequest
                    .creationRequestForAssetCollection(withTitle: albumName)
                    .placeholderForCreatedAssetCollection.localIdentifier
            }) { success, error in
                guard success, let albumIdentifier,
                      let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [albumIdentifier], options: nil).firstObject else {
                    Log.camera.error("앨범 생성 실패: \(error?.localizedDescription ?? "알 수 없는 오류")")
                    finish(false)
                    return
                }
                add(image, to: album, location: location, creationDate: creationDate, finish: finish)
            }
        }
    }

    private static func add(_ image: Photo, to album: PHAssetCollection, location: CLLocation?, creationDate: Date?,
                            finish: @escaping @Sendable (Bool) -> Void) {
        PHPhotoLibrary.shared().performChanges({
            let assetRequest: PHAssetChangeRequest
            switch image {
            case .image(let image):
                assetRequest = PHAssetChangeRequest.creationRequestForAsset(from: image)
            case .data(let data):
                let creation = PHAssetCreationRequest.forAsset()
                creation.addResource(with: .photo, data: data, options: nil)
                assetRequest = creation
            }
            assetRequest.location = location
            if let creationDate { assetRequest.creationDate = creationDate }
            guard let placeholder = assetRequest.placeholderForCreatedAsset else { return }
            PHAssetCollectionChangeRequest(for: album)?.addAssets([placeholder] as NSArray)
        }) { success, error in
            if success {
                Log.camera.info("이미지가 \(album.localizedTitle ?? "") 앨범에 저장되었습니다.")
            } else {
                Log.camera.error("이미지 저장 실패: \(error?.localizedDescription ?? "알 수 없는 오류")")
            }
            finish(success)
        }
    }
}

struct CustomCameraView: View {
    @Binding var selectedImage: UIImage?
    /// "사용하기" 를 누른 순간의 위치 (찍은 곳 남기기를 켰을 때만)
    @Binding var capturedLocation: CLLocation?
    /// 날짜 도장 아래 가려진 원본 띠 — 나중에 날짜 · 글꼴을 바꿔 다시 새길 때 쓴다 (도장을 껐으면 nil)
    @Binding var capturedStampBacking: Data?
    /// 사진에 새긴 시각 — 기록의 먹은 시각을 도장과 같게 남기려는 쪽이 받아 간다
    var capturedStampDate: Binding<Date?> = .constant(nil)
    let isActive: Bool
    /// 사진에 새길 시각. nil 이면 흐르는 "지금" (초까지) — 찍는 순간이 새겨진다. 먹은 시각이 따로 정해져 있을 때만 그 값이 온다
    var stampDate: Date? = nil
    @State private var capturedImage: UIImage?
    @State private var stampBacking: Data?
    @State private var stampedAt: Date?
    /// 배경을 지운 쪽 · 원본 쪽 (배경 지우기를 켜지 않았거나 음식을 못 찾았으면 cutoutShot 은 nil)
    @State private var cutoutShot: StampedShot?
    @State private var originalShot: StampedShot?
    @ObservedObject private var settings = SettingsManager.shared
    @StateObject private var cameraManager = CameraManager()
    @State private var currentDateTime = Date()
    @State private var shutterFlash = false  // 셔터를 누른 순간 프리뷰를 잠깐 가린다 — 처리 중에도 찍혔다는 걸 바로 알게

    let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        if let image = capturedImage {
            // 미리보기 화면
            PreviewView(
                image: image,
                // 배경을 지운 사진이 있을 때만 — 결과가 이상하면 이 사진만 원본으로 되돌린다
                cutoutChoice: cutoutShot.map { cutout in
                    Binding(get: { capturedImage === cutout.image },
                            set: { useCutout in
                                if let shot = useCutout ? cutout : originalShot { show(shot) }
                            })
                },
                onRetake: {
                    capturedImage = nil
                    cutoutShot = nil
                    originalShot = nil
                },
                onConfirm: {
                    // 이미 날짜/시간이 추가된 이미지 사용.
                    // 시트는 CameraPickerView 가 selectedImage 변화를 받아 한 번만 닫는다.
                    // 위치 · 원본 띠는 selectedImage 보다 먼저 넣어 둔다 (그 변화를 받을 때 함께 저장)
                    let location = MealLocationProvider.shared.captureLocation()
                    capturedLocation = location
                    capturedStampBacking = stampBacking
                    capturedStampDate.wrappedValue = stampedAt
                    selectedImage = image

                    // 설정에 따라 사진을 "세끼" 앨범에 저장
                    if SettingsManager.shared.autoSaveToPhotoLibrary {
                        saveImageToAlbum(image, location: location)
                    }
                }
            )
        } else {
            // 카메라 화면
            GeometryReader { geometry in
                VStack(spacing: 0) {
                    // 상단 정사각형 카메라 프리뷰
                    ZStack {
                        if cameraManager.isAccessDenied {
                            CameraPermissionNotice()
                        } else {
                            CameraPreview(cameraManager: cameraManager)

                            // 날짜/시간 오버레이 — 사진에 새겨질 것과 같은 글귀 · 글꼴 (도장을 껐으면 없다)
                            if stampStyle.isEnabled {
                                let lines = stampLines
                                VStack {
                                    Spacer()

                                    HStack {
                                        VStack(alignment: .leading, spacing: 6) {
                                            Text(lines.date)
                                                .font(stampStyle.font.font(size: min(geometry.size.width * 0.06, 24)))
                                                .foregroundColor(.white)
                                                .shadow(color: .black, radius: 3, x: 0, y: 0)
                                                .shadow(color: .black, radius: 3, x: 0, y: 0)
                                                .lineLimit(1)
                                                .minimumScaleFactor(0.5)

                                            if let time = lines.time {
                                                Text(time)
                                                    .font(stampStyle.font.font(size: min(geometry.size.width * 0.06, 24)))
                                                    .foregroundColor(.white)
                                                    .shadow(color: .black, radius: 3, x: 0, y: 0)
                                                    .shadow(color: .black, radius: 3, x: 0, y: 0)
                                                    .lineLimit(1)
                                                    .minimumScaleFactor(0.5)
                                            }
                                        }
                                        .padding(.leading, min(geometry.size.width * 0.08, 30))
                                        .padding(.bottom, min(geometry.size.width * 0.08, 30))

                                        Spacer()
                                    }
                                }
                                .accessibilityElement(children: .combine)
                            }

                            Color.black
                                .opacity(shutterFlash ? 1 : 0)
                                .allowsHitTesting(false)
                        }
                    }
                    // 정사각형이되, 작은 화면(SE)에서도 아래 셔터가 잘리지 않을 만큼만
                    .frame(width: previewSide(geometry), height: previewSide(geometry))
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                    .overlay(
                        // 정사각형 촬영 프레임 경계 표시 (배경과 같은 검정이라 테두리로 구분)
                        RoundedRectangle(cornerRadius: 18)
                            .strokeBorder(Color.white.opacity(0.15), lineWidth: 1)
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)

                    Spacer()

                    // 셔터 버튼 (취소는 상단 헤더에 있으므로 여기서는 셔터만 중앙에)
                    Button(action: capturePhoto) {
                        ZStack {
                            Circle()
                                .strokeBorder(Color.white, lineWidth: 3.5)
                                .frame(width: shutterSize(geometry), height: shutterSize(geometry))

                            Circle()
                                .fill(Color.white)
                                .frame(width: shutterSize(geometry) - 14, height: shutterSize(geometry) - 14)
                        }
                    }
                    // 권한이 없거나 찍는 중에는 누르지 못하게 (연속 탭으로 촬영이 겹치지 않도록)
                    .disabled(cameraManager.isAccessDenied || cameraManager.isCapturing)
                    .opacity(cameraManager.isAccessDenied ? 0.3 : 1)
                    .accessibilityLabel("사진 촬영")
                    .accessibilityInputLabels([Text("사진 촬영"), Text("촬영")])

                    Spacer()
                }
                .background(Color.black)
            }
            .ignoresSafeArea()
            .onReceive(timer) { _ in
                currentDateTime = Date()
            }
            .onChange(of: isActive) { oldValue, newValue in
                if newValue {
                    // 카메라 탭으로 돌아올 때 세션 시작
                    Log.camera.debug("카메라 활성화 - 세션 시작")
                    cameraManager.startSession()
                    MealLocationProvider.shared.startForCapture()
                } else {
                    // 다른 탭으로 이동할 때 세션 중지
                    Log.camera.debug("카메라 비활성화 - 세션 중지")
                    cameraManager.stopSession()
                    MealLocationProvider.shared.stopForCapture()
                }
            }
            .onAppear {
                if isActive {
                    Log.camera.debug("초기 로드 - 세션 시작")
                    cameraManager.startSession()
                    MealLocationProvider.shared.startForCapture()
                }
            }
            .onDisappear {
                Log.camera.debug("뷰 사라짐 - 세션 중지")
                cameraManager.stopSession()
                MealLocationProvider.shared.stopForCapture()
            }
        }
    }

    private func previewSide(_ geometry: GeometryProxy) -> CGFloat {
        max(0, min(geometry.size.width, geometry.size.height - shutterSize(geometry) - 40))
    }

    // 셔터 버튼 크기 (화면 폭 비례, 최대 78)
    private func shutterSize(_ geometry: GeometryProxy) -> CGFloat {
        min(geometry.size.width * 0.2, 78)
    }

    /// 지금 설정의 도장 모양 (설정이 바뀌면 미리보기도 따라온다)
    private var stampStyle: MealStampStyle {
        MealStampStyle(isEnabled: settings.photoStampEnabled, font: settings.photoStampFont, showsTime: settings.photoStampShowsTime)
    }

    /// 미리보기에 띄우는 두 줄 — 고른 시각이 있으면 그 값(초 없이), 아니면 흐르는 지금(초까지)
    private var stampLines: (date: String, time: String?) {
        MealPhotoStamp.lines(for: stampDate ?? currentDateTime, style: stampStyle, includeSeconds: stampDate == nil)
    }

    private func capturePhoto() {
        guard !cameraManager.isCapturing else { return }
        shutterFlash = true
        DispatchQueue.main.async {
            withAnimation(.easeOut(duration: 0.25)) { shutterFlash = false }
        }
        // 카메라에서 사진 캡처
        let style = stampStyle
        let stampDate = stampDate
        cameraManager.capturePhoto { image in
            // 캡처 즉시 날짜/시간 추가 (촬영에 실패하면 카메라 화면에 그대로 머문다)
            guard let image = image else { return }
            let date = stampDate ?? Date()
            // 도장 새기기 · 띠 만들기는 2048px 사진을 통째로 다시 그리고 JPEG 로 굽는 일이라 메인 밖에서 한다.
            // 메인에서 하면 찍을 때마다 화면이 멈췄다(1.2.6 · 1.2.7 의 멈춤 시간).
            // 배경 지우기(플러스)는 도장보다 먼저 한다 — 뒤에 하면 도장까지 지워진다.
            // 원본 쪽도 함께 구워 두어 미리보기에서 "원본으로" 를 누르면 바로 바꾼다.
            let cutout = MealCutout.style
            Task {
                let (shots, cutoutFound) = await Task.detached(priority: .userInitiated) { () -> ([StampedShot], Bool) in
                    // 도장을 새기기 전 원본의 아래쪽 띠를 남겨, 나중에 날짜 · 글꼴을 바꿔 다시 새길 수 있게 한다
                    func stamp(_ clean: UIImage) -> StampedShot {
                        StampedShot(image: MealPhotoStamp.apply(to: clean, date: date, style: style, includeSeconds: stampDate == nil),
                                    backing: style.isEnabled ? MealPhotoStamp.backing(of: clean) : nil)
                    }
                    let original = stamp(image)
                    guard let cutout, let lifted = MealCutout.apply(to: image, style: cutout) else { return ([original], false) }
                    return ([stamp(lifted), original], true)
                }.value
                self.cutoutShot = cutoutFound ? shots[0] : nil
                self.originalShot = shots.last
                self.stampedAt = date
                self.show(shots[0])
            }
        }
    }

    private func show(_ shot: StampedShot) {
        stampBacking = shot.backing
        capturedImage = shot.image
    }

    // 이미지를 앨범에 저장
    private func saveImageToAlbum(_ image: UIImage, location: CLLocation?) {
        // 현재 앨범 타입에 따른 앨범 이름
        let albumName: String
        switch SettingsManager.shared.albumType {
        case .diet:
            albumName = String(localized: "세끼식단", comment: "Photos album name for saved meal photos")
        case .exercise:
            albumName = String(localized: "세끼운동", comment: "Photos album name for saved workout photos")
        }

        MealAlbumSaver.save(image, toAlbum: albumName, location: location)
    }

}

// 카메라 권한이 꺼져 있을 때 — 까만 화면 대신 이유와 해결 방법을 보여준다
private struct CameraPermissionNotice: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "camera.fill")
                .font(.system(size: 36))
                .foregroundColor(.white.opacity(0.7))
                .accessibilityHidden(true)

            Text("카메라 권한이 꺼져 있어요")
                .scaledFont(size: 17, weight: .semibold)
                .foregroundColor(.white)

            Text("설정에서 카메라를 켜면 바로 찍을 수 있어요.\n사진앨범에서 고르거나 사진 없이 기록할 수도 있어요.")
                .scaledFont(size: 14)
                .foregroundColor(.white.opacity(0.75))
                .multilineTextAlignment(.center)

            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                Text("설정 열기")
                    .scaledFont(size: 16, weight: .semibold)
                    .foregroundColor(.onGochujang)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(Color.accentColor))
            }
            .accessibilityHint("두 번 탭하면 설정 앱에서 카메라 권한을 켤 수 있습니다")
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
    }
}

// 미리보기 화면
/// 도장을 새긴 사진과 그 아래 가려진 원본 띠
nonisolated struct StampedShot: @unchecked Sendable {
    let image: UIImage
    let backing: Data?
}

struct PreviewView: View {
    let image: UIImage
    /// 배경 지우기 켬/끔 (배경을 지운 사진이 있을 때만)
    var cutoutChoice: Binding<Bool>? = nil
    let onRetake: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                // 이미지 미리보기
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .aspectRatio(1, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                    .accessibilityLabel("찍은 사진")

                if let cutoutChoice {
                    Picker("배경", selection: cutoutChoice) {
                        Text("음식만").tag(true)
                        Text("원본").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 240)
                    .padding(.top, 16)
                    .environment(\.colorScheme, .dark)
                }

                Spacer()

                HStack(spacing: 12) {
                    // 다시 찍기 버튼
                    Button("다시 찍기") {
                        onRetake()
                    }
                    .scaledFont(size: 17, weight: .semibold)
                    .foregroundColor(.white)
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 13).fill(Color.white.opacity(0.18)))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)

                    // 확인 버튼
                    Button("사용하기") {
                        onConfirm()
                    }
                    .scaledFont(size: 17, weight: .bold)
                    .foregroundColor(.onGochujang)
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 13).fill(Color.accentColor))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 40)
            }
        }
    }
}
import Combine
import os

// 카메라 매니저
// 세션 설정·시작·중지·촬영은 전용 직렬 큐에서만 한다.
// 여러 스레드에서 startRunning/stopRunning 이 겹치거나, 카메라 입력이 붙지 않은 출력(권한 거부·시작 전)으로
// 촬영을 요청하면 AVFoundation 이 예외를 던져 앱이 종료된다.
// 화면 상태(@Published)는 메인에서만, AVFoundation 객체는 sessionQueue 에서만 만진다.
class CameraManager: NSObject, ObservableObject {
    nonisolated(unsafe) let captureSession = AVCaptureSession()
    nonisolated(unsafe) private let photoOutput = AVCapturePhotoOutput()
    nonisolated private let sessionQueue = DispatchQueue(label: "com.ysoup.RoutineCamera.camera-session")
    nonisolated(unsafe) private var captureCompletion: ((UIImage?) -> Void)?  // sessionQueue → 델리게이트
    nonisolated(unsafe) private var isConfigured = false                     // sessionQueue 에서만 접근
    private var wantsRunning = false  // 권한 응답이 늦게 와도 이미 닫힌 화면에서 켜지지 않게

    @Published private(set) var authorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
    @Published private(set) var isCapturing = false

    var isAccessDenied: Bool {
        authorizationStatus == .denied || authorizationStatus == .restricted
    }

    func startSession() {
        wantsRunning = true
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        authorizationStatus = status

        switch status {
        case .authorized:
            Log.camera.debug("세션 시작 요청")
            sessionQueue.async { [weak self] in
                guard let self = self else { return }
                self.configureIfNeeded()
                if self.isConfigured && !self.captureSession.isRunning {
                    self.captureSession.startRunning()
                    Log.camera.debug("세션 시작 완료")
                }
            }
        case .notDetermined:
            Log.camera.debug("카메라 권한 요청")
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.authorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
                    if granted && self.wantsRunning {
                        self.startSession()
                    }
                }
            }
        default:
            Log.camera.warning("카메라 권한 없음 - 세션을 시작하지 않음")
        }
    }

    func stopSession() {
        wantsRunning = false
        sessionQueue.async { [weak self] in
            guard let self = self, self.captureSession.isRunning else { return }
            self.captureSession.stopRunning()
            Log.camera.debug("세션 중지 완료")
        }
    }

    /// 촬영. 세션이 돌고 있지 않거나(권한 없음·시작 전) 이미 찍는 중이면 찍지 않는다.
    /// 완료 콜백은 메인에서 불리고, 실패하면 nil 이 온다.
    func capturePhoto(completion: @escaping (UIImage?) -> Void) {
        guard !isCapturing else { return }
        isCapturing = true

        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            guard self.captureSession.isRunning,
                  let connection = self.photoOutput.connection(with: .video),
                  connection.isEnabled, connection.isActive else {
                Log.camera.warning("카메라 연결이 없어 촬영하지 않음")
                DispatchQueue.main.async {
                    self.isCapturing = false
                    completion(nil)
                }
                return
            }

            let settings = AVCapturePhotoSettings()
            settings.maxPhotoDimensions = self.photoOutput.maxPhotoDimensions
            settings.photoQualityPrioritization = .speed
            self.captureCompletion = completion
            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    // sessionQueue 에서만 호출
    nonisolated private func configureIfNeeded() {
        guard !isConfigured else { return }

        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            Log.camera.info("카메라를 찾을 수 없습니다.")
            return
        }

        do {
            let cameraInput = try AVCaptureDeviceInput(device: camera)

            captureSession.beginConfiguration()
            captureSession.sessionPreset = .photo
            let canAttach = captureSession.canAddInput(cameraInput) && captureSession.canAddOutput(photoOutput)
            if canAttach {
                captureSession.addInput(cameraInput)
                captureSession.addOutput(photoOutput)
            }
            captureSession.commitConfiguration()

            guard canAttach else {
                Log.camera.error("카메라 설정 오류: 입력/출력을 연결할 수 없습니다.")
                return
            }

            // 저장할 크기(한 변 2048px)를 만들 수 있는 가장 작은 해상도로 찍는다.
            // 48MP 로 찍으면 한 장을 푸는 데만 수백 MB 가 든다.
            if let dimensions = Self.preferredPhotoDimensions(camera.activeFormat.supportedMaxPhotoDimensions) {
                photoOutput.maxPhotoDimensions = dimensions
            }
            // 셔터를 누르면 바로 찍는다. 기본값(균형)은 누른 뒤 여러 장을 합성하느라 1~2초 걸리는데,
            // 저장은 한 변 2048px 로 줄이므로 그 화질 이득이 남지 않는다.
            photoOutput.maxPhotoQualityPrioritization = .speed
            if photoOutput.isZeroShutterLagSupported {
                photoOutput.isZeroShutterLagEnabled = true
            }
            if photoOutput.isResponsiveCaptureSupported {
                photoOutput.isResponsiveCaptureEnabled = true
                if photoOutput.isFastCapturePrioritizationSupported {
                    photoOutput.isFastCapturePrioritizationEnabled = true
                }
            }
            isConfigured = true
        } catch {
            Log.camera.error("카메라 설정 오류: \(error.localizedDescription)")
        }
    }

    nonisolated private static func preferredPhotoDimensions(_ supported: [CMVideoDimensions]) -> CMVideoDimensions? {
        let sorted = supported.sorted { Int($0.width) * Int($0.height) < Int($1.width) * Int($1.height) }
        let needed = Int32(MealImageResizer.storedSide)
        return sorted.first { min($0.width, $0.height) >= needed } ?? sorted.last
    }
}

// AVFoundation 이 백그라운드 큐에서 부르므로 메인 액터에 묶지 않는다
nonisolated extension CameraManager: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        // 원본 크기로 풀지 않고, 1:1 로 자른 저장용 크기로 바로 만든다
        let image = photo.fileDataRepresentation().flatMap { MealImageResizer.storedSquareImage(from: $0) }
        if image == nil {
            Log.camera.error("촬영 실패: \(error?.localizedDescription ?? "이미지 데이터 없음")")
        }

        let completion = captureCompletion
        captureCompletion = nil
        DispatchQueue.main.async {
            self.isCapturing = false
            completion?(image)
        }
    }
}

// 카메라 프리뷰
struct CameraPreview: UIViewRepresentable {
    let cameraManager: CameraManager

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .black
        view.clipsToBounds = true

        let previewLayer = AVCaptureVideoPreviewLayer(session: cameraManager.captureSession)
        previewLayer.videoGravity = .resizeAspectFill

        view.layer.addSublayer(previewLayer)

        // 세션은 CustomCameraView에서 관리하므로 여기서 시작하지 않음

        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        if let previewLayer = uiView.layer.sublayers?.first as? AVCaptureVideoPreviewLayer {
            DispatchQueue.main.async {
                // 정사각형 뷰에 맞춰서 프리뷰 레이어를 설정
                // resizeAspectFill을 사용하여 캡처와 동일한 중앙 크롭 효과
                previewLayer.frame = uiView.bounds
            }
        }
    }
}

// ImagePicker wrapper for UIImagePickerController (사진 보관함용)
struct ImagePicker: UIViewControllerRepresentable {
    @Binding var selectedImage: UIImage?
    let sourceType: UIImagePickerController.SourceType
    @Environment(\.presentationMode) var presentationMode

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.delegate = context.coordinator
        picker.sourceType = sourceType
        picker.allowsEditing = false  // 까만 화면 방지를 위해 비활성화
        picker.modalPresentationStyle = .fullScreen

        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: ImagePicker

        init(_ parent: ImagePicker) {
            self.parent = parent
        }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey : Any]) {
            if let originalImage = info[.originalImage] as? UIImage {
                // 정사각형으로 자르고 저장용 크기로 줄인다 — 앨범 원본(48MP 까지)을 푸는 일이라 메인 밖에서.
                // 시트는 CameraPickerView 가 selectedImage 변화를 받아 한 번만 닫는다.
                let parent = parent
                Task {
                    let cutout = MealCutout.style
                    parent.selectedImage = await Task.detached(priority: .userInitiated) {
                        let square = MealImageResizer.squareImage(originalImage)
                        // 배경 지우기(플러스) — 음식을 못 찾으면 원본 그대로
                        guard let cutout else { return square }
                        return MealCutout.apply(to: square, style: cutout) ?? square
                    }.value
                }
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.presentationMode.wrappedValue.dismiss()
        }
    }
}

// 음식 태그 표시 뷰
