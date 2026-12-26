"""Exercise the phone Catalog geometry checks without storing device images."""

import unittest

from PIL import Image, ImageDraw

from compare_mobile import compare, measure


def catalog(scale=1, top=170, dark=False, title_x=168, actions=130, gap=58):
    background, card, ink = ("black", "#1c1c1e", "white") if dark else ("#f2f2f7", "white", "black")
    image = Image.new("RGB", (390, 844), background)
    draw = ImageDraw.Draw(image)
    draw.rectangle((title_x, top - 96, title_x + 54, top - 81), fill=ink)
    draw.rectangle((16, top, 374, top + 94), fill=card)
    start = top + 95 + gap
    draw.rectangle((16, start, 374, start + actions - 1), fill=card)
    return image.resize((390 * scale, 844 * scale))


class MobileCatalogTests(unittest.TestCase):
    def test_safe_area_and_density(self):
        for dark in (False, True):
            reference = measure(catalog(dark=dark))
            phone = measure(catalog(scale=3, top=148, dark=dark))
            self.assertEqual(compare(reference, phone), [])

    def test_missing_or_leading_title(self):
        with self.assertRaisesRegex(ValueError, "title"):
            measure(catalog(title_x=16))

    def test_appearance_and_group_geometry(self):
        reference = measure(catalog())
        for changes, key in ((dict(dark=True), "appearance"), (dict(actions=85), "actions"),
                             (dict(gap=30), "section_gap")):
            self.assertEqual(compare(reference, measure(catalog(**changes))), [key])

    def test_missing_cards(self):
        with self.assertRaisesRegex(ValueError, "group"):
            measure(Image.new("RGB", (390, 844), "black"))
