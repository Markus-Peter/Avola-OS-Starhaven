"""For the test: a program that plays a video asks to keep the screen on, and lets go after some seconds."""
import sys
import time

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

bus = Gio.bus_get_sync(Gio.BusType.SESSION)


def call(method, args):
    return bus.call_sync("org.freedesktop.ScreenSaver", "/org/freedesktop/ScreenSaver",
                         "org.freedesktop.ScreenSaver", method, args, None, Gio.DBusCallFlags.NONE, -1, None)


cookie = call("Inhibit", GLib.Variant("(ss)", ("Boot check", "a video"))).unpack()[0]
time.sleep(float(sys.argv[1]))
call("UnInhibit", GLib.Variant("(u)", (cookie,)))
