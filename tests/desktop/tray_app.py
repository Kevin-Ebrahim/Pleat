"""Export a StatusNotifierItem and a small DBusMenu on the test session bus."""

import sys
from pathlib import Path

from gi.repository import Gio, GLib

name = sys.argv[1]
item = "org.kde.StatusNotifierItem"
watcher = "org.kde.StatusNotifierWatcher"
bus = Gio.bus_get_sync(Gio.BusType.SESSION)
v = GLib.Variant
props = {
    "Id": v("s", sys.argv[2] if len(sys.argv) > 2 else name), "Title": v("s", name),
    "Status": v("s", "NeedsAttention" if name == "Signal" else "Active"),
    "Category": v("s", "Communications"),
    "IconPixmap": v("a(iiay)", [(16, 16, bytes([255, 110, 179, 155]) * 256)]),
    "AttentionIconPixmap": v("a(iiay)", [(16, 16, bytes([255, 218, 154, 138]) * 256)]),
    "ItemIsMenu": v("b", name == "Files"), "Menu": v("o", "/Menu"),
    "ToolTip": v("(sa(iiay)ss)", ("", [], name, "" if name == "Music" else "Connected")),
}

if name == "Sonora":
    props["ToolTip"] = v("(sa(iiay)ss)", ("", [], name, "Brian Eno - Always Returning"))

if name == "Calendar":
    props["Title"] = v("s", "  ")
    props["ToolTip"] = v("(sa(iiay)ss)", ("", [], " Work calendar ", "<b>Sync paused</b> &amp; pending"))
    del props["IconPixmap"]

if name == "Sync":
    props["IconPixmap"] = v("a(iiay)", [(16, 16, bytes(16 * 16 * 4))])


def node(key, label, children=(), **extra):
    properties = {"label": v("s", label)}
    properties.update(extra)
    if children:
        properties["children-display"] = v("s", "submenu")
    return v("(ia{sv}av)", (key, properties, children))


mute_label = "Mute"
background = 1


def click(key):
    global mute_label, background
    if name == "Files" and key == 1:
        mute_label = "Unmute notifications for all shared folders" if mute_label == "Mute" else "Mute"
        return {"label": v("s", mute_label)}
    if name == "Mail" and key == 4:
        background = 1 - background
        return {"toggle-state": v("i", background)}
    if name == "Mail" and key == 5:
        loop.quit()


def call(connection, sender, path, interface, method, args, invocation):
    result = None
    if method == "GetLayout":
        more = node(2, "More", [node(3, "Details")])
        tree = more if args[0] == 2 else node(0, "", [node(1, mute_label), more])
        if name == "Sync":
            tree = node(0, "")
        if name == "Mail" and args[0] == 0:
            toggle = node(4, "Keep running after closing window",
                          **{"toggle-type": v("s", "checkmark"), "toggle-state": v("i", background)})
            separator = node(6, "", type=v("s", "separator"))
            tree = node(0, "", [node(1, "Mute"), more, toggle, separator, node(5, "Quit")])
        if name == "Calendar":
            settings = node(3, "Show\nsettings", **{"icon-name": v("s", "pleat-test-missing-icon")})
            tree = node(0, "", [node(1, "Open"), node(2, " "), settings]
                        + [node(i, f"Event {i}") for i in range(4, 104)])
        result = v.new_tuple(v("u", 1), tree)
        if name == "Calendar":
            # Deliver the layout after the navigation transition has finished.
            GLib.timeout_add(300, lambda: invocation.return_value(result))
            return
    elif method == "AboutToShow":
        result = v("(b)", (False,))
    else:
        with (Path.home() / "actions").open("a") as output:
            print(name, method, *args.unpack(), file=output)
        if method == "Activate":
            props["Status"] = v("s", "Active")
            bus.emit_signal(None, path, item, "NewStatus", v("(s)", ("Active",)))
        if method == "Event" and args[1] == "clicked":
            if change := click(args[0]):
                bus.emit_signal(None, path, interface, "ItemsPropertiesUpdated",
                                v("(a(ia{sv})a(ias))", ([(args[0], change)], [])))
    invocation.return_value(result)


def export(path, interface, properties, methods):
    fields = "".join(f'<property name="{key}" type="{value.get_type_string()}" access="read"/>'
                     for key, value in properties.items())
    for method, inputs, outputs in methods:
        args = "".join(f'<arg type="{t}" direction="in"/>' for t in inputs)
        args += "".join(f'<arg type="{t}" direction="out"/>' for t in outputs)
        fields += f'<method name="{method}">{args}</method>'
    xml = f'<node><interface name="{interface}">{fields}</interface></node>'
    node_info = Gio.DBusNodeInfo.new_for_xml(xml)
    bus.register_object(path, node_info.interfaces[0], call, lambda *args: properties[args[-1]], None)


def register(connection, service, owner):
    bus.call(watcher, "/StatusNotifierWatcher", watcher, "RegisterStatusNotifierItem",
             v("(s)", ("/StatusNotifierItem",)), None, Gio.DBusCallFlags.NONE, -1, None, None)


export("/StatusNotifierItem", item, props, [("Activate", "ii", ""), ("SecondaryActivate", "ii", "")])
export("/Menu", "com.canonical.dbusmenu", {}, [
    ("GetLayout", ["i", "i", "as"], ["u", "(ia{sv}av)"]),
    ("AboutToShow", "i", "b"), ("Event", "isvu", ""),
])
Gio.bus_watch_name_on_connection(bus, watcher, Gio.BusNameWatcherFlags.NONE, register, None)
loop = GLib.MainLoop()
loop.run()
