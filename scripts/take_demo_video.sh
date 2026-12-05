#!/bin/zsh
# 앱 미리보기 영상의 원본을 녹화한다. 손으로 몰지 않는다.
#
#   zsh scripts/take_demo_video.sh <아이폰 6.9" 시뮬레이터 UDID> <RoutineCamera.app(Debug, iphonesimulator)> <언어...>
#
# 앱은 SIMCTL_CHILD_DEMO_FOR_TEST=1 로 켜지면 스스로 한 바퀴 돈다(RoutineCamera/View/SekkiDemo.swift):
# 식단 피드 → 오늘 저녁이 방금 찍은 것처럼 들어옴 → 오늘 아침 상세 → 식사 통계.
# 식단은 스크린샷과 같은 docs/screenshots/seed/ 사진으로 켤 때마다 그 언어로 새로 채운다(capture_iphone.sh 와 같다).
# 원본은 docs/screenshots/raw/video/<언어>.mov(VIDEO_DIR 로 바꿀 수 있다, 커밋하지 않는다),
# 피드가 뜬 시각(녹화 시작부터 초)은 <언어>.t0. 이어서 scripts/make_preview_video.py 가 자막을 입힌다.
set -eu
cd "$(dirname "$0")/.."
ROOT=$PWD
D=$1; APP=$2; shift 2
BUNDLE=com.ysoup.RoutineCamera
OUT="${VIDEO_DIR:-$ROOT/docs/screenshots/raw/video}"
mkdir -p "$OUT"

locale_of() {
  case $1 in
    ko) echo ko_KR ;; en) echo en_US ;; en-GB) echo en_GB ;; zh-Hans) echo zh_CN ;; zh-Hant) echo zh_TW ;;
    ja) echo ja_JP ;; ru) echo ru_RU ;; es) echo es_ES ;; de) echo de_DE ;; fr) echo fr_FR ;; it) echo it_IT ;;
    pt-BR) echo pt_BR ;; th) echo th_TH ;; vi) echo vi_VN ;; cs) echo cs_CZ ;; da) echo da_DK ;; el) echo el_GR ;;
    fi) echo fi_FI ;; id) echo id_ID ;; nb) echo nb_NO ;; nl) echo nl_NL ;; pl) echo pl_PL ;; sv) echo sv_SE ;;
    tr) echo tr_TR ;; ar) echo ar_SA ;; *) echo en_US ;;
  esac
}

xcrun simctl ui $D appearance light
xcrun simctl status_bar $D override --time 9:41 --dataNetwork wifi --wifiMode active --wifiBars 3 \
  --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100 >/dev/null 2>&1 || true

export SIMCTL_CHILD_SEED_SCREENSHOT_DIR=$ROOT/docs/screenshots/seed
export SIMCTL_CHILD_SKIP_NOTIFICATION_PROMPT_FOR_TEST=1

for lang in "$@"; do
  echo "── $lang"
  # 새로 깐다: 지난 실행의 한 번짜리 창(축하 · 할인 · 권유)이 섞이지 않게
  xcrun simctl uninstall $D $BUNDLE 2>/dev/null || true
  xcrun simctl install $D "$APP"
  # '챙길 식사' 는 @Stored(Bool) 라 실행 인자(문자열 YES)로는 안 먹는다. 기기 설정에 참으로 넣는다
  xcrun simctl spawn $D defaults write $BUNDLE hasConfiguredCaredMeals -bool YES
  # 찍히면 안 되는 것: LeeoKit 축하 · 할인 띠, 첫 실행 '챙길 식사' 시트, '찍은 곳도 남길 수 있어요' 띠
  launch() {
    xcrun simctl launch --terminate-running-process $D $BUNDLE -AppleLanguages "($lang)" -AppleLocale "$(locale_of $lang)" \
      -leeo.celebration.done "(welcome,tier.pro)" -LeeoSaleOff YES \
      -tip.place.showCount 3 >/dev/null
  }
  # 한 번 켰다 끈다. 첫 실행의 준비 동작(사진 시드 · 썸네일)이 녹화에 섞이지 않게 한다
  unset SIMCTL_CHILD_DEMO_FOR_TEST
  launch; sleep 10
  xcrun simctl terminate $D $BUNDLE 2>/dev/null || true
  sleep 1

  DATA=$(xcrun simctl get_app_container $D $BUNDLE data)
  rm -f "$OUT/$lang.mov" "$OUT/$lang.t0" "$DATA/tmp/demo-t0"
  xcrun simctl io $D recordVideo --codec h264 --force "$OUT/$lang.mov" > "$OUT/$lang.log" 2>&1 &
  R=$!
  # 녹화가 실제로 시작된 시각을 잡는다. 앱이 적는 demo-t0 과 빼서 자막 시각의 출발점으로 쓴다
  REC=$(python3 -c "
import time
while 'Recording started' not in open('$OUT/$lang.log').read(): time.sleep(0.02)
print(time.time())")
  sleep 1.5
  export SIMCTL_CHILD_DEMO_FOR_TEST=1
  launch
  # 앱이 뜨는 데 2~4초, 한 바퀴가 14초쯤이다. 마지막 장면을 조금 더 담는다
  sleep 22
  kill -INT $R
  wait $R 2>/dev/null || true
  rm -f "$OUT/$lang.log"
  [[ -s "$DATA/tmp/demo-t0" ]] || { echo "  ❌ 앱이 시연을 시작하지 않았다(demo-t0 없음)"; exit 1; }
  python3 -c "print(round(float(open('$DATA/tmp/demo-t0').read()) - $REC, 3))" > "$OUT/$lang.t0"
  echo "  녹화 $OUT/$lang.mov (피드가 뜬 시각 $(cat "$OUT/$lang.t0")초)"
done
xcrun simctl terminate $D $BUNDLE 2>/dev/null || true
