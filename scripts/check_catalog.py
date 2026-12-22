#!/usr/bin/env python3
"""Prüft den Artikelkatalog und beide Testlisten. Endet mit 1, sobald etwas nicht stimmt."""
import json
import re
import sys
import unicodedata
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CORE = ROOT / "Kit/Sources/MarktstandCore"
UNITS = {"g", "kg", "ml", "l", "Stück", "Packung", "Dose", "Flasche", "Glas", "Becher",
         "Bund", "Rolle", "Beutel", "Tafel", "Kiste"}
REQUIRED = {"id", "name", "synonyms", "department"}
OPTIONAL = {"plural", "unit"}


def normalize(text):
    text = unicodedata.normalize("NFC", text).lower()
    for umlaut, plain in (("ä", "ae"), ("ö", "oe"), ("ü", "ue"), ("ß", "ss")):
        text = text.replace(umlaut, plain)
    text = "".join(c for c in unicodedata.normalize("NFD", text) if not unicodedata.combining(c))
    return re.sub(r"[\W_]+", "", text)


def is_text(value):
    return isinstance(value, str) and value != "" and value == unicodedata.normalize("NFC", value.strip())


def check_catalog(catalog, departments):
    """Liefert Fehler und alle Suchbegriffe (normalisiert → id)."""
    errors, terms, ids = [], {}, set()
    if set(catalog) != {"version", "items"} or catalog["version"] != 1:
        return ["Kopf: erwartet werden genau version (1) und items"], terms
    if not 650 <= len(catalog["items"]) <= 800:
        errors.append(f"{len(catalog['items'])} Artikel, erlaubt sind 650 bis 800")
    for item in catalog["items"]:
        label = item.get("id", item)
        if not REQUIRED <= set(item) <= REQUIRED | OPTIONAL:
            errors.append(f"{label}: falsche Felder {sorted(item)}")
            continue
        texts = [item["name"], *([item["plural"]] if "plural" in item else [])]
        if not isinstance(item["synonyms"], list) or not all(map(is_text, texts + item["synonyms"])):
            errors.append(f"{label}: Name, Plural oder Synonym ist leer, kein Text oder hat Leerraum am Rand")
            continue
        if not isinstance(label, str) or not re.fullmatch(r"[a-z0-9]+(-[a-z0-9]+)*", label):
            errors.append(f"{label}: id ist kein ASCII-kebab-case")
        if label in ids:
            errors.append(f"{label}: id doppelt")
        ids.add(label)
        if "unit" in item and item["unit"] not in UNITS:
            errors.append(f"{label}: unbekannte Einheit {item['unit']}")
        if item["department"] not in departments:
            errors.append(f"{label}: unbekannte Abteilung {item['department']}")
        for text in texts + item["synonyms"]:
            key = normalize(text)
            if key in terms:
                errors.append(f"{label}: „{text}“ steht schon bei {terms[key]}")
            terms[key] = label
    return errors, terms


def check_list(name, rows, departments):
    errors = [] if len(rows) == 100 else [f"{name}: {len(rows)} Zeilen statt 100"]
    seen = set()
    for row in rows:
        if set(row) != {"input", "department"} or not is_text(row["input"]):
            errors.append(f"{name}: falsche Zeile {row}")
            continue
        if row["department"] not in departments:
            errors.append(f"{name}: unbekannte Abteilung in {row}")
        if normalize(row["input"]) in seen:
            errors.append(f"{name}: „{row['input']}“ doppelt")
        seen.add(normalize(row["input"]))
    return errors


def main():
    def load(path):
        return json.loads(path.read_text(encoding="utf-8"))

    cases = re.search(r"^\s*case (\w+(?:, \w+)+)$", (CORE / "Department.swift").read_text(encoding="utf-8"), re.M)
    departments = cases[1].split(", ")
    catalog = load(CORE / "Resources/catalog.json")
    shopping = load(ROOT / "docs/testliste-einkauf.json")
    unknown = load(ROOT / "docs/testliste-unbekannt.json")

    errors, terms = check_catalog(catalog, departments)
    errors += check_list("testliste-einkauf", shopping, departments)
    errors += check_list("testliste-unbekannt", unknown, [*departments, "unklar"])
    for row in unknown:
        if normalize(row.get("input", "")) in terms:
            errors.append(f"testliste-unbekannt: „{row['input']}“ steht im Katalog bei {terms[normalize(row['input'])]}")

    counts = Counter(item.get("department") for item in catalog.get("items", []))
    for department in departments:
        print(f"{department:10} {counts[department]:4}")
    print(f"{'gesamt':10} {sum(counts.values()):4}, {len(terms)} Suchbegriffe")
    print("unklar in testliste-unbekannt:", sum(r.get("department") == "unklar" for r in unknown))
    for error in errors:
        print("FEHLER", error, file=sys.stderr)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
