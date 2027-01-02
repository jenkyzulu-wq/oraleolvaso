# Óraleolvasó (Flutter)

Gáz- és vízóra leolvasó: fénykép → óra azonosítása (vonalkód / képi hasonlóság) →
gyors telefonos felismerés (offline) → AI felismerés egy szabadon beállítható végponton →
jóváhagyás → helyi SQLite adatbázis, grafikonok, statisztika.

## Gyors indítás Windowson

Dupla kattintás a `setup_and_build.bat` fájlra: telepíti a Git-et, a JDK 17-et, a Flutter SDK-t (`C:\Claude\tools`) és az Android SDK-t, legenerálja az `android/` mappát, beállítja a manifestet, majd lefordítja az `oraleolvaso.apk` fájlt (a `build.bat` módonként `oraleolvaso-<mód>.apk` néven adja). A telefonon az alkalmazás neve **Óraleolvasó**. Újrafuttatható; a napló a `setup_build.log` fájlba kerül.

Utána a gyors fordításhoz: `build.bat` (release APK), `build.bat debug`, `build.bat release clean`, `build.bat release install` (USB-s telefonra telepít), `build.bat analyze` (csak elemzés). A napló a `build.log` fájlba kerül. A `build.ps1` fordítás előtt törli a régi, már nem használt forrásfájlokat. A `package:flutter/material.dart` elavulási jelzése (Flutter 3.50) egyelőre fájlonként el van némítva; a `material_ui` csomagra átállás későbbi feladat.

## Kézi indítás

A projekt `lib/` és `pubspec.yaml` része kész, az Android mappát a Flutter generálja:

```bash
flutter create --org hu.example --project-name meter_reader meter_reader_tmp
cp -r meter_reader_tmp/android meter_reader_tmp/ios  ./     # az android/ (és ha kell ios/) mappa
rm -rf meter_reader_tmp
flutter pub get
```

(Vagy: `flutter create .` ebben a mappában – a meglévő `lib/` és `pubspec.yaml` felülíródhat,
ilyenkor a zip-ből állítsd vissza.)

### Android beállítások

`android/app/build.gradle(.kts)`: `minSdk = 24`

`android/app/src/main/AndroidManifest.xml`:

```xml
<uses-permission android:name="android.permission.INTERNET"/>
<application
    android:usesCleartextTraffic="true"   <!-- http://192.168.x.x Ollama szerverhez -->
    ... >
```

(A `usesCleartextTraffic` csak helyi, titkosítatlan http végponthoz kell; külső szolgáltatóhoz https-t használj.)

Ha a pub verziók ütköznek, futtasd: `flutter pub upgrade --major-versions`.

## Működés

1. **Fotó** (`image_picker`, max 1600 px) → a kép az app saját mappájába kerül.
2. **Azonosítás** (`services/meter_matcher.dart`):
   - vonalkód (ML Kit, offline) → egyezés az órához mentett vonalkóddal,
   - ha nincs, 256 bites dHash képi ujjlenyomat összehasonlítása az órához mentett
     referenciákkal. Minden jóváhagyott mérés fotója új referencia lesz (óránként max 12), így
     az azonosítás használat közben javul. Bizonytalan esetben az óra kézzel választható.
3. **Helyi felismerés** (`services/local_ocr.dart`): ML Kit szövegfelismerés, offline.
   Gördülő számjegyeknél pontatlan lehet, ez csak előzetes javaslat.
4. **AI felismerés** (`services/ai_service.dart`): OpenAI-kompatibilis
   `POST {baseUrl}/chat/completions`, képpel (base64). Működik Ollamával
   (`http://szerver:11434/v1`), LM Studióval, vLLM-mel, OpenAI-jal, Gemini OpenAI-kompat.
   végpontjával, OpenRouterrel. Több végpont menthető, egy az aktív.
   Offline állapotban a kép `pending` marad, és percenként, illetve az app előtérbe kerülésekor
   újrapróbálja. Hálózati hibánál nem ismétli értelmetlenül (legfeljebb 5 próba / kép).
5. **Jóváhagyás**: a felhasználó látja a helyi és az AI értéket, javíthat, ellenőrzi
   (kisebb az előzőnél → figyelmeztetés), majd menti. A grafikon és a statisztika csak jóváhagyott
   értékekből számol.

## Kamera, számsor-keret és gyári szám

- **Saját kameranézet** fektetett téglalap kerettel (főképernyő → „Leolvasás”). A keretet húzással mozgathatod,
  a csúszkával átméretezheted; az utolsó helyzetét megjegyzi. A fotó után a keret tartalmát vágja ki az app:
  a mérőállást **csak a kivágott részből** olvassa (telefonos OCR és AI is), így sokkal kevesebb a téves számjegy.
  A teljes kép is megmarad, a kivágás mellett látszik a leolvasás képernyőn. Galériából választott képnél nincs kivágás.
- **Gyári szám**: a teljes kép OCR szövegéből az app javaslatot tesz a gyári számra (leolvasás képernyő és az
  óra adatlapja: dokumentum-szkenner ikon). Ha az órának meg van adva a gyári száma, a leolvasáskor ez alapján is
  azonosítja (1-2 felismerési hibát elnéz). Az azonosítás sorrendje: vonalkód → gyári szám → képi hasonlóság.
- **Megjelenés**: Beállítások → Megjelenés: rendszer/világos/sötét mód, téma (legördülő lista), valódi fekete (AMOLED) sötét mód, effektek. A **Forma** sorban a kártyák, gombok és mezők formája a színektől függetlenül, előnézeti listából választható (16 forma vagy „a téma szerint”).
- **Egyedi vezérlők**: mechanikus számláló stílusú kijelző (fekete egész, piros tizedes számjegyek) és ugyanilyen
  szerkeszthető „dobok”: a számjegyek fel-le húzással vagy a nyilakkal léptethetők.

## Órák nyilvántartása

Főképernyő → óra ikon (tachométer): minden órához adatlap (név, típus, mértékegység, gyári szám,
elhelyezés, szolgáltató, számjegyek száma, vonalkód, üzembe helyezés, hitelesítés lejárata, megjegyzés)
és tetszőleges számú **referencia fotó** (fényképezés vagy galéria). A referencia fotók alapján ismeri fel
az app a vonalkód nélküli órákat; a jóváhagyott mérések fotói automatikusan további referenciát adnak.
A kártyák jelzik, ha egy órának nincs vonalkódja és referencia képe, vagy közeleg / lejárt a hitelesítése.
Az „Azonosítás kipróbálása” gomb (nagyító ikon) egy teszt fotóról megmutatja, melyik órát ismerné fel és
milyen hasonlósággal, mentés nélkül. Az adatbázis a frissítéskor magától átáll (v1 -> v4), a meglévő adatok megmaradnak.

## Automatikus (élő) beolvasás

- A kamera nézet bekapcsolva folyamatosan mintát vesz a keretből (kb. másodpercenként egyet), mindegyiken lefuttatja az offline felismerést, és számolja az egyező olvasatokat. Ha elég sok egyezik (alapból 3 az utolsó 5 mintából), a beolvasás automatikusan kész, nem kell fotógombot nyomni. Az utolsó egyező képkocka lesz a mentett fotó.
- A keret alatt látszik az aktuális olvasat és az állás (pl. `12345,678 m³ (2/3)`). A keret mozgatása vagy méretezése nullázza a számlálót.
- A felső ikonnal rögzíthető, melyik órát olvassa; automatikus módban a vonalkód, a gyári szám vagy a kép alapján azonosít (egyetlen felvett óránál azt használja).
- Sikeres automatikus beolvasáskor rezgés és/vagy két hangos pityegés jelez; mindkettő külön kapcsolható a Beállítások → Beolvasás alatt, egy Kipróbálás gombbal. A hang futásidőben generált, nincs hozzá hangfájl; a rezgéshez nem kell külön engedély.
- Az alsó jobb gombbal ki-be kapcsolható az automatikus mód, a fotógomb és a galéria mindig elérhető. Beállítások → Beolvasás: kapcsoló és az egyező olvasatok száma (2-6).

## P1 mérő (helyi hálózat)

- Az óra szerkesztésénél a **P1 mérő (helyi hálózat)** résznél megadható egy hálózati P1 mérő IP címe. Alapértelmezés a **HomeWizard P1** helyi API v1 (`http://IP/api/v1/data`, jelszó nélküli JSON). Mezők: összes fogyasztás `total_power_import_kwh` (1.8.0), tarifák `..._t1_kwh` / `..._t2_kwh`, betáplálás `total_power_export_kwh`, gáz `total_gas_m3`. A **Kapcsolat kipróbálása** gomb kiírja a mérő számmezőit. Más, JSON-t adó eszközhöz a végpont és a mező átírható (pontozott útvonal is lehet).
- **Kézi leolvasás:** a kezdőlapi óra kártyán és az óra részletes nézetén a P1 ikon megnyitja a leolvasást. A kijelző valódi LCD-s villanyórát utánoz: ház, csavarok, hétszegmenses számjegyek, regiszterkód (1.8.0, 1.8.1, 1.8.2, 2.8.0, 16.7.0), tarifajelzés, mértékegység és oldaljelzők. A regiszterek négy másodpercenként léptetnek, koppintásra megállnak, balra-jobbra húzással vagy a nyilakkal léptethetők. A **Mentés mérésként** a beállított mezőt menti jóváhagyott mérésként (fotó nélkül), utána megjelenik az összefoglaló.
- **Naponta egyszer automatikusan:** bekapcsolva az app megnyitásakor (és nyitott appnál percenként ellenőrizve) a nap első sikeres lekérdezése új mérést ment. Háttérszolgáltatás nincs, ezért csak akkor fut, ha az app el van indítva. Sikertelenség esetén fél óra múlva próbálja újra. Csak az otthoni Wi-Fi-n érhető el a mérő.
- **Pillanatnyi fogyasztás:** ha az órához P1 cím van megadva, az óra részletes nézetén megjelenik egy kártya az összes és a három fázis (L1, L2, L3) aktuális teljesítményével (W / kW, sávval), a feszültséggel és árammal, ha a mérő adja. Amíg a képernyő nyitva van, ötmásodpercenként frissül. A betáplálás negatív értékként, külön színnel látszik.
- A P1 mérések a mérések listáján külön ikont kapnak, érintésre LCD nézetben látszanak (törölhetők). A HomeWizard API v2 (HTTPS és token) nincs támogatva, a v1-nek ugyanúgy be kell lenni kapcsolva a mérőn.

## Névjegy: fordítás időpontja

A Beállítások alján (Névjegy) látszik az APK fordításának dátuma és ideje (a `build.bat` / `setup_and_build.bat` adja át `--dart-define=BUILD_TIME=...` értékként), a forráskód összeállításának ideje és a verzió. Ha az appot a scriptek nélkül fordítod, a fordítás ideje „ismeretlen”.

## Ikon és indítóképernyő

- A `branding/android_res/` mappában van a kész Android ikon (klasszikus, adaptív és egyszínű/témázott változat, krémszínű háttérrel) és az indító kép. A `setup_and_build.bat` és a `build.bat` minden futáskor bemásolja ezeket az `android/app/src/main/res` mappába, így az újragenerált `android/` mappánál sem vesznek el.
- **Indítás:** a rendszer először a krémszínű háttéren a logót mutatja (Android 12+ rendszer splash, régebbi Androidon `launch_background`), utána az app saját splash képernyője (`assets/branding/splash.jpg`, `lib/splash.dart`) jelenik meg kb. 1,6 másodpercre, majd áttűnik a kezdőlapra. Koppintásra átugorható.
- A mellékelt logó 336 képpontos, ezért a nagy felbontású (xxxhdpi) ikon és az Android 12-es splash ikon kicsit puhább lehet. Ha van nagyobb (legalább 1024 képpontos, átlátszó hátterű) változat, azt kell a `branding/android_res` ikonjaihoz újragenerálni.

## Összefoglaló ablak mentés után

Minden jóváhagyott mérés után felugrik egy összefoglaló: változás az előző méréshez képest (mennyiség, eltelt idő, napi átlag, Ft), a fogyasztás üteme az előző időközhöz képest (nőtt / csökkent / változatlan), az utolsó 24 óra az előző naphoz hasonlítva (ha az előző mérés régebbi, becsült érték, ezt kiírja), a beállított statisztikai időszak és az elszámolási időszak állása. Kikapcsolható: Beállítások → Beolvasás.

## Offline felismerés javítása (képjavítás)

- A kivágott számsorról az eredeti mellett négy képjavított változat is készül: kontrasztnyújtott szürkeárnyalat, a zöld csatorna (a piros számjegyek / piros háttér sötét lesz), ennek invertáltja (fehér számjegy piros háttéren) és a piros csatorna (fekete számjegy piros háttéren). Mindegyiket felismeri az ML Kit, és számjegyenként szavaztat az olvasatok között. Így a piros tizedes számjegyek is sokkal megbízhatóbbak.
- Kapcsoló: Beállítások → Beolvasás → Képjavítás az offline felismeréshez. Mintavételenként kb. 4-5-ször annyi felismerés fut, ezért lassabb, ha a telefon gyenge, kikapcsolható.
- **Mintavételi szünet:** ugyanott állítható a szünet két élő mintavétel között (0-3 mp).

## Statisztika időszaka és diagramok

- Az óra részletes nézetén a statisztikának és mindkét diagramnak **saját, kompakt időszak-állítója** van: beírható napszám, mellette − / + gomb (nyomva tartva egyre gyorsabban lép) és egy menü a gyakori értékekkel (1, 7, 14, 30, 90, 180, 365 nap) és az **Összes adat** lehetőséggel. Az érték 1 naptól az első mérés napjáig állítható, és megmarad.
- Az ablakra számolt kártyák: fogyasztás, napi átlag, költség (ha van egységár), változás az előző, azonos hosszú időszakhoz képest (mennyiség, százalék, Ft), az átalányhoz viszonyított különbség (az átalány az ablak hosszára arányosítva) és az éves becslés az ablak üteméből.
- A mérőállás-diagram a saját időszakára szűkül. A fogyasztás-diagram a sajátjára, és az ablak hosszához igazodik: legfeljebb 31 napnál napi, 120 napig heti, fölötte 30 napos szakaszok.
- Ha az ablakban kevesebb adat van, a meglévő adatot használja, és ezt kiírja. A mérések közötti értékeket lineárisan interpolálja.
- A diagramok tooltipje a téma kontrasztos színeit használja (sötét és világos témában is olvasható), és az óra tizedesszámával formázza az értéket.

## Óratípusok: gáz, víz, villany, LCD kijelző

- Az óra típusa **Gáz, Víz vagy Villany**, ettől függetlenül a számlap lehet **gördülő számjegyes** vagy **LCD (hétszegmenses)**. Így LCD-s villanyóra és digitális vízóra is felvehető. Új villanyóránál az alapérték LCD, 6 egész + 2 tizedes számjegy és kWh, ezeket az óra szerkesztésekor át lehet írni.
- LCD-nél megadható a **leolvasandó regiszter** (pl. `1.8.0`), ha az óra több értéket vált egymás után. A regiszter kódját, a mértékegységet és a tarifajelzést az offline felismerő kiszűri, nem keveri a mérőállásba.
- **Saját LCD-olvasó (két betanított háló, internet nélkül):** az első megkeresi a képen a hétszegmenses számjegyeket (a sötét keret, a csillanás, a ház feliratai, a kis regiszterjel és a mértékegység nem zavarja), a második felolvassa őket. A kijelző mutathat kevesebb jegyet a beállítottnál (a vezető helyek nullák). Az olvasat csak akkor fogadható el, ha nem 0, nem sok 8-as, nem kisebb az előző értéknél és nem nagyobb az ésszerű növekedésnél. Élő beolvasásnál csak a háló biztos olvasata számít (ha tükröződés takar egy számjegyet, döntsd meg kicsit a telefont). Ha a hálók nem adnak eredményt, fotónál a régebbi küszöbölős olvasó és az ML Kit a tartalék. A felismerő a jóváhagyott leolvasásokból a telefonon továbbtanul (5 mintától), ugyanúgy, mint a számdobos.
- A hálók mesterségesen rajzolt kijelzőkön tanultak, és eddig egyetlen valódi óratípus (Sanxing) két fotóján voltak kipróbálva. Más kijelzőnél, erős csillanásnál érdemes az eredményt ellenőrizni.
- Az LCD-hez külön, szerkeszthető AI prompt tartozik (Beállítások → Prompt), a `{{register}}` helyettesítővel.
- Az adatbázis v5-re frissül (`display`, `register`), a meglévő órák gördülő számjegyesek maradnak.

## Elszámolási időszak, egységár, havi átalány

Minden óra adatlapján megadható: **egységár** (Ft / mértékegység), **havi átalány** (Ft / hó), **fordulónap**
(az elszámolási időszak kezdete), az **időszak hossza** (1, 2, 3, 4, 6 vagy 12 hónap) és opcionálisan a
**mérőállás a fordulónapon**. Az óra részletes nézetében az app mindig mutatja:
- a fordulónap óta mért fogyasztást és annak értékét az egységáron,
- a befizetett átalányt eddig (a hónapok hosszával arányosan),
- az **egyenleget** (túlfizetés / hátralék, színen kívül ikonnal és szöveggel is jelölve),
- a várható időszak végi fogyasztást és egyenleget. Ha van az előző időszakra is elég mérés, a becslés
  **szezonális** (az előző időszak azonos szakaszának görbéje alapján, ez gáznál sokkal pontosabb), különben lineáris.
- grafikont: tényleges fogyasztás, szaggatott előrejelzés és a halmozott átalány, Ft vagy mennyiség nézetben, a „ma” jelzéssel.
Az egyenleg az utolsó jóváhagyott mérés napjáig számol, ezért érdemes rendszeresen leolvasni.

## Leolvasás képernyő és az AI gomb

A leolvasás képernyő egy képernyőre kifér, görgetés nélkül (a kép tölti ki a maradék helyet). Az AI **nem fut magától**:
a mért (telefonos, offline) érték mellett egy AI gomb van. Rányomva az AI ellenőrzi az aktuális értéket:
- **pipa** (zöld): az AI ugyanazt olvasta, megerősítette,
- **felkiáltójel** (piros): eltér, ilyenkor egy sor mutatja az AI értékét a „Használ” gombbal,
- **kérdőjel / újra** ikon: az AI nem tudta kiolvasni, vagy hiba történt (egy próbálkozás, nem ismétli magától).
Az automatikus ellenőrzés a Beállításokban kapcsolható be (alapból ki van kapcsolva).

## Prompt és modell

A Beállítások képernyőn szerkeszthető a system és a felhasználói prompt. Helyettesítők:
`{{meter_name}}`, `{{meter_type}}`, `{{unit}}`, `{{int_digits}}`, `{{dec_digits}}`, `{{last_value}}`.
A modellnek JSON-t kell visszaadnia:
`{"integer_digits":"01234","decimal_digits":"567","confidence":0.9,"note":""}`
(`?` jelöli az olvashatatlan számjegyet).

Javasolt modellek Ollamához: `qwen2.5vl:7b`, `gemma3`, `llama3.2-vision`, `minicpm-v`.
Próbáld ki mindet 10–20 saját fotón, és a pontosabbat állítsd be.

Ollama elérése a hálózaton: `OLLAMA_HOST=0.0.0.0 ollama serve`; kintről VPN-nel (pl. Tailscale).

## Finomhangolás

Beállítások → „Adathalmaz exportálása”: `dataset.jsonl` + a hozzá tartozó fotók. Soronként:
`image`, `integer_digits`, `decimal_digits`, `value`, `meter_type` stb.
Ebből látó modellre (pl. Qwen2.5-VL LoRA) lehet betanítást végezni, majd a kapott modellt
az Ollamán/szerveren futtatva csak a végpontnál kell megadni.

## Ismert korlátok / következő lépések

- A kód még nem volt lefordítva és eszközön kipróbálva; az első `flutter analyze` után
  apróbb javítások várhatók (csomagverziók, elavult API-k).
- Az API kulcs jelenleg `shared_preferences`-ben van; érzékeny kulcshoz `flutter_secure_storage` ajánlott.
- A képi azonosítás az egész kép ujjlenyomatán alapul: ugyanabból a szögből, hasonló
  fényben készült fotókon működik jól. Ha nem, a vonalkód a megbízható út.
- Később: saját TFLite számjegy-osztályozó a telefonra (az exportált adathalmazból tanítva) az offline pontosság javítására.

## Home Assistant

Beállítások → **Home Assistant**: a HA címe (pl. `http://192.168.1.10:8123`, `.local` név helyett érdemes IP címet írni) és egy **hosszú élettartamú hozzáférési token** (HA profil → Biztonság). A token **adminisztrátor** felhasználóé legyen, mert a segéd változó létrehozásához ez kell.

Az óra szerkesztésénél kapcsold be az **Állás küldése a Home Assistantnak** kapcsolót, és add meg a segéd változó nevét (az app javasol egyet). Az app a nevet ékezet nélküli azonosítóvá alakítja (`Gázóra állás` → `input_number.gazora_allas`); ha ilyen még nincs, létrehozza, ha már van, abba ír. Teljes `input_number.…` azonosító is megadható.

Az app az óra **legutóbbi jóváhagyott** állását küldi (mentéskor; ha a HA nem érhető el, nyitott appnál vagy a következő indításkor pótolja). A HA-ban az érték a küldés időpontjával jelenik meg, nem a leolvasáséval, és a köztes, el nem küldött állások nem kerülnek át. Az `input_number` a HA Energia irányítópultján közvetlenül nem használható (ahhoz sablon érzékelő kell).

A cím és a token az app beállításaiban tárolódik, a mentésfájlba nem kerül be. Http címen a token titkosítatlanul megy át a helyi hálózaton.

## P1 részletező ablak (fázisonként)

Villanyóránál, ha van P1 cím, az aktuális fogyasztás kártyára koppintva megnyílik egy ablak: fázisonként
teljesítmény (W), áram (A) és feszültség (V), mindegyik saját szemaforral (3x3). Az óra szerkesztésénél
állítható a fázisok száma (1/3) és a fázisonkénti névleges áram (A, pl. 16).
- Áram és teljesítmény: a névleges 90% alatt zöld, 90-100% sárga, fölötte piros, pirosan lüktető fénnyel (glow).
- Feszültség: 230 V +-5% zöld, +-10% sárga, azon kívül piros.
- Ha a mérő nem ad áramot, az a teljesítményből és feszültségből számolt (a kijelzőn: ≈).

P1 összteljesítmény: equalizer-szerű LED-sáv (zöld/sárga/piros zónákkal, a névleges összteljesítmény 120%-áig).
A frissítési idő a Beállításokban állítható (1-60 mp); koppintásra az adatok azonnal frissülnek.

## Névjegy és frissítés GitHubról

Beállítások > Névjegy: verzió, fordítási idő, GitHub repó megadása (`tulajdonos/repo`), "Frissítés keresése".
A funkció a repó legfrissebb nyilvános Release-ét kérdezi le (`api.github.com`), a tag-et (pl. `v0.2.0`)
hasonlítja a `kAppVersion` értékhez, és újabb verziónál megnyitja az APK letöltését a böngészőben; az APK-ra
koppintva az Android a meglévő adatok megtartásával telepíti. Kiadás készítéséhez: GitHubon új Release,
tag = verziószám, az `oraleolvaso-release.apk` feltöltve. Privát repót nem ér el. A verziót a `pubspec.yaml`
`version` mezőjében és a `lib/build_info.dart` `kAppVersion` értékében is át kell írni.

## Kiadás GitHubra (publish.ps1)

A `publish.ps1` az `oraleolvaso` mappa mellett áll (egy könyvtárral kintebb), ezért nem kerül fel a GitHubra:
`.\publish.ps1` (bekéri az új verziót: Enter = patch emelés, vagy beírhatod, pl. `0.8.0`; megadható közvetlenül is: `.\publish.ps1 0.8.0`, `none` / `patch` / `minor` / `major`; első alkalommal `.\publish.ps1 0.8.0 tulaj/repo`):
1. ellenőrzi a git / gh telepítését és bejelentkezést (`winget install --id Git.Git`, `winget install --id GitHub.cli`, `gh auth login`),
2. a `RELEASE_NOTES.md`-ből csak azokat a sorokat veszi az újdonságok leírásának, amelyek az előző kiadás óta újak (ha nincs új sor, megáll); az előző kiadás jegyzetét a `publish_state\notes_published.txt` őrzi,
3. a jelenlegi verziót a `publish_state\version.txt` tárolja (a `publish.ps1` mellett, a projekten kívül, ezért a forráscsere nem írja felül); első futtatáskor a legutóbbi GitHub kiadásból olvassa ki, vagy megkérdezi. A `pubspec.yaml` és a `lib/build_info.dart` verzióját a script tölti ki; a gyártási szám a verzióból számolódik (major×10000 + minor×100 + patch). Ha a verzió (tag) már létezik, rákérdez a felülírásra,
4. lefordítja a `build.bat`-tal; hiba esetén mindent visszaállít, és nem tölt fel semmit,
5. frissíti a `CHANGELOG.md`-t, commitol, tagel (`vX.Y.Z`), feltölti a forrást,
6. létrehozza a GitHub release-t az APK-val és a leírással (ezt keresi a Névjegy > Frissítés keresése),
7. elmenti a verziót és a kiadott jegyzetet a következő kiadáshoz.
Alapból nyilvános repót hoz létre (a frissítés-kereső csak nyilvános repóval működik).

## Alkalmazásazonosító és aláírás

A build (`build.bat` / `setup_and_build.bat`) az `android_patch.ps1` scripttel beállítja az alkalmazásazonosítót
(`hu.jenkyzulu.oraleolvaso`) és a release aláírást. Az első fordításkor létrehoz egy kulcsot a projektmappa
mellett az `oraleolvaso-signing` mappában (a git nem látja). **Ezt a mappát mentsd el** (felhő, jelszókezelő):
a kulcs nélkül a telepített alkalmazás nem frissíthető. Új gépen a mappát a projekt mellé kell másolni.

## Licenc

MIT, lásd a `LICENSE` fájlt.

## Tanulás a javításokból, képek, táblázat

- **Tanulás:** jóváhagyáskor az app megjegyzi óránként, hogy a helyi felismerés melyik számjegyet minek olvasta, és mi lett a végleges. Ha egy számjegyet legalább 2 alkalommal, és az olvasások legalább felében ugyanarra javítottál, a következő felismerésnél automatikusan átírja (a leolvasás nézetén jelzi). Egy leolvasásból csak akkor tanul, ha legfeljebb 2 számjegy tért el. Beállítások > Beolvasás: kapcsoló és "Tanult javítások törlése".
- **Képek:** leolvasásonként egy kép (a kivágott számsor, vagy ha nem volt kivágás, a teljes kép) az SQLite adatbázis `image` oszlopában (BLOB). A listák a képeket nem töltik be. Adatbázis-verzió: 8 (a régi fájlok átmásolódnak).
- **Mérések táblázata:** az óra adatlapján lapozható DataTable (10/25/50/100 sor oldalanként).

## Mentés és visszaállítás

Beállítások > Mentés és visszaállítás. A mentés egy JSON fájl (`oraleolvaso-mentes-ÉÉÉÉHHNN-ÓÓPP.json`): fejléc
(formátum- és sémaverzió, app verzió, idő, darabszámok), `meters`, `meter_refs`, `readings`, `digit_stats`,
a képek base64-ként, a végén SHA-256 ellenőrző összeg. A megosztás a rendszer megosztó ablakával történik
(e-mail, felhő, mentés a telefonra). Visszaállításkor a fájlt ellenőrzi (összeg, verzió, hivatkozások), megmutatja
a tartalmát, majd egyetlen tranzakcióban lecseréli az adatbázist; hiba esetén az eredeti adatok megmaradnak.
Újabb app által készített mentést nem fogad el. Az AI kulcsa és a beállítások nincsenek a mentésben.

## Összehasonlítás és fűtési napfok

Az óra adatlapján "Összehasonlítás a tavalyi időszakkal": ez a hónap eddig, előző hónap, idei év eddig és az elmúlt 12 hónap,
mindegyik a tavalyi azonos időszakkal (a mérések közötti értékeket lineárisan interpolálja). Gázóránál a hely megadása után
fűtési napfokkal (20/12: napi középhőmérséklet <= 12 °C esetén 20 - t) is igazítja az időjáráshoz. A hőmérsékletet az
Open-Meteo ingyenes szolgáltatás adja (helységkeresés + napi középhőmérséklet), a letöltött napok az adatbázis
`daily_temps` táblájában maradnak, így később offline is működik. A tavalyi időszakhoz tavalyi mérések kellenek.

## Képméret

Beállítások > Beolvasás: **Kamera felbontása** (alapból 4K; a korábbi 1080p kevés képpontot adott a számjegyeknek) és **Mentett kép mérete**.
A számsor kivágása az eredeti felbontású képből történik (az OCR-nek legfeljebb 2400 képpont széles kivágás megy), az adatbázisba viszont
csak a lekicsinyített számsor-kép kerül (alapból 1200 képpont). Az AI és az utólagos felismerés a mentett képet használja.

- **Kezelőelemek kinézete**: a kártyák, gombok és beviteli mezők formáját a választott téma adja (lásd Témák).

- **Élő leolvasás**: a beolvasás addig folytatódik, amíg elég azonos olvasat nincs; az utolsó számjegy ingadozását eltűri.
- **Kép- és OCR-hangolás**: Beállítások > Felismerés > Kép- és OCR-hangolás (mintakép, kézi és automatikus beállítás).
- **Tanult számjegyek (sablonillesztés)**: a számsort számjegyenként egyenlő cellákra vágja, a cellákat az órához tárolt, számjeggyel címkézett mintákhoz hasonlítja (normalizált keresztkorreláció, kis eltolás-tűréssel). A mintákat az elfogadott leolvasásokból tanulja, magától; a Beállítások > Tanult számjegyek képernyőn a korábbi leolvasásokból is betaníthatod, a cellákat megnézheted és javíthatod. Ahol nem biztos, az ML Kit olvas (kontroll). A minták az adatbázisban vannak, és a mentésbe is bekerülnek. A Tesseract kikerült.
- **Felismerés hangolása**: lépéses képfeldolgozási lánc, sablonok, fekete/piros szétválasztás, automatikus hangolás naplóval (Beállítások > Felismerés > Kép- és OCR-hangolás).

### OCR hangolás – kiegészítés
Az automatikus keresés legalább 10 különböző 100%-os beállításig folytatja (leállításig), a feldolgozott kép rögzítve látszik a képernyő tetején, a megosztás pedig a képeket és mindkét naplót is tartalmazza.

### Élő számlap és gyors fénykép
- Az élő beolvasás közben a kamera alatt a mérőóra számlapja látszik gördülő dobokkal: ezt olvasta a program az utolsó képkockából. A sárga keretes dob az előző képkockától eltér, vagyis bizonytalan.
- Az **Elfogadom** gomb a látott értéket azonnal jóváhagyja, nem kell megvárni a beállított számú egyező olvasatot.
- Ha csak lefényképezed (zárgomb), az érték akkor is egyetlen képből, több módszerrel áll elő: beállított hangolás + tanult sablonok, szükség esetén alap többváltozatos mód és szétvágás nélküli olvasás, végül a leggyakoribb érték.
- **Ésszerű növekedés korlátja**: az olvasat nem lehet kisebb az utolsó elfogadott értéknél, és nem lehet nagyobb az utolsó érték + megengedett növekedésnél. Automatikus módban ez az utolsó (max. 10) jóváhagyott leolvasás napi átlagának többszöröse az eltelt napokra (Beállítások: 2–10x, alapérték 4x, legalább 1 egység); fix növekedés is megadható. Két jóváhagyott leolvasás kell az átlaghoz, addig nincs felső korlát.
- **Mérőóra téma (alapértelmezett)**: a nyitóképernyő színeiből (krém, barack, rózsaszín, a számlap piros dobjai, espresszóbarna, a vízóra kékje) kézzel megírt színséma világos és sötét módban, az **Agyag (mérőóra)** kezelőelem-stílussal (puha, lekerekített, meleg árnyékú elemek). A Beállítások > Megjelenés alatt egy legördülő listából más téma is választható (lásd lent).
- **Gyors olvasás az utolsó számjegyekből**: az ésszerű tartományból (utolsó elfogadott érték .. legnagyobb növekedés) következik, hogy a magas helyiértékek nem változnak. Ilyenkor csak az utolsó néhány (pl. 4) számjegy celláját illeszti a tanult mintákhoz, több szálon, és az ML Kit el sem indul, ha ezek biztosak. Egyébként az ML Kit olvas, de az eredményét ugyanez a tartományra szűkített dekódolás javítja (hibás magas számjegy, elveszett vezető nulla). Ehhez bekapcsolt ésszerű-növekedés korlát és legalább két jóváhagyott leolvasás kell.
- A kamera képernyő számlapja az olvasás előtt is látszik, a feltételezett kezdőszámjegyekkel (fix előtag + `–` a változó számjegyek helyén, tartomány nélkül az utolsó érték halvány tippje), olvasáskor a felismert értékre vált.
- **Responzív élő olvasás**: a feldolgozás átfed a következő felvétellel; a tanult sablonok biztos olvasata azonnal megjelenik a számlapon, az ML Kit háttérben ellenőriz (a számlap alatt: „egyezik” / „más értéket lát”), és az Elfogadom azonnal használható. A tanult motor biztos olvasata eggyel kevesebb egyező képkockát kér.
- **Frissítés az alkalmazásból**: a Névjegy > Frissítés keresése új verziónál „Frissítés letöltése és telepítése” gombot ad. Az app az APK-t az ideiglenes mappájába tölti (méret és SHA-256 ellenőrzéssel), elindítja az Android telepítőt, a letöltött fájlt pedig az új verzió első indításakor törli. Az Android biztonsági okból a telepítést mindig megerősítteti veled, ezt az app nem tudja kihagyni; az első alkalommal az „ismeretlen alkalmazások telepítése” engedélyt is meg kell adnod az Óraleolvasónak. A frissítésnek ugyanazzal az aláírással kell készülnie (az `oraleolvaso-signing` kulcs), különben az Android elutasítja.


- **Fénykép utáni olvasás:** minden módszer lefut és szavaz a legpontosabb értékért; a folyamatjelző ablakban látszik az aktuális módszer és az eddigi érték, a „Leállítás, kézi megadás” gombbal bármikor leállítható, és az értéket kézzel adhatod meg vagy pontosíthatod.

- **Látványos effektek:** pörgő számdobok, élő háttér, 3D-s kártyák, mentéskor felugró növekmény, animált átmenetek és diagramok. A Beállítások > Megjelenés alatt kikapcsolható (akkukímélés).

## Neurális háló a számdobokhoz

- Kis, csak számjegyeket ismerő konvolúciós háló (`assets/models/digit_net.bin`, kb. 0,4 MB), tiszta Dart kódban fut, külön szálon, plusz csomag és hálózat nélkül.
- Menete: a számjegyek megkeresése a kivágott számsoron (`digit_locator.dart`), cellánként felismerés (`digit_net.dart`), majd dekódolás az ésszerű tartományon belül. Ha a leggyengébb dob biztossága 75% alatt van, a tanult sablonok és az ML Kit olvas; ha azok sem adnak eredményt, a háló 35% feletti olvasata marad.
- Alapból szintetikus (számítógéppel rajzolt) számdobokon tanult. A jóváhagyott leolvasásokból a telefonon az utolsó rétege óránként továbbtanul (legalább 5 minta).
- Ez a háló a gördülő számjegyes órák kivágott számsorára fut; az LCD-hez külön hálók vannak (lásd Óratípusok).
- Kikapcsolás: Beállítások > Beolvasás > Neurális háló (gördülő és LCD számjegyek).
- Újratanítás saját gépen (nem kötelező): `tools/digitnet/README.md`.

## Kezdőlap

Minden órakártyán a számláló alatt látszik:

- az utolsó mérés növekménye az előző naphoz képest (pl. **+5 kWh**). Ha az előző nap nem volt mérés, a korábbi mérés óta eltelt napok száma áll mellette; ha minden mérés ugyanazon a napon történt, az előző méréshez képest számol;
- a napi átlagfogyasztás a statisztikák beállított időszakára (alapból 30 nap), vagy ha még nincs ennyi adat, a meglévő napokra.

Egyetlen jóváhagyott mérésnél még nincs mihez hasonlítani, ezért ezek a sorok nem jelennek meg.

A kártya jobb alsó sarkában süllyesztett **zöld LED** van: ha az utolsó mérés nagyobb az előző napinál (volt fogyasztás), másodpercenként felvillan, különben nagyon sötét zöld marad. Kikapcsolt effekteknél villogás helyett folyamatosan ég.

Az LCD kijelzős órák számjegyei is végigpörögnek megjelenéskor, változáskor pedig átszámolnak az új értékre.

## Témák

A Beállítások > Megjelenés > **Téma** legördülő listában választhatók; mindegyiknek van világos és sötét változata. A téma a színeket, a kártyák és gombok formáját és a betűtípust együtt állítja.

| Téma | Jelleg |
| --- | --- |
| Mérőóra | alapértelmezett: meleg krém és piros, puha „agyag” elemek |
| Neon éjszaka | sötétkék-fekete, neonkék és magenta, izzó keretek |
| Aurora üveg | színátmenetes háttér, áttetsző „tejüveg” kártyák |
| Minimál | fekete-fehér, hajszálvonalak, árnyék nélkül |
| Neobrutalista | vastag keret, kemény eltolt árnyék, élénk színek |
| Erdő | zöld és föld színek, nagyon lekerekített, lapos kártyák |
| Óceán | hűvös kék, visszafogott keretes kártyák |
| Steampunk | sárgaréz, pergamen, szegecsek |

A valódi fekete (AMOLED) kapcsoló minden téma sötét változatára hat.
