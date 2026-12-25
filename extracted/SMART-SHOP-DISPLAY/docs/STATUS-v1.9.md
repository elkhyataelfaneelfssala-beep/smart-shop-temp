# SMART SHOP DISPLAY — v1.9 status

## Scope: multi-screen and branch reference model

Added `tools/screen_registry.py`, an in-memory reference model for:
- screen registration scoped by `shop_id` + `branch_id` + `screen_id`;
- listing screens within one branch;
- assigning a playlist to one screen or all enabled screens in a branch;
- all-or-nothing branch assignment when a disabled screen is present;
- heartbeat timestamps and online/offline/disabled status.

## Verification

Run from the repository root:

```bash
python -m unittest discover -s tools -p 'test_*.py' -v
```

This is domain-model testing only. It does not prove Firebase authorization, concurrent transaction safety, push delivery, mobile UI integration, or TV connectivity. Production implementation still requires authenticated shop membership/roles, backend-enforced tenant isolation, durable storage, atomic batch/transaction semantics and integration tests.

## Not completed

- No Firebase project was created or deployed.
- Firestore rules remain deny-all by design.
- No Flutter or Android APK/AAB was built.
- No physical TV or multi-branch field test was performed.
