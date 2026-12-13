"""Target the test app on a private Xvfb only. No desktop or keyboard input."""

import ctypes as c
import json
import os
import re
import subprocess
import time
from contextlib import contextmanager
from pathlib import Path

import gi
from gtk_geometry import surface_inset, surface_rect

gi.require_version("Atspi", "2.0")
from gi.repository import Atspi


def descendants(node):
    yield node
    for i in range(node.get_child_count()):
        child = node.get_child_at_index(i)
        if child:
            yield from descendants(child)


def bounds(node):
    r = node.get_extents(Atspi.CoordType.WINDOW)
    return r.x, r.y, r.width, r.height


def labels(pid, panels=False, *, active=True):
    desktop = Atspi.get_desktop(0)
    for i in range(desktop.get_child_count()):
        app = desktop.get_child_at_index(i)
        if app and app.get_process_id() == pid:
            result = []
            scale = int(os.environ.get("GALLERY_SCALE", "1"))
            frames = [
                n
                for index in range(app.get_child_count())
                if (n := app.get_child_at_index(index))
                and n.get_role_name() == "frame"
                and n.get_name() == "Desktop UI Gallery"
            ]
            if (
                len(frames) != 1
                or bool(frames[0].get_state_set().contains(Atspi.StateType.ACTIVE))
                != active
            ):
                raise RuntimeError(f"Expected one Gallery window with active={active}")
            frame = frames[0]
            panels_at_root = []
            for index in range(frame.get_child_count()):
                child = frame.get_child_at_index(index)
                if (
                    child
                    and child.get_role_name() == "panel"
                    and "Component" in child.get_interfaces()
                ):
                    panels_at_root.append(bounds(child))
            inset = surface_inset(bounds(frame), panels_at_root)
            print("window_active", True, "surface_inset", inset)
            for node in descendants(frame):
                role = node.get_role_name()
                name = node.get_name()
                # Include unnamed geometry on the Toggle page. A panel is
                # never reported as a checkbox or as proof of its state.
                if not name and not (
                    role == "panel"
                    and (panels or os.environ.get("GALLERY_MEASURE_PANELS") == "1")
                ):
                    continue
                if panels and role not in ("panel", "label"):
                    continue
                if "Component" not in node.get_interfaces():
                    continue
                rect = bounds(node)
                states = node.get_state_set()
                item = {
                    "text": name,
                    "role": role,
                    "enabled": states.contains(Atspi.StateType.ENABLED),
                    "sensitive": states.contains(Atspi.StateType.SENSITIVE),
                    "focused": states.contains(Atspi.StateType.FOCUSED),
                    "atspi_window_rect": rect,
                    "rect": surface_rect(rect, 0 if role == "frame" else inset, scale),
                }
                if role in ("check box", "toggle button", "radio button"):
                    checked = states.contains(Atspi.StateType.CHECKED)
                    item["checked"] = (
                        2
                        if states.contains(Atspi.StateType.INDETERMINATE)
                        else int(checked)
                    )
                    if role == "radio button":
                        item["selected"] = checked
                elif states.contains(Atspi.StateType.SELECTABLE):
                    item["selected"] = states.contains(Atspi.StateType.SELECTED)
                result.append(item)
            return result
    return []


@contextmanager
def private_pointer():
    display = os.environ["DISPLAY"]
    if not re.fullmatch(r":\d+", display):
        raise RuntimeError("Expected local Xvfb display")
    server = int(Path(f"/tmp/.X{display[1:]}-lock").read_text())
    if Path(
        f"/proc/{server}/comm"
    ).read_text().strip() != "Xvfb" or "xvfb-run" not in os.environ.get(
        "XAUTHORITY", ""
    ):
        raise RuntimeError("This probe requires its own xvfb-run session")
    x11, xtest = c.CDLL("libX11.so.6"), c.CDLL("libXtst.so.6")
    x11.XOpenDisplay.restype = c.c_void_p
    x11.XDefaultRootWindow.restype = c.c_ulong
    connection = c.c_void_p(x11.XOpenDisplay(None))
    if not connection:
        raise RuntimeError("Xvfb unavailable")
    try:
        root = c.c_ulong(x11.XDefaultRootWindow(connection))

        def pointer():
            parent, child = c.c_ulong(), c.c_ulong()
            coords = [c.c_int() for _ in range(5)]
            if not x11.XQueryPointer(
                connection,
                root,
                c.byref(parent),
                c.byref(child),
                *(c.byref(v) for v in coords),
            ):
                raise RuntimeError("Cannot query pointer")
            return child.value, coords[0].value, coords[1].value, coords[4].value

        initial = pointer()
        time.sleep(0.25)
        if initial != pointer() or initial[3]:
            raise RuntimeError("Pointer busy")
        yield x11, xtest, connection, pointer
    finally:
        x11.XCloseDisplay(connection)


def park_pointer():
    # A new Xvfb starts at screen center, directly over the centered window.
    # Establish an unhovered starting state before each new process maps.
    with private_pointer() as (x11, xtest, connection, pointer):
        if pointer()[0]:
            raise RuntimeError("Unexpected window before Gallery launch")
        xtest.XTestFakeMotionEvent(connection, -1, 0, 0, 0)
        x11.XSync(connection, 0)
        if pointer() != (0, 0, 0, 0):
            raise RuntimeError("Pointer did not reach the empty Xvfb root")


def click(pid, xid, target, origin, size, record=None):
    with private_pointer() as (x11, xtest, connection, pointer):
        matches = [
            n["rect"]
            for n in labels(pid)
            if n["role"] == "label" and n["text"] == target
        ]
        # Segmented controls measure regular and selected labels in the
        # same slot. Permit a shared hit point only if all bounds overlap.
        if len(matches) > 1:
            left = max(m[0] for m in matches)
            top = max(m[1] for m in matches)
            right = min(m[0] + m[2] for m in matches)
            bottom = min(m[1] + m[3] for m in matches)
            if left < right and top < bottom:
                matches = [(left, top, right - left, bottom - top)]
        if len(matches) != 1:
            raise RuntimeError(f"Expected one {target}, found {matches}")
        left, top, width, height = matches[0]
        if target in (
            "Dark",
            "Dark Sidebar",
            "Show line numbers",
            "Disabled Off",
            "Auto-save documents",
        ):
            # GTK reports the switch and its thumb as unnamed, nested panels.
            # Locate the outer track adjacent to the label in the same row.
            candidates = set()
            for node in labels(pid, panels=True):
                a, b, w, h = node["rect"]
                if (
                    not node["text"]
                    and b < top + height // 2 < b + h
                    and (
                        (
                            target in ("Dark", "Dark Sidebar")
                            and 0 <= a - left - width <= height
                            and w > h
                        )
                        or (
                            target
                            in (
                                "Show line numbers",
                                "Disabled Off",
                                "Auto-save documents",
                            )
                            and 0 <= left - a - w <= height
                            and w == h
                            and h > 0
                        )
                    )
                ):
                    candidates.add((a, b, w, h))
            if not candidates:
                raise RuntimeError(f"Missing toggle next to {target}")
            left, top, width, height = min(candidates, key=lambda r: (r[0], -r[2]))
        x, y = left + width // 2, top + height // 2
        if width <= 0 or height <= 0 or not (0 < x < size[0] and 0 < y < size[1]):
            raise RuntimeError("Target outside window")
        x, y = x + origin[0], y + origin[1]
        xtest.XTestFakeMotionEvent(connection, -1, x, y, 0)
        x11.XSync(connection, 0)
        time.sleep(0.3)
        if record:
            record("hover", (left, top, width, height))
        owner = subprocess.check_output(
            ["xprop", "-id", str(xid), "_NET_WM_PID"], text=True
        )
        if int(owner.split()[-1]) != pid or pointer() != (xid, x, y, 0):
            raise RuntimeError("Pointer owner or location changed")
        try:
            xtest.XTestFakeButtonEvent(connection, 1, 1, 0)
            x11.XSync(connection, 0)
            time.sleep(0.1)
            if record:
                record("pressed", (left, top, width, height))
                if pointer() != (xid, x, y, 1 << 8):
                    raise RuntimeError("Button not held on target")
        finally:
            xtest.XTestFakeButtonEvent(connection, 1, 0, 0)
            x11.XSync(connection, 0)
        return left, top, width, height


def check_fill(image, box, target, expected):
    x, y, w, h = box
    raw = image.get_pixels()
    blue = 0
    for j in range(y, y + h):
        for i in range(x, x + w):
            start = j * image.get_rowstride() + i * image.get_n_channels()
            if raw[start + 2] - raw[start] > 100:
                blue += 1
    if (blue > w * h * 0.1) != (expected == "on"):
        raise RuntimeError(f"Wrong checked state after {target}: {blue} pixels, {box}")


def capture_inactive(key, pid, xid, capture):
    with private_pointer() as (x11, xtest, connection, pointer):
        owner = subprocess.check_output(
            ["xprop", "-id", str(xid), "_NET_WM_PID"], text=True
        )
        if int(owner.split()[-1]) != pid or not labels(pid):
            raise RuntimeError("Unexpected active Gallery")
        # X11 still dispatches pointer focus when the cursor is over a
        # descendant of the focused root. Park it on the empty Xvfb root.
        if pointer()[0] not in (0, xid):
            raise RuntimeError("Unexpected window under the Xvfb pointer")
        xtest.XTestFakeMotionEvent(connection, -1, 0, 0, 0)
        x11.XSync(connection, 0)
        if pointer() != (0, 0, 0, 0):
            raise RuntimeError("Missing empty root before focus transfer")
        root = c.c_ulong(x11.XDefaultRootWindow(connection))
        x11.XSetInputFocus(connection, root, 0, 0)
        x11.XSync(connection, 0)
        time.sleep(0.8)
        for phase in ("before", "after"):
            focused, revert = c.c_ulong(), c.c_int()
            x11.XGetInputFocus(connection, c.byref(focused), c.byref(revert))
            if focused.value != root.value:
                raise RuntimeError(f"Unexpected focus {phase} inactive capture")
            nodes = labels(pid, active=False)
            if not nodes:
                raise RuntimeError("Missing inactive Gallery")
            if phase == "before":
                capture(key)
        Path(key + ".json").write_text(json.dumps(nodes))


def check(page, pid, xid, origin, size, capture):
    Atspi.set_timeout(1500, 2500)
    actions = json.loads(Path("actions.json").read_text())
    steps = actions.get(page, [])
    if os.environ.get("GALLERY_EXTENDED") != "1":
        steps = [] if page in ("toggles", "pickers") else steps[:3]
    nodes = labels(pid)
    if not any(n["role"] == "label" for n in nodes):
        raise RuntimeError("Missing Gallery accessibility tree")
    if appearance := os.environ.get("GALLERY_INACTIVE"):
        if appearance == "dark":
            click(pid, xid, "Dark", origin, size)
            time.sleep(0.8)
        capture_inactive(page + "-" + appearance, pid, xid, capture)
        return
    Path(page + "-light.json").write_text(json.dumps(nodes))
    if os.environ.get("GALLERY_POINTER_STATES") == "1":
        target, feedback = actions[page][0]
        stem = page
        if os.environ.get("GALLERY_POINTER_DARK") == "1":
            click(pid, xid, "Dark", origin, size)
            time.sleep(0.8)
            stem += "-dark"
            capture(stem)
            Path(stem + ".json").write_text(json.dumps(labels(pid)))

        checked = os.environ.get("GALLERY_POINTER_CHECKED") == "1"
        if checked:
            target, feedback = "Auto-save documents", "off"
            stem += "-checked"

        if os.environ.get("GALLERY_POINTER_SWITCH") == "1":
            target, feedback = "Dark Sidebar", "on"
            stem += "-switch"

        def record(phase, box):
            key = f"{stem}-{phase}"
            image = capture(key)
            current = labels(pid)
            if not current:
                raise RuntimeError("Missing control tree")
            if page == "toggles":
                check_fill(
                    image,
                    box,
                    target,
                    feedback if phase == "released" else ("on" if checked else "off"),
                )
            elif any(n["text"] == feedback for n in current) != (phase == "released"):
                raise RuntimeError(f"Unexpected feedback at {phase}")
            Path(key + ".json").write_text(json.dumps(current))

        box = click(pid, xid, target, origin, size, record)
        time.sleep(0.6)
        record("released", box)
        print("PASS", page, target, "mouse up")
        return
    if os.environ["GALLERY_TEST_ACTIONS"] != "1":
        return
    dark_actions = os.environ.get("GALLERY_DARK_ACTIONS") == "1"
    stem = page + "-dark" if dark_actions else page
    for state in ["dark", "restored"] if steps and not dark_actions else ["dark"]:
        click(pid, xid, "Dark", origin, size)
        time.sleep(0.8)
        name = f"{page}-{state}"
        capture(name)
        Path(name + ".json").write_text(json.dumps(labels(pid)))
    for i, (target, expected) in enumerate(steps, 1):
        box = click(pid, xid, target, origin, size)
        time.sleep(0.8)
        nodes = labels(pid)
        name = f"{stem}-action-{i}"
        image = capture(name)
        Path(name + ".json").write_text(json.dumps(nodes))
        if page == "toggles":
            check_fill(image, box, target, expected)
        elif not any(n["text"] == expected for n in nodes):
            raise RuntimeError(f"After pressing {target}, missing {expected}")
        print("PASS", page, target, expected)
