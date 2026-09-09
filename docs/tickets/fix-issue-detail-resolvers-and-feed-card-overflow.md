# fix-issue-detail-resolvers-and-feed-card-overflow: Fix detailed issue page resolvers display & account linking, and feed issue card layout overflow

Status: Done

## Summary

Two issues reported by user:
1. Home screen issue card header meta (`issueHeaderMeta_<id>` in `issue_card.dart:136`) overflowed by 68 pixels on the right because the ward link `InkWell` is not flexible within the unconstrained meta row.
2. Detailed issue page (`IssueDetailScreen`) needs to display the people who resolve the issue and link properly to the correct account:
   - Make the resolver in `_CommunityVerificationWidget` and `AuditTimelineCard` clickable, routing to their user profile (`RoutePaths.publicProfileFor(userId)`).
   - In `AuditTimelineCard`, fix `repUserId` to prioritize `assignedRepresentative.userId` over raw `rep.id`, and include resolver attribution in the final resolved timeline stage.
   - For resolved issues, display the resolution attribution clearly even if image proof is absent, and update the community verification header to reflect verified status.
   - Update seed data (`seed/data/issues.json`, `seed/data/official_responses.json`, `backend/seed.py`) to link issues to their legitimate ward representatives (Ward 45 -> Hon. Meera Iyer, user 2; Ward 18 -> Hon. Rajesh Shinde, user 9) and correct account names instead of unlinked department gang strings, with 3 confirmations on resolved issues.

## Files to touch

- `app/lib/features/feed/presentation/widgets/issue_card.dart` — wrap ward link `InkWell` in `Flexible`
- `app/lib/features/issue_detail/presentation/screens/issue_detail_screen.dart` — make resolver attribution clickable to profile, display for resolved issues, update resolved state header
- `app/lib/features/issue_detail/presentation/widgets/audit_timeline_card.dart` — fix `repUserId` to check `assignedRepresentative.userId`, make proof resolver clickable, show resolver in Event 5
- `seed/data/issues.json` — assign representatives, set `resolved_by` to actual representatives/citizens, set `confirmations_count: 3` for resolved issues
- `seed/data/official_responses.json` — set correct representative IDs (1 for Ward 45, 2 for Ward 18)
- `backend/seed.py` — ensure issues seed defaults `assigned_representative_id` appropriately
- `app/test/features/issue_detail/detail_page_rework_test.dart` — add tests for clickable resolver profile link and feed card overflow regression

## Out of scope

- Altering unrelated feed card components or design tokens.
- Modifying backend database schema with new columns (existing models and endpoints already support assigned representatives and user profile routing).

## Verify command

```sh
cd app && flutter test test/features/feed/ test/features/issue_detail/
cd backend && uv run pytest tests/features/issues/
```

## Notes

- Follow AGENTS.md conventions: minimal diff, no drive-by refactoring.
- Ensure all 5 languages in `app_strings` remain intact or use existing translation keys.
