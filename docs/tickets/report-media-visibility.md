# Pilot 03 — Apply report visibility to photos and thumbnails

Status: Ready for review

## Summary

Report endpoints enforce visibility, but the file route serves a local file
or redirects to a public bucket URL without checking the viewer. The upload
path also requests public bucket access. Restricting the API alone would
leave direct storage links available.

## Files to touch

- This ticket, the pilot review and the archived Pilot 04 ticket.
- `backend/app/features/media/{router,service}.py`, `backend/app/core/storage.py`
  and `backend/app/features/issues/service.py` for authorized reads, private bucket
  access, demo asset associations and proof linking.
- `backend/tests/test_media.py`, `backend/tests/features/media/test_media_{delete,exif_gps,seed_and_demo,visibility}.py`
  and `backend/tests/features/issues/test_report_visibility.py` for API coverage.
- `app/lib/app.dart`, `app/lib/core/utils/media_url.dart`,
  `app/lib/shared/widgets/media_preview_widget.dart` and `app/test/core/runtime_media_origin_test.dart`.
- `app/test/features/issue_detail/issue_detail_camera_and_timeline_test.dart` for a session-specific proof preview fixture.
- Under `app/lib/features`, the image consumers in `feed/presentation/{media_lookahead,widgets/issue_card,widgets/win_card}.dart`,
  `reels/presentation/reels_screen.dart`, `profile/presentation/{widgets/profile_avatar,screens/edit_profile_screen,screens/profile_screen}.dart`
  and `issue_detail/presentation/{screens/issue_detail_screen,widgets/audit_timeline_card}.dart`.

## Out of scope

Live bucket changes, historical object migration, shared data edits and deployment.

## Verify command

```sh
(cd backend && media="$(mktemp -d)" && cp ../seed/media/* "$media/" &&
 LOCALLENS_MEDIA_DIR="$media" LOCALLENS_DATABASE_URL=sqlite+aiosqlite:///:memory: \
 .venv/bin/pytest -q tests/test_media.py tests/test_health.py tests/features/media tests/features/issues tests/features/feed &&
 .venv/bin/ruff check app/core/storage.py app/features/media app/features/issues/service.py tests/test_media.py tests/features/media tests/features/issues/test_report_visibility.py &&
 .venv/bin/mypy app/core/storage.py app/features/media app/features/issues/service.py)
(cd app && flutter test --no-pub test/core/runtime_media_origin_test.dart test/features/{feed,reels,profile,issue_detail} &&
 flutter analyze --no-pub --no-fatal-infos $(git diff --name-only --relative -- lib test))
graphify update .
```

## Owner decision

Owner approved on 2026-12-31 to apply report visibility to originals and thumbnails,
restrict unlinked uploads to the uploader and deny deleted media. Include
private handling for new bucket uploads. Review existing cloud objects and
permissions separately before rollout.

## Acceptance checks

Cover signed-out viewers, the author, other residents, assigned authorities
and moderators. Test public, shielded, hidden, resolved and deleted reports.
Check API and app behavior, including session changes, cached media, seed
assets, proof photos and the absence of public redirects for private files.

## Results

New media uses the API file route for both storage backends. Original and
thumbnail requests check report visibility or unlinked ownership before
reading bytes. Deleted media is denied. Resolution uploads are linked in the
resolution transaction and superseded proofs return to owner-only access.
Bundled development and test fixtures follow the matching report's visibility.
Flutter sends credentials only to the configured API file route and separates
image cache entries by session. Uploaded avatars have no report association,
so other accounts see the initials fallback.

180 backend tests passed (179 in the suite plus an additional assigned-authority
proof check). 179 Flutter tests passed. Ruff and mypy passed. Analysis
reported 14 SDK deprecations and backend tests reported datetime warnings.
Graphify was refreshed. SQLite, local files and a simulated S3 client were
used. No physical device or live bucket was tested.

## Before rollout

Verify that the bucket and any CDN deny direct public reads. New uploads no
longer request a public ACL. Review old public URLs, object permissions and
cached copies separately. Existing cloud objects and stored URLs were not
migrated. Pre-existing unlinked proof uploads require review before sharing.
