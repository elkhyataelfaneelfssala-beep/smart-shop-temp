# SMART SHOP DISPLAY

A staged project for a cross-platform shop-control app (Flutter) and Android TV player (Kotlin).

## Current reference milestone: v2.0

Time-based campaign scheduling is represented by a deterministic Python domain model in `tools/content_scheduler.py`. This is not yet an integrated production feature.

## Run reference tests

```bash
python -m unittest discover -s tools -p 'test_*.py' -v
```

## Project status

- Requirements and architecture documentation: present.
- Flutter and Android TV source skeletons: present, not yet build-verified.
- Playlist, transfer, enrollment, screen-registry and scheduling reference models: present.
- Firebase deployment, production authentication, integrated phone-to-TV flow, APK/AAB builds and physical-device validation: not completed.

Never deploy the current deny-by-default Firebase rules as a claim of completed backend functionality. Production security rules and integration tests are still required.

## Template catalog: v2.1

A multilingual starter catalog of seven business display templates is defined in `tools/template_catalog.py`. The JSON contract and sample export are in `docs/contracts/template-v1.schema.json` and `docs/contracts/sample-templates-v1.json`. These are validated reference definitions; visual rendering and in-app editing are not yet integrated.
