# fix-quorum-proof-votes: Isolate votes from replaced resolution proof

Status: Done (merged in PR #5)

## Summary

Replacing a disputed proof reopens quorum while retaining the old vote counts.
A single confirmation can then create a Win for a replacement proof that has
never received three votes. The current uniqueness rule also blocks voters
from voting again because it keys votes by issue and user.

## Owner decision

Approved option 2. Block proof resubmission once a vote exists or a recorded
tally indicates voting has started. Preserve the current proof and votes.
Allow replacement before voting starts. Defer per-proof attempts to the
database work.

## Files to touch

- `backend/app/features/issues/service.py` — guard proof updates against existing votes or tallies.
- `backend/tests/test_quorum_resolution.py` — verify replacement before voting and rejection after a dispute.

## Out of scope

- Unrelated quorum concurrency changes and the PostgreSQL deployment migration.

## Verify command

```sh
cd backend && .venv/bin/pytest -q tests/test_quorum_resolution.py
```

Replace an unvoted proof, then add two confirmations and a dispute. A later
replacement must fail without changing the proof, deadline, status, counters,
votes, or Wins. Repeat with stale counters and persisted vote rows.

Both regression cases failed before the fix and now pass. The affected backend
integration suites passed 146 tests. Ruff and mypy passed.

See [Bug 09 in the review](../review-bugs-2026-12-22.md#09--replacement-resolution-proof-inherits-votes-from-disputed-proof)
and the [database review](../database-review-2026-12-23.md#3-make-resolution-a-single-transaction).
