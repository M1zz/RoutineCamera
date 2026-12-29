//
//  PhotoDetailView.swift
//  RoutineCamera
//

import SwiftUI
import CoreLocation
import LeeoKit
import RoutineCameraCore
import AVFoundation
import Photos
import os

struct PhotoDetailView: View {
    let date: Date
    let mealType: MealType
    let mealRecord: MealRecord?
    @ObservedObject var mealStore: MealRecordStore
    @Environment(\.foldLayout) private var fold
    // 모달(sheet)로 열 땐 자체 NavigationView로 감싸고, 네비게이션 스택에 push할 땐 감싸지 않는다.
    var embedInNavigation: Bool = true
    @Environment(\.dismiss) var dismiss

    @State private var currentPage = 0 // 0: 식전, 1: 식후
    @State private var showingMemoEditor = false
    @State private var showingDateTimeEditor = false
    @State private var showingDeleteAlert = false
    @State private var showingStickerPaywall = false
    /// 크게 보는 사진 — 사진을 두 손가락으로 벌리면 연다(`PhotoZoomViewer`)
    @State private var zoomPhoto: ZoomPhoto?
    /// 사진을 고르는 화면을 띄우는 요청 — 어느 칸에, 채우는지 · 바꾸는지 · 한 장 더인지
    struct PhotoPickerRequest: Identifiable {
        let id = UUID()
        let type: MealPhotoView.PhotoType
        let target: CameraPickerView.Target
    }
    @State private var photoPicker: PhotoPickerRequest?
    @State private var showingRemoveExtraAlert = false
    @State private var showingSaveSuccessAlert = false
    @State private var showingSaveErrorAlert = false
    @State private var analyzingFood = false // 식단 분석 중
    @State private var analysisResult: FoodAnalysisResult? = nil // 분석 결과
    @State private var showingAnalysisResult = false // 결과 표시
    /// 마지막 분석을 하기 전의 분석. "되돌리기" 가 이것으로 돌아간다 (없으면 분석이 없던 상태로).
    @State private var analysisBeforeLast: VisionAnalysisData?
    @State private var showFullAnalysis = false // 전체 분석 보기
    @State private var feedbacks: [MealFeedback] = [] // 받은 피드백 목록
    @State private var isLoadingFeedbacks = false // 피드백 로딩 중

    // 화면에 그릴 때 푸는 사진의 긴 변 (예전에 저장된 48MP 사진을 원본 크기로 풀면 한 장에 수백 MB)
    static let displayMaxPixel: CGFloat = 1600
    /// Mac 에서 사진과 그 아래 정보가 서는 단의 폭
    static let macColumnWidth: CGFloat = 560

    // "식후 사진 없이 마치기"처럼 이 화면에서 기록을 바꾸면 바로 보이도록, 넘겨받은 값보다 저장소의 최신 기록을 우선한다
    private var currentRecord: MealRecord? {
        mealStore.getMeals(for: date)[mealType] ?? mealRecord
    }

    @ViewBuilder
    private var detailBody: some View {
          // 메모·음식 태그·응원이 길어도 아래가 잘리지 않게 전체를 스크롤한다
          ScrollView {
            VStack(spacing: 0) {
                if let record = currentRecord {
                    // 사진 영역 — 정사각형 높이로 고정 (아래 정보가 많아도 사진이 찌그러지지 않게)
                    Group {
                        if !showsAfterPage && record.extraImageData.isEmpty {
                            // 사진 한 장 (운동 기록 · 식후 사진을 쓰지 않는 설정)
                            beforePhotoPage(record, isOnlyMainPhoto: true)
                        } else {
                            // 옆으로 넘겨 본다: 식전 → 식후 → 더 남긴 사진
                            TabView(selection: $currentPage) {
                                beforePhotoPage(record, isOnlyMainPhoto: !showsAfterPage)
                                    .tag(0)
                                if showsAfterPage {
                                    afterPhotoPage(record)
                                        .tag(1)
                                }
                                ForEach(Array(record.extraImageData.enumerated()), id: \.offset) { position, data in
                                    stickerPhoto(id: "\(record.id)-extra-\(position)", data: data)
                                        .tag(Self.firstExtraPage + position)
                                        .accessibilityLabel(Text("추가 사진 \(position + 1)"))
                                }
                            }
                            .tabViewStyle(.page)
                            .indexViewStyle(.page(backgroundDisplayMode: .always))
                            // 목록 썸네일(식후가 있으면 식후)과 같은 사진에서 연다 — 누르자마자 다른 사진이 뜨지 않게
                            .onAppear {
                                if showsAfterPage, record.afterImageData != nil, currentPage == 0 { currentPage = 1 }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: Platform.isMac ? Self.macColumnWidth : fold.appWidth)

                    // 정보 영역
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(spacing: 8) {
                            // 운동 모드에서는 저장 슬롯(아침/점심/…) 대신 "운동"으로 표시
                            let isExercise = SettingsManager.shared.albumType == .exercise
                            Image(systemName: isExercise ? "figure.run" : mealType.symbolName)
                                .foregroundColor(isExercise ? .greens : mealType.symbolColor)
                                .scaledFont(size: 24)
                            Text(isExercise ? String(localized: "slot.workout", defaultValue: "운동", comment: "Slot label in workout mode") : mealType.displayName)
                                .scaledFont(size: 24, weight: .bold)
                                .lineLimit(1)
                            // 식단 모드 + 식후 사진을 쓸 때만 식전/식후 표시
                            if currentPage >= Self.firstExtraPage {
                                Text("추가 사진 \(currentPage - Self.firstExtraPage + 1)")
                                    .scaledFont(size: 18, weight: .medium)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            } else if !isExercise && SettingsManager.shared.useAfterPhoto {
                                Text(currentPage == 0 ? "식전" : "식후")
                                    .scaledFont(size: 18, weight: .medium)
                                    .foregroundColor(.secondary)
                            }
                            Spacer(minLength: 8)

                            // 실제 기록 시각 (잘리지 않게 고정 폭)
                            if let captured = record.capturedAt {
                                Text(timeFormatter.string(from: captured))
                                    .scaledFont(size: 15, weight: .medium)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                        }

                        if let place = record.place {
                                placeRow(place)
                        }

                        // 밥 먹는 데 걸린 시간 — 천천히 먹는 습관을 위해 (식단만)
                        if SettingsManager.shared.albumType == .diet {
                            MealPaceRow(record: record)
                        }

                        // 얼마나 먹었나요 — 열량 대신 양으로 스스로 조절한다 (식단만)
                        if SettingsManager.shared.albumType == .diet {
                            // 글이 긴 언어는 한 줄에 못 든다 — 그때는 버튼 글자를 꺾지 않고 물음 아래로 내린다
                            let question = Text("얼마나 먹었나요", comment: "Label: how much of this meal was eaten")
                                .scaledFont(size: 14, weight: .semibold)
                                .foregroundColor(.secondary)
                            let picker = PortionPicker(portion: record.portion) { portion in
                                mealStore.updatePortion(date: date, mealType: mealType, portion: portion)
                            }
                            ViewThatFits(in: .horizontal) {
                                HStack {
                                    question.lineLimit(1)
                                    Spacer()
                                    picker
                                }
                                VStack(alignment: .leading, spacing: 8) {
                                    question
                                    picker
                                }
                            }
                        }

                        // 열량 — 켠 사람만. 평소보다 열량이 높은 끼니 · 간식을 대략 적어 둔다 (식단만)
                        if SettingsManager.shared.albumType == .diet, SettingsManager.shared.recordCalories {
                            HStack {
                                Text("열량", comment: "Label: rough calories of this meal")
                                    .scaledFont(size: 14, weight: .semibold)
                                    .foregroundColor(.secondary)
                                Spacer()
                                CalorieNoteButton(calories: record.calories, recall: {
                                    // 미리 써 보기(calories.recall)를 켠 사람만. 정식으로 낼 때 Pro 에 둔다
                                    LeeoPreview.isOn("calories.recall")
                                        ? MealRecord.recalledCalories(for: record, in: mealStore.records) : nil
                                }) { calories in
                                    mealStore.updateCalories(date: date, mealType: mealType, calories: calories)
                                }
                            }
                        }

                        if let memo = record.memo, !memo.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("메모")
                                    .scaledFont(size: 14, weight: .semibold)
                                    .foregroundColor(.secondary)
                                Text(memo)
                                    .scaledFont(size: 16)
                            }
                        }

                        // Vision 분석 결과 표시 (식단 모드일 때만)
                        if SettingsManager.shared.albumType == .diet {
                            if let analysis = record.visionAnalysis {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Text("식단 분석")
                                            .scaledFont(size: 14, weight: .semibold)
                                            .foregroundColor(.secondary)
                                        Spacer()
                                        // 되돌리기 · 다시 분석하기 (식전 사진만 — 기기 안에서 무료로 분석)
                                        if currentPage == 0 {
                                            Button(action: undoAnalysis) {
                                                Label("되돌리기", systemImage: "arrow.uturn.backward")
                                                    .scaledFont(size: 13)
                                                    .foregroundColor(.accentColor)
                                            }
                                            .disabled(analyzingFood)
                                            .padding(.trailing, 8)
                                            Button(action: {
                                                analyzeFoodWithVision()
                                            }) {
                                                HStack(spacing: 4) {
                                                    if analyzingFood {
                                                        ProgressView()
                                                            .scaleEffect(0.7)
                                                    } else {
                                                        Image(systemName: "arrow.clockwise")
                                                            .scaledFont(size: 12)
                                                    }
                                                    Text(analyzingFood ? "분석 중" : "다시 분석")
                                                        .scaledFont(size: 13)
                                                }
                                                .foregroundColor(.accentColor)
                                            }
                                            .disabled(analyzingFood)
                                        }
                                        // 식후 사진은 분석하지 않는다
                                        if currentPage == 1 {
                                            Text("(식후 사진)")
                                                .font(.caption)
                                                .foregroundColor(.secondary)
                                        }
                                    }

                                    // 음식 태그 표시
                                    if !analysis.foodItems.isEmpty {
                                        FoodTagsView(
                                            foodItems: analysis.foodItems,
                                            description: analysis.description,
                                            showFullAnalysis: $showFullAnalysis
                                        )
                                    }
                                }
                            } else if (record.beforeImageData != nil || record.afterImageData != nil) && currentPage == 0 {
                                // 식전 사진만 분석 가능
                                let buttonText: LocalizedStringKey = analyzingFood ? "분석 중..." : "식단 분석하기"

                                Button(action: {
                                    analyzeFoodWithVision()
                                }) {
                                    HStack {
                                        if analyzingFood {
                                            ProgressView()
                                                .scaleEffect(0.8)
                                        } else {
                                            Image(systemName: "sparkles")
                                        }
                                        Text(buttonText)
                                    }
                                    .scaledFont(size: 16)
                                    .foregroundColor(.accentColor)
                                }
                                .disabled(analyzingFood)
                            } else if currentPage == 1 {
                                // 식후 사진 안내
                                Text("식후 사진은 분석할 수 없습니다")
                                    .scaledFont(size: 14)
                                    .foregroundColor(.secondary)
                                    .padding(.vertical, 8)
                            }
                        }

                        // 식단 모드이고 사진이 1장만 있을 때 토글 표시 (식후를 쓸 때만 의미가 있다)
                        if SettingsManager.shared.albumType == .diet && SettingsManager.shared.useAfterPhoto {
                            let photoCount = (record.beforeImageData != nil ? 1 : 0) + (record.afterImageData != nil ? 1 : 0)
                            // "다 먹음"으로 마친 식사엔 알림 뱃지 자체가 없으므로 토글도 필요 없다
                            if photoCount == 1 && !record.ateAll {
                                Divider()
                                    .padding(.vertical, 8)

                                Toggle("식전/식후 사진 알림 가리기", isOn: Binding(
                                    get: { record.hidePhotoCountBadge },
                                    set: { newValue in
                                        mealStore.updateHidePhotoCountBadge(date: date, mealType: mealType, hide: newValue)
                                    }
                                ))
                                .scaledFont(size: 16)

                                Text("이 식사의 빨간색 1 알림을 표시하지 않습니다.")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }

                        // 피드백 섹션 — 받은 응원이 있을 때만 선다
                        if !feedbacks.isEmpty {
                            Divider()
                                .padding(.vertical, 8)

                            VStack(alignment: .leading, spacing: 16) {
                                HStack {
                                    Text("피드백")
                                        .scaledFont(size: 14, weight: .semibold)
                                        .foregroundColor(.secondary)
                                    Spacer()
                                    if isLoadingFeedbacks {
                                        ProgressView()
                                            .scaleEffect(0.7)
                                    }
                                }

                                // 이 끼니에 달린 응원 전부 — 이모지 반응은 위에 모이고 글은 시간순으로 쌓인다
                                FeedbackThreadView(
                                    feedbacks: feedbacks,
                                    myUserId: FriendManager.shared.myUserId,
                                    isLoading: isLoadingFeedbacks
                                )
                            }
                        }
                    }
                    .padding()
                    .background(Color(.systemBackground))
                }
            }
            // Mac 의 넓은 창에서 사진이 창 폭만큼 커지지 않게 가운데 한 단으로
            .macReadableColumn(Self.macColumnWidth)
          }
            .navigationTitle(dateFormatter.string(from: date))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if embedInNavigation {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("닫기", systemImage: "xmark") {
                            dismiss()
                        }
                    }
                }

                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button(action: {
                            saveCurrentPhotoToAlbum()
                        }) {
                            Label("사진앱에 저장", systemImage: "arrow.down.circle")
                        }

                        // 이 끼니를 여울 타임라인의 한 순간으로 (여울은 아이폰 · 아이패드에서 넘겨받는다)
                        #if !targetEnvironment(macCatalyst)
                        Button(action: keepInYeoul) {
                            Label("여울에 남기기", systemImage: "arrow.up.forward.app")
                        }
                        #endif

                        photoMenuItems

                        Button(action: {
                            showingMemoEditor = true
                        }) {
                            Label("메모 작성", systemImage: "note.text")
                        }

                        Button(action: {
                            showingDateTimeEditor = true
                        }) {
                            Label("날짜·시간 바꾸기", systemImage: "calendar.badge.clock")
                        }

                        Button(role: .destructive, action: {
                            showingDeleteAlert = true
                        }) {
                            Label("사진 삭제", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .scaledFont(size: 20)
                    }
                    .accessibilityLabel("더 보기")
                }
            }
    }

    // MARK: - 사진 칸

    /// 식전 · 식후를 넘겨 보는지 (식단 + 식후 사진을 쓰는 설정). 아니면 먼저 남긴 사진은 한 장이다
    private var showsAfterPage: Bool {
        SettingsManager.shared.albumType == .diet && SettingsManager.shared.useAfterPhoto
    }

    /// 더 남긴 사진의 첫 쪽 번호 (0: 식전, 1: 식후 — 식후를 쓰지 않아도 번호는 비워 둔다)
    static let firstExtraPage = 2

    /// 그 쪽의 사진 (비어 있으면 nil)
    private func photoData(onPage page: Int, of record: MealRecord) -> Data? {
        if page >= Self.firstExtraPage {
            let position = page - Self.firstExtraPage
            return record.extraImageData.indices.contains(position) ? record.extraImageData[position] : nil
        }
        return showsAfterPage && page == 1 ? record.afterImageData : record.beforeImageData
    }

    private func openPhotoPicker(_ type: MealPhotoView.PhotoType, target: CameraPickerView.Target = .slot) {
        photoPicker = PhotoPickerRequest(type: type, target: target)
    }

    /// 사진 한 장 — 탭하면 스티커처럼 (세끼 플러스)
    private func stickerPhoto(id: String, data: Data) -> some View {
        MealStickerTapPhoto(id: id, data: data, maxPixel: Self.displayMaxPixel) { showingStickerPaywall = true }
            // 벌리면 크게 보기 — 탭은 스티커, 옆으로 끌기는 다음 사진이라 벌리기만 쓴다
            .simultaneousGesture(
                MagnifyGesture().onChanged { value in
                    if value.magnification > 1.08, zoomPhoto == nil { zoomPhoto = ZoomPhoto(data: data) }
                }
            )
            .accessibilityAction(named: Text("크게 보기")) { zoomPhoto = ZoomPhoto(data: data) }
    }

    /// 먼저 남긴 사진 (식전). isOnlyMainPhoto 면 식전 · 식후 구분 없이 "기록 사진" 으로 읽는다
    @ViewBuilder
    private func beforePhotoPage(_ record: MealRecord, isOnlyMainPhoto: Bool) -> some View {
        if let beforeData = record.beforeImageData {
            // 메인 밖에서 풀고 기억해 둔다 (상태가 바뀔 때마다 큰 사진을 다시 풀지 않게)
            stickerPhoto(id: "\(record.id)-before", data: beforeData)
                .accessibilityLabel(isOnlyMainPhoto ? Text("\(mealType.displayName) 기록 사진") : Text("식전 사진"))
        } else {
            VStack(spacing: 12) {
                Image(systemName: "photo")
                    .font(.system(size: 60))
                    .foregroundColor(.gray)
                    .accessibilityHidden(true)
                Text(isOnlyMainPhoto ? "사진 없음" : "식전 사진 없음")
                    .scaledFont(size: 18)
                    .foregroundColor(.secondary)
                Text("탭하여 사진 추가")
                    .scaledFont(size: 14)
                    .foregroundColor(.accentColor)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemGray6))
            .addPhotoTap { openPhotoPicker(.before) }
        }
    }

    @ViewBuilder
    private func afterPhotoPage(_ record: MealRecord) -> some View {
        if let afterData = record.afterImageData {
            // 메인 밖에서 풀고 기억해 둔다 (상태가 바뀔 때마다 큰 사진을 다시 풀지 않게)
            stickerPhoto(id: "\(record.id)-after", data: afterData)
                .accessibilityLabel("식후 사진")
        } else if record.ateAll {
            // 식후 사진 없이 "다 먹음"으로 마친 식사 — 비어 있다고 재촉하지 않는다
            VStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 60))
                    .foregroundColor(.greens)
                    .accessibilityHidden(true)
                Text("식후 사진 없이 마쳤어요")
                    .scaledFont(size: 18)
                    .foregroundColor(.secondary)
                Text("탭하여 식후 사진 추가")
                    .scaledFont(size: 14)
                    .foregroundColor(.accentColor)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemGray6))
            .addPhotoTap { openPhotoPicker(.after) }
        } else {
            VStack(spacing: 12) {
                Image(systemName: "photo")
                    .font(.system(size: 60))
                    .foregroundColor(.gray)
                    .accessibilityHidden(true)
                Text("식후 사진 없음")
                    .scaledFont(size: 18)
                    .foregroundColor(.secondary)
                Text("탭하여 사진 추가")
                    .scaledFont(size: 14)
                    .foregroundColor(.accentColor)

                // 식후는 찍지 않고 이 식사를 마치고 싶을 때
                if record.beforeImageData != nil {
                    Button(action: finishWithoutAfterPhoto) {
                        Label("식후 사진 없이 마치기", systemImage: "checkmark.circle")
                            .scaledFont(size: 15, weight: .semibold)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(Capsule().fill(Color(.systemBackground)))
                    }
                    .padding(.top, 8)
                    // 칸 전체가 '사진 추가' 버튼으로 읽히므로, 이 버튼은 그 칸의 동작으로 옮긴다
                    .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemGray6))
            .addPhotoTap { openPhotoPicker(.after) }
            .accessibilityActions {
                if record.beforeImageData != nil {
                    Button("식후 사진 없이 마치기", action: finishWithoutAfterPhoto)
                }
            }
        }
    }

    /// 사진을 더하고 바꾸고 지우는 메뉴 항목. 보고 있는 쪽에 따라 달라진다:
    /// 빈 칸이면 그 칸을 채우고, 사진이 있으면 "한 장 더" 와 "이 사진 바꾸기"(더 남긴 사진이면 "이 사진 지우기").
    /// 예전의 "사진 추가/교체" 하나는 사진이 있으면 늘 바꾸기만 해서 두 장째를 넣을 길이 없었다 (피드백, 2026-12-06).
    @ViewBuilder
    private var photoMenuItems: some View {
        if let record = currentRecord {
            let onExtraPage = currentPage >= Self.firstExtraPage
            if photoData(onPage: currentPage, of: record) == nil && !onExtraPage {
                Button {
                    openPhotoPicker(showsAfterPage && currentPage == 1 ? .after : .before)
                } label: {
                    Label("사진 추가", systemImage: "photo.badge.plus")
                }
            } else {
                Button {
                    openPhotoPicker(.before, target: .extra)
                } label: {
                    Label("사진 추가", systemImage: "photo.badge.plus")
                }
                .disabled(!record.canAddExtraPhoto)

                if onExtraPage {
                    Button(role: .destructive) {
                        showingRemoveExtraAlert = true
                    } label: {
                        Label("이 사진 지우기", systemImage: "minus.circle")
                    }
                } else {
                    Button {
                        openPhotoPicker(showsAfterPage && currentPage == 1 ? .after : .before, target: .fixedSlot)
                    } label: {
                        Label("이 사진 바꾸기", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
            }
        }
    }

    /// 보고 있는 더 남긴 사진을 지운다
    private func removeCurrentExtraPhoto() {
        guard currentPage >= Self.firstExtraPage else { return }
        mealStore.removeExtraPhoto(date: date, mealType: mealType, at: currentPage - Self.firstExtraPage)
    }

    /// 더 남긴 사진 수가 바뀌면 보는 쪽을 맞춘다: 더했으면 새 사진으로, 마지막 사진을 지웠으면 그 앞 사진으로
    private func extraPhotoCountChanged(from old: Int, to new: Int) {
        if new > old {
            currentPage = Self.firstExtraPage + new - 1
        } else if currentPage >= Self.firstExtraPage + new {
            if new > 0 {
                currentPage = Self.firstExtraPage + new - 1
            } else {
                currentPage = showsAfterPage && currentRecord?.afterImageData != nil ? 1 : 0
            }
        }
    }

    var body: some View {
        Group {
            if embedInNavigation {
                NavigationStack { detailBody }
            } else {
                detailBody
            }
        }
        .proPaywall(isPresented: $showingStickerPaywall, lead: .cutout)
        .fullScreenCover(item: $zoomPhoto) { PhotoZoomViewer(photo: $0) }
        .sheet(item: $photoPicker) { request in
            CameraPickerView(
                date: date,
                mealType: mealType,
                mealStore: mealStore,
                selectedPhotoType: .constant(request.type),
                target: request.target
            )
        }
        .onChange(of: currentRecord?.extraImageData.count ?? 0) { old, new in
            extraPhotoCountChanged(from: old, to: new)
        }
        .alert("이 사진을 지울까요?", isPresented: $showingRemoveExtraAlert) {
            Button("취소", role: .cancel) { }
            Button("삭제", role: .destructive) { removeCurrentExtraPhoto() }
        }
        .sheet(isPresented: $showingMemoEditor) {
            MemoEditorView(
                mealStore: mealStore,
                date: date,
                mealType: mealType,
                initialMemo: mealRecord?.memo ?? ""
            )
        }
        .sheet(isPresented: $showingDateTimeEditor) {
            if let record = currentRecord {
                MealDateTimeEditorView(mealStore: mealStore, record: record) { movedToOtherDay in
                    // 이 화면은 날짜 · 끼니로 기록을 찾는다 — 다른 날로 옮겼으면 더 보여 줄 기록이 없으니 닫는다
                    if movedToOtherDay {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { dismiss() }
                    }
                }
            }
        }
        .alert("사진 삭제", isPresented: $showingDeleteAlert) {
            Button("취소", role: .cancel) { }
            Button("삭제", role: .destructive) {
                mealStore.deleteMeal(date: date, mealType: mealType)
                // alert가 닫힌 후 dismiss 실행
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    dismiss()
                }
            }
        } message: {
            Text("이 식사의 사진을 삭제하시겠습니까?\n메모도 함께 삭제됩니다.")
        }
        .alert("저장 완료", isPresented: $showingSaveSuccessAlert) {
            Button("확인", role: .cancel) { }
        } message: {
            Text("사진이 '\(albumName)' 앨범에 저장되었습니다.")
        }
        .alert("저장 실패", isPresented: $showingSaveErrorAlert) {
            Button("확인", role: .cancel) { }
        } message: {
            Text("사진 저장에 실패했습니다. 사진 접근 권한을 확인해주세요.")
        }
        .alert("식단 분석 결과", isPresented: $showingAnalysisResult) {
            Button("확인", role: .cancel) { }
            Button("메모에 추가") {
                addAnalysisResultToMemo()
            }
            Button("되돌리기", role: .destructive, action: undoAnalysis)
        } message: {
            if let result = analysisResult {
                Text(result.summary)
            } else {
                Text("분석 결과가 없습니다.")
            }
        }
        .mealPaceConfirmation(mealStore)
        .onAppear {
            // 피드백 로드
            loadFeedbacks()
            #if DEBUG
            // 시뮬레이터 검증용: ADD_EXTRA_PHOTO_FOR_TEST=2 이면 더 남긴 사진을 모두 지우고 먼저 남긴 사진을 두 장 더 붙인다
            // (카메라 없이 지우기 · 더하기 · 새 사진으로 넘어가기 확인)
            if let count = ProcessInfo.processInfo.environment["ADD_EXTRA_PHOTO_FOR_TEST"].flatMap(Int.init),
               let record = currentRecord, let sample = record.afterImageData ?? record.beforeImageData {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                    for _ in record.extraImageData { mealStore.removeExtraPhoto(date: date, mealType: mealType, at: 0) }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                    for _ in 0..<count { mealStore.addExtraPhoto(date: date, mealType: mealType, imageData: sample) }
                }
            }
            // 시뮬레이터 검증용: OPEN_DATE_EDITOR_FOR_TEST=1 이면 날짜·시간 바꾸기 시트를 바로 연다
            if ProcessInfo.processInfo.environment["OPEN_DATE_EDITOR_FOR_TEST"] == "1" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { showingDateTimeEditor = true }
            }
            // 시뮬레이터 검증용: ANALYZE_FOR_TEST=1 이면 바로 분석하고, undo 면 분석한 뒤 되돌린다 (clear 는 되돌리기만)
            if let mode = ProcessInfo.processInfo.environment["ANALYZE_FOR_TEST"] {
                if mode != "clear" {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { analyzeFoodWithVision() }
                }
                if mode != "1" {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 6.0) {
                        showingAnalysisResult = false
                        undoAnalysis()
                    }
                }
            }
            #endif
        }
    }

    // 식후는 찍지 않고 이 식사를 "다 먹음" 으로 마친다
    private func finishWithoutAfterPhoto() {
        mealStore.recordAteAll(date: date, mealType: mealType)
        NotificationManager.shared.cancelAteAllReminder(date: date, mealType: mealType)
    }

    // 식단 분석 — 기기 안(Vision)에서 무료로, 횟수 제한 없이
    private func analyzeFoodWithVision() {
        // 사진을 바꾼 뒤에도 새 사진을 분석하게 지금 기록에서 읽는다
        guard let record = currentRecord else { return }

        // 식단 모드일 때 식후 사진 · 더 남긴 사진은 분석하지 않는다 (먼저 남긴 사진만)
        if SettingsManager.shared.albumType == .diet && currentPage != 0 {
            Log.analysis.warning("식후 사진은 분석할 수 없습니다")
            return
        }

        // 현재 페이지의 이미지 가져오기
        let imageData = photoData(onPage: currentPage, of: record)

        // 분석에는 저장 크기면 충분하다 (예전 48MP 사진을 원본 크기로 풀지 않도록)
        guard let data = imageData, let image = MealImageResizer.downsampledImage(from: data, maxPixel: MealImageResizer.storedSide) else {
            return
        }

        analyzingFood = true
        fallbackToVisionFramework(image: image)
    }

    // Vision Framework로 분석
    private func fallbackToVisionFramework(image: UIImage) {
        VisionAnalyzer.shared.analyzeFoodImage(image) { result in
            DispatchQueue.main.async {
                self.analyzingFood = false

                switch result {
                case .success(let analysis):
                    // 분석 결과를 저장용 모델로 변환
                    let visionData = VisionAnalysisData(
                        foodItems: analysis.foodItems,
                        extractedText: analysis.extractedText,
                        confidence: analysis.confidence,
                        analyzedDate: Date(),
                        description: nil
                    )

                    // 저장 (되돌릴 수 있게 앞의 분석을 잡아 둔다)
                    self.analysisBeforeLast = self.currentRecord?.visionAnalysis
                    self.mealStore.updateVisionAnalysis(date: self.date, mealType: self.mealType, analysis: visionData)

                    // 알림용으로도 설정
                    self.analysisResult = analysis
                    self.showingAnalysisResult = true

                case .failure(let error):
                    Log.analysis.error("식단 분석 실패: \(error.localizedDescription)")
                    // 에러 발생 시에도 빈 결과 표시
                    self.analysisResult = FoodAnalysisResult(foodItems: [], extractedText: [], confidence: 0.0)
                    self.showingAnalysisResult = true
                }
            }
        }
    }

    // 피드백 로드
    private func loadFeedbacks() {
        isLoadingFeedbacks = true

        Task {
            // 내 식단에 달린 대화 전체를 시간순으로 가져온다.
            //
            // 예전에는 "받은 피드백"과 "내가 보낸 피드백"을 따로 불러왔는데, 뒤엣것은
            // `authorId == 나 AND 같은 날짜·끼니` 라서 **내가 그날 그 끼니에 남 아무에게나 보낸 글**이
            // 내 식단 밑에 딸려 나왔다. 이 식사와 아무 상관 없는 글이었다.
            let album = SettingsManager.shared.albumType
            let loaded = (try? await FriendManager.shared.getFeedbackThread(
                ownerId: FriendManager.shared.myUserId, date: date, mealType: mealType, album: album
            )) ?? []

            await MainActor.run {
                self.feedbacks = loaded
                self.isLoadingFeedbacks = false
                Log.friends.info("피드백 로드 완료: \(loaded.count)개")

                // 자동으로 읽음 처리
                markAllFeedbacksAsRead()
            }
        }
    }

    // 모든 피드백을 읽음으로 표시
    private func markAllFeedbacksAsRead() {
        Task {
            do {
                try await FriendManager.shared.markAllFeedbacksAsRead(
                    date: date, mealType: mealType, album: SettingsManager.shared.albumType)
                Log.friends.info("피드백 읽음 처리 완료")

                // 읽음 상태 업데이트
                await MainActor.run {
                    for index in feedbacks.indices {
                        feedbacks[index].isRead = true
                    }
                }
            } catch {
                Log.friends.error("피드백 읽음 처리 실패: \(error.localizedDescription)")
            }
        }
    }

    /// 분석이 이상할 때 — 마지막 분석을 하기 전으로 돌아간다. 앞의 분석이 없었으면 분석을 지운다.
    private func undoAnalysis() {
        mealStore.updateVisionAnalysis(date: date, mealType: mealType, analysis: analysisBeforeLast)
        analysisBeforeLast = nil
    }

    // 분석 결과를 메모에 추가
    private func addAnalysisResultToMemo() {
        guard let result = analysisResult else { return }

        let currentMemo = mealRecord?.memo ?? ""
        var newMemo = currentMemo

        // 기존 메모가 있으면 줄바꿈 추가
        if !currentMemo.isEmpty {
            newMemo += "\n\n"
        }

        // 분석 결과 추가
        if !result.foodItems.isEmpty {
            newMemo += "🍽️ " + result.foodItems.joined(separator: ", ")
        }

        if !result.extractedText.isEmpty {
            if !result.foodItems.isEmpty {
                newMemo += "\n"
            }
            newMemo += "📝 " + result.extractedText.joined(separator: " ")
        }

        // 메모 업데이트
        mealStore.updateMemo(date: date, mealType: mealType, memo: newMemo)
    }

    private var dateFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("MMMdEEE")
        return formatter
    }

    private var timeFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("jmm")
        return formatter
    }

    /// 찍은 곳 — 누르면 어느 지도로 열지 고르고, 지우기도 여기서
    private func placeRow(_ place: MealPlace) -> some View {
        Menu {
            Button {
                MealLocationProvider.openInMaps(place)
            } label: {
                Label(String(localized: "Apple 지도에서 열기", comment: "Menu item: open the meal's place in Apple Maps"), systemImage: "map")
            }
            Button {
                MealLocationProvider.openInGoogleMaps(place)
            } label: {
                Label(String(localized: "Google 지도에서 열기", comment: "Menu item: open the meal's place in Google Maps"), systemImage: "globe")
            }
            // 밖에서 먹은 끼니를 인생맛집의 다녀온 곳으로 (식단만 · 인생맛집은 Mac 에 없다)
            #if !targetEnvironment(macCatalyst)
            if SettingsManager.shared.albumType == .diet {
                Button {
                    logVisitInRestaurantMap(at: place)
                } label: {
                    Label(String(localized: "인생맛집에 다녀온 곳으로 남기기", comment: "Menu item on a meal's place: open the sibling app Insaeng (restaurant visit log) with this meal's date and place filled in. 인생맛집 is an app name."), systemImage: "fork.knife")
                }
            }
            #endif
            Divider()
            Button(role: .destructive) {
                mealStore.updatePlace(date: date, mealType: mealType, place: nil)
            } label: {
                Label("찍은 곳 지우기", systemImage: "mappin.slash")
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "mappin.and.ellipse")
                    .accessibilityHidden(true)
                Text(place.name ?? String(localized: "지도에서 보기", comment: "Shown instead of a place name when the meal photo's place has no name yet"))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .scaledFont(size: 17)
            .foregroundColor(.accentColor)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("찍은 곳: \(place.name ?? String(localized: "지도에서 보기"))"))
        .accessibilityHint(Text("지도 앱에서 엽니다"))
    }

    // MARK: - 내 다른 앱으로 넘기기

    /// 이 끼니의 날짜를 넘길 주소. 받는 앱은 이 값으로 바로 저장하지 않고 채워진 입력 화면을 연다.
    private func handoffLink(scheme: String, path: String, day: Date, items: [URLQueryItem]) -> URL? {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        var link = URLComponents()
        link.scheme = scheme
        link.host = "handoff"
        link.path = path
        link.queryItems = [URLQueryItem(name: "date", value: formatter.string(from: day))] + items
        return link.url
    }

    /// 그 앱을 연다. 없으면 App Store 의 그 앱으로.
    private func openSibling(_ url: URL?, appStoreID: String) {
        guard let url else { return }
        UIApplication.shared.open(url) { opened in
            if !opened, let store = URL(string: "https://apps.apple.com/app/id\(appStoreID)") {
                UIApplication.shared.open(store)
            }
        }
    }

    /// 인생맛집: 먹은 날과 자리를 채운 '방문 기록 추가'(저장해 둔 식당) 또는 '식당 추가' 가 열린다.
    private func logVisitInRestaurantMap(at place: MealPlace) {
        let day = currentRecord?.capturedAt ?? date
        openSibling(handoffLink(scheme: "com.ysoup.restaurantmap", path: "/visit", day: day, items: [
            URLQueryItem(name: "lat", value: String(place.latitude)),
            URLQueryItem(name: "lon", value: String(place.longitude)),
        ]), appStoreID: "6755934548")
    }

    /// 여울: 먹은 날과 메모를 채운 '순간 추가' 가 열린다. 사진은 주소에 실을 수 없어 사진앱에 그날 사진으로
    /// 넣어 두고 연다. 여울이 그날 사진을 찾아 보여 준다 (권한이 없어 못 넣어도 날짜와 메모는 넘어간다).
    private func keepInYeoul() {
        guard let record = currentRecord else { return }
        let day = record.capturedAt ?? date
        let memo = (record.memo ?? "").split(whereSeparator: \.isNewline).first.map { String($0.prefix(80)) } ?? ""
        let link = handoffLink(scheme: "com.leeo.yeoul", path: "/moment", day: day,
                               items: [URLQueryItem(name: "title", value: memo)])
        guard let photo = photoData(onPage: currentPage, of: record) else {
            openSibling(link, appStoreID: "6808471728")
            return
        }
        let location = record.place.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) }
        MealAlbumSaver.save(photo, toAlbum: albumName, location: location, creationDate: day) { _ in
            openSibling(link, appStoreID: "6808471728")
        }
    }

    private var albumName: String {
        switch SettingsManager.shared.albumType {
        case .diet:
            return String(localized: "세끼식단", comment: "Photos album name for saved meal photos")
        case .exercise:
            return String(localized: "세끼운동", comment: "Photos album name for saved workout photos")
        }
    }

    private func saveCurrentPhotoToAlbum() {
        // 이 화면에서 더하거나 바꾼 사진도 저장되게 지금 기록에서, 보고 있는 쪽의 사진을 고른다
        guard let record = currentRecord else { return }
        guard let imageData = photoData(onPage: currentPage, of: record), let image = UIImage(data: imageData) else {
            showingSaveErrorAlert = true
            return
        }

        let location = record.place.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) }
        MealAlbumSaver.save(image, toAlbum: albumName, location: location) { success in
            if success {
                showingSaveSuccessAlert = true
            } else {
                showingSaveErrorAlert = true
            }
        }
    }
}

// 메모 편집 뷰
struct MemoEditorView: View {
    @ObservedObject var mealStore: MealRecordStore
    let date: Date
    let mealType: MealType
    @State var initialMemo: String
    @Environment(\.dismiss) var dismiss

    @State private var memoText: String = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                HStack {
                    Image(systemName: mealType.symbolName)
                        .font(.title)
                        .foregroundColor(mealType.symbolColor)
                    Text(mealType.displayName)
                        .font(.title3)
                        .fontWeight(.semibold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Spacer()
                }
                .padding()

                TextEditor(text: $memoText)
                    .frame(minHeight: 150)
                    .padding(8)
                    .background(Color(.systemGray6))
                    .cornerRadius(12)
                    .padding(.horizontal)

                Spacer()
            }
            .navigationTitle("메모 작성")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("취소", systemImage: "xmark") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("저장", systemImage: "checkmark") {
                        mealStore.updateMemo(date: date, mealType: mealType, memo: memoText.isEmpty ? nil : memoText)
                        dismiss()
                    }
                }
            }
            .onAppear {
                memoText = initialMemo
            }
        }
    }
}

// 커스텀 카메라 뷰

private extension View {
    /// 빈 사진 칸: 탭하면 사진을 더한다. 보이스오버·음성 명령에서는 '사진 추가' 버튼 하나로 읽힌다
    /// (안에 '식후 사진 없이 마치기' 버튼이 있으면 그 버튼은 동작 목록으로 남는다)
    func addPhotoTap(_ action: @escaping () -> Void) -> some View {
        contentShape(Rectangle())
            .onTapGesture(perform: action)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { action() }
            .accessibilityInputLabels([Text("사진 추가")])
    }
}
