"""Common YAML rules for the layout, widget catalogue and live reload."""

import re

import yaml


COLOR = re.compile(r"#[0-9a-fA-F]{6}")


class LayoutLoader(yaml.SafeLoader):
    def construct_mapping(self, node, deep=False):
        seen = set()
        for key, _ in node.value:
            if key.tag == "tag:yaml.org,2002:merge":
                continue
            name = self.construct_object(key, deep=False)
            require(isinstance(name, str), f"line {key.start_mark.line + 1}: expected a text key")
            require(name not in seen, f"line {key.start_mark.line + 1}: duplicate key {name!r}")
            seen.add(name)
        return super().construct_mapping(node, deep)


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
        return mapping(yaml.load(path.read_text(), Loader=LayoutLoader), path)
    except (ValueError, yaml.YAMLError) as error:
        raise ValueError(f"{path}: {error}") from error
