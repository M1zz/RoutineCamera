#!/usr/bin/env python3
"""Mac App Store 스크린샷 합성: 헤드라인 + Mac 창 → 2880×1800.

입력  docs/screenshots/raw-mac/<언어>/<번호>-<장면>.png   (scripts/capture_mac_screenshots.sh 가 찍은 창)
출력  docs/screenshots/marketing/<언어>/mac-<번호>-<장면>.png  (DeployBar 가 Mac 자리에 올린다)

사용법: python3 scripts/make_mac_screenshots.py [언어 ...]   (없으면 문구가 있는 언어 전부)
"""
import subprocess, sys, pathlib, tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
RAW = ROOT / "docs/screenshots/raw-mac"
OUT = ROOT / "docs/screenshots/marketing"
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
W, H = 2880, 1800   # Mac App Store 규격 (16:10)
SCENES = ["01-stats.png", "02-feed.png", "03-calendar.png", "04-photos.png"]

# 장면 순서대로: 통계 · 식단 · 달력 · 사진. Mac 은 지난 기록을 돌아보는 곳이라는 한 가지 이야기.
COPY = {
    "ko": ["지난 식사를 한눈에", "먹은 날들이 차곡차곡", "한 달이 사진으로 보여요", "사진으로 돌아보는 식사"],
    "en": ["Your meals at a glance", "Every meal, day by day", "A month in photos", "Look back in pictures"],
    "en-GB": ["Your meals at a glance", "Every meal, day by day", "A month in photos", "Look back in pictures"],
    "zh-Hans": ["吃过的每一餐，一目了然", "一天天，一餐餐", "一个月，尽在照片里", "用照片回顾每一餐"],
    "zh-Hant": ["吃過的每一餐，一目了然", "一天天，一餐餐", "一個月，盡在照片裡", "用照片回顧每一餐"],
    "ja": ["これまでの食事をひと目で", "食べた日々が積み重なる", "ひと月が写真で見える", "写真でふり返る食事"],
    "ru": ["Все приёмы пищи как на ладони", "День за днём, блюдо за блюдом", "Месяц в фотографиях", "Вспомните всё по фото"],
    "es": ["Tus comidas de un vistazo", "Cada comida, día a día", "Un mes en fotos", "Repasa lo que comiste"],
    "de": ["Deine Mahlzeiten auf einen Blick", "Jede Mahlzeit, Tag für Tag", "Ein Monat in Fotos", "Rückblick in Bildern"],
    "fr": ["Vos repas en un coup d’œil", "Chaque repas, jour après jour", "Un mois en photos", "Revoyez vos repas en images"],
    "it": ["I tuoi pasti a colpo d’occhio", "Ogni pasto, giorno dopo giorno", "Un mese in foto", "Rivedi i pasti in immagini"],
    "pt-BR": ["Suas refeições num relance", "Cada refeição, dia após dia", "Um mês em fotos", "Relembre em imagens"],
    "th": ["เห็นทุกมื้อที่ผ่านมาในพริบตา", "ทุกมื้อ วันต่อวัน", "หนึ่งเดือนในรูปถ่าย", "ย้อนดูมื้ออาหารด้วยรูป"],
    "vi": ["Mọi bữa ăn trong tầm mắt", "Từng bữa, từng ngày", "Một tháng qua ảnh", "Nhìn lại bữa ăn bằng ảnh"],
    "cs": ["Vaše jídla na první pohled", "Každé jídlo, den po dni", "Měsíc ve fotkách", "Ohlédnutí v obrázcích"],
    "da": ["Dine måltider med ét blik", "Hvert måltid, dag for dag", "En måned i billeder", "Se tilbage i billeder"],
    "el": ["Τα γεύματά σας με μια ματιά", "Κάθε γεύμα, μέρα με τη μέρα", "Ένας μήνας σε φωτογραφίες", "Αναδρομή σε εικόνες"],
    "fi": ["Ateriasi yhdellä silmäyksellä", "Jokainen ateria, päivä päivältä", "Kuukausi kuvina", "Katso taaksepäin kuvina"],
    "id": ["Semua makananmu sekilas pandang", "Setiap makan, hari demi hari", "Sebulan dalam foto", "Kilas balik lewat gambar"],
    "nb": ["Måltidene dine med ett blikk", "Hvert måltid, dag for dag", "En måned i bilder", "Se tilbake i bilder"],
    "nl": ["Je maaltijden in één oogopslag", "Elke maaltijd, dag na dag", "Een maand in foto’s", "Kijk terug in beelden"],
    "pl": ["Twoje posiłki w jednym miejscu", "Każdy posiłek, dzień po dniu", "Miesiąc na zdjęciach", "Wspomnienia w obrazach"],
    "sv": ["Dina måltider i en överblick", "Varje måltid, dag för dag", "En månad i bilder", "Se tillbaka i bilder"],
    "tr": ["Öğünlerin tek bakışta", "Her öğün, gün gün", "Bir ay fotoğraflarla", "Fotoğraflarla geriye bak"],
    "ar": ["وجباتك في لمحة", "كل وجبة، يومًا بعد يوم", "شهر كامل بالصور", "استرجع وجباتك بالصور"],
}
RTL = {"ar"}

HTML = """<!doctype html><html lang="{lang}"{dir}><head><meta charset="utf-8"><style>
* {{ margin:0; padding:0; box-sizing:border-box; }}
html,body {{ width:{W}px; height:{H}px; overflow:hidden; }}
body {{ background:linear-gradient(180deg,#f6f6f8 0%,#e9eaef 100%);
  font-family:-apple-system,"Apple SD Gothic Neo","SF Arabic","Geeza Pro",sans-serif; }}
.headline {{ text-align:center; margin-top:120px; font-size:104px; font-weight:800; color:#141416;
  letter-spacing:{spacing}; line-height:1.2; }}
/* 창은 아래로 살짝 흘린다 — 2080×1544 원본을 그대로(1:1) 써서 글자가 흐려지지 않게 */
.window {{ display:block; width:2080px; margin:96px auto 0; border-radius:26px;
  box-shadow:0 60px 140px rgba(0,0,0,.26), 0 12px 36px rgba(0,0,0,.14); }}
</style></head><body><div class="headline">{headline}</div><img class="window" src="{img}"></body></html>"""

def render(lang):
    out = OUT / lang
    out.mkdir(parents=True, exist_ok=True)
    work = pathlib.Path(tempfile.mkdtemp(prefix="sekki-mac-shots-"))
    for scene, headline in zip(SCENES, COPY[lang]):
        src = RAW / lang / scene
        if not src.exists():
            raise SystemExit(f"원본이 없다: {src} — scripts/capture_mac_screenshots.sh {lang}")
        html = work / f"{lang}-{scene}.html"
        html.write_text(HTML.format(lang=lang, dir=' dir="rtl"' if lang in RTL else "", W=W, H=H,
                                    spacing="0" if lang in RTL else "-2px",
                                    headline=headline, img=src.as_uri()), encoding="utf-8")
        png = out / f"mac-{scene}"
        for _ in range(4):   # 바쁜 기계에선 headless Chrome 이 가끔 실패한다
            png.unlink(missing_ok=True)
            try:
                subprocess.run([CHROME, "--headless=new", f"--screenshot={png}", f"--window-size={W},{H}",
                                "--force-device-scale-factor=1", "--hide-scrollbars", "--disable-gpu",
                                f"--user-data-dir={tempfile.mkdtemp(prefix='sekki-mac-chrome-')}", html.as_uri()],
                               capture_output=True, timeout=300)
            except subprocess.TimeoutExpired:
                continue
            if png.exists() and png.stat().st_size > 0:
                break
        else:
            raise SystemExit(f"Chrome 이 그리지 못했다: {png}")
        print(f"rendered {png.relative_to(ROOT)}")

if __name__ == "__main__":
    for lang in (sys.argv[1:] or list(COPY)):
        render(lang)
