# Audit findings log — NodeTrail / MightiePack

This is the log every future audit reads first (per the standing audit
rule): read it before auditing, skip anything marked confirmed, fixed,
false or stale unless the code at that line changed, and append your
findings as a new section — date, model, agent, commit.

This seed covers one round only: the Dec 11, 2026 UI/UX, visual polish
and feature discovery audits of MightiePack at tag `v0.4.4-beta`,
commit `280eac9a0530ae2814e384e6984a27bd0d0d9317`, run independently
by three model families (Wonder, Hark, Qwen) and merged after Bruce
verified the merged claims in the code. Full traces live in the source
reports, not here: `workspace/audit/ui-ux-audit-v0.4.4-beta-2026-12-11.md`
(Bruce/Wonder), Hark's report in the Dec 11 main chat,
`workspace/user/files/MightiePack-Visual-Audit-280eac9-2026-12-11.md`
(Qwen), and the merge reviews `workspace/audit/merge-review-hark-vs-bruce-2026-12-11.md`
and `workspace/audit/merge-review-qwen-2026-12-11.md`.

## How to read this log

- **Status words**: `confirmed` (reproduced at the audited head),
  `fixed` (merged to main, with the PR), `false` (not a bug — a ruling,
  or a misread), `stale` (superseded by a later change or ruling),
  `open` (confirmed, no fix yet). Everything from the Dec 11 round is
  `open` at seeding — fix batches 1–3 (Dec 11) have since closed 20 of
  them; statuses below are current as of 2026-12-12 (batch 4's five included) — except duplicates,
  which point at the canonical entry instead of restating it.
- **Finding IDs are namespaced by audit, and the letters collide
  across audits.** Bruce's V1 (window scale) is not Hark's A-01 is not
  Qwen's V1 (guard file list); Bruce's F-C (sortable columns) is not
  Qwen's F-C (also sortable columns — a duplicate, marked as such).
  Always cite audit + ID, e.g. `Hark-A-08`, `Qwen-V1`, `Bruce-P2`.
- Findings inside `MightiePack/Modules/Touchstone/` are tagged
  **[vendored — patch-lane]**: notes for the patch/upstream lane
  (`tools/touchstone-patches/`), never proposals to edit the vendored
  tree directly.
- **UNVERIFIED** flags from the source reports are preserved verbatim
  in the entries they belong to. An UNVERIFIED item is a probe or an
  in-game check, not a confirmed defect.
- Severities are as filed by each auditor. Where an auditor did not
  grade an item (Bruce's V and F items, except where his report says
  low/minor), the entry shows `—`.

## Model scorecard — Dec 11, 2026 round

| Audit | Model / agent | Date | Audited head | Findings | Verdict |
|---|---|---|---|---|---|
| Bruce / Wonder | Muse Wonder, audit subagent (Bruce) | Dec 11, 2026 | `280eac9a` (v0.4.4-beta) | 24 — V1–V9 gaps (9), F-A–F-I features (9), P1–P6 risks (3 medium, 3 low) | evolve |
| Hark | Hark subagent | Dec 11, 2026 | `280eac9a` (v0.4.4-beta) | 36 — A-01–A-28 (0 critical, 6 medium, 22 low), N-01–N-08 features (8) | evolve |
| Qwen | qwen4:35b-a3b-unc-262k via Hermes laptop (audit-clean profile "Jia") | Dec 11, 2026 | `280eac9a` (v0.4.4-beta) | 25 — V1–V17 (4 medium, 12 low, 1 info), F-A–F-H features (8) | evolve |

Severity resolutions from the merge reviews (recorded in the entries
below): Bruce-P2 was filed critical and downgraded to medium on
verification; Bruce-V1 was roadmap-tiered as a critical fix and
re-tiered as an improvement in the merge. After verification the round
has **0 critical findings**.

---

## Bruce / Wonder audit — Dec 11, 2026 — commit `280eac9a` (tag `v0.4.4-beta`)

Model: Muse Wonder · Agent: audit subagent (Bruce) · Client verified
against `MightiePack.toc:1` (Interface 16001). Gates: read-only
snapshot audit; verify-shipped pin NOT re-run in this pass
(UNVERIFIED there, and nothing in the report depends on it).

### Visual & layout gaps (V)

- **Bruce-V1 · — · Window.lua:469 — the pack window has one fixed size (960×640) and no scale story; the only scale slider adjusts the vendored standalone frame, not this window.** Status: open. (Roadmap-tiered as a critical fix when filed; the merge re-tiered it as an improvement — the canonical scale item, absorbing Hark-A-16, Hark-A-28 and Hark-N-07.)
- **Bruce-V2 · — · Modules/Touchstone/OptionsTab.lua:337, 366, 887 [vendored — patch-lane] — dropdown menus painted with a literal blue-grey (0.06, 0.06, 0.07, 0.97), the only off-palette colour in the UI layer.** Status: fixed (PR #276, fix batch 3 — the literals now read `SF.Colors.bg` through the patch lane).
- **Bruce-V3 · — · Modules/Touchstone/ChestAdvisor/ChestAdvisor.lua:9304-9310 [vendored — patch-lane] — the upgrade toast still wears the legacy UI-Tooltip nine-slice backdrop; the last DialogBox-family surface, and the most-seen transient one.** Status: fixed (PR #276, fix batch 3 — the toast is rebuilt on the flat WHITE8x8 kit).
- **Bruce-V4 · — · Window/GearRadarTab.lua:428-441; Window/ForagerTab.lua:382-412, 484-514; Modules/Touchstone/LogTab.lua:577-607; UpgradesTab.lua:1075-1102 — three scroll dialects, and the vendored custom viewports create no scrollbar or scroll cue at all.** Status: open. (Whether a scroll indicator is drawn by texture rather than widget is UNVERIFIED.)
- **Bruce-V5 · — · Theme.lua:340-346; Modules/Touchstone/UI.lua:150-157 — heading typography depends on the vendored `SF.ApplyHeadingFont` reaching pack surfaces one call at a time; no pack-owned serif mechanism in `T.font`.** Status: open.
- **Bruce-V6 · low · Window/ForagerTab.lua:421 — row density is a different dialect per page; Forager's 18px rows are the tightest click target in the pack (a recorded in-game density decision, filed for the record, not as a defect).** Status: open.
- **Bruce-V7 · — · Window.lua:470, 1558 — two windows, two stratas, one hosted body: strata in the seam is maintained by repeated re-assertion at multiple sites, the pattern that produced this tag's dropdown-strata regression.** Status: open. (Simultaneous-window overlap behaviour in game is UNVERIFIED.)
- **Bruce-V8 · low · Modules/Touchstone/Integration.lua:39-63 [vendored — patch-lane] — the Touchstone Blizzard Settings panel is a stub (title, one sentence, one button) that can strand a user who finds it in the AddOns list.** Status: fixed — already fixed before this log was seeded: the B2 build (Wonder audit Part B) gave the shared `fillPanel` the open button and the MightiePack-settings pointer, so the stub description is stale. Verified against main on 2026-12-12.
- **Bruce-V9 · low · Theme.lua (`T.list`) — fractional font sizes (14.5 / 10.5 / 9.5px) in the list metrics; the classic one-pixel shimmer suspect at some UI scales.** Status: fixed (PR #284, fix batch 4 — 14.5 / 9.5 / 10.5 are now 15 / 10 / 11 in `T.list`).

### Blind-spot features (F) — all verified absent at this commit

- **Bruce-F-A · feature · (absent; ChestAdvisor.lua:9926-9936 is the vendored toast's combat hold) — auto-hide the window and overlays in combat and instances; the toast already holds in combat, nothing else has an equivalent courtesy.** Status: open.
- **Bruce-F-B · feature · Window/ForagerTab.lua:381 — text search/filter for the Lookup list (64+ materials, scroll-and-click only); an Upgrades-list half exists as a patch-lane variant.** Status: open.
- **Bruce-F-C · feature · Modules/Touchstone/UpgradesTab.lua:1042-1062; LogTab.lua:554-569 [vendored — patch-lane] — sortable list columns (SLOT, CHANGE), keeping verdict-first as the default order.** Status: open.
- **Bruce-F-D · feature · (absent; no Bindings.xml in the tree) — a keybinding to toggle the pack window.** Status: open.
- **Bruce-F-E · feature · (absent; `PlaySound` = 0 hits) — an optional, Settings-gated sound on the upgrade toast, default OFF.** Status: open. (Which sound IDs this fork carries is UNVERIFIED — probe before shipping.)
- **Bruce-F-F · feature · Options.lua:478-660 — Pack Settings toggles for GearRadar, Hearth and Sources, which currently have no off switch.** Status: open.
- **Bruce-F-G · feature · Window/ForagerTab.lua:381 — Forager favourites and recents pinned at the top of the Lookup list, over data the module already keeps.** Status: open.
- **Bruce-F-H · feature · (absent; no menu framework anywhere) — right-click context menus on list rows (link item, open Gear Radar for the slot, jump to Forager for the material); vendored rows are the patch-lane half.** Status: open.
- **Bruce-F-I · feature · Core.lua:563 (absent; `AutoComplete` = 0 hits) — slash subcommand completion for `/mp` (~12 subcommands) and `/up` (~20).** Status: open. (Chat autocomplete support on this fork is UNVERIFIED — probe before promising.)

### Combat & performance risks (P)

- **Bruce-P1 · medium · Modules/Touchstone/ChestAdvisor/Marks.lua:201 [vendored — patch-lane] — the Marks arrow driver keeps placing arrows at ~30/s while bags are closed, for as long as any arrow is registered; it self-disables only at zero arrows (Hark's nuance: the driver does remove its OnUpdate when the last arrow detaches).** Status: fixed (PR #286, fix batch 4 — the tick skips placement while no arrow's button is visible; Marks.lua carries it as the eleventh patch).
- **Bruce-P2 · medium · Modules/Touchstone/ChestAdvisor/ChestAdvisor.lua:429-430, 914-916, 10170 [vendored — patch-lane] — ChestAdvisor's debounced scan pass calls `scan()` with no combat re-check at that layer; safety rests entirely on `scan()`'s own fail-closed deferral.** Status: fixed (PR #276, fix batch 3 — the debounced pass re-checks combat at its own layer: judgements invalidate on time, the scan self-defers). **Filed critical; downgraded to medium in the merge review** — verification showed `scan()` itself (10187-10210) defers fail-closed on both `InCombatLockdown` and `UnitAffectingCombat` and resumes on `PLAYER_REGEN_ENABLED`, so this is defense-in-depth hardening, not a live hole.
- **Bruce-P3 · medium · Modules/Touchstone/ChestAdvisor/ChestAdvisor.lua:10369-10376 [vendored — patch-lane] — `scan()` is a multi-hundred-call burst (all containers, ~19 worn-slot pre-reads, per-item tooltip reads); justified by the debounces, but profile before adding per-scan work.** Status: open.
- **Bruce-P4 · low · Modules/Models/Healer.lua:645-653; Caster.lua:648-650; Physical.lua:571-573; Tank.lua:652-654; Modules/GearRadar/Core.lua:582-585 — five modules duplicate the same event-frame invalidation pattern; a cleanliness fix, not a perf fix.** Status: open.
- **Bruce-P5 · low · Modules/XpOverlay/Core.lua:992 — XpOverlay's OnUpdate is permanent; idle cost is one flag lookup per frame even with the feature toggled off (the flag-first check itself was the T-R6 fix in this tag).** Status: fixed (PR #274, fix batch 2 — the driver installs only while the overlay is enabled).
- **Bruce-P6 · low · Window/HearthTab.lua:92 — HearthTab's PlayerModel drag loop is unthrottled while dragging (bounded by the gesture; cleared on OnMouseUp/OnHide).** Status: open. (Whether a hidden parent suspends the script is UNVERIFIED from source.)

---

## Hark audit — Dec 11, 2026 — commit `280eac9a` (tag `v0.4.4-beta`)

Model: Hark subagent · Agent: Hark · Audited detached at the commit,
not branch head; `git status` clean after. Gates: verify-shipped run
at the commit → COPY 6 / PATCH 10, exit 0; AceGUI confirmed absent
(rule 7 check); findings log absent at this commit, rule 1 fallback
(CHANGELOG + in-code audit comments) used. Sections written in the
budget order 1, 2, 5, 3, 4, 6; none skipped.

### Missing widget kit (A-01–A-06)

- **Hark-A-01 · low · Options.lua:250 (also 495, 539, 583) — the kit has no checkbox; four toggles use Blizzard's `UICheckButtonTemplate` in its default gold-tick skin beside `T.Button`-styled controls.** Status: open.
- **Hark-A-02 · low · Options.lua:619-654 — the kit has no dropdown/menu; Pack Settings' Off-spec (and Gear-for, :396-420) is a click-to-cycle button while Touchstone Settings uses a real dropdown — two interaction models for one setting.** Status: open.
- **Hark-A-03 · low · Window/ForagerTab.lua:382-410, 484-520; Window/GearRadarTab.lua:428-440 — the kit has no scroll-list widget; three hand-rolled ScrollFrames each carry their own wheel/clamp code.** Status: open — duplicate of Hark-A-18 (the `T.ScrollList` fix folds this in).
- **Hark-A-04 · low · Window/HearthTab.lua:235-262, 357-370 — the kit has no progress bar; XP and profession bars are hand-built texture widths, no `StatusBar` anywhere in pack code.** Status: open.
- **Hark-A-05 · low · BugReport.lua:508-525 — no edit-box, slider, tab-strip or tooltip helper in the kit; BugReport builds a raw EditBox with a literal font size, and tooltips are raw `GameTooltip` blocks repeated per tab.** Status: open.
- **Hark-A-06 · low · Theme.lua:1086 (paint at 1128-1147) — `T.Button` has no disabled or pushed state; a disabled button looks identical to an active one and still hover-lights.** Status: fixed (PR #285, fix batch 4 — `T.Button` runs a base/hover/pushed/disabled state machine; the dim is `T.alpha.disabled`).

### Visual & layout gaps (A-07–A-21)

- **Hark-A-07 · medium · Theme.lua:481-483 — the window frame's primary art is the legacy `UI-DialogBox-Border` (131072) and the sidebar's is `UI-DialogBox-Background` (131071), layered under three other surface systems on one edge.** Status: open.
- **Hark-A-08 · medium · Modules/OffSpec/Core.lua:30-31; Modules/LootRoll/Core.lua:35-39; Modules/QuestRewards/Core.lua:34-36 — off-spec verdict colours are hard-coded literals duplicated in three modules, outside the theme token system; one edit to one copy silently diverges tooltip from pills.** Status: fixed (PR #266, fix batch 1 — the colours live in the theme as `offSpecUp`/`offSpecTrade`). (Merge review: CONFIRMED line-exact; the strongest find in either of the first two audits.)
- **Hark-A-09 · low · Theme.lua:747; Window.lua:1569; Theme.lua:1111; Window.lua:737; Window/HearthTab.lua:207, 496-499 — remaining literal colour/alpha values bypass tokens (shadow black, transparent clear, sheen/leather/watermark alphas), and the character name's class colour comes from `RAID_CLASS_COLORS` outside `T.R` — acceptable, but should be a named `classColor` token.** Status: fixed (PR #278, fix batch 3 — the alphas are `T.alpha` tokens, the ledger gained its black, and the class colour reads through `T.ClassColor`).
- **Hark-A-10 · medium · Theme.lua:48, 245, 294 — three competing "primary text" creams (#EAE5DA / #EDE3CB / #F8E7BF) and two hover languages across tabs; page titles and card hovers disagree by tab.** Status: open. (Merge review: CONFIRMED.)
- **Hark-A-11 · medium · Theme.lua:340-347; Modules/Touchstone/UI.lua:149-157 [vendored seam] — the heading serif is not a theme token; pack-owned page titles never get it, so Home → Upgrades → Gear Radar swaps heading faces twice.** Status: open.
- **Hark-A-12 · low · Window/HearthTab.lua:73 (constants at :18-23); Window/GearRadarTab.lua:28-42; Window.lua:750, 765, 1147, 1157; Window/TouchstoneTab.lua:55 — magic offsets off the 8px grid despite the theme's "every offset is a token" rule.** Status: open. (Progress 2026-12-12: PR #268 extended the literal guard to HearthTab/GearRadarTab and tokenised the tile/icon literals; the remaining file-local offsets are the open remainder.)
- **Hark-A-13 · low · Window.lua:750-751, 765-766, 486 — crest and plaque hang outside the clamped rect and clip at screen edges; the crest's rect also overlaps the brand title's origin.** Status: open. (Whether the crest's transparent corner hides the overlap is UNVERIFIED — needs an in-game look.)
- **Hark-A-14 · low · Window.lua:777, 961 — the brand name "MightiePack" is drawn twice, on the top plaque and as the sidebar title, ~100px apart.** Status: open.
- **Hark-A-15 · low · BugReport.lua:459-468, 491-512, 583-587, 525 — the bug/idea popup bypasses the kit and the Lodge skin: inline backdrop with literal insets, a `UIPanelButtonTemplate` close the 0.4.2 pass missed, literal offsets and font size.** Status: open.
- **Hark-A-16 · low · Theme.lua:364-365 — the window is fixed at 960×640 with no scale or resize control.** Status: open — duplicate of Bruce-V1 (folded into the canonical scale item).
- **Hark-A-17 · low · Window/GearRadarTab.lua:447 (hover paint :537-560) — Gear Radar slot cards look clickable (Button kind + hover paint) but have no OnClick; a dead affordance.** Status: open. (Resolved by Hark-N-02 if picked, else the hover paint goes.)
- **Hark-A-18 · medium · Window/ForagerTab.lua:382; Window/GearRadarTab.lua:428-440 — no scroll region in the window shows a scrollbar or any "more below" cue; all three lists scroll by mouse wheel only.** Status: open. (Merge review: CONFIRMED — no ScrollBar/UIPanelScrollFrameTemplate anywhere in the window files.)
- **Hark-A-19 · low · Options.lua:758 — Pack Settings has no scroll frame; top-down stacked content can collide with the bottom-anchored footer as toggles are added.** Status: open. (Whether they overlap today at 640px is UNVERIFIED in game.)
- **Hark-A-20 · low · Core.lua:899-911 — the `/mp` help block omits half the commands the dispatcher answers (`home`/`hearth`, `radar`/`gear`, `herbs`/`skinning`/`skindiag`).** Status: fixed (PR #272, fix batch 2 — the live pairs `home`/`hearth` and `radar`/`gear` are listed. Half the filing was stale: `herbs`/`skinning`/`skindiag` are retired commands, deliberately unadvertised — `tests/umbrella_spec.lua` pins that).
- **Hark-A-21 · low · Theme.lua:436-440 — pack Media textures are not theme tokens; the eight Media files are named by literal filename at their call sites, so a rename or retheme means hunting strings.** Status: fixed (PR #284, fix batch 4 — the eight files are named in `T.media`; spec legs check existence, resolution and every referenced key).

### Combat & performance (A-22–A-28)

- **Hark-A-22 · medium · Window/HearthTab.lua:483-491 (call at :487) — Home reloads the 3D player model (`SetUnit`) on every refresh, and refreshes fire on money, bag, XP and quest-log events (Modules/Hearth/Core.lua:474-478).** Status: fixed (PR #267, fix batch 1 — the model reloads only on a unit-model change or a flagged stale repaint). (Merge review: CONFIRMED; Hark's headline finding.)
- **Hark-A-23 · low · Window/HearthTab.lua:91-109 — the PlayerModel keeps a permanent OnUpdate while Home is visible; cheap, but it should be installed on drag start and cleared on drag end, the pattern Marks.lua already follows.** Status: fixed (PR #273, fix batch 2 — the drag handler installs on drag start and clears on drag end, with a lost-mouse-up self-stop).
- **Hark-A-24 · low · Modules/XpOverlay/Core.lua:561-595 (judging at :438-555) — every coalesced `QUEST_LOG_UPDATE` re-walks the whole quest log and re-judges every completed quest's rewards from scratch; the `seen` table is per-scan, so nothing carries between scans.** Status: fixed (PR #279, fix batch 3 — per-reward verdicts are memoised per judge epoch; UNKNOWN verdicts are never stored).
- **Hark-A-25 · low · Modules/OffSpec/Core.lua:393 (judges at :318-325) — the off-spec tooltip hook runs two full judges per item-tooltip render with no per-link cache; a CPU cost, not a correctness risk (no secret reads in combat — totals come through the vendored combat gate).** Status: fixed (PR #280, fix batch 3 — evaluations are memoised per link and epoch; only decisive answers are stored).
- **Hark-A-26 · low · Modules/XpOverlay/Core.lua:534, 543 — UNVERIFIED: reward reads pass a questID as the second argument to `GetQuestLogChoiceInfo`/`GetQuestLogRewardInfo`; if Forever's versions read the selected quest and ignore extra arguments, upgrades would be attributed to the wrong quest. Probe in game before trusting the tooltip list.** Status: open.
- **Hark-A-27 · low · Modules/Forager/Core.lua:696-700 (hook at :827-845) — Forager attaches a child Button and a `_fgButton` key to Blizzard's pooled Professions reagent slots; normally harmless, but whether Forever's crafting path runs secure code over those slots is UNVERIFIED — monitor via the pack's blocked-action reporter.** Status: open.
- **Hark-A-28 · low · Window.lua:1488-1496 — the hosted Touchstone body keeps its own saved scale (`StatForgeDB.ui.scale`, set by the vendored slider or `/ts scale`) inside a window that has none, so Touchstone pages can render at a different text size than the pack's own pages.** Status: open — duplicate of Bruce-V1 (folded into the canonical scale item). (The in-game look is UNVERIFIED.)

### Blind-spot features (N) — all verified absent at this commit

- **Hark-N-01 · feature (high gain) · MightiePack.toc (no `## AddonCompartmentFunc`); Modules/Touchstone/Integration.lua:103-115 [vendored only] — a pack-owned launcher (Addon Compartment entry, plus an optional kit-drawn minimap button): with Touchstone off by default (Modules.lua:159), a fresh install has no clickable way into the window, only `/mp`.** Status: open. (Whether Forever 16001 has `AddonCompartmentFrame` is UNVERIFIED; the vendored code already probes for it.)
- **Hark-N-02 · feature (high gain) · Window/*.lua (absent; the only shift-click linking is vendored) — shift-click linking, Ctrl-click preview and right-click menus on pack-owned rows (Gear Radar slots, Forager materials, Home suggestions); also resolves Hark-A-17.** Status: open. (`HandleModifiedItemClick` existence on 16001 is UNVERIFIED; the vendored use of `ChatEdit_InsertLink` is evidence it exists.)
- **Hark-N-03 · feature (high gain) · (absent; `GetInventoryItemDurability` = 0 hits) — a durability/repair warning on the Home co-pilot feed and in Gear Radar; a slot at 0% durability is the one gear state that removes stats mid-dungeon, and neither surface knows it.** Status: open. (Whether durability reads are secret on Forever in combat is UNVERIFIED — screen and refresh out of combat.)
- **Hark-N-04 · feature (medium gain) · (absent; no Bindings.xml) — a keybinding to toggle the window and optionally jump to a page.** Status: open — duplicate of Bruce-F-D.
- **Hark-N-05 · feature (medium gain) · (absent) — XP-per-hour and time-to-level on Home and the XP overlay tooltip, including "turn in now → level (+X%)" from the turn-in XP the pack already knows.** Status: open. (Whether `UnitXP` is secret in combat is UNVERIFIED — sample out of combat.)
- **Hark-N-06 · feature (medium gain) · Modules/Forager/Core.lua:940-967 — Forager lines on item tooltips for herbs, ore, cloth and leather (zones, skill, your recorded finds); Forager currently hooks unit tooltips only.** Status: open.
- **Hark-N-07 · feature (medium gain) · Window.lua; Options.lua (absent) — a pack-window scale slider in Pack Settings (0.8–1.2), pinning the hosted body to 1.0 in the same change.** Status: open — duplicate of Bruce-V1 (the canonical scale item).
- **Hark-N-08 · feature (lower gain) · Core.lua:899-911 — grouped `/mp help` with every subcommand, plus clickable chat-link shortcuts.** Status: open. (True slash autocomplete and addon-hyperlink support on 16001 are UNVERIFIED.)

---

## Qwen audit — Dec 11, 2026 — commit `280eac9a` (tag `v0.4.4-beta`)

Model: qwen4:35b-a3b-unc-262k (provider custom:home-5090) · Agent:
Hermes, laptop (audit-clean profile) — "Jia" · Fresh detached clone
at the tag (`git describe --tags` verified); the dev clone was not
touched; no files edited. Gates: verify-shipped → COPY 6 / PATCH 10,
rc 0; spec suite under Lua 5.1.5: 200 files, **194 OK, 6 FAIL** —
the failure set is exactly the known Windows POSIX-child baseline
(`gen_leveling_guards`, `touchstone_class_spell`,
`touchstone_healer_weapon`, `touchstone_leveling_lists`,
`touchstone_talent_role`, `touchstone_tooltip_shift`), correctly not
filed; luacheck not run this session. All six sections completed.

Qwen's §6 roadmap groupings fold his V/F items and are not separate
findings: M1 = V2-pin · M2 = V4 · M3 = V5 + V17 · M4 = V1 ·
M5 = V3 + V13 + V16 · M6 = V2 + V8 + V11 · M7 = V6 · L1 = V7 ·
L2 = V9 + V10 · L3 = V14 + V15.

### Visual & layout findings (V)

- **Qwen-V1 · medium · tests/theme_tokens_spec.lua:120-133 — the literal guard's `WINDOW_FILES` list predates the Phase 4/5 pages: HearthTab and GearRadarTab are not scanned, and HearthTab.lua:268-271 already hard-codes four `Interface\Icons\...` paths in exactly the pattern the spec flags elsewhere.** Status: fixed (PR #268, fix batch 1 — the guard scans HearthTab and GearRadarTab, and the icon paths are tokens). (Merge review: CONFIRMED line-exact; missed by both prior audits.)
- **Qwen-V2 · medium · Window.lua:736-788; Window/HearthTab.lua:18-23; Window/GearRadarTab.lua:27-43 — geometry and alpha literals are unguarded everywhere (the spec checks colours and texture paths, not sizes/alphas), so the new pages' metrics are file-local constants invisible to the guard.** Status: open — duplicate of Hark-A-12 / Hark-A-09 (the bulk), except the pin item below.
- **Qwen-V2-pin · low · Window/ForagerTab.lua:493, 885 — the pin-row clearance hard-codes `+ 22` where the same file reads `sizeToken("pinButtonH", 22)` for the button itself (:632-633); change the token and the clearance does not follow.** Status: stale — verified 2026-12-12: both clearance sites already read `sizeToken("pinButtonH", 22)` at current main; the code at the cited lines changed after the audited commit. (Qwen's roadmap M1, a two-line quick win.)
- **Qwen-V3 · medium · Window/HearthTab.lua:134-165 ≡ Window/GearRadarTab.lua:303-324 — the page header (title, sub, Refresh button, rule) is hand-built twice, identically, and the copies have already drifted in Refresh behaviour.** Status: fixed (PR #283, fix batch 4 — both pages build through `T.PageHeader`; body offsets asserted unchanged by tests/page_header_spec.lua).
- **Qwen-V4 · low · Window.lua:1188-1195 — "Report a bug" is the only sidebar label without its `T.TextShadow` (nav labels :1097, group labels :1143, title :960, plaque :780 all get one).** Status: fixed (PR #271, fix batch 2 — the call is explicit now. The premise was half-wrong: the label already carried the identical shadow through `T.Label`, so this landed as a consistency change with no visible difference). (Merge review: CONFIRMED.)
- **Qwen-V5 · medium · Window/GearRadarTab.lua:27, 636, 698 — the radar row pool (17) exactly equals the slot count, so overflow would clip silently with no "...and N more" statement; and scroll resets to top on every repaint even when the data did not change.** Status: fixed (PR #269, fix batch 1 — the row pool grows to the list and repaints keep the scroll offset). (Merge review: CONFIRMED; latent today, 17 == 17.)
- **Qwen-V6 · low · Modules/Hearth/Core.lua:134, 171; Window/HearthTab.lua:334 — Home shows 4 of up to 7 professions: the seven-slot read caps at 4 and the panel builds exactly four slots; relatedly `PROF_FALLBACK_ICON` (Hearth/Core.lua:104-117) has no Inscription entry.** Status: fixed (PR #275, fix batch 2 — all seven slots are read; primaries keep full slots, secondaries ride the chip row). (Merge review: CONFIRMED.)
- **Qwen-V7 · low · Window/HearthTab.lua:496-503 — the class colour (`RAID_CLASS_COLORS`) is the one off-palette word on Home; if kept it deserves a `T.classColor` token so the choice is stated once.** Status: fixed with Hark-A-09 (PR #278, fix batch 3). (Intent UNVERIFIED — class colour may be deliberate.)
- **Qwen-V8 · low · tests/theme_tokens_spec.lua:304-308 — five published-but-unconsumed `T.size` keys (statusDot, contentPad, checkSize, summaryStrip, meter): consume them or retire them.** Status: fixed (PR #270, fix batch 2 — the five keys are retired. The 'zero consumers' claim missed one: `tools/ledger_geometry_dump.lua` read `T.size.meter`; the dump now measures the frame itself).
- **Qwen-V9 · low · Options.lua:250, 495, 539, 583; BugReport.lua:583; Window.lua:1033 — the button/check language migration is half-done: four `UICheckButtonTemplate` checkboxes and a `UIPanelButtonTemplate` popup close remain (the window's `UIPanelCloseButton` is a recorded choice).** Status: open — duplicate of Hark-A-01 (checkboxes) / Hark-A-15 (popup button).
- **Qwen-V10 · low · Options.lua:35-37, 250, 495, 539, 583 — raw `CreateFrame` sites survive in Options (the round-2 B23 residual): the settings panel and the four checkboxes bypass the guarded `T.NewFrame` path.** Status: open — duplicate of Hark-A-01.
- **Qwen-V11 · low · BugReport.lua:418, 473, 525 — popup literals inside a guarded file: the `0.97` backdrop alpha stated twice and a literal font size 13 (the latter sanctioned by the spec's own pin, but still a literal outside the token file).** Status: open — duplicate of Hark-A-15.
- **Qwen-V12 · info · Window.lua:1569 — the only bare-number colour arg outside Theme.lua (`SetBackdropColor(0, 0, 0, 0)`, clearing the hosted body's backdrop — a clear, not a paint); logged so the "zero literals" claim stays auditable, no action.** Status: fixed with Hark-A-09 (PR #278, fix batch 3 — the clear now reads `T.Ledger("black", 0)`).
- **Qwen-V13 · low · Window/TouchstoneTab.lua:73-98, 145-151, 212-250 — hide-everything/show-one page switching is written three times (`TAB.Render`, `SF.ShowMain`, `W.SelectPage`); adding a page means touching three places.** Status: open.
- **Qwen-V14 · low · Window/ForagerTab.lua:325-340 — two corner systems layered on the same panels (`C.Corners` ring slices AND `T.FiligreeCorners` on both Forager panels); if both resolve, the corners double-draw.** Status: open. (UNVERIFIED in game whether it reads as layered trim or muddiness — the owner's screenshots decide.)
- **Qwen-V15 · low · Window/GearRadarTab.lua:394-410 — the Stat Focus strip clamps only its last text run; a long spec name + context label could push the Helpful run past the right edge (word wrap off on all three runs).** Status: open. (UNVERIFIED in game — needs a long-name character.)
- **Qwen-V16 · low · Window.lua:573-588, 670-683, 701-714, 813-848 — four hand-written copies of the nine-slice piece layout in one file; the window's own uses predate the `slice9` helper and were never migrated onto it (~60 lines and one drift axis).** Status: fixed (PR #277, fix batch 3 — the four copies are one `slice9` helper).
- **Qwen-V17 · low · Modules/Hearth/Core.lua:245 vs Window/HearthTab.lua:396, 623 — the suggestions model caps at 4 but the panel draws exactly 3 rows; a fourth suggestion is silently dropped with no tail statement.** Status: fixed (PR #275, fix batch 2 — the suggestions header states '+N MORE'). (Merge review: CONFIRMED.)

### Blind-spot features (F) — all verified absent at this commit

- **Qwen-F-A · feature · (absent; `autocomplete` = 0 hits tree-wide) — slash-command autocomplete / completion hints for `/mp` and its alias family.** Status: open — duplicate of Bruce-F-I.
- **Qwen-F-B · feature · Core.lua:383 (absent; no LibDBIcon/LibStub by design) — a pack-owned minimap button, hand-rolled, so the pack has a visual entry point when Touchstone is off or inert.** Status: open — duplicate of Hark-N-01.
- **Qwen-F-C · feature · (absent; `sortable` = 0 hits) — sortable list columns (Gear Radar by worst ilvl, Forager alphabetical within a type).** Status: open — duplicate of Bruce-F-C.
- **Qwen-F-D · feature · (absent in pack code; `RightButton` hits are vendored only) — right-click context menus on pack rows.** Status: open — duplicate of Hark-N-02.
- **Qwen-F-E · feature · Modules/Forager/Core.lua (absent; `ChatEdit_InsertLink` exists only in the vendored tabs) — chat linking on pack-owned rows (Hearth/GearRadar/Forager).** Status: open — duplicate of Hark-N-02.
- **Qwen-F-F · feature · (absent; `autohide`/`hideInCombat` = 0 hits) — an auto-hide / combat-aware window toggle, opt-in and default OFF, not an OnUpdate fade.** Status: open — duplicate of Bruce-F-A.
- **Qwen-F-G · feature · (absent; per-spec memory is vendored only, ChestAdvisor.lua:1472) — per-spec pack settings memory, fitted add-only inside `MightiePackDB` (schema 1) with no new SavedVariables global.** Status: open.
- **Qwen-F-H · feature · Modules/Hearth/Core.lua:245 — suggestions "show all", if the fourth suggestion proves common enough to matter in play.** Status: open — duplicate of Qwen-V17 (folds into that fix; Qwen marks the count UNVERIFIED).

---

## Merged state — where the Dec 11 round landed

- All three audits were merged into one roadmap (Jeremy's pick-list
  page): **60 checkable items**, fixes first (critical / medium /
  low), then improvements by player gain. Nothing from this round is
  built yet; every entry above is `open` until a pick ships and this
  log is updated.
- **0 critical findings after verification.** Bruce-P2 was filed
  critical and downgraded to medium (see its entry); Bruce-V1 was
  re-tiered from a critical fix to the canonical scale improvement.
  Hark and Qwen both filed zero criticals, and all three audits
  independently returned the same verdict: **evolve, not replace**.
- The shipped-state pin is confirmed three times over at this commit:
  `tools/sync_touchstone.py --verify-shipped` = **COPY 6 / PATCH 10**
  (Hark and Qwen both ran it; Bruce's pass left it UNVERIFIED and no
  finding depended on it).
- Suite baseline at this pin: **194/200** spec files passing (Qwen's
  run, Lua 5.1.5); the six failures are the known Windows
  POSIX-child-process baseline, named in Qwen's section above — do
  not re-file them.
- Known loose end for the next round: the audits' UNVERIFIED items
  (Hark-A-13, A-19, A-26, A-27, A-28; Qwen-V14, V15; Bruce-V4, V7,
  P6; the fork sound-ID and AddonCompartmentFrame probes) need
  in-game checks on a live client before they can move to
  `confirmed` or `false`.


## 2026-12-13 / 2026-12-14 Audit Round (main `c5abbd3` → `d75809f`)

MightiePack's H/M/L audit queue, closed one PR at a time and merged
2026-12-14/15 (merge commits verified with `git log`).

### Closed findings

| Finding | PR | Merge |
|---|---|---|
| C1 BootstrapEnd opt-out | #318 | `a28ba5b` |
| H1 Theme dropdown combat guard | #319 | `d5d1f5b` |
| H2 Verdict reverse-tier floored sibling | #320 | `234b1db` |
| H3 mirror-tier top-half carrier | #321 | `d75809f` |
| H4 ChestAdvisor post-combat rescan | #322 | `56f9dfc` |
| H5 OffSpec.BuildSpec identity | #323 | `dba4a22` |
| H6 OffSpec combat memo + LootRoll eviction | #324 | `963a1f3` |
| H7 StatFocus live tank crit-immune | #325 | `136bfdf` |
| H8 Sources secret-before-compare | #326 | `7a440ca` |
| H9 + M2 XpOverlay secrets + /reload-in-combat deferral | #327 | `16c9f9c` |
| M1 + M3 + L8 Hearth nil defaults + refresh latch | #328 | `28e438e` |
| M4 + M5 + L9 Forager spots, secrets, OpenZoneMap | #329 | `0329cb8` |
| M6 + M7 Core status probes + ErrorHandler secret identity | #330 | `2607941` |
| M8 Healer + GearRadar secret screens (#331, narrowed — Tank/B4 untouched) | #331 | `4e21157` |
| M9 Physical role-gated PRICED_WORDS | #332 | `166a848` |
| M10 QuestRewards + GearRadar events/latch | #333 | `d088741` |
| M11a + M12 BonusArmor wiring + levelingOnly secondary scans | #334 | — |
| Low polish + docs/audit catch-up | #335 | — |

### Deliberate non-changes (pinned rules / owner rulings)

- `Tank.lua` readOptional — `forever_live_fixes_spec` B4 (a secret OPTIONAL
  tank read degrades to 0 without failing the snapshot; the Dec 9 Prot
  Paladin fix). M8 was narrowed rather than change it.
- `StatFocus.ReadLive()` `_cached` behaviour — `audit_group9_quick_wins_spec`
  Section C.
- `Verdict.lua` weaponRelief pool read and `detail.lossShare` — PR #308 /
  S1-03 ruling (they stay off `poolShare` for SpellPower).
- `BugReport.lua` `IDEA_AREA_CHOICE` — `idea_spec.lua`.

### Parked / open (needs an in-game check)

- **H10** — `Physical.lua`: Hunter `UnitRangedDamage` RAP double-count and
  Feral Cat WeaponDps 1:1 pricing.
- **M11b** — Hunter `CR_HIT_RANGED` vs melee hit.
- `Tank.lua` `mitFn` — 1-arg closure note (calls a vendored ChestAdvisor
  closure).
- `StatOrders.lua` — orphaned COPY-lane file.

---

## Sage audit — Dec 19, 2026 — commit `2b2f0b9` (tag `v0.4.21`)

Model: Glimmer 1.5 · Agent: Sage · Repo state: `HEAD` == `origin/main`,
clean tree. Gates reproduced at this head, exactly as CI runs them:
273 specs / 0 failures on Lua 5.1.5 (one process per spec);
`luac5.1 -p` clean on 54 shipping files; `luacheck MightiePack`
0 warnings / 0 errors in 54 files; `tools/sync_touchstone.py
--verify-shipped` COPY 5 / PATCH 11, exit 0; CI `lua` and `CurseForge`
check runs green on `2b2f0b9`, and the release run log shows
`Uploading MightiePack-v0.4.21-forever.zip … to
https://wow.curseforge.com/projects/1788533`. The standalone
`NodeTrail-Standalone` repo was cloned and checked separately
(branch ancestry, tree contents, workflows, tags, releases).

**Bottom line.** A user who lands on this repo today is misled
twice: the repo description says it is a herb-route addon (it is
not — it is MightiePack; the README's own title says so), and the
README's install steps send them to install a standalone NodeTrail
addon that has never been published anywhere a player can get it
(no release workflow, no CurseForge project ID, no tag, no GitHub
release, and `main` in that repo is a one-file README). The
MightiePack code itself is healthy. The defect is the hand-over
story, not the code.

### Findings

- **Sage-F2 · blocker · README.md Install / "NodeTrail moved out"
  (MightiePack.toc:7 `NodeTrailDB` declaration) — the migration
  instructions point at an addon that cannot be installed.** The
  `NodeTrailDB` declaration is present exactly once and no shipping
  file reads or writes it (verified: grep over `*.lua` / `*.toc`
  finds only the TOC line, a comment in `Core.lua:535`, and
  tests). But the receiving addon is not installable by any
  channel: `NodeTrail-Standalone` `main` is one commit, one file
  (`README.md`); the addon (108 files, `Migration.lua` with
  `/nt migrated`) sits on `feat/standalone-extraction` behind OPEN
  PR #1 (CI green), with no `release.yml`, no `X-Curse-Project-ID`
  in `.pkgmeta` or `NodeTrail.toc`, no tags and no GitHub releases
  — the packager literally could not publish from that branch.
  Web search finds no Mightie/NodeTrail CurseForge page. The
  migration machinery is real; there is nothing on the receiving
  end. Status: open. (This is the finding; Sage-F1 is its
  context.)
- **Sage-F1 · minor · repo description metadata — stale: it
  describes NodeTrail, not the addon that ships here.** The
  description reads "WoW: Forever Classic herb gathering routes
  from GatherMate2 nodes — world map and minimap white path
  (MVP)". The addon that ships is MightiePack; NodeTrail was
  deleted from this repo in `c0d688f` (99 files changed, 449
  insertions, 49,593 deletions — 84 files deleted: 34 in
  `MightiePack/` (23,272 lines) and 62 in `tests/` (26,140
  lines)) and re-created only as an unmerged branch in
  `NodeTrail-Standalone`. The README title (`MightiePack —
  Touchstone (and the NodeTrail hand-over)`) is correct; only
  the GitHub description is stale. Status: open.
- **Sage-F3 · minor · PR #374 (`fk/forager-map-route`, Forager map
  route) — mergeable in substance, not yet in form.** A simulated
  merge of the branch into `main` conflicts only in `CHANGELOG.md`;
  the staged result adds `Modules/Forager/MapOverlay.lua`, the
  TOC entry and the ForagerTab/Core changes, and leaves
  `UpgradesTab.lua` untouched, so PR #373's Equip button survives
  (the `git diff main..branch` deletion of #373's files was a
  stale-base artifact, not a revert). The new spec passes 181/0
  on the branch. `gh` reports `mergeable: CONFLICTING`. Status:
  open.
  - Owner note, verbatim: "Owner confirms PR #374 was parked by
    the owner on 2026-12-18; it is not open work. (Park recorded
    here at the owner's direction, 2026-12-19 — it previously
    existed only in the owner's instruction to Bruce.)"
- **Sage-F4 · withdrawn · (was: CHANGELOG beta entry's suite
  counts) — withdrawn on re-check.** The original filing read
  the `[0.4.21-beta]` entry's "6 Windows environmental
  failures" as a stale claim; it is a platform note, not a
  defect: the README itself documents that a handful of specs
  use POSIX-only child-process syntax and must be run through
  bash on Windows. The Linux run at this head is 273/0. No
  finding stands here.
- **Sage-F7 · minor · main branch protection absent — the
  RELEASING.md merge discipline is process-only.** `gh api
  repos/jnickles85-bit/NodeTrail/branches/main/protection`
  returns 404 ("Branch not protected"). Merging "through
  review, CI green at the exact head" is not enforced by any
  setting; a direct push or force-push to `main` is not
  blocked. Status: open.
- **Sage-F6 · nit · branch count drift — 15 claimed Dec 18, 17
  today.** PR #372's housekeeping sweep claimed 15 remote
  branches; `git ls-remote --heads origin` shows 17 today, the
  two additions (`bruce/branch-housekeeping-rule`,
  `fk/forager-map-route`) both carrying Dec 18 head commits, so
  the sweep's count cannot be faulted from the current state.
  `deleteBranchOnMerge` is `true` (verified via API). Count
  drift, not an error. Status: open.

### Verified clean

- Full suite 273 specs / 0 failures on Lua 5.1.5, run exactly as
  CI does; `luac5.1 -p` clean on 54 files; `luacheck
  MightiePack` 0/0 in 54 files; `--verify-shipped` COPY 5 /
  PATCH 11.
- Every TOC entry present on disk, no orphan `.lua` files, all
  22 declared assets present; every `MightiePack/…` path in the
  README Layout section exists.
- v0.4.21: the changelog-cut commit `2b2f0b9` is the tag
  target, and the release run log shows the CurseForge upload
  to project 1788533 (RELEASING.md's ordering rule followed).
- `/nt` and `/nodetrail` are correctly retired in
  `Core.lua:380-381` with a reason; `no_nodetrail_keys_spec`
  holds — `NodeTrailDB` declared once, no shipping file reads
  or writes it.

### Still could not verify

- **In-game behaviour of anything.** The migration flow, the
  Equip button (PR #373) and the MapOverlay compositing (PR
  #374) all rest on harness stubs; acceptance needs a live
  client run by the owner.
- **A CurseForge API proof of non-existence.** The CurseForge
  API is behind a Cloudflare challenge from this machine
  (both endpoint shapes returned 404 / challenge HTML), so
  Sage-F2's "no page exists" half rests on web search plus the
  repo-side absence of any publishing machinery, not an API
  proof.
- Whether `t_4008b15c` is parked by the owner — no trace in
  GitHub (no labels, comments or reviews on PR #374) or in
  this log. (Park now recorded in the Sage-F3 owner note
  above, at the owner's direction.)

---

## 2026-12-23 — Ruth — b986854 (v0.4.36)

# MightiePack UI/UX, visual-polish & feature-discovery audit — v0.4.36

**Bottom line for Jeremy:** the pack is healthy and its own rules mostly hold — vendored pin verified, 56 shipping files compile, the TOC matches disk exactly, and CI was green on this exact commit. The one place the rules break is the **newest UI**: the Best-in-Bags panel (v0.4.23) was added *after* the literal-colour guard's file list was last edited, so it ships with inline colour literals the guard can't see, no scroll/cap for long swap lists, and a synchronous bag-wide search on click. Nothing here is a blocker for the v0.4.36 tag; my verdict is **GO WITH NOTES** (no criticals). My GO is advice only — only your word ships or merges anything. I did not edit or append anything to the repo or the findings log.

---

## Report header

| Field | Value |
|---|---|
| Date | 2026-12-23 |
| Repo | github.com/jnickles85-bit/NodeTrail |
| Tag → commit | `v0.4.36` → `b98685478b0d24ec07cccb50a0ba42a8bda9c1d8` (tag ref resolved via `gh api`; tag SHA == target SHA) |
| Client / .toc | `MightiePack/MightiePack.toc:1` → Interface **16001** |
| Model / effort | `deepseek-v4.1-flash:1214-cloud` (profile config `model.default`); `agent.reasoning_effort: high` |
| Agent | Ruth (fresh-eyes auditor; read-only) |
| Sections | 1, 2, 5, 3, 4, 6 — all completed, none skipped |
| Fresh eyes | Only the pinned tree and `docs/AUDIT_FINDINGS.md` (rule 1) were opened; no earlier audit reports, scratch notes or feedback files |
| Verdict | GO WITH NOTES (0 critical, 5 medium, rest low) |

**Gates reproduced at the pin** (detached worktree of `b986854`, removed afterwards; shared checkout clean):

- `python3 tools/sync_touchstone.py --verify-shipped` → `COPY 4 / PATCH 12`, exit 0 (matches the stated baseline).
- `luac5.1 -p` on all 56 `MightiePack/**/*.lua` → clean.
- Spec suite, Lua 5.1.5 (Windows) one process per file: **299 specs, 7 failed**.
  - 6 are the named Windows POSIX-child baseline (`gen_leveling_guards`, `touchstone_class_spell`, `touchstone_healer_weapon`, `touchstone_leveling_lists`, `touchstone_talent_role`, `touchstone_tooltip_shift`).
  - 1 extra: `tests/am1_tank_survival_spec.lua` check J (paladin `{am1, unmeasured}` grid: `len 26909 hash 439226430 vs 26916/389392529`); its 4-arg control grid passes. `gh api …/commits/b986854…/check-runs` shows the CI **lua** job and **CurseForge** job both `completed/success` at `head=b986854`, so this is an environmental snapshot drift (fixed-width `%.9f` hashing under the Windows C runtime), **not a finding** — recorded here so the next auditor doesn't chase it.
- TOC manifest (one Python pass): 56 `.lua` listed = 56 on disk, 0 missing, 0 unlisted; **22** declared assets, 0 missing.
- AceGUI / LibStub / LibDBIcon: **0 hits** in the whole tree → rule 7: AceGUI absent confirmed, inventory below is the pack's own kit + the vendored Touchstone files.
- Read-only: `git status --porcelain` on the audited tree and on the shared checkout both empty; worktree removed.

---

## 1. Current UI & asset inventory

**Pack-owned shipping Lua: 38 files; vendored Touchstone Lua: 18 files** (all under `MightiePack/Modules/Touchstone/`, never edited — patch-lane).

### Windows and surfaces that exist today

| Surface | File | Notes |
|---|---|---|
| One main window (960×640, strata DIALOG, fill at BACKGROUND) | `Window.lua` | sidebar 200 px (`T.size.sidebarW`), 3 hosts, close button (`UIPanelCloseButton`), crest + name plaque, ESC via UISpecialFrames |
| Sidebar nav | `Window.lua:96-110, 1000-1151` | groups HEARTH / TOUCHSTONE / FORAGER; Home, Upgrades, Log, Settings, Gear Radar, Lookup; foot: Report a bug + Pack Settings |
| Home page | `Window/HearthTab.lua` | PlayerModel 3D portrait, XP/turn-in bar, 4 stat tiles, professions panel (2 primary + 5 secondary chips), 3 co-pilot suggestion rows |
| Gear Radar page | `Window/GearRadarTab.lua` | 4 clickable filter tiles, Stat Focus strip, scrollable 17+ slot-card list, per-row "Farm <Material>" button |
| Forager Lookup page | `Window/ForagerTab.lua` | 80-row material list (scroll), answer panel with header band + 56-line answer column (scroll), zone row buttons, "On the Grind" checkbox, "Show on map" pin button |
| Touchstone host seam | `Window/TouchstoneTab.lua` | page switch (Upgrades / Log / Settings / Home / Radar), SF entry points rewritten |
| Best-in-Bags view (new, v0.4.23) | `Modules/Window/BestSetView.lua` | "Find best set" button in the Upgrades header + full-panel overlay with per-swap rows and Equip buttons |
| Pack Settings | `Options.lua` | MODULES card (3 rows + "Gear for" dropdown), FEATURES rows (XP overlay, Loot roll badges, Quest reward badges, Off-spec dropdown), FEEDBACK buttons, footer |
| Bug / idea popups | `BugReport.lua` | 520×460 copy popup, `T.EditBox`, `T.Button` Close |
| On the Grind window | `Modules/OnTheGrind/Window.lua` | separate 340 px resizable floating window, collapsed strip, Options sub-panel |
| Touchstone body (vendored) | `Modules/Touchstone/*` | chip + 4 summary tiles (`UI.lua`), Upgrades list, Log list, Settings, Diagnostics (has `UIPanelScrollFrameTemplate`), minimap button (`UI.lua:1555+`), upgrade toast |

### Construct inventory (pack-owned, `Touchstone/` excluded)

| Construct | Count | Where |
|---|---|---|
| `T.NewFrame` / raw `CreateFrame("Frame")` | 20 + (Window.lua via local `newFrame`) | Theme kit, tabs, Window, Options, OnTheGrind, BugReport, BestSetView (2 raw) |
| Buttons (`T.Button` calls / `CreateFrame("Button")`) | 17 / 3 | kit button is the standard; BestSetView and OnTheGrind use it |
| CheckButtons | 1 raw (`T.Checkbox`) + 8 `T.Checkbox` call sites | Options ×4, Forager ×1, OnTheGrind ×2 |
| EditBoxes | `T.EditBox` (1 in kit) + 1 raw fallback (`BugReport.lua:545`) | Bug/idea popup only |
| ScrollFrames | 1 (`T.ScrollList` in Theme) + 4 `T.ScrollList` call sites | Forager list + answer, GearRadar list |
| Sliders | **0** | — |
| PlayerModel | 1 (`HearthTab.lua:86`) | Home |
| FontStrings (`T.Label`/`T.Text` calls) | 53 | all pack pages |
| Textures (`CreateTexture`) | 3 raw + kit primitives (`T.Rule`, `T.Swatch`, `T.Tile`, `T.Corners`, `T.FiligreeCorners`, `T.BandFill`, `T.IconFrame`) | 11 corner-system calls |
| Panels / fills | 24 (`T.Panel`/`T.Fill`/`T.FillBackdrop`) | |
| Dropdowns | 5 `T.Dropdown` call sites | Options ×2, OnTheGrind ×2, + kit |
| Bars | 3 `T.Bar` call sites | Home XP bar, 2 profession bars |
| Animations / masks (pack) | **0** `CreateAnimationGroup`, **0** `CreateMaskTexture` | vendored: 3 anim groups, 2 masks |
| `OnUpdate` sites (pack) | 8 | HearthTab drag (bounded), GearRadar/Hearth debounce fallback, XpOverlay (gated by enabled), OnTheGrind (permanent while shown) |
| `HookScript` (pack) | 0 | vendored: 18 |

### Widget kit — what the pack's own kit (`Theme.lua`) publishes

`T.NewFrame, T.Label, T.Text, T.TextShadow, T.SetFont, T.HeadingFont, T.FontPath, T.FillBackdrop, T.Fill, T.Panel, T.Rule, T.Swatch, T.Diamond, T.Bar, T.Button, T.Checkbox, T.Dropdown, T.EditBox, T.Tooltip, T.HideTooltip, T.ScrollList, T.PageHeader, T.IconFrame, T.Corners, T.FiligreeCorners, T.BandFill, T.Tile, T.R, T.Ledger, T.Craft, T.Dim, T.ClassColor, T.ArtFile/ArtApply/ArtFlat/ArtLoads/ArtReport` (40 functions).

### Missing widgets — filed as findings

- **R-01 · low · `MightiePack/Theme.lua` (no `T.Slider`; `CreateFrame("Slider")` = 0 tree-wide) — the kit has no slider or numeric input.**
  detail: On the Grind's row count and width are adjusted only by dragging a grip (`Modules/OnTheGrind/Window.lua:720-745, 692-718`); every other numeric setting is preset. Not needed for anything shipped today; worth adding only if a window-scale or opacity slider is picked (see roadmap).
- **R-02 · low · `MightiePack/Theme.lua:1872-1944` — the kit's scroll cue is paint-only: the track/thumb are `T.Swatch` textures with no mouse handlers, so `T.ScrollList` has no draggable scrollbar.**
  detail: wheel scroll is the only input; the thumb reports position, it does not accept a drag. Every list is wheel-only today (same user friction as Hark-A-18's "no cue" item, now half-closed).
- **R-03 · low · `MightiePack/Window.lua:1000-1062` — no tab-strip widget in the kit; navigation is six hand-built `Button`s with their own paint helper (`W.PaintNav`).**
  detail: only one navigation exists, so no duplication today; a tab strip would be needed only if a second tabbed surface appears (Touchstone's own page strip is vendored).
- **R-04 · low · `MightiePack/Theme.lua:1587-1799` — `T.Dropdown` is a settings picker only; the kit has no general context-menu widget (no right-click menu framework anywhere: `RightButton` = 0 hits in pack code).**
  detail: right-click menus on list rows would need a new primitive (see carried Bruce-F-H / Hark-N-02 / Qwen-F-D).
- **R-05 · low · `MightiePack/Theme.lua` (no toast/banner helper) — the kit has no transient notification widget; the only toast is the vendored upgrade toast.**
  detail: pack messages all go to chat (`pkg.Print`). Fine while chat is the chosen voice; a toast would be a new primitive, not a tweak.
- **R-06 · low · `MightiePack/Theme.lua` — no sortable-list header primitive (`sortable` = 0 hits tree-wide).**
  detail: lists render in fixed order (Upgrades verdict-first, Gear Radar slot order, Forager category order). See carried Bruce-F-C.
- **R-07 · low · `MightiePack/Theme.lua:1807-1827` — `T.Tooltip` takes title + body only; there is no hyperlink / item-link / shift-click helper in the kit (`HandleModifiedItemClick` = 0 hits).**
  detail: OnTheGrind and BestSetView each hand-roll `GameTooltip:SetHyperlink` (`OnTheGrind/Window.lua:246-254`, `BestSetView.lua:239-255`); `ChatEdit_InsertLink` exists only in vendored files (4 hits).
- **R-08 · low · `Theme.lua:747, 763, 766, 770, 771, 467, 471` — published-but-unread tokens after the card-row redesign: `T.inset.panel`, `T.list.gutter`, `T.list.mark`, `T.list.nameGapX`, `T.list.rule`, and the `T.size` keys that feed only them (`verdictGutter`, `rowRule`).**
  detail: consumer counts outside Theme.lua (grep over `MightiePack` + `tests`, excluding the defining file): `inset.panel` 0, `LIST.gutter` 0, `LIST.mark` 0, `LIST.nameGapX` 0, `LIST.rule` 0; UpgradesTab reads `LIST.{inset,nameGap,change,padTop,padBottom,nameSize,reasonSize,labelSize,cardMin,cardGap,cardPad,icon,pillH,pillSize}` and LogTab reads the card keys — neither reads gutter/rule/mark/nameGapX. `T.size.changeCol/rowPadTop/rowPadBottom` are consumed transitively (via `T.list.change/padTop/padBottom`), so only the two above are dead. Same class as Qwen-V8 (which the guard now pins: "a published-but-unread token is a promise nothing keeps").

**PROGRESS — sections done: 1 · next: 2 · commit: b98685478b0d24ec07cccb50a0ba42a8bda9c1d8**

---

## 2. Visual & layout gaps

### New findings

- **R-09 · medium · `tests/theme_tokens_spec.lua:120-140` + `MightiePack/Modules/Window/BestSetView.lua:20-28, 548, 564, 176, 569` — the literal-colour guard's `WINDOW_FILES` list was last edited 2026-12-15 and does not include the Best-in-Bags UI file added 2026-12-19; that file carries the exact literals the guard exists to catch.**
  detail: `WINDOW_FILES` (12 files) has `Modules/OnTheGrind/Window.lua` as its newest entry; `git log -1 -- tests/theme_tokens_spec.lua` = `9840b5d 2026-12-15`, while `BestSetView.lua` first appeared 2026-12-19 (`1530697`) and last changed `2fe3500` (Dec 19). Re-running the guard's own rules over the tree (fractional triples, `0x`/`#RRGGBB`, integer colour triples at `AddLine/SetTextColor/SetVertexColor`, `Interface\\` paths) reports `BestSetView.lua` with hits a guarded file would fail on:
  - `:21-27` — a six-colour fallback palette (`accent 0.855,0.690,0.365` … `warning 0.961,0.620,0.043`) duplicating `T.fallback` (`Theme.lua:42-57`): a second palette copy that can drift silently. Used only when `MightiePackTheme` is absent (`ledgerColor`, `:52-60`).
  - `:548` — `gt:AddLine(COMBAT_REASON, 1, 0.4, 0.4)`: an unconditional inline colour triple, live every hover of the disabled button out of the guard's sight.
  - `:564` — `ledgerColor("danger", { 0.937, 0.267, 0.267 })` (fallback copy again).
  - Two raw `CreateFrame` sites (`:176`, `:569`) bypass `T.NewFrame`, and the file builds its labels/buttons through `SF.UI_Create*` rather than the pack kit — so the newest pack UI is written in the vendored UI language instead of the pack's.
  - Guard runs green today because the file is simply not in the list (`tests/theme_tokens_spec.lua:177-206` scans only `WINDOW_FILES`). Same defect class as Qwen-V1, which was fixed for HearthTab/GearRadarTab. No other spec guards this file for literals (`best_set_view_spec.lua` checks states/combat/equip seam only).
- **R-10 · medium · `MightiePack/Modules/Window/BestSetView.lua:312-445, 363-411` — the Best-in-Bags panel has no scroll container and no row cap, so a proposal with 8 or more swaps overflows the panel's bottom edge.**
  detail: panel anchors: `TOPLEFT host.columns TOPLEFT 0,0` and `BOTTOMRIGHT host BOTTOMRIGHT -BODY_PAD, BODY_PAD` (`:569-575`); `host.columns` sits at `labelTop = BODY_PAD + 34 + NOTE_H*` (`Modules/Touchstone/UpgradesTab.lua:1761-1765`), so at the 960×640 window (host 728×608) the panel is **534 px** tall with no notes shown (less with the weights/spirit notes). Rows start at `y = -32` and step `ROW_H + ROW_GAP = 56 + 6 = 62` (`:35-37, 363-370`), then gain (+18), ignored (+18) and enchant note (+18…34) follow. Row 7 ends at −466 with its notes reaching ≈−526 (fits); row 8 ends at −522 and pushes the three stacked notes to ≈−534…−590, i.e. past the panel's bottom edge. Rows accumulate across stages (`Modules/Models/BestSet.lua:2910-2913`), so multi-slot proposals are reachable. **UNVERIFIED in game** — needs a character with 8+ upgrade slots (or `beamWidth` probe); the arithmetic is from the pinned anchors. Fix: cap rendered rows + a "+N more" line (the pattern already used at `HearthTab.lua:672-679`) or host the rows in a `T.ScrollList`.
- **R-11 · low · `MightiePack/Window.lua:752-755, 895-898` — the brand title and the top plaque still take the heading serif only through the vendored `SF.ApplyHeadingFont`, while page titles go through the pack's own `T.HeadingFont` (`Theme.lua:367-376`, called from `T.PageHeader` `:1328`).**
  detail: when Touchstone is skipped (`TouchstoneSkip` set by `Bootstrap.lua:93-99`; every vendored file returns at `UI.lua:4`, so `SF.ApplyHeadingFont` is nil), Home / Gear Radar / Pack Settings headings keep the serif and the window's own name loses it. `T.HeadingFont` exists and is used by `BugReport.lua:507-510` and `OnTheGrind/Window.lua:130, 180` — only these two Window.lua sites still reach for the vendored applier.
- **R-12 · low · `MightiePack/Window/ForagerTab.lua:313` (`local lw = 92`), `Window.lua:1077` (`T.space.md + 2`), `Window/HearthTab.lua:413` (`34`), `Window/HearthTab.lua:278` (`-T.space.xs - 2`) — residual off-grid literals.**
  detail: 92 is not a multiple of the 8 px grid; the others are `+2`/`−2` fudges beside a token. Small, but they are exactly what Hark-A-12/Qwen-V2 asked to be tokenised, and the guard doesn't check geometry.
- **R-13 · low · `MightiePack/Theme.lua:1059-1066` — the `T.MediaPath` doc block is written twice, identically.**
  detail: lines 1059-1062 and 1063-1066 are the same four lines; harmless, but it is the kind of duplicate a design pass should not leave in the one vocabulary file.
- **R-14 · low · `MightiePack/Modules/OnTheGrind/Window.lua` (no opener in the window chrome), `Window.lua:96-110` (no sidebar entry), `Core.lua:1024-1037` (`/mp` help lists no On the Grind command) — On the Grind has no open control inside the pack window.**
  detail: it opens only by `/otg` (`Core.lua:380`, `OnTheGrind/Core.lua:1083`) or the Forager page's header checkbox (`ForagerTab.lua:305-327, 711-726`). Pack Settings does list it as a module row (data-driven from `pkg.moduleOrder`, `Options.lua:205-211, 248-346`) but the row is a checkbox with no Open button — ticking it on opens nothing. Player friction: a player who turns it on from Pack Settings has no visible next step.

### CARRIED — re-verified at `b986854`, still open (status word in the log is stale only where noted)

- **R-15 · medium · `Theme.lua:552, 629-640` — CARRIED (Hark-A-07): the window frame's primary border art is still the legacy `UI-DialogBox-Border` (file ID 131072), used whenever the probe resolves.**
- **R-16 · medium · `Theme.lua:49, 250, 306` + `Modules/Touchstone/Constants.lua:62` — CARRIED (Hark-A-10): three competing "primary text" creams remain — brand `text #EAE5DA (0.918,0.898,0.855)`, ledger `text #EDE3CB (0.929,0.890,0.796)`, `hearthCream #F8E7BF (0.973,0.906,0.749)`.**
- **R-17 · medium · `Theme.lua:410-411` (`windowW/H = 960/640`), `Window.lua:80-81` — CARRIED (Bruce-V1 / Hark-A-16 / Hark-N-07): no scale control on the pack window; Touchstone's own `StatForgeDB.ui.scale` still applies to the hosted body only.**
- **R-18 · low · `Window.lua:719-731, 734-759` — CARRIED (Hark-A-13): crest anchored `TOPLEFT -22, 18` and plaque `CENTER TOP 0, 2` hang outside the clamped rect. UNVERIFIED in game.**
- **R-19 · low · `Window.lua:748` (plaque "MightiePack") vs `:891` (sidebar title) — CARRIED (Hark-A-14): brand name drawn twice, ~100 px apart.**
- **R-20 · low · `Window/GearRadarTab.lua:458` + `:552-573` — CARRIED (Hark-A-17): slot cards are `Button`-kind with hover paint and no `OnClick` — still a dead affordance.**
- **R-21 · low · `Options.lua:196-802` — CARRIED (Hark-A-19): Pack Settings still has no scroll frame. Arithmetic at this commit: content reaches ≈472 px against a ≈608 px host, so it fits today; the footer is anchored to the panel bottom (`:783-788`), so the next two rows collide with it.**
- **R-22 · low · `Window/ForagerTab.lua:357-372` — CARRIED (Qwen-V14): both `C.Corners` and `T.FiligreeCorners` are still applied to both Forager panels. UNVERIFIED in game whether it reads as layered trim or mud.**
- **R-23 · low · `Window/GearRadarTab.lua:393-409` — CARRIED (Qwen-V15): the Stat Focus strip still bounds only the trailing run (`focusHelp`); `focusPre` and `focusSeek` have no right clamp. UNVERIFIED in game.**
- **R-24 · low · `Window/HearthTab.lua:18-23`, `Window/GearRadarTab.lua:27-34, 40-43`, `OnTheGrind/Window.lua:30-46` — CARRIED (Hark-A-12 / Qwen-V2): file-local geometry constants and magic offsets remain unguarded by the spec.**
- **R-25 · low · `Modules/Touchstone/UpgradesTab.lua:1405-1410`, `LogTab.lua:577-586` [vendored — patch-lane] — CARRIED (Bruce-V4 / Hark-A-18 remainder): the two vendored lists are plain viewports with wheel handlers and no scroll cue; the pack-owned lists now use `T.ScrollList`'s cue.**
- **R-26 · low · `Window/ForagerTab.lua:45` (`ROW_H = 18`) — CARRIED (Bruce-V6): the 18 px row is a recorded in-game density decision; for the record only.**
- **R-27 · low · `Window.lua:475, 566, 1525` etc. — CARRIED (Bruce-V7): strata still re-asserted at multiple sites (fill BACKGROUND, body MEDIUM, chrome DIALOG, close +20, menus FULLSCREEN_DIALOG).**

### Verified fixed in code — log status stale (do not re-file; the log's "open" rows are behind the code)

`Hark-A-01` (`T.Checkbox`, `Theme.lua:1373`, used in `Options.lua:254, 526, 561, 596` and Forager/OnTheGrind), `Hark-A-02` (`T.Dropdown`, `Theme.lua:1587`), `Hark-A-03`/`Hark-A-18` pack half (`T.ScrollList`, `Theme.lua:1842`, used `ForagerTab.lua:421, 507`, `GearRadarTab.lua:438`), `Hark-A-04` (`T.Bar`, `Theme.lua:1468`, used `HearthTab.lua:236, 341`), `Hark-A-05` (`T.EditBox` `:1530`, `T.Tooltip` `:1807`), `Hark-A-11` / `Bruce-V5` (`T.HeadingFont` + `T.PageHeader`; residual is R-11), `Bruce-V4` pack half, `Bruce-P4` (`pkg.WatchEvents` now used by GearRadar, Hearth, Caster, Healer, Physical, Tank, Threat, BestSetView — 17 call sites, 0 hand-rolled event frames left in those files), `Qwen-V10` (`Options.lua` no longer calls raw `CreateFrame`), `Qwen-V13` (`TouchstoneTab.lua:79-110` centralises the page-switch hides), `Hark-A-20` (`Core.lua:1024-1037` matches the dispatcher's live commands).

**PROGRESS — sections done: 1, 2 · next: 5 · commit: b98685478b0d24ec07cccb50a0ba42a8bda9c1d8**

---

## 5. Combat & performance risks

### New findings

- **R-29 · medium · `MightiePack/Modules/Window/BestSetView.lua:459-482` + `Modules/Models/BestSet.lua:3373-3550` — "Find best set" runs the whole bag scan and the beam search synchronously on the click, with no busy state, no budget and no yield, and the tooltip-line cache is local to the call.**
  detail: `BSV.RunSearch` → `BS.SearchLive` reads 18 worn slots, walks every non-bank bag slot (`BestSet.lua:3484-3530`), calls `C_TooltipInfo.GetHyperlink` per candidate (40-line parse each, `readItemLinesLive` `:3293-3326`) and then `BS.FindBestSet` (beam width 16, `BEST_SET.DEFAULT_BEAM_WIDTH` at `:16`, staged beam + whole-set gate at `:2860-2990`). `lineCache` is created inside `SearchLive` so a second click re-parses everything; the only guard is `inCombat()`. Combat safety is fine (refuses in combat); the risk is a UI hitch on click, and a double-click running the search twice. **Cost UNVERIFIED** — probe: wrap the click with `debugprofilestop()` on a level-49+ character with 4 full bags. Fix: busy flag + `C_Timer.After(0, …)` so the button paints its disabled state first, and hoist the tooltip cache to module scope with an epoch invalidation.
- **R-30 · low · `MightiePack/Modules/OnTheGrind/Window.lua:661-671, 775` — the On the Grind window refreshes itself on a permanent 2 Hz `OnUpdate` while shown (full text/row rewrite with no dirty check).**
  detail: `onUpdate` accumulates `dt`, and every 0.5 s calls `W.Refresh()` (`:573-658`) which rebuilds money strings, iterates all 10 row frames and calls `O.ViewRows`; no change detection. Hidden frames don't tick, so the idle cost when closed is nil. Low: set a dirty flag on loot/money events or drop to 1 s.

### CARRIED (vendored — patch-lane) and still open

- **R-31 · medium · `Modules/Touchstone/ChestAdvisor/ChestAdvisor.lua:10608` (`ChestAdvisor.scan`, bag walk from `:10811`) [vendored — patch-lane] — CARRIED (Bruce-P3): `scan()` is still a multi-hundred-call burst over all containers; debounced, not budgeted.**
- **R-32 · low · `Modules/XpOverlay/Core.lua:534, 543` — CARRIED (Hark-A-26, UNVERIFIED): questID passed as the second argument to `GetQuestLogChoiceInfo/GetQuestLogRewardInfo`; needs an in-game probe on Forever.**
- **R-33 · low · `Modules/Forager/Core.lua:696-700, 827-845` — CARRIED (Hark-A-27, UNVERIFIED): child Button + `_fgButton` key attached to Blizzard's pooled profession reagent slots.**

### Clean bills — checked this pass, result is a result

- **No combat-log use:** `COMBAT_LOG_EVENT` = 0 hits, pack and vendored.
- **No addon comms:** `SendAddonMessage` = 0, `C_ChatInfo` = 0 — Forever's "no addon chat in instances" rule is not touched.
- **No secure templates / protected frames:** `SecureActionButton` = 0, `SetAttribute` = 1 hit and it is a comment (`BugReport.lua:348`); frames are plain `Frame/Button/CheckButton/EditBox/ScrollFrame`, none protected.
- **Combat gates present:** `pkg.InCombat` (fail-closed) is the shared helper; `InCombatLockdown` 23 pack hits; secret screening via `issecretvalue` 37 pack hits (plus the vendored gate). Best-in-Bags refuses in combat (`BestSet.lua:3377-3381`), the dropdown's `SetPropagateKeyboardInput` is explicitly combat-skipped (`Theme.lua:1654-1665`), XpOverlay defers a `/reload`-in-combat request.
- **Bounded / gated `OnUpdate`:** HearthTab's drag spin installs on mouse-down and clears on up/hide (`HearthTab.lua:98-131`); GearRadar/Hearth debounce fallbacks clear themselves (`GearRadar/Core.lua:637-645`, `Hearth/Core.lua:551-560`); XpOverlay's driver installs only while the feature is on (`XpOverlay/Core.lua:1112-1120`); Marks' driver clears at zero arrows (vendored, `Marks.lua:218-227`).
- **Event coalescing:** `pkg.WatchEvents` (`Core.lua:157-190`) + `C_Timer.After` debounce with a latch that clears on scheduling failure (M3/M10/C08 patterns) across 8 files.
- **Frame creation is not done mid-combat by design** except the Best-in-Bags panel build (`BestSetView.lua:530-639`), which creates plain (unprotected) frames on first render — legal in combat, but it is a frame-creation burst if it ever fires in combat; not a taint risk.
- **Vendored pin verified:** COPY 4 / PATCH 12 at the pin, exit 0.

**PROGRESS — sections done: 1, 2, 5 · next: 3 · commit: b98685478b0d24ec07cccb50a0ba42a8bda9c1d8**

---

## 3. Visual overhaul plan

**Verdict: EVOLVE — keep the kit and the craft palette; do not replace.** The palette, the token system, the 8 px grid and the widget kit are coherent and already do the job (all 20 pack pages paint through `T.R`). What remains is *drift*: one unguarded file, three competing creams, one legacy border art, and leftovers the guard can't see. A redesign would touch 38 files to fix three defects.

All proposals route through `Theme.lua` — no per-file values.

| Proposal | Closes | Exact values |
|---|---|---|
| Add `Modules/Window/BestSetView.lua` to `WINDOW_FILES` (`tests/theme_tokens_spec.lua:120-140`) and add a tree-enumerating leg: every `MightiePack/**/*.lua` that calls `CreateFrame`/`T.NewFrame`/`SetTextColor` must be either in the list or in an explicit exempt map (Theme.lua, vendored) | R-09 | list change + one loop over `io.popen`-free directory walk (the spec already does `io.open` only — use a checked-in file list generated by `tools/`) |
| In `BestSetView.lua`: delete the local fallback palette (`:20-28`) and read `T.R("accent")`, `T.R("text")`, … via `MightiePackTheme` (already referenced at `:53`); replace `:548` with `T.R("danger")`; replace `:564` with `T.R("danger")`; replace the two raw `CreateFrame` calls with `T.NewFrame`/`T.Panel` | R-09 | no new colours — all six tokens already exist (`T.pack.*`, `T.craftPalette.*`) |
| Give the Best-in-Bags panel a row cap + tail line (or wrap in `T.ScrollList`) | R-10 | cap 6 rows, `+N more upgrades` line in `small`/`textMuted`, `ROW_H = 56`, `ROW_GAP = 6` unchanged |
| Heading serif for brand title and plaque: call `T.HeadingFont` first, keep the vendored applier only as fallback | R-11 | `EBGaramond-SemiBold.ttf` at `size + 2` (the kit's existing rule, `Theme.lua:374`) |
| Retire the legacy dialog border as **primary** frame art: make `frameBorder` `{ primary = 137057, backup = 131072, edge = 16 }` (swap primary/backup — the tooltip border is already the card-border choice at `:570`) | R-15 | `T.art.frameBorder` at `Theme.lua:552`; ring `panel-edge.tga` (`T.size.artCorner = 24`) remains the non-resolving fallback |
| One primary text cream: set brand `text` to the ledger's `#EDE3CB (0.929, 0.890, 0.796)` and keep `hearthCream #F8E7BF` only for headings/active nav; delete the third value's role | R-16 | `Theme.fallback.text` / `Constants.lua:62` (vendored — the brand table migrates upstream; file the change as patch-lane) |
| Retire the dead tokens | R-08 | delete `T.inset.panel`, remove `T.list.{gutter,mark,nameGapX,rule}` and `T.size.{verdictGutter,rowRule}`; extend `theme_tokens_spec`'s V8 leg to keep them out |
| Tokenise the last off-grid literals | R-12 | add `T.size.foragerOtgFallbackW = 96` (or compute from the label's measured width only), replace `+2`/`−2` with `T.space.hair * 2` or `T.space.xs` |
| Textures (unchanged, for the record) | — | pack Media: `wood-tile.tga`, `leather-tile.tga`, `filigree-corner.tga`, `plaque-bg.tga`, `nav-sep.tga`, `crest.tga`, `hearth-scene.tga`, `bar-fill.tga`; client art by file ID only: 137057 (tooltip border), 131072 (dialog border fallback), 136430 (medallion ring); `WHITE8X8` for flat fills |
| Fonts (unchanged) | — | `GameFontNormalLarge` display, `GameFontNormal` body/heading, `GameFontNormalSmall` small, `GameFontHighlightSmall` hint, `GameFontDisableSmall` quiet; `EBGaramond-SemiBold.ttf` headings only |
| Spacing rule | — | `T.space` grid 8 (`hair 1, xs 4, sm 8, md 16, lg 24, xl 32`); every new offset a token or a sum of tokens |

**PROGRESS — sections done: 1, 2, 5, 3 · next: 4 · commit: b98685478b0d24ec07cccb50a0ba42a8bda9c1d8**

---

## 4. Blind-spot feature ideation

### What the addon already has (so it is not pitched back)

Home page (portrait, XP+turn-in bar, 4 tiles, professions, co-pilot suggestions) · Gear Radar (4 clickable filter tiles, Stat Focus strip + tooltip, scroll list with per-row Farm button) · Forager Lookup (80-row scroll list, answer panel with scroll, clickable zone rows → map/pin, Show on map, On the Grind toggle) · Touchstone Upgrades (verdict tiles **that already filter on click** — `UpgradesTab.lua:821-856`, per-row Equip buttons, Best in Bags view, weights/spirit notes) · Log · Touchstone Settings · Pack Settings (module rows, 3 feature toggles, Off-spec, Gear for, bug/idea, footer) · Spirit calibration (`/mp cal`) · AH tooltips · off-spec tooltip line with margin · quest-reward and loot-roll pills · XP overlay · On the Grind window (value, g/h, item/currency, Detail/Summary toggle, price source, quality filter, resize, collapse, session history **saved**) · On the Grind history store (`OnTheGrindDB`, `OnTheGrind/Core.lua:130, 523-720`) · `/mp home|radar|cal|source|offspec|texcheck|bug|idea|status`, `/otg`, `/up` family · bug/idea copy popups · `/mp texcheck` art report.

### New features (verified absent at this commit)

1. **On the Grind session history viewer.** Absence: `history` appears **once** in `Modules/OnTheGrind/Window.lua:284` (a tooltip saying "Saves this session to history") — no list, no button, no `O.History()` read in the window; `O.History()` reads/writes exist only in `Modules/OnTheGrind/Core.lua:130-140, 523-720`. Friction: every finished session is kept and unreachable — the only way to see it is a `/dump` of the SavedVariable.
2. **Best-in-Bags "Equip all".** Absence: `equip all|equipall` = **0 hits** tree-wide; `BestSetView.lua:228-237` wires only a per-row Equip. Friction: a 5-slot proposal is five clicks, each one re-rendering the panel into the stale state (`BSV.MarkStale`, `:504-514`), so the second click is already on a stale proposal.
3. **On the Grind "Copy session summary".** Absence: `copy|clipboard|export` in `Modules/OnTheGrind/` matches only internal deep-copy helpers (`Core.lua:524-554`). Friction: a farmer cannot share a session (gold, g/h, top items) with a guild or Discord; the pack already owns the copy-popup machinery (`BugReport.lua:352-643`).
4. **An Open control for On the Grind where it is switched on.** Absence: `OnTheGrind` = **0 hits** in `Options.lua` and `Window.lua`; the module row is a checkbox (`Options.lua:244-346`); the window only opens via `/otg` or the Forager header checkbox (`ForagerTab.lua:305-327, 711-726`). Friction: enabling it in Pack Settings produces no visible next step (see R-14).
5. **"What's new" / version notes after an update.** Absence: `what's new|whatsnew|changelog` = **0 hits** in `MightiePack/**/*.lua`. Friction: this pack ships several times a week (v0.4.27→v0.4.36 in three days); players see behaviour change (verdicts move, ladders re-order) with no in-client explanation. The footer already carries version + interface (`Options.lua:756-789`) — one line or a small popup tied to a saved last-seen version would do it.

### Already open in the log — CARRIED, not new (re-verified still absent at this commit)

Forager text search/filter on the 64-material Lookup list (`EditBox|search|filter` = 0 hits in `ForagerTab.lua`) — Bruce-F-B · keybinding to toggle the window (no `Bindings.xml`, `BINDINGS` 0 hits) — Bruce-F-D / Hark-N-04 · right-click context menus on rows (`RightButton` = 0 hits in pack code) — Bruce-F-H / Hark-N-02 / Qwen-F-D · shift-click chat linking (`ChatEdit_InsertLink` = 0 in pack) — Hark-N-02 / Qwen-F-E · slash autocomplete (`autocomplete|AutoComplete` = 0) — Bruce-F-I / Qwen-F-A · optional upgrade-toast sound (`PlaySound` = 0) — Bruce-F-E · durability/repair warning (`GetInventoryItemDurability` = 0) — Hark-N-03 · XP-per-hour / time-to-level (no such feature in `XpOverlay`/`Hearth`) — Hark-N-05 · Forager lines on item tooltips (`OnTooltipSetItem` only in `Modules/OffSpec/Core.lua:640`) — Hark-N-06 · pack-owned launcher / minimap / AddonCompartment (TOC has no `AddonCompartmentFunc`; `Minimap` in pack code only in comments) — Hark-N-01 / Qwen-F-B · window scale slider — Bruce-V1 / Hark-N-07 · per-spec pack settings memory (`perSpec|bySpec` = 0) — Qwen-F-G · sortable list columns — Bruce-F-C / Qwen-F-C · Forager favourites/recents (no such key: `favourite|recent` hits only TSM `DBRecent` and comments) — Bruce-F-G · auto-hide window/overlays in combat (`autohide|hideInCombat` = 0) — Bruce-F-A / Qwen-F-F · Pack Settings toggles for GearRadar / Hearth / Sources (**3 of 6** feature rows now have toggles — XpOverlay, LootRoll, QuestRewards, `Options.lua:507-619`; GearRadar, Hearth and Sources still have none) — Bruce-F-F, partially done.

**PROGRESS — sections done: 1, 2, 5, 3, 4 · next: 6 · commit: b98685478b0d24ec07cccb50a0ba42a8bda9c1d8**

---

## 6. Prioritized roadmap & what to skip

### Fixes — critical

None. (0 criticals; nothing breaks shipped behaviour at this commit.)

### Fixes — medium (Quick Wins first)

| Order | ID | Item | Effort |
|---|---|---|---|
| 1 | R-09 | BestSetView guard hole + 3 literal sites + fallback palette → tokens; add file to `WINDOW_FILES` and a tree-enumerating guard leg | quick win (one spec list + 3 edits) |
| 2 | R-11 | Brand title + plaque use `T.HeadingFont` first | quick win (2 sites) |
| 3 | R-10 | Best-in-Bags panel: row cap + "+N more" or `T.ScrollList` | small |
| 4 | R-29 | Find-best-set busy flag, deferred run, hoisted tooltip cache | small |
| 5 | R-15 | `frameBorder` primary → 137057 (tooltip border), 131072 backup | quick win (1 token) |
| 6 | R-16 | One primary text cream (brand `text` → `#EDE3CB`); patch-lane for `Constants.lua` | small (needs a Touchstone patch) |

### Fixes — low (Quick Wins first)

| Order | ID | Item | Effort |
|---|---|---|---|
| 7 | R-13 | Delete duplicated `T.MediaPath` doc block (`Theme.lua:1059-1066`) | quick win |
| 8 | R-08 | Retire the 7 dead tokens + extend the V8 guard leg | quick win |
| 9 | R-12 | Tokenise the four off-grid literals | quick win |
| 10 | R-14 | Open button for On the Grind on its Pack Settings row (or a sidebar entry) | small |
| 11 | R-30 | On the Grind: dirty flag or 1 s tick instead of 2 Hz `Refresh` | quick win |
| 12 | R-18 / R-19 / R-20 / R-21 / R-22 / R-23 / R-24 / R-27 | carried visual lows — pick individually (crest clip, name twice, dead radar cards, Options scroll, Forager double corners, focus clamp, file-local geometry, strata) | mixed |
| 13 | R-25 / R-31 | vendored scroll cue + scan budget — **patch-lane only** | vendor |

### Improvements — by player gain, biggest first (Quick Wins first inside)

| Order | ID / source | Improvement |
|---|---|---|
| 1 | P1 (new, = 4-1) | On the Grind session history viewer (data already stored) |
| 2 | P2 (new, = 4-2) | Best-in-Bags "Equip all" |
| 3 | P3 (CARRIED Bruce-F-B) | Forager text search/filter on the Lookup list |
| 4 | P4 (CARRIED Bruce-F-D / Hark-N-04) | Keybinding to toggle the pack window (needs a `Bindings.xml` in the TOC) |
| 5 | P5 (CARRIED Hark-N-01 / Qwen-F-B) | Pack-owned launcher: `AddonCompartmentFunc` + optional minimap button (probe `AddonCompartmentFrame` on 16001 first) |
| 6 | P6 (CARRIED Hark-N-02 / Bruce-F-H / Qwen-F-D, F-E) | Right-click context menus + shift-click chat linking on pack rows (also resolves R-20) |
| 7 | P7 (CARRIED Hark-N-03) | Durability warning on Home + Gear Radar (probe secret-read in combat first) |
| 8 | P8 (new, = 4-3) | On the Grind "Copy session summary" (reuse the copy popup) |
| 9 | P9 (CARRIED Hark-N-05) | XP/hour and time-to-level on Home + XP overlay tooltip |
| 10 | P10 (CARRIED Bruce-V1 / Hark-N-07) | Pack window scale slider (0.8–1.2) + pin hosted body to 1.0 in the same change |
| 11 | P11 (CARRIED Bruce-F-I / Qwen-F-A) | `/mp` + `/up` slash subcommand completion (probe autocomplete support first) |
| 12 | P12 (new, = 4-5) | "What's new" version notes in the window |
| 13 | P13 (CARRIED Hark-N-06) | Forager lines on item tooltips (herbs, ore, cloth, leather) |
| 14 | P14 (CARRIED Bruce-F-E) | Optional upgrade-toast sound, default OFF |
| 15 | P15 (CARRIED Qwen-F-G) | Per-spec pack settings memory (add-only inside `MightiePackDB`) |
| 16 | P16 (CARRIED Bruce-F-C / Qwen-F-C) | Sortable list columns (Upgrades, Log — patch-lane half; Gear Radar pack half) |
| 17 | P17 (CARRIED Bruce-F-G) | Forager favourites + recents pinned at the top |
| 18 | P18 (CARRIED Bruce-F-A / Qwen-F-F) | Auto-hide in combat/instances, opt-in default OFF |
| 19 | P19 (CARRIED Bruce-F-F remainder) | Pack Settings toggles for GearRadar, Hearth, Sources |
| 20 | P20 (CARRIED Qwen-V2 geometry) | Move the remaining file-local geometry into `T.size` (the R-24 remainder) |

### What to skip

- Any UI reskin / re-theme (the **Calm UI reskin is parked by the owner** — do not propose it) and any new visual language: the craft palette + kit are coherent; churn would touch 38 files for three defects.
- Rebuilding the vendored UpgradesTab/LogTab lists directly (patch-lane at best), or any direct edit under `MightiePack/Modules/Touchstone/`.
- A draggable custom scrollbar on top of `T.ScrollList` (R-02) unless a pick explicitly asks — wheel + painted cue is enough for 17-slot / 80-row lists.
- A slider widget (R-01) unless the window-scale pick (P10) is approved.
- Sortable columns as a *first* improvement (P16) — the lists are short and verdict-first order is the product.
- Onboarding wizards, 3D/crest additions on Home, per-frame `OnUpdate` animation, or reviving the retired Blizzard art IDs (the Dec 5, 2026 owner rulings in `Theme.lua:539-548`).
- Any new library (LibStub/LibDBIcon/AceGUI) — the pack is deliberately library-free; hand-roll the minimap button if P5 is picked.
- Re-litigating the parked Forager map route (PR #374) or the Rogue / Priest / Fury rulings in the baseline.

### Approval pick-list (one line each — approve by ID)

- **R-09** — BestSetView literal guard + tokens (medium)
- **R-11** — heading serif via `T.HeadingFont` on title/plaque (medium)
- **R-10** — Best-in-Bags panel row cap / scroll (medium)
- **R-29** — Find-best-set busy/defer/cache (medium)
- **R-15** — frame border primary → 137057 (medium)
- **R-16** — one primary text cream (medium, patch-lane half)
- **R-13** — delete duplicated doc block (low)
- **R-08** — retire 7 dead tokens + guard (low)
- **R-12** — tokenise 4 off-grid literals (low)
- **R-14** — Open control for On the Grind (low)
- **R-30** — On the Grind refresh dirty flag (low)
- **R-18** — crest/plaque clamp (carried low, UNVERIFIED)
- **R-19** — brand name once (carried low)
- **R-20** — Gear Radar dead cards (carried low; folds into P6 or drop hover)
- **R-21** — Options scroll frame (carried low)
- **R-22** — Forager double corners (carried low, UNVERIFIED)
- **R-23** — Stat Focus clamp (carried low, UNVERIFIED)
- **R-24** — file-local geometry → tokens (carried low; = P20)
- **R-27** — strata re-assertion cleanup (carried low)
- **R-25** — vendored scroll cue [patch-lane] (carried low)
- **R-31** — vendored scan budget [patch-lane] (carried medium)
- **P1** — On the Grind history viewer (new)
- **P2** — Best-in-Bags Equip all (new)
- **P3** — Forager search/filter (carried)
- **P4** — window toggle keybinding (carried)
- **P5** — pack launcher / minimap button (carried)
- **P6** — context menus + shift-click linking (carried)
- **P7** — durability warning (carried)
- **P8** — On the Grind copy session summary (new)
- **P9** — XP/hour on Home + overlay (carried)
- **P10** — window scale slider (carried)
- **P11** — slash autocomplete (carried)
- **P12** — What's new notes (new)
- **P13** — Forager item tooltips (carried)
- **P14** — upgrade-toast sound, default OFF (carried)
- **P15** — per-spec settings memory (carried)
- **P16** — sortable columns (carried)
- **P17** — Forager favourites/recents (carried)
- **P18** — auto-hide in combat, default OFF (carried)
- **P19** — GearRadar/Hearth/Sources toggles (carried)
- **P20** — geometry tokens (carried; with R-24)

---

## What I could not verify

- **In-game behaviour of anything:** R-10 (overflow at 8+ swaps), R-18/R-22/R-23 (overlap/clipping), R-16 (how the three creams read on the real UI), R-29 (actual search cost) — each needs a live 16001 client probe named in its finding.
- **Fork API facts** the log still carries as UNVERIFIED and I could not settle from source: `GetQuestLogChoiceInfo/GetQuestLogRewardInfo` questID argument (Hark-A-26), pooled profession-slot button interactions (Hark-A-27), `AddonCompartmentFrame` / slash autocomplete / sound IDs on Forever (P5/P11/P14), `HandleModifiedItemClick` (P6), durability secret-in-combat (P7).
- **The one extra local spec failure** (`am1_tank_survival_spec` check J) is settled as *not a defect* only by CI being green at this SHA; I did not reproduce it under Linux Lua 5.1.5 here.
- Fresh-eyes note: I did not open any earlier audit report or Bruce's prompt-review notes — only the in-repo findings log and the pinned tree.

Not filed: nothing was appended to `docs/AUDIT_FINDINGS.md` (read-only, rule 2). This report is ready to append as a new section the moment you say so.

---

## 2026-12-24 — Ruth — b3d6121 (v0.4.38 + PR #405)

[Filing note by Bruce, Dec 24, 2026: the section below is Ruth's v3.1 audit report, filed verbatim at the owner's direction. One correction: her verdict line says "6 new lows" — the report files seven (V31-01…V31-07). All seven were verified in code by Bruce at the pin before filing.]

# MightiePack Audit — v3.1 @ b3d6121

Verdict: GO WITH NOTES (0 critical, 0 new mediums, 6 new lows, 3 carried mediums). The Dec 23 fixes landed and held: the literal-guard hole, the Best-in-Bags overflow, the synchronous search, and the heading-serif seam are all fixed in code. The new Calm UI is secret-screened and fail-closed. My GO is advice only — only your named word ships or merges anything. Read-only throughout: detached worktree at the pin, removed afterwards, shared checkout clean.

Report header

| Field | Value |
|---|---|
| Date | 2026-12-24 |
| Repo | github.com/jnickles85-bit/NodeTrail |
| Audit target | main @ b3d61214913af3f9a9459da76056946843e61f55 (v0.4.38 c3e45c70 + PR #405) — verified IN main; v0.4.38 tag ≠ target, audited the SHA as instructed |
| Client / .toc | MightiePack/MightiePack.toc:1 → Interface 16001 |
| Model | muse-glimmer-1.5:30b-1m |
| Agent | Ruth (fresh-eyes auditor; read-only) |
| Effort | xhigh requested by the handoff — not verifiable from here: profile config.yaml shows reasoning_effort: high and model.default: deepseek-v4.1-flash:1214-cloud, while the runtime model field shows muse-glimmer-1.5:30b-1m. Flagging rather than asserting. |
| Sections | 1, 2, 6, 3, 4, 5, 7, 8 — all completed, none skipped |
| Fresh eyes | Only the pinned tree and docs/AUDIT_FINDINGS.md (rule 1) were opened. Prior Ruth findings (v0.4.36, b986854) re-verified against code, not trusted. |
| Severity scale | critical / medium / low (handoff scale). IDs: V31-## new this round; carried items cite their prior ID. |
| Findings log | Not appended — report-only per standing rule 2. The section below is fileable verbatim if you approve. |

Gates reproduced at the pin (detached worktree, Lua 5.1.5 C:/Users/Player/tools/lua51/):

- python3 tools/sync_touchstone.py --verify-shipped → COPY 4 / PATCH 12, exit 0 — matches the stated baseline.
- luac5.1 -p on all 66 MightiePack/**/*.lua → clean.
- Spec suite, one process per file: 310 run, 7 failed — exactly the named Windows baseline: 6 POSIX-child specs (gen_leveling_guards, touchstone_class_spell, touchstone_healer_weapon, touchstone_leveling_lists, touchstone_talent_role, touchstone_tooltip_shift) + am1_tank_survival_spec (paladin snapshot). gh api …/commits/b3d6121…/check-runs shows CI lua completed/success at this exact SHA, so the 7 are environmental, not findings. (luacheck is CI-only; not run here.)
- TOC manifest (Python pass): 66 .lua listed = 66 on disk, 0 missing, 0 unlisted; 30 declared assets, 0 missing. 48 pack-owned + 18 vendored Touchstone files.
- AceGUI / LibDBIcon: 0 hits (rule 7). LibStub appears once, probed defensively in Modules/CalmUI/Fonts.lua:99 for optional LibSharedMedia — no hard dependency.

## 1. Intent Verification

| # | Contract | Result | Evidence |
|---|---|---|---|
| 1 | Verdicts, all 33 specs, refusals stay refusals | PASS | 33 profiles pinned by tests/all_class_golden_spec.lua:95 (passes); unknown-stat refusal at Verdict.lua:12488; proc/Use:/Weapon Skill channels at Verdict.lua:1386-1387, 2788, WeaponSkill suppression set :657 |
| 2 | No live-stat arithmetic in combat | PASS (note V31-03) | ChestAdvisor.lua:1237-1238, 3015-3016 secret screens; Calm UI screens every read (Nameplates.lua:40-47, 127-131; BuffAlerts.lua:278, 502-518); no UnitStat/UnitPower arithmetic in pack-owned non-vendored models outside the screened paths |
| 3 | Manual context; posture Balanced veto | PASS | No GetZoneText/IsInInstance context inference in pack modules; BestSet.lua:1886-1888 — balanced returns sPos and not tNeg; Threat.lua:3750 DEFAULT_POSTURE = "balanced" |
| 4 | Weapons incl. slot 18; healer wand dominance | PASS | ChestAdvisor.lua:655 INVTYPE_THROWN→18; Verdict.lua:13296-13302; tests/touchstone_healer_wand_dominance_spec.lua passes (exit 0) |
| 5 | Spirit: measured slope, healers only, drift 0.01, Bloom once | PASS | SpiritCal.lua:15 DRIFT_TOLERANCE = 0.01, MP5-reopen :599-613; Healer.lua:106 bloomPerSpirit = 1.0, exactly-one-Bloom ruling :617. Calibration prompt absence is correct per contract — not filed |
| 6 | Best in Bags: bags only, downside gate, busy/defer, 6 rows, worn enchants | PASS | Bank exclusion BestSet.lua:3489-3508; downside gate :3027-3028; BestSetView.lua:569-585 busy flag + C_Timer.After(0); MAX_SWAP_ROWS = 6 :36 + +N more upgrades :439; worn-enchant floor pinned by tests/best_set_engine_spec.lua:664-689 |
| 7 | AH: default frame only, verdict only, UNKNOWN not stored | PASS [vendored — patch-lane surface] | ChestAdvisor.lua:9065-9066 AuctionHouseFrame only; :9100 if row.verdict ~= "UNKNOWN" then store; no price reads in that path |
| 8 | Gear Radar: judge() margins, not a weight table | PASS with note (V31-01) | StatFocus.lua probes via model.judge (:430-455); fallback OrderFallback (:221) disclosed in the tooltip (GearRadarTab.lua:225-227) but not in the strip itself |
| 9 | Off-spec line directly under verdict, no trade-off line | PASS | OffSpec/Core.lua:558-588 inserts after the last verdict-carrying line; no trade-off emission found |
| 10 | Equip buttons: upgrade-only, one click, blocked = visible reason | PASS | UpgradesTab.lua:562-576 — non-UPGRADE rows get no button; equipBlockReason :435-451 returns reasons for bank/combat/noslot; note shown via equipNote |
| 11 | Quest rewards: mark only, never accept | PASS | QuestRewards/Core.lua:1-11, 157 — pills only, live toggle clears pills; no AcceptQuest/ChooseReward anywhere in pack code |
| 12 | Forager: remember spots, nearest Lookup, no routes | PASS | Forager/Core.lua:26 MAX_SPOTS = 12 per material/zone, dedupe :302-328; no MapOverlay/route code in Forager (PR #374 park stands — not filed) |
| 13 | OnTheGrind: own contract | PASS | Header contract OnTheGrind/Core.lua:1-22 (ledger only, integer copper, history to OnTheGrindDB); DEFAULTS :26-36; session/history code :523-720 present. Phase-2 kill tracking / gold alerts still unbuilt — contract itself calls them phase 2, so not a defect |
| 14 | Calm UI: opt-in OFF, colours, tracker fade, buff alerts fail-closed | PASS | Core.lua:232-235 CalmUI = false; Theme.lua:335-336 #F2D10D / #3898FF exact via tokens; ObjectiveTracker.lua:56-85 alpha-0 in combat; BuffAlerts.lua:494-518 returns "buffed" (no alert) on combat/secret — fail-closed |
| 15 | Defaults + Options control for every setting | PASS (note) | Core.lua:232-235 Touchstone/Forager/OnTheGrind ON, CalmUI OFF; CalmUI 7 subs all driven by SUB_ORDER checkboxes (CalmUITab.lua:200-260); /up role exception stands — no Options twin, not filed |
| 16 | Vendoring: generated tree, patch-lane, COPY 4 / PATCH 12 | PASS | Pin verified above. All vendored findings below tagged [vendored — patch-lane] |
| 17 | Error discipline; no latching guards | PASS with 2 findings (V31-04, V31-05) | ErrorHandler.lua:465-473 busy flag resets on all paths; BestSetView.lua:545 state.busy = false unconditional. Two latch-class spots in new Calm UI code — see §6 |

New findings — Section 1

V31-01 · low · MightiePack/Window/GearRadarTab.lua:180-190 — Stat Focus strip does not disclose when it is showing the class-order fallback instead of live judge() margins.
detail: StatFocus.Evaluate falls back to OrderFallback (source "order") when no live model applies or no live reading exists (StatFocus.lua:365-376, 432-446). The tooltip discloses this (GearRadarTab.lua:225-227: "Class stat order (live totals unavailable)"), but the always-visible strip paints identical "Seek:/Helpful:" text either way, so a player can read an order as if it were measured margins. Contract 8's "real judge() margins" reading is met on the live path; the fallback path is honest only on hover. Inference on impact: low — the fallback is a documented, labelled order, not fabricated margins.

V31-02 · low · MightiePack/Window/CalmUITab.lua:2 — stale comment: "6 independent sub-toggles" vs 7 in C.SUB_ORDER.
detail: Modules/CalmUI/Core.lua:9-16 lists fonts, tooltips, chat, targetDots, nameplates, objectiveTracker, buffAlerts. The tab builds checkboxes from SUB_ORDER (CalmUITab.lua:200), so behaviour is correct; the header comment is one behind. Documentation drift only — no behavioural effect.

PROGRESS — sections done: 1 · next: 2 · commit: b3d61214913af3f9a9459da76056946843e61f55

## 2. Current UI & Asset Inventory

Pack-owned shipping Lua: 48 files; vendored Touchstone: 18. No AceGUI, no LibStub/LibDBIcon dependency (one defensive LibStub probe, §header).

| Surface | File | Notes |
|---|---|---|
| Main window (960×640, DIALOG) | Window.lua | sidebar 200px, crest + plaque, UIPanelCloseButton, hosted Touchstone body |
| Home | Window/HearthTab.lua | PlayerModel, XP/turn-in bar, stat tiles, professions, co-pilot suggestions |
| Gear Radar | Window/GearRadarTab.lua | filter tiles, Stat Focus strip, slot-card list, per-card Farm button |
| Forager Lookup | Window/ForagerTab.lua | 80-row material list, answer panel, zone rows, Show on map |
| Touchstone host | Window/TouchstoneTab.lua | page switching (Upgrades/Log/Settings/…) |
| Calm UI settings | Window/CalmUITab.lua | master enable, 7 sub-toggles, 3 font slots |
| Best-in-Bags view | Modules/Window/BestSetView.lua | 6-row cap + tail line, busy/defer search (fixed) |
| Pack Settings | Options.lua | module rows, feature toggles (XpOverlay/LootRoll/QuestRewards), Off-spec, Gear-for |
| Bug/idea popups | BugReport.lua | copy popup via T.EditBox/T.Button |
| On the Grind window | Modules/OnTheGrind/Window.lua | 340px resizable floating window, 2 Hz refresh while running |
| Calm UI runtime | Modules/CalmUI/{Core,Chat,Fonts,Nameplates,ObjectiveTracker,Tooltips,TargetDots,BuffAlerts,Probe}.lua | secure-gated buff-alert pills, nameplate chrome, tracker fade |
| Vendored body | Modules/Touchstone/* | Upgrades list, Log, Settings, Diagnostics (has UIPanelScrollFrameTemplate), minimap button, toast |

Construct inventory (pack-owned, Touchstone/ excluded)

- CreateFrame raw: 60 sites (kit-mediated in most; CalmUITab builds raw CheckButtons — V31-07).
- Theme.lua publishes 40 T.* functions (kit unchanged in shape): NewFrame, Label, Text, TextShadow, SetFont, HeadingFont, FontPath, FillBackdrop, Fill, Panel, Rule, Swatch, Diamond, Bar, Button, Checkbox, Dropdown, EditBox, Tooltip, HideTooltip, ScrollList, PageHeader, IconFrame, Corners, FiligreeCorners, BandFill, Tile, R, Ledger, Craft, Dim, ClassColor, ArtFile/ArtApply/ArtFlat/ArtLoads/ArtReport + MediaPath.
- OnUpdate: 13 sites in 5 pack files (HearthTab drag, GearRadar/Hearth debounce fallbacks, XpOverlay gated, OnTheGrind 2 Hz while running). 0 in Calm UI — event- and C_Timer-driven.
- Animations / masks (pack): 0. Sliders: 0 (vendored OptionsTab only). HandleModifiedItemClick: 0. RightButton context menus (pack): 0 (one RegisterForDrag("RightButton") in BuffAlerts). No Bindings.xml, no BINDINGS.
- Assets: 30 declared, all present — 13 ChestAdvisor .tga, 4 fonts + 4 OFL, 8 pack Media/*.tga.
- Missing widgets — carried, re-verified still absent (all low): slider/numeric input (R-01), draggable scrollbar thumb — T.ScrollList thumb is paint-only (Theme.lua:1880+, no mouse handlers) (R-02), tab-strip widget (R-03), general context-menu widget (R-04), toast/banner helper (R-05), sortable-list header (R-06), hyperlink/shift-click helper in kit (R-07).

New finding — Section 2

V31-07 · low · MightiePack/Window/CalmUITab.lua:202-240 — Calm UI sub-toggles bypass the kit's T.Checkbox with a hand-rolled raw CheckButton + literal "[ ]" mark.
detail: every other toggle surface uses T.Checkbox (Options.lua, Forager, OnTheGrind); the newest settings page re-implements a checkbox with a text glyph mark and its own OnClick. It works, but it is a second checkbox language in the newest UI — exactly the split Hark-A-01 closed elsewhere. One-line fix class: build through T.Checkbox like the rest.

PROGRESS — sections done: 1, 2 · next: 6 · commit: b3d61214913af3f9a9459da76056946843e61f55

## 6. Combat & Performance Risks

New findings

V31-04 · low · MightiePack/Modules/CalmUI/BuffAlerts.lua:1282-1292 — BA.Enable() builds secure frames without a combat gate.
detail: Enable() calls ensureFrames() unconditionally; ensureFrames creates a SecureHandlerStateTemplate gate and SecureActionButtonTemplate pills (:1104, 983). The Refresh() path is combat-gated (:1128), but Enable() is reachable from the "Enable Calm UI" button (Window/CalmUITab.lua:173-181) with no inCombat() check. In combat, secure-template creation errors; C.EnableAll pcalls each sub (CalmUI/Core.lua:145), so the error is swallowed and pills simply don't build until the 5s ticker's out-of-combat Refresh self-heals. No taint (pcall), no user-visible error — but the failure is silent and the enable feels dead if clicked in combat. Fix: gate ensureFrames() on not inCombat() in Enable(), or defer via C_Timer.After + PLAYER_REGEN_ENABLED. UNVERIFIED in game that the client rejects the creation in combat on this fork — source-provable that the gate is missing.

V31-05 · low · MightiePack/Modules/CalmUI/BuffAlerts.lua:1204-1214 — scheduleRefresh() _pending latch if C_Timer.After fails.
detail: BA._pending = true is set before pcall(ct.After, 0.12, …) and cleared only inside the callback; the pcall result is not checked. If the timer call fails, _pending stays true and every later event-driven scheduleRefresh() returns early forever (event frame + ENCOUNTER_END etc.). The 5s ticker still calls Refresh() directly, so the feature degrades to 5s polling rather than dying — but this is exactly the latch class contract 17 names. Fix: capture the pcall result; clear _pending on failure.

V31-03 · low · MightiePack/Modules/CalmUI/Nameplates.lua:129-134 — secret UnitPowerMax defaults the mob to "caster".
detail: when pType == 0 but UnitPowerMax is secret/unavailable, state.isCaster = true unconditionally. The read itself is screened (not isSecret(pMax) guards the arithmetic at :131), so this is a classification guess on a secret value, not secret arithmetic — display-only colour (plateCaster #3898FF). In combat, a non-caster mana-less mob could briefly wear the caster blue. Low; the safe default would be isCaster = false (stock plate) when the verification read is secret.

V31-06 · low [vendored — patch-lane] · MightiePack/Modules/Touchstone/LogTab.lua:34-36, 43 and UpgradesTab.lua:56-57 — fractional font-size fallbacks (14.5 / 9.5 / 10.5) survive in the vendored files.
detail: T.list now carries integers (15 / 10 / 11 — Bruce-V9 fixed), but the vendored or fallbacks still carry the fractional values, used only if the token is missing. No behavioural effect today; a future token rename would silently reintroduce the shimmer Bruce-V9 removed. Patch-lane only.

Carried, re-verified still open

- R-31 · medium [vendored — patch-lane] — ChestAdvisor.scan() bag-wide burst, debounced not budgeted (ChestAdvisor.lua:10608+).
- R-32 · low, UNVERIFIED — XpOverlay/Core.lua:534, 543: questID as 2nd arg to GetQuestLogChoiceInfo/GetQuestLogRewardInfo; needs in-game probe.
- R-33 · low, UNVERIFIED — Forager/Core.lua:696-700: child Button on Blizzard's pooled profession reagent slots.

Clean bills — checked this pass

- No combat-log use (COMBAT_LOG_EVENT: 0), no addon comms (SendAddonMessage: 0), no absent APIs (GetMouseFocus, GetNumTalentTabs, GetTalentInfo, GetSpecialization, GetItemInfo: 0).
- Secure frames are used only where required (BuffAlerts click-to-cast) behind a RegisterStateDriver("[combat] hide; show") gate (BuffAlerts.lua:1104-1111); all SetAttribute sites are in that same module.
- Best-in-Bags busy flag is latch-proof: cleared unconditionally in runSearchNow (BestSetView.lua:545), second click is a no-op, combat refusal first (:563-569).
- Calm UI has zero OnUpdate; BuffAlerts refresh is event-debounced + a 5s ticker gated on not inCombat() (:1293-1302).
- OTG 2 Hz OnUpdate runs only while the window is shown and a session is running/paused (OnTheGrind/Window.lua:661-671) — R-30's dirty-flag improvement still applies, re-graded as an improvement, not a risk.
- Vendored pin COPY 4 / PATCH 12 verified; CI lua green at the pin.

PROGRESS — sections done: 1, 2, 6 · next: 3 · commit: b3d61214913af3f9a9459da76056946843e61f55

## 3. Visual & Layout Gaps

Positive first: literal-colour scan of all pack-owned files outside Theme.lua (fractional triples, #RRGGBB, 0x byte literals, SetTextColor/AddLine inline triples) returns zero hits — the tree-enumerating guard leg (tests/theme_tokens_spec.lua:226-331 + tests/fixtures/theme_guard_files.txt, generated by tools/gen_theme_guard_files.py) closed R-09 structurally, and Calm UI's 9 files + CalmUITab.lua are all in it. BestSetView's fallback palette and inline triples are gone.

Carried, re-verified at this commit

- Hark-A-07 / R-15 · medium · Theme.lua:590 — frameBorder.primary is still 131072 (UI-DialogBox-Border), with 137057 as backup. The file now documents a rationale ("edge file by design, tiles as a backdrop edge" :586-589), which weakens the original filing but does not settle whether it reads well on the live client. Owner decision, not a code defect I can prove from source.
- Hark-A-10 / R-16 · medium · Theme.lua:49, 265, 321 — three primary-text creams still live: #EAE5DA (brand), #EDE3CB (ledger), #F8E7BF (hearthCream). No code change since v0.4.36.
- Bruce-V1 / Hark-A-16 · improvement-tier — window still fixed 960×640 (Theme.lua:448-449), no SetScale on the pack window anywhere; hosted body keeps its own StatForgeDB.ui.scale.
- Hark-A-13 · low · Window.lua:726 — crest still anchored TOPLEFT -22, 18, outside the clamped rect. UNVERIFIED in game.
- Hark-A-14 · low · Window.lua:748 vs :891 — brand name still drawn twice.
- Hark-A-17 / R-20 · low · Window/GearRadarTab.lua:554-570 — slot cards still have hover paint + tooltip + Farm button but no card OnClick. Partially justified now (hover does something), still a dead click target. Low.
- Hark-A-19 / R-21 · low · Options.lua (878 lines, no ScrollList) — Pack Settings still has no scroll frame; content fits today, footer is bottom-anchored, next two rows collide.
- Qwen-V14 / R-22 · low · Window/ForagerTab.lua:355-370 — both C.Corners and T.FiligreeCorners still applied to both panels. UNVERIFIED in game.
- Qwen-V15 · low, partially improved · Window/GearRadarTab.lua:403-407 — focusHelp now has a RIGHT clamp; focusSeek is still word-wrap-off with no width bound, so a long spec name can squeeze focusHelp. UNVERIFIED in game.
- Hark-A-12 / Qwen-V2 · low — file-local geometry constants remain in HearthTab.lua, GearRadarTab.lua, OnTheGrind/Window.lua; guard still doesn't check geometry.
- Bruce-V7 / R-27 · low — strata still re-asserted at multiple sites in Window.lua.
- R-08 · low, now documented — T.inset.panel and T.list.{gutter,mark,rule,nameGapX} / T.size.{verdictGutter,rowRule} still have no consumer outside Theme, but Theme.lua:779-809 now documents why (V1 ledger metrics, kept as shared vocabulary). Downgrade to "retire or keep deliberately" — no behavioural effect.
- R-14 · low — On the Grind still has no open control in Pack Settings or the sidebar (Options.lua/Window.lua: 0 hits); only /otg or the Forager header checkbox.

Verified fixed since v0.4.36 (do not re-file): R-09 guard hole + BestSetView literals; R-10 6-row cap + tail line; R-29 busy/defer search; R-11 T.HeadingFont first on title/plaque (Window.lua:760, 908); R-13 duplicated doc block gone.

New: V31-02 (stale comment), V31-07 (raw CheckButton in CalmUITab).

PROGRESS — sections done: 1, 2, 6, 3 · next: 4 · commit: b3d61214913af3f9a9459da76056946843e61f55

## 4. Visual Overhaul Plan

Verdict: EVOLVE — keep the kit, the craft palette, and the token system; fix drift only. The evidence supports it: the token system now actually holds (zero literal colours outside Theme across 48 pack files, enforced by a tree-enumerating guard), the Calm UI suite is built on the same tokens, and every remaining defect is a leftover (three creams, one legacy border primary, one fixed size), not a broken language. A reskin would touch 48 files to move three numbers. The Calm UI park is lifted and shipped — this plan does not touch it except V31-07.

All proposals route through Theme.lua; none introduce per-file values.

| Proposal | Closes | Exact values |
|---|---|---|
| One primary text cream | Hark-A-10 / R-16 | Set brand text (Theme.lua:49) to ledger #EDE3CB (0.929, 0.890, 0.796); keep hearthCream #F8E7BF for headings/active nav only. Vendored Constants.lua:62 half is patch-lane |
| Frame border primary → tooltip border | Hark-A-07 / R-15 | T.art.frameBorder (Theme.lua:590): primary = 137057, backup = 131072, edge = 32 unchanged — same swap the card border already uses (:608). Only if Jeremy approves overriding the documented "by design" rationale |
| Pack window scale slider 0.8–1.2 | Bruce-V1 | New T.size.windowScale token, default 1.0, applied via SetScale on the pack window; pin hosted body StatForgeDB.ui.scale to 1.0 in the same change (the Hark-A-28 half). Needs the kit's first slider — build it as T.Slider (closes R-01) rather than a one-off |
| CalmUITab toggles through kit | V31-07 | Replace raw CheckButton + "[ ]" mark (CalmUITab.lua:202-240) with T.Checkbox |
| Crest/plaque inside clamped rect | Hark-A-13 / Hark-A-14 | Crest TOPLEFT 8, -8 (inside frame); draw "MightiePack" once (plaque) and make the sidebar title a group label, not the brand |
| Options scroll | Hark-A-19 | Wrap Pack Settings body in T.ScrollList; footer stays bottom-anchored |
| Forager corners: one system | Qwen-V14 | Drop C.Corners on the two Forager panels; keep T.FiligreeCorners (the Lodge skin) — decide in game with a screenshot, then delete the loser |
| Retire or document dead tokens | R-08 | Either delete T.inset.panel + ledger keys and extend the guard, or keep the current documentation and add a spec pin asserting they stay published — pick one; don't leave it ambiguous |

Textures/fonts/spacing stay as shipped: pack Media (8 files) via T.media/T.MediaPath; client art by file ID only (137057, 131072 fallback, 136430 medallion ring); EBGaramond-SemiBold.ttf headings, GameFont* body; T.space 8px grid (hair 1, xs 4, sm 8, md 16, lg 24, xl 32). No new art, no new library, no reskin.

PROGRESS — sections done: 1, 2, 6, 3, 4 · next: 5 · commit: b3d61214913af3f9a9459da76056946843e61f55

## 5. Blind-Spot Feature Ideation

Already shipped (not pitched back): Touchstone verdicts (33 specs, weapons incl. slot 18, healer wand dominance), Best-in-Bags (busy/defer, 6-row cap), AH verdict-only, Spirit calibration + Bloom, off-spec line, Equip buttons, quest-reward pills, LootRoll badges, XpOverlay, Gear Radar + Stat Focus, Forager (spots, unit tooltips, Show on map), On the Grind (history store, price sources, pause), Calm UI (7 subs: fonts/tooltips/chat/DoTs/nameplates/tracker/buff alerts), bug/idea copy popups, /mp texcheck. Carried from the log (not new): Forager search, keybinding, context menus + shift-click linking, toast sound, durability warning, XP/hour, Forager item tooltips, minimap/launcher, per-spec settings memory, sortable columns, favourites/recents, auto-hide, GearRadar/Hearth/Sources toggles, OTG history viewer, Equip-all, OTG copy summary, What's new, OTG Open control.

New features — verified absent at this commit

- Enchant/gem what-if. Absence: what.if|enchant.*preview|gem.*preview|suggest.*enchant = 0 hits. Friction: Best-in-Bags explicitly does not count new enchants/gems (the gain is a floor, BestSet.lua:19) — a player staring at a "Not an upgrade" often can't tell whether one enchant flips it. A tooltip line "with Enchant: … this becomes an Upgrade (+X)" reuses the existing floor logic, not new math.
- Per-spec gear sets (save / restore). Absence: gearSet|specSet|savedSet = 0 hits in pack code (only a comment that legacy gearSetups was retired, Touchstone/Core.lua:29). Friction: a two-spec character re-equips by hand every switch; the pack already knows every worn link and judges every swap. Save the worn set per spec, one-click restore out of combat (same guard shape as Equip buttons).
- Verdict digest ("what did I judge today?"). Absence: verdictHistory|recentVerdicts|verdictLog = 0 hits (one comment only). Friction: verdicts are ephemeral tooltip lines — the player can't revisit "that ring I saw in the AH yesterday" or see how often the engine refused. A session list (item, verdict, margin, when) in the Log tab would make the engine's honesty auditable by the player.
- On-the-Grind auto-pause on death. Absence: OTG registers only CHAT_MSG_LOOT, CHAT_MSG_MONEY, TRADE_SKILL_ITEM_CRAFTED_RESULT, PLAYER_LOGOUT (OnTheGrind/Core.lua:1073-1076); no PLAYER_DEAD/PLAYER_ALIVE. Friction: a wipe or corpse-run inflates gold/hour denominators with dead time; manual pause exists (:468) but nobody pauses mid-wipe. Auto-pause on death, auto-resume on respawn, with the pause shown in the window.
- Copy a verdict as text. Absence: no user-facing verdict copy/export path (36 hits for copy.*verdict|export are internal code-copy comments). Friction: players screenshot verdicts to argue with guildmates; a "Copy verdict" on the Upgrades row reusing the existing copy-popup machinery (BugReport.lua) would paste "Upgrade — healing +2.1% (deciding: Intellect)" as text. Distinct from carried shift-click item linking — this copies the judgement, not the item.

PROGRESS — sections done: 1, 2, 6, 3, 4, 5 · next: 7 · commit: b3d61214913af3f9a9459da76056946843e61f55

## 7. Prioritized Roadmap & What to Skip

Fixes — medium (Quick Wins first)

| Order | ID | Item | Effort |
|---|---|---|---|
| 1 | Hark-A-10 / R-16 | One primary text cream (brand text → #EDE3CB) | quick win (1 token + patch-lane half) |
| 2 | Hark-A-07 / R-15 | frameBorder.primary → 137057 (only if Jeremy overrules the documented rationale) | quick win (1 token) |
| 3 | V31-04 | Gate BA.Enable() secure-frame build on not inCombat() | quick win (1 check) |
| 4 | V31-05 | Check pcall(C_Timer.After) result in scheduleRefresh; clear _pending on failure | quick win (2 lines) |

Fixes — low (Quick Wins first)

| Order | ID | Item | Effort |
|---|---|---|---|
| 5 | V31-07 | CalmUITab toggles through T.Checkbox | quick win |
| 6 | V31-02 | CalmUITab header comment "6" → "7" sub-toggles | quick win |
| 7 | V31-03 | Secret UnitPowerMax → isCaster = false (stock plate), not caster-blue | quick win |
| 8 | V31-01 | Stat Focus strip: dim or suffix the line when source == "order" | quick win |
| 9 | V31-06 | Vendored fractional font fallbacks → integers [patch-lane] | quick win |
| 10 | Hark-A-13 / A-14 | Crest inside clamped rect; brand once | small |
| 11 | Hark-A-19 / R-21 | Pack Settings in T.ScrollList | small |
| 12 | Qwen-V14 / V15 | Forager: one corner system; bound focusSeek | small, in-game check |
| 13 | Hark-A-12 / Qwen-V2 | Remaining file-local geometry → T.size | small |
| 14 | R-08 | Retire dead tokens or pin them as deliberately published | quick win |
| 15 | R-14 | Open control for On the Grind in Pack Settings | small |
| 16 | R-02 / R-31 / R-32 / R-33 | Draggable scrollbar thumb; vendored scan budget; questID probe; pooled-slot probe | mixed (2 are in-game probes) |

Improvements — by player gain, biggest first

| Order | ID | Improvement |
|---|---|---|
| 1 | NEW F1 | Enchant/gem what-if on tooltips |
| 2 | NEW F2 | Per-spec gear sets (save/restore) |
| 3 | CARRIED P3 (Bruce-F-B) | Forager text search/filter |
| 4 | CARRIED P4 (Bruce-F-D) | Window-toggle keybinding (Bindings.xml) |
| 5 | CARRIED P5 (Hark-N-01) | Pack launcher: AddonCompartmentFunc + hand-rolled minimap button |
| 6 | CARRIED P6 (Hark-N-02) | Right-click menus + shift-click linking on pack rows |
| 7 | NEW F3 | Verdict digest (session list in Log) |
| 8 | CARRIED P7 (Hark-N-03) | Durability warning (probe secret-read first) |
| 9 | CARRIED P1 (v0.4.36 §4-1) | On the Grind history viewer |
| 10 | CARRIED P2 (v0.4.36 §4-2) | Best-in-Bags "Equip all" |
| 11 | NEW F4 | On the Grind auto-pause on death |
| 12 | NEW F5 | Copy a verdict as text |
| 13 | CARRIED P10 (Bruce-V1) | Window scale slider 0.8–1.2 + pin hosted body (builds T.Slider) |
| 14 | CARRIED P8 / P12 (v0.4.36) | OTG copy session summary; "What's new" notes |
| 15 | CARRIED P9, P13–P19 | XP/hour · Forager item tooltips · toast sound · per-spec settings memory · sortable columns · favourites/recents · auto-hide · GearRadar/Hearth/Sources toggles |

What to Skip

- Any reskin/re-theme or new visual language — the kit + tokens hold; Calm UI shipped and is the owner's choice.
- Direct edits under Modules/Touchstone/ (patch-lane only, always).
- Draggable custom scrollbar art on T.ScrollList unless a pick explicitly asks (painted cue + wheel is enough).
- A slider widget unless the scale pick (P10) is approved.
- Price-aware AH verdicts — contract 7 is verdict-only by design.
- Auto-pass on loot rolls — LootRoll is badge-only by guardrail 2; don't quietly weaken it.
- Sortable columns as a first improvement (short, verdict-first lists are the product).
- Forager map routes (parked, PR #374), Rogue/Priest/Fury rulings, onboarding wizards, per-frame OnUpdate animation, any new library.

Approval pick-list (one line each — approve by ID)

- F1 — one primary text cream (medium)
- F2 — frameBorder.primary → 137057 (medium; needs rationale overrule)
- F3 — gate BA.Enable() secure build on combat (medium)
- F4 — scheduleRefresh _pending latch fix (medium)
- F5 — CalmUITab toggles via T.Checkbox (low)
- F6 — CalmUITab "6" → "7" comment (low)
- F7 — secret UnitPowerMax → stock plate, not caster (low)
- F8 — Stat Focus strip marks order-fallback (low)
- F9 — vendored fractional font fallbacks [patch-lane] (low)
- F10 — crest clamp + brand once (low)
- F11 — Pack Settings scroll frame (low)
- F12 — Forager single corner system + focusSeek bound (low)
- F13 — file-local geometry → tokens (low)
- F14 — dead tokens: retire or pin (low)
- F15 — On the Grind Open control (low)
- F16 — enchant/gem what-if (new)
- F17 — per-spec gear sets (new)
- F18 — verdict digest (new)
- F19 — OTG auto-pause on death (new)
- F20 — copy verdict as text (new)
- F21 — Forager search/filter (carried)
- F22 — keybinding (carried)
- F23 — launcher / minimap button (carried)
- F24 — context menus + shift-click linking (carried)
- F25 — durability warning (carried)
- F26 — OTG history viewer (carried)
- F27 — Best-in-Bags Equip all (carried)
- F28 — window scale slider (carried)
- F29 — OTG copy summary + What's new (carried)
- F30 — XP/hour, Forager item tooltips, toast sound, per-spec memory, sortable, favourites, auto-hide, remaining toggles (carried bundle — pick individually)

PROGRESS — sections done: 1, 2, 6, 3, 4, 5, 7 · next: 8 · commit: b3d61214913af3f9a9459da76056946843e61f55

## 8. The Vision — 100x

Unconstrained by design. None of this needs the audit's evidence to be true.

The spec oracle. Today Touchstone judges gear for your spec. The authority models (Physical/Tank/Caster/Healer) are pure functions of (stats, worn, spec) — nothing stops them judging for any of the 33 specs. Player gets: "this ring is an Upgrade for my Ret, a downgrade for my Prot, and a sidegrade for my Feral — here's the deciding term for each." Alt planning, gear sharing between specs, and "what spec would this gear actually suit?" become one hover away. Grows out of StatFocus's probe machinery.

The verdict memory. Every judgement the engine ever makes, stored: item, verdict, margin, deciding term, character, spec, date. Player gets a gear-history time machine — "I passed on this trinket in March; it was an Upgrade then and still is" — and the engine becomes auditable by its own user. Everything today is ephemeral; the memory makes the promise "trustworthy verdicts" checkable over time. Entirely new.

The living stat budget. Replace "Seek: Strength, Agility" with a budget: "You have 1,240 points of value left before Agility caps; this piece spends 300 of it, that one 900." The models already compute margins and caps; a budget turns a list into a plan. Grows out of StatFocus + cap logic.

Loot as a group problem, solved locally. A dungeon group with four players all rolling on the same sword: the pack simulates each roller's verdict locally (no addon comms — Forever forbids them in instances) and suggests who should win, from the verdicts each player would get. No messages, no coordination channel — just a local "you'd gain +2.1%, your tank would gain −0.4%" whisper to yourself. Grows out of LootRoll's badges.

The grind economy. Forager knows where things grow; On the Grind knows what drops are worth. Merge them: "Fungalwood is worth 4.2g/h here vs 2.1g/h at the last node — the market moved." A personal, data-driven gathering economy instead of a static zone list. Grows out of both modules' stores.

Pre-pull prep as a checklist, not a guess. Calm UI's buff alerts already know what's missing. Extend the idea: before a boss pull, a card lists "Mark of the Wild missing — 3 of 5 need it; Blessing: Might (you last cast Might)" and click-to-cast from one place. The player enters combat already buffed, by design of the alert system rather than by memory.

The counterfactual deck. A "what if" sandbox: drag any bag item into a test slot and see the verdict against any hypothetical worn set — including gear you don't own yet. The engine already judges pairs; a deck of hypotheticals turns it from a shopping aid into a theorycrafting instrument.

Build first: the spec oracle (#1). It's the largest multiplier per line of code — the models are already pure and spec-parameterised, so the work is plumbing, not new game knowledge. It instantly makes the addon useful for every alt, every spec swap, and every "should I play this class?" question, and it forces the verdict-memory (#2) and budget (#3) into existence as natural follow-ons. The rest can wait; the oracle changes what the product is.

PROGRESS — sections done: 1, 2, 6, 3, 4, 5, 7, 8 · next: — (complete) · commit: b3d61214913af3f9a9459da76056946843e61f55

What I could not verify (in-game / client-only). Crest/plaque clipping, Forager double corners, focusSeek overflow, R-31 scan cost, Hark-A-26 questID argument, Hark-A-27 pooled profession-slot interaction, whether secure-template creation errors in combat on this fork (V31-04 mechanism), AddonCompartmentFrame / slash autocomplete / sound IDs on Forever. Each is named in its finding. The 7 local spec failures are settled as environmental only by CI being green at the pin (Linux Lua 5.1.5), not by a local Linux run.

---

## 2026-12-24 — Neon — 606f52a8 (v0.4.39)

[Filing note: N-03 is recorded as a wording defect in the audit prompt's contract 14, not a code defect — the Objective Tracker was verified against its own design spec (static hide toggle); the prompt wording is corrected in v3.3.]

# MightiePack Audit — v3.2 @ `606f52a8` (v0.4.39)

## Report Header

| Field | Value |
|---|---|
| Date | 2026-12-24 |
| Model | Gemini 4 Neon via Antigravity |
| Agent | Neon (read-only) |
| Repo | `https://github.com/jnickles85-bit/NodeTrail` |
| Commit | `606f52a8698a9be37f3e46d9d3ad847ca0ec7477` (`v0.4.39` — `v0.4.38` + PRs #405, #406, #407) |
| Client / `.toc` | `MightiePack/MightiePack.toc:1` → Interface **16001** (WoW: Forever) |
| Sections completed | 1, 2, 6, 3, 4, 5, 7, 8 — all completed in budget order, none skipped |
| Findings log | Read `docs/AUDIT_FINDINGS.md` first (Rule 1). Not edited on disk (Rule 2); this report is formatted ready to append verbatim once approved. |
| Verdict | **GO WITH NOTES** — **0 critical, 5 new medium, 6 new low** (plus carried items re-verified). PRs #405, #406 (V31-01…V31-07), and #407 (Retribution spell channel) all landed cleanly; the new mediums are concentrated in Calm UI (`BuffAlerts` 16001 API bug, `Nameplates` combat caster-drop + event storm + timer latch, and the `ObjectiveTracker` Contract 14 divergence). |

### Verification Gates Reproduced at `606f52a8`

Audited on an isolated local clone at exact SHA `606f52a8698a9be37f3e46d9d3ad847ca0ec7477`; the local checkout `C:\Users\Player\dev\NodeTrail-release` was never modified or switched.

- **`luac5.1 -p`** (`C:\Users\Player\tools\lua51\luac5.1.exe`) across all **66** `MightiePack/**/*.lua` files: **66/66 clean, 0 errors**.
- **TOC manifest parity**: **66** `.lua` entries in `MightiePack/MightiePack.toc` = **66** on disk (0 missing, 0 unlisted); **30** declared assets in `## Assets:`, **0 missing**.
- **Vendored pin check (`COPY 4 / PATCH 12`)**: `python3` was not installed in this Windows shell (`exit 9009`), so the exact SHA-256 reverse-patch verification algorithm from `tools/sync_touchstone.py` was executed against `tools/touchstone-patches/pin.txt` (`ref 20419a041fb366fec78c419be0e9dac13cbcb927`) via Node.js (`v24.20.0`): **`COPY=4/4 PATCH=12/12 ERRS=0`**.
- **Spec suite (Lua 5.1.5, Windows desktop, one process per file)**: **311** specs run, **301 PASS**, **10 FAIL** — the 7 known Windows desktop environmental failures (6 POSIX-child specs + `am1_tank_survival_spec.lua` paladin-grid snapshot) plus 3 Python-subshell specs (`sync_touchstone_patch_spec.lua`, `touchstone_gen_postcap_parse_spec.lua`, `touchstone_pin_checks_spec.lua`) that failed solely because `python3` is absent on PATH (`status 9009`). New `tests/physical_ret_spell_spec.lua` ran **79/79 checks, 0 failed**.
- **AceGUI / library check (Rule 7)**: `AceGUI`, `AceAddon`, `AceConfig`, `LibDBIcon` = **0 hits** tree-wide; `LibStub` appears only as a defensive optional probe for `LibSharedMedia-3.0` (`Modules/CalmUI/Fonts.lua:99-101`).

---

## 1. Intent Verification (Contracts 1–18)

| # | Contract | Status | Verification / Evidence |
|---|---|---|---|
| 1 | Touchstone verdicts, 33 specs, refusals stay refusals | **PASS** | `tests/all_class_golden_spec.lua:52-67` pins all 9 classes / 33 profiles (passes); `Modules/Touchstone/ChestAdvisor/Verdict.lua:24, 528-529, 656` keeps unknown words, procs, Use:/equip lines, set bonuses, and `WeaponSkill` refused. |
| 2 | No live-stat arithmetic in combat | **PASS** | `ChestAdvisor.lua` screens totals via `issecretvalue`; `pkg.InCombat` gates live readers; pack-owned models screen every stat/power read before comparison/arithmetic. (See **N-02** for the combat-secret side effect on Calm UI nameplate caster tinting, which is fail-closed with no secret arithmetic.) |
| 3 | Manual context; Tank posture Balanced veto; spec auto-follow + override | **PASS** | No `IsInInstance`/`GetZoneText` context inference anywhere in models or Touchstone (`IsInInstance` appears only in `BuffAlerts.lua:345` quiet-in-city check and `CalmUI/Probe.lua:50`). `Modules/Models/Threat.lua:3750` sets `DEFAULT_POSTURE = "balanced"`; `Modules/Models/BestSet.lua:1879-1888` and `Threat.lua:3838-3853` veto survival gains on any decisive threat loss under Balanced. |
| 4 | Weapons incl. slot 18; healer wand dominance; weapon verdicts name deciding term | **PASS** | `ChestAdvisor.lua:653-656` maps `INVTYPE_RANGED`/`RANGEDRIGHT`/`THROWN`/`RELIC` → slot 18; `Verdict.lua:656, 3463-3465` remaps wand DPS to `WandDps`; `tests/touchstone_healer_wand_dominance_spec.lua` passes. |
| 5 | Spirit: measured slope for healers only, MP5 reopen, >0.01 drift replace + chat announce, Bloom once | **PASS** | `Modules/Models/SpiritCal.lua:15` (`DRIFT_TOLERANCE = 0.01`), `:598-617` (MP5 change clears record, invalidates, announces in chat), `:632-641` (replaces on `> DRIFT_TOLERANCE` and announces). `Modules/Models/Healer.lua:78-82, 106` prices Resto Druid `bloomPerSpirit = 1.0` once per fight. Absence of user calibration prompt is deliberate per contract. |
| 6 | Best in Bags: bags only, downside gate, posture after search, busy/defer, 6-row cap + tail, worn enchants floor | **PASS** | Bank bags excluded unconditionally (`BestSet.lua:100, 3486-3495`); downside-gated whole-set perturbation (`BestSet.lua:1869-1873, 2945-3025`); busy flag + `C_Timer.After(0)` defer + latch-proof `state.busy = false` (`BestSetView.lua:545, 564-580`); `MAX_SWAP_ROWS = 6` + `moreLabel` (`BestSetView.lua:36, 439`). |
| 7 | Auction House verdicts: default AH frame only, verdict only, UNKNOWN not stored | **PASS** `[vendored — patch-lane]` | `ChestAdvisor.lua:9065-9067` checks `AuctionHouseFrame` only; `:9095` stores row only when `row.verdict ~= "UNKNOWN"`; `:9119-9120` clears rows on `OnHide`; no price logic in path. |
| 8 | Gear Radar: real `judge()` margins, not a weight table | **PASS** | `StatFocus.lua` probes via live `model.judge`; V31-01 is fixed at `Window/GearRadarTab.lua:189-191`, appending `" (class order)"` directly on the visible strip whenever `res.source == "order"`. |
| 9 | Off-spec line directly under main verdict with margin; no trade-off line | **PASS** | `Modules/OffSpec/Core.lua:425-427` emits only on `UPGRADE` (deliberate silence on trade-off); `:588-600` inserts after the last `__touchstoneVerdict`-marked line inside the item's own tooltip line list. |
| 10 | Equip buttons: out of combat, upgrade-only, blocked = visible reason | **PASS** | `Modules/Touchstone/UpgradesTab.lua:435-445` (`equipBlockReason`) restricts to `UPGRADE`, blocks bank (`"In your bank"`), combat (`"In combat"`), missing slot/bag with visible `equipNote`; `BestSetView.lua:96-114, 176-184, 340-343` mirrors the disabled reason in combat. |
| 11 | Quest rewards: mark only, never choose/accept/claim | **PASS** | `Modules/QuestRewards/Core.lua:1-29` renders badges only; `AcceptQuest`/`GetQuestReward`/`ChooseReward` = **0 hits** in pack code. |
| 12 | Forager: remembers spots per material/zone, nearest Lookup, no map routes | **PASS** | `Modules/Forager/Core.lua:26` (`MAX_SPOTS = 12`), `:308-360` (`RecordFind`), `:558-575` (`NearestFind`); no `MapOverlay` / route drawing (PR #374 park stands). |
| 13 | OnTheGrind: verified against its own header/Options contract | **PASS** | `Modules/OnTheGrind/Core.lua:1-34` declares v1 as integer-copper farming ledger with pluggable price sources, `CHAT_MSG_LOOT` + opt-in `TRADE_SKILL_ITEM_CRAFTED_RESULT`, `issecretvalue` screening, and `OnTheGrindDB` session history; `DEFAULTS`, `FormatMoney`, `StringToMoney`, `History()`, and `Window.lua` options sub-panel (`Window.lua:400-500`) match the declared contract. (Kill tracking / gold alerts are explicitly declared Phase 2.) |
| 14 | Calm UI: opt-in OFF, neutral `#F2D10D`, caster `#3898FF`, tracker fade in combat, BuffAlerts fail-closed + last-cast blessing | **FAIL (4 findings: N-01, N-02, N-03, N-06)** | Master default is `false` (`Core.lua:235`); palette tokens `#F2D10D`/`#3898FF` match; `UnitHasAnyAura` (`BuffAlerts.lua:494-527`) fails closed on combat/secret; `RecordCast` (`BuffAlerts.lua:466-474`) persists last-cast blessing. **Contradictions:** Rogue bag-poison lookup calls absent `GetItemInfo` (**N-01**); V31-03's combat-secret fallback wipes caster blue (`#3898FF`) as soon as combat begins (**N-02**); `ObjectiveTracker.lua` is a static hide toggle, not a combat fade (**N-03**); disabling BuffAlerts in combat lets stale pills reappear after combat (**N-06**). |
| 15 | Defaults (Touchstone/Forager/OnTheGrind ON, CalmUI OFF) + Options control for every setting, no slash-only features | **PASS** (carried note R-14) | `Core.lua:231-235` matches defaults; Pack Settings (`Options.lua`) + CalmUITab + OTG Options cover persistent settings; `/up role` is the accepted exception. (OnTheGrind still lacks an Open button on its Pack Settings row — carried **R-14**, though reachable via ForagerTab's checkbox.) |
| 16 | Vendoring: generated tree, patch-lane, `COPY 4 / PATCH 12` | **PASS** | `COPY=4/4 PATCH=12/12` verified against `tools/touchstone-patches/pin.txt` (`ref 20419a0`); all vendored findings tagged `[vendored — patch-lane]`. |
| 17 | Error discipline: dev builds do not swallow errors; no latching guards | **FAIL (2 findings: N-04, N-08)** | `ErrorHandler.lua:459-473`, `BestSetView.lua:213-219, 545`, `BuffAlerts.lua:1209-1217`, `OffSpec/Core.lua:377-450`, `Hearth/Core.lua:540-560`, `GearRadar/Core.lua:625-656` are latch-proof. **Violations:** `Nameplates.lua:518-528` has a live `C_Timer.After` latch identical to V31-05 (**N-04**); `CalmUI/Core.lua` and `BestSetView.lua` swallow caught errors without calling `pkg.ReportCaughtError` on dev builds (**N-08**). |
| 18 | Retribution spell channel on all pair types, CotL `0.60` + 0/5 band leg, breakdown names spell term, BestSet fence retired, L51 cloak reference pair | **PASS with 1 finding (N-07)** | `Physical.lua:82, 178-203, 262-271, 1153-1175, 1285-1302, 1378-1396` implements SoR (`0.09825`/swing, speed-independent), JoR (`0.42`, 10s), Holy Strike (`0.19`, declared 1/12s & base 93 at L60), CotL (`0.60` + `0/5` band leg on Int moves), and `breakdown.terms.spell` (`PhysicalAuthority.lua:572`). `BestSet.lua:769-774` retires the armour SP fence. `tests/physical_ret_spell_spec.lua` passes 79/79 including the L51 Deep Woodlands Cloak pair (`UPGRADE`, `+0.617%`, `terms.spell == margin`). **Defect:** `drivingTerm` (`Physical.lua:1404-1417`) still labels all `baseDps` moves `"attack power"`, misstating pure spell/Int swaps as `"driven by attack power"` (**N-07**). |

### New Findings — Section 1

- **N-01 · medium · `MightiePack/Modules/CalmUI/BuffAlerts.lua:671-718` — `findBagPoison()` uses legacy `GetItemInfo` (absent on Forever 16001) and never checks `C_Item.GetItemInfo`, breaking Rogue poison alerts on live 16001.**
  detail: Line 674 reads `local gii = rawget(_G, "GetItemInfo")` and never probes `C_Item.GetItemInfo` (nor parses the name from `info.hyperlink`). On Forever 16001, `GetItemInfo` is absent (verified in Client Verification), and Blizzard's `C_Container.GetContainerItemInfo` struct returns `{ iconFileID, stackCount, hyperlink, itemID, ... }` without an `itemName` field. Consequently `info.itemName` is `nil`, the `gii` fallback is `nil`, `isPoisonName(nil)` is always `false`, and `findBagPoison()` silently returns `false` on live clients — so `ROGUE_POISON_MH` / `ROGUE_POISON_OH` alerts never appear unless Forever's `GetContainerItemInfo` adds a non-standard `itemName` key (**UNVERIFIED** in live client whether 16001 adds `info.itemName`, but source-provable that `C_Item.GetItemInfo` is missing here while every other pack module — `Forager`, `GearRadar`, `OnTheGrind`, `Sources`, `XpOverlay`, `BestSet` — uses `C_Item.GetItemInfo` first). Fix: resolve via `C_Item.GetItemInfo` first (falling back to `info.hyperlink:match("%[(.-)%]")` and legacy `GetItemInfo`).

- **N-02 · medium · `MightiePack/Modules/CalmUI/Nameplates.lua:126-138` — V31-03's secret-`UnitPowerMax` fallback (`isCaster = false`) strips caster mana-blue (`#3898FF`) and the `MANA` badge the instant combat starts.**
  detail: On Forever 16001, `UnitPowerMax` is non-secret out of combat and **secret in combat** (even on open-world trash). Out of combat, `ClassifyUnit` sees `pType == 0` and non-secret `pMax > 0`, painting the plate `plateCaster` (`#3898FF`) and showing `MANA`. The moment the mob is pulled, `UNIT_FLAGS` / `UNIT_HEALTH` / `UNIT_POWER_UPDATE` re-runs `NP.ApplyUnitFrame` → `NP.ClassifyUnit`, where `UnitPowerMax(unit, 0)` is now secret; line 130 fails `not isSecret(pMax)` and line 136 sets `state.isCaster = false`, flipping the live caster plate back to muted terracotta (`plateNormal`) and hiding `chrome._manaTag` (`:471`) right when the player needs caster identification most. Fix: cache the last non-secret `isCaster` boolean per nameplate/unit inside the private `CHROME[uf]` table (cleared on `NAME_PLATE_UNIT_REMOVED` / `hideChrome` / non-enemy recycle) and fall back to the cached value when `UnitPowerMax` is secret (defaulting to `false` only if never seen non-secret).

- **N-03 · medium · `MightiePack/Modules/CalmUI/ObjectiveTracker.lua:54-103` + `MightiePack/Modules/CalmUI/Core.lua:25, 35` — Contract 14 ambiguity/divergence: Objective Tracker is a static hide toggle (default OFF), not a combat fade-out.**
  detail: Contract 14 in the audit spec states: *"The objective tracker fades out in combat."* By contrast, the Calm UI design spec (`docs/superpowers/specs/2026-12-21-mightiepack-calm-ui-design.md:33, 151-153`) and `CalmUI/Core.lua:25, 35` (`"Hide Objective Tracker"`, default `false`) define a static always-hidden toggle, and `ObjectiveTracker.lua:70-103` hides the tracker both in and out of combat when toggled ON (using `SetAlpha(0)` inside the combat `Show` hook at `:56-58` to prevent Blizzard re-showing it mid-combat) and does nothing at all in combat when OFF. Verified against the design spec reading, `ObjectiveTracker.lua` matches its own spec; verified against Contract 14's literal reading ("fades out in combat"), it does not. Owner decision needed: either update Contract 14 to say "opt-in Hide Objective Tracker (combat-safe alpha-0)", or add a "Fade in combat only" mode listening to `PLAYER_REGEN_DISABLED` / `PLAYER_REGEN_ENABLED`.

- **N-04 · medium · `MightiePack/Modules/CalmUI/Nameplates.lua:517-528` — Latching guard on `NP._deferredUnits[unit]` if `C_Timer.After` throws.**
  detail: `NP._deferredUnits[unit] = true` is assigned at `:519` before `pcall(ct.After, 0, ...)` at `:520`, and the `pcall` return value is discarded. If `ct.After` errors, the callback never runs, `NP._deferredUnits[unit]` remains `true` for the rest of the session, and every future next-frame repaint for that recycled nameplate slot (`"nameplate1"`, `"nameplate2"`, …) is skipped permanently. This is the exact latch class named in Contract 17 and fixed in `BuffAlerts.lua:1209-1217` (V31-05). Fix: capture `local ok = pcall(...)` and set `if not ok then NP._deferredUnits[unit] = nil end`.

- **N-06 · low · `MightiePack/Modules/CalmUI/BuffAlerts.lua:1317-1329` — Disabling BuffAlerts in combat allows stale pills to reappear when combat ends.**
  detail: When `BA.Disable()` runs during combat, it sets `BA._enabled = false`, unregisters all events from `BA._evFrame` (`:1320`), cancels `BA._ticker` (`:1323`), and skips `call(BA._bar, "Hide")` because `inCombat()` is true (`:1326`). Because `BA._combatGate` is driven by `RegisterStateDriver(gate, "visibility", "[combat] hide; show")` (`:1106`), leaving combat causes Blizzard's state driver to show `BA._combatGate` while `BA._bar` is still shown — popping the stale buff pills back onto screen while BuffAlerts is disabled. Fix: when `Disable()` sees `inCombat()`, set a pending-hide flag and leave `PLAYER_REGEN_ENABLED` registered on `BA._evFrame` so the bar hides (and unregisters) as soon as combat ends.

- **N-07 · low · `MightiePack/Modules/Models/Physical.lua:1404-1417` — `drivingTerm()` reports `"attack power"` on pure Spell Power / Intellect swaps for Retribution and Enhancement.**
  detail: `drivingTerm(cp, ep)` maps the entire `cp.baseDps / ep.baseDps` ratio to the string `"attack power"`, without checking `cp.terms` (`melee` vs `seal + judgement + holystrike + spell`). On pure spell-power or Intellect moves — including Contract 18's L51 Deep Woodlands Cloak reference pair (+7 SP, 0 AP) and Ret +40 SP weapon swaps — `j.driving` is `"attack power"`, `j.reason` reads `"driven by attack power"`, and `TooltipPhrasing.DrivingPhrase(driving)` renders `"the attack power it adds"`, even though `breakdown.terms.melee == 0` and `breakdown.terms.spell` accounts for 100% of the margin. `Modules/Models/TooltipPhrasing.lua:71` already defines `["spell power"] = "the spell power it adds"`. Fix: split `baseDps` inside `drivingTerm` using `cp.terms` / `ep.terms` (label `"spell power"` when `|spell delta| > |melee delta|`).

- **N-08 · low · `MightiePack/Modules/CalmUI/Core.lua:116, 129, 134, 145, 155` + `MightiePack/Modules/Window/BestSetView.lua:538-543` — Dev-build error swallowing in Calm UI lifecycle and Best-in-Bags search.**
  detail: Contract 17 requires dev builds not to swallow errors. The rest of the pack consistently routes caught `pcall` failures through `pkg.ReportCaughtError(site, err)` (`Core.lua`, `Window.lua`, `OffSpec`, `StatFocus`, `GearRadar`, `Hearth`, `LootRoll`, `XpOverlay`, `TouchstoneTab`). Both `CalmUI/Core.lua` (`RegisterSub`, `SetSubEnabled`, `EnableAll`, `DisableAll` bare `pcall(impl.Enable/Disable)`) and `BestSetView.lua:538-543` (`local ok, res = pcall(fn, opts or {})`) discard `err` silently even when `pkg.IsDevBuild()` is true. Fix: call `pkg.ReportCaughtError` on `not ok` at those sites.

**PROGRESS — sections done: 1 · next: 2 · commit: 606f52a8698a9be37f3e46d9d3ad847ca0ec7477**

---

## 2. Current UI & Asset Inventory

**Rule 7 check:** **AceGUI is absent** (0 hits). The pack is intentionally library-free (only an optional `LibStub` probe for `LibSharedMedia-3.0` in `CalmUI/Fonts.lua:99-101`).
**Shipping file count:** **66** `.lua` files (**48** pack-owned, **18** vendored under `MightiePack/Modules/Touchstone/` — patch-lane only).

### Surfaces & Windows

| Surface | File | Key Elements |
|---|---|---|
| Main pack window (`960×640`, `DIALOG` chrome, `BACKGROUND` fill, `UISpecialFrames` ESC) | `Window.lua` | 200 px sidebar (`HEARTH` / `TOUCHSTONE` / `FORAGER` / `INTERFACE`), crest + plaque, `UIPanelCloseButton`, 3 content hosts, footer (`Report a bug` + `Pack Settings`) |
| Home | `Window/HearthTab.lua` | `PlayerModel` 3D portrait, XP + turn-in bar (`T.Bar`), 4 stat tiles, professions (2 primary `T.Bar`s + secondary chips), 3 co-pilot suggestion rows + `+N MORE` |
| Gear Radar | `Window/GearRadarTab.lua` | 4 clickable filter tiles, Stat Focus strip (`focusPre`/`focusSeek`/`focusHelp` + `(class order)` suffix), `T.ScrollList` of 17+ slot cards, per-card `Farm <Material>` button |
| Forager Lookup | `Window/ForagerTab.lua` | 80-row material `T.ScrollList`, answer panel `T.ScrollList`, clickable zone rows, `On the Grind` `T.Checkbox`, `Show on map` pin button |
| Touchstone host seam | `Window/TouchstoneTab.lua` | Centralized page switching (`Upgrades`, `Log`, `Settings`, `Home`, `Radar`), `StatForge` entry rerouting |
| Best-in-Bags overlay | `Modules/Window/BestSetView.lua` | `Find best set` button (`Busy`/`Combat` gated), full-panel overlay, `MAX_SWAP_ROWS = 6` + `+N more upgrades` tail, per-row `Equip` button, gain/ignored/enchant notes |
| Calm UI tab | `Window/CalmUITab.lua` | Master status + `Enable Calm UI` button, 7 `T.Checkbox` sub-toggles (migrated in PR #406 / V31-07), `Reset Bar` button, 3-slot Font/Size/Outline controls |
| Pack Settings | `Options.lua` | Module rows (`T.Checkbox`), `Gear for` `T.Dropdown`, 3 feature checkboxes (`XpOverlay`, `LootRoll`, `QuestRewards`), `Off-spec` `T.Dropdown`, Feedback buttons, version footer |
| Bug / Idea copy popup | `BugReport.lua` | `520×460` copyable dialog (`T.EditBox`, `T.Button` Close, legacy fallbacks) |
| On the Grind floating window | `Modules/OnTheGrind/Window.lua` | `340 px` resizable floating frame, collapsed strip, Detail/Summary view, Options sub-panel (2 `T.Dropdown`s, 2 `T.Checkbox`es) |
| Calm UI live overlays | `Modules/CalmUI/{BuffAlerts,Chat,Fonts,Nameplates,ObjectiveTracker,TargetDots,Tooltips}.lua` | `SecureHandlerStateTemplate` combat gate + 6 `SecureActionButtonTemplate` buff pills; nameplate hollow borders, cast kick-glow, `MANA`/`!` badges; walnut chat & tooltip chrome; enlarged target DoTs |
| In-world overlays | `Modules/{XpOverlay,LootRoll,QuestRewards,OffSpec,Forager}/Core.lua` | XP bar turn-in overlay; loot-roll badges; quest-reward badges; tooltip off-spec line; profession reagent lookup button |
| Vendored Touchstone `[patch-lane]` | `Modules/Touchstone/*` | Upgrades list + Equip buttons + verdict filter tiles, Log list, Settings (with Blizzard `Slider`), Diagnostics (`UIPanelScrollFrameTemplate`), minimap button, upgrade toast |

### Pack-Owned Construct Inventory (`Modules/Touchstone/` excluded)

- **Widget kit (`Theme.lua`):** Publishes **41** `T.*` functions (`Brand, Dim, R, Ledger, Craft, SetFont, FontPath, HeadingFont, ArtLoads, ArtFile, ArtApply, ArtFlat, ArtReport, NewFrame, TextShadow, ClassColor, Label, Text, FillBackdrop, Fill, Panel, Rule, Swatch, AssetPath, Corners, BandFill, Diamond, MediaPath, Tile, FiligreeCorners, IconFrame, Button, PageHeader, Checkbox, Bar, EditBox, Dropdown, Tooltip, HideTooltip, ScrollList`).
- **Frame / widget counts (call sites in pack-owned Lua):**
  - `T.NewFrame`: **28** · Raw `CreateFrame(`: **5** (`BugReport.lua:366, 545, 612` fallbacks, `Options.lua:184` fallback, `BestSetView.lua:76` fallback) — plus `pcall(CreateFrame, ...)` in CalmUI/LootRoll/QuestRewards/Core/ErrorHandler.
  - `T.Button`: **27** · `T.Checkbox`: **16** · `T.Dropdown`: **9** · `T.EditBox`: **4** · `T.ScrollList`: **9** · `T.Bar`: **6** · `T.PageHeader`: **6** · `T.Panel`/`Fill`/`FillBackdrop`: **28** · `T.Label`/`T.Text`: **65** · `T.Tooltip`: **9**.
  - `CreateTexture`: **71** · `CreateFontString`: **13** · `PlayerModel`: **1** (`HearthTab.lua:86`).
  - `StatusBar`: **0** created by pack (25 method hits on Blizzard's `healthBar`/`castBar`/`GameTooltipStatusBar`/`MainStatusTrackingBarContainer`).
  - `Slider`: **0** in pack (**69** hits in vendored `OptionsTab.lua`).
  - `CreateAnimationGroup` / `CreateMaskTexture`: **0** in pack (**3** anim groups, **2** masks in vendored Touchstone).
  - Secure templates: **2** (`SecureHandlerStateTemplate` gate + `SecureActionButtonTemplate` pills in `CalmUI/BuffAlerts.lua:983, 1100`); `RegisterStateDriver`: **1** (`BuffAlerts.lua:1106`).
  - `HookScript`: **18** · `hooksecurefunc`: **9** · `OnUpdate` sites: **5** pack files (`HearthTab` drag, `GearRadar`/`Hearth` debounce fallbacks, `XpOverlay` gated, `OnTheGrind/Window` while shown).
- **Declared assets (`MightiePack.toc:9`, 30 total, all present):** 13 ChestAdvisor `.tga` textures, 8 pack `Media/*.tga` textures (`crest`, `hearth-scene`, `wood-tile`, `leather-tile`, `filigree-corner`, `plaque-bg`, `nav-sep`, `bar-fill`), 5 bundled `.ttf` fonts (`EBGaramond-SemiBold`, `Nunito-Bold`, `ComicNeue-Bold`, `Fredoka-SemiBold`, `Quicksand-Bold`) + 4 OFL license files (`OFL.txt` for EB Garamond is also on disk under `Fonts/`).

### Missing Widgets in the Pack Kit (`Theme.lua`)

- **Carried, re-verified still absent (all low):**
  - **R-01** — No `T.Slider` or numeric stepper (`CreateFrame("Slider")` = 0 in pack; `CalmUITab.lua:262-273` hand-builds `-` / `+` buttons around a raw label).
  - **R-02** — `T.ScrollList` (`Theme.lua:1880+`) thumb/track are paint-only `T.Swatch` textures with no drag/click handlers (mouse-wheel only).
  - **R-03** — No `T.TabStrip` widget (sidebar nav hand-built in `Window.lua`).
  - **R-04** — No general context-menu / right-click popup widget (`RightButton` in pack is only `RegisterForDrag("RightButton")` in `BuffAlerts.lua`).
  - **R-05** — No toast/banner helper in `Theme.lua` (only vendored upgrade toast exists).
  - **R-06** — No sortable column header primitive.
  - **R-07** — `T.Tooltip` supports plain `title + body` only; no hyperlink / shift-click / `HandleModifiedItemClick` helper (`HandleModifiedItemClick` = 0, `ChatEdit_InsertLink` = 0 in pack).

### New Finding — Section 2

- **N-09 · low · `MightiePack/Window/CalmUITab.lua:22-40, 121-123, 130-132, 164-286` — Calm UI tab bypasses `T.Button` with a hand-rolled `makeButton`, leaves dead V31-07 `_mark` code, has no in-tab Disable button, and hard-codes off-grid layout literals.**
  detail: While V31-07 migrated CalmUITab's 7 checkboxes onto `T.Checkbox`, all 14 buttons on the page (`Enable Calm UI`, `Reset Bar`, and the 3 × 4 Font/Size/Outline controls) still build through a local `makeButton()` (`:22-40`) using `T.NewFrame("Button")` + `T.Swatch` — giving them no border and no hover/pushed/disabled states, visually splitting them from `T.Button` everywhere else. In addition: `:130-132` retains dead `if cb._mark then call(cb._mark, "SetText", ...)` from the pre-V31-07 raw CheckButton; `:121-123` hides `Enable Calm UI` once enabled without providing a Disable toggle in the tab; and `:164-286` uses raw off-grid offsets (`18, 20, 26, 28, 34, 175, 312, 340, 368, 398`). Fix: replace `makeButton` with `T.Button`, delete the dead `cb._mark` branch, toggle the header button between `"Enable Calm UI"` and `"Disable Calm UI"`, and route spacings through `T.space`.

**PROGRESS — sections done: 1, 2 · next: 6 · commit: 606f52a8698a9be37f3e46d9d3ad847ca0ec7477**

---

## 6. Combat & Performance Risks

### New Findings

- **N-05 · medium · `MightiePack/Modules/CalmUI/Nameplates.lua:540-585` — Unthrottled `UNIT_HEALTH` and `UNIT_POWER_UPDATE` event storm runs two full nameplate repaint passes (including `SetFont`) on every damage/mana tick.**
  detail: `NP._eventFrame` registers `UNIT_HEALTH` (`:543`) and `UNIT_POWER_UPDATE` (`:548`) for all units, filtering to `^nameplate` at `:571`. However, `NP.ClassifyUnit(unit)` (`:86-164`) **never reads current health or current power** (it checks faction/combat/reaction/`UnitPowerType`/`UnitPowerMax`/classification/threat). In a 10-mob dungeon AoE pull, `UNIT_HEALTH` fires dozens of times per second; every event calls `refreshUnitNextFrame(unit)` (`:509-529`), which immediately executes `NP.ApplyPlate` (7–10 `pcall`s, fresh `state` + `{r,g,b}` table allocations, `SetStatusBarColor`, 4-edge `SetBorderColor`, `updateCastHighlight`, and `applyFontsIfEnabled` invoking `SetFont` on up to 7 FontStrings) AND schedules a `C_Timer.After(0)` that runs the entire `NP.ApplyPlate` pass a **second** time on the next frame. Fix: drop `UNIT_HEALTH` and `UNIT_POWER_UPDATE` entirely (keep `UNIT_DISPLAYPOWER` if power-type changes matter), and move `applyFontsIfEnabled` to plate-creation / `NAME_PLATE_UNIT_ADDED` + `C.Fonts` refresh callback instead of every threat/cast event.

- **N-04 · medium · `MightiePack/Modules/CalmUI/Nameplates.lua:517-528` — `NP._deferredUnits[unit]` timer latch (detailed in §1).**
- **N-02 · medium · `MightiePack/Modules/CalmUI/Nameplates.lua:126-138` — Combat-secret `UnitPowerMax` drops caster blue / `MANA` tag in combat (detailed in §1).**
- **N-06 · low · `MightiePack/Modules/CalmUI/BuffAlerts.lua:1317-1329` — In-combat `Disable()` leaves bar shown under state driver (detailed in §1).**

- **N-10 · low · `MightiePack/Modules/CalmUI/Chat.lua:89, 97, 140` + `MightiePack/Modules/CalmUI/Tooltips.lua:80, 119` — Custom keys written directly onto Blizzard global frames (`GameTooltip`, `ItemRefTooltip`, `ShoppingTooltip1/2`, `GameTooltipStatusBar`, `ChatFrame1..N`, `ChatFrame1..NTab`).**
  detail: `Nameplates.lua:6-7, 24-26` explicitly stores all chrome references in private weak-keyed tables (`CHROME`, `CHROME_BY_HB`, `HOOKED_HB`) to eliminate 16001 table-taint risk on Blizzard frames. `Tooltips.lua` (`_calmSkin`, `_calmBarSkin`) and `Chat.lua` (`_calmSkin`, `_calmTabBg`, `_calmTabEdge`) write custom fields directly onto Blizzard's global frame tables instead. Lower risk than `CompactUnitFrame` (no secure unit-frame table iteration), so graded low; moving them into module-local weak-keyed tables (`setmetatable({}, { __mode = "k" })`) makes Calm UI's zero-taint hygiene uniform across all sub-modules.

### Carried, Re-Verified Still Open

- **R-31 · medium `[vendored — patch-lane]` · `Modules/Touchstone/ChestAdvisor/ChestAdvisor.lua:10608+`** — `ChestAdvisor.scan()` remains a synchronous multi-hundred-call bag walk (debounced, not frame-budgeted).
- **R-30 · low · `Modules/OnTheGrind/Window.lua:661-671, 775`** — 2 Hz `OnUpdate` runs `W.Refresh()` with no dirty flag while the window is shown (idle cost is zero when hidden).
- **R-32 · low (UNVERIFIED) · `Modules/XpOverlay/Core.lua:534, 543`** — `questID` passed as 2nd arg to `GetQuestLogChoiceInfo`/`GetQuestLogRewardInfo`; needs live 16001 probe.
- **R-33 · low (UNVERIFIED) · `Modules/Forager/Core.lua:696-700, 827-845`** — Child button + `_fgButton` attached to Blizzard's pooled Professions reagent slots; needs live monitoring.

### Clean Bills Verified at `606f52a8`

- **Zero combat-log use:** `COMBAT_LOG_EVENT` = **0 hits** across pack and vendored trees.
- **Zero addon comms:** `SendAddonMessage` = **0**, `C_ChatInfo` = **0** (compliant with Forever's instance comms ban).
- **Zero absent APIs called unsafely:** `GetMouseFocus`, `GetTalentInfo`, `GetSpecialization` = **0** live calls (only Diagnostic/Probe tables); `GetNumTalentTabs` in `SpiritCal.lua:193` is a guarded legacy fallback behind `C_ClassTalents` (`:160-191`); `GetItemInfo` is guarded behind `C_Item.GetItemInfo` everywhere *except* `BuffAlerts.lua:674` (**N-01**).
- **Secure frames properly gated:** `BuffAlerts.lua:1100-1108` uses `RegisterStateDriver(gate, "visibility", "[combat] hide; show")` and `BA.Enable()` (`:1293`) now gates `ensureFrames()` on `not inCombat()` (V31-04 verified fixed). `BA.scheduleRefresh` (`:1210-1217`) now clears `BA._pending` on `pcall` failure (V31-05 verified fixed).
- **BestSetView stack-overflow fix holds (PR #405):** `setButtonEnabled` (`BestSetView.lua:96-114`) is transition-only, `updateCombatWidgets` (`:213-219`) runs under a `pcall`-safe `paintingWidgets` reentrancy guard, and `state.busy` clears unconditionally at `:545`.
- **Bounded `OnUpdate` scripts:** 0 `OnUpdate` in Calm UI; `HearthTab` drag installs on mouse-down and clears on mouse-up/hide (`:94-126`); `XpOverlay` installs only when enabled (`:1112-1120`); `GearRadar`/`Hearth` debounce fallbacks self-clear (`GearRadar/Core.lua:641`, `Hearth/Core.lua:555`).

**PROGRESS — sections done: 1, 2, 6 · next: 3 · commit: 606f52a8698a9be37f3e46d9d3ad847ca0ec7477**

---

## 3. Visual & Layout Gaps

**Clean bill first:** A full-tree regex scan for literal RGB triples, `#RRGGBB` strings, `|cAARRGGBB` colour codes, and inline `SetTextColor`/`SetColorTexture`/`SetBackdropColor`/`AddLine` colour triples across all 47 non-`Theme.lua` pack-owned Lua files returned **0 hits**. The `tests/theme_tokens_spec.lua` tree-enumerating guard (`A2a`) holds cleanly, and V31-06's vendored fractional font fallbacks (`LogTab.lua:34-36`, `UpgradesTab.lua:61-69`) are now integers (`15 / 12 / 10`).

### New Findings

- **N-09 · low · `MightiePack/Window/CalmUITab.lua:22-40, 164-286`** — Local `makeButton` lacks borders/hover/pushed states and splits visual language from `T.Button`; 18+ off-grid pixel literals (`18, 20, 26, 28, 34, 175, 312, 340, 368, 398`). (Detailed in §2.)
- **N-11 · low · `tests/theme_tokens_spec.lua:285-289` — Literal-guard coverage detector misses `pcall(CreateFrame, ...)` / `pcall(f.CreateFontString, ...)` call forms.**
  detail: `FRAME_OR_COLOUR` matches literal substrings `"CreateFrame("` and `"CreateFontString("`. Files that create frames/fontstrings exclusively via `pcall(CreateFrame, ...)` (such as `Modules/LootRoll/Core.lua` and `Modules/QuestRewards/Core.lua`) are silently skipped by `A2a`'s `WINDOW_FILES` enforcement. Both files are clean today (verified by our regex scan), so this is a latent guard blind spot rather than an active leak. Fix: add `"CreateFrame"` and `"CreateFontString"` (without the trailing `(`) or `"pcall(CreateFrame"` to `FRAME_OR_COLOUR` and add `LootRoll/Core.lua` and `QuestRewards/Core.lua` to `WINDOW_FILES`.

### Carried, Re-Verified Still Open at `606f52a8`

- **Hark-A-10 / R-16 · medium · `Theme.lua:49, 265, 321` (+ `Modules/Touchstone/Constants.lua:62` `[vendored — patch-lane]`)** — Three competing primary-text creams remain: brand `text #EAE5DA (0.918, 0.898, 0.855)`, ledger `text #EDE3CB (0.929, 0.890, 0.796)`, `hearthCream #F8E7BF (0.973, 0.906, 0.749)`.
- **Hark-A-07 / R-15 · medium · `Theme.lua:590`** — `T.art.frameBorder.primary` is still legacy `131072` (`UI-DialogBox-Border`, with `137057` as backup). Documented as intentional in `Theme.lua:586-589`; owner aesthetic call, not a code bug.
- **Bruce-V1 / Hark-A-16 / Hark-A-28 · improvement-tier · `Theme.lua:448-449`, `Window.lua:80-81`** — Pack window remains fixed at `960×640` with no pack-level scale control while the hosted Touchstone body retains its own `StatForgeDB.ui.scale`.
- **Hark-A-13 · low (UNVERIFIED in game) · `Window.lua:726`** — Crest anchored `TOPLEFT -22, 18`, outside the clamped frame rect.
- **Hark-A-14 · low · `Window.lua:752` vs `:902`** — `"MightiePack"` drawn twice (~100 px apart: plaque + sidebar header).
- **Hark-A-17 / R-20 · low · `Window/GearRadarTab.lua:458, 552-573`** — Slot cards have hover paint + tooltip but no `OnClick` (dead click target unless paired with context menu / link).
- **Hark-A-19 / R-21 · low · `Options.lua:196-802`** — Pack Settings has no `T.ScrollList`; fits today, but the bottom-anchored footer will collide once 2 more rows are added.
- **Qwen-V14 / R-22 · low (UNVERIFIED in game) · `Window/ForagerTab.lua:357-370`** — Both `C.Corners` and `T.FiligreeCorners` still applied to both Forager panels.
- **Qwen-V15 / R-23 · low (UNVERIFIED in game) · `Window/GearRadarTab.lua:397-405`** — `focusSeek` still has no width clamp (now slightly longer when `" (class order)"` is appended by V31-01), which could crowd `focusHelp` on narrow/long spec names.
- **Hark-A-12 / Qwen-V2 · low · `HearthTab.lua`, `GearRadarTab.lua`, `OnTheGrind/Window.lua`, `CalmUITab.lua`** — File-local geometry constants remain outside `T.size` and unguarded by specs.
- **Bruce-V7 / R-27 · low · `Window.lua:479, 570, 1542`** — Strata re-asserted across multiple sites (`BACKGROUND`, `MEDIUM`, `DIALOG`).
- **R-08 · low · `Theme.lua:505, 509, 804, 808`** — Documented V1 ledger tokens (`inset.panel`, `verdictGutter`, `rowRule`, `list.{gutter,mark,nameGapX,rule}`) remain unread outside `Theme.lua`.
- **R-14 · low · `Options.lua`, `Window.lua`** — No Open control for On the Grind in Pack Settings or sidebar.
- **R-25 · low `[vendored — patch-lane]` · `Modules/Touchstone/UpgradesTab.lua`, `LogTab.lua`** — Vendored lists remain wheel-only with no painted scroll cue.

**PROGRESS — sections done: 1, 2, 6, 3 · next: 4 · commit: 606f52a8698a9be37f3e46d9d3ad847ca0ec7477**

---

## 4. Visual Overhaul Plan

**Verdict: EVOLVE — keep the warm walnut-and-gold craft kit and token architecture; close the remaining drift.**

**Why from the evidence (not taste):** Zero literal colours exist outside `Theme.lua` across 47 pack-owned files; Calm UI extends the exact same `woodDeep` (`#1B140E`) + `gold` (`#DAB05D`) + `goldDim` (`#7A6233`) language out to tooltips, chat, and buff pills; and the kit's widgets (`T.Button`, `T.Checkbox`, `T.Dropdown`, `T.ScrollList`, `T.PageHeader`) already cover 95% of surfaces. Replacing the visual system would churn 48 files to solve five localized drift items.

All styling changes below route strictly through `MightiePack/Theme.lua` tokens — zero per-file literals:

| # | Change | Closes | Exact Tokens / WoW Textures / RGBA / Spacing |
|---|---|---|---|
| 1 | Migrate `CalmUITab.lua` buttons onto `T.Button`, drop dead `cb._mark`, add Disable toggle, align to `T.space` grid | **N-09** | `T.Button(host, label, { font = "small", height = T.space.lg })`; margins `T.space.md` (`16`), row step `T.space.lg + T.space.xs` (`28`), control gaps `T.space.sm` (`8`). Zero new colours. |
| 2 | Unify primary body cream from 3 values to 2 explicit roles | **Hark-A-10 / R-16** | Set `T.fallback.text` (`Theme.lua:49`) to ledger parchment `#EDE3CB` (`0.929, 0.890, 0.796, 1.0`) matching `Theme.lua:265`; reserve `hearthCream` `#F8E7BF` (`0.973, 0.906, 0.749, 1.0`) exclusively for headings, active nav, and crimson-button labels. Mirror in vendored `Constants.lua:62` via patch-lane. |
| 3 | Optional border primary swap (owner sign-off required to override `Theme.lua:586` rationale) | **Hark-A-07 / R-15** | `T.art.frameBorder` (`Theme.lua:590`): swap `primary = 137057` (`Interface\Tooltips\UI-Tooltip-Border`), `backup = 131072` (`Interface\DialogFrame\UI-DialogBox-Border`), `edge = 16` — matching `cardBorder`. Keep `Modules/Touchstone/ChestAdvisor/panel-edge.tga` as non-resolving fallback. |
| 4 | Pack window scale control (`0.80–1.20`) + pin hosted Touchstone scale | **Bruce-V1 / Hark-A-28 / R-01** | Add `T.Slider` to `Theme.lua` (track `T.Craft("barCavity", 1)`, fill `T.Craft("goldDim", 1)`, thumb `T.Craft("gold", 1)`, 8 px track height); add `T.size.windowScaleMin = 0.8`, `windowScaleMax = 1.2`, `windowScaleStep = 0.05`; apply `SetScale` on `MightiePackWindow` and lock hosted `StatForgeDB.ui.scale` to `1.0` when hosted. |
| 5 | Wrap Pack Settings body in `T.ScrollList` | **Hark-A-19 / R-21** | Host `Options.lua` content inside `T.ScrollList` with `T.space.md` (`16`) top/side padding and bottom clearance `T.space.xl + T.space.sm` (`40`) above the pinned version footer. |
| 6 | Clamp crest inside window rect & draw brand name once | **Hark-A-13 / Hark-A-14** | Anchor crest `TOPLEFT`, `T.space.sm` (`8`), `-T.space.sm` (`-8`) inside `MightiePackWindow`; keep `"MightiePack"` on the top plaque and replace the duplicate sidebar title with `"COMPANION"` in `navGroupText` (`small`). |
| 7 | Close `theme_tokens_spec.lua` `pcall(CreateFrame, ...)` detector gap | **N-11** | Add `"CreateFrame"` / `"CreateFontString"` to `FRAME_OR_COLOUR` (`tests/theme_tokens_spec.lua:285-289`) and include `Modules/LootRoll/Core.lua` and `Modules/QuestRewards/Core.lua` in `WINDOW_FILES`. |

**Unchanged foundation (kept as-is):**
- **Textures (by FileID / pack Media only):** `WHITE8X8` flat fills via `T.Swatch`/`T.Panel`; Blizzard FileIDs `137057` (tooltip border), `131072` (dialog border fallback), `136430` (medallion ring); pack `Media/*.tga` via `T.MediaPath` (`wood-tile`, `leather-tile`, `filigree-corner`, `plaque-bg`, `nav-sep`, `crest`, `hearth-scene`, `bar-fill`).
- **Typography:** `EBGaramond-SemiBold.ttf` (`T.HeadingFont`) for window/page headings; Blizzard `GameFont*` (or Calm UI's opt-in `Nunito-Bold.ttf` / `ComicNeue` / `Fredoka` / `Quicksand`) for body/small/hint.
- **Grid:** `T.space` 8 px rhythm (`hair 1, xs 4, sm 8, md 16, lg 24, xl 32`).

**PROGRESS — sections done: 1, 2, 6, 3, 4 · next: 5 · commit: 606f52a8698a9be37f3e46d9d3ad847ca0ec7477**

---

## 5. Blind-Spot Feature Ideation (Features You Haven't Thought Of)

### Already Shipped or Already Logged (Not Pitched Back)

- **Shipped (excluded):** Touchstone verdicts (33 specs, full weapons incl. slot 18, healer wand dominance, Retribution spell channel + CotL, Enhancement Int/spell, Careful Aim, Priest live model corrections, Fury ladder correction); Best in Bags (busy/defer, 6-row cap, worn-enchant floor); AH verdicts (verdict-only); SpiritCal + Resto Druid Bloom; off-spec tooltip line with margin; Equip buttons; Quest Rewards & Loot Roll badges; XP Overlay; Gear Radar + Stat Focus; Forager spots/Lookup/Show-on-map; On the Grind (live repricing, quality filter, craft toggle, history store); Calm UI (7 subs + 3-slot fonts + LSM probe + BuffAlerts); bug/idea copy popups; `/mp texcheck`.
- **Carried open in `docs/AUDIT_FINDINGS.md` (excluded from "new"):** Forager search (Bruce-F-B), keybinding (Bruce-F-D), right-click menus + shift-click linking (Hark-N-02), toast sound (Bruce-F-E), durability warning (Hark-N-03), XP/hour + time-to-level (Hark-N-05), Forager item tooltips (Hark-N-06), pack launcher/minimap (Hark-N-01), window scale slider (Bruce-V1), per-spec settings memory (Qwen-F-G), sortable columns (Bruce-F-C), Forager favourites/recents (Bruce-F-G), auto-hide in combat (Bruce-F-A), GearRadar/Hearth/Sources toggles (Bruce-F-F), OTG history viewer (P1), Best-in-Bags Equip-all (P2), OTG copy summary (P8), OTG Open control (R-14), What's New notes (P12), Enchant/gem what-if (V31-F1), Per-spec gear sets (V31-F2), Verdict digest (V31-F3), OTG auto-pause on death (V31-F4), Copy verdict as text (V31-F5).

### 6 New High-Value Absent Features (Verified Absent at `606f52a8`)

1. **"Safe to Vendor / Disenchant" Bag Clearance Guard (at Merchants & in Upgrades).**
   - *Absence verified:* `MERCHANT_SHOW|safeToSell|disenchant|junkSell|UseContainerItem` = **0 hits** in pack-owned Lua.
   - *Player friction solved:* After a dungeon or quest loop, players stare at 15 green/blue drops in their bags wondering *"Is this an off-spec upgrade? Is it part of a Best-in-Bags swap combo? Or can I safely vendor/DE it?"* Touchstone + OffSpec + BestSet already have all three answers. A non-destructive badge/filter ("Safe to vendor — not main, off-spec, or Best-in-Bags") — never auto-selling without an explicit player action — eliminates post-run bag anxiety and accidental vendoring of combo pieces.

2. **Stat-Cap Proximity Gauges (Hit / Expertise / Defense Crit-Immunity / DW White Crit Cap) on Home & Gear Radar.**
   - *Absence verified:* `capBar|capProgress|hitCapBar|critImmuneBar|toRaidCap` = **0 hits** in pack-owned Lua; `HearthTab.lua` renders `T.Bar` only for XP and professions.
   - *Player friction solved:* Touchstone's models already know your exact live Hit %, Expertise %, Defense vs `440` crit immunity, and Dual-Wield white crit ceiling (`Physical.lua:1228`, `Tank.lua`), yet the player never sees how close they are to a breakpoint. Compact `T.Bar` gauges (`Hit 6.2% / 8.0% — 1.8% to raid cap`, `Defense 425 / 440 — 15 short of crit-immune`) turn abstract "Seek: Hit" text into an instant shopping target.

3. **Best-in-Bags User Slot-Lock / Pin ("Keep this item equipped").**
   - *Absence verified:* `BestSet.lua:1934, 2037` already carries an internal `lockedSlots` table for unjudgeable items, but `BestSetView.lua` has **0** lock/pin UI controls and `BestSet.SearchLive(opts)` (`BestSet.lua:3398-3570`) accepts no `userLockedSlots` option (`lockSlot|pinSlot|excludedItems` = **0 hits**).
   - *Player friction solved:* Players routinely want to keep a specific piece on (Carrot on a Stick, an on-use trinket, a 2-piece set bonus, a fire-resist ring, or a weapon they are leveling skill on) while optimizing the other 17 slots. Exposing a one-click padlock toggle per slot on the Best-in-Bags view wires directly into `BestSet.lua`'s existing `lockedSlots` plumbing and solves the #1 real-world reason players ignore Best-in-Bags proposals.

4. **Calm UI Missing Buff Alerts — Consumable, Food & Temporary Weapon Oil/Stone Reminders (Opt-In Sub-Check).**
   - *Absence verified:* `Well Fed|Sharpening Stone|Weightstone|Wizard Oil|Mana Oil|Elixir|Flask` = **0 hits** in pack-owned Lua.
   - *Player friction solved:* `BuffAlerts.lua` catches class buffs, Rogue poisons, and Shaman imbues, but dungeons and raids also hinge on Well Fed, Wizard/Mana Oil, Sharpening/Weightstones, and Elixirs/Flasks. Adding an opt-in, bag-gated consumable check (only alerts inside instances when the player actually carries the consumable in bags, using `C_Item.GetItemInfo` — never nagging when bags are empty) turns BuffAlerts into a complete pre-pull readiness strip.

5. **Direct Candidate-vs-Candidate Comparison ("Pin & Compare Any Two Items").**
   - *Absence verified:* `comparePair|compareTwo|pinCompare|vsLink` = **0 hits** in pack-owned Lua; every judge path compares candidate vs currently equipped slot only.
   - *Player friction solved:* At the Auction House, crafting table, or multi-choice quest screen, players constantly face *"Both Item A and Item B are Upgrades over my worn belt — which of the two is better?"* Allowing a player to pin any hovered item link as the temporary baseline and hover a second item to run the exact `Verdict`/authority comparator directly between A and B removes mental subtraction across two separate tooltips.

6. **Drop Wishlist Integrated with `Sources` + `GearRadar`.**
   - *Absence verified:* `wishlist|wishList|watchItem|pinnedDrop|targetDrop` = **0 hits** in pack-owned Lua.
   - *Player friction solved:* `Modules/Sources/Core.lua` already tracks where items drop and `GearRadar` flags your weakest slots, yet there is no way to star a specific upgrade target ("track Hand of Justice in BRD") and surface it on Home when entering that dungeon/zone or highlight it in `LootRoll` when it drops.

**PROGRESS — sections done: 1, 2, 6, 3, 4, 5 · next: 7 · commit: 606f52a8698a9be37f3e46d9d3ad847ca0ec7477**

---

## 7. Prioritized Roadmap & What to Skip

### Fixes — Critical

None. (**0 criticals** at `606f52a8`; core verdict, combat-secret, and Best-in-Bags paths are sound.)

### Fixes — Medium (Quick Wins first)

| Order | ID | Item | Effort |
|---|---|---|---|
| 1 | **N-04** | Fix `NP._deferredUnits[unit]` `C_Timer.After` latch in `Nameplates.lua:517-528` (Contract 17) | quick win (2 lines) |
| 2 | **N-01** | Use `C_Item.GetItemInfo` (+ `info.hyperlink` fallback) in `BuffAlerts.lua:671-718` so Rogue poisons detect on 16001 | quick win (10 lines) |
| 3 | **N-05** | Remove `UNIT_HEALTH` / `UNIT_POWER_UPDATE` from `Nameplates.lua:543, 548` and stop running `SetFont` on every combat event | quick win (15 lines) |
| 4 | **N-02** | Cache non-secret `isCaster` per plate in `CHROME[uf]` so caster blue (`#3898FF`) and `MANA` survive combat start on 16001 | small |
| 5 | **N-03** | Resolve Objective Tracker Contract 14 divergence (either align contract wording to static hide or add combat-only fade option) | owner ruling + small |
| 6 | **Hark-A-10 / R-16** | Carried: unify 3 primary text creams → 2 roles (`#EDE3CB` body, `#F8E7BF` headings/active; patch-lane half for `Constants.lua`) | quick win |
| 7 | **Hark-A-07 / R-15** | Carried: swap `frameBorder.primary` → `137057` (only if owner overrules `Theme.lua:586` rationale) | quick win (1 token) |
| 8 | **R-31** | Carried `[vendored — patch-lane]`: frame-budget `ChestAdvisor.scan()` | medium (vendor) |

### Fixes — Low (Quick Wins first)

| Order | ID | Item | Effort |
|---|---|---|---|
| 9 | **N-07** | Split `baseDps` into melee vs spell inside `Physical.lua:1404-1417` `drivingTerm()` so pure spell/Int Ret & Enhancement swaps say `"spell power"` | quick win (10 lines) |
| 10 | **N-06** | Defer `BA._bar:Hide()` to `PLAYER_REGEN_ENABLED` when `BuffAlerts.Disable()` is called in combat | quick win (8 lines) |
| 11 | **N-08** | Route caught `pcall` errors in `CalmUI/Core.lua` and `BestSetView.lua:538-543` to `pkg.ReportCaughtError` | quick win (6 lines) |
| 12 | **N-11** | Harden `tests/theme_tokens_spec.lua:285-289` `FRAME_OR_COLOUR` to catch `pcall(CreateFrame, ...)` and add `LootRoll`/`QuestRewards` | quick win |
| 13 | **N-10** | Move `Chat.lua` / `Tooltips.lua` `_calmSkin` flags into module-local weak-keyed tables (match `Nameplates.lua` taint hygiene) | small |
| 14 | **N-09** | Migrate `CalmUITab.lua` buttons to `T.Button`, delete dead `cb._mark`, add Disable button, align to `T.space` | small |
| 15 | **Hark-A-13/14/17/19, Qwen-V14/V15, R-08, R-14, R-25, R-30, R-32, R-33** | Carried lows (crest clamp, duplicate brand, GearRadar dead card, Options scroll, Forager double corners, `focusSeek` clamp, dead tokens, OTG Open button, OTG dirty flag, vendored scroll cue, live probes) | mixed |

### Improvements — Ranked by Player Gain (Quick Wins first within tier)

| Order | ID | Improvement |
|---|---|---|
| 1 | **NEW-1** | Best-in-Bags user slot-lock / pin (`lockedSlots` already exists in `BestSet.lua` — huge friction relief, small build) |
| 2 | **NEW-2** | "Safe to Vendor / Disenchant" bag clearance indicator (not main, off-spec, or Best-in-Bags) |
| 3 | **NEW-3** | Stat-cap proximity `T.Bar` gauges (Hit / Expertise / Defense crit-immunity / DW crit cap) on Home & Gear Radar |
| 4 | **NEW-4** | Direct Candidate-vs-Candidate comparison ("Pin & compare two items" at AH / quests / crafting) |
| 5 | **CARRIED** | Enchant/gem what-if (V31-F1) · Per-spec gear sets (V31-F2) · Forager search/filter (Bruce-F-B) · Window toggle keybinding (Bruce-F-D) · Pack launcher / minimap button (Hark-N-01) |
| 6 | **NEW-5** | Calm UI BuffAlerts opt-in bag-gated Consumable / Food / Oil / Stone reminder inside instances |
| 7 | **NEW-6** | Drop Wishlist over `Sources` + `GearRadar` (pin target drops, highlight on `LootRoll`) |
| 8 | **CARRIED** | Right-click menus + shift-click linking (Hark-N-02) · OTG history viewer (P1) · Best-in-Bags Equip-all (P2) · Verdict digest (V31-F3) · OTG auto-pause on death (V31-F4) · Copy verdict as text (V31-F5) · Durability warning (Hark-N-03) · Window scale slider + `T.Slider` (Bruce-V1) · XP/hour (Hark-N-05) · Forager item tooltips (Hark-N-06) · Auto-hide in combat (Bruce-F-A) |

### What to Skip

- **Full visual reskin or new UI framework:** The craft palette + `Theme.lua` token guard hold at 0 leaks across 47 files; replacing them would be pure churn.
- **Direct edits under `MightiePack/Modules/Touchstone/`:** Always go through `tools/touchstone-patches/` (`COPY 4 / PATCH 12`).
- **Third-party libraries (`AceGUI`, `LibStub`, `LibDBIcon`):** The library-free footprint is a major stability win on Forever 16001.
- **Auto-selling / auto-choosing quest rewards / auto-rolling loot:** Violates Contracts 10–11 and player trust; always mark, never act without a click.
- **Price-aware AH verdicts:** Contract 7 is verdict-only by design.
- **Re-litigating parked or ruled items:** Forager map routes (PR #374), SpiritCal prompt gating, Rogue/Priest/Fury baseline rulings, SS cast-cadence divisor (already in flight on `ss-cast-cadence-divisor`), and trinket utility-line refusals (working as designed per Contract 1).
- **Custom draggable scrollbars (`R-02`) or `T.Slider` (`R-01`) in isolation:** Only build `T.Slider` if window-scale (`Bruce-V1`) is picked; wheel + painted thumb is already sufficient for short lists.
- **Per-frame `OnUpdate` animations or nameplate health-bar polling:** Keep Calm UI 100% event-driven and zero-`OnUpdate`.

### Approval Pick-List (approve by ID)

- **N-04** — Fix `Nameplates.lua` `_deferredUnits` `C_Timer.After` latch (medium fix, quick win)
- **N-01** — Fix `BuffAlerts.lua` `findBagPoison()` to use `C_Item.GetItemInfo` on 16001 (medium fix, quick win)
- **N-05** — Drop `UNIT_HEALTH`/`UNIT_POWER_UPDATE` storm + per-tick `SetFont` in `Nameplates.lua` (medium fix, quick win)
- **N-02** — Cache non-secret `isCaster` per plate so caster blue survives combat start (medium fix, small)
- **N-03** — Objective Tracker Contract 14 alignment vs combat-only fade option (medium, owner ruling)
- **N-07** — `Physical.lua` `drivingTerm()` reports `"spell power"` on pure spell/Int Ret & Enh swaps (low fix, quick win)
- **N-06** — Defer `BuffAlerts` `BA._bar:Hide()` to `PLAYER_REGEN_ENABLED` when disabled in combat (low fix, quick win)
- **N-08** — Wire `pkg.ReportCaughtError` into `CalmUI/Core.lua` and `BestSetView.lua` (low fix, quick win)
- **N-11** — Catch `pcall(CreateFrame, ...)` in `theme_tokens_spec.lua` coverage guard (low fix, quick win)
- **N-10** — Move `Chat.lua`/`Tooltips.lua` `_calmSkin` onto weak-keyed tables (low fix, small)
- **N-09** — Migrate `CalmUITab.lua` onto `T.Button`, add Disable button, clean `_mark` & grid offsets (low fix, small)
- **NEW-1** — Best-in-Bags user slot-lock / pin (improvement, high gain, small)
- **NEW-2** — "Safe to Vendor / Disenchant" bag clearance indicator (improvement, high gain)
- **NEW-3** — Stat-cap proximity `T.Bar` gauges on Home & Gear Radar (improvement, high gain)
- **NEW-4** — Direct Candidate-vs-Candidate two-item compare (improvement, high gain)
- **NEW-5** — Calm UI BuffAlerts bag-gated Consumable/Oil/Food reminder in instances (improvement)
- **NEW-6** — Drop Wishlist linking `Sources` + `GearRadar` + `LootRoll` (improvement)
- **CARRIED-FIXES** — Pick individually from `Hark-A-10/R-16`, `Hark-A-07/R-15`, `Hark-A-13/14/17/19`, `Qwen-V14/V15`, `R-08`, `R-14`, `R-25`, `R-30`, `R-31`, `R-32`, `R-33`
- **CARRIED-FEATURES** — Pick individually from `V31-F1..F5`, `P1`, `P2`, `P8`, `P12`, `Bruce-F-A..I`, `Hark-N-01..07`, `Qwen-F-G`

**PROGRESS — sections done: 1, 2, 6, 3, 4, 5, 7 · next: 8 · commit: 606f52a8698a9be37f3e46d9d3ad847ca0ec7477**

---

## 8. The Vision — 100x

*(Unconstrained by design — brand-new directions welcome alongside extensions of what exists.)*

1. **The Living Character Digital Twin (Self-Calibrating Mechanics Engine).**
   - *What the player gets:* An engine that stops relying on hand-maintained spreadsheets or web guides whenever Blizzard hotfixes Forever — because it *calibrates itself from your own character* just like `SpiritCal` already calibrates Spirit regen. Equip a piece with +Spell Power, cast two spells out of combat, and the addon measures the exact tooltip delta (coefficients, talent multipliers, armour curves, spell ranks, crit scaling) and locks them into a personal, version-stamped Forever Truth Table.
   - *What becomes possible:* Day-zero accuracy on every Forever hotfix or custom class rework before any guide or Wowhead page updates — and an opt-in export button ("Share my verified measurements") that turns the community into a crowdsourced, mathematically verified Forever mechanics database. *(Grows out of `SpiritCal` + `Probe`.)*

2. **Full-Character Upgrade Planner ("Road to Raid-Ready" Graph).**
   - *What the player gets:* Instead of only reacting to drops in your bags, MightiePack maps the shortest path from your *exact current character* to your next major milestone (e.g., "Crit-immune for Heroics/Raids" or "+12% DPS before Molten Core") across dungeons, quests, reputations, crafted recipes, and the Auction House — ranking every attainable item in the game by **marginal gain per hour of effort**.
   - *What becomes possible:* Opening your Home tab and seeing: *"Your 3 biggest upgrades right now: (1) Quest 'X' in Plaguelands (+3.4%, 25 min), (2) Craft 'Y' — you already have 60% of mats in bags (+2.1%, 40g), (3) BRD Emperor run (+1.9% + finishes Hit cap)."* Every module in the pack — Touchstone math, Gear Radar, Sources, Forager, OnTheGrind prices — fuses into one coherent progression GPS. *(Grows out of `Touchstone` + `GearRadar` + `Sources` + `Forager` + `OnTheGrind`.)*

3. **Zero-Gold-Wasted Auction House Sniper & Upgrade-Per-Gold Market Lens.**
   - *What the player gets:* While browsing the default Auction House (or scanning a slot), every listed upgrade is scored not just as `+2.4%`, but as **upgrade gain per gold spent** — alongside a visual "diminishing returns frontier" showing which single 15g cloak beats a 400g epic in raw `% per gold`, plus a one-click shopping list of the cheapest AH + craft upgrades to plug your current stat-cap holes.
   - *What becomes possible:* Budget-aware gearing: *"You have 120g. Buying these 3 specific AH items right now gives you +8.7% DPS; spending all 120g on that one epic gives +2.9%."* *(Entirely new synthesis — stays strictly opt-in alongside Contract 7's pure verdict line.)*

4. **The "Whole-Account Warband" Quartermaster.**
   - *What the player gets:* Every character you log into snapshots their worn gear, bank, bags, professions, recipes, and spec models into `MightiePackDB`. Hover a BoE drop on your Paladin and see: *"Not an upgrade for you — **+4.8% Upgrade for your Lv44 Rogue (Shadowstep)**, and your Tailor can craft the matching wrists with mats sitting in your Mage's bank."*
   - *What becomes possible:* Your entire roster behaves like one intelligent guild bank and crafting co-pilot with zero external websites, zero alt-logging guesswork, and instant mail-to-alt suggestions. *(Entirely new.)*

5. **Interactive "Why?" Proof Inspector & Trade-Off Sandbox.**
   - *What the player gets:* Shift-clicking any Touchstone verdict opens an interactive visual waterfall showing *exact* bar contributions (`+1.4% AP`, `+0.6% Ret Spell Channel [Seal 0.21 + JoR 0.30 + HS 0.11]`, `-0.8% Crit`, `±0.15% uncertainty band`), with live toggles for buffs, fight length, enchant/gem what-ifs, and target level.
   - *What becomes possible:* Players stop treating gear addons as black boxes — they actually *learn* why a slower weapon, a Hit breakpoint, or Champion of the Light Intellect beats raw item level, and can test hypothetical gear + enchant combinations before spending 200g on an enchant. *(Grows out of `Physical.lua`'s new `breakdown` + `Verdict` perturbation engine.)*

6. **Dynamic, Context-Aware Calm HUD ("Focus Modes").**
   - *What the player gets:* Calm UI evolves from static toggles into automatic **environmental moods** — *City/Auction* (full utility, crisp crafting/AH tooltips, zero combat clutter), *Questing/Farming* (OnTheGrind + Forager + XP overlay active, relaxed nameplates), and *Dungeon/Raid Pull* (non-essential panels fade, buff/consumable readiness strip upfront out of combat, high-contrast caster/aggro/interrupt clarity the second the pull starts).
   - *What becomes possible:* Zero manual toggling between activities — the interface breathes with what you are actually doing in Azeroth. *(Grows out of `CalmUI` + `OnTheGrind` + `Forager`.)*

7. **Procedural Local Raid/Dungeon Post-Mortem & Loot Advisor (Zero Comms, Zero Combat-Log Dependency).**
   - *What the player gets:* After every dungeon or session, a clean 30-second recap card in Hearth: XP & gold earned, upgrades looted vs missed, mana/spirit efficiency, buff uptime between pulls, and the single highest-leverage gear or prep change before the next run.
   - *What becomes possible:* A private, zero-drama personal coach that celebrates progress and points out the next lever to pull — completely local, respectful of Forever's 16001 constraints. *(Entirely new.)*

### The Single Most Ambitious Item to Build First — and Why

**Build first: #2 — The Full-Character Upgrade Planner ("Road to Raid-Ready" Graph) paired with #1's Self-Calibrating Truth Layer — starting with #2 as the flagship player experience.**

Why **#2** first: Every competitor in WoW (Pawn, SimulationCraft, BiS lists) is either *blind to your current gear* (static BiS lists that ignore your Hit cap and budget) or *reactive only* (only judges items already in your bags). MightiePack is uniquely positioned because it **already owns every ingredient of the graph under one roof**: exact counterfactual math (`Touchstone` + all 4 authority models + `BestSet`), slot weakness ranking (`GearRadar`), drop locations (`Sources`), gathering spots (`Forager`), and live market pricing (`OnTheGrind/PriceSources`). Unifying them into *"Here are the 3 highest-impact things you can go get right now — quest, craft, AH, or dungeon — computed against your exact live character"* transforms MightiePack from a **tooltip calculator** into an **irreplaceable progression co-pilot** that nothing else in WoW: Forever can touch.

**PROGRESS — sections done: 1, 2, 6, 3, 4, 5, 7, 8 · next: — (complete) · commit: 606f52a8698a9be37f3e46d9d3ad847ca0ec7477**

---

### What Could Not Be Verified From Source (Client / Environment Only)

- **Live 16001 client probes:** Whether Forever 16001 populates a non-standard `info.itemName` field on `C_Container.GetContainerItemInfo` (**N-01**); live visual overlap/clipping on crest/plaque (**Hark-A-13**), Forager double corners (**Qwen-V14**), and `focusSeek` width (**Qwen-V15**); `GetQuestLogChoiceInfo`/`GetQuestLogRewardInfo` 2nd arg (**R-32**); pooled Professions reagent slot button taint (**R-33**); and live `debugprofilestop()` cost of `ChestAdvisor.scan()` (**R-31**).
- **Local Python-dependent specs:** `sync_touchstone_patch_spec.lua`, `touchstone_gen_postcap_parse_spec.lua`, and `touchstone_pin_checks_spec.lua` could not run under `python3` in this shell (`exit 9009`), though the underlying `COPY 4 / PATCH 12` SHA-256 + reverse-patch check was independently verified via Node.js with 0 errors.

---

## 2026-12-27 — Chloe (deepseek-v4.1-flash:1214-cloud) — `b5a751c` (revert of #438)

Filed by the build seat (`default` profile, cloud seat) on the owner's word
(Jeremy, Dec 27 2026: "fix it"). Records a **false** verdict on the Dec 27
key-bindings finding so future audits skip it unless the code at that line
changes.

**ID note:** finding IDs are namespaced by audit and collide across audits.
This `R-01` (bindings) is the Dec 27 key-bindings finding filed on the #438
chain (cards `t_ce7bca02` build / `t_c4e8ed0d` audit / `t_abc62f39` merge
gate); it is **not** the `R-01` (Theme slider — no `T.Slider`) from the
Dec 11 Hark/Qwen round quoted earlier in this log. Cite this one as
`R-01 (bindings)` where the two could be confused.

### R-01 (bindings) — key bindings, `Bindings.xml` — **false** *(the TOC premise only — see final disposition at the end of this log)*

> **Final disposition (Dec 27 2026, later the same day).** The *finding* was real — the keybind never registered — but not for the reason filed. The **false** verdict above stands only for the TOC premise (PR #438, reverted by #440). **Root cause: the binding carried no `category=` attribute.** See "R-01 (bindings) — final disposition" at the end of this log.



- **R-01 (bindings) · false · finding as filed: "`MightiePack/Bindings.xml` is missing from `MightiePack/MightiePack.toc`, so the Proof Inspector keybind `MIGHTIEPACK_PROOF_INSPECT` never registers — the client only loads XML named in the TOC."** Status: **false** — a false positive; the premise was wrong. **`Bindings.xml` is auto-loaded by name and must NOT be a TOC entry.**
- **Evidence (live 16001 client, build 71619, Dec 27 2026).** PR #438 (merged `0a97f24`, head `6f6a747`; commit `1457124` added `Bindings.xml` to `MightiePack/MightiePack.toc` at line 14, before `Core.lua`) made the client error on **every load**: `Bindings.xml:2 Unrecognized XML: Binding`, plus `Unrecognized XML attribute: name` and `Unrecognized XML attribute: header`. A TOC-listed `.xml` is parsed as UI XML, and `<Binding>` is not a UI element. Key Bindings (full list, screenshot-checked) showed **no MightiePack section**.
- **Control case, same machine.** TradeSkillMaster ships a root `Bindings.xml`, its TOC does not mention Bindings, and its Key Bindings section appears fine.
- **Fix.** The TOC line is removed (restores the #437-era TOC). `tests/umbrella_spec.lua` pins `ErrorHandler.lua` #1 / `Core.lua` #2 / `Modules.lua` #3 again, and `tests/proof_inspector_entries_spec.lua` now pins `Bindings.xml` as **ABSENT** from the TOC — that new check fails on `b5a751c` (RED on base). `MightiePack/Bindings.xml` itself is untouched. The #438 harness companion (commit `6f6a747`, TOC loaders skipping non-`.lua` entries) is kept — correct on its own merits.
- **Cards.** #438 chain — build `t_ce7bca02` (Milo), audit `t_c4e8ed0d` (Ruth), merge `t_abc62f39` (Jeremy's word). Revert chain — build `t_fd39d1c0` (default/cloud seat), audit `t_2c7c794b` (Ruth), merge `t_f8026314` (Jeremy's word, blocked / not armed).
- **Acceptance (after merge + install).** Owner does a **FULL client restart** (bindings may scan only at startup; every test so far was a `/reload`), then checks Key Bindings for the MightiePack section. Present → the binding worked by auto-load all along, thread closed. Absent → a diagnosis follow-up comparing our `Bindings.xml` to TSM's shape byte-for-byte — no second mechanism guessed before that evidence exists.

---

## 2026-12-27 — Chloe (deepseek-v4.1-flash:1214-cloud) — base `97036ad` (fix on `fix/bindings-category-attr`)

Filed by the build seat (`default` profile, cloud seat) on the card note from
Bruce (Dec 27 2026). Cards: build `t_c6d9ec5e`, audit `t_496c9234` (Ruth),
merge gate `t_10e2d9e8` (unassigned, blocked, **not armed** — Jeremy's word
merges it). Records the **final disposition of `R-01 (bindings)`**; read it
with the revert entry above (`b5a751c`), whose **false** verdict covered the
*filed premise* only.

### R-01 (bindings) — key bindings, `Bindings.xml` — **confirmed** (fix built, not yet merged)

- **Disposition.** Original finding **real** — the Proof Inspector keybind `MIGHTIEPACK_PROOF_INSPECT` did not register (no MightiePack section in Key Bindings). First fix **wrong** — `Bindings.xml` listed in `MightiePack.toc` (PR #438, reverted by #440). **Root cause: the binding carries no `category=` attribute** — the client takes the Key Bindings section name from `category=`, and a binding with only `header=` registers nothing.
- **Evidence (owner acceptance, live 16001 client, build 71619, FULL client restart Dec 27 2026 ~12:47 ET, after #440 was installed).** No Lua/XML errors on load (#440 confirmed good); **no MightiePack section in Key Bindings** — owner scrolled the full list; sections present include AddOns, OpenMap, TradeSkillMaster, Zygor Guides Viewer.
- **Evidence (read of all nine `Bindings.xml` files installed on that machine, Bruce, Dec 27 2026).** MightiePack was the **only** file of the nine with no `category=` attribute: TradeSkillMaster `<Binding name="TSMDestroyBtn" category="TradeSkillMaster">` ✅; Zygor Guides Viewer `header="ZYGORGUIDES" category="Zygor Guides Viewer"` ✅; OpenMap `category="OpenMap"` ✅; ForeverDungeonJournal / LayerSwap / WhisperMessenger `category="<name>"` (same shape); Mastercraft `header="MASTERCRAFT" category="ADDONS"` → lands under `ADDONS`; RXPGuides `category="BINDING_HEADER_RXP..."` on every binding. MightiePack: `<Binding name="MIGHTIEPACK_PROOF_INSPECT" header="MIGHTIEPACK">` — header only ❌. **Mastercraft is the control:** it carries both attributes and its bindings land under the category `category=` names, not under its `header=`.
- **Caveat.** Evidence-backed diagnosis, not yet proven in the client — the proof is the owner's full-restart test after the fix is installed.
- **Fix.** `MightiePack/Bindings.xml` binding line → `<Binding name="MIGHTIEPACK_PROOF_INSPECT" category="MightiePack">`; the inert `header=` attribute dropped (Zygors keeps one beside `category=` and registers fine, so dropping is simplification, not a requirement); binding body unchanged. `Core.lua` untouched — `BINDING_NAME_MIGHTIEPACK_PROOF_INSPECT` stays (it is the row label) and `BINDING_HEADER_MIGHTIEPACK` stays. `MightiePack.toc` untouched (`Bindings.xml` remains out of it).
- **Spec.** `tests/proof_inspector_entries_spec.lua` — the `header="MIGHTIEPACK"` static check is replaced by a `category="MightiePack"` check on the `<Binding ... MIGHTIEPACK_PROOF_INSPECT ...>` tag (1 check RED on `97036ad`, the base file). The #440 pin (`bindingsIdx == nil` — `Bindings.xml` NOT in the TOC) and the umbrella TOC-order pins are untouched. Full suite 351 specs / 7 pre-existing failures (same seven at base); `luac5.1 -p` clean over `MightiePack/**/*.lua`; `tools/sync_touchstone.py --verify-shipped` COPY 4 / PATCH 12.
- **Acceptance (after merge + install, FULL client restart — a `/reload` cannot prove it, bindings enumerate at startup).** **Pass** = no XML errors on load AND a MightiePack section in Key Bindings AND binding a key there and pressing it on a hovered item opens the Proof Inspector. **Fail** = section still absent → stop, no new mechanism guessed; bring the result back to Bruce/Jeremy first.

---

## 2026-12-28 · Glimmer Spellbreak · Ruth · 6af4e22

Whispers audit — 6af4e22 (Dec 28, 2026)

Verdict: HOLD. One blocker — corrupt SavedVariables can kill Enable before the event frame, slash, or filters exist, and a retry then reports success. Everything else is shippable-with-notes. My verdict is advice only — only your named word ships or merges anything.

| Field | Value |
|---|---|
| Date | 2026-12-28 |
| Repo | github.com/jnickles85-bit/NodeTrail |
| Commit | 6af4e22795cabcf670f6e65f2200633c7070d7fa (fetched, detached, clean) |
| Client / .toc | MightiePack/MightiePack.toc:1 → Interface 16001 |
| Model | Runtime shows muse-glimmer-1.5-spellbreak:30b; profile model.default is deepseek-v4.1-flash:1214-cloud — flagging the discrepancy, not asserting either |
| Agent | Ruth (fresh-eyes, read-only) |
| Prior log | docs/AUDIT_FINDINGS.md read first — no Whispers-specific entries exist yet, so nothing Whispers-specific was skipped as confirmed/fixed/false/stale |
| Gates at the pin | TOC 94 listed / 0 missing / 0 orphans; luac5.1 -p clean on all 94 files; all 8 tests/whispers_*_spec.lua + tests/theme_tokens_spec.lua PASS locally (Lua 5.1.5); sync_touchstone.py --verify-shipped → COPY 4 / PATCH 12, exit 0; CI lua completed/success at this exact SHA. luacheck not installed locally — CI-verified only, not reproduced. Not appended to docs/AUDIT_FINDINGS.md (read-only). |

## Findings

### Blocker

**W-01 · blocker · MightiePack/Modules/Whispers/Store.lua:78-80, 397, 643** — a messages array containing a non-table entry passes the usability check, then throws inside ExpireAll and on append. Evidence (live probe, Lua 5.1.5): a conversation whose messages is { {...}, "garbage", 42 } returns IsUsableConversation == true, then ExpireAll throws Store.lua:397: attempt to index local 'message' (a number value) and AppendIncoming throws Store.lua:643: attempt to index local 'existing' (a number value). The Enable-time quarantine (Core.lua:243-269) only checks that messages is a table, not that its entries are. Worse, W.Enable sets W.runtime = rt (Core.lua:823) before Store.ExpireAll (Core.lua:826), so the throw leaves the module half-initialized — and a second Enable returns true early (Core.lua:807-809) without ever registering the event frame, /wm, or filters. A hand-edited or truncated MightiePackWhisperDB bricks the module until the SavedVariables are fixed by hand. Fix class: validate entries in IsUsableConversation (or a dedicated entry-sanitizer that keeps bad entries under _corrupt, matching the record-level pattern), and set W.runtime only after the expire pass succeeds.

### Major

**W-02 · major · MightiePack/Options.lua (zero Whispers hits)** — no settings surface at this pin. Every Whispers setting (hideFromDefaultChat, auto-open, sounds, retention limits) is reachable only via /wm hide and the defaults in Core.lua:40-53. hideFromDefaultChat defaults OFF, so the feature's headline behaviour (hiding default-chat whispers) is undiscoverable from the UI. Note: a settings-surface PR merged after this pin (b2f0d30, #455) — this finding is true at 6af4e22 and may already be addressed on main; verify before acting.

**W-03 · major · MightiePack/Modules/Whispers/Window.lua:2825-2850 + Store.lua:337-343 + Retention.lua:38-40** — typo'd "+ New" targets create permanent empty conversations. StartConversationWith calls Store.EnsureConversation for any parseable name, so one mistyped name leaves a persisted empty thread in the rail. Empty conversations are exempt from eviction (isUnused, Store.lua:337-343) and never expire (Retention.IsExpired keeps timestamp-0 records), so they accumulate in MightiePackWhisperDB forever — only a manual Del removes them. Fix class: don't persist on target entry; create the record on first send/ingest, or expire unused records older than the conversation max age.

**W-04 · major · MightiePack/Modules/Whispers/Send.lua:416-421 + Window.lua (no sendStatus reads)** — a send that fails availability gives the user no feedback. Send.Handle records rt.sendStatusByConversation[key] = Transport.FromStatus("Send unavailable") and returns false; nothing in Window.lua ever reads that field. The text stays in the composer (good), but the Send button, transcript, and status line are unchanged — a user whispering an unresolved Battle.net target gets silence. Same gap for the Send.Handle false return in Win.SendComposer (Window.lua:2909-2923).

### Minor

**W-05 · minor · Pending.lua:243-251** — Pending.Resolve falls back to target+timing matching ignoring text. Two sends to the same target within the 15 s window can consume the wrong entry, and Ingest.HandleOutgoing (Ingest.lua:441-449) then substitutes that entry's text into the stored echo. Documented as "strict then soft"; flagging as a possible misattribution, not asserting it's unintended.

**W-06 · minor · Send.lua:139-158** — OutgoingDelivery.BuildRecord drops battleTag (probe-confirmed: rec.battleTag == nil). Send.Retry (Send.lua:451-472) also omits battleTag from its payload, so BN retry relies entirely on conversation.battleTag. Retry degrades gracefully (returns false, no throw), so this is latent fragility, not a dead-end — but the failed record should carry the tag.

**W-07 · minor · Window.lua:2775-2789** — DeleteActive removes the active conversation immediately, no confirm. Irreversible. (A confirm landed in the post-pin finish pass 6dda7c5; at the pin it is absent.)

**W-08 · minor · Ingest.lua:664-668** — only payload.text == nil is dropped; an empty-string whisper is stored as a message. Contradicts the "only a line with no text at all is dropped" rule at Ingest.lua:661-662.

**W-09 · minor · Store.lua:839-895** — MigrateConversation merges lines without running retention afterward; the target can exceed maxMessagesPerConversation until the next append or Apply.

**W-10 · minor · Window.lua (no needsResolution surface)** — quarantine threads (A1) render as ordinary contacts; nothing in the rail or transcript tells the user a thread is unresolved/ambiguous. The header comment claims they "display, carry needsResolution" — they display, but the user can't tell why.

**W-11 · minor · Window.lua (no empty state)** — first open with no conversations shows an empty rail and empty transcript with no guidance toward + New. Inference on impact: the header has + New, so this is friction, not a dead end.

**W-12 · minor · Core.lua:604-606** — rt.isRestricted is hardcoded false, making the "not restricted" condition in Filters.Sync (Filters.lua:153) vacuous. Asking, not assuming: is the pack deliberately restriction-agnostic on this fork, or should this read a real gate?

**W-13 · minor · Send.lua:349-380** — on a mid-sequence SendLong failure, already-sent parts keep their echoes (stored as outgoing, just without wire metadata) while a delivery="failed" record for the whole text is also stored — the transcript shows both the delivered parts and a failed whole-message line. Acceptable, but worth a deliberate decision.

**W-14 · nit · Store.lua:806-814** — Store.Unpin calls Store.ExpireAll(state) with now = nil, bypassing the injectable state.now and falling back to _G.time/os.time. In-game identical; testability only.

## Verified clean (checked, not assumed)

- Corrupt top-level stores / malformed records: GuardStores + SeedAccountStore + QuarantineMalformedConversations handle non-table DBs and non-usable records correctly — the hole is only W-01's entry-level case.
- Secret-value discipline: ingest sanitizes payloads (withoutSecret, Ingest.lua:67-76); Pending.TargetMatches's bare guid == (Pending.lua:93) is safe in live paths because the payload GUID is sanitized before Resolve and pending entries come from window-supplied values. Transport tag comparisons are pcall'd.
- Theme tokens: all Whispers tokens (bubbleIn/Out, panelDeep, toastCard, sendIdle, dangerMuted, textPrimary/Secondary/Meta, statusGreen, rowHover/Selected, goldDim, whisperRose) resolve through T.pack/T.craft (Theme.lua:159-217, 343-386); theme_tokens_spec's Whispers legs pass. Contrast computed: textPrimary 15.9:1, textSecondary 6.7:1, textMeta 4.8:1, statusGreen 8.1:1, dangerMuted 4.6:1 on panelDeep — all ≥ 4.5:1. (textMeta on bubbleIn is 4.27:1 but that pairing is never used; meta text sits on panelDeep.) Type floor: no sub-11px text found in Window.lua. Off-scale spacing: none flagged — metrics live in M (Window.lua:235-325) on the Carbon scale.
- TOC / load order / SavedVariables: 12 Whispers files listed, all present, load order matches dependencies; MightiePackWhisperDB + MightiePackWhisperCharDB declared (.toc:7-8); media + LICENSE_WHISPERS present and pinned by spec. Registration in Modules.lua:271 + Core.lua:244 (default ON) is correct.
- Event/failsafe handling: dispatch is xpcall-wrapped with a 3-error failsafe that unhides chat (Ingest.lua:615-629); SendCharacterWhisper is correctly called directly, never under pcall (Transport.lua:136-145).
- lastSeenAt (Send.lua:95) is a dead fallback — read but never written anywhere. Harmless; not filed as a defect.

## Could not verify

- In-game behaviour of anything (no client run): whether an offline-player whisper produces exactly ERR_CHAT_PLAYER_NOT_FOUND_S (the only failure system message HandleSystem matches, Ingest.lua:552) — if it produces a different message, WOW sends to offline players fail silently. Needs a live 16001 probe.
- Whether pkg.InCombat() (Core.lua:215) can return a truthy non-true value, which chatLocked (Whispers/Core.lua:536) would pass straight through.

## Improvements (separate from findings)

- Paint sendStatusByConversation in the window — a one-line "Send unavailable" state under the composer. Buys: failed sends stop being silent. Size: small.
- Confirm on Delete — reuse a pack popup pattern. Buys: no accidental history loss. Size: small. (Post-pin 6dda7c5 claims this; verify.)
- Quarantine indicator in the rail — a small marker on needsResolution threads. Buys: users understand ambiguous-name threads instead of suspecting a bug. Size: small.
- Empty-state hint — "No conversations yet — + New to start one" in the transcript well. Buys: first-open clarity. Size: small.
- Defer record creation until first send/ingest — kills the W-03 typo-thread accumulation. Buys: a clean rail and bounded SavedVariables. Size: medium.
- Entry-level SavedVariables sanitizer — the W-01 fix proper. Buys: hand-edited saves can't brick Enable. Size: medium.
- Carry battleTag through BuildRecord + Retry — defense in depth for BN retries. Size: small.
- Empty-string text drop in HandlePayload — one condition. Size: small.

What to skip: no reskin/re-theme proposals (tokens and contrast hold); no changes to the vendored Touchstone tree; no wire protocol / P2 features — out of scope for this pin.

Read-only throughout: git status --porcelain is empty; nothing was edited or appended. This report is ready to append to docs/AUDIT_FINDINGS.md as a new section the moment you say so.

---

## 2026-12-31 · Hark · 501@779f9355 / 502@9986b103 / 503@49d60450

Batch 2 PR audit — Dec 31, 2026. Verdicts at the audited heads: **PR #501 HOLD (3 blockers)**, **PR #502 GO WITH NOTES**, **PR #503 GO**.

### PR #501 (`fix/batch2-generator-and-data` @ `779f9355`) — HOLD

- **B1 · blocker · `data/leveling_stat_priorities.json` (Shaman Elemental & Restoration)** — Both shipped borrowed Druid lines (`Spirit / Spell Power > Intellect / Stamina`, `Spirit / Healing Power > Intellect / Stamina`) under Maxroll attribution, dropping Hit from Elemental. The Maxroll Shaman leveling page (updated Dec 30, 2026) publishes both: Elemental prioritizes weapon upgrades with more Spell Power and gear with Spell Power, Hit, and Crit, with Spirit and Intellect also valuable; Restoration prioritizes weapon upgrades with bonus Healing Done and gear with Intellect, Spirit, and Spell Power / Healing Power. Status: fixing in this round (quoted verbatim from the live page).
- **B2 · blocker · `data/leveling_stat_priorities.json` (Paladin Holy)** — Shipped `Healing Power > Intellect > Stamina` under Maxroll attribution. Maxroll's Paladin leveling page (updated Dec 8, 2026) lists `Healing Power > Intellect > Critical Strike > Spirit`. Status: fixing in this round (quoted verbatim from the live page).
- **B3 · blocker · `tools/gen_wowhead_priorities.py` / Bear raid dedupe** — Dropping Wowhead's trailing duplicate `Defense (Otherwise)` tier on Feral Bear raid promoted Dodge into the bottom tier (`MINOR_LOSS_BOTTOM_TIERS`), turning `+10 Defense (above 440) vs -10 Dodge` into a forgiveness `UPGRADE`. Owner's Bear-list design keeps survival stats out of the forgiven slot. Status: fixing in this round (inert bottom tier preserved; D-08 `fetched = 2026-12-13` timestamp fixes retained).
- **Minor · Warrior `orderNote` attribution** — Weapon Damage first on all three Warrior leveling lists comes from Maxroll's FAQ, not the Stat priority section. Status: fixing in this round.
- **Minor · `PALADIN.ret` Spell Penetration caveat** — Retribution's Spell Penetration tier was removed under P-06, but its not-ranked caveat entry was missing from `data/wowhead_profile_caveats.json`. Status: fixing in this round.
- **Verified clean on #501** — PR #311 (Prot Paladin) and PR #401 (Holy Priest) leveling orders identical to `main` with only D-03 cap values moved; Spell Penetration removal complete across raid, dungeon, and leveling; `LEVELING_WHITE_HIT_CAP` `27 -> 24` correctly leveling-only.

### PR #502 (`fix/batch2-weights-orders-f17` @ `9986b103`) — GO WITH NOTES

- **Note 1 · `MightiePack/Modules/Touchstone/Weights.lua` (`PRIEST.spell` vs `PRIEST.damager`)** — Both keys shared the same `PRIEST_SHADOW` table object, so PRI-05 Shadow overrides reached a priest whose client role literal was unreadable, routing around the `PRIEST.healer` hold. Status: fixing in this round (`PRIEST.spell` gets its own pre-override copy; `PRIEST.damager` keeps PRI-05 overrides).
- **Note 2 · `MightiePack/Modules/Touchstone/Weights.lua` (stale comment)** — The comment above `PRIEST_SHADOW` claiming `DRUID.damager` carries the same ten values is now false after D-07/PRI-05. Status: fixing in this round.
- **Recorded intent (no change)** — `SHM-12` `ORDERS.SHAMAN.spell` (`Strength -> Spirit`) and `HUN-06` `ORDERS.HUNTER.melee` (`Intellect` above `Stamina`) are intended as ruled; `HUNTER.survival` key name stays as shipped.

### PR #503 (`docs/batch2-doc-hygiene` @ `49d60450`) — GO

- Approved unchanged; merges after PR #501.

### Carries (out of scope for Batch 2)

- `SHAMAN.enhancement` still ranks `Spell Piercing` in raid/dungeon — carried to Batch 3 scoping with a stat-definition check; untouched here.
