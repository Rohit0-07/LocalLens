# enrich-seed-and-wards: Accurate ward data, authentic seed data, real web images/video, and schema drift guard

Status: Done

## Summary

Seed data is sparse, synthetic, formal, and disconnected: 5 generic wards, 10 users, 19 issues with robotic academic titles, and stubbed media files.
This ticket revamps the seed datasets to be authentically hyper-local (Mumbai BMC wards with real boundaries and coordinates, realistic citizen voices, real web photos and playable videos, interconnected users, comments, upvotes, quorum votes, wins, notices, and talk posts), ensures every account is valid and immediately usable upon login, and introduces a schema-drift guard so newly added model fields or tables automatically get seeded or trigger developer warnings.

## Files to touch

- `docs/tickets/enrich-seed-and-wards.md` — this ticket
- `seed/data/wards.json` — accurate real-world wards with authentic names, codes, centers, and polygon boundaries
- `seed/data/users.json` — 30+ authentic user accounts (citizens, reps, admins) with valid credentials, bios, avatars, and wards
- `seed/data/issues.json` — 40+ authentic, natural citizen-reported issues spanning all categories and statuses
- `seed/data/media.json` — verified media records linking issues, users, and real image/video files
- `seed/data/comments.json` — realistic citizen discussion threads on issues
- `seed/data/upvotes.json` — realistic upvote distribution linking users and issues
- `seed/data/notifications.json` — notification records for milestones, replies, and status updates
- `seed/data/flags.json` — realistic moderation flags on suspicious reports
- `seed/data/moderation_audits.json` — audit trail for administrative actions
- `seed/data/gamification.json` — gamification profiles, streak histories, and badges
- `seed/data/official_responses.json` — representative replies and work estimates
- `seed/data/quorum_votes.json` — community confirmation and dispute votes
- `seed/data/notices.json` — municipal notices for wards
- `seed/data/local_talk.json` — local talk community discussions per ward
- `seed/media/*` — real downloaded photos and genuine playable MP4 videos
- `backend/seed.py` — expanded seeder supporting notices, local talk, pre-seeded active OTPs, and schema drift warnings
- `backend/app/core/seed_schema.py` — automated model reflection and schema reminder utility
- `backend/tests/features/media/test_media_seed_and_demo.py` — updated assertions for enriched issue/media counts
- `backend/tests/test_seed_schema_completeness.py` — unit test validating seed data completeness against SQLAlchemy models

## Out of scope

- Production database schema migrations (Alembic changes not needed unless models change)
- UI redesign of Flutter screens

## Verify command

```sh
cd backend && uv run pytest tests/features/media/test_media_seed_and_demo.py tests/test_seed_schema_completeness.py && uv run python seed.py
```

## Notes

- Keep `ward-45-urban-central` as an active slug/code to retain backward compatibility with test suites while enriching its name to "Ward 45 - Andheri East (K/East)".
- Ensure all photos are real JPEG/PNG images (no synthetic SVGs as issue photos) and all videos are valid ISOBMFF MP4s that parse with standard media players.
- Follow AGENTS.md ticket contract and run subagent review loop with honest 1-10 scoring.
