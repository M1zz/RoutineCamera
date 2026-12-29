//
//  RoutineCameraRoadmap.swift
//  RoutineCamera (세끼)
//
//  **앞으로 만들 것**의 원본. 설정 ▸ 지원 ▸ 앞으로 만들 기능(`LeeoRoadmapView`)이 이 목록을 그대로 보여 준다.
//
//  ⚠️ 개발하다 "이건 다음에" 가 생기면 **여기에 한 줄을 더한다.** 코드의 TODO 주석으로만 남기지 않는다.
//     - 새 항목: `.planned`. 손대기 시작하면 `.building`. 내보내면 `.shipped("1.2.0")`.
//     - id 는 한 번 정하면 바꾸지 않는다(문구는 바꿔도 된다).
//     - 문구는 사용자 말로 쓴다(내부 이름 · 기술 용어 금지). 영어는 RoutineCamera/Localizable.xcstrings 에 넣는다
//       (영어가 빠지면 영어 쓰는 사람에게 한국어가 보인다).
//     - 사용자에게 보일 만한 것만 적는다. 리팩터링 · 시험 · 빌드 설정은 `.sprintcommander/tasks.json` 의 몫이다.
//

import SwiftUI
import LeeoKit

extension RoutineCameraSpec {
    static var roadmap: [LeeoRoadmapItem] {[
        // MARK: 다음에 만들어요
        .init(id: "invite.clip", status: .shipped("2026.52.1"),
              title: NSLocalizedString("친구가 앱 없이 첫 끼를 찍어요", comment: "Roadmap item: invite link opens an App Clip"),
              detail: NSLocalizedString("초대 링크를 누르면 바로 열려요. 앱을 받으면 찍은 사진과 초대 코드가 그대로 들어와요.", comment: "Roadmap item detail: invite link opens an App Clip")),
        .init(id: "stamps", status: .shipped("1.2.3"),
              title: NSLocalizedString("챙겨 먹은 것을 스탬프로 남겨요", comment: "Roadmap item: habit stamps"),
              detail: NSLocalizedString("연어, 채소처럼 챙길 것은 먹은 날에, 설탕, 야식처럼 줄일 것은 참은 날에 찍어 달력으로 돌아봐요.", comment: "Roadmap item detail: habit stamps")),
        .init(id: "portion", status: .shipped("1.2.3"),
              title: NSLocalizedString("끼니마다 얼마나 먹었는지 남겨요", comment: "Roadmap item: portion per meal"),
              detail: NSLocalizedString("열량을 세는 대신 다, 절반, 조금으로 남겨 먹는 양이 줄어드는 걸 봐요.", comment: "Roadmap item detail: portion per meal")),
        .init(id: "calories.note", status: .shipped("2026.50.1"),
              title: NSLocalizedString("열량이 높은 끼니를 적어 둬요", comment: "Roadmap item: note rough calories on heavier meals"),
              detail: NSLocalizedString("평소보다 열량이 높은 음식이나 간식을 먹었을 때 대략 적어 둬요. 적은 열량은 하루씩 더해 보여 주고, 목표는 세지 않아요.", comment: "Settings caption: what the calorie note is for")),
        // 피드백 "热量计算" (2026-12-12) — 직접 적은 열량만 더한다. 앱이 짐작한 숫자는 없다
        .init(id: "calories.total", status: .shipped("2026.50.3"),
              title: NSLocalizedString("적은 열량을 하루 합계로 봐요", comment: "Roadmap item: daily total of the calories the user noted by hand"),
              detail: NSLocalizedString("끼니마다 직접 적은 열량을 하루씩 더해 날짜 옆에 보여 줘요.", comment: "Roadmap item detail: daily total of the calories the user noted by hand")),
        // 피드백 "自動計算卡路里" (2026-12-29) — 앱이 짐작하지 않는다. 같은 음식에 지난번 직접 적은 숫자를 다시 꺼낸다. 정식으로 낼 때 Pro
        .init(id: "calories.recall", status: .building,
              title: NSLocalizedString("지난번에 적은 열량을 다시 채워요", comment: "Roadmap item: prefill the calories the user typed last time for the same food"),
              detail: NSLocalizedString("같은 음식을 다시 먹으면 지난번에 직접 적은 열량이 미리 채워져요. 맞으면 저장만 누르면 돼요.", comment: "Roadmap item detail: prefill the calories the user typed last time for the same food"),
              preview: true),
        .init(id: "cutout", status: .building,
              title: NSLocalizedString("음식 사진을 스티커처럼 봐요", comment: "Plus feature title: food photo as a sticker"),
              detail: NSLocalizedString("사진을 탭하면 음식만 오려 흰 테두리를 두른 스티커로 바뀌어요. 다시 탭하면 원본이에요.", comment: "Plus feature detail: food photo as a sticker")),
        .init(id: "cutout.home", status: .shipped("2026.50.3"),
              title: NSLocalizedString("홈에서도 음식 사진을 스티커로 봐요", comment: "Roadmap item: show meal photos as stickers on the home screen"),
              detail: NSLocalizedString("홈에서 음식만 오려 흰 테두리를 두른 스티커로 보여요. 원본 사진은 그대로 남아요.", comment: "Settings caption: home photos shown as die-cut stickers, originals are kept")),
        .init(id: "water.caffeine", status: .shipped("1.2.3"),
              title: NSLocalizedString("물과 카페인을 잔으로 세요", comment: "Roadmap item: water and caffeine cups"),
              detail: NSLocalizedString("마실 때마다 한 번 눌러 하루에 몇 잔 마셨는지 남겨요.", comment: "Roadmap item detail: water and caffeine cups")),
        .init(id: "plans", status: .building,
              title: NSLocalizedString("플러스와 프로 중에 골라요", comment: "Roadmap item: choose between the Plus and Pro plans"),
              detail: NSLocalizedString("필요한 기능만큼 골라 월간, 연간, 평생으로 쓸 수 있어요.", comment: "Roadmap item detail: choose between the Plus and Pro plans")),
        .init(id: "mealmap", status: .shipped("1.2.3"),
              title: NSLocalizedString("어디서 먹었는지 지도로 봐요", comment: "Pro feature title: meal map"),
              detail: NSLocalizedString("찍은 곳을 남긴 기록을 지도 위에 모아 봐요.", comment: "Pro feature detail: meal map")),
        .init(id: "weeklyreport", status: .shipped("1.2.3"),
              title: NSLocalizedString("지난 주를 한 장으로 받아 봐요", comment: "Pro feature title: weekly report"),
              detail: NSLocalizedString("월요일 아침마다 지난 주에 언제 무엇을 먹었는지 정리해 알려 드려요.", comment: "Pro feature detail: weekly report")),
        .init(id: "export.pdf", status: .shipped("1.2.3"),
              title: NSLocalizedString("기록을 PDF로 내보내요", comment: "Pro feature title: PDF export"),
              detail: NSLocalizedString("기간을 골라 사진, 시각, 메모를 PDF로 만들어 영양사나 트레이너에게 보내요.", comment: "Pro feature detail: PDF export")),
        .init(id: "export.photos", status: .shipped("1.2.3"),
              title: NSLocalizedString("사진을 한꺼번에 저장해요", comment: "Pro feature title: bulk photo save"),
              detail: NSLocalizedString("기간을 골라 그동안 찍은 사진을 사진앱에 한 번에 저장해요.", comment: "Pro feature detail: bulk photo save")),
        .init(id: "gift", status: .building,
              title: NSLocalizedString("세끼 프로 선물하기", comment: "Roadmap item: gift Pro to someone"),
              detail: NSLocalizedString("가족이나 친구에게 세끼 프로를 선물할 수 있어요. 받은 선물 코드도 설정에서 넣어요.", comment: "Roadmap item detail: gift Pro to someone")),
        .init(id: "a11y.largetext", status: .shipped("1.2.2"),
              title: NSLocalizedString("큰 글씨에 맞춘 화면", comment: "Roadmap item: layouts for larger text"),
              detail: NSLocalizedString("글자 크기를 키워도 잘리지 않고 보기 좋게 다시 배치돼요.", comment: "Roadmap item detail: layouts for larger text")),
        .init(id: "a11y.contrast", status: .shipped("1.2.2"),
              title: NSLocalizedString("보기 편한 색과 대비", comment: "Roadmap item: better colors and contrast"),
              detail: NSLocalizedString("대비를 높이거나 색을 구별하기 어려워도 기록한 끼니를 알아볼 수 있어요.", comment: "Roadmap item detail: better colors and contrast")),
        .init(id: "lang.english", status: .shipped("1.2.1"),
              title: NSLocalizedString("영어 지원", comment: "Roadmap item: English language"),
              detail: NSLocalizedString("앱을 영어로도 쓸 수 있어요.", comment: "Roadmap item detail: English language")),
        .init(id: "lang.more", status: .shipped("1.2.1"),
              title: NSLocalizedString("더 많은 언어", comment: "Roadmap item: more languages"),
              detail: NSLocalizedString("더 많은 나라 말로 앱을 쓸 수 있게 해요.", comment: "Roadmap item detail: more languages")),
        .init(id: "onboarding", status: .shipped("2026.50.1"),
              title: NSLocalizedString("처음 쓰는 분을 위한 안내", comment: "Roadmap item: first-run guide"),
              detail: NSLocalizedString("처음 열었을 때 끼니를 어떻게 남기는지 짧게 보여 줘요.", comment: "Roadmap item detail: first-run guide")),
        // 피드백 "체중 기록 입구가 있으면 — 식사와 운동이 체중에 주는 영향을 보고 싶다" (2026-12-09)
        .init(id: "weight", status: .shipped("2026.50.2"),
              title: NSLocalizedString("몸무게를 적고 흐름을 봐요", comment: "Roadmap item: log body weight and see the trend"),
              detail: NSLocalizedString("하루 기록에 몸무게를 적고, 식사와 운동 기록과 나란히 흐름을 봐요. Apple 건강 앱과도 이어져요.", comment: "Roadmap item detail: log body weight and see the trend")),
        // 피드백 "달력에서 섭취와 체중을 보일지 설정에서 고르고 싶다 — 전체 변화를 보기 편하게" (2026-12-19) — 칩으로 골라 보고 그래프로, 누구나
        .init(id: "calendar.metrics", status: .shipped("2026.52.1"),
              title: NSLocalizedString("달력에서 몸무게와 열량을 봐요", comment: "Roadmap item: show weight and calories on each calendar day"),
              detail: NSLocalizedString("달력에서 열량이나 몸무게를 고르면 날마다 적은 숫자와 한 달의 흐름을 그래프로 봐요.", comment: "Roadmap item detail: pick calories or weight on the calendar to see each day's number and a chart of the month")),
        // 피드백 "응원글이나 메모가 메뉴 사진과 같이 보였으면" (2026-12-09)
        .init(id: "feed.caption", status: .shipped("2026.50.2"),
              title: NSLocalizedString("사진 위에 메모와 응원을 한 줄로", comment: "Roadmap item: show a note or cheer on each meal photo"),
              detail: NSLocalizedString("홈에서 사진마다 받은 응원이나 내가 쓴 메모를 바로 읽어요.", comment: "Roadmap item detail: show a note or cheer on each meal photo")),
        // 피드백 "음료 · 간식 기록, 계획표가 있으면" (2026-12-07)
        .init(id: "drinks.photo", status: .planned,
              title: NSLocalizedString("마신 것도 사진으로 남겨요", comment: "Roadmap item: log drinks with a photo"),
              detail: NSLocalizedString("커피, 차, 음료를 끼니와 따로 사진으로 남기고 모아 봐요.", comment: "Roadmap item detail: log drinks with a photo")),
        .init(id: "mealplan", status: .planned,
              title: NSLocalizedString("먹을 것을 미리 정해 둬요", comment: "Roadmap item: plan meals ahead"),
              detail: NSLocalizedString("내일이나 이번 주에 무엇을 먹을지 적어 두고 끼니 때 확인해요.", comment: "Roadmap item detail: plan meals ahead")),
        .init(id: "whatsnew", status: .planned,
              title: NSLocalizedString("업데이트 소식", comment: "Roadmap item: what's new after an update"),
              detail: NSLocalizedString("업데이트 뒤 처음 열 때 무엇이 새로 생겼는지 알려 줘요.", comment: "Roadmap item detail: what's new after an update")),
        .init(id: "tips", status: .shipped("1.2.5"),
              title: NSLocalizedString("쓰는 요령 알려 주기", comment: "Roadmap item: in-app tips"),
              detail: NSLocalizedString("알아 두면 편한 기능을 알맞은 때에 살짝 알려 줘요.", comment: "Roadmap item detail: in-app tips")),
        .init(id: "haptics", status: .planned,
              title: NSLocalizedString("손끝으로 느끼는 반응", comment: "Roadmap item: haptic feedback"),
              detail: NSLocalizedString("기록을 남기거나 다 먹었을 때 가볍게 떨려서 알려 줘요.", comment: "Roadmap item detail: haptic feedback")),
        .init(id: "sync.icloud", status: .shipped("1.2.3"),
              title: NSLocalizedString("기기 간 동기화", comment: "Roadmap item: sync across devices"),
              detail: NSLocalizedString("기기를 바꿔도 iCloud로 내 식단 기록이 그대로 이어져요.", comment: "Roadmap item detail: sync across devices")),
        .init(id: "backup", status: .shipped("1.2.3"),
              title: NSLocalizedString("백업과 내보내기", comment: "Roadmap item: backup and export"),
              detail: NSLocalizedString("식단 기록과 사진을 파일로 저장하고 다시 불러올 수 있어요.", comment: "Roadmap item detail: backup and export")),
        .init(id: "lock.faceid", status: .shipped("1.2.0"),
              title: NSLocalizedString("Face ID 잠금", comment: "Roadmap item: Face ID lock"),
              detail: NSLocalizedString("Face ID나 Touch ID로 앱을 잠가 내 식단 기록을 지켜요.", comment: "Roadmap item detail: Face ID lock")),
        .init(id: "fold", status: .shipped("1.2.3"),
              title: NSLocalizedString("펼치는 아이폰 화면", comment: "Roadmap item: foldable iPhone layout"),
              detail: NSLocalizedString("펼치는 아이폰에서 끼니 기록과 통계를 나란히 봐요.", comment: "Roadmap item detail: foldable iPhone layout")),
        .init(id: "data.delete", status: .planned,
              title: NSLocalizedString("내 기록 한 번에 지우기", comment: "Roadmap item: delete all my data"),
              detail: NSLocalizedString("원하면 앱 안에서 식단 기록을 모두 지울 수 있어요.", comment: "Roadmap item detail: delete all my data")),
        .init(id: "siri-ai", status: .planned,
              title: NSLocalizedString("앱 이름 없이 Siri에게", comment: "Roadmap item: ask Siri without saying the app name"),
              detail: NSLocalizedString("Siri에게 앱 이름 없이 말해도 지난 식사 기록을 찾아 바로 열어 줘요.", comment: "Roadmap item detail: ask Siri without saying the app name")),
        .init(id: "autosave", status: .planned,
              title: NSLocalizedString("쓰던 메모 이어 쓰기", comment: "Roadmap item: keep unsaved drafts"),
              detail: NSLocalizedString("메모를 쓰다가 앱이 꺼져도 쓰던 내용이 남아 있어요.", comment: "Roadmap item detail: keep unsaved drafts")),
    ]}
}
