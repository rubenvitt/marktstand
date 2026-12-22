# Schlüssel und Kosten für Jev und Claude

Stand: 22.12.2026, Preise und Modelle an diesem Tag in der Doku der Anbieter geprüft.

## Warum die Schlüssel auf dem Gerät liegen dürfen

Für den Eigengebrauch gehört der Schlüssel der Person, die das iPhone in der Hand hält. Es gibt niemanden, vor dem er in der App versteckt werden müsste, und keinen Server, der ihn verlieren könnte.

- Er liegt im Schlüsselbund, nur auf diesem Gerät, nicht im iCloud-Schlüsselbund und nicht in einem Backup für ein anderes Gerät (`AfterFirstUnlockThisDeviceOnly`).
- Er verlässt das Gerät nur an `api.typesafe.ai` und `api.anthropic.com`. Weiterleitungen werden abgelehnt, die Sitzung hat weder Cache noch Cookies.
- Fehler und Protokoll enthalten nur Statuscodes, nie Schlüssel, Artikelnamen oder Antworten.
- Andere Mitglieder einer geteilten Liste brauchen keinen Schlüssel. Sie bekommen fertige Bilder und Abteilungen über iCloud.

Empfohlen: bei beiden Anbietern einen eigenen Schlüssel nur für Marktstand anlegen, bei Anthropic auf einen Arbeitsbereich beschränkt (sonst antwortet die Schnittstelle mit 400), und dort zusätzlich ein Ausgabenlimit setzen. Das Limit in der App ist eine Schätzung, das beim Anbieter gilt.

## Was für eine Veröffentlichung nötig wäre

Ein Schlüssel in der ausgelieferten App lässt sich auslesen, und Fremde nach einem eigenen Schlüssel zu fragen, taugt nicht für den App Store. Nötig wären:

1. ein kleiner eigener Server, der die Schlüssel hält und nur die zwei festen Anfragen (Abteilung, Bild) annimmt, nie freien Text als Prompt
2. App Attest, damit nur die echte App ihn nutzt, und ein Limit je Gerät und Tag auf dem Server
3. ein gemeinsamer Speicher fertiger Bilder, damit jeder Artikel nur einmal bezahlt wird
4. Datenschutzerklärung, Auftragsverarbeitung mit beiden Anbietern und die Angaben im App Store

In der App müssten sich dafür nur Host und Anmeldung in `SmartClient` ändern.

## Modelle und Preise

| Zweck | Modell | Preis je Million Token | Geschätzt |
|---|---|---|---|
| Abteilung | `jev-1.16.0`, feste Version, zugesagt bis mindestens 16.12.2028 | 0,042 USD Eingabe (bis 31.12.2026 die Hälfte), Ausgabe frei | 0,00003 USD je Artikel |
| Bild | `claude-haiku-5-5` | 0,10 USD Eingabe, 0,50 USD Ausgabe (Anfragen bis 100.000 Token) | 0,001 USD je Versuch, höchstens zwei Versuche |

Die Schätzung beruht auf der Größe unserer Anfragen, gemessen ist noch nichts. Quellen: [TypeSafe](https://docs.typesafe.ai), [Claude-Preise](https://platform.claude.com/docs/en/about-claude/pricing).

## Wie das Limit rechnet

- Vor jedem Aufruf wird der teuerste Fall gebucht (Bild 0,0054 USD), in derselben Transaktion wie die Prüfung. Die Antwort ersetzt ihn durch den echten Verbrauch. Stürzt die App dazwischen ab oder läuft die Zeit ab, bleibt der Höchstpreis stehen.
- Voreinstellung: 100 Aufrufe und 0,25 USD am Tag, eine geteilte Liste höchstens ein Drittel davon.
- Nach vier Aufrufen ohne Ergebnis, mit wachsendem Abstand, beginnt für einen Artikel kein neuer Durchlauf (ein zweiter Zeichenversuch kann daraus fünf machen). Danach bleibt er beim Platzhalter, bis jemand „Neu zeichnen“ wählt oder der Schlüssel neu gespeichert oder geprüft wird.
- 401 und 403 halten den Dienst an, bis ein Schlüssel gespeichert oder erfolgreich geprüft ist. 429 wartet mindestens so lange, wie der Anbieter verlangt.

## Offen, bis Schlüssel vorliegen

- Schwelle für Jev (`Jev.minimumProbability`, jetzt 0,67 nach der Anbieter-Doku): im Vergleichsbildschirm auswerten und festlegen. `docs/testliste-versiegelt.json` dafür nicht benutzen.
- Haiku gegen das Modell auf dem Gerät vergleichen, dabei `effort` `medium` gegen `low`.
