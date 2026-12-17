"""Keep colour interpolation in ColorFade and HoverFade on numeric properties."""

import re
from pathlib import Path


def check(path):
    source = re.sub(r"//[^\n]*|/\*.*?\*/", lambda m: "\n" * m[0].count("\n"), path.read_text(), flags=re.S)
    numeric = {"opacity", "scale", "width", "height", "x", "y", "rotation"}
    numeric.update(re.findall(r"\bproperty\s+(?:real|int|double)\s+(\w+)", source))
    for match in re.finditer(r"\bColorAnimation\b|\bHoverFade\s+on\s+([\w.]+)", source):
        if match[1] in numeric:
            continue
        line = source.count("\n", 0, match.start()) + 1
        yield f"{path}:{line}: use ColorFade for colours. HoverFade requires a numeric property."


errors = [message for path in sorted(Path("ui").rglob("*.qml"))
          if path != Path("ui/components/ColorFade.qml") for message in check(path)]
if errors:
    raise SystemExit("\n".join(errors))
