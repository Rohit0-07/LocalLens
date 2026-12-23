# fix-report-visibility · Enforce report visibility across the API

Status: Verified in the working tree. Owner approved the Shield Mode verification policy.

## Summary

A report hidden by moderation or owner deletion can still appear on some API surfaces. Unresolved Shield Mode reports can also be returned outside the reporter and authority channels. Use the [product privacy rule](../../LocalLens_App_Info.md) and the first finding in the [bug review](review-bugs-2026-12-22.md) to set the scope.

## Files to touch

- `backend/app/features/issues/visibility.py` holds the shared visibility rules for public queries and viewer-specific access.
- `backend/app/features/issues/service.py` applies the public rule to nearby issues, duplicate suggestions and Wins linked to an issue.
- `backend/app/features/issues/router.py` checks access for detail, timeline, comments and issue actions before returning data or changing state.
- `backend/app/features/auth/service.py`, `backend/app/features/search/service.py`, `backend/app/features/geo/service.py` and `backend/app/features/wards/service.py` apply the public rule to issue content and issue counts exposed by those features.
- `backend/app/features/representatives/service.py` and `backend/app/features/representatives/router.py` scope report data in representative listings, public metrics and official responses.
- `backend/tests/features/issues/test_report_visibility.py` covers the API behavior using synthetic users and reports.
- `backend/tests/features/feed/test_multi_feed_talk_extended.py` and `backend/tests/features/search/test_search.py` update resolved Shield Mode tests to use eligible voters while preserving publication assertions.
- `backend/tests/features/representatives/test_representatives.py` checks official responses for both authorized and signed-out viewers on an unresolved Shield Mode report.

## Implementation plan

1. Add focused regressions in `test_report_visibility.py` for public, shielded, resolved and hidden reports across the affected API surfaces.
2. Add shared rules in `issues/visibility.py`. Apply them in the listed services before pagination or aggregation and in the issue and representative routers before returning protected content or acting on it.
3. Run the visibility and feature suites with isolated SQLite, followed by Ruff and mypy. Update the ticket with the observed results.

## Independent plan review

GPT-6.3 Astra at medium reasoning reviewed the plan and flagged a product decision. The product specification restricts unresolved Shield Mode reports to the authorities, while the current API requires three confirmations to resolve a report. Restricting access through `pending_quorum` can leave a protected report without enough eligible voters.

The owner approved keeping Shield Mode reports private while pending quorum and preserving the current confirmation threshold. Ordinary residents cannot view or vote on those reports. Design a private verification workflow in a separate ticket before launching Shield Mode to residents.

## Acceptance criteria

- Keep visible reports, including resolved Shield Mode reports, in public detail, feed, search, maps and eligible profile, ward and Win views. Preserve separate anonymity rules for attribution.
- Keep unresolved Shield Mode reports out of public lists, public issue counts and duplicate suggestions. Only the reporter, the assigned representative with a matching ward, and authorized moderators or admins can use the relevant private routes. Ordinary viewers receive a 404 from protected issue and related content endpoints. A report without a stored reporter ID grants no reporter access.
- Keep hidden reports and their linked Wins off ordinary API surfaces. Preserve access through the moderation workflow. Verify that an unrelated representative cannot read a protected report by sharing a ward name or role.
- Check access before actions that can return report details or publish changes. Verify denied actions leave state unchanged. Preserve the public API shape and existing action permissions for eligible viewers.
- Require private Shield Mode access before changing a resolved Shield Mode report back to a nonpublic state. Check visibility on issue payloads reloaded after a mutation commits.
- Cover both My Issues routes, both public profile routes, anonymous and unassigned reports, pending quorum, and Win detail and feed after hiding.

## Out of scope

- Media file authorization and image metadata. These have separate findings in the bug and deployment reviews.
- Schema and migration changes, changes to the quorum voting rules, location fuzzing, Flutter changes and deployment.

## Verify command

Force both database URL settings to in-memory SQLite. Keep any test uploads in a temporary directory.

```sh
cd backend
test_media_dir="$(mktemp -d)"
env DATABASE_URL=sqlite+aiosqlite:///:memory: \
  LOCALLENS_DATABASE_URL=sqlite+aiosqlite:///:memory: \
  LOCALLENS_MEDIA_DIR="$test_media_dir" uv run pytest -q \
  tests/features/issues tests/features/auth tests/features/geo \
  tests/features/feed tests/features/search tests/features/wards \
  tests/features/representatives tests/test_issues_geohash_duplicate.py
uv run ruff check app tests/features/issues/test_report_visibility.py \
  tests/features/feed/test_multi_feed_talk_extended.py \
  tests/features/search/test_search.py tests/features/representatives/test_representatives.py
uv run mypy app
```

## Verification and sign-off

The technical lead reviewed the privacy checks and requested regressions for reopening resolved Shield Mode reports and visibility changes before a mutation response reloads. The lead signed off on the revision subject to independent verification.

GPT-6.2 Sol at medium independently passed all 266 scoped tests across five in-memory SQLite runs, Ruff on the application and touched tests, mypy on 64 source files, and `git diff --check`. Pytest reported 18 deprecation warnings from timestamp defaults. SQLite coverage checks the response behavior but does not exercise PostgreSQL row locks. The PostgreSQL integration checks and private quorum workflow remain pre-launch work.
