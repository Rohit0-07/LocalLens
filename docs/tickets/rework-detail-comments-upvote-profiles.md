# rework-detail-comments-upvote-profiles: Comment bottom sheet hover cards, top comment button, visual timeline rework, clickable representative profiles, and admin upvote proximity fix

Status: Done

## Summary

1. Upvote Bad Request Root Cause & Admin Bypass: Upvoting returned HTTP 400 (`out_of_radius`) whenever the device's location was > 5km from the issue (e.g. testing from Mac, simulator, or outside the ward), and admin accounts had no override. Allow admin/superuser accounts to bypass the 5km geofence check so platform managers and developers can test and curate civic issues from anywhere.
2. Comment Bottom Sheet Hover Card: In reels, tapping the comment button currently navigated away from the video. Change it to open a modal bottom sheet hover card over the video. Apply the same hover card to issue cards and local talk cards in feeds.
3. Top Comment Action in Detail Views: In `IssueDetailScreen`, add a comment action button in the top action bar next to the upvote button so users do not need to scroll all the way down to comment.
4. Detailed Page Rework & Visual Lifecycle: Replace the complicated raw audit timeline with an intuitive, clean visual progress tracker (Reported -> Acknowledged -> In Progress -> Resolved & Verified) with clear status highlights.
5. Clickable Representative Profiles: In `OfficialResponseCard` and audit timeline entries, make the official representative's name, avatar, and response header clickable, navigating to `/users/:userId`. Expose `user_id` on `OfficialResponseOut` in the backend.

## Files to touch

- `backend/app/features/issues/router.py` — pass admin status to `upvote_issue`.
- `backend/app/features/issues/service.py` — bypass 5km proximity check for admin users.
- `backend/app/features/representatives/schemas.py` — add `user_id` to `OfficialResponseOut`.
- `backend/app/features/representatives/service.py` — populate `user_id=rep.user_id` in `get_official_responses`.
- `app/lib/features/rep_dashboard/domain/official_response.dart` — support `userId` field.
- `app/lib/features/issue_detail/presentation/widgets/comments_sheet.dart` — modal bottom sheet hover card for comments.
- `app/lib/features/reels/presentation/reels_screen.dart` — open comment bottom sheet on comment button tap.
- `app/lib/features/feed/presentation/widgets/issue_card.dart` — open comment bottom sheet on comment button tap.
- `app/lib/features/feed/presentation/widgets/local_talk_card.dart` — open comment bottom sheet on comment button tap.
- `app/lib/features/issue_detail/presentation/screens/issue_detail_screen.dart` — add top comment action button and wire bottom sheet / scroll.
- `app/lib/features/issue_detail/presentation/widgets/official_response_card.dart` — make representative name and avatar clickable to open `/users/:userId`.
- `app/lib/features/issue_detail/presentation/widgets/audit_timeline_card.dart` — redesign timeline into intuitive visual lifecycle tracker with clickable representative references.
- `backend/tests/features/issues/test_upvote_and_media_expansion.py` — test admin upvote bypass outside 5km radius.
- `backend/tests/features/representatives/test_official_response_user_id.py` — test `user_id` in `OfficialResponseOut`.
- `app/test/features/issue_detail/detail_page_rework_test.dart` — test comment hover card, top comment action, and clickable rep profiles.

## Out of scope

- Database schema migration (User and RepresentativeProfile already have `user_id` and `is_admin`/`role`).
- Redesigning unrelated settings or auth screens.

## Verify command

```sh
cd app && flutter analyze && flutter test test/features/issue_detail/detail_page_rework_test.dart test/features/reels/reels_banner_scroll_test.dart test/features/feed/media_display_and_like_toggle_test.dart
cd backend && uv run pytest tests/features/issues/test_upvote_and_media_expansion.py tests/features/representatives/test_official_response_user_id.py
```

## Notes

- Preserve existing test keys (`reelCommentButton_${issue.id}`, `upvote_button_${issue.id}`, `officialResponseCard_${response.issueId}`, etc.).
- Ensure no instructions walls: keep UI clean, visual, and intuitive without adding instructive text paragraphs.
