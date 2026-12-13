"""Resolve YAML styling once, leaving live state and data matches to the widget."""

import math
import re

from .schema import mapping, require


SURFACE = {"background", "radius", "border_color", "border_width"}
ISLAND = SURFACE | {"gap", "padding"}
PAINT = SURFACE | {"color", "opacity"}
TYPE = {"font", "font_size", "font_weight", "letter_spacing"}
WIDGET = PAINT | TYPE | {"size", "show_label", "active_color", "padding", "gap", "states", "rules"}
POPUP_LIMITS = {"width": (240, 800), "height": (120, 900), "duration": (0, 1000)}
POPUP = SURFACE | {"color", "accent", "muted", "line", "font", "shadow_color", "shadow_blur",
                   "shadow_offset", *POPUP_LIMITS}
STATES = {"active", "hover", "open", "pressed", "failed"}
COLORS = {"color", "active_color", "border_color", "shadow_color", "accent", "line", "muted"}
LIMITS = {
    "opacity": (0, 1), "radius": (0, 64), "border_width": (0, 6),
    "size": (10, 28), "padding": (0, 48), "gap": (0, 48),
    "font_size": (9, 22), "font_weight": (1, 1000), "letter_spacing": (-1, 8),
    "height": (34, 64), "edge": (0, 128), "top": (0, 128),
    "shadow_blur": (0, 48), "shadow_offset": (-16, 16),
}
HEX = re.compile(r"#[0-9a-fA-F]{6}(?:[0-9a-fA-F]{2})?")
# Portable fallbacks for the named colours in Omarchy's colors.toml.
PALETTE = {"red": "#ef7777", "orange": "#ffa66a", "yellow": "#ffcd75", "green": "#93ca8b",
           "cyan": "#73cec9", "blue": "#89a4ff", "magenta": "#d591dd"}


def build_palette(options, imported, colors):
    result = PALETTE.copy()
    for key in result:
        if HEX.fullmatch(str(imported.get(key, ""))):
            result[key] = imported[key]
    for name, value in mapping(options, "theme.palette").items():
        require(re.fullmatch(r"[a-z][a-z0-9_-]*", name) and name not in colors and name != "transparent",
                f"theme.palette: invalid or reserved name {name!r}")
        require(isinstance(value, str) and HEX.fullmatch(value), f"theme.palette.{name} needs a hex color")
        result[name] = value
    return {**result, **colors, "transparent": "#00000000"}


def number(value):
    return (type(value) is int and abs(value) < 2**53) or (type(value) is float and math.isfinite(value))


def validate_match(match, path):
    require(mapping(match, path), f"{path} must have at least one condition")
    for name, test in match.items():
        key = f"{path}.{name}"
        require(name.strip(), f"{path} needs a field name")
        if isinstance(test, dict):
            require(mapping(test, key, {"lt", "lte", "gt", "gte"}), f"{key} needs a comparison")
            for op, value in test.items():
                require(number(value), f"{key}.{op} needs a number")
        else:
            require(type(test) in (str, bool) or number(test),
                    f"{key} needs a string, boolean, number or comparison")


def merge(*layers):
    # Each state inherits individual paint properties. Ordered rule lists
    # and gradients are replaced as a unit.
    result = {}
    for layer in layers:
        for key, value in layer.items():
            if key == "states":
                result[key] = merge(result.get(key, {}), value)
            elif key == "popup" or key in STATES:
                result[key] = {**result.get(key, {}), **value}
            else:
                result[key] = value
    return result


class StyleSheet:
    def __init__(self, layout, theme):
        self.theme = theme
        self.groups = {}
        self.presets = {}
        for name, settings in mapping(layout.get("styles", {}), "styles").items():
            require(name.strip(), "styles needs a nonempty style name")
            self.presets[name] = self.fields(settings, f"styles.{name}", WIDGET | {"popup"})
        self.defaults = self.layer(layout.get("defaults", {}), "defaults")
        self.bar = self.fields(layout.get("bar", {}), "bar",
                               SURFACE | {"height", "edge", "top", "gap", "clock", "workspaces"})
        self.surface = {k: v for k, v in self.bar.items() if k in SURFACE}
        for key in ("clock", "workspaces"):
            self.bar[key] = {**self.surface, **self.bar.get(key, {})}

    def island(self, options, path):
        defaults = self.layer(options.get("defaults", {}), f"{path}.defaults")
        for name in options["widgets"]:
            self.groups[name] = defaults
        overrides = {k: v for k, v in options.items() if k in ISLAND}
        return {**self.surface, **self.fields(overrides, path, ISLAND)}

    def color(self, value, path):
        require(isinstance(value, str), f"{path} needs a color")
        if HEX.fullmatch(value):
            return value
        require(value in self.theme["palette"], f"{path}: unknown color {value!r}")
        return self.theme["palette"][value]

    def fields(self, source, path, allowed, limits=LIMITS):
        result = {}
        for key, value in mapping(source, path, allowed).items():
            at = f"{path}.{key}"
            if key in limits:
                low, high = limits[key]
                numeric = (int, float) if key in ("opacity", "letter_spacing") else (int,)
                require(type(value) in numeric and low <= value <= high, f"{at} must be {low}–{high}")
            elif key in ("visible", "show_label"):
                require(type(value) is bool, f"{at} must be true or false")
            elif key == "indicator":
                require(value in ("numbers", "dots", "bars"), f"{at} needs numbers, dots or bars")
            elif key in COLORS:
                value = self.color(value, at)
            elif key == "background":
                if isinstance(value, list):
                    require(len(value) == 2, f"{at} needs two gradient colors")
                    value = [self.color(stop, at) for stop in value]
                else:
                    value = self.color(value, at)
            elif key == "font":
                require(isinstance(value, str) and value.strip(), f"{at} must name a font")
                if value == "system":
                    value = "monospace"
            elif key == "states":
                value = {state: self.fields(settings, f"{at}.{state}", PAINT)
                         for state, settings in mapping(value, at, STATES).items()}
            elif key == "rules":
                require(isinstance(value, list), f"{at} must be a list")
                value = [self.rule(rule, f"{at}[{i}]") for i, rule in enumerate(value)]
            elif key == "popup":
                value = self.fields(value, at, POPUP, LIMITS | POPUP_LIMITS)
            elif key in ("clock", "workspaces"):
                extra = {"gap", "active_color", "indicator"} if key == "workspaces" else set()
                value = self.fields(value, at, SURFACE | TYPE | {"color", "padding", "visible"} | extra)
            result[key] = value
        return result

    def rule(self, rule, path):
        mapping(rule, path, {"when", "set"})
        validate_match(rule.get("when"), f"{path}.when")
        paint = self.fields(rule.get("set"), f"{path}.set", PAINT)
        require(paint, f"{path}.set must change a style property")
        return {"when": rule["when"], "set": paint}

    def layer(self, settings, path):
        mapping(settings, path, WIDGET | {"style", "popup"})
        name = settings.get("style")
        if "style" in settings:
            require(isinstance(name, str) and name in self.presets, f"{path}.style: unknown style {name!r}")
        direct = {k: v for k, v in settings.items() if k != "style"}
        return merge(self.presets.get(name, {}), self.fields(direct, path, WIDGET | {"popup"}))

    def widget(self, name, definition, overrides):
        def extract(settings, path):
            layer = {k: v for k, v in settings.items() if k in WIDGET or k == "style"}
            if "popup" in settings:
                popup = mapping(settings["popup"], f"{path}.popup")
                layer["popup"] = {k: v for k, v in popup.items() if k in POPUP}
            return self.layer(layer, path)

        return merge(extract(definition, name), self.defaults, self.groups.get(name, {}),
                     extract(overrides, f"widgets.{name}"))
