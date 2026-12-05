"""Run the portable MatchDesk checks from any working directory."""

import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def main() -> int:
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
    )
    for name, *arguments in checks:
        print(f"=== {name} ===", flush=True)
        result = subprocess.run([sys.executable, "-B", *arguments], cwd=ROOT)
        if result.returncode:
            return result.returncode
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
