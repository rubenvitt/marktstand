# Marktstand

Auf dem Gerät heißt die App „Einkaufsliste“; Marktstand bleibt der Name von Repo, Targets und Bundle-ID.

Native Einkaufsliste für iPhone, Apple Watch und Mac: sofort, offline, ohne Werbung, geteilt über iCloud. Kein eigener Server.

Braucht iOS 26, für die Uhr watchOS 26, für den Mac macOS 26, und Xcode 27. Projektdatei erzeugen: `brew install xcodegen`, dann `make project`.

- `make kit-test` prüft die Logik ohne Simulator
- `make test` prüft alles im Simulator, auch den Abnahmeablauf (`AppUITests`)
- `make test DESTINATION="platform=iOS Simulator,name=<iPad>"` prüft das breite Layout (`WideTests`), auf dem iPhone werden diese Tests übersprungen
- `make watch-test` prüft die Watch-App, braucht einen angelegten Simulator „Apple Watch …“ (Laufzeit: `xcodebuild -downloadPlatform watchOS`)
- `make mac-build` und `make mac-test` bauen und prüfen die Mac-App, lokal signiert und ohne iCloud ([Mac](docs/mac.md))
- `testTypingPerformance` in `AppUITests` misst Tippen und Suche über Signposts, aussagekräftig nur auf einem Gerät
- `make device DEVICE=<Name>` baut signiert und installiert auf einem angeschlossenen iPhone

Entscheidungen: [Teilen und Abgleich](docs/sync.md), [Preise](docs/preise.md), [Mac](docs/mac.md), [Design-System](docs/design/design-system.md).
