# align-local-talk-profiles-and-profile-feed: Align Local Talk author profiles, link new talk posts, and enrich profile issue feed

Status: Done

## Summary

1. Local Talk Seed Data & Profiles: Align all Local Talk seed posts and discussion comments to match actual user profiles defined in `seed/data/users.json` (Asha Deshmukh, Vikram Patil, Farah Ansari, Rahul Kadam, Sneha Kulkarni, Priya Nair, Rajesh Shinde, Amit Shah, Kavita Menon, Rohit Verma, Meera Iyer).
2. Linking New Local Talk Posts: Ensure when someone creates a Local Talk post or comment, their profile (`author_id`, `author_name`, and user display name) is correctly attached and serialized in backend (`LocalTalkPostOut.author_id`) and frontend.
3. Profile Issue Feed Redesign: The user's reported issues in `ProfileScreen` currently render as anonymous 3-column photo rectangles (`_UserIssueGridTile`), hiding issue title, description, category, timestamp, upvotes, and ward. Replace this with an informative issue card feed (`_UserIssueCard`) displaying the full issue context directly on the profile page.

## Files to touch

- `seed/data/local_talk.json` — update author names and IDs to match exact names in `seed/data/users.json`.
- `app/lib/features/ward/presentation/screens/local_talk_detail_screen.dart` — map seed comments and posts to exact user profiles from `users.json`, use logged-in user profile display name when submitting new comments, and ensure author taps navigate to profiles.
- `app/lib/features/feed/presentation/widgets/local_talk_card.dart` — ensure author tap opens reporter profile via `openReporterProfile`.
- `backend/app/features/wards/schemas.py` — add `author_id` to `LocalTalkPostOut`.
- `backend/app/features/wards/service.py` — pass `author_id` in `to_local_talk_post_out` and derive `author_name` from `user.display_name` or `username` in `create_local_talk_post`.
- `app/lib/features/profile/presentation/screens/profile_screen.dart` — replace 3-column photo rectangle GridView with an informative issue card list displaying title, description, category, status, relative time, and upvotes.
- `app/test/features/profile/profile_posts_and_public_profile_test.dart` — verify profile issue cards display title and status.
- `app/test/features/feed/local_talk_detail_navigation_test.dart` — verify Local Talk posts and comments reflect the aligned citizen profile names.
- `backend/tests/features/feed/test_multi_feed_talk_extended.py` — verify `author_id` in `LocalTalkPostOut`.

## Out of scope

- Changing database schema or adding new tables.
- Modifying unrelated screens in `rep_dashboard` or `admin`.

## Verify command

```sh
cd app && flutter analyze && flutter test test/features/feed/local_talk_detail_navigation_test.dart test/features/profile/profile_posts_and_public_profile_test.dart test/features/profile/profile_redesign_test.dart
cd backend && uv run pytest tests/features/feed/test_multi_feed_talk_extended.py
```

## Notes

- Retain `Key('userIssueItem_${issue.id}')` and `Key('deleteIssue_${issue.id}')` so existing tests and delete flows work without breakage.
- Keep `ACTIVE` and `RESOLVED` status texts visible on the new profile issue cards.
- Follow AGENTS.md conventions.
