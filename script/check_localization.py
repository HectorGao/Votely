#!/usr/bin/env python3
"""Check English UI strings and both README files without launching the app."""
import json
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
EN = ROOT / "Resources/en.lproj"
CHINESE = re.compile(r"[\u3400-\u9fff，。；！？「」]")
LITERAL = re.compile(r'"((?:[^"\\]|\\.)*)"')
FORMAT = re.compile(r"%(?:\d+\$)?(?:ld|@|%)")
# These literals are used only for Chinese formatting or as a language endonym.
EXCEPTIONS = {
    "Design.swift": {"后天", r"\(parts.year!)年", r"\(year)\(parts.month!)月\(parts.day!)日"},
    "Localization.swift": {"简体中文"},
    "GuideCaptureView.swift": {"，然后", "，\n然后"},
    "ScheduleEditor.swift": {"，", "。"},
}


def catalog(path):
    data = subprocess.check_output(["plutil", "-convert", "json", "-o", "-", str(path)])
    entries = json.loads(data)
    if len(entries) != len(re.findall(r'^\s*"', path.read_text(), re.MULTILINE)):
        raise ValueError(f"Duplicate key or malformed line in {path.name}")
    for key, value in entries.items():
        if not value.strip() or CHINESE.search(value):
            raise ValueError(f"{path.name} needs an English translation for {key!r}")
        # Explicitly numbered arguments can change order. Other arguments cannot.
        tokens = FORMAT.findall(key)
        if all("$" in token for token in tokens):
            tokens_match = sorted(tokens) == sorted(FORMAT.findall(value))
        else:
            tokens_match = tokens == FORMAT.findall(value)
        if not tokens_match or (tokens and "%" in FORMAT.sub("", value)):
            raise ValueError(f"Check the format arguments for {key!r}")
    return entries


def check_source(table):
    for path in sorted((ROOT / "Sources").rglob("*.swift")):
        if path.stem.endswith(("Checks", "Smoke")):
            continue
        for line_number, line in enumerate(path.read_text().splitlines(), 1):
            if line.lstrip().startswith("//"):
                continue
            # Most core literals belong to the Mandarin parser, not the interface.
            if path.parent.name == "VotelyCore" and path.stem != "Board" and not any(
                mark in line for mark in ("uncertain(", "SpeechIssue(")
            ):
                continue
            for raw in LITERAL.findall(line):
                key = raw.replace(r"\n", "\n")
                if CHINESE.search(key) and key not in table and key not in EXCEPTIONS.get(path.name, set()):
                    raise ValueError(f"{path.name}:{line_number} missing English key {key!r}")


def check_readme(name):
    body = (ROOT / name).read_text()
    if name == "README.md" and CHINESE.search(body):
        raise ValueError("Chinese text in the English README")
    paths = set(re.findall(r'(?:src(?:set)?="|\()((?:docs/|README)[^")]+)', body))
    for path in paths:
        if not (ROOT / path).is_file():
            raise FileNotFoundError(path)
        if name == "README.md" and path.startswith("docs/screenshots/"):
            if path != "docs/screenshots/votely.png" and not path.startswith("docs/screenshots/en/"):
                raise ValueError(f"Use an English screenshot for {path}")
    print(f"{name} · {len(paths)} local links checked")


if __name__ == "__main__":
    labels = catalog(EN / "Localizable.strings")
    catalog(EN / "InfoPlist.strings")
    check_source(labels)
    print(f"English · {len(labels)} interface translations and permission descriptions checked")
    check_readme("README.md")
    check_readme("README.zh-CN.md")
