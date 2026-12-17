"""Minimal MPRIS service for an isolated session bus."""

import sys
import time
from pathlib import Path

from gi.repository import Gio, GLib

name, status, *overrides = sys.argv[1:]
app = "org.mpris.MediaPlayer2"
player = app + ".Player"
path = "/org/mpris/MediaPlayer2"
bus = Gio.bus_get_sync(Gio.BusType.SESSION)
variant = GLib.Variant
stream = name == "Radio"
video = name == "Chromium"
identity, title = overrides or (name, "How To Be A Great Engineer" if video else "Live" if stream else "Night Drive")


def metadata(title):
    fields = {
        "mpris:trackid": variant("o", "/track/Fixture" if overrides else "/track/" + title.split()[0]),
        "xesam:artist": variant("as", ["Ryan Peterman" if video else "June Lake"]),
    }
    art = Path.home() / "cover.ppm"
    if art.exists():
        fields["mpris:artUrl"] = variant("s", art.as_uri())
    if title.endswith(".wav"):
        fields["xesam:url"] = variant("s", "file:///music/" + title.replace(" ", "%20"))
    else:
        fields["xesam:title"] = variant("s", title)
    if video:
        fields["mpris:length"] = variant("x", 4395_000_000)
    elif not stream:
        fields["mpris:length"] = variant("x", 240_000_000)
        fields["xesam:album"] = variant("s", "After Hours")
    return variant("a{sv}", fields)


properties = {
    "PlaybackStatus": variant("s", status),
    "Metadata": metadata(title),
    "Rate": variant("d", 1.0),
    "CanControl": variant("b", True),
    "CanPlay": variant("b", True),
    "CanPause": variant("b", True),
    "CanSeek": variant("b", not stream),
    "CanGoNext": variant("b", not stream and not video),
    "CanGoPrevious": variant("b", not stream and not video),
}
if video:
    properties["Position"] = variant("x", 3694_000_000)
    properties["MinimumRate"] = variant("d", 0.75)
    properties["MaximumRate"] = variant("d", 1.5)
elif not stream:
    properties["Position"] = variant("x", 83_000_000)
    properties["Shuffle"] = variant("b", False)
    properties["LoopStatus"] = variant("s", "None")


def call(connection, sender, object_path, interface, method, args, invocation):
    changes = {}
    if method in ("Play", "Pause", "Stop"):
        changes["PlaybackStatus"] = variant("s", {"Play": "Playing", "Pause": "Paused", "Stop": "Stopped"}[method])
    elif method in ("Previous", "Next"):
        changes["Metadata"] = metadata("Night Drive" if method == "Previous" else "Another Longer Song.wav")
    elif method == "SetPosition":
        properties["Position"] = variant("x", args[1])
        bus.emit_signal(None, path, player, "Seeked", variant("(x)", (args[1],)))
    if "PlaybackStatus" in changes:
        if (Path.home() / "cover.ppm").exists():
            changes["Metadata"] = metadata("Night Drive")
        if (Path.home() / "ignore-playback").exists():
            changes.clear()
        elif (Path.home() / "slow-playback").exists():
            time.sleep(0.6)
    with (Path.home() / "commands").open("a") as log:
        print(name, method, *args.unpack(), file=log)
    if changes:
        properties.update(changes)
        bus.emit_signal(None, path, "org.freedesktop.DBus.Properties", "PropertiesChanged",
                        variant("(sa{sv}as)", (player, changes, [])))
    invocation.return_value(None)


def set_property(connection, sender, object_path, interface, key, value):
    properties[key] = value
    with (Path.home() / "commands").open("a") as log:
        print(name, key, value.unpack(), file=log)
    bus.emit_signal(None, path, "org.freedesktop.DBus.Properties", "PropertiesChanged",
                    variant("(sa{sv}as)", (player, {key: value}, [])))
    return True


def export(interface, values, methods=""):
    fields = ""
    for key, value in values.items():
        access = "readwrite" if key in ("Rate", "Shuffle", "LoopStatus") else "read"
        fields += f'<property name="{key}" type="{value.get_type_string()}" access="{access}"/>'
    node = Gio.DBusNodeInfo.new_for_xml(f'<node><interface name="{interface}">{fields}{methods}</interface></node>')
    bus.register_object(path, node.interfaces[0], call, lambda *args: values[args[-1]], set_property)


export(app, {"Identity": variant("s", identity), "CanRaise": variant("b", video)}, '<method name="Raise"/>')
export(player, properties, """
    <method name="Play"/><method name="Pause"/><method name="Stop"/><method name="Next"/><method name="Previous"/>
    <method name="SetPosition"><arg type="o" direction="in"/><arg type="x" direction="in"/></method>
""")
Gio.bus_own_name_on_connection(bus, app + "." + name, Gio.BusNameOwnerFlags.NONE, None, None)
GLib.MainLoop().run()
