#!/usr/bin/env python3
"""Inspect or change the Xorg greeter setting on Ubuntu Desktop."""

import argparse
import os
from pathlib import Path
import re
import stat
import tempfile


CONFIG = Path("/etc/gdm3/custom.conf")
SECTION = re.compile(r"^\s*\[([^\]]+)\]\s*$")
WAYLAND = re.compile(r"^(\s*WaylandEnable\s*=\s*)(.*)$")


def change_to_xorg(config):
    """Return (already configured, updated text), preserving other sections."""
    lines = config.splitlines(keepends=True)
    sections = [
        (index, match[1])
        for index, line in enumerate(lines)
        if (match := SECTION.fullmatch(line.rstrip("\r\n")))
    ]
    daemon_sections = [
        (offset, index)
        for offset, (index, name) in enumerate(sections)
        if name == "daemon"
    ]
    if len(daemon_sections) != 1:
        raise ValueError("Expected exactly one [daemon] section in GDM configuration.")
    offset, start = daemon_sections[0]
    end = sections[offset + 1][0] if offset + 1 < len(sections) else len(lines)
    keys = [
        (index, match)
        for index in range(start + 1, end)
        if (match := WAYLAND.fullmatch(lines[index].rstrip("\r\n")))
    ]
    if len(keys) > 1:
        raise ValueError("Multiple active WaylandEnable settings in [daemon].")
    if keys:
        index, match = keys[0]
        value = match[2].strip()
        if value not in ("true", "false"):
            raise ValueError("Unexpected WaylandEnable value in [daemon].")
        if value == "false":
            return True, config
        trailing = match[2][len(match[2].rstrip()):]
        lines[index] = lines[index].replace(match[0], f"{match[1]}false{trailing}", 1)
    else:
        if not lines[start].endswith(("\n", "\r")):
            lines[start] += "\n"
        newline = "\r\n" if lines[start].endswith("\r\n") else "\n"
        lines.insert(start + 1, "WaylandEnable=false" + newline)
    return False, "".join(lines)


def update_file(path, apply=False):
    metadata = path.lstat()
    if not stat.S_ISREG(metadata.st_mode):
        raise ValueError("GDM configuration must be a regular file.")
    original = path.read_bytes()
    configured, updated = change_to_xorg(original.decode("utf-8"))
    if configured or not apply:
        return configured, None

    with tempfile.NamedTemporaryFile(
        dir=path.parent, prefix=f"{path.name}.matchdesk-backup-", delete=False
    ) as backup:
        backup.write(original)
        backup.flush()
        os.fsync(backup.fileno())
        backup_path = Path(backup.name)

    with tempfile.NamedTemporaryFile(
        dir=path.parent, prefix=f".{path.name}.matchdesk-", delete=False
    ) as temporary:
        temporary_path = Path(temporary.name)
        try:
            temporary.write(updated.encode("utf-8"))
            temporary.flush()
            os.fchown(temporary.fileno(), metadata.st_uid, metadata.st_gid)
            os.fchmod(temporary.fileno(), stat.S_IMODE(metadata.st_mode))
            os.fsync(temporary.fileno())
            os.replace(temporary_path, path)
        finally:
            temporary_path.unlink(missing_ok=True)
    return True, backup_path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apply", action="store_true", help="Back up and change the setting.")
    args = parser.parse_args()
    if args.apply and os.geteuid() != 0:
        parser.exit(2, "Changing the system GDM configuration requires root.\n")
    try:
        configured, backup = update_file(CONFIG, args.apply)
    except (OSError, ValueError) as error:
        parser.exit(1, f"GDM configuration: {error}\n")
    if backup:
        print(f"GDM Xorg greeter configured. Backup: {backup}")
        print("The running sign-in session changes at the next reboot.")
    elif configured:
        print("GDM is configured to use Xorg at the sign-in screen.")
    else:
        print("GDM is not explicitly configured to use Xorg at the sign-in screen.")
    return 0 if configured else 1


if __name__ == "__main__":
    raise SystemExit(main())
