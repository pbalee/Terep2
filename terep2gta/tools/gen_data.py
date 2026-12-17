#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Terep2GTA – saját pálya és saját autó generátora.

Elkészíti a data/ mappa fájljait ugyanabban a formátumban, amit a játék olvas
(8 bites palettás PCX, és a DAT autómodell). Minden tartalom itt, kódból születik:
véletlen domborzat, tó, aszfaltút-hurok, földút, és egy saját tervezésű autó.

Használat:  python3 tools/gen_data.py [kimeneti mappa] [--seed N]
Függőség:   numpy
"""
import os
import struct
import sys

import numpy as np

N = 256                  # térkép mérete (pixel)
HSCALE = 0.44            # a játék: magasság = index * 0.44 m
CELL = 4.0               # a játék: 1 térkép-pixel = 4 m
SPAWN = (118, 112)       # a játék itt rakja le az autót, -y (észak) felé nézve


# ---------------------------------------------------------------- PCX író
def write_pcx(path, idx, pal):
    """idx: (h, w) uint8 tömb, pal: 256x3 uint8 – 8 bites, 1 síkos, RLE PCX."""
    h, w = idx.shape
    bpl = w + (w & 1)
    hdr = bytearray(128)
    hdr[0:4] = bytes([10, 5, 1, 8])
    struct.pack_into('<4H', hdr, 4, 0, 0, w - 1, h - 1)
    struct.pack_into('<2H', hdr, 12, 72, 72)
    hdr[65] = 1
    struct.pack_into('<2H', hdr, 66, bpl, 1)
    out = bytearray(hdr)
    for y in range(h):
        row = list(idx[y]) + ([0] if bpl > w else [])
        x = 0
        while x < bpl:
            c = row[x]
            run = 1
            while x + run < bpl and row[x + run] == c and run < 63:
                run += 1
            if run > 1 or c >= 0xC0:
                out += bytes([0xC0 | run, c])
            else:
                out.append(c)
            x += run
    out.append(0x0C)
    out += np.asarray(pal, dtype=np.uint8).reshape(-1).tobytes()
    with open(path, 'wb') as f:
        f.write(out)


# ---------------------------------------------------------------- zaj
def value_noise(rng, size, cells):
    g = rng.random((cells + 1, cells + 1))
    t = np.linspace(0, cells, size, endpoint=False)
    i = t.astype(int)
    f = t - i
    f = f * f * (3 - 2 * f)
    a = g[np.ix_(i, i)]
    b = g[np.ix_(i, i + 1)]
    c = g[np.ix_(i + 1, i)]
    d = g[np.ix_(i + 1, i + 1)]
    fy = f[:, None]
    fx = f[None, :]
    return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy


def fbm(rng, size, base=4, octaves=5):
    out = np.zeros((size, size))
    amp, tot = 1.0, 0.0
    for o in range(octaves):
        out += value_noise(rng, size, base * 2 ** o) * amp
        tot += amp
        amp *= 0.5
    return out / tot


def blur(a, r):
    k = np.ones(2 * r + 1) / (2 * r + 1)
    p = np.pad(a, r, mode='edge')
    p = np.apply_along_axis(lambda m: np.convolve(m, k, mode='valid'), 0, p)
    return np.apply_along_axis(lambda m: np.convolve(m, k, mode='valid'), 1, p)


# ---------------------------------------------------------------- útvonalak
def catmull_loop(pts, per=60):
    pts = np.asarray(pts, float)
    n = len(pts)
    out = []
    for i in range(n):
        p0, p1, p2, p3 = pts[(i - 1) % n], pts[i], pts[(i + 1) % n], pts[(i + 2) % n]
        for t in np.linspace(0, 1, per, endpoint=False):
            t2, t3 = t * t, t * t * t
            out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2
                              + (-p0 + 3 * p1 - 3 * p2 + p3) * t3))
    return np.array(out)


def polyline(pts, per=40):
    pts = np.asarray(pts, float)
    out = []
    for a, b in zip(pts[:-1], pts[1:]):
        for t in np.linspace(0, 1, per, endpoint=False):
            out.append(a + (b - a) * t)
    out.append(pts[-1])
    return np.array(out)


def dist_to_path(path):
    yy, xx = np.mgrid[0:N, 0:N]
    d = np.full((N, N), 1e9)
    for (px, py) in path[::2]:
        d = np.minimum(d, (xx - px) ** 2 + (yy - py) ** 2)
    return np.sqrt(d)


# ---------------------------------------------------------------- pálya
# sávok (COL index = 16 * sáv + árnyalat), és az alapszínük (sötét -> világos)
BANDS = [
    ('aszfalt',   (58, 58, 62),   (150, 150, 156)),
    ('fu',        (28, 82, 22),   (120, 196, 70)),
    ('fu2',       (40, 74, 20),   (150, 180, 60)),
    ('fold',      (84, 54, 30),   (182, 132, 82)),
    ('szikla',    (78, 70, 62),   (176, 166, 150)),
    ('homok',     (150, 126, 80), (236, 214, 156)),
    ('viz',       (20, 50, 140),  (80, 150, 240)),
]
B = {name: i for i, (name, _, _) in enumerate(BANDS)}


def make_palette():
    pal = np.zeros((256, 3), np.uint8)
    for b, (_, lo, hi) in enumerate(BANDS):
        for s in range(16):
            t = s / 15.0
            pal[16 * b + s] = [round(lo[k] + (hi[k] - lo[k]) * t) for k in range(3)]
    for i in range(16 * len(BANDS), 256):          # a maradék: semleges szürke skála
        pal[i] = [(i * 7) % 256] * 3
    return pal


def make_map(seed):
    rng = np.random.default_rng(seed)
    yy, xx = np.mgrid[0:N, 0:N].astype(float)

    # domborzat: dombok + a szélek felé emelkedő hegyek
    h = fbm(rng, N, 3, 5) * 70 + 40
    edge = np.minimum(np.minimum(xx, N - 1 - xx), np.minimum(yy, N - 1 - yy))
    h += np.clip(1 - edge / 34.0, 0, 1) ** 2 * 120
    ridge = 1 - np.abs(fbm(rng, N, 5, 4) * 2 - 1)
    h += ridge ** 3 * 35

    # tó (északnyugat), szabálytalan parttal
    lake_c = (62, 66)
    lr = np.hypot(xx - lake_c[0], yy - lake_c[1]) / (36 + fbm(rng, N, 6, 3) * 14)
    bowl = np.clip(1 - lr, 0, 1)
    h = h * (1 - np.clip(bowl * 2.2, 0, 1)) + (14 + (1 - bowl) * 30) * np.clip(bowl * 2.2, 0, 1)

    # aszfaltút-hurok, a kezdőponton észak-déli irányban
    road = catmull_loop([(118, 170), SPAWN, (121, 64), (156, 38), (206, 54), (224, 112),
                         (196, 158), (206, 206), (152, 228), (96, 214), (92, 186)])
    track = polyline([(96, 214), (58, 190), (40, 140), (58, 104), (88, 98), (121, 64)])
    d_road = dist_to_path(road)
    d_track = dist_to_path(track)

    # az út menti terep simítása (az út követi a dombot, de nem ugrál)
    smooth = blur(h, 6)
    w_road = np.clip(1 - (d_road - 3.0) / 6.0, 0, 1)
    w_track = np.clip(1 - (d_track - 2.0) / 5.0, 0, 1) * 0.7
    h = h * (1 - np.maximum(w_road, w_track)) + smooth * np.maximum(w_road, w_track)
    h = np.clip(h, 2, 230)

    water_level = 30.0
    hi = np.round(h).astype(np.uint8)

    # sávok
    slope = np.hypot(*np.gradient(h * HSCALE)) / CELL
    grassmix = fbm(rng, N, 8, 3)
    band = np.where(grassmix > 0.52, B['fu2'], B['fu'])
    band = np.where((slope > 0.42) | (h > 175), B['szikla'], band)
    band = np.where((h < water_level + 4) & (bowl > 0), B['homok'], band)
    band = np.where(d_track < 2.2, B['fold'], band)
    band = np.where(d_road < 2.6, B['aszfalt'], band)
    band = np.where((h < water_level) & (bowl > 0.05), B['viz'], band)
    hi = np.where(band == B['viz'], np.uint8(water_level - 6), hi).astype(np.uint8)

    # árnyalat: napfény a domborzatból + szemcse
    gy, gx = np.gradient(hi.astype(float) * HSCALE / CELL)
    nrm = np.dstack([-gx, np.ones_like(gx), -gy])
    nrm /= np.linalg.norm(nrm, axis=2, keepdims=True)
    sun = np.array([-0.5, 0.75, -0.42])
    sun /= np.linalg.norm(sun)
    lit = np.clip(nrm @ sun, 0, 1)
    shade = 5 + lit * 9 + (fbm(rng, N, 32, 2) - 0.5) * 3
    shade = np.where(band == B['viz'], 8 + (fbm(rng, N, 16, 2) - 0.5) * 4, shade)
    shade = np.where(band == B['aszfalt'], 7 + lit * 4, shade)
    shade = np.clip(np.round(shade), 0, 15).astype(int)
    col = (band * 16 + shade).astype(np.uint8)

    assert d_road[SPAWN[1], SPAWN[0]] < 1.5, 'a kezdőpont nincs az úton'
    return hi, col


def make_maptex(seed):
    """256x256: a (shade*16 + sx, band*16 + sy) blokk a sáv adott árnyalatának 16x16-os mintája."""
    rng = np.random.default_rng(seed + 7)
    tex = np.zeros((256, 256), np.uint8)
    yy, xx = np.mgrid[0:16, 0:16]
    for b, (name, _, _) in enumerate(BANDS):
        for s in range(16):
            if name == 'viz':
                d = np.round(np.sin((xx + yy * 0.5) * 0.8 + s) * 1.2).astype(int)
            elif name == 'aszfalt':
                d = rng.choice([-1, 0, 0, 0, 1], (16, 16))
            elif name == 'szikla':
                d = np.round((value_noise(rng, 16, 4) - 0.5) * 5).astype(int)
            elif name in ('fu', 'fu2'):
                d = rng.choice([-2, -1, 0, 0, 1, 1, 2], (16, 16))
            else:
                d = rng.choice([-2, -1, 0, 1, 1], (16, 16))
            tex[b * 16:(b + 1) * 16, s * 16:(s + 1) * 16] = 16 * b + np.clip(s + d, 0, 15)
    return tex


# ---------------------------------------------------------------- autó
# DAT-koordináta: x jobbra, y hátra (az autó eleje a -y oldal), z fel; 50 egység = 1 m
# keresztmetszetek: (y, alsó félszélesség, alsó z, váll z, tető félszélesség, tető z)
SECTIONS = [
    (-112, 44, -6, 14, 38, 20),
    (-86,  54, -16, 24, 50, 28),
    (-34,  54, -16, 28, 50, 32),
    (2,    54, -16, 30, 40, 62),
    (66,   54, -16, 30, 40, 62),
    (98,   54, -16, 28, 46, 38),
    (112,  52, -10, 26, 44, 32),
]
HULL_COLOR_AT = (190, 95)        # a játék innen veszi a karosszéria színét
WHEEL_RECT = (118, 3, 31, 31)    # kerék-sprite
WHEEL_BG_AT = (115, 60)          # a sprite átlátszó színe
GLASS_RECT = (180, 120, 60, 60)  # üveg textúra helye


def car_vertices():
    v = []
    for (y, wb, zb, zs, wt, zt) in SECTIONS:
        v += [(-wb, y, zb), (wb, y, zb), (wb, y, zs), (wt, y, zt), (-wt, y, zt), (-wb, y, zs)]
    return v


def car_faces():
    """hull: körbefutó lapok + két véglap; glass: az üveg lapok (szélvédő, oldalablak, hátsó ablak)."""
    hull, glass = [], []
    ns = len(SECTIONS)
    for i in range(ns - 1):
        a, b = 6 * i, 6 * (i + 1)
        for k in range(6):
            k2 = (k + 1) % 6
            quad = [a + k, a + k2, b + k2, b + k]
            hull.append(quad)
            # üveg: a 2..5. szakasz felső része (2->3: oldal jobb, 3->4: tető, 4->5: oldal bal)
            if 2 <= i <= 4 and k in (2, 3, 4) and not (i == 3 and k == 3):
                glass.append(quad)
    hull.append([0, 1, 2, 3, 4, 5])
    last = 6 * (ns - 1)
    hull.append([last + k for k in range(6)])
    return hull, glass


def car_solids():
    """színes lapok (háromszögek): fényszórók, hűtőrács, lökhárítók -> (csúcsok, [(lap, szín)])"""
    quads = [
        ([(-36, -113, 2), (-18, -113, 2), (-18, -113, 12), (-36, -113, 12)], 3),   # bal fényszóró
        ([(36, -113, 2), (18, -113, 2), (18, -113, 12), (36, -113, 12)], 3),       # jobb fényszóró
        ([(-14, -113, 0), (14, -113, 0), (14, -113, 12), (-14, -113, 12)], 1),     # hűtőrács
        ([(-46, -114, -6), (46, -114, -6), (46, -114, -1), (-46, -114, -1)], 2),   # első lökhárító
        ([(-50, 113, -9), (50, 113, -9), (50, 113, -3), (-50, 113, -3)], 2),       # hátsó lökhárító
    ]
    verts, tris = [], []
    for q, c in quads:
        b = len(verts)
        verts += q
        tris += [([b, b + 1, b + 2], c), ([b, b + 2, b + 3], c)]
    return verts, tris


def write_car_dat(path):
    body = car_vertices()
    hull, glass = car_faces()
    sv, stris = car_solids()
    verts = body + sv
    off = len(body)
    nv = len(verts)
    fo = 134 + 28 * nv
    d = bytearray(fo)
    struct.pack_into('<H', d, 4, fo)
    struct.pack_into('<H', d, 132, nv)
    for i, (x, y, z) in enumerate(verts):
        struct.pack_into('<3i', d, 134 + 28 * i, int(x * 65536), int(y * 65536), int(z * 65536))
    for f in hull:                                   # burkoló lapok: 4, n, (2*i+1)..., 0
        d += bytes([4, len(f)])
        for vi in f:
            d += struct.pack('<H', 2 * vi + 1)
        d += struct.pack('<I', 0)
    gx, gy, gw, gh = GLASS_RECT
    uv = [(gx, gy), (gx + gw - 1, gy), (gx + gw - 1, gy + gh - 1), (gx, gy + gh - 1)]
    for f in glass:                                  # textúrázott lapok: 8, n, (2*i, 0, u, 0, v, 0)..., 6 nulla
        d += bytes([8, len(f)])
        for vi, (u, w) in zip(f, uv):
            d += struct.pack('<H', 2 * vi) + bytes([0, u, 0, w])
        d += bytes(6)
    for f, c in stris:                               # színes háromszög: 3, (2*i)..., 0, 0, 0, szín, 0, 0
        d += bytes([3])
        for vi in f:
            d += struct.pack('<H', 2 * (vi + off))
        d += bytes([0, 0, 0, c, 0, 0])
    with open(path, 'wb') as fh:
        fh.write(d)


def make_car_pcx():
    W, H = 320, 200
    pal = np.zeros((256, 3), np.uint8)
    pal[0] = (0, 0, 0)
    pal[1] = (24, 24, 26)         # rács
    pal[2] = (60, 60, 64)         # lökhárító
    pal[3] = (255, 244, 200)      # fényszóró
    pal[4] = (200, 0, 160)        # sprite-háttér (átlátszó)
    pal[5] = (226, 92, 18)        # karosszéria: narancs
    pal[6] = (240, 200, 40)       # kerékagy
    pal[7] = (140, 140, 140)
    pal[8] = (210, 30, 30)        # hátsó lámpa
    pal[9] = (255, 140, 30)       # index
    for i in range(32):           # üveg színátmenet
        t = i / 31
        pal[32 + i] = (int(30 + 90 * t), int(50 + 110 * t), int(70 + 130 * t))
    img = np.full((H, W), 5, np.uint8)
    # kerék-sprite: átlátszó háttér, sárga agy, sötét gumi
    x0, y0, w, h = WHEEL_RECT
    img[y0 - 3:y0 + h + 3, x0 - 3:x0 + w + 3] = 4
    yy, xx = np.mgrid[0:h, 0:w]
    r = np.hypot(xx - w / 2 + 0.5, yy - h / 2 + 0.5)
    sprite = np.where(r < 15.5, 0, 4)
    sprite = np.where(r < 9.5, 7, sprite)
    sprite = np.where(r < 7.5, 6, sprite)
    ang = np.arctan2(yy - h / 2, xx - w / 2)
    sprite = np.where((r < 9.5) & (r > 3) & (np.cos(ang * 5) > 0.75), 7, sprite)
    sprite = np.where(r < 2.5, 0, sprite)
    img[y0:y0 + h, x0:x0 + w] = sprite
    img[WHEEL_BG_AT[1], WHEEL_BG_AT[0]] = 4
    img[50:70, 105:125] = 4
    # hátsó lámpák (u 127..171, v 75..90)
    img[75:91, 127:172] = 5
    img[80:88, 128:140] = 8
    img[80:88, 159:171] = 8
    img[80:88, 140:143] = 9
    img[80:88, 156:159] = 9
    img[83:86, 145:155] = 2
    # üveg
    gx, gy, gw, gh = GLASS_RECT
    g = np.linspace(0, 31, gh).astype(int)[:, None] + np.zeros((1, gw), int)
    g = np.clip(g + (np.arange(gw)[None, :] // 12 % 2) * 2, 0, 31)
    img[gy:gy + gh, gx:gx + gw] = 32 + g
    img[HULL_COLOR_AT[1], HULL_COLOR_AT[0]] = 5
    return img, pal


# ---------------------------------------------------------------- fő
def main():
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    seed = 2027
    if '--seed' in sys.argv:
        seed = int(sys.argv[sys.argv.index('--seed') + 1])
        args = [a for a in args if a != str(seed)]
    out = args[0] if args else os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'data')
    os.makedirs(out, exist_ok=True)
    pal = make_palette()
    hmap, col = make_map(seed)
    gray = np.repeat(np.arange(256, dtype=np.uint8)[:, None], 3, axis=1)
    write_pcx(os.path.join(out, 'MAP.PCX'), hmap, gray)
    write_pcx(os.path.join(out, 'COL.PCX'), col, pal)
    write_pcx(os.path.join(out, 'MAPTEX.PCX'), make_maptex(seed), pal)
    cimg, cpal = make_car_pcx()
    write_pcx(os.path.join(out, 'CAR1.PCX'), cimg, cpal)
    write_car_dat(os.path.join(out, 'CAR1.DAT'))
    print('kész:', os.path.abspath(out))


if __name__ == '__main__':
    main()
