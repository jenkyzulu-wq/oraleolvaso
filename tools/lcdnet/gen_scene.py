"""Szintetikus mérőóra-képek a számjegykereső hálóhoz.

Használat: FONT_DIR=... python gen_scene.py <darab> <mag> <kimenet.npz>
A kép 208 x 112 pontos, szürke; a címke a nagy számjegyek (cx, cy, szélesség, magasság) listája.
"""
import glob
import io
import os
import random
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

from seg import Style, draw_digit

W, H, S = 208, 112, 2
FONT_DIR = os.environ.get('FONT_DIR', '/usr/share/fonts')
MAXD = 12
_fonts = None
_cache = {}


def font(rnd, size):
    global _fonts
    if _fonts is None:
        _fonts = []
        for f in sorted(glob.glob(os.path.join(FONT_DIR, '**', '*.ttf'), recursive=True)):
            try:
                ImageFont.truetype(f, 20).getbbox('kWh 012')
                _fonts.append(f)
            except Exception:
                pass            # pl. rögzített méretű (bittérképes) betűtípus
        if not _fonts:
            sys.exit(f'Nincs betűtípus itt: {FONT_DIR}')
    f = rnd.choice(_fonts)
    key = (f, size)
    if key not in _cache:
        if len(_cache) > 3000:
            _cache.clear()
        _cache[key] = ImageFont.truetype(f, size)
    return _cache[key]


WORDS = ['kWh', 'kW h', 'kvarh', 'm3', 'kW', 'SANXING', 'imp/kWh', '1000imp/kWh', 'Landis+Gyr', 'ISKRA', 'Sagemcom',
         'MID', 'CE', 'T1', 'T2', 'L1 L2 L3', '3x230/400V', '5(60)A', '50Hz', 'No.', '2024', '440032620105119',
         '85001250', 'kl. B', 'EN50470', 'P1', 'OBIS 1.8.0', 'TOTAL', '1.8.1', 'Elster', 'ZPA', 'ELGAMA']


def words(dr, rnd, n, area, color, lo, hi):
    x0, y0, x1, y1 = area
    for _ in range(n):
        if x1 - x0 < 4 or y1 - y0 < 4:
            return
        size = int(rnd.uniform(lo, hi) * S)
        text = rnd.choice(WORDS) if rnd.random() < 0.75 else str(rnd.randrange(10 ** rnd.randint(1, 9)))
        try:
            dr.text((rnd.uniform(x0, x1), rnd.uniform(y0, y1)), text, fill=color(), font=font(rnd, max(8, size)))
        except Exception:
            pass


def scene(rnd):
    cw, ch = W * S, H * S
    body = rnd.randint(30, 245) if rnd.random() < 0.5 else rnd.randint(160, 240)
    im = Image.new('L', (cw, ch), body)
    dr = ImageDraw.Draw(im)
    rr = lambda a, b: rnd.uniform(a, b)

    def contrast_with(v):
        return int(max(0, min(255, v + rnd.choice([-1, 1]) * rr(50, 190))))

    # a ház felirata, logó, LED, csavar, vonalkód
    words(dr, rnd, rnd.randint(0, 6), (-20, -10, cw, ch), lambda: contrast_with(body), 5, 20)
    for _ in range(rnd.randint(0, 2)):
        x, y, r = rr(0, cw), rr(0, ch), rr(4, 30)
        dr.ellipse([x - r, y - r, x + r, y + r], fill=rnd.randint(0, 255), outline=rnd.randint(0, 255))
    if rnd.random() < 0.15:
        x, y = rr(0, cw), rr(0, ch)
        for _ in range(rnd.randint(15, 45)):
            bw = rnd.randint(1, 5)
            dr.rectangle([x, y, x + bw, y + rr(20, 40)], fill=contrast_with(body))
            x += bw + rnd.randint(1, 4)

    st = Style(rnd)
    inverted = rnd.random() < 0.12           # világos számjegy sötét alapon (LED, háttérvilágítás)
    if inverted:
        panel = rnd.randint(5, 90)
        ink = int(min(255, panel + rr(90, 230)))
    else:
        panel = rnd.randint(70, 235)
        ink = int(max(0, panel - rr(55, 210)))

    dh = float(np.exp(rr(np.log(13), np.log(66)))) * S
    dw = dh * st.aspect
    n = rnd.randint(1, 9)
    if rnd.random() < 0.75:
        n = rnd.randint(4, 8)
    pitch = dw * st.pitch
    row = (n - 1) * pitch + dw
    # a sor kezdete: részben a képen kívülre is eshet
    if row < cw:
        x = rr(-0.1 * row, cw - 0.9 * row)
    else:
        x = rr(cw - row - dw, dw)
    y = rr(-0.05 * dh, max(0.0, ch - 0.95 * dh))

    # kijelző és kerete
    ml, mr = rr(0.05, 2.5) * dw, rr(0.05, 2.0) * dw
    mt = rr(0.03, 0.55) * dh if rnd.random() < 0.8 else rr(-0.02, 0.05) * dh
    mb = rr(0.05, 0.9) * dh
    box = [x - ml, y - mt, x + row + mr, y + dh + mb]
    if rnd.random() < 0.93:
        dr.rectangle(box, fill=panel)
        if rnd.random() < 0.75:
            fw = int(rr(2, 0.35 * dh + 4))
            dr.rectangle([box[0] - fw, box[1] - fw, box[2] + fw, box[3] + fw], outline=rnd.randint(0, 70), width=fw)
            if rnd.random() < 0.3:          # második, világos perem
                e = fw + int(rr(2, 8))
                dr.rectangle([box[0] - e, box[1] - e, box[2] + e, box[3] + e], outline=rnd.randint(150, 250), width=int(rr(1, 5)))
    else:
        panel = body
        ink = contrast_with(body)
    if rnd.random() < 0.5:                  # árnyék a kijelző valamelyik szélén
        side = rnd.randrange(4)
        d = rr(0.05, 0.5) * dh
        shade = rnd.randint(0, 80)
        sb = [list(box) for _ in range(4)]
        sb[0][3] = box[1] + d * 0.4
        sb[1][1] = box[3] - d * 0.4
        sb[2][2] = box[0] + d
        sb[3][0] = box[2] - d
        a, b, c, e = sb[side]
        dr.rectangle([min(a, c), min(b, e), max(a, c), max(b, e)], fill=shade)

    ghost = None
    if rnd.random() < 0.4:                  # halványan látszó, kikapcsolt szegmensek
        ghost = int(panel + (ink - panel) * rr(0.05, 0.22))
    digits = [rnd.randrange(10) for _ in range(n)]
    if rnd.random() < 0.4:                  # vezető nullák
        z = rnd.randint(1, n)
        digits[:z] = [0] * z
    small_tail = rnd.randint(1, 2) if (n > 3 and rnd.random() < 0.15) else 0
    boxes = []
    dot_at = n - rnd.randint(1, 3) if rnd.random() < 0.3 else None
    for i, d in enumerate(digits):
        hh, ww, yy = dh, dw, y
        if i >= n - small_tail:
            f = rr(0.72, 0.9)
            hh, ww, yy = dh * f, dw * f, y + dh * (1 - f)
        xx = x + i * pitch
        draw_digit(dr, d, xx, yy, ww, hh, st, ink, ghost)
        boxes.append((xx + ww / 2, yy + hh / 2, ww, hh))
        if dot_at == i:
            r = dh * rr(0.04, 0.09)
            px = xx + ww + (pitch - ww) / 2
            dr.ellipse([px - r, y + dh - 2 * r, px + r, y + dh], fill=ink)
    # kis kijelző-jelek: regiszterszám, mértékegység, ikonok (nem célpontok)
    below = y + dh + dh * rr(0.12, 0.4)
    if rnd.random() < 0.5:
        sh = dh * rr(0.22, 0.48)
        sx = x - ml * rr(0.2, 0.9) + rr(0, 0.4) * dw
        for k in range(rnd.randint(1, 4) if rnd.random() < 0.3 else 1):
            draw_digit(dr, rnd.randrange(10), sx + k * sh * st.aspect * 1.4, below, sh * st.aspect, sh, st, ink)
    if rnd.random() < 0.6:
        dr.text((x + row - rr(0.5, 2.5) * dw, below), rnd.choice(['kWh', 'kW h', 'm³', 'kW', 'kvarh', 'V', 'A']), fill=ink,
                font=font(rnd, max(8, int(dh * rr(0.2, 0.45)))))
    if rnd.random() < 0.15:
        for _ in range(rnd.randint(1, 5)):
            tx, ty, r = rr(x, x + row), below + rr(0, dh * 0.3), dh * rr(0.04, 0.1)
            dr.polygon([(tx, ty + r), (tx + r, ty - r), (tx + 2 * r, ty + r)], fill=ink)

    # csillanás
    a = np.asarray(im, np.float32)
    yy_, xx_ = np.mgrid[0:ch, 0:cw].astype(np.float32)
    if rnd.random() < 0.45:
        for _ in range(rnd.randint(1, 3)):
            gx, gy = rr(x, x + row), rr(y - 0.2 * dh, y + dh)
            rx, ry = rr(0.08, 1.2) * dw, rr(0.08, 0.6) * dh
            a = a + rr(50, 230) * np.exp(-(((xx_ - gx) / rx) ** 2 + ((yy_ - gy) / ry) ** 2))
    if rnd.random() < 0.7:
        a = a * (1 + rr(-0.5, 0.5) * (xx_ / cw - 0.5) + rr(-0.5, 0.5) * (yy_ / ch - 0.5)) + rr(-20, 30)
    a = np.clip(a, 0, 255)
    im = Image.fromarray(a.astype(np.uint8))

    # döntés, enyhe perspektíva
    ang = rnd.gauss(0, 2.2) if rnd.random() < 0.85 else rr(-9, 9)
    fill = int(a[0, 0])
    im = im.rotate(ang, Image.BILINEAR, fillcolor=fill)
    th = np.radians(ang)
    pts = []
    for (cx, cy, ww, hh) in boxes:
        ux, uy = cx - cw / 2, cy - ch / 2
        pts.append((cw / 2 + ux * np.cos(th) + uy * np.sin(th), ch / 2 - ux * np.sin(th) + uy * np.cos(th), ww, hh))

    if rnd.random() < 0.7:
        im = im.filter(ImageFilter.GaussianBlur(rr(0.3, 2.6)))
    im = im.resize((W, H), Image.BOX)
    if rnd.random() < 0.25:
        b = io.BytesIO()
        im.save(b, 'JPEG', quality=rnd.randint(30, 80))
        im = Image.open(b)
    out = np.asarray(im, np.float32)
    out = out + np.random.normal(0, rr(0, 7), out.shape)
    lab = np.zeros((MAXD, 4), np.float32)
    k = 0
    for cx, cy, ww, hh in pts:
        cx, cy, ww, hh = cx / S, cy / S, ww / S, hh / S
        if 0 <= cx < W and 0 <= cy < H and k < MAXD:
            lab[k] = (cx, cy, ww, hh)
            k += 1
    return np.clip(out, 0, 255).astype(np.uint8), lab


if __name__ == '__main__':
    n, seed, path = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
    rnd = random.Random(seed)
    np.random.seed(seed)
    xs = np.zeros((n, H, W), np.uint8)
    ys = np.zeros((n, MAXD, 4), np.float32)
    for i in range(n):
        xs[i], ys[i] = scene(rnd)
    np.savez(path, x=xs, y=ys)
    print('kész', n)
