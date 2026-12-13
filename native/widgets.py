"""One definition and override path for placed and unplaced widgets."""

import re

from .controls import command, controls
from .icons import resolve_icons
from .schema import COLOR, mapping, read, require


STYLE_FIELDS = {"color", "active_color", "size", "opacity"}
WIDGET_FIELDS = STYLE_FIELDS | {"source", "label", "icon", "fallback", "status", "action", "interval",
                                 "active_icon", "interactions", "slider", "selection", "popup"}


def check_style(widget, name):
    for key in ("color", "active_color"):
        if key in widget:
            require(COLOR.fullmatch(str(widget[key])), f"{name}.{key} needs a #RRGGBB color")
    size = widget.get("size", 18)
    require(type(size) is int and 10 <= size <= 28, f"{name}.size must be 10–28")
    opacity = widget.get("opacity", 1)
    require(type(opacity) in (int, float) and 0 <= opacity <= 1, f"{name}.opacity must be 0–1")


def resolve_widget(name, definition, overrides, defaults):
    mapping(definition, name, WIDGET_FIELDS)
    mapping(overrides, name, WIDGET_FIELDS - {"source"})
    widget = {**definition, **defaults, **overrides, "id": name}
    for key in ("popup", "slider", "selection", "interactions"):
        if key in overrides:
            base = mapping(definition.get(key, {}), f"{name}.{key}")
            widget[key] = {**base, **mapping(overrides[key], f"{name}.{key}")}
    source = widget.setdefault("source", "command")
    require(source in ("network", "battery", "audio", "command"), f"{name}: unknown source")
    for key in ("label", "icon", "active_icon", "fallback"):
        if key in widget:
            require(isinstance(widget[key], str), f"{name}.{key} must be text")
    check_style(widget, name)
    if source == "command":
        if "selection" in widget:
            widget.setdefault("popup", {})
        require(widget.get("icon") and ("action" in widget or "popup" in widget),
                f"{name} needs an icon and an action or popup")
        interval = widget.get("interval", 30)
        require(type(interval) is int and 1 <= interval <= 86400, f"{name}: invalid interval")
        for key in ("action", "status"):
            if key in widget:
                command(widget[key], f"{name}.{key}")
    else:
        require(not {"status", "action", "interval"}.intersection(widget),
                f"{name}: only command widgets take commands")
    controls(widget)
    return widget


class WidgetCatalog:
    def __init__(self, path, shipped, layout, files):
        self.directories = (path.parent / "widgets", shipped / "widgets")
        self.path = path
        self.files = files
        self.defaults = mapping(layout.get("defaults", {}), "defaults", STYLE_FIELDS)
        check_style(self.defaults, "defaults")
        self.overrides = mapping(layout.get("widgets", {}), "widgets")

    def definition(self, name):
        require(isinstance(name, str) and re.fullmatch("[a-z0-9][a-z0-9-]*", name),
                f"invalid widget ID {name!r}")
        for directory in self.directories:
            path = directory / f"{name}.yaml"
            # Keep watching higher-priority paths even when using the shipped definition.
            self.files.add(path)
            if path.is_file():
                return path
        raise ValueError(f"{name}: no definition at widgets/{name}.yaml")

    def resolve(self, name):
        path = self.definition(name)
        definition = read(path)
        overrides = self.overrides.get(name, {})
        try:
            spec = resolve_widget(name, definition, overrides, self.defaults)
            resolve_icons(spec, definition, overrides, path, self.path, self.files)
        except ValueError as error:
            context = f"{path} with overrides in {self.path}" if overrides else path
            raise ValueError(f"{context}: {error}") from error
        popup = spec.get("popup", {})
        if "qml" in popup:
            origin = self.path if "qml" in overrides.get("popup", {}) else path
            component = (origin.parent / popup["qml"]).absolute()
            self.files.add(component)
            require(component.is_file(), f"{name}: missing popup {component}")
            popup["qml"] = component.as_uri() + f"?v={component.stat().st_mtime_ns}"
        return path, spec

    def describe(self, placed):
        names = {p.stem for d in self.directories for p in d.glob("*.yaml") if not p.name.startswith(".")}
        for name in [*placed, *sorted(names.difference(placed))]:
            entry = {"id": name, "placed": name in placed}
            try:
                path, spec = self.resolve(name)
                entry.update(path=str(path), settings=spec)
            except (OSError, ValueError) as error:
                entry["error"] = str(error)
            yield entry
