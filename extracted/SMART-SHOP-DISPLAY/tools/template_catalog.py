"""Validated starter catalog for SMART SHOP DISPLAY layout templates.

Reference model only: it describes template capabilities; it does not render UI.
"""
from __future__ import annotations
from dataclasses import dataclass
from typing import Any, Iterable

class TemplateError(ValueError):
    pass

ALLOWED_MEDIA = frozenset({"image", "video", "text", "qr", "clock", "weather", "prayer_times", "ticker", "price"})
ALLOWED_RATIOS = frozenset({"16:9", "9:16", "4:3", "1:1"})
ALLOWED_DIRECTIONS = frozenset({"ltr", "rtl", "auto"})

@dataclass(frozen=True)
class Zone:
    zone_id: str
    x: float
    y: float
    width: float
    height: float
    media: frozenset[str]
    required: bool = False

@dataclass(frozen=True)
class DisplayTemplate:
    template_id: str
    name: dict[str, str]
    business_types: frozenset[str]
    ratios: frozenset[str]
    direction: str
    background: str
    zones: tuple[Zone, ...]

    def validate(self) -> None:
        if not isinstance(self.template_id, str) or not self.template_id.strip() or len(self.template_id) > 64:
            raise TemplateError("template_id must be a non-empty string up to 64 chars")
        if not isinstance(self.name, dict) or not {"ar", "fr", "en"}.issubset(self.name):
            raise TemplateError("name must include ar, fr and en labels")
        if any(not isinstance(v, str) or not v.strip() for v in self.name.values()):
            raise TemplateError("template labels must be non-empty strings")
        if not self.business_types or any(not isinstance(v, str) or not v.strip() for v in self.business_types):
            raise TemplateError("at least one business type is required")
        if not self.ratios or not self.ratios.issubset(ALLOWED_RATIOS):
            raise TemplateError("unsupported or missing aspect ratio")
        if self.direction not in ALLOWED_DIRECTIONS:
            raise TemplateError("direction must be ltr, rtl or auto")
        if not isinstance(self.background, str) or len(self.background) != 7 or not self.background.startswith("#"):
            raise TemplateError("background must be a #RRGGBB color")
        try:
            int(self.background[1:], 16)
        except ValueError as exc:
            raise TemplateError("background must be a valid hexadecimal color") from exc
        if not self.zones:
            raise TemplateError("template must contain at least one zone")
        seen: set[str] = set()
        for z in self.zones:
            if not z.zone_id or z.zone_id in seen:
                raise TemplateError("zone IDs must be unique and non-empty")
            seen.add(z.zone_id)
            vals = (z.x, z.y, z.width, z.height)
            if any(isinstance(v, bool) or not isinstance(v, (int, float)) for v in vals):
                raise TemplateError("zone geometry must be numeric")
            if z.width <= 0 or z.height <= 0 or z.x < 0 or z.y < 0 or z.x + z.width > 100 or z.y + z.height > 100:
                raise TemplateError("zone geometry must fit inside the 0..100 canvas")
            if not z.media or not z.media.issubset(ALLOWED_MEDIA):
                raise TemplateError("zone contains unsupported media type")
            if not isinstance(z.required, bool):
                raise TemplateError("zone required flag must be boolean")

    def to_dict(self) -> dict[str, Any]:
        self.validate()
        return {
            "template_id": self.template_id, "name": self.name,
            "business_types": sorted(self.business_types), "ratios": sorted(self.ratios),
            "direction": self.direction, "background": self.background,
            "zones": [{"zone_id": z.zone_id, "x": z.x, "y": z.y, "width": z.width,
                       "height": z.height, "media": sorted(z.media), "required": z.required}
                      for z in self.zones]
        }


def _zone(zone_id: str, x: float, y: float, w: float, h: float, *media: str, required: bool = False) -> Zone:
    return Zone(zone_id, x, y, w, h, frozenset(media), required)


def default_catalog() -> tuple[DisplayTemplate, ...]:
    """Seven editable starter layouts with Arabic/RTL-aware metadata."""
    catalog = (
        DisplayTemplate("fashion_showcase", {"ar":"عرض الأزياء والملابس","fr":"Vitrine mode","en":"Fashion showcase"}, frozenset({"clothing","shoes","accessories"}), frozenset({"16:9","9:16"}), "auto", "#111827", (
            _zone("brand",0,0,100,14,"text"), _zone("hero",0,14,62,72,"image","video",required=True),
            _zone("product_info",62,14,38,52,"text","price"), _zone("offer",62,66,38,20,"text","price"), _zone("footer",0,86,100,14,"ticker","qr","text"))),
        DisplayTemplate("restaurant_menu", {"ar":"قائمة المطعم والمقهى","fr":"Menu restaurant & café","en":"Restaurant menu"}, frozenset({"restaurant","cafe"}), frozenset({"16:9","9:16"}), "auto", "#241A16", (
            _zone("header",0,0,100,18,"text"), _zone("menu",0,18,68,68,"text","price","image",required=True), _zone("featured",68,18,32,68,"image","video","text"), _zone("footer",0,86,100,14,"ticker","qr","text"))),
        DisplayTemplate("grocery_prices", {"ar":"أسعار البقالة والمتجر","fr":"Prix épicerie & magasin","en":"Grocery prices"}, frozenset({"grocery","retail","general_store"}), frozenset({"16:9","9:16"}), "auto", "#F3F4F6", (
            _zone("header",0,0,100,14,"text"), _zone("items",0,14,100,72,"image","text","price",required=True), _zone("ticker",0,86,100,14,"ticker","text"))),
        DisplayTemplate("pharmacy_info", {"ar":"الصيدلية والمعلومات","fr":"Pharmacie & informations","en":"Pharmacy information"}, frozenset({"pharmacy"}), frozenset({"16:9","9:16"}), "auto", "#EAF7F5", (
            _zone("identity",0,0,100,16,"text"), _zone("content",0,16,72,68,"image","text",required=True), _zone("notice",72,16,28,68,"text","qr"), _zone("footer",0,84,100,16,"ticker","clock","text"))),
        DisplayTemplate("electronics_features", {"ar":"الإلكترونيات والمواصفات","fr":"Électronique & caractéristiques","en":"Electronics features"}, frozenset({"electronics","appliances"}), frozenset({"16:9","9:16"}), "auto", "#101820", (
            _zone("product",0,0,58,86,"image","video",required=True), _zone("specs",58,0,42,58,"text","price"), _zone("offer",58,58,42,28,"text","price"), _zone("footer",0,86,100,14,"qr","ticker","text"))),
        DisplayTemplate("sale_campaign", {"ar":"العروض والتخفيضات","fr":"Promotions & soldes","en":"Sales campaign"}, frozenset({"all"}), frozenset({"16:9","9:16","4:3"}), "auto", "#7F1D1D", (
            _zone("headline",0,0,100,22,"text",required=True), _zone("product",0,22,65,64,"image","video"), _zone("price",65,22,35,64,"price","text"), _zone("footer",0,86,100,14,"ticker","qr","text"))),
        DisplayTemplate("video_ad", {"ar":"الفيديو والإعلان","fr":"Vidéo & publicité","en":"Video advertisement"}, frozenset({"all"}), frozenset({"16:9","9:16"}), "auto", "#000000", (
            _zone("media",0,0,100,86,"video","image",required=True), _zone("caption",0,86,100,14,"text","ticker","qr"))),
    )
    for template in catalog:
        template.validate()
    return catalog


def find_template(template_id: str, catalog: Iterable[DisplayTemplate] | None = None) -> DisplayTemplate:
    if not isinstance(template_id, str) or not template_id.strip():
        raise TemplateError("template_id is required")
    for template in (catalog if catalog is not None else default_catalog()):
        if template.template_id == template_id:
            return template
    raise TemplateError(f"unknown template: {template_id}")


def templates_for_business(business_type: str, catalog: Iterable[DisplayTemplate] | None = None) -> list[DisplayTemplate]:
    if not isinstance(business_type, str) or not business_type.strip():
        raise TemplateError("business_type is required")
    return [t for t in (catalog if catalog is not None else default_catalog())
            if "all" in t.business_types or business_type in t.business_types]
