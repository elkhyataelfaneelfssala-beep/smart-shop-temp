import unittest
from dataclasses import replace
from template_catalog import (DisplayTemplate, TemplateError, Zone, default_catalog,
                              find_template, templates_for_business)

class TemplateCatalogTests(unittest.TestCase):
    def setUp(self): self.catalog = default_catalog()
    def test_seven_starter_templates(self): self.assertEqual(len(self.catalog), 7)
    def test_ids_unique(self): self.assertEqual(len({t.template_id for t in self.catalog}), 7)
    def test_all_templates_validate(self):
        for t in self.catalog: t.validate()
    def test_all_labels_trilingual(self):
        for t in self.catalog: self.assertTrue({"ar","fr","en"}.issubset(t.name))
    def test_arabic_direction_supported(self): self.assertTrue(all(t.direction in {"rtl","ltr","auto"} for t in self.catalog))
    def test_fashion_lookup(self): self.assertEqual(find_template("fashion_showcase").name["en"], "Fashion showcase")
    def test_unknown_lookup_rejected(self):
        with self.assertRaises(TemplateError): find_template("missing")
    def test_empty_lookup_rejected(self):
        with self.assertRaises(TemplateError): find_template("")
    def test_business_filter(self): self.assertIn("fashion_showcase", [t.template_id for t in templates_for_business("clothing")])
    def test_universal_templates_included(self): self.assertIn("sale_campaign", [t.template_id for t in templates_for_business("bookshop")])
    def test_no_unrelated_business_template(self): self.assertNotIn("restaurant_menu", [t.template_id for t in templates_for_business("clothing")])
    def test_missing_language_rejected(self):
        with self.assertRaises(TemplateError): replace(self.catalog[0], name={"ar":"أ"}).validate()
    def test_invalid_direction_rejected(self):
        with self.assertRaises(TemplateError): replace(self.catalog[0], direction="sideways").validate()
    def test_invalid_color_rejected(self):
        with self.assertRaises(TemplateError): replace(self.catalog[0], background="red").validate()
    def test_duplicate_zone_rejected(self):
        t=self.catalog[0];
        with self.assertRaises(TemplateError): replace(t, zones=t.zones+(t.zones[0],)).validate()
    def test_out_of_canvas_rejected(self):
        t=self.catalog[0]; z=Zone("bad",90,0,20,10,frozenset({"image"}))
        with self.assertRaises(TemplateError): replace(t, zones=(z,)).validate()
    def test_zero_width_rejected(self):
        t=self.catalog[0]; z=Zone("bad",0,0,0,10,frozenset({"image"}))
        with self.assertRaises(TemplateError): replace(t, zones=(z,)).validate()
    def test_unknown_media_rejected(self):
        t=self.catalog[0]; z=Zone("bad",0,0,10,10,frozenset({"flash"}))
        with self.assertRaises(TemplateError): replace(t, zones=(z,)).validate()
    def test_empty_media_rejected(self):
        t=self.catalog[0]; z=Zone("bad",0,0,10,10,frozenset())
        with self.assertRaises(TemplateError): replace(t, zones=(z,)).validate()
    def test_empty_zones_rejected(self):
        with self.assertRaises(TemplateError): replace(self.catalog[0], zones=()).validate()
    def test_business_filter_requires_value(self):
        with self.assertRaises(TemplateError): templates_for_business("")
    def test_export_has_zone_geometry(self):
        out=find_template("video_ad").to_dict()
        self.assertEqual(out["zones"][0]["width"],100)
        self.assertIn("video",out["zones"][0]["media"])
    def test_required_flag_is_boolean(self):
        t=self.catalog[0]; z=replace(t.zones[0], required="yes")
        with self.assertRaises(TemplateError): replace(t,zones=(z,)+t.zones[1:]).validate()

if __name__ == "__main__": unittest.main()
