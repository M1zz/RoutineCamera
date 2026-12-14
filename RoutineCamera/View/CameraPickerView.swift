//
//  CameraPickerView.swift
//  RoutineCamera
//

import SwiftUI
import AVFoundation
import Photos
import CoreLocation
import RoutineCameraCore
import os

struct CameraPickerView: View {
    // 새 기록이면 사용자가 날짜·끼니를 바꿀 수 있다 (처음 값은 누른 칸 또는 지금 시간대 끼니)
    @State private var date: Date
    @State private var mealType: MealType
    @ObservedObject var mealStore: MealRecordStore
    @Binding var selectedPhotoType: MealPhotoView.PhotoType
    @Environment(\.dismiss) var dismiss

    @State private var selectedTab = 0 // 0: 카메라, 1: 사진앨범
    @State private var selectedImage: UIImage?
    @State private var capturedLocation: CLLocation?  // 카메라로 찍었을 때만 (사진앨범에서 고른 사진은 nil)
    @State private var capturedStampBacking: Data?    // 카메라로 찍어 날짜 도장을 새겼을 때만 — 도장 아래 원본 띠
    @State private var capturedStampDate: Date?       // 카메라로 찍었을 때만 — 사진에 새긴 시각. 먹은 시각도 이 값으로 남긴다
    @State private var localPhotoType: MealPhotoView.PhotoType

    // "언제 먹었는지" — 제안값을 보여 주고, 사용자가 고칠 수 있다 (점심을 깜빡하고 저녁에 남기는 경우)
    private let canEditTarget: Bool            // 새 식단 기록일 때만 (기존 기록에 사진을 더할 때는 그 기록에 붙는다)
    @State private var mealTime: Date?         // 직접 고친 시각(시·분만 쓰고 날짜는 date). nil 이면 제안을 따른다
    @State private var showingTargetEditor = false
    // 찍으면서 바로 적는 메모 — 기록이 저장될 때 함께 남긴다 (피드백 "메모가 있었으면", 2026-12-07)
    @State private var memo = ""

    /// 고른 사진이 들어갈 곳
    enum Target {
        /// 식전 · 식후 칸. 식전이 이미 있으면 식후로 연다 (기록할 때의 흐름)
        case slot
        /// 넘겨받은 칸 그대로 — 그 칸의 사진을 바꿀 때
        case fixedSlot
        /// 있는 사진은 그대로 두고 한 장 더
        case extra
    }
    private let target: Target

    init(date: Date, mealType: MealType, mealStore: MealRecordStore, selectedPhotoType: Binding<MealPhotoView.PhotoType>,
         target: Target = .slot, startsInAlbum: Bool = false) {
        // 기록하는 흐름(.slot)인데 그 기록의 식전 · 식후 칸이 이미 다 찼으면 덮어쓰지 않고 한 장 더 붙인다
        // (간식 칸이 다 찬 날 또 간식을 찍으면 시간대 간식 사진이 바뀌었다)
        let usesAfterPhoto = SettingsManager.shared.albumType == .diet && SettingsManager.shared.useAfterPhoto
        if target == .slot,
           mealStore.getMeals(for: date)[mealType]?.takesNewPhotoAsExtra(usesAfterPhoto: usesAfterPhoto) == true {
            self.target = .extra
        } else {
            self.target = target
        }
        self._selectedTab = State(initialValue: startsInAlbum ? 1 : 0)
        self._date = State(initialValue: date)
        self._mealType = State(initialValue: mealType)
        self.canEditTarget = SettingsManager.shared.albumType == .diet && mealStore.getMeals(for: date)[mealType] == nil
        self.mealStore = mealStore
        self._selectedPhotoType = selectedPhotoType

        // 운동 모드이거나 식후 사진을 쓰지 않을 때는 항상 before로 (1장만 저장)
        if SettingsManager.shared.albumType == .exercise {
            self._localPhotoType = State(initialValue: .before)
        } else if !SettingsManager.shared.useAfterPhoto {
            self._localPhotoType = State(initialValue: .before)
        } else if target == .fixedSlot {
            // 보고 있던 사진을 바꾼다 — 식전을 바꾸려는데 식후로 열리면 엉뚱한 사진이 바뀐다
            self._localPhotoType = State(initialValue: selectedPhotoType.wrappedValue)
        } else {
            // 식단 모드: 식전 사진이 이미 있으면 자동으로 식후 선택
            let meals = mealStore.getMeals(for: date)
            if let mealRecord = meals[mealType], mealRecord.beforeImageData != nil {
                self._localPhotoType = State(initialValue: .after)
            } else {
                self._localPhotoType = State(initialValue: selectedPhotoType.wrappedValue)
            }
        }
    }

    // 이 끼니에 이미 남긴 기록 (없으면 nil)
    private var existingRecord: MealRecord? {
        mealStore.getMeals(for: date)[mealType]
    }

    // 식전만 찍힌 끼니에서 식후를 찍으려는 중인지 — 이때는 식후 사진 없이 끝낼 수 있게 한다
    private var canFinishWithoutAfterPhoto: Bool {
        guard target == .slot,
              SettingsManager.shared.albumType == .diet,
              SettingsManager.shared.useAfterPhoto,
              localPhotoType == .after,
              let record = existingRecord else { return false }
        return record.beforeImageData != nil && record.afterImageData == nil && !record.ateAll
    }

    var body: some View {
        VStack(spacing: 0) {
            // 상단 헤더 (ZStack으로 픽커를 정중앙에 고정)
            VStack(spacing: 0) {
                ZStack {
                    // 중앙: 한 장 더 붙이거나 보던 사진을 바꿀 때는 무엇을 하는 중인지, 아니면 식전/식후 선택 (식단 모드 + 식후 사진 사용 시에만)
                    if target != .slot {
                        Text(target == .extra ? "사진 추가" : "이 사진 바꾸기")
                            .scaledFont(size: 17, weight: .semibold)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .padding(.horizontal, 80)
                    } else if SettingsManager.shared.albumType == .diet && SettingsManager.shared.useAfterPhoto {
                        Picker("", selection: $localPhotoType) {
                            Text("식전").tag(MealPhotoView.PhotoType.before)
                            Text("식후").tag(MealPhotoView.PhotoType.after)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 170)
                    }

                    HStack {
                        Button("취소") {
                            dismiss()
                        }
                        .scaledFont(size: 17)

                        Spacer()
                    }
                    .padding(.horizontal, 16)
                }
                .frame(minHeight: 52)

                if canEditTarget {
                    recordTargetButton
                }

                // 사진 없이 끝내기 — 한 번 탭하면 바로 기록되고 닫힌다.
                // 이미 기록이 있는 끼니에서 "사진 없이 기록"은 아무 일도 하지 않으므로 보여주지 않는다.
                if canFinishWithoutAfterPhoto {
                    finishWithoutAfterPhotoButton
                } else if existingRecord == nil {
                    recordWithoutPhotoButton
                }
            }
            .background(Color(.systemBackground))

            if Platform.isMac {
                // Mac 은 찍지 않는다 — 보관함에서 고르거나 창에 끌어다 놓는다
                ImagePicker(selectedImage: $selectedImage, sourceType: .photoLibrary)
            } else {
                // 사진 촬영/선택 모드
                TabView(selection: $selectedTab) {
                    // 카메라 탭
                    CustomCameraView(selectedImage: $selectedImage, capturedLocation: $capturedLocation,
                                     capturedStampBacking: $capturedStampBacking, capturedStampDate: $capturedStampDate,
                                     isActive: selectedTab == 0, stampDate: stampDate)
                        .tag(0)

                    // 사진앨범 탭
                    ImagePicker(selectedImage: $selectedImage, sourceType: .photoLibrary)
                        .tag(1)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                // 하단 탭바
                HStack(spacing: 0) {
                    Button(action: {
                        selectedTab = 0
                    }) {
                        VStack(spacing: 4) {
                            // 고른 쪽은 채운 아이콘 — 색을 구별하지 못해도 보인다
                            Image(systemName: "camera")
                                .symbolVariant(selectedTab == 0 ? .fill : .none)
                                .scaledFont(size: 24)
                                .accessibilityHidden(true)
                            Text("카메라")
                                .scaledFont(size: 12)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .foregroundColor(selectedTab == 0 ? .accentColor : .gray)
                    }
                    // 보이스오버에서도 지금 보고 있는 쪽을 '선택됨' 으로 알린다
                    .accessibilityAddTraits(selectedTab == 0 ? .isSelected : [])

                    Button(action: {
                        selectedTab = 1
                    }) {
                        VStack(spacing: 4) {
                            Image(systemName: "photo.on.rectangle")
                                .symbolVariant(selectedTab == 1 ? .fill : .none)
                                .scaledFont(size: 24)
                                .accessibilityHidden(true)
                            Text("사진앨범")
                                .scaledFont(size: 12)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .foregroundColor(selectedTab == 1 ? .accentColor : .gray)
                    }
                    .accessibilityAddTraits(selectedTab == 1 ? .isSelected : [])
                }
                .background(Color(.systemBackground))
                .overlay(
                    Rectangle()
                        .frame(height: 0.5)
                        .foregroundColor(Color(.separator)),
                    alignment: .top
                )
            }
        }
        .ignoresSafeArea(edges: .bottom)
        // Mac: Finder · 사진 앱에서 사진을 끌어다 놓으면 그 사진으로 기록한다
        .onDrop(of: [.image], isTargeted: nil) { providers in
            guard let provider = providers.first, provider.canLoadObject(ofClass: UIImage.self) else { return false }
            _ = provider.loadObject(ofClass: UIImage.self) { object, _ in
                guard let image = object as? UIImage else { return }
                Task { @MainActor in selectedImage = image }
            }
            return true
        }
        .onChange(of: selectedImage) { oldValue, newValue in
            guard let image = newValue else { return }
            // 2048px 사진을 JPEG 로 굽는 일은 메인 밖에서 한다. 메인에서 구우면 "사용하기" 를 누를 때마다 화면이 멈췄다.
            Task {
                let encoded = await Task.detached(priority: .userInitiated) { image.jpegData(compressionQuality: 0.8) }.value
                guard let imageData = encoded else { return }
                if target == .extra {
                    // 한 장 더: 먼저 남긴 사진 · 먹은 시각 · 분석 · 알림은 그대로 둔다
                    mealStore.addExtraPhoto(date: date, mealType: mealType, imageData: imageData)
                    dismiss()
                    return
                }
                let location = capturedLocation
                mealStore.addOrUpdateMeal(date: date, mealType: mealType, imageData: imageData,
                                          isBefore: localPhotoType == .before, capturedAt: capturedStampDate ?? capturedAt(),
                                          place: location.map { MealPlace(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude) },
                                          stampBacking: capturedStampBacking)
                saveMemo()
                if let location {
                    nameCapturedPlace(location, date: date, mealType: mealType)
                }

                // 식단 모드일 때 식전 사진만 자동으로 Vision 분석 실행
                if SettingsManager.shared.albumType == .diet && localPhotoType == .before {
                    autoAnalyzeFood(image: image, date: date, mealType: mealType)
                }

                // 식전만 남긴 "먹는 중" 상태면 잠시 후 "다 드셨어요?" 알림 예약 (앱 안 열고 원탭)
                if SettingsManager.shared.albumType == .diet, SettingsManager.shared.useAfterPhoto,
                   let saved = mealStore.getMeals(for: date)[mealType] {
                    // 지난 날짜에 뒤늦게 남긴 기록에는 리마인더를 걸지 않는다
                    if saved.isEatingInProgressToday {
                        NotificationManager.shared.scheduleAteAllReminder(date: date, mealType: mealType)
                    } else {
                        NotificationManager.shared.cancelAteAllReminder(date: date, mealType: mealType)
                    }
                }

                // 식사 시간이 길게 재졌으면 묻고 나서 닫는다
                if mealStore.paceToConfirm == nil { dismiss() }
            }
        }
        .mealPaceConfirmation(mealStore) { dismiss() }
        .onChange(of: localPhotoType) { oldValue, newValue in
            selectedPhotoType = newValue
        }
        .sheet(isPresented: $showingTargetEditor) {
            recordTargetEditor
        }
        #if DEBUG
        // UI 검증용: 환경변수로 "언제 먹었나요?" 편집 시트 자동 오픈 (OPEN_CAMERA_SHEET_FOR_TEST 와 함께)
        .onAppear {
            if canEditTarget, ProcessInfo.processInfo.environment["OPEN_RECORD_TARGET_FOR_TEST"] == "1" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { showingTargetEditor = true }
            }
        }
        #endif
    }

    // MARK: - 언제·어느 끼니로 남길지

    // 저장할 "먹은 시각" — 직접 고쳤으면 고른 날짜의 그 시·분 (미래면 지금), 아니면 제안값.
    // 화면 위 알약 · 카메라의 도장 · 저장되는 기록이 모두 이 값 하나를 쓴다 (피드백 "간식 시각이 도장과 다르다", 2026-12-07)
    private func capturedAt(now: Date = Date()) -> Date {
        if let mealTime { return MealTimeSuggestion.combine(day: date, time: mealTime, now: now) }
        return mealType.suggestedCapturedAt(on: date, now: now)
    }

    // 먹은 시각이 "지금" 인지 — 오늘 지금 끼니 · 오늘 간식을 손대지 않고 남길 때. 이때는 시각이 흐르고, 찍는 순간으로 남는다
    private var followsNow: Bool {
        let now = Date()
        return mealTime == nil && mealType.suggestedCapturedAt(on: date, now: now) == now
    }

    // 사진에 새길 시각. 먹은 시각이 정해져 있으면 그 값 (어제 점심을 오늘 남기면 사진에도 어제 날짜가 찍힌다),
    // "지금" 이면 nil 로 두어 찍는 순간의 시각이 새겨지고 그 시각이 기록에도 남는다
    private var stampDate: Date? {
        guard canEditTarget, !followsNow else { return nil }
        return capturedAt()
    }

    // 새 기록에만 적을 수 있으니 덮어쓸 메모가 없다. 비어 있으면 아무것도 하지 않는다
    private func saveMemo() {
        let text = memo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canEditTarget, !text.isEmpty else { return }
        mealStore.updateMemo(date: date, mealType: mealType, memo: text)
    }

    // 그 날 이미 남긴 끼니 — 고를 수 없게 한다 (사진을 덮어쓰지 않도록)
    private func takenMeals(on day: Date) -> Set<MealType> {
        Set(mealStore.getMeals(for: day).filter { $0.value.isComplete }.keys)
    }

    private func mealName(_ type: MealType) -> String {
        type.displayName
    }

    private var dayText: String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return String(localized: "오늘") }
        if cal.isDateInYesterday(date) { return String(localized: "어제") }
        return date.formatted(.dateTime.month().day().weekday(.abbreviated))
    }

    private func targetSummary(now: Date) -> String {
        "\(dayText) \(mealName(mealType)) · \(capturedAt(now: now).formatted(date: .omitted, time: .shortened))"
    }

    private var recordTargetButton: some View {
        Button {
            showingTargetEditor = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: mealType.symbolName)
                    .foregroundColor(mealType.symbolColor)
                // "지금" 을 따를 때는 카메라의 도장과 같이 흐른다 — 열어 둔 채 기다려도 멈춘 시각이 남지 않게
                SwiftUI.TimelineView(.everyMinute) { context in
                    Text(targetSummary(now: max(context.date, Date())))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                // 적어 둔 메모가 있으면 알아볼 수 있게
                if !memo.isEmpty {
                    Image(systemName: "note.text")
                        .foregroundColor(.secondary)
                        .accessibilityHidden(true)
                }
                Image(systemName: "chevron.down")
                    .scaledFont(size: 12, weight: .semibold)
                    .foregroundColor(.secondary)
            }
            .scaledFont(size: 15, weight: .semibold)
            .foregroundColor(.primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Capsule().fill(Color(.secondarySystemBackground)))
        }
        .buttonStyle(.plain)
        .padding(.bottom, 8)
        .accessibilityLabel("\(targetSummary(now: Date()))에 기록")
        .accessibilityHint("두 번 탭하면 날짜, 끼니, 먹은 시각을 바꿀 수 있습니다")
    }

    private var recordTargetEditor: some View {
        let taken = takenMeals(on: date)
        let dayBinding = Binding<Date>(
            get: { date },
            set: { newDay in
                date = Calendar.current.startOfDay(for: newDay)
                // 고른 끼니가 그 날 이미 있으면 비어 있는 끼니로 옮긴다
                let takenThatDay = takenMeals(on: date)
                if takenThatDay.contains(mealType),
                   let free = ([mealType] + MealType.allCases).first(where: { !takenThatDay.contains($0) }) {
                    mealType = free
                }
            }
        )
        let timeBinding = Binding<Date>(
            get: { capturedAt() },
            set: { mealTime = $0 }
        )
        let snackSlot = [mealType].filter(\.isSnack) + MealType.snacks
        let freeSnack = snackSlot.first { !taken.contains($0) }

        return NavigationStack {
            Form {
                Section {
                    DatePicker("날짜", selection: dayBinding, in: ...Date(), displayedComponents: .date)
                }

                Section("끼니") {
                    HStack(spacing: 8) {
                        ForEach([MealType.breakfast, .lunch, .dinner], id: \.self) { type in
                            mealChoice(type, title: mealName(type), selected: mealType == type,
                                       target: taken.contains(type) ? nil : type)
                        }
                        mealChoice(.snack1, title: mealName(.snack1), selected: mealType.isSnack, target: freeSnack)
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    DatePicker("먹은 시각", selection: timeBinding, displayedComponents: .hourAndMinute)
                } footer: {
                    // 지금을 따르는 중이면 보이는 시각이 곧 지금이라 덧붙일 말이 없다
                    if !followsNow && mealTime == nil {
                        Text("바꾸지 않으면 끼니 시간으로 남아요")
                    }
                }

                Section {
                    TextField("메모", text: $memo, axis: .vertical)
                        .lineLimit(1...4)
                }
            }
            .navigationTitle("언제 먹었나요?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("완료", systemImage: "checkmark") { showingTargetEditor = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // target 이 nil 이면 그 날 이미 남긴 끼니 — 누를 수 없고 "기록됨" 으로 보인다
    private func mealChoice(_ type: MealType, title: String, selected: Bool, target: MealType?) -> some View {
        Button {
            if let target { mealType = target }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: type.symbolName)
                    .scaledFont(size: 20)
                    .foregroundColor(target == nil && !selected ? .secondary : type.symbolColor)
                Text(title)
                    .scaledFont(size: 14, weight: selected ? .bold : .regular)
                if target == nil && !selected {
                    Text("기록됨")
                        .scaledFont(size: 11)
                        .foregroundColor(.secondary)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(selected ? type.symbolColor.opacity(0.18) : Color(.tertiarySystemFill))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(selected ? type.symbolColor : .clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
        .disabled(target == nil && !selected)
        .accessibilityLabel(target == nil && !selected ? String(localized: "\(title), 이미 기록됨", comment: "Accessibility: meal choice that is already logged") : title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: - 사진 없이 끝내기 버튼

    // 사진을 남기고 싶지 않은 순간을 위한 한 탭 기록. 토글 없이 바로 저장하고 닫는다.
    private var recordWithoutPhotoButton: some View {
        Button {
            mealStore.recordWithoutPhoto(date: date, mealType: mealType, capturedAt: capturedAt())
            saveMemo()
            // 사진 없이 마감했으므로 "다 드셨어요?" 리마인더는 필요 없다
            NotificationManager.shared.cancelAteAllReminder(date: date, mealType: mealType)
            dismiss()
        } label: {
            headerActionLabel("사진 없이 기록", systemImage: "square.and.pencil")
        }
        .buttonStyle(.plain)
        .accessibilityLabel("사진 없이 기록")
        .accessibilityHint("두 번 탭하면 사진 없이 \(mealType.displayName)을 기록하고 닫습니다")
    }

    // 식전 사진은 남겼고 식후는 찍고 싶지 않을 때 — "다 먹음"으로 이 식사를 마친다
    private var finishWithoutAfterPhotoButton: some View {
        Button {
            mealStore.recordAteAll(date: date, mealType: mealType)
            NotificationManager.shared.cancelAteAllReminder(date: date, mealType: mealType)
            if mealStore.paceToConfirm == nil { dismiss() }
        } label: {
            headerActionLabel("식후 사진 없이 마치기", systemImage: "checkmark.circle")
        }
        .buttonStyle(.plain)
        .accessibilityLabel("식후 사진 없이 마치기")
        .accessibilityHint("두 번 탭하면 식후 사진 없이 \(mealType.displayName)을 다 먹음으로 기록하고 닫습니다")
    }

    private func headerActionLabel(_ title: LocalizedStringKey, systemImage: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .scaledFont(size: 16, weight: .semibold)
            Text(title)
                .scaledFont(size: 16, weight: .semibold)
        }
        .foregroundColor(.accentColor)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Color(.systemGroupedBackground))
    }

    // 자동 음식 분석 — 기기 안(Vision)에서 무료로
    /// 좌표는 바로 남기고, 이름(동네 · 가게)은 찾는 대로 채운다.
    /// 그새 다른 곳이 들어갔으면(식전에 남긴 곳이 그대로 유지된 경우 등) 건드리지 않는다.
    private func nameCapturedPlace(_ location: CLLocation, date: Date, mealType: MealType) {
        let store = mealStore
        Task {
            guard let name = await MealLocationProvider.placeName(for: location),
                  let place = store.getMeals(for: date)[mealType]?.place,
                  place.name == nil,
                  place.latitude == location.coordinate.latitude,
                  place.longitude == location.coordinate.longitude else { return }
            store.updatePlace(date: date, mealType: mealType,
                              place: MealPlace(latitude: place.latitude, longitude: place.longitude, name: name))
        }
    }

    private func autoAnalyzeFood(image: UIImage, date: Date, mealType: MealType) {
        guard SettingsManager.shared.autoFoodAnalysis else { return }
        autoAnalyzeWithVisionFramework(image: image, date: date, mealType: mealType)
    }

    // Vision Framework로 자동 분석
    private func autoAnalyzeWithVisionFramework(image: UIImage, date: Date, mealType: MealType) {
        VisionAnalyzer.shared.analyzeFoodImage(image) { result in
            DispatchQueue.main.async {
                switch result {
                case .success(let analysis):
                    let visionData = VisionAnalysisData(
                        foodItems: analysis.foodItems,
                        extractedText: analysis.extractedText,
                        confidence: analysis.confidence,
                        analyzedDate: Date(),
                        description: nil
                    )
                    self.mealStore.updateVisionAnalysis(date: date, mealType: mealType, analysis: visionData)
                    Log.analysis.info("Vision 자동 분석 완료: \(mealType.rawValue)")
                case .failure(let error):
                    Log.analysis.error("자동 분석 실패: \(error.localizedDescription)")
                }
            }
        }
    }
}

// 사진 상세보기 화면
