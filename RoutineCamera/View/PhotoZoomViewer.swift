//
//  PhotoZoomViewer.swift
//  세끼
//
//  사진을 크게 본다 — 기록 화면의 사진을 두 손가락으로 벌리면 전체 화면으로 열린다.
//  여기서는 벌려 키우고, 끌어 옮기고, 두 번 탭하면 두 배 ↔ 처음 크기.
//
//  확대 · 끌기는 `UIScrollView` 에 맡긴다. 기록 화면의 사진은 옆으로 넘기는 페이지 안에 있어서
//  그 자리에서 키우면 끄는 손짓이 '다음 사진' 과 싸운다 — 그래서 크게 보기는 따로 연다.
//

import SwiftUI
import UIKit

/// 크게 볼 사진 한 장. `fullScreenCover(item:)` 에 쓴다.
struct ZoomPhoto: Identifiable {
    let id = UUID()
    let data: Data
}

struct PhotoZoomViewer: View {
    let photo: ZoomPhoto
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            if let image = UIImage(data: photo.data) {
                ZoomableImage(image: image)
                    .ignoresSafeArea()
                    .accessibilityLabel(Text("크게 본 사진"))
            }
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(.black.opacity(0.45), in: Circle())
            }
            .padding(16)
            .accessibilityLabel(Text("닫기"))
        }
        .statusBarHidden()
    }
}

/// 벌려 키우고 끌어 옮기는 사진. 두 번 탭하면 두 배 ↔ 맞춤.
private struct ZoomableImage: UIViewRepresentable {
    let image: UIImage

    func makeUIView(context: Context) -> UIScrollView {
        let scroll = UIScrollView()
        scroll.delegate = context.coordinator
        scroll.minimumZoomScale = 1
        scroll.maximumZoomScale = 5
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.backgroundColor = .clear

        let imageView = UIImageView(image: image)
        imageView.contentMode = .scaleAspectFit
        imageView.isUserInteractionEnabled = true
        scroll.addSubview(imageView)
        context.coordinator.imageView = imageView

        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.doubleTapped(_:)))
        doubleTap.numberOfTapsRequired = 2
        scroll.addGestureRecognizer(doubleTap)
        return scroll
    }

    func updateUIView(_ scroll: UIScrollView, context: Context) {
        // 화면 크기가 정해진 뒤(돌리기 포함) 사진을 화면에 맞춘다
        DispatchQueue.main.async { context.coordinator.fit(in: scroll) }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        weak var imageView: UIImageView?
        private var fittedSize: CGSize = .zero

        /// 맞춤 크기로 놓는다. 화면 크기가 그대로면 키운 상태를 건드리지 않는다.
        func fit(in scroll: UIScrollView) {
            guard let imageView, let image = imageView.image, scroll.bounds.size != fittedSize,
                  scroll.bounds.width > 0, image.size.width > 0 else { return }
            fittedSize = scroll.bounds.size
            scroll.zoomScale = 1
            let ratio = min(scroll.bounds.width / image.size.width, scroll.bounds.height / image.size.height)
            imageView.frame = CGRect(origin: .zero, size: CGSize(width: image.size.width * ratio,
                                                                 height: image.size.height * ratio))
            scroll.contentSize = imageView.frame.size
            center(in: scroll)
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

        func scrollViewDidZoom(_ scrollView: UIScrollView) { center(in: scrollView) }

        /// 사진이 화면보다 작을 때 가운데에 둔다.
        private func center(in scroll: UIScrollView) {
            guard let imageView else { return }
            let x = max(0, (scroll.bounds.width - imageView.frame.width) / 2)
            let y = max(0, (scroll.bounds.height - imageView.frame.height) / 2)
            scroll.contentInset = UIEdgeInsets(top: y, left: x, bottom: y, right: x)
        }

        @objc func doubleTapped(_ tap: UITapGestureRecognizer) {
            guard let scroll = tap.view as? UIScrollView, let imageView else { return }
            if scroll.zoomScale > 1 {
                scroll.setZoomScale(1, animated: true)
            } else {
                // 누른 자리를 두 배로
                let point = tap.location(in: imageView)
                let size = CGSize(width: scroll.bounds.width / 2, height: scroll.bounds.height / 2)
                scroll.zoom(to: CGRect(origin: CGPoint(x: point.x - size.width / 2, y: point.y - size.height / 2),
                                       size: size), animated: true)
            }
        }
    }
}
