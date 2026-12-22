# REWE-Preise in der Einkaufslisten-App (Stand 22.12.2026)

**Ergebnis:** Automatische REWE-Preise direkt vom iPhone sind derzeit nicht sauber machbar. **Version 1: selbst gemerkte Preise.** Rückfall: kein Preis, die Liste funktioniert unverändert.

## Belegt: Wege
| Weg | Umfang, Marktbezug | Aktualität; letzter Commit | Lizenz | Stabilität, Urteil |
|---|---|---|---|---|
| Shop-Web, Produktsuche | Sortiment; Preise erst nach [Marktwahl](https://github.com/Suiluj-B/rewe-grundpreis-sortierung) | live; Add-on 19.10.2026 | keine Freigabe gefunden | inoffiziell, Markup wechselt oft; rewe.de zeigt Challenge → nein |
| App-API ([rewerse](https://github.com/ByteSizedMarius/rewerse-engineering)) | Produkte, Angebote, Marktsuche | live; 29.09.2026 | Code MIT, Daten nicht | brach im März 2024 durch mTLS; braucht Zertifikat aus der REWE-App → nein |
| Angebotsseiten ([Scraper](https://github.com/cancel-cloud/rewe-offers-scraper)) | nur Angebote, je Markt | aktuelle Angebote; 24.07.2026 | keine angegeben | headless per WAF abgewiesen → nein |
| CSV [L480](https://github.com/L480/rewe-price-data), [Ablage](https://rewe.nicoo.org/) | ca. 19.400 Zeilen, EAN, Grammatur; je ein Markt in Bayern und Schleswig-Holstein | **neueste Datei 09.09.2025**; 12.12.2024 | Repo Apache-2.0 | eingeschlafen → nein |
| [Open Prices](https://prices.openfoodfacts.org) | 1.962 REWE-Preise; seit 22.06.2026: 763 Preise, 564 Produkte, 41 Filialen | laufend, Freiwillige; 22.12.2026 | [ODbL](https://openfoodfacts.github.io/open-prices/guides/data/): Quelle nennen, Share-alike | dokumentierte API; zulässig, aber zu dünn (315 der 763 aus Bielefeld) |

Open Food Facts liefert Produktdaten (EAN, Menge), Preise liegen in Open Prices. Eine offizielle REWE-Preis-API fand die Websuche nicht.

## Belegt: Abruftest
Zwei GET-Anfragen an REWE, User-Agent `price-research/0.1`: `shop.rewe.de/robots.txt` → 301; `www.rewe.de/shop/robots.txt` → **403, `cf-mitigated: challenge`**. Danach abgebrochen.

## Belegt: Bedingungen (keine Rechtsberatung; Archivkopien, Live-Fassung kann abweichen)
- [robots.txt, 03.05.2026](https://web.archive.org/web/20260503092852/https://www.rewe.de/robots.txt): „Disallow: /*?search=“, ebenso `merchant=` und `sorting=`. `/api/products` ist nicht genannt.
- [App-Bedingungen 6.1, 03.06.2026](https://web.archive.org/web/20260603163911/https://www.rewe.de/service/nutzungsbedingungen-app), nur für die REWE-App. **Eigengebrauch:** „ausschließlich zu privaten Zwecken“, aber auch dann ist „ein Kopieren, ein Extrahieren“ von Inhalten unzulässig. **Veröffentlichung:** Inhalte „gewerblich, kommerziell oder anderweitig geschäftsmäßig zu nutzen“ ist verboten.
- [Kontobedingungen, 03.06.2026](https://web.archive.org/web/20260603163911/https://www.rewe.de/service/nutzungsbedingungen-kundenkonto/): keine Scraping-Klausel gesehen (Haftungsteil am Ende nicht gelesen); bei Missbrauch droht Kontosperre (1.11). Lieferservice-AGB (23.10.2026): Stichwortsuche ohne Treffer.
- **App Store:** [Apple 5.2.2](https://developer.apple.com/app-store/review/guidelines/) verlangt für Inhalte Dritter, „specifically permitted“ zu sein, mit Nachweis auf Anfrage. Für REWE fehlt er.

## Vermutet oder ungeprüft
- Produkt-API, Marktsuche mit 10115 und Angebote wurden nicht abgerufen, auch nicht vom iPhone.
- `?search=` am Produkt-Endpunkt fällt wohl unter die robots-Regel.
- Rechtliches Risiko bei reinem Eigengebrauch wohl geringer; Datenbankrechte wären zu prüfen, auch bei der CSV.

## Version 1: gemerkte Preise
1. Schalter „Preise anzeigen“ in den Einstellungen, anfangs an. Aus heißt: nirgends ein Preis, die Daten bleiben. Kein Netzabruf.
2. Im Artikelblatt Preis, Packung und Datum. Gespeichert je `articleKey` in der eigenen Tabelle `price`, nur auf dem Gerät, nicht in iCloud und nicht an Jev oder Claude. Der letzte Preis gilt, ohne Verlauf.
3. „Milch 2 l“ bei 1,35 € je 1 l: aufrunden(2 ÷ 1) = 2 Packungen, **ca. 2,70 €**. Ohne Menge gilt eine Packung, mehrere Einträge desselben Artikels zählen zusammen. Auch lose Ware wird aufgerundet; wer es genauer will, trägt den Preis für 100 g ein. Passt die Einheit nicht, gilt der Artikel als ohne Preis.
4. Summe der offenen Artikel: „zusammen ca. 23,40 €“ oder „ca. 23,40 € für 14 von 18“. Älter als 60 Tage: „3 Monate alt“ unter dem Preis. In der dichten Stufe steht das nur im Artikelblatt, VoiceOver nennt es immer. Nie „aktueller REWE-Preis“.

**Später:** eigene REWE-eBons (PDF) lokal importieren, also echte Preise des eigenen Markts ([Parser als Beleg](https://github.com/webD97/rewe-ebon-parser), nicht getestet). Automatische Preise erst mit Erlaubnis von REWE.
