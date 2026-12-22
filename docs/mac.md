# Mac

Eigenes macOS-Ziel `MarktstandMac` (macOS 26, SwiftUI, kein Catalyst), Bundle-ID wie auf dem iPhone. Die Listen kommen über denselben Abgleich, am Schema ändert sich nichts.

## Lokal bauen

`make mac-build` und `make mac-test` signieren ad hoc („Sign to Run Locally“), mit der Kennung `dev.rubeen.marktstand.local` und `Mac/Local.entitlements`. Das braucht weder Team noch Profil und berührt nie den Container der echten App. Ohne iCloud-Berechtigung stürzt `CKContainer` ab, deshalb fragt `Platform.canUseCloud` vorher die eigenen Entitlements. Die App läuft dann nur lokal.

Die Tests haben keinen Host: Sie starten die App nicht und öffnen nur Datenbanken im Speicher.

Von innen bedienen und fotografieren, ohne Bedienungshilfen (nur Debug, nur mit `-testStore`):

    build/Build/Products/Debug/Marktstand.app/Contents/MacOS/Marktstand -testStore Foto -resetStore YES -sample dicht -samplePrices YES \
      -appearance dark -windowSize 1280x860 -inspector YES -script "focus list; key right; dump; windows"

`scripts/mac-photos.sh` macht so alle Bilder unter `docs/design/app/mac-*.png`, bei entsperrtem Bildschirm. `windows` nennt die Fenster-ID für `screencapture -l`, `shot` gibt ein selbst gerendertes PNG in Base64 aus. Dem fehlen Glas und Seitenleiste.

## Keine App Group

Am Mac gibt es keine Widgets, also teilt niemand die Datenbank. Sie liegt im Container der Sandbox. Seit macOS 15 fragt das System nach, wenn eine App ohne passendes Profil auf einen Gruppencontainer zugreift.

Kommen Widgets dazu: `group.dev.rubeen.marktstand` ins Mac-Profil (`REGISTER_APP_GROUPS=YES`) und die Datenbank einmal umziehen. `<TeamID>.…` ginge ohne Profil, aber nur am Mac.

## Zum Signieren nötig

| Was | Wofür |
|---|---|
| macOS bei der App-ID `dev.rubeen.marktstand` und ein Mac-Profil | iCloud, Push und Schlüsselbund hängen am Profil |
| Container `iCloud.dev.rubeen.marktstand` und CloudKit | Abgleich |
| `com.apple.developer.aps-environment` | Pushes für `CKSyncEngine`. Am Mac heißt der Schlüssel anders als auf iOS (`aps-environment`), einen Background Mode gibt es nicht |
| Apple Distribution und Mac Installer Distribution | Archiv und `.pkg` für TestFlight |
| Plattform macOS in App Store Connect, eigener Schritt in der CI | TestFlight. Bisher baut die CI nur iOS |

Signiert bauen: Schema `MarktstandMac` in Xcode, ohne die Variablen aus dem Makefile.

## Nur signiert prüfbar

- Abgleich, Pushes, Einladungen teilen und annehmen (`NSSharingService`, `userDidAcceptCloudKitShareWith`)
- Schlüssel speichern: Der Data-Protection-Schlüsselbund verlangt eine App-Kennung aus dem Profil. Ad hoc meldet die App einen Fehler und weicht nicht auf den alten Schlüsselbund aus
- Hardened Runtime: Beim Signieren ad hoc schaltet Xcode sie ab

## Bewusst nicht dabei

Einkaufsmodus (gehört in die Hosentasche) und Widgets.
