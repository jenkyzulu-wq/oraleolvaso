"""Szintetikus hétszegmenses számjegy-cellák a felismerő hálóhoz.

Használat: python gen_cell.py <darab> <mag> <kimenet.npz>
A cella a számjegy (cx, cy, w, h) dobozából: 1,24 w x 1,2 h, 20 x 30 pontra, 2-98 % nyújtással
(a Dart oldali párja: LcdReader.cell).
"""
import random
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

from seg import Style, draw_digit

W, H = 80, 120


def sample(rnd):
    rr = rnd.uniform
    st = Style(rnd)
    d = rnd.randrange(10)
    if rnd.random() < 0.12:
        bg = rr(5, 90)
        ink = min(255, bg + rr(80, 230))
    else:
        bg = rr(70, 240)
        ink = max(0, bg - rr(45, 215))
    bg, ink = int(bg), int(ink)
    # a számjegy doboza a cellán belül, a keresőháló hibájával
    bw = W / 1.24 * np.exp(rnd.gauss(0, 0.075))
    bh = H / 1.2 * np.exp(rnd.gauss(0, 0.05))
    cx = W / 2 + rnd.gauss(0, 0.06) * bw
    cy = H / 2 + rnd.gauss(0, 0.035) * bh
    dw = bh * st.aspect if rnd.random() < 0.3 else bw
    st.aspect = dw / bh
    im = Image.new('L', (W * 2, H * 2), bg)
    dr = ImageDraw.Draw(im)
    ox, oy = W / 2, H / 2                       # a cella a vászon közepe
    x, y = ox + cx - dw / 2, oy + cy - bh / 2
    ghost = int(bg + (ink - bg) * rr(0.05, 0.25)) if rnd.random() < 0.45 else None
    draw_digit(dr, d, x, y, dw, bh, st, ink, ghost)
    pitch = dw * st.pitch
    for side in (-1, 1):
        if rnd.random() < 0.85:
            draw_digit(dr, rnd.randrange(10), x + side * pitch, y, dw, bh, st, ink, ghost)
    if rnd.random() < 0.15:                     # tizedespont
        r = bh * rr(0.04, 0.09)
        px = x + dw + (pitch - dw) / 2 if rnd.random() < 0.6 else x - (pitch - dw) / 2
        dr.ellipse([px - r, y + bh - 2 * r, px + r, y + bh], fill=ink)
    if rnd.random() < 0.30:                     # a keret a számjegy fölött / alatt
        dark = rnd.randint(0, 70)
        if rnd.random() < 0.7:
            e = y - rr(-0.04, 0.2) * bh
            dr.rectangle([0, 0, W * 2, e], fill=dark)
        else:
            e = y + bh + rr(-0.02, 0.3) * bh
            dr.rectangle([0, e, W * 2, H * 2], fill=dark)
    if rnd.random() < 0.08:
        dark = rnd.randint(0, 80)
        if rnd.random() < 0.5:
            dr.rectangle([0, 0, x - rr(0.05, 0.3) * dw, H * 2], fill=dark)
        else:
            dr.rectangle([x + dw + rr(0.05, 0.3) * dw, 0, W * 2, H * 2], fill=dark)
    if rnd.random() < 0.10:                     # apró szemcse, karc
        for _ in range(rnd.randint(1, 3)):
            px, py, r = ox + rr(0, W), oy + rr(0, H), rr(1, 5)
            dr.ellipse([px - r, py - r, px + r, py + r], fill=rnd.randint(0, 255))

    if rnd.random() < 0.7:
        im = im.rotate(rnd.gauss(0, 2.5), Image.BILINEAR, fillcolor=bg)
    if rnd.random() < 0.75:
        im = im.filter(ImageFilter.GaussianBlur(rr(0.3, 3.6)))
    a = np.asarray(im, np.float32)[H // 2:H // 2 + H, W // 2:W // 2 + W]
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    if rnd.random() < 0.6:
        a = a * (1 + rr(-0.6, 0.6) * (xx / W - 0.5) + rr(-0.6, 0.6) * (yy / H - 0.5)) + rr(-20, 30)
    if rnd.random() < 0.30:                     # csillanás
        for _ in range(rnd.randint(1, 2)):
            gx, gy = rr(0, W), rr(0, H)
            a = a + rr(40, 220) * np.exp(-(((xx - gx) / rr(6, 45)) ** 2 + ((yy - gy) / rr(5, 45)) ** 2))
    if rnd.random() < 0.18:                     # tükröződés vagy árnyék takarja az egyik oldalt
        edge = rr(0.4, 0.85) * W
        soft = rr(2, 16)
        m = 1 / (1 + np.exp(-(xx - edge) / soft * 2))
        if rnd.random() < 0.4:
            m = 1 - 1 / (1 + np.exp(-(xx - (W - edge)) / soft * 2))
        level = rr(0, 255) + np.random.normal(0, rr(0, 12), a.shape)
        m = m * rr(0.5, 0.97)
        a = a * (1 - m) + level * m
    a = np.clip(a, 0, 255)
    small = np.asarray(Image.fromarray(a.astype(np.uint8)).resize((20, 30), Image.BOX), np.float32)
    small = small + np.random.normal(0, rr(0, 7), small.shape)
    v = np.sort(small.ravel())
    lo, hi = v[12], v[588]
    out = np.clip(np.round((small - lo) * 255 / max(1, hi - lo)), 0, 255).astype(np.uint8)
    target = np.zeros(10, np.float32)
    target[d] = 1
    return out, target


if __name__ == '__main__':
    n, seed, path = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
    rnd = random.Random(seed)
    np.random.seed(seed)
    xs = np.zeros((n, 30, 20), np.uint8)
    ys = np.zeros((n, 10), np.float32)
    for i in range(n):
        xs[i], ys[i] = sample(rnd)
    np.savez(path, x=xs, y=ys)
    print('kész', n)
