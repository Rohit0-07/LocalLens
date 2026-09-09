# fix-detail-overflows-duplicate-wards-and-community-wins: Fix detail page overflows, duplicate ward display, and add community wins with complete citizen profiles

Status: Done

## Summary

1. Detail page ward name row (`issueDetailWardLink`) and Assigned Authority card category ("Street Lighting") overflow horizontally on narrow viewports; ward name is redundantly displayed twice in the top section and again inside AssignedAuthorityCard.
2. Community wins (civic wins where neighborhood citizens uploaded resolution proofs) need to be properly populated in seed data, with complete citizen profiles (avatars, bios, badges), linked in the detailed issue page and audit timeline to the citizen's profile.
3. Win contributor credits should explicitly credit the resolver citizen.

## Files to touch

- `app/lib/features/issue_detail/presentation/screens/issue_detail_screen.dart` — prevent ward link overflow; remove duplicate ward ActionChip; support community resolver profile linking
- `app/lib/features/issue_detail/presentation/widgets/assigned_authority_card.dart` — remove duplicate ward mention and fix category label overflow
- `app/lib/features/issue_detail/presentation/widgets/audit_timeline_card.dart` — route community wins in timeline to citizen resolver profile
- `backend/app/features/issues/service.py` — include resolver name in `create_win_for_issue` contributor credits
- `seed/data/issues.json` — configure community wins with neighborhood citizen proofs and community resolution
- `app/test/features/issue_detail/detail_page_rework_test.dart` — widget tests for overflow prevention, no duplicate ward chip, and community resolver navigation

## Out of scope

- Database schema migration (columns `resolved_by`, `resolution_type`, `resolution_proof`, and `reporter_id` already exist).
- Redesigning unrelated feed or settings tabs.

## Verify command

```sh
cd app && flutter test test/features/issue_detail/
cd backend && uv run pytest tests/features/issues/
```

## Notes

- Follow AGENTS.md conventions: minimal diff, bounded scope.
- Maintain compatibility with all 5 localization files.
