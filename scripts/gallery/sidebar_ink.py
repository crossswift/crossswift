# /// script
# requires-python = ">=3.9"
# dependencies = ["Pillow>=10", "numpy>=1.24", "scikit-image>=0.22"]
# ///
"""Audit sidebar contrast at native resolution, separately from logical SSIM."""

import argparse
import csv
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image

from compare import REFERENCE


def contrast(image, rect, scale):
    """Return peak contrast and integrated contrast in square logical points.

    Use the same reference rectangle on every host. These are diagnostics
    for monochrome ink on a flat surface, not inferred font weights or alpha.
    """
    x, y, w, h = rect
    left, top, right, bottom = (round(v * scale) for v in (x, y, x + w, y + h))
    if left < 0 or top < 0 or right > image.shape[1] or bottom > image.shape[0]:
        raise ValueError("Text rectangle exceeds the captured window")
    patch = image[top:bottom, left:right].astype(float)
    background = np.median(patch, axis=(0, 1))
    extreme = 255 if background.mean() < 128 else 0
    delta = extreme - background
    amount = np.clip((patch - background) @ delta / (delta @ delta), 0, 1)
    return round(float(amount.max()), 4), round(float(amount.sum()) / scale**2, 2)


def sidebar(nodes):
    (outline,) = (node["rect"] for node in nodes if node.get("AXRole") == "AXOutline")
    x, y, w, h = outline
    for node in nodes:
        role = node.get("AXRole")
        if role not in ("AXStaticText", "AXHeading") or "rect" not in node:
            continue
        left, top, width, height = node["rect"]
        if x <= left and left + width <= x + w and y <= top and top + height <= y + h:
            yield role, node.get("AXValue") or node.get("AXDescription"), node["rect"]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("directory", type=Path)
    parser.add_argument("--reference", type=Path, default=REFERENCE)
    parser.add_argument("--windows-scale", type=float, required=True)
    parser.add_argument("--linux-scale", type=float, required=True)
    parser.add_argument("pages", nargs="+")
    args = parser.parse_args()
    writer = csv.writer(sys.stdout, lineterminator="\n")
    writer.writerow(["scene", "role", "title", "host", "peak", "ink_area_pt2"])
    for page in args.pages:
        meta = json.loads((args.reference / (page + ".json")).read_text())
        size = meta["nodes"][0]["rect"][2:]
        for host, folder, scale in [
            ("macos", args.reference, 2),
            ("windows", args.directory / "windows", args.windows_scale),
            ("linux", args.directory / "linux", args.linux_scale),
        ]:
            if host != "macos":
                active = json.loads((folder / "activation.json").read_text()).get(page)
                if active is not meta["active"]:
                    raise ValueError(f"Activation mismatch for {host}/{page}")
            with Image.open(folder / (page + ".png")) as image:
                if image.size != tuple(round(v * scale) for v in size):
                    raise ValueError(f"Unexpected scale for {host}/{page}")
                # Measure device RGB before resampling or profile conversion.
                pixels = np.asarray(image.convert("RGB"))
            for role, title, rect in sidebar(meta["nodes"]):
                writer.writerow(
                    [page, role, title, host, *contrast(pixels, rect, scale)]
                )


if __name__ == "__main__":
    main()
