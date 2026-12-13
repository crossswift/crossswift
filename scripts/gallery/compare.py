# /// script
# requires-python = ">=3.9"
# dependencies = ["Pillow>=10", "numpy>=1.24", "scikit-image>=0.22"]
# ///
"""Compare unmasked Gallery windows and individual controls in logical points."""

import argparse
import csv
import io
import json
from collections import Counter
from functools import lru_cache
from pathlib import Path

import numpy as np
from PIL import Image, ImageCms
from skimage.measure import label, regionprops
from skimage.metrics import structural_similarity

# AX roles are also used to define measured regions when a composed target
# has no matching semantics. A generic group may supply geometry only.
TARGET_ROLES = {
    "AXButton": ("ControlType.Button", "push button"),
    "AXCheckBox": ("ControlType.CheckBox", "check box", "toggle button"),
    "AXStaticText": ("ControlType.Text", "label"),
    "AXHeading": ("heading",),
    "AXLink": ("ControlType.Hyperlink", "link"),
    "AXImage": ("ControlType.Image", "image"),
    "AXSlider": ("ControlType.Slider", "slider"),
    "AXTextField": ("ControlType.Edit", "entry", "password text"),
    "AXTextArea": ("ControlType.Document", "text"),
    "AXProgressIndicator": ("ControlType.ProgressBar", "progress bar"),
    "AXBusyIndicator": ("ControlType.ProgressBar", "progress bar"),
    "AXRadioButton": ("ControlType.RadioButton", "radio button"),
    "AXRadioGroup": ("grouping",),
    "AXMenuButton": ("ControlType.MenuItem", "menu button"),
    "AXPopUpButton": ("ControlType.ComboBox", "combo box"),
    "AXIncrementor": ("ControlType.Spinner", "spin button"),
    "AXTabGroup": ("ControlType.Tab", "page tab list"),
    "AXScrollBar": ("ControlType.ScrollBar", "scroll bar"),
    "AXScrollArea": ("ControlType.Pane", "scroll pane"),
    "AXOutline": ("ControlType.Tree", "tree"),
    "AXSplitter": ("ControlType.Thumb", "split pane"),
    "AXToolbar": ("ControlType.ToolBar", "tool bar"),
}
ROLES = tuple(TARGET_ROLES)
REFERENCE = Path(".dazzbuild/goldens/gallery/macos-27.2.1-2x")


def logical(path, size, scale):
    with Image.open(path) as image:
        if image.size != tuple(round(x * scale) for x in size):
            raise ValueError(f"{path}: {image.size} at {scale}x is not {size}")
        if "icc_profile" in image.info:
            image = ImageCms.profileToProfile(
                image,
                ImageCms.ImageCmsProfile(io.BytesIO(image.info["icc_profile"])),
                ImageCms.createProfile("sRGB"),
                outputMode="RGB",
            )
        image = image.convert("RGB").resize(size, Image.Resampling.LANCZOS)
        if np.std(np.asarray(image)) < 1:
            raise ValueError(f"{path}: empty capture")
        return np.asarray(image)


def ssim(a, b):
    return float(structural_similarity(a, b, channel_axis=2, data_range=255))


def stack_chips(rgb):
    # Detect rows by connectivity and order, independently on each platform.
    # The spacer row fills its parent, the next three rows form three columns.
    saturated = np.ptp(rgb, axis=2) > 80
    rows = {}
    for region in regionprops(label(saturated)):
        y, x, bottom, right = region.bbox
        w, h = right - x, bottom - y
        if 38 <= w <= 160 and 21 <= h <= 35 and region.area > 0.5 * w * h:
            top = next((k for k in rows if abs(y - k) <= 1), y)
            rows.setdefault(top, []).append([int(x), int(y), int(w), int(h)])
    triples = [sorted(rows[k]) for k in sorted(rows) if len(rows[k]) == 3]

    # Include the trailing chip's width. The leading-edge distance alone
    # excludes a complete, visible spacer row in a compact window.
    def span(row):
        return row[-1][0] + row[-1][2] - row[0][0]

    if len(triples) != 4 or span(triples[0]) <= max(
        rgb.shape[1] / 2, *(span(row) for row in triples[1:])
    ):
        raise ValueError("Missing spacer or vertical stack rows")
    columns = ("Leading", "Center", "Trailing")
    chips = dict(zip(columns, triples[0]))
    for row, items in enumerate(triples[1:], 1):
        for alignment, rect in zip(columns, items):
            chips[f"{alignment}-{row}"] = rect
    return chips


def chip_pairs(references, candidates, expected, measured, scale):
    """Pair repeated labels only when both trees identify the same distinct chips."""

    def owners(nodes, chips, factor):
        result = {}
        for node in nodes:
            if "rect" not in node:
                return {}
            x, y, w, h = node["rect"]
            if w <= 0 or h <= 0:
                return {}
            cx, cy = (x + w / 2) / factor, (y + h / 2) / factor
            matches = [
                key
                for key, (left, top, width, height) in chips.items()
                if left < cx < left + width and top < cy < top + height
            ]
            if len(matches) != 1 or matches[0] in result:
                return {}
            result[matches[0]] = node
        return result

    before = owners(references, expected, 1)
    after = owners(candidates, measured, scale)
    if not before or before.keys() != after.keys():
        return {}
    return {id(node): (key, after[key]) for key, node in before.items()}


@lru_cache(maxsize=128)
def corner_templates(side, left, top):
    # Compare coverage against a family of antialiased circular corners at
    # quarter-point intervals. The effective radius is a diagnostic, not a
    # substitute for checking the complete contour or continuous curvature.
    samples = 16
    axis = (np.arange(side * samples) + 0.5) / samples
    radii = np.arange(0, side + 0.25, 0.25)[:, None, None]
    dx = np.maximum(0, radii + left - axis)
    dy = np.maximum(0, radii + top - axis)
    inside = dx**2 + dy.transpose(0, 2, 1) ** 2 <= radii**2
    return inside.reshape(len(radii), side, samples, side, samples).mean(axis=(2, 4))


def chip_corners(image, rect):
    x, y, w, h = rect
    side = min(10, w // 2, h // 2)
    if (
        x < 2
        or y < 2
        or side < 3
        or x + w + 2 > image.shape[1]
        or y + h + 2 > image.shape[0]
    ):
        raise ValueError("Incomplete corner")
    chip = image[y - 2 : y + h + 2, x - 2 : x + w + 2].astype(float)
    result = []
    for view in (chip, chip[:, ::-1], chip[::-1], chip[::-1, ::-1]):
        outside = view[0, 2 + w // 2]
        inside = view[6, 2 + w // 2]
        delta = inside - outside
        if np.linalg.norm(delta) < 50:
            raise ValueError("Insufficient contrast to measure chip radius")
        alpha = np.clip(((view - outside) @ delta) / (delta @ delta), 0, 1)
        # A thresholded bounding box can round either way. Estimate the
        # fractional edge from the straight section adjacent to each arc.
        # A square corner is separable even when the resampling kernel
        # softens an edge. Avoid interpreting that blur as a small arc.
        square = alpha[2, 2 + w // 2] * alpha[2 + h // 2, 2]
        if alpha[2, 2] >= square - 2 / 255:
            result.append(0.0)
            continue
        left = 2 - alpha[2 + h // 2, :4].sum()
        top = 2 - alpha[:4, 2 + w // 2].sum()
        templates = corner_templates(side, round(left * 16) / 16, round(top * 16) / 16)
        coverage = alpha[2 : side + 2, 2 : side + 2]
        errors = np.mean((templates - coverage) ** 2, axis=(1, 2))
        result.append(float(np.argmin(errors)) / 4)
    return result


def overlapping_layers(rgb):
    # The two overlapping shapes are the only large, saturated, non-banner
    # component on this page. Its centre lies in the composited intersection.
    candidates = []
    for r in regionprops(label(np.ptp(rgb, axis=2) > 80)):
        y, x, bottom, right = map(int, r.bbox)
        w, h = right - x, bottom - y
        if w >= 80 and h >= 60 and 1 < w / h < 2 and r.area > w * h / 2:
            candidates.append([x, y, w, h])
    if len(candidates) != 1:
        raise ValueError(f"Expected one overlapping pair, got {candidates}")
    x, y, w, h = candidates[0]
    return candidates[0], rgb[y + h // 2, x + w // 2].tolist()


def exposed_layers(rgb, pair):
    """Find each fill separately. Only use the uncovered outer corner for radius."""
    x, y, w, h = pair
    area = rgb[y : y + h, x : x + w].astype(float)
    difference = area[:, :, 2] - area[:, :, 0]
    layers = {}
    for name, mask in (("blue", difference > 80), ("orange", difference < -80)):
        parts = [r for r in regionprops(label(mask)) if r.area > w * h * 0.1]
        if len(parts) != 1:
            raise ValueError(f"Ambiguous {name} layer")
        top, left, bottom, right = map(int, parts[0].bbox)
        rect = [x + left, y + top, right - left, bottom - top]
        layers[name] = rect
    return layers


def layer_radius(rgb, rect, other):
    # Bound the sampling area by the exposed strips. The two straight
    # segments adjacent to the outside corner must not enter the overlap.
    x, y, w, h = rect
    dx, dy = other[0] - x, other[1] - y
    side = min(abs(dx) - 3, abs(dy) - 3, w // 2, h // 2, 20)
    if side < 3 or dx * dy <= 0 or x < 2 or y < 2:
        raise ValueError("Cannot isolate the exposed corner")
    area = rgb[y - 2 : y + h + 2, x - 2 : x + w + 2].astype(float)
    if area.shape[:2] != (h + 4, w + 4):
        raise ValueError("Incomplete exposed corner")
    if dx < 0:
        area = area[::-1, ::-1]
    inside, outside = area[6, 2 + side], area[0, 2 + side]
    delta = inside - outside
    if np.linalg.norm(delta) < 50:
        raise ValueError("Missing contrast on exposed layer")
    coverage = np.clip(((area - outside) @ delta) / (delta @ delta), 0, 1)
    left = 2 - coverage[2 + side, :4].sum()
    top = 2 - coverage[:4, 2 + side].sum()
    templates = corner_templates(side, round(left * 16) / 16, round(top * 16) / 16)
    errors = (templates - coverage[2 : side + 2, 2 : side + 2]) ** 2
    selected = int(errors.mean(axis=(1, 2)).argmin())
    if selected == len(templates) - 1:
        raise ValueError("Corner exceeds exposed sampling area")
    return selected / 4


def layer_regions(reference, actual, rect, target):
    original, observed = exposed_layers(reference, rect), exposed_layers(actual, target)
    details = {}
    for key, other in (("blue", "orange"), ("orange", "blue")):
        first, second = original[key], observed[key]
        x, y, w, h = first
        area = np.s_[y : y + h, x : x + w]
        radius = layer_radius(reference, first, original[other])
        measured = layer_radius(actual, second, observed[other])
        details[f"layers-{key}"] = {
            "reference": first,
            "actual": second,
            "delta": [v - u for u, v in zip(first, second)],
            "reference_radii": [radius],
            "actual_radii": [measured],
            "radius_delta": [measured - radius],
            "ssim": ssim(reference[area], actual[area]),
        }
    return details


def gaps(chips):
    distances = {}
    for left, right in (("Leading", "Center"), ("Center", "Trailing")):
        distances[f"{left}-{right}"] = chips[right][0] - chips[left][0] - chips[left][2]
    for column in ("Leading", "Center", "Trailing"):
        for i in (1, 2):
            first = chips[f"{column}-{i}"]
            second = chips[f"{column}-{i + 1}"]
            distances[f"{column}-{i}-{i + 1}"] = second[1] - first[1] - first[3]
    return distances


def chip_ink(image, rect):
    # Compare visible glyphs separately from control bounds. A baseline
    # cannot be certified from these pixels, especially with descenders.
    x, y, w, h = rect
    interior = image[y + 2 : y + h - 2, x + 4 : x + w - 4]
    foreground = np.min(interior, axis=2) >= 190
    rows, columns = np.where(foreground)
    if len(rows) == 0:
        raise ValueError("Missing chip text")
    return {
        "ink_bounds": [
            int(columns.min() + 4),
            int(rows.min() + 2),
            int(columns.max() - columns.min() + 1),
            int(rows.max() - rows.min() + 1),
        ],
        "fill_srgb": np.median(interior, axis=(0, 1)).astype(int).tolist(),
    }


def segment_ink(image, box):
    # Discard only the edge for this supplementary fill/text check.
    # The separate fixed SSIM crop below includes every edge.
    x, y, w, h = box
    edge = max(1, h // 6)
    patch = image[y + edge : y + h - edge, x + edge : x + w - edge]
    fill = np.median(patch, axis=(0, 1))
    residual = (patch.astype(float) - fill).mean(axis=2)
    low, high = np.percentile(residual, [1, 99])
    polarity = 1 if high > max(35, -low) else (-1 if low < -35 else 0)
    return fill.tolist(), polarity


def segmented_selection(reference, actual, nodes, target_nodes, scale, *, active=True):
    """Match the horizontal AX radio group to an independently located selection fill."""
    groups = [
        n["rect"] for n in nodes if n.get("AXRole") == "AXRadioGroup" and "rect" in n
    ]
    options = [n for n in nodes if n.get("AXRole") == "AXRadioButton" and "rect" in n]
    for x, y, width, height in groups:
        row = [
            n
            for n in options
            if abs(n["rect"][1] - y) <= 1
            and abs(n["rect"][3] - height) <= 1
            and x <= n["rect"][0] < x + width
        ]
        if len(row) < 2:
            continue
        (selected,) = [n for n in row if n.get("AXValue") == 1]
        title = selected.get("AXDescription") or selected.get("AXTitle")
        rect = selected["rect"]
        boxes = [
            n["rect"]
            for n in target_nodes
            if n.get("text") == title
            and n.get("role", "label") in ("ControlType.Text", "label")
        ]

        neutral = None
        if not active:
            # Inactive macOS segments use a neutral fill. Define one threshold
            # from the native track and native choice, never the target image.
            def face(option):
                x, y, w, h = option["rect"]
                return np.median(
                    reference[round(y) : round(y + h), round(x) : round(x + w)],
                    axis=(0, 1),
                )

            unselected = np.median([face(n) for n in row if n is not selected], axis=0)
            filled = face(selected)
            contrast = float(np.mean(filled - unselected))
            if abs(contrast) < 5 or np.ptp(filled) > 10:
                raise ValueError("No distinct neutral selection on the native track")

            neutral = (unselected.mean(), contrast)

        def locate(image, point, rect=rect, neutral=neutral):
            # Locate the connected track containing the label centre,
            # without moving the crop or accepting a changed accent.
            if neutral is None:
                mask = image[:, :, 2].astype(int) - image[:, :, 0] > 100
            else:
                background, contrast = neutral
                shift = image.mean(axis=2) - background
                mask = (np.ptp(image, axis=2) <= 10) & (
                    shift * np.sign(contrast) >= abs(contrast) / 2
                )
            candidates = []
            for component in regionprops(label(mask)):
                top, left, bottom, right = map(int, component.bbox)
                w, h = right - left, bottom - top
                if (
                    left <= point[0] < right
                    and top <= point[1] < bottom
                    and w > h
                    and 0.5 * rect[2] <= w <= 1.5 * rect[2]
                    and 0.5 * rect[3] <= h <= 1.5 * rect[3]
                    and component.area > w * h / 2
                ):
                    candidates.append([left, top, w, h])
            return candidates[0] if len(candidates) == 1 else None

        native = locate(reference, (rect[0] + rect[2] / 2, rect[1] + rect[3] / 2))
        if not native:
            raise ValueError("Cannot isolate the native selected segment")
        actual_box = None
        if boxes:
            centers = np.array([(l + w / 2, t + h / 2) for l, t, w, h in boxes]) / scale
            if np.ptp(centers, axis=0).max() <= 1:
                actual_box = locate(actual, centers.mean(axis=0))
        x, y, w, h = native
        bounds = np.s_[y : y + h, x : x + w]
        base, ink = segment_ink(reference, native)
        color, observed = (
            segment_ink(actual, actual_box) if actual_box else (None, None)
        )
        return {
            "selected": title,
            "reference": native,
            "actual": actual_box,
            "ssim": ssim(reference[bounds], actual[bounds]),
            "reference_rgb": base,
            "target_rgb": color,
            "reference_polarity": ink,
            "target_polarity": observed,
            "text_matches": ink != 0 and ink == observed,
            "reference_fill": native,
            "actual_fill": actual_box,
            "delta": [b - a for a, b in zip(native, actual_box)]
            if actual_box
            else None,
        }
    raise ValueError("No horizontal native radio group")


def state_differences(native, target):
    """Compare explicit AX states, keeping unavailable evidence distinct."""
    errors = {}
    for ax, key in (
        ("AXEnabled", "enabled"),
        ("AXFocused", "focused"),
        ("AXSelected", "selected"),
    ):
        if ax not in native:
            continue
        # AT-SPI SENSITIVE describes the widget's responsiveness to input.
        # Preserve ENABLED separately in the raw dump (GTK 4 leaves it unset).
        actual = (
            target.get("sensitive", target.get(key))
            if ax == "AXEnabled"
            else target.get(key)
        )
        if actual != native[ax]:
            errors[key] = [native[ax], actual]
    if native.get("AXRole") in ("AXRadioButton", "AXCheckBox") and "AXValue" in native:
        key = "selected" if native["AXRole"] == "AXRadioButton" else "checked"
        if target.get(key) != native["AXValue"]:
            errors[key] = [native["AXValue"], target.get(key)]
    return errors


def blue_ink(image, rect):
    # Supplemental check for a run disappearing while the accessibility
    # label still contains its text. Retain the full, fixed SSIM region.
    x, y, w, h = map(round, rect)
    if (
        min(w, h) <= 0
        or x < 0
        or y < 0
        or x + w > image.shape[1]
        or y + h > image.shape[0]
    ):
        return None
    patch = image[y : y + h, x : x + w].astype(np.int16)
    return int(np.count_nonzero(patch[:, :, 2] - patch[:, :, 0] > 80))


def switch_track(targets, title, scale):
    # WinUI supplies a named group. GTK exposes several coincident panels
    # for the outer track and a narrower one for the thumb. Neither supplies
    # a native toggle role. Use these rectangles only for geometry and ink.
    groups = {
        tuple(n["rect"])
        for n in targets
        if n.get("text") == title
        and n["role"] in ("ControlType.Group", "ControlType.CheckBox", "toggle button")
    }
    if not groups:
        labels = [
            n["rect"]
            for n in targets
            if n.get("text") == title and n["role"] == "label"
        ]
        if len(labels) != 1:
            return None
        x, y, w, h = labels[0]
        for n in targets:
            if n.get("text") or n["role"] != "panel":
                continue
            a, b, width, height = n["rect"]
            if (
                0 <= a - x - w <= h
                and b < y + h / 2 < b + height
                and width > 1.8 * height
            ):
                groups.add((a, b, width, height))
    if len(groups) != 1:
        return None
    return [v / scale for v in groups.pop()]


def switch_thumb(image, bounds):
    x, y, w, h = map(round, bounds)
    patch = image[y : y + h, x : x + w]
    if patch.shape[:2] != (h, w) or min(w, h) < 7:
        return None
    white = patch.min(axis=2) >= 249
    candidates = []
    for component in regionprops(label(white)):
        top, left, bottom, right = map(int, component.bbox)
        if (
            right - left >= w / 3
            and bottom - top >= h / 2
            and component.area > w * h / 5
            and right - left < w * 0.8
        ):
            candidates.append([x + left, y + top, right - left, bottom - top])
    return candidates[0] if len(candidates) == 1 else None


def switch_overhang(idle, held, track):
    """Measure the exposed edges from the unpressed track, even when the
    accessibility group expands to include the pressed overlay. The inside
    edge overlaps the track and cannot be inferred from this measurement.
    """
    if track is None or held.shape != idle.shape:
        return None
    thumb = switch_thumb(idle, track)
    if not thumb:
        return None
    x, y, w, h = map(round, track)
    cx = round(thumb[0] + thumb[2] / 2)
    cy = round(y + h / 2)
    extent = h // 2
    if min(x, y, held.shape[1] - x - w, held.shape[0] - y - h) < extent:
        return None

    def distance(strip):
        # Scan from the track outwards. Use a short median across each
        # edge so an isolated changed pixel does not count as expansion.
        profile = np.median(strip.max(axis=2), axis=1)
        if len(profile) < 3 or profile.max() < 2:
            return 0
        above = np.flatnonzero(profile >= profile.max() / 2)
        return int(above[-1]) + 1 if len(above) else 0

    crop = np.s_[y - extent : y + h + extent, x - extent : x + w + extent]
    delta = np.abs(held[crop].astype(np.int16) - idle[crop])
    cx, cy = cx - x + extent, cy - y + extent
    vertical = delta[:, cx - 2 : cx + 3]
    horizontal = delta[cy - 2 : cy + 3].transpose(1, 0, 2)
    return [
        distance(horizontal[:extent][::-1]),
        distance(vertical[:extent][::-1]),
        distance(horizontal[-extent:]),
        distance(vertical[-extent:]),
    ]


def switch_regions(reference, actual, nodes, targets, scale):
    rows = {}
    for i, node in enumerate(nodes[1:]):
        previous = nodes[i]
        if (
            node.get("AXRole") != "AXCheckBox"
            or node.get("AXDescription")
            or previous.get("AXRole") != "AXStaticText"
            or "rect" not in node
        ):
            continue
        title = previous.get("AXValue")
        box = node["rect"]
        x, y, w, h = map(round, box)
        if not title or w <= 1.8 * h or h < 7:
            continue
        if x < 0 or y < 0 or y + h > reference.shape[0] or x + w > reference.shape[1]:
            raise ValueError(f"Clipped reference switch {title}")
        clip = np.s_[y : y + h, x : x + w]
        thumb = switch_thumb(reference, box)
        row = {
            "reference": box,
            "ssim": ssim(reference[clip], actual[clip]),
            "reference_thumb": thumb,
        }
        rows["switch " + title] = row
        target = switch_track(targets, title, scale)
        if not target:
            row["match"] = "missing"
            continue
        row["actual"] = target
        row["delta"] = [b - a for a, b in zip(box, target)]
        observed = switch_thumb(actual, target)
        row["target_thumb"] = observed
        row["thumb_matches"] = bool(thumb and observed)
        if thumb and observed:
            row["thumb_delta"] = [b - a for a, b in zip(thumb, observed)]
            right_side = observed[0] + observed[2] / 2 > target[0] + target[2] / 2
            row["thumb_matches"] &= right_side == bool(node["AXValue"])
    return rows


def checkbox_indicator(rgb, rect, *, label_anchor=False):
    """Find the leading square next to a title without using a fixed page position."""
    x, y, _, h = rect
    if h < 7:
        return None
    centre = y + h / 2
    left = max(0, round(x - (2 if label_anchor else 0.4) * h))
    right = min(rgb.shape[1], round(x if label_anchor else x + 1.2 * h))
    top = max(0, round(centre - h))
    bottom = min(rgb.shape[0], round(centre + h))
    patch = rgb[top:bottom, left:right].astype(float)
    if not patch.size:
        return None
    background = np.median(patch, axis=(0, 1))
    gap = np.max(np.abs(patch - background), axis=2)
    # Threshold halfway from the local surface to the solid face. Resolve
    # disconnected glyph pixels separately from the containing component.
    contrast = np.percentile(gap, 85)
    if contrast < 5:
        return None
    boxes = []
    for region in regionprops(label(gap >= contrast / 2)):
        y0, x0, y1, x1 = map(int, region.bbox)
        w, bh = x1 - x0, y1 - y0
        if (
            0.6 * h <= w <= 1.4 * h
            and abs(bh - w) <= 2
            and region.area > 0.5 * w * bh
            and abs((y0 + y1) / 2 + top - centre) < h / 3
        ):
            boxes.append([left + x0, top + y0, w, bh])
    if len(boxes) != 1:
        return None
    return boxes[0]


def checkbox_regions(reference, actual, nodes, targets, scale):
    regions = {}
    for node in nodes:
        title = node.get("AXDescription")
        if node.get("AXRole") != "AXCheckBox" or not title or "rect" not in node:
            continue
        # The button-style toggles have a wider, one-piece bordered face.
        if node["rect"][3] > 20:
            continue
        expected = checkbox_indicator(reference, node["rect"])
        if not expected:
            raise ValueError(f"Cannot isolate reference checkbox {title}")
        x, y, w, h = expected
        clip = np.s_[y : y + h, x : x + w]
        score = ssim(reference[clip], actual[clip])
        result = {"reference": expected, "ssim": score}
        regions[f"checkbox {title}"] = result
        labels = [
            n
            for n in targets
            if n.get("text") == title and n.get("role") in TARGET_ROLES["AXStaticText"]
        ]
        if len(labels) != 1:
            result["match"] = "ambiguous" if labels else "missing"
            continue
        box = checkbox_indicator(
            actual, [v / scale for v in labels[0]["rect"]], label_anchor=True
        )
        if not box:
            result["match"] = "missing"
            continue
        result["actual"] = box
        result["delta"] = [b - a for a, b in zip(expected, box)]

        # Retain the fixed native crop for SSIM. Check the mark on each
        # platform's own box as well, even when the title matches perfectly.
        def ink(image, bounds):
            x, y, w, h = bounds
            cut = image[y : y + h, x : x + w].astype(float)
            blue = cut[:, :, 2] - cut[:, :, 0] > 70
            # Disabled checks can be entirely gray. Test the contrast
            # inside the face independently of its tint and outer contour.
            interior = cut[2:-2, 2:-2]
            face = np.median(interior, axis=(0, 1))
            mark = np.max(abs(interior - face), axis=2) > 22
            return int(blue.sum()), int(mark.sum())

        result["reference_blue_pixels"], result["reference_mark_pixels"] = ink(
            reference, expected
        )
        result["target_blue_pixels"], result["target_mark_pixels"] = ink(actual, box)
        result["mark_matches"] = (result["reference_mark_pixels"] >= 4) == (
            result["target_mark_pixels"] >= 4
        )
        if node.get("AXValue") in (0, 1):
            result["mark_matches"] &= (result["reference_mark_pixels"] >= 4) == bool(
                node["AXValue"]
            )
        result["fill_matches"] = (result["reference_blue_pixels"] > w * h * 0.1) == (
            result["target_blue_pixels"] > box[2] * box[3] * 0.1
        )
    return regions


def compare(reference, actual, name, nodes, target_nodes, scale, *, active=True):
    # Compare unique text labels in the two accessibility trees. Missing and
    # ambiguous labels must stay visible in the report, not be auto-passed.
    def key(node):
        title = node.get("AXTitle") or node.get("AXDescription") or node.get("AXValue")
        return node["AXRole"], title

    counts = Counter(key(n) for n in nodes if n.get("AXRole") in ROLES)
    by_name = {}
    for candidate in target_nodes:
        if candidate.get("text"):
            by_name.setdefault(candidate["text"], []).append(candidate)
    paired = {}
    if name.startswith("stacksAndDivider-"):
        expected = stack_chips(reference)
        measured = stack_chips(actual)
        for (role, title), count in counts.items():
            if role != "AXStaticText" or not title or count < 2:
                continue
            sources = [
                node
                for node in nodes
                if node.get("AXRole") == role and key(node) == (role, title)
            ]
            targets = [
                node
                for node in by_name.get(title, [])
                if node.get("role") in TARGET_ROLES[role]
            ]
            paired.update(chip_pairs(sources, targets, expected, measured, scale))
    # Test the window appearance separately from SSIM. The median is a
    # coarse mode check only. No pixels are excluded from comparison.
    result = {
        "window": ssim(reference, actual),
        "appearance_matches": bool(
            (np.median(reference) < 128) == (np.median(actual) < 128)
        ),
        "regions": {},
    }
    controls = result["regions"]
    for node in nodes:
        if node.get("AXRole") not in ROLES:
            continue
        if "rect" not in node:
            continue
        x, y, w, h = map(round, node["rect"])
        if (
            w < 10
            or h < 7
            or x < 0
            or y < 0
            or x + w > reference.shape[1]
            or y + h > reference.shape[0]
        ):
            continue
        bounds = np.s_[y : y + h, x : x + w]
        role, title = key(node)
        entry = {"rect": node["rect"], "ssim": ssim(reference[bounds], actual[bounds])}
        controls[f"{node['AXRole']} {title} @ {x},{y}"] = entry
        named = by_name.get(title, [])
        candidates = [
            item for item in named if item.get("role", "label") in TARGET_ROLES[role]
        ]
        if not candidates and role == "AXHeading":
            # A plain label provides a frame but does not establish heading
            # semantics. UIA Text requires a nonzero heading level.
            candidates = [
                item
                for item in named
                if item.get("role") in TARGET_ROLES["AXStaticText"]
            ]
            if candidates and not all(
                item.get("role") == "ControlType.Text"
                and item.get("heading_level", 0) > 0
                for item in candidates
            ):
                entry["role_mismatch"] = True
        if not candidates and role in ("AXButton", "AXCheckBox", "AXLink"):
            candidates = [
                item for item in named if item.get("role") == "ControlType.Group"
            ]
            if candidates:
                entry["role_mismatch"] = True
        if id(node) in paired:
            entry["chip"], candidate = paired[id(node)]
            candidates = [candidate]
        elif not title or len(candidates) != 1 or counts[(role, title)] != 1:
            entry["match"] = "ambiguous" if candidates else "missing"
            continue
        entry["target_role"] = candidates[0].get("role", "label")
        errors = state_differences(node, candidates[0])
        if errors:
            entry["state_differences"] = errors
        rect = [n / scale for n in candidates[0]["rect"]]
        entry["actual"] = rect
        if name.startswith("textAndLabels-") and role == "AXStaticText":
            expected_ink = blue_ink(reference, node["rect"])
            if expected_ink:
                entry["reference_blue_pixels"] = expected_ink
                entry["target_blue_pixels"] = blue_ink(actual, rect)
        entry["delta"] = [round(b - a, 3) for a, b in zip(node["rect"], rect)]
    if not controls:
        raise ValueError("No visible reference controls")
    geometry = {}
    if name.startswith("stacksAndDivider-"):
        for key, rect in expected.items():
            x, y, w, h = rect
            bounds = np.s_[y : y + h, x : x + w]
            original_corners = chip_corners(reference, rect)
            actual_corners = chip_corners(actual, measured[key])
            geometry[key] = {
                "reference_radii": original_corners,
                "actual_radii": actual_corners,
                "radius_delta": [
                    b - a for a, b in zip(original_corners, actual_corners)
                ],
                "reference": rect,
                "actual": measured[key],
                "reference_ink": chip_ink(reference, rect),
                "actual_ink": chip_ink(actual, measured[key]),
                "delta": [b - a for a, b in zip(rect, measured[key])],
                "ssim": ssim(reference[bounds], actual[bounds]),
            }
        reference_gaps, measured_gaps = gaps(expected), gaps(measured)
        result["gaps"] = {
            k: {
                "reference": v,
                "actual": measured_gaps[k],
                "delta": measured_gaps[k] - v,
            }
            for k, v in reference_gaps.items()
        }
        rect, front = overlapping_layers(reference)
        target_rect, actual_front = overlapping_layers(actual)
        x, y, w, h = rect
        bounds = np.s_[y : y + h, x : x + w]
        result["layer_regions"] = layer_regions(reference, actual, rect, target_rect)
        result["layers"] = {
            "reference": rect,
            "actual": target_rect,
            "delta": [b - a for a, b in zip(rect, target_rect)],
            "reference_overlap_srgb": front,
            "actual_overlap_srgb": actual_front,
            "order_matches": bool(np.argmax(front) == np.argmax(actual_front)),
            "ssim": ssim(reference[bounds], actual[bounds]),
        }
    result["chips"] = geometry
    for prefix, category in (("AXStaticText ", "labels"), ("", "regions")):
        rows = [r for k, r in controls.items() if k.startswith(prefix)]
        result["unmatched_" + category] = sum("match" in r for r in rows)
        result["measured_" + category] = sum("delta" in r for r in rows)
    measured_shapes = [*geometry.values(), *result.get("layer_regions", {}).values()]
    regions = [*controls.values(), *measured_shapes]
    if "layers" in result:
        regions.append(result["layers"])
    result["role_mismatches"] = sum(
        bool(c.get("role_mismatch")) for c in controls.values()
    )
    result["state_mismatches"] = sum(
        any(actual is not None for _, actual in c.get("state_differences", {}).values())
        for c in controls.values()
    )
    result["state_missing"] = sum(
        any(actual is None for _, actual in c.get("state_differences", {}).values())
        for c in controls.values()
    )
    result["visual_checks_passed"] = (
        result["state_mismatches"] == 0
        and result["state_missing"] == 0
        and result["role_mismatches"] == 0
        and all(abs(item["delta"]) <= 1 for item in result.get("gaps", {}).values())
        and all(max(map(abs, c["radius_delta"])) <= 1 for c in measured_shapes)
        and result.get("layers", {}).get("order_matches", True)
        and all(c.get("target_blue_pixels", 1) for c in controls.values())
        and result["appearance_matches"]
        and all(c["ssim"] >= 0.98 for c in regions)
        and all(not c.get("match") for c in controls.values())
        and all(max(map(abs, c["delta"])) <= 1 for c in regions if "delta" in c)
    )
    if name.startswith("pickers-"):
        selection = segmented_selection(
            reference, actual, nodes, target_nodes, scale, active=active
        )
        result["segment"] = selection
        delta = selection["delta"]
        result["visual_checks_passed"] &= (
            delta is not None
            and max(map(abs, delta)) <= 1
            and selection["ssim"] >= 0.98
            and selection["text_matches"]
        )
    if name.startswith("toggles-"):
        boxes = checkbox_regions(reference, actual, nodes, target_nodes, scale)
        tracks = switch_regions(reference, actual, nodes, target_nodes, scale)
        result["switches"] = tracks
        result["visual_checks_passed"] &= bool(tracks) and all(
            not item.get("match")
            and item["thumb_matches"]
            and item["ssim"] >= 0.98
            and max(map(abs, item["delta"])) <= 1
            and max(map(abs, item.get("thumb_delta", [0]))) <= 1
            for item in tracks.values()
        )
        result["checkboxes"] = boxes
        result["visual_checks_passed"] &= bool(boxes) and all(
            not item.get("match")
            and item["fill_matches"]
            and item["mark_matches"]
            and item["ssim"] >= 0.98
            and max(map(abs, item["delta"])) <= 1
            for item in boxes.values()
        )
    return result


def replay(reference, actual, expected, captured):
    """Verify a native rerun against the frozen appearance and AX tree."""

    def controls(tree):
        fields = (
            "AXRole",
            "AXTitle",
            "AXDescription",
            "AXValue",
            "AXEnabled",
            "AXSelected",
            "AXFocused",
            "rect",
        )
        return [
            tuple(node.get(field) for field in fields)
            for node in tree["nodes"]
            if node.get("AXRole") in ROLES
        ]

    original = controls(expected)
    same_controls = bool(original) and original == controls(captured)
    same_environment = all(
        expected[key] == captured[key]
        for key in ("os", "accentRGB", "active", "scheme")
    )
    scores = []
    for *_, rect in original:
        if not rect:
            continue
        x, y, w, h = map(round, rect)
        if (
            min(w, h) < 7
            or x < 0
            or y < 0
            or x + w > reference.shape[1]
            or y + h > reference.shape[0]
        ):
            continue
        region = np.s_[y : y + h, x : x + w]
        scores.append(ssim(reference[region], actual[region]))
    window = ssim(reference, actual)
    lowest = min(scores, default=0)
    return {
        "window": window,
        "minimum_region_ssim": lowest,
        "same_controls": same_controls,
        "same_environment": same_environment,
        "visual_checks_passed": same_controls
        and same_environment
        and min(window, lowest) >= 0.98,
    }


def button_transition(reference_idle, reference, target_idle, target, rect):
    """Compare changes within the same native AX button box, without aligning the targets."""
    x, y, w, h = map(round, rect)
    if (
        min(x, y) < 0
        or min(w, h) < 7
        or x + w > reference.shape[1]
        or y + h > reference.shape[0]
    ):
        raise ValueError("Incomplete button rectangle")
    bounds = np.s_[y : y + h, x : x + w]

    def change(initial, final):
        delta = final[bounds].astype(np.int16) - initial[bounds]
        return {
            "changed_pixels": int(np.any(delta, axis=2).sum()),
            "median_delta_rgb": np.median(delta, axis=(0, 1)).tolist(),
        }

    native = change(reference_idle, reference)
    host = change(target_idle, target)
    # A subtle or missing pressed state can exceed the SSIM threshold.
    # Check an unchanged face exactly and check the sign of a changed fill.
    expected = np.sign(native["median_delta_rgb"])
    observed = np.sign(host["median_delta_rgb"])
    matches = bool(np.array_equal(expected, observed)) and bool(
        native["changed_pixels"]
    ) == bool(host["changed_pixels"])
    return {"native": native, "target": host, "matches": matches}


def restoration(before, after, initial_nodes, restored_nodes):
    """Compare the same host before resize and after returning to its original size."""
    if before.shape != after.shape:
        raise ValueError("Restored window dimensions differ")
    changed = np.any(before != after, axis=2)
    ys, xs = np.where(changed)
    bounds = None
    if len(xs):
        bounds = [
            int(xs.min()),
            int(ys.min()),
            int(xs.max() - xs.min() + 1),
            int(ys.max() - ys.min() + 1),
        ]
    score = ssim(before, after)
    same_tree = bool(initial_nodes) and initial_nodes == restored_nodes
    return {
        "window": score,
        "same_tree": same_tree,
        "changed_pixels": int(changed.sum()),
        "changed_bounds": bounds,
        "exact": same_tree and not len(xs),
    }


def write_tables(out, report):
    """Export the same gates and unrounded scores for spreadsheet review."""
    with (
        (out / "scenes.csv").open("w", encoding="utf-8", newline="") as scenes,
        (out / "regions.csv").open("w", encoding="utf-8", newline="") as regions,
    ):
        summary = csv.writer(scenes, lineterminator="\n")
        details = csv.writer(regions, lineterminator="\n")
        summary.writerow(
            [
                "scene",
                "host",
                "reference_active",
                "target_active",
                "activation_matches",
                "scale",
                "window_ssim",
                "appearance_matches",
                "measured_ax",
                "unmatched_ax",
                "role_mismatches",
                "state_mismatches",
                "state_missing",
                "regions_below_0.98",
                "max_gap_error",
                "max_radius_error",
                "restored_pixels_changed",
                "pointer_transition_matches",
                "selected_segment_fill_delta",
                "visual_checks_passed",
            ]
        )
        details.writerow(
            [
                "scene",
                "host",
                "region",
                "reference_xywh",
                "target_xywh",
                "delta_xywh",
                "ssim",
                "match",
                "target_role",
                "role_mismatch",
                "state_differences",
                "radius_delta",
                "reference_blue_pixels",
                "target_blue_pixels",
                "reference_mark_pixels",
                "target_mark_pixels",
                "fill_matches",
                "mark_matches",
                "reference_rgb",
                "target_rgb",
                "reference_polarity",
                "target_polarity",
                "text_matches",
                "reference_thumb",
                "target_thumb",
                "thumb_delta",
                "thumb_matches",
                "reference_overhang_ltrb",
                "target_overhang_ltrb",
                "overhang_matches",
            ]
        )
        for scene, pair in report.items():
            for host, values in pair.items():
                rows = {
                    **values["regions"],
                    **values["chips"],
                    **values.get("checkboxes", {}),
                    **values.get("switches", {}),
                }
                if "segment" in values:
                    rows["selected segment " + values["segment"]["selected"]] = values[
                        "segment"
                    ]
                if "layers" in values:
                    rows["layers"] = values["layers"]
                    rows.update(values["layer_regions"])
                radii = [
                    abs(d)
                    for chip in [
                        *values["chips"].values(),
                        *values.get("layer_regions", {}).values(),
                    ]
                    for d in chip["radius_delta"]
                ]
                gaps = [abs(g["delta"]) for g in values.get("gaps", {}).values()]
                summary.writerow(
                    [
                        scene,
                        host,
                        values["reference_active"],
                        values.get("target_active"),
                        values.get("activation_matches"),
                        values["scale"],
                        values["window"],
                        values["appearance_matches"],
                        values["measured_regions"],
                        values["unmatched_regions"],
                        values["role_mismatches"],
                        values["state_mismatches"],
                        values["state_missing"],
                        sum(v["ssim"] < 0.98 for v in rows.values()),
                        max(gaps, default=None),
                        max(radii, default=None),
                        values.get("restoration", {}).get("changed_pixels"),
                        values.get("button_transition", {}).get("matches"),
                        (values["segment"]["delta"] or "missing")
                        if "segment" in values
                        else None,
                        values["visual_checks_passed"],
                    ]
                )
                for key, row in rows.items():
                    details.writerow(
                        [
                            scene,
                            host,
                            key,
                            row.get("reference", row.get("rect")),
                            row.get("actual"),
                            row.get("delta"),
                            row["ssim"],
                            row.get("match"),
                            row.get("target_role"),
                            row.get("role_mismatch"),
                            json.dumps(row["state_differences"], sort_keys=True)
                            if row.get("state_differences")
                            else None,
                            row.get("radius_delta"),
                            row.get("reference_blue_pixels"),
                            row.get("target_blue_pixels"),
                            row.get("reference_mark_pixels"),
                            row.get("target_mark_pixels"),
                            row.get("fill_matches"),
                            row.get("mark_matches"),
                            row.get("reference_rgb"),
                            row.get("target_rgb"),
                            row.get("reference_polarity"),
                            row.get("target_polarity"),
                            row.get("text_matches"),
                            row.get("reference_thumb"),
                            row.get("target_thumb"),
                            row.get("thumb_delta"),
                            row.get("thumb_matches"),
                            row.get("reference_overhang"),
                            row.get("target_overhang"),
                            row.get("overhang_matches"),
                        ]
                    )


def check_activation(values, folder, page, expected):
    """The probes check the foreground window on both sides of each capture."""
    path = folder / "activation.json"
    observed = json.loads(path.read_text()).get(page) if path.is_file() else None
    values["reference_active"] = expected
    values["target_active"] = observed
    values["activation_matches"] = isinstance(observed, bool) and observed is expected
    values["visual_checks_passed"] &= values["activation_matches"]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "directory", type=Path, help="Contains windows/ and linux/ captures"
    )
    parser.add_argument(
        "pages", nargs="+", help="Page and appearance, e.g. stacksAndDivider-light"
    )
    parser.add_argument("--reference", type=Path, default=REFERENCE)
    parser.add_argument("--windows-dir", type=Path)
    parser.add_argument("--linux-dir", type=Path)
    parser.add_argument("--out", type=Path)
    parser.add_argument(
        "--replay",
        action="store_true",
        help="Verify native macOS captures in the given directory",
    )
    parser.add_argument("--windows-scale", type=float)
    parser.add_argument("--linux-scale", type=float)
    args = parser.parse_args()
    if not args.replay and not (args.windows_scale and args.linux_scale):
        parser.error("Provide --windows-scale and --linux-scale or --replay")
    out = args.out or args.directory / "comparisons"
    if args.reference.resolve() in (out.resolve(), *out.resolve().parents):
        parser.error("Keep comparison artifacts outside the Golden directory")
    out.mkdir(exist_ok=True, parents=True)
    report = {}
    for page in args.pages:
        meta = json.loads((args.reference / (page + ".json")).read_text())
        size = tuple(map(int, meta["nodes"][0]["rect"][2:]))
        reference = logical(args.reference / (page + ".png"), size, 2)
        if args.replay:
            captured = json.loads((args.directory / (page + ".json")).read_text())
            actual = logical(args.directory / (page + ".png"), size, 2)
            values = replay(reference, actual, meta, captured)
            report[page] = {"macos": values}
            print(page, values)
            continue
        columns = [reference]
        report[page] = {}
        for target, scale, folder in [
            (
                "windows",
                args.windows_scale,
                args.windows_dir or args.directory / "windows",
            ),
            ("linux", args.linux_scale, args.linux_dir or args.directory / "linux"),
        ]:
            actual = logical(folder / (page + ".png"), size, scale)
            columns.append(actual)
            layout = folder / (page + ".json")
            nodes = (
                json.loads(layout.read_text(encoding="utf-8-sig"))
                if layout.exists()
                else []
            )
            values = compare(
                reference,
                actual,
                page,
                meta["nodes"],
                nodes,
                scale,
                active=meta["active"],
            )
            if page.startswith(("buttons-", "toggles-")) and page.endswith(
                ("-hover", "-pressed", "-released")
            ):
                page_kind = page.split("-")[0]
                initial = page_kind + ("-dark" if "-dark-" in page else "-light")
                native_idle = logical(args.reference / (initial + ".png"), size, 2)
                target_idle = logical(folder / (initial + ".png"), size, scale)
                action = json.loads(
                    (Path(__file__).with_name("actions.json")).read_text()
                )[page_kind][0]
                if page_kind == "toggles" and "-checked-" in page:
                    action = ["Auto-save documents", "off"]
                track = page_kind == "toggles" and "-switch-" in page
                if track:
                    action = ["Dark Sidebar", "on"]
                role = "AXCheckBox" if page_kind == "toggles" else "AXButton"
                (button,) = (
                    node
                    for index, node in enumerate(meta["nodes"])
                    if node.get("AXRole") == role
                    and (
                        node.get("AXTitle")
                        or node.get("AXDescription")
                        or (
                            meta["nodes"][index - 1].get("AXValue")
                            if index and track
                            else None
                        )
                    )
                    == action[0]
                )
                bounds = button["rect"]
                if page_kind == "toggles" and not track:
                    bounds = values["checkboxes"]["checkbox " + action[0]]["reference"]
                transition = button_transition(
                    native_idle, reference, target_idle, actual, bounds
                )
                if track and page.endswith("-pressed"):
                    # Read the idle host geometry independently of the native box.
                    idle_path = folder / (initial + ".json")
                    idle_nodes = (
                        json.loads(idle_path.read_text(encoding="utf-8-sig"))
                        if idle_path.exists()
                        else []
                    )
                    track_box = switch_track(idle_nodes, action[0], scale)
                    native_edges = switch_overhang(native_idle, reference, bounds)
                    target_edges = switch_overhang(target_idle, actual, track_box)
                    row = values["switches"]["switch " + action[0]]
                    row["reference_overhang"] = native_edges
                    row["target_overhang"] = target_edges
                    row["overhang_matches"] = bool(
                        native_edges
                        and target_edges
                        and max(native_edges) > 0
                        and max(abs(a - b) for a, b in zip(native_edges, target_edges))
                        <= 1
                    )
                    values["visual_checks_passed"] &= row["overhang_matches"]
                values["button_transition"] = transition
                values["visual_checks_passed"] &= transition["matches"]
            if page.endswith("-expanded"):
                initial = page.removesuffix("-expanded") + "-light"
                before = logical(folder / (initial + ".png"), size, scale)
                initial_nodes = json.loads(
                    (folder / (initial + ".json")).read_text(encoding="utf-8-sig")
                )
                restored = restoration(before, actual, initial_nodes, nodes)
                values["restoration"] = restored
                values["visual_checks_passed"] &= restored["exact"]
            check_activation(values, folder, page, meta["active"])
            values["scale"] = scale
            report[page][target] = values
            diff = np.abs(actual.astype(np.int16) - reference).astype(np.uint8)
            Image.fromarray(diff).save(out / f"{page}-{target}-diff.png")
            print(
                page,
                target,
                round(values["window"], 5),
                "measured regions",
                values["measured_regions"],
                "visual checks",
                values["visual_checks_passed"],
            )
        Image.fromarray(np.hstack(columns)).save(out / f"{page}-triptych.png")
    (out / "report.json").write_text(json.dumps(report, indent=2, ensure_ascii=False))
    if not args.replay:
        write_tables(out, report)
    if not all(
        v["visual_checks_passed"] for row in report.values() for v in row.values()
    ):
        raise SystemExit(1)


if __name__ == "__main__":
    main()
