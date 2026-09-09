# ui-feed-talk-reels-fixes: Fix NoticeCard overflow, LocalTalk clickability & detail page, Home hover header, and Reels visibility & overlay rework

Status: Done

## Summary

Diagnose and resolve six user-reported UI/UX regressions across Feed, Local Talk, and Reels:
1. `NoticeCard`: Header row with `officialHeader` and validity badge overflows screen width on mobile viewports.
2. `LocalTalkCard`: The card in the home feed is not clickable (only author avatar opens profile).
3. `LocalTalkDetailScreen`: No detail screen exists for local talk posts to view the full discussion, comments, or chat.
4. `FeedScreen` Top Bar: `AnimatedContainer` inside a `Column` before `Expanded` pushes all feed posts down when animating back in; needs a hover-on-top overlay with smooth slow slide animation that does not displace feed posts.
5. `Reels`: Reel section shows "No reels yet" because `ReelsController` queries `fetchMultiTypeFeed` with device GPS coordinates restricted to 5 km, returning 0 items when outside Ward 45.
6. `_ReelPage`: Heavy scrim and oversized bottom info panel cover half the video/media viewport; needs a compact modern reel layout with right-rail action buttons (like, comments/open detail, share) and video play support.

## Files to touch

- `app/lib/features/feed/presentation/widgets/notice_card.dart` — wrap header badge in `Flexible(child: Text(..., overflow: TextOverflow.ellipsis))` so validity badge is never pushed off-screen.
- `app/lib/features/feed/presentation/widgets/local_talk_card.dart` — make card root clickable via `InkWell` navigating to `/talk/:id` (or calling tap callback).
- `app/lib/features/ward/presentation/screens/local_talk_detail_screen.dart` — NEW: dedicated detail screen for Local Talk post with full topic, title, body, media gallery/preview, author info, and comments/chat list + reply composer.
- `app/lib/core/router/app_router.dart` & `route_paths.dart` — add `/talk/:id` route for `LocalTalkDetailScreen`.
- `app/lib/features/feed/presentation/feed_screen.dart` — refactor from `Column([AnimatedContainer, Expanded])` to `Stack` so the top header hovers on top with smooth `AnimatedSlide` / backdrop, leaving feed posts stable without snapping down.
- `app/lib/features/reels/presentation/reels_providers.dart` — fetch unscoped by default (or fallback to unscoped when nearby returns empty) so reels are visible anywhere; include both `mediaUrls` and `videoUrl`.
- `app/lib/features/reels/presentation/reels_screen.dart` — rework `_ReelPage` overlay to be compact at the bottom, add right-rail social actions (upvote, comments, share), tap-to-play video preview, and reduce scrim coverage.
- `app/test/features/feed/diagnose_reported_issues_test.dart` — tests verifying NoticeCard non-overflow, LocalTalkCard navigation, FeedScreen hover header, and Reels visibility/behavior.

## Out of scope

- Backend database migration (Local Talk comments can reuse the local talk post reply count & optimistic in-memory or comment store, or existing `/issues/{id}/comments` pattern).
- Modifying authentication/login workflows.

## Verify command

```sh
cd app && flutter analyze && flutter test test/features/feed/diagnose_reported_issues_test.dart test/features/feed/ test/features/reels/
```

## Notes

- Keep all existing keys in `FeedScreen` (`feedTitleTap`, `feedScopeChip_all`, `feedFilterChip_all`, `feedAreaLabel`, `feedHeader`, `feedOutboxButton`, `feedNotificationButton`) and `ReelsScreen` (`reelsHeader`, `reelsRefreshButton`) stable.
- Follow AGENTS.md conventions for Riverpod, go_router, and design tokens (`AppColors`).
