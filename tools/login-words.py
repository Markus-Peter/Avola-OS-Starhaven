#!/usr/bin/python3
"""Brings the desktop's word book to the places that cannot read it themselves: the login screen
(words.js) and the entries of the app search (Name[de]=...). Run it after changing a translation:
login-words.py <folder of Avola-OS-Starhaven-Shell>"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LANG = Path(sys.argv[1]) / "shell/lang"
BOOKS = {f.stem: json.loads(f.read_text()) for f in sorted(LANG.glob("*.json"))}

login = ROOT / "system_files/usr/share/sddm/themes/avola-supernova"
code = (login / "Main.qml").read_text()
texts = re.findall(r'root\.t\("([^"]+)"\)', code) + re.findall(r'\["([A-Z][^"]+)", \d\]', code)
table = {lang: {t: book[t] for t in texts} for lang, book in BOOKS.items()}
(login / "words.js").write_text(
    "// Made by tools/login-words.py from the desktop's word book. Do not edit by hand.\n.pragma library\n"
    "var words = " + json.dumps(table, ensure_ascii=False, indent=1) + ";\n"
    "function t(text, language) {\n"
    "    var book = words[language] || words[Object.keys(words).find(k => k.split(\"_\")[0] === language.split(\"_\")[0])] || {};\n"
    "    return book[text] || text;\n}\n")

for entry in [*(ROOT / "system_files/usr/share/applications").glob("*.desktop"), ROOT / "iso/live/avola-install.desktop"]:
    out = []
    for line in entry.read_text().split("\n"):
        if re.match(r"(Name|GenericName|Comment)\[", line):
            continue
        out.append(line)
        m = re.match(r"(Name|GenericName|Comment)=(.+)", line)
        if m:
            out += [f"{m[1]}[{lang}]={book[m[2]]}" for lang, book in BOOKS.items() if m[2] in book]
    entry.write_text("\n".join(out))
