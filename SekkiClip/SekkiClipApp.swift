//
//  SekkiClipApp.swift
//  SekkiClip
//
//  초대 링크를 누르면 앱 없이 열린다. 첫 끼를 찍어 두면 앱을 받았을 때 그대로 기록된다 (→ ClipInvite.swift).
//

import StoreKit
import SwiftUI

@main
struct SekkiClipApp: App {
    @State private var invite: ClipInvite?

    var body: some Scene {
        WindowGroup {
            ClipView(invite: invite)
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { open($0.webpageURL) }
                .onOpenURL { open($0) }
        }
    }

    private func open(_ url: URL?) {
        guard let found = ClipInvite(url: url) else { return }
        invite = found
        ClipHandoff().keep(found)
    }
}

struct ClipView: View {
    let invite: ClipInvite?
    @State var photo: UIImage?
    @State private var showsCamera = false
    @State private var showsStore = false

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Text("세끼에 초대받았어요")
                    .font(.title.bold())
                if let code = invite?.code {
                    Text(verbatim: code)
                        .font(.title3.monospaced().bold())
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(Text("초대 코드") + Text(verbatim: " " + code))
                }
                meal
                Text(photo == nil ? "첫 끼를 찍어 두면 앱을 받았을 때 그대로 기록돼요." : "담아 뒀어요. 앱을 받으면 이 사진과 초대 코드가 들어 있어요.")
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 480)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 12) {
                if photo == nil {
                    action("첫 끼 찍기", systemImage: "camera.fill") { showsCamera = true }
                        .buttonStyle(.borderedProminent)
                    action("앱 받기", systemImage: "arrow.down.circle") { showsStore = true }
                        .buttonStyle(.bordered)
                } else {
                    action("앱 받기", systemImage: "arrow.down.circle") { showsStore = true }
                        .buttonStyle(.borderedProminent)
                    action("다시 찍기", systemImage: "camera") { showsCamera = true }
                        .buttonStyle(.bordered)
                }
            }
            .controlSize(.large)
            .frame(maxWidth: 480)
            .padding(24)
        }
        .fullScreenCover(isPresented: $showsCamera) {
            ClipCamera { image in
                showsCamera = false
                guard let image, let data = image.jpegData(compressionQuality: 0.85), ClipHandoff().keep(photo: data) else { return }
                photo = image
            }
            .ignoresSafeArea()
        }
        .appStoreOverlay(isPresented: $showsStore) { SKOverlay.AppClipConfiguration(position: .bottom) }
    }

    @ViewBuilder private var meal: some View {
        if let photo {
            Image(uiImage: photo)
                .resizable().scaledToFill()
                .frame(width: 280, height: 280)
                .clipShape(.rect(cornerRadius: 24))
                .accessibilityLabel(Text("첫 끼 사진"))
        } else {
            Image(systemName: "fork.knife")
                .font(.system(size: 72, weight: .medium))
                .foregroundStyle(.tint)
                .frame(width: 180, height: 180)
                .background(.tint.opacity(0.12), in: .circle)
                .accessibilityHidden(true)
        }
    }

    private func action(_ title: LocalizedStringKey, systemImage: String, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Label(title, systemImage: systemImage).fontWeight(.semibold).frame(maxWidth: .infinity)
        }
    }
}

/// 시스템 카메라. 긴 변 2048 로 줄여 돌려준다. 카메라가 없으면 앨범을 연다.
private struct ClipCamera: UIViewControllerRepresentable {
    let done: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let done: (UIImage?) -> Void
        init(done: @escaping (UIImage?) -> Void) { self.done = done }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            guard let image = info[.originalImage] as? UIImage else { return done(nil) }
            let scale = min(1, 2048 / max(image.size.width, image.size.height))
            done(image.preparingThumbnail(of: CGSize(width: image.size.width * scale, height: image.size.height * scale)) ?? image)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { done(nil) }
    }
}
