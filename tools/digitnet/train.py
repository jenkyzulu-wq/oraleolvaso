"""Tanítás: python train.py <körök> [folytatandó_súlyok.pt]

Bemenet: train*.npz és val.npz a gen.py-ból (az aktuális mappában). Kimenet: net.pt.
"""
import glob
import sys
import time

import numpy as np
import torch
import torch.nn.functional as F

from model import Net, prep

torch.manual_seed(1)

parts = [np.load(f) for f in sorted(glob.glob('train*.npz'))]
X = torch.from_numpy(np.concatenate([p['x'] for p in parts]))
Y = torch.from_numpy(np.concatenate([p['y'] for p in parts]))
val = np.load('val.npz')
VX, VY = torch.from_numpy(val['x']), torch.from_numpy(val['y']).argmax(1)


def augment(x):
    n = x.shape[0]
    th = torch.zeros(n, 2, 3)
    s = 1 + (torch.rand(n) - 0.5) * 0.16
    r = (torch.rand(n) - 0.5) * 0.08
    th[:, 0, 0] = s
    th[:, 1, 1] = s * (1 + (torch.rand(n) - 0.5) * 0.1)
    th[:, 0, 1] = r
    th[:, 1, 0] = -r
    th[:, 0, 2] = (torch.rand(n) - 0.5) * 0.14
    th[:, 1, 2] = (torch.rand(n) - 0.5) * 0.08
    g = F.affine_grid(th, x.shape, align_corners=False)
    return F.grid_sample(x, g, padding_mode='border', align_corners=False)


net = Net()
if len(sys.argv) > 2:
    net.load_state_dict(torch.load(sys.argv[2]))  # folytatás mentett súlyokból
epochs, bs = int(sys.argv[1]), 256
opt = torch.optim.AdamW(net.parameters(), lr=1e-3, weight_decay=0.02)
sch = torch.optim.lr_scheduler.OneCycleLR(opt, 1.5e-3 if len(sys.argv) > 2 else 6e-3, total_steps=epochs * (len(X) // bs), pct_start=0.15)
for ep in range(epochs):
    t = time.time()
    net.train()
    perm = torch.randperm(len(X))
    tot = 0.0
    for i in range(len(X) // bs):
        idx = perm[i * bs:(i + 1) * bs]
        out = net(augment(prep(X[idx])))
        loss = -(Y[idx] * F.log_softmax(out, 1)).sum(1).mean()
        opt.zero_grad()
        loss.backward()
        opt.step()
        sch.step()
        tot += loss.item()
    net.eval()
    with torch.no_grad():
        acc = (torch.cat([net(prep(b)) for b in VX.split(1000)]).argmax(1) == VY).float().mean().item()
    print(f'epoch {ep+1} loss {tot/(len(X)//bs):.4f} val {acc:.4f} {time.time()-t:.0f}s', flush=True)
    torch.save(net.state_dict(), 'net.pt')
print('KESZ', flush=True)
