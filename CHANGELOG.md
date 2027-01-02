# Valtozasok

## v0.7.14 (2027-01-02)

- Új: az LCD (hétszegmenses) kijelzőket saját, betanított neurális hálók olvassák internet nélkül: megkeresik a számjegyeket a fotón (a kijelző kerete, a csillanás és a feliratok nem zavarják), majd felolvassák őket, és a jóváhagyott leolvasásokból tovább tanulnak.

## v0.7.13 (2026-12-29)

- Javítás: a mentés visszaállításánál és a sablon importálásánál a fájlválasztó bezárása (Mégse) már nem okoz hibát.
- Karbantartás: a fordítási figyelmeztetések javítva (elavult hívások, fölös importok), frissebb kamera plugin (camera 0.12) a jövőbeli Flutter verziókhoz.
- Változás: tömörebb kezdőlap: a számsor kitölti a kártya szélességét, alatta csak az elmúlt hét napi átlaga és az utolsó változás látszik (a fordulónap és a havi fogyasztás az óra adatlapján maradt).
- Új: a kártyák, gombok és mezők formája a témától függetlenül választható előnézeti listából (Beállítások > Megjelenés > Forma): Modern, Egyszerű, Domború 3D, Süllyesztett, Csillogó, Agyag, Puha, Üveg, Neon, Minimál, Retró, Neobrutalista, Műszer csavarokkal, Steampunk, Terminál, Tervrajz. A színtémák nem változtak.
- Új: Home Assistant kapcsolat (Beállítások > Home Assistant: cím és hosszú élettartamú token). Az óránál elég a segéd változó nevét megadni, az app létrehozza (input_number) és minden új jóváhagyott állást elküld; kapcsolat nélkül később pótolja.

## v0.7.12 (2026-12-28)

- Új témák: Neon éjszaka, Aurora üveg, Minimál, Neobrutalista, Erdő, Óceán (a Mérőóra és a Steampunk megmaradt), mind világos és sötét változattal.
- Változás: a téma egyetlen legördülő listából választható; a külön színkörök, kezelőelem-stílus gombok és az előnézeti kártya megszűntek. A korábbi választás a legközelebbi témára áll át.
- Új: a kezdőlapon minden óra alatt látszik, mennyivel nőtt az utolsó mérés az előző naphoz képest (pl. +5 kWh), és a napi átlagfogyasztás.
- Új: süllyesztett zöld LED az órakártyák jobb alsó sarkában; másodpercenként felvillan, ha az utolsó mérésnél volt fogyasztás, egyébként sötét marad.
- Új: az LCD kijelző számjegyei is pörögnek megjelenéskor és változáskor.

## v0.7.11 (2026-12-27)

- Új: beépített neurális háló a gördülő számdobok olvasásához (kb. 0,4 MB, teljesen offline, a tanult sablonok és az ML Kit előtt fut). A félig átfordult dobokat is tanulta. Kikapcsolható: Beállítások > Beolvasás > Neurális háló.
- A háló az ésszerű tartományon belül dekódol (utolsó elfogadott érték .. legnagyobb megengedett), így a magas helyiértékekre nem kerülhet lehetetlen számjegy; bizonytalan olvasatnál a korábbi módszerek (sablonok, ML Kit) lépnek be.
- A háló az óra jóváhagyott mintáiból a telefonon továbbtanul (5 mintától). Tanulás előtt ellenőrzi, hogy a kivágott számjegyek illenek-e a jóváhagyott értékhez, hogy elcsúszott kivágásból ne tanuljon.
- Javítás: a tanult sablonok cellakivágása világos hátterű fotón rossz helyre vágott (a számjegyek aprók és elcsúszottak voltak). Az app most egyenként megkeresi a számjegyeket, és a piros tizedes-keretet is kezeli.
- A korábban tárolt (rosszul kivágott) számjegyminták automatikusan törlődnek; a Tanult számjegyek képernyőn a „Tanítás a korábbi leolvasásokból” gombbal újra betaníthatók.

## v0.7.10 (2026-12-27)

- Gördülő számjegyes óránál (pl. gáz) az első számjegyekbe többé nem kerülhet értelmetlen érték: minden olvasási út végén új védelem ellenőrzi, hogy az eredmény a tartományban van-e (nem kisebb az előzőnél, nem nagyobb a megengedettnél); ha nem, a számjegyek végét pótolja a tartományból, különben nincs olvasat.
- Ha még kevés az előzmény a napi átlaghoz (0–1 elfogadott leolvasás, vagy fél napnál rövidebb időtáv), durva felső korlát él: az utolsó érték + 10^(egész számjegyek − 2) (5 egész számjegynél +1000). A beállított fix növekedés vagy az átlag ezt felülírja.
- Fénykép készítése (nem az élő elfogadás) után a program minden módszerrel a lehető legpontosabb értéket keresi: beállított, alap többváltozatos, szétvágás nélküli és csak ML Kit kontroll-olvasás is lefut, majd a tartományba eső, teljes hosszúságú olvasatokból számjegyenkénti szavazással adja a végső értéket (korábban az első teljes olvasatnál megállt).
- Folyamatjelző ablak: mutatja az éppen futó módszert, hány kész, és az eddigi legjobb értéket. A „Leállítás, kézi megadás” gomb azonnal leállítja az olvasást és érték nélkül nyitja meg az ellenőrző képernyőt, ahol kézzel adható meg az érték (ilyenkor az AI sem tölti ki automatikusan). Ha a program hozta az értéket, az ellenőrző képernyőn pontosítható.
- Látványos effektek: a számlálódobok megjelenéskor beforognak, változáskor mechanikusan gördülnek, henger hatású árnyékolással.
- Élő háttér a kezdőlapon (úszó meleg fényfoltok és számjegyek), lépcsőzetesen beúszó, érintésre 3D-ben dőlő órakártyák, lüktető „Leolvasás” gomb.
- Sikeres mentéskor konfetti, lökéshullám és animált pipa.
- Animált nyitóképernyő (közelítő kép, beugró betűk), új lapváltási átmenet, forgó szkenner a feldolgozás alatt.
- Kirajzolódó diagramok, beúszó statisztikai csempék és összefoglaló sorok, rugós mutató a P1 műszereken, izzó pásztázó vonal a kamerán.
- Új kapcsoló: Beállítások > Megjelenés > Látványos effektek és animációk. A rendszer „animációk eltávolítása” beállítását is követi.
- Javítás: új telepítéskor is az Agyag (mérőóra) stílus az alapértelmezett.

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

