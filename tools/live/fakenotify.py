"""A notification service for the private bus, plus a window that can take the focus.

Every call is logged to stdout. Commands on stdin, one per line:
  show   open a second window titled "other"
  click  click the newest notification (ActivationToken, then ActionInvoked)
"""
import sys
import time

import gi

gi.require_version("Gdk", "4.0")
gi.require_version("Gtk", "4.0")
from gi.repository import Gdk, Gio, GLib, Gtk  # noqa: E402

PATH = "/org/freedesktop/Notifications"
NAME = "org.freedesktop.Notifications"
XML = """<node><interface name="org.freedesktop.Notifications">
<method name="Notify"><arg direction="in" type="s"/><arg direction="in" type="u"/><arg direction="in" type="s"/>
<arg direction="in" type="s"/><arg direction="in" type="s"/><arg direction="in" type="as"/>
<arg direction="in" type="a{sv}"/><arg direction="in" type="i"/><arg direction="out" type="u"/></method>
<method name="CloseNotification"><arg direction="in" type="u"/></method>
<method name="GetCapabilities"><arg direction="out" type="as"/></method>
<method name="GetServerInformation"><arg direction="out" type="s"/><arg direction="out" type="s"/>
<arg direction="out" type="s"/><arg direction="out" type="s"/></method>
<signal name="ActionInvoked"><arg type="u"/><arg type="s"/></signal>
<signal name="ActivationToken"><arg type="u"/><arg type="s"/></signal>
<signal name="NotificationClosed"><arg type="u"/><arg type="u"/></signal></interface></node>"""

last = 0
bus = None
start = time.time()


def log(*parts):
    print("%.1f" % (time.time() - start), *parts, flush=True)


def signal(name, signature, *values):
    bus.emit_signal(None, PATH, NAME, name, GLib.Variant(signature, values))


def call(connection, sender, path, interface, method, args, invocation):
    global last
    v = args.unpack()
    if method == "Notify":
        last += 1
        log("NOTIFY", last, v[0], "|", v[3], "|", v[4], "|", v[5], "timeout=%d" % v[7])
        invocation.return_value(GLib.Variant("(u)", (last,)))
    elif method == "CloseNotification":
        log("CLOSE", v[0])
        invocation.return_value(None)
        signal("NotificationClosed", "(uu)", v[0], 3)
    elif method == "GetCapabilities":
        invocation.return_value(GLib.Variant("(as)", (["body", "actions", "body-markup"],)))
    else:
        invocation.return_value(GLib.Variant("(ssss)", ("fake", "pulse-live", "1", "1.2")))


def acquired(connection, name):
    global bus
    bus = connection
    connection.register_object(PATH, Gio.DBusNodeInfo.new_for_xml(XML).interfaces[0], call, None, None)


def command(source, condition):
    line = sys.stdin.readline()
    if not line:
        return False
    if line.strip() == "click":
        context = Gdk.Display.get_default().get_app_launch_context()
        token = context.get_startup_notify_id(None, [])
        log("CLICK", last, "token", bool(token))
        signal("ActivationToken", "(us)", last, token or "")
        signal("ActionInvoked", "(us)", last, "default")
        signal("NotificationClosed", "(uu)", last, 2)
    elif line.strip() == "show":
        window = Gtk.ApplicationWindow(application=app, title="other", default_width=300, default_height=200)
        window.set_child(Gtk.Button(label="x"))
        window.present()
    return True


Gio.bus_own_name(Gio.BusType.SESSION, NAME, 0, acquired, None, None)
GLib.io_add_watch(0, GLib.IO_IN, command)
app = Gtk.Application(application_id="test.pulse.other")
app.connect("activate", lambda a: a.hold())
app.run([])
