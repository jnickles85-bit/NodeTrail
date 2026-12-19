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
