# L-2 — Distinguish expired verification from a dispute

Status: Ready for review. Owner approved the new status.

## Summary

The expiry endpoint labels a report Disputed when the verification window
closes with fewer than three confirmations. This can happen without any
dispute votes. Give the expired window its own label and preserve existing
handling of actual dispute votes.

## Files to touch

- This ticket, the pilot review and the archived retry ticket.
- `backend/app/features/issues/service.py` and `backend/app/features/search/router.py`.
- `backend/tests/test_quorum_resolution.py`.
- `app/lib/core/{l10n/app_strings,utils/string_formatters}.dart` and
  `app/lib/features/search/{domain/search_filters,presentation/advanced_filter_sheet}.dart`.
- `app/test/core/string_formatters_test.dart`, `app/test/features/search/search_filters_test.dart`
  and `FIX_NEED.md`.

## Out of scope

Schema changes, historical reports, voting thresholds, and deployment.

## Verify command

```sh
(cd backend && LOCALLENS_DATABASE_URL=sqlite+aiosqlite:///:memory: \
  .venv/bin/pytest -q tests/test_quorum_resolution.py tests/test_escalation_ladder.py tests/features/search tests/features/issues/test_report_visibility.py &&
  .venv/bin/ruff check app/features/issues/service.py app/features/search/router.py tests/test_quorum_resolution.py &&
  .venv/bin/mypy app/features/issues/service.py app/features/search/router.py)
(cd app && flutter test --no-pub test/core/string_formatters_test.dart test/features/search test/features/feed/issue_card_test.dart test/features/issue_detail/issue_detail_camera_and_timeline_test.dart)
graphify update .
```


Verify an expired window with zero disputes, one with an actual dispute,
and one with enough confirmations. Ensure Flutter distinguishes the two
statuses in the issue badge and search filters.

## Results

An expired verification with fewer than three confirmations and zero
disputes now returns `verification_expired`. Tests cover a real dispute
count, a sufficient confirmation count, repeat expiry checks and search
filtering. Flutter shows the new label in all five supported languages.
Existing reports marked Disputed were outside the scope of this fix.

79 backend and 70 Flutter tests passed. Ruff and mypy passed. The targeted
Flutter analysis reported three SDK deprecations. Graphify was refreshed.
