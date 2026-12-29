# AND-08 — Reuse profile reads and bound preview image size

Status: Done (merged in PR #22)

## Summary

The public profile header and issue grid request the same payload separately.
The own-profile All and Active filters request the same page again on each
switch. Reuse those reads and cap thumbnail decode size for feed previews.

## Files to touch

- Profile providers, profile screens, and profile widget tests.
- Shared media preview and runtime media-origin tests.
- Android backlog and merged authority-proof ticket.

## Verification

Count requests on the first public-profile visit and after reopening.
Exercise All, Active and Resolved, explicit refresh, cache expiry and
an account switch. Verify the media helper still resolves relative images
against the active backend. Record the scope of the measurements.

```sh
cd app
flutter test --no-pub test/features/profile test/features/feed test/core/runtime_media_origin_test.dart
```

## Results

- First public-profile visit uses one profile request for the header and
  posts. The earlier code requested the same endpoint twice. Reopening
  within one minute reuses the payload. Refresh, expiry, and an account
  switch each trigger a fresh read.
- All → Active → Resolved → All uses two requests instead of four.
  Resolved retains its own server query and result limit.
- The in-memory cache keeps up to 12 public profiles and four own-issue
  pages per account and backend. Thumbnail decoding fits within
  1024 × 1024 pixels. Full-screen media keeps its original resolution.

Request counts were verified in widget tests. Cold startup and frame
timing on a physical Android device remain unverified.
