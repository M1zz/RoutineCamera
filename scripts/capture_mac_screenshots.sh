#!/bin/bash
# Mac(Catalyst) 앱스토어 스크린샷 원본을 언어마다 찍는다 → docs/screenshots/raw-mac/<언어>/<번호>-<장면>.png
# 다음 단계: python3 scripts/make_marketing_screenshots.py --mac → docs/screenshots/marketing/<언어>/mac-*.png (2880×1800)
#
# 사용법:  scripts/capture_mac_screenshots.sh [언어 ...]      (없으면 deploy.env 의 LOCALES 전부)
#
# ⚠️ 시뮬레이터가 아니라 **이 맥에서**, 설치된 세끼와 같은 저장 폴더로 띄운다(번들 ID 가 같다).
#    장면은 샘플 기록을 심으면서 저장된 기록을 지우므로(SEED_SCREENSHOT_DIR), 내 기록을 지키려고
#    ① 앱 그룹 폴더(기록 · 사진 · 설정)를 통째로 옮겨 두었다가 끝나면(중간에 실패해도) 되돌리고
#    ② 설치된 세끼가 떠 있으면 시작하지 않는다.
#    샘플 실행은 iCloud 백업을 시작하지 않는다(MealCloudSync.start).
# 창이 화면에 잠깐씩 뜨고 닫힌다. 화면 기록 권한이 있는 터미널에서 돌릴 것.
set -euo pipefail
ROOT="$(git rev-parse --show-toplevel)"; cd "$ROOT"
DERIVED="$ROOT/build/mac-shots"
BIN="$DERIVED/Build/Products/Debug-maccatalyst/RoutineCamera.app/Contents/MacOS/RoutineCamera"
OUT="$ROOT/docs/screenshots/raw-mac"
WORK="$DERIVED/work"
GROUP="$HOME/Library/Group Containers/group.com.ysoup.RoutineCamera"
SEED_IN_SANDBOX="$HOME/Library/Containers/com.ysoup.RoutineCamera/Data/tmp/sekki-shot-seed"
WAIT="${WAIT:-8}"
# 번호:이름:OPEN_SCREEN_FOR_TEST 값 (통계는 Mac 의 첫 화면이라 값이 없다)
SCENES=("01:stats:" "02:feed:feed" "03:calendar:calendar" "04:photos:grid")
# 샘플 기록은 최근 21일이다 — 월초에 이번 달을 찍으면 달력이 거의 비어 보이므로 10일까지는 지난달을 찍는다
# (아랍어는 달력이 이슬람력이라 달이 다르게 끊긴다 — 늘 이번 달을 찍는다)
MONTH_OFFSET=0; (( 10#$(date +%d) <= 10 )) && MONTH_OFFSET=-1
LANGS=("$@")
if [[ ${#LANGS[@]} -eq 0 ]]; then IFS=',' read -r -a LANGS <<< "$(grep '^LOCALES=' deploy.env | cut -d= -f2)"; fi
locale_for() {
  case "$1" in
    ko) echo ko_KR ;; en) echo en_US ;; en-GB) echo en_GB ;; ja) echo ja_JP ;;
    zh-Hans) echo zh_CN ;; zh-Hant) echo zh_TW ;; de) echo de_DE ;; fr) echo fr_FR ;; es) echo es_ES ;;
    pt-BR) echo pt_BR ;; it) echo it_IT ;; ru) echo ru_RU ;; cs) echo cs_CZ ;;
    da) echo da_DK ;; el) echo el_GR ;; fi) echo fi_FI ;; id) echo id_ID ;; nb) echo nb_NO ;;
    nl) echo nl_NL ;; pl) echo pl_PL ;; sv) echo sv_SE ;; th) echo th_TH ;; tr) echo tr_TR ;; vi) echo vi_VN ;; ar) echo ar_SA ;;
    *) echo "$1" ;;
  esac
}

if pgrep -f "/Applications/.*\.app/Contents/MacOS/RoutineCamera" >/dev/null; then
  echo "❌ 설치된 세끼가 떠 있다 — 끄고 다시 돌릴 것"; exit 1
fi

# SKIP_BUILD=1 이면 이미 지어 둔 build/mac-shots 를 그대로 쓴다 (빌드를 따로 차례 세워 돌릴 때)
if [[ "${SKIP_BUILD:-}" != 1 ]]; then
  echo "🔨 DEBUG Catalyst 빌드 (장면 훅은 DEBUG 에만 있다)"
  xcodebuild -project RoutineCamera.xcodeproj -scheme RoutineCamera -configuration Debug \
    -destination 'platform=macOS,variant=Mac Catalyst' -derivedDataPath "$DERIVED" build -quiet 2>&1 | grep -E "error:" || true
fi
[[ -x "$BIN" ]] || { echo "❌ 빌드 실패"; exit 1; }

# 창 번호 찾기 (screencapture -l 에 준다)
mkdir -p "$WORK"
if [[ ! -x "$WORK/winid" ]]; then
  cat > "$WORK/winid.swift" <<'SWIFT'
import CoreGraphics
import Foundation
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]
// 창 주인 이름은 언어마다 바뀐다(세끼 · Sekki …) — 프로세스 번호로 찾는다
let pid = Int(CommandLine.arguments.dropFirst().first ?? "") ?? -1
for w in list where (w["kCGWindowOwnerPID"] as? Int) == pid && (w["kCGWindowLayer"] as? Int) == 0 {
    if let b = w["kCGWindowBounds"] as? [String: Any], let h = b["Height"] as? Double, h > 300 { print(w["kCGWindowNumber"]!); break }
}
SWIFT
  swiftc -O "$WORK/winid.swift" -o "$WORK/winid" 2>/dev/null
fi

# ① 내 기록을 옮겨 둔다
KEEP="$WORK/group-keep"
rm -rf "$KEEP"; mkdir -p "$KEEP" "$GROUP"
find "$GROUP" -mindepth 1 -maxdepth 1 -exec mv {} "$KEEP/" \;
restore() {
  pkill -f "$BIN" 2>/dev/null || true
  sleep 1
  find "$GROUP" -mindepth 1 -maxdepth 1 -exec rm -rf {} +
  find "$KEEP" -mindepth 1 -maxdepth 1 -exec mv {} "$GROUP/" \;
  rm -rf "$SEED_IN_SANDBOX"
  killall cfprefsd 2>/dev/null || true
}
trap restore EXIT

# 샌드박스 앱은 레포를 못 읽는다 — 샘플 사진을 앱의 임시 폴더로 옮겨 준다
rm -rf "$SEED_IN_SANDBOX"; mkdir -p "$SEED_IN_SANDBOX"
cp docs/screenshots/seed/*.jpg "$SEED_IN_SANDBOX/"

for lang in "${LANGS[@]}"; do
  echo "── $lang"
  mkdir -p "$OUT/$lang"
  for scene in "${SCENES[@]}"; do
    IFS=':' read -r num name screen <<< "$scene"
    pkill -f "$BIN" 2>/dev/null || true; sleep 1
    # 첫 실행 인사(LeeoKit 축하) · 할인 창은 끈다. 달력은 월초면 지난달을 연다(MONTH_OFFSET).
    SEED_SCREENSHOT_DIR="$SEED_IN_SANDBOX" SKIP_NOTIFICATION_PROMPT_FOR_TEST=1 OPEN_SCREEN_FOR_TEST="$screen" \
      CALENDAR_MONTH_OFFSET_FOR_TEST="$([[ "$lang" == ar ]] && echo 0 || echo "$MONTH_OFFSET")" \
      "$BIN" -AppleLanguages "($lang)" -AppleLocale "$(locale_for "$lang")" \
      -leeo.celebration.done "(welcome)" -LeeoSaleOff YES >/dev/null 2>&1 &
    pid=$!; disown $pid 2>/dev/null || true
    sleep "$WAIT"
    # 창이 뒤에 있으면 사이드바 · 신호등이 흐리게 찍힌다 — 맨 앞에 온 것을 확인하고 찍는다
    for _ in 1 2 3 4 5; do
      osascript -e 'tell application "System Events" to set frontmost of (first process whose bundle identifier is "com.ysoup.RoutineCamera") to true' 2>/dev/null || true
      sleep 1
      front="$(osascript -e 'tell application "System Events" to get bundle identifier of first process whose frontmost is true' 2>/dev/null || true)"
      [[ "$front" == "com.ysoup.RoutineCamera" ]] && break
    done
    wid="$("$WORK/winid" "$pid")"
    [[ -n "$wid" ]] || { echo "   ❌ $name: 창을 못 찾음"; continue; }
    screencapture -x -o -l "$wid" "$OUT/$lang/$num-$name.png"
    echo "   $num-$name"
  done
done
echo "✅ 끝"
