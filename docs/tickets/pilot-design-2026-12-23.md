# LocalLens pilot design and deployment bug review

Status: Done (design and review only). Follow-up tickets track implementation.

## Summary

The pilot targets 500–1,000 registered residents and a monthly hosting bill of ₹0. Proposed load, cost and recovery targets require validation. This review covers revision `ed95e76` and supplements the [earlier bug and cleanup review](review-bugs-2026-12-22.md). Start with the P0 findings in both reviews. Use separate tickets for each fix.

## Files to touch

- `docs/tickets/pilot-design-2026-12-23.md` records the review and launch checks.
- [System design](../design/locallens-pilot/LocalLens-System-Design.docx) covers sizing, alternatives, data handling, recovery and rollout.
- [Interactive architecture](../design/locallens-pilot/LocalLens-Architecture.html) shows the proposed deployment. Open locally and select a component to read its responsibilities.
- [Archify source](../design/locallens-pilot/LocalLens-Architecture.json) supports future revisions.

## Out of scope

Application edits, cleanup, production data, account creation, deployment and load tests. The findings below are based on source inspection. The table counts come from a static comparison, not a live PostgreSQL migration.

## Verify command

From the project root, verify the documents and confirm that existing tracked files remain unchanged.

```sh
d=docs/design/locallens-pilot
test -s "$d/LocalLens-Architecture.html" &&
python3 -m json.tool "$d/LocalLens-Architecture.json" >/dev/null &&
python3 -m zipfile -t "$d/LocalLens-System-Design.docx" &&
git diff --exit-code HEAD -- && git status --short --untracked-files=all
```

## P0 · Block real resident data and invitations

### 01 · Fresh production schema is incomplete

The Docker entrypoint runs Alembic. [Production startup](../../backend/app/main.py#L17-L29) skips the development schema bootstrap. A static comparison of feature model table names with literal Alembic table creation calls found only eight of 20 tables. [One revision](../../backend/alembic/versions/f0a1b2c3d4e5_add_indexes_and_vote_unique_constraints.py#L21-L26) guards indexes on three missing tables. [Report creation](../../backend/app/features/issues/service.py#L314-L337) queries representative profiles even when the ward has no assigned representative.

Missing creation steps by feature

- Issues — `comments`, `flags`, `moderation_audits`, `wins`, `wrong_assignment_reports`
- Wards — `local_talk_posts`, `notices`
- Representatives — `official_responses`, `representative_profiles`
- Gamification — `user_badges`, `user_gamifications`
- Notifications — `notifications`

Check an empty disposable PostgreSQL database with `alembic upgrade head` and production settings. Compare columns, indexes and constraints to all models before any seed or development bootstrap. Repeat against a populated disposable copy to protect existing rows. Exercise report creation, feed, flags, comments and notifications.

### 02 · Sign-in codes have no delivery path

[Auth routes](../../backend/app/features/auth/router.py#L49-L63) return 204 after [the service](../../backend/app/features/auth/service.py#L52-L64) stores a hash. The [email path](../../backend/app/features/auth/service.py#L132-L144) also has no sender. Production suppresses debug output. A user cannot complete these flows from that response alone.

Check email delivery to an approved test inbox within the configured expiry. Test provider errors, daily limits, expiry and single use. Never log codes or enable a shared code. Keep phone sign-in disabled until delivery is available.

### 03 · Media reads bypass report visibility

[File retrieval](../../backend/app/features/media/router.py#L141-L168) uses a filename lookup or a storage redirect without checking report visibility or the requesting user. A private disk alone will not fix this API path.

Check original images and thumbnails as the owner, another resident and a signed-out reader. Verify access after shielding, hiding and deletion. Unauthorized requests must return neither bytes nor a usable redirect. Include the GPS checks in the previous review.

### 04 · Report attachment matching omits ownership

Follow [report attachment ownership](report-attachment-ownership.md).

[The media linker](../../backend/app/features/issues/service.py#L265-L289) matches original or thumbnail URLs without comparing the authenticated uploader to the report author. [Media rows](../../backend/app/features/media/models.py) carry a user ID. Enforce ownership before saving a report, including anonymous reports.

Use two synthetic accounts in an isolated test. Verify that a mismatched owner, deleted upload or existing attachment leaves both the report and media tables unchanged. Check legacy URL fields too.

## P1 · Resolve before expanding the pilot

### 05 · Report creation can partially succeed

[Atomic report creation](bugs%20solved/atomic-report-create.md) landed in PR #30.
Replay after a lost success response remains open.

[Issue creation](../../backend/app/features/issues/service.py#L363-L381) commits before media linking. A later failure can leave a saved report with unlinked uploads, and a retry can duplicate the report.

Inject a failure between the writes in a disposable integration test. Require atomic changes and one stable result per account and draft ID after a lost response.

### 06 · Reachability can be mistaken for database readiness

[Outbox readiness](bugs%20solved/outbox-readiness.md) landed in PR #31.
[Health](../../backend/app/api/health.py) reports process liveness. Automatic
publishing now checks database and media readiness before flushing drafts.

Keep liveness separate. Verify a readiness endpoint returns 503 when storage or database access fails and that drafts remain queued until recovery.
