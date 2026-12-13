"""Regression checks for comparison gates. Run with the compare.py dependencies."""

import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

import numpy as np
from compare import (
    button_transition,
    check_activation,
    checkbox_regions,
    chip_corners,
    chip_pairs,
    compare,
    layer_regions,
    logical,
    overlapping_layers,
    replay,
    restoration,
    segmented_selection,
    stack_chips,
    switch_overhang,
    switch_regions,
)
from gtk_geometry import surface_inset, surface_rect
from PIL import Image


class ActivationTests(unittest.TestCase):
    def test_activation_requires_an_explicit_match(self):
        with TemporaryDirectory() as temp:
            folder = Path(temp)
            for payload, matches in [
                (None, False),
                ("{}", False),
                ('{"a": 0}', False),
                ('{"a": true}', False),
                ('{"a": false}', True),
            ]:
                if payload is not None:
                    (folder / "activation.json").write_text(payload)
                for passed in (True, False):
                    result = {"visual_checks_passed": passed}
                    check_activation(result, folder, "a", False)
                    self.assertEqual(result["activation_matches"], matches)
                    self.assertEqual(result["visual_checks_passed"], passed and matches)


class SurfaceGeometryTests(unittest.TestCase):
    def test_decoration_and_scale(self):
        outer = (0, 0, 800, 600)
        for inset in (0, 3, 5):
            content = (0, 40, 800 - 2 * inset, 560 - 2 * inset)
            border = surface_inset(outer, [(0, 0, 800, 40), content])
            self.assertEqual(border, inset)
            for scale in (1, 2):
                self.assertEqual(
                    surface_rect((10, 20, 30, 40), border, scale),
                    [
                        (10 + inset) * scale,
                        (20 + inset) * scale,
                        30 * scale,
                        40 * scale,
                    ],
                )

    def test_does_not_infer_a_border_from_arbitrary_margins(self):
        outer = (0, 0, 800, 600)
        for panels in (
            [],
            [(0, 40, 790, 552)],
            [(0, 40, 789, 549)],
            [(0, 40, 790, 550)] * 2,
        ):
            with self.assertRaises(ValueError):
                surface_inset(outer, panels)


class ComparisonTests(unittest.TestCase):
    def test_repeated_text_requires_one_label_per_matching_chip(self):
        original = {"first": [0, 0, 60, 24], "second": [100, 0, 60, 24]}
        moved = {"first": [3, 10, 60, 24], "second": [110, 10, 60, 24]}
        left = {"rect": [10, 4, 40, 16]}
        right = {"rect": [110, 4, 40, 16]}
        a = {"rect": [26, 28, 80, 32]}
        b = {"rect": [240, 28, 80, 32]}

        def pairs(targets, sources=(left, right)):
            return chip_pairs(sources, targets, original, moved, 2)

        self.assertEqual(
            pairs([b, a]), {id(left): ("first", a), id(right): ("second", b)}
        )
        for targets in (
            [a, a],
            [a],
            [b, a, a],
            [a, {"rect": [150, 28, 40, 32]}],
            [a, {}],
        ):
            self.assertFalse(pairs(targets))
        self.assertFalse(pairs([a, b], [right, right]))

    def test_disabled_checkbox_requires_both_neutral_fill_and_mark(self):
        rgb = np.full((90, 180, 3), 246, dtype=np.uint8)
        rgb[32:48, 30:46] = 228
        rgb[38:42, 35:40] = 130
        node = {
            "AXRole": "AXCheckBox",
            "AXValue": 1,
            "AXDescription": "Option",
            "rect": [30, 32, 90, 16],
        }
        label = {"text": "Option", "role": "label", "rect": [102, 64, 80, 32]}

        def check(target, labels=(label,)):
            return checkbox_regions(rgb, target, [node], labels, 2)["checkbox Option"]

        original = check(rgb)
        self.assertEqual(original["delta"], [0, 0, 0, 0])
        self.assertTrue(original["mark_matches"])
        self.assertTrue(original["fill_matches"])
        self.assertEqual(check(rgb, [label, label])["match"], "ambiguous")
        blank = rgb.copy()
        blank[32:48, 30:46] = 246
        self.assertEqual(check(blank)["match"], "missing")
        blank[32:48, 30:46] = 228
        self.assertFalse(check(blank)["mark_matches"])
        blank[32:48, 30:46] = [90, 140, 245]
        blank[38:42, 35:40] = 225
        self.assertFalse(check(blank)["fill_matches"])

    def setUp(self):
        self.reference = np.full((120, 200, 3), 240, dtype=np.uint8)
        self.reference[10:26, 10:35] = 80
        self.native = [
            {"AXRole": "AXStaticText", "AXValue": "Label", "rect": [10, 10, 25, 16]}
        ]
        self.target = {"text": "Label", "rect": [20, 20, 50, 32]}

    def check(self, actual, nodes):
        return compare(self.reference, actual, "sample", self.native, nodes, 2)

    def test_geometry_gate_is_independent_of_ssim(self):
        self.assertTrue(
            self.check(self.reference, [self.target])["visual_checks_passed"]
        )
        self.target["rect"][0] += 3
        report = self.check(self.reference, [self.target])
        self.assertEqual(report["window"], 1)
        self.assertFalse(report["visual_checks_passed"])

    def test_missing_or_ambiguous_geometry_does_not_pass(self):
        for candidates in ([], [self.target, self.target]):
            self.assertFalse(
                self.check(self.reference, candidates)["visual_checks_passed"]
            )

    def test_changed_control_fails_even_when_window_is_similar(self):
        actual = self.reference.copy()
        actual[10:26, 10:35] = 110
        report = self.check(actual, [self.target])
        self.assertGreater(report["window"], 0.98)
        self.assertFalse(report["visual_checks_passed"])

    def test_text_is_not_a_button(self):
        self.native[0]["AXRole"] = "AXButton"
        self.assertFalse(
            self.check(self.reference, [self.target])["visual_checks_passed"]
        )
        self.target["role"] = "ControlType.Button"
        self.assertTrue(
            self.check(self.reference, [self.target])["visual_checks_passed"]
        )

    def test_heading_requires_semantics_even_when_the_text_matches(self):
        self.native[0]["AXRole"] = "AXHeading"
        for role in ["label", "ControlType.Text"]:
            self.target["role"] = role
            result = self.check(self.reference, [self.target])
            self.assertEqual(result["measured_regions"], 1)
            self.assertEqual(result["role_mismatches"], 1)
            self.assertFalse(result["visual_checks_passed"])
        self.target["heading_level"] = 1
        self.assertTrue(
            self.check(self.reference, [self.target])["visual_checks_passed"]
        )
        self.target["role"] = "heading"
        self.assertTrue(
            self.check(self.reference, [self.target])["visual_checks_passed"]
        )

    def test_group_can_supply_geometry_but_not_button_semantics(self):
        self.native[0]["AXRole"] = "AXButton"
        self.target["role"] = "ControlType.Group"
        result = self.check(self.reference, [self.target])
        self.assertEqual(result["measured_regions"], 1)
        self.assertEqual(result["role_mismatches"], 1)
        self.assertFalse(result["visual_checks_passed"])

    def test_slider_and_editor_roles_are_checked_even_when_pixels_match(self):
        for role, host in (
            ("AXTextField", "entry"),
            ("AXSlider", "ControlType.Slider"),
        ):
            self.native[0]["AXRole"] = role
            self.assertFalse(self.check(self.reference, [])["visual_checks_passed"])
            self.target["role"] = host
            self.assertTrue(
                self.check(self.reference, [self.target])["visual_checks_passed"]
            )

    def test_replay_rejects_changed_window_and_state(self):
        native = {
            "nodes": self.native,
            "os": "test",
            "accentRGB": [0, 0.5, 1],
            "active": False,
            "scheme": "light",
        }
        for update in (
            {"active": True},
            {"nodes": [{**self.native[0], "AXEnabled": False}]},
        ):
            self.assertFalse(
                replay(self.reference, self.reference, native, {**native, **update})[
                    "visual_checks_passed"
                ]
            )

    def test_spacer_span_includes_trailing_chip_on_resize(self):
        image = np.zeros((200, 500, 3), dtype=np.uint8)
        for y in (10, 50, 90, 130):
            for x in (170, 260, 400 if y == 10 else 350):
                image[y : y + 26, x : x + 50, 0] = 255
        self.assertEqual(len(stack_chips(image)), 12)
        image[10:36, 400:450] = 0
        with self.assertRaises(ValueError):
            stack_chips(image)

    def test_resize_round_trip_requires_both_pixels_and_tree(self):
        def verify(image, nodes):
            return restoration(self.reference, image, self.native, nodes)

        self.assertTrue(verify(self.reference, self.native)["exact"])
        self.assertFalse(verify(self.reference, [])["exact"])
        image = self.reference.copy()
        image[5:7, 8:40] = 200
        result = verify(image, self.native)
        self.assertFalse(result["exact"])
        self.assertEqual(result["changed_bounds"], [8, 5, 32, 2])
        self.assertEqual(result["changed_pixels"], 64)

    def test_corner_measurement_handles_fractional_edges_and_square_corners(self):
        from PIL import ImageDraw

        for radius in (0, 4, 6, 8):
            source = Image.new("RGB", (960, 640), "white")
            ImageDraw.Draw(source).rounded_rectangle(
                (165, 160, 804, 479), radius=radius * 16, fill="#0088ff"
            )
            image = np.asarray(source.resize((60, 40), Image.Resampling.LANCZOS))
            corners = chip_corners(image, (10, 10, 40, 20))
            for measured in corners:
                self.assertAlmostEqual(measured, radius, delta=0.5)

    def test_layer_geometry_detects_hidden_edge_and_radius_changes(self):
        from PIL import ImageDraw

        def sample(width, radius):
            surface = Image.new("RGB", (800, 560), "white")
            draw = ImageDraw.Draw(surface)
            draw.rounded_rectangle(
                (80, 80, 79 + width * 4, 383), radius * 4, fill="blue"
            )
            draw.rounded_rectangle((224, 176, 663, 479), 56, fill="orange")
            return np.array(surface.resize((200, 140), Image.Resampling.LANCZOS))

        ref, actual = sample(110, 14), sample(105, 8)
        bounds, _ = overlapping_layers(ref)
        after, _ = overlapping_layers(actual)
        self.assertEqual(bounds, after)
        parts = layer_regions(ref, actual, bounds, after)
        self.assertEqual(parts["layers-blue"]["delta"], [0, 0, -5, 0])
        self.assertAlmostEqual(parts["layers-blue"]["radius_delta"][0], -6, delta=0.5)
        self.assertEqual(parts["layers-orange"]["delta"], [0, 0, 0, 0])

    def test_pointer_transition_is_independent_of_a_high_ssim(self):
        idle = self.reference
        rect = self.native[0]["rect"]
        held = idle.copy()
        held[10:26, 10:35] -= 1
        extra = idle.copy()
        extra[10:26, 10:35] += 1
        for expected, actual in ((idle, held), (held, idle), (held, extra)):
            self.assertFalse(
                button_transition(idle, expected, idle, actual, rect)["matches"]
            )
        self.assertTrue(button_transition(idle, held, idle, held, rect)["matches"])

    def test_switch_requires_independent_geometry_and_correct_thumb(self):
        nodes = [
            {"AXRole": "AXStaticText", "AXValue": "Power"},
            {"AXRole": "AXCheckBox", "AXValue": 0, "rect": [50, 10, 54, 24]},
        ]
        targets = [
            {"text": "Power", "role": "label", "rect": [10, 14, 32, 16]},
            {"text": "", "role": "panel", "rect": [50, 10, 54, 24]},
            {"text": "", "role": "panel", "rect": [52, 12, 32, 20]},
        ]
        ref = np.full_like(self.reference, 220)
        ref[12:32, 52:84] = 255

        def report(image, host):
            return switch_regions(ref, image, nodes, host, 1)["switch Power"]

        self.assertTrue(report(ref, targets)["thumb_matches"])
        self.assertEqual(report(ref, targets)["thumb_delta"], [0, 0, 0, 0])
        reversed_image = np.full_like(ref, 220)
        reversed_image[12:32, 70:102] = 255
        self.assertFalse(report(reversed_image, targets)["thumb_matches"])
        self.assertEqual(report(ref, targets[:1])["match"], "missing")
        other = {"text": "", "role": "panel", "rect": [51, 10, 54, 24]}
        self.assertEqual(report(ref, targets + [other])["match"], "missing")

    def test_switch_press_measures_edges_outside_the_idle_track(self):
        idle = np.full((80, 140, 3), 220, dtype=np.uint8)
        track = [50, 20, 54, 24]
        self.assertIsNone(switch_overhang(idle, idle, track))
        idle[22:42, 52:84] = 255
        held = idle.copy()
        held[15:49, 42:94] = 200
        held[9, 68] = 0
        self.assertEqual(switch_overhang(idle, held, track), [8, 5, 0, 5])
        self.assertEqual(switch_overhang(idle, idle, track), [0] * 4)
        self.assertIsNone(switch_overhang(idle, held, None))
        idle[22:42, 52:84] = 220
        idle[22:42, 70:102] = 255
        other = idle.copy()
        other[15:49, 60:112] = 190
        self.assertEqual(switch_overhang(idle, other, track), [0, 5, 8, 5])

    def test_segmented_fill_must_follow_selected_label(self):
        native = [
            {"AXRole": "AXRadioGroup", "rect": [20, 20, 80, 20]},
            {
                "AXRole": "AXRadioButton",
                "AXDescription": "A",
                "AXValue": 0,
                "rect": [20, 20, 40, 20],
            },
            {
                "AXRole": "AXRadioButton",
                "AXDescription": "B",
                "AXValue": 1,
                "rect": [60, 20, 40, 20],
            },
        ]
        labels = [{"text": "B", "rect": [140, 50, 40, 20]}]
        image = self.reference.copy()
        image[20:40, 60:100] = [0, 120, 240]
        report = segmented_selection(image, image, native, labels, 2)
        self.assertEqual(report["delta"], [0, 0, 0, 0])
        wrong = self.reference.copy()
        wrong[20:40, 20:60] = [0, 120, 240]
        self.assertIsNone(
            segmented_selection(image, wrong, native, labels, 2)["actual_fill"]
        )
        self.assertIsNone(
            segmented_selection(image, image, native, [], 2)["actual_fill"]
        )

        for track, selected in [(227, 199), (60, 84)]:
            neutral = np.full_like(image, track)
            neutral[20:40, 60:100] = selected
            neutral[26:33, 72:78] = 20 if selected > 128 else 245
            inverse = neutral.copy()
            inverse[26:33, 72:78] = 245 if selected > 128 else 20
            self.assertFalse(
                segmented_selection(neutral, inverse, native, labels, 2, active=False)[
                    "text_matches"
                ]
            )
            report = segmented_selection(
                neutral, neutral, native, labels, 2, active=False
            )
            self.assertEqual(report["delta"], [0, 0, 0, 0])
            self.assertTrue(report["text_matches"])
            self.assertEqual(report["ssim"], 1)
            self.assertIsNone(
                segmented_selection(neutral, image, native, labels, 2, active=False)[
                    "actual_fill"
                ]
            )
            self.assertIsNone(
                segmented_selection(image, neutral, native, labels, 2)["actual_fill"]
            )

    def test_missing_colored_run_fails_even_with_full_accessible_text(self):
        reference = np.full((120, 400, 3), 240, dtype=np.uint8)
        actual = reference.copy()
        reference[50:52, 305:310] = (0, 136, 255)
        self.native[0]["rect"] = [10, 10, 360, 100]
        self.target["rect"] = [10, 10, 360, 100]
        result = compare(
            reference, actual, "textAndLabels-light", self.native, [self.target], 1
        )
        entry = next(iter(result["regions"].values()))
        self.assertGreater(entry["ssim"], 0.98)
        self.assertEqual(entry["reference_blue_pixels"], 10)
        self.assertEqual(entry["target_blue_pixels"], 0)
        self.assertFalse(result["visual_checks_passed"])
        self.assertTrue(
            compare(
                reference,
                reference,
                "textAndLabels-light",
                self.native,
                [self.target],
                1,
            )["visual_checks_passed"]
        )

    def test_identical_pixels_do_not_substitute_for_accessibility_state(self):
        self.native[0].update(AXEnabled=False, AXFocused=True)
        missing = self.check(self.reference, [self.target])
        self.assertEqual(missing["state_missing"], 1)
        self.assertFalse(missing["visual_checks_passed"])
        self.target.update(enabled=False, focused=True)
        self.assertTrue(
            self.check(self.reference, [self.target])["visual_checks_passed"]
        )
        self.target.update(sensitive=True)
        actual = self.check(self.reference, [self.target])
        self.assertEqual(actual["state_mismatches"], 1)
        self.assertFalse(actual["visual_checks_passed"])

    def test_mixed_and_selected_are_distinct(self):
        for role, target, key, expected in [
            ("AXCheckBox", "ControlType.CheckBox", "checked", 2),
            ("AXRadioButton", "radio button", "selected", 0),
        ]:
            self.native[0].update(AXRole=role, AXDescription="Label", AXValue=expected)
            self.target.update(role=target)
            self.target[key] = 1
            self.assertFalse(
                self.check(self.reference, [self.target])["visual_checks_passed"]
            )
            self.target[key] = expected
            self.assertTrue(
                self.check(self.reference, [self.target])["visual_checks_passed"]
            )

    def test_wrong_scale_and_blank_images_fail(self):
        with TemporaryDirectory() as directory:
            path = Path(directory) / "empty.png"
            Image.new("RGB", (400, 240)).save(path)
            for scale in (1, 2):
                with self.assertRaises(ValueError):
                    logical(path, (200, 120), scale)


if __name__ == "__main__":
    unittest.main()
