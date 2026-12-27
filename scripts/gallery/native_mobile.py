"""Exercise the installed native Gallery on an explicit Android or HarmonyOS device."""
import argparse
import json
import re
import subprocess
import time
import xml.etree.ElementTree as ET


class Gallery:
    def __init__(self, args):
        self.android = args.platform == "android"
        self.bridge = [args.bridge or ("adb" if self.android else "hdc"),
                       "-s" if self.android else "-t", args.device, "shell"]
        self.package = "dev.crossswift.examples.gallery." + ("compose" if self.android else "arkui")
        self.path = "/data/local/tmp/crossswift-gallery-" + str(time.time_ns()) + (".xml" if self.android else ".json")

    def shell(self, *args):
        return subprocess.check_output(self.bridge + list(map(str, args)), timeout=25, text=True)

    def launch(self):
        if self.android:
            self.shell("am", "start", "-W", "-a", "android.intent.action.MAIN", "-c",
                       "android.intent.category.LAUNCHER", "-f", "0x10200000",
                       "-n", self.package + "/.MainActivity")
        else:
            self.shell("aa", "start", "-a", "EntryAbility", "-b", self.package)
        time.sleep(1)

    def guard(self):
        if self.android:
            displays = self.shell("dumpsys", "window", "displays")
            primary = re.search(r"(?ms)^\s*Display: mDisplayId=0\b(.*?)(?=Display: mDisplayId=|\Z)", displays)
            ok = primary and re.search(r"mCurrentFocus=.*?" + re.escape(self.package) + "/", primary[1])
        else:
            processes = self.shell("aa", "dump", "-a")
            pid = re.search(r"process name \[" + re.escape(self.package) +
                            r"\]\s+pid #(\d+)[^\n]*\s+state #FOREGROUND", processes)
            windows = self.shell("hidumper -s WindowManagerService -a '-a'")
            focus = re.search(r"(?m)^Focus window:\s*(\d+)", windows)
            ok = pid and focus and any(row[2:4] == [pid[1], focus[1]]
                                       for row in map(str.split, windows.splitlines()))
        if not ok:
            raise RuntimeError("Gallery does not have focus, refusing input")

    def nodes(self):
        self.guard()
        if self.android:
            self.shell("uiautomator", "dump", self.path)
            root = ET.fromstring(self.shell("cat", self.path))
            return [n.attrib for n in root.iter("node") if n.get("package") == self.package]
        self.shell("uitest", "dumpLayout", "-p", self.path)
        root = json.loads(self.shell("cat", self.path))

        def walk(node, owner=None):
            attrs = node["attributes"]
            owner = attrs.get("bundleName", owner)
            if owner == self.package:
                yield attrs
            for child in node["children"]:
                yield from walk(child, owner)

        return list(walk(root))

    def find(self, text):
        for _ in range(4):
            for node in self.nodes():
                if node.get("text") == text:
                    return list(map(int, re.findall(r"-?\d+", node["bounds"])))
            time.sleep(0.4)
        raise RuntimeError("Missing Gallery control: " + text)

    def tap(self, text):
        left, top, right, bottom = self.find(text)
        if not (0 <= left < right and 0 <= top < bottom):
            raise RuntimeError("Invalid control bounds")
        self.guard()
        cmd = ["input", "tap"] if self.android else ["uitest", "uiInput", "click"]
        self.shell(*cmd, (left + right) // 2, (top + bottom) // 2)
        time.sleep(0.65)

    def key(self, key):
        self.guard()
        if self.android:
            self.shell("input", "keyevent", "KEYCODE_" + key.upper())
        else:
            self.shell("uitest", "uiInput", "keyEvent", key)
        time.sleep(1)

    def check_search(self):
        nodes = self.nodes()
        field = next(n for n in nodes if n.get("class") == "android.widget.EditText"
                     or n.get("type") == "Search")
        left, top, right, bottom = map(int, re.findall(r"-?\d+", field["bounds"]))
        if not (0 <= left < right and 0 <= top < bottom):
            raise RuntimeError("Invalid search field bounds")
        x, y = (left + right) // 2, (top + bottom) // 2
        self.guard()
        if self.android:
            self.shell("input", "tap", x, y)
            time.sleep(0.6)
            self.guard()
            self.shell("input", "text", "zznomatch")
        else:
            self.shell("uitest", "uiInput", "inputText", x, y, "zznomatch")
        time.sleep(0.8)
        self.key("Back")
        self.find("No matching components" if self.android else "No Matching Components")
        self.tap("Show All Components" if self.android else "Reset Filters")
        print("Search, keyboard dismissal and reset passed", flush=True)

    def check_scroll(self, title):
        nodes = self.nodes()
        bounds = [list(map(int, re.findall(r"-?\d+", n["bounds"]))) for n in nodes]
        width = max(b[2] for b in bounds)
        height = max(b[3] for b in bounds)
        x, low, high = width // 2, height * 3 // 4, height // 4
        cmd = ["input", "swipe"] if self.android else ["uitest", "uiInput", "swipe"]
        for start, end in [(low, high), (high, low)]:
            self.guard()
            self.shell(*cmd, x, start, x, end, 420 if self.android else 2200)
            time.sleep(1)
            if start == low and any(n.get("text") == title and n["bounds"] == initial["bounds"]
                                    for n in self.nodes() for initial in nodes if initial.get("text") == title):
                raise RuntimeError("Catalog did not scroll")
        self.find(title)
        print("Catalog scroll passed", flush=True)

    def run(self):
        title = "Buttons & Icon Buttons" if self.android else "Buttons & IconButton"
        before = "Filled Action · 4" if self.android else "Primary (3)"
        after = "Filled Action · 5" if self.android else "Primary (4)"
        # Start each run from a new demo session, preserving installed app data.
        if self.android:
            self.shell("am", "force-stop", self.package)
        else:
            self.shell("aa", "force-stop", self.package)
        self.launch()
        self.tap(title)
        self.tap(before)
        self.find(after)
        print("Detail action passed", flush=True)
        self.key("Home")
        self.launch()
        self.find(after)
        print("Resume preserved the counter", flush=True)
        self.key("Back")
        self.find(title)
        self.find("Quick Search" if self.android else "HarmonyOS Design Catalog")
        print("System back returned to the catalog", flush=True)
        self.check_search()
        self.find(title)
        self.check_scroll(title)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("platform", choices=["android", "harmony"])
    parser.add_argument("--device", required=True)
    parser.add_argument("--bridge", help="Path to adb or hdc")
    gallery = Gallery(parser.parse_args())
    try:
        gallery.run()
    finally:
        gallery.shell("rm", "-f", gallery.path)
