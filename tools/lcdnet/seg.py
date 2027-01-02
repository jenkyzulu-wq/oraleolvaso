"""Hétszegmenses számjegyek rajzolása a tanítóadatokhoz."""
import random

from PIL import Image, ImageDraw

SEGS = {0: 'abcdef', 1: 'bc', 2: 'abdeg', 3: 'abcdg', 4: 'bcfg', 5: 'acdfg',
        6: 'acdefg', 7: 'abc', 8: 'abcdefg', 9: 'abcdfg'}


class Style:
    def __init__(self, rnd):
        self.kind = rnd.choice(['trap', 'trap', 'hex', 'hex', 'rect'])
        self.aspect = rnd.uniform(0.44, 0.68)          # szélesség / magasság
        self.t = rnd.uniform(0.10, 0.21)               # szegmensvastagság / magasság
        self.gap = rnd.uniform(0.006, 0.035)           # rés / magasság
        self.slant = rnd.uniform(0.0, 0.18) if rnd.random() < 0.4 else rnd.uniform(-0.03, 0.04)
        self.pitch = rnd.uniform(1.13, 1.6)            # osztás / számjegyszélesség
        self.seven_f = rnd.random() < 0.15             # 7-es az f szegmenssel
        self.bare6 = rnd.random() < 0.08               # 6-os felső vonás nélkül
        self.bare9 = rnd.random() < 0.08


def segments(d, st):
    s = SEGS[d]
    if d == 7 and st.seven_f:
        s += 'f'
    if d == 6 and st.bare6:
        s = s.replace('a', '')
    if d == 9 and st.bare9:
        s = s.replace('d', '')
    return s


def polys(w, h, st):
    t = min(st.t * h, w * 0.34)
    g = st.gap * h
    m = h / 2
    if st.kind == 'trap':
        return {
            'a': [(g, 0), (w - g, 0), (w - t - g, t), (t + g, t)],
            'd': [(t + g, h - t), (w - t - g, h - t), (w - g, h), (g, h)],
            'f': [(0, g), (t, t + g), (t, m - t / 2 - g), (0, m - g)],
            'e': [(0, m + g), (t, m + t / 2 + g), (t, h - t - g), (0, h - g)],
            'b': [(w, g), (w, m - g), (w - t, m - t / 2 - g), (w - t, t + g)],
            'c': [(w, m + g), (w, h - g), (w - t, h - t - g), (w - t, m + t / 2 + g)],
            'g': [(g, m), (t + g, m - t / 2), (w - t - g, m - t / 2), (w - g, m), (w - t - g, m + t / 2), (t + g, m + t / 2)],
        }
    q = t / 2
    if st.kind == 'hex':
        def hor(y):
            return [(q + g, y), (t + g, y - q), (w - t - g, y - q), (w - q - g, y), (w - t - g, y + q), (t + g, y + q)]

        def ver(x, y0, y1):
            return [(x, y0 + g), (x + q, y0 + q + g), (x + q, y1 - q - g), (x, y1 - g), (x - q, y1 - q - g), (x - q, y0 + q + g)]
        return {'a': hor(q), 'g': hor(m), 'd': hor(h - q),
                'f': ver(q, q, m), 'b': ver(w - q, q, m), 'e': ver(q, m, h - q), 'c': ver(w - q, m, h - q)}

    def box(x0, y0, x1, y1):
        return [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]
    return {'a': box(t + g, 0, w - t - g, t), 'g': box(t + g, m - q, w - t - g, m + q), 'd': box(t + g, h - t, w - t - g, h),
            'f': box(0, g + t * 0.3, t, m - g), 'b': box(w - t, g + t * 0.3, w, m - g),
            'e': box(0, m + g, t, h - g - t * 0.3), 'c': box(w - t, m + g, w, h - g - t * 0.3)}


def draw_digit(dr, d, x, y, w, h, st, ink, ghost=None):
    """(x, y) a számjegy dobozának bal felső sarka; a dőlés a doboz közepe körül."""
    on = segments(d, st)
    for name, p in polys(w, h, st).items():
        if name in on:
            fill = ink
        elif ghost is not None:
            fill = ghost
        else:
            continue
        dr.polygon([(x + px + st.slant * (h / 2 - py), y + py) for px, py in p], fill=fill)
