#!/usr/bin/env python3
"""End-to-end HarmonyOS emulator verification for SwiftArkUIMVP via hdc + uitest."""

import json
import os
import re
import subprocess
import sys
import time

HDC = os.environ.get(
    "HDC_BIN",
    "/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/toolchains/hdc",
)
TARGET = os.environ.get("HDC_TARGET", "127.0.0.1:5555")
BUNDLE = "dev.crossswiftui.swiftarkui.mvp"
OUT_DIR = sys.argv[1] if len(sys.argv) > 1 else "/tmp/swift-arkui-mvp"


def hdc(*args: str) -> str:
    r = subprocess.run([HDC, "-t", TARGET, *args], capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(f"hdc {' '.join(args)} failed ({r.returncode}): {r.stdout}\n{r.stderr}")
    return r.stdout


def dump_nodes(tag: str) -> list[dict]:
    remote_path = f"/data/local/tmp/mvp_{tag}.json"
    hdc("shell", "uitest", "dumpLayout", "-p", remote_path)
    raw = hdc("shell", "cat", remote_path)
    tree = json.loads(raw)
    out: list[dict] = []

    def walk(node: dict, in_app: bool = False) -> None:
        a = node.get("attributes", {})
        if a.get("bundleName") == BUNDLE:
            in_app = True
        if in_app:
            out.append(a)
        for ch in node.get("children", []):
            walk(ch, in_app)

    walk(tree)
    return out


def center(bounds_str: str) -> tuple[int, int]:
    x1, y1, x2, y2 = [int(v) for v in re.findall(r"-?\d+", bounds_str)]
    return (x1 + x2) // 2, (y1 + y2) // 2


def click_xy(x: int, y: int) -> None:
    hdc("shell", "uitest", "uiInput", "click", str(x), str(y))
    time.sleep(0.6)


def summarize(nodes: list[dict], label: str) -> None:
    print(f"=== {label} ({len(nodes)} app nodes) ===")
    for n in nodes:
        t = n.get("type", "")
        txt = n.get("text", "")
        chk = n.get("checked", "")
        b = n.get("bounds", "")
        if t in (
            "Navigation",
            "Tabs",
            "TabBar",
            "TabContent",
            "Button",
            "Toggle",
            "List",
            "ListItemGroup",
            "ListItem",
            "Path",
            "Text",
        ):
            extra = f" checked={chk}" if t == "Toggle" else ""
            txt_s = f" text={txt!r}" if txt else ""
            print(f"  {t}{txt_s}{extra} bounds={b}")


def main() -> None:
    # Fresh launch so initial state is deterministic (clicks=0, notifications=ON, autoSync=OFF)
    hdc("shell", "aa", "force-stop", BUNDLE)
    time.sleep(0.4)
    hdc("shell", "aa", "start", "-b", BUNDLE, "-a", "EntryAbility")
    time.sleep(1.5)

    nodes = dump_nodes("init")
    summarize(nodes, "INITIAL")

    assert any(n.get("type") == "Navigation" for n in nodes), "Missing native Navigation"
    assert any(n.get("type") == "Tabs" for n in nodes), "Missing native Tabs"
    assert any("Live Counter: 0" in n.get("text", "") for n in nodes), "Expected initial Live Counter: 0"

    # Tap Increment (+1)
    inc_btn = next(n for n in nodes if n.get("text") == "Increment (+1)")
    cx, cy = center(inc_btn["bounds"])
    print(f"-> Tapping Increment (+1) at ({cx}, {cy})")
    click_xy(cx, cy)

    nodes = dump_nodes("after_inc1")
    assert any("Live Counter: 1" in n.get("text", "") for n in nodes), "Expected Live Counter: 1"
    print("PASS: Increment (+1) -> Live Counter: 1")

    # Tap Boost (+5)
    boost_btn = next(n for n in nodes if n.get("text") == "Boost (+5)")
    cx, cy = center(boost_btn["bounds"])
    print(f"-> Tapping Boost (+5) at ({cx}, {cy})")
    click_xy(cx, cy)

    nodes = dump_nodes("after_boost5")
    assert any("Live Counter: 6" in n.get("text", "") for n in nodes), "Expected Live Counter: 6"
    print("PASS: Boost (+5) -> Live Counter: 6")

    # Toggle Auto Sync switch (currently checked == 'false')
    toggles = [n for n in nodes if n.get("type") == "Toggle"]
    print(f"Found {len(toggles)} toggles:", [(t.get("checked"), t.get("bounds")) for t in toggles])
    off_toggle = next(t for t in toggles if t.get("checked") == "false")
    cx, cy = center(off_toggle["bounds"])
    print(f"-> Tapping Auto Sync Toggle at ({cx}, {cy})")
    click_xy(cx, cy)

    nodes = dump_nodes("after_toggle")
    summarize(nodes, "AFTER TAB 1 INTERACTIONS")
    assert any("Auto Sync Enabled" in n.get("text", "") for n in nodes), "Expected Auto Sync Enabled"
    assert any("Auto Sync: ON" in n.get("text", "") for n in nodes), "Expected Auto Sync: ON"
    print("PASS: Auto Sync Toggle flipped to ON")

    # Capture Tab 1 Controls screenshot
    tab1_local = os.path.join(OUT_DIR, "tab1_controls.jpeg")
    hdc("shell", "snapshot_display", "-f", "/data/local/tmp/tab1_controls.jpeg")
    hdc("file", "recv", "/data/local/tmp/tab1_controls.jpeg", tab1_local)
    print(f"SCREENSHOT_TAB1={tab1_local}")

    # Tap List tab
    list_tab = next(n for n in nodes if n.get("text") == "List")
    cx, cy = center(list_tab["bounds"])
    print(f"-> Tapping List tab at ({cx}, {cy})")
    click_xy(cx, cy)
    time.sleep(0.5)

    nodes = dump_nodes("tab2_list")
    summarize(nodes, "TAB 2 LIST")
    assert any(n.get("type") == "List" for n in nodes), "Missing native List"
    assert any(n.get("type") == "ListItemGroup" for n in nodes), "Missing native ListItemGroup"
    assert any(n.get("type") == "ListItem" for n in nodes), "Missing native ListItem"
    assert any(n.get("text") == "Components" for n in nodes), "Missing Components group header"
    assert any(n.get("text") == "6" for n in nodes), "Missing live counter 6 in List tab"
    assert any(n.get("type") == "Path" for n in nodes), "Missing Path vector icons"
    print("PASS: Tab 2 List + ListItemGroup + ListItem + Path vector icons verified")

    # Capture Tab 2 List screenshot
    tab2_local = os.path.join(OUT_DIR, "tab2_list.jpeg")
    hdc("shell", "snapshot_display", "-f", "/data/local/tmp/tab2_list.jpeg")
    hdc("file", "recv", "/data/local/tmp/tab2_list.jpeg", tab2_local)
    print(f"SCREENSHOT_TAB2={tab2_local}")

    pid = hdc("shell", "pidof", BUNDLE).strip()
    print(f"PROCESS_ALIVE_PID={pid}")
    assert pid, "App process is not running!"
    print("ALL_VERIFY_CHECKS_PASSED")


if __name__ == "__main__":
    main()
