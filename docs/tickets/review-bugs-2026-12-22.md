# LocalLens bug review · 22 December 2026

Status: Done (review only). All 14 findings remain open.

This status describes the original review. See [bugs solved](bugs%20solved/) for the completed fix tickets.
See the [Android device feedback backlog](android-device-bug-backlog.md) for the later on-device findings.

## Summary

Review of `main` at `ed95e76`. The first three findings can expose private reports, retain precise location data or put the wrong database at risk. Fix these before using real resident data. Each finding is open and needs a separate implementation ticket.

**Reproduced** means the behavior was observed in a temporary copy using synthetic data, SQLite or configuration values. **Source review** means the Flutter code path was traced and the proposed test still needs to run. Priorities reflect potential impact.

## Files to touch

- `docs/tickets/review-bugs-2026-12-22.md` records this review, priorities and regression checks.
- `.codex/PROJECT.md` gives future contributors project context and a starting workflow.

## Out of scope

Application edits, data changes in the working tree, new dependencies in the project, implementation tickets for individual fixes, cleanup and deployment.

## Verify command

Run from the repository root to check the scope of this documentation task.

```sh
test -s .codex/PROJECT.md && test -s docs/tickets/review-bugs-2026-12-22.md &&
git diff --exit-code HEAD -- && git status --short --untracked-files=all
```

## P0 · Address before handling real data

### 01 · Shielded and deleted reports remain readable

**Reproduced.** A new, non-anonymous Shield Mode report was absent from the feed but present on its author's public profile. Issue detail returned its title with HTTP 200 to a signed-out reader. Detail also returned a separate report after soft deletion. Duplicate suggestions use a query that omits both visibility checks.

**Evidence.** `backend/app/features/issues/service.py:397–442,461,467–501`, `backend/app/features/issues/router.py:155–171`, `backend/app/features/auth/service.py:301–316`. Compare the map filter at `backend/app/features/geo/service.py:55–56` with the promise in `app/lib/core/l10n/app_strings.dart:354–355`.

**Regression check.** Verify visibility for signed-out readers, other residents, the reporter and authorized staff. Check detail, profiles, duplicate suggestions, feed, search and map before resolution, after resolution and after hiding. A hidden report must stay off every public surface.

### 02 · A photo retains exact GPS coordinates with location fuzzing enabled

**Reproduced.** A synthetic upload with fuzzing enabled stored `19.11, 72.87` in the media row. The JPEG returned by the local media service still contained the original `19.113617, 72.869756` in its EXIF metadata. The upload path computes rounded coordinates but passes the originals to the JPEG writer.

**Evidence.** `backend/app/features/media/service.py:73–81,229–259` and `backend/tests/features/media/test_media_exif_gps.py`. Shield Mode and fuzzing are also independent controls in `app/lib/features/compose/presentation/compose_screen.dart:653–666`. The product specification calls for location protection in Shield Mode.

**Regression check.** Inspect the returned full-size image and thumbnail as well as the row. Confirm the original GPS is absent for protected uploads and ordinary captures still follow their stated policy. Include outbox retries. Review previously stored media separately if real data has been collected.

### 03 · An environment variable can redirect explicit SQLite operations

**Reproduced with configuration only.** With a dummy PostgreSQL `DATABASE_URL`, both an explicitly selected in-memory test database and a `LOCALLENS_DATABASE_URL` pointing to SQLite resolved to the dummy PostgreSQL host. No connection was made to that host. The seed command passes its explicit database through these settings and defaults to dropping mapped tables before it inserts rows. A developer intending to reset a disposable database could target a shared one.

**Evidence.** `backend/app/core/config.py:102–117`, `backend/seed.py:674–681,690–703`, `backend/tests/conftest.py:9–17`.

**Regression check.** Use dummy URLs and a mocked database constructor. Require explicit choices to win, keep test fixtures isolated and verify that a destructive seed cannot proceed against an unintended target. Until fixed, check the resolved database before migrations, tests or seeding. Never use a shared database to reproduce this.

## P1 · Protect reports and resolution accuracy

### 04 · The outbox can publish a previous user's reports

**Source review.** The queue, retry counts and uploaded media use device-wide Hive keys. Signing out deletes just the token and user ID. Manual or automatic sync then uses the current session for a draft that carries no owner. Someone sharing the phone could see another person's report or publish it under the wrong name.

**Evidence.** `app/lib/features/compose/data/offline_outbox_queue.dart:40–43,58–63,99–109`, `app/lib/core/storage/local_store.dart:83–86,161–175`, `app/lib/core/network/network_providers.dart:9–16`, `app/lib/features/outbox/presentation/outbox_screen.dart:21–28,52`.

**Regression check.** Queue as A, sign out, sign in as B, reconnect and open Outbox. B must neither see nor send A's drafts. A should recover them on returning. Include a session change during a pending upload.

### 05 · Two unsaved reports can share photos and retry counts

**Source review.** A fresh draft starts with an empty ID. Saving explicitly assigns one, but the offline submission path enqueues a copy without assigning an ID. Retry state and uploaded URLs are indexed by that ID. If A uploads its first photo and issue creation fails, B can reuse A's photo at the same index.

**Evidence.** `app/lib/features/compose/domain/compose_draft.dart:11`, `app/lib/features/compose/presentation/compose_providers.dart:121–135,230–232`, `app/lib/features/compose/data/offline_outbox_queue.dart:68–110,217–221`.

**Regression check.** Enqueue two never-saved reports with distinct images. Fail the first issue submission after upload. Check independent URLs and attempt counts through a restart and retry.

### 06 · Sync can overwrite a newer queue

**Source review.** Only flushes are serialized. A flush reads the whole queue, waits for network calls, then replaces the queue with its original failures. Enqueuing B while A uploads can lose B. Deleting a pending item during background sync can also be undone by the final write.

**Evidence.** `app/lib/features/compose/data/offline_outbox_queue.dart:47–66,134–136,217–237`, `app/lib/core/network/offline_sync_worker.dart:43–46`.

**Regression check.** Hold A's network call open, enqueue B, then finish A. Verify B remains exactly once after restarting. Repeat with a deletion and a failed upload.

### 07 · Temporary HTTP errors discard user work

**Source review.** The compose and retry paths treat every 4xx response as permanent validation failure. A 401 during session expiry or 429 during throttling can clear the editor and saved draft or remove the queued report even though the user could retry.

**Evidence.** `app/lib/features/compose/presentation/compose_providers.dart:206–221,244–248`, `app/lib/features/compose/data/offline_outbox_queue.dart:113–125,197–201`, `app/lib/features/compose/data/media_service.dart:95`, `app/lib/core/network/api_exceptions.dart:51–75`.

**Regression check.** Simulate both errors at upload and issue creation. Preserve text and photos for the original account, then retry after sign-in or backoff. Keep malformed-image failures distinguishable.

### 08 · A late vote can award a Win

**Reproduced.** An issue with two confirmations and an expired deadline accepted a third confirmation, changed to resolved and created one Win. Expiration is checked separately. Voting checks status but skips the deadline. This is separate from the existing question in `FIX_NEED.md` about what to call an expired issue.

**Evidence.** `backend/app/features/issues/service.py:525–526,544–582,604–620`, `backend/tests/test_quorum_resolution.py:201–243`.

**Regression check.** Cast the third vote immediately before and after expiry without running a manual status check. Only a timely vote may resolve the issue or create a Win.

### 09 · Replacement resolution proof inherits votes from disputed proof

**Reproduced.** Two residents confirmed proof A and one disputed it. Submitting proof B reopened voting with two confirmations and one dispute still recorded. A single new confirmation resolved the replacement. The uniqueness constraint also applies across the entire issue.

**Evidence.** `backend/app/features/issues/service.py:517–528,556–561,571–591`, `backend/app/features/issues/models.py:181–193`.

**Regression check.** If resubmission is allowed, scope votes to the current proof, require fresh confirmations and preserve prior evidence for history. Otherwise reject the transition. Verify that proof A alone cannot resolve proof B.

### 10 · My Ward can show the fallback location while GPS is loading

**Source review.** The feed reads the current value of the asynchronous location provider once. A cold read returns the Mumbai fallback before GPS finishes. The feed does not subscribe to the result. Refresh invalidates location and can repeat the same behavior. The current test returns exactly the fallback coordinates.

**Evidence.** `app/lib/features/feed/presentation/feed_providers.dart:15–16,76–84,113–150`, `app/lib/features/geo/presentation/providers/geo_providers.dart:57–64`, `app/test/features/feed/feed_scope_test.dart:109–115,145–154`.

**Regression check.** Delay a location outside Mumbai. Enter My Ward and refresh. Verify both page one and subsequent pages use that location. Separately test denied location and the unscoped All Wards feed.

### 11 · A runtime server switch can send media to the old server

**Source review.** The main API client reads the runtime override. Uploads and relative image URLs use the build default instead. After a switch, a report and its photos can go to different servers. The media request also carries the active session token.

**Evidence.** `app/lib/core/config/app_config_provider.dart:6–21`, `app/lib/features/compose/data/media_service.dart:9–23,168–178`, `app/lib/core/utils/media_url.dart:15–17`.

**Regression check.** With two mocked origins, switch servers and verify issue creation, media upload, retry, deletion and relative image display all use the selected origin. Keep absolute storage URLs intact.

## P2 · Correct pagination and stabilize verification

### 12 · Different feed item types can collide at a page boundary

**Reproduced.** An issue and a notice shared an ID and timestamp. A two-item request returned both. With a page size of one, page one returned the issue and page two was empty. IDs are unique only within each table.

**Evidence.** `backend/app/features/feed/service.py:10–34,164–185`, `backend/app/features/wards/service.py:418–429`, `app/lib/features/feed/domain/feed_item.dart:96–100`. The existing `backend/tests/features/feed/test_feed_cursor.py` covers same-type ties.

**Regression check.** Use the same timestamp and ID for all four types. Every item must be returned exactly once, including at page size one. Keep older cursors readable.

### 13 · Two tests depend on a pre-seeded developer database

**Reproduced.** On empty SQLite, the media and quorum consistency tests read zero rows and failed. They open the database from default settings and create tables without populating them. This makes the result depend on local data.

**Evidence.** `backend/tests/features/media/test_media_seed_and_demo.py:294–345` and `backend/tests/conftest.py:9–26`.

**Regression check.** Run the two tests alone in an empty checkout, then in the full suite. Both should build their own disposable fixtures and leave the developer database untouched.

### 14 · A local notice disappears when other wards are busy

**Reproduced.** With one nearby notice and 240 newer distant notices, a five-kilometre query returned zero results at page size one. Increasing the page size to ten revealed the nearby notice. The query limits its candidates before it checks distance, so an empty first page can end pagination prematurely.

**Evidence.** `backend/app/features/feed/service.py:62` and `backend/app/features/wards/service.py:418–439`. Check the similar ordering for Local Talk at `backend/app/features/wards/service.py:380–405` and Wins at `backend/app/features/issues/service.py:710–731`.

**Regression check.** Add newer distant records ahead of local ones. Scoped pagination must return the same ordered local items across page sizes without skips or duplicates.

## Notes

- Graphify indexed 392 files in a temporary source and test snapshot. The code graph contained 5,850 nodes and 11,049 edges. Generated Dart files and provider references have limited coverage, so the review also checked source and tests.
- Ruff and strict mypy passed. With Python 3.12, uvloop and a seeded disposable SQLite database, all 397 backend tests passed. The two failures described in finding 13 were confirmed independently on an empty database.
- Eight findings were reproduced locally. Six are based on Flutter source review because Flutter and Dart were unavailable. The review covers selected flows and makes no claim about production data.

## Workspace cleanup candidates for owner review

These are observations only. No files were removed. Counts refer to tracked files at the reviewed commit.

| Candidate | Evidence and decision to check |
| --- | --- |
| `app/analyze_out.txt`, `app/analyze_out2.txt`, `app/test_scratch_debug_test.dart` | Two old analyzer transcripts and an icon-identity experiment outside the regular test directory. Check whether the experiment is still useful. |
| `workflow.html` | Byte-identical to `diagrams/backend/f05-camera-media.html`. Check for external bookmarks to the root copy. |
| `.agent/skills/` | Its only files, the `autoplan` and `cso` skill instructions, match the copies in `.agents/skills/` byte for byte. Check which directory each tool scans before consolidating. |
| `*.visual-check.*` under `.diagrams/combined/`, `diagrams/backend/` and `diagrams/combined/` | 18 screenshots and validation outputs, about 2 MiB. Keep any used as visual baselines. The hidden tree also contains the source specifications and the only F-04 diagram here. |
| `app/lib/features/compose/presentation/controllers/compose_controller.dart` and `app/lib/shared/widgets/placeholder_screen.dart` | No imports or exports found in the tracked Flutter app, tools or tests. The live compose controller is in `compose_providers.dart`. Verify with Flutter analysis and tests before retiring either file. |
| `backend/seed/media/` | 52 of 72 files match an upload by filename and bytes. The other 20 have different names. The media service uses this directory as a fallback. Audit its references before consolidating. |
| `backend/uploads/media/` | 268 tracked paths contain 29 distinct file contents. Of the 62 shared filenames with `seed/media/`, 23 have different bytes. Tests also require upload files. Preserve URL targets and unique uploads. Avoid bulk deletion. |

Five small Dart files only re-export other modules and had no in-repository importers. Check compatibility needs before removing these paths under `app/lib/features/`.

- `auth/data/auth_repository.dart`
- `feed/presentation/widgets/media_preview_widget.dart`
- `map/presentation/map_screen.dart`
- `ward/data/ward_repository.dart`
- `ward/domain/ward_detail_model.dart`

Keep `.archive/` as historical reference per `.gitignore`. Keep the source data in `seed/`, the diagram specifications in `.diagrams/json-arch/` and the published HTML in `diagrams/`. Similar names alone do not establish redundancy.
