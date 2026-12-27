"""Check local links and runnable YAML in a Pleat checkout or extracted archive."""

import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from urllib.parse import unquote, urlsplit


def anchors(text):
    for heading in re.findall(r"^#+ (.+)", blocks.sub("", text), re.M):
        yield re.sub(r"[^\w -]", "", heading.lower()).replace(" ", "-")


# Inline links, reference definitions and the README's HTML images and badges.
links = re.compile(r'\]\(([^\s)]+)|^\[[^\]]+\]:\s+(\S+)|(?:href|src|srcset)="([^"]+)"', re.M)
blocks = re.compile(r"^```(\w*)\n(.*?)^```$", re.M | re.S)


def check_links(path, text):
    for match in re.finditer(r"(?<![\w/])(?:~/\.local/lib/pleat/)?(config/examples/[\w./-]+)", text):
        if not (root / match[1]).exists():
            yield match.start(), f"missing example: {match[0]}"

    prose = blocks.sub(lambda m: " " * len(m[0]), text)
    for match in links.finditer(prose):
        url = next(value for value in match.groups() if value)
        ref = urlsplit(url)
        if ref.scheme or ref.netloc:
            continue
        target = (path.parent / unquote(ref.path)).resolve() if ref.path else path
        if not target.is_relative_to(root) or not target.exists():
            yield match.start(), f"missing file or directory: {url}"
        elif ref.fragment and target.suffix == ".md" and unquote(ref.fragment) not in headings.get(target, set()):
            yield match.start(), f"missing heading: {url}"


def check_examples(path, text, examples):
    for match in blocks.finditer(text):
        language, yaml = match.groups()
        if language != "yaml":
            continue
        # The README adds an island to the user's first copy of the bundled layout.
        if path == root / "README.md" and yaml.lstrip().startswith("- "):
            layout = (root / "config/pleat.yaml").read_text()
            start = layout.index("islands:\n") + len("islands:\n")
            yaml = layout[:start] + yaml + layout[start:]
        # Partial overrides need the reader's own layout. Check complete examples only.
        if re.search(r"^(islands|imports):", yaml, re.M):
            command = ["check", "--profile", "base", "--config"]
        elif path.is_relative_to(root / "docs") and re.search(r"^icon:", yaml, re.M):
            command = ["widget", "check"]
        else:
            continue
        snippet = examples / "example.yaml"
        snippet.write_text(yaml)
        result = subprocess.run([root / "pleat", *command, snippet], capture_output=True, text=True)
        if result.returncode:
            yield match.start(), result.stderr.strip() or result.stdout.strip()


root = Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
files = [*root.glob("*.md"), *root.glob("docs/**/*.md"), *root.glob("config/skills/**/*.md")]
docs = {path: path.read_text() for path in files}
headings = {path: set(anchors(text)) for path, text in docs.items()}
errors = []
with tempfile.TemporaryDirectory() as directory:
    examples = shutil.copytree(root / "config/examples", Path(directory) / "examples")
    # The package manifest in the widget guide references its sibling component.
    shutil.copy(examples / "widgets/tally/Tally.qml", examples)
    for path, text in docs.items():
        for offset, message in [*check_links(path, text), *check_examples(path, text, examples)]:
            line = text.count("\n", 0, offset) + 1
            errors.append(f"{path.relative_to(root)}:{line}: {message}")
if errors:
    raise SystemExit("\n".join(errors))
