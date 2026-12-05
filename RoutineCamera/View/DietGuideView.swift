//
//  DietGuideView.swift
//  RoutineCamera
//
//  내 식단 가이드 화면: 붙여 넣은 식단을 섹션 카드로 보여 주고, 고치고, 알림 · 홈 카드를 켜고 끈다.
//  섹션 제목의 낱말 · 이모지로 금지(빨강) · 줄이기(주황) · 드세요(초록) · 하루 예시 · 일정을 알아보고 색을 입힌다.
//

import SwiftUI
import RoutineCameraCore

// MARK: - 섹션 성격의 색 · 아이콘

extension DietGuide.Kind {
    var tint: Color {
        switch self {
        case .avoid: return .red
        case .limit: return .gochujang
        case .eat: return .greens
        case .plan: return .accentColor
        case .schedule: return .purple
        case .warning: return .gochujang
        case .other: return .water
        }
    }

    /// 섹션 머리의 아이콘
    var symbol: String {
        switch self {
        case .avoid: return "nosign"
        case .limit: return "arrow.down.circle.fill"
        case .eat: return "checkmark.circle.fill"
        case .plan: return "fork.knife"
        case .schedule: return "calendar"
        case .warning: return "exclamationmark.triangle.fill"
        case .other: return "note.text"
        }
    }

    /// 목록 한 줄 앞의 표시
    var bullet: String {
        switch self {
        case .avoid: return "xmark.circle.fill"
        case .limit: return "minus.circle.fill"
        case .eat: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.circle.fill"
        default: return "circle.fill"
        }
    }

    /// 목록 표시가 아이콘인지 (아니면 작은 점)
    var hasBulletIcon: Bool {
        switch self {
        case .avoid, .limit, .eat, .warning: return true
        default: return false
        }
    }
}

/// 줄 앞 표시 — 등급(🟢🟡🔴)이 있으면 그 색 · 모양, 없으면 섹션의 것, 번호 목록이면 번호
private struct GuideBullet: View {
    let kind: DietGuide.Kind
    var marker: String?

    var body: some View {
        Group {
            if let marker {
                Text(verbatim: marker)
                    .font(.body.weight(.bold).monospacedDigit())
                    .foregroundStyle(kind.tint)
            } else {
                Image(systemName: kind.bullet)
                    .font(kind.hasBulletIcon ? .body : .system(size: 7))
                    .foregroundStyle(kind.tint)
            }
        }
        .frame(width: 24)
        .accessibilityHidden(true)
    }
}

/// 칩을 줄바꿈하며 늘어놓는다 ("햄, 소시지, 베이컨 …")
private struct GuideChipFlow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map { $0.width }.max() ?? 0
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: min(size.width, bounds.width), height: size.height))
                x += min(size.width, bounds.width) + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(ProposedViewSize(width: width, height: nil))
            let itemWidth = min(size.width, width)
            if !current.indices.isEmpty, current.width + spacing + itemWidth > width {
                rows.append(current)
                current = Row()
            }
            current.width += (current.indices.isEmpty ? 0 : spacing) + itemWidth
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}

/// 지금 챙길 끼니 — 끼니 시간대면 그 끼니, 간식 시간인데 가이드에 간식이 있으면 간식, 아니면 다음 끼니
enum DietGuideClock {
    static func currentMeal(store: DietGuideStore, now: Date = Date()) -> MealType {
        let calendar = Calendar.current
        let manager = NotificationManager.shared
        let schedule = MealSchedule.saved ?? MealSchedule(
            breakfast: MealSchedule.minute(of: manager.breakfastTime, calendar: calendar),
            lunch: MealSchedule.minute(of: manager.lunchTime, calendar: calendar),
            dinner: MealSchedule.minute(of: manager.dinnerTime, calendar: calendar))
        let minute = MealSchedule.minute(of: now, calendar: calendar)
        if let meal = schedule.mainMeal(atMinute: minute) { return meal }
        if !store.hints(for: .snack1).isEmpty { return .snack1 }
        return schedule.currentOrNextMainMeal(atMinute: minute)
    }
}

/// 인라인 마크다운(**굵게** 등)을 살린 글
private func guideText(_ markdown: String) -> Text {
    let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
    return Text((try? AttributedString(markdown: markdown, options: options)) ?? AttributedString(markdown))
}

// MARK: - 화면

struct DietGuideView: View {
    @ObservedObject private var store = DietGuideStore.shared
    @ObservedObject private var notificationManager = NotificationManager.shared
    @State private var editorDraft: EditorDraft?
    @State private var showingPresets = false
    @State private var showingRuleImport = false
    @ObservedObject private var habits = HabitStore.shared

    /// 편집기를 열 때 처음 넣어 둘 글
    struct EditorDraft: Identifiable {
        let id = UUID()
        let text: String
        /// 붙여 넣은 글은 어떻게 보이는지부터 보여 준다
        var startsInPreview = false
    }

    var body: some View {
        Group {
            if store.hasGuide {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        nowCard
                        rulesCard
                        DietGuideContent(guide: store.guide, currentMeal: DietGuideClock.currentMeal(store: store),
                                         currentWeek: store.currentWeek(), restartWeeks: store.restartWeeks)
                        optionsCard
                    }
                    .padding(16)
                }
                .background(Color(.systemGroupedBackground))
            } else {
                emptyState
            }
        }
        .navigationTitle(Text("내 식단 가이드", comment: "Screen title: the diet plan the user pasted in"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if store.hasGuide {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showingPresets = true
                    } label: {
                        Label {
                            Text("추천 식단", comment: "Button/title: ready-made diet guides to pick from")
                        } icon: {
                            Image(systemName: "books.vertical")
                        }
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        editorDraft = EditorDraft(text: store.text)
                    } label: {
                        Label("편집", systemImage: "pencil")
                    }
                }
            }
        }
        .sheet(isPresented: $showingPresets) {
            DietGuidePresetPicker()
        }
        .sheet(isPresented: $showingRuleImport) {
            NavigationStack { RuleImportView(rules: store.guide.rules) }
        }
        #if DEBUG
        .onAppear {
            // 검증용: OPEN_RULE_IMPORT_FOR_TEST=1 이면 규칙 고르기를 바로 연다
            // "import" 면 화면을 거치지 않고 바로 체크 목록에 넣는다 (홈 카드를 볼 때)
            let ruleHook = ProcessInfo.processInfo.environment["OPEN_RULE_IMPORT_FOR_TEST"]
            if ruleHook == "1", !store.guide.rules.isEmpty {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { showingRuleImport = true }
            } else if ruleHook == "import" {
                habits.importRules(store.guide.rules, replacingOthers: true)
            }
            // 검증용: OPEN_DIET_PRESETS_FOR_TEST=1 이면 추천 식단을 바로 연다
            if ProcessInfo.processInfo.environment["OPEN_DIET_PRESETS_FOR_TEST"] == "1" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { showingPresets = true }
            }
        }
        #endif
        .sheet(item: $editorDraft) { draft in
            DietGuideEditor(initialText: draft.text, canDelete: store.hasGuide, startsInPreview: draft.startsInPreview)
        }
    }

    // MARK: 지금 끼니

    @ViewBuilder private var nowCard: some View {
        let meal = DietGuideClock.currentMeal(store: store)
        let hints = Array(store.hints(for: meal).prefix(4))
        if !hints.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Label {
                    Text("지금 \(meal.displayName)", comment: "Diet guide: header of the card for the current meal; argument is the meal name")
                        .font(.headline)
                } icon: {
                    Image(systemName: meal.symbolName).foregroundStyle(meal.symbolColor)
                }
                ForEach(Array(hints.enumerated()), id: \.offset) { _, hint in
                    HintRow(hint: hint)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 16).fill(meal.symbolColor.opacity(0.12)))
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: 규칙 챙겨 받기

    /// 가이드에 규칙표가 있으면: 줄마다 날마다 챙길 것으로 넣게 한다. 이미 넣었으면 그렇다고만 알린다
    @ViewBuilder private var rulesCard: some View {
        let rules = store.guide.rules
        if !rules.isEmpty {
            let imported = rules.allSatisfy { rule in habits.stamps.contains(rule) }
            VStack(alignment: .leading, spacing: 10) {
                Label {
                    Text("이 규칙들을 날마다 챙겨 드릴까요?", comment: "Diet guide card title: offer to help the user keep the rules in their guide every day")
                        .font(.headline)
                } icon: {
                    Image(systemName: "checklist").foregroundStyle(Color.accentColor)
                }
                Text(rules.map { "\($0.symbol) \($0.displayName)" }.joined(separator: "  "))
                    .fixedSize(horizontal: false, vertical: true)
                Text("때가 되면 먼저 알려 드리고, 해낸 것은 홈에서 눌러 남겨요.",
                     comment: "Diet guide card description: reminders arrive ahead of time and the user taps what they did on the home screen")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if imported {
                    Label {
                        Text("홈에서 챙겨 드리고 있어요", comment: "Diet guide card status: the rules are already being looked after on the home screen")
                    } icon: {
                        Image(systemName: "checkmark.circle.fill")
                    }
                    .foregroundStyle(.green)
                } else {
                    Button {
                        showingRuleImport = true
                    } label: {
                        Text("챙겨 받기", comment: "Diet guide button: start getting help with the rules in the guide")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemGroupedBackground)))
        }
    }

    // MARK: 알림 · 홈

    private var remindersOn: Bool {
        notificationManager.notificationsEnabled && notificationManager.mealRemindersEnabled
    }

    private var optionsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle(isOn: $store.showsOnHome) {
                Text("홈에서 알려 주기", comment: "Diet guide toggle: show what to eat now at the top of the home screen")
            }
            Toggle(isOn: $store.inReminders) {
                Text("끼니 알림에 함께 보내기", comment: "Diet guide toggle: include what to eat in the meal reminder notification")
            }
            Text("끼니 알림이 오면 그 끼니에 먹을 것을 맨 앞에 적어 보내요.",
                 comment: "Diet guide: explains the reminder toggle")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if store.inReminders, !remindersOn {
                Button {
                    notificationManager.requestAuthorization { granted in
                        if granted { notificationManager.mealRemindersEnabled = true }
                    }
                } label: {
                    Label {
                        Text("끼니 알림 켜기", comment: "Diet guide button: turn on meal reminders")
                    } icon: {
                        Image(systemName: "bell.badge")
                    }
                }
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemGroupedBackground)))
    }

    // MARK: 아직 없을 때

    private var emptyState: some View {
        ScrollView {
            VStack(spacing: 18) {
                Image(systemName: "list.clipboard")
                    .font(.system(size: 52))
                    .foregroundStyle(Color.accentColor)
                    .padding(.top, 32)
                    .accessibilityHidden(true)
                Text("먹을 것, 피할 것을 적어 두세요", comment: "Diet guide empty state title")
                    .font(.title3.bold())
                    .multilineTextAlignment(.center)
                Text("병원이나 영양사에게 받은 식단을 그대로 붙여 넣으면, 세끼가 기억해 두고 끼니마다 그때 먹을 것을 알려 드려요.",
                     comment: "Diet guide empty state description")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(spacing: 12) {
                    // 받아 온 식단이 없어도 목표만 고르면 시작할 수 있게
                    Button {
                        showingPresets = true
                    } label: {
                        Label {
                            Text("추천 식단에서 고르기", comment: "Diet guide empty state button: pick a ready-made diet guide")
                        } icon: {
                            Image(systemName: "books.vertical")
                        }
                        .frame(maxWidth: 260)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)

                    PasteButton(payloadType: String.self) { strings in
                        let pasted = strings.joined(separator: "\n")
                        _Concurrency.Task { @MainActor in
                            editorDraft = EditorDraft(text: pasted, startsInPreview: true)
                        }
                    }
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)

                    Button {
                        editorDraft = EditorDraft(text: "")
                    } label: {
                        Label {
                            Text("직접 쓰기", comment: "Diet guide button: write the plan by hand")
                        } icon: {
                            Image(systemName: "square.and.pencil")
                        }
                        .frame(maxWidth: 260)
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)

                    Button {
                        editorDraft = EditorDraft(text: DietGuideEditor.template)
                    } label: {
                        Label {
                            Text("틀로 시작하기", comment: "Diet guide button: start from a fill-in template")
                        } icon: {
                            Image(systemName: "doc.text")
                        }
                        .frame(maxWidth: 260)
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
                }
                .padding(.top, 6)
            }
            .padding(24)
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - 가이드 본문 (화면 · 편집기 미리보기가 같이 쓴다)

struct DietGuideContent: View {
    let guide: DietGuide
    var currentMeal: MealType?
    var currentWeek: Int?
    var restartWeeks: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let title = guide.title {
                guideText(title)
                    .font(.title2.bold())
                    .padding(.horizontal, 4)
            }
            ForEach(guide.sections) { section in
                SectionCard(section: section, currentMeal: currentMeal, currentWeek: currentWeek, restartWeeks: restartWeeks)
            }
        }
    }
}

private struct SectionCard: View {
    let section: DietGuide.Section
    let currentMeal: MealType?
    let currentWeek: Int?
    let restartWeeks: (() -> Void)?

    private var tint: Color { section.kind.tint }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !section.title.isEmpty {
                header
            }
            ForEach(Array(section.blocks.enumerated()), id: \.offset) { _, block in
                blockView(block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemGroupedBackground)))
        .overlay(alignment: .leading) {
            // 섹션 성격을 왼쪽 띠로 한 번 더 (색만으로 구분하지 않게 아이콘도 둔다)
            UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 16)
                .fill(tint)
                .frame(width: 5)
                .accessibilityHidden(true)
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Group {
                // 성격을 못 알아본 섹션("🐔 닭")은 글쓴이가 붙인 이모지를 그대로 아이콘으로
                if let emoji = section.emoji, section.kind == .other || section.kind == .plan {
                    Text(verbatim: emoji)
                        .font(.title3)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(tint.opacity(0.15)))
                } else {
                    Image(systemName: section.kind.symbol)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(tint))
                }
            }
            .accessibilityHidden(true)
            guideText(section.title)
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if section.kind == .schedule, let currentWeek {
                Menu {
                    if let restartWeeks {
                        Button {
                            restartWeeks()
                        } label: {
                            Label {
                                Text("오늘부터 1주차로 다시 세기", comment: "Diet guide menu: restart the week count from today")
                            } icon: {
                                Image(systemName: "arrow.counterclockwise")
                            }
                        }
                    }
                } label: {
                    Text("\(currentWeek)주차", comment: "Diet guide: current week number since the plan started, e.g. 2주차 / Week 2")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(tint)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(tint.opacity(0.15)))
                }
            }
        }
    }

    @ViewBuilder
    private func blockView(_ block: DietGuide.Block) -> some View {
        switch block {
        case .subheading(let text):
            guideText(text)
                .font(.headline)
                .foregroundStyle(.secondary)
                .padding(.top, 4)
                .accessibilityAddTraits(.isHeader)
        case .item(let item):
            itemRow(item)
        case .callout(let item):
            calloutView(item)
        case .text(let text):
            if let chips = Self.chips(in: text) {
                chipsView(chips)
            } else {
                guideText(text)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .note(let text):
            noteView(text)
        case .table(let table):
            tableView(table)
        }
    }

    private func mealOf(_ label: String?) -> MealType? {
        guard let label, section.kind == .plan || section.kind == .other else { return nil }
        return DietGuide.meal(named: label) { [$0.displayName] }
    }

    @ViewBuilder
    private func itemRow(_ item: DietGuide.Item) -> some View {
        let meal = mealOf(item.label)
        let isNow = meal != nil && meal == currentMeal.map { $0.isSnack ? .snack1 : $0 }
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            if let meal {
                Image(systemName: meal.symbolName)
                    .foregroundStyle(meal.symbolColor)
                    .frame(width: 24)
                    .accessibilityHidden(true)
            } else {
                GuideBullet(kind: item.grade ?? section.kind, marker: item.marker)
            }
            VStack(alignment: .leading, spacing: 2) {
                if let label = item.label {
                    HStack(spacing: 6) {
                        guideText(label).font(.body.weight(.semibold))
                        if isNow {
                            Text("지금", comment: "Diet guide badge: this meal is the current one")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .background(Capsule().fill(meal?.symbolColor ?? tint))
                        }
                    }
                    if !item.text.isEmpty {
                        guideText(item.text)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    guideText(item.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(isNow ? 8 : 0)
        .background {
            if isNow, let meal {
                RoundedRectangle(cornerRadius: 10).fill(meal.symbolColor.opacity(0.12))
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// > 인용 · 💡 도움말 상자
    private func noteView(_ text: String) -> some View {
        let isTip = text.hasPrefix("💡")
        let body = isTip ? String(text.dropFirst()).trimmingCharacters(in: .whitespaces) : text
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: isTip ? "lightbulb.fill" : "info.circle.fill")
                .foregroundStyle(isTip ? Color.barley : Color.secondary)
                .accessibilityHidden(true)
            guideText(body)
                .foregroundStyle(isTip ? .primary : .secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(isTip ? Color.barley.opacity(0.12) : Color(.tertiarySystemFill)))
        .accessibilityElement(children: .combine)
    }

    /// 쉼표로 늘어놓은 짧은 낱말들 ("햄, 소시지, 베이컨, 스팸") 이면 칩으로. 문장이면 nil
    static func chips(in text: String) -> [String]? {
        let plain = DietGuide.plain(text)
        guard !plain.hasSuffix("."), !plain.hasSuffix("다") else { return nil }
        var parts: [String] = []
        var depth = 0
        var currentPart = ""
        for ch in plain {   // 괄호 안 쉼표는 나누지 않는다: "육포(가당)"
            if ch == "(" { depth += 1 }
            if ch == ")" { depth = max(0, depth - 1) }
            if (ch == "," || ch == "、" || ch == "，") && depth == 0 {
                parts.append(currentPart); currentPart = ""
            } else {
                currentPart.append(ch)
            }
        }
        parts.append(currentPart)
        let items = parts.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard items.count >= 3, items.allSatisfy({ $0.count <= 16 }) else { return nil }
        return items
    }

    private func chipsView(_ chips: [String]) -> some View {
        GuideChipFlow(spacing: 8) {
            ForEach(Array(chips.enumerated()), id: \.offset) { _, chip in
                Text(chip)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .foregroundStyle(section.kind == .other ? Color.primary : tint)
                    .background(Capsule().fill(tint.opacity(0.13)))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(chips.joined(separator: ", ")))
    }

    private func calloutView(_ item: DietGuide.Item) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "star.fill")
                .foregroundStyle(.barley)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                if let label = item.label {
                    guideText(label).font(.headline)
                }
                guideText(item.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.barley.opacity(0.15)))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func tableView(_ table: DietGuide.Table) -> some View {
        if table.isComparison {
            comparisonView(table)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(table.rows.enumerated()), id: \.offset) { index, row in
                    if index > 0 { Divider().padding(.vertical, 8) }
                    if section.kind == .schedule {
                        scheduleRow(row)
                    } else {
                        tableRow(row, grade: table.rowGrades[index])
                    }
                }
            }
        }
    }

    /// "🟢 좋은 조리법 | 🔴 피할 조리법" — 칸마다 따로 모아 위아래로 (좁은 화면에서 두 칸을 나란히 두면 글이 잘게 부서진다)
    private func comparisonView(_ table: DietGuide.Table) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(table.headers.enumerated()), id: \.offset) { column, header in
                let kind = table.columnGrades[column] ?? section.kind
                VStack(alignment: .leading, spacing: 6) {
                    guideText(header)
                        .font(.headline)
                        .foregroundStyle(kind.tint)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(Array(table.rows.enumerated()), id: \.offset) { _, row in
                        if column < row.count, !row[column].isEmpty {
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                GuideBullet(kind: kind)
                                guideText(row[column]).fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
        }
    }

    /// 첫 칸은 굵게, 나머지 칸은 아래에 한 줄로 (좁은 화면에서도 표가 깨지지 않게)
    private func tableRow(_ row: [String], grade: DietGuide.Kind?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            GuideBullet(kind: grade ?? section.kind)
            VStack(alignment: .leading, spacing: 2) {
                if let first = row.first {
                    guideText(first)
                        .font(.body.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                let rest = row.dropFirst().filter { !$0.isEmpty }
                if !rest.isEmpty {
                    guideText(rest.joined(separator: " · "))
                        .foregroundStyle(grade == nil && section.kind == .limit ? AnyShapeStyle(tint) : AnyShapeStyle(.secondary))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    /// 일정 표: "1주차 | 금지 목록부터 끊기" — 이번 주 줄을 칠한다
    private func scheduleRow(_ row: [String]) -> some View {
        let label = row.first ?? ""
        let isNow = currentWeek.flatMap { week in DietGuide.weeks(in: label)?.contains(week) } ?? false
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            guideText(label)
                .font(.body.weight(.semibold))
                .foregroundStyle(isNow ? .white : tint)
                .padding(.horizontal, 10)
                .padding(.vertical, 2)
                .background(Capsule().fill(isNow ? tint : tint.opacity(0.15)))
                .fixedSize()
            guideText(row.dropFirst().filter { !$0.isEmpty }.joined(separator: " · "))
                .fontWeight(isNow ? .semibold : .regular)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(isNow ? Text("이번 주", comment: "Diet guide accessibility: this schedule row is the current week") : Text(verbatim: ""))
    }
}

/// 챙길 것 한 줄 — 조심할 것은 빨강 · 주황 표시
struct HintRow: View {
    let hint: DietGuide.Hint

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: hint.isCaution ? hint.kind.bullet : "checkmark.circle.fill")
                .foregroundStyle(hint.isCaution ? hint.kind.tint : .greens)
                .accessibilityHidden(true)
            Text(hint.text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - 편집기

struct DietGuideEditor: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = DietGuideStore.shared
    @State private var draft: String
    @State private var showsPreview = false
    @State private var confirmingDelete = false
    let canDelete: Bool

    init(initialText: String, canDelete: Bool, startsInPreview: Bool = false) {
        _draft = State(initialValue: initialText)
        _showsPreview = State(initialValue: startsInPreview)
        self.canDelete = canDelete
    }

    /// 처음 쓰는 사람을 위한 틀 — 제목 앞 이모지로 섹션을 알아보므로 어느 언어로 옮겨도 그대로 읽힌다
    static var template: String {
        String(localized: "dietGuide.template", defaultValue: """
        ## 🚫 금지
        -

        ## ⬇️ 줄이기
        -

        ## ✅ 드세요
        -

        ## 🍽️ 하루 예시
        - **아침**:
        - **점심**:
        - **저녁**:
        - **간식**:
        """, comment: "Diet guide fill-in template. Keep the markdown (##, -, **), the emoji and the line breaks; translate the headings and use the app's own meal names (Breakfast, Lunch, Dinner, Snack).")
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker(selection: $showsPreview) {
                    Text("쓰기", comment: "Diet guide editor tab: edit the text").tag(false)
                    Text("미리보기", comment: "Diet guide editor tab: preview how it will look").tag(true)
                } label: {
                    EmptyView()
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                if showsPreview {
                    ScrollView {
                        let guide = DietGuide.parse(draft)
                        if guide.isEmpty {
                            Text("아직 적은 내용이 없어요", comment: "Diet guide editor preview: nothing written yet")
                                .foregroundStyle(.secondary)
                                .padding(.top, 40)
                        } else {
                            DietGuideContent(guide: guide, currentWeek: store.currentWeek() ?? 1)
                                .padding(16)
                        }
                    }
                    .background(Color(.systemGroupedBackground))
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        TextEditor(text: $draft)
                            .font(.body.monospaced())
                            .scrollContentBackground(.hidden)
                            .padding(8)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
                            .overlay(alignment: .topLeading) {
                                if draft.isEmpty {
                                    Text("예) 술 끊기\n아침은 오트밀\n저녁 8시 이후 금식", comment: "Diet guide editor placeholder: a few example lines")
                                        .foregroundStyle(.tertiary)
                                        .padding(.horizontal, 13)
                                        .padding(.vertical, 16)
                                        .allowsHitTesting(false)
                                }
                            }
                        Text("## 제목, - 목록, | 표 | 를 알아봐요. 제목에 🚫 ⬇️ ✅ 🍽️ 📅 를 붙이면 금지 · 줄이기 · 드세요 · 하루 예시 · 일정으로 나눠 보여요. 그냥 줄마다 적어도 괜찮아요.",
                             comment: "Diet guide editor help: which markdown is understood and what the heading emoji mean")
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if draft.isEmpty {
                            Button {
                                draft = Self.template
                            } label: {
                                Label {
                                    Text("틀로 시작하기")
                                } icon: {
                                    Image(systemName: "doc.text")
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                }
            }
            .navigationTitle(Text("내 식단 가이드"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장", systemImage: "checkmark") {
                        store.save(draft)
                        dismiss()
                    }
                    .disabled(DietGuide.parse(draft).isEmpty && !canDelete)
                }
                if canDelete {
                    ToolbarItem(placement: .bottomBar) {
                        Button(role: .destructive) {
                            confirmingDelete = true
                        } label: {
                            Label {
                                Text("가이드 지우기", comment: "Diet guide editor button: delete the whole guide")
                            } icon: {
                                Image(systemName: "trash")
                            }
                        }
                    }
                }
            }
            .confirmationDialog(Text("가이드를 지울까요?", comment: "Diet guide delete confirmation title"),
                                isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button(role: .destructive) {
                    store.delete()
                    dismiss()
                } label: {
                    Text("가이드 지우기")
                }
            }
            .interactiveDismissDisabled(draft != store.text)
        }
    }
}

// MARK: - 추천 식단

/// 지금 앱이 쓰는 언어 ("ko", "en", "ja" …) — 추천 식단 본문은 한국어 · 영어 두 벌
private var presetLanguage: String {
    Bundle.main.preferredLocalizations.first ?? "en"
}

struct DietGuidePresetPicker: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(DietGuidePreset.all) { preset in
                        NavigationLink {
                            DietGuidePresetPreview(preset: preset) { dismiss() }
                        } label: {
                            HStack(alignment: .top, spacing: 14) {
                                Text(verbatim: preset.emoji)
                                    .font(.title)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(verbatim: preset.title(language: presetLanguage))
                                        .font(.headline)
                                    Text(verbatim: preset.summary(language: presetLanguage))
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                } footer: {
                    disclaimer
                }
            }
            .navigationTitle(Text("추천 식단"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소", systemImage: "xmark") { dismiss() }
                }
            }
        }
    }

    private var disclaimer: some View {
        Text("일반적인 건강 식단 예시예요. 병원에서 받은 식단이나 지시가 있으면 그것을 먼저 따르세요.",
             comment: "Diet guide presets disclaimer: these are general examples, follow your doctor's instructions first")
            .font(.body)
    }
}

/// 추천 식단 하나를 미리 보고 "이 식단 쓰기"
private struct DietGuidePresetPreview: View {
    let preset: DietGuidePreset
    let done: () -> Void
    @ObservedObject private var store = DietGuideStore.shared
    @State private var confirming = false

    private var body_: String { preset.body(language: presetLanguage) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("일반적인 건강 식단 예시예요. 병원에서 받은 식단이나 지시가 있으면 그것을 먼저 따르세요.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
                DietGuideContent(guide: DietGuide.parse(body_))
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(Text(verbatim: preset.title(language: presetLanguage)))
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button {
                if store.hasGuide { confirming = true } else { use(append: false) }
            } label: {
                Text("이 식단 쓰기", comment: "Diet guide preset button: use this ready-made guide")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
        .confirmationDialog(Text("이미 가이드가 있어요", comment: "Diet guide preset dialog title: a guide already exists"),
                            isPresented: $confirming, titleVisibility: .visible) {
            Button {
                use(append: true)
            } label: {
                Text("지금 가이드 아래에 덧붙이기", comment: "Diet guide preset: add below the current guide")
            }
            Button(role: .destructive) {
                use(append: false)
            } label: {
                Text("지금 가이드를 바꾸기", comment: "Diet guide preset: replace the current guide")
            }
        }
    }

    private func use(append: Bool) {
        store.save(append ? store.text + "\n\n" + body_ : body_)
        done()
    }
}
