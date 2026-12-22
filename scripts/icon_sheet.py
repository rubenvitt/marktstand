"""Kontaktbogen aus Artikelbildern: icon_sheet.py <Ausgabe.png> <id>… (ohne ids: alle).

Zeigt jedes Bild groß auf der hellen Abteilungsfläche, dazu klein (40 pt) hell, dunkel und grau.
"""
import json, pathlib, re, subprocess, sys, tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
ICONS = ROOT / "Kit/Sources/MarktstandDesign/Resources/Icons"
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
SURFACE = {"produce": ("#A5D073", "#12291A"), "bakery": ("#F3BC66", "#2E1909"), "meat": ("#F28F7A", "#41120C"),
           "chilled": ("#A4D2EF", "#10283F"), "frozen": ("#CEEFF3", "#0A2C33"), "pantry": ("#CDBBEE", "#261C44"),
           "sweets": ("#EE96D6", "#3A1036"), "drinks": ("#7CCFBC", "#002D26"), "drugstore": ("#F6B0B5", "#3B1826"),
           "household": ("#90A9EB", "#17234F"), "pet": ("#BDB98C", "#1F210C"), "other": ("#C9C7CD", "#28272B")}
DARK = dict(p.split("/") for p in """#E8432E/#FA5A42 #B92A22/#CC463B #2E8B4F/#4DB36F #1B5E38/#30824D #FFD23F/#FFD84F
#F0A81E/#EFA521 #A8581F/#CF7E40 #6E3413/#AC5E2D #EFC394/#EBBB88 #D2935C/#C98A54 #FFFFFF/#F4F6F8 #CBDAE8/#B7C8D9
#2C62C4/#6091EA #1B4391/#4070CC #8E4FA8/#BD84D6""".split())

out, wanted = pathlib.Path(sys.argv[1]).resolve(), sys.argv[2:]
items = json.loads((ROOT / "Kit/Sources/MarktstandCore/Resources/catalog.json").read_text())["items"]
items = [i for i in items if (ICONS / f"{i['id']}.svg").exists() and (not wanted or i["id"] in wanted)]
cells = []
for item in items:
    svg = (ICONS / f"{item['id']}.svg").read_text()
    dark = re.sub(r"#[0-9A-Fa-f]{6}", lambda m: DARK.get(m[0].upper(), m[0]), svg)
    light_bg, dark_bg = SURFACE[item["department"]]
    cells.append(f'<div class=c style="background:{light_bg}"><div class=b>{svg}</div><div class=s>{svg}</div>'
                 f'<div class=s style="background:{dark_bg}">{dark}</div><div class=s style="filter:grayscale(1)">{svg}</div>'
                 f'<p>{item["id"]}</p></div>')
rows = -(-len(cells) // 8)
html = ('<meta charset=utf-8><style>*{margin:0;box-sizing:border-box}body{display:flex;flex-wrap:wrap}.c{width:200px;height:230px;'
        'padding:8px;font:13px sans-serif}.b svg{width:150px;height:150px;display:block;margin:auto}.s{display:inline-block;width:40px;'
        'height:40px;margin-right:6px}.s svg{width:40px;height:40px}</style>' + "".join(cells))
with tempfile.TemporaryDirectory() as tmp:
    page = pathlib.Path(tmp, "sheet.html"); page.write_text(html)
    subprocess.run([CHROME, "--headless=new", f"--user-data-dir={tmp}/profile", "--hide-scrollbars",
                    f"--window-size=1600,{rows * 230}", f"--screenshot={out}", page.as_uri()],
                   check=True, capture_output=True, timeout=60)
print(f"{len(cells)} Bilder: {out}")
