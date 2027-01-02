"""A StatusNotifierWatcher host and dbusmenu client for the private session bus.

Logs every registration, icon/tooltip/menu signal, and property read to stdout.
Saves received IconPixmap PNGs and a light/dark comparison sheet when inspecting.

Commands on stdin, one per line:
  inspect <tag>   read SNI properties + dbusmenu layout and save icons for <tag>
  click           call StatusNotifierItem.Activate(0, 0)
  menu <id>       call AboutToShow(0) then Event(id, "clicked", "", 0)
  burst           open the menu 40 times without waiting: AboutToShow(0) and GetLayout at once
  quit            exit cleanly (used to test tray host restart)
"""
import json
import os
import sys
import time

import gi
from PIL import Image, ImageDraw

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

WATCHER_NAME = "org.kde.StatusNotifierWatcher"
WATCHER_PATH = "/StatusNotifierWatcher"
WATCHER_XML = """<node><interface name="org.kde.StatusNotifierWatcher">
<method name="RegisterStatusNotifierItem"><arg direction="in" type="s"/></method>
<method name="RegisterStatusNotifierHost"><arg direction="in" type="s"/></method>
<property name="RegisteredStatusNotifierItems" type="as" access="read"/>
<property name="IsStatusNotifierHostRegistered" type="b" access="read"/>
<property name="ProtocolVersion" type="i" access="read"/>
<signal name="StatusNotifierItemRegistered"><arg type="s"/></signal>
<signal name="StatusNotifierItemUnregistered"><arg type="s"/></signal>
<signal name="StatusNotifierHostRegistered"/>
</interface></node>"""

SNI_PATH = "/StatusNotifierItem"
SNI_IFACE = "org.kde.StatusNotifierItem"
MENU_PATH = "/MenuBar"
MENU_IFACE = "com.canonical.dbusmenu"

out_dir = sys.argv[1] if len(sys.argv) > 1 else "."
os.makedirs(out_dir, exist_ok=True)
start = time.time()
bus = None
loop = GLib.MainLoop()
items = []
last_service = None
last_sender = None
sub_ids = []


def log(*parts):
    print("%.2f" % (time.time() - start), *parts, flush=True)


def clear_subs():
    global sub_ids
    if bus is None:
        sub_ids = []
        return
    for sid in sub_ids:
        try:
            bus.signal_unsubscribe(sid)
        except Exception:
            pass
    sub_ids = []


def on_signal(connection, sender, path, iface, signal, params):
    if signal in ("NewIcon", "NewToolTip", "NewTitle", "NewStatus", "LayoutUpdated"):
        log("SIGNAL", iface, signal, params.unpack() if params else ())


def subscribe(service):
    clear_subs()
    for iface, sig in [
        (SNI_IFACE, "NewIcon"),
        (SNI_IFACE, "NewToolTip"),
        (SNI_IFACE, "NewStatus"),
        (MENU_IFACE, "LayoutUpdated"),
    ]:
        sub_ids.append(
            bus.signal_subscribe(
                service, iface, sig, None, None, Gio.DBusSignalFlags.NONE, on_signal
            )
        )


def watcher_call(connection, sender, path, interface, method, args, invocation):
    global last_service, last_sender
    if method == "RegisterStatusNotifierItem":
        service = args.unpack()[0]
        if service not in items:
            items.append(service)
        last_service = service
        last_sender = sender
        subscribe(service)
        log("REGISTERED", service, "sender=%s" % sender)
        invocation.return_value(None)
        connection.emit_signal(
            None,
            WATCHER_PATH,
            WATCHER_NAME,
            "StatusNotifierItemRegistered",
            GLib.Variant("(s)", (service,)),
        )
    elif method == "RegisterStatusNotifierHost":
        log("HOST_REGISTERED", args.unpack()[0])
        invocation.return_value(None)
    else:
        invocation.return_dbus_error("org.freedesktop.DBus.Error.UnknownMethod", method)


def watcher_prop(connection, sender, path, interface, prop):
    if prop == "RegisteredStatusNotifierItems":
        return GLib.Variant("as", items)
    if prop == "IsStatusNotifierHostRegistered":
        return GLib.Variant("b", True)
    if prop == "ProtocolVersion":
        return GLib.Variant("i", 0)
    return None


def name_owner_changed(connection, sender, path, iface, signal, params):
    name, old_owner, new_owner = params.unpack()
    if name in items and not new_owner:
        items.remove(name)
        log("UNREGISTERED", name)


def save_pixmaps(tag, pixmaps):
    saved = {}
    for w, h, argb in pixmaps:
        if len(argb) != w * h * 4 or w <= 0 or h <= 0:
            log("BAD_PIXMAP", tag, w, h, len(argb))
            continue
        rgba = bytearray(w * h * 4)
        for i in range(w * h):
            a = argb[i * 4]
            r = argb[i * 4 + 1]
            g = argb[i * 4 + 2]
            b = argb[i * 4 + 3]
            rgba[i * 4] = r
            rgba[i * 4 + 1] = g
            rgba[i * 4 + 2] = b
            rgba[i * 4 + 3] = a
        img = Image.frombytes("RGBA", (w, h), bytes(rgba))
        path = os.path.join(out_dir, "icon-%s-%d.png" % (tag, w))
        img.save(path)
        saved[w] = img
    if saved:
        # Build a comparison strip: real size + 8x zoom on both light and dark panel colors.
        bgs = [("light", (240, 240, 242, 255)), ("dark", (30, 30, 34, 255))]
        sizes = sorted(saved.keys())
        col_w = 290
        row_h = 84
        canvas = Image.new("RGBA", (len(sizes) * col_w + 16, len(bgs) * row_h + 16), (128, 128, 128, 255))
        draw = ImageDraw.Draw(canvas)
        for r_idx, (bg_name, bg_col) in enumerate(bgs):
            y0 = 8 + r_idx * row_h
            draw.rectangle([8, y0, canvas.width - 8, y0 + row_h - 8], fill=bg_col)
            for c_idx, sz in enumerate(sizes):
                im = saved[sz]
                x0 = 16 + c_idx * col_w
                # 1x real size
                canvas.alpha_composite(im, (x0, y0 + (row_h - 8 - sz) // 2))
                # 4x zoom (or capped at 64px)
                z = min(64, sz * 4)
                big = im.resize((z, z), Image.NEAREST)
                canvas.alpha_composite(big, (x0 + 48, y0 + (row_h - 8 - z) // 2))
                fg = (30, 30, 30, 255) if bg_name == "light" else (225, 225, 225, 255)
                draw.text((x0 + 124, y0 + 28), "%s %s %dx%d" % (tag, bg_name, sz, sz), fill=fg)
        sheet = os.path.join(out_dir, "icon-%s-sheet.png" % tag)
        canvas.save(sheet)
        log("ICON_SAVED", tag, sizes, sheet)


def inspect(tag):
    if not last_service:
        log("INSPECT_FAIL", tag, "no registered item")
        return
    try:
        props_v = bus.call_sync(
            last_service,
            SNI_PATH,
            "org.freedesktop.DBus.Properties",
            "GetAll",
            GLib.Variant("(s)", (SNI_IFACE,)),
            None,
            Gio.DBusCallFlags.NONE,
            2000,
            None,
        )
        props = props_v.unpack()[0]
        pixmaps = props.get("IconPixmap", [])
        save_pixmaps(tag, pixmaps)
        summary = {
            "Category": props.get("Category"),
            "Id": props.get("Id"),
            "Title": props.get("Title"),
            "Status": props.get("Status"),
            "IconName": props.get("IconName"),
            "Menu": props.get("Menu"),
            "ItemIsMenu": props.get("ItemIsMenu"),
            "ToolTip": (props.get("ToolTip") or ("", [], "", ""))[2:4],
            "PixmapSizes": [p[0] for p in pixmaps],
        }
        log("SNI", tag, json.dumps(summary, ensure_ascii=False))

        layout_v = bus.call_sync(
            last_service,
            MENU_PATH,
            MENU_IFACE,
            "GetLayout",
            GLib.Variant("(iias)", (0, -1, [])),
            None,
            Gio.DBusCallFlags.NONE,
            2000,
            None,
        )
        rev, root = layout_v.unpack()
        root_id, root_props, children = root
        menu_items = []
        for cid, cprops, _ckids in children:
            menu_items.append({"id": cid, "props": cprops})
        log("MENU", tag, "rev=%d" % rev, json.dumps(menu_items, ensure_ascii=False))
    except Exception as exc:
        log("INSPECT_ERR", tag, repr(exc))


def do_click():
    if not last_service:
        log("CLICK_FAIL", "no registered item")
        return
    try:
        bus.call_sync(
            last_service,
            SNI_PATH,
            SNI_IFACE,
            "Activate",
            GLib.Variant("(ii)", (0, 0)),
            None,
            Gio.DBusCallFlags.NONE,
            2000,
            None,
        )
        log("ACTIVATE_OK", last_service)
    except Exception as exc:
        log("ACTIVATE_ERR", repr(exc))


def do_menu(item_id):
    if not last_service:
        log("MENU_FAIL", "no registered item")
        return
    try:
        about_v = bus.call_sync(
            last_service,
            MENU_PATH,
            MENU_IFACE,
            "AboutToShow",
            GLib.Variant("(i)", (0,)),
            None,
            Gio.DBusCallFlags.NONE,
            2000,
            None,
        )
        log("ABOUT_TO_SHOW", about_v.unpack()[0])
        bus.call_sync(
            last_service,
            MENU_PATH,
            MENU_IFACE,
            "Event",
            GLib.Variant("(isvu)", (item_id, "clicked", GLib.Variant("s", ""), 0)),
            None,
            Gio.DBusCallFlags.NONE,
            2000,
            None,
        )
        log("MENU_EVENT_OK", item_id)
    except Exception as exc:
        log("MENU_EVENT_ERR", repr(exc))


def do_burst():
    if not last_service:
        log("BURST_FAIL", "no registered item")
        return
    wait = GLib.MainLoop()
    got = []

    def answered(conn, result, what):
        try:
            conn.call_finish(result)
            got.append("ok")
        except GLib.Error as exc:
            got.append(what + ": " + exc.message)
        if len(got) == 2:
            wait.quit()

    for n in range(40):
        got.clear()
        for what, args in (("AboutToShow", GLib.Variant("(i)", (0,))), ("GetLayout", GLib.Variant("(iias)", (0, -1, [])))):
            bus.call(last_service, MENU_PATH, MENU_IFACE, what, args, None, Gio.DBusCallFlags.NONE, 400, None, answered, what)
            # Lands the second call at a different point of answering the first.
            bus.flush_sync(None)
            time.sleep(n * 0.00005)
        wait.run()
        if got != ["ok", "ok"]:
            log("BURST_FAIL", got)
            return
        time.sleep(0.03)
    log("BURST_OK")


def command(source, condition):
    line = sys.stdin.readline()
    if not line:
        return False
    parts = line.strip().split()
    if not parts:
        return True
    cmd = parts[0]
    if cmd == "inspect" and len(parts) >= 2:
        inspect(parts[1])
    elif cmd == "click":
        do_click()
    elif cmd == "menu" and len(parts) >= 2:
        do_menu(int(parts[1]))
    elif cmd == "burst":
        do_burst()
    elif cmd == "quit":
        log("WATCHER_QUIT")
        loop.quit()
        return False
    return True


def on_bus_acquired(connection, name):
    global bus
    bus = connection
    info = Gio.DBusNodeInfo.new_for_xml(WATCHER_XML).interfaces[0]
    connection.register_object(WATCHER_PATH, info, watcher_call, watcher_prop, None)
    connection.signal_subscribe(
        "org.freedesktop.DBus",
        "org.freedesktop.DBus",
        "NameOwnerChanged",
        "/org/freedesktop/DBus",
        None,
        Gio.DBusSignalFlags.NONE,
        name_owner_changed,
    )


def on_name_acquired(connection, name):
    log("WATCHER_READY", name)


def on_name_lost(connection, name):
    log("WATCHER_LOST", name)
    loop.quit()


GLib.io_add_watch(sys.stdin.fileno(), GLib.IO_IN | GLib.IO_HUP, command)
Gio.bus_own_name(
    Gio.BusType.SESSION,
    WATCHER_NAME,
    Gio.BusNameOwnerFlags.ALLOW_REPLACEMENT | Gio.BusNameOwnerFlags.REPLACE,
    on_bus_acquired,
    on_name_acquired,
    on_name_lost,
)
loop.run()
