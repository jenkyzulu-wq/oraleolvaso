# Az LCD (hétszegmenses) olvasó hálóinak tanítása

Két háló tartozik az LCD olvasóhoz (`lib/services/lcd_reader.dart`), mindkettő szintetikusan
rajzolt képeken tanult. Az app futtatásához ez a mappa nem kell.

- `assets/models/lcd_det.bin`: számjegykereső (hol vannak és mekkorák a számjegyek a képen),
- `assets/models/lcd_net.bin`: számjegyfelismerő (ugyanaz a felépítés, mint a számdobos hálóé).

Szükséges: Python 3, `numpy`, `pillow`, `torch`, és egy mappa többféle `.ttf` betűtípussal
(a kijelző körüli feliratokhoz; `FONT_DIR`).

Keresőháló (egy munkamappában):

```
FONT_DIR=/utvonal/betutipusok python gen_scene.py 30000 1 det1.npz
FONT_DIR=/utvonal/betutipusok python gen_scene.py 30000 2 det2.npz
FONT_DIR=/utvonal/betutipusok python gen_scene.py 2000 99 vdet.npz
python det_train.py 12
python export.py det det.pt
```

Felismerő (egy másik munkamappában; a tanító a `tools/digitnet` mappáé):

```
python gen_cell.py 300000 1 train1.npz
python gen_cell.py 6000 99 val.npz
python ../digitnet/train.py 10
python export.py cell net.pt
```

A mappák közti futtatáshoz a `PYTHONPATH` mutasson erre a mappára és a `tools/digitnet`
mappára. A cella kivágása (a `gen_cell.py` és a `LcdReader` `_cell` metódusa) és a hálók
rétegei a Dart kóddal egyeznek, együtt módosítandók.
