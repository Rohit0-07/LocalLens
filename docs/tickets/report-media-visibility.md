# Pilot 03 — Apply report visibility to photos and thumbnails

Status: Awaiting owner decision

## Summary

Report endpoints enforce visibility, but the file route serves a local file
or redirects to a public bucket URL without checking the viewer. The upload
path also requests public bucket access. Restricting the API alone would
leave direct storage links available.

## Files to touch

- This ticket, the pilot review and the archived Pilot 04 ticket.
- Define implementation files and test coverage after the access decision.

## Out of scope

Live bucket changes, historical object migration, shared data edits and deployment.

## Verify command

For ticket preparation, run `git diff --cached --check`. Record the
backend and Flutter verification commands before implementing.

## Owner decision

Pending approval to apply report visibility to originals and thumbnails,
restrict unlinked uploads to the uploader and deny deleted media. Include
private handling for new bucket uploads. Review existing cloud objects and
permissions separately before rollout.

## Acceptance checks

Cover signed-out viewers, the author, other residents, assigned authorities
and moderators. Test public, shielded, hidden, resolved and deleted reports.
Check API and app behavior, including session changes, cached media, seed
assets, proof photos and the absence of public redirects for private files.
