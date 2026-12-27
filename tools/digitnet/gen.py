"""Szintetikus számdob-cellák gyártása a számjegyfelismerő háló tanításához.

A cella ugyanolyan, mint amit az app a DigitGrid.cell() alapján kivág: 0,9 x 1,35
számjegymagasság, a zöld csatorna, 20 x 30 pontra kicsinyítve, 2-98 % kontrasztnyújtással.
"""
import glob
import math
import os
import random
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

W, H = 80, 120          # 4x munkaméret
# betűtípusok mappája (almappákkal együtt), a FONT_DIR környezeti változóval adható meg
FONT_DIR = os.environ.get('FONT_DIR', 'fonts')


def font_list():
    files = []
    for ext in ('ttf', 'otf'):
        files += glob.glob(os.path.join(FONT_DIR, '**', '*.' + ext), recursive=True)
    if not files:
        sys.exit(f'Nincs betűtípus itt: {FONT_DIR}')
    out = []
    for f in sorted(set(files)):
        weight = 1
        if any(k in f.lower() for k in ('condensed', 'narrow', 'oswald', 'pathway', 'bebas', 'din')):
            weight = 4
        out += [f] * weight
    return out


def glyphs():
    """(font, számjegy) -> levágott alfa-maszk, 160 pont magasan."""
    cache = {}
    fonts = []
    for f in font_list():
        if f not in cache:
            try:
                ft = ImageFont.truetype(f, 200)
                g = []
                for d in '0123456789':
                    box = ft.getbbox(d)
                    im = Image.new('L', (box[2] - box[0] + 4, box[3] - box[1] + 4), 0)
                    ImageDraw.Draw(im).text((2 - box[0], 2 - box[1]), d, fill=255, font=ft)
                    im = im.crop(im.getbbox())
                    g.append(im.resize((max(1, round(im.width * 160 / im.height)), 160), Image.BILINEAR))
                cache[f] = g
            except Exception:
                cache[f] = None
        if cache[f]:
            fonts.append(cache[f])
    return fonts


def sample(fonts, rnd):
    font = rnd.choice(fonts)
    d = rnd.randrange(10)
    light = rnd.random() < 0.85          # világos számjegy sötét dobon
    bg = rnd.randint(0, 75)
    fg = rnd.randint(max(110, bg + 55), 255)
    if not light:
        bg, fg = 255 - bg, 255 - fg
    frame = rnd.randint(60, 215) if light else rnd.randint(0, 150)

    dh = H / 1.35 * rnd.uniform(0.82, 1.16)     # számjegymagasság
    narrow = rnd.uniform(0.75, 1.22)
    cx = W / 2 + max(-0.24, min(0.24, rnd.gauss(0, 0.075))) * W
    cy = H / 2 + max(-0.14, min(0.14, rnd.gauss(0, 0.045))) * H

    im = Image.new('L', (W, H), bg)

    def put(digit, x, y, level=fg):
        m = font[digit]
        gw = max(2, round(m.width * dh / 160 * narrow))
        m = m.resize((min(gw, int(W * 0.95)), max(4, round(dh))), Image.BILINEAR)
        im.paste(level, (round(x - m.width / 2), round(y - m.height / 2)), m)

    pitch = dh * rnd.uniform(1.22, 1.65)
    target = np.zeros(10, np.float32)
    if rnd.random() < 0.30:
        # félig átfordult dob: d felfelé csúszik, d+1 alulról jön
        f = rnd.random()
        e = (d + 1) % 10
        y = cy + rnd.uniform(-0.04, 0.04) * H
        put(d, cx, y - f * pitch)
        put(e, cx, y + (1 - f) * pitch)
        p = 1 / (1 + math.exp(-(f - 0.52) * 16))
        target[d] += 1 - p
        target[e] += p
    else:
        put(d, cx, cy)
        target[d] = 1
        if rnd.random() < 0.45:          # a szomszéd számjegyek széle
            put((d + 9) % 10, cx, cy - pitch)
            put((d + 1) % 10, cx, cy + pitch)

    dr = ImageDraw.Draw(im)
    # dob-ablak és a körülötte látszó keret
    half = rnd.uniform(0.40, 0.85) * W
    if rnd.random() < 0.55:
        half = max(half, dh * 0.36)
        left = cx - half * rnd.uniform(0.9, 1.15)
        right = cx + half * rnd.uniform(0.9, 1.15)
        side = rnd.random()
        if left > 0 and side < 0.8:
            dr.rectangle([0, 0, left, H], fill=frame)
        if right < W and side > 0.2:
            dr.rectangle([right, 0, W, H], fill=frame)
    if rnd.random() < 0.20:
        dr.rectangle([0, 0, W, max(0, cy - dh * rnd.uniform(0.58, 0.72))], fill=frame)
    if rnd.random() < 0.20:
        dr.rectangle([0, min(H - 1, cy + dh * rnd.uniform(0.58, 0.72)), W, H], fill=frame)
    # dobok közötti vékony rés
    if rnd.random() < 0.25:
        x = rnd.choice([rnd.uniform(0, W * 0.1), rnd.uniform(W * 0.9, W)])
        dr.line([x, 0, x, H], fill=rnd.randint(30, 200), width=rnd.randint(1, 3))
    # pöcök a számjegy alatt
    if rnd.random() < 0.20:
        y = cy + dh * rnd.uniform(0.56, 0.68)
        dr.ellipse([cx - W * 0.22, y, cx + W * 0.22, y + rnd.uniform(5, 14)], fill=rnd.randint(90, 210))
    # tizedesvessző-jel töredéke
    if rnd.random() < 0.07:
        x = rnd.choice([rnd.uniform(-8, 12), rnd.uniform(W - 12, W + 8)])
        y = rnd.uniform(H * 0.66, H * 0.92)
        r = rnd.uniform(9, 17)
        dr.ellipse([x - r, y - r, x + r, y + r], outline=rnd.randint(170, 255), width=rnd.randint(2, 6))
    # skálavonások az utolsó dobon
    if rnd.random() < 0.10:
        x = cx + dh * rnd.uniform(0.33, 0.5)
        step = rnd.uniform(9, 18)
        y = rnd.uniform(0, step)
        level = rnd.randint(120, 230)
        while y < H:
            dr.line([x, y, x + rnd.uniform(8, 16), y], fill=level, width=rnd.randint(2, 5))
            y += step

    # döntés, nyírás
    if rnd.random() < 0.8:
        im = im.rotate(rnd.gauss(0, 3.2), Image.BILINEAR, fillcolor=bg)
    if rnd.random() < 0.3:
        s = rnd.uniform(-0.12, 0.12)
        im = im.transform((W, H), Image.AFFINE, (1, s, -s * H / 2, 0, 1, 0), Image.BILINEAR, fillcolor=bg)
    if rnd.random() < 0.75:
        im = im.filter(ImageFilter.GaussianBlur(rnd.uniform(0.3, 3.2)))

    a = np.asarray(im, np.float32)
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    # ferde megvilágítás és henger-árnyék
    if rnd.random() < 0.7:
        g = 1 + rnd.uniform(-0.45, 0.45) * (xx / W - 0.5) + rnd.uniform(-0.45, 0.45) * (yy / H - 0.5)
        a = a * g + rnd.uniform(-15, 25)
    if rnd.random() < 0.4:
        a = a * (1 - rnd.uniform(0.1, 0.6) * (np.abs(yy / H - 0.5) * 2) ** 3)
    # csillanás
    if rnd.random() < 0.15:
        gx, gy, r = rnd.uniform(0, W), rnd.uniform(0, H), rnd.uniform(8, 40)
        a = a + rnd.uniform(30, 120) * np.exp(-((xx - gx) ** 2 + (yy - gy) ** 2) / (r * r))
    a = np.clip(a, 0, 255)

    small = np.asarray(Image.fromarray(a.astype(np.uint8)).resize((20, 30), Image.BOX), np.float32)
    small = small + np.random.normal(0, rnd.uniform(0, 7), small.shape)
    v = np.sort(small.ravel())
    lo, hi = v[int(600 * 0.02)], v[min(599, int(600 * 0.98))]
    out = np.clip(np.round((small - lo) * 255 / max(1, hi - lo)), 0, 255).astype(np.uint8)
    return out, target


if __name__ == '__main__':
    n, seed, path = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
    rnd = random.Random(seed)
    np.random.seed(seed)
    fonts = glyphs()
    xs = np.zeros((n, 30, 20), np.uint8)
    ys = np.zeros((n, 10), np.float32)
    for i in range(n):
        xs[i], ys[i] = sample(fonts, rnd)
    np.savez(path, x=xs, y=ys)
    print('kész', n, 'betűtípus-súly', len(fonts))
