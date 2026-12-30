# AND-12 — One flag per profile and public category counts

Status: Ready for review

## Summary

Concurrent flags can produce an error or lose an increment. The three-dot
menu lacks feedback after submission and the feed omits flag summaries.
Enforce one report per profile and issue, including when a win links to it.
Show the total and let viewers tap to see counts by category.

## Owner decisions

The owner approved public counts by category only. Keep written details and
reporter identities private. The owner approved a migration matching the ORM
constraints while preserving existing reports. Stop on duplicates for review.

## Files to touch

- `backend/alembic/versions/*_ensure_issue_flags.py` — add missing table or indexes safely.
- `backend/app/features/issues/{service,schemas}.py` and `backend/app/features/feed/service.py` — conflict handling, atomic counters, and batched summaries.
- `backend/tests/features/issues/test_flag_{summary,migration}.py` — visibility, races and migration parity.
- `app/lib/features/feed/domain/feed_item.dart`, `app/lib/features/issues/domain/flag_summary.dart` — hand-written summary parsing.
- `app/lib/features/feed/presentation/{feed_providers,widgets/issue_card,widgets/win_card}.dart` and `app/lib/features/reels/presentation/{reels_providers,reels_screen}.dart` — account-aware feed data and visible controls.
- `app/lib/features/issues/presentation/{providers/flag_issue_provider,widgets/flag_issue_dialog,widgets/flag_summary_button}.dart`, `app/lib/core/l10n/app_strings.dart` — submission feedback, shared counts, translations.
- `app/test/features/issues/flag_summary_test.dart`, Android backlog and archived AND-11 ticket.

## Out of scope

Moderation policy, public free text, identity disclosure, automatic removal
of old reports, PostgreSQL cutover, and unrelated schema drift.

## Verify command

```sh
cd backend
LOCALLENS_DATABASE_URL=sqlite+aiosqlite:///:memory: .venv/bin/pytest -q tests/features/issues/test_flag*.py tests/features/issues/test_report_visibility.py tests/features/feed
.venv/bin/ruff check app/features/issues/{service,schemas}.py app/features/feed/service.py tests/features/issues/test_flag_{migration,summary}.py
.venv/bin/mypy app/features/issues/{service,schemas}.py app/features/feed/service.py
cd ../app
flutter test --no-pub test/features/issues test/features/feed test/features/reels
flutter analyze --no-pub --no-fatal-infos lib/features/issues lib/features/feed lib/features/reels lib/core/l10n/app_strings.dart test/features/issues/flag_summary_test.dart
```

## Notes

Use isolated databases for fresh upgrades, pre-existing tables, conflicting
rows, and concurrent writers. Verify both account switching and guest viewing.

## Results

The regression reproduced an unhandled uniqueness failure with simultaneous
requests and a missing flags table after a fresh Alembic upgrade. The new
migration creates the table or adds missing guarantees. It stops on duplicate
identities without discarding reports. Downgrade retains reports and indexes.

Issue and win feed entries share the same category totals. Reels also displays
the breakdown. Counts come from stored reports in one grouped read per page,
with no separate request to open the breakdown. Unknown legacy categories
appear as Other. Only the requesting viewer gets their own flagged status.
Duplicate submissions return 409 and the client refreshes the counts.

47 backend tests and 107 Flutter tests passed. Ruff and mypy passed. Flutter
analysis reported informational deprecations only. The database checks used
SQLite in memory and separate file-backed connections for the race and
migration tests. Live PostgreSQL and physical Android were not tested.
