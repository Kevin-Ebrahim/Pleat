"""Resolve the prototype's small YAML vocabulary before creating a Wayland surface."""

import os
import re
import tomllib
from pathlib import Path

import yaml


DEFAULTS = Path(__file__).resolve().parents[1] / "config"
COLOR = re.compile(r"#[0-9a-fA-F]{6}")
WIDGET_FIELDS = {"source", "label", "icon", "fallback", "color", "active_color",
                 "size", "status", "action", "interval"}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def mapping(value, context, fields=None):
    require(isinstance(value, dict), f"{context} must be a mapping")
    if fields is not None:
        for key in value:
            require(key in fields, f"{context}: unknown option {key!r}")
    return value


def read(path):
    try:
        return mapping(yaml.safe_load(path.read_text()), path)
    except yaml.YAMLError as error:
        raise ValueError(f"{path}: {error}") from error


def theme(options):
    colors = {"paper": "#161516", "ink": "#cabcae", "muted": "#b8a593",
              "line": "#383537", "accent": "#89a4ff"}
    mapping(options, "theme", {"source", "font", "icons", *colors})
    source = options.get("source", "omarchy")
    require(source in ("omarchy", "custom"), "theme.source must be omarchy or custom")
    require(options.get("icons", "system") == "system", "theme.icons only supports system")
    if source == "omarchy":
        state = Path(os.getenv("XDG_STATE_HOME") or Path.home() / ".local/state")
        path = state / "omarchy/current/theme/colors.toml"
        if path.is_file():
            palette = tomllib.loads(path.read_text())
            tokens = {"paper": ("background",), "ink": ("bright_foreground", "foreground"),
                      "muted": ("foreground",), "line": ("selection", "color8"),
                      "accent": ("accent", "bright_blue", "color4")}
            for key, choices in tokens.items():
                for name in choices:
                    if COLOR.fullmatch(str(palette.get(name, ""))):
                        colors[key] = palette[name]
                        break
    for key in colors:
        if key in options:
            require(COLOR.fullmatch(str(options[key])), f"theme.{key} needs a #RRGGBB color")
            colors[key] = options[key]
    font = options.get("font", "system")
    require(isinstance(font, str) and font.strip(), "theme.font must name a font")
    return {**colors, "font": "monospace" if font == "system" else font}


def resolve_widget(name, definition, overrides):
    mapping(definition, name, WIDGET_FIELDS)
    mapping(overrides, name, WIDGET_FIELDS - {"source"})
    widget = {**definition, **overrides, "id": name}
    source = widget.setdefault("source", "command")
    require(source in ("network", "battery", "audio", "command"), f"{name}: unknown source")
    for key in ("label", "icon", "fallback"):
        if key in widget:
            require(isinstance(widget[key], str), f"{name}.{key} must be text")
    for key in ("color", "active_color"):
        if key in widget:
            require(COLOR.fullmatch(str(widget[key])), f"{name}.{key} needs a #RRGGBB color")
    size = widget.get("size", 18)
    require(type(size) is int and 10 <= size <= 28, f"{name}.size must be 10–28")
    if source == "command":
        require(widget.get("icon") and "action" in widget, f"{name} needs an icon and action")
        interval = widget.get("interval", 30)
        require(type(interval) is int and 1 <= interval <= 86400, f"{name}: invalid interval")
        for key in ("action", "status"):
            if key in widget:
                args = widget[key]
                require(isinstance(args, list) and args and all(isinstance(s, str) and s for s in args),
                        f"{name}.{key} must be a list of command arguments")
    else:
        require(not {"status", "action", "interval"}.intersection(widget),
                f"{name}: only command widgets take commands")
    return widget


def load(path):
    data = mapping(read(path), path, {"theme", "islands", "widgets", "reduced_motion"})
    islands = data.get("islands")
    require(isinstance(islands, list) and len(islands) == 1, "expected one system island")
    island = mapping(islands[0], "island", {"id", "position", "widgets"})
    require(island.get("position", "right") == "right", "system island must be on the right")
    names = island.get("widgets")
    require(isinstance(names, list) and names, "island.widgets must be a nonempty list")
    overrides = mapping(data.get("widgets", {}), "widgets")
    widgets = []
    for name in names:
        require(isinstance(name, str) and re.fullmatch("[a-z0-9][a-z0-9-]*", name),
                f"invalid widget ID {name!r}")
        require(names.count(name) == 1, f"duplicate widget {name}")
        relative = Path("widgets") / f"{name}.yaml"
        file = path.parent / relative
        if not file.exists():
            file = DEFAULTS / relative
        require(file.is_file(), f"{name}: no definition at {relative}")
        widgets.append(resolve_widget(name, read(file), overrides.get(name, {})))
    require(sum(w["source"] == "audio" for w in widgets) <= 1, "only one audio control is supported")
    reduced = data.get("reduced_motion", False)
    require(isinstance(reduced, bool), "reduced_motion must be true or false")
    return {"theme": theme(data.get("theme", {})), "widgets": widgets, "reduced": reduced}
