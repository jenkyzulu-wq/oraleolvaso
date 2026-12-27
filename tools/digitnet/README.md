# A számjegyfelismerő háló újratanítása

Az apphoz mellékelt `assets/models/digit_net.bin` szintetikus számdob-cellákon tanult.
Az app futtatásához ez a mappa nem kell, csak akkor, ha újra akarod tanítani a hálót.

Szükséges: Python 3, `numpy`, `pillow`, `torch`, és egy mappa többféle (főleg keskeny)
betűtípussal (`.ttf`/`.otf`).

```
FONT_DIR=/utvonal/betutipusok python gen.py 300000 1 train1.npz
FONT_DIR=/utvonal/betutipusok python gen.py 300000 2 train2.npz
FONT_DIR=/utvonal/betutipusok python gen.py 20000 9 val.npz
python train.py 14
python export.py
```

(PowerShellben a betűtípus-mappa: `$env:FONT_DIR="C:\Windows\Fonts"`.)

A bemenet mérete (20 × 30) és a rétegek a `lib/services/digit_net.dart` fájllal egyeznek;
ha a `model.py` változik, azt is módosítani kell. A kivágás módja a
`lib/services/digit_locator.dart` cellájához igazodik (0,9 × 1,35 számjegymagasság).
