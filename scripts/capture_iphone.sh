#!/bin/zsh
# 아이폰 6.9" 원본 캡처 (1320×2868, 올라가지 않는다).
#   한국어 → docs/screenshots/0N-….png      그 밖 → docs/screenshots/raw/<앱 언어>/0N-….png
# 찍은 뒤: 언어마다 python3 scripts/make_marketing_screenshots.py --lang <언어>, 그리고 python3 scripts/make_creative_assets.py
#
# 사용법: zsh scripts/capture_iphone.sh <iPhone 6.9" 시뮬레이터 UDID> [앱 언어 ...]   (언어를 안 주면 deploy.env 의 LOCALES 전부)
#   - Debug 빌드가 build/shots/Build/Products/Debug-iphonesimulator/RoutineCamera.app 에 있어야 한다
#     (xcodebuild … -configuration Debug -derivedDataPath build/shots build). 장면 훅은 DEBUG 전용이다.
#   - 켤 때마다 docs/screenshots/seed/ 사진으로 최근 21일 식단을 그 언어로 새로 채운다(SEED_SCREENSHOT_DIR).
#   - en-GB 는 아이폰 제출본을 따로 두지 않는다(스토어가 en 것을 빌려 쓴다) — 건너뛴다.
#   - 다이내믹 아일랜드는 시뮬레이터가 그릴 때도 안 그릴 때도 있다(부팅 직후엔 안 그린다). 찍은 뒤 맨 위 가운데를 확인할 것.
#   - 찍는 동안 이 시뮬레이터를 다른 작업(UI 테스트 · 다른 앱 배포)이 쓰면 남의 앱 · 남의 권한 창이 찍힌다. 비었을 때 돌린다.
#   - 일부만 다시: ONLY="stats settings" zsh scripts/capture_iphone.sh <UDID> de
set -u
cd "$(dirname "$0")/.."
ROOT=$PWD

DEV=$1; shift
APP=build/shots/Build/Products/Debug-iphonesimulator/RoutineCamera.app
BUNDLE=com.ysoup.RoutineCamera
if (( $# )); then LANGS=($@); else LANGS=(${(s:,:)$(grep '^LOCALES=' deploy.env | cut -d= -f2)}); fi
# 번호-이름 : 여는 방법 (ContentView · MomentsView 의 DEBUG 훅)
SCENES=(feed detail stats settings)

t() { perl -e 'alarm shift; exec @ARGV' "$@"; }   # 시뮬레이터가 멈추면 기다리지 않는다

locale_of() {
  case $1 in
    ko) echo ko_KR ;; en) echo en_US ;; en-GB) echo en_GB ;; zh-Hans) echo zh_CN ;; zh-Hant) echo zh_TW ;;
    ja) echo ja_JP ;; ru) echo ru_RU ;; es) echo es_ES ;; de) echo de_DE ;; fr) echo fr_FR ;; it) echo it_IT ;;
    pt-BR) echo pt_BR ;; th) echo th_TH ;; vi) echo vi_VN ;; cs) echo cs_CZ ;; da) echo da_DK ;; el) echo el_GR ;;
    fi) echo fi_FI ;; id) echo id_ID ;; nb) echo nb_NO ;; nl) echo nl_NL ;; pl) echo pl_PL ;; sv) echo sv_SE ;;
    tr) echo tr_TR ;; ar) echo ar_SA ;; *) echo en_US ;;
  esac
}

t 120 xcrun simctl boot $DEV 2>/dev/null
t 300 xcrun simctl bootstatus $DEV -b >/dev/null
t 30 xcrun simctl ui $DEV appearance light
t 60 xcrun simctl status_bar $DEV override --time 9:41 --dataNetwork wifi --wifiMode active --wifiBars 3 \
  --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100 >/dev/null 2>&1
t 300 xcrun simctl install $DEV $APP || { echo "설치 실패"; exit 1; }
# 새 시뮬레이터면 첫 실행의 "챙길 식사" 묻기가 홈을 덮는다 — 이미 고른 것으로 해 둔다
t 30 xcrun simctl spawn $DEV defaults write $BUNDLE hasConfiguredCaredMeals -bool YES

export SIMCTL_CHILD_SEED_SCREENSHOT_DIR=$ROOT/docs/screenshots/seed
export SIMCTL_CHILD_SKIP_NOTIFICATION_PROMPT_FOR_TEST=1

for lang in $LANGS; do
  [[ $lang == en-GB ]] && continue
  echo "── $lang"
  if [[ $lang == ko ]]; then out=docs/screenshots; else out=docs/screenshots/raw/$lang; fi
  mkdir -p $out
  n=0
  for scene in $SCENES; do
    n=$((n+1))
    [[ -n ${ONLY:-} && " $ONLY " != *" $scene "* ]] && continue
    file=$out/0$n-$scene.png
    unset SIMCTL_CHILD_OPEN_SCREEN_FOR_TEST SIMCTL_CHILD_OPEN_FIRST_DETAIL_FOR_TEST
    case $scene in
      detail) export SIMCTL_CHILD_OPEN_FIRST_DETAIL_FOR_TEST=1 ;;
      stats|settings) export SIMCTL_CHILD_OPEN_SCREEN_FOR_TEST=$scene ;;
    esac
    ok=0
    for try in 1 2 3; do
      # 첫 실행 인사(LeeoKit 축하) · 할인 띠는 끈다
      t 180 xcrun simctl launch --terminate-running-process $DEV $BUNDLE \
        -AppleLanguages "($lang)" -AppleLocale "$(locale_of $lang)" \
        -leeo.celebration.done "(welcome)" -LeeoSaleOff YES >/dev/null 2>&1 || continue
      sleep ${WAIT:-14}   # 21일 식단을 채운 뒤에야 장면이 열린다 (7초로는 홈이 찍혔다)
      tmp=${TMPDIR:-/tmp}/sekki-shot-$$.png
      t 90 xcrun simctl io $DEV screenshot $tmp >/dev/null 2>&1 && mv -f $tmp $file && { ok=1; break; }
    done
    if (( ok )); then echo "  $file"; else echo "  ✗ $file"; fi
  done
done
