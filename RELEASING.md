# Releasing MightiePack

Order matters. Two steps belong to the owner alone; one must happen *before* his word, not after.

## The sequence

1. **Merge what the release carries** — through review, CI green at the exact head, merged by review.
2. **CUT THE CHANGELOG BEFORE THE TAG WORD — NEVER AFTER.** Add the version's section to
   `CHANGELOG.md` on `main` as it will ship, and let `[Unreleased]` accumulate the *next* version.
3. **The owner names the head for his deploy test.** Sync that exact commit to his client with a
   receipt and a full backup; parity must pass; verify the installed bytes yourself.
   Deploy **only** a head he has named — "ready for retest" is a report, not a deploy trigger.
4. **The owner tests it in game.**
5. **The owner gives the tag word, naming the commit.** Tag **exactly that commit** — a build that
   differs from the one he tested is not the build he tested — push the tag, and confirm the
   Release workflow uploaded.
6. Record the receipt, the tag and the upload in the release's board notes.

## Why step 2 comes before step 5, and cannot be reordered

`.pkgmeta` declares `manual-changelog: CHANGELOG.md`, and the packager reads that file **from the
tagged commit**. A changelog commit made after the tag cannot change what that release published; it
only documents the release afterwards in the repository, which is worth doing but is not a release
record.

This is not hypothetical: **v0.3.8-beta was tagged before its entry existed**, so its CurseForge page
shows 0.3.7's notes. The repository was corrected afterwards. The fix is the ordering above — the
changelog is cut while the release is still un-tagged, so the file the packager reads already
describes the release it is packaging.

## What the tag workflow does

A pushed tag matching `v[0-9]*` triggers `.github/workflows/release.yml`, which **refuses any tag
whose commit is not an ancestor of `origin/main`**, then runs BigWigsMods/packager with the
`CF_API_KEY` repo secret and uploads to CurseForge project **1788533**. Confirm the run's own log
line (`Uploading … to https://wow.curseforge.com/projects/1788533`) rather than inferring success
from a green badge.

## Branch housekeeping

Branches are work surfaces, not storage. (Owner, 2026-12-18 — after a sweep
found 344 branches, 329 of them fully-merged leftovers.)

- **A branch dies when its PR merges.** The repository setting *Automatically
  delete head branches* stays ON; it does this for you. Nothing needs its
  branch after the merge — the work is in `main`, and the PR keeps the record.
- **Long-lived branches are the exception, and only these:** `main`;
  `audit/snapshot-YYYY-MM-DD` (a deliberate point-in-time snapshot);
  `mp/base-*` while the stack they support is active (the stack's owner
  clears them when it lands); and parked work, named for the thing it is
  parked for (e.g. `bruce/prot-paladin-reprice`).
- **At each release cut, sweep.** Compare every branch against `main`:
  fully-merged branches are deleted; any branch holding commits that are not
  in `main` is listed for the owner's ruling before anything happens to it.
  Nothing with unique commits is ever deleted on a sweep alone.
- Standing exemptions when this rule landed (2026-12-18):
  `audit/snapshot-2026-12-08`, the five `mp/base-*` bases, `nt/t_a4124aed`,
  `nt/t_e9eeb448`, `nt/t_f2571ca7`, `nt/t_6f0c7eaf`,
  `bruce/prot-paladin-reprice`, `bruce/remove-platediag`,
  `cursor/white-path-draw-1f7d`, `docs/handoff-status-ae-done`. A new
  exemption needs the owner's word and a line here.
