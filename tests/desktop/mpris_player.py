"""Minimal MPRIS service for an isolated session bus."""

import sys
from pathlib import Path

from gi.repository import Gio, GLib

name, status = sys.argv[1:]
app = "org.mpris.MediaPlayer2"
player = app + ".Player"
path = "/org/mpris/MediaPlayer2"
bus = Gio.bus_get_sync(Gio.BusType.SESSION)
variant = GLib.Variant
stream = name == "Radio"


def metadata(title):
    fields = {
        "mpris:trackid": variant("o", "/track/" + title.split()[0]),
        "xesam:artist": variant("as", ["June Lake"]),
    }
    if title.endswith(".wav"):
        fields["xesam:url"] = variant("s", "file:///music/" + title.replace(" ", "%20"))
    else:
        fields["xesam:title"] = variant("s", title)
    if not stream:
        fields["mpris:length"] = variant("x", 240_000_000)
        fields["xesam:album"] = variant("s", "After Hours")
    return variant("a{sv}", fields)


properties = {
    "PlaybackStatus": variant("s", status),
    "Metadata": metadata("Night Drive" if not stream else "Live"),
    "Rate": variant("d", 1.0),
    "CanControl": variant("b", True),
    "CanPlay": variant("b", True),
    "CanPause": variant("b", True),
    "CanSeek": variant("b", not stream),
    "CanGoNext": variant("b", not stream),
    "CanGoPrevious": variant("b", not stream),
}
if not stream:
    properties["Position"] = variant("x", 83_000_000)


def call(connection, sender, object_path, interface, method, args, invocation):
    changes = {}
    if method in ("Play", "Pause"):
        changes["PlaybackStatus"] = variant("s", "Playing" if method == "Play" else "Paused")
    elif method in ("Previous", "Next"):
        changes["Metadata"] = metadata("Night Drive" if method == "Previous" else "Another Longer Song.wav")
    elif method == "SetPosition":
        properties["Position"] = variant("x", args[1])
        bus.emit_signal(None, path, player, "Seeked", variant("(x)", (args[1],)))
    with (Path.home() / "commands").open("a") as log:
        print(name, method, *args.unpack(), file=log)
    if changes:
        properties.update(changes)
        bus.emit_signal(None, path, "org.freedesktop.DBus.Properties", "PropertiesChanged",
                        variant("(sa{sv}as)", (player, changes, [])))
    invocation.return_value(None)


def export(interface, values, methods=""):
    fields = "".join(f'<property name="{k}" type="{v.get_type_string()}" access="read"/>'
                     for k, v in values.items())
    node = Gio.DBusNodeInfo.new_for_xml(f'<node><interface name="{interface}">{fields}{methods}</interface></node>')
    bus.register_object(path, node.interfaces[0], call, lambda *args: values[args[-1]], None)


export(app, {"Identity": variant("s", name)})
export(player, properties, """
    <method name="Play"/><method name="Pause"/><method name="Next"/><method name="Previous"/>
    <method name="SetPosition"><arg type="o" direction="in"/><arg type="x" direction="in"/></method>
""")
Gio.bus_own_name_on_connection(bus, app + "." + name, Gio.BusNameOwnerFlags.NONE, None, None)
GLib.MainLoop().run()
