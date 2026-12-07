//
//  OnboardingView.swift
//  RoutineCamera (세끼)
//
//  처음 연 사람이 한 번 해 본다 — 오늘 카드의 아침 · 점심 · 저녁 칸을 눌러 찍으면 하루가 한 장에 모인다.
//  찍힌 사진에는 진짜 기록처럼 날짜 · 시각 도장이 새겨진다(MealPhotoStamp, 카메라가 쓰는 그대로).
//  해 본 사진은 예시라 저장하지 않는다. 마지막 장은 지금 시각의 끼니를 바로 찍거나 나중으로 미룬다.
//  카메라 권한은 [지금 끼니 찍기] 를 눌렀을 때 이유를 보인 뒤에만 묻는다.
//  기록이 없는 아이폰의 첫 실행에만 뜬다 (→ ContentView.presentOnboardingOrFirstRunPrompts).
//

import SwiftUI
import AVFoundation
import RoutineCameraCore

struct OnboardingView: View {
    enum Outcome { case skipped, camera, later }

    /// 지금 찍으면 들어갈 끼니 (마지막 장에 보여 준다)
    let nextMeal: MealType
    var onFinish: (Outcome) -> Void

    @State private var page = 0
    @State private var shots: [MealType: UIImage] = [:]
    @State private var flashing: MealType?
    @State private var askingCamera = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let meals: [MealType] = [.breakfast, .lunch, .dinner]
    private var dayDone: Bool { shots.count == meals.count }
    private var isLast: Bool { page == 1 }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                if !isLast {
                    Button(String(localized: "건너뛰기", comment: "Onboarding: skip button")) { onFinish(.skipped) }
                        .foregroundStyle(.secondary)
                }
            }
            .frame(minHeight: 44)
            .padding(.horizontal)

            ScrollView {
                Group {
                    if isLast { startStep } else { tryStep }
                }
                .id(page)
                .transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                                                  removal: .move(edge: .leading).combined(with: .opacity)))
                .frame(maxWidth: 520)
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)

            footer
        }
        .background(Color(.systemBackground))
        .sensoryFeedback(.impact(weight: .light), trigger: shots.count)
    }

    // MARK: - 1. 찍어 보기

    private var tryStep: some View {
        VStack(spacing: 24) {
            HStack(spacing: 8) {
                Text("끼니마다 사진 한 장", comment: "Onboarding step 1 title")
                    .font(.title.bold())
                    .multilineTextAlignment(.center)
                if dayDone {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title)
                        .foregroundStyle(.green)
                        .transition(.scale.combined(with: .opacity))
                        .accessibilityHidden(true)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            // 무엇을 하면 되는지 카드보다 먼저 읽힌다
            HStack(spacing: 6) {
                if !dayDone {
                    Image(systemName: "hand.tap.fill")
                        .accessibilityHidden(true)
                }
                Text(dayDone
                     ? String(localized: "하루 세끼가 한 장에 모였어요", comment: "Onboarding step 1: all three sample meals were taken")
                     : String(localized: "칸을 눌러 찍어 보세요", comment: "Onboarding step 1 hint: tap a meal slot to take a sample photo"))
                    .multilineTextAlignment(.center)
                    .contentTransition(.opacity)
            }
            .font(.title3.weight(.semibold))
            .foregroundStyle(dayDone ? Color.primary : Color.blue)

            dayCard
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.4), value: dayDone)
    }

    /// 오늘 카드 — 아침 · 점심 · 저녁 세 칸
    private var dayCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(Date.now.formatted(.dateTime.month(.wide).day().weekday(.wide)))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                ForEach(meals) { meal in
                    slot(meal)
                }
            }
        }
        .padding(14)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 20))
    }

    private func slot(_ meal: MealType) -> some View {
        let shot = shots[meal]
        // 다음에 누를 칸 하나만 도드라지게 — 색을 채우고 손가락을 올려 숨 쉬듯 움직인다
        let isNext = meal == meals.first { shots[$0] == nil }
        return Button { take(meal) } label: {
            VStack(spacing: 6) {
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        if let shot {
                            Image(uiImage: shot)
                                .resizable()
                                .scaledToFill()
                                .transition(.opacity)
                        } else {
                            ZStack {
                                if isNext {
                                    RoundedRectangle(cornerRadius: 14)
                                        .fill(meal.symbolColor.opacity(0.18))
                                    RoundedRectangle(cornerRadius: 14)
                                        .strokeBorder(meal.symbolColor, lineWidth: 3)
                                } else {
                                    RoundedRectangle(cornerRadius: 14)
                                        .strokeBorder(meal.symbolColor.opacity(0.6), style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
                                }
                                Image(systemName: "camera.fill")
                                    .font(isNext ? .title : .title2)
                                    .foregroundStyle(meal.symbolColor)
                                if isNext {
                                    Image(systemName: "hand.tap.fill")
                                        .font(.title2)
                                        .foregroundStyle(.primary)
                                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                                        .padding(8)
                                        .accessibilityHidden(true)
                                }
                            }
                        }
                    }
                    .overlay { if flashing == meal { Color.white } }
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                Label(meal.displayName, systemImage: meal.symbolName)
                    .font(.caption.weight(.semibold))
                    .labelStyle(.titleAndIcon)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(shot == nil ? .secondary : .primary)
            }
        }
        .buttonStyle(.plain)
        .disabled(shot != nil)
        .phaseAnimator([false, true]) { view, grown in
            view.scaleEffect(isNext && grown && !reduceMotion ? 1.07 : 1)
        } animation: { _ in .easeInOut(duration: 0.7) }
        .zIndex(isNext ? 1 : 0)
        .accessibilityLabel(meal.displayName)
        .accessibilityValue(shot == nil
                            ? String(localized: "아직 안 찍었어요", comment: "Onboarding: VoiceOver value of an empty sample meal slot")
                            : String(localized: "찍었어요", comment: "Onboarding: VoiceOver value of a filled sample meal slot"))
    }

    /// 칸을 누르면 찰칵 — 예시 사진에 진짜 기록처럼 날짜 · 시각 도장을 새겨 칸에 넣는다.
    private func take(_ meal: MealType) {
        guard shots[meal] == nil, flashing == nil else { return }
        let photo = SampleMealPhoto.make(meal)
        if reduceMotion {
            shots[meal] = photo
            return
        }
        flashing = meal
        Task {
            try? await Task.sleep(for: .milliseconds(80))
            withAnimation(.easeOut(duration: 0.35)) {
                flashing = nil
                shots[meal] = photo
            }
        }
    }

    // MARK: - 2. 내 것으로 시작

    private var startStep: some View {
        VStack(spacing: 24) {
            Text("이제 내 끼니를 남겨요", comment: "Onboarding last step title")
                .font(.title.bold())
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)

            ZStack(alignment: .bottomTrailing) {
                Image(systemName: nextMeal.symbolName)
                    .font(.system(size: 56))
                    .foregroundStyle(nextMeal.symbolColor)
                    .frame(width: 140, height: 140)
                    .background(nextMeal.symbolColor.opacity(0.15), in: Circle())
                Image(systemName: "camera.fill")
                    .font(.title2)
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(Color.blue, in: Circle())
            }
            .accessibilityHidden(true)

            VStack(spacing: 10) {
                Text("지금 찍으면 \(nextMeal.displayName) 기록이 돼요.",
                     comment: "Onboarding last step: the meal a photo taken now would be logged as; argument is the meal name (Breakfast, Lunch…)")
                    .font(.headline)
                Text("못 찍은 끼니는 비워 둬도 괜찮아요.", comment: "Onboarding last step: it's fine to leave meals unlogged")
                    .foregroundStyle(.secondary)
                if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
                    Text("찍으려면 카메라를 쓰도록 허락해 주세요.", comment: "Onboarding last step: why the camera permission will be asked")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 아래 단추

    private var footer: some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                ForEach(0..<2, id: \.self) { index in
                    Capsule()
                        .fill(index == page ? Color.blue : Color.secondary.opacity(0.3))
                        .frame(width: index == page ? 22 : 8, height: 8)
                }
            }
            .accessibilityHidden(true)

            if isLast {
                primaryButton(String(localized: "지금 끼니 찍기", comment: "Onboarding: open the camera to log the current meal")) {
                    startCamera()
                }
                .disabled(askingCamera)
                Button(String(localized: "나중에")) { onFinish(.later) }
                    .font(.subheadline.weight(.semibold))
            } else {
                primaryButton(String(localized: "다음", comment: "Onboarding: next step button")) {
                    withAnimation(reduceMotion ? nil : .spring(duration: 0.5)) { page = 1 }
                }
                .disabled(!dayDone)
                .opacity(dayDone ? 1 : 0.4)
            }
        }
        .frame(maxWidth: 520)
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
    }

    /// 앱의 다른 확인 단추(챙길 식사 고르기 등)와 같은 모양
    private func primaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .fontWeight(.semibold)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(Color.blue)
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }

    /// 이유를 보인 이 자리에서만 카메라를 묻는다. 거절해도 카메라 화면이 다시 허락받는 길을 보여 준다.
    private func startCamera() {
        guard AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined else {
            onFinish(.camera)
            return
        }
        askingCamera = true
        Task {
            _ = await AVCaptureDevice.requestAccess(for: .video)
            onFinish(.camera)
        }
    }
}

// MARK: - 예시 사진

/// 해 보기용 끼니 사진 — 접시 하나를 그리고, 카메라가 찍은 사진처럼 날짜 · 시각 도장을 새긴다.
private enum SampleMealPhoto {
    @MainActor
    static func make(_ meal: MealType) -> UIImage {
        let renderer = ImageRenderer(content: Plate(meal: meal))
        renderer.scale = 2
        guard let image = renderer.uiImage else { return UIImage() }
        let minute: Int = switch meal {
        case .breakfast: 12
        case .lunch: 34
        default: 51
        }
        let takenAt = Calendar.current.date(bySettingHour: meal.typicalHour, minute: minute, second: 0, of: .now) ?? .now
        var style = MealStampStyle.current
        style.isEnabled = true
        return MealPhotoStamp.apply(to: image, date: takenAt, style: style)
    }

    private struct Plate: View {
        let meal: MealType

        private var food: String {
            switch meal {
            case .breakfast: "🍳"
            case .lunch: "🥗"
            default: "🍲"
            }
        }

        var body: some View {
            ZStack {
                LinearGradient(colors: [meal.symbolColor.opacity(0.35), meal.symbolColor.opacity(0.7)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Circle()
                    .fill(.white)
                    .frame(width: 200, height: 200)
                    .shadow(color: .black.opacity(0.2), radius: 10, y: 6)
                Circle()
                    .stroke(Color.black.opacity(0.06), lineWidth: 10)
                    .frame(width: 168, height: 168)
                Text(food)
                    .font(.system(size: 110))
            }
            .frame(width: 300, height: 300)
        }
    }
}
