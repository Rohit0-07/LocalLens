# L-2 — Distinguish expired verification from a dispute

Status: Awaiting owner approval for the new status

## Summary

The expiry endpoint labels a report Disputed when the verification window
closes with fewer than three confirmations. This can happen without any
dispute votes. Give the expired window its own label and preserve existing
handling of actual dispute votes.

## Files to touch

- This ticket, the pilot review and the archived retry ticket.
- Scope the API transition, search filters, Flutter labels and regression
  tests after approval.

## Out of scope

Schema changes, historical reports, voting thresholds, and deployment.

## Verification

Verify an expired window with zero disputes, one with an actual dispute,
and one with enough confirmations. Ensure Flutter distinguishes the two
statuses in the issue badge and search filters.
