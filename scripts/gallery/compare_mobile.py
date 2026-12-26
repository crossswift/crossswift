"""Compare unscrolled MobileUIGallery Catalog captures across phone hosts."""

import argparse
import json
from itertools import groupby
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw


def normalize(image):
    if image.height <= image.width:
        raise ValueError("expected a portrait phone capture")
    return image.convert("RGB").resize((390, round(image.height * 390 / image.width)))


def measure(image):
    gray = np.asarray(normalize(image)).mean(axis=2)
    dark = bool(np.median(gray[:, :9]) < 128)
    # The gutter between the card corner and the icon column is uninterrupted
    # by text and separators. Skip short runs from search and toolbar chrome.
    gutter = np.median(gray[:, 21:27], axis=1)
    inside = (gutter > 15) & (gutter < 50) if dark else gutter > 248
    cards = []
    y = 0
    for filled, rows in groupby(inside):
        height = sum(1 for _ in rows)
        if filled and height >= 55:
            cards.append((y, height))
        y += height
    if len(cards) < 2 or cards[0][0] < 120:
        raise ValueError("missing Catalog overview or Actions group")

    top, overview = cards[0]
    actions_top, actions = cards[1]
    # Anchor to the overview, so a taller status bar cancels out.
    title = gray[top - 120 : top - 55, 150:240]
    ys, xs = np.where(title > 130 if dark else title < 115)
    if (len(xs) < 80 or abs(xs.mean() - 45) > 8
            or not 40 <= np.ptp(xs) <= 76 or not 9 <= np.ptp(ys) <= 24):
        raise ValueError("expected centered inline Catalog title")
    return dict(dark=dark, title_gap=round(120 - (ys.min() + ys.max()) / 2),
                overview=overview, actions=actions, section_gap=actions_top - top - overview)


def compare(reference, candidate):
    errors = []
    if reference["dark"] != candidate["dark"]:
        errors.append("appearance")
    for key, tolerance in (("title_gap", 12), ("section_gap", 14),
                           ("overview", reference["overview"] * 0.20),
                           ("actions", reference["actions"] * 0.20)):
        if abs(reference[key] - candidate[key]) > tolerance:
            errors.append(key)
    return errors


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reference", type=Path)
    parser.add_argument("candidates", type=Path, nargs="+")
    parser.add_argument("--output", type=Path, help="side-by-side PNG for review")
    args = parser.parse_args()
    paths = [args.reference, *args.candidates]
    images = []
    failed = False
    for index, path in enumerate(paths):
        with Image.open(path) as image:
            images.append(normalize(image))
        try:
            metrics = measure(images[-1])
        except ValueError as error:
            parser.error(f"{path}: {error}")
        if index == 0:
            reference = metrics
        errors = compare(reference, metrics)
        print(json.dumps(dict(file=str(path), metrics=metrics, failures=errors)))
        failed |= bool(errors)
    if args.output:
        board = Image.new("RGB", (400 * len(images), max(i.height for i in images) + 36), "#313239")
        draw = ImageDraw.Draw(board)
        for i, (path, image) in enumerate(zip(paths, images)):
            draw.text((i * 400 + 10, 8), path.stem, fill="white")
            board.paste(image, (i * 400 + 5, 30))
        board.save(args.output)
    return int(failed)


if __name__ == "__main__":
    raise SystemExit(main())
