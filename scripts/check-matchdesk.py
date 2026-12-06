"""Run the portable MatchDesk checks from any working directory."""

import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def main() -> int:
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
