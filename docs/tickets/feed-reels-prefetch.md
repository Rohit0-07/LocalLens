# AND-10 — Load upcoming Feed and Reels media within a small budget

Status: Ready for review

## Summary

Home waits for a manual page request. Reels waits until the last two entries
and uses a timestamp from the filtered list. Neither warms upcoming photos.
Keep the existing page batches, start the next page early, and reuse Flutter's
image cache for near photos and smaller covers farther ahead.

## Files to touch

- `backend/app/features/feed/service.py` and `backend/tests/features/feed/test_feed_covers.py` — attach available first-photo thumbnails in one query per issue page.
- `app/lib/features/feed/domain/feed_item.dart` — optional cover URL.
- `app/lib/features/feed/presentation/{feed_screen,feed_providers,media_lookahead}.dart` — schedule bounded work and keep manual paging on failure.
- `app/lib/shared/widgets/media_preview_widget.dart` — reuse the displayed preview key.
- `app/lib/features/reels/presentation/{reels_screen,reels_providers}.dart` — warm images, show cached covers, and guard page boundaries.
- `app/test/features/feed/{feed_scope,media_lookahead}_test.dart` and `app/test/features/reels/reels_banner_scroll_test.dart`.
- Android backlog and archived AND-09 ticket.

## Out of scope

No schema, media storage or player changes. Uploaded photos are JPEGs.
There is no playable range buffer for videos here, so skip speculative video
requests. No guessing thumbnail URLs or downloading distant originals.

## Verify command

```sh
cd backend
LOCALLENS_DATABASE_URL=sqlite+aiosqlite:///:memory: .venv/bin/pytest -q tests/features/feed
.venv/bin/ruff check app/features/feed/service.py tests/features/feed/test_feed_covers.py
.venv/bin/mypy app/features/feed/service.py
cd ../app
flutter test --no-pub test/features/feed test/features/reels test/core/runtime_media_origin_test.dart test/core/dock_and_notifications_header_test.dart
flutter analyze --no-pub --no-fatal-infos lib/features/feed lib/features/reels lib/shared/widgets/media_preview_widget.dart test/features/feed test/features/reels
```

## Notes

Measure rapid window changes and next-photo readiness with controlled loads.
Check duplicate requests, stale responses, sparse pages, retry, and scope.

## Results

Before the fix, the scroll tests observed zero early page reads on both
screens. Home now warms up to three upcoming previews. Reels prioritizes
two display photos, then available thumbnails through position six. The
issue-only feed adds at most one media query per page. Reels uses the raw
page's typed cursor and the first page's coordinates.

In a simulated burst of ten window changes 30 ms apart, only the final
six image jobs started. With 50 ms simulated loads, the first two were
ready 140 ms after the last change, including the 90 ms debounce. Peak
concurrency was two per screen. A new window cancels queued jobs. Flutter
finishes ongoing shared image loads, and refreshed pages ignore old results.

99 Flutter tests and 18 backend feed tests passed. Ruff, mypy and targeted
Flutter analysis passed with only informational Flutter deprecations.
Graphify was refreshed. Physical Android latency and data use remain unmeasured.
