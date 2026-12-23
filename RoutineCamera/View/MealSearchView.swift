//
//  MealSearchView.swift
//  RoutineCamera
//
//  지난 기록 찾기 — 메모 · 음식 이름 · 찍은 곳 · 끼니 이름으로. 지금 보고 있는 앨범에서 찾는다. 무료.
//

import SwiftUI
import RoutineCameraCore

struct MealSearchView: View {
    @ObservedObject var mealStore: MealRecordStore
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var isSearching = true

    private var isEmpty: Bool {
        !mealStore.records.contains { $0.isComplete && $0.matches(query, mealName: $0.mealType.displayName) }
    }

    var body: some View {
        NavigationStack {
            MealPhotoGrid(mealStore: mealStore, query: query)
                .overlay {
                    if isEmpty { ContentUnavailableView.search(text: query) }
                }
                .navigationTitle(Text("기록 찾기", comment: "Title: search past meal records"))
                .navigationBarTitleDisplayMode(.inline)
                .searchable(text: $query, isPresented: $isSearching,
                            placement: .navigationBarDrawer(displayMode: .always),
                            prompt: Text("메모 · 음식 · 장소", comment: "Search field prompt: memo, food or place"))
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("완료", systemImage: "checkmark") { dismiss() }
                    }
                }
        }
        .macSheet(width: 600, height: 680)
    }
}
