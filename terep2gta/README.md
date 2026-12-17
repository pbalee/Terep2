# Terep2GTA

Terepjárós játék **Godot 4.4**-ben, Linuxra, Windowsra és Androidra. A 90-es évek DOS-os
**Terep2 / Deformers** techdemója (Nagymáthé Dénes, 1996–97) ihlette, amivel gyerekként sokat játszottam.

> A játék önálló: a pálya és az autó saját, a `tools/gen_data.py` generálja őket a `data/` mappába.
> Az eredeti játékból (program, pálya, autó, képek) semmit nem tartalmaz.

## Mi ez?

- Indítás után azonnal vezetni lehet, nincs menü. Egy autó van (saját modell és textúra).
- Két megjelenés, játék közben váltható:
  - **Klasszikus**: 90-es évekbeli stílusú, szögletes, lapos színezésű vagy textúrázott terep, mai felbontásban, éles élekkel.
  - **GTA (modern)**: ugyanaz a pálya valódi fénnyel, árnyékkal, dinamikus éggel, vízzel, fákkal, fűvel, lámpákkal, napszakokkal.
- A pálya a `tools/gen_data.py` átírásával vagy a térképfájlok átrajzolásával módosítható (magasság: `MAP.PCX`, szín: `COL.PCX`).
- Az autó összeroncsolódik nagy ütközéskor, a felület (aszfalt, fű, föld, víz) más-más tapadást ad, a kerekek a talaj színét szórják.

## Billentyűk (PC)

### Vezetés

| Billentyű | Funkció |
|---|---|
| `↑` / `W` | Gáz |
| `↓` / `S` | Fék / hátramenet |
| `←` / `A` | Balra kormányoz |
| `→` / `D` | Jobbra kormányoz |
| `1` vagy `Szóköz` (tartva) | Repítés: felemeli az autót, kormányzással forgatható, így talpra állítható (az eredeti 1-es gomb) |
| `2` vagy `R` | Reset: visszateszi és megjavítja az autót (az eredeti 2-es gomb) |

### Nézet és megjelenés

| Billentyű / egér | Funkció |
|---|---|
| `F10` | Klasszikus módban: textúra ki/be. GTA módban: grafikai minőség (árnyék, fű, glow, simítás ki/be) |
| `F9` | Váltás klasszikus és GTA megjelenés között (megjegyzi a választást) |
| `T` | GTA módban: napszak váltás (hajnal, dél, naplemente, éjszaka) |
| Egér húzása | Kamera körbeforgatása az autó körül (3 mp után magától visszaáll az autó mögé) |
| Egérgörgő | Kamera közelít / távolít |
| `+` / `-` (numerikus is) | Kamera közelít / távolít |
| `C` | Kamera alaphelyzet (forgatás és zoom) |
| `Alt` + `Enter` vagy `F11` | Teljes képernyő / ablak váltása (PC-n alapból teljes képernyőn indul) |

### Egyéb

| Billentyű | Funkció |
|---|---|
| `M` | Hang némítása / visszakapcsolása (megjegyzi) |
| `Esc` | Kilépés |

## Android (érintőképernyő)

Az érintőgombok csak telefonon látszanak (PC-n a `--touch` kapcsolóval előhozhatók).

- Bal alul: `<` `>` kormány. Jobb alul: GAZ, FEK.
- Jobb felül: REPTET (tartva), RESET, TEX (mint az `F10`), STILUS (mint az `F9`), IDŐ (mint a `T`), HANG (mint az `M`).
- Bárhol húzva a képernyőn a kamera forog (a gombokon nem). A bal oldali csúszka zoomol (felül `+`, alul `−`).

## Indítási kapcsolók

| Kapcsoló | Hatás |
|---|---|
| `--classic` / `--modern` | A kezdő megjelenést kényszeríti |
| `--windowed` | Ablakban indul (PC-n alapból teljes képernyő) |
| `--touch` | Érintőgombok PC-n is |

Egy üres `modern.txt` az exe mellett a GTA megjelenést teszi alapértelmezetté. A mentett beállítások (megjelenés, napszak, némítás) a játék felhasználói mappájában (`user://`) vannak.

## A pálya és az autó (`data/`)

| Fájl | Tartalom |
|---|---|
| `MAP.PCX` | domborzat (256×256, a palettaindex × 0,44 m a magasság) |
| `COL.PCX` | talaj: index = 16 × sáv + árnyalat (aszfalt, fű, föld, szikla, homok, víz) |
| `MAPTEX.PCX` | a talaj 16×16-os pixelmintái sávonként és árnyalatonként |
| `CAR1.DAT`, `CAR1.PCX` | az autó 3D modellje és textúrája (karosszéria, üveg, lámpák, kerék) |

Újragenerálás (más véletlen pályához más `--seed`):

```
python3 tools/gen_data.py              # -> data/
python3 tools/gen_data.py --seed 42
```

A játék ebben a sorrendben keresi az adatfájlokat: az exe melletti mappa, az exe melletti `terep2/` mappa, a `user://terep2/`, végül a beépített `data/`.
Saját pálya tehát az exe mellé másolt `MAP.PCX` / `COL.PCX` / `MAPTEX.PCX` fájlokkal is kipróbálható, fordítás nélkül.

## Fordítás

Godot **4.4.1** (Compatibility renderer) kell hozzá. A projekt a `terep2gta/` mappában van.

```
godot --headless --path terep2gta --import
godot --headless --path terep2gta --export-release "Linux"       build/terep2.x86_64
godot --headless --path terep2gta --export-release "Windows GTA" build/terep2gta.exe
```

Az export presetek: `Android`, `Linux`, `Windows` (klasszikus indulású) és `Android GTA`, `Linux GTA`, `Windows GTA` (GTA indulású). Az Androidos csomagnevek: `hu.pbalee.terep2` és `hu.pbalee.terep2gta`.
A `.github/workflows/terep2gta.yml` GitHub Actions folyamat mindhárom platformra lefordítja őket (debug-aláírású APK).

Állapot: Linuxon a játékot és a képeket kipróbáltam. Az Android-fordítást, a GitHub Actions folyamatot és a telefonos teljesítményt még nem teszteltem.

## Fájlok

| Fájl | Szerepe |
|---|---|
| `main.gd` | Klasszikus játék: terep, autó, fizika, hang, kamera, kezelőfelület |
| `modern.gd` | GTA megjelenés (a `main.gd`-ből öröklődik): égbolt, napszakok, fák, fű, víz, lámpák |
| `launcher.gd` | Induláskor kiválasztja a megjelenést, teljes képernyő |
| `pcx.gd`, `cardat.gd` | A PCX képek és a `CARn.DAT` autómodell beolvasása |
| `tools/gen_data.py` | A pálya és az autó generátora (Python + numpy) |
| `data/` | A generált pálya és autó |
| `sounds.gd` | A hangok szintézise (motor élő szintézissel, ütközés) |
| `*.gdshader` | Terep, víz, égbolt, lombozat, vignetta |
