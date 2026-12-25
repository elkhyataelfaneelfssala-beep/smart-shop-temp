# SMART SHOP DISPLAY — v2.1

## Scope: starter display-template catalog

Added a validated, multilingual starter catalog describing seven layout families:

1. Fashion/clothing showcase.
2. Restaurant and café menu.
3. Grocery and general-store prices.
4. Pharmacy information.
5. Electronics and product specifications.
6. Promotions and sale campaigns.
7. Video advertisements.

Each template defines Arabic/French/English labels, supported business types, supported aspect ratios, text direction (`auto` supports language-aware layout selection), background color, and named content zones. Zones use normalized 0–100 canvas coordinates and declare accepted media types and whether the zone is required.

## Files added

- `tools/template_catalog.py`: immutable reference model, validation, lookup and business-type filtering.
- `tools/test_template_catalog.py`: unit tests for catalog integrity and invalid configurations.
- `docs/contracts/template-v1.schema.json`: JSON Schema contract.
- `docs/contracts/sample-templates-v1.json`: complete sample catalog export.

## Verification

Run:

```bash
python -m unittest discover -s tools -p 'test_*.py' -v
```

The template-specific tests verify the seven templates, unique IDs, multilingual labels, direction values, business filtering, universal templates, geometry bounds, media allow-list, required flags, and serialization.

## Important limitations

This milestone defines and validates template metadata only. It does not yet render these layouts in Flutter or Android TV, provide a live visual editor/preview, upload templates to Firebase, or verify rendering on physical televisions. Coordinates are normalized design metadata; production rendering must adapt them to actual display safe areas, resolution, overscan, accessibility/text scaling, and portrait/landscape constraints. The `auto` direction flag requires runtime locale/content-direction resolution. The pharmacy template is a generic information layout and must not be treated as a source of medical advice or medication claims.
