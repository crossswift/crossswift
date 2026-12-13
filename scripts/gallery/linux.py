"""Run under an isolated Xvfb server. Capture only the launched GTK client."""

import json
import os
import subprocess
import sys
import time
from pathlib import Path

os.environ["GDK_BACKEND"] = "x11"
import gi

gi.require_version("Gdk", "3.0")
gi.require_version("GdkX11", "3.0")
from gi.repository import Gdk, GdkX11

binary = Path(sys.argv[1]).resolve()
display = Gdk.Display.get_default()
scale = int(os.environ.get("GALLERY_SCALE", "1"))
for page in sys.argv[2:]:
    if "GALLERY_TEST_ACTIONS" in os.environ:
        import linux_ui

        os.environ["GALLERY_MEASURE_PANELS"] = str(int(page == "toggles"))
        linux_ui.park_pointer()
    with subprocess.Popen(
        [binary, "--page", page],
        env=dict(os.environ, GSK_RENDERER="cairo", GDK_SCALE=str(scale)),
    ) as app:
        try:
            for _ in range(60):
                time.sleep(0.15)
                tree = subprocess.check_output(
                    ["xwininfo", "-root", "-tree"], text=True
                )
                lines = [
                    line for line in tree.splitlines() if '"Desktop UI Gallery"' in line
                ]
                if lines and " 1x1+" not in lines[0]:
                    break
                if app.poll() is not None:
                    raise RuntimeError("Gallery exited")
            if len(lines) != 1:
                raise RuntimeError(tree)
            xid = int(lines[0].split()[0], 16)
            win = GdkX11.X11Window.foreign_new_for_display(display, xid)
            pid = subprocess.check_output(
                ["xprop", "-id", str(xid), "_NET_WM_PID"], text=True
            )
            if int(pid.split()[-1]) != app.pid:
                raise RuntimeError("Wrong Gallery process")
            time.sleep(0.9)
            w, h = win.get_width(), win.get_height()
            name = page + "-light"
            _, x, y = win.get_origin()
            for _ in range(40):
                pix = Gdk.pixbuf_get_from_window(
                    Gdk.get_default_root_window(), x, y, w, h
                )
                if pix and len(set(pix.get_pixels()[::101])) > 32:
                    break
                time.sleep(0.25)
            else:
                raise RuntimeError(
                    str((x, y, w, h)) + "No content rendered for " + page + ": " + tree
                )
            pix.savev(name + ".png", "png", [], [])
            print(
                json.dumps(
                    {
                        "page": page,
                        "width": w,
                        "height": h,
                        "scale": scale,
                    }
                )
            )
            if "GALLERY_TEST_ACTIONS" in os.environ:

                def capture(state, bounds=(x, y, w, h)):
                    image = Gdk.pixbuf_get_from_window(
                        Gdk.get_default_root_window(), *bounds
                    )
                    image.savev(state + ".png", "png", [], [])
                    return image

                linux_ui.check(page, app.pid, xid, (x, y), (w, h), capture)
                if os.environ.get("GALLERY_RESIZE") == "1":
                    for state, width, height in (
                        ("compact", 900 * scale, 640 * scale),
                        ("expanded", w, h),
                    ):
                        if app.poll() is not None:
                            raise RuntimeError("Gallery exited during resize")
                        win.resize(width, height)
                        display.sync()
                        time.sleep(0.8)
                        _, _, actual_w, actual_h = win.get_geometry()
                        if (actual_w, actual_h) != (width, height):
                            raise RuntimeError(
                                f"Unexpected GTK size {actual_w}×{actual_h}"
                            )
                        _, left, top = win.get_origin()
                        key = page + "-" + state
                        capture(key, (left, top, width, height))
                        nodes = linux_ui.labels(app.pid)
                        if not nodes:
                            raise RuntimeError(
                                "Missing accessibility tree after resize"
                            )
                        Path(key + ".json").write_text(json.dumps(nodes))
        finally:
            if app.poll() is None:
                app.terminate()
