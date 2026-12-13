#!/usr/bin/env python3
"""App Store 크리에이티브 자산(제품 페이지 헤더 · 검색 결과) 생성: HTML → 헤드리스 Chrome.

사용법: python3 scripts/make_creative_assets.py [언어 ...]     (없으면 전부)

자리
  docs/screenshots/creative/<스토어 로케일>/header.png   3840x1646  제품 페이지 맨 위
  docs/screenshots/creative/<스토어 로케일>/search.png   3840x2560  검색 결과 (없으면 스크린샷이 대신 보인다)

⚠️ 안전 영역 밖은 기기에 따라 잘린다. 글은 **반드시** 안전 영역 안에 둔다(배경 · 기기 그림은 넘쳐도 된다).
   수치는 Apple 공식 PSD 템플릿에서 잰 값이다(https://developer.apple.com/app-store/asset-best-practices/).
   아이폰에서 헤더는 가운데만 남고, 검색 결과는 약 385pt 폭으로 줄어 보인다. 그래서 글이 크다.

⚠️ 가격 · 할인 · 주소(URL) · 수상 · 다른 플랫폼 이름은 넣지 않는다(Apple 가이드).

기기 화면은 docs/screenshots/0N-*.png 시뮬레이터 원본(make_marketing_screenshots.py 와 같은 것)을 쓴다.
스토어 언어는 deploy.env LOCALES 와 같다(ko · en · 그 밖 22개). 영어 기기 화면은 docs/screenshots/raw/en/ 에 있다.
"""
import shutil, subprocess, sys, pathlib, tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "docs" / "screenshots" / "creative"
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
# 다른 Chrome(사용자 창 · 다른 렌더링)과 프로필이 겹치면 headless 가 멈춘다. 따로 쓴다.
PROFILE = pathlib.Path(tempfile.gettempdir()) / "sekki-creative-chrome"

# 앱 언어 → App Store Connect 로케일
STORE = {}

# (가로, 세로, 안전 영역 left, top, right, bottom)
SPEC = {
    "header": (3840, 1646, (1097, 493, 2743, 1154)),
    "search": (3840, 2560, (836, 765, 3004, 1795)),
}

# 검색 결과는 스크린샷 1장("먹은 순간을 톡, 사진으로")과 **같은 이야기**다.
# 눈썹글은 검색창에 칠 말이다.
SEARCH = {
    "ko": ("식단 일기", "먹은 순간을<br>톡, 사진으로", "빈 칸 없이 쌓이는 나만의 식사 일기"),
    "en": ("Food diary", "Snap it<br>as you eat", "A meal diary that builds itself, one photo at a time"),
    "en-GB": ("Food diary", "Snap it<br>as you eat", "A meal diary that builds itself, one photo at a time"),
    "zh-Hans": ("饮食日记", "吃饭的瞬间<br>随手一拍", "一张照片接着一张，自动攒成你的饮食日记"),
    "zh-Hant": ("飲食日記", "吃的當下<br>隨手拍一張", "一張一張，自然累積成你的餐點日記"),
    "ja": ("食事日記", "食べた瞬間を<br>ぱっと写真で", "1枚ずつ積み重なる、空白のない食事日記"),
    "ru": ("Дневник питания", "Снимите еду<br>в тот же момент", "Дневник питания, который пополняется сам, фото за фото"),
    "es": ("Diario de comidas", "Una foto<br>al comer", "Un diario de comidas que se arma solo, foto a foto"),
    "de": ("Essenstagebuch", "Einfach knipsen,<br>wenn du isst", "Ein Mahlzeitentagebuch, das sich Foto für Foto füllt"),
    "fr": ("Journal alimentaire", "Une photo<br>à chaque repas", "Un journal de repas qui s’écrit photo après photo"),
    "it": ("Diario alimentare", "Scatta mentre<br>mangi", "Un diario dei pasti che si scrive da solo, una foto alla volta"),
    "pt-BR": ("Diário alimentar", "Foto na hora<br>de comer", "Um diário de refeições que se monta, foto a foto"),
    "th": ("ไดอารี่อาหาร", "แชะตอนกิน<br>เก็บไว้เป็นรูป", "ไดอารี่มื้ออาหารที่เรียงต่อกันเอง ทีละรูป"),
    "vi": ("Nhật ký ăn uống", "Chụp một tấm<br>khi vừa ăn", "Nhật ký bữa ăn tự đầy lên, từng tấm ảnh một"),
    "cs": ("Jídelníček", "Vyfoť to<br>hned při jídle", "Jídelní deník, který se skládá sám, fotku po fotce"),
    "da": ("Maddagbog", "Knips det,<br>mens du spiser", "En måltidsdagbog, der skriver sig selv, ét foto ad gangen"),
    "el": ("Ημερολόγιο γευμάτων", "Φωτογράφισε<br>τη στιγμή που τρως", "Ένα ημερολόγιο γευμάτων που χτίζεται μόνο του, φωτογραφία με φωτογραφία"),
    "fi": ("Ruokapäiväkirja", "Ota kuva<br>syödessäsi", "Ruokapäiväkirja, joka kertyy itsestään, yksi kuva kerrallaan"),
    "id": ("Diari makan", "Foto saat<br>kamu makan", "Diari makan yang tersusun sendiri, satu foto demi satu foto"),
    "nb": ("Matdagbok", "Ta bildet<br>mens du spiser", "En måltidsdagbok som bygger seg selv, ett bilde om gangen"),
    "nl": ("Eetdagboek", "Leg het vast<br>terwijl je eet", "Een dagboek dat vanzelf groeit, foto voor foto"),
    "pl": ("Dziennik posiłków", "Zrób zdjęcie<br>podczas jedzenia", "Dziennik posiłków, który wypełnia się sam, zdjęcie po zdjęciu"),
    "sv": ("Matdagbok", "Ta ett foto<br>när du äter", "En måltidsdagbok som skriver sig själv, ett foto i taget"),
    "tr": ("Yemek günlüğü", "Yerken<br>bir fotoğraf yeter", "Her fotoğrafla kendiliğinden büyüyen yemek günlüğü"),
    "ar": ("يوميات الطعام", "صوّر وجبتك<br>وأنت تأكل", "يوميات وجبات تكتمل وحدها، صورة بعد صورة"),
}

# 헤더는 한 가지 약속만: 사진 한 장이면 하루 세끼가 기록된다.
HEADER = {
    "ko": ("세끼 식단 기록", "사진 한 장이면<br>오늘 세끼가 남아요"),
    "en": ("Sekki food diary", "One photo,<br>every meal logged"),
    "en-GB": ("Sekki food diary", "One photo,<br>every meal logged"),
    "zh-Hans": ("Sekki 饮食记录", "一张照片<br>三餐都留下"),
    "zh-Hant": ("Sekki 飲食日記", "一張照片<br>三餐都記錄"),
    "ja": ("Sekki 食事日記", "写真1枚で<br>今日の食事を記録"),
    "ru": ("Дневник питания Sekki", "Одно фото —<br>и приём пищи записан"),
    "es": ("Sekki, diario de comidas", "Una foto,<br>cada comida registrada"),
    "de": ("Sekki Essenstagebuch", "Ein Foto,<br>jede Mahlzeit eingetragen"),
    "fr": ("Journal de repas Sekki", "Une photo,<br>chaque repas noté"),
    "it": ("Sekki diario alimentare", "Una foto,<br>tutti i pasti registrati"),
    "pt-BR": ("Diário alimentar Sekki", "Uma foto,<br>todas as refeições"),
    "th": ("Sekki ไดอารี่อาหาร", "รูปเดียว<br>บันทึกครบทุกมื้อ"),
    "vi": ("Sekki nhật ký ăn uống", "Một tấm ảnh,<br>mọi bữa đều được ghi"),
    "cs": ("Sekki fotodeník jídla", "Jedna fotka<br>a jídlo je zapsáno"),
    "da": ("Sekki maddagbog", "Ét foto,<br>alle måltider registreret"),
    "el": ("Ημερολόγιο γευμάτων Sekki", "Μία φωτογραφία,<br>κάθε γεύμα γραμμένο"),
    "fi": ("Sekki-ruokapäiväkirja", "Yksi kuva,<br>kaikki ateriat kirjattu"),
    "id": ("Diari makan Sekki", "Satu foto,<br>semua makan tercatat"),
    "nb": ("Sekki matdagbok", "Ett bilde,<br>hvert måltid logget"),
    "nl": ("Sekki foto-eetdagboek", "Eén foto,<br>elke maaltijd vastgelegd"),
    "pl": ("Sekki: dziennik posiłków", "Jedno zdjęcie,<br>każdy posiłek zapisany"),
    "sv": ("Sekki matdagbok", "Ett foto,<br>varje måltid loggad"),
    "tr": ("Sekki yemek günlüğü", "Tek fotoğraf,<br>her öğün kayıtta"),
    "ar": ("يوميات الطعام Sekki", "صورة واحدة<br>وتُسجَّل وجبتك"),
}

# 오른쪽에서 왼쪽으로 쓰는 언어: 검색 결과의 글과 폰 자리를 바꾸고, 아랍 글자가 끊기지 않게 자간을 0 으로.
RTL_LANGS = {"ar"}
RTL_CSS = """
body { font-family:-apple-system, "SF Arabic", "Geeza Pro", sans-serif; }
.eyebrow, .headline, .sub { letter-spacing:0; }
"""

# ⚠️ 바탕 · 글자색은 마케팅 스크린샷(make_marketing_screenshots.py)과 같다: 밝은 회색 바탕, 검은 헤드라인,
#    회색 보조문, 검은 기기. 눈썹글은 앱의 키 컬러 고추장(AccentColor #B23E0A).
BASE_CSS = """
* { margin:0; padding:0; box-sizing:border-box; }
html,body { width:%(W)dpx; height:%(H)dpx; overflow:hidden; }
body { background:#f4f4f5; position:relative;
  font-family:-apple-system, "SF Pro Display", "Apple SD Gothic Neo", sans-serif; }
.glow { position:absolute; border-radius:50%%; filter:blur(170px); pointer-events:none; }
.text { position:absolute; display:flex; flex-direction:column; justify-content:center; }
.eyebrow { font-weight:700; color:#B23E0A; letter-spacing:-0.01em; line-height:1.15; }
.headline { font-weight:800; color:#141416; letter-spacing:-0.03em; line-height:1.15; text-wrap:balance; }
.sub { font-weight:500; color:#8e8e94; letter-spacing:-0.01em; line-height:1.35; text-wrap:balance; }
:lang(ko) .headline, :lang(ko) .sub, :lang(ko) .eyebrow { word-break:keep-all; }
.phone { position:absolute; background:#17171a; border:6px solid #3a3a3e; padding:40px; border-radius:190px;
  box-shadow: 60px 90px 160px rgba(0,0,0,.24), 20px 30px 60px rgba(0,0,0,.14); }
.phone img { width:100%%; display:block; border-radius:152px; }
.photo { position:absolute; border-radius:56px; object-fit:cover; box-shadow: 30px 40px 90px rgba(0,0,0,.18); }
"""

# 글이 상자를 넘지 않을 때까지 줄인다. 끝까지 안 맞으면 표시하고 멈춘다. (고치지 않는다)
FIT_JS = """
<script>
function lines(el) {
  return Math.round(el.getBoundingClientRect().height / parseFloat(getComputedStyle(el).lineHeight));
}
function fit(box, el, max, min) {
  const want = el.querySelectorAll('br').length + 1;
  let size = max;
  el.style.fontSize = size + 'px';
  while (size > min && (box.scrollHeight > box.clientHeight + 1 || box.scrollWidth > box.clientWidth + 1 ||
         lines(el) > want)) {
    size -= 4; el.style.fontSize = size + 'px';
  }
  if (box.scrollHeight > box.clientHeight + 1 || box.scrollWidth > box.clientWidth + 1 || lines(el) > want)
    document.body.dataset.overflow = '1';
}
document.fonts.ready.then(() => {
  const box = document.querySelector('.text');
  const h = document.querySelector('.headline');
  fit(box, h, +h.dataset.max, +h.dataset.min);
  document.body.dataset.done = '1';
});
</script>
"""


def chrome(args, until, timeout=900):
    """headless Chrome 을 돌리고, 결과가 나오면 끝내기를 기다리지 않고 닫는다.
    ⚠️ 기계가 바쁘면 Chrome 이 결과를 낸 뒤에도 몇 분씩 안 끝난다."""
    import time
    log = pathlib.Path(tempfile.mkstemp(prefix="sekki-chrome-", suffix=".log")[1])
    with open(log, "w") as fh:
        p = subprocess.Popen([CHROME, "--headless=new", f"--user-data-dir={PROFILE}", *args],
                             stdout=fh, stderr=subprocess.STDOUT, text=True)
        start = time.time()
        while time.time() - start < timeout:
            out = log.read_text(errors="ignore")
            if until(out):
                time.sleep(1)
                break
            if p.poll() is not None:
                break
            time.sleep(1)
        out = log.read_text(errors="ignore")
        if p.poll() is None:
            p.kill(); p.wait()
    log.unlink(missing_ok=True)
    return out


def shot(lang, name):
    # 한국어는 docs/screenshots/ 바로 아래, 다른 언어는 raw/<언어>/ 의 그 언어 화면
    base = ROOT / "docs" / "screenshots"
    if lang == "en-GB": lang = "en"   # 영국 영어는 원본을 따로 찍지 않는다 — en 화면을 쓴다 (없는 폴더를 보면 빈 기기가 나온다)
    return(base / name if lang == "ko" else base / "raw" / lang / name).as_uri()


def phone(img, left, top, width, rotate=0):
    return (f'<div class="phone" style="left:{left}px;top:{top}px;width:{width}px;'
            f'transform:rotate({rotate}deg)"><img src="{img}"></div>')


def search_html(lang):
    W, H, (l, t, r, b) = SPEC["search"]
    eyebrow, headline, sub = SEARCH[lang]
    sw, sh = r - l, b - t
    col = int(sw * 0.58)
    ph_w = 1000
    ph_left = l + col + int(sw * 0.03)
    text_left = l
    if lang in RTL_LANGS:   # 거울처럼: 폰은 왼쪽, 글은 오른쪽
        ph_left = W - ph_left - ph_w - 80   # 테두리 · 여백(padding 40 x2) 만큼 더 민다
        text_left = r - col
    return f"""
<div class="glow" style="left:{ph_left - 250}px;top:700px;width:1600px;height:1600px;background:rgba(255,170,60,.22)"></div>
<div class="glow" style="left:{l - 700}px;top:{t - 500}px;width:1400px;height:1000px;background:rgba(178,62,10,.07)"></div>
{phone(shot(lang, "01-feed.png"), ph_left, t - 360, ph_w, 0)}
<div class="text" style="left:{text_left}px;top:{t}px;width:{col}px;height:{sh}px">
  <div class="eyebrow" style="font-size:92px">{eyebrow}</div>
  <div class="headline" data-max="220" data-min="120" style="margin-top:36px">{headline}</div>
  <div class="sub" style="font-size:80px;margin-top:52px">{sub}</div>
</div>"""


def header_html(lang):
    W, H, (l, t, r, b) = SPEC["header"]
    eyebrow, headline = HEADER[lang]
    sw, sh = r - l, b - t
    # 앱에 실제로 쓰인 음식 사진(docs/screenshots/seed)을 안전 영역 바깥에 흩는다(잘려도 되는 장식).
    seed = ROOT / "docs" / "screenshots" / "seed"
    photos = [("03.jpg", 1000, 70, 300, -8), ("05.jpg", 1010, 1250, 260, 10),
              ("07.jpg", 2560, 40, 280, 7), ("09.jpg", 2600, 1260, 300, -6)]
    photos_html = "".join(f'<img class="photo" src="{(seed / f).as_uri()}" style="left:{x}px;top:{y}px;width:{w}px;'
                          f'height:{w}px;transform:rotate({rot}deg)">' for f, x, y, w, rot in photos)
    return f"""
<div class="glow" style="left:{l - 200}px;top:{t - 400}px;width:{sw + 400}px;height:{sh + 800}px;background:rgba(255,170,60,.14)"></div>
{photos_html}
{phone(shot(lang, "01-feed.png"), 300, 360, 640, -9)}
{phone(shot(lang, "02-detail.png"), 2900, 360, 640, 9)}
<div class="text" style="left:{l}px;top:{t}px;width:{sw}px;height:{sh}px;align-items:center;text-align:center">
  <div class="eyebrow" style="font-size:76px">{eyebrow}</div>
  <div class="headline" data-max="200" data-min="110" style="margin-top:22px">{headline}</div>
</div>"""


def render(lang, kind):
    W, H, _ = SPEC[kind]
    body = search_html(lang) if kind == "search" else header_html(lang)
    rtl = lang in RTL_LANGS
    direction = ' dir="rtl"' if rtl else ""
    extra_css = RTL_CSS if rtl else ""
    page = (f'<!doctype html><html lang="{lang}"{direction}><head><meta charset="utf-8"><style>'
            f'{BASE_CSS % {"W": W, "H": H}}{extra_css}</style></head><body>{body}{FIT_JS}</body></html>')
    html_path = pathlib.Path(tempfile.gettempdir()) / f"sekki-creative-{lang}-{kind}.html"
    html_path.write_text(page, encoding="utf-8")
    dom = chrome(["--dump-dom", f"--window-size={W},{H}", "--force-device-scale-factor=1", "--disable-gpu",
                  "--virtual-time-budget=3000", html_path.as_uri()], until=lambda out: "</html>" in out)
    if 'data-done="1"' not in dom:
        raise SystemExit(f"글 맞추기가 끝나지 않았다: {lang} {kind}")
    if 'data-overflow="1"' in dom:
        raise SystemExit(f"글이 안전 영역을 넘는다: {lang} {kind} - 문구를 줄일 것")
    locales = STORE.get(lang, [lang])
    out_dir = OUT / locales[0]
    out_dir.mkdir(parents=True, exist_ok=True)
    out_png = out_dir / f"{kind}.png"
    out_png.unlink(missing_ok=True)
    chrome([f"--screenshot={out_png}", f"--window-size={W},{H}", "--force-device-scale-factor=1",
            "--hide-scrollbars", "--disable-gpu", "--virtual-time-budget=3000",
            "--allow-file-access-from-files", html_path.as_uri()],
           until=lambda out: out_png.exists() and out_png.stat().st_size > 0 and "written" in out)
    if not out_png.exists() or out_png.stat().st_size == 0:
        raise SystemExit(f"Chrome 이 그리지 못했다: {out_png}")
    print(f"rendered {out_png}")
    for extra in locales[1:]:
        (OUT / extra).mkdir(parents=True, exist_ok=True)
        shutil.copyfile(out_png, OUT / extra / out_png.name)


if __name__ == "__main__":
    langs = sys.argv[1:] or list(SEARCH)
    for lang in langs:
        if lang not in SEARCH:
            raise SystemExit(f"모르는 언어: {lang} (아는 것: {', '.join(SEARCH)})")
        for kind in ("header", "search"):
            render(lang, kind)
