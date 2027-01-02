"""For the test: a program whose own "-" button is clicked after two seconds."""
import sys

import gi

gi.require_version("Gtk", "4.0")
from gi.repository import GLib, Gtk  # noqa: E402


def start(app):
    window = Gtk.ApplicationWindow(application=app, title=sys.argv[1])
    window.present()
    GLib.timeout_add(2000, lambda: window.minimize())


app = Gtk.Application(application_id="org.avola." + sys.argv[1])
app.connect("activate", start)
app.run()
