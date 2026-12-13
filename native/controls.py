"""Validate optional controls and resolve the gestures available to each widget."""

from shutil import which

from .schema import COLOR, mapping, require


POPUP = {"width", "height", "duration", "qml"}
SLIDER = {"field", "label", "unit", "min", "max", "step", "reverse_scroll", "set",
          "colors", "low_label", "high_label"}
GESTURES = {"left", "right", "middle", "scroll"}


def command(args, key):
    require(isinstance(args, list) and args and
            all(isinstance(s, str) and s and "\0" not in s for s in args),
            f"{key} must be a list of command arguments")


def value_control(settings, key, fields):
    mapping(settings, key, fields)
    for field in ("field", "label"):
        if field in settings:
            require(isinstance(settings[field], str), f"{key}.{field} must be text")
    require(settings.get("field", "").strip(), f"{key} needs a field from the status response")
    command(settings.get("set"), f"{key}.set")
    require("{value}" in settings["set"][1:], f"{key}.set needs a standalone {{value}} argument")


def validate_slider(slider, key):
    value_control(slider, key, SLIDER)
    for field in ("unit", "low_label", "high_label"):
        if field in slider:
            require(isinstance(slider[field], str), f"{key}.{field} must be text")
    low, high, step = slider.get("min"), slider.get("max"), slider.get("step", 1)
    require(all(type(v) is int and abs(v) <= 2**31 - 1 for v in (low, high, step))
            and low < high and step > 0 and (high - low) % step == 0,
            f"{key} needs integer min < max and a positive step that divides the range")
    require(type(slider.get("reverse_scroll", False)) is bool, f"{key}.reverse_scroll must be boolean")
    if "colors" in slider:
        colors = slider["colors"]
        require(isinstance(colors, list) and len(colors) == 3 and
                all(isinstance(c, str) and COLOR.fullmatch(c) for c in colors),
                f"{key}.colors needs three #RRGGBB colors")


def validate_selection(selection, key):
    value_control(selection, key, {"field", "label", "options", "set"})
    options = mapping(selection.get("options"), f"{key}.options")
    require(options and all(value.strip() and "\0" not in value and isinstance(label, str) and label.strip()
                            for value, label in options.items()),
            f"{key}.options must map text values to labels")


def controls(widget):
    name = widget["id"]
    audio = widget["source"] == "audio"
    if "slider" in widget:
        require(widget.get("status"), f"{name}.slider needs a status command")
        validate_slider(widget["slider"], f"{name}.slider")
    if "selection" in widget:
        require(widget.get("status"), f"{name}.selection needs a status command")
        validate_selection(widget["selection"], f"{name}.selection")
        require(widget["selection"]["field"] not in ("enabled", widget.get("slider", {}).get("field")),
                f"{name}.selection.field needs a distinct status field")
    if widget["source"] == "battery":
        widget["profile_command"] = (["omarchy-powerprofiles-set", "autodetect"] if which("omarchy-powerprofiles-set")
                                     else ["powerprofilesctl", "set"])
    if audio or widget["source"] == "battery":
        widget.setdefault("popup", {})
    if "popup" in widget:
        popup = mapping(widget["popup"], f"{name}.popup", POPUP)
        for field, low, high in (("width", 240, 800), ("height", 120, 900), ("duration", 0, 1000)):
            if field in popup:
                value = popup[field]
                require(type(value) is int and low <= value <= high,
                        f"{name}.popup.{field} must be {low}–{high}")
        if "qml" in popup:
            require(isinstance(popup["qml"], str) and "\0" not in popup["qml"] and popup["qml"].endswith(".qml"),
                    f"{name}.popup.qml must name a QML file")

    clicks = {"none"}
    if audio or "action" in widget:
        clicks.add("action")
    if "popup" in widget:
        clicks.add("popup")
    bindings = mapping(widget.get("interactions", {}), f"{name}.interactions", GESTURES)
    defaults = {}
    if "action" in clicks:
        defaults["left"] = "action"
    if "popup" in clicks:
        if audio or "action" not in clicks:
            defaults["left"] = "popup"
            if audio:
                defaults["right"] = "action"
        else:
            defaults["right"] = "popup"
    scroll = {"none"}
    if audio or "slider" in widget:
        scroll.add("adjust")
        defaults["scroll"] = "adjust"
    for gesture, binding in bindings.items():
        allowed = scroll if gesture == "scroll" else clicks
        require(isinstance(binding, str) and binding in allowed,
                f"{name}.interactions.{gesture} must be one of {', '.join(sorted(allowed))}")
    widget["interactions"] = {**defaults, **bindings}
