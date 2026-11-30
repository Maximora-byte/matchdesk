#!/usr/bin/env python3
"""Show a local PNG on each Xorg output for the isolated workspace launcher."""

from pathlib import Path
import sys

import gi

gi.require_version("Gtk", "3.0")
from gi.repository import Gdk, GdkPixbuf, Gtk


def main():
    if len(sys.argv) != 2:
        return 2
    source = Path(sys.argv[1])
    if not source.is_file() or source.stat().st_size > 4 * 1024 * 1024:
        raise ValueError("Select a local PNG of at most 4 MiB.")
    image_format, width, height = GdkPixbuf.Pixbuf.get_file_info(str(source))
    if image_format is None or image_format.get_name() != "png" or not 1 <= max(width, height) <= 4096:
        raise ValueError("Select a valid PNG with sides no longer than 4096 pixels.")
    display = Gdk.Display.get_default()
    screen = Gdk.Screen.get_default()
    if display is None or screen is None or display.get_n_monitors() == 0:
        raise RuntimeError("No Xorg output is available for the wallpaper.")
    windows = []
    css = Gtk.CssProvider()
    css.load_from_data(b"window { background-color: black; }")
    Gtk.StyleContext.add_provider_for_screen(screen, css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
    for index in range(display.get_n_monitors()):
        geometry = display.get_monitor(index).get_geometry()
        pixbuf = GdkPixbuf.Pixbuf.new_from_file_at_scale(
            str(source), geometry.width, geometry.height, True
        )
        window = Gtk.Window(title="MatchDesk local privacy wallpaper")
        window.set_decorated(False)
        window.set_keep_above(True)
        window.set_skip_taskbar_hint(True)
        window.fullscreen_on_monitor(screen, index)
        window.add(Gtk.Image.new_from_pixbuf(pixbuf))
        window.connect("delete-event", lambda *_args: Gtk.main_quit())
        window.connect("key-press-event", lambda _window, key: key.keyval == Gdk.KEY_Escape and Gtk.main_quit())
        window.show_all()
        windows.append(window)
    display.connect("monitor-added", lambda *_args: Gtk.main_quit())
    display.connect("monitor-removed", lambda *_args: Gtk.main_quit())
    screen.connect("monitors-changed", lambda *_args: Gtk.main_quit())
    display.sync()
    sys.stdout.write("1")
    sys.stdout.flush()
    sys.stdout.close()
    Gtk.main()
    for window in windows:
        window.destroy()
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (RuntimeError, ValueError, OSError) as error:
        sys.stderr.write(f"{error}\n")
        raise SystemExit(1)
