# LocalLens · Working in this repository

LocalLens helps residents turn a local problem into a publicly verified fix. A resident reports an issue with location and optional media. Neighbors can support it, the responsible representative can respond, and a verified resolution creates a Win. The ward feed also carries notices and Local Talk. Protecting the reporter and preserving their work offline matter throughout that journey.

## Start a task

1. Read [the feature map](../docs/CODEBASE_MAP.md) first. Follow [the repository guide](../AGENTS.md) and check `git status --short --branch` before editing. Paths below are relative to the repository root.
2. For a non-trivial change, use one [ticket](../docs/tickets/_TEMPLATE.md) in `docs/tickets/`. Specify the behavior, exact files including tests, exclusions and a runnable verification command. Get approval for a two-to-four-line plan before editing. Adjust the ticket first if the scope changes.
3. Trace the affected path and its tests. For a bug, reproduce it on disposable data and add a focused regression test in the affected feature. Keep unrelated fixes in their own tickets.
4. Run the ticket checks. Use `make check` for the full gate. Report each changed file, verification results, skipped checks and deviations. Mark the ticket Done when landed.

## Find the active code

Prefer the Graphify wiki when `graphify-out/wiki/index.md` exists. Otherwise use the graph for navigation. For a fresh code-only index or after code changes in a graph-backed checkout, run `graphify update .`. It writes `graphify-out/`. Use a temporary copy for read-only reviews. Include this preference in any code exploration delegated to another agent.

- Start broad with `graphify query "quorum vote win"`. For a relationship use `graphify path` or `graphify chain service.py:vote_quorum create_win_for_issue`.
- Locate definitions, callers and tests with `graphify def`, `graphify callers`, `graphify callees`, `graphify importers`, `graphify outline` and `graphify tests`. Use `graphify explain` for one concept and `graphify section` for indexed headings.
- Check the indicated source and route tests. Imports through Dart exports, Riverpod providers and API calls can be missing from the graph. For example, `graphify def ComposeController` finds two classes. The live screen reads the Riverpod notifier in `app/lib/features/compose/presentation/compose_providers.dart`.

## Trace a change across the app and API

| If the change affects | Start here | Check alongside it |
| --- | --- | --- |
| Navigation or sessions | `app/lib/main.dart` initializes Hive and Riverpod. `app/lib/core/router/app_router.dart` binds screens to `RoutePaths`. | Follow `sessionProvider`, the Dio client and the matching FastAPI dependencies in `backend/app/api/deps.py`. Check guest, signed-in and signed-out behavior. |
| Publishing and media | `ComposeController.submit` resolves coordinates, uploads photos and calls `FeedApi.createIssue`. | Trace `OfflineOutboxQueue` and `OfflineSyncWorker` as well as direct submission. Media has its own client and is mounted separately in `backend/app/main.py`. |
| Feed or location | `MultiTypeFeedController` in `app/lib/features/feed/presentation/feed_providers.dart` defaults to All Wards. My Ward requests a radius around a coordinate. | `backend/app/features/feed/service.py` merges issues, Wins, notices and Local Talk. Check cursor order, visibility and distance across feed, profile, search, detail and map. |
| Assignment and resolution | `backend/app/features/issues/service.py` selects the nearest ward center and matches a representative. | Trace acknowledgement, proof, quorum and Win creation. Current tests resolve on three confirmations. The product vision separately describes reporter confirmation. Clarify that rule in a ticket before changing it. |

Backend routes are grouped under `/api/v1` in `backend/app/api/router.py`. Keep HTTP handling in the feature router, logic in the service and response contracts in schemas. Use Alembic for schema changes. Flutter features split data, domain and presentation. Use `make gen` after generated model changes. Add visible strings in English, Hindi, Marathi, Tamil and Telugu.

## Verify without disturbing local data

- Check the resolved database target first. An inherited `DATABASE_URL` can override explicit SQLite settings. Use disposable databases for tests and seeding. `make seed` drops mapped tables by default.
- `make backend` runs migrations. Development startup can apply and consume a pending team snapshot. `make sync-export` writes the snapshot and `make sync-db` applies it. Keep these operations separate from read-only exploration.
- Example focused checks are `cd backend && uv run pytest tests/features/feed -q` and `cd app && flutter test test/features/feed`. The full gate runs Ruff, strict mypy, pytest, Flutter analysis and Flutter tests. The two demo-data tests currently require a populated disposable database.

## Choose the next ticket

Start with [the prioritized review](../docs/tickets/review-bugs-2026-12-22.md). Resolve privacy and database targeting first, then protect outbox ownership, retries and quorum integrity. Recheck each finding against the current branch before implementation.

Use [the product specification](../LocalLens_App_Info.md) for intent, [the checklist](../LocalLens_Feature_Checklist.md) and [previous tickets](../docs/tickets/) for history, and [the offline plan](../LocalLens_Offline_First_Implementation_Plan.md) for proposed work. The current report outbox does not establish that offline browsing or conflict resolution is complete. Setup details live in the [root](../README.md), [backend](../backend/README.md) and [Flutter](../app/README.md) guides.
