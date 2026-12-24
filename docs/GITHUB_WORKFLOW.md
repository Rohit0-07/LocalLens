# LocalLens GitHub workflow & branch rules

> Code flows in **one direction only**: `topic branch → main → production`.
> Nothing flows backwards (except the emergency hotfix back-merge, §5).
> Following this document makes merge conflicts a non-event: `production`
> only ever receives merges from tested `main`, and `main` only ever
> receives merges from short-lived topic branches branched off fresh `main`.

## 1. Branches

| Branch | Role | Direct commits? |
|---|---|---|
| `production` | Release branch. The deployed code comes from here (or a tag on it). | **Never** — only PR merges from `main` |
| `main` | Development / integration / testing branch | **Never** — only PR merges from topic branches |
| `backup/main-before-merge-2026-12-24` | Disaster-recovery snapshot of `main` | **Never** — only fast-forwarded to a newer `main` tip (§6) |
| `fix/<ticket>`, `feat/<ticket>` | Temporary topic branches, one per ticket | Yes — this is where all work happens |

Topic branches are created when needed and **deleted immediately after
merge**. A merged branch is dead: never commit to it again, never reuse
its name. (Reusing a merged branch is what caused the Dec 2026 divergence
between `bugs` and `main`.)

## 2. Golden rules

1. **One-way flow:** `production ← main ← topic`. Never merge `production`
   into `main` outside the hotfix protocol (§5). Never merge `main` into
   a topic branch — rebase the topic branch onto `main` instead (§3).
2. **Always branch off fresh `main`:** `git fetch`, fast-forward `main`,
   *then* cut the topic branch.
3. **Never commit directly to `main` or `production`** — locally or via
   GitHub web edits. All changes arrive by PR.
4. **Merge commits, never squash merges**, when merging into `main` or
   `production`. Squashing rewrites patches and makes the *next* merge
   re-conflict on the same files. A merge commit keeps the previous tip
   an ancestor, so the next promotion is clean (often a fast-forward).
5. **Never push without fetching first.** If a push is rejected, fetch and
   integrate — never force-push shared branches (`main`, `production`,
   `backup/...`).
6. **Small, short-lived branches:** one ticket per branch, merged within
   days. Long-lived branches drift and conflict.
7. **Rebase only your own unmerged topic branches.** Never rebase or
   rewrite history on `main`, `production`, or `backup/...`.

## 3. Bug fixes and features (same flow)

```bash
# 1. Start from the latest tested main
git fetch origin
git checkout main && git pull --ff-only
git checkout -b fix/<ticket-id>        # or feat/<ticket-id>

# 2. Work the ticket (AGENTS.md §4), commit in stages
#    ... edit ...
#    run the ticket's verify command (targeted tests, then make check)

# 3. Sync with main before opening/updating the PR (topic branch only)
git fetch origin && git rebase origin/main
git push --force-with-lease            # safe: your branch, unmerged

# 4. Push and open PR:  fix/<ticket> → main   (merge commit)
git push -u origin fix/<ticket>

# 5. After merge: delete the topic branch (GitHub does this on merge),
#    then fast-forward local main
git checkout main && git pull --ff-only
git branch -d fix/<ticket>             # delete local copy if it remains
```

- If the PR shows conflicts (someone merged to `main` meanwhile): fix them
  **on the topic branch** by rebasing onto `origin/main` per step 3 and
  pushing again — the PR updates automatically. Never resolve by
  committing onto `main`.
- On `main`: run the full gate once (`make check`) and test before
  promoting. Green `main` = release-ready.

## 4. Releasing to production

```bash
# → open PR: main → production   (merge commit — NOT squash)
# → merge after main is tested green
git checkout production && git pull --ff-only
git tag vYYYY.MM.DD                       # e.g. v2026.12.24
git push origin vYYYY.MM.DD
# Deploy from the production tip / the release tag only.
```

Because `production` has no commits of its own, each release PR merges
cleanly — the previous release tip is always an ancestor of `main`.

## 5. Emergency hotfix (production is broken)

The only exception to one-way flow; use sparingly:

1. `git checkout -b fix/hotfix-<issue> production` (off `production`).
2. PR `fix/hotfix-<issue> → production` (merge commit), deploy.
3. **Same day:** PR `production → main` to back-merge the fix into
   development, so it is not lost or reintroduced later.

## 6. Backup branch

`backup/main-before-merge-2026-12-24` is a read-only snapshot of a known
good `main` tip, kept on GitHub in case local history is ever damaged.

- Update it every **1–2 weeks** by fast-forwarding it to the current
  `main` tip (never commit on it, never merge PRs from it):

  ```bash
  git fetch origin
  git push origin main:backup/main-before-merge-2026-12-24
  ```

  This is a fast-forward as long as the backup tip is an ancestor of
  `main` — which it always is if the rule above is followed. If the push
  is ever rejected, stop and investigate; do not force it.
- Disaster recovery: check out the backup branch / reset `main` to it
  only with explicit owner approval, then re-apply anything newer from
  the reflog or PRs.

## 7. GitHub settings (one-time)

Protect `main` and `production` (Settings → Branches):

- Require a pull request before merging; no direct pushes.
- Block force pushes and branch deletion.
- Require branches to be up to date before merging.
- Require status checks (`make check` in CI) to pass, if CI is configured.

If branch protection is unavailable on the current plan, these rules are
still binding by convention — §2 is the enforcement.

## 8. Daily checklist

```bash
git fetch origin
git checkout main && git pull --ff-only   # never start work from a stale branch
git checkout -b fix/<next-ticket>
```

End state this workflow maintains: three long-lived branches
(`production`, `main`, `backup/...`) plus whatever short-lived topic
branches are currently in flight — nothing else.
