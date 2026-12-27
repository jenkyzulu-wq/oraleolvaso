"""A számjegyfelismerő háló. A Dart oldali párja: lib/services/digit_net.dart."""
import torch.nn as nn
import torch.nn.functional as F


class Net(nn.Module):
    def __init__(self):
        super().__init__()
        def block(i, o):
            return nn.Sequential(nn.Conv2d(i, o, 3, padding=1, bias=False), nn.BatchNorm2d(o),
                                 nn.ReLU(), nn.MaxPool2d(2, ceil_mode=True))
        self.c1, self.c2, self.c3 = block(1, 16), block(16, 32), block(32, 64)
        self.f1 = nn.Linear(64 * 4 * 3, 96)
        self.f2 = nn.Linear(96, 10)
        self.drop = nn.Dropout(0.15)

    def forward(self, x):
        x = self.c3(self.c2(self.c1(x)))
        return self.f2(self.drop(F.relu(self.f1(x.flatten(1)))))


def prep(x):
    return x.unsqueeze(1).float() / 255 - 0.5
