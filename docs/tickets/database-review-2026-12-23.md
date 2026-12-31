# LocalLens database design review

Reviewed 23 December 2026 · `ed95e76` · Status: Done (review only). All fixes are open.

## Summary

**Keep PostgreSQL and SQLAlchemy. Block deployment until the schema and write paths pass the checks below.** A single relational database fits the proposed 500–1,000 registered residents. The most immediate risk is that the production migration fails before the API starts. Under overlapping writes, the system can also record enough votes to resolve an issue yet show it as unresolved.

Keep the separate vote, comment, media, audit and notification records. The existing unique keys on upvotes and user badges are useful safeguards. Keep photos outside PostgreSQL and store their ownership and storage keys in the database. Defer partitioning, replicas and a separate search service until measurements justify them.

### Proposed relationships

This diagram shows the proposed report lifecycle. A staged photo can exist before a report. A resolution attempt groups one proof with its votes. The database would need a new table for attempts.

```mermaid
erDiagram
    wards ||--o{ issues : contains
    wards ||--o{ representative_profiles : serves
    representative_profiles |o--o{ issues : handles
    users ||--o{ notifications : receives
    users |o--o{ issues : reports
    issues |o--o{ media : attaches
    issues ||--o{ resolution_attempts : tracks
    resolution_attempts ||--o{ quorum_votes : receives
    users ||--o{ quorum_votes : casts
    issues ||--o| wins : earns
```

The optional reporter relationship reflects the current model. Decide how to handle account removal before changing the database constraint. Public anonymity and internal ownership are separate decisions.

## What the tests found

I used disposable databases, synthetic records and a temporary copy of the backend. PostgreSQL ran over a private local socket. No project database or cloud instance was used.

| Check | Result |
|---|---|
| Empty PostgreSQL 16.2, `alembic upgrade head` | Failed at revision `3e078a4dc3b1` on `is_hidden BOOLEAN DEFAULT 0`. The transaction rolled back. Zero application tables remained. |
| Empty SQLite, same command | Reached `f0a1b2c3d4e5` with **8 of 20** model tables. The application connection reported `PRAGMA foreign_keys = 0`. |
| SQLite, `alembic check` | Failed with `NoReferencedTableError` for `representative_profiles`. |
| Both engines, one existing issue at the initial revision `4bc740cb655c` | Upgrade failed earlier, at `d5e4694e6dba`. Existing rows had no value for the new required `ward` column. |
| PostgreSQL, create each affected table separately after `users` | Rejected the notification user foreign key and the numeric Boolean default on representative profiles. |
| PostgreSQL, two sessions reading the same pending issue | Three distinct confirmation rows, stored count **2**, status `pending_quorum`, zero Wins. |

The quorum test used the real service with a temporary model-built schema. To isolate voting, I omitted notifications and changed the representative Boolean default to false in memory. The SQLite service checks below used SQLAlchemy with foreign keys enabled and a synchronous session adapter. They test service behavior, not HTTP latency or hosting capacity.

## P0 · Fix before inviting residents

### 1. Make fresh installs and upgrades converge

Follow [Alembic schema parity](bugs%20solved/alembic-schema-parity.md) for the migration changes and tested upgrade paths.

[Production startup](../../backend/app/main.py#L17-L29) relies on migrations. The [test fixture](../../backend/tests/conftest.py#L9-L21) builds tables from models, so passing those tests cannot establish migration parity. [Alembic](../../backend/alembic/env.py#L11-L26) explicitly imports only auth and issue models.

| Gap | Required change |
|---|---|
| [Boolean defaults](../../backend/alembic/versions/3e078a4dc3b1_add_is_hidden_flag_count_comments_count_.py#L24-L39) | Use dialect-aware true/false defaults for `is_hidden`, `is_admin`, `is_banned`, [`is_verified`](../../backend/alembic/versions/3dded8bbe33a_add_is_verified_and_ward_to_users.py#L24) and [`is_unclaimed`](../../backend/app/features/representatives/models.py#L25). Keep integer counter defaults numeric. |
| [Existing reports](../../backend/alembic/versions/d5e4694e6dba_add_geohash_quorum_and_escalation_fields.py#L62-L78) | Stage new columns as nullable, backfill ward, privacy flags and counters, validate, then enforce required values. Hold ambiguous locations for review. Do not silently publish uncertain privacy settings. |
| Missing tables | Register all models before assigning `target_metadata`. Create the 12 missing tables in dependency order, including representative profiles before linking issues. Compare actual columns, constraints and indexes even where tables already exist. |
| Existing tables | Add `issues.assigned_representative_id` with its FK and index, `resolved_by` and `resolution_type`. Reconcile required `reporter_id` in migrations with the nullable model. Add the missing FK on [`media.issue_id`](../../backend/alembic/versions/a7b8c9d0e1f2_add_issue_link_soft_delete_captured_at_to_media.py). |

Missing from migrated SQLite, grouped by feature

- Issues — `comments`, `flags`, `moderation_audits`, `wins`, `wrong_assignment_reports`
- Wards and representatives — `local_talk_posts`, `notices`, `representative_profiles`, `official_responses`
- Accounts and activity — `notifications`, `user_badges`, `user_gamifications`

**Migration order matters.** A new revision at head cannot repair a failing earlier step. Inventory databases and revision histories first. Repair the failing upgrade path for installations that still traverse it. Provide a forward reconciliation revision for databases that already passed those steps. Preserve existing developer data. Never stamp an unverified schema as current.

**Pass when** fresh and populated databases reach head, a second upgrade makes no changes, all 20 current tables match the models, and `alembic check` passes. Enable foreign keys on every SQLite application and test connection. Check existing rows with `PRAGMA foreign_key_check` before enforcement. Test the PostgreSQL chain separately in CI without `create_all()`.

### 2. Give ownership one consistent meaning

[`notifications.user_id`](../../backend/app/features/notifications/models.py#L16-L21) is text referencing integer [`users.id`](../../backend/app/features/auth/models.py#L13-L19). Move it to an integer FK. Update [service comparisons and inserts](../../backend/app/features/notifications/service.py), seed imports and response conversion together. Preserve the existing string API contract until clients migrate.

[`media.user_id`](../../backend/app/features/media/models.py) is also text and has no user FK. Guest subjects can be strings. Decide whether guests may stage photos before converting owners. Use an integer user FK for registered owners and a separate expiring guest reference if required. Quarantine unmatched owners during backfill.

Use `media.issue_id` and a display position for ordered attachments. Have the client submit media IDs. Derive legacy URL fields in responses during migration. [Current linking](../../backend/app/features/issues/service.py#L265-L310) matches URLs after a separate report commit. In the checked-in [issue](../../seed/data/issues.json) and [media](../../seed/data/media.json) fixtures, 4 of 27 distinct report photo URLs match a different uploader from the reporter. Verify those examples manually before backfilling ownership.

**Pass when** cross-account attachments, deleted files and invalid owners fail without partial writes. Commit the report, owned media links and a unique account-scoped retry key together. A lost response followed by a retry must return the original report. Preserve the [existing privacy launch checks](pilot-design-2026-12-23.md).

### 3. Make resolution a single transaction

[`vote_quorum`](../../backend/app/features/issues/service.py#L531-L601) increments the database count and then assigns a count based on the previously loaded object. To reproduce, start with one confirmation, load the issue in two sessions, then record a different resident’s confirmation in each. The second session can overwrite the first session’s increment.

1. Lock and refresh the issue before validating its status, active proof and expiry. Apply the same locking order to proof replacement and expiry processing.
2. Give each proof a resolution attempt ID. Enforce one vote per `(attempt_id, user_id)` and constrain vote values to `confirm` or `dispute`. Preserve old votes as history.
3. Count votes for the active attempt inside that transaction. Apply the existing three-confirmation rule and write the Win atomically. Add uniqueness on `wins.issue_id` if retaining the current [one-Win-per-issue behavior](../../backend/app/features/issues/service.py#L626-L635).

**Pass when** overlapping confirmations produce three votes, a count of three, a resolved issue and exactly one Win. Repeat with duplicate votes, a simultaneous dispute, expired proof and replacement proof. Use the [prior quorum findings](review-bugs-2026-12-22.md) as regression cases.

## P1 · Fix before expanding beyond the first cohort

### 4. Route reports and compute statistics by ward ID

The [ward metrics fix](ward-metrics-counts.md) addresses substring matching and per-ward count queries. Stable identifiers for report assignment are tracked separately.

The [ward list](../../backend/app/features/wards/service.py#L227-L253) calls [four counts per ward](../../backend/app/features/wards/service.py#L66-L116). With 20 synthetic wards I measured **82 SELECTs**. With numeric codes, one report in Ward 45 counted in wards 4, 5 and 45. Moving it to Ward 9 with no matching representative [retained its Ward 45 representative](../../backend/app/features/issues/service.py#L1270-L1322).

Add `ward_id → wards.id` to issues, representative profiles, notices, Local Talk and user home wards. Keep slugs for links and names for display. Backfill exact unambiguous matches, review conflicts and remove substring matching. Recompute or clear assignments on moves. Use a grouped query for all wards on the page.

**Pass when** the 20-ward page uses at most three SELECTs, counts each report once, includes empty wards and stays correct after a rename or reassignment.

### 5. Separate moderation, deletion and cached totals

- **Reproduced.** After dismissing one flag, the issue appeared in both [pending and dismissed](../../backend/app/features/issues/service.py#L1119-L1141). Track the review state of each flag or review batch. Keep the historical audit. A new flag can reopen review without reactivating old flags.
- **Source review.** [Owner deletion](../../backend/app/features/issues/service.py#L445-L464) and [moderator hiding](../../backend/app/features/issues/service.py#L1192-L1235) both set `is_hidden`. Record deletion separately from moderation, and apply one visibility rule to details, profiles, map, search, attachments and linked Wins. Test that reversing a moderation decision cannot restore a deleted report.
- **Source review.** [Upvote removal, comments and flags](../../backend/app/features/issues/service.py#L874-L1107) update cached counts from loaded objects. Use transactional increments and decrements based on affected rows, or derive totals. Check stored totals against child rows after concurrent operations. Reject negative counts.

### 6. Return complete nearby pages

**Reproduced.** With six newer distant Wins and one older nearby Win, a one-item request returned nothing. A two-item request returned the nearby Win. [The query](../../backend/app/features/issues/service.py#L699-L733) limits the newest rows before checking distance.

Apply bounding and visibility filters in SQL. If retaining exact distance checks in Python, advance through ordered batches until the requested page is full or all candidates are exhausted. Include item type in the [mixed-feed cursor](../../backend/app/features/feed/service.py#L149-L183). Test equal timestamps and IDs across sources. Return just the fields needed for [map pins](../../backend/app/features/geo/service.py#L54-L75) and bound large viewports.

## P2 · Tune using pilot measurements

| Area | Next step and evidence to collect |
|---|---|
| Feed and comments | Capture PostgreSQL `EXPLAIN (ANALYZE, BUFFERS)` on representative test data. Compare current indexes with `issues(ward_id, created_at, id)` for ward pages and `comments(issue_id, created_at, id)` for threads. Keep additions only if the actual queries benefit. |
| Search | [Search](../../backend/app/features/search/service.py#L121-L134) uses substring matching. [Seed creation](../../backend/seed.py#L277-L319) omits `search_blob`. Make imports and edits generate the same text, backfill missing values and test multilingual terms. Evaluate a trigram index only after measuring the full query. |
| Data quality | Align [proof and reason length validation](../../backend/app/features/issues/schemas.py#L224-L234) with 255-character storage or widen it deliberately. Add coordinate bounds and standardize timestamp handling around UTC. Test boundaries and existing timestamp conversions. |
| Retention | Define cleanup windows for expired sign-in codes, rate-limit events and unattached uploads. Track table and index sizes, orphan counts and backup growth weekly. Verify a restore preserves both media links and access rules. |

## Suggested implementation order

Start with a ticket for the PostgreSQL migration failure and a clean-install regression test. Follow with schema parity and identity types, then attachment ownership and quorum transactions. Before applying migrations to shared data, rehearse on a restored copy, compare row counts and orphan reports, and prove rollback using a matched database and media backup. Run the pilot load test only after correctness checks pass.

## Files to touch

- `docs/tickets/database-review-2026-12-23.md` records this review. Each fix needs its own implementation ticket.

## Out of scope

Repository code changes, live database access, deployment, load testing and modifying existing data. The earlier [deployment design](../design/locallens-pilot/LocalLens-System-Design.docx) contains capacity targets. This review does not certify throughput.

## Verify command

Run from the repository root to verify review scope.

```sh
test -s docs/tickets/database-review-2026-12-23.md &&
git diff --exit-code HEAD -- &&
git status --short --untracked-files=all
```
