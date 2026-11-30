import importlib.util
from ipaddress import IPv4Address
from pathlib import Path, PurePosixPath
import select
import shutil
import struct
import subprocess
import sys
import unittest
from unittest.mock import Mock, patch


spec = importlib.util.spec_from_file_location(
    "private_workspace", Path(__file__).with_name("linux-private-workspace.py")
)
workspace = importlib.util.module_from_spec(spec)
spec.loader.exec_module(workspace)


class WorkspaceTest(unittest.TestCase):
    def test_capture_environment_cannot_inherit_open_host_display_connections(self):
        parent = {
            "DISPLAY": ":0", "XAUTHORITY": "/physical/auth", "WAYLAND_DISPLAY": "wayland-0",
            "WAYLAND_SOCKET": "4", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/physical/bus",
        }
        isolated = workspace.capture_env(parent, PurePosixPath("/private"), ":80", PurePosixPath("/private/auth"))
        self.assertEqual(isolated["DISPLAY"], ":80")
        self.assertEqual(isolated["XAUTHORITY"], "/private/auth")
        self.assertEqual(isolated["XDG_RUNTIME_DIR"], "/private/runtime")
        self.assertEqual(isolated["XDG_CONFIG_HOME"], "/private/config")
        self.assertEqual(isolated["XDG_DATA_HOME"], "/private/data")
        self.assertEqual(isolated["XDG_CACHE_HOME"], "/private/cache")
        self.assertFalse({"WAYLAND_DISPLAY", "WAYLAND_SOCKET", "DBUS_SESSION_BUS_ADDRESS"} & isolated.keys())
        self.assertEqual(parent["DISPLAY"], ":0")

    def test_capture_options_are_explicit_and_inert_on_the_host(self):
        options = workspace.sunshine_options(IPv4Address("100.64.1.2"), 48989)
        self.assertEqual((options["capture"], options["encoder"]), ("x11", "software"))
        for control in ("mouse", "keyboard", "controller", "native_pen_touch", "stream_audio", "upnp"):
            self.assertEqual(options[control], "disabled")
        self.assertEqual(options["lan_encryption_mode"], "2")
        self.assertEqual(options["wan_encryption_mode"], "2")
        for address in ("0.0.0.0", "192.168.0.1", "1.2.3.4"):
            with self.subTest(address=address), self.assertRaises(ValueError):
                workspace.sunshine_options(IPv4Address(address), 48989)

    def test_display_socket_substitution_stops_startup(self):
        process = Mock(pid=123)
        process.poll.return_value = None
        with patch.object(workspace, "listener_pid", return_value=456), self.assertRaisesRegex(
            RuntimeError, "different process"
        ):
            workspace.wait_for_display(process, 80)
        with patch.object(workspace, "listener_pid", side_effect=[123, 456]), self.assertRaisesRegex(
            RuntimeError, "abstract socket"
        ):
            workspace.wait_for_display(process, 80)

    @unittest.skipUnless(sys.platform == "linux", "Linux process-group semantics required.")
    def test_workspace_shutdown_reaps_its_process(self):
        process = subprocess.Popen(
            [sys.executable, "-c", "import time; time.sleep(30)"], start_new_session=True
        )
        try:
            workspace.stop([process])
            self.assertIsNotNone(process.poll())
        finally:
            if process.poll() is None:
                process.kill()
                process.wait()


@unittest.skipUnless(
    sys.platform == "linux" and all(shutil.which(command) for command in ("Xvfb", "xprop", "xsetroot", "xwd")),
    "Xvfb and X11 utilities required for the real display isolation fixture.",
)
class IndependentDisplayTest(unittest.TestCase):
    def pixels(self, display):
        raw = subprocess.check_output(["xwd", "-display", display, "-root", "-silent"], timeout=5)
        header = struct.unpack_from(">25I", raw)
        return raw[header[0] + header[19] * 12 :]

    def test_separate_real_x11_servers_have_different_root_pixels_and_properties(self):
        processes = []
        try:
            for _ in range(2):
                server = subprocess.Popen(
                    ["Xvfb", "-displayfd", "1", "-screen", "0", "64x64x24",
                     "-nolisten", "tcp", "-noreset"],
                    stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, start_new_session=True,
                )
                processes.append(server)
                with server.stdout as ready:
                    self.assertTrue(select.select([ready], [], [], 8)[0])
                    number = ready.readline().strip()
                    self.assertTrue(number.isdigit(), "Xvfb stopped before announcing its display number.")
                    display = int(number)
                workspace.wait_for_display(server, display)
                server.display = f":{display}"
            physical, virtual = processes
            self.assertNotEqual(physical.display, virtual.display)
            before = self.pixels(virtual.display)
            subprocess.run(
                ["xsetroot", "-display", physical.display, "-solid", "#f00000"],
                check=True, timeout=5,
            )
            self.assertEqual(self.pixels(virtual.display), before)
            self.assertNotEqual(self.pixels(physical.display), before)
            subprocess.run(
                ["xprop", "-display", physical.display, "-root", "-f", "_MD_WALLPAPER", "8s",
                 "-set", "_MD_WALLPAPER", "physical-only"],
                check=True, timeout=5,
            )
            for server, expected in ((physical, True), (virtual, False)):
                props = subprocess.check_output(
                    ["xprop", "-display", server.display, "-root", "_MD_WALLPAPER"], timeout=5
                )
                self.assertEqual(b"physical-only" in props, expected)
        finally:
            workspace.stop(processes)


if __name__ == "__main__":
    unittest.main()
