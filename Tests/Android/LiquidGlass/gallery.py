"""Check Gallery interactions on a dedicated emulator, starting at Catalog or Buttons & Styles."""
import argparse
import re
import subprocess
import time
import xml.etree.ElementTree as ET

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("serial", help="Dedicated emulator serial, e.g. emulator-5554")
parser.add_argument("package", help="Gallery application ID")
args = parser.parse_args()
if not re.fullmatch(r"emulator-\d+", args.serial) or not re.fullmatch(r"[\w.]+", args.package):
    parser.error("Use a local emulator and a package name")


def adb(*cmd):
    return subprocess.check_output(["adb", "-s", args.serial, *cmd], text=True, timeout=15)


def guard(x, y):
    # Stop on user activity, external overlays, a different app or an unowned popup.
    def idle():
        return adb("shell", "dumpsys power | grep mLastUserActivityTime")

    last = idle()
    time.sleep(0.5)
    if last != idle():
        raise RuntimeError("User activity detected")
    focus = adb("shell", "dumpsys window | grep mCurrentFocus")
    match = re.search(r"Window\{(\w+) ", focus)
    windows = adb("shell", "dumpsys input")
    if "TouchStatesByDisplay: <no displays touched>" not in windows:
        raise RuntimeError("Touch in progress")
    lines = [line for line in windows.splitlines() if "displayId=0, inputConfig=" in line]
    owner = args.package + "/"
    if not match or not any("name=" + match[1] + " " in line and owner in line for line in lines):
        raise RuntimeError("Gallery does not have focus")
    for line in lines:
        if any(flag in line for flag in ("NOT_VISIBLE", "NOT_TOUCHABLE", "SPY")):
            continue
        region = line.partition("touchableRegion=")[2].partition("ownerPid")[0]
        for a, b, c, d in re.findall(r"\[(-?\d+),(-?\d+)\]\[(-?\d+),(-?\d+)\]", region):
            if int(a) <= x < int(c) and int(b) <= y < int(d):
                if owner in line:
                    return
                raise RuntimeError("Another window covers the target")
    raise RuntimeError("Missing touchable region")


def screen():
    # A transitioning window can temporarily have no accessibility root.
    # Retry reads only, never a gesture that could already have been applied.
    for _ in range(3):
        time.sleep(1)
        data = adb("exec-out", "uiautomator", "dump", "/dev/tty")
        start = data.find("<hierarchy")
        end = data.find("</hierarchy>")
        if start < 0 or end < start:
            continue
        root = ET.fromstring(data[start:end] + "</hierarchy>")
        labels = {n.get("text") or n.get("content-desc"): n.get("bounds") for n in root.iter("node")
                  if n.get("package") == args.package}
        if labels:
            return labels
    raise RuntimeError("Gallery accessibility tree unavailable")


def select(label, expected, hold=False):
    global labels
    x1, y1, x2, y2 = map(int, re.findall(r"-?\d+", labels[label]))
    x, y = (x1 + x2) // 2, (y1 + y2) // 2
    guard(x, y)
    point = (str(x), str(y))
    if hold:
        adb("shell", "input", "swipe", *point, *point, "850")
    else:
        adb("shell", "input", "tap", *point)
    labels = screen()
    if expected not in labels:
        raise RuntimeError(f"Missing {expected!r} after {label!r}")
    print(f"{label} → {expected}", flush=True)


if adb("shell", "getprop", "ro.kernel.qemu").strip() != "1":
    raise RuntimeError("Physical devices are excluded")
labels = screen()
if "Join" not in labels:
    select("Buttons & Styles", "Join")
select("Join", "Joined")
select("Separate", "Glass")
select("Increment", "Reset (5)")
select("+", "Reset (6)")
select("Clear count", "Reset (0)")
select("Long press for actions", "Add one", hold=True)
select("Add one", "Added one")
