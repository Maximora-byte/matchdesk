#!/usr/bin/env python3
"""Verify a Match ALL Desk APK using the merged manifest from apkanalyzer on stdin."""

import argparse
import sys
from pathlib import Path
from xml.etree import ElementTree
from zipfile import BadZipFile, ZipFile


ANDROID = "{http://schemas.android.com/apk/res/android}"
PACKAGE = "com.maximora.matchdesk"
STREAM_ACTIVITIES = ("com.limelight.matchdesk.MatchDeskStreamActivity", "com.limelight.Game")
HOST_COMPONENTS = {
    "BootReceiver",
    "FloatingWindowService",
    "InputService",
    "MainService",
    "PermissionRequestTransparentActivity",
}
HOST_PERMISSIONS = {
    "android.permission.BIND_ACCESSIBILITY_SERVICE",
    "android.permission.FOREGROUND_SERVICE_MEDIA_PROJECTION",
    "android.permission.FOREGROUND_SERVICE_SPECIAL_USE",
    "android.permission.RECEIVE_BOOT_COMPLETED",
    "android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS",
    "android.permission.SYSTEM_ALERT_WINDOW",
}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("apk", type=Path)
    parser.add_argument("abi", choices=("arm64-v8a", "armeabi-v7a", "x86_64"))
    args = parser.parse_args()
    issues = []

    try:
        manifest = ElementTree.parse(sys.stdin.buffer).getroot()
        package = manifest.get("package")
        if manifest.tag != "manifest" or package != PACKAGE:
            issues.append(f"Expected application ID {PACKAGE}, found {package!r}.")

        for activity_name in STREAM_ACTIVITIES:
            activities = [
                activity
                for activity in manifest.findall("./application/activity")
                if activity.get(ANDROID + "name") == activity_name
            ]
            if len(activities) != 1 or activities[0].get(ANDROID + "exported") != "false":
                issues.append(f"Expected exactly one private activity {activity_name}.")

        for component in manifest.findall("./application/*"):
            name = component.get(ANDROID + "name", "").rsplit(".", 1)[-1]
            if component.tag in {"activity", "service", "receiver"} and name in HOST_COMPONENTS:
                issues.append(f"Unexpected mobile host component {name}.")
            if (
                component.tag == "activity-alias"
                and component.get(ANDROID + "targetActivity") in STREAM_ACTIVITIES
                and component.get(ANDROID + "exported") != "false"
            ):
                issues.append("Embedded Moonlight activity has a public alias.")

        for entry in manifest:
            name = entry.get(ANDROID + "name", "")
            if entry.tag.startswith("uses-permission") and name in HOST_PERMISSIONS:
                issues.append(f"Unexpected mobile host permission {name}.")

        with ZipFile(args.apk) as archive:
            for library in ("libmoonlight-core.so", "librustdesk.so"):
                path = f"lib/{args.abi}/{library}"
                if path not in archive.namelist() or archive.getinfo(path).file_size == 0:
                    issues.append(f"Missing or empty native library {path}.")
    except (ElementTree.ParseError, OSError, BadZipFile) as exc:
        parser.exit(1, f"APK verification input error: {exc}\n")

    if issues:
        parser.exit(1, "\n".join(issues) + "\n")
    print(f"Verified {PACKAGE} with private Moonlight activities and {args.abi} native libraries.")


if __name__ == "__main__":
    main()
