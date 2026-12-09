#!/usr/bin/env python3
"""Verify the editor-shell component gate on the HarmonyOS emulator.

The panel migrations proved the data plumbing (engine -> ArkTS -> SwiftUI ->
ArkTS). They did not answer whether the components an editor screen is built
from behave the same on CrossSwift as on Apple's SwiftUI. This script drives
the four structures that every editor screen needs and checks each one by its
own observable state, so a failure names the component instead of "the screen
looks wrong".

  A dock    horizontal scroll inside the vertical page, 10 tap targets
  B overlay a panel layered over the engine `nativeSurface`
  C grid    two-column parameter tiles inside a scroll view
  D slider  value label and reset, driven by the ArkUI slider's event 11

Usage: python3 verify-component-gate.py [--screenshots DIR]
"""

import argparse
import json
import os
import re
import subprocess
import tempfile
import time
from pathlib import Path

deveco = Path(os.environ.get("DEVECO_STUDIO_HOME", "/Applications/DevEco-Studio.app/Contents"))
device = os.environ.get("HARMONY_DEVICE", "127.0.0.1:5555")
hdc = [str(deveco / "sdk/default/openharmony/toolchains/hdc"), "-t", device]
bundle = "dev.crossswiftui.runtimeprobe"
guest_layout = "/data/local/tmp/gate-layout.json"
guest_shot = "/data/local/tmp/gate-shot.jpeg"

parser = argparse.ArgumentParser()
parser.add_argument("--screenshots", default="")
options = parser.parse_args()
shot_dir = Path(options.screenshots) if options.screenshots else None


def run(*args):
    return subprocess.run([*hdc, *args], text=True, check=True, capture_output=True, timeout=20).stdout


def controls(node):
    if node.get("attributes"):
        yield node["attributes"]
    for child in node.get("children", []):
        yield from controls(child)


def tap_targets(node, parent=None):
    """Yield (control, nearest Button ancestor) so a caption's tap region can be
    measured instead of the glyph's own bounds."""
    attributes = node.get("attributes")
    owner = attributes if attributes and attributes.get("type") == "Button" else parent
    if attributes:
        yield attributes, owner
    for child in node.get("children", []):
        yield from tap_targets(child, owner)


def layout(local):
    run("shell", f"uitest dumpLayout -b {bundle} -p {guest_layout}")
    run("file", "recv", guest_layout, str(local))
    return list(controls(json.loads(local.read_text())))


def layout_with_targets(local):
    run("shell", f"uitest dumpLayout -b {bundle} -p {guest_layout}")
    run("file", "recv", guest_layout, str(local))
    return list(tap_targets(json.loads(local.read_text())))


def bounds(node):
    return tuple(int(value) for value in re.findall(r"-?\d+", node["bounds"]))


def center(node):
    x1, y1, x2, y2 = bounds(node)
    return (x1 + x2) // 2, (y1 + y2) // 2


def visible(node):
    x1, y1, x2, y2 = bounds(node)
    return x1 < x2 and y1 < y2


def text(nodes, value):
    return [node for node in nodes if node.get("text") == value and visible(node)]


def status(nodes):
    for node in nodes:
        value = node.get("text", "")
        if value.startswith("dock ") and "slider " in value:
            return value
    return ""


def wait(local, description, find, attempts=25):
    for _ in range(attempts):
        result = find(layout(local))
        if result:
            return result
        time.sleep(0.4)
    raise SystemExit(f"FAIL could not find {description}")


def tap(node):
    x, y = center(node)
    run("shell", f"uitest uiInput click {x} {y}")


def screenshot(name):
    if not shot_dir:
        return
    shot_dir.mkdir(parents=True, exist_ok=True)
    run("shell", f"snapshot_display -f {guest_shot}")
    run("file", "recv", guest_shot, str(shot_dir / f"{name}.jpeg"))


def field(nodes, name):
    match = re.search(rf"{name} (-?\d+)", status(nodes))
    return int(match.group(1)) if match else None


def main():
    run("shell", f"aa force-stop {bundle}")
    started = run("shell", f"aa start -b {bundle} -a EntryAbility --ps gallery true")
    assert "start ability successfully" in started, started

    with tempfile.TemporaryDirectory() as directory:
        local = Path(directory) / "layout.json"

        door = wait(local, "the gate door", lambda nodes: text(nodes, "组件闸门"))
        tap(door[0])
        wait(local, "the gate status line", lambda nodes: status(nodes))
        nodes = layout(local)
        print(f"INFO gate mounted: {status(nodes)}")
        screenshot("gate-mounted")

        tiles = sorted((node for node in nodes
                        if re.fullmatch(r"\d", node.get("text", "")) and visible(node)),
                       key=lambda node: bounds(node)[0])
        if len(tiles) < 6:
            raise SystemExit(f"FAIL dock shows {len(tiles)} tiles, expected at least 6 visible")

        # Measure the tap region, not the caption glyph. `PanelTile` asks for
        # minWidth 54, and a button that loses its label falls back to the title
        # alone, which measured 2.4% of the screen here: the ratio tells the two
        # apart without knowing the device density.
        pairs = layout_with_targets(local)
        caption = {control.get("text", ""): owner for control, owner in pairs
                   if re.fullmatch(r"\d", control.get("text", "")) and visible(control)}
        screen = max((bounds(control)[2] for control in nodes), default=0)
        ratios = {round((bounds(owner)[2] - bounds(owner)[0]) / screen, 3)
                  for owner in caption.values() if owner and screen}
        print(f"INFO dock tiles: {len(tiles)} visible, tap width {sorted(ratios)} of the screen")
        if not ratios or min(ratios) < 0.10:
            raise SystemExit(
                f"FAIL dock tiles are {sorted(ratios)} of the screen wide, expected a 54 pt target"
            )

        tap([node for node in tiles if node.get("text") == "4"][0])
        wait(local, "dock tap target 4", lambda nodes: "dock 4" in status(nodes))
        print("PASS A dock tap target reaches the SwiftUI state")

        dock_left = bounds(tiles[0])[0]
        row_y = center(tiles[0])[1]
        run("shell", f"uitest uiInput swipe {bounds(tiles[5])[2]} {row_y} {dock_left + 10} {row_y} 400")
        time.sleep(1.0)
        after = layout(local)
        moved = [node for node in after
                 if re.fullmatch(r"\d", node.get("text", "")) and visible(node)]
        new_left = min((bounds(node)[0] for node in moved), default=dock_left)
        if new_left >= dock_left:
            raise SystemExit(f"FAIL dock did not scroll horizontally (left {dock_left} -> {new_left})")
        print(f"PASS A dock scrolls horizontally inside the vertical page ({dock_left} -> {new_left} px)")
        screenshot("gate-dock-scrolled")

        def y_of(nodes, prefix):
            return bounds([node for node in nodes if node.get("text", "").startswith(prefix)][0])[1]

        def surfaces_of(nodes):
            return [node for node in nodes
                    if node.get("id", "").startswith("swift-native-surface") and visible(node)]

        def surface_y(nodes):
            return bounds(surfaces_of(nodes)[0])[1]

        # Nested scroll, inner first: swiping inside the parameter panel must
        # scroll the panel and leave the page where it is.
        page_nodes = layout(local)
        page_y = surface_y(page_nodes)
        before = {node["text"]: bounds(node)[1] for node in page_nodes
                  if node.get("text", "").startswith("瓦片 ")}
        if not before:
            raise SystemExit("FAIL no parameter tile visible before scrolling")
        bottom_tile = max((node for node in page_nodes
                           if node.get("text", "").startswith("瓦片 ")),
                          key=lambda node: bounds(node)[1])
        x = center(bottom_tile)[0]
        run("shell", f"uitest uiInput swipe {x} {bounds(bottom_tile)[1]} {x} {min(before.values())} 400")
        time.sleep(1.0)
        panel_nodes = layout(local)
        after_tiles = {node["text"]: bounds(node)[1] for node in panel_nodes
                       if node.get("text", "").startswith("瓦片 ")}
        moved = any(after_tiles.get(key) not in (None, value) for key, value in before.items())
        if not moved:
            raise SystemExit(f"FAIL parameter panel did not scroll ({before} -> {after_tiles})")
        if surface_y(panel_nodes) != page_y:
            raise SystemExit("FAIL the page moved while the panel scrolled")
        print(f"PASS A the panel scrolls inside the page without moving it "
              f"(tiles now {sorted(after_tiles.items(), key=lambda kv: kv[1])[:3]})")

        # Nested scroll, outer: the page still scrolls where no inner view wants
        # the gesture (the canvas area).
        cx, cy = center(surfaces_of(panel_nodes)[0])
        run("shell", f"uitest uiInput swipe {cx} {cy + 60} {cx} {cy - 140} 400")
        time.sleep(1.0)
        page_after_nodes = layout(local)
        if surface_y(page_after_nodes) >= page_y:
            raise SystemExit(f"FAIL the page did not scroll from the canvas area "
                             f"({page_y} -> {surface_y(page_after_nodes)})")
        print(f"PASS A the page scrolls when the gesture starts outside an inner scroll "
              f"(canvas {page_y} -> {surface_y(page_after_nodes)} px)")
        screenshot("gate-scrolled")

        nodes = layout(local)
        candidates = [node for node in nodes if node.get("text", "").startswith("瓦片 ")]
        if not candidates:
            raise SystemExit("FAIL no parameter tile on screen")
        tile = candidates[0]
        index = tile["text"].split()[-1]
        tap(tile)
        wait(local, f"grid selection {index}", lambda nodes: f"grid {index}" in status(nodes))
        wait(local, "the checked tile label", lambda nodes: text(nodes, f"✓ 瓦片 {index}"))
        print(f"PASS C two-column tile grid selects and redraws its label (tile {index})")
        screenshot("gate-grid-selected")

        nodes = layout(local)
        label = text(nodes, "亮度")[0]
        values = sorted((node for node in nodes if node.get("text") == "50" and visible(node)),
                        key=lambda node: bounds(node)[1])
        value_node = values[0]
        left = bounds(label)[2]
        right = bounds(value_node)[0]
        x = left + int((right - left) * 0.8)
        y = center(value_node)[1]
        run("shell", f"uitest uiInput click {x} {y}")
        time.sleep(1.0)
        try:
            wait(local, "slider value near 80", lambda nodes: 62 <= (field(nodes, "slider") or 0) <= 92, attempts=8)
        except SystemExit:
            raise SystemExit(f"FAIL slider did not take the tap at 80%: {status(layout(local))}")
        print(f"PASS D slider takes a tap on its track ({status(layout(local))})")
        screenshot("gate-slider")

        reset = wait(local, "the reset control", lambda nodes: text(nodes, "还原"))
        tap(reset[0])
        wait(local, "slider back to 50", lambda nodes: field(nodes, "slider") == 50)
        print("PASS D slider reset restores the default value")

        layer_button = wait(local, "the overlay button", lambda nodes: text(nodes, "层上按钮"))
        tap(layer_button[0])
        wait(local, "overlay tap 1", lambda nodes: "overlay 1" in status(nodes))
        print("PASS B the panel over the nativeSurface is on top and takes taps")

        pad = wait(local, "the drag pad", lambda found: [
            node for node in found if node.get("text", "").startswith("拖拽 drag ")])
        x1, y1, x2, y2 = bounds(pad[0])
        y = (y1 + y2) // 2
        run("shell", f"uitest uiInput swipe {x1 + 20} {y} {x1 + 260} {y} 400")
        time.sleep(1.0)
        try:
            wait(local, "a drag translation", lambda nodes: (field(nodes, "drag") or 0) > 40, attempts=10)
        except SystemExit:
            raise SystemExit(f"FAIL DragGesture saw no translation: {status(layout(local))}")
        print(f"PASS E DragGesture receives a pointer stream ({status(layout(local))})")
        screenshot("gate-drag")

        nodes = layout(local)
        surfaces = [node for node in nodes
                    if node.get("id", "").startswith("swift-native-surface") and visible(node)]
        if not surfaces:
            raise SystemExit("FAIL no nativeSurface node in the tree")
        x1, y1, x2, y2 = bounds(surfaces[0])
        print(f"INFO nativeSurface node: {x2 - x1}x{y2 - y1} px at ({x1},{y1})")
        overlay_x1, overlay_y1, overlay_x2, overlay_y2 = bounds(layer_button[0])
        if not (x1 < overlay_x1 and overlay_x2 < x2 and y1 < overlay_y1 and overlay_y2 < y2):
            raise SystemExit("FAIL the overlay is not inside the surface bounds")
        print("PASS B overlay geometry sits inside the surface bounds")
        screenshot("gate-final")


if __name__ == "__main__":
    main()
