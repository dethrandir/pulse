"""Minimal GTK4 window that logs every key press it receives (used to prove F12 reaches apps)."""
import sys

import gi

gi.require_version("Gdk", "4.0")
gi.require_version("Gtk", "4.0")
from gi.repository import Gdk, Gtk  # noqa: E402


def on_key(ctrl, keyval, keycode, state):
    print("KEY %s" % Gdk.keyval_name(keyval), flush=True)
    return True


def on_activate(app):
    win = Gtk.ApplicationWindow(application=app)
    win.set_title("KeySink")
    win.set_default_size(360, 220)
    win.set_child(Gtk.Label(label="KeySink"))
    ctrl = Gtk.EventControllerKey()
    ctrl.connect("key-pressed", on_key)
    win.add_controller(ctrl)
    win.present()


app = Gtk.Application(application_id="pulse.live.keysink")
app.connect("activate", on_activate)
app.run(None)
