# Durchstich: Testprotokoll für zwei iPhones

Prüft das Teilen gegen echtes iCloud. Die Regeln stehen in [sync.md](sync.md). Ohne Netz laufen dieselben Fälle mit `make kit-test`.

**A** besitzt die Liste, **B** wird eingeladen. Beide Geräte brauchen verschiedene Apple-IDs, iCloud Drive und eine signierte Development-Version (`make device DEVICE=<Name>`), nie TestFlight gemischt mit Xcode.

- Das Protokoll in der App zeigt jedes Ereignis, nie Artikelnamen.
- Die durchgestrichene Wolke heißt: noch nicht gesendet.
- „Offline“ heißt Flugmodus an und WLAN aus.
- Kommt etwas nicht an: erst 30 Sekunden warten, dann „Jetzt abgleichen“ tippen und notieren, dass es nötig war.

## Vorbereitung

- [ ] App auf A starten. **Erwartet:** Protokoll zeigt „Privat: angemeldet“ und „Geteilt: angemeldet“. Oben steht nicht „Ohne iCloud“.
- [ ] App auf B starten. **Erwartet:** wie auf A.
- [ ] A legt „Testliste“ an, dazu Milch und Brot. **Erwartet:** sofort sichtbar, kurz danach verschwinden die Wolken, unter der Liste steht „In iCloud“.

## 1. Claim: Wird nur einmal bezahlt?

Zuerst testen: Darauf beruht der Schutz vor Doppelkäufen. Braucht die geteilte Liste aus Fall 2, sonst genügt ein zweites Gerät mit der Apple-ID von A.

- [ ] Auf beiden Geräten in derselben Liste denselben Artikel eintragen („Testbild 1“) und möglichst gleichzeitig „Claim testen“ tippen. **Erwartet:** genau ein Protokoll zeigt „Claim gewonnen“, das andere „Claim: anderes Gerät war schneller“.
- [ ] Nach zehn Sekunden auf dem anderen Gerät erneut tippen. **Erwartet:** „Ergebnis liegt vor“, im Protokoll kein zweites „Claim gewonnen“.
- [ ] Mit „Testbild 2“ und „Testbild 3“ wiederholen. **Erwartet:** jedes Mal genau ein Gewinner.
- [ ] Offline „Testbild 4“ tippen. **Erwartet:** „Claim fehlgeschlagen“, kein Gewinner.

**Gewinnen beide, hier abbrechen:** Dann stimmt die Annahme über `ifServerRecordUnchanged` nicht.

## 2. Teilen und annehmen

- [ ] A tippt „Teilen“ und schickt den Link an B. **Erwartet:** Der Teilen-Dialog erscheint, unter der Liste steht danach „Von dir geteilt“.
- [ ] B öffnet den Link bei **laufender** App. **Erwartet:** Protokoll „Einladung angenommen“, „Testliste“ erscheint mit Milch und Brot.
- [ ] A legt eine zweite Liste an und teilt sie. B **beendet die App durch Wischen** und öffnet dann den Link. **Erwartet:** App startet, Liste erscheint vollständig.
- [ ] A fügt Käse hinzu, beide Apps im Vordergrund. **Erwartet:** erscheint bei B ohne Tippen.
- [ ] A fügt Eier hinzu, bei B liegt die App im Hintergrund. **Erwartet:** beim Öffnen da.

## 3. Beide haken ab

- [ ] Beide offline, beide haken Milch ab, beide online. **Erwartet:** Milch ist auf beiden abgehakt, kein Hinweis.

## 4. Alter Haken gegen neuen Eintrag

- [ ] B offline und hakt Brot ab. A hakt Brot ab und fügt Brot neu hinzu. B online. **Erwartet:** Brot bleibt auf beiden offen.

## 5. Löschen gegen Menge ändern

- [ ] Beide offline. A löscht Käse, B erhöht die Menge auf 3. Erst A online, dann B. **Erwartet:** Käse bleibt auf beiden mit Menge 3. Mindestens ein Gerät zeigt „Wurde gelöscht und gleichzeitig geändert, darum steht es noch hier.“.
- [ ] Mit Eiern wiederholen, diesmal erst B online. **Erwartet:** gleich.

## 6. Beide fügen dasselbe hinzu

- [ ] Beide offline, beide fügen „Hafermilch“ hinzu (war noch nie auf der Liste). Beide online. **Erwartet:** zwei Einträge auf beiden Geräten.
- [ ] Milch abhaken und abgleichen. Beide offline, beide fügen „Milch“ hinzu. Beide online. **Erwartet:** ein offener Eintrag Milch.

## 7. Änderung während des Sendens

- [ ] A tippt bei Milch zehnmal schnell auf „+“. **Erwartet:** Beide zeigen am Ende dieselbe Menge, bei A verschwindet die Wolke, kein Hinweis.

## 8. Eine Woche offline (Ersatztest)

- [ ] B offline. B hakt Brot ab und fügt Tee hinzu. A fügt Salz hinzu.
- [ ] B tippt „Engine-Zustand verwerfen“, dann online und „Jetzt abgleichen“. **Erwartet:** Protokoll zeigt „Vollabgleich“, beide Listen sind gleich, Tee und Salz sind da, nichts doppelt.

## 9. Verlassen und wieder beitreten

- [ ] B tippt „Liste verlassen“ → „Ohne Kopie“. **Erwartet:** Liste ist bei B weg, bei A unverändert mit allen Artikeln.
- [ ] A fügt Reis hinzu, danach öffnet B den Link erneut. **Erwartet:** Liste ist vollständig zurück, auch alle alten Artikel.

## 10. Vom Besitzer entfernt

- [ ] B offline und fügt Kaffee hinzu. A entfernt B über „Teilen“. B online. **Erwartet:** „Kein Zugriff mehr“, die Liste ist schreibgeschützt, Kaffee steht noch darin.
- [ ] B tippt „Als eigene Liste behalten“. **Erwartet:** eigene Liste mit Kaffee, bei A erscheint nichts davon.

## 11. Abmelden

Nur mit einem Testkonto, das Abmelden betrifft das ganze Gerät.

- [ ] B offline, fügt Zucker hinzu, meldet sich von iCloud ab. **Erwartet:** iCloud-Listen sind ausgeblendet, die App läuft weiter.
- [ ] B meldet sich mit derselben Apple-ID an. **Erwartet:** Listen sind zurück, Zucker erscheint bei A.
- [ ] Ohne Anmeldung eine Liste anlegen, dann anmelden. **Erwartet:** Sie wechselt von „Nur auf diesem Gerät“ zu „In iCloud“.

## Ergebnis

| Datum | Geräte und iOS | Fälle bestanden | Abweichungen |
|---|---|---|---|
| | | | |
