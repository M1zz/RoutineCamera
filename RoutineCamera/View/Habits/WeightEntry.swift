//
//  WeightEntry.swift
//  RoutineCamera
//
//  몸무게 적기 (무료). 하루 기록 카드의 한 줄 → 숫자를 적는 작은 시트.
//  저장은 늘 kg 이고, 보이는 단위만 지역에 맞춘다 (미국은 lb).
//

import SwiftUI
import RoutineCameraCore

/// 보이는 단위. 저장값(kg)과 사이를 오간다.
enum WeightUnit {
    case kg, lb

    static var current: WeightUnit { Locale.current.measurementSystem == .us ? .lb : .kg }

    var mass: UnitMass { self == .lb ? .pounds : .kilograms }

    func display(_ kg: Double) -> Double {
        Measurement(value: kg, unit: UnitMass.kilograms).converted(to: mass).value
    }

    func kilograms(_ value: Double) -> Double {
        Measurement(value: value, unit: mass).converted(to: .kilograms).value
    }

    /// "63.4 kg" — 단위 이름은 기기 언어로
    func text(_ kg: Double) -> String {
        Measurement(value: display(kg), unit: mass)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided,
                                    numberFormatStyle: .number.precision(.fractionLength(0...1))))
    }

    var symbol: String {
        MeasurementFormatter().string(from: mass)
    }
}

/// 하루 기록 카드의 몸무게 한 줄
struct WeightRow: View {
    let date: Date
    let kg: Double?
    @State private var showingEntry = false

    var body: some View {
        Button { showingEntry = true } label: {
            HStack(spacing: 6) {
                Image(systemName: "scalemass.fill")
                    .foregroundStyle(.tint)
                Text("몸무게", comment: "Check-in row: body weight")
                    .font(.subheadline)
                Spacer(minLength: 4)
                Text(kg.map(WeightUnit.current.text) ?? String(localized: "적기", comment: "Weight row: tap to enter today's weight"))
                    .font(.subheadline.weight(kg == nil ? .regular : .semibold).monospacedDigit())
                    .foregroundStyle(kg == nil ? .secondary : .primary)
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(Capsule().fill(Color.accentColor.opacity(kg == nil ? 0.06 : 0.12)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("몸무게", comment: "Check-in row: body weight"))
        .accessibilityValue(kg.map(WeightUnit.current.text) ?? String(localized: "안 적음", comment: "VoiceOver: no weight entered"))
        .sheet(isPresented: $showingEntry) {
            WeightEntrySheet(date: date, kg: kg)
                .presentationDetents([.medium])
        }
    }
}

struct WeightEntrySheet: View {
    let date: Date
    let kg: Double?
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var health = HealthWeight.shared
    @State private var value: Double?
    @FocusState private var focused: Bool

    private let unit = WeightUnit.current

    private var validKg: Double? { value.map(unit.kilograms).flatMap(DayLog.validWeight) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        TextField(String(localized: "몸무게", comment: "Check-in row: body weight"),
                                  value: $value, format: .number.precision(.fractionLength(0...1)))
                            .keyboardType(.decimalPad)
                            .font(.title2.monospacedDigit())
                            .focused($focused)
                        Text(unit.symbol)
                            .foregroundStyle(.secondary)
                    }
                } footer: {
                    Text(date.formatted(date: .complete, time: .omitted))
                }

                if HealthWeight.isAvailable {
                    Section {
                        Toggle(isOn: Binding(get: { health.isEnabled },
                                             set: { on in Task { await health.setEnabled(on) } })) {
                            Label(String(localized: "건강 앱과 연결", comment: "Toggle: sync weight with Apple Health"),
                                  systemImage: "heart.text.square.fill")
                        }
                    } footer: {
                        Text("적은 몸무게를 건강 앱에도 남기고, 저울이나 다른 앱이 건강 앱에 남긴 몸무게도 흐름에 함께 보여요.",
                             comment: "Footer: what connecting Apple Health does for weight")
                    }
                }

                if kg != nil {
                    Section {
                        Button(String(localized: "이날 몸무게 지우기", comment: "Button: delete the weight for this day"), role: .destructive) {
                            HabitStore.shared.setWeight(nil, on: date)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(String(localized: "몸무게", comment: "Check-in row: body weight"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "취소", comment: "Button: cancel"), role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "저장", comment: "Button: save"), systemImage: "checkmark") {
                        HabitStore.shared.setWeight(validKg, on: date)
                        dismiss()
                    }
                    .disabled(validKg == nil)
                }
            }
            .onAppear {
                // 이날 적은 값, 없으면 마지막으로 잰 값에서 시작한다 — 보통 조금만 고치면 된다
                let start = kg ?? HabitStore.shared.weightSeries.last { $0.day <= date }?.kg
                value = start.map { (unit.display($0) * 10).rounded() / 10 }
                focused = true
            }
        }
    }
}
