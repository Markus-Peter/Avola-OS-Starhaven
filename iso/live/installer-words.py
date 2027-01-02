# Puts our sentence behind "Must be at least 3 characters" in the installer's packed page.
#   installer-words.py <index.js>
import json
import re
import sys
from pathlib import Path

WORDS = {
    "en": "With great power comes great responsibility.",
    "de": "Aus großer Macht folgt große Verantwortung.",
    "it": "Da un grande potere derivano grandi responsabilità.",
    "fr": "Un grand pouvoir implique de grandes responsabilités.",
    "es": "Un gran poder conlleva una gran responsabilidad.",
    "pt": "Com grandes poderes vêm grandes responsabilidades.",
    "hi": "बड़ी ताकत के साथ बड़ी ज़िम्मेदारी आती है।",
    "zh": "能力越大，责任越大。",
    "ru": "С большой силой приходит большая ответственность.",
}
page = Path(sys.argv[1])
ours = f'((t,l)=>". "+(t[l]||t.en))({json.dumps(WORDS)},(document.documentElement.lang||"en").slice(0,2))'
text, count = re.subn(r'\("Must be at least \$0 characters"\),([A-Za-z_$]+)\["min-length"\]\.v\)',
                      lambda m: f'{m[0]}+({m[1]}["min-length"].v<6?{ours}:"")', page.read_text())
if count != 1:
    sys.exit(f"the installer's page has changed: {count} places for our words")
page.write_text(text)
