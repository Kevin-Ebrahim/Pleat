"""Turn widget icon choices into ordered render candidates for Quickshell."""

import configparser
import os
import re
from pathlib import Path

from .schema import require


APP_NAME = re.compile(r"\w[\w.+-]*")
ICON_ESCAPES = {"s": " ", "n": "\n", "t": "\t", "r": "\r", "\\": "\\"}


def watch_image(path, files):
    # A file watch follows the target. Replacing any link along the way
    # changes the entry in that link's parent directory instead.
    files.add(path)
    pending = list(reversed(path.parts))
    current = Path()
    links = 0
    while pending:
        part = pending.pop()
        if part == "..":
            current = current.parent
            continue
        candidate = current / part
        if not candidate.is_symlink():
            current = candidate
            continue
        files.add(current)
        links += 1
        if links > 40:  # Linux's symlink traversal limit, including loops.
            return
        pending.extend(reversed(candidate.readlink().parts))
    if links:
        files.add(current)


def image_url(path, files):
    try:
        watch_image(path, files)
        if path.is_file():
            info = path.stat()
            return path.as_uri() + f"?v={info.st_dev}-{info.st_ino}-{info.st_mtime_ns}-{info.st_ctime_ns}"
    except OSError:
        pass  # An unavailable asset should not prevent the widget from loading.
    return None


def desktop_entry(directory, name, files):
    entry = directory / f"{name}.desktop"
    files.add(entry)
    if entry.is_file():
        return entry

    # Desktop IDs flatten directory separators to hyphens. Try only
    # matching subdirectories, since a hyphen can also be part of a name.
    for dash in re.finditer("-", name):
        prefix = name[:dash.start()]
        if prefix in ("", ".", "..") or not (directory / prefix).is_dir():
            continue
        nested = desktop_entry(directory / prefix, name[dash.end():], files)
        if nested:
            return nested
    return None


def desktop_icon(name, home, files):
    directories = (os.getenv("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":")
    for directory in [home, *map(Path, directories)]:
        if not directory.is_absolute():
            continue
        entry = desktop_entry(directory / "applications", name, files)
        if not entry:
            continue
        # Desktop Exec lines can contain percent escapes. Only read the main icon.
        desktop = configparser.ConfigParser(interpolation=None, strict=False)
        try:
            desktop.read(entry, encoding="utf-8")
            icon = desktop.get("Desktop Entry", "Icon", fallback="")
            return re.sub(r"\\([sntr\\])", lambda m: ICON_ESCAPES[m[1]], icon)
        except (configparser.Error, UnicodeError):
            return None
    return None


def app_sources(name, files):
    home = Path(os.getenv("XDG_DATA_HOME") or Path.home() / ".local/share")
    state = Path(os.getenv("XDG_STATE_HOME") or Path.home() / ".local/state")
    files.add(state / "omarchy/current/icons.revision")

    # Omarchy links its recoloured SVGs into the user's hicolor directory.
    # Honour a personal replacement there before Qt's cached system lookup.
    apps = home / "icons/hicolor/scalable/apps"
    for icon in dict.fromkeys([desktop_icon(name, home, files), name]):
        if not icon or "\0" in icon:
            continue
        if icon.startswith("/"):
            yield image_url(Path(icon), files)
        elif APP_NAME.fullmatch(icon):
            yield image_url(apps / f"{icon}.svg", files)
            yield "app:" + icon


def sources(value, origin, files, key):
    require(isinstance(value, str) and value.strip() and not re.search(r"[\x00-\x1f\x7f]", value),
            f"{key} must be nonempty text")
    if value.startswith("app:"):
        name = value[4:].removesuffix(".desktop")
        require(APP_NAME.fullmatch(name), f"{key} needs an app name or desktop ID after app:")
        yield from app_sources(name, files)
    elif value.lower().endswith((".svg", ".png")) and "://" not in value:
        yield image_url((origin.parent / value).absolute(), files)
    else:
        require(len(value) == 1 or ("/" not in value and ":" not in value),
                f"{key} needs a glyph, app:name or local SVG or PNG path")
        yield value


def resolve_icons(spec, definition, overrides, path, layout, files):
    # Preserve the original strings for the catalogue and custom panels. A
    # layout override and a widget default can name files in different folders.
    for key in ("icon", "active_icon"):
        if key not in spec:
            continue
        label = f"{spec['id']}.{key}"
        choices = []
        if key in overrides:
            choices.extend(sources(overrides[key], layout, files, label))
        if key in definition:
            choices.extend(sources(definition[key], path, files, label))
        spec.setdefault("icons", {})[key] = list(dict.fromkeys(c for c in choices if c))
