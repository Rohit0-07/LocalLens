# fix-local-talk-detail-and-nav: Fix Local Talk detail navigation & seeding, compact bottom nav bar, and update reel section tag

Status: Done

## Summary

Resolve user-reported issues across Local Talk, Reels, and App Shell:
1. `LocalTalk`: Clicking a Local Talk card does not open the detail page because `app_router.dart` redirect intercepts `/talk/*` and `locallens://talk/*` and redirects back to `/feed`.
2. `LocalTalkDetailScreen`: Must be well-seeded with rich discussion data and handle null `initialPost` with seeded post content across topics and wards.
3. Bottom Bar: Remove text labels ("Home", "Map", "Reels", "Profile") from the bottom navigation bar tabs to free up vertical viewport space for the entire app.
4. Reels Section Tag: Update the reel category/section badge tag on civic reels to be distinct and properly styled/labeled.
5. Hyperlocal Alignment: Ensure Local Talk is firmly anchored to the user's ward/area coords and respects the community Q&A purpose (LocalLens_App_Info.md §D).
6. Profile Linking: Make author profiles completely clickable in the comment section of Local Talk and Issue Details (linking to public profile or user profile via `openReporterProfile`), and ensure backend returns `user_id`/`author_id` in `CommentResponse`.

## Files to touch

- `app/lib/core/router/app_router.dart` — remove `/talk/` and `talk` host legacy redirects so `LocalTalkDetailScreen` is reachable via card taps and deep links; remove text labels from bottom nav bar and compact height.
- `app/lib/features/ward/presentation/screens/local_talk_detail_screen.dart` — enrich seed comments, add lookup/fallback for seeded ward discussions by ID when `initialPost` is null, provide comprehensive community talk comments across topics, and make comment & post author profiles clickable with `openReporterProfile`.
- `app/lib/features/reels/presentation/reels_screen.dart` — update reel section tag / category badge to be prominently labeled and styled, and make reporter handle clickable.
- `backend/app/features/issues/schemas.py` — add `user_id` and `author_id` to `CommentResponse`.
- `backend/app/features/issues/service.py` — map `user_id` and `author_id` in `CommentResponse` instances.
- `seed/data/local_talk.json` — add more diverse local talk discussions across wards (power outages, lost pets, neighborhood announcements).
- `backend/app/features/wards/service.py` — ensure `create_local_talk_post` defaults coordinates to ward center when coordinates are omitted.
- `app/test/core/deep_linking_test.dart` — update talk deep link test to expect `/talk/100` instead of redirecting to `/feed`.
- `app/test/core/offline_sync_onboarding_extended_test.dart` — update talk route test to expect `/talk/45`.
- `app/test/features/feed/local_talk_detail_navigation_test.dart` — regression test for tapping LocalTalkCard opening LocalTalkDetailScreen, comment author profile tapping, and deep linking.
- `backend/tests/features/issues/test_comments.py` — test that comment responses contain `user_id` / `author_id`.

## Out of scope

- Rewriting unrelated screen layouts.
- Adding third-party chat libraries.

## Verify command

```sh
cd app && flutter analyze && flutter test test/features/feed/local_talk_detail_navigation_test.dart test/core/deep_linking_test.dart test/features/feed/diagnose_reported_issues_test.dart
cd backend && uv run pytest tests/features/issues/test_comments.py
```

## Notes

- Keep Semantics label in bottom bar for accessibility even though visual text label is omitted.
- Follow AGENTS.md conventions.
