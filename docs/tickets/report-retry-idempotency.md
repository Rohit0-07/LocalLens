# Pilot 05 follow-up — Make report creation safe to retry

Status: Awaiting owner approval for schema change

## Summary

The report and its attachments now commit together. If the phone misses the
success response, retrying a text report can create a second report. A retry
with photos can fail because the original submission already linked them.
Identify retries with a durable key scoped to the report author.

## Files to touch

- This ticket, the pilot review and the archived media visibility ticket.
- Finalize API, migration, app and test files before changing code.

## Out of scope

PostgreSQL migration rollout, production data changes and deployment.

## Verify command

For ticket preparation, run `git diff --cached --check`. Define the migration,
backend and Flutter test commands before implementation.

## Acceptance checks

Simulate a lost success response and retry with the original draft key.
Verify one saved report and one set of attachment links. Cover queued and
direct submissions, concurrent retries, keys scoped to different accounts,
and a replay after the original report is hidden or deleted.
