# Valtozasok

## v0.7.2 (2026-12-13)

- Az automatikus beállításkeresés addig keres tovább (véletlenszerű, többparaméteres változtatásokkal), amíg legalább 10 különböző 100%-os beállítást nem talál, vagy le nem állítod; a felugró ablak mutatja a számlálót.
- A feldolgozott kép mindig a képernyő tetejére rögzítve látszik a kézi hangolásnál, az automata ablakban pedig az éppen próbált kép.
- Megosztás: sablon, mintakép, feldolgozott képek, a kipróbálás naplója és az automatikus keresés naplója is megy e-mailben; az automata ablakból is elérhető.
- A naplók tartalmazzák az appba csomagolt tessdata fájlok listáját (diagnosztika).

## v0.6.2 (2026-12-12)

- Az automatikus beállításkeresés addig keres tovább (véletlenszerű, többparaméteres változtatásokkal), amíg legalább 10 különböző 100%-os beállítást nem talál, vagy le nem állítod; a felugró ablak mutatja a számlálót.
- A feldolgozott kép mindig a képernyő tetejére rögzítve látszik a kézi hangolásnál, az automata ablakban pedig az éppen próbált kép.
- Megosztás: sablon, mintakép, feldolgozott képek, a kipróbálás naplója és az automatikus keresés naplója is megy e-mailben; az automata ablakból is elérhető.
- A naplók tartalmazzák az appba csomagolt tessdata fájlok listáját (diagnosztika).

## v0.7.0 (2026-12-12)

- Automatikus hangolás újraírva: élő naplóablak (melyik motorral mit próbál, mit olvasott, hány %), a legjobb eddigi pontosság kijelzése, leállítás után / bezáráskor a legjobb beállítás betöltődik
- Minden próba mindkét offline motorral (ML Kit, Tesseract) fut; kezdéskor az összes lépés bent van, paraméterenként vonalkeresés (a legjobb tartomány közepe, utána befagyasztva), 100% alatt kisebb lépésekkel finomítás, 100%-nál a paraméterek 100%-os tartományának közepére állás
- Optimalizálás gomb: a legkisebb hatású lépésektől kezdve kivesz minden lépést, amely nélkül nem romlik az eredmény; a napló tartalmazza az egyes paraméterek hatását

## v0.6.1 (2026-12-12)

- Kép- és OCR-hangolás újratervezve: lépésenként összeállítható képfeldolgozási lánc (szürke/piros/zöld/kék csatorna, kontrasztnyújtás, kontraszt, fényerő, gamma, inverz, küszöb, Otsu, simítás, átméretezés, keret) átrendezhető lépésekkel; az előnézet a csúszkákkal együtt azonnal frissül
- Fekete egész és piros tizedes számjegyek szétválasztása (kikapcsolva / automatikus / kézi), külön lánccal és külön felismeréssel; az automatikus határkeresés a piros zóna kezdetét keresi; a kamera képén függőleges jelzés mutatja (kézi módban húzható)
- Felismerési sablonok: beépített kiinduló sablonok, saját sablon mentése / betöltése / törlése / importálása
- Tesseract paraméterek (PSM, engedélyezett karakterek, 300 dpi), a hibák már nem tűnnek el: a napló mutatja
- Automatikus hangolás újraírva: több kiinduló lánc, majd kis lépéses finomítás számjegyenkénti pontozással (az egész és a tizedes rész külön hangolva), részletes JSON napló minden próbával
- Megosztás: a beállítás (sablon JSON), a mintakép és a napló egy lépésben elküldhető e-mailben vagy menthető

## v0.6.0 (2026-12-12)

- Névjegy ikon a kezdőlapon, új verzió esetén jelzéssel (indításkor csendes frissítés-keresés)
- Új diagramok minden órához: fix havi oszlopdiagram (hónaponként a fogyasztás, utolsó 12 hónap) és egy választható hónap teljes lefutása elsimított görbével (napi vagy halmozott nézet)
- Képjavítás: Inverz kapcsoló a hangoló képernyőn (fekete alapon fehér számjegyekhez)
- Tesseract felismerő motor (ML Kit mellett, vagy együtt szavaztatva): a Kép- és OCR-hangolás képernyőn választható, a nyelvi adatot (általános, hétszegmenses, LCD digitális) az app egyszer letölti a telefonra, utána offline működik
- Kamera: expozíció-korrekció (EV) beállítás a rövidebb záridőhöz / kevesebb elmosódáshoz

## v0.5.0 (2026-12-11)

- Új: a villanyóra P1 kártyára koppintva részletező ablak nyílik: fázisonként teljesítmény (W), áramerősség (A) és feszültsé- Új élő leolvasás-logika: nincs "1/3" számláló; a beolvasás addig tart, amíg elég azonos olvasat nincs. Az utolsó számjegy ingadozását tűri (az előző olvasat +0,001 is egyezés; ha az utolsó számjegy kivételével elég olvasat azonos, azt fogadja el, az utolsó számjegy a leggyakoribb). Beállításban kikapcsolható.
- Az élő olvasásban egyeztetett érték kerül a leolvasás képernyőre (nem olvassa újra a képet)
- Kép- és OCR-hangolás képernyő (Beállítások > Felismerés): mintakép, kézi fényerő/kontraszt/gamma/küszöb/színcsatorna, előnézet, és automatikus keresés a beírt helyes értékre; a hangolt beállítást az élő olvasás használja, egyetlen képváltozattal gyorsabb is lehet
- Beállítások csoportokba rendezve (Megjelenés, Kamera, Automatikus beolvasás, Felismerés, Visszajelzés, P1, AI, Adatok)
- Névjegy ikon a kezdőlapon, új verzió esetén jelzéssel (indításkor csendes frissítés-keresés)

## v0.4.0 (2026-12-11)

- Új: a kamera felbontása állítható (alapból 4K a korábbi 1080p helyett), a felismerés a kivágott számsort az eredeti felbontásban kapja. Az adatbázisba lekicsinyített kép kerül (állítható méret, alapból 1200 képpont).
- Kezelőelemek kinézete: a színvilág mellett választható a kontrollok stílusa is (Modern, Egyszerű, Domború 3D, Süllyesztett, Csillogó, Retro, Steampunk) élő előnézettel a Beállítások > Megjelenés alatt
- Steampunk kezelőelem-stílus: sárgaréz-réz színek, szegecses kártyák, fémes gombok, talpas betűtípus (a színvilág választást felülírja)

## v0.3.0 (2026-12-10)

- Új: mentés és visszaállítás (Beállítások > Mentés és visszaállítás): egyetlen JSON fájl az órákkal, mérésekkel, tanult javításokkal és (választhatóan) a képekkel; ellenőrző összeggel, egyből megosztható e-mailben vagy felhőbe. Visszaállítás előtt megmutatja a tartalmát és megerősítést kér; a csere mindent vagy semmit alapon történik. A beállítások és az AI kulcsa nem kerülnek a mentésbe.
- Új: az óra adatlapján egy gombbal ("P1 állás mentése most") elmenthető a P1 mérő aktuális állása részeredményként; a mérések táblázatában és a statisztikában külön ponttá válik.
- Változás: a P1 beállítás, az automatikus leolvasás és a "P1 állás mentése most" gomb csak villany- és gázóránál érhető el; vízóránál nem jelenik meg.
- Új: élesség-ellenőrzés az élő beolvasásnál: az életlen mintát eldobja és újra élességet állít (a határ a Beállításokban állítható). Zseblámpa-vezérlés a kamerán: ki / automatikus (sötétben bekapcsol, vakító fénynél kikapcsol) / be, a választás megmarad.
- Új: havi és éves összehasonlítás a tavalyi azonos időszakkal (ez a hónap eddig, előző hónap, idei év eddig, elmúlt 12 hónap). Gázóránál a hely megadása után a fogyasztás az időjáráshoz is igazítva látszik: fűtési napfok (20/12) és napfokra vetített változás (Open-Meteo időjárási adatok, helyben tárolva).

