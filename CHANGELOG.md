# Valtozasok

## v0.7.9 (2026-12-20)

- LCD (hétszegmenses) kijelző: új, saját szegmens-olvasó. Nem szövegfelismerés: a kivágott számsort kétszínűre küszöböli (sötét-világos és fordított polaritást is próbál), számjegyekre vágja (a tizedespontot és a kis jeleket, így a fogyasztásjelzőt is kihagyja), és minden számjegynél a hét szegmens meglétéből dekódol.
- LCD ésszerűségi szabályok: az olvasat nem lehet csupa 0, nem lehet „sok 8-as” (a kijelző próbaképe), nem lehet kisebb az előző értéknél és nem nagyobb a megengedett növekedésnél. Ha nem teljes az olvasat, a tartomány segít az utolsó számjegyeknél.
- LCD-nél az ML Kit csak tartalék: az ésszerűtlen olvasatát (0, 8888…, kisebb az előzőnél) elveti. A napló új részei: „szegmens-olvasó”, „ésszerűségi ellenőrzés”.

## v0.7.8 (2026-12-18)

- Gyorsabb leolvasás: a tartomány (utolsó elfogadott érték .. legnagyobb ésszerű érték) alapján csak az utolsó néhány számjegy változhat, ezért a tanult sablonok csak ezeket a cellákat illesztik, több szálon; ha mind biztos és az érték a tartományban van, az ML Kit el sem indul.
- Tartományra szűkített dekódolás az ML Kit olvasatán is: a magas helyiértékek tévesztése és az elveszett vezető nulla nem számít, az olvasat végéből és az óra fix előtagjából áll össze az érték.
- Az ML Kit képváltozatai egyszerre indulnak (párhuzamos felismerés), a cellaillesztés cellánként több izolátumra oszlik. A próbanaplóban gyors olvasás bejegyzés mutatja az érintett cellákat és az időt.
- A virtuális számlap azonnal megjelenik a kamera képernyőn, még az első olvasás előtt is, és a feltételezett kezdőszámjegyeket mutatja: ha van ésszerű tartomány, a fix előtagot (a bizonytalan számjegyek helyén –), különben az utolsó elfogadott érték halvány tippjét. Az Elfogadom gomb csak élő olvasáskor látszik.
- Responzívabb élő olvasás: a képkockák feldolgozása átfed a következő felvétellel (legfeljebb 2 képkocka van folyamatban), nem kell megvárni az olvasást a következő kép elkészítéséhez.
- A tanult sablonok olvasata tartomány nélkül is azonnal kész, ha minden számjegy biztos: az ML Kit megvárása nem kötelező. Az ML Kit háttérben fut kontrollként, és a számlap alatt jelzi, hogy egyezik-e vagy más értéket lát; az Elfogadom gomb az első olvasat után azonnal használható.
- A tanult sablonok biztos olvasata többet ér a szavazásnál: eggyel kevesebb egyező olvasat is elég a kész beolvasáshoz.
- Az automatikusan azonosított órát a program nem azonosítja újra minden képkockán (csak minden 6.-on), ez jelentősen gyorsítja a rögzítetlen órás beolvasást.

## v0.7.7 (2026-12-15)

- Új alapértelmezett téma a nyitóképernyő színvilágával és formavilágával: „Mérőóra” színvilág (meleg krém felületek, barack- és rózsaszínek, a számlap piros dobjainak pirosa, espresszóbarna szöveg, a vízóra kékje harmadlagos színként), világos és sötét változattal.
- Új „Agyag (mérőóra)” kezelőelem-stílus: puha, nagy sugarú kártyák és gombok, finom fényes felső él, meleg, lágy árnyék.
- A téma egyszeri átállással lett az alap a meglévő telepítésen is; a Beállítások > Megjelenés alatt bármikor visszaváltható a korábbi színvilágra és stílusra.
- A publish.ps1 bekéri az új verziót (Enter = patch emelés), a verziószámot a publish_state mappában tárolja (nem vész el a forráscsere miatt), és a kiadásba csak az előző kiadás óta új RELEASE_NOTES.md sorok kerülnek.

## v0.7.6 (2026-12-14)

- Élő beolvasás: a kamera képén gördülő számlap (fekete egész, piros tizedes dobok) mutatja, mit olvasott a program; a változó, bizonytalan dobot sárga keret jelzi, ha a képkockák nem egyeznek.
- Új Elfogadom gomb az élő számlap mellett: ha a látott érték jó, egy gombnyomással kész a beolvasás, nem kell megvárni a további egyező olvasatokat.
- Gyors fénykép (automata felismerés nélkül) is alapos olvasást kap egyetlen képből: előbb a beállított hangolás és a tanult sablonok, ha ez nem ad teljes számjegyszámú olvasatot, akkor az alap többváltozatos mód és a szétvágás nélküli sor is, a végén a leggyakoribb érték.

## v0.7.5 (2026-12-13)

- Új, tanult számjegy-felismerés (sablonillesztés) a Tesseract helyett: a számsort számjegyenként cellákra vágja, és az órához tárolt számjegy-mintákhoz hasonlítja; az ML Kit marad kontrollnak, ahol a tanult motor nem biztos.
- A minták az elfogadott leolvasásokból tanulódnak magától; az átforduló számjegyek állapotai is külön mintaként betaníthatók.
- Új képernyő: Beállítások > Tanult számjegyek (mintatár, tanítás a korábbi leolvasásokból, cellák megnézése és javítása, minták törlése); kapcsoló a használathoz.
- A tanult minták az adatbázisban vannak (séma 10), és a mentés/visszaállítás is viszi őket.
- A Tesseract (plugin, nyelvi adatok, diagnosztika, motorválasztó) kikerült az appból; a próbanapló a tanult illesztés cellánkénti hasonlóságát is tartalmazza.

## v0.7.3 (2026-12-13)

- Tizedespont/határ keresése újraírva: több vízszintes sávban keresi, hol megy át a számlap feketéből pirosba, és a sávok eredményét súlyozott mediánnal vonja össze.
- Az automatikus keresés új menete: először csak a szürkeárnyalat, majd minden szűrő egyesével (középérték keresése, ami javít, az bent marad és befagy), ha egyedül nem megy, kettesével, majd hármasával; véletlen próbák csak a végén, a befagyasztott szűrők csak kis lépéssel mozognak. Az Optimalizálás is csak kis lépésekkel finomít.
- A fekete/piros szétvágás ellenőrzése számjegyszámmal: az egész rész a várt számjegyszámú (pl. 5), a tizedes rész pontosan annyi (pl. 3) kell legyen; ha nem, a következő határjelöltet próbálja, végül a teljes sort is olvassa. Minden beolvasásnál és az automata keresésnél is.
- A határkeresés három független módszerrel (lépcső több sávban, küszöb, többségi illesztés) dolgozik az eredeti képen, a jelöltek mediánját veszi.
- Az olvasat nem lehet kisebb az óra utolsó elfogadott értékénél (élő olvasás, fotó, óra-hozzárendelés).
- Az automata keresés főbb lépései (szétvágás px-ben, számjegyszám, befagyasztott szűrők) kiírva az ablakban és a naplóban (milestones).
- Tesseract diagnosztika gomb: kiírja a csomagolt fájlokat, a konfigurációt és a próbafelismerés pontos hibáját.

## v0.7.2 (2026-12-13)

- Az automatikus beállításkeresés addig keres tovább (véletlenszerű, többparaméteres változtatásokkal), amíg legalább 10 különböző 100%-os beállítást nem talál, vagy le nem állítod; a felugró ablak mutatja a számlálót.
- A feldolgozott kép mindig a képernyő tetejére rögzítve látszik a kézi hangolásnál, az automata ablakban pedig az éppen próbált kép.
- Megosztás: sablon, mintakép, feldolgozott képek, a kipróbálás naplója és az automatikus keresés naplója is megy e-mailben; az automata ablakból is elérhető.
- A naplók tartalmazzák az appba csomagolt tessdata fájlok listáját (diagnosztika).

