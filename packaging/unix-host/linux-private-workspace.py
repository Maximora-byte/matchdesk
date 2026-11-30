#!/usr/bin/env python3
"""Run a view-only workspace on a private X11 server and cover the local X11 screens."""

import argparse
import ipaddress
import os
from pathlib import Path
import re
import secrets
import select
import shutil
import signal
import socket
import struct
import subprocess
import sys
import tempfile
import time


TAILNET = ipaddress.IPv4Network("100.64.0.0/10")
LOCAL_DISPLAY = re.compile(r":([0-9]{1,5})(?:\.[0-9]+)?\Z")
PREVIEW_APPLICATIONS = {"xterm", "xmessage", "xclock"}


def capture_env(parent, workspace, display, authority):
    env = parent.copy()
    for unused in ("WAYLAND_DISPLAY", "WAYLAND_SOCKET", "SESSION_MANAGER",
                   "DBUS_SESSION_BUS_ADDRESS"):
        env.pop(unused, None)
    env.update(
        DISPLAY=display,
        XAUTHORITY=str(authority),
        XDG_RUNTIME_DIR=str(workspace / "runtime"),
        XDG_CONFIG_HOME=str(workspace / "config"),
        XDG_DATA_HOME=str(workspace / "data"),
        XDG_CACHE_HOME=str(workspace / "cache"),
        XDG_SESSION_TYPE="x11",
        GDK_BACKEND="x11",
        QT_QPA_PLATFORM="xcb",
    )
    return env


def listener_pid(path):
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as client:
        client.settimeout(0.2)
        client.connect(str(path))
        raw = client.getsockopt(socket.SOL_SOCKET, socket.SO_PEERCRED, struct.calcsize("3i"))
        return struct.unpack("3i", raw)[0]


def verify_display_owner(process, display):
    path = f"/tmp/.X11-unix/X{display}"
    if listener_pid(path) != process.pid:
        raise RuntimeError("The virtual X11 socket belongs to a different process.")
    # Xlib can use an abstract socket before trying the filesystem socket.
    try:
        abstract_owner = listener_pid("\0" + path)
    except (FileNotFoundError, ConnectionRefusedError):
        return
    if abstract_owner != process.pid:
        raise RuntimeError("The virtual X11 abstract socket belongs to a different process.")


def wait_for_display(process, display):
    deadline = time.monotonic() + 8
    while time.monotonic() < deadline and process.poll() is None:
        try:
            verify_display_owner(process, display)
        except (FileNotFoundError, ConnectionRefusedError):
            time.sleep(0.1)
            continue
        return
    raise RuntimeError("The isolated X11 server did not start.")


def sunshine_options(address, port):
    if address != ipaddress.IPv4Address("127.0.0.1") and address not in TAILNET:
        raise ValueError("The isolated stream can bind only to loopback or a Tailnet IPv4.")
    if not 1029 <= port <= 65514:
        raise ValueError("The configured port family must be between 1029 and 65514.")
    return {
        "capture": "x11",
        "encoder": "software",
        "address_family": "ipv4",
        "bind_address": str(address),
        "port": str(port),
        "origin_web_ui_allowed": "lan" if address in TAILNET else "pc",
        "upnp": "disabled",
        "lan_encryption_mode": "2",
        "wan_encryption_mode": "2",
        "keyboard": "disabled",
        "mouse": "disabled",
        "controller": "disabled",
        "native_pen_touch": "disabled",
        "stream_audio": "disabled",
        "system_tray": "disabled",
        "sunshine_name": "MatchDesk isolated workspace",
    }


def stop(processes):
    for process in reversed(processes):
        try:
            os.killpg(process.pid, signal.SIGTERM)
        except ProcessLookupError:
            continue
    deadline = time.monotonic() + 2
    for process in reversed(processes):
        try:
            process.wait(timeout=max(deadline - time.monotonic(), 0))
        except subprocess.TimeoutExpired:
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            process.wait()


def run_workspace(args, options):
    if sys.platform != "linux" or os.geteuid() == 0:
        raise RuntimeError("Run this tool as a normal Linux desktop account.")
    physical = LOCAL_DISPLAY.fullmatch(os.environ.get("DISPLAY", ""))
    if not physical or os.environ.get("XDG_SESSION_TYPE") != "x11":
        raise RuntimeError("Custom local wallpaper requires an Xorg desktop session.")
    if int(physical[1]) == args.display:
        raise RuntimeError("Select a display number distinct from the local X11 desktop.")
    if not all(shutil.which(tool) for tool in ("Xvfb", "xauth", "xdpyinfo", "dbus-run-session", "sunshine")):
        raise RuntimeError("Install Xvfb, xauth, X11 utilities, dbus-run-session and Sunshine first.")
    if args.bind in TAILNET:
        addresses = subprocess.check_output(["tailscale", "ip", "-4"], text=True, timeout=5)
        if str(args.bind) not in addresses.splitlines():
            raise RuntimeError("The bind address does not belong to this host's Tailnet node.")
    wallpaper = args.wallpaper.resolve(strict=True)
    if not wallpaper.is_file() or wallpaper.stat().st_size > 4 * 1024 * 1024:
        raise RuntimeError("Select a local PNG of at most 4 MiB.")
    state = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state") / "matchdesk/private-x11"
    state.mkdir(mode=0o700, parents=True, exist_ok=True)
    metadata = state.stat()
    if state.is_symlink() or metadata.st_uid != os.geteuid() or metadata.st_mode & 0o077:
        raise RuntimeError("The isolated Sunshine state directory must be owner-only and local.")
    (state / "config").mkdir(mode=0o700, exist_ok=True)
    processes = []

    def launch(command, **kwargs):
        process = subprocess.Popen(command, start_new_session=True, **kwargs)
        processes.append(process)
        return process

    with tempfile.TemporaryDirectory(prefix="matchdesk-x11-", dir=state) as temporary:
        workspace = Path(temporary)
        authority = workspace / "Xauthority"
        authority.touch(mode=0o600)
        for name in ("runtime", "config", "data", "cache"):
            (workspace / name).mkdir(mode=0o700)
        display = f":{args.display}"
        # Write the cookie with xauth on stdin so other users cannot read it from argv.
        subprocess.run(["xauth", "-f", str(authority)], check=True, timeout=5, text=True,
                       input=f"add {display} MIT-MAGIC-COOKIE-1 {secrets.token_hex(16)}\n")
        env = capture_env(os.environ, workspace, display, authority)
        config = workspace / "sunshine.conf"
        # Explicit file locations keep the isolated instance's keys and pairing separate.
        options.update(file_state=str(state / "pairing.json"), credentials_file=str(state / "pairing.json"),
                       pkey=str(state / "server.key"), cert=str(state / "server.crt"),
                       file_apps=str(workspace / "apps.json"), log_path=str(state / "sunshine.log"))
        if any(character in str(state) for character in "#=\r\n"):
            raise RuntimeError("The isolated state directory contains an unsupported character.")
        config.touch(mode=0o600)
        (workspace / "apps.json").write_text('{"apps":[{"name":"Desktop"}]}\n', encoding="utf-8")
        try:
            xvfb = launch(["Xvfb", display, "-screen", "0", "1920x1080x24",
                           "-auth", str(authority), "-nolisten", "tcp", "-noreset"])
            wait_for_display(xvfb, args.display)
            subprocess.run(["xdpyinfo"], env=env, check=True, timeout=5, stdout=subprocess.DEVNULL)
            curtain = launch([sys.executable, str(Path(__file__).with_name("linux-privacy-wallpaper.py")),
                              str(wallpaper)], env=dict(os.environ, GDK_BACKEND="x11"), stdout=subprocess.PIPE)
            # The curtain child sets up and closes its ready pipe before streams start.
            ready, _, _ = select.select([curtain.stdout], [], [], 8)
            if not ready or curtain.stdout.read(1) != b"1" or curtain.poll() is not None:
                raise RuntimeError("The local wallpaper could not cover the Xorg displays.")
            curtain.stdout.close()
            application = ["xmessage", "MatchDesk isolated workspace"] if args.command == ["xmessage"] else args.command
            desktop = launch(["dbus-run-session", "--", *application], env=env)
            # The pinned CLI applies overrides after reading settings edited in the web UI.
            stream = launch(["sunshine", str(config), *(f"{name}={value}" for name, value in options.items())],
                            env=dict(env, XDG_CONFIG_HOME=str(state / "config")))
            print(f"Isolated view-only Sunshine on {args.bind}:{args.port}.", flush=True)
            while all(process.poll() is None for process in (xvfb, curtain, desktop, stream)):
                verify_display_owner(xvfb, args.display)
                time.sleep(0.5)
            if curtain.poll() == 0 or desktop.poll() == 0:
                return
            raise RuntimeError("An isolated workspace process stopped.")
        finally:
            stop(processes)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--wallpaper", type=Path, required=True)
    parser.add_argument("--display", type=int, default=80)
    parser.add_argument("--bind", type=ipaddress.IPv4Address, default="127.0.0.1")
    parser.add_argument("--port", type=int, default=48989)
    parser.add_argument("command", nargs=argparse.REMAINDER, help="Local application or desktop command after --")
    args = parser.parse_args()
    if args.command[:1] == ["--"]:
        args.command.pop(0)
    if not 1 <= args.display <= 999:
        parser.error("Provide a display number between 1 and 999.")
    if len(args.command) != 1 or args.command[0] not in PREVIEW_APPLICATIONS:
        parser.error("The preview accepts xterm, xmessage or xclock without arguments.")

    def finish(_signum, _frame):
        raise KeyboardInterrupt

    signal.signal(signal.SIGTERM, finish)
    try:
        run_workspace(args, sunshine_options(args.bind, args.port))
    except KeyboardInterrupt:
        pass
    except (RuntimeError, ValueError, OSError, subprocess.SubprocessError) as error:
        parser.exit(1, f"{error}\n")


if __name__ == "__main__":
    main()
