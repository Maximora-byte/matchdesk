"""Check Flutter Dart strings and the MatchDesk Chinese translation tables."""

import re
from collections.abc import Iterable
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
CJK = re.compile(r"[\u3400-\u9fff]")
DART_TOKEN = re.compile(
    r"(?P<comment>//[^\n]*|/\*[\s\S]*?\*/)|"
    r"(?P<raw>r)?(?P<quote>\"\"\"|'''|\"|')"
    r"(?P<literal>(?:(?(raw)(?!)|\\[\s\S])|(?!(?P=quote))[\s\S])*)(?P=quote)"
)
KEY_CALL = re.compile(
    r'''\b(?:tr|translate|widget\.translate)\(\s*(?:'([^'$\\]+)'|"([^"$\\]+)")\s*\)'''
)
LANG_ENTRY = re.compile(r'^\s*\(\s*"([^"\n]+)",\s*"((?:\\.|[^"\\])*)"', re.MULTILINE)
SCANNED_KEY_GLOBS = (
    "flutter/lib/desktop/widgets/privacy_screensaver_controls.dart",
    "flutter/lib/desktop/widgets/display4k_controls.dart",
    "flutter/lib/mobile/widgets/windows_pc_profile_card.dart",
    "flutter/lib/mobile/widgets/device_workspace/*.dart",
    "flutter/lib/mobile/widgets/matchdesk_*.dart",
    "flutter/lib/common/matchdesk_*.dart",
)
REQUIRED_KEYS = (
    "Remote desktop",
    "Full control and clipboard",
    "Stream",
    "Low latency and gamepad",
    "Files",
    "Send and receive",
    "Stream address",
    "Pair streaming",
    "Device details",
    "More actions",
    "Add device",
    "Edit device",
    "Remove device",
    "Device name",
    "Stream not set up",
    "Set up streaming",
    "Privacy required",
    "Device is offline",
    "No devices yet",
    "Pick a device from the list",
    "Switch to streaming",
    "Start Privacy Screensaver",
    "Privacy screensaver",
    "MatchDesk releases",
    "Could not read screensaver settings.",
    "Could not start the privacy screensaver.",
    "Could not change the screensaver image.",
    "Back",
    "Performance overlay",
    "Touch layout",
    "Reset",
    "Touch controls are hidden",
    "Host privacy confirmed",
)


def cjk_literal_lines(text: str) -> list[int]:
    lines = set()
    for token in DART_TOKEN.finditer(text):
        literal = token["literal"]
        if literal is None or not CJK.search(literal):
            continue
        first_line = 1 + text.count("\n", 0, token.start("literal"))
        lines.update(
            line_number
            for line_number, line in enumerate(literal.split("\n"), first_line)
            if CJK.search(line)
        )
    return sorted(lines)


def lang_keys(rs_text: str) -> set[str]:
    entries = dict(LANG_ENTRY.findall(rs_text))
    return {key for key, value in entries.items() if value.strip()}


def collect_call_keys(text: str) -> set[str]:
    code = DART_TOKEN.sub(lambda token: " " if token["comment"] else token[0], text)
    return {match[1] or match[2] for match in KEY_CALL.finditer(code)}


def missing_keys(keys: Iterable[str], rs_text: str) -> list[str]:
    return sorted(set(keys) - lang_keys(rs_text))


def main() -> int:
    violations = []
    for path in sorted(ROOT.glob("flutter/lib/**/*.dart")):
        for line in cjk_literal_lines(path.read_text(encoding="utf-8")):
            violations.append(f"{path.relative_to(ROOT).as_posix()}:{line}: CJK string literal")

    keys = set(REQUIRED_KEYS)
    for pattern in SCANNED_KEY_GLOBS:
        for path in ROOT.glob(pattern):
            keys.update(collect_call_keys(path.read_text(encoding="utf-8")))

    for locale in ("cn", "tw"):
        path = ROOT / "src" / "lang" / f"{locale}.rs"
        for key in missing_keys(keys, path.read_text(encoding="utf-8")):
            violations.append(f"{path.relative_to(ROOT).as_posix()}: Missing translation for {key!r}")

    if violations:
        print("\n".join(violations))
        return 1
    print(f"MatchDesk l10n passed ({len(keys)} keys in cn and tw).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
