# 스토어 그림

스크린샷은 `scripts/capture_iphone.sh` 가 찍고 `scripts/make_marketing_screenshots.py` 가 합성한다.

## 앱 미리보기 영상

손으로 조작하지 않는다. 앱이 `SIMCTL_CHILD_DEMO_FOR_TEST=1` 로 켜지면 정해진 시각에 스스로 한 바퀴 돈다
(`RoutineCamera/View/SekkiDemo.swift`, DEBUG 전용). 그래서 언어마다 같은 동작이 찍힌다.
식단은 스크린샷과 같은 `docs/screenshots/seed/` 사진으로 켤 때마다 그 언어로 새로 채운다.

| 앱 시각 | 장면 | 자막(en) |
| --- | --- | --- |
| 0 | 식단 피드, 1.5초에 오늘 저녁이 방금 찍은 것처럼 맨 앞에 들어온다 | Snap it as you eat |
| 4.5 | 오늘 아침 기록 상세: 사진 · 먹은 시각 · 메모 | Every meal, in focus |
| 9.0 | 상세를 닫고 식사 통계: 이어 온 날 | One meal keeps it going |

```sh
# 1) Debug 빌드를 6.9" 아이폰 시뮬레이터용으로 만들고, 그 시뮬레이터를 켜 둔다
# 2) 녹화 (원본은 docs/screenshots/raw/video/, 커밋하지 않는다)
zsh scripts/take_demo_video.sh <UDID> <RoutineCamera.app> en
# 3) 자막 · 끝 화면 (886x1920 · 무음 AAC · bt709) → docs/screenshots/preview/<로케일>/app-preview.mp4
python3 scripts/make_preview_video.py en
```

- 시연 시각을 바꾸면 `make_preview_video.py` 의 `SCENES` 도 같이 바꾼다. 자막은 예정 시각 뒤 화면이 실제로 바뀐 순간에 맞춘다.
- 식단 날짜는 찍는 날 기준 최근 21일이다(피드가 '오늘 · 어제' 로 묶는 화면이라 날짜를 박지 않았다).
- 언어를 더하려면 `make_preview_video.py` 의 `COPY` 에 그 언어 줄(자막 셋 + 끝 화면)을 더한다. 기계번역하지 않는다.
  메모 문구는 `MealRecordStore.generateScreenshotData` 의 언어별 메모를 쓴다.
