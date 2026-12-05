//
//  MedicationSettingsView.swift
//  RoutineCamera
//
//  복용 약 (피드백 "약을 먹었는지 안 먹었는지 까먹어요 · 세끼에서 한 번에 관리하면", 2026-12-05).
//  기본은 꺼져 있다. 켜면 먹는 시각에 알리고, 홈의 "오늘 챙긴 것" 카드 맨 위에서 한 번 눌러 먹은 것을 남긴다.
//  약 하나는 스탬프 하나다 (하루에 여러 번 먹으면 먹는 때마다 하나) — 달력 · iCloud 백업이 그대로 된다.
//

import SwiftUI
import RoutineCameraCore

/// 설정 > 기록 설정 > 복용 약 안의 섹션들
struct MedicationSettingsSections: View {
    @ObservedObject private var habits = HabitStore.shared
    @ObservedObject private var notifications = NotificationManager.shared
    @AppStorage(HabitStore.medicationEnabledKey) private var enabled = false

    static var defaultName: String { String(localized: "약", comment: "Default name of a medication entry") }

    var body: some View {
        Section {
            Toggle(isOn: $enabled) {
                Text("약 먹은 것 남기기", comment: "Toggle: turn on medication tracking")
            }
        } footer: {
            Text("먹을 시각에 알려 드리고, 홈에서 한 번 눌러 먹은 것을 남겨요. 먹었는지 헷갈릴 때 바로 확인할 수 있어요.",
                 comment: "Footer explaining medication tracking")
        }
        .onChange(of: enabled) { _, isOn in
            if isOn {
                // 처음 켜면 하나를 넣어 둔다 — 바로 이름과 시각만 고치면 되게
                if habits.medications.isEmpty { habits.add(.medication(name: Self.defaultName, minute: 9 * 60)) }
                // 약은 홈의 "오늘 챙긴 것" 카드에 보인다 — 카드를 꺼 둔 사람은 다시 켠다
                UserDefaults.standard.set(true, forKey: "showsDayCheckIn")
                notifications.requestAuthorization { _ in notifications.scheduleRuleReminders() }
            } else {
                notifications.scheduleRuleReminders()
            }
        }

        if enabled {
            Section {
                ForEach(habits.medications) { pill in
                    MedicationRow(pill: pill)
                }
                .onDelete { offsets in
                    offsets.map { habits.medications[$0] }.forEach(habits.remove)
                }
                Button {
                    withAnimation { habits.add(.medication(name: Self.defaultName, minute: 9 * 60)) }
                } label: {
                    Label {
                        Text("약 추가", comment: "Button: add a medication entry")
                    } icon: {
                        Image(systemName: "plus")
                    }
                }
                // 대기 알림 수에 한도가 있어 여섯 개까지만 알린다
                .disabled(habits.medications.count >= 6)
            }
            if !notifications.notificationsEnabled {
                Section {
                    Text("알림 권한이 꺼져 있어요. 설정 앱 → 세끼 → 알림에서 허용하면 켤 수 있어요.")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// 약 하나: 이름과 먹는 시각. 고치면 바로 저장하고 알림을 다시 건다
private struct MedicationRow: View {
    let pill: Stamp
    @State private var name: String
    @ObservedObject private var habits = HabitStore.shared

    init(pill: Stamp) {
        self.pill = pill
        _name = State(initialValue: pill.name ?? "")
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(pill.symbol)
                .font(.title3)
                .accessibilityHidden(true)
            TextField(String(localized: "이름 (예: 아침 약, 비타민)", comment: "Placeholder: medication name"), text: $name)
                .onChange(of: name) { _, newValue in
                    let trimmed = String(newValue.trimmingCharacters(in: .whitespacesAndNewlines).prefix(20))
                    var changed = pill
                    changed.name = trimmed.isEmpty ? MedicationSettingsSections.defaultName : trimmed
                    habits.update(changed)
                }
            DatePicker(selection: Binding(
                get: { RuleReminderSection.date(minute: pill.remindAt ?? 9 * 60) },
                set: { date in
                    var changed = pill
                    changed.remindAt = MealSchedule.minute(of: date, calendar: .current)
                    habits.update(changed)
                }
            ), displayedComponents: .hourAndMinute) {
                Text("먹는 시각", comment: "Time picker label: when the medication is taken")
            }
            .labelsHidden()
        }
    }
}
