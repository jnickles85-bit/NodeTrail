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
