# Valtozasok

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

