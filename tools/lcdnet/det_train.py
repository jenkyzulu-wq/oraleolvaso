"""python det_train.py <körök>  — bemenet: det*.npz (gen_scene.py), kimenet: det.pt."""
import glob
import sys
import time

import numpy as np
import torch
import torch.nn.functional as F

from det_model import Det

torch.manual_seed(1)
CW, CH, GW, GH = 192, 96, 48, 24

parts = [np.load(f) for f in sorted(glob.glob('det*.npz'))]
X = torch.from_numpy(np.concatenate([p['x'] for p in parts]))
L = np.concatenate([p['y'] for p in parts])
val = np.load('vdet.npz')


def targets(lab):
    n = len(lab)
    heat = np.zeros((n, GH, GW), np.float32)
    reg = np.zeros((n, 4, GH, GW), np.float32)
    mask = np.zeros((n, GH, GW), np.float32)
    best = np.full((n, GH, GW), 1e9, np.float32)
    b, k = np.nonzero(lab[:, :, 2] > 0)
    cx, cy, w, h = (lab[b, k, i] for i in range(4))
    ok = (cx >= 0) & (cx < CW) & (cy >= 0) & (cy < CH)
    b, cx, cy, w, h = b[ok], cx[ok], cy[ok], w[ok], h[ok]
    gx, gy = cx / 4, cy / 4
    ix, iy = gx.astype(int), gy.astype(int)
    for dy in (-2, -1, 0, 1, 2):
        for dx in (-2, -1, 0, 1, 2):
            x, y = ix + dx, iy + dy
            s = (x >= 0) & (x < GW) & (y >= 0) & (y < GH)
            d2 = (x + 0.5 - gx) ** 2 + (y + 0.5 - gy) ** 2
            sig = 0.6 + h / 160
            val_ = np.exp(-d2 / (2 * sig ** 2))
            if dx == 0 and dy == 0:
                val_ = np.ones_like(val_)
            np.maximum.at(heat, (b[s], y[s], x[s]), val_[s].astype(np.float32))
            if abs(dx) <= 1 and abs(dy) <= 1:
                for i in np.nonzero(s)[0]:
                    bb, yy, xx = b[i], y[i], x[i]
                    if d2[i] < best[bb, yy, xx]:
                        best[bb, yy, xx] = d2[i]
                        mask[bb, yy, xx] = 1
                        reg[bb, :, yy, xx] = (gx[i] - xx - 0.5, gy[i] - yy - 0.5, np.log(h[i] / 32), np.log(w[i] / 20))
    return torch.from_numpy(heat), torch.from_numpy(reg), torch.from_numpy(mask)


def batch(idx, train=True):
    ox = np.random.randint(0, 17) if train else 8
    oy = np.random.randint(0, 17) if train else 8
    x = X[idx][:, oy:oy + CH, ox:ox + CW] if train else torch.from_numpy(val['x'][idx][:, oy:oy + CH, ox:ox + CW])
    lab = (L[idx.numpy()] if train else val['y'][idx]).copy()
    lab[:, :, 0] -= ox
    lab[:, :, 1] -= oy
    x = x.unsqueeze(1).float() / 255 - 0.5
    if train:
        n = len(idx)
        x = x * (0.6 + torch.rand(n, 1, 1, 1) * 0.8) + (torch.rand(n, 1, 1, 1) - 0.5) * 0.2
    return x, targets(lab)


def loss_fn(out, t):
    heat, reg, mask = t
    p = torch.sigmoid(out[:, 0]).clamp(1e-5, 1 - 1e-5)
    pos = (heat == 1).float()
    lp = -(torch.log(p) * (1 - p) ** 2 * pos).sum()
    ln = -(torch.log(1 - p) * p ** 2 * (1 - heat) ** 4 * (1 - pos)).sum()
    n = pos.sum().clamp(min=1)
    lr = (F.smooth_l1_loss(out[:, 1:], reg, reduction='none', beta=0.1) * mask.unsqueeze(1)).sum() / mask.sum().clamp(min=1)
    return (lp + ln) / n, lr


net = Det()
if len(sys.argv) > 2:
    net.load_state_dict(torch.load(sys.argv[2]))
epochs, bs = int(sys.argv[1]), 64
opt = torch.optim.AdamW(net.parameters(), lr=1e-3, weight_decay=0.01)
sch = torch.optim.lr_scheduler.OneCycleLR(opt, 8e-3, total_steps=epochs * (len(X) // bs), pct_start=0.1)
for ep in range(epochs):
    t0 = time.time()
    net.train()
    perm = torch.randperm(len(X))
    th = tr = 0.0
    for i in range(len(X) // bs):
        x, t = batch(perm[i * bs:(i + 1) * bs])
        a, b = loss_fn(net(x), t)
        opt.zero_grad()
        (a + 2 * b).backward()
        opt.step()
        sch.step()
        th += a.item()
        tr += b.item()
    net.eval()
    tp = fp = fn = 0
    with torch.no_grad():
        for s in range(0, len(val['x']), 200):
            x, t = batch(np.arange(s, min(s + 200, len(val['x']))), False)
            p = torch.sigmoid(net(x)[:, 0:1])
            peak = ((p == F.max_pool2d(p, 3, 1, 1)) & (p > 0.3))[:, 0]
            gt = (t[0] == 1).float().unsqueeze(1)
            near = F.max_pool2d(gt, 3, 1, 1)[:, 0] > 0
            found = F.max_pool2d(peak.float().unsqueeze(1), 3, 1, 1)[:, 0] > 0
            tp += int((found & (gt[:, 0] == 1)).sum())
            fn += int((~found & (gt[:, 0] == 1)).sum())
            fp += int((peak & ~near).sum())
    n = len(X) // bs
    print(f'epoch {ep+1} heat {th/n:.3f} reg {tr/n:.3f} recall {tp/max(1,tp+fn):.3f} precision {tp/max(1,tp+fp):.3f} {time.time()-t0:.0f}s', flush=True)
    torch.save(net.state_dict(), 'det.pt')
print('KESZ', flush=True)
