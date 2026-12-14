#!/usr/bin/env python3
"""Prepare the pinned Moonlight iOS sources as part of RustDesk's Runner target."""

import argparse
import json
from pathlib import Path
import plistlib
import subprocess
import sys

from openstep_parser import OpenStepDecoder


MOONLIGHT_URL = "https://github.com/moonlight-stream/moonlight-ios.git"
MOONLIGHT_REVISION = "02dc9780496eeeac6d01c8bbdccb8b6fe71ef28a"
VENDOR_PATH = ".moonlight/vendor"
FEATURE = "MOONLIGHT_PROTOTYPE"
PHASES = ("PBXSourcesBuildPhase", "PBXFrameworksBuildPhase", "PBXResourcesBuildPhase")
EXCLUDED = {"AppDelegate.m", "main.m", "Launch Screen.xib", "InfoPlist.strings"}
NATIVE_FILES = {"MoonlightBridge.m": ("7E35EDFF0000000000000001", "7E35EDFF0000000000000002")}


def git(path, *args, check=True):
    return subprocess.run(
        ["git", *args], cwd=path, check=check, capture_output=True, text=True,
    )


def prepare_vendor(ios, checkout):
    vendor = ios / VENDOR_PATH
    vendor.parent.mkdir(parents=True, exist_ok=True)
    if not vendor.exists():
        vendor.mkdir()
        git(vendor, "init", "--quiet")
        git(vendor, "remote", "add", "origin", str(checkout or MOONLIGHT_URL))
        git(vendor, "fetch", "--depth", "1", "origin", MOONLIGHT_REVISION)
        git(vendor, "checkout", "--detach", MOONLIGHT_REVISION)

    if git(vendor, "rev-parse", "HEAD").stdout.strip() != MOONLIGHT_REVISION:
        raise ValueError(f"{vendor} is not at {MOONLIGHT_REVISION}")

    git(vendor, "submodule", "update", "--init", "--recursive", "--depth", "1")
    patch = ios / "Runner" / "MoonlightEmbedded.patch"
    previous_patch = vendor.parent / "MoonlightEmbedded.applied.patch"
    if git(vendor, "apply", "--reverse", "--check", str(patch), check=False).returncode:
        reverted = previous_patch.exists() and previous_patch.stat().st_size > 0
        if reverted:
            git(vendor, "apply", "--reverse", str(previous_patch))
        try:
            git(vendor, "apply", str(patch))
        except subprocess.CalledProcessError:
            if reverted:
                git(vendor, "apply", str(previous_patch))
            raise
    previous_patch.write_bytes(patch.read_bytes())

    # RustDesk already supplies AppIcon. Keep Moonlight's in-app image assets.
    icons = vendor / "Limelight" / "Images.xcassets"
    icon = icons / "AppIcon.appiconset"
    if icon.exists():
        icon.rename(icons / "MoonlightAppIcon.appiconset")
    return vendor


def project_read(path):
    with path.open(encoding="utf-8") as source:
        return OpenStepDecoder.ParseFromFile(source)


def project_text(value, depth=0):
    """Serialize an Xcode project in OpenStep format, keeping all values as strings."""
    indent = "\t" * depth
    if isinstance(value, dict):
        lines = [
            f"{indent}\t{json.dumps(k, ensure_ascii=False)} = {project_text(v, depth + 1)};"
            for k, v in value.items()
        ]
        return "{\n" + "\n".join(lines) + f"\n{indent}}}"
    if isinstance(value, list):
        lines = [f"{indent}\t{project_text(v, depth + 1)}," for v in value]
        return "(\n" + "\n".join(lines) + f"\n{indent})"
    return json.dumps(value, ensure_ascii=False)


def target_named(project, name):
    objects = project["objects"]
    root = objects[project["rootObject"]]
    return root, next(objects[ref] for ref in root["targets"] if objects[ref]["name"] == name)


def add_unique(values, more):
    values.extend(value for value in more if value not in values)


def merge_runner(project, upstream, openssl_version):
    dest = project["objects"]
    source = upstream["objects"]
    runner_root, runner = target_named(project, "Runner")
    upstream_root, moonlight = target_named(upstream, "Moonlight")
    vendor_group = upstream_root["mainGroup"]

    def include(value):
        if isinstance(value, dict):
            for item in value.values():
                include(item)
        elif isinstance(value, list):
            for item in value:
                include(item)
        elif value in source and value not in dest:
            obj = source[value]
            dest[value] = dict(obj)
            if obj.get("sourceTree") == "SOURCE_ROOT" and "path" in obj:
                dest[value]["path"] = f"{VENDOR_PATH}/{obj['path']}"
            include(obj)

    if vendor_group in dest:
        # A previously prepared Runner may still point at the pre-upgrade model.
        for ref, obj in source.items():
            if obj.get("isa") == "XCVersionGroup" and obj.get("path") == "Limelight.xcdatamodeld":
                if dest.get(ref) == obj:
                    return False
                include(obj["children"])
                dest[ref] = dict(obj)
                return True
        raise ValueError("Pinned Moonlight project has no Core Data model")

    include(vendor_group)
    dest[vendor_group].update(name="Moonlight iOS", path=VENDOR_PATH)
    dest[runner_root["mainGroup"]]["children"].append(vendor_group)

    for name, field, owner in [
        ("subproject", "projectReferences", runner_root),
        ("package", "packageReferences", runner_root),
        ("product", "packageProductDependencies", runner),
        ("target dependency", "dependencies", runner),
    ]:
        origin = moonlight if owner is runner else upstream_root
        refs = origin.get(field, [])
        if not refs:
            raise ValueError(f"Pinned Moonlight project has no {name} reference")
        include(refs)
        add_unique(owner.setdefault(field, []), refs)

    for ref in upstream_root["packageReferences"]:
        package = dest[ref]
        if package["repositoryURL"].endswith("/OpenSSL-Package.git"):
            package["requirement"] = {"kind": "exactVersion", "version": openssl_version}

    runner_phases = {dest[ref]["isa"]: dest[ref] for ref in runner["buildPhases"]}
    for ref in moonlight["buildPhases"]:
        phase = source[ref]
        kind = phase["isa"]
        if kind not in PHASES:
            continue
        for file in phase["files"]:
            obj = source[file]
            file_ref = source.get(obj.get("fileRef"), {})
            if (file_ref.get("path") or file_ref.get("name")) in EXCLUDED:
                continue
            include(file)
            if kind == "PBXFrameworksBuildPhase" and file_ref.get("path") == "libopus.a":
                # The upstream app uses an SDK search path for this reference.
                # Runner links the arm64 archive for physical iOS devices.
                dest[obj["fileRef"]].update(
                    sourceTree="SOURCE_ROOT", path=f"{VENDOR_PATH}/libs/opus/lib/iOS/libopus.a"
                )
            runner_phases[kind]["files"].append(file)

    main_group = dest[runner_root["mainGroup"]]
    runner_group = next(
        dest[ref] for ref in main_group["children"] if dest[ref].get("path") == "Runner"
    )
    for filename, (reference, build) in NATIVE_FILES.items():
        dest[reference] = {
            "isa": "PBXFileReference", "lastKnownFileType": "sourcecode.c.objc",
            "path": filename, "sourceTree": "<group>",
        }
        dest[build] = {"isa": "PBXBuildFile", "fileRef": reference}
        runner_group["children"].append(reference)
        runner_phases["PBXSourcesBuildPhase"]["files"].append(build)

    upstream_settings = {
        source[ref]["name"]: source[ref]["buildSettings"]
        for ref in source[moonlight["buildConfigurationList"]]["buildConfigurations"]
    }
    for ref in dest[runner["buildConfigurationList"]]["buildConfigurations"]:
        config = dest[ref]
        settings = config["buildSettings"]
        origin = upstream_settings.get(config["name"], upstream_settings["Release"])
        header_paths = [
            path.replace("$(PROJECT_DIR)/", f"$(PROJECT_DIR)/{VENDOR_PATH}/")
            for path in origin["HEADER_SEARCH_PATHS"]
            if not path.startswith("/Applications/") and path != "$(PROJECT_DIR)/libs/**"
        ]
        # The recursive libs path lets FFmpeg's libavutil/time.h shadow the SDK's time.h.
        header_paths += [
            f"$(PROJECT_DIR)/{VENDOR_PATH}/libs/FFmpeg/include",
            f"$(PROJECT_DIR)/{VENDOR_PATH}/libs/SDL2/include",
            f"$(PROJECT_DIR)/{VENDOR_PATH}/libs/opus/include/opus",
            f"$(PROJECT_DIR)/{VENDOR_PATH}/Limelight/Utility",
            f"$(PROJECT_DIR)/{VENDOR_PATH}/Limelight/**",
        ]
        add_unique(settings.setdefault("HEADER_SEARCH_PATHS", ["$(inherited)"]), header_paths)
        device_library_paths = [
            path.replace("$(PROJECT_DIR)/", f"$(PROJECT_DIR)/{VENDOR_PATH}/")
            for path in origin["LIBRARY_SEARCH_PATHS[sdk=iphoneos*]"]
            if path != "$(inherited)"
        ]
        add_unique(settings.setdefault("LIBRARY_SEARCH_PATHS", ["$(inherited)"]),
                   device_library_paths)
        settings.update(
            GCC_PREFIX_HEADER=f"{VENDOR_PATH}/Limelight/Limelight-Prefix.pch",
            GCC_PRECOMPILE_PREFIX_HEADER="YES",
            SWIFT_OBJC_INTERFACE_HEADER_NAME="Moonlight-Swift.h",
        )
        settings["SWIFT_ACTIVE_COMPILATION_CONDITIONS"] = "$(inherited) " + FEATURE
    return True


def merge_tailnet_runner(project, ios):
    relative_dir = ".moonlight/tailnet"
    for filename in ("librustdesktailnet.a", "librustdesktailnet.h"):
        if not (ios / relative_dir / filename).is_file():
            raise ValueError("Build the iPad Tailnet archive before enabling it in Runner")

    reference = "7E35EDFF0000000000000003"
    build = "7E35EDFF0000000000000004"
    objects = project["objects"]
    if reference in objects:
        return False
    root, runner = target_named(project, "Runner")
    group = next(objects[child] for child in objects[root["mainGroup"]]["children"]
                 if objects[child].get("path") == "Runner")
    source_phase = next(objects[phase] for phase in runner["buildPhases"]
                        if objects[phase]["isa"] == "PBXSourcesBuildPhase")
    objects[reference] = {
        "isa": "PBXFileReference", "lastKnownFileType": "sourcecode.swift",
        "path": "MoonlightTailnet.swift", "sourceTree": "<group>",
    }
    objects[build] = {"isa": "PBXBuildFile", "fileRef": reference}
    group["children"].append(reference)
    source_phase["files"].append(build)

    build_dir = f"$(PROJECT_DIR)/{relative_dir}"
    for ref in objects[runner["buildConfigurationList"]]["buildConfigurations"]:
        settings = objects[ref]["buildSettings"]
        settings["SWIFT_ACTIVE_COMPILATION_CONDITIONS"] += " MOONLIGHT_TAILNET"
        add_unique(settings["HEADER_SEARCH_PATHS"], [build_dir])
        add_unique(settings.setdefault("OTHER_LDFLAGS", ["$(inherited)"]),
                   [f"{build_dir}/librustdesktailnet.a"])
    return True


def prepare_runner(ios, vendor, bundle_id, with_tailnet=False):
    runner_project = ios / "Runner.xcodeproj" / "project.pbxproj"
    moonlight_project = vendor / "Moonlight.xcodeproj"
    resolved = moonlight_project / "project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
    package = json.loads(resolved.read_text(encoding="utf-8"))
    openssl = next(pin for pin in package["pins"] if pin["identity"] == "openssl-package")
    project = project_read(runner_project)
    changed = merge_runner(project, project_read(moonlight_project / "project.pbxproj"),
                           openssl["state"]["version"])
    if with_tailnet:
        changed = merge_tailnet_runner(project, ios) or changed
    if bundle_id:
        _, runner = target_named(project, "Runner")
        objects = project["objects"]
        for ref in objects[runner["buildConfigurationList"]]["buildConfigurations"]:
            settings = objects[ref]["buildSettings"]
            if settings.get("PRODUCT_BUNDLE_IDENTIFIER") != bundle_id:
                settings["PRODUCT_BUNDLE_IDENTIFIER"] = bundle_id
                changed = True
    if changed:
        runner_project.write_text("// !$*UTF8*$!\n" + project_text(project) + "\n",
                                  encoding="utf-8")

    bridging_header = ios / "Runner" / "Runner-Bridging-Header.h"
    header_text = bridging_header.read_text(encoding="utf-8")
    import_lines = ['#import "MoonlightBridge.h"']
    if with_tailnet:
        import_lines.append('#import "librustdesktailnet.h"')
    missing_imports = [line for line in import_lines if line not in header_text]
    if missing_imports:
        bridging_header.write_text(header_text.rstrip() + "\n\n" +
                                   "\n".join(missing_imports) + "\n", encoding="utf-8")

    plist = ios / "Runner" / "Info.plist"
    values = plistlib.loads(plist.read_bytes())
    add_unique(values.setdefault("NSBonjourServices", []), ["_nvstream._tcp"])
    values["NSLocalNetworkUsageDescription"] = (
        "Connect to your selected computer for game streaming."
    )
    transport_security = values.setdefault("NSAppTransportSecurity", {})
    transport_security["NSAllowsLocalNetworking"] = True
    exceptions = transport_security.setdefault("NSExceptionDomains", {})
    for network in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16",
                    "100.64.0.0/10", "fc00::/7", "fe80::/10"):
        exceptions.setdefault(network, {"NSExceptionAllowsInsecureHTTPLoads": True})
    values.setdefault("NSBluetoothAlwaysUsageDescription",
                      "Connect compatible Bluetooth input devices during game streaming.")
    values.setdefault("GCSupportedGameControllers", [{"ProfileName": "ExtendedGamepad"}])
    values.setdefault("GCSupportsControllerUserInteraction", True)
    if with_tailnet:
        exceptions.setdefault("127.0.0.1", {"NSExceptionAllowsInsecureHTTPLoads": True})
        values["RustDeskEmbeddedTailnet"] = True
    plist.write_bytes(plistlib.dumps(values, sort_keys=False))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--moonlight-checkout", type=Path,
                        help="use a local Git checkout containing the pinned revision")
    parser.add_argument("--bundle-id", help="optional custom bundle identifier for device signing")
    parser.add_argument("--tailnet", action="store_true",
                        help="link the prebuilt iPad Tailnet archive into Runner")
    args = parser.parse_args()
    ios = Path(__file__).resolve().parents[1] / "flutter" / "ios"
    checkout = args.moonlight_checkout.resolve() if args.moonlight_checkout else None
    try:
        vendor = prepare_vendor(ios, checkout)
        prepare_runner(ios, vendor, args.bundle_id, args.tailnet)
    except subprocess.CalledProcessError as exc:
        print(exc.stderr or str(exc), file=sys.stderr)
        return 1
    print(f"Prepared Runner with Moonlight iOS {MOONLIGHT_REVISION}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
