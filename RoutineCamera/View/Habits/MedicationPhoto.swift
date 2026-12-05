//
//  MedicationPhoto.swift
//  RoutineCamera
//
//  약 사진 (피드백 "사진촬영에 식사와 간식 외에 복용약 항목이 있으면", 2026-12-05).
//  홈의 약 줄에서 사진을 찍으면 그 약을 먹은 것으로 남고, 줄에 작은 사진이 붙는다.
//  사진은 날 · 약마다 한 장, 이 기기에만 둔다 (iCloud 백업 · 친구 공유에는 올리지 않는다).
//

import SwiftUI
import Combine
import CoreLocation
import RoutineCameraCore
import os

/// 약 사진을 두는 곳. 파일 이름은 "날짜_약아이디.jpg"
final class MedicationPhotoStore: ObservableObject {
    static let shared = MedicationPhotoStore()

    /// 사진이 바뀔 때마다 올라간다 — 줄의 작은 사진을 다시 읽게
    @Published private(set) var revision = 0

    private let directory: URL?
    private let thumbnails = NSCache<NSString, UIImage>()

    private init() {
        let fileManager = FileManager.default
        // 끼니 사진과 같은 App Group 에 둔다
        let base = fileManager.containerURL(forSecurityApplicationGroupIdentifier: AppGroup.identifier)
            ?? fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        directory = base?.appendingPathComponent("MedicationPhotos", isDirectory: true)
    }

    private func url(stampID: String, date: Date) -> URL? {
        // 아이디에서 파일 이름에 쓸 글자만 남긴다
        let slot = stampID.filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        guard !slot.isEmpty else { return nil }
        return directory?.appendingPathComponent("\(DayKey.string(from: date))_\(slot).jpg")
    }

    func hasPhoto(stampID: String, date: Date) -> Bool {
        url(stampID: stampID, date: date).map { FileManager.default.fileExists(atPath: $0.path) } ?? false
    }

    func image(stampID: String, date: Date) -> UIImage? {
        url(stampID: stampID, date: date).flatMap { UIImage(contentsOfFile: $0.path) }
    }

    /// 줄에 붙일 작은 사진
    func thumbnail(stampID: String, date: Date) -> UIImage? {
        guard let url = url(stampID: stampID, date: date) else { return nil }
        let key = url.lastPathComponent as NSString
        if let cached = thumbnails.object(forKey: key) { return cached }
        guard let small = UIImage(contentsOfFile: url.path)?.preparingThumbnail(of: CGSize(width: 160, height: 160)) else { return nil }
        thumbnails.setObject(small, forKey: key)
        return small
    }

    @discardableResult
    func save(_ image: UIImage, stampID: String, date: Date) -> Bool {
        guard let url = url(stampID: stampID, date: date), let directory,
              let data = image.jpegData(compressionQuality: 0.8) else { return false }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        } catch {
            Log.store.error("약 사진을 저장하지 못함: \(error.localizedDescription)")
            return false
        }
        thumbnails.removeObject(forKey: url.lastPathComponent as NSString)
        revision += 1
        return true
    }

    func remove(stampID: String, date: Date) {
        guard let url = url(stampID: stampID, date: date), FileManager.default.fileExists(atPath: url.path) else { return }
        try? FileManager.default.removeItem(at: url)
        thumbnails.removeObject(forKey: url.lastPathComponent as NSString)
        revision += 1
    }
}

/// 약 사진 찍기: 카메라 또는 사진앨범. 사진을 고르면 저장하고 그 약을 먹은 것으로 남긴다
struct MedicationCameraSheet: View {
    let pill: Stamp
    let date: Date
    @Environment(\.dismiss) private var dismiss
    @State private var selectedImage: UIImage?
    @State private var capturedLocation: CLLocation?
    @State private var capturedStampBacking: Data?
    // 시뮬레이터 · Mac 에는 카메라가 없다
    @State private var usesLibrary = Platform.isMac

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !Platform.isMac {
                    Picker(selection: $usesLibrary) {
                        Text("카메라").tag(false)
                        Text("사진앨범").tag(true)
                    } label: {
                        EmptyView()
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
                if usesLibrary {
                    ImagePicker(selectedImage: $selectedImage, sourceType: .photoLibrary)
                } else {
                    // 찍은 날이 오늘이 아니면 그 날로 도장을 새긴다
                    CustomCameraView(selectedImage: $selectedImage, capturedLocation: $capturedLocation,
                                     capturedStampBacking: $capturedStampBacking, isActive: true,
                                     stampDate: Calendar.current.isDateInToday(date) ? nil : date)
                }
            }
            .navigationTitle("\(pill.symbol) \(pill.displayName)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "취소"), role: .cancel) { dismiss() }
                }
            }
        }
        .onChange(of: selectedImage) { _, image in
            guard let image else { return }
            if MedicationPhotoStore.shared.save(image, stampID: pill.id, date: date) {
                HabitStore.shared.setStamp(id: pill.id, on: true, date: date)
            }
            dismiss()
        }
    }
}

/// 찍어 둔 약 사진 크게 보기 — 다시 찍거나 지운다
struct MedicationPhotoViewer: View {
    let pill: Stamp
    let date: Date
    let retake: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                if let image = MedicationPhotoStore.shared.image(stampID: pill.id, date: date) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                        .accessibilityLabel(Text("약 사진", comment: "Accessibility label and title: photo of the medication taken"))
                }
                HStack(spacing: 12) {
                    Button {
                        dismiss()
                        retake()
                    } label: {
                        Label(String(localized: "다시 찍기"), systemImage: "camera")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    Button(role: .destructive) {
                        MedicationPhotoStore.shared.remove(stampID: pill.id, date: date)
                        dismiss()
                    } label: {
                        Label(String(localized: "사진 삭제"), systemImage: "trash")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
                .controlSize(.large)
                Spacer(minLength: 0)
            }
            .padding(16)
            .navigationTitle("\(pill.symbol) \(pill.displayName)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "닫기")) { dismiss() }
                }
            }
        }
    }
}

/// 약 줄 오른쪽의 사진 단추: 사진이 없으면 카메라, 있으면 작은 사진
struct MedicationPhotoButton: View {
    let pill: Stamp
    let date: Date
    @ObservedObject private var photos = MedicationPhotoStore.shared
    @State private var showingCamera = false
    @State private var showingViewer = false

    var body: some View {
        let thumbnail = photos.thumbnail(stampID: pill.id, date: date)
        Button {
            if thumbnail == nil { showingCamera = true } else { showingViewer = true }
        } label: {
            Group {
                if let thumbnail {
                    Image(uiImage: thumbnail)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                } else {
                    Image(systemName: "camera")
                        .font(.title3)
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 44, height: 44)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color(.tertiarySystemBackground)))
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(thumbnail == nil
                            ? Text("약 사진 찍기", comment: "Button: take a photo of the medication being taken")
                            : Text("약 사진", comment: "Accessibility label and title: photo of the medication taken"))
        .fullScreenCover(isPresented: $showingCamera) {
            MedicationCameraSheet(pill: pill, date: date)
        }
        .sheet(isPresented: $showingViewer) {
            MedicationPhotoViewer(pill: pill, date: date) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { showingCamera = true }
            }
            .presentationDetents([.large])
        }
    }
}
