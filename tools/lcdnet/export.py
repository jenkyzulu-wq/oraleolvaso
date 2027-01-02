"""A betanított hálók exportálása az appnak (a BatchNorm a konvolúcióba olvasztva).

python export.py det det.pt     -> assets/models/lcd_det.bin
python export.py cell net.pt    -> assets/models/lcd_net.bin
"""
import os
import struct
import sys

import torch

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.append(os.path.join(HERE, '..', 'digitnet'))
MODELS = os.path.join(HERE, '..', '..', 'assets', 'models')

kind, weights = sys.argv[1], sys.argv[2]
out = []


def put(t):
    out.append(t.detach().numpy().astype('<f4').tobytes())


def block(b):
    conv, bn = b[0], b[1]
    k = bn.weight / torch.sqrt(bn.running_var + bn.eps)
    put(conv.weight * k[:, None, None, None])
    put(bn.bias - bn.running_mean * k)


if kind == 'det':
    from det_model import Det
    net = Det()
    net.load_state_dict(torch.load(weights))
    net.eval()
    out.append(struct.pack('<II', 0x4444434c, 1))
    for b in net.blocks:
        block(b)
    put(net.out.weight)
    put(net.out.bias)
    name = 'lcd_det.bin'
else:
    from model import Net
    net = Net()
    net.load_state_dict(torch.load(weights))
    net.eval()
    out.append(struct.pack('<II', 0x54454e44, 1))
    for b in (net.c1, net.c2, net.c3):
        block(b)
    for t in (net.f1.weight, net.f1.bias, net.f2.weight, net.f2.bias):
        put(t)
    name = 'lcd_net.bin'
data = b''.join(out)
with open(os.path.join(MODELS, name), 'wb') as f:
    f.write(data)
print(len(data), 'bájt ->', name)
