# -*- coding: utf-8 -*-
"""앱 클립 카드 그림 1800x1200 — 앱 아이콘과 같은 그릇 셋. 제목 · 부제는 iOS 가 카드 아래에 그린다."""
from pathlib import Path
from PIL import Image, ImageDraw

S, W, H = 2, 1800, 1200
TOP, BOTTOM = (255, 152, 82), (240, 93, 45)
column = Image.new("RGB", (1, H * S))
for y in range(H * S):
    t = y / (H * S - 1)
    column.putpixel((0, y), tuple(round(a + (b - a) * t) for a, b in zip(TOP, BOTTOM)))
card = column.resize((W * S, H * S)).convert("RGBA")


def bowl(cx, top, w, alpha, rice):
    layer = Image.new("RGBA", card.size, (0, 0, 0, 0))
    d, r = ImageDraw.Draw(layer), w * 0.47
    box = lambda *v: [round(x * S) for x in v]
    if rice:
        d.ellipse(box(cx - w * .385, top - w * .29, cx + w * .385, top + w * .37), fill=(255, 232, 196, 255))
    white = (255, 255, 255, alpha)
    d.pieslice(box(cx - r, top - r, cx + r, top + r), 0, 180, fill=white)
    d.rounded_rectangle(box(cx - w * .5, top - w * .012, cx + w * .5, top + w * .05), radius=w * .03 * S, fill=white)
    d.rounded_rectangle(box(cx - w * .18, top + w * .43, cx + w * .18, top + w * .56), radius=w * .04 * S, fill=white)
    card.alpha_composite(layer)


for i, (alpha, rice) in enumerate([(255, True), (110, False), (110, False)]):
    bowl(W / 2 + (i - 1) * 470, 540, 400, alpha, rice)
card.convert("RGB").resize((W, H), Image.LANCZOS).save(Path(__file__).with_name("card.png"))
