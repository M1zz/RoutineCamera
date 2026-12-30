//
//  GroupsView.swift
//  RoutineCamera
//
//  그룹: 만들기 / 초대 코드로 참여 / 그룹 멤버 전원의 기록 보기
//

import SwiftUI
import RoutineCameraCore
import LeeoKit

struct GroupsView: View {
    @ObservedObject var friendManager = FriendManager.shared
    @ObservedObject private var subscription = SubscriptionManager.shared
    @Environment(\.dismiss) var dismiss

    @State private var showingCreate = false
    @State private var showingPaywall = false
    @State private var showingJoin = false
    @State private var leaveTarget: FriendGroup?
    @State private var isLeaving = false
    @State private var leaveError: String?

    // 무료는 그룹 하나까지 만든다 (참여는 제한 없음) — 넘으면 세끼 프로 안내
    private func startCreatingGroup() {
        let owned = friendManager.groups.filter { $0.ownerId == friendManager.myUserId }.count
        if subscription.allows(.groupCreate, current: owned) {
            showingCreate = true
        } else {
            showingPaywall = true
        }
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("그룹")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("닫기", systemImage: "xmark") { dismiss() }
                            .disabled(isLeaving)
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Menu {
                            Button {
                                startCreatingGroup()
                            } label: {
                                Label("그룹 만들기", systemImage: "plus.circle")
                            }
                            Button {
                                showingJoin = true
                            } label: {
                                Label("코드로 참여", systemImage: "person.badge.key")
                            }
                        } label: {
                            Image(systemName: "plus")
                                .scaledFont(size: 18, weight: .semibold)
                        }
                        .disabled(isLeaving)
                        .accessibilityLabel("그룹 만들기 또는 참여")
                    }
                }
                .sheet(isPresented: $showingCreate) {
                    CreateGroupSheet { name, visibility in
                        try await friendManager.createGroup(name: name, visibility: visibility)
                    }
                }
                .proPaywall(isPresented: $showingPaywall, lead: .groupCreate)
                .sheet(isPresented: $showingJoin) {
                    JoinGroupSheet { code in
                        try await friendManager.joinGroup(inviteCode: code)
                    }
                }
                .alert("그룹 나가기", isPresented: Binding(
                    get: { leaveTarget != nil },
                    set: { if !$0 { leaveTarget = nil } }
                )) {
                    Button("취소", role: .cancel) { leaveTarget = nil }
                    Button("나가기", role: .destructive) {
                        if let group = leaveTarget {
                            leave(group)
                        }
                    }
                } message: {
                    if let group = leaveTarget, group.ownerId == friendManager.myUserId {
                        Text("내가 만든 그룹이라 나가면 그룹 자체가 삭제되고, 멤버 전원이 볼 수 없게 됩니다.")
                    } else {
                        Text("그룹에서 나가면 멤버들의 기록을 볼 수 없어요. 초대 코드로 다시 참여할 수 있습니다.")
                    }
                }
                .alert("나가기 실패", isPresented: Binding(
                    get: { leaveError != nil },
                    set: { if !$0 { leaveError = nil } }
                )) {
                    Button("확인", role: .cancel) { leaveError = nil }
                } message: {
                    Text(leaveError ?? "")
                }
                .overlay {
                    if isLeaving {
                        StatusOverlay(text: "그룹에서 나가는 중...")
                    }
                }
                .task {
                    await friendManager.loadMyGroups()
                }
        }
    }

    /// 로딩 중 / 실패 / 비어 있음 / 목록을 분명히 구분해서 보여준다.
    /// (불러오는 중인데 "그룹이 없어요"가 뜨면 사용자가 실패했다고 오해한다)
    @ViewBuilder private var content: some View {
        if friendManager.isLoadingGroups && friendManager.groups.isEmpty {
            VStack(spacing: 12) {
                ProgressView()
                Text("그룹 목록을 불러오는 중...")
                    .font(.body)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = friendManager.groupsError, friendManager.groups.isEmpty {
            failureState(error)
        } else if friendManager.groups.isEmpty {
            emptyState
        } else {
            VStack(spacing: 0) {
                if let error = friendManager.groupsError {
                    warningBanner(String(localized: "목록을 새로 고치지 못했어요. \(error)", comment: "Banner: group list refresh failed; argument is the error message"))
                }
                groupList
            }
        }
    }

    private func failureState(_ message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.icloud")
                .font(.system(size: 50))
                .foregroundColor(.gochujang)
                .accessibilityHidden(true)

            Text("그룹 목록을 불러오지 못했어요")
                .scaledFont(size: 17, weight: .semibold)

            Text(message)
                .scaledFont(size: 17)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            Button("다시 시도") {
                _Concurrency.Task { await friendManager.loadMyGroups() }
            }
            .scaledFont(size: 17, weight: .semibold)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func warningBanner(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.gochujang)
                .accessibilityHidden(true)
            Text(text)
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.gochujang.opacity(0.12))
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "person.3")
                .font(.system(size: 60))
                .foregroundColor(.gray)
                .accessibilityHidden(true)

            Text("아직 그룹이 없어요")
                .scaledFont(size: 18, weight: .semibold)
                .foregroundColor(.secondary)

            HStack(spacing: 12) {
                Button {
                    startCreatingGroup()
                } label: {
                    Label("그룹 만들기", systemImage: "plus.circle")
                        .scaledFont(size: 17, weight: .semibold)
                        .foregroundColor(.onGochujang)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .background(Color.accentColor)
                        .cornerRadius(10)
                }

                Button {
                    showingJoin = true
                } label: {
                    Label("코드로 참여", systemImage: "person.badge.key")
                        .scaledFont(size: 17, weight: .semibold)
                        .foregroundColor(.accentColor)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .background(Color.accentColor.opacity(0.12))
                        .cornerRadius(10)
                }
            }
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var groupList: some View {
        List {
            ForEach(friendManager.groups) { group in
                NavigationLink(destination: GroupFeedView(group: group)) {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(Color.purple.opacity(0.12))
                                .frame(width: 46, height: 46)
                            Image(systemName: "person.3.fill")
                                .foregroundColor(.purple)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text(group.name)
                                .scaledFont(size: 17, weight: .semibold)

                            HStack(spacing: 6) {
                                Text(group.inviteCode)
                                    .scaledFont(size: 17, design: .monospaced)
                                    .foregroundColor(.secondary)

                                if group.ownerId == friendManager.myUserId {
                                    Text("방장")
                                        .scaledFont(size: 17, weight: .semibold)
                                        .foregroundColor(.purple)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.purple.opacity(0.12))
                                        .cornerRadius(4)
                                }

                                Label(group.visibility.title, systemImage: group.visibility.symbolName)
                                    .scaledFont(size: 17, weight: .semibold)
                                    .foregroundColor(.secondary)
                                    .labelStyle(.titleAndIcon)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) {
                        leaveTarget = group
                    } label: {
                        Label("나가기", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                }
            }
        }
        .listStyle(.plain)
        .refreshable {
            await friendManager.loadMyGroups()
        }
        .disabled(isLeaving)
    }

    private func leave(_ group: FriendGroup) {
        isLeaving = true
        leaveTarget = nil

        _Concurrency.Task {
            do {
                try await friendManager.leaveGroup(group)
            } catch {
                leaveError = FriendManager.readableMessage(for: error)
            }
            isLeaving = false
        }
    }
}

/// 화면 전체를 덮는 진행 표시 — 무슨 일이 진행 중인지 문구로 밝힌다
struct StatusOverlay: View {
    let text: LocalizedStringKey

    var body: some View {
        ZStack {
            LeeoScrim(dim: 0.25)

            VStack(spacing: 12) {
                ProgressView()
                Text(text)
                    .font(.body)
                    .foregroundColor(.primary)
            }
            .padding(24)
            .background(.regularMaterial)
            .cornerRadius(14)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(text)
    }
}

// MARK: - 그룹 만들기

struct CreateGroupSheet: View {
    /// 성공하면 만들어진 그룹을 돌려준다. 실패는 던진다.
    let onCreate: (String, GroupVisibility) async throws -> FriendGroup

    @State private var name = ""
    @State private var visibility: GroupVisibility = .full
    @State private var phase: Phase = .input
    @FocusState private var isNameFocused: Bool
    @Environment(\.dismiss) var dismiss

    enum Phase: Equatable {
        case input
        case working
        case failed(String)
        case done(FriendGroup)
    }

    private var isWorking: Bool { phase == .working }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Group {
                if case .done(let group) = phase {
                    successView(group)
                } else {
                    inputView
                }
            }
            .navigationTitle("그룹 만들기")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("취소", systemImage: "xmark") { dismiss() }
                        .disabled(isWorking)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("완료", systemImage: "checkmark") { isNameFocused = false }
                }
            }
            .interactiveDismissDisabled(isWorking)
        }
    }

    private var inputView: some View {
        ScrollView {
            inputContent
        }
        .scrollDismissesKeyboard(.interactively)
        // 빈 곳을 누르면 키보드가 내려가도록 (스크롤 제스처와 충돌하지 않는 탭 제스처)
        .simultaneousGesture(
            TapGesture().onEnded { isNameFocused = false }
        )
    }

    private var inputContent: some View {
        VStack(spacing: 24) {
            Text("그룹을 만들면 6자리 초대 코드가 생겨요.\n코드를 받은 사람은 누구나 참여할 수 있습니다.")
                .scaledFont(size: 17)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 16)

            TextField("예: 우리 회사 점심팀", text: $name)
                .scaledFont(size: 18)
                .multilineTextAlignment(.center)
                .focused($isNameFocused)
                .submitLabel(.done)
                .onSubmit { isNameFocused = false }
                .padding()
                .background(Color(.systemGray6))
                .cornerRadius(12)
                .padding(.horizontal)
                .disabled(isWorking)
                .onChange(of: name) { _, _ in
                    if case .failed = phase { phase = .input }
                }

            VStack(alignment: .leading, spacing: 8) {
                Text("서로에게 보여줄 범위")
                    .scaledFont(size: 17, weight: .semibold)
                    .foregroundColor(.secondary)

                Picker("공개 범위", selection: $visibility) {
                    ForEach(GroupVisibility.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(isWorking)

                Text(visibility.summary)
                    .font(.body)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Text("나중에 방장이 언제든 바꿀 수 있어요.")
                    .font(.body)
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal)

            if case .failed(let message) = phase {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .scaledFont(size: 17)
                    .foregroundColor(.gochujang)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal)
            }

            Button {
                create()
            } label: {
                HStack(spacing: 8) {
                    if isWorking {
                        ProgressView()
                            .tint(.white)
                    }
                    Text(isWorking ? "그룹을 만드는 중..." : (isRetry ? "다시 시도" : "그룹 만들기"))
                        .scaledFont(size: 18, weight: .semibold)
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(trimmedName.isEmpty || isWorking ? Color.gray : Color.purple)
                .cornerRadius(12)
            }
            .disabled(trimmedName.isEmpty || isWorking)
            .padding(.horizontal)
            // 만들기에 실패하면 단추를 살짝 흔든다
            .leeoShake(trigger: isRetry, when: isRetry)

            if isWorking {
                Text("iCloud에 그룹을 등록하고 있어요. 잠시만 기다려주세요.")
                    .font(.body)
                    .foregroundColor(.secondary)
            }

            Spacer()
        }
    }

    private var isRetry: Bool {
        if case .failed = phase { return true }
        return false
    }

    private func successView(_ group: FriendGroup) -> some View {
        VStack(spacing: 20) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 60))
                .foregroundColor(.greens)

            Text("'\(group.name)' 그룹을 만들었어요")
                .scaledFont(size: 20, weight: .bold)
                .multilineTextAlignment(.center)

            VStack(spacing: 8) {
                Text("초대 코드")
                    .font(.body)
                    .foregroundColor(.secondary)

                HStack(spacing: 10) {
                    Text(group.inviteCode)
                        .scaledFont(size: 30, weight: .bold, design: .monospaced)

                    Button {
                        UIPasteboard.general.string = group.inviteCode
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .scaledFont(size: 18)
                    }
                    .accessibilityLabel("초대 코드 복사")
                }
            }
            .padding()
            .background(Color(.systemGray6))
            .cornerRadius(12)

            ShareLink(item: FriendInvite.message(.init(kind: .group, code: group.inviteCode))) {
                Label("그룹에 초대하기", systemImage: "square.and.arrow.up")
                    .scaledFont(size: 17, weight: .semibold)
            }

            VStack(spacing: 4) {
                Label(group.visibility.title, systemImage: group.visibility.symbolName)
                    .scaledFont(size: 17, weight: .semibold)
                Text("이 코드를 공유하면 상대가 그룹에 참여할 수 있어요.")
                    .scaledFont(size: 17)
                    .foregroundColor(.secondary)
            }
            .multilineTextAlignment(.center)

            Button {
                dismiss()
            } label: {
                Text("완료")
                    .scaledFont(size: 18, weight: .semibold)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(Color.purple)
                    .cornerRadius(12)
            }
            .padding(.horizontal)

            Spacer()
        }
        .padding(.top, 40)
    }

    private func create() {
        guard !isWorking else { return }
        isNameFocused = false
        phase = .working

        _Concurrency.Task {
            do {
                let group = try await onCreate(trimmedName, visibility)
                phase = .done(group)
            } catch {
                phase = .failed(error.localizedDescription)
            }
        }
    }
}

// MARK: - 그룹 참여

struct JoinGroupSheet: View {
    @State var code = ""
    /// 성공하면 참여한 그룹을 돌려준다. 실패는 던진다.
    let onJoin: (String) async throws -> FriendGroup

    @State private var phase: Phase = .input
    @FocusState private var isCodeFocused: Bool
    @Environment(\.dismiss) var dismiss

    enum Phase: Equatable {
        case input
        case working
        case failed(String)
        case done(FriendGroup)
    }

    private var isWorking: Bool { phase == .working }

    private var trimmedCode: String {
        code.uppercased().filter { $0.isLetter || $0.isNumber }
    }

    var body: some View {
        NavigationStack {
            Group {
                if case .done(let group) = phase {
                    successView(group)
                } else {
                    inputView
                }
            }
            .navigationTitle("그룹 참여")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("취소", systemImage: "xmark") { dismiss() }
                        .disabled(isWorking)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("완료", systemImage: "checkmark") { isCodeFocused = false }
                }
            }
            .interactiveDismissDisabled(isWorking)
        }
    }

    private var inputView: some View {
        ScrollView {
            inputContent
        }
        .scrollDismissesKeyboard(.interactively)
        .simultaneousGesture(
            TapGesture().onEnded { isCodeFocused = false }
        )
    }

    private var inputContent: some View {
        VStack(spacing: 24) {
            VStack(spacing: 12) {
                Image(systemName: "person.badge.key")
                    .font(.system(size: 56))
                    .foregroundColor(.purple)

                Text("공유받은 6자리 그룹 코드를 입력하세요.")
                    .scaledFont(size: 17)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.top, 40)

            TextField("예: ABC123", text: $code)
                // 고정폭에는 아랍 글자가 없어 안내 글이 깨진다
                .scaledFont(size: 20, weight: .bold, design: AppTextDirection.isRightToLeft ? .default : .monospaced)
                .multilineTextAlignment(.center)
                .textCase(.uppercase)
                .autocapitalization(.allCharacters)
                .disableAutocorrection(true)
                .focused($isCodeFocused)
                .submitLabel(.done)
                .onSubmit { isCodeFocused = false }
                .padding()
                .background(Color(.systemGray6))
                .cornerRadius(12)
                .padding(.horizontal)
                .disabled(isWorking)
                // 코드가 틀렸거나 참여에 실패하면 입력 칸을 살짝 흔든다
                .leeoShake(trigger: isRetry, when: isRetry)
                .onChange(of: code) { _, _ in
                    if case .failed = phase { phase = .input }
                }

            if case .failed(let message) = phase {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .scaledFont(size: 17)
                    .foregroundColor(.gochujang)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal)
            }

            Button {
                join()
            } label: {
                HStack(spacing: 8) {
                    if isWorking {
                        ProgressView()
                            .tint(.white)
                    }
                    Text(isWorking ? "그룹을 찾는 중..." : (isRetry ? "다시 시도" : "그룹 참여"))
                        .scaledFont(size: 18, weight: .semibold)
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(trimmedCode.count == 6 && !isWorking ? Color.purple : Color.gray)
                .cornerRadius(12)
            }
            .disabled(trimmedCode.count != 6 || isWorking)
            .padding(.horizontal)

            if isWorking {
                Text("코드를 확인하고 그룹에 등록하고 있어요. 잠시만 기다려주세요.")
                    .font(.body)
                    .foregroundColor(.secondary)
            }

            Spacer()
        }
    }

    private var isRetry: Bool {
        if case .failed = phase { return true }
        return false
    }

    private func successView(_ group: FriendGroup) -> some View {
        VStack(spacing: 20) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 60))
                .foregroundColor(.greens)

            Text("'\(group.name)' 그룹에 참여했어요")
                .scaledFont(size: 20, weight: .bold)
                .multilineTextAlignment(.center)

            Text("이제 그룹 화면에서 멤버들의 기록을 볼 수 있어요.")
                .scaledFont(size: 17)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)

            Button {
                dismiss()
            } label: {
                Text("완료")
                    .scaledFont(size: 18, weight: .semibold)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(Color.purple)
                    .cornerRadius(12)
            }
            .padding(.horizontal)

            Spacer()
        }
        .padding(.top, 40)
    }

    private func join() {
        guard !isWorking else { return }
        isCodeFocused = false
        phase = .working

        _Concurrency.Task {
            do {
                let group = try await onJoin(trimmedCode)
                phase = .done(group)
            } catch {
                phase = .failed(error.localizedDescription)
            }
        }
    }
}

// MARK: - 그룹 피드 (멤버 전원의 하루)

struct GroupFeedView: View {
    let group: FriendGroup

    @ObservedObject var friendManager = FriendManager.shared
    @State private var current: FriendGroup
    @State private var members: [GroupMemberInfo] = []
    @State private var mealsByUser: [String: [MealType: MealRecord]] = [:]
    @State private var recordedByUser: [String: Set<MealType>] = [:]
    @State private var date = Calendar.current.startOfDay(for: Date())
    @State private var isLoading = false
    @State private var loadError: String?
    @State private var visibilityError: String?
    @State private var isChangingVisibility = false

    init(group: FriendGroup) {
        self.group = group
        _current = State(initialValue: group)
    }

    private var isOwner: Bool { current.ownerId == friendManager.myUserId }

    private var isToday: Bool {
        Calendar.current.isDateInToday(date)
    }

    /// 사진까지 보여주는 그룹에서, 그 날 기록이 있는 멤버만
    private var membersWithRecords: [GroupMemberInfo] {
        members.filter { !(mealsByUser[$0.id]?.isEmpty ?? true) }
    }

    /// 공개 범위와 무관하게 "이 사람이 그 날 기록했나"를 하나로 본다.
    /// 사진까지 공개하는 그룹은 기록 여부를 따로 안 불러오므로 사진 목록에서 끌어낸다.
    private var recordedMeals: [String: Set<MealType>] {
        switch current.visibility {
        case .record: return recordedByUser
        case .full: return mealsByUser.mapValues { Set($0.keys) }
        }
    }

    private var recordedCount: Int {
        members.filter { !(recordedMeals[$0.id]?.isEmpty ?? true) }.count
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            Divider()

            content
        }
        .navigationTitle(current.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                visibilityMenu
            }
        }
        .overlay {
            if isChangingVisibility {
                StatusOverlay(text: "공개 범위를 바꾸는 중...")
            }
        }
        .alert("변경 실패", isPresented: Binding(
            get: { visibilityError != nil },
            set: { if !$0 { visibilityError = nil } }
        )) {
            Button("확인", role: .cancel) { visibilityError = nil }
        } message: {
            Text(visibilityError ?? "")
        }
        .task {
            await loadMembers()
        }
    }

    // MARK: 공개 범위

    @ViewBuilder private var visibilityMenu: some View {
        if isOwner {
            Menu {
                Picker("공개 범위", selection: Binding(
                    get: { current.visibility },
                    set: { change(to: $0) }
                )) {
                    ForEach(GroupVisibility.allCases) { option in
                        Label(option.title, systemImage: option.symbolName).tag(option)
                    }
                }
            } label: {
                Image(systemName: "slider.horizontal.3")
            }
            .disabled(isChangingVisibility)
            .accessibilityLabel("그룹 공개 범위 설정")
        }
    }

    private func change(to visibility: GroupVisibility) {
        guard visibility != current.visibility, !isChangingVisibility else { return }
        isChangingVisibility = true

        _Concurrency.Task {
            do {
                current = try await friendManager.updateGroupVisibility(current, to: visibility)
                mealsByUser = [:]
                recordedByUser = [:]
                await loadDay()
            } catch {
                visibilityError = error.localizedDescription
            }
            isChangingVisibility = false
        }
    }

    // MARK: 헤더

    private var header: some View {
        VStack(spacing: 10) {
            HStack {
                Button {
                    move(days: -1)
                } label: {
                    Image(systemName: "chevron.backward")
                        .scaledFont(size: 16, weight: .semibold)
                }
                .accessibilityLabel("이전 날")

                Spacer()

                VStack(spacing: 2) {
                    Text(date, format: .dateTime.month().day().weekday(.wide))
                        .scaledFont(size: 17, weight: .semibold)
                    Text("기록 \(recordedCount)명 · 멤버 \(members.count)명")
                        .font(.body)
                        .foregroundColor(.secondary)
                }

                Spacer()

                Button {
                    move(days: 1)
                } label: {
                    Image(systemName: "chevron.forward")
                        .scaledFont(size: 16, weight: .semibold)
                }
                .disabled(isToday)
                .accessibilityLabel("다음 날")
            }
            .padding(.horizontal)

            HStack(spacing: 8) {
                Label(current.visibility.title, systemImage: current.visibility.symbolName)
                    .scaledFont(size: 17, weight: .semibold)
                    .foregroundColor(.purple)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.purple.opacity(0.12))
                    .cornerRadius(6)

                Text(current.inviteCode)
                    .scaledFont(size: 17, weight: .bold, design: .monospaced)

                Button {
                    UIPasteboard.general.string = current.inviteCode
                } label: {
                    Image(systemName: "doc.on.doc")
                        .scaledFont(size: 13)
                }
                .accessibilityLabel("그룹 초대 코드 복사")

                ShareLink(item: FriendInvite.message(.init(kind: .group, code: current.inviteCode))) {
                    Image(systemName: "square.and.arrow.up")
                        .scaledFont(size: 13)
                }
                .accessibilityLabel("그룹에 초대하기")

                if !isToday {
                    Spacer()
                    Button("오늘") {
                        date = Calendar.current.startOfDay(for: Date())
                        _Concurrency.Task { await loadDay() }
                    }
                    .font(.body.weight(.semibold))
                }
            }
            .padding(.horizontal)
        }
        .padding(.vertical, 10)
        .background(Color(.systemBackground))
    }

    // MARK: 본문

    @ViewBuilder private var content: some View {
        if isLoading && members.isEmpty {
            VStack(spacing: 8) {
                ProgressView()
                Text("불러오는 중...")
                    .font(.body)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let loadError {
            VStack(spacing: 10) {
                Image(systemName: "exclamationmark.icloud")
                    .font(.system(size: 44))
                    .foregroundColor(.gochujang)
                    .accessibilityHidden(true)

                Text(loadError)
                    .font(.body)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)

                Button("다시 시도") {
                    _Concurrency.Task { await loadMembers() }
                }
                .scaledFont(size: 17, weight: .semibold)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if members.isEmpty {
            Text("아직 멤버가 없어요")
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            switch current.visibility {
            case .record:
                statusList
            case .full:
                photoFeed
            }
        }
    }

    /// 멤버 그리드 — 올린 사람은 초록, 안 올린 사람은 회색.
    /// 두 공개 범위 모두 맨 위에 둔다. "오늘 누가 아직 안 했나"가 그룹의 핵심이라
    /// 사진을 공개하는 그룹에서도 기록 없는 멤버가 화면에서 사라지면 안 된다.
    private var memberGrid: some View {
        GroupMemberGrid(
            members: members,
            myUserId: friendManager.myUserId,
            recordedByUser: recordedMeals
        )
        .padding(.horizontal)
        .padding(.vertical, 14)
    }

    /// 기록 여부만 공개하는 그룹 — 그리드가 화면 전부다
    private var statusList: some View {
        ScrollView {
            VStack(spacing: 12) {
                memberGrid

                Text("이 그룹은 기록 여부만 공유합니다. 사진과 메모는 서로 보이지 않아요.")
                    .font(.body)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
                    .padding(.bottom, 16)
            }
        }
        .refreshable { await loadDay() }
    }

    /// 사진까지 공개하는 그룹 — 위에 멤버 그리드, 아래에 기록이 있는 멤버의 사진
    @ViewBuilder private var photoFeed: some View {
        ScrollView {
            LazyVStack(spacing: 16) {
                memberGrid

                Divider()
                    .padding(.horizontal)

                if membersWithRecords.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.system(size: 36))
                            .foregroundColor(.gray)
                            .accessibilityHidden(true)
                        Text("이 날은 아무도 기록하지 않았어요")
                            .scaledFont(size: 17, weight: .semibold)
                            .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 40)
                } else {
                    ForEach(membersWithRecords) { member in
                        GroupMemberSection(
                            member: member,
                            isMe: member.id == friendManager.myUserId,
                            meals: mealsByUser[member.id] ?? [:]
                        )
                    }
                }
            }
            .padding(.vertical, 12)
        }
        .refreshable { await loadDay() }
    }

    // MARK: 로딩

    private func move(days: Int) {
        guard let moved = Calendar.current.date(byAdding: .day, value: days, to: date) else { return }
        let today = Calendar.current.startOfDay(for: Date())
        guard moved <= today else { return }
        date = moved
        _Concurrency.Task { await loadDay() }
    }

    private func loadMembers() async {
        isLoading = true
        defer { isLoading = false }

        do {
            members = try await friendManager.loadGroupMembers(groupId: current.id)
            loadError = nil
            await loadDay()
        } catch {
            loadError = String(localized: "멤버를 불러오지 못했어요.\n\(FriendManager.readableMessage(for: error))", comment: "Error: group members failed to load; argument is the reason")
        }
    }

    private func loadDay() async {
        guard !members.isEmpty else { return }
        isLoading = true
        defer { isLoading = false }

        let ids = members.map(\.id)

        do {
            switch current.visibility {
            case .record:
                recordedByUser = try await friendManager.loadGroupMealStatus(userIds: ids, date: date)
            case .full:
                mealsByUser = try await friendManager.loadGroupMeals(userIds: ids, date: date)
            }
            loadError = nil
        } catch {
            loadError = String(localized: "기록을 불러오지 못했어요.\n\(FriendManager.readableMessage(for: error))", comment: "Error: group day entries failed to load; argument is the reason")
        }
    }
}

/// 멤버 한 명 타일 — 그 날 기록했는지를 색으로 보여준다
struct GroupMemberTile: View {
    let member: GroupMemberInfo
    let isMe: Bool
    /// 그 날 기록한 끼니들 (비어 있으면 안 올림)
    let recorded: Set<MealType>

    private var hasRecord: Bool { !recorded.isEmpty }

    private var tint: Color { hasRecord ? .greens : .gray }

    var body: some View {
        VStack(spacing: 6) {
            ZStack(alignment: .bottomTrailing) {
                Circle()
                    .fill(tint.opacity(hasRecord ? 0.18 : 0.12))
                    .frame(width: 56, height: 56)
                    .overlay(
                        Circle().stroke(hasRecord ? Color.greens.opacity(0.7) : Color.clear,
                                        lineWidth: 2)
                    )
                    .overlay(
                        Text(String(member.nickname.prefix(1)))
                            .scaledFont(size: 22, weight: .bold)
                            .foregroundColor(hasRecord ? .greens : .secondary)
                    )

                // 색만으로 구분하지 않는다 — 색각 이상에서도 읽히도록 기호를 함께 둔다
                Image(systemName: hasRecord ? "checkmark.circle.fill" : "minus.circle.fill")
                    .scaledFont(size: 17)
                    .foregroundStyle(.white, hasRecord ? Color.greens : Color.gray)
                    .offset(x: 2, y: 2)
            }

            // 이름이 길어도 "(나)" 가 잘려 나가지 않게 두 줄까지
            Text(isMe ? String(localized: "\(member.nickname) (나)", comment: "Member name marked as the current user") : member.nickname)
                .scaledFont(size: 12, weight: hasRecord ? .semibold : .regular)
                .foregroundColor(hasRecord ? .primary : .secondary)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
                .multilineTextAlignment(.center)

            Text(hasRecord ? "\(recorded.count)끼" : "미기록")
                .scaledFont(size: 10)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .opacity(hasRecord ? 1 : 0.65)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        let name = isMe
            ? String(localized: "\(member.nickname), 나", comment: "VoiceOver: member name followed by 'me' marker")
            : member.nickname
        return hasRecord
            ? String(localized: "\(name), 기록함, \(recorded.map(\.displayName).joined(separator: ", "))", comment: "VoiceOver: member logged meals; arguments are name and meal list")
            : String(localized: "\(name), 아직 기록 없음", comment: "VoiceOver: member has not logged yet; argument is name")
    }
}

/// 구성원 전체를 한눈에 — 올린 사람은 초록, 안 올린 사람은 회색
struct GroupMemberGrid: View {
    let members: [GroupMemberInfo]
    let myUserId: String
    /// 멤버별 그 날 기록한 끼니
    let recordedByUser: [String: Set<MealType>]

    private let columns = [GridItem(.adaptive(minimum: 76), spacing: 12)]

    /// 안 올린 사람이 뒤로 가지 않게 — 올린 사람 먼저, 그 안에서는 이름순.
    /// "누가 아직 안 했나"를 보는 화면이라 미기록도 같은 화면에 남아 있어야 한다.
    private var sorted: [GroupMemberInfo] {
        members.sorted { lhs, rhs in
            let lhsHas = !(recordedByUser[lhs.id]?.isEmpty ?? true)
            let rhsHas = !(recordedByUser[rhs.id]?.isEmpty ?? true)
            if lhsHas != rhsHas { return lhsHas }
            return lhs.nickname.localizedCaseInsensitiveCompare(rhs.nickname) == .orderedAscending
        }
    }

    var body: some View {
        LazyVGrid(columns: columns, spacing: 14) {
            ForEach(sorted) { member in
                GroupMemberTile(
                    member: member,
                    isMe: member.id == myUserId,
                    recorded: recordedByUser[member.id] ?? []
                )
            }
        }
        .accessibilityElement(children: .contain)
    }
}

#Preview("멤버 그리드") {
    let members = ["지우", "현호", "민서", "태윤", "서연", "준"].enumerated().map { index, name in
        GroupMemberInfo(id: "u\(index)", nickname: name, joinedAt: Date())
    }
    return ScrollView {
        GroupMemberGrid(
            members: members,
            myUserId: "u1",
            recordedByUser: [
                "u0": [.breakfast, .lunch, .dinner],
                "u1": [.lunch],
                "u3": [.breakfast, .dinner],
                // u2, u4, u5 는 미기록 — 회색으로 뒤에 모인다
            ]
        )
        .padding()
    }
}

/// 그룹 피드에서 멤버 한 명의 하루 (사진까지 공개하는 그룹)
struct GroupMemberSection: View {
    let member: GroupMemberInfo
    let isMe: Bool
    let meals: [MealType: MealRecord]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(Color.accentColor.opacity(0.12))
                        .frame(width: 36, height: 36)
                    Text(String(member.nickname.prefix(1)))
                        .scaledFont(size: 16, weight: .bold)
                        .foregroundColor(.accentColor)
                }

                Text(isMe ? String(localized: "\(member.nickname) (나)", comment: "Member name marked as the current user") : member.nickname)
                    .scaledFont(size: 16, weight: .semibold)

                Spacer()
            }
            .padding(.horizontal)

            VStack(spacing: 12) {
                ForEach(MealType.allCases, id: \.self) { mealType in
                    if let meal = meals[mealType] {
                        FriendMealCard(mealType: mealType, meal: meal)
                    }
                }
            }
            .padding(.horizontal)
        }
        .padding(.vertical, 12)
        .background(Color(.secondarySystemBackground).opacity(0.5))
        .cornerRadius(14)
        .padding(.horizontal, 12)
        .accessibilityElement(children: .contain)
    }
}
