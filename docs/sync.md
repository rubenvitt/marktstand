# Sync-Weg für die Einkaufslisten-App

Stand 22.12.2026, geprüft gegen Xcode 27.3 (27C47). Kennzeichnung: **[B]** = in Primärquelle gelesen oder hier ausgeführt, **[S]** = Schlussfolgerung oder Entwurf, **[H]** = nur Hinweis (Suchzusammenfassung oder Nutzermeldung, Originalseite nicht gelesen).

## Entscheidung

**Kandidat 2: `CKSyncEngine` mit eigener SQLite-Datenbank.** Je Gerät laufen zwei Engines (private und geteilte Datenbank), nur im App-Prozess. Lokaler Zugriff über GRDB (MIT) als einzige Abhängigkeit.

- **Warum:** Nur hier schreiben wir die Konfliktregeln selbst. Core Data löst Konflikte automatisch nach „last writer wins“, SQLiteData spaltenweise und ausdrücklich nicht anpassbar. SwiftData kann keine geteilten Datenbanken.
- **Zone je Liste**, geteilt als ganze Zone. Keine Record-Hierarchie.
- **Tombstones statt harter Löschung.** Artikel werden nie als Record gelöscht, nur Zonen.
- **Zufällige IDs für Artikel**, deterministische nur für Bild- und Kategorie-Claims. Doppelte Milch wird in der Anzeige zusammengefasst, nicht im Sync.
- **Merge dreiseitig je Feld** (Basis, lokal, Server), ohne Geräteuhren. Abhaken, Zurückholen und Löschen sind Rundenzähler. In einer Simulation (`merge_sim.py`, 20 000 Zufallsläufe) liefen alle Geräte auf denselben Stand zusammen.
- **Mindestversion iOS 26.0 und watchOS 26.0.** `glassEffect` beginnt dort. watchOS 27 scheidet aus: Es verlangt Series 9, SE 3 oder Ultra 2, und die gekoppelte Watch ist eine Series 7 mit 26.6.
- **Widget und Siri** schreiben nur in die lokale Datenbank (App Group). Ab iOS 27 lässt sich der Intent in den App-Prozess legen.
- **Watch:** eigene Datenbank und eigene Engines, unabhängig vom iPhone.

**Größte Grenzen:** Unter iOS 26 erreicht ein Haken aus dem Widget die anderen womöglich erst, wenn die App wieder läuft. Eine Watch ohne Netz hakt offline ab und gleicht später ab. Der Bild-Claim verhindert gleichzeitige Doppelkäufe. Stürzt ein Gerät nach dem Bezahlen ab oder verliert es länger das Netz, kann trotzdem ein zweites zahlen.

## Kandidat × Fall

| Fall | (1) Core Data + `NSPersistentCloudKitContainer` | (2) `CKSyncEngine` + eigene DB | (3) SQLiteData 1.13.0 |
|---|---|---|---|
| **a) beide haken ab** | Unkritisch, gleicher Wert [S] | Gleicher Rundenwert, kein Konflikt [B, Simulation] | Unkritisch, gleicher Wert [S] |
| **b) löschen gegen Menge ändern** | Automatisches „last writer wins“, kein Eingriff [B, WWDC19]. Ausgang bei harter Löschung nicht dokumentiert | Mengenänderung gewinnt, Artikel bleibt mit Hinweis [B, Simulation] | Eine empfangene Löschung entfernt die lokale Zeile ohne Prüfung auf offene Änderungen [B, Code]. Tombstone-Spalte möglich, Merge-Regel bleibt fest |
| **c) beide fügen Milch hinzu** | Zwei Objekte. Unique Constraints nicht unterstützt, Apples Beispiel räumt Duplikate selbst auf [B] | Zwei Records, in der Anzeige eine Kachel [S] | Zwei Zeilen. `UNIQUE` außer Primärschlüssel verboten [B] |
| **d) verlassen / entfernt** | Löscht den Objektgraphen aus dem geteilten Store. Behalten nur per vorheriger Kopie [B] | Zonenlöschung mit Grund kommt als Event, wir entscheiden [B]. Hinweis und Kopie [S] | Löscht die lokalen Zeilen der Zone, kein Eingriffspunkt [B, Code]. Wiederbeitritt lädt nur Neues [H, #566] |
| **e) eine Woche offline, Token abgelaufen** | Intern, nicht steuerbar [S] | Verhalten der Engine undokumentiert. Eigener Vollabgleich je Zone macht uns unabhängig [S] | Ablauf-Fehler wird beim Senden ignoriert, kein eigener Vollabgleich gefunden [B, Code] |
| **f) Bild nur einmal bezahlen** | Kein Zugriff auf bedingtes Speichern. Claim nur neben Core Data her [S] | Direkter `modifyRecords` mit `ifServerRecordUnchanged` [B, API], Lease [S] | Kein Claim in der Bibliothek, direkter CloudKit-Aufruf daneben nötig [S] |

**SwiftData:** Nein. `ModelConfiguration.CloudKitDatabase` kennt nur `automatic`, `none` und `private(_:)`. In den SwiftData-Schnittstellen für iOS und watchOS 27.3 gibt es keinen Treffer für `CKShare`, `sharedDatabase` oder `databaseScope` [B]. Es nutzt intern `NSPersistentCloudKitContainer` [B].

**Core Data** kann teilen (`shareManagedObjects`, `acceptShareInvitations`, auch watchOS 8+) [B]. Der Kommentar in `NSPersistentCloudKitContainerOptions.h` nennt nur private und öffentliche Datenbank. Der Sharing-Header verlangt dagegen ausdrücklich einen Store mit Shared-Scope, der Kommentar ist also veraltet [S].

**SQLiteData** im Einzelnen:

- MIT, Version 1.13.0 vom 09.11.2026, aktiv gepflegt. Neun direkte Laufzeitpakete, darunter GRDB, ein zehntes optional. Teilen über Record-Hierarchie in einer Standardzone [B].
- „a single strategy that is currently not customizable“ [B, Doku]. Ein Umbau liegt als offener PR #370 vor [B].
- Bei `referenceViolation` wird die Kindzeile bei `CASCADE` lokal gelöscht [B, Code].
- Offene Meldungen, hier nicht nachgestellt [H]: #593 (ausstehende Speicherungen gehen beim Beenden verloren, ausdrücklich auch durch Widget-Intents), #584 (Konflikt leert BLOB-Spalten; Melder hat 1.13.0 nicht geprüft), #578 (Löschung kommt zurück).
- Diese Meldungen widersprechen genau der Vorgabe „kein Eintrag verschwindet still“.

## Datenmodell

```text
Private Datenbank des Eigentümers
├─ Zone „personal“            nie geteilt: Reihenfolge der Listen, Ladenreihenfolge, eigene Korrekturen
└─ Zone „list-<UUID>“         eine je Liste, von Anfang an; Teilen = CKShare(recordZoneID:)
   ├─ List        name, color
   ├─ Item        <UUID>
   ├─ Enrichment  „img-<sha256>“ / „cat-<sha256>“ / „llm-<sha256>“ / „dep-<sha256>“
   └─ cloudkit.zoneshare      nur wenn geteilt
Teilnehmende sehen dieselbe Zone in ihrer geteilten Datenbank.

Item:        name, qty, unit, note, category, ownCategory, round, checkedRound, deletedRound
Enrichment:  status (claimed|done|failed), claimToken, svg oder category, generation

Lokal (SQLite, App Group), je Record zusätzlich:
  zoneName, ownerName, accountID, systemFields,
  base_*     zuletzt bekannte Serverwerte aller Felder
Lokal je Engine: stateSerialization
```

- **Warum Zone je Liste:** Die Freigabe umfasst genau eine Liste, `parent`-Verweise entfallen, Verlassen ist genau eine Zonenlöschung [S]. Zonen- und Hierarchie-Freigabe schließen sich in einer Zone aus [B]. Apple nennt eine Obergrenze für Zonen je Datenbank, aber keine Zahl [B]. Für einige Dutzend Listen halte ich das für unkritisch [S].
- **Ausstehende Änderungen sind ableitbar:** Eine Zeile ist zu senden, wenn ein Feld von `base_*` abweicht. Eine eigene Warteschlange entfällt [S]. Die App sucht solche Zeilen beim Start, bei jeder Rückkehr in den Vordergrund und bei jedem Aufwachen im Hintergrund und meldet sie der Engine. Grund: Die Engine speichert ihren Zustand nicht selbst und leert bei Kontowechsel ihre Liste [B].
- **Nach dem Senden** übernimmt `base_*` die Werte des gespeicherten Records, nicht die der aktuellen Zeile. Sonst ginge eine Änderung während des Sendens still verloren [S].
- `systemFields` enthält keine Feldwerte, deshalb eigene `base_*`-Spalten. `stateSerialization` kommt in dieselbe Transaktion wie die empfangenen Daten [B, Header-Vorgabe].
- **SVG als Textfeld**, mit Größengrenze (Vorschlag 16 KB). Ein Record darf ohne Assets 1 MB groß sein [B]. So entfällt der Umgang mit Asset-Dateien.
- **`articleKey` wird nicht abgeglichen.** Jedes Gerät leitet ihn aus dem Namen ab, sonst stünde der Artikelname im Klartext in iCloud. Der Hash in den Namen der Claim-Records lässt sich für bekannte Wörter erraten.
- **Fremde Records** unter bekanntem Namen: Der Artikel zieht höchstens dreimal auf eine neue ID um und gilt dann als „nicht abgeglichen“.
- **`encryptedValues`** für Name, Notiz und SVG. Das geht in privater und geteilter Datenbank [B]. Vor dem Produktionsschema festlegen, weil Felder dort bleiben.

### Merge-Regeln

| Feld | Nur eine Seite geändert | Beide geändert |
|---|---|---|
| Menge und Einheit, immer als Paar | Änderung gilt | gleiche Einheit: größerer Wert. Verschiedene: Serverpaar. Beides mit Hinweis auf den anderen Wert |
| Notiz | Änderung gilt | beide Texte, mit „ / “ verbunden |
| Name, Kategorie | Änderung gilt | Serverwert gilt, mit Hinweis |
| `round`, `checkedRound`, `deletedRound` | Maximum | Maximum |

- **Runden statt Ja/Nein:** Offen heißt, `checkedRound` und `deletedRound` liegen unter `round`. Abhaken setzt `checkedRound = round`, Löschen `deletedRound = round`, Zurückholen erhöht `round`.
- **Nutzen:** Hakt ein Gerät nach einer Woche offline die alte Milch ab, bleibt die inzwischen neu eingetragene Milch offen. Ein einfaches Bool würde sie still verschwinden lassen.
- **Löschen gegen Inhalt ändern:** Hat eine Seite gelöscht und die andere Menge, Notiz oder Name geändert, erhöht der Merge `round`. Der Artikel bleibt mit dem Hinweis „wurde gelöscht und gleichzeitig geändert“. Gegen bloßes Abhaken gewinnt die Löschung.
- **Unabhängig zurückgeholt:** Haben beide Seiten `round` erhöht, tragen verschiedene Wünsche dieselbe Nummer. Ist eine Seite noch offen und wäre das Ergebnis geschlossen, erhöht der Merge `round` um 1. Der Haken des einen schließt so nicht den ungesehenen Wunsch des anderen.
- **Abhaken gegen Menge ändern:** Hakt eine Seite ab, während die andere die Menge ändert, bleibt der Artikel abgehakt, mit Hinweis auf die andere Menge.
- **Unmögliche Serverwerte:** Zähler außerhalb 0 bis 1.000.000.000, Haken oder Löschung über `round` und unmögliche Mengen gelten als „auf dem Server unverändert“. `base_*` behält die rohen Werte, damit die Korrektur gesendet wird. An der Obergrenze lässt sich ein Artikel nicht mehr zurückholen, dann entsteht ein neuer.
- **Ablauf:** `serverRecordChanged` liefert Server-, Client- und Ausgangsversion, neu gespeichert wird auf dem Server-Record [B]. Dieselbe Merge-Funktion verarbeitet auch normal empfangene Änderungen.
- **Ältere Stände:** Ein empfangener Record, der älter als `base_*` ist, wird ignoriert (Vergleich über `modificationDate`).

### Tombstones

- Löschaufträge an CloudKit bestehen nur aus Record-IDs, ohne Änderungsmarke [B, API]. Eine harte Löschung könnte eine gleichzeitige Mengenänderung also ungesehen schlagen [S].
- Ein Vollabgleich liefert vorhandene Records. Zwischenzeitliche harte Löschungen wären dort nicht sicher erkennbar [S].
- **Kein Aufräumen in Version 1:** Erneutes Hinzufügen verwendet den alten Record weiter. Die Menge wächst nur mit der Zahl verschiedener Artikel.

### „Beide fügen Milch hinzu“

- **War Milch schon einmal auf der Liste**, holen beide denselben Record zurück. Es entsteht kein Duplikat. Das ist vermutlich der häufigste Fall [S]. Verschiedene Notizen landen dabei in einem Eintrag, beide Texte bleiben aber stehen. Ein bewusster zweiter Eintrag bekommt eine eigene ID.
- **War sie neu**, entstehen zwei Records mit gleichem `articleKey`. Die Oberfläche zeigt eine Kachel „Milch · 2 Einträge“. Abhaken gilt für alle sichtbaren Mitglieder, Zusammenlegen geschieht nur auf Antippen.
- **Deterministische IDs** würden das technische Duplikat verhindern, aber neue Fehler schaffen [S]:
  - Notiz und Menge haben keine gemeinsame Basis. Der Merge kann nicht erkennen, wer was geändert hat, und zwei verschiedene Wünsche werden ohne Rückfrage zu einem Eintrag.
  - Ein gewollter zweiter Eintrag ist unmöglich.
  - Nach dem Umbenennen passt die ID nicht mehr, neue Milch trifft auf den umbenannten Record.
  - Jede Änderung an der Normalisierung ändert die IDs.
- Automatisch summieren ist falsch: Zwei Personen, die fehlende Milch bemerken, wollen meist einen Liter.

### Claim für Bild und Kategorie

1. Lokalen Bestand nach `articleKey` prüfen, dann den Record in der Listen-Zone.
2. Neuen Record `img-<sha256(articleKey)>` mit `claimed` und zufälligem `claimToken` direkt speichern: `modifyRecords(saving:deleting:savePolicy: .ifServerRecordUnchanged)`, an der Engine vorbei. Eigentümer nutzen die private, Teilnehmende die geteilte Datenbank.
3. **Nur wer erfolgreich speichert, ruft das Modell auf.** Bei `serverRecordChanged` wartet das Gerät auf das Ergebnis.
4. Antwort zuerst lokal sichern, dann mit der Änderungsmarke des Claims hochladen.
5. Ein anderes Gerät darf erst übernehmen, wenn es selbst 10 Minuten lang dieselbe Änderungsmarke gesehen hat, gemessen als verstrichene Zeit statt nach Uhrzeit. Die Übernahme läuft wieder über die Änderungsmarke.

Zum Dienst selbst (Warteschlange, Limit, Schlüssel) siehe [schluessel.md](schluessel.md). Regeln für das Ergebnis:

- **Auch ein Nein ist ein Ergebnis.** Zweimal abgelehntes Bild oder „unklar“ wird als `done` gespeichert (`platzhalter` bzw. `unklar`), sonst bezahlte jedes Gerät noch einmal. `failed` steht nur für Störungen, die ein anderes Gerät lösen kann.
- **„Neu zeichnen“ und „Platzhalter behalten“ laufen ohne Claim.** Das alte Bild gilt weiter, bis das neue gespeichert ist; dann ersetzt es die höhere `generation`. Tippen zwei zugleich, zahlen beide.
- **Fremde Ergebnisse werden vor der Anzeige geprüft**, Bilder wie selbst erzeugte.

- Der Hash ist nötig, weil Record-Namen nur ASCII und höchstens 255 Zeichen erlauben [B].
- Ohne Netz kein Claim und kein Aufruf. Rein lokale Listen brauchen keinen Claim. Wer nur lesen darf, erzeugt nichts.
- **Restrisiko:** Eine zweite Zahlung ist möglich, wenn ein Gerät nach dem Bezahlen abstürzt oder länger als die Frist ohne Netz ist. Derselbe Artikel in zwei Listen verschiedener Personen wird zweimal erzeugt.

### Eigene Abteilungen

Bleibt ein Artikel nach Katalog, Regeln und Jev bei „Sonstiges“, wählt Claude eine Abteilung der Liste oder legt eine an (höchstens acht je Liste).

| Was | Wo | Neu in CloudKit |
|---|---|---|
| Claudes Antwort je Artikel | `Enrichment` „llm-“, Feld `category`, mit Claim wie „cat-“ | nichts |
| Abteilung: Name, Farbe, Platz | `Enrichment` „dep-“, als JSON im verschlüsselten Feld `svg` | nichts |
| Vom Nutzer einsortierter Artikel | `Item.ownCategory`, daneben `category = "other"` | **ein Textfeld** |

- **Warum ein neues Feld:** Eine ältere Version versteht eine fremde Kennung in `category` nicht und überschreibt sie beim nächsten Haken. Felder, die sie nicht kennt, lässt sie stehen. Sie zeigt den Artikel unter „Sonstiges“.
- **Gelesen wird `ownCategory` nur neben `category = "other"`.** Sortiert eine ältere Version um, gilt also ihre Wahl.
- **Warum kein eigener Record-Typ:** Claim, Hochladen, Vollabgleich und „Als eigene Liste behalten“ gelten für `Enrichment` schon. Ältere Versionen überspringen unbekannte Präfixe. Dass im Feld `svg` JSON steht, ist der Preis dafür.
- **„llm-“ statt „cat-“:** Ein fertiges „cat-“ wird nie neu beansprucht. Mit eigenem Record gilt der Claim auch für Artikel, zu denen Jev längst geantwortet hat.
- **Feste Kennung:** „dep-“ und der Hash des ersten Namens, ohne Groß/Klein, Leerzeichen und Umlaute. Legen zwei Geräte dieselbe zugleich an, treffen sie sich im selben Record, der zuerst gespeicherte gilt.
- **Artikel werden nie umgeschrieben.** Umbenennen ändert den Eintrag. Zusammenlegen und Löschen lassen ihn als Verweis (`into`) oder Grabstein stehen, deshalb legt Claude Gelöschtes nicht unter demselben Namen wieder an.
- **Beim Lesen entscheidet jedes Gerät gleich** (`ListDepartments`): Gleiche Namen sind eine Abteilung, eine feste geht vor. Entstehen durch Gleichzeitigkeit mehr als acht, zählen die älteren, dann die kleinere Kennung. Was ins Leere zeigt, fällt an Katalog und Regeln zurück, sonst an „Sonstiges“.
- **Änderung schlägt Anlage:** Claude legt mit Generation 1 an, jede Änderung des Nutzers zählt hoch, und die höhere gilt.
- **Zwei Nutzer ändern gleichzeitig:** Bei gleicher Generation gilt, was zuerst gespeichert war, ohne Hinweis. Artikel gehen dabei nicht verloren.
- **Schema seit 23.12.2026 in Produktion**, mit `Item.ownCategory`. Felder lassen sich dort nur noch ergänzen: neue erst in Development anlegen, in der CloudKit-Konsole übernehmen und danach den Build veröffentlichen. Prüfen mit `xcrun cktool export-schema`. In Development entstehen Felder erst beim ersten Schreiben, fehlende deshalb vorher von Hand ergänzen.

### Verlassen, Entfernen, Konto

| Ereignis | Verhalten |
|---|---|
| Teilnehmende verlassen die Liste | Zone-Share in der eigenen geteilten Datenbank löschen, die anderen behalten die Liste [B]. Vorher „Kopie behalten?“ fragen |
| Entfernt oder Liste gelöscht (`deleted`) | Liste wird schreibgeschützt, mit Hinweis und „Als eigene Liste behalten“. Ungesendete Änderungen stecken in der Kopie [S] |
| `purged`, `encryptedDataReset` | Lokal löschen und nicht neu senden, das verlangt der Header [B]. Mit Erklärung. Im Durchstich nicht prüfbar |
| Wiederbeitritt | Nach `accept` immer eigener Vollabgleich der Zone, wegen #566 [H] |
| Abmeldung von iCloud | Rein lokale Listen bleiben und gehen bei der nächsten Anmeldung in dieses Konto über. Kontodaten werden nach `accountID` getrennt und ausgeblendet, nie in ein anderes Konto geladen [S] |

Bei Abmeldung empfiehlt der Header, lokale Kontodaten zu löschen [B]. Ausblenden weicht davon ab, damit ungesendete Einträge nicht still verloren gehen. Das ist eine bewusste Entscheidung und sollte bestätigt werden.

**Abgelaufenes Token:** `changeTokenExpired` steht nicht auf der Liste der Fehler, die die Engine selbst behandelt [B]. Ob eine Woche dafür reicht, ist nirgends dokumentiert. Deshalb eigener Vollabgleich mit `recordZoneChanges(inZoneWith:since: nil)`: bei diesem Fehler, nach mehr als sieben Tagen Pause und nach jedem Beitritt. Fehlt dabei ein bekannter Artikel auf dem Server, wird er neu gesendet statt gelöscht, denn reguläre Löschungen sind Tombstones [S].

## Widget, Siri, Watch

**Mindestversion**

- `glassEffect` gibt es ab iOS 26 und watchOS 26 [B]. `CKSyncEngine` gibt es ab iOS 17 und watchOS 10 [B].
- iOS 27 läuft ab iPhone 11 und SE 2 [B]. Für iOS 26 wird ebenfalls iPhone 11 genannt [H]. iOS 27 schlösse also kaum Geräte aus, zwänge aber alle zum Update.
- Ein Intent mit `@available(iOS 27, *) allowedExecutionTargets` übersetzt bei Mindestziel 26 [B, getestet]. Der Vorteil kommt damit ohne höhere Mindestversion.

**Widget und App Intents**

- Datenbank in der App Group. Der Intent heißt `CheckEntryIntent` und trägt Artikel und Runde, nie „umschalten“, weil die Anzeige veraltet sein kann.
- Standardmäßig läuft der Intent im Widget-Prozess [B]. Dort: kurze Transaktion, fertig. Keine Engine, keine CloudKit-Berechtigung. Apple rät im SwiftData-Lab 2026 davon ab, Widgets syncen zu lassen, und empfiehlt einen führenden Prozess für Migrationen [B].
- Der Haken ist danach dauerhaft gespeichert. Die App findet ihn beim nächsten Suchlauf, weil die Zeile von `base_*` abweicht. Läuft sie gerade, meldet das Widget die Änderung per Darwin-Notification, denn GRDB bemerkt Schreibvorgänge anderer Prozesse nicht [B].
- Ab iOS 27 mit `.main`: Ausführung im App-Prozess [B], dort sofort `sendChanges()`. Ob iOS die App dafür zuverlässig im Hintergrund startet, ist zu testen.
- Je Datenbank darf in Produktion nur eine Engine laufen [B, Header].
- WAL-Modus und Wartezeit bei Sperren. GRDB nennt geteilte Datenbanken auf iOS „extremely difficult“ [B]. Deshalb nur kurze Schreibvorgänge und nur die App migriert.
- Gegen das Beenden mit `0xdead10cc`: in der App `beginBackgroundTask`, in der Extension `beginActivity` [B].
- Dateischutz `completeUntilFirstUserAuthentication`, damit das Sperrbildschirm-Widget lesen kann [S]. Bei gesperrtem Gerät sind Widget-Knöpfe inaktiv, bis entsperrt wird [B].
- Umgesetzt in `ListStore.withExisting`: Die Extension öffnet nur eine fertige Datenbank, sonst zeigt sie einen Hinweis. `performExpiringActivity` und GRDBs `observesSuspensionNotifications` geben Sperren vor dem Einfrieren frei, nur in der Extension.
- Speicher der Extension im Simulator (iOS 27.0, mittleres und großes Widget, 26 Artikel, auch getönt): 17 bis 18 MB, Spitze 21 MB [getestet]. Auf einem Gerät noch nicht gemessen.
- Offen: Die Listenwahl des Widgets kommt in der Simulator-Laufzeit 27.0 (24A5355p) als `nil` an, das Widget zeigt dann die zuletzt geöffnete Liste. Log: „ListEntity is not a registered AppEntity identifier“. Ein [Forenbeitrag](https://developer.apple.com/forums/thread/834793) meldet dasselbe für Xcode 27 Beta 1 [H], die Ursache ist hier nicht bewiesen. Auf einem Gerät prüfen.
- App-Kurzbefehle laufen nur mit Team-Signatur, `linkd` weist sonst die App ab. Die einzelnen Aktionen laufen in der Kurzbefehle-App auch ad hoc signiert im Simulator [getestet].
- Ein Satz wie „Milch und Eier auf die Einkaufsliste“ geht nicht in einem Zug: App-Kurzbefehle nehmen im Satz nur Entitäten und Aufzählungen an, keinen freien Text [B]. Siri fragt deshalb „Was brauchen wir?“.
- Änderungen anderer aktualisieren das Widget nur im Budget von typisch 40 bis 70 Aktualisierungen am Tag [B].

**Apple Watch**

- Die CloudKit-Header sind für beide Plattformen identisch. Zwei Engines samt geteilter Datenbank übersetzen für watchOS 26, auch als Extension [B, getestet].
- Apple bezeichnet Watch Connectivity als Ergänzung, nicht als Hauptquelle [B]. Version 1 kommt ohne aus.
- Netzweg: iPhone, dann bekanntes WLAN, dann Mobilfunk [B]. Eine Watch ohne Mobilfunk ist im Laden ohne iPhone meist offline. Abhaken klappt, die anderen sehen es später.
- Beim Öffnen `fetchChanges`, nach dem Abhaken `sendChanges`. Hintergrundzeit ist knapp und nicht garantiert [B].
- `UICloudSharingController` gibt es auf watchOS nicht [B]. Teilen und Verwalten bleiben auf dem iPhone. API-Schlüssel kommen nicht auf die Watch.

Umgesetzt, Stand 22.12.2026:

- `UIBackgroundModes: remote-notification` gilt auch auf watchOS, `WKBackgroundModes` kennt den Wert nicht [B, Doku].
- `beginBackgroundTask` fehlt auf watchOS. Beim Verlassen hält `performExpiringActivity` die App für den letzten Abgleich wach.
- Always-On zeigt die vorderste App üblicherweise zwei Minuten. Länger, bis zu einer Stunde, geht nur über Einstellungen → Allgemein → „Zurück zur Uhr“ [B, Doku]. `isFrontmostTimeoutExtended` ist seit watchOS 7 veraltet.
- Die Komplikation öffnet die Datenbank nicht. Die App legt die Zahl in der App Group ab.

## Standardliste „Einkauf“

- **Bleibt lokal, bis sie benutzt wird** (`list.isDefault`). Artikel, Umbenennen oder Teilen machen sie zu einer normalen Liste. Erst dann entsteht eine Zone.
- **Verschwindet unberührt**, sobald Listen aus iCloud eintreffen, in derselben Transaktion. Auch Abgehaktes und Gelöschtes zählt als Inhalt, eine solche Liste bleibt.
- **„iCloud hat keine Listen“ gilt erst**, wenn beide Datenbanken dieses Kontos abgeholt sind. Meldet die Engine die Anmeldung erst während des Abholens, zählt dieser Lauf nicht.
- **iPhone:** legt sie an, sobald das feststeht, der erste Abgleich scheitert, niemand angemeldet ist oder vier Sekunden vergangen sind.
- **Watch:** legt nie von selbst an. Sie bietet es erst an, wenn der erste Abgleich durch ist oder niemand angemeldet ist.

## Kleinster Durchstich

**Umfang:** Eine Ansicht mit einer Liste, Artikel hinzufügen, Menge ändern, abhaken, löschen, teilen. Dazu ein Protokoll der Sync-Ereignisse. Noch ohne Gestaltung, Widget und Watch.

**Technischer Weg**

0. Capabilities setzen: iCloud mit CloudKit, Push Notifications, Background Modes → Remote notifications. Die Engine verlangt CloudKit und Remote notifications [B]. Fehlen sie, wirkt Gerät B fälschlich so, als käme nichts an. Später gilt dasselbe für das Watch-Target.
1. Zone und Artikel über die private Engine senden.
2. `CKShare(recordZoneID:)` mit `publicPermission = .none` speichern.
3. `UICloudSharingController(share:container:)` zeigen, Rechte „privat“ und „Lesen/Schreiben“. Die Variante mit `preparationHandler` ist seit iOS 17 veraltet [B].
4. Annahme im Scene-Delegate an beiden Stellen: laufende App und Kaltstart [B]. `CKSharingSupported = true` in der `Info.plist`.
5. `accept`, dann Vollabgleich der Zone.

### Was du von Hand tun musst

1. **Freigeben:** Bundle-ID `dev.rubeen.<app>` und iCloud-Container `iCloud.dev.rubeen.<app>`. Nötig ist das bezahlte Apple Developer Program.
2. **Zwei iPhones** mit iOS 26 oder neuer und **zwei verschiedenen Apple-IDs**. Dein iPhone (27.3) ist bereit, der Entwicklermodus ist dort an. Der Simulator genügt nicht, er bekommt keine Push-Nachrichten.
3. **Auf beiden Geräten:** in iCloud angemeldet, iCloud Drive an, Mitteilungen für die App erlaubt.
4. **Zweites iPhone** mit deinem Mac verbinden und „Vertrauen“ antippen. Danach Einstellungen → Datenschutz & Sicherheit → Entwicklermodus einschalten, neu starten, bestätigen. Der Schalter erscheint erst nach dem Koppeln.
5. **App aus Xcode auf beide iPhones** installieren, beide mit deinem Team signiert. Xcode registriert das zweite Gerät dabei.
6. **Auf Gerät A** Liste anlegen, „Teilen“, Link per Nachrichten an die Apple-ID von B. **Auf Gerät B** den Link öffnen und annehmen. Die App muss dort schon installiert sein.
7. **Testfälle durchspielen**, je Fall ein Gerät im Flugmodus:
   - beide haken ab
   - löschen gegen Menge ändern
   - beide fügen Milch hinzu
   - verlassen und wieder beitreten
   - entfernen durch den Eigentümer
   - Engine-Zustand verwerfen (simuliert die Woche offline)
   - gleichzeitiger Claim mit Attrappe statt bezahltem Modell
8. **Für die spätere Watch-Stufe:** Entwicklermodus auf der Watch einschalten, er ist derzeit aus.

| Frage | Antwort |
|---|---|
| TestFlight? | **Nein.** TestFlight nutzt immer die Produktionsumgebung [B, Apple-Archiv] |
| Umgebung? | **Development auf beiden Geräten.** Eine Xcode-Version und eine TestFlight-Version sehen einander nicht. Wechselt ein Gerät, lädt `ListStore.move(to:)` seine eigenen Listen in der anderen Umgebung neu hoch |
| CloudKit-Dashboard? | Für den Durchstich nichts anlegen. Record-Typen entstehen in Development beim ersten Speichern [B]. Nur zum Nachsehen |
| Produktionsschema? | **Erst vor TestFlight und nur mit deiner Freigabe.** Typen und Felder lassen sich dort nicht mehr löschen [B]. Vorher in Development mindestens einmal teilen, damit der Share-Typ im Schema steht [H] |

## Offene Punkte

| Offen | Klärung |
|---|---|
| Speichern eines vorhandenen Record-Namens ohne Änderungsmarke ergibt `serverRecordChanged` (Grundlage des Claims) | erster Test im Durchstich |
| Development-Umgebung mit einer Apple-ID außerhalb des Teams. Apples Archiv spricht von Teammitgliedern, Apples Sharing-Beispiel nutzt zwei Konten aus Xcode | Durchstich, Schritt 6 |
| Verhalten der Engine bei abgelaufenem Token | nicht gezielt auslösbar, daher Ersatztest mit verworfenem Zustand |
| Startet iOS 27 die App für einen Widget-Intent mit `.main` im Hintergrund, auch nach Beenden durch Wischen? | Gerätetest in der Widget-Stufe |
| Wie schnell gleicht die Watch im Hintergrund ab? | Gerätetest, Series 7 ohne iPhone |
| Obergrenze für Zonen je Datenbank | keine Zahl gefunden |
| Verhalten nach Abmeldung (ausblenden statt löschen) | Entscheidung des Nutzers |

Nicht geprüft: kein Lauf gegen echtes CloudKit. Die Simulation prüft die Merge-Regeln für Menge mit Einheit, Notiz und Runden bei drei Geräten, nicht die Engine. Die Zufallsläufe belegen nur, dass alle Geräte denselben Stand erreichen. Dass nichts verloren geht, ist nur für die einzeln geprüften Fälle gezeigt.

## Quellen

**SDK** (Basis: `/Applications/Xcode.app/Contents/Developer/Platforms/`, dann `iPhoneOS.platform/Developer/SDKs/iPhoneOS.sdk/System/Library/Frameworks/` bzw. `WatchOS.platform/Developer/SDKs/WatchOS.sdk/System/Library/Frameworks/`)

- `CloudKit.framework/Headers/`: `CKSyncEngine.h`, `CKSyncEngineConfiguration.h`, `CKSyncEngineState.h`, `CKSyncEngineEvent.h`, `CKShare.h`, `CKError.h`, `CKModifyRecordsOperation.h`
- `CoreData.framework/Headers/`: `NSPersistentCloudKitContainer_Sharing.h`, `NSPersistentCloudKitContainerOptions.h`
- `SwiftData.framework/Modules/SwiftData.swiftmodule/arm64e-apple-ios.swiftinterface` (Zeilen 25–32), dazu die watchOS-Fassung
- `AppIntents.framework/Modules/AppIntents.swiftmodule/arm64e-apple-ios.swiftinterface` (`IntentExecutionTargets`)
- `SwiftUICore.framework/Modules/SwiftUICore.swiftmodule/arm64e-apple-ios.swiftinterface` (`glassEffect`)
- `UIKit.framework/Headers/UICloudSharingController.h`

**Apple-Doku und Videos**

- [CKSyncEngine](https://developer.apple.com/documentation/cloudkit/cksyncengine-5sie5) · [Shared Records](https://developer.apple.com/documentation/cloudkit/shared-records) · [ifServerRecordUnchanged](https://developer.apple.com/documentation/cloudkit/ckmodifyrecordsoperation/recordsavepolicy/ifserverrecordunchanged) · [CKRecord](https://developer.apple.com/documentation/cloudkit/ckrecord) · [CKRecord.ID](https://developer.apple.com/documentation/cloudkit/ckrecord/id) · [Encrypting User Data](https://developer.apple.com/documentation/cloudkit/encrypting-user-data)
- [Sharing CloudKit Data with Other iCloud Users](https://developer.apple.com/documentation/cloudkit/sharing-cloudkit-data-with-other-icloud-users) · [CKShare.Metadata](https://developer.apple.com/documentation/cloudkit/ckshare/metadata) · [Schema ausrollen](https://developer.apple.com/documentation/cloudkit/deploying-an-icloud-container-s-schema) · [Archiv: Designing for CloudKit](https://developer.apple.com/library/archive/documentation/General/Conceptual/iCloudDesignGuide/DesigningforCloudKit/DesigningforCloudKit.html)
- [Sharing Core Data objects](https://developer.apple.com/documentation/coredata/sharing-core-data-objects-between-icloud-users) · [Core-Data-Modell für CloudKit](https://developer.apple.com/documentation/coredata/creating-a-core-data-model-for-cloudkit) · [SwiftData-Sync](https://developer.apple.com/documentation/swiftdata/syncing-model-data-across-a-persons-devices)
- [Interaktive Widgets](https://developer.apple.com/documentation/widgetkit/adding-interactivity-to-widgets-and-live-activities) · [Widget-Budget](https://developer.apple.com/documentation/widgetkit/keeping-a-widget-up-to-date) · [allowedExecutionTargets](https://developer.apple.com/documentation/appintents/appintent/allowedexecutiontargets) · [SIGKILL / 0xdead10cc](https://developer.apple.com/documentation/xcode/sigkill)
- [watchOS-Inhalte aktuell halten](https://developer.apple.com/documentation/watchos-apps/keeping-your-watchos-app-s-content-up-to-date) · [Entwicklermodus](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device)
- [WWDC23: CKSyncEngine](https://developer.apple.com/videos/play/wwdc2023/10188/) · [Tech Talk: CloudKit Sharing](https://developer.apple.com/videos/play/tech-talks/10874/) · [WWDC19: Core Data mit CloudKit](https://developer.apple.com/videos/play/wwdc2019/202/) · [WWDC26: SwiftData Group Lab](https://developer.apple.com/videos/play/wwdc2026/8017/)
- [iOS 27, Geräte](https://www.apple.com/os/ios/) · [watchOS 27, Geräte](https://www.apple.com/os/watchos/)
- Beispiele: [CKSyncEngine](https://github.com/apple/sample-cloudkit-sync-engine) · [Zone Sharing](https://github.com/apple/sample-cloudkit-zonesharing)

**Bibliotheken**

- [SQLiteData](https://github.com/pointfreeco/sqlite-data), gelesen bei Commit `e72164c`: `Package.swift`, `Sources/SQLiteData/CloudKit/SyncEngine.swift` (Zeilen 1460–1580, 1742–1965, 2058–2170), Artikel `CloudKitSync.md` und `CloudKitSharing.md`
- [Releases](https://github.com/pointfreeco/sqlite-data/releases) · Issues [#566](https://github.com/pointfreeco/sqlite-data/issues/566), [#578](https://github.com/pointfreeco/sqlite-data/issues/578), [#584](https://github.com/pointfreeco/sqlite-data/issues/584), [#593](https://github.com/pointfreeco/sqlite-data/issues/593) · [PR #370](https://github.com/pointfreeco/sqlite-data/pull/370)
- [GRDB 7.12.1](https://github.com/groue/GRDB.swift) · [Sharing a Database](https://github.com/groue/GRDB.swift/blob/master/GRDB/Documentation.docc/DatabaseSharing.md)

**Nur als Suchzusammenfassung gesehen [H]:** Apple-Support zur iOS-26-Gerätebasis (HTTP 429), Forenbeitrag zum Share-Typ im Schema (Seite verlangt Prüfung auf Menschen).
