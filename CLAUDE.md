# Marktstand

Befehle: siehe README. Vor jedem Commit mindestens `make kit-test`, bei App-Änderungen `make build`, bei `Mac`, `Shared` oder gemeinsamen App-Dateien auch `make mac-test`.

## Aufbau
- `Kit/Sources/MarktstandCore`: Fachlogik (Zerlegen, Suche, Katalog, Kategorien, SVG-Prüfung, Merge). Nur Foundation.
- `Kit/Sources/MarktstandStore`: SQLite (GRDB) und `CKSyncEngine`. Regeln in `docs/sync.md`.
- `Kit/Sources/MarktstandDesign`: SwiftUI-Bausteine nach `docs/design/design-system.md`.
- `Watch`, `WatchWidget`: App und Komplikation der Uhr. Eigene Datenbank, keine Schlüssel, erzeugt keine Bilder.
- `Widgets`: Home- und Sperrbildschirm. Liest und hakt ab, migriert und gleicht nie ab. `Shared` gehört zu App und Widgets.
- `Mac`: eigenständige Mac-App (`docs/mac.md`). Übernimmt aus `App` nur, was in `project.yml` steht. Unterschiede der Plattformen in `App/Platform.swift`.
- `App`: Bildschirme, Siri (`App/Intents`) und Plattform-Anbindung. Das `.xcodeproj` entsteht aus `project.yml`.

## Regeln
- Code Englisch, Oberfläche und Kommentare Deutsch mit echten Umlauten.
- Die lokale Datenbank ist die Wahrheit der Oberfläche. Kein Eintrag verschwindet still.
- Schlüssel (Jev, Anthropic) liegen nur im Schlüsselbund des Geräts, nie in Repo, Log oder geteilter Liste.
- Keine echten Namen, Einkaufslisten oder Schlüssel in Repo, Tests oder Screenshots.
- Neue Abhängigkeiten nur mit Begründung; bisher nur GRDB.
- Vorher fragen: laufende Kosten, CloudKit-Schema in Produktion, Veröffentlichung im App Store. CI-Builds gehen immer auch in die öffentliche TestFlight-Gruppe.
- Nicht in Version 1: Rezepte, mehrere Ladenreihenfolgen, Vorratsdaten, automatischer Preisabruf.
