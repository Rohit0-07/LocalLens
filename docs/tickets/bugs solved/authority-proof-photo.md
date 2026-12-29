# AND-07 — Show the authority's proof photo during verification

Status: Done (merged in PR #21)

## Summary

The Community Resolution Verification card treats API-relative proof
references as text. Resolve them against the active backend and show an
image. Show a readable unavailable state for missing or failed photos.

## Files to touch

- Issue Detail screen, localized strings and focused widget tests.
- Android backlog and the merged comment display ticket.

## Verify command

```sh
cd app
flutter test --no-pub test/features/issue_detail test/core/runtime_media_origin_test.dart
```

All 25 Flutter tests passed. The regression verifies a rendered photo from
an API-relative path, a failed absolute URL, and a missing reference. A
physical Android device was unavailable.
