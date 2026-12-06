"""Run the portable MatchDesk checks from any working directory."""

import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def check_moonlight_labels(patch: Path) -> bool:
    lines = patch.read_text(encoding="utf-8").splitlines()
    labels_header = "diff --git a/Limelight/Stream/MatchDeskLabels.h b/Limelight/Stream/MatchDeskLabels.h"
    has_labels_header = labels_header in lines
    if not has_labels_header:
        print(f"{patch.name}: missing Limelight/Stream/MatchDeskLabels.h")

    # Existing host picker and touch layout labels outside the toolbar label map.
    legacy_titles = {
        (
            "Limelight/ViewControllers/MainFrameViewController.m",
            'alertControllerWithTitle:@"Could Not Resume Stream"',
        ),
        (
            "Limelight/ViewControllers/MainFrameViewController.m",
            'alertControllerWithTitle:@"Could Not Reach Sunshine"',
        ),
        (
            "Limelight/ViewControllers/MainFrameViewController.m",
            'setTitle:@"Select New Host"',
        ),
        (
            "Limelight/ViewControllers/StreamFrameViewController.m",
            'actionWithTitle:@"Put movement controls on right"',
        ),
        (
            "Limelight/ViewControllers/StreamFrameViewController.m",
            'actionWithTitle:@"Swap A/B and X/Y"',
        ),
        (
            "Limelight/ViewControllers/StreamFrameViewController.m",
            'actionWithTitle:@"Move controls…"',
        ),
        (
            "Limelight/ViewControllers/StreamFrameViewController.m",
            "actionWithTitle:@\"Reset this game's controls\"",
        ),
    }
    title_literal = re.compile(
        r'(?:\b(?:setTitle|initWithTitle|actionWithTitle|alertControllerWithTitle)\s*:|'
        r'\b(?:title\.text|accessibilityLabel)\s*=)\s*@"[^"]*"'
    )
    current_path = ""
    passed = has_labels_header
    for index, line in enumerate(lines, 1):
        if line.startswith("+++ b/"):
            current_path = line.removeprefix("+++ b/").rstrip()
        if not line.startswith("+") or line.startswith("+++"):
            continue
        for match in title_literal.finditer(line):
            title = (current_path, match.group())
            if title in legacy_titles:
                legacy_titles.remove(title)
                continue
            print(f"{patch.name}:{index}: localize native stream title: {line}")
            passed = False
    return passed


def main() -> int:
    print("=== Moonlight stream labels ===", flush=True)
    if not check_moonlight_labels(ROOT / "flutter/ios/Runner/MoonlightEmbedded.patch"):
        return 1

    print("=== iPad embedded Moonlight SDL startup ===", flush=True)
    bridge = (ROOT / "flutter/ios/Runner/MoonlightBridge.m").read_text(encoding="utf-8")
    presentation = bridge.partition("+ (NSError *)presentFrom:")[2]
    startup, storyboard, _ = presentation.partition("[UIStoryboard storyboardWithName:")
    if not storyboard or not re.search(r"^\s*SDL_SetMainReady\(\);", startup, re.MULTILINE):
        print("The embedded Moonlight bridge must mark SDL ready before loading its storyboard.", file=sys.stderr)
        return 1

    checks = (
        ("Windows Moonlight packaging", "scripts/test-prepare-windows-moonlight.py"),
        ("Wake relay", "-m", "unittest", "discover", "-s", "packaging/wake-relay", "-v"),
        ("MatchDesk l10n unit", "-m", "unittest", "scripts/test_check_matchdesk_l10n.py", "-v"),
        ("MatchDesk l10n", "scripts/check-matchdesk-l10n.py"),
    )
    for name, *arguments in checks:
        print(f"=== {name} ===", flush=True)
        result = subprocess.run([sys.executable, "-B", *arguments], cwd=ROOT)
        if result.returncode:
            return result.returncode
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
