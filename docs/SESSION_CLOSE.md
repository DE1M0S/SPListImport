# Session close-out checklist

Run this before you end a session, every time, even for "tiny" sessions.
The next session starts with zero memory except what this repository
contains.

## 1. Verify the changes

- [ ] `pwsh ./build/Invoke-Checks.ps1` passes, or each failing or skipped
      check is explained in the session log.
- [ ] Every validator whose input changed was actually run (see
      `CONTRIBUTING.md` § Definition of done).
- [ ] **Isolate the effect of each change.** Show what changed through a
      targeted unit test or a before/after comparison on fixed fictional
      input. An end-to-end run against a SharePoint tenant or local Excel files
      cannot be reproduced, so it does not count as evidence.
- [ ] If integration tests ran: record the test list used (no real tenant
      URL in the repo) and confirm that items already in the list were unchanged.

## 2. Check for unintended changes

- [ ] `git status`: no unexpected modified or untracked files.
- [ ] `git diff` and `git diff --staged`: read the whole diff, not just the
      file list. Look for stray debug output, reformatted unrelated code,
      secrets, tenant URLs and real personal data.
- [ ] Generated files changed only because their generator ran on purpose
      (see the table in `AGENTS.md`). Commit generator output separately.
- [ ] Look at `git log` since the session started. Auto-commits or web-UI
      commits mean a clean status can hide changes.

## 3. Clean up

- [ ] Delete scratch files, temporary exports, test reports and ad-hoc scripts
      that are not meant to stay.
- [ ] No sample data with real names or e-mail addresses was left behind.
- [ ] Abandoned OpenSpec changes are either deleted or noted as parked in TODO.md.

## 4. Update the memory files: in this order

1. [ ] **`TODO.md`**: move finished items to `## Done` with details (root
       cause, numbers, what was tried and rejected, archive path). Add new
       items you found. Re-prioritize.
2. [ ] **`docs/SESSION_LOG.md`**: add a new dated entry at the top with
       full detail: what was done, decisions and the alternatives rejected
       (and why), user corrections, checks run and their results, anything
       skipped.
3. [ ] **`docs/HANDOFF.md`**: add a compressed entry at the top of "Current
       State": what was done, what was explicitly deferred and why, what is
       still open, and what the next session should do first. Update the
       orientation sections if the structure changed.

## 5. Final

- [ ] Commit (Conventional Commit, English) on the feature branch, or leave
      the changes uncommitted on purpose and say so in HANDOFF.md.
- [ ] Note the branch name and whether it is pushed or merged in the HANDOFF entry.
