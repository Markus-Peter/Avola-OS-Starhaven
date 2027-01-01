"""Files: "Open in Terminal" for a folder, and for the empty space in the open folder."""
import subprocess

from gi.repository import GObject, Nautilus

START = "/usr/share/avola/shell/default-terminal.sh"


class AvolaTerminal(GObject.GObject, Nautilus.MenuProvider):
    def _entry(self, name, folder):
        # Only real folders: nothing on phones or in the trash.
        where = folder.get_location().get_path()
        if not where:
            return []
        item = Nautilus.MenuItem(name=name, label="Open in Terminal")
        item.connect("activate", lambda _item: subprocess.Popen(["bash", START, where], start_new_session=True))
        return [item]

    def get_file_items(self, files):
        if len(files) != 1 or not files[0].is_directory():
            return []
        return self._entry("Avola::terminal_folder", files[0])

    def get_background_items(self, folder):
        return self._entry("Avola::terminal_here", folder)
