"""Számjegykereső háló. A Dart oldali párja: lib/services/lcd_reader.dart.

Bemenet: szürke kép (bármekkora, 4-gyel osztható oldalak). Kimenet negyedakkora rácson:
0: számjegy-közép (logit), 1-2: a közép eltolása cellában, 3: ln(magasság/32), 4: ln(szélesség/20).
"""
import torch.nn as nn


class Det(nn.Module):
    def __init__(self):
        super().__init__()

        def block(i, o, d=1, pool=False):
            layers = [nn.Conv2d(i, o, 3, padding=d, dilation=d, bias=False), nn.BatchNorm2d(o), nn.ReLU()]
            if pool:
                layers.append(nn.MaxPool2d(2))
            return nn.Sequential(*layers)

        self.blocks = nn.ModuleList([
            block(1, 8, pool=True), block(8, 16, pool=True), block(16, 32), block(32, 32, 2),
            block(32, 32, 4), block(32, 32)])
        self.out = nn.Conv2d(32, 5, 1)
        nn.init.constant_(self.out.bias, 0.0)
        with __import__('torch').no_grad():
            self.out.bias[0] = -4.0

    def forward(self, x):
        for b in self.blocks:
            x = b(x)
        return self.out(x)
