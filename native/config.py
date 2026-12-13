"""Build a validated snapshot and track the files needed for the next attempt."""

import os
import tomllib
from pathlib import Path

from .schema import COLOR, mapping, read, require
from .styles import ISLAND, StyleSheet, build_palette
from .widgets import WidgetCatalog


DEFAULTS = Path(__file__).resolve().parents[1] / "config"


def theme(options, files):
    colors = {"paper": "#161516", "ink": "#cabcae", "muted": "#b8a593",
              "line": "#383537", "accent": "#89a4ff"}
    mapping(options, "theme", {"source", "font", "icons", "palette", *colors})
    source = options.get("source", "omarchy")
    require(source in ("omarchy", "custom"), "theme.source must be omarchy or custom")
    require(options.get("icons", "system") == "system", "theme.icons only supports system")
    palette = {}
    if source == "omarchy":
        state = Path(os.getenv("XDG_STATE_HOME") or Path.home() / ".local/state")
        path = state / "omarchy/current/theme/colors.toml"
        files.add(path)
        if path.is_file():
            try:
                palette = tomllib.loads(path.read_text())
            except tomllib.TOMLDecodeError as error:
                raise ValueError(f"{path}: {error}") from error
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
    return {**colors, "palette": build_palette(options.get("palette", {}), palette, colors),
            "font": "monospace" if font == "system" else font}


# The dot distinguishes these built-in elements from user widget IDs.
ELEMENTS = {"bar.workspaces": "left", "bar.clock": "center"}


def placements(options, styles):
    require(isinstance(options, list), "islands must be a list")
    islands, names = [], []
    seen, ids = set(), set()
    for i, entry in enumerate(options):
        path = f"islands[{i}]"
        island = mapping(entry, path, {"id", "position", "shape", "widgets", "defaults", *ISLAND})
        key = island.get("id", f"island-{i + 1}")
        require(isinstance(key, str) and key.strip(), f"{path}.id must be a nonempty name")
        require(key not in ids, f"duplicate island ID {key!r}")
        ids.add(key)
        position = island.get("position", "right")
        shape = island.get("shape", "capsule")
        require(position in ("left", "center", "right"), f"{path}.position needs left, center or right")
        require(shape in ("capsule", "notch"), f"{path}.shape needs capsule or notch")
        widgets = island.get("widgets")
        require(isinstance(widgets, list) and widgets, f"{path}.widgets must be a nonempty list")
        for name in widgets:
            require(isinstance(name, str), f"invalid widget ID {name!r}")
            require(name not in seen, f"{path}: duplicate widget {name}")
            seen.add(name)
            if name not in ELEMENTS:
                names.append(name)
        islands.append(dict(id=key, position=position, shape=shape, widgets=widgets,
                            style=styles.island(island, path)))

    # Layouts written before explicit placement keep their standalone elements.
    implicit = []
    for name, position in ELEMENTS.items():
        skin = styles.bar[name.split(".")[1]]
        if not skin.get("visible", True):
            require(name not in seen, f"{name} is hidden but also placed in an island")
        elif name not in seen:
            require(name not in ids, f"duplicate island ID {name!r}")
            implicit.append(dict(id=name, position=position, shape="capsule", widgets=[name],
                                 style={**skin, "padding": 0}))
    require(implicit or islands, "layout needs at least one visible island")
    return implicit + islands, names


def layout(path, files):
    data = mapping(read(path), path, {"theme", "styles", "bar", "islands", "defaults", "widgets", "reduced_motion"})
    styles = StyleSheet(data, theme(data.get("theme", {}), files))
    data["islands"], names = placements(data.get("islands"), styles)
    return data, names, WidgetCatalog(path, DEFAULTS, data, files, styles)


def load(path, files=None):
    files = set() if files is None else files
    files.add(path)
    data, names, catalog = layout(path, files)
    widgets = [catalog.resolve(name)[1] for name in names]
    require(sum(w["source"] == "audio" for w in widgets) <= 1, "only one audio control is supported")
    reduced = data.get("reduced_motion", False)
    require(isinstance(reduced, bool), "reduced_motion must be true or false")
    styles = catalog.styles
    return {"theme": styles.theme, "bar": styles.bar, "islands": data["islands"],
            "widgets": widgets, "reduced": reduced}


def watch_path(path):
    # FileView can watch a missing file if its immediate parent already exists.
    while not path.parent.exists():
        path = path.parent
    return str(path)


def snapshot(path):
    files = set()
    result = {"path": str(path)}
    try:
        result["config"] = load(path, files)
    except (OSError, ValueError) as error:
        result["error"] = str(error)
    result["watch"] = sorted({watch_path(p) for p in files})
    return result
