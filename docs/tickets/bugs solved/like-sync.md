# AND-05 — Combine rapid Like taps and sync the final choice

Status: Done (merged in PR #19)

## Summary

Keep one account-scoped queue for Feed, Wins, Reels, and Issue Detail.
Update the displayed state immediately, combine rapid taps, and sync one
write per issue at a time. Verify an uncertain write before retrying it.

## Files to touch

- `app/lib/features/feed/presentation/like_sync.dart`
- Feed issue and win cards, Reels screen and provider, and Issue Detail screen
- Feed upvote and Reels widget tests and a focused sync test
- Android backlog and merged Reels ticket

## Behavior

Wait 300 milliseconds after the last tap before sending a write. If a
response is lost, read the current server vote before applying the user's
latest choice. After a 429, wait for the server's ten-minute vote window
before sending another like. The queue lives in memory for the current
account and can resume when connectivity returns while the app is open.

## Verify command

```sh
cd app
flutter test --no-pub test/features/feed test/features/reels test/features/issue_detail
```
