# Design-System „Marktstand“ (402 pt Breite, Vorlage für SwiftUI)

## Farbrollen
| Abteilung (Ladenreihenfolge) | Fläche hell | Text hell | Fläche dunkel | Text dunkel |
|---|---|---|---|---|
| Obst & Gemüse | `#A5D073` | `#15301B` | `#12291A` | `#E4F5DA` |
| Brot & Backwaren | `#F3BC66` | `#3A1E05` | `#2E1909` | `#FFE9C7` |
| Fleisch & Fisch | `#F28F7A` | `#340C05` | `#41120C` | `#FFE1D8` |
| Kühlregal | `#A4D2EF` | `#0B2A42` | `#10283F` | `#DDF0FC` |
| Tiefkühl | `#CEEFF3` | `#0C3038` | `#0A2C33` | `#DDF5F9` |
| Vorräte | `#CDBBEE` | `#241646` | `#261C44` | `#E9E0FF` |
| Süßes & Snacks | `#EE96D6` | `#3A0A30` | `#3A1036` | `#FFDFF6` |
| Getränke | `#7CCFBC` | `#06302A` | `#002D26` | `#D3F6EC` |
| Drogerie | `#F6B0B5` | `#451423` | `#3B1826` | `#FFE0E4` |
| Haushalt | `#90A9EB` | `#0A1433` | `#17234F` | `#E3E9F8` |
| Tierbedarf | `#BDB98C` | `#26240A` | `#1F210C` | `#F3EFCB` |
| Sonstiges | `#C9C7CD` | `#26242B` | `#28272B` | `#EEECF2` |

Eigene Abteilungen einer Liste tragen eine dieser Farben, nie die ihrer Nachbarn in der Ladenreihenfolge und nie das Grau von „Sonstiges“.

Text auf Fläche mindestens 7,5:1. Bedienung: hell `#1A2230` auf Weiß 80 %, dunkel Weiß auf `#1E222C` 86 % (in der App Liquid Glass).

**Bildpalette, 16 Rollen hell/dunkel:** red `#E8432E`/`#FA5A42`, redD `#B92A22`/`#CC463B`, leaf `#2E8B4F`/`#4DB36F`, leafD `#1B5E38`/`#30824D`, yel `#FFD23F`/`#FFD84F`, yelD `#F0A81E`/`#EFA521`, crust `#A8581F`/`#CF7E40`, crustD `#6E3413`/`#AC5E2D`, crumb `#F9E3B8`/`#F9E3B8`, egg `#EFC394`/`#EBBB88`, eggD `#D2935C`/`#C98A54`, white `#FFFFFF`/`#F4F6F8`, shade `#CBDAE8`/`#B7C8D9`, blue `#2C62C4`/`#6091EA`, blueD `#1B4391`/`#4070CC`, plum `#8E4FA8`/`#BD84D6`.
**Dunkelregel:** Das SVG enthält nur Hellwerte, der Leser tauscht sie beim Zeichnen. Jede Rolle hat ≥ 3:1 auf allen dunklen Flächen.

## Schrift (SF Pro, Namen `fontWidth(.condensed)` und fett)
| Rolle | groß | dicht | skaliert mit | AX5 |
|---|---|---|---|---|
| Listentitel, Fortschritt | 40 | 40 | largeTitle | 60 |
| Artikelname | 26 | 20 | title2 / title3 | 56 |
| Menge, Preis | 16 | 15 | callout / subheadline | 49 |
| Abteilung | 15 | 15 | subheadline | 49 |

Ab AX1 gelten die Systemgrößen direkt, alles schmal, eine Ware je Reihe: Name über volle Breite, Umbruch mit Silbentrennung statt Abschneiden, darunter Bild (104 pt, fest) neben Menge und Preis. Gedeckelt ist nur die Leiste (44 pt, Large Content Viewer); „Zuletzt gekauft“ öffnet sich hinter „＋“.

## Maße und Schnitt
Rand 20, Spalten bei x = 20 und 214. Dicht: Reihe 58 (Einkaufen 64), Bild 60 auf gemeinsamer Standlinie, Text 60 rechts vom Spaltenanfang. Leiste 54 hoch, 30 über dem Rand. Ziele im Einkaufsmodus ≥ 60.
Flächenschnitt: 16 pt Gefälle auf volle Breite (2,3°), Richtung wechselt je Abteilung, Fläche läuft 30 pt unter die nächste. Zwei Einzelwaren teilen sich bei „Zuletzt gekauft“ eine Reihe mit steilem Schnitt. Keine Rahmen oder Schatten. Langer Name in dicht: bis 85 % verkleinern, sonst ganze Reihe. Preis dort nur je Abteilung und gesamt. Die Gesamtsumme steht auch ab AX1 im Kopf, die der Abteilung nicht.

## Groß oder dicht
Groß bei höchstens 8 offenen Artikeln, dicht ab 9; zurück zu groß erst ab 6. Entschieden wird nur beim Öffnen der Liste, nie durch Hinzufügen, Abhaken oder iCloud. Einzige Ausnahme: War die Liste beim Öffnen leer, fällt die Stufe einmal beim ersten Schließen der Eingabe. Neues kommt ans Ende seiner Abteilung. In groß behält Einzelware bis zum nächsten Öffnen ihre volle Reihe, Neues steht darunter; in dicht steht Einzelware immer links. Der Einkaufsmodus behält die Stufe vom Start.

## Zustände
Zweite Zeile beginnt mit dem Zeichen: gefülltes Plus = antippen legt drauf, offener Ring = noch holen, Haken = drauf oder im Korb. Ware samt Text ist das Ziel, ein zweiter Tipp nimmt zurück. Loch: Umriss in Textfarbe, 30 % (dunkel 34 %), immer mit Haken und Wort. Löcher bleiben stehen. Einkaufen: Alle Artikel sind gleich groß, keiner wird hervorgehoben (Ausnahme: die Uhr zeigt den nächsten groß). Fertige Abteilungen klappen zu einem 60-pt-Streifen. Das Zuklappen wartet 0,8 s nach dem letzten Tipp; dabei hält der Scrollanker die angetippte Reihe an ihrer Stelle.

## Bildregeln
viewBox 96, Ware 2 bis 94, kein Strich, höchstens 12 Formen und 6 Farben aus der Palette. Jede große Form bekommt einen geraden Schnitt von rechts oben nach links unten (45 bis 60°), darunter der D-Ton (white→shade, crumb→egg, yelD→crust, plum→blueD); gebogene schmale Formen einen Streifen an der Unterseite. Packungen zeigen ihren Inhalt als Zeichen, nie als Text. Hell darf der Umriss nicht überwiegend aus einer Rolle bestehen, die der Fläche zu nahe ist (Brot & Backwaren: yel, yelD, egg; Fleisch & Fisch: eggD; Kühlregal: shade; Tiefkühl: white, shade; Drogerie: egg; Sonstiges: shade); dann den D-Ton oder eine andere Rolle nehmen. Auf 40 pt in Farbe und Grau prüfen. Platzhalter: Papiertüte.

## Bewegung
Abhaken: Ware fällt 24 pt und verblasst (0,25 s), Loch bleibt. Zuklappen: Feder 0,35 s. Hinzufügen: Ware springt aus dem Bild in die Liste, das Loch bleibt. Eingaben laufen weiter. Reduzierte Bewegung: nur Überblenden.

## Schlichte Ansicht
Wahl beim ersten Start und in den Einstellungen („Ansicht“), je Gerät gespeichert. `\.isPlain` in der Umgebung schaltet Farben, Schrift, Kanten und Artikel um, die Bildschirme bleiben dieselben.
- **Fläche:** eine für alles, hell `#FFFFFF`, dunkel `#141518`, Text `#1A2230`/`#F2F3F5`. Keine Schnitte, zwischen Abteilungen eine Linie von 1 pt (13 %, bei erhöhtem Kontrast 50 %).
- **Farbe:** nur ein Punkt vor dem Namen der Abteilung und eine zarte Unterlage unter dem Bild. Die Unterlage muss bleiben: Weiße Ware verschwände sonst auf Weiß.
- **Schrift:** normale Breite, halbfett statt fett, Titel 32, Name 18.
- **Artikel:** eine Zeile von 52 pt (Einkaufen 60), Bild 40, Menge rechts. Passt beides nicht nebeneinander, steht die Menge unter dem Namen. Groß und dicht sehen gleich aus.
- **iPad:** dieselben Zeilen in Spalten ab 300 pt, nichts wird auf die Fensterhöhe gestreckt.
- **Uhr:** bleibt bunt.

## Mac
- Bänder über die ganze Breite, Glas nur für Werkzeugleiste, Eingabe und Seitenleiste. Name der Abteilung links als Spalte, unter 620 pt Breite darüber. Kacheln in gleich breiten Spalten (groß ab 172 pt, dicht ab 216 pt).
- Schnitt 4 % der Breite, höchstens 40 pt, sonst entstehen auf breiten Fenstern leere Keile.
- Zeiger: 7 % Tinte beim Überfahren, 16 % und Rand bei Auswahl. Der Haken erscheint nur dort, sein Platz bleibt immer frei.
- Größe über ⌘+ und ⌘−, 80 bis 200 %, statt Dynamic Type.
- Inspector: Kopf in Farbe und Schnitt der Abteilung, darunter gewöhnliche Mac-Felder.

## Breites Layout (iPad)
**Idee:** Der Marktstand steht als Ganzes im Fenster. Mehrere Abteilungen teilen sich eine Reihe, getrennt durch den steilen Schnitt, den „Zuletzt gekauft“ und die Vorschläge schon haben. Gelesen wird in Ladenreihenfolge von links nach rechts, dann die nächste Reihe. Verworfen: eine waagerechte Theke (Überblick nur durch Scrollen) und breitere iPhone-Bänder (aufgeblasen, viel leere Fläche).

- **Aufteilung (`MarketPlan`):** Breite nach Artikelzahl. Es gilt die größte Ware, mit der alles ohne Scrollen passt: Bild 72 bis 264 pt über dem Namen, der bis 1,7-fach mitwächst. Reicht das nicht, dicht mit Bild links (1,5- bis 1-fach), erst danach wird gescrollt. Übriger Platz verteilt sich auf die Reihen.
- **Ruhe:** Neu aufgeteilt wird nur beim Öffnen, bei anderer Fenstergröße, für eine neue Abteilung und wenn die Eingabe schließt. Abhaken räumt nichts um, ein leerer Stand bleibt bis dahin stehen.
- **Schnitt:** Oberkante 3,2 % der Breite (höchstens 38 pt), Richtung wechselt je Reihe. Seitlicher Schnitt 24 pt Neigung über die ganze Höhe. Flächen laufen unter Seitenleiste und Inspector weiter.
- **Glas** nur für Seitenleiste, Symbolleiste und Eingabeleiste (höchstens 640 pt, mittig). Vorschläge und „Zuletzt gekauft“ öffnen sich als Tafel darüber, der Stand bleibt sichtbar. Beim Tippen tritt zurück, was nicht passt (35 %).
- **Inspector statt Blatt:** speichert jede Änderung nach 0,4 s, einen neuen Namen erst beim Schließen. Er blendet die Seitenleiste aus.
- **Auswahl** ist Fläche (16 %) und Rahmen 2 pt in Textfarbe. Unter dem Zeiger 8 % und eine runde Taste zum Abhaken.
- **Einkaufen:** Der ganze Stand in voller Breite, alle Artikel gleich groß. Lange Listen scrollen unter dem festen Kopf. Spalten sind hier mindestens 235 statt 205 pt breit, weil vor der Menge der Kreis steht. Nichts klappt zu oder wandert, fertige Stände tragen einen Haken.
- **Schmal:** Unter der regulären Breite gilt die iPhone-Ansicht samt Blättern. Eingabe und Auswahl bleiben dabei erhalten.
- **Ab AX1:** eine Abteilung je Reihe, eine oder zwei Spalten ab 460 pt.
- **Tastatur:** ⌘N neuer Artikel, ⌘F suchen, ⇧⌘E einkaufen, ⌘Y zuletzt gekauft, ⌥⌘↓ und ⌥⌘↑ wählen, ⌘K abhaken und weiter, ⇧⌘K von der Liste, ⌘Z zurück, ⌘1 bis ⌘9 Liste, ⇧⌘N neue Liste, ⌥⌘N neues Fenster, ⌘. schließt.
- **Bilder:** `docs/design/app/ipad-*.png`, erzeugt von `WideScreenshots`.
