# fix-fuzzed-upload-gps · Keep precise GPS out of fuzzed JPEGs

Status: Verified in the working tree. Technical lead approved this fix for explicitly fuzzed uploads.

## Summary

Uploads with location fuzzing store rounded coordinates in PostgreSQL or SQLite. The full-size JPEG currently receives the original captured coordinates. The database row and image should expose the same permitted precision. See [bug 02](review-bugs-2026-12-22.md).

## Files to touch

- `backend/app/features/media/service.py` uses the already-processed coordinates for JPEG metadata.
- `backend/tests/features/media/test_media_exif_gps.py` covers the served JPEG, thumbnail and upload response for a protected photo.

## Implementation plan

1. Add a regression in `test_media_exif_gps.py` with a synthetic JPEG that already carries GPS metadata. Assert that a fuzzed upload returns rounded coordinates, writes only those coordinates into the served full-size image, and leaves the thumbnail without GPS.
2. Pass processed coordinates into the EXIF writer in `media/service.py`. Keep the ordinary upload behavior, camera verification and capture timestamps.
3. Run the EXIF and media pipeline suites and static checks.

## Acceptance criteria

- A fuzzed upload exposes only the existing two-decimal precision in its response and full-size JPEG. Any original GPS metadata is removed during upload re-encoding.
- A protected thumbnail contains no GPS. Existing ordinary and no-coordinate image behaviors still pass.
- A retry that sends the same `is_fuzzed` request receives the same privacy treatment. Test ordinary uploads with more than two decimal places to verify their precision is preserved.

## Out of scope

- Flutter propagation of Shield Mode through immediate uploads and cached outbox uploads. Follow with a separate ticket covering the app and the server's Shield Mode report coordinates.
- Authorization and ownership of media and previously stored files. These need separate pre-launch checks.
- Schema changes or a different rounding policy.

## Verify command

```sh
cd backend
test_media_dir="$(mktemp -d)"
env DATABASE_URL=sqlite+aiosqlite:///:memory: \
  LOCALLENS_DATABASE_URL=sqlite+aiosqlite:///:memory: \
  LOCALLENS_MEDIA_DIR="$test_media_dir" uv run pytest -q \
  tests/features/media/test_media_exif_gps.py \
  tests/features/media/test_media_pipeline_extended.py
uv run ruff check app/features/media/service.py tests/features/media/test_media_exif_gps.py
uv run mypy app
```

## Verification and sign-off

The technical lead reviewed the change and approved it subject to independent verification. GPT-6.2 Sol at medium passed all 11 scoped tests on isolated SQLite, Ruff on both changed files, and mypy on 64 source files. Shield Mode propagation, cached uploads, and previously stored files remain separate pre-launch work.
