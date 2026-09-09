# LocalLens — Archify Prompt Catalog

> Single source of truth for all diagram prompts. Each prompt is a **true representation** of the system (inspected from repo), keeps **one main path**, pushes extra details into **cards** (not extra nodes), and declares bugs/deviations explicitly.

## Folder convention

```
.diagrams/json-arch/          # JSON spec sources (archify input)
  backend/<feature>.json
  frontend/<feature>.json
  combined/<feature>.json
diagrams/                     # Self-contained HTML deliverables
  backend/<feature>.html
  frontend/<feature>.html
  combined/<feature>.html
  bugs/<feature>-bugs.md      # bug / deviation reports
```

- `<feature>` = `f<NN>-<kebab-name>` (zero-padded, sortable, e.g. `f02-auth-anonymous`)
- `backend` = FastAPI / SQLAlchemy / Alembic truth
- `frontend` = Flutter / Riverpod / go_router truth
- `combined` = end-to-end sequence/workflow linking both sides
- `bugs` = separate folder, one file per flagged deviation (missing component / buggy behavior)

## Quality rules for every diagram

- `meta.quality_profile = "showcase"`, `schema_version = 2` for workflow, `diagram_type` chosen from prompt.
- ≤12 primary nodes, one obvious main path, side branches leave nearest main-path node.
- No `via` / `channelX` until validator demands it.
- Extra details go in `cards` (dot emerald/rose/cyan), not new nodes.
- Bugs → separate `diagrams/bugs/*.md` + noted in card with `rose` dot.
- Inspect repo evidence before authoring (see Evidence files).

---

### F-01 — Core Shell & Infra

**IDs:** `f01-core-shell-infra`
**Types:** backend=`architecture`, frontend=`workflow`, combined=`sequence`

1. **Backend — `f01-core-shell-infra` (architecture)**
   Prompt: `Create an architecture diagram for LocalLens Core Shell & Infra (backend). Show FastAPI factory in backend/app/main.py → router aggregation backend/app/api/router.py (/api/v1) → feature routers (auth/issues/feed/search/geo/wards/gamification/media/notifications/representatives). Include core plumbing: app/core/config.py, app/core/database.py (async SQLAlchemy + Alembic), app/core/exceptions.py (AppError → JSON envelope), app/core/security.py (JWT + HMAC anon), app/core/ratelimit.py, app/api/deps.py (SessionDep/SettingsDep), app/api/health.py (/health). Mark Alembic migrations and seed.py → seed/data/*.json. Keep one main path: request → router → deps → service → models → DB. Put rate limiting, logging, CORS, DB snapshot sync (app/core/data_sync.py + make sync-*) in cards. Evidence: backend/app/main.py, backend/app/api/router.py:1-47, backend/app/core/*.py. Type: architecture.`
   Evidence: `backend/app/main.py`, `backend/app/api/router.py`, `backend/app/core/*`

2. **Frontend — `f01-core-shell-infra` (workflow)**
   Prompt: `Create a workflow for Flutter App Shell (frontend). Lanes: User, Router, Shell, Providers, Storage. Main path: main.dart → app.dart → AppInfrastructure (ToastOverlay, Network Listener, OfflineBanner, ErrorBoundary) → go_router StatefulShellRoute.indexedStack (4 tabs Feed/Map/Reels/Profile + center FAB Create) → bottom dock _SocialDock → ShellBranch navigation. Side: GuestSessionBar banner, deep link locallens:// redirect, onboarding gate (has_completed_onboarding). Cards: ThemeMode (light/dark/system), connectivity_plus → networkStatusProvider, Hive boxes, skeleton ShimmerLoading. Show deviation: design said 5 tabs but ships 4+FAB (document as bug). Type: workflow.`
   Evidence: `app/lib/main.dart`, `app/lib/app.dart`, `app/lib/core/router/app_router.dart:46-386`, `app/lib/core/theme/*`, `app/lib/shared/widgets/shimmer_loading.dart`

3. **Combined — `f01-core-shell-infra` (sequence)**
   Prompt: `Create a sequence diagram for Core Shell bootstrap end-to-end. Participants: App (Flutter), GoRouter, AppInfrastructure, FastAPI, DB. Flow: cold start → Hive init → session check → redirect to onboarding/signIn/feed → ShellRoute → health check GET /api/v1/health → feed fetch → network listener subscribes. Include failure: offline → banner + outbox. Keep single happy path; errors in rose card. Type: sequence.`

---

### F-02 — Auth & Anonymous ID

**IDs:** `f02-auth-anonymous`

4. **Backend — `f02-auth-anonymous` (workflow)**
   Prompt: `Workflow for Auth backend (F-02). Lanes: Client, Router auth/router.py, Service auth/service.py, DB (User, OtpRequest), Security (JWT/HMAC). Main path: POST /auth/otp/request (rate limit 3/10m, payload.phone E164) → request_otp (create OtpRequest) → POST /auth/otp/verify + POST /auth/verify-otp (alias) + POST /auth/email/request-otp → verify_otp (10/10m limit, master code 000000, HMAC derive_anonymous_identity) → create_access_token (jwt.encode) → TokenResponse (access_token, anon_id). Also POST /auth/email/verify-otp, POST /auth/guest (uuid + is_guest true), GET /auth/me (CurrentUser → UserOut with stats), PATCH /auth/me (profile update), GET /users/{id} (public). Side: 429 rate_limited, 403 guest_restricted. Cards: OTP expiry, JWT TTL, anon HMAC zero-retention, BannedAnonIdentity. Type: workflow.`
   Evidence: `backend/app/features/auth/router.py:49-254`, `backend/app/features/auth/service.py`, `backend/app/features/auth/models.py`, `backend/app/core/security.py`

5. **Frontend — `f02-auth-anonymous` (workflow)**
   Prompt: `Workflow for Auth frontend. Lanes: User, SignInScreen, AuthController, AuthRepository, LocalStore (Hive), Dio. Main path: Auth Landing (Phone/Email/Guest SegmentedButton) → requestOtp (AuthRepository.requestOtp → POST /auth/otp/request, loading, 60s resend timer) → OtpField 6-digit (auto-advance + backspace) → verifyOtp → persist TokenResponse → dio _AuthInterceptor attaches Bearer → GuestGuard dialog (403 write guard on POST /issues /upvote /quorum-vote) → sessionProvider refresh → go_router redirect to feed. Cards: E164 regex ^\+[1-9][0-9]{6,14}$, email regex, Hive session box (no keychain yet = bug card), deep link handling. Side: rate limit toast, invalid OTP error. Type: workflow.`
   Evidence: `app/lib/features/auth/presentation/screens/sign_in_screen.dart`, `app/lib/features/auth/presentation/screens/otp_screen.dart`, `app/lib/features/auth/data/*`, `app/lib/features/auth/domain/session.dart`, `app/lib/features/auth/presentation/widgets/guest_guard.dart`, `app/lib/features/auth/presentation/auth_providers.dart`, `app/lib/core/network/api_client.dart`, `app/lib/core/storage/local_store.dart`

6. **Combined — `f02-auth-anonymous` (sequence)**
   Prompt: `Sequence for Phone OTP login cross-stack. Participants: User, Flutter UI, Riverpod, Dio, FastAPI AuthRouter, DB, JWT. Steps: type +91 → request otp → 204 → OTP UI → enter 000000 → POST /auth/otp/verify → derive anon_id HMAC → JWT → store → attach header → GET /auth/me → feed. Show guest path: POST /auth/guest → guest_anon token → 403 on write. Show rate limit error path branched as exception. Type: sequence.`

---

### F-03 — Spatial & Geo

**IDs:** `f03-spatial-geo`

7. **Backend — `f03-spatial-geo` (workflow)**
   Prompt: `Workflow for Spatial/Geo backend (F-03). Lanes: Client, GeoRouter, Issues Geo Helpers, Wards DB. Main path: GET /geo/reverse-geocode?lat&lng (+ optional radius_km) → haversine centroid distance to Ward rows (Ward.center_latitude/longitude) → return ward slug/name → fallback Ward 45. Also GET /geo/map-pins?min_lat&max_lat&min_lng&max_lng&category&status (bbox + in-memory haversine + shielded filter, rate limited). Detail: promote geo helpers to issues/geo.py (bbox_statement, haversine_km). Side: no auth required, read-only. Cards: Haversine formula, geohash encode, ward boundary not polygon but centroid = deviation/bug card. Type: workflow.`
   Evidence: `backend/app/features/geo/router.py`, `backend/app/features/geo/service.py`, `backend/app/features/issues/geo.py`, `backend/app/features/issues/geohash.py`, `backend/app/features/wards/models.py`

8. **Frontend — `f03-spatial-geo` (workflow)**
   Prompt: `Workflow for Geo frontend. Lanes: User, Device, GeoProvider, WardLocationChip, Api. Main path: geolocator LocationService (injectable via Riverpod, permission request → denied → settings link) → device_location_service.dart → geo_api.dart reverseGeocode → wardLocationProvider → WardLocationChip on Compose + Feed app bars → lat/lng passed to compose draft. Cards: permission denied UI, GPS last-fix buffer, fallback 19.1136/72.8697, injectable for tests, iOS Info.plist + Android ACCESS_FINE_LOCATION. Type: workflow.`
   Evidence: `app/lib/features/geo/*`, `app/lib/features/compose/presentation/compose_screen.dart` (ward chip)

9. **Combined — `f03-spatial-geo` (sequence)**
   Prompt: `Sequence for reverse-geocode end-to-end. Participants: App UI, Device GPS, Flutter GeoProvider, FastAPI GeoRouter, DB Wards, Issues Geo. Flow: request location → geolocator → lat/lng → GET /api/v1/geo/reverse-geocode → bbox → haversine loop → Ward 45 Urban Central → UI chip. Show map-pins bbox flow as side note in card. Type: sequence.`

---

### F-04 — Issue Model & Compose

**IDs:** `f04-issue-compose`

10. **Backend — `f04-issue-compose` (lifecycle)**
   Prompt: `Lifecycle for Issue model (F-04). States: draft (client) → unacknowledged (POST /issues created, status = unacknowledged, geohash, ward auto-resolved to nearest Ward by haversine, rep auto-assigned by ward+category→department match, search_blob built, fuzz rounding lat/lng to 2 decimals) → shielded filtering → under_review → escalating/forwarded (via escalation sweep) → pending_quorum → resolved/disputed/hidden. Transitions labeled with endpoints: POST /issues, DELETE /issues/{id} (soft delete is_hidden, 403 if not owner), GET /issues?lat&lng&radius_km&status&limit&offset&created_before, GET /issues/near-duplicate?lat&lng&category&radius_km=0.030 (30m) → NearDuplicateOut distance_meters. Include timeline upvote/quorum flag sub-states. Cards: geohash, fuzz/shield semantics, rep assignment deviation (uses ilike match). Type: lifecycle (phase columns 0..4 + terminal N).`

 Evidence: `backend/app/features/issues/models.py`, `backend/app/features/issues/service.py:292-505`, `backend/app/features/issues/router.py`, `backend/app/features/wards/models.py`

11. **Frontend — `f04-issue-compose` (workflow)**
   Prompt: `Workflow for Compose frontend (F-04). Lanes: User, ComposeScreen, ComposeController, DraftStore, OfflineOutboxQueue, FeedApi. Main path: tap compose FAB → choose Report Issue / Start Talk (LocalTalkComposeSheet) → single scroll form (title max100 counter, desc max1000, category chips road/water/power/lighting/waste/sewage/other, 3 switches Anonymous/Fuzz/Shield) → GPS lock (default 19.1136/72.8697, mini-map fallback not built = bug card) → Check Near Duplicates button → GET /issues/near-duplicate → bottom sheet distance_m candidates → media attach (CameraViewfinder pass-through) → Submit → if offline enqueue to Hive outbox → toast Saved to Outbox → else POST /issues → SnackBar + feed invalidate + navigation. Side: Hive DraftStore auto-save on every keystroke → resume/discard, drafts list UI pending bug, merge-link flow pending bug. Type: workflow.`
   Evidence: `app/lib/features/compose/presentation/compose_screen.dart`, `app/lib/features/compose/presentation/controllers/compose_controller.dart`, `app/lib/features/compose/domain/compose_draft.dart`, `app/lib/features/compose/domain/draft_store.dart`, `app/lib/features/compose/data/*`, `app/lib/features/compose/domain/near_duplicate_candidate.dart`

12. **Combined — `f04-issue-compose` (sequence)**
   Prompt: `Sequence for Create Issue end-to-end. Participants: User, Compose UI, DraftStore, Dio, FastAPI IssuesRouter, IssuesService, Wards DB, Rep DB, Media linker, DB. Steps: form input → draft save → near-duplicate check → submit → service: fuzz rounding → geohash → ward resolution Haversine → rep lookup → Issue insert → _link_media_to_issue → response IssueOut (with anon_id if is_anonymous, reporter_label). Show offline branch: enqueue → flush on reconnect. Type: sequence.`

---

### F-05 — Camera & Media Integrity

**IDs:** `f05-camera-media`

13. **Backend — `f05-camera-media` (workflow)**
   Prompt: `Workflow for Media backend (F-05). Lanes: Client, MediaRouter, MediaService, Media DB, Storage. Main path: POST /api/v1/media/upload (multipart, mounted at /api/v1/media in main.py not /issues) → derive_media_hash SHA-256 → EXIF timestamp + GPS validation → fuzz precision rounding → watermark badge decision LocalLens Verified vs User Uploaded - Unverified → persist Media rows (url, thumbnail_url, issue_id null until link) → link to issue via _link_media_to_issue (url/thumbnail match → set issue_id, enforced delete-after-publish semantics). Cards: hash algorithm, compression not backend, EXIF stripping deviation, proof media for Win before/after. Type: workflow.`
   Evidence: `backend/app/features/media/router.py`, `backend/app/features/media/service.py`, `backend/app/features/media/models.py`, `backend/app/features/issues/service.py:265-291`

14. **Frontend — `f05-camera-media` (workflow)**
   Prompt: `Workflow for Camera/Media frontend. Lanes: User, CameraViewfinder, MediaService, GalleryPicker, UploadQueue. Main path: Permission manager (CAMERA, READ_MEDIA_IMAGES, ACCESS_FINE_LOCATION + Info.plist) → CameraController + CameraPreview (real camera package) → controls: Shutter Key(shutterButton), Flip Key(cameraFlipButton), Flash Key(flashToggleButton) toggles controller flashMode, GPS lock Key(gpsLockStatus) via geolocator last-fix buffer → capture hair-trigger (offline-first shutter) → Cropper/rotator → compression 1920×1080 ~80% → Gallery picker up to 4 images Key(galleryPickerButton) → MediaWatermarkBadge overlay (Verified vs Unverified) → multipart Dio upload → thumbnail. Cards: denied permission → settings link, GPS lock before shutter invariant, MediaLibraryScreen link table. Side: multi-select max 4 guard. Type: workflow.`
   Evidence: `app/lib/features/compose/presentation/widgets/camera_viewfinder.dart`, `app/lib/features/compose/presentation/widgets/media_watermark_badge.dart`, `app/lib/features/compose/data/media_service.dart`, `app/lib/features/compose/presentation/media_library_screen.dart`

15. **Combined — `f05-camera-media` (sequence)**
   Prompt: `Sequence for media capture + upload + issue link. Participants: User, Camera UI, Device Camera+GPS, Flutter MediaService, FastAPI MediaRouter, DB. Steps: open viewfinder → GPS lock → shutter → compress → POST /api/v1/media/upload (exif + hash + gps) → 201 media → attach urls to draft → submit issue → _link_media_to_issue updates Media.issue_id → verified badge. Show gallery import branch as alternative start. Type: sequence.`

---

### F-06 — Feed & Discovery

**IDs:** `f06-feed-discovery`

16. **Backend — `f06-feed-discovery` (workflow)**
   Prompt: `Workflow for Feed backend (F-06 multi-type). Lanes: Client, FeedRouter, FeedService, IssuesService, Wins, Wards Talk. Main path: GET /api/v1/feed?type=all|issue|win|notice|local_talk&cursor&limit (cursor = created_before+id, pagination) → type filtering → fetch bounded superset (*6 overfetch) → python haversine + shielded check (shielded only if resolved) → escalation re-evaluated on read → slice page → serialize IssueOut/WinOut/Notice/LocalTalk. Also GET /wins near filtering. Side: Win auto-generation on quorum resolved (before_image from Media first row + after from resolution_proof + contributor_credits JSON). Local Talk channels POST/GET /wards/{slug}/talk. Cards: bbox+haversine vs geohash duality, end-of-feed flag. Type: workflow.`
   Evidence: `backend/app/features/feed/router.py`, `backend/app/features/feed/service.py`, `backend/app/features/issues/service.py:626-732`

17. **Frontend — `f06-feed-discovery` (workflow)**
   Prompt: `Workflow for Feed frontend. Lanes: User, FeedScreen, FeedProviders, FeedApi, Card Widgets. Main path: FeedScreen → multiTypeFeedProvider (cursor pagination, pull-to-refresh, skeleton FeedSkeletonList, empty EndOfFeedState Key(endOfFeedState) + EmptyState "All clear", error retry) → FeedApi GET /feed with bbox from location + type filter chips Key(feedFilterChip_all/issue/win/notice/local_talk) → render IssueCard (ward chip, relativeTime, statusBadge color-coded, anon mask icon, reporterLabel, title max2 ellipsis, caption 2 lines no Read More, category chips, media carousel + watermark badge, footer upvote/comment/share/overflow Flag) / WinCard Key(winCard_<id>) with before/after slider + credits + celebration / NoticeCard / LocalTalkCard / LocalTalkComposeSheet modal → share deep link locallens://. Side: infinite scroll, deep link share sheet, filter chip state. Cards: optimistic upvote, share URL format, follow/mute pending bug. Type: workflow.`
   Evidence: `app/lib/features/feed/presentation/feed_screen.dart`, `app/lib/features/feed/presentation/feed_providers.dart`, `app/lib/features/feed/data/feed_api.dart`, `app/lib/features/feed/presentation/widgets/issue_card.dart`, `win_card.dart`, `notice_card.dart`, `local_talk_card.dart`

18. **Combined — `f06-feed-discovery` (sequence)**
   Prompt: `Sequence for feed load → render → upvote → win generation. Participants: UI, Provider, Dio, FastAPI FeedRouter/IssuesService, DB, Media. Steps: pull refresh → GET /feed (lat/lng/radius/type/cursor) → issues+ wins + talks merged → cards → user taps upvote → optimistic UI → POST issues/{id}/upvote (5km+5/10m checks) → rollback on 429/400 → eventual win appears via 3rd quorum confirm. Type: sequence.`

---

### F-07 — Escalation & Quorum

**IDs:** `f07-escalation-quorum`

19. **Backend — `f07-escalation-quorum` (lifecycle)**
   Prompt: `Lifecycle for Escalation & Quorum (F-07). Phases: Unacknowledged (0h) → Escalating (≥24h no ack) → Forwarded (≥7d ack-or-created) → Pending Quorum (submit_resolution) → Resolved (≥3 confirms) / Disputed (≥1 dispute or 7d expiry). Lanes via lifecycle phases: 0 Open, 1 Review, 2 Authority, 3 Quorum, 4 Win. Transitions: evaluate_escalation(now) sets status to escalating (sets escalated_at) else forwarded; evaluate_all_escalations bulk UPDATE (2 statements, forward then escalate). POST /issues/{id}/acknowledge → under_review; POST /issues/{id}/resolve (proof_url+notes → pending_quorum quorum_expires_at = now+7d); POST /issues/{id}/quorum-vote (vote confirm/dispute, 5km proximity, dup guard, confirm count+1 → if ≥3 → resolved + create_win_for_issue + resolved_at); POST /issues/{id}/check-quorum-status (expiry → disputed). Also POST /issues/{id}/upvote (5km + 5 per 10m rate limit via UpvoteRateLimit + duplicate guard, atomic increment; DELETE un-upvote). Side: WrongAssignmentReport. Cards: live countdown not built (bug), neighbor nudge missing, dispute photo missing, 48h cooldown missing. Type: lifecycle.`
   Evidence: `backend/app/features/issues/service.py:744-893`, `backend/app/features/issues/models.py` (QuorumVote, Upvote, Win)

20. **Frontend — `f07-escalation-quorum` (workflow)**
   Prompt: `Workflow for Issue Detail + Quorum UI. Lanes: User, IssueDetailScreen, Controller, IssueDetailApi. Main path: tap IssueCard → GoRoute /issue/:id → IssueDetailScreen skeleton/error/retry → fetch GET /issues/{id} → header (author anon mask, ward, relative time, statusBadge, assignedAuthorityCard) → AuditTimelineCard vertical 4 nodes: Reported→Escalating(24-72h)→Forwarded(>7d)→Quorum (counts) → escalation-ladder timeline (_EscalationLadderWidget) → quorum card x/3 LinearProgressIndicator + Reporter Confirm Fix / Dispute buttons (single tap dispute, no form) → Authority Submit Resolution dialog (proof URL+notes) → POST /resolve → pending_quorum 7d expiry banner → confirm 3rd vote → Win auto. Side: comments counter, OfficialResponseCard, flag overflow. Cards: countdown timers not live (bug), before/after win trace not authoritative, dispute reason chips not built. Type: workflow.`
   Evidence: `app/lib/features/issue_detail/presentation/issue_detail_screen.dart`, `app/lib/features/issue_detail/presentation/widgets/audit_timeline_card.dart`, `app/lib/features/issue_detail/presentation/widgets/assigned_authority_card.dart`, `app/lib/features/issue_detail/presentation/widgets/resolution_proof_modal.dart`, `app/lib/features/issue_detail/presentation/widgets/official_response_card.dart`

21. **Combined — `f07-escalation-quorum` (sequence)**
   Prompt: `Sequence for escalation→quorum→win. Participants: Reporter, Neighbor, Authority, UI, FastAPI IssuesRouter, DB, Win. Steps: issue created → 24h cron evaluate → escalating → 7d → forwarded → authority POST /resolve → pending_quorum (7d timer) → neighbor1 POST /quorum-vote confirm (5km check) → neighbor2 confirm → neighbor3 confirm → threshold 3 → status resolved → create_win_for_issue (before from Media, after from proof, credits Anon+ X verifiers) → GET /wins surfaces win card. Dispute branch: 1 dispute → disputed. Expiry branch: check-quorum-status after 7d → disputed. Type: sequence.`

---

### F-08 — Map & Search

**IDs:** `f08-map-search`

22. **Backend — `f08-map-search` (workflow)**
   Prompt: `Workflow for Search & Map-Pins backend (F-08). Lanes: Client, SearchRouter, SearchService, Issues Geo, RateLimiter. Main path: GET /api/v1/search?q&latitude&longitude&radius_km&status&category&categories[]&created_after&created_before&limit&offset&ward (illike match across title/description/category/ward with %/_/\ escaping SQLi-safe, optional bbox+haversine, shielded non-resolved excluded, Ordering escalation + created_at desc, OptionalUser guest allowed) → categories list ≤20 each ≤32 chars else 422 invalid_category, parse_iso_datetime → naive UTC, after>before 422 invalid_date_range → rate limit 60/min per user/anon SlidingWindowRateLimiter. GET /api/v1/geo/map-pins?min_lat&max_lat&min_lng&max_lng&category&status (bbox spatial, category/status filter, shielded exclude, rate limited). Shared geo.py bbox_statement + haversine. Side: limit 1..100, offset ≥0. Cards: SQLi escaping proof, overfetch factor 6, optional proximity. Type: workflow.`
   Evidence: `backend/app/features/search/router.py`, `backend/app/features/search/service.py`, `backend/app/features/geo/router.py`, `backend/app/features/issues/geo.py`, `backend/app/core/ratelimit.py`

23. **Frontend — `f08-map-search` (workflow)**
   Prompt: `Workflow for Search+Map frontend. Lanes: User, SearchScreen, MapScreen, Providers, Api. Main path: Feed app-bar search icon → GoRoute /search → SearchScreen Key(searchField) 400ms debounce → Skeleton/error/empty/results → reuses shared IssueCard → Hive recents recent_searches max5 dedupe Key(clearRecentSearches) → AdvancedFilterSheet (SearchFilters + SearchFiltersNotifier: 7 status chips single-select, 7 category chips multi, SegmentedButton any/within + 1-50km slider + 4 date presets Reset/Show, Badge for active). MapScreen interactive canvas FlutterMap + OSM TileLayer + MarkerLayer pins Key(mapPin_<id>), category filter chips Key(mapFilterChip_all), MapPinPreviewSheet Key(mapPinPreviewSheet_<id>), Search this area floating button Key(searchThisAreaButton) drives MapController bounds → GET /geo/map-pins. Side: GPS centering, real MapController bounds. Cards: locale recent search persistence, filter model wiring to runQuery with default area 19.1136/72.8697. Type: workflow.`
   Evidence: `app/lib/features/search/presentation/search_screen.dart`, `app/lib/features/search/presentation/*advanced_filter_sheet.dart`, `app/lib/features/search/presentation/search_providers.dart`, `app/lib/features/map/presentation/screens/map_screen.dart`, `app/lib/features/map/presentation/*`

24. **Combined — `f08-map-search` (sequence)**
   Prompt: `Sequence for search+map area flow. Participants: User, Search UI, Map UI, Dio, FastAPI SearchRouter/GeoRouter, DB. Steps: type q (debounce) → GET /search?q&lat&lng&radius&status&categories&created_after → shielded exclusion → results → tap pin on map → MapScreen bounds → GET /geo/map-pins?bbox → markers → preview sheet → Search this area → re-query search with new lat/lng/radius → results refreshed. Show rate limit 429 branch as exception lane. Type: sequence.`

---

### F-09 — Wards & Local Talk (incl. Comments)

**IDs:** `f09-ward-local-talk`

25. **Backend — `f09-ward-local-talk` (workflow)**
   Prompt: `Workflow for Wards + Local Talk + Comments (F-09). Lanes: Client, WardsRouter, Issues Comments, DB. Main path A Ward Place: GET /wards (list) → GET /wards/{slug} (ward health summary metrics, assigned rep join, recent issues feed) → ward health calc. Main path B Talk: POST /wards/{slug}/talk (guest 403, profanity sanitization) → GET /wards/{slug}/talk. Main path C Comments: POST /issues/{id}/comments (GuestGuard 403, 10 per 5min rate limit, profanity/toxicity sanitize, anon_id HMAC badge, nested parent_id validation) → GET /issues/{id}/comments (threaded assemble, ≤200 cap, parent→children map) → DELETE /issues/{id}/comments/{cid} (owner only 403, cascade delete nested children via single graph walk + bulk DELETE, issues.comments_count decrement). Cards: threaded replies, profanity list, HMAC zero-retention identity. Type: workflow.`
   Evidence: `backend/app/features/wards/router.py`, `backend/app/features/wards/service.py`, `backend/app/features/issues/service.py:895-1047`, `backend/app/features/wards/models.py`

26. **Frontend — `f09-ward-local-talk` (workflow)**
   Prompt: `Workflow for Ward Place + Talk + Comments frontend. Lanes: User, WardDetailScreen, WardRepository, CommentsSection. Main path A: Home header chip / Map / Rep page → GoRoute /ward/:slug → WardDetailScreen → WardHeroBanner + WardMetricCard + WardRepCard + WardRecentIssuesList → Riverpod wardDetailProvider/wardListProvider via WardRepository. Main path B: Local Talk ward Q&A → LocalTalkCard in feed → LocalTalkComposeSheet modal (ward-specific) → POST talk → feed refresh multiTypeFeedProvider. Main path C: IssueDetail CommentsSection → CommentCard nested threads → commentsProvider → GuestGuard write protect → rate limit toast → anon badge vs verified. Cards: ward slug routing, recent issues pagination, profanity UI fallback. Type: workflow.`
   Evidence: `app/lib/features/ward/presentation/screens/ward_detail_screen.dart`, `app/lib/features/ward/presentation/widgets/*`, `app/lib/features/ward/domain/*`, `app/lib/features/ward/data/ward_repository.dart`, `app/lib/features/issue_detail/presentation/widgets/comments_section.dart`, `comment_card.dart`, `app/lib/features/ward/presentation/widgets/local_talk_compose_sheet.dart`, `app/lib/features/feed/presentation/widgets/local_talk_card.dart`

27. **Combined — `f09-ward-local-talk` (sequence)**
   Prompt: `Sequence for ward place → talk post → comment thread. Participants: User, Ward UI, Talk Sheet, Dio, FastAPI WardsRouter/IssuesService, DB. Steps: open ward detail (GET /wards/{slug}) → view metrics+rep → post talk (POST /wards/{slug}/talk) → appears in GET talks → open issue detail → POST /issues/{id}/comments (parent_id optional) → threaded assembly → nested reply → delete own comment → bulk cascade. Show guest 403 + rate limit 429 exception branches. Type: sequence.`

---

### F-10 — Notifications & Inbox

**IDs:** `f10-notifications-inbox`

28. **Backend — `f10-notifications-inbox` (workflow)**
   Prompt: `Workflow for Notifications backend (F-10). Lanes: Client, NotificationsRouter, NotificationsService, DB, Issues Events. Main path: Create path (implicit via escalation/quorum/upvote/comment events → Notification rows: id uuid, user_id, title, body, type escalation|quorum_request|upvote_milestone|comment_reply|system_notice, reference_id, is_read, created_at) → Endpoints: GET /notifications?is_unread&limit&offset (user isolation, unread filter, paginated) → PATCH /notifications/{id}/read (404 user boundary guard) → POST /notifications/read-all (batch). Side: user isolation mandatory, no FCM dispatch yet = bug card. Cards: unread filtering SQL, batch update, push pending. Type: workflow.`
   Evidence: `backend/app/features/notifications/router.py`, `backend/app/features/notifications/service.py`, `backend/app/features/notifications/models.py`

29. **Frontend — `f10-notifications-inbox` (workflow)**
   Prompt: `Workflow for Notifications + Inbox frontend. Lanes: User, BottomNav, NotificationsScreen, InboxScreen, Providers. Main path: Bottom nav Inbox tab Badge unread count → Bell icon → NotificationsScreen (M3, filter chips All/Unread, type icons, unreadBadgeDot, header Mark all read, pull-to-refresh, skeleton/empty, guest guard) → tap notification → deep link to issue/ward → PATCH /notifications/{id}/read → InboxScreen activity digest (inbox_screen.dart) summarized stream → Riverpod NotificationsNotifier + unreadNotificationCountProvider + Dio NotificationsApi. Cards: Hive optional caching, deep link mapping, quiet-hours schedule pending bug. Type: workflow.`
   Evidence: `app/lib/features/notifications/presentation/notifications_screen.dart`, `app/lib/features/notifications/presentation/controllers/notifications_controller.dart`, `app/lib/features/notifications/data/notifications_api.dart`, `app/lib/features/inbox/presentation/inbox_screen.dart`, `app/lib/features/notifications/domain/notification_item.dart`

30. **Combined — `f10-notifications-inbox` (sequence)**
   Prompt: `Sequence for notification lifecycle. Participants: Actor (system/user), FastAPI, DB Notification, Flutter UI. Steps: issue escalation/quorum vote triggers service create Notification → user opens Inbox tab (Badge) → GET /notifications → list → tap → PATCH /read → count decrements → Mark all read → POST /read-all → empty. Show unauthorized cross-user read → 404 guard. Type: sequence.`

---

### F-11 — Representative Dashboard

**IDs:** `f11-representative-dashboard`

31. **Backend — `f11-representative-dashboard` (workflow)**
   Prompt: `Workflow for Representative Dashboard backend (F-11). Lanes: Client, RepRouter, Service, DB (RepresentativeProfile, OfficialResponse), Auth ACL. Main path: GET /representatives/me (rep profile + verified check) → GET /representatives/dashboard (ward issue metrics, priority triage queue, status filters all/escalated/in_progress/acknowledged) → POST /issues/{id}/official-response (publish response + status update acknowledged|in_progress, ward boundary enforcement via rep.ward == issue.ward else 403, single response limit, rep verification 403) → GET /issues/{id}/official-response (public retrieval). Also models: RepresentativeProfile (official_name, title, ward, department, is_unclaimed), OfficialResponse. Cards: ward boundary ilike enforcement, single-response guard, audit timeline integration. Type: workflow.`
   Evidence: `backend/app/features/representatives/router.py`, `backend/app/features/representatives/service.py`, `backend/app/features/representatives/models.py`, `backend/app/features/issues/models.py` (OfficialResponse reference)

32. **Frontend — `f11-representative-dashboard` (workflow)**
   Prompt: `Workflow for Rep Dashboard frontend. Lanes: User (Rep), RepDashboardScreen, Providers, Repository. Main path: GoRoute /rep-dashboard → RepDashboardScreen M3 (repProfileName/Ward, metric chips metricTotalWardIssues/metricEscalatedIssues/metricAcknowledgedIssues, triage tabs wardFilterChip_all/escalated/in_progress/acknowledged) → triageIssueCard_<id> priority chips → Post Official Response dialog postOfficialResponseDialog (status dropdown acknowledged/in_progress, message input) → POST → OfficialResponseCard officialResponseCard_<id> embedded on IssueDetailScreen (verified blue-tick badge, rep name, message, timestamp, status badge) → Riverpod repDashboardNotifierProvider + officialResponseProvider + rep_dashboard_repository.dart. Side: 403 non-rep, 403 ward mismatch toast. Cards: non-representative access control UX, pending push for rep. Type: workflow.`
   Evidence: `app/lib/features/rep_dashboard/presentation/rep_dashboard_screen.dart`, `app/lib/features/rep_dashboard/presentation/rep_dashboard_providers.dart`, `app/lib/features/rep_dashboard/data/repositories/rep_dashboard_repository.dart`, `app/lib/features/issue_detail/presentation/widgets/official_response_card.dart`, `app/lib/features/rep_dashboard/presentation/widgets/post_official_response_dialog.dart`

33. **Combined — `f11-representative-dashboard` (sequence)**
   Prompt: `Sequence for rep official response. Participants: Rep UI, Dio, FastAPI RepRouter/IssuesService, DB, IssueDetail UI. Steps: rep opens dashboard (GET /representatives/me + /dashboard) → selects ward issue → dialog → POST /issues/{id}/official-response (ward ACL check) → DB official_response + issue status update → public GET /issues/{id}/official-response → render OfficialResponseCard on issue detail (all users). Show forbidden branch: non-rep 403, wrong ward 403. Type: sequence.`

---

### F-12 — Gamification

**IDs:** `f12-gamification`

34. **Backend — `f12-gamification` (workflow)**
   Prompt: `Workflow for Gamification backend (F-12). Lanes: Client, GamificationRouter, GamificationService, UserGamificationProfile DB, Issues counters. Main path: GET /gamification/me (ImpactScore = resolutions*15 + upvotes*2 + quorum_votes*5 + streaks*3 → levels Civic Rookie→Scout→Sentinel→District Champion→Civic Legend threshold mapping) → POST /gamification/claim-daily-streak (24h window validation, UTC calendar day rollover, consecutive streak tracking, bonus points) → GET /gamification/badges (catalog First Voice, Sentinel, Quorum Anchor, Streak Master, Civic Legend → auto-unlock evaluation) → streak UTC midnight rollover logic. Cards: Hive? no, pure DB, daily streak window edge at 00:00 UTC, guest GuestGuard 1-level card? . Type: workflow.`
   Evidence: `backend/app/features/gamification/router.py`, `backend/app/features/gamification/service.py`, `backend/app/features/gamification/models.py`, `backend/seed.py` (badge seed)

35. **Frontend — `f12-gamification` (workflow)**
   Prompt: `Workflow for Gamification frontend. Lanes: User, GamificationScreen, Providers, Api, Hive Cache. Main path: GoRoute /gamification → GamificationScreen Key(gamificationScreen) → GamificationApi (Dio) + Hive gamification_cache box → Riverpod gamificationNotifierProvider + badgeCatalogProvider → render Impact Score card + Level progress bar + Daily Streak banner & claim button → POST /gamification/claim-daily-streak → success → Badges grid Key(badgeCard_<id>) 5 badges + Activity Breakdown → GuestGuard dialog interception for guests (no claim). Cards: offline caching stale-while-revalidate, level thresholds, streak UTC rollover UI. Type: workflow.`
   Evidence: `app/lib/features/gamification/presentation/gamification_screen.dart`, `app/lib/features/gamification/presentation/gamification_providers.dart`, `app/lib/features/gamification/domain/gamification_models.dart`, `app/lib/features/gamification/data/*`

36. **Combined — `f12-gamification` (sequence)**
   Prompt: `Sequence for streak claim → impact recalc → badge unlock. Participants: User, Gamification UI, Dio, FastAPI GamificationRouter, DB, Hive. Steps: open screen (GET /me → score+level+streak → cached) → tap Claim → POST /claim-daily-streak (UTC day check → increment or reset) → DB commit → new score → GET badges evaluates unlock → UI grid updates + toast. Show guest interception branch. Type: sequence.`

---

### F-13 — Profile, Settings & i18n

**IDs:** `f13-profile-settings-i18n`

37. **Backend — `f13-profile-settings-i18n` (workflow)**
   Prompt: `Workflow for Profile backend (F-13). Lanes: Client, AuthRouter /me, AuthService, DB User (display_name, username, date_of_birth, photo_url, bio, counters). Main path: GET /auth/me → UserOut (id, phone, email, display_name, username, date_of_birth, photo_url, bio, anon_id HMAC, role, issues_count, upvotes_count, quorum_votes_count from issues/upvotes/quorum_votes counters, plus throttles: display_name_changes_remaining = max(0,2-count), bio_next_change_allowed_at = bio_updated_at+7d, photo_next_change_allowed_at = photo_updated_at+1h) → PATCH /auth/me (guest 400, display_name ≤2 changes guard? in service, bio 7d throttle, photo 1h throttle, username unique) → GET /auth/me/issues (own issues paginated) → GET /users/{id} public. Cards: migration a1b2c3d4e5f6 username index, stale DB sqlite error bug, no i18n backend. Type: workflow.`
   Evidence: `backend/app/features/auth/router.py:113-254`, `backend/app/features/auth/service.py`, `backend/app/features/auth/models.py`, `backend/alembic/versions/*a1b2c3d4e5f6*.py`

38. **Frontend — `f13-profile-settings-i18n` (workflow)**
   Prompt: `Workflow for Profile + Settings + i18n frontend. Lanes: User, ProfileScreen, SettingsScreen, Providers, EditProfile. Main path: Profile tab → ProfileScreen (Avatar/Mask header profile_avatar.dart, anon_id chip, guest banner + CTA, 3-metric stats card issues/upvotes/quorum, drafts entry) → SettingsScreen → Theme selector System/Light/Dark via themeModeProvider (persisted Hive) → AppLocale selector en/hi/mr/ta/te via appLocaleProvider + AppStrings tr() + core/l10n 5-language JSON → AnonymityGuideScreen (zero-retention HMAC, fuzz, shield education) → EditProfileScreen (display_name, username, bio with 7d guard, photo with 1h guard, DOB) → publicProfileScreen /users/{id}. Cards: typography tokens, color tokens, Devanagari/Tamil/Telugu scripts, font script support missing = bug card. Type: workflow.`
   Evidence: `app/lib/features/profile/presentation/profile_screen.dart` (and screens/*), `app/lib/features/profile/presentation/profile_providers.dart`, `app/lib/core/l10n/*`, `app/lib/core/theme/*`, `app/lib/features/profile/presentation/widgets/*`, `app/lib/features/auth/presentation/auth_providers.dart`

39. **Combined — `f13-profile-settings-i18n` (sequence)**
   Prompt: `Sequence for profile view + locale/theme switch. Participants: User, Profile UI, Riverpod, Dio, FastAPI AuthRouter, DB. Steps: open Profile → GET /auth/me → stats cards → open Settings → pick Tamil → appLocaleProvider persist → tr() rebroadcast → pick Dark → themeModeProvider persist → open EditProfile → PATCH /auth/me (throttle check) → updated UserOut → UI refresh. Show guest banner CTA → SignIn. Type: sequence.`

---

### F-14 — Flagging & Moderation

**IDs:** `f14-flagging-moderation`

40. **Backend — `f14-flagging-moderation` (workflow)**
   Prompt: `Workflow for Flagging & Moderation backend (F-14). Lanes: Client, IssuesRouter, Service, DB (Flag, ModerationAudit, BannedAnonIdentity), RateLimiter. Main path: POST /api/v1/issues/{id}/flag (guest 403, banned 403, rate limit 5/10m SlidingWindow flag_rate_limiter key flag:{userId}, issue existence, anon_id HMAC derive, duplicate guard reporter_id|anon_id → 409 duplicate_flag, category details persist, flag_count increment) → GET /admin/flagged-issues?status=pending|hidden|dismissed|reviewed&category&limit&offset (flag_count>0 filter, hidden vs pending, dismiss via audit action dismiss, reviewed via any audit, category subquery, order flag_count desc, one IN query for flags per page) → POST /admin/issues/{id}/moderate (action dismiss|hide_issue|ban_reporter with reason → sets is_hidden, may set User.is_banned, creates ModerationAudit, refresh) → wrong assignment & reassign routes. Cards: auto-translation queue not started (bug), audit retention. Type: workflow.`
   Evidence: `backend/app/features/issues/service.py:1049-1323`, `backend/app/features/issues/router.py` (adminRouter), `backend/app/features/issues/models.py` (Flag, ModerationAudit), `backend/app/features/auth/models.py` (BannedAnonIdentity)

41. **Frontend — `f14-flagging-moderation` (workflow)**
   Prompt: `Workflow for Flagging UI. Lanes: User, IssueCard, FlagDialog, AdminQueue, Providers. Main path: IssueCard overflow Key(issueCardOverflow_<id>) → Flag Issue option Key(flagIssueOption_<id>) → GuestGuard modal if guest → FlagIssueDialog Key(flagIssueDialog) with category select Key(flagCategorySelect) + details input Key(flagDetailsInput) + submit Key(submitFlagButton) → flagIssueNotifierProvider → POST /issues/{id}/flag → toast + Hive box flagged_issues cache user_flagged_issue_ids → AdminFlaggedQueueScreen Key(adminQueueFilterSelect) → adminFlaggedQueueProvider fetch pending → moderate action Key(moderateAction_<id>) (dismiss/hide/ban) → audit note → queue refresh. Cards: duplicate flag guard toast, rate limit 429, admin 403 if not admin role. Type: workflow.`
   Evidence: `app/lib/features/issues/presentation/widgets/flag_issue_dialog.dart`, `app/lib/features/issues/presentation/providers/flag_issue_provider.dart`, `app/lib/features/admin/presentation/screens/admin_flagged_queue_screen.dart`, `app/lib/features/admin/presentation/providers/*`

42. **Combined — `f14-flagging-moderation` (sequence)**
   Prompt: `Sequence for flag → moderation → ban/hide. Participants: Citizen UI, Admin UI, Dio, FastAPI Issues/AdminRouter, DB. Steps: citizen flags (POST flag → anon_id + duplicate/rate checks → Flag + flag_count) → admin opens queue (GET /admin/flagged-issues pending) → admin chooses hide_issue → POST /admin/issues/{id}/moderate → issue.is_hidden=true → future GET /issues now excludes hidden → if ban_reporter → User.is_banned true → subsequent flag by that user 403 user_banned. Show guest 403 + duplicate 409 branches as exception lane. Type: sequence.`

---

### F-15 — Offline Sync & Outbox (Cross-cutting, from CODEBASE_MAP)

**IDs:** `f15-offline-sync`

43. **Backend — `f15-offline-sync` (dataflow)**
   Prompt: `Dataflow for Offline Sync backend support. Lanes: App, Sync Endpoint, DB, Media. Main path: Outbox PendingUploads normally hit POST /issues, POST /media/upload, POST /wards/{slug}/talk, quorum-vote, comment etc. Re-sync is idempotent; no dedicated sync endpoint — relies on normal endpoints + SQLite via Alembic. Seed sync via app/core/data_sync.py (apply/export make sync-db/sync-export → backend/data_migrations/sync.sql). Cards: conflict-resolution strategy not defined = bug, no vector idempotency key. Type: dataflow.`
   Evidence: `backend/app/core/data_sync.py`, `backend/seed.py`, `backend/data_migrations/sync.sql`

44. **Frontend — `f15-offline-sync` (workflow)**
   Prompt: `Workflow for Offline Outbox frontend. Lanes: User, Compose, OfflineOutboxQueue, OfflineSyncWorker, NetworkListener, LocalStore. Main path: Compose submit while offline (connectivity_plus offline) → OfflineOutboxQueue.enqueue (Hive PendingUploads box) → toast Saved to Outbox — will upload when online → tray icon badge + Profile→Outbox OutboxScreen list → NetworkListener detects online via networkStatusProvider stream → OfflineSyncWorker (mounted in AppInfrastructure) → flush() retries remaining sequentially (show toast on reconnect) → success invalidates feed. Side: conflict-resolution sync strategy not defined = rose bug card, Workmanager not used. Type: workflow.`
   Evidence: `app/lib/features/compose/data/offline_outbox_queue.dart`, `app/lib/core/network/offline_sync_worker.dart`, `app/lib/features/outbox/presentation/outbox_screen.dart`, `app/lib/core/network/*`

45. **Combined — `f15-offline-sync` (sequence)**
   Prompt: `Sequence for offline queue → reconnect flush. Participants: User, Compose UI, Hive Outbox, Network Listener, Dio, FastAPI. Steps: offline → submit → enqueue → banner → go online → listener fires → worker flush → POST /issues (original payload) → POST /media/link → remove from box → toast. Show conflict case where issue already resolved before flush → server 409 as exception lane. Type: sequence.`

---

### F-16 — Onboarding, Reels & Shell Extras

**IDs:** `f16-onboarding-reels`

46. **Backend — `f16-onboarding-reels` (architecture)**
   Prompt: `Architecture for Onboarding/Reels backend is minimal (frontend-driven). Show that backend has no onboarding/reels tables — only static seed for issues/wards/users + health endpoint. Deep link locallens:// handling redirects legacy hosts talk/rep/win/notice → feed (app/lib/core/router/app_router.dart redirects). Card: production hosting not modelled, deep link provenance bug. Type: architecture.`
   Evidence: `backend/app/main.py`, `backend/app/api/router.py`, `app/lib/core/router/app_router.dart:93-118`

47. **Frontend — `f16-onboarding-reels` (workflow)**
   Prompt: `Workflow for Onboarding + Reels + Guest Banner. Lanes: User, Router, Screens, LocalStore. Main path: cold start → if !has_completed_onboarding → GoRouter redirect to /onboarding → 5-page carousel (See what's wrong, Your upvotes are civic signals, We can't reveal you, Street Check, Every fix is celebrated) with keys onboardingNextButton/skipOnboardingButton/onboardingPageIndicator → Skip saves Hive has_completed_onboarding → else SignIn carousel not yet? → FeedShell 4 tabs → Reels tab placeholder ReelsScreen (movie icon) → GuestSessionBar bottom banner with dismiss + signIn CTA. Cards: splash not built = bug, 5 tabs vs 4+FAB deviation, Reels data pending. Type: workflow.`
   Evidence: `app/lib/features/onboarding/presentation/screens/onboarding_screen.dart`, `app/lib/features/reels/presentation/reels_screen.dart`, `app/lib/core/router/app_router.dart`, `app/lib/core/storage/*`

48. **Combined — `f16-onboarding-reels` (sequence)**
   Prompt: `Sequence for onboarding→guest→feed→reels. Participants: User, Flutter Router, Hive, UI. Steps: launch → onboarding gate check → show 5 pages → skip → persist flag → go to signIn → guest continue → feed shell with GuestSessionBar → switch to Reels tab → placeholder feed. Show deep link locallens://talk/45 → redirect to feed as exception. Type: sequence.`

---

## Bug / Deviation Index (for diagrams/bugs/)

Each bug file is `diagrams/bugs/f<NN>-<slug>-bug.md` with fields: Severity, Evidence, Expected, Actual, Impact.

Already flagged in prompts (must also be emitted as bug markdown):

- F01: 5-tab design vs 4+FAB shipped (design drift, low)
- F01/F13: Hive Hive session/drafts with no OS keychain/secure storage (medium)
- F02: no refresh token / silent 401 refresh (medium), SMS Retriever auto-read not built (low)
- F03: ward polygon vs centroid Haversine (accuracy/medium)
- F04: mini-map pin lock not built, drafts list UI not built, merge-link auto-suggest not built (medium)
- F05: backend no compression, EXIF strip unspecified (low)
- F06: image vector similarity not built for wins (low)
- F07: live countdown timers not built, neighbor nudge missing, dispute photo + 48h cooldown not built (medium)
- F08: pin supercluster SDK not built (low)
- F09: broadcast digest pending etc. (low)
- F10: FCM/APNS push + quiet-hours not built (high for prod)
- F12: gamification not per-ward (info)
- F14: legal PII ceremony pending (medium), auto-translation queue not built (F-14 NEW)
- F15: conflict-resolution sync strategy not defined (high for offline)
- F16: splash animation not built, reels data placeholder (low)
- Root: stale DB → OperationalError no such column fix via make backend auto-migrate (resolved but documented).

