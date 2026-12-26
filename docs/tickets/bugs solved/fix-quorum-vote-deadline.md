# fix-quorum-vote-deadline: Reject votes when quorum expires

Status: Done (merged in PR #4)

## Summary

A pending resolution can accept a vote after its deadline and create a Win if
the vote is the third confirmation. Reject votes at or after the stored
deadline before recording a vote or changing the issue.

## Files to touch

- `backend/app/features/issues/service.py` — enforce the existing quorum deadline at the voting entry point.
- `backend/tests/test_quorum_resolution.py` — cover the third vote before, at, and after the deadline and verify persisted votes and Wins.

## Out of scope

- Votes carried over to replacement proofs, automatic status transitions, and database migrations.

## Verify command

```sh
cd backend && .venv/bin/pytest -q tests/test_quorum_resolution.py
```

## Notes

Keep the existing admin expiration flow and the behavior of legacy issues
without a deadline. See [Bug 08 in the review](../review-bugs-2026-12-22.md#08--a-late-vote-can-award-a-win).

## Verification

- The new cases at and after the deadline reproduced the bug before the fix. All seven quorum tests pass with the fix.
- Ruff and mypy pass. Existing formatting differences in the issues service are outside this change.
- The full backend run passed 421 tests. Its only failure was a seed-data test that reads the development database and requires a reason on every vote. That test passed against a freshly seeded SQLite database.
