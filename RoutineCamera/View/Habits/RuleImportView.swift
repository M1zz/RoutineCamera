//
//  RuleImportView.swift
//  RoutineCamera
//
//  가이드의 규칙표("영역 | 규칙")를 날마다 챙길 것으로 넣는다.
//  줄마다 고르고, 지금 쓰는 스탬프를 뺄지 · 알림을 받을지 정한다.
//  넣은 규칙은 홈의 "오늘 챙긴 것" 카드에 이름과 내용이 함께 보인다.
//

import SwiftUI
import RoutineCameraCore

struct RuleImportView: View {
    let rules: [Stamp]
    @ObservedObject private var habits = HabitStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<String>
    @State private var replacesOthers = true
    @AppStorage(NotificationManager.ruleRemindersEnabledKey) private var remindersOn = true

    init(rules: [Stamp]) {
        self.rules = rules
        _selected = State(initialValue: Set(rules.map(\.id)))
    }

    private var hasOtherStamps: Bool { habits.stamps.contains { !$0.isRule && !$0.isMedication } }

    var body: some View {
        List {
            Section {
                ForEach(rules) { rule in
                    Button {
                        if selected.remove(rule.id) == nil { selected.insert(rule.id) }
                    } label: {
                        row(rule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected.contains(rule.id) ? .isSelected : [])
                }
            }

            if hasOtherStamps {
                Section {
                    Toggle(isOn: $replacesOthers) {
                        Text("지금 쓰는 스탬프는 빼기", comment: "Rule import toggle: remove the stamps currently in use and keep only the rules")
                    }
                } footer: {
                    Text("빼도 지난 기록은 남아요. 스탬프 고르기에서 다시 넣을 수 있어요.",
                         comment: "Rule import footer: removed stamps keep their history and can be added back")
                }
            }

            RuleReminderSection()
        }
        .navigationTitle(Text("규칙 고르기", comment: "Title: choose which rules from the guide to check off daily"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(String(localized: "취소"), role: .cancel) { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(String(localized: "추가", comment: "Button: add the new stamp")) { add() }
                    .disabled(selected.isEmpty)
            }
        }
    }

    private func add() {
        habits.importRules(rules.filter { selected.contains($0.id) }, replacingOthers: hasOtherStamps && replacesOthers)
        if remindersOn {
            // 권한이 아직 없으면 여기서 묻는다 (이미 정해졌으면 바로 답이 온다)
            NotificationManager.shared.requestAuthorization { _ in
                NotificationManager.shared.scheduleRuleReminders()
            }
        }
        dismiss()
    }

    private func row(_ rule: Stamp) -> some View {
        let isOn = selected.contains(rule.id)
        return HStack(alignment: .top, spacing: 12) {
            Text(rule.symbol)
                .font(.title2)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(rule.displayName)
                    .font(.body.weight(.semibold))
                if let detail = rule.detail {
                    Text(detail)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 10) {
                    Text(rule.kind.title)
                        .foregroundStyle(rule.kind.color)
                    if let goal = rule.weeklyGoal {
                        Label {
                            if let max = rule.weeklyGoalMax {
                                Text("한 주에 \(goal)~\(max)일", comment: "Rule tag: weekly goal as a range of days, e.g. 5–6 days a week")
                            } else {
                                Text("한 주에 \(goal)일", comment: "Rule tag: weekly goal in days, e.g. 3 days a week")
                            }
                        } icon: {
                            Image(systemName: "calendar")
                        }
                        .foregroundStyle(Color.accentColor)
                    }
                    if let minute = rule.remindAt {
                        Label(RuleReminderSection.timeText(minute: minute), systemImage: "bell")
                            .foregroundStyle(Color.accentColor)
                    }
                }
                .labelStyle(.titleAndIcon)
            }
            Spacer(minLength: 8)
            Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(isOn ? Color.accentColor : Color(.tertiaryLabel))
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// 챙김 알림을 받을지와 "오늘 챙길 것" 을 알릴 시각. 규칙을 넣는 화면과 스탬프 고르기가 같이 쓴다.
struct RuleReminderSection: View {
    @AppStorage(NotificationManager.ruleRemindersEnabledKey) private var remindersOn = true
    @AppStorage(NotificationManager.careNoteMinuteKey) private var noteMinute = NotificationManager.defaultCareNoteMinute

    var body: some View {
        Section {
            Toggle(isOn: $remindersOn) {
                Text("챙김 알림", comment: "Toggle: gentle reminders that help the user keep their daily rules")
            }
            if remindersOn {
                DatePicker(selection: Binding(
                    get: { Self.date(minute: noteMinute) },
                    set: { noteMinute = MealSchedule.minute(of: $0, calendar: .current) }
                ), displayedComponents: .hourAndMinute) {
                    Text("오늘 챙길 것", comment: "Daily note notification title: what to look after today")
                }
            }
        } footer: {
            Text("하루에 한 번 오늘 챙길 것을 알려 드리고, 시각이 적힌 규칙은 그 시각에 알려 드려요. 못 한 것을 따지지 않아요.",
                 comment: "Footer explaining the gentle reminders: one daily note, timed rules at their time, and no scolding for misses")
        }
        .onChange(of: remindersOn) { _, isOn in
            if isOn {
                NotificationManager.shared.requestAuthorization { _ in NotificationManager.shared.scheduleRuleReminders() }
            } else {
                NotificationManager.shared.scheduleRuleReminders()
            }
        }
        .onChange(of: noteMinute) { _, _ in NotificationManager.shared.scheduleRuleReminders() }
    }

    static func date(minute: Int) -> Date {
        Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Date()) ?? Date()
    }

    static func timeText(minute: Int) -> String {
        date(minute: minute).formatted(date: .omitted, time: .shortened)
    }
}
