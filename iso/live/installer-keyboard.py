# The installer's page takes the keyboard from the language. If a language was chosen in the first
# window of the stick, the keyboard chosen there goes with it, for example German with English.
# Any other choice on the page stays as Fedora made it. Not through the kickstart's "keyboard":
# that would also fix the keyboard of the disk password, whatever is chosen later.
#   installer-keyboard.py <pyanaconda/modules/localization/localization.py>
import re
import sys
from pathlib import Path

OURS = '''

def avola_keyboards(language, chosen="/home/liveuser/.cache/avola-stick"):
    """The keyboard from the first window of Avola's stick, if it belongs to this language."""
    try:
        with open(chosen) as file:
            code, keyboard = file.read().split()
    except (OSError, ValueError):
        return []
    if code != language.split(".")[0]:
        return []
    layout, _, variant = keyboard.partition(":")
    return [f"{layout}({variant})" if variant else layout]
'''
page = Path(sys.argv[1])
text, count = re.subn(r"^(        layouts = )(get_locale_keyboards\(self\.language\))$", r"\1avola_keyboards(self.language) or \2",
                      page.read_text(), flags=re.M)
if count != 1:
    sys.exit(f"the installer has changed: {count} places for our keyboard")
page.write_text(text.rstrip("\n") + "\n" + OURS)
