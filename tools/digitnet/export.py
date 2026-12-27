"""A betanított net.pt exportálása az appnak (a BatchNorm a konvolúcióba olvasztva)."""
import os
import struct

import torch

from model import Net

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'assets', 'models', 'digit_net.bin')

net = Net()
net.load_state_dict(torch.load('net.pt'))
net.eval()

out = [struct.pack('<II', 0x54454e44, 1)]


def put(t):
    out.append(t.detach().numpy().astype('<f4').tobytes())


for block in (net.c1, net.c2, net.c3):
    conv, bn = block[0], block[1]
    k = bn.weight / torch.sqrt(bn.running_var + bn.eps)
    put(conv.weight * k[:, None, None, None])
    put(bn.bias - bn.running_mean * k)
for t in (net.f1.weight, net.f1.bias, net.f2.weight, net.f2.bias):
    put(t)
with open(OUT, 'wb') as f:
    f.write(b''.join(out))
print(len(b''.join(out)), 'bájt ->', OUT)
