# AND-06 — Respect profile identity choice in comments

Status: Done (merged in PR #20)

## Summary

The Profile and Settings controls save the identity choice on the device.
The comment API currently returns an anonymous key for every author. Make
explicitly named comments show the display name, with anonymous display as
the fallback.

## Proposed privacy behavior

- Save the display name only when the author explicitly chooses to use it.
  The current UI default alone is insufficient.
- Keep existing comments anonymous. The author's explicit selection applies
  to new comments and replies, including on anonymous reports. Commenting
  with a display name does not change the report's own anonymity.
- Return the display label without a stable anonymous key on named
  comments. Never send a comment author's private contact details.

## Files to touch

- Backend issue comment model, schemas, service, migration and API tests.
- Flutter profile settings and comment API, controller, widgets and tests.
- Android backlog and this ticket.

## Verification

Use distinct accounts for the viewer and commenter. Check anonymous and
named comments and replies in POST and GET responses, legacy comments,
authors without a display name, and comments by an anonymous report's
author. Verify the label in Feed and Reels comment sheets and Issue Detail.

All 23 targeted backend tests and 82 Flutter tests passed. SQLite upgrades
were verified with and without an existing comments table. The migration
creates that table on fresh installs, since older migrations relied on
development startup to create it. An existing anonymous comment survived
the downgrade and upgrade with its anonymous key intact.

The legacy local setting sometimes saved its default as true. Each account
starts with Anonymous Key until it explicitly selects Display Name on the
device. Changes to the setting apply to future comments.
