# Changelog

All notable changes to MightiePack. The format follows Keep a Changelog, and the
project uses semantic-ish versioning: the pack version in `MightiePack.toc`
(substituted from the git tag by the packager) is the one CurseForge shows.
Touchstone still carries its own upstream module version, which may appear in
About and diagnostic lines; the Touchstone window header shows the pack version.

## [Unreleased]

### Fixed

- **Stat Focus can report a live tank as crit-immune, and stops claiming every tank is under the cap (H7, Dec 14).** `SF.ReadLive()` passed the advisor's totals, which never carry the tank block — Tank.judge reads those itself — so the crit-immunity regime was unreachable on a live character and fell through to a "Defense probe" fallback that could never be false: Defense still grants miss, dodge, parry and block *above* the cap, so a positive Defense margin is guaranteed at any rating. Every live tank read "below 440 def" (or 435) forever, even at 460. ReadLive now reads `Models.Tank.ReadTotals(spec)` for a tank spec only and passes it on a **copy**, because the table `ca._totals()` returns is the advisor's cached value and is never mutated in place. `regimeFor` reads live Defense from the tank block first and `spec.playerDefense` second, and with neither it reports **nothing** rather than guessing — an honest nil beats a guaranteed lie. The cap is also context-correct now: 435 in a dungeon, 440 in a raid, and **no cap tag while leveling**, per the Dec 13 Prot leveling ruling that tanks do not chase the raid cap while leveling. New spec `stat_focus_tank_regime` (13 checks) drives the real `SF.ReadLive()` with an advisor-shaped totals table that has no tank block, plus the `spec.playerDefense` path, the positive-margin-without-live-Defense control and both leveling cases; removing the tank-totals attach fails the three live legs, and restoring the old probe fallback reproduces "below 440 def" on the control. `stat_focus_spec` (60 checks) and `gear_radar_spec` (270) are unchanged and green.
- **An off-spec verdict judged in combat is no longer replayed after combat ends, and the loot-roll re-judge now evicts it (H6, Dec 14).** The off-spec memo is keyed on the judgement epoch, and two things never move that epoch: combat ending (the advisor only bumps when *this* epoch cached a refusal) and item-data arrival (it rescans). So a verdict judged while the structured read withheld a secret field — PR #307's window, where a worn line drops whole and a Trade-off can read as a false Upgrade — stayed in the memo, and LootRoll's re-judge was answered from it instead of re-judging. An in-combat evaluation is now computed and returned but **never stored**; a clean pre-combat entry can still be read, and an out-of-combat answer still memoises exactly as before. `OffSpec.ClearCache()` is exposed, and LootRoll calls it before refreshing on `PLAYER_REGEN_ENABLED` and on the debounced `GET_ITEM_INFO_RECEIVED` / `ITEM_DATA_LOAD_RESULT` path, so both re-judge windows now see fresh verdicts. New spec `offspec_combat_memo` (115 checks) pins the in-combat no-store, the out-of-combat cache hit, the eviction, and both LootRoll paths through its real `onEvent`; removing the combat guard fails four legs with a stale Upgrade, and removing the item-data eviction fails two. The pack's S4-01 combat-read guard passes with the new helper — all thirteen sites delegate to `pkg.InCombat` with the same fail-closed body.
- **The off-spec is judged as itself, not as the character's active spec (H5, Dec 14).** `OffSpec.BuildSpec` cloned the main spec and swapped only the weights key, role, client role and spec name — every other spec-identity field stayed the main spec's, so an off-spec was partly measured against a character sheet that isn't its own. `talentTree` leaked the active tree, and since `Verdict.specNamesHealer` reads it, a Prot main spec made *any* off-spec answer "the talents named this", while a Gear-for main spec with no tree left a deliberately chosen Healer off-spec blocked at the leveling gate; `recordedRole` carried `/up role melee` onto a healer off-spec (blocking healer arbitration outright) and `spell` the other way; `name` stayed the main spec's, so an Assassination off-spec was measured under "Combat" by `Verdict.substantiated` and the rogue dagger policy; the label rendered the main spec's name; and a failed `classRoleOrder` lookup left the main spec's order in place, judging a spell off-spec on a melee order. Every identity field is now taken from the chosen off-spec or cleared — name, label, `profileSource`, talent tree, recorded role (`spell` only for an explicitly chosen Healer off-spec) and order — while class, level, context and the live caps still come from the character. New spec `offspec_buildspec_fields_spec` (118 checks) drives the real `Verdict.healingContext` / `healerRoleHint` and covers the healer-over-melee, healer-over-nothing-recorded, non-healer-over-healer, rogue spec-name and order-fallback cases; on the pre-fix builder 14 of its legs fail. `offspec_verdicts`, `loot_roll_offspec_bridge` and `quest_reward_badges` are unchanged and green.
- **Combat ending no longer leaves the bag judgements orphaned until an unrelated event scans (H4, Dec 14).** When this epoch's totals cache held an in-combat refusal, `PLAYER_REGEN_ENABLED` invalidated the judgements — which bumps the judgement epoch, and both `_judgement` and `servedRow` refuse any row stamped with the old one. But the scan only ran when `_scanDeferred` was already set, and nothing defers a scan if no bag or totals event happened to fire during the fight. In that state every bag arrow, tooltip, Upgrades row and GearAPI answer went blank the moment combat ended, and stayed blank until some unrelated event triggered a scan. The invalidation arm now requests the scan explicitly; the deferred-scan block below runs it out of combat, re-reads the totals and repopulates the rows at the new epoch, and `scan()` clears the flag itself. A healthy cached reading still neither invalidates nor scans — combat ending is no evidence the numbers moved. New section I in `touchstone_postcombat_epoch_spec` (68 checks) seeds the orphaned state and asserts the scan runs, enters at the bumped epoch, clears the flag and retires the stale row, with a healthy-cache control alongside; removing the added line fails I6 and I7. Sections A–H are unchanged and green.
- **A floored loss can no longer hide a bigger one from the reverse tier (audit H2).** #315 settled that rule in the gain fence and stopped there. The pool the fences measure against drops the words the pool fence floored, and a SpellPower read is resolved against the SpellDamage pool — so flooring a 2-point SpellDamage loss deleted the entry an 18-point SpellPower loss is measured by. The reverse tier still read that reduced pool. On a pair whose dominant gain is over 10% of its pool (too large for the gain fence to run) and whose SpellPower loss was set aside as unmeasurable, the tier found no deciding loss at all and the pair read Upgrade — an 18-point loss, 60% of the pool, riding through as a side effect of a floored sibling. `computeReverseTier` now takes the pool as it arrived and falls back to it: for the loss scan only above the loss's own minimum (the floor's limit, unchanged — a 5-point SpellPower loss still upgrades), and for the two gain scans whenever the reduced pool has no reading at all, because a gain is never floored. The Shadow Priest drive reads Trade-off decided by Spell Power, and a pair whose spell-power GAIN was the thing the reduced pool could not read now lifts to Upgrade through the B-floor's sum. A new spec (`touchstone_reverse_tier_floored_sibling_spec`) pins all three — it fails on the pre-fix tree on 12 of its 23 checks — and pins both call sites: the negated pair's probe carries the same argument, which this pair cannot drive, at the source.
- **A dropdown built or opened in combat no longer makes a combat-protected call (audit H1).** `Frame:SetPropagateKeyboardInput` is protected on this client — in combat it raises `ADDON_ACTION_BLOCKED` even inside `pcall`, so wrapping the call was never the guard it looked like. `T.Dropdown` made that call in three places: when the menu was created, on every open (the Escape re-arm), and in the Escape handler — and only the handler checked combat. A dropdown on a page first shown in combat (Pack Settings opened mid-pull) therefore fired the protected call twice. All three now go through one `setPropagate` helper that makes no call in combat: the menu still opens, Escape still closes it, `EnableKeyboard` is still set, and the first open out of combat re-arms propagation. The `dropdown_window_spec` K4 combat leg read the call count *after* creation and the open, by which point it had already reached 2, so no count could move and neither call could be seen; it now checks each site where it fires and carries a recovery leg, and removing the guard from the open or from creation fails it.
- **The standalone Touchstone addon loads again when MightiePack sits beside it in AddOns (audit C1, Neon's first fix).** `MightiePack` sorts before `Touchstone` (M < T), so the client loads the pack first, and the pack's duplicate-load guard sets the pin's own opt-out flag — `TouchstoneSkip` — to keep its sixteen vendored files inert. Nothing cleared that flag, so it was still true a moment later when the client reached the standalone Touchstone, whose own files open with the same `if TouchstoneSkip then return end` guard: they returned early too, and both copies were dead. A new pack-owned file, `Modules/Touchstone/BootstrapEnd.lua`, clears the pin's flag immediately after the last vendored file (`Core.lua`) loads. The pack's own record of the same answer — `MightiePackTouchstoneSkip` and `pkg.TouchstoneDetection`, which `Modules.lua` reads to keep the vendored copy inert and to say why — is left exactly as Bootstrap set it. A new spec (`touchstone_skip_cleanup_spec`) pins the toc order, drives both cases through Bootstrap, a guard-first chunk and BootstrapEnd, and fails if the clear goes missing.

## [0.4.13-beta] - 2026-12-13

### Fixed

- **A low-ranked stat can no longer carry a pair to Upgrade on its own (Jeremy's live Agility reads, Dec 13).** On his level-47 Protection paladin, three swaps read "Upgrade — decided by Agility" — Agility sits tenth of thirteen on the Prot list — because the mirror tier compared pool shares alone: his Agility pool is small (~75), so a +10 Agility gain's share outweighed combined losses of Stamina, Intellect and spell power drawn from bigger pools. The tier now converts only when the gain that carries the pair ranks in the TOP HALF of the list it was judged on, and only when that gain's share beats the pair's combined other priced losses by 5-to-4, not by a hair. His three pairs now read Trade-off (the cape and Khan's Mantle stopped by the rank gate, the shoulders by the margin); the Vanadium ring still reads Trade-off decided by Stamina; the Dec 3 healer pair an earlier ruling stands on (Windchaser Cuffs over Elder's Bracers, 1.37-to-1 against its combined losses) still upgrades — and Silkstream Cuffs, the other Dec 4 pair, at 1.19-to-1 against its combined losses, now stops at Trade-off: the margin's named cost, accepted when the margin was set. A full-corpus run moved 9,825 of 164,458 synthetic pairs, every flip Upgrade → Trade-off and none the other way; a new spec (touchstone_mirror_tier_gate) pins the gate, the margin, and his live pairs at his real pools, and the mirror corpus specs were re-pinned with the movement recorded in them.

- **Touchstone's judging models fixed in four places (Neon audit PR 1, #314 — this entry was owed since that merge).** The Caster model used the old 16% spell-hit cap; Forever's caps are the full 17% raid / 6% dungeon / 4% leveling miss rates, and it now reads your gear's spell-hit rating instead of ignoring it. The Healer model now arbitrates combined and split spell lines the way the Caster model does, and Holy Paladin's Illumination refund is priced at its current 70%. The Physical model prices a hunter's ranged weapon damage properly (it read a word the parser never writes, so it priced zero), prices Feral Cat's feral attack power, stops paying crit above the white-swing cap, and reads your real Haste instead of a hardcoded zero. The Tank model prices Bonus Armor, and Stat Focus reads the 435 dungeon Defense cap in dungeon context. Underneath, the pool builder now yields the Crit, Hit and Expertise pools it previously never populated.

- **A floored spell loss can no longer hide a second, bigger loss (#315, the #314 follow-up).** The tiny-loss floor removed a small Spell Damage loss from the weighing pool — and a real 18-point Spell Power loss on the same pair was measured through that same pool entry, so it vanished too, and pairs read Upgrade that should have read Trade-off. The gain fence now falls back to the real pool for any loss above its own minimum. Twenty-four pairs moved in all — twelve more of the same shape had been mis-read since before the floor existed; all twenty-four now read Trade-off with the Spell Power loss measured.

- **The Gear Radar no longer repaints once per item on a gear swap (audit C08).** Its event hook repainted synchronously on every equipment-change event, and that event fires per slot — a full set swap repainted the radar a dozen times in a burst. The cache still invalidates the moment an event lands, but the repaint now coalesces behind the same 0.3-second debounce Home already uses for the same events (with the same timer fallback), so a burst costs one repaint.

- **A malformed saved Forager spot can no longer break the recorder (audit C12).** The finds store is saved data, and the dedupe walk indexed every stored entry as a spot table — one entry that isn't (a corrupt or legacy save) threw inside the recorder on every loot-window close that recorded a covered material, forever. The pin and nearest-spot readers already skipped entries that are not tables; the recorder now does the same, and valid spots around a malformed entry dedupe exactly as before.

- **The Stat Focus strip hides when its read fails instead of painting the last good numbers as live (audit C17).** Out of combat, a failed read (the spec build, the totals, or the evaluation throwing) served the cached result, so the strip could go on showing pre-failure numbers indefinitely with nothing saying they were stale. A failed out-of-combat read now answers nothing and the strip hides; in combat the cache is still the answer, which is what it exists for.

- **The status surfaces say "unknown" for what they did not establish (audit C20, C16, F12 + C21).** The /mp status loot-roll line claimed "on" whenever the feature was enabled and Touchstone was ready — even when its event runtime had failed to start and no badge could ever paint; it now reads "waiting (runtime not armed)" in that state. The Home line printed the snapshot's "Adventurer" placeholder as if it were your class when the client never answered one, and L1 for an unread level; both now say unknown — and the Home panel itself, which wore that same placeholder as your character's name over a fabricated "Level 1", now says "name unknown" / "level unknown" / "class unknown" in the same words. And the bug report's last-resort fallback — the text used when the report builder itself failed — claimed "Lua error: none" directly under "(report builder failed)"; it now says "Lua error: unknown", since a builder that failed never read the error.

- **Dead code removed:** the window's tab-level painter, Forager's profession check, and the OffSpec spec cycler (no callers anywhere in the pack — the off-spec is set from the settings menu, not cycled). Internal only; nothing about the addon's behaviour changes.

### Changed

- **Every class and spec now has a Dungeon stat list, and the endgame lists were refreshed (Neon audit PR 2, #316).** Weapon damage now sits where it belongs on the melee lists — after the Hit/Expertise caps, ahead of crit and stats — on twelve endgame lists, with the matching leveling appends. The healer, physical and caster Raid lists were re-ordered against the current guides (Stamina last on the healer lists), Bear's Raid lists were re-captured from Wowhead's December 6 update, and four standing defects were fixed: Arcane's school damage bundled with its generic line, the hunter specs' generic Attack Power bundled with ranged, and two vestigial leveling-only lines removed. Any line the guides don't print is marked owner-adopted in the data; nothing is dressed as a capture. Weights are unchanged — repricing is the audit's PR 3 and hasn't started.

- **The tank weapon-relief carve-out is now pinned as what it is: a guardrail no shipped list currently engages (audit group 10 / F1).** The audit asked for a fixture proving the carve-out — on a tank profile, a Stamina, Armor or Defense loss is never forgiven by weapon relief — binds on the shipped tank lists. Driving the shipped lists showed it binds nowhere today: the Prot leveling lists (the only Prot lists ranking weapon DPS) carry weapon DPS in their last tier, where relief has nothing below it to forgive, and the bear offensive list ranks none of the three survival stats, so those losses never enter its judgements at all (its defensive sibling reads the same swap the other way). The mechanism itself is alive — the constructed fixtures in the weapon-relief spec fail with the carve-out disabled — so a new spec (touchstone_shipped_tank_lists) pins the shipped lists' geometry and reads exactly as they stand, labelled in its header as not carve-out-sensitive, so a future list change that gives the carve-out live geometry fails there loudly instead of passing unnoticed. Whether the bear offensive list should rank survival stats is a design question, parked for the class deep-dive program. Test-only; no shipped code changed.

## [0.4.12-beta] - 2026-12-13

### Fixed

- **Losing a tiny amount of a stat no longer blocks a clearly better item.** The verdict safety check forgave a loss only while it stayed under a tenth of everything you have of that stat — a pure percentage, and percentages break down when a stat lives on one small item: losing your only +5 Defense piece read as losing 100% of your Defense, and turned a +10 Stamina upgrade into a Trade-off over what is really 0.2% crit reduction. The check now also requires the loss to be a real amount: each stat family has a minimum loss (Defense 9, the primary stats 7, spell power and healing 11, about 1% for the rating stats, 100 for Armor), scaled down at lower levels — three tenths of it at level 18, the full amount at 60 — and a loss at or below that minimum is treated as unmeasured everywhere the check's family weighs it, so it can't sneak back in through the gain-weighing or the yield test either. One huge piece is still protected (losing a 30-Defense item still fences), endgame swaps behave exactly as before (a 15 loss on a 120 pool still fences, an 11 loss was already forgiven), and at low levels the smaller floor keeps small losses honest — a 5-Defense loss at level 15 still fences. A new spec (touchstone_pool_fence_floor) drives the boundary pair and the edges; the mirror-yield corpus spec's residue fixture was re-pinned with the reason recorded in it (its corpora use small synthetic pools, so the floor legitimately promotes pairs there whose only opposition was a tiny loss's outsized share — the safety properties it pins, no collisions and no Upgrade naming a stat you lose, are unchanged).

- **Combined spell lines now net against split lines, so mixed-shape pairs judge on the real numbers.** The tooltip prints the same fact two ways: split ("Increases healing done by up to 80 and damage done by up to 27…") and combined ("Increases damage and healing done … by up to 38"). The parser stored the combined sentence as one lump "Spell Power" number that no split line could ever net against, so a swap that actually gained spell damage could read as giving it up — Jeremy's Skullcrusher Mace against his Diamond-Tip Bludgeon read Trade-off on the claim that he'd lose 17% of his Spell Damage pool, when the swap gains 11. The combined sentence now lands as the same two numbers the split sentence prints (Healing N and Spell Damage N), and every consumer — the tier walk, the fences, the weighted layer, the delta line — nets them with no special cases. Three seams moved with it, all pinned by a new spec (touchstone_combined_spell_line): the weighted layer's Spell Power price now counts Spell Damage too (the mapping the reverse tier already used), so combined lines are worth their damage on caster and tank tables; the four healer tables that bridged Healing 1:1 from their own Spell Power price no longer double-count a combined item's damage half (their Spell Power price is now 0 and the item prices fully through Healing, exactly as the bridge always promised); and the Caster model's fail-closed gate refuses on *excess* healing — healing above the same item's spell damage — instead of raw healing, so combined-line pairs keep their model verdicts while genuinely healing-dedicated items still refuse. Four older specs pinned the lump by name and were re-pinned to the split read; their verdicts are unchanged.

- **Protection paladin priorities now match the Forever guides (Maxroll / Wowhead), in all three contexts.** The pack's Prot lists and prices were a home-grown set that had drifted from every published source. Leveling: Defense now stands third instead of last (losing it for spell power is a real trade-off now, not a free upgrade), Armor and Expertise are ranked, and Strength / weapon damage sit tied at the bottom. Dungeon gets its own list at the level-62 caps (Defense 435, Hit 6%) instead of borrowing the raid list. Everywhere, Defense counts at its published weight — the strongest survival price on the table — but only until you're safely over the crit-immunity line: past the cap it drops to a low slot, and the swap is always judged on the side of the line you'd land on, so a trade can never quietly trick you under it. The weighted prices moved with the lists (Defense up to the published floor, Hit up to its published range, Dodge / Parry / Agility rescaled for the December Stamina change, Strength down, and the never-priced weapon-damage and HP5 leftovers zeroed so dead numbers can't leak into a future judgement; Armor's price stays where it was — it looked unused, but the reverse-tier check does spend it, and cutting it changed verdicts it shouldn't have). Retribution and Holy are untouched, and Champion of the Light stays a Ret-only adjustment — Prot's Intellect keeps its plain ranking.

## [0.4.11-beta] - 2026-12-12

### Fixed

- **Forager's pin dedupe no longer lets one shape of find block the other (audit C09).** A recorded find carries coordinates when the client could position the player, and only a subzone when it could not. The dedupe loop held one mixed test: coord'd finds compared by distance, but the subzone branch fired whenever EITHER side lacked coordinates — so a coord-less find in a subzone blocked every later coord'd find there (that subzone's map pins could never be learned), and a coord'd find likewise blocked every later coord-less one. Whichever shape landed first won the subzone for good. Dedupe now matches like against like: a find is a duplicate only of a stored spot of the same shape — coord'd against coord'd by the dedupe radius, coord-less against coord-less by subzone — and a mixed pair never dedupes. Same-shape behaviour is unchanged, and the store's keying is untouched. A new spec (forager_dedupe_shape) drives the recorder with both landing orders; its cross-shape legs fail on the old code at exactly the blocked second find, and its same-shape legs pass on both.

- **The loot-roll badge re-judges when the data it judged on completes.** The badge judges a drop once, a beat after the roll frame opens — and if that moment falls inside the client's secrecy window (a roll that opens right off a kill), the structured read withholds some of the worn item's lines whole: a secret field is dropped, not garbled. When the withheld lines carry the pair's only priced loss — the worn pads' "Restores 3 Mana per 5 sec" against a drop that gains Spirit — the loss does not exist in that judgement, and the badge stamps UPGRADE where the bag verdict, which re-judges when item data arrives, says Trade-off. The roll surface never asked again: it did not listen for item-data arrival at all, and its combat-end re-run fired only when a draw had been deferred. It now registers GET_ITEM_INFO_RECEIVED and ITEM_DATA_LOAD_RESULT — the same pair the gear engine's own rescan listens for — and re-judges on the same debounce shape (scheduleRefresh's generation counter collapses a per-item burst into one pass, at the rescan's own 0.10s delay), and combat ending re-judges unconditionally, deferred draw or not. The verdict memo does not block the correction: its key carries both items' line signatures, so the completed read keys differently from the withheld one and the corrected answer is computed, not served stale. A new spec (loot_roll_rejudge) drives the real roll refresh with the live-report pair (Serpent's Shoulders vs the worn Slime-encrusted Pads): withheld lines stamp UPGRADE, item-data arrival and combat-end each correct the badge to TRADE_OFF, a roll judged on full data never moves, and a six-event burst costs exactly one refresh pass. On the old code the arrival and combat-end legs fail with the badge stuck at UPGRADE.

- **Every verdict fence now weighs a SpellPower gain or loss against the same pool (audit S1-03).** The pool snapshot carries one damage read, folded in as the SpellDamage pool; only the pool fence fell back to it for a SpellPower loss. The gain fence, the reverse tier, the mirror fence and the fence extension read the SpellPower pool raw — a pool nothing ever sets — so a SpellPower gain or loss weighed as nothing there and was silently skipped: the same pair judged differently depending on which of the two words the item happened to print (+57 Stamina against −9 SpellPower / −2 Intellect read Upgrade; spelled with −9 SpellDamage it read Trade-off). All five fences now read through one shared pool-share helper (a new hunk in the existing Touchstone `Verdict.lua` patch — the patch count is unchanged): SpellPower falls back to the SpellDamage pool when its own pool is absent or empty, every other word reads its own pool, and a word with no pool read stays unmeasured. The pool fence's own conditions for the fallback are unchanged, and two reads deliberately stay off the helper: weapon relief's (its first arm forgives unmeasured losses by design) and the detail's loss-share total (a reporting sum, not a fence). A new spec (touchstone_spellpower_pool) drives a pair per fence; each fails on the old code in exactly the way the finding predicts, including the no-damage-pool control, which keeps the old answer.

- **Resistance items are judged and disclosed instead of refused on their own text (audit S2-03).** No resistance line was placeable by the tooltip parser, so an item carrying "+15 Fire Resistance" refused outright — "cannot classify: +15 Fire Resistance" — before the scoped can't-judge gate could apply its Dec 5 ruling (judge the pair, disclose the unverified read as "ignored: Fire Resistance, not verified"). The six resistance words are now known, unpriced words, placed by an allowlisted clause in the parser (the profession-clause pattern; "+N All Resistances" fans out to all six at the same value), so the pair judges on its priced lines and the resistance is disclosed, exactly as the ruling intends. A spelling the allowlist does not carry ("+15 Frost Resist") still refuses, fail-closed. The fix rides the existing Touchstone `Verdict.lua` patch (the patch count is unchanged). The scoped-gate spec's resistance fixture now carries the line the item actually prints — it used to omit it, which is why the spec read a disclosure the live client never produced — and its new clause legs fail on the old code at the refusal; two other specs' fixtures moved to the near-miss spelling so their fail-closed pins stay honest.

- **The XP turn-in overlay no longer paints on XP numbers it cannot see (audit S4-03).** The overlay's XP reads (current XP, XP max, level) were the unscreened kind: if the client hands back a secret value — the overlay's redraw path deliberately runs in combat, where that can happen — the draw compared and divided the unseen number and could hide a live overlay or paint a wrong fraction. The reads are screened with the module's own secret check (the same screen the Hearth module already applied to the same APIs): a secret read is treated as unreadable and the draw keeps its last state exactly, and a secret level read simply leaves the next level unstated. Whether these APIs actually go secret in combat on this client is an open in-game probe; the screen is correct either way. The XP spec's new legs drive both shapes and fail on the old code at the overlay hiding on a number it could not see.

- **An open dropdown no longer eats the first keystroke (audit S4-04 / Tinker C07).** The kit dropdown's menu enabled keyboard input but only set key propagation from inside its key handler — after the keystroke that fired the handler had already been consumed — and nothing ever set propagation back off. Propagation is now set when the menu is created and re-armed every time the menu opens: every key passes through to the game from the start, and the handler intercepts only Escape (propagation off for that press, then the menu closes). The re-arm matters — a review round caught that with only the creation-time set, one Escape close would leave that menu swallowing every keystroke in all its later sessions, the very defect this entry exists to fix. The handler's one propagation call is skipped in combat, through the shared fail-closed combat read; the close itself still happens. The open/close, outside-click and row-pick behaviour from the batch-5 dropdown work is unchanged. The dropdown spec's new legs pin the creation-time setting, the ordinary key's clean pass-through, the Escape intercept, the re-arm on reopen, and the combat skip; they fail on the old code at the creation-time setting.

- **Three live stat reads no longer take a secret value as a healthy number (audit F10, DeepSeek).** Every sibling read in the Tank and Physical DPS models screens its value for secrecy; three reads used the bare number check alone, so a secret value passed as real and was cached in the totals snapshot: the Tank model's defense-skill read (`Modules/Models/Tank.lua`, `playerDefenseSkill`), and the Physical model's hit and expertise reads (`Modules/Models/Physical.lua`, `playerHitPercent` / `playerExpertisePercent`). All three now route through the same screened helpers as their siblings: a secret defense skill falls back to the client's defense reads (and to no snapshot when none answer), and a secret hit or expertise value refuses the Physical snapshot instead of poisoning it. The two models' specs gain a leg per read; each fails on the old code with the secret value standing in the snapshot.

- **Corrupt sub-tables inside the saved stores are kept and announced, not silently replaced (audit F6 / Tinker C11 / Hark S3-08).** The keep-and-say discipline — a value that is not the expected table is kept under the store's `_corrupt`, one chat line says where it went, and only then is the field reset — covered the store roots but not the sub-tables inside them. It now covers all six: `MightiePackDB.modules` (the module toggles), `ForagerDB.finds` (the remembered finds), the Sources store's wholesale table and its `seen` / `observed` sub-tables, and the three feature-settings sub-tables (`lootRoll`, `questRewards`, `xpOverlay`). A `_corrupt` that already holds a plain value is wrapped, never overwritten, so an earlier kept value survives. A new spec (store_subtable_corrupt) drives all six sites; its keep-and-say legs fail on the old code at the silent replacement.

### Changed

- **The XP overlay's never-mutate-the-bar guardrail is pinned by behaviour, not by source text (audit S6-01).** The spec used to grep the module for colon-syntax calls (`bar:SetPoint`, …) the module never uses — it dispatches to the bar by string — so the guardrail leg could not fail: injecting exactly those calls into a copy of the module failed none of its legs. The spec now wraps the harness's bar with a recorder before the module loads and asserts, after every section and after a fresh scan/draw/toggle cycle, that the only mutating calls ever dispatched to the bar are the spec's own. The injected mutant now fails the leg. Test-only; no shipped code changed.

- **The SpiritCal model's secret check matches the pack's other eleven copies (audit F14).** Its `safeIsSecret` was the only one of the twelve pack-owned copies without the nil guard the others carry. The shape is aligned; no behaviour changes — every call site in the model already number-guards before the check, so the guard is unreachable today.

## [0.4.10-beta] - 2026-12-12

### Fixed

- **Verdicts stop judging against the in-combat totals refusal once the fight ends (audit S4-02).** The gear engine caches each totals reading for the current judgement epoch — including the "in combat" refusal a judge picks up mid-fight, cached under the very epoch the in-combat totals event had just bumped. When combat ended, the deferred scan ran without retiring that cache, so the scan — and every hover after it — judged pairs against the stale refusal, with no model arbitration, until some unrelated totals, equip, level or talent event happened to bump the epoch; nothing guaranteed one ever would. The combat-end handler now invalidates first ("combat ended") whenever this epoch's cached totals are a refusal — no reading, or the secret sentinel — so the deferred scan re-reads the totals out of combat and judges against real numbers. A cache holding a real reading is left untouched: combat ending is no evidence the numbers moved, and refusals of any cause are still cached per epoch between events, never re-read per request. The retirement test is the cached value, not the refusal's cause, so on a client whose totals read always refuses (one with no `UnitStat` at all) it amounts to an epoch bump and a verdict-memo clear at every combat end, for no new information — a bounded cost, and it forces no scan. The fix rides the existing Touchstone `ChestAdvisor.lua` patch (a new hunk; the patch count is unchanged). A new spec (postcombat_epoch) drives the real sequence — read, fight, refusal cached, combat ends, fresh read — plus the healthy-cache and non-combat-refusal pins; its post-combat legs fail on the old code at exactly the stuck epoch and the refusal still being served. A review round added two pins: the placement (a scan stub records the epoch at its entry and must see one already past the refusal's — the ordering is pinned; that the deferred scan itself then re-reads follows structurally from the epoch having moved first, and is not separately observed in the harness) and the stale-epoch guard (a refusal an unrelated event already moved past draws no further bump at combat end, and the next read is fresh).
- **Healer v2 no longer judges pairs the role gate kept back (audit S2-04).** The gear engine's armour and weapon seams withhold the healing evaluation from a healer who has not chosen a role — a questing healer in Leveling with no recorded role is not a healing evaluation, and a recorded "melee" is not one either (the A-6 gate, `Verdict.healingContext`) — and promise the row the `/up role spell` hint instead. But both seams' other branch still walked every registered arbitration model, and the pack's Healer v2 model claimed any spec whose profile was a healer list, so it answered those very pairs: a Holy Priest in Leveling with no role pick read the model's "Leveling healing: …" answer and the hint never showed. The model now holds the gate itself: `H.applies` defers to `Verdict.healingContext` for every spec the client identifies as a healer (client role HEALER), so a role-less or melee-recorded healer is declined before judging, the pair keeps its own answer, and the hint shows where the role is simply missing. One visible consequence, and it matches the gate: a healer who recorded "melee" loses the model's prose on those rows and gains no hint in its place (the hint is only for a role not yet chosen), so the row reads plainer than before. Role-chosen healers and Dungeon/Raid evaluations arbitrate exactly as before, and a spec the client does not identify as a healer keeps the profile-only answer it always had. A review round widened the gate's subject test before this shipped: the first cut also required role "spell", but the spec builder derives `role` from the recorded `/up role` word first, so a recorded-"melee" healer carries role "melee" and escaped it — the gate is now consulted on the client role alone. A new spec (healer_role_gate) drives the gate shapes (including the builder's real recorded-melee shape), the fail-closed cases (a gate that cannot be consulted reads closed), the model walk both seams call, and both the armour and weapon seams end to end; its no-role legs fail on the old code at exactly the model's answer riding the row.
- **The client-read fold counts a stat once, whichever order the tooltip prints its lines (audit S2-01).** The gear engine's reconciliation — the pass that lets the client's own stat read explain a tooltip line the text parser could not place — ran line by line, so an unplaced line sitting AHEAD of the placed line for the same stat claimed the read's value and the placed line then added its own number on top: "+54 Attack Power when fighting Undead" ahead of "Increases attack power by 30" read Attack Power 60, and whether the pair was judged at all flipped with the line order. The parse is two-pass now (a new hunk in the existing Touchstone `Verdict.lua` patch — the patch count is unchanged): every line is classified first, and only then does the fold run over the unplaced lines against the finished text stats, so a stat the text read — anywhere in the tooltip — is never counted twice, in either order. The same pass fixes the fold's other claim: its spellings matched by containment in alphabetical order, so "Increases ranged attack power by 24" was claimed as plain Attack Power and the ranged value was lost; the most specific spelling now wins, matched on word boundaries, and — when the client's read carries both words — the ranged sentence resolves to Ranged Attack Power, never AttackPower, as the parser's own guard already required of the text side. (With an Attack-Power-only read that line still folds Attack Power: the fold can only claim words the read carries, and it behaved the same before — unchanged, and pinned as such.) A review round caught the boundary match's own cost and closed it in the same pass: Crit's only spelling was "crit", which a word-boundary match can no longer find inside "critical", so the standard "Improves your critical strike rating by N" line lost its fold and the stat vanished from the pair; Crit's spellings now carry the two rating phrases in full ("critical strike rating", "spell critical strike rating"). The "rating" in them cuts the other way too — a "chance to get a critical strike" line names no rating and no longer folds Crit; it only ever did by substring accident. A new spec (parser_fold_order) drives the real parser with both line orders and the both-words read; it fails on the old code at exactly the double-count and wrong-claim legs, and its boundary legs fail if the boundary match ever reverts to plain containment.
- **The bug-report scrubber no longer leaks a spaced path's tail (audit S5-03 / S5-04, Tinker C18).** The report sanitizer (`pkg.Sanitize`) worked per line and stopped every path match at the first space, so a path through a folder with a space in its name — the user-profile folder above all, which carries the player's real name — was only half-scrubbed: `C:\Users\<name>\Documents\…` pasted into Discord as `<path> <surname>\Documents\…`. And the AddOns rule's greedy prefix deleted the error text before a path (everything up to the last AddOns path on the line, the first path's line number included) while its replacement rewrote every `/` left on the line, turning the `/mp` the player typed into `\mp`. The scrubber now works per path token: path segments may contain spaces, a user-profile segment is consumed whole, the AddOns rule strips the install prefix segment by segment and normalises slashes inside the path token only (message text, both paths' line numbers, and typed slash commands all survive verbatim), and every other absolute path — drive-letter, UNC, POSIX, mixed separators — is replaced whole. A new spec (bugreport_sanitizer) drives the real sanitizer with the audits' probe shapes; its S5-03/S5-04 legs fail on the old code, its regression legs (space-free paths, slash commands, the kept AddOns-relative path) pass on both. A review round closed two more shapes the first build got wrong: parenthesised folder names (`Program Files (x86)` — the stock Windows install path — and a surname in parens) no longer split the token in two, and a spaced folder in final position (a UNC share's last folder, a `OneDrive - …` folder) is consumed whole instead of shedding its tail words; the spec's line-number legs are exact-match, so a build that eats a `:line:` suffix now fails loudly. Deliberately unchanged: the report builder's sanitize-failure fallback still returns the raw text when the scrubber itself is missing or throws (audit C19 — the reporter must not throw; whether it should fail closed instead is the owner's ruling to make, not this batch's).
- **Dev builds hear about every swallowed error (audit S5 family / C14 / C15).** The Dec 5 ruling — a protected wrapper must not swallow an error silently in a dev build; it reports through `pkg.ReportCaughtError` — held at only four wrappers. The rest now report the same way: the window's page route and tab renderer, the window build itself (which also never cleared its stored error, so `/mp status` kept reporting a stale failure over a working window — a successful build now clears it), the Home and Gear Radar event repaints, the verdict summary, the Stat Focus strip and its three vendored reads, the loot-roll / turn-in-XP / off-spec judges, and the `/mp status` probe lines. The summary also stops painting honest-looking zeros when the verdict read throws: it is marked unavailable and the tile strip hides instead of showing 0 of 0. And the bug report now prefers this session's captured error over BugGrabber's cross-session store, which could surface last session's error as if it were fresh. Release builds are unchanged except for one line: a window build that throws now announces in chat — "the pack window could not be built: …" — the same announce the build's refusal paths already made in release builds; the error reporter itself is a no-op there. A new spec (error_surfacing_batch) drives each wrapper with a throwing callee in a dev-build harness and fails on the old code at every reporting leg. One C14 site is deliberately not in this batch: the vendored comparator's model pcall (`Verdict.lua`) — that file reads no globals by design and has no host error hook, its failure already fails closed (no verdict painted), and reporting from inside it would need a new host seam through the patch lane rather than a wrapper fix.
- **The pack's combat read fails closed (audit S4-01 / C04 / F9).** Thirteen pack-owned copies of the "are we in combat?" read shared the shape `return ok and res == true`, so if the `InCombatLockdown()` call itself threw, every one of them answered "not in combat" — and combat-guarded work (live stat reads, the Home tab's 3D model reload) ran mid-fight, against the fail-closed rule the vendored layer documents (VB-1: a read that throws is treated as combat). There is now one shared read, `pkg.InCombat()` in Core.lua, with the vendored polarity: it checks `InCombatLockdown()` and then `UnitAffectingCombat("player")`, and a read that throws — or returns true — counts as combat; a missing function is skipped, as in the vendored scan. All thirteen sites (Hearth, Gear Radar, Loot Roll, Quest Rewards, XpOverlay, Sources, the six Models files, StatFocus, and the Home tab's model guard) delegate to it, keeping a same-polarity local body only for bare spec harnesses that load a file without Core.lua. A new spec (combat_fail_closed) drives the helper's throwing/missing/plain reads and two consumers — Tank's totals read on the bare path and the Home model reload on the shared path — and fails on the old code at exactly those legs.

## [0.4.9-beta] - 2026-12-12

### Fixed

- **The scroll cue gets its own gutter.** In v0.4.8-beta the lists' more-below cue rode an overlay at the right edge — visible, but drawn over the Gear Radar cards' right ends, in the way of the slot text it crossed. The lists now reserve the strip: Gear Radar's cards and scroll content, Forager's material rows and its answer column all end `T.size.scrollCueGutter` short of the right edge, so the cue sits beside the content instead of on it (the reservation Hark's batch-5 review asked for).

### Fixed

- **Dropdown menus stay inside the window.** In v0.4.8-beta the Gear-for list on the Touchstone Settings page hung off the bottom of the window over the game world when its button sat low, and scrolling the page with a list open carried the list after its button, out of the window. Those lists are parented to the page host so the scroll viewport cannot clip them — and nothing else bounded them. They now flip above their button when below would pass the window's bottom edge (and above fits), and an open list closes when the stack scrolls (a new hunk in the existing Touchstone `OptionsTab.lua` patch — the patch count is unchanged). The kit's `T.Dropdown` takes the same flip rule against its own window, so the Pack Settings dropdowns cannot spill either. A new spec (dropdown_window) drives both families: flip at a low face, drop at a high face, row picks from a flipped menu, and scroll-closes.

### Fixed

- **Pack Settings tooltips fire again.** In v0.4.8-beta no tooltip showed anywhere on the Pack Settings page, though the handlers and `T.Tooltip` tested green. Two compounding causes: the kit checkbox's label — the part of the row a player actually hovers — is a FontString outside the 24×24 box's hit rect, and a FontString is never a mouse target, so hovering the words entered nothing; and the kit checkbox never stated its mouse, relying on its frame kind's default (the pack's client model is born with mouse on Buttons only, so in the model the box owned no point at all — the window's background catcher answered instead). The kit checkbox now enables its mouse explicitly and extends its hit rect over its label (so the words hover and click as part of the control); the Gear-for and Off-spec row frames take the same hover for their labels, and the Gear-for row gains the second anchor point that gives it a width to own. A new spec (pack_settings_tooltip) drives the real panel through the client model's hit-testing — it fails on the old code at the ownership question for every row.

## [0.4.8-beta] - 2026-12-12

### Fixed

- **Page titles take the heading serif (audit Hark-A-11).** The pack ships an open-license Garamond for headings and the Touchstone pages already use it, but the pack's own page titles never did — Home and Gear Radar headings rendered in a client face, so the window swapped faces between tabs. `T.headingFont` names the shipped file once, `T.HeadingFont` applies it at +2 (the serif's small x-height, the same rule the vendored painter uses), and `T.PageHeader`'s title takes it, which covers both pack-owned pages.

### Fixed

- **The lists gain a scrollbar cue, on one shared widget (audit Hark-A-18 / A-03, Bruce-V4).** Forager's material list, Forager's answer column and Gear Radar each hand-rolled a scroll frame — and none showed any sign there was more below the fold: no scrollbar, no cue, mouse wheel only, so anything past the visible rows might as well not have existed. `T.ScrollList` is the kit surface all three now share: frame, scroll child, a stepped wheel clamped to the range each caller states from what it actually painted, and a slim track-and-thumb at the right edge that shows the viewport's share of the content and hides when everything fits. The vendored Log and Upgrades viewports are upstream's and stay untouched.

### Fixed

- **Page switching hides through one seam (audit Qwen-V13).** TAB.Render, the SF.ShowMain seam and W.SelectPage each kept their own list of what to hide on a page switch; the lists now live in one place, in both of their original shapes — the wider sweep for Home/Gear Radar switches, the pack-pages-only sweep for Upgrades/Log/Settings — so the Touchstone-off sentence survives inner-page clicks exactly as before. A new spec (window_page_switch_seam) pins the equivalence.

### Fixed

- **One event-watcher skeleton (audit Bruce-P4).** Six modules — the four arbitration models, Gear Radar and Hearth — each carried the same self-arming pattern: a boot frame listening for the pack's ADDON_LOADED, then an event frame registering the module's events, then the boot frame letting go. `pkg.WatchEvents` in Core.lua is that skeleton, written once; each module now states only its events, its unit events and its handler. Hearth's debounced repaint machinery and Gear Radar's refresh hook ride along unchanged as their handlers.

### Fixed

- **Kit checkbox and bar (audit Hark-A-01, Hark-A-04).** Pack Settings' four toggles used Blizzard's `UICheckButtonTemplate` in its default skin beside the kit's own buttons; they are `T.Checkbox` now — a flat kit box whose tick is the client's own check art on the native checked texture, so a programmatic state change paints it too. Home's bars were hand-built texture widths in three places; they are `T.Bar` now — one cavity-and-segments widget that takes fractions, with the XP bar's current and turn-in segments stacked by the same call that sizes a profession bar.

### Fixed

- **The bug / idea popup joins the kit (audit Hark-A-15, Qwen-V11, Hark-A-05).** The popup's Close button was a raw `UIPanelButtonTemplate` — the one the 0.4.2 pass missed — and its edit box was a raw construction with the font workaround inline. The Close button is a `T.Button` now, and the edit box is `T.EditBox`: a new kit widget owning the font cascade a templateless box needs on this client (font object, else the box's own file at the token size), the text colour and the escape plumbing. The popup's backdrop alpha and the edit font size are stated once each, as theme tokens. Without the theme (a harness shape, never the shipped order) the popup keeps its raw fallbacks, as it always has.

### Fixed

- **Real dropdowns for Gear-for and Off-spec (audit Hark-A-02).** Both Pack Settings controls were click-to-cycle buttons — the only way to reach the third choice was clicking past the second. They are `T.Dropdown` now: a kit button carrying the current choice and a caret, opening a menu of every choice with the current one marked, the way Touchstone's own settings dropdown reads. The cycle functions are gone; the choices, the tooltips and the live application are unchanged.

### Fixed

- **One tooltip helper (audit Hark-A-05).** Pack Settings wrote the same GameTooltip block eight times — owner, title, one wrapped body line, show, hide on leave. `T.Tooltip` / `T.HideTooltip` state it once, and all eight rows call it. Wording, anchors and colours are unchanged.

## [0.4.7-beta] - 2026-12-12

### Fixed

- **Findings log: batch 4 marked fixed.** Qwen-V3, Hark-A-21, Bruce-V9, Hark-A-06 and Bruce-P1 now read fixed in `docs/AUDIT_FINDINGS.md` with their PRs (#283–#286), so the next audit round skips them per the standing rule.

### Fixed

- **One page header, built once (Qwen-V3).** Home and Gear Radar each hand-built the same header — title, sub-line, Refresh button, rule — and the copies had drifted: Home's Refresh label used the small font and Home drew the rule, Gear Radar did neither. Both pages now build through the theme kit's new `T.PageHeader`, passing only their words and their refresh action; the geometry lives in one place. Gear Radar's Refresh label now matches Home's size; its tiles keep their exact offset, and Home's body lands where it always did. The write-only `refreshBtn` upvalue in both tabs is retired.
- **Media names are tokens, and list text is whole pixels (Hark-A-21, Bruce-V9).** The pack's eight Media textures were named by literal filename at a dozen call sites across the window files; they now live in one table (`T.media`) in the theme, so renaming a file or retheming the pack's art is a one-line change, and a spec leg keeps literals from coming back. The item list's three fractional font sizes (14.5 / 9.5 / 10.5) are now whole pixels (15 / 10 / 11) — fractional sizes are the classic one-pixel shimmer suspect at some UI scales.
- **Buttons have pushed and disabled faces (Hark-A-06).** A kit button used to show only two faces — base and hover — so a disabled button looked identical to an active one and still lit up under the mouse, and a press gave no feedback. Buttons now run as a small state machine (base / hover / pushed / disabled, disabled wins) repainted from the mouse and enable scripts: a press lights the border and label over the base fill, and a disabled button sits dimmed with a muted label and does not react.
- **Bag arrows stop working while the bags are closed (Bruce-P1).** The Touchstone marks driver kept repositioning every registered bag arrow ~30 times a second for as long as an arrow existed, even with the bags closed and nothing on screen. The driver now skips placement while no arrow's button is visible — a button whose visibility can't be read counts as visible — and resumes the moment one is. `ChestAdvisor/Marks.lua` joins the patch lane as the eleventh patch to carry the change (verify-shipped now reads COPY 5 / PATCH 11).
- **Audit findings log caught up.** `docs/AUDIT_FINDINGS.md` now records fix batches 1–3 against the Dec 11 findings: A-08, A-09, A-20, A-22, A-23, A-24, A-25, P2, P5, V1, V2, V3, V4, V6, V7, V8, V16 and V17 marked fixed with their PRs; A-12 annotated with its partial progress; Qwen-V2-pin marked stale and Bruce-V8 marked fixed-by-B2, both verified against current main on Dec 12.

## [0.4.6-beta] - 2026-12-12

### Fixed
- **Patch-lane: the totals pass checks combat itself, the menus take the palette, the toast drops the legacy art (`Modules/Touchstone/ChestAdvisor/ChestAdvisor.lua`, `Modules/Touchstone/OptionsTab.lua` + their patches; audits Bruce-P2, Bruce-V2, Bruce-V3).** Three vendored fixes, carried the patch-lane way so a re-sync keeps them. **P2:** the debounced totals pass called `scan()` with no combat re-check at its own layer — safety rested entirely on `scan()`'s fail-closed deferral. The pass now runs the same fail-closed combat read first (a read that throws is combat, exactly as `scan()` rules it); in combat the judgement invalidation still runs on time — the epoch invariant — and only the scan defers, through `scan()`'s own `_scanDeferred` path. (The first cut deferred the whole pass; Hark's review caught that it left stale verdicts served for the whole fight, and the shape was corrected.) **V2:** the Settings dropdown menus painted their ground with a blue-grey literal — the one off-palette colour in the UI layer; the opaque-background helper and both menu backdrops now read the palette's `bg`. (Three Touchstone spec harnesses carried a colour stub without `bg`; the stub now matches the real palette.) **V3:** the upgrade toast wore the legacy UI-Tooltip nine-slice backdrop, the last DialogBox-family art on a pack surface; it wears the flat WHITE8x8 kit `UI.lua` already uses, with its near-black fill and accent border unchanged. New `tests/touchstone_patch_lane_spec.lua` pins all three in the shipped files and in the patches themselves; `sync_touchstone --verify-shipped` still reports COPY 6 / PATCH 10.
- **One nine-slice layout for the whole window (`Window.lua`; audit Qwen-V16).** The window fill, the frame ring's outer rule and its inset inner rule were three hand-written copies of the nine-slice piece layout, predating the `slice9` helper the sidebar already used — four implementations of one idea, drifting independently. `slice9` now takes an `inset` (the inner rule's offset) and all three sites build through it; exactly one piece-builder remains in the file. Nothing moves on screen: the same pieces, anchors and tints, verified by the window chrome/fill/structure specs, and new source legs in `tests/window_chrome_spec.lua` pin the single implementation.
- **The last literal alphas are tokens, and the class colour has one reader (`Theme.lua`, `Window.lua`, `Window/HearthTab.lua`; audits Hark-A-09 + Qwen-V7).** The label shadow's black and its two strengths, the Lodge tiles' alphas and the Home watermark's alpha were bare numbers at their call sites; they are `T.alpha` keys now (`shadow`, `shadowStrong`, `tileLeather`, `tileWood`, `watermark`), and the shadow paints the ledger palette's black — a palette that had to gain the colour first: review caught the shadow's read naming a token that never existed, so the accessor's white fallback was painting every label's shadow white until `black` was added (a behavioural leg now records what `T.TextShadow` actually paints). The button sheen's `0.14` is `T.alpha.sheen`. The window body's transparent backdrop clear reads the same palette instead of a literal zero tuple. The character name's class colour — which stays, by the owner's standing ruling — is read through a new `T.ClassColor`, the one sanctioned `RAID_CLASS_COLORS` read, instead of HearthTab reaching for the table itself. New A5 legs in `tests/theme_tokens_spec.lua` pin the values, the helper and the call sites.
- **The XP overlay stops re-judging quest rewards every scan (`Modules/XpOverlay/Core.lua`; audit Hark-A-24).** Every coalesced quest-log update re-walked the log and re-judged every completed quest's rewards from scratch. Verdicts are now memoised per reward across scans, keyed by ChestAdvisor's judgement epoch — gear, talent, spec and context changes bump it, and a new epoch starts a fresh memo. Item-data arrival does NOT bump the epoch (it only rescans), so an UNKNOWN verdict — a judgement read from item data that had not loaded yet — is never stored: the reward re-judges once its data lands (Hark's review caught the first cut storing them, which would have hidden a real upgrade until something unrelated moved the epoch). The scan still walks and screens every reward on every pass: the secret screens and item-load defers run exactly as before, and only the judge call is skipped for a reward whose verdict cannot have moved. (An earlier full-list memo design was rejected in testing: it would have served a list past the secret screen, which this codebase's fail-closed rule forbids.) New legs in `tests/xp_overlay_quest_upgrades_spec.lua` count the judge calls across scans and across an epoch bump.
- **The off-spec tooltip stops judging the same item twice per render (`Modules/OffSpec/Core.lua`; audit Hark-A-25).** Every item-tooltip render ran both judges — main and off-spec — with no memory of the last render of the same link. `EvaluateLink` now memoises per link, checked only after every guard has had its say (secret link, off-spec unset, Touchstone off, non-gear), keyed by the judgement epoch, the chosen off-spec and the active main spec — the three things that can move the answer. An answer built on an UNKNOWN or an errored judge is shown for that render but never stored, because item-data arrival rescans without bumping the epoch (Hark's review). A stored nil is a real answer (most items earn no line). The cache is bounded and resets past 64 links. The spec's existing guard legs double as the memo's correctness pins — they caught two wider designs during the build — and new legs count judge calls across repeat evaluations and an epoch bump.
- **Spiders are not skinnable on this fork, and Forager stops saying they are (`Modules/Forager/Core.lua`; Jeremy, in game Dec 6 + Dec 11, 2026).** The Field Guide's skinning line derives from Classic bands, where spiders skin; Forever flags the Spider family unskinnable, so a level 20 Forest Moss Creeper corpse read "Skins: Medium Leather · sometimes Light Leather · sometimes Medium Hide" — a lie on this fork. `FG.TooltipLine` takes the creature family as a new fourth argument and answers silence for a family in the new `FG.UNSKINNABLE_FAMILIES` set; the tooltip hook reads `UnitCreatureFamily` the guarded way (absent API or failed read = no family, and the existing guarded reads still decide). **Spiders only** — no other family joins the set without in-game evidence on this fork. The Lookup side was checked per the card: the floor's farming camps name zones and beast groups, never spiders, so no material answer routes a skinner to one. New legs in `tests/forager_tooltip_spec.lua` (the level-20 case is the photographed one) and `tests/forager_tooltip_hook_spec.lua` pin the silence through both the direct call and the hook; both ran red first.
- **Profession skill lines no longer suppress the item (`Modules/Touchstone/ChestAdvisor/Verdict.lua` + its patch; Jeremy's live report, Dec 11, 2026).** The Apothecary Gloves' "Equip: Increased Herbalism +2." was unclassifiable, so Touchstone refused the whole item — "Can't judge — cannot classify" — though the same gloves carry a spell line the engine prices. A profession skill is not a combat stat and no profile prices one: the classifier gains two allowlist-gated clauses beside the Defense pair ("Increased <profession> +N", "Increases <profession> by N") and the KNOWN vocabulary gains the twelve profession words, so the line is accumulated and the item judges on its real lines — the Defense-on-Holy behaviour. An "Increased <word> +N" sentence naming anything outside the profession list still refuses, fail-closed. New §5 legs in `tests/touchstone_unplaceable_lines_spec.lua` pin the photographed item read whole, the Mining/Skinning/First Aid shapes, and both guards; they ran red first. The Verdict patch was re-cut whole (the new KNOWN entries sit inside the region the patch already rewrites); verify-shipped stays COPY 6 / PATCH 10.

## [0.4.5-beta] - 2026-12-11

### Fixed
- **Off-spec verdict colours live in the theme now, once (`Theme.lua`, `Modules/OffSpec/Core.lua`, `Modules/LootRoll/Core.lua`, `Modules/QuestRewards/Core.lua`; audit A-08).** The sky blue of an off-spec upgrade and the slate blue of a trade-off were literal tables in three modules, beside verdict and pill-back fallbacks that were also copies — the pill-back fallback (0.06, 0.07, 0.09 at 0.90) no longer even matched the `offSpecPillBg` token it stood behind (panelDeep at 0.92), so the degraded path painted a different, blue-grey back. The colours are now craft palette entries (`skyBlue` #73C7FF, `slateBlue` #A6C2E0) read through new `T.pack` tokens `offSpecUp` / `offSpecTrade` by all three surfaces, and the degraded paths read the palettes directly instead of keeping copies, so there is exactly one place to change any of these colours. No visible change on a healthy client: the token values are the literals they replace. Pinned by the new `tests/offspec_colors_spec.lua`, run red first (22 failures against the unfixed tree). Review follow-up (Hark): the loot-roll verdict mark read a token name that does not exist (warn), so trade-off marks tinted white instead of amber; it reads the ledger pair now, and the overlay spec that had agreed with the bug asserts the amber it always claimed to check.

- **Home's 3D model reloads only when it should (`Window/HearthTab.lua`, `Modules/Hearth/Core.lua`; audit A-22).** Every debounced Home refresh — money, bags, quest log, XP — re-ran `SetUnit("player")` on the portrait model, re-reading the whole equipment visual and restarting the idle animation to repaint what was usually a text change. The event driver now flags the model stale only on `PLAYER_EQUIPMENT_CHANGED` and `UNIT_MODEL_CHANGED` for the player (registered new; the flag is set before the combat skip, so a mid-fight gear swap still reloads on the post-combat repaint), a fresh Show reloads it, a rebuilt model frame loads once — and every other refresh repaints text only. Pinned by new E-legs in `tests/hearth_home_spec.lua`, run red first (7 failures against the unfixed tree). Review follow-up (Hark): the stale flag is cleared by Refresh at the moment it spends the reload — a flag raised while a repaint was pending no longer buys a second reload after a Show — PLAYER_ENTERING_WORLD flags the model stale, and another unit's model change no longer schedules a repaint. New F-legs pin the flag's lifecycle.

- **The literal guard covers the Phase 4/5 pages, and the last bare numbers name their tokens (`tests/theme_tokens_spec.lua`, `Theme.lua`, `Window/HearthTab.lua`, `Window/GearRadarTab.lua`, `Window/ForagerTab.lua`; audits V1, A-12, V2-pin).** The guard's file list had gone stale: it passed while HearthTab and GearRadarTab — the two newest pages — carried literals of their own. Both files are in the list now, and what the extended guard caught moved into the theme: the Home stat tiles' four icon paths are `T.tex.tileGold` / `tileRadar` / `tileBags` / `tileUpgrades`, and Gear Radar's icon bevel crop is `T.tex.iconCrop`, the same statement `T.IconFrame` applies. The Forager answer panel's bottom clearance was a bare 22 riding in a spacing sum at two sites; it now reads `sizeToken("pinButtonH", 22)`, the token the pin button itself reads. The rest of A-12's cited sites were checked against this tree and needed nothing: Gear Radar's offsets already read `T.space`, and HearthTab's header lines stack on component metrics (−22/−37 under the character name) that are not grid offsets — snapping them would change the layout, not tokenise it. Pinned in `theme_tokens_spec` (the extended guard, token-home legs, and the clearance legs), run red first: 5 guard offenders and 7 further failures against the unfixed tree. Review follow-up (Hark): T.IconFrame crops from T.tex.iconCrop instead of restating the numbers, and the Home tiles read the icon table through the file's usual guard.

- **Gear Radar's list can no longer lose its tail, and repainting keeps your place (`Window/GearRadarTab.lua`; audit V5).** The slot list painted into a fixed pool of 17 row frames and simply stopped at the pool's edge: a longer list lost its tail with no sign anything was missing, and the scroll range was computed from the clipped count, so the missing rows were unreachable as well. The pool was sized for the paper doll's slots, so it is latent today — and exactly the kind of thing that surfaces the first time a list outgrows it. Row creation is now a factory the panel build and `Refresh` share, and the pool grows to the list (rows are built once and kept, like the initial pool). Separately, every repaint reset the scroll offset to the top; the offset now survives a repaint, clamped to the new scrollable range, so a rescan or a filter change no longer throws the reader back to the first row. Pinned by new E-legs in `tests/gear_radar_spec.lua` (a 20-row fixture renders all 20; wheel-scroll, repaint, and the position holds; a shorter list clamps it back), run red first (4 failures against the unfixed tree). Review follow-up (Hark): the paint loops shrug off a pool row whose card failed to build, and the no-scan path resets the scroll offset it has nothing to preserve.

- **Five dead theme size keys retired (`Theme.lua`; audit Qwen-V8).** `T.size` published `statusDot`, `contentPad`, `checkSize`, `summaryStrip` and `meter` — stated once, in the token file's own voice, and read by no shipped surface (verified by search before the deletion, vendored code included; the one reader review found — the `tools/ledger_geometry_dump.lua` debug dump — now measures the meter's height from the frame itself). A published-but-unread token is a promise nothing keeps: the next author reaches for it assuming a system behind it. The keys are deleted, and `tests/theme_tokens_spec.lua` now asserts their absence so they cannot creep back in a later token pass.

- **The Report-a-bug label's text shadow is stated at its call site (`Window.lua`; audit Qwen-V4).** Review (Hark, Dec 11) established that the label already received the identical shadow through `T.Label` when it was built, so nothing changes on screen. The explicit call stays: the shadow is now visible where the label is dressed — the way the nav and group labels state theirs — instead of depending on a helper's side effect two files away. Pinned by a source leg in `tests/theme_tokens_spec.lua`.

- **`/mp` help names the window commands (`Core.lua`; audit Hark-A-20).** The dispatcher's usage text never mentioned `home`/`hearth` or `radar`/`gear`, two live command pairs that open the pack on a page — a player had to already know them to use them. Both are listed now, in the help's own style, pinned by legs in `tests/slash_spec.lua`. A-20 also named the retired `herbs`/`skinning`/`skindiag` commands as missing; those stay unadvertised on purpose — they still answer when typed, and `tests/umbrella_spec.lua` pins their absence from the help — so this fix deliberately covers only the live pairs.

- **Home's model drag spin exists only during a drag (`Window/HearthTab.lua`; audit Hark-A-23).** The PlayerModel carried a permanent `OnUpdate` for as long as Home was built; it early-returned on every frame that was not a drag. The handler is now installed on mouse-down and cleared on mouse-up, on hide, and on the button-release path — the pattern the Marks driver already follows. New G-legs in `tests/hearth_home_spec.lua` pin the lifecycle (no script before a drag, installed during, cleared after), run red first.

- **The XP overlay's `OnUpdate` exists only while the feature is on (`Modules/XpOverlay/Core.lua`; audit Bruce-P5).** The event frame took its `OnUpdate` at runtime start and kept it forever; with the feature toggled off it idled at one flag lookup per frame for the whole session. The script is now applied through the toggle: installed when the feature is on (including at runtime start, honouring a saved-off setting), removed when it is off, and re-applied by `SetEnabled` on every flip. New P6b/P6c legs in `tests/xp_turnin_overlay_spec.lua` pin both directions, run red first.

- **Home shows every profession, and says when a suggestion is held back (`Modules/Hearth/Core.lua`, `Window/HearthTab.lua`; audits Qwen-V6 + Qwen-V17, owner's compact design).** The profession read capped at four and the panel built four slots, so a character's fifth profession — a third secondary, for most — simply did not exist on the Home page. The read now keeps all seven slots and tags each entry `primary` by slot (the Forager fallback tags by the classic secondary names). The panel gives the two primaries their full slots as before; secondaries ride a compact chip row beneath them — icon, name and rank, no bar — sharing the row's width between however many there are, and taking the top row when a character has no primaries. The panel's height never changes. Suggestions: the model keeps four and the panel draws three, and the fourth used to vanish; the header now states it ("CO-PILOT SUGGESTIONS (+1 MORE)"). New H-legs in `tests/hearth_home_spec.lua` pin the seven-profession read, the slot tagging across nil holes, the chip paint, and both header states, run red first.

## [0.4.4-beta] - 2026-12-11

### Fixed
- **`/mp source` accepts the input its own help text advertises, and the smaller wrongs beside it (`Modules/Sources/Core.lua`, `tests/sources_spec.lua`).** `HandleSlash` split the argument on whitespace and lowercased the first token before parsing, so a shift-clicked link — `|Hitem:2589:0:0:0:0:0:0:0|h[Linen Cloth]|h|r`, which contains a space — was cut in half and the id ended up in the lowercased half that `%|Hitem:` cannot match. Every real link was refused while the help text said "item link or id"; only bare ids and pasted `item:` strings worked. The subcommand is now the first token only and the payload is passed through untouched. Alongside it, five smaller corrections in the same file: an item the client knows but has not cached says "not cached yet" and gets a `C_Item.RequestLoadItemDataByID` ask instead of being called unknown; an empty bag reports 0 slots instead of falling back to a hardcoded 20 (20 wasted reads per empty bag); `ObserveLoot` no longer counts an event when no window is open and returns its slot count, so `/mp source loot` says "no loot window open" rather than "read 0 items"; the loot reads (`GetNumLootItems`, `GetLootSlotLink`, `GetLootSourceName`, `GetLootSourceInfo`, `GetLootSlotInfo`) are secret-screened like every other client read in the pack, since none of them appear in the client's generated docs; and that branch is pcall'd at the slash site as well as the event, so a client read that throws cannot throw out of a command into chat. Pinned in `sources_spec` P11 (133 checks) with the leg that was missing — a real multi-word link through `HandleSlash`. Three mutations prove the legs bite: the old parser (8 failures), the 20-slot scan (1), the pre-check event counter (1).
- **Seven audit fixes in one pack-owned batch (`Core.lua`, `ErrorHandler.lua`, `Modules.lua`, `Modules/Forager/Core.lua`, `Modules/XpOverlay/Core.lua`; no vendored file touched).** (1) `pkg.Sanitize` no longer eats the first slash of a slash command: the unix-path rule now needs two segments, so `Sanitize("/mp")` is `/mp` and `"/up talents"` keeps its command while `"/home/foo/bar.lua"` still becomes `<path>` (T-R15 / O12). (2) `/mp status` reads GatherMate2 through `C_AddOns.IsAddOnLoaded` first and the legacy global second, because the global is nil on the Forever client even when the addon is loaded; a provider answering `false` is an answer, not a fall-through, and only two silent providers print `unknown` (T-B1 / O3). (3) `ChestAdvisorDB` gets the same `_corrupt` guard `StatForgeDB` had: the replacement carries the vendored seed's own `role = {}` shape, and the guard repairs only a corrupt non-nil value. The nil branch stays a load-order guard pinned by `touchstone_fold_spec` — the vendored file seeds the store at load, and where the client restores SavedVariables first the seed keeps the restored table, so in game `Enable` normally meets a table either way (O7). (4) Forager reads all SEVEN profession slots (`prim1, prim2, sec1..sec5`), the same read Blizzard's own professions frame makes, instead of six in the old 3.3.5 order — a profession in the fifth secondary slot was being dropped, so a gathering profession could read as missing (T-R1). (5) The protected-action reporter prints one line per distinct `(culprit, what, event)` triple instead of printing on every firing, while a different function in the same addon still prints (O6). (6) The XpOverlay `OnUpdate` checks its pending flags before reading settings, so an idle overlay costs one table lookup per frame instead of a `GetSettings` call (T-R6). (7) A slash token another addon already publishes is not stolen: `Core.lua` scans the other `SLASH_*` globals on load, withdraws its own claim, and says which addon owns it — `/mp` is exactly the sort of short alias two addons pick (T-R17). Pinned by new legs in `tests/bugreport_spec.lua`, `tests/status_meta_spec.lua`, `tests/round2_robust_spec.lua`, `tests/forager_profession_read_spec.lua`, `tests/blocked_reporter_spec.lua`, `tests/xp_overlay_quest_upgrades_spec.lua`, and the new `tests/slash_alias_conflict_spec.lua`; every new leg was run red against the unfixed file first.
- **The alias-conflict line recommends a command the pack still owns, and names the addon that took the token (`Core.lua`, `Modules/Models/SpiritCal.lua`, `Modules/Models/StatFocus.lua`, `Window/GearRadarTab.lua`, `tests/slash_alias_conflict_spec.lua`).** The guard withdrew its claim on a taken token and then advised "Use /mightiepack or /mpack" regardless — a player who typed `/mp` because another addon held it was told to type `/mp`, and the culprit was printed as the raw `SLASH_MINIMAPBUTTON1` global. Claims are resolved first and only the surviving aliases are named; when none survives, the line says so and promises no route the pack cannot keep. The addon is named when the global's base matches an installed addon (`SLASH_HEALIUM1` → Healium) and "another addon" otherwise, never a guess. Help follows the same rule: the usage block prints whichever alias survived instead of a hardcoded `/mpack`, so it never lists a command the pack has given up. So do the pack's other advice lines — SpiritCal's four prompts, the Stat Focus strip's Spirit label, Gear Radar's unmeasured hint and the retired-subcommand sentence — which now name the surviving alias and print exactly what they printed before on a clean client: they read `pkg.SlashShort`, which keeps `/mp` while `/mp` is ours and moves only when `/mp` is lost, because `pkg.SlashCommand` prefers `/mpack` for the usage block and silently rewording every prompt is not what that fix was for. When two globals publish the same token the line says "another addon": the client exposes no way to learn which handler it bound, and `pairs()` order would make a named owner differ between installs. Pinned by legs for one, two and three taken tokens, for both name outcomes, for the help token, for two claimants, and for the prompt wording staying put on a clean client (one leg here, one in `spirit_cal_spec`).
- **Hearth reads all seven profession slots, like Forager (`Modules/Hearth/Core.lua`, `tests/hearth_home_spec.lua`).** The T-R1 fix landed in Forager and stopped there: Hearth still bound six returns in the old 3.3.5 order and dropped the fifth secondary, so a profession in that slot was invisible to the home panel's profession rows. Same seven-slot read, taken one by one because untrained slots come back nil, with four rows still the cap. Pinned by a leg with Tailoring alone in the seventh slot — 3 rows before the change, 4 after.
- **A corrupt `ChestAdvisorDB` is repaired on every pack-owned path, not just one (`Modules/OffSpec/Core.lua`, `Modules/Models/SpiritCal.lua`, `tests/offspec_store_repair_spec.lua`, `tests/spirit_cal_spec.lua`).** The O7 guard runs inside Touchstone's `Enable`; OffSpec and SpiritCal write the same store and are reachable while Touchstone is inert, and both replaced a corrupt value with a bare `{}` — the bad value gone, the reset silent. Both now keep the value under `_corrupt`, say one line, and hand back the seed's `role = {}` shape; a store created from nothing stays silent. Pinned red-first in both specs.
- **Only professions the character actually has reach the home page (`Modules/Hearth/Core.lua`, `Modules/Forager/Core.lua`, `tests/hearth_home_spec.lua`, `tests/forager_profession_read_spec.lua`).** The client can answer a secondary profession slot with a name and skill 0 for a profession the character has never trained; both readers kept the row, so the home page could show a `0 / 300` profession the player does not have, and a 0-rank Mining satisfied Forager's ore gate. Learning a profession grants skill 1, so a rank of 0 is now not a row and not a gate. A rank the client does not give at all is not 0 either: the profession stays, its rank stays unknown and the row prints no rank text, because an unreadable rank is not evidence the character has no profession — Forager already read that case that way, and the two readers must not disagree about who exists. Pinned red-first: Hearth listed 4 rows where 2 are real, Forager kept 4 entries where 2 are real and called Copper Ore relevant.

## [0.4.3-beta] - 2026-12-11

### Added
- **The source layer: `/mp source` answers "where does this come from?" (`Modules/Sources/Core.lua`, `Modules/Sources/Data.lua`, `Core.lua`, `MightiePack.toc`).** The first build of the 100x roadmap's M1. The advisor has always been able to say an item is better and never whether it is reachable; this is the beginning of the answer, and it answers the only way the pack is allowed to — from what the client actually said. Three sources of truth in order: (1) **observations**, recorded at `LOOT_OPENED` from `GetLootSourceName` / `GetLootSourceInfo` when this client exposes them, stored per item with a count and first/last dates in one add-only key of `MightiePackDB` (`sources`, schema 1, capped at 6 sources per item and 3000 items, with every eviction and every refusal counted); (2) **shipped rows** from `Modules/Sources/Data.lua`, each carrying the citation it rests on and rejected at load without one — deliberately empty today, because a row typed from another client's database is a guess wearing a citation; (3) **registered providers** through `SRC.AddProvider`, the seam the vendor / quest / craft / drop adapters attach to, the same shape as `Verdict.models`. The doctrine is enforced at the single seam every caller passes through: a provider answer without a checkable `basis` is refused by name (`provider_without_basis`) rather than printed, and an empty answer is `no_source_known` — never a "probably a drop". `/mp source <link|id>` prints the answer with its basis and the date it was last seen; `/mp source audit` counts how many of the items you carry the pack can explain and breaks the refusals down by code; `/mp source loot` re-reads the open window. Secret-screened, pcall-guarded, and counted where a read is unavailable — `observed.named/unnamed/no_api` says how much of the world this client is willing to explain, which is the number the next phase is built on. Pinned in `tests/sources_spec.lua` (75 checks, P2 and P7 being the two that matter: no record without a basis, and a loot link whose id is read from `|Hitem:` rather than any "item:" substring — a currency link would otherwise have been recorded as an item).

### Fixed
- **The window-wide loot-source call is behind a switch, and it ships off (`Modules/Sources/Core.lua`, `README.md`).** `GetLootSourceName()` with no argument names the window's source on some clients and answers with the LOOTED ITEM's name on others — and that second shape would record every drop as its own origin, which is a wrong answer wearing a citation. Nothing in the client's generated docs settles which shape Forever has, so the call is now gated by `SRC.ALLOW_WINDOW_SOURCE_FALLBACK` (false) rather than guessed at, and the per-slot call answers alone. The switch has an instrument: `/mp source probe` reads both shapes on an open window, prints each slot's item and per-slot answer, prints the no-argument answer, and says out loud whether that answer is an item's own name — recording nothing at all. `/mp status` reports the switch's state. Pinned in `sources_spec` P7b, including the leg that proves the gate is doing something: off, the same window records an unnamed observation; on, it records the item's name as the source.
- **The source layer's item read, its counting and its coverage number (`Modules/Sources/Core.lua`, `tests/sources_spec.lua`).** Three fixes from review. (1) `GetItemInfoInstant` was read in the `GetItemInfo` order, so `facts.link` held the itemType string ("Armor"), `reqLevel` held the icon file ID, `equipLoc` was never set, and because the link looked filled the real link from `GetItemInfo` was skipped; the instant call now contributes only `equipLoc`, `classID` and `subClassID` (its own seven-value shape, per the client's generated API docs) and every other field comes from the full read. (2) A reopened corpse, or a second `/mp source loot` on the same window, recorded the same items again and inflated `n`; each `(source GUID, itemID)` pair now records once per session and a client that names no GUID records once per window (cleared on `LOOT_CLOSED`), with skips counted in the new add-only `observed.deduped` counter. (3) The audit counted an unnamed sighting as coverage, flattering the headline; it now reports `sourced_named` and `sourced_unnamed` separately and takes the percentage from named only, while `SRC.For` still returns an unnamed observation as a real answer to "have I seen this".
- **The README describes the pack it ships with (`README.md`, `tests/audit_round2_player_spec.lua`).** The file still opened "ships one module, **Touchstone**" against a TOC that loads nine module folders, listed one row in its Modules table, said "the window has three tabs" against a sidebar of three groups and seven entries, omitted `Modules/GearRadar`, `Modules/Hearth`, `Modules/LootRoll`, `Modules/OffSpec`, `Modules/QuestRewards`, every `Modules/Models` file and two window tabs from its Layout inventory, and claimed "146 specs" against 197. It now states the two switchable modules and the features that ship inside the window (with each feature's switch and its default), lists the sidebar as the window builds it, carries the shipped file set exactly, and points at `tests/` for the suite rather than restating a count that goes stale the first time a spec is added. E9 enforced the old text: it asserted "The window has three tabs" and only checked that a handful of hand-picked paths appeared somewhere, so the README could drop eight files and still pass. It now compares three sets both directions — the Layout block against the file set read off the TOC (every shipped file listed, nothing listed that does not ship, counts equal), the module table against every `pkg.RegisterModule` name, and the Options section against every `W.NAV` group and entry — and refuses a hand-kept spec count. Each leg is proven by mutation: dropping `Window/GearRadarTab.lua`, listing a file that does not ship, deleting the HEARTH group, re-adding "146 specs" and registering an unnamed module each fail by name.

## [0.4.2] - 2026-12-10

### Added
- **Live Stat Focus strip in Gear Radar (`Modules/Models/StatFocus.lua`, `Window/GearRadarTab.lua`, `MightiePack.toc`).** Phase 4 PR #4 puts an honest "what should I be shopping for" readout on the Gear Radar page, between the four summary tiles and the slot list, plus a hover breakdown. Every stat it names is a real `judge()` margin from the pack's own counterfactual models (`Physical` / `Tank` / `Caster` / `Healer` v2) run against live totals on a 10-point Classic itemization probe — so raw +1 values are never compared directly and the strip can never disagree with a Touchstone tooltip, because there is no second opinion table to drift. Tiers the result into **Seek first** (share-of-best, capped at 4), **Also helpful**, and **Capped / low value**, and tags the regime in plain English (`hit capped` / `building hit`, `below 440 def` / `crit-immune`, `mana-bound` / `throughput-bound`). Refusals are dropped rather than priced at zero (Expertise for a Hunter, Parry for a bear, Block without a shield), Spirit with **no measured regen slope** is reported as unmeasured with a `Spirit: /mp cal` hint and never guessed, and with no live totals — nil, incomplete, secret, or a class with no model at all (Hunter, Feral) — it falls back to `Verdict.classRoleOrder` and says `Class stat order (live totals unavailable)` in the tooltip. Combat-cached with zero live calls during lockdown, `issecretvalue`-screened, and it touches no SavedVariables. The strip is built from `cardBg` / `cardLine` / `hairline` tokens with zero inline colour literals; `ruleTop` and `listTop` are shifted by `FOCUS_H` (32) so nothing overlaps. It names the character the way `ChestAdvisor.buildSpec` publishes it — `profileLabel`, then `name`, then the client's title-cased class — so a Holy paladin reads `Stat Focus (Holy · Dungeon):` rather than a shouty class token, with the context echoed as its display word (`Leveling` / `Dungeon` / `Raid`). Pinned in `tests/stat_focus_spec.lua` (60 checks) and `tests/gear_radar_spec.lua` (C15–C20).
- **Two-point Spirit casting-regen calibration (`Modules/Models/SpiritCal.lua`, `Modules/Models/Healer.lua`, `Core.lua`, `MightiePack.toc`).** Unblocks healer Spirit arbitration at every level (1–60) and class/talent spec without inventing constants or touching vendored files (`COPY 6 / PATCH 10`). Measures `slope = Δ(GetManaRegen() #2) / Δ(UnitStat("player", 5))` strictly in **mana/sec per Spirit** while guarding against MP5 changes (`dMP5 == 0`, `gearComplete`), aura/buff changes (`auraHash`), level/talent changes, tiny deltas (`|ΔSpirit| >= 5`), combat lockdown, and `issecretvalue`. Supports both guided `/mp cal` (`status` / `clear` / `cancel`) and clean opportunistic passive capture on gear swaps, persists per-character in `ChestAdvisorDB.spiritCal` gated by `(level, talents)`, surfaces a `spirit cal:` line in `/mp status`, and injects `totals.spiritSlopeCasting` / `totals.spiritSlope` through `ChestAdvisor._totals()` so both Touchstone v1 (`Arbitration.lua`) and Healer v2 (`Healer.lua`) consume the measured slope. Also updates `Healer.lua` to honor an explicitly measured `0.0` slope (`>= 0`) while keeping unmeasured (`nil`) refused per §8.8. Pinned in `tests/spirit_cal_spec.lua`.
- **Forager data expansion: complete Classic herb ladder & Fishing starter set (`Modules/Forager/Data.lua`, `Window/ForagerTab.lua`, `Theme.lua`).** Expands Forager's sourced floor with all 11 previously omitted mid/high Classic herbs (`Stranglekelp`, `Wild Steelbloom`, `Kingsblood`, `Liferoot`, `Fadeleaf`, `Goldthorn`, `Khadgar's Whisker`, `Sungrass`, `Ghost Mushroom`, `Golden Sansam`, `Dreamfoil` — completing all 28 open-world Classic herbs in ascending skill order with zero floor pins per Fork 6) plus a sourced 11-entry **Fishing** starter set (`Deviate Fish`, `Oily Blackmouth`, `Firefin Snapper`, `Raw Sagefish`, `Raw Greater Sagefish`, `Stonescale Eel`, `Raw Glossy Mightfish`, `Raw Nightfin Snapper`, `Raw Sunscale Salmon`, `Raw Summer Bass`, `Winter Squid`) kept open to every character regardless of professions. Adds the `Fishing` group header, `"Fishing skill <N>"` readout, and optional availability notes (pools, caves, nighttime/daytime, and seasonal windows) to `ForagerTab`, and raises `Theme.size.foragerListRows` from `56` to `80` so the expanded 64-material list never truncates. Pinned in `tests/forager_data_expansion_spec.lua`.
- **Adventurer's Hearth Home Dashboard (`Modules/Hearth/Core.lua`, `Window/HearthTab.lua`, `Window.lua`, `Window/TouchstoneTab.lua`, `Core.lua`, `MightiePack.toc`).** Phase 5 PR #2 adds a unified **`HEARTH` → `Home`** overview dashboard right at the top of the sidebar (also `/mp home` and a `/mp status` probe line) with zero vendored Touchstone edits. Features a framed 3D `PlayerModel` character portrait (with drag-to-rotate) set over the custom `Media/hearth-scene.tga` cabin hearth backdrop, class-colored character header, live Experience + Turn-in XP bar, four clickable stat tiles (Gold with coin icons, Gear Radar alerts, Bag Space, and Quest Upgrades), a 2×2 Professions skill grid with mini progress bars, and a prioritized Co-Pilot Suggestions feed that jumps directly to Forager Lookup, Gear Radar, or Upgrades. Combat-cached and `issecretvalue`-screened across all Forever 16001 APIs. Pinned in `tests/hearth_home_spec.lua`.
- **Hearth & Walnut Lodge skin & original art assets (`MightiePack/Media/*.tga`, `Theme.lua`, `Window.lua`, `Window/GearRadarTab.lua`, `Window/ForagerTab.lua`, `MightiePack.toc`).** Phase 5 PR #1 introduces 8 original power-of-2 uncompressed 32-bit RGBA `.tga` textures (`crest.tga`, `hearth-scene.tga`, `wood-tile.tga`, `leather-tile.tga`, `filigree-corner.tga`, `plaque-bg.tga`, `nav-sep.tga`, `bar-fill.tga`) and new `Theme.lua` primitives (`T.MediaPath`, `T.TextShadow`, `T.Tile`, `T.FiligreeCorners`, `T.IconFrame`, and `T.Button` `"crimson"` style with bevel sheen). Upgrades the unified window with an overlapping top-left Hearth Medallion crest, carved top-center brass name plaque, seamless walnut timber sidebar and saddle-leather content tiles (working whether Touchstone is on or off), curled antique-brass filigree corners across the frame, Gear Radar tiles/cards, and Forager panels, horizontal bronze sidebar dividers, drop-shadowed FontStrings, cropped item icons, warm ember-gold + cream active sidebar navigation, and a crimson-wax `"Show on map"` button in Forager. Pinned in `tests/hearth_lodge_theme_spec.lua`.
- **Touchstone × XpOverlay quest-upgrade tracker (`Modules/XpOverlay/Core.lua`, `Modules/OffSpec/Core.lua`).** Phase 4 PR #4 connects the XP bar's Turn-in XP overlay directly to Touchstone and Off-spec: during out-of-combat quest-log scans (`XO.Scan`), completed quests' reward items (`GetNumQuestLogChoices`/`GetQuestLogChoiceInfo` and `GetNumQuestLogRewards`/`GetQuestLogRewardInfo`, without ever mutating the player's selected Quest Log entry) are evaluated through `ChestAdvisor._judgeQuestReward` and `OffSpec.EvaluateLink`. Hovering the gold turn-in segment now lists ready-to-turn-in Main-spec (`Upgrade`, green) and Off-spec (`Off-spec: <Spec>`, accent) gear upgrades right beneath the XP/level-up summary (capped at 6 lines + overflow tail), refreshes live on `PLAYER_EQUIPMENT_CHANGED` and Off-spec changes, stays scan-free in combat with full `issecretvalue` screening, and appends the ready-upgrade count to `/mp status`'s XP bar probe line when non-zero. Pinned in `tests/xp_overlay_quest_upgrades_spec.lua`.
- **Touchstone × Forager Bridge: Gear Radar → Forager Lookup (`Modules/GearRadar/Core.lua`, `Window/GearRadarTab.lua`).** Phase 4 PR #3 adds a pure, profession-matched crafting material recommender (`GR.CraftingMaterialForSlot`) and a one-click **`Farm <Material>`** `Theme.Button` directly on weak armor rows (`empty`, `wrong_armor`, `outleveled` on armor slots) in Gear Radar. Matches Cloth → Tailoring (`Linen`..`Runecloth`), Leather and Hunter/Shaman L40+ Mail → Leatherworking (`Light`..`Rugged Leather`), and Warrior/Paladin Mail/Plate → Blacksmithing (`Copper`..`Thorium Ore`) by level band against real `ForagerData` materials, hides cleanly for clean/non-armor/unenchanted-only slots or when Forager or the matching crafting profession is absent, and jumps directly to Forager → Lookup via `Forager.OpenLookup` with verified non-overlapping card geometry. Also refreshes Gear Radar live on `SKILL_LINES_CHANGED`. Pinned in `tests/gear_radar_spec.lua`.
- **Off-spec dropdown in Touchstone → Settings (`Modules/Touchstone/OptionsTab.lua` + `OptionsTab.lua.patch`, `Window/TouchstoneTab.lua`, `Modules/OffSpec/Core.lua`).** Places an **`Off-spec`** dropdown directly under **`Gear for`** inside Touchstone's own Settings tab (matching `Gear for`'s dropdown menu and outside-click dismissal, hidden in standalone mode so standalone layout specs are unaffected). Live-synced in both directions with Pack Settings, `/mp offspec`, Group Loot Rolls, and Quest Reward badges.
- **Quest reward off-spec badges (`Modules/QuestRewards/Core.lua`, `Options.lua`, `Core.lua`).** Phase 4 PR #2 complements Touchstone's Main-spec quest reward marks (`TOPRIGHT` green arrow, `BOTTOMRIGHT` amber trade-off chip / gold vendor coin) by stamping a dark-backed sky-blue **`OS+`** (off-spec upgrade) or slate-blue **`OS?`** (off-spec trade-off) pill at `TOPLEFT` of visible Quest Turn-in and Quest Log reward buttons when a reward qualifies for your configured Off-spec and is not already a Main-spec upgrade. Reuses `OffSpec.EvaluateLink` / `ChestAdvisor._judgeQuestReward` with fail-closed `QuestInfoFrame.questLog` context switching (`GetQuestLogItemLink` vs `GetQuestItemLink`), `issecretvalue` screening, combat deferral, pooled-button cleanup on `OnHide` / `QUEST_FINISHED`, live updates on Off-spec changes, a live Pack Settings toggle ("Quest reward off-spec badges", on by default), and a `/mp status` probe line. Pinned in `tests/quest_reward_badges_spec.lua`.
- **Weakest-Slot Gear Radar (`Modules/GearRadar/Core.lua`, `Window/GearRadarTab.lua`).** Phase 4 PR #1 adds a live equipped-gear audit right under the `TOUCHSTONE` sidebar group (also `/mp radar` and a `/mp status` summary line) with zero vendored-file edits. Scans all combat equipment slots out of combat (combat-cached and `issecretvalue`-screened), skips off-hand empty warnings when wielding a 2H weapon and low-level trinkets/relics, flags empty slots, armor material below your class's best (`Verdict.bestArmor`), outleveled item level / white-grey quality, and missing enchants on enchantable slots (via item-link enchant ID), and ranks your weakest slots to the top with live hover tooltips. Clicking any of the four summary tiles (`EMPTY / ARMOR`, `OUTLEVELED`, `NO ENCHANT`, `CLEAN SLOTS`) filters and highlights matching slots in the list below (including multi-flag items), and clicking again restores the full list. Pinned in `tests/gear_radar_spec.lua`.
- **Dungeon loot roll badges (`Modules/LootRoll`).** Group Loot Roll popups (`GroupLootFrame1..4`) now show Touchstone's green upgrade arrow or amber trade-off badge right on the item icon while the roll timer is up, evaluated through Touchstone's existing link-generic judge with zero addon comms, secret-value screening, combat deferral, and pooled-frame teardown. Includes a live Pack Settings toggle ("Dungeon loot roll badges", on by default, no reload) and a `/mp status` probe line.
- **Dual-spec / Off-spec gear hints (`Modules/OffSpec`).** Hybrids and multi-spec characters can pick an optional per-character off-spec via `/mp offspec <spec|off>` or the live Pack Settings **"Off-spec"** cycler button (stored per character in `ChestAdvisorDB.offSpec`, off by default, no reload). When hovering an item that is not a Main-spec upgrade, tooltips append a sky-blue `Off-spec upgrade (<Spec>)` or slate-blue `Off-spec trade-off (<Spec>)` line evaluated through Touchstone's own link-generic judge.
- **Off-spec badges on Group Loot Roll popups (`Modules/LootRoll` × `Modules/OffSpec`).** When a dungeon drop is not a Main-spec upgrade but qualifies for your configured off-spec, the roll icon displays a distinct dark-backed sky-blue **`OS+`** (upgrade) or slate-blue **`OS?`** (trade-off) pill anchored `BOTTOMRIGHT` — with no `TOPRIGHT` main-spec arrow so off-spec gear is unmistakable at a glance. Changing your off-spec updates visible roll frames live.
- **Physical DPS live-stats counterfactual arbitration (`Modules/Models/Physical.lua` + `Verdict.models` seam).** Phase 3 PR #1 extends Touchstone's finite-difference + parameter-uncertainty error-band arbitration beyond Healers to all 6 physical DPS classes / 12 profiles (Warrior Arms/Fury, Ret Paladin, Enhancement Shaman, Feral Cat Druid, Rogue, Hunter). Trade-offs like `+1% Crit vs. +40 Str`, `+2% Hit vs. +5 Str`, and Feral Cat `Agility vs. Strength` now resolve decisively against your character's live Attack Power, Weapon DPS, Crit, Hit/Expertise caps, and context (Leveling / Dungeon / Raid) while staying honest (`under the band`) on close calls and failing closed on unpriced stats or missing/secret totals. Includes a reusable `Verdict.models` registration seam for upcoming Tank and Caster models, plus `tests/physical_dps_arbitration_spec.lua` and the Physical DPS slice in `tests/all_class_golden_spec.lua`.
- **Tank survivability live-stats counterfactual arbitration (`Modules/Models/Tank.lua`).** Phase 3 PR #2 plugs directly into `Verdict.models` (zero vendored-file edits) to cover all 3 tank classes / 8 profiles (Prot Paladin, Prot Warrior, Feral Bear Druid). Uses a finite-difference Effective Health × Time-to-Death survivability blend with the exact 440 Defense crit-immunity breakpoint, Armor mitigation, Dodge/Parry/Block scaling, and parameter-uncertainty error bands. Pure survivability trades (`+1 Stamina vs. +15 Defense` below 440, over-cap Stamina vs. Defense, Bear Armor vs. Stamina) resolve decisively while threat-vs-survival pairs (`Spell Power`, `Hit`, `Expertise`, `Crit`) fail closed to honest `TRADE_OFF`s. Pinned in `tests/tank_arbitration_spec.lua` and the Tank slice of `tests/all_class_golden_spec.lua`.
- **Caster DPS live-stats counterfactual arbitration (`Modules/Models/Caster.lua`).** Phase 3 PR #3 plugs directly into `Verdict.models` (zero vendored-file edits) to cover all 5 caster DPS classes / 9 profiles (Elemental Shaman, Balance Druid, Arcane/Fire/Frost Mage, Affliction/Demonology/Destruction Warlock, Shadow Priest). Prices generic + school-specific Spell Power, Spell Hit (with exact 16% raid / 5% dungeon / 3% leveling caps and context-flip reporting), Spell Crit (respecting Intellect-to-crit scaling, talent crit multipliers, and Affliction/Shadow DoT non-critting shares), and Spell Haste with full parameter-uncertainty error bands. Sustain, resistance, and off-school stats (`Spirit`, `SpellPenetration`, off-school spell power) fail closed to honest `TRADE_OFF`s. Pinned in `tests/caster_arbitration_spec.lua` and the Caster slice of `tests/all_class_golden_spec.lua`.
- **Healer v2 live-stats counterfactual arbitration (`Modules/Models/Healer.lua` + `Verdict.lua` fallback).** Phase 3 PR #4 completes all four roles across all 4 healer classes / 5 profiles (Holy Paladin with Illumination 60% crit mana refund, Resto Shaman, Resto Druid, Holy Priest with Meditation + Spiritual Guidance, and Disc Priest) at all levels 1..60, pricing Healing, SpellPower, Intellect, MP5, Spell Crit, and Spell Haste with `min(C_time, C_mana)` finite-difference physics and parameter-uncertainty bands. Spirit prices only from a **measured** regen slope (`totals.spiritSlope` / `spiritSlopeCasting`); with no measurement a Spirit-moving pair is refused as `spirit_slope_unmeasured` rather than valued on an assumed constant — the same §8.8 refusal Touchstone's own model makes. Steps in cleanly when Touchstone's built-in `Arbitration` v1 declines for missing spell records or Crit/Haste/MP5 moves, while never bypassing `no_totals` / `secret_totals` / `incomplete_totals` / `no_role`. Also tightens `Tank.ReadTotals` to fail closed (`def=nil`) when all three defense APIs are absent (no bare `5 * level` synthesis) and adds `heal[...]` to `/mp status`. Pinned in `tests/healer_v2_arbitration_spec.lua` and the Healer v2 slice of `tests/all_class_golden_spec.lua`.
- **Live-model `/mp status` probe and Pack Settings UI polish (`Core.lua`, `Theme.lua`, `Options.lua`).** `/mp status` now includes a compact `models (3 registered): phys[...] | tank[...] | caster[...]` line printing the live out-of-combat totals read from Forever's APIs (or `off`/`unavailable` when disabled or secret) for fast in-game verification. Pack Settings renames the stale `XP BAR` section heading to `FEATURES` and replaces Blizzard's red `UIPanelButtonTemplate` buttons (`Gear for`, `Off-spec`, `Report a bug`, `Suggest an idea`) with a new `Theme.Button` dark-ledger & warm-gold button primitive matching the rest of the window.

### Fixed
- **The Home page's Refresh button wears the same skin as Gear Radar's (`Window/HearthTab.lua`).** Home's copy carried `style = "crimson"`, so the same control was red with a gold border on one page and dark slate with a gold border on the other — a seam left by the two phases shipping a week apart. It now takes the default style both pages read.
- **The sidebar version label has its own line (`Window.lua`, `tests/window_version_fit_spec.lua`, `tests/window_header_version_spec.lua`).** Beside the name the label had about eight characters of room — enough for `v0.3.35-beta` and nothing more — so a dev stamp like `v0.4.1-dev.ac1e1ca` was clipped to `v0.4.1-…` and the build could not be read off a screenshot. The label now sits under the name at the same left edge, using the line's clearance the brand block already reserved between the name and the first group label; the right pad, the set size, the no-wrap rule and the name above it are unchanged.
- **Live-playtest polish: Gear Radar healer armor rule, grounded 3D portrait, and walnut sidebar contrast (`Modules/GearRadar/Core.lua`, `Window/GearRadarTab.lua`, `Theme.lua`, `Window.lua`, `Window/HearthTab.lua`, `Modules/Hearth/Core.lua`).** Gear Radar now detects Healer specs (`GR.IsHealerSpec`, reading `ChestAdvisor.buildSpec()` for Holy Paladin, Resto Shaman/Druid, and Holy/Disc Priest) and skips `"Wrong armor"` flags so healers legitimately wearing Cloth/Leather/Mail healing pieces (e.g. `Cassandra's Grace` on a Holy Paladin) are not flagged as urgent, showing `Healer (any armor)` in the header; also anchors Gear Radar's boot/event frames against GC. On Home, shifts the 3D `PlayerModel` anchor down onto the cabin floorboards so characters no longer hover, and brightens the urgent Gear Radar suggestion title to warm amber (`warning`). Across the unified sidebar, introduces `Theme.pack.navGroupText` (warm gold) and `Theme.pack.navIdleText` (warm parchment cream) so group headers (`HEARTH`, `TOUCHSTONE`, `FORAGER`), inactive nav entries, and the version tag read crisply over the dark walnut wood grain. Pinned in `tests/playtest_polish_spec.lua`.
- **Role-aware arbitration tooltip & Upgrades-row headlines (`Modules/Models/TooltipPhrasing.lua`, `MightiePack.toc`).** Fixed a live bug reported on a Warrior where Physical DPS, Tank, and Caster DPS arbitrated items displayed Touchstone's hardcoded `"dungeon healing"` / `"leveling healing"` / `"raid healing"` wording (e.g. `"Sidegrade — dungeon healing, too close to call on output"` on an Agility vs. Strength cloak). Installs an idempotent, zero-vendored-edit hook onto `ChestAdvisor.tooltipUI` so Physical DPS reads `"<context> physical DPS"`, Tank reads `"<context> tanking"`, Caster DPS reads `"<context> caster DPS"`, and Healer stays `"<context> healing"`, while extending `drivingPhrase` to translate all Physical, Tank, and Caster driving terms (`attack power`, `hit`, `expertise`, `health`, `armor`, `defense`, `avoidance`, `block`, `spell power`, `spell hit`, `spell crit`, `spell haste`). Pinned in `tests/tooltip_model_phrasing_spec.lua`.
- **Forager cloth access, login profession refresh, OpenLookup auto-scroll & button styling (`Modules/Forager/Core.lua`, `Window/ForagerTab.lua`).** Cloth (and future fishing entries) now stays open to every character in Forager rather than being dimmed behind Tailoring/First Aid, while Herbs, Ore, and Leather remain strictly profession-gated; `EnableRuntime()` now also refreshes professions on `PLAYER_LOGIN` and `PLAYER_ENTERING_WORLD` so `ADDON_LOADED` cannot cache an empty profession list; `OpenLookup` auto-scrolls the left material list when jumping to an off-screen material; and the `"Show on map"` button now uses `Theme.Button` instead of Blizzard's red `UIPanelButtonTemplate`.
- **Touchstone Settings dropdown strata & opaque backdrop (`Modules/Touchstone/OptionsTab.lua` + `OptionsTab.lua.patch`).** Fixed an attach-order bug where `Window.AttachTouchstone()` calling `StatForgeMainFrame:SetFrameStrata("MEDIUM")` after initial build reset `Off-spec` and `Gear for` dropdown menus back to `MEDIUM` behind `viewport` / `About` (rendering `About` over the menu and swallowing clicks). Both dropdowns now re-assert `FULLSCREEN_DIALOG` (menu & item buttons) / `FULLSCREEN` (outside-click catcher) and elevated frame levels on every open, carry an explicit opaque dark `BACKGROUND` texture, and dismiss each other when opened.
- **Off-spec pill dark backdrop & upgrade-arrow glow cleanup (`Theme.lua`, `Modules/QuestRewards/Core.lua`, `Modules/LootRoll/Core.lua`).** Added `offSpecPillBg` (`craft = "panelDeep"`, alpha `0.92`) to `Theme.pack` and switched both Quest Rewards and Group Loot Roll `OS+`/`OS?` pill backgrounds from `T.R("panelDeep")` (which fell through to `Theme.R`'s white fallback because `panelDeep` lives in `Theme.craft`) to `T.R("offSpecPillBg")`, fixing the bright white box behind `OS+`/`OS?` pills. Also post-hooks `TouchstoneMarks.Attach` from pack-owned code (zero vendored edits) to hide the boxy 25×25 solid-color square `arrow.__glow` texture while keeping the bobbing green upgrade arrow and dark contrast backing intact.
- **Minimap button outer-rim orbit (`Modules/Touchstone/UI.lua` + `UI.lua.patch`).** `StatForgeMinimapButton` now computes its orbit radius from `Minimap:GetWidth() / 2 + 7` (falling back to `80` when `Minimap` dimensions are unavailable or secret) and refreshes its position on `Show` and drag, moving the gold compass icon from inside Forever 16001's larger minimap out onto the outer brass ring alongside other addon icons.
- **Gear Radar live layout and severity-first ranking (`Window/GearRadarTab.lua`, `Modules/GearRadar/Core.lua`).** Replaced the non-existent `"title"` font token with `Theme.font.display` (`GameFontNormalLarge`), anchored the header, 4 full-width summary tiles, and scrollable slot list explicitly to `TOPLEFT` of the Gear Radar panel (preventing the content from dropping below the window), and sorted slots strictly by severity first (`critical` Empty slots always above `warn` Wrong Armor / Outleveled).
- **Forever 16001 live-playtest fixes (`Tank.lua`, `Core.lua`, `Verdict.lua` patch).** Fixed three issues found in live Forever 16001 (build 71346) testing: (1) `Tank.ReadTotals` and `Verdict.playerDefenseSkill` now fall back to `UnitDefenseSkill("player")` and `5 * level + GetCombatRatingBonus(CR_DEFENSE_SKILL)`, isolate optional block/parry reads so a missing or secret `GetShieldBlock()` never blanks out HP/Armor/Defense, and report the exact reason in `/mp status` if unavailable; (2) `Verdict` now parses valid thousands-comma armor and rating lines (`1,257 Armor`, `+1,050 Bonus Armor`) so 1,000+ armor shields and plate pieces no longer fail to classify; (3) `Verdict`'s pool-fence lookups now fall back from `SpellPower` to `pool.SpellDamage` (without adding an unowned key to the pool-floor learner) so large Spell Power losses on non-healers are protected by the pool fence, and `Verdict.compareWeapon` dispatches non-healer weapon trade-offs to registered `Verdict.models`.
- **Spell Crit and below-cap Defense losses are now protected by the character pool fence.** `Verdict.poolFromTotals` now folds `totals.crit` (in rating units, for caster and healer profiles) and bonus Defense above base `5 * level` (for defensive tank profiles) into the live character pool. A small top-stat gain (+1 Spell Power or +1 Stamina) no longer silently forgives a large Spell Crit (-2% Crit) or Defense (-15 Defense below 440) loss as an Upgrade when character totals are present; it flags Trade-off instead. Pinned alongside a new 9-class, 33-profile golden regression suite (`tests/all_class_golden_spec.lua`).

### Removed
- The `/mp platediag` diagnostic instrumentation - the probe command, the window build counters it read, and the plate colour record, added in 0.3.79b-beta and extended in 0.3.79c-beta to find the nav plate fault - is removed. The fault it found is fixed (0.3.79d-beta: the plate is raised to BACKGROUND, sublevel 1); the probe was scaffolding and does not stay in the shipping line. Its spec goes with it.

## [0.3.92] - 2026-12-08

The full release of the Dec 7–8 audit-and-reprice stack: the 0.3.71–0.3.73 and 0.3.79–0.3.92 branch betas merged to main (PRs #210–#212, #217–#228) after the betas were verified in game — the Forager list clamp, the window position restore, the hunter checks and the Sash/Chain context readings were all confirmed live on the owner's characters. One line per beta:

- **0.3.71-beta -** Attack-power and healing sentence items judge again: the line reader learned the plain "Increases attack power by N." and the short "Increases healing done by up to N." sentences.
- **0.3.72-beta -** Protection Paladin's endgame pricing re-sourced for this client: Stamina on top, spell power priced, weapon damage at half the Retribution rate — every value directional, from Blizzard's Nov 17 Soulforge note and Neo's build-71309 data.
- **0.3.73-beta -** Protection Paladin leveling follows the tank's own order now (Stamina, then spell power, then weapon damage and Strength together), instead of the general sheet's Defense-first line.
- **0.3.79-beta (through 0.3.79d-beta) -** The active sidebar word can no longer be left dark on dark: the gold plate under the selected entry heals itself, and the lettered builds carried the platediag diagnostic that chased the fault.
- **0.3.80-beta (and 0.3.80b-beta) -** A window that fails to build now says so instead of opening quietly to nothing; audit housekeeping alongside (dead lint config out, sizes tokenised, error stores surfaced).
- **0.3.81-beta -** Long Forager answers no longer lose their tail: the answer column scrolls, and anything past the pool is stated rather than dropped.
- **0.3.82-beta (and 0.3.82b-beta) -** Round-2 audit fixes: Forager records only loot that was actually taken, "Show on map" honours your own finds outside the guide's zones, an inert module's Settings row shows its running state, and craft tokens resolve their stated alpha.
- **0.3.83-beta -** Round-2 PR E: the Touchstone tab names the actual problem (missing, off, or inert), bare /touchstone switches tabs instead of closing, the XP overlay handles the exact-level edge, and the README is back in step.
- **0.3.84-beta (through 0.3.84g-beta) -** The robustness round (round-2 PR F): a batch of small defensive fixes across the pack's own files, each pinned by a spec — plus the platediag extensions and the one-line sidebar version tag from the lettered builds.
- **0.3.85-beta -** The vendored-lane round-2 fixes (VB-1, VB-2, VB-4, VB-5) ride the Touchstone patch lane: the bag scan's combat guard fails closed, diagnostics screen secret values, and two more.
- **0.3.86-beta -** The reverse tier counts the gains together (the B-floor): an Upgrade demoted by the old single-gain test is restored when the priced gains together, floored, outweigh the largest single loss.
- **0.3.87-beta -** A pair can no longer read Upgrade in both directions: the mirror fence tests the yield at each direction's own totals, and a mirror promotion names the gain that earned it.
- **0.3.88-beta -** The outside audit's six fixes (MP-1..MP-6): the Forager answer column can no longer be built at width 0, its list wheel clamps to the scroll range, the tooltip callback guards GetUnit, item icons accept a fileID answer, and XP bar discovery skips hidden bars.
- **0.3.89-beta -** Three review fixes (H-1..H-3): /mp status reads a plain "not installed" as one, the frame ring and sidebar take the same claimed-folder gate as the fill, and a window build that fails partway leaves nothing on screen.
- **0.3.90-beta -** The Forager list clamp states its range from the rows actually painted, not the full row pool — the wheel now stops at the last material, verified live.
- **0.3.91-beta -** The window reopens where you left it (the position restore anchors to the corner the saved numbers were measured from), and restyled text keeps its font flags.
- **0.3.92-beta -** The whole stack on main, republished unchanged as the final check before this release.

## [0.3.91-beta] - 2026-12-08

### Fixed
- **The window reopens where you left it.** The pack saves the window's position as screen coordinates measured from the screen's bottom-left corner, but restored it against the parent's top-left — so after a reload the window landed in a different spot than the one it was dragged to, offset by the parent's height. The restore now anchors against the bottom-left, replaying the saved numbers exactly.
- **Restyled text keeps its font flags.** The theme's font helper read a font's current face through a wrapper that keeps only the first result, so the font's own flags (an outline, say) never arrived and every restyle silently reset them to none. The read now goes direct, and a restyle changes the size while the flags ride through untouched.
## [0.3.90-beta] - 2026-12-08

One fix on the audit-fix branch, from the owner's live re-test of 0.3.89-beta. This branch is marked "rebase after stack merges."

### Fixed
- **The Forager material list no longer wheels past its last row into blank space.** The MP-5 wheel clamp took the list's content height from the scroll child, but the child is built at the full row pool's height (56 rows) whatever is painted - so the clamp's ceiling sat as many rows past the last row as the pool had unpainted slots (nine rows on the tested guide), and hard scrolling stopped over an empty panel below the last material. The range is now stated from the populated rows Render just painted. Pinned in forager_list_wheel_clamp_spec, whose first leg now follows the rows and fails on the pool-height reading.

## [0.3.89-beta] - 2026-12-08

Three more fixes on the audit-fix branch, from a review of the robustness round (#224) as it sits in the combined stack. This branch is marked "rebase after stack merges."

### Fixed
- **`/mp status` no longer calls a missing NodeTrail "unknown".** When the pack's detector answered plainly — NodeTrail is not installed — the status line read the answer through a shortcut that turns "no" into "no answer", so it printed "installed state unknown" instead. The answer is now read as it was given: installed, not installed, and unknown each print their own line.
- **The window border and sidebar no longer draw from a folder that is not there.** With Touchstone unticked, the window's fill already fell back to its flat colour instead of drawing slices of missing art — but the frame's gold ring and the sidebar's wood skin still took the missing folder's path, marked themselves drawn, and skipped their fallbacks, leaving the window borderless beside its flat-filled interior. They now sit behind the same claimed-folder check as the fill: with the module off, the ring falls back to its hairline and the sidebar to its flat fill.
- **A window build that fails partway leaves nothing on screen.** The window frame appeared the moment it was created, so an error midway through the build left a half-built window standing, and the retry built a second frame under the same name. The frame is now hidden from the moment it exists, and a failed build hides its frame before the next try — the retry builds one window, and only that one is ever shown.

## [0.3.88-beta] - 2026-12-08

The six fixes from the outside (Antigravity) audit of the 2026-12-08 snapshot stack, built on the full draft stack including the robustness round (#224). This branch is marked "rebase after stack merges."

### Fixed
- **The Forager answer column can no longer be built at width 0.** Its scroll child's width was measured once when the tab was built — before the window had been laid out, that read could be 0, and the column measured its lines against nothing. Every render now restates the child's width from its host whenever the host reads a real width.
- **The Forager material list stops at its last row.** Its mouse wheel clamped at the top and nowhere else, so the guide could be wheeled far past the end into blank space. The list's scroll range is now stated on every render — content height minus the viewport, the same shape the answer column already used — and the wheel clamps to it.
- **Hovering a unit with a tooltip that lacks GetUnit can no longer error.** The Forager's tooltip callback now checks the method exists and calls it guarded, quietly returning when it cannot.
- **Item icons that answer as a file number now show.** The upgrades list accepted only text icon paths; on clients where the icon read answers with a fileID number (or an empty string), rows showed a blank. A non-empty string or a positive number is now accepted. (Vendored file — the change rides the Touchstone patch lane.)
- **XP bar discovery no longer anchors to a hidden bar.** A named bar or manager child that exists but is not on screen — hidden, or zero-width — is skipped for selection in favour of any live bar, the container walk included. Only when nothing live exists anywhere is the hidden bar returned, so the status line still says "bar-hidden" rather than "no bar" when your bar is merely hidden.

## [0.3.84g-beta] - 2026-12-07

A re-publish of 0.3.84f-beta with one small fix added (the sidebar version tag); everything in the 0.3.84f-beta, 0.3.84e-beta, 0.3.84d-beta, 0.3.84c-beta, 0.3.84b-beta and 0.3.84-beta entries below is unchanged — the platediag instrumentation included.

### Fixed
- **The sidebar version tag stays on one line.** A lettered beta string ("v0.3.84f-beta") broke at its hyphen inside the label's bounded width and stacked onto two lines beside the MightiePack name. The label now sets word wrap off, so the string can never take a second line; the anchors, the right pad and the set size are unchanged. Pinned in window_version_fit_spec, whose new no-wrap check fails on 0.3.84f-beta.

## [0.3.84f-beta] - 2026-12-07

DIAGNOSTIC — instrumentation only, no behaviour change. A second probe build on the same branch as 0.3.84e-beta: the first probe showed the missing nav plate reading perfect on every value it printed (shown, visible, right colour, right parent, one build), so this build reads the one thing the first probe did not — the draw layers of everything on the row, the plate's neighbours included.

### Added
- **`/mp platediag` region walk.** After the existing lines, the command now prints the current entry's button frame level, then walks every region the button owns and every region of any child frame it owns: object type, draw layer and sublevel, shown state and alpha for each region, and for textures the vertex colour plus the recorded plate colour where one was recorded. The pack builds no backdrop regions itself (the row's backdrop is SetBackdrop on the button), so any backdrop texture in the walk is the client's own region, at whatever layer the client gave it — which is exactly what this build exists to read. Every read stays guarded; a missing or failing API prints `n/a` and the command never errors. Extended in platediag_spec, whose walk checks fail on 0.3.84e-beta.

## [0.3.84e-beta] - 2026-12-07

DIAGNOSTIC — instrumentation only, no behaviour change. This build adds read-only counters and a probe so a live session can report what the nav plate is actually doing; nothing about the plate, the backdrop, the window build or any verdict changes.

### Added
- **Window build counters.** `W._diagBuildEntries` counts every entry into the window's ensure path and `W._diagBuildRuns` counts each completed window build (the frame cached, as the existing re-entrancy guard already defines completion). Neither counter changes when or how the frame is assigned.
- **Plate colour record.** The theme's flat plate path now also records, on the texture itself, the exact colour values it passed to the texture call (`_diagPlateColor`), so a probe can compare the recorded colour against the texture's live vertex colour. No computed value changes.
- **`/mp platediag`.** A new slash subcommand that prints, for the current nav entry only: the tab, its button and plate, the plate's shown/visible state, alpha and effective alpha, vertex colour alongside the recorded flat colour, its parent and whether that parent is the current button, its size and draw layer, and the two build counters above. Every read is guarded — a missing or failing client API prints `n/a` and the command never errors. With no plate on the current entry it prints `no plate` and the counters. Pinned by the new platediag_spec, which fails on 0.3.84d-beta.

## [0.3.84d-beta] - 2026-12-07

A re-publish of 0.3.84c-beta with one more fix added (the /mp status interface read, again); everything in the 0.3.84c-beta, 0.3.84b-beta and 0.3.84-beta entries below is unchanged.

### Fixed
- **/mp status prints the real interface version on this client — by the other road.** The 0.3.84b fix widened the metadata helper to accept the Interface field as a number, and its spec passed, but live on 0.3.84c the line still read "interface unknown": probed directly, this client's metadata provider returns *nil* for "Interface" even though the TOC declares 16001 (it answers "Version" fine, which is why the version line always read). No metadata read can answer here, so the widening never fires. The status now falls back, when the metadata does not answer, to GetBuildInfo's fourth return in the standard return shape, where that value is the client's tocversion — the same source the bug report's client line already prints "interface 16001" from. The TOC metadata stays the first source wherever it answers (string or number); in the split GetBuildInfo shape there is no fallback, because there the fourth return is the build, and the interface stays "unknown" rather than print a wrong number. Pinned by status_meta_spec cases (j), (k) and (l), of which (j) — Jeremy's exact live shape — fails on 0.3.84c-beta.

## [0.3.84c-beta] - 2026-12-07

A re-publish of 0.3.84b-beta with one more fix added (the see-through window with Touchstone off); everything in the 0.3.84b-beta and 0.3.84-beta entries below is unchanged.

### Fixed
- **The pack window is no longer see-through when Touchstone is off.** Unticking Touchstone and reloading left the window's interior transparent over live terrain. The vendored Touchstone body loads either way, and with the module off nothing ever claims the pack's own asset root, so the body's art lookup answered from its factory default — the standalone addon's folder, which is not installed. The window's gate could not tell a wrong-folder path from a good one: it drew its nine background slices from a file that is not there, counted that as drawn, and the flat opaque fallback never stood. The pack now records the asset root it claims, the window takes the sliced fill only for a path under that claimed root with the creation guarded, and every other shape falls back to the flat opaque fill. With Touchstone on, the fill is the same nine slices from the same art, unchanged. Pinned by the new window_fill_module_off_spec (which fails on 0.3.84b-beta) and by a pack-folder assertion added to window_fill_inset_spec.

## [0.3.84b-beta] - 2026-12-07

A re-publish of 0.3.84-beta with two more fixes added (the /mp status interface read, and the Pack Settings state words); everything in the 0.3.84-beta entry below is unchanged.

### Fixed
- **/mp status now prints the real interface version on this client.** The status read the TOC's Interface field through the pack's metadata helper, which only accepted string values — but this client's metadata provider hands Interface back as a number (16001), so the line read "interface unknown" while the version line beside it read fine. The helper now stringifies that one field's numeric value on both provider paths; every other field keeps the string-only guard, so a numeric Version is still not metadata and PackVersion's output is unchanged. Pinned by status_meta_spec case (i), which fails on 0.3.84-beta.
- **The Pack Settings state words sit on their own rows.** Each module's "on"/"off" word was anchored once, when it was created, to the module card's centre-right — so with two modules both words stacked on that single point, and what the player saw was one word floating between the Touchstone and Forager rows. The word is now re-anchored on every panel sync, in the same pass that positions its row's checkbox: right edge on the card, centred on its own row. Its text and colour rules are unchanged, as is the create-or-repair behaviour. Pinned by the round2_robust_spec state-word anchor checks, which fail on 0.3.84-beta.

## [0.3.84-beta] - 2026-12-07

### Fixed
- **Robustness round (Jia's round-2 audit, PR F).** A batch of small, defensive fixes across the pack's own files, each pinned by a spec: the main window caches its frame only once the build has finished (a failed build can be retried, and art paths resolve through the theme's guarded helper, never a raw host call); the bug-report popups hide at birth and roll back a half-drawn skin before the flat fallback paints; /mp status reads both GetBuildInfo shapes this client family returns and prints "unknown" when NodeTrail's presence cannot be told; every version string goes through the one PackVersion strip, so a source checkout reads "dev" on every surface; Touchstone stays inert whenever the standalone-detection record is missing or uncertain, not only when the skip flag survived; the error handler counts itself installed only once the client accepts it, and stops listening for addon loads after that; a corrupt MightiePackDB, StatForgeDB or ForagerDB is kept under a `_corrupt` key with one chat line instead of being silently discarded; the Forager's deferred badge refresh can retry after a failed registration, an empty finds table no longer counts as coverage, and malformed recorded spots are skipped rather than erroring; the Pack Settings state word is repaired on every panel sync; and the last hard-coded tooltip whites, sizes and chat prefixes moved onto theme tokens.

## [0.3.71-beta] - 2026-12-06

### Fixed
- **Attack-power and healing sentence items judge again.** Touchstone's line reader could not place two plain sentences the client prints — "Equip: Increases attack power by N." and the short "Equip: Increases healing done by up to N." — and leaned on the client's own stat read to reconcile them, so an item whose client read came back empty (a suffix item) read "Can't judge — cannot classify" on every spec. Both sentences are now read directly; the healing one counts as Healing only, since the sentence states no damage. Nothing else moves: no weights change, the ranged attack-power sentence and the "when fighting" lines keep exactly the reads they had, and an item carrying both the sentence and a full client read counts the stat once, as before.

## [0.3.73-beta] - 2026-12-06

### Changed
- **Protection Paladin leveling follows the tank's own order now.** Touchstone's Protection leveling list was the general priority sheet's Protection line, which puts Defense first — so while leveling, where nobody is anywhere near the 440 cap, a +Defense piece outranked both Stamina and Spell Power. The leveling list now follows Neo's Forever Protection order (build 71309 research, marked DIRECTIONAL, with Blizzard's Nov 17 Soulforge hotfix note behind it — Spell Power is the tank's primary damage and threat stat): Stamina > Spell Power > Weapon Damage / Strength > Block Chance > Hit > Agility > Intellect > Defense last, as a tiebreaker. Spirit is not ranked for Protection (its mana comes from blocking), and neither is Armor. Holy and Retribution leveling, every level-60 list and Warrior are unchanged. Measured on a fixed 4,320-pair sweep: 1,308 Protection leveling verdicts move (436 per Protection variant), none anywhere else; the reference pairs are pinned in `tests/touchstone_prot_leveling_order_spec.lua` and the divergence is logged in `docs/touchstone-divergences.md`.

## [0.3.87-beta] - 2026-12-08

### Fixed
- **A pair can no longer read Upgrade in both directions.** On 0.3.86, with Jailer's Discarded Chain equipped, the Lilac Sash in bags also read "Upgrade, decided by Stamina" — its +9 Intellect earned a mirror-fence promotion on the same pair the chain won the other way by the reverse tier's combined-gains lift. Where the swap-back would itself clear the reverse tier at the totals the other wearer sees, the mirror promotion now yields and the pair stays a Trade-off: the Sash reads Trade-off against the equipped Chain, and the Chain still reads "Upgrade: decided by Stamina & Armor." Each direction is judged at its own wearer's totals — the same totals your client shows when you hover.
- **Mirror promotions name the gain that earned them.** A mirror-fence Upgrade used to headline the stat it overruled — Windchaser Cuffs read "Upgrade, decided by Healing Power" over the −2 Healing they give up. The headline now names the qualifying gain: "Upgrade, decided by Intellect." Stacked on the Protection Paladin reprice (#211) and the reverse-tier combined gains (0.3.86).

## [0.3.86-beta] - 2026-12-07

### Changed
- **The reverse tier now counts the gains together.** Since Dec 5, an Upgrade from the top-stat rule was demoted to a Trade-off when the top stat's gain, measured against its pool, did not on its own beat the biggest single loss — so Jailer's Discarded Chain read "Trade-off: +7 Stamina doesn't outweigh −9 Intellect" even though the chain also brought +93 Armor. The demotion now sums the pool shares of every priced gain whose stat is priced at least as heavily as the stat being lost (the bar is capped at 0.5): Stamina's 5% and Armor's 10% together beat Intellect's 10%, and the chain reads "Upgrade: decided by Stamina & Armor." A gain a spec prices at zero never counts toward the sum. The walk, the pool fence and the gain fence are unchanged, and a demotion no sum can lift reads exactly as before. Stacked on the Protection Paladin reprice (#211); Haste stays unpriced, as before.

## [0.3.85-beta] - 2026-12-07

The vendored-lane fixes from Jia's round-2 audit (items VB-1, VB-2, VB-4, VB-5). Every change rides the Touchstone patch lane — a `.patch` file against the StatForge pin, regenerated vendored files, each labelled for upstream — and each was checked in the shipped code before it was fixed. One audit item (VB-3, quest hooks installing at load) was checked and does NOT hold: the quest surface already installs only when the module is enabled, so it is pinned by a new spec instead of changed.

### Fixed
- **The bag scan's combat guard now fails closed.** The scan defers while you are in combat, but its lockdown check read a *failed* check as "not in combat" — so on a client where that check throws, the scan ran mid-fight and read the combat-secret numbers the deferral exists to avoid. Both of its combat reads now treat a throw as combat, matching the toast click's guard and the totals reader, which already failed closed.
- **Diagnostics can no longer trip over a secret value.** The `/sf diag` probe report turned probed return values into text without the secret screen the deep probe already uses, so a secret return could raise inside the report — the tool whose whole job is describing a broken client — or be misreported as a healthy table. Probed values, error objects, and the CLIENT line's fields are now screened first and reported as `SECRET(<type>)`.
- **The addon-compartment button no longer hides other addons' tooltips.** Its mouse-leave handler hid the shared GameTooltip unconditionally, so if another surface had taken the tooltip over, leaving the compartment button slammed a tooltip shut that Touchstone no longer owned. It now hides the tooltip only when it still owns it.
- **Wheel ticks that move nothing no longer re-layout.** At the top or bottom of the Log tab and the Settings tab, every further wheel tick re-measured and re-stacked the whole tab for a picture that could not change. Both handlers now compare first: a tick clamped to the position already on screen returns without a layout pass; a tick that moves still lays out exactly once.

## [0.3.83-beta] - 2026-12-07

Jia's round-2 audit fixes, PR E: the window's edges, the XP overlay's edges, and the README.

### Fixed
- **The Touchstone tab names the actual problem.** When Touchstone cannot show, the tab used to print "Touchstone is off. Turn it on in Pack Settings." for every failure. Missing, off and inert are now three different sentences: only "off" sends you to Pack Settings, and the inert sentence says the standalone Touchstone folder is installed (remove that folder from AddOns, then reload) — the one fix that actually un-inerts it.
- **Bare `/touchstone`, `/sf` and `/statforge` switch instead of closing.** If the window is open on another tab, the bare command now lands it on Touchstone, as the README always promised; it closes only when the window is already on Touchstone.
- **Your last Touchstone page is remembered across sessions again.** The first window attach of a session used to force the Upgrades page, stomping the saved inner tab; it now restores the page you left (an explicit page, like `/touchstone options`, still wins). The window seam also reports honestly whether the window opened.
- **Turn-ins that land exactly on the next level now say so.** The XP overlay's level-up mark and the tooltip's "Enough to reach level N" line used to require XP to spare, so an exactly-enough haul drew a full gold segment that claimed nothing. An exact reach now shows the mark and the level line (with no "to spare" — there is none).
- **The XP overlay stays off when it is off.** A disabled overlay used to keep answering quest events and running its update loop behind the hidden frame. It now ignores quest events entirely; and turning it on during combat draws from the cache only — no quest scan, no bar discovery — with the real scan following when combat ends.
- **The window's close button survives a client that refuses its template.** The fallback art was gated on the button lacking a method every button has, so it never fired; it now checks whether the button actually has a normal texture, and sizes the fallback from the theme.
- **Forager: a wrapped zone row no longer overprints the next row.** Zone rows in the answer column now advance by their measured height, the same rule plain lines already followed, and the row's label spans the row so the measurement is real.
- **Forager: "Show on map" tells the truth and shows the map.** The button used to report success on the attempt alone; it now reports success only when the waypoint actually landed, and on success it opens the world map on the pinned zone, the way clicking a zone row does.

### Documentation
- **README drift fixed (B24).** Glyphs are stated as default on; the window is described with its three tabs, Forager included; the slash table gains `/mp texcheck`, `/up context`, `/up talents`, `/up bagmark` and `/touchstone probe reset <spec>`; the retired words name `/mp herbs` and `/mp skinning`; and the Layout inventory lists the files that actually ship (Forager, the XP overlay, the fonts, and the full Touchstone tree).

## [0.3.82b-beta] - 2026-12-07

A re-publish of 0.3.82-beta with one follow-up fix to the loot recorder; everything in the 0.3.82-beta entry below is unchanged.

### Fixed
- **Forager records the item you actually took when a loot slot has no name.** The loot snapshot stored names in the order they were read, skipping any slot whose name could not be read (a coin slot, a failed read) — but the client's taken marks are real slot numbers, so every slot after a skipped one was paired with the wrong name: taking one item could record the next slot's item instead. The snapshot is now keyed by real slot number, gaps and all, so the item recorded is always the item that was looted.

## [0.3.82-beta] - 2026-12-07

The round-2 audit fixes (Jia's second pass, every item checked in code by Hark before the build).

### Fixed
- **Forager no longer records loot you never took.** The recorder snapshotted everything the loot window showed and recorded all of it when the window closed — so closing a corpse untouched still stored a "find", announced it, spent one of the zone's limited spot slots, and could block a real find nearby. It now records only the slots the client reports as looted, and it remembers where you were standing when the loot opened, not where you had walked to when it closed.
- **"Show on map" honours your own finds outside the guide's zones.** The pin choice only ever looked at the guide's listed zones, so your own find somewhere unlisted (Linen Cloth in Elwynn, say) lost to the guide's camp in Loch Modan. Your spots now outrank the guide's camps everywhere, the way the pin rule always stated.
- **Pack Settings no longer claims an inert module is on.** When the standalone Touchstone addon folder is installed, the pack's Touchstone refuses to run — but its settings row stayed ticked, said "on", and showed its Gear-for picker. The row now shows the running state: unticked, worded "inactive, standalone Touchstone installed", with Gear-for hidden until the refusal clears.
- **The theme's stated transparencies now apply.** Several of the pack's own surfaces stated an opacity that the colour resolution silently dropped, so they painted fully opaque: the sidebar's hover tint (stated 55%), the current entry's recess (92%), the window field (97%), the settings card (85%), and the XP overlay's gold segment (90%). They now paint at their stated values — expect the hover, the active entry, and the settings card to look slightly softer than 0.3.78 did. The active entry's gold plate and the XP segment paint the identical values they did before (two private workarounds that re-applied those alphas by hand are gone, because the resolution itself is fixed).
## [0.3.81-beta] - 2026-12-07

### Fixed
- **Long Forager answers no longer lose their tail.** The Lookup answer panel could show 26 lines; a material's answer — zones, your own recorded finds, farming areas — can run longer, and everything past 26 simply never appeared. The answer column now scrolls (mouse wheel, like the material list beside it), the line pool is 56, and an answer longer than even that keeps its first lines and states the rest in the last one: "...and N more". Nothing is dropped silently any more.

## [0.3.80b-beta] - 2026-12-07

A re-publish of 0.3.80-beta with one more audit fix added (round-2 B6); everything in the 0.3.80-beta entry below is unchanged.

### Fixed
- **A failed tab render or settings build no longer fails silently.** The window kept two more error stores that nothing ever read: if a tab's renderer threw, or the Pack Settings build threw, you got a blank tab and no trace anywhere. Both standing states now print in /mp status beside the window error ("render error:" / "settings error:", or "none"), a failed settings build also says so once in chat when it happens, and both stores clear on the next clean run — including one that had been quietly holding the word "nil" as a string after successful builds, which the new surface would otherwise have reported as a permanent error.

## [0.3.80-beta] - 2026-12-07

### Fixed
- **A window that fails to build now says so.** The pack window is built lazily, behind a guard: on a client that refused it, every open quietly did nothing and nothing anywhere recorded why. The failure now prints one chat line when it happens — once, not on every retry — and /mp status carries the standing state: "window error: none", or the recorded reason.

### Internal
- The Forager list's width and the bug/idea popup's sizes now come from the theme's size tokens, and the popup's font fallback goes through the theme's font primitive — the same numbers, stated once (no visual change). Dead lint configuration for the long-gone NodeTrail module is removed, Lua files are pinned to LF line endings, and the README's test list is true again: 146 specs, run under Lua 5.1.

## [0.3.79d-beta] - 2026-12-07

### Fixed
- **The active sidebar entry's gold plate renders again.** The 0.3.79c-beta diagnostic walks found why it did not: on the owner's client the row's backdrop fill is a texture at BACKGROUND, sublevel 0 — the plate's own creation layer and sublevel — so the draw order between the two was undefined and the fill drew over the plate. The plate read perfect on every value a probe can print (shown, visible, the right gold at the right alpha, the right parent, the right size) while never appearing. The plate is now raised to BACKGROUND, sublevel 1 when it is built — on both paint paths, and on the self-heal's rebuilds alike — strictly above the fill, still below the accent bar (ARTWORK) and the word (OVERLAY). Pinned structurally in window_nav_plate_present_spec and window_nav_plate_heal_spec: a built plate must record BACKGROUND at a sublevel above the fill's 0.

### Added
- The diagnostic instrumentation from 0.3.79b-beta and 0.3.79c-beta (the window build counters, the plate colour record, and `/mp platediag` with its region walk) remains in this build, so the fix can be checked live: the walk should now show the plate at BACKGROUND,1, above the fill's BACKGROUND,0.

## [0.3.79c-beta] - 2026-12-07

DIAGNOSTIC — instrumentation only, no behaviour change. A second probe build on the same branch as 0.3.79b-beta: the first probe showed the missing nav plate reading perfect on every value it printed (shown, visible, right colour, right parent, one build), so this build reads the one thing the first probe did not — the draw layers of everything on the row, the plate's neighbours included.

### Added
- **`/mp platediag` region walk.** After the existing lines, the command now prints the current entry's button frame level, then walks every region the button owns and every region of any child frame it owns: object type, draw layer and sublevel, shown state and alpha for each region, and for textures the vertex colour plus the recorded plate colour where one was recorded. The pack builds no backdrop regions itself (the row's backdrop is SetBackdrop on the button), so any backdrop texture in the walk is the client's own region, at whatever layer the client gave it — which is exactly what this build exists to read. Every read stays guarded; a missing or failing API prints `n/a` and the command never errors. Extended in platediag_spec, whose walk checks fail on 0.3.79b-beta.

## [0.3.79b-beta] - 2026-12-07

DIAGNOSTIC — instrumentation only, no behaviour change. This build adds read-only counters and a probe so a live session can report what the nav plate is actually doing; nothing about the plate, the backdrop, the window build or any verdict changes.

### Added
- **Window build counters.** `W._diagBuildEntries` counts every entry into the window's ensure path and `W._diagBuildRuns` counts each completed window build. Neither counter changes when or how the frame is assigned.
- **Plate colour record.** The theme's flat plate path now also records, on the texture itself, the exact colour values it passed to the texture call (`_diagPlateColor`), so a probe can compare the recorded colour against the texture's live vertex colour. No computed value changes.
- **`/mp platediag`.** A new slash subcommand that prints, for the current nav entry only: the tab, its button and plate, the plate's shown/visible state, alpha and effective alpha, vertex colour alongside the recorded flat colour, its parent and whether that parent is the current button, its size and draw layer, and the two build counters above. Every read is guarded — a missing or failing client API prints `n/a` and the command never errors. With no plate on the current entry it prints `no plate` and the counters. Pinned by the new platediag_spec, which fails on 0.3.79-beta.

## [0.3.79-beta] - 2026-12-06

### Fixed
- **The active sidebar word can no longer be left dark on dark.** The selected entry's word is dark by design — it sits on the flat gold plate — but the plate is built once, when the window is first made, and on the owner's client that one build failed silently: the plate stayed missing for the whole session and the dark word sat on the dark recess under it, unreadable (v0.3.78). The paint now rebuilds a missing plate on the spot, through the same path the first build used, so a refused build recovers on the next paint instead of the next session; and if the plate still cannot be built, the word falls back to the normal light colour rather than going dark on dark. When the plate is there — the normal case — nothing changes at all. /mp texcheck's tab-glow line now says when a plate was built lazily, on a repaint.
## [0.3.78] - 2026-12-06

The full release of the taint follow-up and XP-overlay stack: the 0.3.74-0.3.77 branch betas merged to main (PRs #213, #214, #215, #216) after the betas were verified in game - the overlay's gold segment and tooltip were confirmed live on the owner's hunter, and the reporter rewording came from his own captured blocked-action line, which named Healium, not MightiePack. One line per beta:

- **0.3.74-beta -** The blocked-action warning names the blocked addon first ("Healium was blocked by the client - MightiePack is only reporting this"), and owns it plainly when the blocked addon is MightiePack itself.
- **0.3.75-beta -** Bag-opening clicks stand down in combat: under combat lockdown neither the upgrade toast's click nor the Upgrades row click calls a bag opener; bags already open still flash the cell, bags closed get one quiet line.
- **0.3.76-beta -** Turn-in XP overlay: the reward XP of every completed quest in the log drawn as a warm gold segment on the XP bar, with the total, the quest count, and any level-up remainder on hover; toggle in Pack Settings, on by default.
- **0.3.77-beta -** The overlay finds this client's XP bar by structure inside the status-tracking containers (visible bars only, the XP bar's own fill preferred) instead of by frame name; /mp status reports the bar's structural identity.

## [0.3.77-beta] - 2026-12-06

### Fixed
- **The turn-in XP overlay finds the XP bar on this client.** The 0.3.76 overlay looked for the bar under frame names this fork does not carry, so on the owner's client it quietly found nothing — "/mp status" reported "xp bar: none" while his log held twelve finished quests. The bar here lives inside the client's status-tracking containers as an unnamed pooled frame, so the overlay now finds it by structure instead: it walks the containers, considers only bars that are actually visible, and prefers the one wearing the XP bar's own fill. If several bars are visible and none can be identified as the XP bar, it still fails quietly rather than guess. /mp status now reports the bar's structural identity (for example "MainStatusTrackingBarContainer > StatusBar (texture 8143695)").

## [0.3.76-beta] - 2026-12-06

### Added
- **Turn-in XP overlay: what your finished quests are worth, on the XP bar.** The pack now adds up the reward XP of every quest in your log that is complete and ready to hand in, and draws it as a warm gold segment on the XP bar starting at your current XP — so a turn-in run's value is visible before you travel. The gold is deliberate: rested XP shades the bar pale blue, and the two should never be confused. Hovering the segment reads the total and the quest count ("2,000 XP from 2 completed quests"); when the turn-ins would carry you past the level, the segment caps at the bar's end with a bright mark, and the hover adds the level you would reach and the XP to spare. It hides at max level and when nothing is complete, refreshes as your log and XP change (never scanning the quest log in combat), and fails quietly — no overlay, no error — when another UI has hidden or replaced the Blizzard bar. There is a toggle in Pack Settings ("Turn-in XP overlay"), on by default, and /mp status reports which XP bar frame it found on your client.

## [0.3.75-beta] - 2026-12-06

### Fixed
- **Bag-opening clicks now stand down in combat.** The Dec 6 taint audit cleared every path in the pack it could read except one: two of the pack's own click handlers — the upgrade toast's left click and the Upgrades tab's row click — call the client's bag openers directly, and a wrapped call does not wash an addon-called opener clean on this client. No incident convicts either site (the one captured blocked action named Healium, another addon), so this is insurance, not a fix for a proven block: while combat lockdown holds, neither click calls a bag opener. If your bags are already open the toast still flashes the upgrade's cell; if they are closed you get one quiet line — "Open your bags after combat to see this upgrade." Out of combat both clicks behave exactly as before.

## [0.3.74-beta] - 2026-12-06

### Fixed
- **The blocked-action warning names the blocked addon first.** When the client refuses a protected call, the pack's reporter printed the event name first and the blamed addon last — "ADDON_ACTION_BLOCKED: the client refused a protected call — addon=Healium function=UNKNOWN()" — under the pack's own chat prefix, so a line reporting *Healium's* block read at a skim as MightiePack being blocked, and players blamed the pack for it (2026-12-06). The line now leads with the blamed addon: "Healium was blocked by the client — a protected call was refused (function UNKNOWN()). MightiePack is only reporting this; the blocked addon is Healium." And when the blocked addon is MightiePack itself, the line owns it instead: "That block is ours." Both the BLOCKED and FORBIDDEN events get the new wording; nothing else changes.
## [0.3.72-beta] - 2026-12-06

### Changed
- **Protection Paladin pricing follows this client.** The weight table Touchstone inherited for paladin tanks priced a Classic-era survival shape — Defense on top at 1.3, spell power at 0 — but on Forever a prot paladin's damage and threat are almost all Holy and scale off spell power (Consecration, Judgement, Holy Strike, Holy Shield, Seal of Fury, Retribution Aura), and Blizzard's own Soulforge hotfix leans into paladin tanks favoring spell power. The table now prices Stamina first (1.0), spell power level with Holy power (0.8), then Strength and Block (0.5), with Defense demoted to 0.4 — priced, not zeroed, because the same table serves endgame's climb to the 440 Defense cap. Agility and Intellect gain small prices (0.2), weapon damage is priced at half of Retribution's rate, and Spirit stays 0. Holy, Retribution and every other class's tables are untouched. Where the numbers decide — the tank weapon path's stat vocabulary and the weighted resolution — +spell-power gear now scores as the gain it is; verdicts led by the tier lists read exactly as before.
## [0.3.70] - 2026-12-06

The full release of the Defense-line fix: the 0.3.70 beta merged to main (PR #209) after it was verified in game in both specs. One line for the beta:

- **0.3.70-beta -** Defense equip lines ("Increased Defense +N", "Increases defense by N") now classify as Defense, so helms like the Gothic Plate Helmet judge instead of refusing with "cannot classify". Defense was already priced for Protection and unpriced for Holy/Retribution - no pricing changed.

## [0.3.70-beta] - 2026-12-06

### Fixed
- **"Increased Defense" items judge again.** Touchstone's line reader knew Defense from "+N Defense" and from the "defense rating" sentence, but not from the older sentence spellings the client also prints — "Equip: Increased Defense +5." and "Increases defense by N" — so an item carrying one (a Gothic Plate Helmet of the Defender, on the owner's Holy Paladin) read "Can't judge — cannot classify" on every spec. Both spellings now read as Defense at the stated count. Nothing else moves: Defense was already priced on the protection lists and already unpriced for Holy and Retribution, so the helmet now reads the Downgrade its 13 lost Intellect says it is.

## [0.3.69] - 2026-12-06

The full release of the UI-audit stack: everything the 0.3.66-0.3.69 branch betas carried, each one verified in game before this merge. One line per beta:

- **0.3.66-beta -** Forager prints one line when it records new spots for a material in a zone - once per material+zone per session, and silently after that.
- **0.3.67-beta -** Batch 1 tokenisation: the bug-report popup's palette and title run through the theme tokens, the Forager page's metrics and the window's hairlines are named theme values, and the dead check texture is removed - plus the Forager material rows gain the card hover.
- **0.3.68-beta -** The active nav plate is now a real craft-gold plate at 0.88, so the dark word on it reads clearly; the sidebar's version label no longer touches the right edge.
- **0.3.69-beta -** The Forager zones list hovers with the same background highlight as the material list - one hover language for both lists.

## [0.3.69-beta] - 2026-12-06

### Changed
- **One hover language for both Forager lists.** The material list learned the card hover in 0.3.67 — a soft fill and a warm edge under the mouse — but the answer panel's zone rows still answered by turning their word gold, so the two lists felt different under the same mouse. The zone rows now take the same fill and edge, and the gold-word tint is gone. Selection is untouched: the chosen material still wears its gold word, because that is a selected state, not a hover.

## [0.3.68-beta] - 2026-12-06

### Fixed
- **The current sidebar entry is readable again.** Its word is dark by design and sits on the flat gold plate, but the plate's stated alpha never reached the painting — the theme resolves a craft token's colour, not its alpha — so in game the entry read dark on muddy brown. The plate is now a real gold plate at the alpha its token states (0.88), applied where the plate is painted and nowhere else: hover and inactive entries paint exactly as before. The sidebar's version label also gains a right pad, so a long beta string no longer touches the sidebar's right edge.

## [0.3.67-beta] - 2026-12-06

### Changed
- **Batch 1 of the pack tokenisation (from the UI audit).** The bug-report popup's colours and textures now come from the same theme tokens as the rest of the window, its title takes the pack's heading serif like the other headings, the Forager page's metrics (band height, row height, panel position) are named theme sizes, and the window's inner-ring hairline values are tokens too. One deliberate visual change: **the Forager material list now warms under the mouse** — a hovered row takes the same soft fill and warm edge as the upgrade cards, and goes back when the mouse leaves. Everything else is the same picture drawn from named values instead of restated ones.

## [0.3.66-beta] - 2026-12-06

### Added
- **Forager tells you when it learns a new gathering spot.** The first time a looted material gains a spot in a zone in a session, chat gets one line — "Forager: recorded 1 new spot for Peacebloom in Westfall." Later finds of the same material in the same zone record silently, as do finds that dedupe against a known spot or hit the per-zone spot cap. The note is session memory only: nothing new is saved, and the gathering memory itself is unchanged — presence only, as always.

## [0.3.65] - 2026-12-06

The first full release of the pool-floor stack: everything the 0.3.52-0.3.65 branch betas carried, each one verified in game before this merge. One line per beta:

- **0.3.52-beta -** Dungeon healer mirror tier: for healer profiles the mirror/upgrade tier bar in Dungeon drops from 3:1 to 1:1 (Raid unchanged), and verdict tooltips gain a net stat-delta line.
- **0.3.53-beta -** Reverse tier: a top-stat gain's pool share must beat the largest single priced loss's share, one-to-one in every context, or the pair reads Trade-off.
- **0.3.54-beta -** Narrow fence fix: the mirror fence no longer requires the gain's share to beat the loss's - a small deciding loss beside any priced gain reads Trade-off.
- **0.3.55-beta -** Pool floor: every pool share is measured against the largest pool you've been seen carrying for that stat (per character, spec and level), learned only from unbuffed snapshots.
- **0.3.56-beta -** Floor key fix: remembered pools are filed under the same profile key your verdicts are priced by, so the memory actually learns.
- **0.3.57-beta -** Camp-buff attribution: the learner subtracts the camp benefits it knows by name (Enchanted Lute, Faction Banner) and learns each stat from the residue.
- **0.3.58-beta -** Weapon relief (rule B): when weapon DPS decides a pair, priced losses below it are forgiven within a tenth of their pool - and past the fence when the DPS gain is 25% or more; on tank specs, Stamina, Armor and Defense losses are never forgiven.
- **0.3.59-beta -** The learner adds up your gear from the items' own tooltips - the same worn read your verdicts use - so suffixes and enchants reach its sums.
- **0.3.60-beta -** One-time purge: pools remembered under the old broken gear sums are cleared once, on login, and `/sf probe` reports the clear.
- **0.3.61-beta -** The Can't-judge gate, scoped: it refuses only when an unverified stat is one your list actually prices, and names anything else it ignored on the verdict line; Retribution verdicts decided by Intellect now say "(ranked for Champion of the Light)".
- **0.3.62-beta -** Fence extension: a Downgrade whose every priced loss sits within a tenth of its pool, beside a priced gain, reads Trade-off.
- **0.3.63-beta -** The bonus-armor client key is unverified again: the mapping is pulled, so the key refuses only on the lists that price Armor and is named as ignored everywhere else.
- **0.3.64-beta -** A "Use:" line carrying no stat no longer blocks the pool memory from learning; a line carrying a stat keeps the full clean-snapshot proof.
- **0.3.65-beta -** The tooltip headline carries the Champion of the Light note too: "decided by Intellect (ranked for Champion of the Light)".

## [0.3.65-beta] - 2026-12-05

### Changed
- **The tooltip headline now says why Intellect outranks Attack Power on the Retribution lists.** When a pair is decided by Intellect, the headline reads "decided by Intellect (ranked for Champion of the Light)" — the same note the verdict's reason line (and the window's Log) has carried since 0.3.61, now on the line your eye lands on first. It is a label only: no verdict changes, the Upgrades list and the two-item comparison line keep the plain stat name, and every other spec's headlines are untouched.

## [0.3.64-beta] - 2026-12-05

### Fixed
- **A trinket whose "Use:" effect is pure flavour no longer blocks the pool memory from learning.** Before the learner trusts a snapshot of your gear, it checks that every line on every worn item can be accounted for — and one trinket's activated effect ("Use: Raise the severed head of Roogug…") carries no stats at all, only flavour text with numbers in it: 15 yards, 5 seconds, a 5-minute cooldown. The checker read those numbers as a stat it couldn't place and refused the whole snapshot, twice, so the memory stayed empty. A "Use:" line that names no stat the advisor knows now counts as accounted for: it contributes nothing, and it is still listed among the lines set aside, so nothing is silently dropped. A "Use:" line that does state a stat still refuses the snapshot when it can't be placed, exactly as before — the check is not loosened for anything carrying a real stat. Nothing about how verdicts are priced changes.

## [0.3.63-beta] - 2026-12-05

### Fixed
- **The bonus-armor client key is unverified again.** The previous beta mapped it to Bonus Armor on inference, marked probe-pending — and the live probe settled it the other way: on a worn item carrying two armor numbers, the client's stat read returned no such key at all (the read carries base template stats only; an enchant's armor never appears in it). A mapping nobody has ever seen fire is a guess, so it is pulled. On the tank lists that price Armor, an item carrying that key now reads "Can't judge" rather than being judged on an unverified number; on every other list the pair is judged as before, with the key named on the verdict line as not verified. Nothing else changes in this cut.

## [0.3.62-beta] - 2026-12-05

### Changed
- **A swap that costs you a sliver of one stat for a real gain somewhere else no longer reads "Downgrade" just because the stat it costs isn't your spec's headline stat.** The advisor's pool-share forgiveness used to arm only when the item you were giving up carried your top stat — so a belt that traded 9 Intellect (7% of what you have) for 12 Attack Power read as a flat Downgrade, because a belt swap never touches weapon DPS or crit. The same weighing now applies to any verdict: if the loss that decides the pair is no more than a tenth of what you have of that stat, every other priced loss on the item is also within a tenth of its own pool, and the item gains you something your list prices, the pair reads **Trade-off** instead of Downgrade. The line shows its work — the deciding loss and its share, and when there's more than one priced loss, every one of them with its share — so you can see nothing bigger is hiding behind the small one. A loss the advisor can't measure against a pool still blocks the forgiveness outright: unmeasured is never forgiven. Nothing that read Upgrade changes, and pairs the older forgiveness already caught keep their existing lines.

## [0.3.61-beta] - 2026-12-05

### Fixed
- **Items carrying a stat the advisor hasn't verified no longer silence it — and tank gear with bonus armor judges again.** A check that was meant to refuse a verdict when an item carried a client stat the advisor couldn't verify was wired to the wrong half of the client's read, so it never fired at all — and simply fixing the wiring would have made it refuse most of your bags. It now refuses only when the unverifiable stat is one your spec's list actually prices. Anything else is ignored and said out loud on the verdict line — "ignored: Fire Resistance, not verified" — so you can see exactly what wasn't counted. The same repair covers weapons, whose verdicts never ran the check at all. And the client's bonus-armor stat is verified now — it is the armor above an item's base, not the base itself — so the tank pieces it used to sit on judge normally instead of reading "can't judge."

### Changed
- **A Retribution verdict decided by Intellect now says why Intellect ranks where it does.** Both Retribution lists rank Intellect because Champion of the Light turns 60% of it into spell damage — the guides the lists come from say so themselves — so the line now reads "decided by Intellect (ranked for Champion of the Light)". No verdict changes; the line just stops looking arbitrary.

## [0.3.60-beta] - 2026-12-05

### Fixed
- **Pools remembered under the broken gear sums are cleared — once.** The 0.3.59-beta fix taught the advisor to add up your gear from the items' own tooltips, but pools it had already remembered under the old, half-blind sums stayed on file, and a remembered pool filed at a value you never carried quietly skews every share measured against it. The first time you log in on this build, the advisor forgets every remembered pool and starts the memory over: anything sound is re-learned from your next clean snapshots, under the fixed sums. The clear happens exactly once, and `/sf probe`'s pool section says so — how much was removed, and when — so the empty memory never looks like the silent failures that came before it. Nothing about how verdicts are priced changes.

## [0.3.59-beta] - 2026-12-05

### Fixed
- **The pool memory finally learns from the gear you're actually wearing.** The learner added up your gear using a client read that answers for an item's base template — the plain version before any "of the Owl"-style suffix — so half or more of your worn stats never reached its sums, every snapshot looked "modified", and the memory stayed empty session after session (the probe's last-attempt line showed the same unexplained residues, like "Stamina residue +77", on completely clean reads). The learner now adds up your gear the same way the advisor prices it: from the items' own tooltips, suffixes and enchants included, so the sums it checks against are the sums your verdicts already trust. And when a worn item genuinely can't be accounted for — a tooltip that won't read, a stat line the advisor can't place — the attempt line now says "attribution incomplete" and names the item's slot and the cause, instead of blaming buffs that aren't there. Nothing about how verdicts are priced changes.

## [0.3.58-beta] - 2026-12-05

### Changed
- **A clearly better weapon no longer reads "Trade-off" over a minor stat it costs you.** When a weapon won on weapon DPS, the advisor used to hold the swap for any priced loss below it on your spec's list, however small — in the dungeon and raid lists that was absolute: a −5 Intellect loss could stop a weapon with twice the DPS. The loss is now weighed the way the rest of the advisor weighs losses: one that sits below weapon DPS on your list is forgiven when it is no more than a tenth of what you have (or isn't measured at all), and when the weapon's DPS gain is 25% or more, a bigger loss below it is forgiven too. The tooltip says what was forgiven, in so many words: "Upgrade: weapon +64% outweighs −30 Spell Power, −11 Intellect (8% of pool)." One exception, and it is absolute: on a tank spec, Stamina, Armor and Defense losses are never forgiven this way — inside that tenth or past it — so they keep the swap a Trade-off, and the line names the loss that held it.

## [0.3.57-beta] - 2026-12-05

### Fixed
- **The pool memory now learns in town, camp buffs and all.** The learner from 0.3.55-beta only trusted snapshots with nothing in the buff columns — but on this client those columns carry your gear's own sums, and Camp Benefits can't be cancelled and refreshes in every town, so the memory could go whole sessions without learning a thing. The advisor now does the arithmetic instead: it adds up what your worn gear contributes, subtracts the camp benefits it knows by name (the Enchanted Lute's +9 to every stat and the Faction Banner's +19 Spirit), and learns each stat from what's left — a word is held back only when something it can't account for is still standing in its number, and `/sf probe`'s last-attempt line says which words were held and the exact residue ("Intellect residue +12 after gear and known auras"), or names the camp benefits it attributed when it learns through them. Healing, which no attribute buff touches, learns even while other stats are held. An aura the advisor doesn't know still holds its stats back — that caution is deliberate. Nothing about how verdicts are priced changes.

## [0.3.56-beta] - 2026-12-05

### Fixed
- **The pool memory from 0.3.55-beta now actually learns.** On characters whose spec the advisor settles without a named profile — no Gear-for pick, and a talent read that doesn't resolve — verdicts still priced correctly, but the remembered pools were filed under a key that never existed, so nothing was ever learned and `/sf probe` reported an empty memory no matter how long you played. The memory is now filed under the same profile key your verdicts are priced by, for every character. And the probe's pool table now ends with the last learn attempt — when it happened, and either what it learned or the specific reason it was skipped ("stats modified (Intellect buff column +12)") — so a memory that isn't learning says why, in the open. Nothing about how verdicts are priced changes.

## [0.3.55-beta] - 2026-12-05

### Changed
- **Your pools are now measured against the best you've carried, not the gear you happen to be wearing.** Every share the advisor computes — the tenth-of-a-pool fences, the one-to-one tests — divides by a stat pool read from your current gear, so one swap could move the yardstick itself: changing weapons dropped one player's healing pool from 62 to 32, and the same pair of bracers flipped verdicts because the same −2 Healing suddenly counted double. The advisor now remembers the largest pool it has seen you carry for each stat, per spec and per level, learned only from snapshots taken while you were unbuffed, and measures against that. A new level starts from the previous level's best until your own reads there replace it, stat by stat — a weaker read never lowers the mark. When that remembered pool is what decided a verdict, the item's detail line says so: "Healing pool: 62 (your best at 39), live 32." `/sf probe` prints the remembered pools, and `/sf probe reset <spec>` forgets one spec's.

## [0.3.54-beta] - 2026-12-05

### Fixed
- **A swap that gains something real no longer reads "Not an upgrade" just because the gain's share is the smaller one.** When a piece cost a little of your top stat — a tenth of its pool or less — and gained on a stat below it, the advisor only called it a trade-off if the gain's share of its pool beat the loss's share of its own. So the answer leaned on the size of your pools: one pair of bracers read **Not an upgrade** with one weapon worn and an upgrade with another, over the same −2 Healing, because the weapon changed the healing pool the loss was measured against. A small top-stat loss beside any priced gain is a **Trade-off** on its face now; the share comparison still decides whether the pair goes further, to an upgrade, exactly as before. The same fix reaches swaps whose gain sits in a stat your pools don't measure at all — spell power on a Protection list, for one — which the old comparison couldn't even attempt.

## [0.3.53-beta] - 2026-12-05

### Changed
- **A big loss no longer hides behind a top-stat gain.** Until now, a swap that gained on your spec's top stat was called an upgrade on that alone, whatever else it cost — the existing fences only asked whether a single loss was huge, or whether a small gain's losses added up too far. Now the gain itself has to earn the word: measured against your own pools, the top-stat gain's share must beat the largest single loss's share, one-to-one, or the pair reads Trade-off — with the loss that beat it named on its line ("Trade-off: +4 Healing Power doesn't outweigh −8 Spirit."). The test runs in every setting and for every spec, and only on pairs the top-stat rule itself decided: close calls settled by the mirror test keep their own bars. A gain nobody can measure, and a swap that costs nothing your spec prices, still stand as upgrades.

## [0.3.52-beta] - 2026-12-05

### Changed
- **Close-call upgrades are easier to earn for healers in dungeons, too.** The leveling rule from 0.3.49-beta — when a piece trades a small loss on your top stat for a gain on a lower one, the gain's share of its pool only has to beat the loss's share one-to-one, not three-to-one — now applies in dungeons when your spec is a healer (Holy, Discipline, Restoration). Intellect is worth more to a healer in a dungeon than on the road: mana for long pulls, and no drinking between packs. Raids keep the three-to-one bar for everyone, healers included, and dungeon judgements for damage and tank specs are unchanged. The gain still has to outweigh everything else the swap costs, combined.
- **The tooltip's stat line quotes net numbers too.** The grey arithmetic line under a verdict used to show the raw swap — "+34 Healing, +11 Spell Damage, −30 Spell Power" — even where the verdict itself had already netted the worn piece's spell power into healing. On a spec that reads spell power as healing, the line now nets the same way the verdict does: the worn piece's spell power folded into healing, and damage counted per side, so that swap reads "+4 Healing, −19 Spell Damage" — the same numbers the game's own "if you replace this item" box shows. Specs that price spell power themselves keep the separate figures, as before. Verdicts are unchanged; only the quoted sizes were wrong.

## [0.3.51-beta] - 2026-12-05

### Changed
- **The pack window is finished in the game's own art.** The window frame, the sidebar and the card borders are now drawn from Blizzard's own interface textures — referenced from the client, never bundled — and the active sidebar entry sits on a flat gold plate with a dark word you can actually read. The four summary tiles keep their flat faces and verdict-coloured edges, and Log cards wear the same frame as Upgrades cards, corners joined.
- **A ring, trinket or one-hander is now judged against both pieces you are wearing.** Until now a candidate faced only one of your two rings: the one a head-to-head between them picked as weaker — and when that head-to-head was itself a trade-off, as any two differently-shaped rings tend to be, it silently defaulted to your first finger. Now both worn pieces judge the candidate and the better verdict stands; a tie goes to the swap that costs less of the stat the verdict turns on, then less overall. The verdict line names the piece it would replace, and the Full tooltip shows both judgements, one line each. Quest rewards are judged the same way, and a dual-wielder's one-hander also faces the off-hand weapon it could actually replace.
- **Upgrades rows lead with the reason that decided them.** The first line is now a single sentence naming the deciding factor — "Not worth it: gives up 47% of your weapon DPS (15.2 now) for +33 Healing Power." — with the stat trade and any notes beneath it in smaller type. A row shows at most three lines; the item tooltip keeps the full text, as before.
- **The filter button says what the list is showing.** It used to read "Upgrades only" while showing everything. It now reads "Showing: All", "Showing: Upgrades" and so on, following the filter — including when you click a summary tile to filter by that tile's verdict.
- **Verdict pills each have their own colour.** Blocked is grey, Not an upgrade a muted red-brown, and Can't judge keeps its tan, so the three read apart at a glance.

### Fixed
- **"Can't use that yet" no longer reads "Can't judge".** A piece blocked by something known — an off-hand item while your two-handed weapon uses both hands, or a piece whose level requirement you have not reached — now reads **Blocked**, with the reason on its line ("Blocked: requires level 20."). Blocked pieces count as judged, and Can't judge is kept for the verdicts the advisor genuinely lacks the data for. When a one-handed weapon in the same list is an upgrade, a blocked off-hand names it: "Usable with Trogg Scepter."
- **Forager no longer offers to skin your party members.** A shapeshifted druid reads as a beast to the client, so the skinning line ("Skins: Medium Leather…") could appear on a player. It never appears on players now, in any form; beasts are unchanged.

## [0.3.50-beta] - 2026-12-05

### Changed
- **One window, one sidebar.** Touchstone's body no longer carries its own inner rail: the pack's sidebar now holds the body's pages (Upgrades / Log / Settings) and Forager's Lookup in labelled groups, with Pack Settings at the foot, and the freed width goes to the gear list. The two summaries the window used to print — the sidebar status line and the strip across the top — are replaced by four tiles at the head of the Touchstone body: Upgrades, Trade-offs, Refused and Can't judge, each "N of M" with an edge in its verdict's colour, counted from the same verdict list the rows below show. The character header is reshaped to match: your portrait in a framed well, your name in your class colour, and your spec and setting beneath it.
- **Trade-off lines quote net numbers.** Where the piece you are wearing already turns its spell power into healing, the trade-off segment at the head of a verdict line used to quote the candidate's gross figure anyway — "+34 Healing Power" for a swap whose own line then explained the gain was 4. The segment now nets the worn piece's contribution, like the rest of the line: "+4 Healing Power". Verdicts are unchanged; only the quoted size was wrong.
- **The unmeasured-spirit note prints once.** On a healer whose Spirit regen has not been measured, the sentence "(output not judged: no spirit reading for this character)" used to ride at the end of nearly every row. It now prints once, as a single line above the Upgrades list, and the rows show the bare reason. The item tooltip keeps the full sentence, as before.

## [0.3.49-beta] - 2026-12-04

### Changed
- **Close-call upgrades are easier to earn while leveling.** When a piece trades a small loss on your top stat for a gain on a lower one, Touchstone used to demand that the gain's share of its pool be three times the loss's share before calling the pair an upgrade — an endgame bar. While leveling (below level 60) the gain now only has to beat the loss's share, one-to-one. Dungeon and Raid judgements are unchanged, and the gain still has to outweigh everything else the swap costs, combined.
- **The leveling damage guard now watches those upgrades too.** For specs that don't price damage, a swap that would cost more than a tenth of your spell damage or weapon DPS reads Trade-off, with the loss named on its line. The guard now applies to upgrades earned on the close-call test above — and it also catches some pairs earlier builds already called upgrades under the old three-times test, which now read Trade-off with the damage loss named.
- **Reason lines tell the truth about the bar.** A leveling upgrade decided at the one-to-one test no longer claims the gain was "three times the share" of the loss; it says the gain is a bigger share than the top stat loses.

## [0.3.48-beta] - 2026-12-04

### Fixed
- **Touchstone's verdict reasons wrap inside the card now.** A row kept the width from the moment it was first drawn, so when the window was narrower than that first draw, a long reason line went on wrapping at the old width — its lines ran past the card's right edge and were cut off mid-sentence. Rows on the Upgrades and Log tabs now take the list's current width every time the layout refreshes, so the reason wraps inside the card at any window width and the row grows taller to fit it. This is Phase 0 of the visual pass; display only, no verdict or engine changes.

## [0.3.47-beta] - 2026-12-04

### Changed
- **Touchstone's verdict lines name the veto in two more places.** When the pool rule blocks a big loss and the swap then loses on its own merits, the Not-an-upgrade line used to drop the block's name — it now names the blocked loss and its share anyway ("the 20 Spell Damage you'd give up is 67% of the 30 Spell Damage you have, more than a tenth"), the same wording the Trade-off line uses. And when the mirror rule's upgrade step fails only because everything else the swap costs adds up to more than the gain, the Trade-off line now says so — "but you'd give up 67% of your Spell Damage, so it stays a Trade-off". Wording only; no verdict changes.

## [0.3.46-beta] - 2026-12-04

### Changed
- **Touchstone can see your spell damage now — and weighs it like everything else.** The advisor learned to read your total spell damage (the lowest of your school bonuses, so the number is the damage every spell you cast is guaranteed). Until now that pool was invisible to it, so a spell-damage loss was set aside at any size: a caster could give up two-thirds of all their spell damage for a sliver of a higher-ranked stat and still read a clean Upgrade. Now spell damage is measured against what you have of it, exactly like Strength, Spirit or Intellect always were — a loss of more than a tenth of it is no longer forgiven, in any setting, and the mirror and gain rules can measure spell-damage gains and losses the same way. The verdict line names the share, as with the other fences. Specs whose lists don't price damage are unchanged: their leveling rule from 0.3.45-beta simply gains its spell-damage arm in full.

## [0.3.45-beta] - 2026-12-03

### Changed
- **Touchstone no longer lets a big leveling gain bury a big damage loss.** The gain rule from 0.3.42-beta adds up what a *small* top-stat gain forgives — but a large gain forgave everything underneath it, however much spell damage or weapon DPS the swap cost. Now, while leveling, a swap that wins on your top stat but gives up more than a tenth of all the spell damage or weapon DPS you have reads Trade-off instead of Upgrade, when your spec's list doesn't price damage itself. The verdict line names the loss and its share — "the Spell Damage you'd give up is 63% of the 30 Spell Damage you have, more than a tenth" — so the call can be audited at a glance. Dungeons and raids keep the pure role pricing, and the rule lets go at 60.

## [0.3.44-beta] - 2026-12-03

### Changed
- **Touchstone can call the mirror swap an Upgrade, not just a Trade-off.** The mirror rule below stops at Trade-off whenever a small top-stat loss is outweighed below — but some of those swaps are not close calls. Now, when the lower-ranked gain that outweighs the loss is at least three times the loss, measured against what you have of each, and also outweighs everything else the swap costs added together, the pair reads Upgrade outright. The 3-to-1 is held only against the top stat; the other losses just have to be beaten together. The verdict line names all three numbers — the loss's share, the gain's share, and what the rest of the swap costs — so the call can still be audited at a glance.

## [0.3.43-beta] - 2026-12-03

### Changed
- **Touchstone weighs the size of the top-stat loss, too.** The mirror of the gain rule below: until now any loss on your top stat, however small, settled a swap as a Downgrade — giving up 2 Healing Power read Downgrade against +9 Intellect, because the top stat had no sense of proportion in that direction either. Now, when the top-stat loss is a tenth or less of everything you have of that stat and a lower-ranked stat gains more, in proportion to what you have of it, than the top stat lost, the pair reads Trade-off instead. The verdict line names the trade with its percentages, so you can see the small loss and the bigger gain it was weighed against.
- **Touchstone's fence lines name the veto.** When the gain rule turns an Upgrade into a Trade-off, the verdict line now names the biggest single loss underneath, with its share of what you have — "the biggest loss is the Weapon DPS, 34% of what you have" — so the call can be audited at a glance instead of trusting the sum. The older pool fence's line names its blocked loss with its share the same way. Wording only; no verdict changes.

## [0.3.42-beta] - 2026-12-03

### Changed
- **Touchstone weighs the size of the gain, not just the losses.** Until now a swap could read Upgrade on a sliver of your top stat — +4 Healing Power, say — while quietly giving up Intellect, Spirit and weapon damage underneath, as long as no single loss was large on its own. Now, when the gain that wins the verdict is a tenth or less of everything you have of that stat, the losses it forgives are added up, each against what you have of it; if they come to more than a tenth in total, the pair reads Trade-off instead. While leveling, the spell damage and weapon DPS you give up count in that sum too — in dungeons and raids the pure role pricing is unchanged.

## [0.3.41-beta] - 2026-12-03

### Fixed
- **Forager's profession-window buttons exist again.** They were written against the old Classic trade-skill window, which this client does not have, so they silently never appeared. They are now built on the client's Professions window: a small "?" badge sits at the bottom-right corner of each covered reagent's icon — herbs, cloth, leather and ore your Forager knows about — and clicking it opens the lookup on that material. Reagents the guide does not cover get no badge, and neither does the inspect window.

## [0.3.40-beta] - 2026-12-03

### Changed
- **Touchstone is updated to the current upstream build — the advisor does less work to reach the same verdicts.** Its event listening is limited to your own character now, it compares your stat totals before rescanning so an unchanged character is never re-judged, and skill-up scans are gathered into a single pass about a second after the last one instead of a full scan per point. A profession skill-up still runs the scan, so gear gated behind a required skill — engineering goggles that need Engineering 200, say — flips to usable the moment your rank crosses the requirement instead of waiting for some other event to notice. (PR #168.)

### Fixed
- **Forager's map and answer panel behave.** Dropping a pin from the lookup no longer scans the client's whole map table matching zone names — it uses the same sourced zone-to-map table the clickable zone rows use, so the click is instant and right in any language. Opening the map from a zone row now goes through the client's map API, with the old direct route kept as a fallback. And a long answer line that wraps onto two lines now pushes the lines below it down instead of printing over them.

## [0.3.39-beta] - 2026-12-03

### Fixed
- **Touchstone's saved settings can no longer be wiped at load.** On a client that restores saved data before the addon's files load, the per-character settings table was replaced by the empty first-run default, losing the saved role picks and options. The default now installs only when nothing was restored, so the saved table survives on either load order. (PR #164.)

## [0.3.38-beta] - 2026-12-03

### Changed
- **Touchstone is updated to the current upstream build.** Melee weapon pairs are now judged the way casters already were: if a line on either weapon cannot be read, the pair fails closed and names the line instead of claiming the two are equal on damage alone. Stamina now converts at 15 health per point, matching the game's December 1 hotfix. The healer mana warning now says "1 cast" when it means one. The Diagnostics panel takes its colours from the shared palette, as the rest of the window does. (PR #161.)

## [0.3.37-beta] - 2026-12-02

### Fixed
- **Hovering a unit in the world no longer throws a Lua error.** When the mouse passes over a unit in the world rather than over a unit frame, this client can hand the tooltip a protected unit token, and Forager's beast tooltip fed that token to unit calls that refuse it — an error on the hover (the owner's in-game report). Both tooltip hooks now share one guarded read: a protected token, or any failed read, means the tooltip stays silent instead of erroring. Frame hovers are unchanged. (PR #158.)

## [0.3.36-beta] - 2026-12-02

### Added
- **Cloth and leather zone answers now carry a farming-area pin.** Clicking a cloth or leather zone in Forager's lookup opens the world map at that zone and drops the waypoint on the farming area for that material, so the hunt starts at a named camp instead of somewhere in a whole zone. Every pin is a published farming area whose coordinates its source states outright, cited in the data — 45 of the 54 cloth and leather material-zone pairs the floor names; where no source states coordinates, the zone stays unmarked rather than guessed. A find you recorded yourself still takes precedence over the floor's pin. Herbs and ore are unchanged: their zone answers carry no marks. (PR #155.)

### Changed
- **Forager's panels wear their brass now.** The two lookup panels gain brass corner work, the answer panel's material name sits on an ornamented header plaque, and the list's category headers carry the same small diamond motif — the warm MasterCraft dress, finished on the panels themselves. (PR #154.)
- **The sidebar's version text fits its width.** The pack version beside the MightiePack brand ran tight against the sidebar's edge; it is set smaller now and sits inside the sidebar. (PR #154.)

## [0.3.35-beta] - 2026-12-02

### Added
- **Forager's zone rows are clickable.** Clicking a zone in the lookup opens the world map at that zone — and when you have recorded a find of that material there yourself, the same click drops the map waypoint on your own nearest recorded spot. A zone whose map reference cannot be sourced stays plain text rather than guess. (PR #150.)

### Changed
- **Forager's lookup is two framed panels now.** The material list and the answer beside it each get their own filled, bordered panel, instead of reading as one dark field with text floating in it. (PR #150.)
- **The pack window is reworked around a sidebar, in warm wood, leather and brass.** The title band and the tab strip are gone: a left sidebar carries the MightiePack brand at its head, Touchstone and Forager as its entries, and Pack Settings at its foot, and every surface in the window wears the warm palette. Touchstone's verdict summary — which used to ride above every tab, Forager's included — now heads the Touchstone tab only, and the counts are stated once. (PR #151.)

## [0.3.34-beta] - 2026-12-02

### Fixed
- **Hovering a beast no longer throws a Lua error.** Forager's beast tooltip asked the client for the creature type in a way that let a second, numeric answer slip into the wrong slot, and the lookup crashed on it — an error on every beast hover (the owner's in-game report). The answer is now taken by name only, and the tooltip ignores anything that is not the professions table it expects. (PR #147.)
- **Forager now reads your professions from the client's modern profession data.** The first build read professions through the old skill-list calls, which this client no longer answers — so in game it read no professions at all: every material sorted as "not your professions" and the skinning tooltip stayed silent even for skinners. Professions, with their ranks, now come from the client's current profession calls, with the old scan kept as a fallback, so the lookup sorts by the character's actual professions and a skinner's beast tooltip can speak. (PR #147.)

## [0.3.33-beta] - 2026-12-02

### Added
- **Forager: a second module — "where do I get this?" for gathering and crafting materials.** Pick a material and Forager answers side by side with the zones it comes from, from a sourced floor of 42 materials: herbs, ores, every cloth tier, and the leather bands with the beasts that drop them named. It speaks only to the relevant profession — a skinner hovering a beast sees what it skins into, leather and hide (the skill verdict is held back until the requirement formula is verified in the client) — and a button beside each reagent in the profession window opens the lookup already landed on that material. What you find yourself is remembered account-wide as presence, not counts — this material, in this zone, at this spot — and the map pins come from your own recorded spots; no pin coordinates ship in the addon. (PR #144.)

## [0.3.32-beta] - 2026-12-01

### Changed
- **Contract Y is closed.** On a weapon pair whose damage per second is equal, upstream lets no weight decide the Step 1 verdict (Contract Y); the pack lets the spec's weighted profile decide it and names the tier that decided it. That was already the shipped behaviour and a recorded divergence; it is now a settled one. The pack keeps its answer, and the divergence stands in `docs/touchstone-divergences.md` as deliberate. (Owner decision, 2026-12-01; `t_0bf5c207`.)

### Fixed
- **A two-sided Armor/Block tie now decides instead of reading "no change."** When no ranked stat separated a pair, a tie on Armor or Block was answered "no change" even when one item plainly carried more of it — +20 Block against +10 Block read as no change. The tie now breaks on the ordinal tiebreak, Armor first, then Block, matching upstream. (`t_a4124aed`; PR #139.)
- **An "Enchanted:" line the fold cannot read no longer refuses the pair.** An armor kit — or any enchant whose wording the reader cannot fold, like "Enchanted: Attack Power +4 and Armor +16" on the owner's equipped gloves (an in-game report) — failed the whole comparison as unclassifiable, even though the enchant is never what is being judged and can be re-applied to the new item. The line is now set aside and disclosed as an unpriced enchant naming its side, and the pair is judged on its base stats — the same basis the game's own replace preview uses. Enchants whose wording does fold are unchanged. (PR #140.)

## [0.3.31-beta] - 2026-12-01

### Fixed
- **A two-handed weapon can no longer be called an upgrade over both of a dual-wielder's weapons.** When a two-hander was judged against a main-hand and off-hand pair, a plain one-hand weapon worn in the off hand was not counted in the pair's combined damage, and the missing damage read as zero — so a 1.0-DPS fishing pole could be called an upgrade over an axe and dagger (a user's in-game report). The pair now counts any weapon worn in the off hand, and if a worn weapon's damage cannot be read, the verdict declines to judge instead of reading it as zero.

## [0.3.30-beta] - 2026-12-01

### Fixed
- **A ring or trinket you are wearing can no longer read as an empty slot.** If one worn ring's or trinket's link failed to read during a scan, the whole pair was treated as empty, so a candidate could be judged a free upgrade against "no finger equipped" while you were wearing two rings (the owner's in-game report). The pair pick now probes a slot that won't read by its item ID: if an item answers, the pair is reported as unreadable and the verdict says so, instead of claiming the slot is empty. A slot empty on both probes still reads as empty, as before. Quest-reward compares are fixed the same way.
- **Shift-click links an item even when chat is closed.** On 0.3.28 the link only landed while a chat edit box was already open; with chat closed the click silently did nothing (the owner's in-game report). A shift-click on an Upgrades or Log row now opens the chat with the link in the box when no edit box is open, the way shift-clicking an item in your bags behaves. Plain clicks are unchanged.

## [0.3.29-beta] - 2026-12-01

### Fixed
- **Gear-for picks are remembered per talent spec.** The pick used to be one word per character, so a Holy pick made on your healer spec kept judging your gear after you respecced to Retribution — another spec's answer served as yours until you noticed and re-picked. Each talent spec now keeps its own pick (Auto included): respec and your choice for that spec is the one in force, and a pick made in one spec never travels to another. A pick saved by an older version is kept, under the spec you are in when you first log in on this build.

## [0.3.28-beta] - 2026-11-30

### Added
- **Shift-click a list row to link its item in chat.** The Upgrades and Log lists showed item links everywhere and let you insert one nowhere — showing an item to your party meant finding the physical item in your bags. Shift-clicking a row now puts its link in the chat box, the way every other item list in the game does. A plain click on an Upgrades row still opens your bags; a plain click on a Log row still does nothing.

## [0.3.27-beta] - 2026-11-30

### Fixed
- **The Settings Context column fits.** Its three checkboxes ran in a row from a heading parked near the right edge, so the third context (Raid) sat off the window entirely and the second's label clipped at the edge ("Dungeo", from the owner's v0.3.26 check). The boxes now stack under the Context heading — one box's width, at any window size — and the layout flow pays for the stack's height, so the About block still starts beneath it.

## [0.3.26-beta] - 2026-11-30

### Fixed
- **The character chip's spec pill and medallion, from the owner's v0.3.25 check.** The pill sliced its cap texture in thirds — but pill-cap.tga is a cap, not a strip, so the pill drew as a gold ribbon and its word sat half on the dark: it now uses the card pills' own anatomy (whole cap, flipped cap, plain stretch between). The medallion's portrait rendered black on this client and its painted mask square showed its edges: the medallion now wears the class badge (round art that always answers), cropped by a real alpha mask where the client offers one, and the painted square is gone.

### Changed
- **Diagnostics wears the palette now.** Its window kept three colour literals the redesign never reached — a blue-black fill, the retired teal border, a slate hint line — because the file ships pristine from upstream. A small ninth patch (palette reads only, recorded in the sync tool as a bridge) points those three at the same palette every other surface reads; the matching upstream fold is carded, and the patch retires at the first re-pin that carries it.

## [0.3.25-beta] - 2026-11-30

### Added
- **Concept A, Phase 4 — the character chip.** At the top of the Touchstone body: your portrait in a gold-ringed medallion, your name, level and class, the spec Touchstone is judging for as a gold pill, and how many upgrades are in your bags. On the Log and Settings tabs it collapses to one line (name · spec · context) so it takes no room there. The count refreshes whenever the Upgrades list re-judges.
- **A heading serif.** Headings — the window title, the Touchstone brand name, the character name, the tab titles — are set in EB Garamond SemiBold, shipped with the pack under the SIL Open Font License (the licence ships beside it). Body text stays on the client's fonts; if the font cannot be set on a client, the heading keeps the client font.

### Changed
- **Concept A, Phase 4 — the leftover surfaces join the drawing.** The first-use splash's panel wears a drawn gold ring like the window's; the minimap button's icon is the compass mark and its ring takes the accent; the Bug Report popup's fill and border are drawn from the rounded panel art instead of a square sheet and hairline.
- **The Settings sliders are the palette's gold now.** Their tracks and thumb fallbacks carried gold-brown literals; they read the palette's dim and full gold instead.

## [0.3.24-beta] - 2026-11-30

### Changed
- **Concept A, Phase 3 fix (second) — the header band's corners.** The title band's fill is drawn from rounded-top panel art now, the window fill's own treatment one level up: as a flat square sheet its top corners sat outside the gold ring's arc as little square ears. Its bottom edge stays square, being interior.

## [0.3.23-beta] - 2026-11-30

### Changed
- **Concept A, Phase 3 fix — the panel's corners, and Settings' right edge.** The window's fill is drawn from rounded panel art now, so its silhouette follows the gold ring's curve instead of a square corner poking past it, and the frame wears a second, dimmer ring inside the first — a double rule. In Settings, the widths are measured when the tab is laid out rather than when it is built (the earlier measure happened before the window had its size, so the Context heading and the longest labels ran off the right edge); the Colorblind-safe markers checkbox also gets a row of its own, where its label has room.

## [0.3.22-beta] - 2026-11-30

### Changed
- **Concept A, Phase 3 — the sidebar, and a frame for the window.** The Touchstone body's top tab strip is now a left rail: a brand block (a shipped compass mark, the product's name, "Gear Upgrade Advisor"), then Upgrades / Log / Settings as items with their own glyphs, the selected one on a raised plate with a gold rule down its left edge. The lists beside it lay out to the body's real width — the fixed 780-unit row width is gone, and Settings' Context column hangs off the measured body instead of a tuned offset. The pack window itself wears the drawing too: a rounded, gold-trimmed ring around its edge, drawn from shipped art the way the card borders are. Five new textures ship with the pack (compass, three rail glyphs, the panel edge).

## [0.3.21-beta] - 2026-11-30

### Fixed
- **The card borders draw as borders, and the icons land.** v0.3.20-beta's cards wore a picket fence of gold dashes: the backdrop's edge mechanism tiles its texture in small steps along the border, which shreds a ring-shaped texture. The border is now eight textures sliced by hand from the same shipped ring art (corners plus straight runs), the backdrop is a plain flat fill, and the Upgrades icon tries every read this client might answer — the item id through two APIs, then the item's own bag slot through the container — instead of betting on one.

## [0.3.20-beta] - 2026-11-30

### Fixed
- **The Phase 2 cards paint in the live client now.** v0.3.19-beta's card frames were created without BackdropTemplate, and on this client a plain frame has no backdrop at all — so the pills and shadows drew but the cards themselves (and the item icons, whose id is now also read from the row's own link when the record carries none) never appeared in game. The card frames are templated now, the way every other backdropped surface in the pack already was, and a spec pins both facts.

## [0.3.19-beta] - 2026-11-30

### Changed
- **Concept A Phase 2 — the verdict rows are cards now.** Upgrades and Log rows draw as raised cards with rounded gold-trimmed edges and a soft shadow: the item's real icon in a well on the left (Upgrades), the verdict as a coloured pill above the item name (bright green/amber with dark text for upgrades and trade-offs, dim bronze for the rest), and a hover lift the flat list never had. The old verdict gutter, its marker glyph and the hairline rules are gone; rows still grow to fit their reason, and the "rows N–M" cue still counts the pages. Three small textures ship with the pack (card edge, pill cap, shadow). The pack window's summary band also leaves the old ledger slate for the warm craft panel.

## [0.3.18-beta] - 2026-11-30

### Changed
- **Leveling stat lists, rebuilt from the priorities sheet.** While leveling, Hit,
  Expertise and Defense now cap at the sheet's numbers instead of ranking forever;
  weapons are no longer compared by speed; Feral Bear gets its own survival and
  threat lists; Protection Warrior leveling puts Stamina first. Endgame lists are
  unchanged. (PR #96.)
- **The top-stat rule has a limit now.** Gaining your top stat still forgives losses
  on lower stats — but not an outsized one: giving up more than a tenth of everything
  you currently have of a stat is too much, and the pair reads Trade-off instead of
  Upgrade, with the reason naming the loss. Mightie's call, from a Protection Warrior
  case (+10 Stamina against −20 Strength). (PR #98.)
- **Concept A, Phase 1: the craft palette.** Touchstone's chrome goes warm — brass-gold
  accents, deep brown-black panels, warm paper text — the MasterCraft direction Mightie
  picked from the redesign concepts. The palette moved upstream first (StatForge PR #133,
  pin 3bf42d21) so the standalone and the pack can never drift apart; the pack claims the
  same gold for its own window, and the bug-report popup joins the house flat style at
  last. Verdict colours are untouched: gold is chrome, never a verdict. This is the
  first of four phases; cards and pill badges, the sidebar, and the consistency pass
  follow, each reviewed in game before the next begins.

## [0.3.17-beta] - 2026-11-30

### Added
- **A Bag arrows toggle in Settings.** The "What Touchstone shows" family gains its fourth
  control, beside the toast, the verdict glyphs and the mark style. Until now the bag arrows
  could only be switched with `/up bagmark`; the checkbox and the command now write through
  the same switch, so they can't disagree.
- **An "Open Touchstone" button on the Blizzard addons panel.** The Touchstone page in
  Interface → AddOns was a sentence with nowhere to go. It now has a button that opens the
  window, and a line pointing at the MightiePack panel for turning the module on or off.
- **An "Upgrade toast stays" slider in Settings.** How long the upgrade toast lingers —
  1 to 30 seconds, dragged like the window-scale slider — instead of being fixed at the
  built-in three and a half seconds.

### Changed
- **The window's reasons read like the tooltip's.** The Upgrades and Log tabs used to print
  the stored reason word for word — the long "eligibility unconfirmed (fail-closed)" string
  included — and never showed the sentence that explains a declined judgement. Rows now get
  the tooltip's own treatment: the short "eligibility unconfirmed", and the decline clause
  appended where the model turned a pair away. The disagreement log records the decline's
  cause from now on, so new entries can show their clause; older entries show what they
  recorded, unchanged. The stored reasons themselves are untouched — diagnostics still
  show the raw text.
- **The decline clause shows by default.** The plain "output not judged: …" sentence that
  explains why an item was not judged used to hide behind Shift, and Compact hid it
  outright. It now prints by default in the Full and "Upgrades only" tooltip views.
  Compact stays the minimal view and never carries it, and the engine's own disclosure
  clause still waits behind Shift, as before.
- **Three declines say what actually happened.** A pair that moves a stat the numbers
  don't price, a pair that changes nothing about your healing, and a pair the numbers
  priced at zero used to share one catch-all sentence. Each now has its own.
- **Plainer words.** The pack's own sentences say "output" where they said "throughput",
  and a Sidegrade headline reads "too close to call on output".
- **`/up log` matches the Log tab.** The chat list now prints in the tab's shape — stamp,
  slot, item name, verdict word, reason — with the same displayed reason, decline clause
  included, instead of the old developer-style fields.
- **The first words a new user reads.** The one-time ready line names the window
  ("ready — hover your bags, or type /ts for the window"), and the first-open guide
  invites you to hover any piece of gear — the advisor judges every slot, not only
  chest, weapon and armour pieces.
- **One spelling for the role command.** The decline clause and the stored "no role"
  reasons teach `/up role`, like the help text and every other surface. `/upgrade`
  still works as an alias.

### Fixed
- **Loot and mailbox bursts no longer stack bag scans.** Opening a mailbox or looting
  several items at once fired a full walk of your bags for every single event, each one
  re-reading every item's tooltip. Those scans now settle into one walk per burst. The
  disagreement record an equip makes is still written the moment it happens, before
  the scan — only the scan waits.

## [0.3.16-beta] - 2026-11-30

### Changed
- **Fresh stat priorities from Wowhead** (checked Nov 29). Thirteen lists changed since Nov 11.
  The big one is Retribution: Wowhead rewrote it, so Hit, Expertise, Crit and Haste now come
  first and Strength sits in the middle. Hunters drop to an 8% hit cap and add Haste, Protection
  Warriors pick up Block Value, Feral Bear (Offensive) puts Crit above Haste, and Enhancement and
  Elemental Shamans get reordered lists. The rest are small renames or new page dates.
- **Arms leveling has a new stat order.** It now follows the Arms line of a WoW: Forever level 60
  stat priority list compiled Nov 29 from several Forever guides: Weapon DPS, Hit, Expertise,
  Crit, Strength, Haste, Agility, Attack Power, Stamina. The Icy Veins leveling page stays the
  source of the list; its numbered sections name the stats to look for but don't rank them.
  Compared with the page's order, Strength and Crit now beat Agility, Hit beats Expertise,
  Strength beats Attack Power, and Haste and Stamina count. A small Stamina loss can read Upgrade,
  but a small Strength, Attack Power or Agility loss no longer does. Hit and Expertise caps aren't
  used while leveling. Other specs' lists are unchanged.
- **Leveling has its own lists now.** When Context is set to Leveling and you're under 60,
  Touchstone uses the leveling stat priority for your spec from Icy Veins (Mobalytics for
  Warlocks). Dungeon, Raid and level 60 still use the Wowhead lists. Feral Bear has no leveling
  list, so it keeps its usual one.
- **Your top stat decides, for every class and spec.** If an item gains the highest-ranked
  stat on your list and loses only on stats ranked below it, it reads Upgrade — however much
  it loses below. Losing your top stat can't be made up for by gains below it, either. The
  rule reads your list as it stands, caps included: a stat already at its cap can't be the
  decider, so the next uncapped stat down becomes the top stat. Until now only Arms and Fury
  Warriors had a rule like this (the Strength-over-Agility set-aside below); that pair rule
  is unchanged, and every other spec now gets the same treatment from its own list. This rule
  goes first: when it fires, the "giving up a lot for a little" check below never sees the
  pair. For healers, the healer model still goes first when it can judge the pair.

### Fixed
- **The Upgrades and Log tabs keep up with your bags.** With the window open, looting, selling,
  mailing, banking or equipping something used to leave the old rows and the old "N judged" count
  on screen until you switched tabs or reopened the window — while the arrows over the bags had
  already changed. The window now redraws the moment a scan has new answers, and a row for an item
  that has left your bags goes away with it.
- **Giving up a lot for a little now reads Downgrade, for every role.** If the top stat that
  changes is a gain, but the item loses at least 1.5 times as many stat points as it gains, it's a
  Downgrade instead of a Trade-off. Points count the main stats and spell power, and a stat counts
  for less the lower it sits on your list: the top stat counts in full and the last of N counts
  1/N, where N counts each stat once (a stat listed twice, like Hit before and after its cap,
  doesn't add a place). So +2 Spirit for -4 Intellect on Restoration is a Downgrade, and a caster's
  +10 spell power against -20 Stamina stays a Trade-off — unless spell power tops that
  caster's list, in which case the top-stat rule above reads it Upgrade. Spiked Club of the Owl
  against Staff of Orgrimmar reads Downgrade for every spec. So does +1 Spirit for -20 Stamina, which
  0.3.15-beta's notes called "still a Trade-off"; that line no longer holds. Weapons use the rule
  too. For healers, the healer model goes first: when it can judge the pair, its answer stands.
  Hit, Crit, Haste, Expertise, Defense, MP5, weapon DPS, weapon skill, Attack Power and Armor
  aren't counted. If the item gains any of those that your list ranks, the rule stays off and it
  reads Trade-off as before. An item already marked Not an upgrade for its lighter armor type
  keeps that reason.
- **Strength comes before Agility for Arms and Fury Warriors.** When one item has more
  Strength and the other more Agility, the Agility difference is set aside. How much of each
  doesn't matter: +1 Strength for -20 Agility reads Upgrade, and +20 Agility for -1 Strength
  reads Downgrade. It applies on every list, Leveling included, and for weapons too. Any other
  stat the item loses is still judged as usual. The set-aside Agility doesn't count, but a
  Trade-off still lists it with the other stats (for example "+Strength vs -Agility, -Haste").
  The "loses much more than it gains" note lists only the stats that counted.
  Only Arms and Fury Warriors have this named pair; the general top-stat rule
  above now covers the other specs from their own lists.
- **Spell power counts for healers.** "Increases damage and healing done" now counts as Healing
  Power on healer lists that only name Healing Power, and healer weapon comparisons that move it
  are judged instead of skipped. Casters, melee and tanks keep spell power as damage.
- **The healer model no longer judges caster, melee or tank gear.** In 0.3.15-beta a caster's
  armor Trade-off could come back with a healing answer (a Mage's Intellect against Spirit read
  "Leveling healing ..."). Only healer specs get the healer model now; everyone else keeps their
  own Trade-off.
- **Healers are judged with their own class's spells.** Every healer who isn't a Paladin
  was being judged with the Paladin's Holy Light — its mana cost and its healing — so the
  healer model's answers for a Restoration Druid or Shaman were computed from the wrong
  spell. Each healer class is now judged on its own main heal, and a spell record measured
  on one character is only ever used for that character.
- **The healer hint pointed at a setting that's gone.** It used to say "Set Role to Spell". It
  now says to type `/up role spell`, which Settings shows under Gear for. The `/up talents`
  report says "Recorded /up role" instead of "Role setting" for the same reason.
- **The Gear for list closes when you click somewhere else**, like other dropdowns do.
- **Changing Gear for re-judges every item, even between two specs of the same role.** Switching
  from Arms to Fury (or Fury to Arms) could keep showing the previous spec's answer — a Fury
  character could read "no change [Arms (chosen)]" while Fury's own answer was Upgrade. The old
  answer was cached under a key that couldn't tell two same-role specs apart. A Gear for change
  now drops every cached verdict and judges your bag again for the spec you picked.
- **Bag and quest hovers show the same explanation as the tooltip.** The small chip hover
  over a bag slot or a quest reward showed the verdict without the plain-language reason
  the main tooltip gives — including why an item isn't an upgrade. The hovers now carry
  the full answer, arbitration included.
- **Verdicts for items that have left your bags are gone for good.** An item you sold,
  banked or destroyed could keep answering through the gear API after it was gone, and
  some surfaces kept serving the previous scan's rows after a Gear for change. A scan now
  forgets every item it didn't just judge, and the tooltip, window and API all serve only
  the current scan's answers.
- **Quest reward buttons no longer show the previous quest's reward.** A reward button
  reused for the next quest could keep the old item's hover. The hover now clears with
  the quest's markers.
- **A verdict that flips in another context now says so.** When a pair reads Upgrade for
  Leveling but not for Raid, the reason adds a line like "It reads as an upgrade for raid
  healing." — naming the context where the answer differs. The addon always worked this
  out; until now it threw the sentence away.
- **Healer explanations now match on armor and weapons.** The "set your role" hint and
  the healer model's disclosure could show on a weapon comparison and silently vanish on
  the same pair as armor, or the reverse; both now give the same explanation. The Sidegrade
  tie line — "pick the one you like" — also only appears when the pair actually tied.
- **The window summary counts "can't judge" separately.** Items Touchstone couldn't
  judge at all were lumped in with the refusals in the summary strip. They now get their
  own count, so "refused" means refused.

## [0.3.15-beta] - 2026-11-29

### Changed
- **Gear for is now a dropdown in the Touchstone tab** (#68). Click it to pick Auto or any of
  your class's specs, and Touchstone judges gear for that pick. The old Melee/Spell Role row is
  gone: Gear for is the one place to choose now. `/up role` still works, and a role you set
  before is kept and named under the Gear for heading and in the dropdown's hover.
- **Auto shows what it picked** (#67). The Gear for button and `/up spec` read "Auto (Holy)"
  (or whichever talent tree you have the most points in), and plain "Auto" when your talents
  can't be read. Choosing Auto now saves the word "auto" instead of clearing the setting. Your
  old saves still read as Auto, and nothing is removed.

### Fixed
- **A tiny Stamina loss no longer makes an upgrade a Trade-off** (#69). If a new piece gains you
  higher-priority stats and only loses a little on your lowest-priority stat (Stamina for most
  specs), it now reads Upgrade, with a short note about the small loss. The loss has to be no
  bigger than what you gain, so +3 Spirit beats -1 Stamina, but +1 Spirit against -20 Stamina is
  still a Trade-off. Losing a stat near the top of your list still reads Trade-off or Downgrade.
- **An old item that's only ahead because of its enchant** no longer blocks an upgrade (#69).
  Touchstone checks the pair again without your worn item's enchant, and if the new piece wins,
  it says Upgrade and notes "the old item is ahead only by its enchant". You can always move the
  enchant over. An enchant on your top stat still counts, so losing it reads Downgrade.
- **Hit, Defense and Expertise past the cap don't count toward that check** (#69). Only the part
  of a gain you can actually use is weighed against the loss, and a stat is never counted twice
  when Touchstone can't read your current value. Weapons are judged exactly as before.
- **A worse armor material no longer spoils a clean stat upgrade** (#71). Cloth on a leather
  wearer (or leather on mail, and so on) used to knock a pure stat gain down to Trade-off or
  Sidegrade. Armor type no longer blocks a stat upgrade; it only turns a real mixed trade into
  Not an upgrade. So +3 Intellect cloth bracers over plain leather bracers read Upgrade for a
  Resto druid. The small losses forgiven above (a little Stamina, or only the old item's
  enchant) also read Upgrade on a worse material.

## [0.3.14-beta] - 2026-11-29

### Changed
- **Touchstone re-pinned to StatForge `bb03d13`** (#128, #129, #130). It brings:
  - **One Ledger colours.** Every surface draws the same pair: the tooltip line, the bag arrow's
    glow, the bag trade-off chip and the Upgrades ledger. Upgrade is green `#22C55E` and trade-off
    is amber `#F59E0B` (the ledger used `#6fcf97` / `#e6a94c`).
  - **The + / ^ glyphs are on by default.** A character that never set `/up glyphs` now sees them.
    A character that turned them off keeps them off, and so does one that ran `/up reset` on an
    older version (that command saved "off"). `/up reset` now turns them on. No saved key is added
    or removed for this.
  - **SLOT header.** The ledger's third column is labelled SLOT (was CHANGE), and the label shows
    only when at least one row is drawn.
  - **A one-time "ready — hover your bags" line** the first time Touchstone is enabled on a
    character that has never had it on. Characters that used Touchstone before stay quiet. The one
    new saved key is `ChestAdvisorDB.readyAnnounced`; nothing is removed.
  - Arrow animation capped at 30 placements a second; GearAPI v2 (every v1 field unchanged); the
    band wording says what it measured and what it could not (A9, A11).
- **Tooltip: short by default, full details while Shift is held** (owner's request after testing
  ca8804f: "the less info for the tooltip the better"). A verdict's long explanation no longer sits
  under every hover. The tooltip shows the headline and a small grey "(Shift: details)" marker when
  there is more to see, for example "Upgrade — raid healing, decided by the healing per cast
  (Shift: details)". Holding Shift shows the full text exactly as before: the healer model's
  paragraph with its confidence, its Details and Survival lines, the "(judged, with …)" note of
  what was not counted, and any "throughput not judged" note.
  Pressing or releasing Shift swaps the line without moving the mouse. The Tooltip detail setting
  is unchanged: Full still always shows the numbers line, Compact shows it on Shift, Upgrades only
  still hides not-an-upgrade lines. The Upgrades tab rows are unchanged. No setting or saved key
  is added. `tests/touchstone_tooltip_shift_spec.lua` pins both states, with mutation legs.
- **Auto role from talents** (owner's request: "set up a way for touchstone to read talents to
  determine the actual role of the player"). With Role and Gear for left clear, Touchstone reads
  the three talent trees and uses the one with the most points spent: Holy, Protection or
  Retribution for a paladin, Feral as Cat for a druid, and so on for every class. A tie, no points
  spent, or a talent read that fails keeps the old behaviour. A manual Role or Gear for pick still
  wins; clearing them returns to Auto. The Settings Role row's box is labelled Auto and shows the
  pick, for example "Auto (Holy: healer)". `/ts talents` (also `/up talents`, and the end of
  `/up diag`) prints, read-only, each tree's name, order and points and what Auto picked. No saved
  key is added or removed. **Leveling rule reversed at the owner's request:** a healer named by
  the talent points now gets the healing evaluation in Leveling with Role clear (the round-1 rule
  asked for `/up role spell` first); a recorded Melee role still overrides, and the Role hint is
  no longer shown when the talents name the healer. A Gear for pick that matches the talents (Gear
  for Holy on a Holy-talented paladin) counts as the talents; a Gear for healer pick the talents
  do not back, or a client that only reports a healer role, keeps the round-1 rule and its hint. The talents are re-read on talent
  changes and on entering the world, so a read taken before they load at login does not stick. `tests/touchstone_talent_role_spec.lua` covers
  every class mapping and the fallbacks, with mutation legs.
- The enchant read on the healer weapon path pins "Spell Damage +40" as healing-relevant, and a
  stale comment that said the enchant text is never read now says what it is read for.

### Fixed
- **The Settings tab's About block stays inside the panel again.** The About text, the Commands
  line and the Tip line drew below the window's bottom edge (owner retest of 5e10486, window
  scale 1.00). When the Settings stack became a scrolled, clipped flow, every block moved onto
  the scrolled frame except About, which stayed on the frame around it: it still scrolled, but
  nothing clipped it, so at the top of the scroll its tail hung out of the panel — the symptom an
  earlier fix (card t_4ddeae90) had cured on the old fixed layout. About now lives in the scroll
  child with the rest of the stack: clipped at the top, fully on screen when you scroll down. No
  option, font or window size changed. `tests/touchstone_settings_clip_spec.lua` checks every
  Settings region against the panel's bottom and fails on the old shape. The change is in
  `tools/touchstone-patches/OptionsTab.lua.patch`, and `--verify-shipped` passes.
- **A healer's weapon trade-off is now judged by the healer model** (advisor ruling (e)+(a)). Holy
  paladins (and other healers) used to see Trade-off on a weapon that clearly heals better, because
  the weapon path sorted the stats by priority and never asked the healer model the armour path
  already uses: Polished ZweiHander of Healing (+34 Healing, +9 Int) against an enchanted, proc-ing
  Wolfsbane (+10 Int) read amber on the 1 Intellect alone. The weapon path now asks the model on
  exactly the pairs the armour path does: the stat-priority check first, the model only on its
  Trade-offs, only when the character's totals were read, and only when the evaluation is healing:
  a healer spec with the spell role, in Dungeon or Raid, or in Leveling once `/up role spell` is
  recorded. Leveling with Role clear keeps the old Trade-off and its reason gains one line, "Set
  Role to Spell (/up role spell) to judge this as a healer"; a recorded Melee role and every
  non-healer spec (Protection included) keep the old verdict byte for byte. Weapon DPS, Spell
  Damage (damage only), the proc and the enchant are left out of that healing evaluation and the
  line says so: "not counted for healing; you'd lose Wolfsbane's on-hit effect and its Weapon
  Damage +5 enchant". Spell Power heals, so it is never called not counted: a pair that moves it is
  not sent to the model and stays Trade-off with the cause printed. Likewise an enchant on either
  weapon that may change healing (healing, spell power, mana, Intellect or Spirit, or enchant text
  Touchstone cannot place) keeps the pair out of the model, Trade-off with the sizes and the cause
  ("the equipped weapon's enchant, Healing Power +30, may change healing, and enchants are never
  priced"); a melee-only enchant such as Weapon Damage +5 is still left out and disclosed. The
  Leveling hint appears only where Role Spell really would send the pair to the model. Nothing is
  priced and no stat ratio is added. When the model declines, the word stays Trade-off and the reason prints the sizes
  and the cause ("Trade-off: +34 Healing Power vs −1 Intellect. Healer model: …"). The talents
  path now carries the Context switch too. No setting, saved key or UI change.
  Changed in `tools/touchstone-patches/` (Verdict and ChestAdvisor patches);
  `tests/touchstone_healer_weapon_spec.lua` pins it.
- **The ledger's VERDICT column draws again** (Upgrades and Log). The green arrow, the amber
  trade-off square and the verdict word ("Upgrade", "Not an upgrade", …) sat in a gutter frame that
  had a width but no height, and the client paints nothing owned by a frame with no area, so the
  column was blank in game. The gutter now spans the row. Pack-only (the gutter is the ledger
  patch's; upstream draws the mark on the row), changed in `tools/touchstone-patches/`.
- **The Context switch scrolls with the rest of Settings** (audit A3). The Context heading was the
  one part of the Settings stack still pinned at the old fixed layout's position, about 60 units
  below the Role heading it belongs beside, and it stayed put while the rest of the stack scrolled,
  with its three boxes. It now sits on Role's row in the same right-hand column and moves and clips
  with the stack. `tests/touchstone_context_scroll_spec.lua` pins it and fails on the old shape.
  The change is in `tools/touchstone-patches/OptionsTab.lua.patch`, and `--verify-shipped` passes.

## [0.3.13-beta] - 2026-11-18

**The retest fixes, and nothing else.** Everything here came from the owner's own sitting with
0.3.12-beta, and nothing that was working has moved: the model's wire, the verdicts it produces and
the pairs it judges are exactly as 0.3.12 left them.

### A declined pair now says why

The advisor asks a throughput model about trade-offs, and when it turns one down it used to say
nothing at all — which reads exactly like the model never being called. It was called; its reason
was simply dropped at the boundary. Now the refusal reaches the tooltip as one short clause:

```
(throughput not judged: no mana reading yet — it is read out of combat)
(throughput not judged: the client did not give your mana numbers)
(throughput not judged: no spell reading for this character)
(throughput not judged: no role chosen — /upgrade role <melee|spell>)
(throughput moves nothing either way)
```

**Two of those read differently on purpose.** A reading that has not happened *yet* — the ordinary
state on a first hover after logging in — says so, and tells you when it fills in. The permanent
cases say the client refused. Naming them the same way would have made the commonest one look like
a fault.

The clause appears **only** on pairs the model was actually asked about and declined. A clear
upgrade, a clear downgrade and a refusal never reach the gate, and those rows are silent — no
apology on every hover. The verdict word never changes because of this: it is a disclosure, not a
judgement.

The clause map and the renderer that calls it are asserted **in the shipped bytes** by
`tests/touchstone_decline_clause_spec.lua`, which also drives a real declined scan end to end.
`--verify-shipped` alone cannot see this: it compares the vendored copy to the pin and never asks
whether the patch's overlay carried the map.

### One `v`, on both surfaces

The window header and the Options footer now read the same rule. The footer appended its own `" v"`
to whatever version it was given, so a source checkout read `MightiePack vdev` under a header that
read `dev` — one convention, two copies, and the footer's copy was the wrong one.

The label rule lives once, as `pkg.VersionLabel()` in `MightiePack/Core.lua`, and both surfaces call
it: a version gets one `v`, `dev` gets none, and no version renders a bare `MightiePack` with a
stray separator. `tests/mightiepack_version_spec.lua` asserts the two surfaces **agree** character
for character on every TOC shape — not merely that neither contains `vv`, which the dev case never
did.

### The wire, unchanged

No gate, weight, band or profile moved. What the model judges, and what it says when it does, is
what 0.3.12 shipped; the difference is that a decline is now legible.

## [0.3.12-beta] - 2026-11-18

**The build that switches the model on — and says plainly what 0.3.10 and 0.3.11 got wrong.**

### The correction

0.3.10-beta and 0.3.11-beta shipped with Step 3's arbitration **unwired**. The verdicts you saw in
those builds came from the ordinal layer alone: the model was in the addon, fully written and fully
tested, and nothing called it. A tooltip headline that read **Sidegrade** in either of those builds
was a **renderer default, not the model's answer** — the renderer started from that word and only
overwrote it for two of the states it knew.

The seam was blocked twice over: the flag that admits the model was off, and the pack's own patch —
the layer that carries this addon's customisations into the vendored copy — replaced the region
holding the call and did not carry it back. The patch applied cleanly, the digests matched, and the
addon had no caller. That is the shape that looks wired and answers nothing.

### What this build changes

- **The model is wired, and the gate is deliberately narrow.** It is consulted only on a pair the
  weighted engine has already judged a **trade-off**, only when the client has supplied the totals,
  and only while the flag is on. A clear upgrade, a clear downgrade, and a refusal are untouchable by
  construction — the call never fires for them.
- **Measured blast radius, over 15,840 cells** (32 item pairs × 33 spec profiles × 5 totals snapshots
  × 3 contexts, each cell judged twice, flag off and flag on):

  | | |
  |---|---|
  | word changes | **266**, every one of them **Trade-off → Upgrade** |
  | model answered "inside the band" | **19**, rendered Sidegrade |
  | clear answers moved | **0** |
  | refusals moved | **0** |
  | direction of any move | upward only; nothing was downgraded |

  The one pair behind those 266 rows is a Holy priest chest pair with +22 Healing where the model
  says the extra healing per cast outruns the smaller mana pool. It reaches the same answer in every
  context and every totals set — which is what "the model's home ground" means.

### Fixed
- The window's header read `vv0.3.12-beta` on the owner's first retest of it. The title band shows the TOC's `## Version:` line, and the packager substitutes the git TAG there — `v0.3.12-beta`, leading v included — while `Window.lua` built the label as `"v" .. ver` and added a second one (every tagged build since 0.3.10 carried it; nobody had read that corner of the header). The label now takes the version as it arrives and prefixes a v only when the string does not already carry one: a tagged release reads `v0.3.12-beta`, and a TOC whose Version line has no v also reads `v0.3.12-beta`, so the shape of the TOC cannot decide what the header says. A source checkout renders `dev` rather than the machinery — the modern metadata path already answers `dev` for the unsubstituted token, and the legacy path's raw `@project-version@` maps to the same word, so neither prints `vdev` or `v@project-version@`. Nothing else in the title band moved: the name text is still exactly `MightiePack`, and the label keeps its font token, anchor and colour. `tests/window_header_version_spec.lua` drives those strings through the real header — the whole TOC loaded into a fresh package, the pack's own `PackVersion` → `GetAddOnMeta` → `C_AddOns`/legacy chain — and asserts the header never contains `vv` or `v@`; it is RED at `98d8ce0`, naming the header, and carries a teeth leg that runs the detector on the pre-fix expression.
- The pack's Options **footer** read `MightiePack vv0.3.12-beta` on the same build. Same cause, different consumer: the TOC's `## Version:` line arrives from the git tag with its `v`, and `Options.lua`'s footer built `" v" .. ver` on top of it. The header's fix was one site, not the class — a third consumer would have doubled it too — so the prefix now comes off **once, in `pkg.PackVersion()`** (`MightiePack/Core.lua`), the single value both consumers read; each caller adds its own convention (the header `v`, the footer ` v`). This also settles the source-checkout word: the unsubstituted `@project-version@` answers `dev` there for both metadata providers, so neither surface can print `v@project-version@`. A tagged build reads `v0.3.12-beta` in the header and `MightiePack v0.3.12-beta` in the footer; a TOC without a v reads the same; a dev build reads `dev` and `MightiePack vdev`; with no version at all the footer is exactly `MightiePack · …`, no stray separator. `tests/mightiepack_version_spec.lua` drives seven TOC shapes through both surfaces off the drawn labels and asserts neither ever contains `vv` or `v@` — the check that would have caught the footer, which a header-only assertion did not; it is RED with the un-normalised `PackVersion()` restored, naming the footer. `tests/touchstone_version_label_spec.lua` measures the three Touchstone surfaces (subtitle, About, diagnostics) against `SF.VERSION` — `0.8.3`, no leading v — which is the value they concatenate, so their `"v" ..` is correct and was never the defect.

- **The shipped addon calls the arbitration — the flag and the call ship in one cut** (`t_58762500`).
  The re-pin to StatForge `ff64bc5` (PR #123) brought `Arbitration.ENABLED = true` by itself:
  `Arbitration.lua` is a pristine file the pack copies byte for byte. The CALL lives in `Verdict.lua`,
  which this pack replaces whole, and that replacement region had dropped it — so the vendored file had
  the definition of `Verdict.arbitrate` and no caller. Flag on with the call absent is the worst shape:
  it looks wired, reads exactly like 0.3.11, and every check stays green. The re-cut patch carries the
  call, gated exactly as upstream gates it, and `tests/touchstone_shipped_seam_spec.lua` drives a real
  scan through the vendored tree to prove a row comes out arbitrated (token, state and the model's own
  sentence), with the tooltip and the window naming that row the same way.
- **The three Context checkboxes in Pack Settings sit in a row instead of on top of each other**
  (`t_ce1c4a4f`). The row was built by a loop that still passed the old fixed position to a helper
  that no longer places anything — Lua discarded the position, nothing anchored the boxes, and
  Leveling, Dungeon and Raid were created at the same point on the panel, each label drawn over the
  last. The first box now hangs under the Context heading and the other two beside it, 110 units
  apart, measured in the pack's own harness.

## [0.3.11-beta] - 2026-11-18

A patch release carrying one fix. The release before it rebuilt the pipeline and turned on
totals-aware judging; this one makes the record agree with the two surfaces that already did.

### Fixed
- **The disagreement log names an arbitrated pair the way the other two surfaces do**
  (`t_baea7949`). The Log tab and `/up log` printed the token's word, so a pair the
  window and the tooltip call **Sidegrade** read "Trade-off" in the log — the same
  defect `t_c8970547` fixed in the window, moved to the record. A log entry now carries
  the arbitration's own state (`arbState`), and both readers of a stored entry ask the
  advisor's `entryWord`, which reads it through `wordFor`. An entry written before the
  field existed has no key and renders the token's word, exactly as recorded; no
  migration, no re-derivation.

## [0.3.10-beta] - 2026-11-18

The advisor runs on a rebuilt pipeline and judges a live character. Two things change for a player:
a pair can now read **Sidegrade**, and the number behind that word moves as *your own sheet* moves.

### Added
- **Step 3 — totals-aware judging.** A pair the ordinal engine calls a trade-off is now arbitrated
  against the character's live totals at hover time: the candidate is substituted, the throughput is
  modelled from the spell the character actually casts, and the answer is stated with the context it
  was judged in, the term that drove it, and a confidence when a constant is still unmeasured. The new
  word is **Sidegrade** — inside the measured band, so "pick the one you like" is the honest answer.
- The survival line speaks on a Sidegrade only (§4.4): losing 90 health is worth saying when the
  throughput cannot separate the two.
- `docs/touchstone-divergences.md`: where the pack's behaviour differs from the pinned upstream on
  purpose, with both sides measured.

### Changed
- **The vendored payload carries Step 3's two pure modules** — `ChestAdvisor/StatOrders.lua` and
  `ChestAdvisor/Arbitration.lua`, both the pin's own blobs, listed after `Verdict.lua` and before
  `ChestAdvisor.lua` so `Arbitration` is in `_G` when the advisor's call-time lookups ask for it.
  `Calibration.lua` stays out on purpose: it is a dev surface and no verdict path reads it. Fourteen
  vendored files became sixteen. (Card `t_13c807af`.)
- **The engine under the pack's patch moved to StatForge `eebfba4`** — Contract Y (upstream no longer
  lets a weight decide a Step 1 verdict) and the equal-dps gate fix arrived with it. The pack's own
  weighted/order-profile layer still decides; that is the divergence recorded below, not an accident.

### Fixed
- **The window names a pair the way the tooltip does.** The Upgrades ledger row read the stored verdict
  TOKEN (`TOOLTIP_UI.word`), so a pair the arbitration answered SIDEGRADE printed *Trade-off* in the
  window while the item tooltip headlined *Sidegrade*. The row now asks the ROW (`TOOLTIP_UI.wordFor`,
  the one arbitration-aware word the tooltip and both mark hovers already read). UPGRADE and
  NOT_UPGRADE read exactly as before. (Card `t_c8970547`.)

### Built differently — no player-visible change, and the reason to trust the next fix
- **Touchstone is vendored by a copy-and-patch tool, not an anchored text editor.** 3,023 lines became
  788: pinned blob → optional patch → output. Of sixteen files, **eight are the pin's blobs byte for
  byte** and eight carry one patch, each naming its reason in its own header.
- `--verify-shipped` now has **two lanes that fail alone and by name**: `COPY` names a file whose copy
  is not the pin's blob; `PATCH` names a patch that no longer applies to the pin. Both run in CI on
  every pull request. The point was never the hash check — it was that an upstream move fails **loudly**
  instead of silently.

### Divergence, stated rather than hidden
- At **equal weapon damage per second**, the pack lets the spec's weighted profile decide and names the
  tier that decided it; upstream refuses (`UNKNOWN — cannot classify`). Permanent by the owner's
  decision of 2026-11-17, recorded with both sides measured in `docs/touchstone-divergences.md`.

### Known limitation
- The toast seam is **observation-only**: the pack keeps its own toast block and its `/up toastdebug`
  and `/up testtoast` commands, because the upstream hook cannot carry them.

### Not in this release
- Melee, the two-sided Block tie and Contract Y — named under `[Unreleased]`, unchanged.

## [0.3.9-beta] - 2026-11-16

One re-vendor of settled StatForge main (`740f7d5` → `4183aee`), plus the one fix the owner's live test
found before the tag. Everything below was measured on the pack's own tree before he tested it in game.
- **Bag arrows, quest-reward marks and `GearAPI`** — the three surfaces lit by the verdict the reader already produces, with no new scoring underneath. (Slice 1, PR #98.)
- **An enchant is never a blocker and never priced** — it leaves the stat list like chrome and is disclosed like a proc, on the side that carries it. (Card `t_c65cc350`.)
- **Weapon fail-closed is not defeated by a `Sell Price:` line** placed before an unreadable one. (Card `t_195a0e07`.)
- **Rogue weapons** — a dagger-locked spec is not judged against a sword on damage per second alone, and the off-hand is scored rather than refused. (Card `t_1677cd39`.)
- **Tank coverage** — Hit priced at zero makes `+1 Hit` read equal to `+20 Block`, and the same Block decides one pair and not another. (Card `t_ea260b42`.)
- **An item the character cannot wear is a definite no, not a cannot-judge** — the requirement, with no gain. (Card `t_8d3af71d`.)
- **A trade-off tooltip no longer swallows what it could not price** — the reader's `(judged, with …)` disclosure now rides the pack's own "decided by …" headline as well as the plain-reason one, and names the side that carries the enchant and the proc. One hover direction printed the disclosure and the other did not. Touchstone `740f7d5` → `4183aee` (PR #106 upstream). (Card `t_77debc1f`.)

## [0.3.8-beta] - 2026-11-15

The reader carries the fixes; the pack changes nothing but its pin. Touchstone `30f3d32` → `ec947b3`
(PRs #95, #96 and #97 upstream).

### Changed
- **The verdict line is drawn with the item's own lines**, immediately under the item's stats and above every third-party block, instead of below them. The answer is the headline. (Card `t_92e703ac`, PR #95.)

### Fixed
- **A refusal now says which item it is about.** All six `cannot classify:` gates name the side — `(on the hovered item)` / `(on the equipped item)` — because a player reading `cannot classify: Enchanted: Weapon Damage +5` could not tell which weapon carried the line. The refusal was about the worn weapon and said nothing of the kind. (Card `t_fc11dd1c`, PR #96.)
- **A refusal no longer carries a judged clause.** An `UNKNOWN` verdict used to inherit `(judged, with an unpriced on-hit effect)` from the *other* item's proc line; the clause now rides a judged verdict only, and judged reasons are byte-identical to before.
- **Weapon reading** (arrives with the pin). A wand's school-named `12 - 22 Arcane Damage` line is recognised as weapon chrome, so the printed damage per second is compared instead of the pair being refused. A weapon's `Chance on hit: …` line is treated as an unpriced effect, named in the disclosure beside the reason, instead of blocking the comparison. `Equip: Increases healing done by up to 34 and damage done by up to 11` is priced as healing. The Lesser Magic Wand over the Novice's Practice Wand now reads **UPGRADE** — 11.30 vs 4.00 damage per second, +1 Spell Power.
- **CI**: the changed-verdicts sweep pins a named base revision (`96985c3`) instead of resolving `origin/main`, and refuses a base equal to HEAD. On `main` the old form compared the tree with itself, saw no difference, and reported its own allowances as unpinned — a gate that was green only where it could not matter.

### Known issues
- **An `Enchanted:` line still refuses the pair**, naming the side. An enchant is never a classification blocker and never priced — it is disclosed like a proc, on the side that carries it — from the next release. (Owner ruling; card `t_c65cc350`.)
- **`Sell Price:` placed before an unreadable line can turn a refusal into a judgement** on the no-API fallback. (Card `t_195a0e07`, fix in review.)
- **Shapes not covered above can still read `UNKNOWN — cannot classify`** — failing closed is deliberate.
- **The bag arrows, quest-reward marks and `GearAPI` are not in this build**, nor is the melee re-derivation; both are the next release.

## [0.3.7-beta] - 2026-11-14

### Known issues
Failing closed is deliberate: these verdicts read **UNKNOWN — cannot classify** rather than guessing. The weapon-reading pass is in progress (`t_d5c915f2`).

- **School-named damage lines.** A wand's `12 - 22 Arcane Damage` is not recognised as weapon chrome (the stripper expects the digits immediately before `damage`), so the whole pair is suppressed. Fire, Frost, Shadow, Nature and Holy wands fail the same way.
- **Proc lines on a weapon.** A `Chance on hit: …` line survives the stripper by design — a line carrying an effect is not “nothing but arithmetic” — and suppresses the weapon, so a Fishing Pole with a `dealing 39 to 59 Holystorm damage` proc cannot be judged.
- **Healing / spell-power Equip lines.** `Increases healing done by up to 34 and damage done by up to 11 for all magical spells and effects` carries two real stats in one sentence and is not yet attributed, so an “of Healing” weapon reads UNKNOWN instead of being priced.

### Changed (release note)
- **The current tab's underline belongs to the pack, not to the module.** The token read `base = "accent"`, and `accent` resolves against the vendored Touchstone body's brand — so the window inherited the module's teal (#66fcf1) with no hex literal in any pack file, which is why the raw-literal scan in `theme_tokens_spec` reported zero offenders while the underline stayed teal in game. It is now `base = "text"` (#eef1f5), the approved render's own colour, and pinned: the spec requires the underline to equal the pack's text token AND to differ from the brand accent, and fails with two named failures if the old value returns.

### Fixed
- **Hosted, the Touchstone body draws NO chrome of its own** (card t_07f778ca, review 2: the owner's live retest of 670c1ef still showed the old panel's bordered box, its second title bar with a close button, and the module's teal).
  - **The fix is a mode in the vendored UI, not a post-hoc strip.** `tools/touchstone-patches/UI.lua.patch` adds `SF.SetHostedChrome(true)`: called by the pack BEFORE the body is created (so the title bar and its close button are never built) and again on the live frame (so a body a `/ts` session already built loses them). The chrome parts are held by REFERENCE — `SF.Chrome()` — and are never recognised by a child's measured height, its order or its name; matching the title bar by its 40px height is exactly the guess that failed on the client while the harness agreed with it.
  - **One flat plane.** Hosted, the body and its content frame paint no border and no fill (zero-inset `WHITE8X8` fills, alpha 0). The inner strip (Upgrades / Log / Settings) is KEPT as navigation and restyled: flat zero-inset plates, the active tab on the ledger's `raised` with its label in `text`, the rest in `muted` — no vendored teal highlight, no bordered plate. Buttons created under the body are flat plates too, and buttons built before hosting are repainted when the body is adopted.
  - **The palette follows the host.** `SF.UI_Accent` / `SF.UI_SetAccent` / `SF.UI_AccentText` resolve through `MightiePackTheme` when hosted and return the body's own brand standalone, so the Settings headings (`Options`, `What Touchstone shows`, `Role`) and the About block's accent COLOUR CODE stop re-painting `#66fcf1` inside the window. Repaint callbacks registered with `SF.OnAccentRepaint` fix text built before adoption.
  - **Pinned on the live path.** `tests/window_hosted_body_spec.lua` opens the window through `W.Open("touchstone")` and asserts, over the whole subtree under the body: no shown frame paints a backdrop edge, the content frame (by reference, `SF.ContentFrame()`) has no edge and a transparent fill, the chrome (`SF.Chrome()`) is not created in hosted mode and not shown when it was, no visible FontString carries the vendored accent by colour VALUE or by colour CODE, the inner strip still offers and switches all three tabs, and the Settings headings paint in the ledger's reading colour — each leg with a negative leg that makes the same checker name a re-introduced edge, teal string, title bar or bordered content frame. `tests/window_hosted_adoption_spec.lua` is the other path: `/ts` builds the standalone window first (the pre-state is asserted, so "gone afterwards" is not vacuous), then the pack adopts it and the same audits must be clean.
  - **Not changed:** Part A's fills, the hosted backdrop claim and the options panel's born-hidden state, the summary strip and the ledger themselves. The first-use splash is still created on a fresh install and still covers the body at 0.78 — recorded by `tests/window_touchstone_shade_spec.lua`, not changed here.

### Changed
- **Upgrades and Log are one LEDGER, and the window's fills reach their frames** (card t_07f778ca: the owner picked V1 · Ledger, with V4's summary line as the strip under the tab bar).
  - **The verdict gutter.** A row is now three columns on a 1px rule: a verdict gutter (the token's 88 units) carrying the marker glyph ABOVE the verdict word, both in the verdict's colour; the item name with the reason on its own line BENEATH it, in the ledger's `muted`; and the change column right-aligned in 110 units at `dim`. The information design is the card's: the name is the anchor, the verdict carries the colour and the weight, the reason is secondary but readable — never dimmed to near-invisible, and never beside the name. Rows keep the variable-height model of t_4e5ad8a4: `rowMin` is a floor and a wrapped reason grows the row. Above the rows is the column-label line (`VERDICT` / `ITEM AND REASON` / `CHANGE`) and the section head (`5 judged · 2 worth taking`), both counted from the list on every render.
  - **The palette is the pack's own.** `MightiePack/Theme.lua` publishes `T.ledgerPalette` with the approved values (`#14161a`, `#191c22`, `#1b1f26`, `#20242c`, white at 7.5% and 12% for the rules, `#eef1f5`, `#a8b2c0`, `#7c8695`, `#6fcf97`, `#e6a94c`, `#8b95a5`) and one accessor, `T.R("ledger…")`, so every primitive reaches them the same way. The vendored tabs read them through `MightiePackTheme`; the body's own widgets keep `StatForge.Colors` (`T.Brand()` is unchanged). The item list no longer takes `rowPad`/`icon` — the drawing pads top and bottom by token (11/12) and has no icon column — and its name is painted in the ledger's text colour, so the verdict is the only coloured word in a row.
  - **The summary strip.** Under the tab strip, above the tab's content: `2 of 5 are worth taking` with the count in the upgrade colour, `1 trade-off · 2 refused` on the right, and a 3px meter segmented in the three verdict colours by proportion. It recomputes from `ChestAdvisor.getVerdicts()` on every activation and every vendored refresh, survives an empty list (`0 of 0`, empty meter, no divide-by-zero) and counts the advisor's real shape — a table KEYED BY ITEM LINK, walked with `pairs()`; an `ipairs()` draft of this strip read zero over a full list, and `tests/window_summary_strip_spec.lua` now pins the keyed shape with a leg of its own.
  - **What the client cannot express, said plainly.** FontStrings have no letter-spacing (uppercase 9.5px labels are the substitute), no text shadow and no corner radius; `SetFont(path, size, flags)` is the whole font surface, so "semibold" is not selectable and the weight comes from the verdict's colour and the name's size. The drawing is flat and ruled precisely so it needs none of those. The rarity colour is no longer painted on item names — the card's rule is that the verdict carries the colour — but the rarity is still recorded on the row.
  - **Pinned by spec.** `tests/window_ledger_spec.lua` measures the real rows (gutter width, shared verdict colour on glyph and word, reason below the name in its own column at the muted token, change column right-aligned at its token width, row height ≥ content height, the palette's exact values) and builds a row the OLD way — reason inline, fixed pitch, dim reason — requiring the same checker to name it. `tools/ledger_geometry_dump.lua` prints the resolved geometry and the tokens; its output is filed at `evidence/t_07f778ca-geometry.txt`.
- **The window is Touchstone's house now** (card t_2d2c37b0: the reshape and design pass). One frame, one identity, two tabs: **Touchstone** (the product) and **Pack Settings**. Herbs and Skinning are gone, not hidden — there is no placeholder, no "coming soon" panel, no link; the frame simply has two tabs.
  - **One theme file.** `MightiePack/Theme.lua` is the only place the pack states a design value: colour, font objects, the 8px spacing grid, band/row/inset sizes, the two textures it may draw with, backdrop insets, and the item list's own metrics. The palette it publishes is the vendored body's own table (`StatForge.Colors`) looked up live — not a matching copy — so the chrome and the Touchstone content cannot drift apart. Pack-only colours (window fill, band, hairline, tab plates, the status dot's five states) are written as DERIVATIONS of a brand colour plus our alpha, so tuning the brand moves the frame with it. `tests/theme_tokens_spec.lua` fails if a colour, inline RGB triple or texture path reappears in a window file; it also fails if the fallback palette ever disagrees with the body's.
  - **The widget kit moved into that file.** `Window/Common.lua` (the Herbs/Skinning two-column browser by then, dead after the extraction) is deleted; `Theme.lua` carries the three primitives the window is built from (`NewFrame`, `Label`/`Text`, `Panel`/`Rule`/`Swatch`). One kit, reachable by the window and by Pack Settings before either loads.
  - **Modern hierarchy.** A title band across the top (the pack's name, its version dim beside it, the status line, the close button — one plane, one hairline under it), a tab strip of text tabs whose current tab carries a rule and a plate, and content inset one token from the frame on every side. Every offset in `Window.lua` and `Options.lua` comes from the theme; a value that is not the theme's is a second palette.
  - **Progress signalling.** The band carries a dot and a sentence read from real state: `Touchstone did not load` (danger), `Touchstone off — see Pack Settings` (dim), `Scan waits for combat to end` (warning — the advisor's only in-flight signal is its combat deferral), `No verdicts yet — open your bags` (muted), `N items scored · no change` (calm accent), `N upgrades · M trade-offs · K items scored` (success). The line is repainted on every open, every tab switch and every vendored refresh, so it cannot go stale while the window is up. It never claims a scan is running when nothing is.
  - **Pack Settings rebuilt.** The panel is now: a one-line subtitle, a MODULES card (one row per module, driven from `pkg.modules` rather than a hard-coded list, each row stating `on`/`off` in words), Touchstone's "Gear for" as an indented sub-option on its own row (present only while Touchstone is on), a FEEDBACK section with the same two popups as before, and a footer naming the version, the interface and `/mp status`. The dead NodeTrail rows that the extraction left unreachable are deleted with their helpers (`ntModule`, `skinningOn`, `autoRefreshOn`, `skinRouteOn`, `skinRouteNote`, `applySkinR*`, `ntRecipes`, `syncRecipesBlock`, the last-widget flow helpers) — `tests/pack_settings_spec.lua` fails if any of them, or any read of `NodeTrailDB`, comes back.
  - **The item list's spacing is the window's spacing.** `UpgradesTab.lua` (vendored, through `tools/touchstone-patches/`) now takes `rowMin`, `rowPad`, `icon`, `mark`, `inset` and `nameGap` from `T.list`, with its own literals kept only as the standalone-load fallback. The row model itself is unchanged from t_4e5ad8a4: the height is MEASURED from the wrapped reason and the row grows, which is the decision the backlog note asked for (variable height, not a clamped reason — the reason is the product).
  - **Retired slash aliases, listed.** `/nt` and `/nodetrail` left with NodeTrail and are not registered here; `/mp skindiag` (a subcommand for the Skinning tab's diagnostics) is retired with a sentence saying where it went instead of the generic usage text. `pkg.SlashAliases` names every live alias and the tab it opens, `pkg.RetiredSlashAliases` names every retirement and why; `tests/slash_retirement_spec.lua` drives all three alias families and fails if either list disagrees with what the pack registers.
  - **Patterns, not copies.** MasterCraft was read as a design reference only — one consistent dark language, clean navigation, disciplined spacing, progress signalling. No art, icon, string, guide content, palette value or data was taken from it. The palette is Touchstone's own brand (cyan on near-black), which the vendored body already shipped; everything else in this pass was authored here.
  - **Evidence.** `tools/geometry_dump.lua` prints the resolved chrome and content geometry for each tab and the invariants (band/strip heights, content insets, card height on the grid, no overlapping rows) inside the harness client; its output is filed at `evidence/t_2d2c37b0-geometry.txt`. It is harness evidence, labelled as such — a real in-game capture is the owner's, and is not faked anywhere in this repo.
- **NodeTrail is a separate addon again** (card t_75309c97). The pack no longer ships NodeTrail's module (`Modules/NodeTrail/**`), its skinning probe (`Modules/Skinning/**`), the Herbs and Skinning tab bodies, its `/nt` command, or its `/mp skindiag` diagnostics. The module list is Touchstone alone, and `/mp help`, `/mp status` and the options panel say where NodeTrail went instead of answering for it.
- **The pack keeps declaring `NodeTrailDB`**, and nothing else. Saved variables are stored by the game in one file per addon, so a history recorded while NodeTrail lived here sits in `MightiePack.lua`. That declaration is what makes the game load it, and it is what lets the NodeTrail addon take the history over on the first login with both installed — after which NodeTrail owns `NodeTrail.lua`. The pack reads and writes no key of the store (`tests/no_nodetrail_keys_spec.lua` pins that; the declaration is dropped in a later release, once nobody is migrating). A saved `MightiePackDB.modules.NodeTrail` key is left exactly as it is.
- The unified window is back to the pack's own two tabs — **Touchstone** and **Pack Settings** — and a bare `/mp` still opens Pack Settings. Everything the frame learned about strata, fill ordering, drag and input is unchanged.
- `tests/` follows the split: NodeTrail's 54 specs moved to that addon (with its code), the 26 that remain are the pack's. `options_spec` went with the recipe block it tested (the options panel has no NodeTrail rows any more); `umbrella_spec` now pins the post-extraction shape (no NodeTrail module, no NodeTrail file, `NodeTrailDB` untouched), and `slash_spec` pins `/mp` alone. Two tree-walking specs (`touchstone_assets_spec`, and the same helper elsewhere) learned to walk on a Windows checkout, where `find` is not GNU find.

### Added
- `tests/support/wowclient.lua`: a measurable client model, for the class of defect where a control is present, wired and correct on paper and still does not respond. It computes a frame's rect from its anchors, so `GetLeft`/`GetRight`/`GetTop`/`GetBottom` answer real numbers; `EnableMouse`/`IsMouseEnabled` mean something; a frame is BORN shown and `OnShow`/`OnHide` fire only on a false→true / true→false transition of its own flag; and a hit test returns the topmost visible mouse-enabled frame under a point using the client's ordering (strata, then frame level, then creation order) — which is what `GetMouseFocus()` answers in game. Two specs use it (`window_tab_clicks_spec`, `window_settings_build_spec`).
- `tests/window_touchstone_shade_spec.lua` pins the one question a uniformly dimmed embedded panel has to answer first: can anything the pack creates draw over the hosted Touchstone body and tint it? A "shader" is a visible frame that covers at least half of the body, draws above every frame the panel owns, and is not fully transparent; the spec installs a deliberate 0.78 cover to prove the detector names an offender instead of passing because it found nothing. With the owner's saved state (`StatForgeDB.firstUse == false`) nothing shades the body and the splash cover is not even created — the first-use splash needs `firstUse ~= false`, so it is not what dims his tab. On a fresh install (`firstUse == nil`) the same spec shows the vendored show path DOES leave that 0.78 cover over the hosted body, because the splash was written for a standalone window; that behaviour is recorded, not changed. The spec also records that the full-brightness Pack Settings body is reparented in at a level no higher than Touchstone's, so "the moved frame kept its frame level" cannot be what dims the tab.
- ONE movable MightiePack window, 960x640 on every tab, with four tabs: **Herbs**, **Skinning**, **Touchstone** and **Pack Settings**. It replaces the separate options panel and Touchstone window; the panel and the vendored window's content are moved into it in whole, so there is one outer frame, one title bar and one close button. The herb hover panel is untouched and remains the in-the-moment surface - the Herbs tab is the browse/history surface, two columns (herbs on the left, the selected herb's researched drop table and your own gather count on the right, built from `Tooltip.BuildLines` and rendered through `TooltipPanel`'s own row helper). The Skinning tab is a new UI over data the probe already records: a beast list from the per-creature totals, the beast tooltip's own yield rows, and the accounting line whose lost-kill / unattributed-window / cast-without-window counts are the unattributed casts, with the existing compact dump behind a **Copy diagnostic** button that calls the same `pkg.ShowSkinDiagCopy` as `/mp skindiag copy`. `/mp`, `/mpack`, `/mightiepack` open the window on Pack Settings; a bare `/nt` or `/nodetrail` opens it on Herbs (`/nt help` and every argument form are unchanged); `/up`, `/upgrade`, `/chestadvice`, `/ts`, `/touchstone`, `/sf` and `/statforge` all open it on Touchstone through the module's own `SF.ShowMain`, so no alias is re-registered or lost. The window's position is a NEW `MightiePackDB.windowPos` key written only on a drag stop, defaulting to a centred window when absent; no existing key is read, moved or rewritten.
- Skinning farming circles survive ring turnover: unskinned kills are evicted from the 100-corpse ring first, and a skinned record with a map position is folded into a durable per-map hotspot grid (2% map-width cells, the same cell size and `{n, nodes, last}` shape as the herb-history grid, plus stored positions for the circle) before it leaves the ring. Guid idempotency lives in `cell.seen` (one entry per counted fold, not trimmed by the 32-point sample cap), so a re-fold of a guid that missed the `pts` cap cannot increment `n`; only the position samples are capped, and the circle reads at most those 32 points per cell. A fold is committed before the record is removed from the ring, so a crash mid-eviction can retry without losing the position. A skinned record evicted with no map position cannot be folded and is counted per map in `unpositionedEvicted`. The circle is built from that store plus the ring, so `MIN_SKINS` counts both. A one-time migration folds the current ring's skinned positions into the store and never discards data. A load backfills `cell.seen` from existing `pts` even when `hotspotsSeeded` is already set, so a save written before `seen` existed cannot be double-counted. `seen` is stamped after `n` is incremented. `cell.seen` and `unpositionedEvictedGuids` grow without a bound, at about 38 bytes per unique skinned corpse.

### Changed
- `tests/support/wowclient.lua` freezes a frame's level at birth (parent level + 1), as the client does, instead of re-deriving it from the frame's current parent. Re-deriving silently repaired every reparent — the class of defect where a body moved into a window keeps the level it was born with. A NAMED frame also becomes a global, as it does in the client, so the model can see a module that reaches its own frame through `_G["StatForgeMainFrame"]`.
- Herb gathering history is now capped per map without wiping a player's totals. `NodeTrailDB.herbs.maps` still stores raw picks (position, time, items) in the same shape, but only the newest 2,000 per map are kept — the bound the audit recommended, and well above the 40 stops a density route already uses. Lifetime pick counts (`total` and per-map) and the personal drop-rate stats the tooltip shows are stored in aggregates and are never evicted. When a raw pick is trimmed it is folded into a compact, never-evicted per-map hotspot grid (`herbs.hotspots[mapID][cell] = {n, nodes, last}`, 2% map-width cells, bounded to 50×50 cells and 32 node keys per cell) so a later "Find a resource" feature can query `NT.Hotspots(mapID, nodeFilter)`. Density routes still see only the newest 2,000 raw picks; they do not yet read the hotspot cells. An existing schema 1 save is migrated in place once: aggregates are computed from every raw record still in the file, trimmed picks seed the hotspot grid, a per-map folded marker (`aggT` / `hsT` / `n`) is written so a downgrade that re-attaches raw picks cannot double-count or drop history on the next upgrade, the schema marker is stamped, and only then are oversized lists replaced. A crash before the stamp retries from the intact raw lists; a second load does not re-seed from the trimmed ones. A newer numeric schema is never downgraded. A non-numeric schema is treated as unknown and left alone.
- Touchstone order-only verdicts are more cautious: an item is an Upgrade only when it is equal or better on every ranked Wowhead stat and better on at least one. A gain on a higher-ranked stat with a loss on a later ranked stat is now a Trade-off (for example Trophy Belt +5 Intellect vs Stormbringer Belt +5 Strength / +2 Stamina). A loss on the first differing ranked stat is still a Downgrade. Unranked stats such as Spirit, or Armor on non-tank specs, still do not decide. Ranked equality uses the named WEIGHT_EPSILON floor so float noise cannot mint an Upgrade. The tooltip keeps the deciding tier and names both sides of a Trade-off.
- Herb and skinning routes are drawn as a continuous stroke with a dark outline, direction chevrons, and start/end (or loop) markers, instead of a dotted stair-step. Defaults are teal for herbs (the pack's Touchstone accent) and rust for skinning; a steel colour is reserved for mining if that route type is added later. Smoothing is light and keeps every stop on its node. An existing save still holding the old white default is migrated to teal once; any other stored path colour is left alone. The options panel notes the colour legend next to the route toggles.

### Fixed

- **The transparent box around the window is gone, the hosted body draws no frame of its own, and the options panel is shown only on its own tab** (card t_07f778ca, part A — the owner's in-game report: *"a transparent box outline surrounds the window, larger than the window on every side, most visible above the title bar"*).
  - **The outline was a backdrop-inset class error, not a layout slip.** A backdrop's `insets` exist to leave room for border art: the background is painted that far inside the frame. A flat `WHITE8X8` fill given the panel insets (8px) therefore stopped 8px short of every edge, while the window's 1px hairline was drawn at the TRUE 960x640 edge — an 8px transparent ring between fill and border, widest above the title bar because the band's fill was inset from the top edge too. It could not show on `65b9dd9`, whose frame edge was 32px of dialog art that covered the margin. `MightiePack/Theme.lua` now has one constructor for flat fills — `T.Fill(parent, colourToken, opts)` / `T.FillBackdrop(frame, …)` — which sets `insets = {0,0,0,0}` and no edge; the window fill, the title band and the summary strip use it. A non-zero inset survives ONLY where a `edgeFile` is also set, where it must be no larger than the edge art (`T.inset.edge`, the 1px hairline). `T.Panel` now delegates to `T.Fill`, so a panel cannot re-introduce the ring.
  - **The harness now fails if any flat fill is inset.** `tests/window_fill_inset_spec.lua` walks every backdrop the pack creates — flat fills must have all-zero insets on all four sides, and a fill inside border art must reach the art's inner edge — and it has teeth: it installs an 8px-inset flat fill and a 8px-inset-under-1px-border fill and requires the checker to NAME each. It also pins the hosted body and the options panel (below).
  - **One window, one frame.** The hosted Touchstone body arrived with its own bordered backdrop, so a second, nested box was drawn inside the window — the box the owner saw on Pack Settings. `Window.AttachTouchstone` now strips the body's edge and makes its fill transparent when hosting it, keeping the backdrop table (its rows still paint on it). `tests/window_fill_inset_spec.lua` pins `edgeFile == nil` and a zero-alpha fill while hosted.
  - **The options panel was shown for the whole session.** `MightiePackOptionsPanel` is created and (in the client) BORN SHOWN, so a `DIALOG` frame sat over the UIParent painting nothing — verified in the harness sitting over the Touchstone body. It is now hidden at creation, shown by the two surfaces that own it (Blizzard's Settings canvas when the player opens AddOns > MightiePack, and this window's Pack Settings tab on every activation), and hidden again by `Window.SelectTab` the moment another tab is selected — and only when the window actually owns it, so a player reading the AddOns page keeps it. `tests/window_tabs_spec.lua` and `tests/window_fill_inset_spec.lua` pin "shown iff Pack Settings is active", and `tests/window_settings_build_spec.lua`'s "born shown" premise is inverted with it (OnShow now really does fire on the first activation, so the build-count legs assert the ACTIVATION path on activations #2 and #3 instead).
- Touchstone's list rows and its Settings stack no longer overprint. Both were content-versus-fixed-pixel assumptions older than the unified window; with the body finally readable they showed through — the owner's 2026-11-14 retest of `7e300c3`, "the wording in the Upgrades panel, Log, and Settings, are bunched up and hard to read".
  - **Upgrades and Log rows (item A).** A row's height is now its own measured content and the next row starts at the previous row's bottom, so a reason that wraps to three lines GROWS its row instead of printing over the next item's name. The card's decision, applied to both lists: variable height, not a clamped reason — a verdict reason ("eligibility unconfirmed (fail-closed): …") is the product, and clamping it hides the sentence the advisor exists to say. `ROW_H` (34 Upgrades, 30 Log) survives as a FLOOR, so a one-line row keeps the height it always had; the row's cells are anchored to the row's TOP instead of its centre, which is what makes the bottom measurable. The page is now the run of rows that FITS the viewport, measured the same way, instead of a fixed 12 / 13 rows — once the pitch varies, a fixed count either clips the last row or draws the extra rows outside the panel, and nothing in this window clips a child to its parent. Both tabs run the same two helpers (`SF.PageRows`, `SF.StackRow` in the vendored `UI.lua`, through `tools/touchstone-patches/`), so they cannot drift apart.
  - **Settings (item B).** The stack is a FLOW: every block is anchored under the block above it at that block's measured height, and no absolute y offset survives (`-24/-60/-94/-135/-152/-203/-258/-293/-309` are gone). The About/help block used to hang off the content frame's BOTTOM edge, which is a bet on the body's height: tuned for the standalone 515-unit body, it climbed 74 units into Role/Class inside the unified window's 441-unit body (measured on the owner's screenshot: the panel's interior spans 661 px at 1.5 px per unit) and printed the paragraph over `Role`, `Class: …` and the role note. The tab is re-flowed after every text change (`syncShown` can turn the class line into two lines), a hidden block takes no room at all (the role row is hidden for a class with one stat order), and the content is taller than the body at every size this window has had (≈593 units of measured content against 441), so the flow lives on a wheel-scrolled content frame rather than its tail being drawn outside the panel — the wheel moves the stack, it does not rescale anything (the scale slider and `/ts scale` remain the only scale controls, card t_75261b9a).
  - **The harness could not have seen either.** `tests/support/wowclient.lua` answered ONE line for every FontString, which is exactly the assumption the tabs were making. It now measures a font string the way the client does — explicit `\n` breaks a line and a string with a width wraps at that width — and a label with no explicit width now reports its own width instead of zero, without which every overlap check against a plain heading was vacuous (`About` vs `Role` read as "no overlap" on the head this card fixes, with the paragraph sitting on top of it). It also records `SetClipsChildren` and passes extra arguments to a script, so a wheel delta is part of what a spec can exercise. `tests/window_list_rows_spec.lua` renders the real Upgrades and Log tabs and asserts, for both, that the row contains its reason (row bottom ≥ reason bottom), that the next row's top is at or below the row above's bottom and overlaps nothing, that a three-line row is taller than a one-line row, and that the page is what fits and is maximal — at the standalone 515-unit body AND at the unified window's 441. `tests/window_settings_flow_spec.lua` asserts that no two blocks overlap, that `Role` and `Class:` do not (and that Class is below Role), that the About block and its Tip line collide with nothing, that every block's offset from the top is identical at 441 and 515, and that the scroll range is exactly the content over the viewport and ends with the content's bottom on the viewport's. Both are RED on `7e300c3`.
- Touchstone's inner controls were dead inside the unified window: the hosted module's own `Upgrades / Log / Settings` strip and its panel buttons did not respond, while the four outer tabs did. This is the same strata rule read for the mouse instead of the brush. Mouse hit-testing orders by strata, then level — exactly like painting — and `Window.lua` set `EnableMouse(true)` on the window frame, which carries `DIALOG`, while the reparented Touchstone body keeps `MEDIUM`. The chrome frame therefore outranked the body for input and took every click over it; the body's controls were present, wired and correct, and never reached. The window frame is now `EnableMouse(false)`, and the `MightiePackWindowBackground` fill — the lowest layer, `BACKGROUND` — is `EnableMouse(true)`, which is where "empty window area must not click through to the camera" now lives: content (`MEDIUM`) and chrome (`DIALOG`) win the hit test over it, so it only ever catches the clicks that land on nothing. Nothing is lost by turning the window frame's mouse off: dragging is the title bar's own `bar:EnableMouse(true)` + `RegisterForDrag`, and the tab row, close button and hosts are their own frames. Raising the body above `DIALOG` instead would put it over the title bar, the tab row and the close button, which is the defect the reparent guard exists to prevent. `tests/window_inner_input_spec.lua` measures the client's own `GetMouseFocus()` at the centre of each inner tab, of a panel button on two different inner tabs, of each of the four outer tabs, and of two points in empty window area; it is RED at `cb358e1`, naming `MightiePackWindow` as the frame that took every inner click, and it installs a deliberate mouse-enabled `DIALOG` cover over an inner tab to prove the detector names an offender. `tests/window_strata_spec.lua`'s "the fill is NOT mouse-enabled" structural leg is replaced by its converse plus the behavioural checks that still have teeth (the fill does not own the mouse over the body or over any outer tab, and the window's chrome frame does not take clicks at all).
- The Touchstone tab rendered at a fraction of its neighbours' brightness inside the unified window while every frame alpha read 1.00. The window painted its own opaque fill on the frame that also carries `DIALOG` strata, and the reparented Touchstone body keeps its `MEDIUM` strata, so strata beat frame level outright and the fill drew over the whole body — header, inner strip and item list, uniformly — while the native tabs (children of the window, in `DIALOG`) stayed bright. Measured in game: `TS MEDIUM` against `WIN DIALOG`, all alphas 1.00. The fill now lives on its own `MightiePackWindowBackground` frame at `BACKGROUND` strata, `SetAllPoints` the window, and a frame level at or below the window's; the window frame keeps only its border. The ordering is now structure — fill (BACKGROUND) < content (MEDIUM) < chrome (DIALOG) — so any future body reparented at MEDIUM is correct without its own strata hack. (Which layer owns the MOUSE was settled separately, in the inner-controls fix below: the fill, being the lowest layer, is the frame that catches empty-space clicks.) `tests/support/wowclient.lua` now honours an explicit strata as written (it used to clamp a child up to its parent's, which silently repaired exactly this reparent: that is why a level-only model shipped the defect) and compares strata against the new parent at the moment of the move (`C.StrataCover`, `C.ZOrderHazards`, `C.reparentHazards`). `tests/window_strata_spec.lua` pins the order, the empty hazard set, and proves the model names a MEDIUM frame moved under a DIALOG parent's fill — then names it again when the fill is put back on the chrome frame.
- The Pack Settings tab builds its rows on every activation. The rows exist only after `syncCheckboxes()` + `syncRecipesBlock()` + `relayoutLowerSections()`, and that build was attached to the panel's `OnShow` alone — which can never fire from opening the tab, because a frame created by `CreateFrame` is BORN SHOWN, so the birth `OnShow` is already spent and `Show()` on an already-shown frame fires nothing. Measured against the real `Window.lua`: **0 builds across 3 activations**. The build now has one named path, `pkg.SyncOptionsRows`, called from the panel's `OnShow` and from the tab's own activation in `W.AttachSettings`, and `AttachSettings` shows the panel on every activation instead of returning early once it is parented (the AddOns ▸ MightiePack canvas hides the panel when the player leaves it, and the early return left the tab blank for the rest of the session).
- The window and the Bug report popup were see-through over live terrain. `bgFile = Interface\DialogFrame\UI-DialogBox-Background` does not resolve on this client, so the fill painted nothing while the `edgeFile` still drew — a thin border around the game world. Both call sites now use `Interface\Buttons\WHITE8X8`, which the owner proved resolves there; `SetBackdropColor` still tints it, so `COLOR.bg` continues to decide the colour. The two `WHITE8x8` (lowercase) paths inside the vendored Touchstone module are untouched: they are a suspicion, not a proven defect.
- The four outer tab buttons are drawn as buttons and cannot be covered. They were template-less `Button`s — no backdrop, no normal/pushed/highlight texture — so the row read as plain text, and `paintTabs` could only recolour the label. Each button now carries a `BackdropTemplate` plate with a hover tint, and a frame level five above its strip, so no frame the window creates (the hosts, the title bar, anything added later) can draw over the row and take its clicks.
- A spec that invokes a callback is not a test of the input path. `tests/window_tab_clicks_spec.lua` fires each tab button's own `GetScript("OnClick")` and requires the resulting body to be visible; it also asserts that the frame the client would hand the click to at each button's centre is the button, and that no mouse-enabled frame drawing above a button overlaps its rect — with a deliberate cover frame installed to prove the check names an offender rather than passing because it found nothing. `tests/window_settings_build_spec.lua` pins the build: three activations, three builds, and a hidden panel coming back. `window_tabs_spec`'s fake client now fires `OnShow`/`OnHide` only on an own-flag transition, and `gear_for_spec` no longer invokes the panel's `OnShow` script by hand — the pattern that kept the dead build green.
- A herb pick recorded after the clock goes backwards (`t` older than the per-map `aggT` watermark) is now folded into `mapTotals` and the personal drop-rate stats. Historical picks below the watermark are still skipped, a second load does not double-count, and `hsFolded` / `aggFolded` idempotency is unchanged. `RecordHerb` already counted those picks in the session; the load path now catches appends that had not yet reached the totals. For the `t == aggT` / `aggTN` gate, only marks on records with `t >= aggT` (or untimed) count toward `anyMarked`, so a leftover stamp on a trailing rollback pick cannot disable the skip and double-count history at the watermark. The same reached-watermark rule is used when backfilling a pre-#29 or `noTN`-only save, so a trailing uncounted `t < aggT` pick is not stamped and still reaches the totals.
- The capped-window check in Touchstone's order-only verdict (Hit, Expertise, and other cap tiers) uses the same `ranksAsDifferent` WEIGHT_EPSILON floor as the other ranked tiers, so a rating crumb cannot mint an Upgrade. `tiebreakTotal` uses that same floor instead of an exact `~= 0` comparison.
- Route-line leftovers after PR #27: the contain clip tests now drive `decorClip` itself (including the SQUARE and CORNER insets); decoration clip pads are per kind, and a start/end or loop marker uses half of (`core` + `DECOR_RIM`) so it is not dropped by the larger chevron-arm pad; `_viewAuxHooked` is set only after the canvas OnSizeChanged hook is installed successfully, so a nil or failed canvas can be retried; `numberMethod` drops a value `canaccessvalue` rejects, matching `readPoint`.
- Herb aggregate and hotspot folds no longer drop a second pick from the same second. Aggregates key off `aggT` / `aggTN` for kept records (a mid-loop crash stamp `aggFolded` is cleared once the pass finishes, so a full map does not keep a mark on every raw pick, about 30 KB or 15 bytes per record for 2,000 records). Historical picks with `t < aggT` are skipped; `anyMarked` only gates the `t == aggT` `aggTN` skip, so a same-second sibling is not swallowed after a crash and an unmarked older pick is not re-counted. Only marks on records with `t >= aggT` (or untimed) count toward that gate. A trailing clock-rollback append that is not yet in `mapTotals` is still applied. A schema-2 save from before this change (`aggT` set, no `aggTN` or marks, or a `noTN`-only marker with `aggT` still 0) is backfilled without re-applying totals and without stamping a trailing uncounted rollback pick. A downgrade that re-attaches unmarked picks still skips timestamps below the watermark; at the watermark only the stored `aggTN` / `hsTN` count is treated as already folded.
- A record carrying no `t` no longer counts toward `anyAggFolded`: an untimed crash stamp says nothing about the history cap, and treating it as beyond the cap disabled the pre-#29 backfill so a three-pick save came back as five. Re-appending an already-counted older pick after the watermark is idempotent too: the fold skips a pick whose `(t, x, y)` is already above it in list order (the front re-attach's rule, applied to the append), while a genuinely new clock-rollback pick still reaches the totals. In Touchstone's `Verdict.lua`, `tiebreakTotal` now calls `Verdict.ranksAsDifferent` instead of carrying its own copy of the epsilon comparison, so the ranked comparator and the tiebreaker cannot disagree about a crumb inside `WEIGHT_EPSILON` (changed through `tools/touchstone-patches/ChestAdvisor__Verdict.lua.patch` only).
- `NT.Hotspots` returns a copy of each cell's `nodes` table, so a caller cannot mutate the store. A pick folded into the herb hotspot grid is marked `hsFolded` on the record itself, so a crash mid-loop, a second live trim of new untimed picks, or two evicted picks that share a timestamp cannot skip or double-count (idempotency does not use `noTN` or compare `t` to `hsT` on the first pass). `hsT` remains only as a fallback for a downgrade that re-attaches the trimmed prefix without the mark. `HerbCellKey` recognises a client SECRET coordinate and reaches `tonumber` only through `pcall`.
- A mid-seed crash during the skinning schema 1→2 upgrade could leave `skinContribution` stamps on records and under-count per-item totals on retry. Seeding now clears those stamps first, then rebuilds the totals, so a retry cannot under-seed.
- Chevrons and start/end markers are hidden when a route cannot be drawn (the same `MarkIdle` path the stroke drawer already used), instead of remaining on the map. The minimap no longer draws decorations across an unprojected vertex, including a missing first or last point (those ends are never treated as a closed loop, and start/end markers sit on the first and last usable vertices). Decorations and leftover pool regions are clipped to the minimap, so they cannot paint over the rest of the UI. It skips rebuilding a projection when the route, zoom, rotation, position, minimap shape, instance, colour, and width have not changed, and rebuilds when any of those change. The world-map overlay redraws when the canvas scale or pan changes, so a zoom or scroll cannot leave the route stuck to the window. A diagonal stroke prefers a proved SetRotation primitive as the confirmed default (texcoord is only used when `/nt linetest use texcoord` pins it), and otherwise uses a heavier-overlapping dot chain; `/nt linetest` measures which method this client keeps. Chevrons and start/end/loop markers use the same `Interface/Buttons/WHITE8X8` + SetVertexColor path and the same OVERLAY sublevels (rim 6, core 7) as the rotate stroke, because a core at sublevel 8 is outside the client's -8..7 range and was dropped under the black rim. Chevrons are a rust V of two short ticks with no rim; start/end/loop markers are a light cream square at half the previous size (3.5 screen px, loop 4.5) with a 1-screen-px dark rim (at least one pixel larger than the core after snap). A saved path colour of `{1,1,1}` with no alpha is treated as the old white default and migrated to teal; leftover green fallbacks for the skinning route now use rust.
- Route-line follow-ups after PR #26: the cream marker rim is 1 screen px so it stays visible after pixel snap; ClipItems and the world-map window clip test a chevron by its arm extent, not only its centre; SetClipsChildren on the minimap host is used only when the client exposes it; LineProof only marks CreateLine as taken when the PROBE_SPAN endpoints round-trip; `/nt linetest` invalidates the style drawers as well as the stroke drawers; `_viewHooked` is set only after the ScrollContainer hooks are actually installed; `numberMethod` drops a result `issecretvalue` flags. Minimap decorations use a containing clip (a chevron whose arm would cross the ROUND inset is dropped) so they cannot paint into the square host's corners.
- README Layout now lists `CHANGELOG.md` and `LICENSE` as shipping in the zip (they were wrongly called repo-only). `/nt help` documents `/nt ttdiag` and `/nt navwalk ...|clear`. The skinning default-on comment in `Config.lua` matches the 0.3.4 changelog: offs set before 0.3.4 are turned back on once. `pkg.PackVersion()`'s comment matches GetAddOnMeta (the C_AddOns path returns `dev` for a source token; the legacy path returns the raw token). Touchstone sync patches require a unique context match per hunk and fail if a patch applies zero hunks.

### Changed
- The Touchstone window header shows the pack version from the TOC, not Touchstone's upstream module version. The module version remains on the Settings About line and in diagnostic output.
- Pack options no longer show a raw Alchemy scan error under Alchemy Recipes. The line now reads "Alchemy scan isn't available on this client yet"; `/nt recipediag` and the Scan-now chat line still carry the technical text.
- README slash table covers `/mp` (including `bug`, `idea`, and `skindiag` / `skindiag copy`), the `/nt` family, and the Touchstone family (`/touchstone`, `/ts`, `/sf`, `/up`, and aliases). Diagnostic commands are marked as such. Layout and Tests are regenerated from the tree. `HANDOFF.md` is archived under `docs/archive/`.
- CI pins Lua 5.1 and LuaRocks (leafo actions by SHA), caches luacheck, and times out a stalled toolchain install separately from lint.

### Fixed
- The vendored Touchstone secret-values guard (and other NodeTrail-local Touchstone edits) is reproduced by an anchored post-copy patch in `tools/sync_touchstone.py`, so a re-sync cannot silently drop the ChestAdvisor crash fix.
- `pkg.version` is no longer a hardcoded `"0.3.0"`. The pack version is read from the TOC via `pkg.PackVersion()` (nil-safe).
- The Touchstone Settings "Reset to defaults" description wraps within the frame instead of running off the right edge.

## [0.3.5-beta] - 2026-11-11

### Fixed
- Skinning a pack more than 10 seconds after the kills, when the skin loot window has no loot-source GUID (common on this client — corpse windows already fell back to `UNIT_DIED`), now marks those corpses skinned. A GUID-less window may be attributed to the dead target only within a short bound after `UNIT_SPELLCAST_SUCCEEDED` (`TARGET_ATTRIB_WINDOW`, 3s starting value, to be live-measured), and only while that target is still the cast's corpse if known. The pending pin's GUID is never invented onto a GUID-less window, and target-change or an unclaimed `LOOT_CLOSED` clears that attribution, so a later herb, chest, or fishing window cannot be filed as skin loot. Live on v0.3.4-beta: 11 beasts killed and skinned on a map, the tooltip said `kills seen: 11 · skinned: 0` with no materials, and `/nt skinroute` said `0 of 8 skinned corpses` because no ring record had `skinned = true`.
- Skinning spell detection includes classic ranks `8613`, `8617`, `8618`, `10768` and Forever 1.60.1.70532 IDs `1240952`, `1240963`, `1240974`, `1240987`. The 4th `UNIT_SPELLCAST_*` argument on this client is a CastBar frame name and is not required to contain "skin".
- ChestAdvisor no longer errors when the Forever client returns a secret number from combat-stat APIs (`GetHitModifier`, `GetSpellHitModifier`, `GetCombatRatingBonus`, `GetExpertisePercent`, `UnitDefense`, `UnitAttackBothHands`). Those values still have type `number`, so adding them in `Verdict.playerHitPercent` raised `attempt to perform arithmetic on a secret number value (execution tainted by 'MightiePack')` — live, while opening the character sheet (`ChestAdvisor.scan` from the paper-doll refresh). Secret returns are now skipped (the cap is treated as unreadable) and a scan requested in combat is deferred until `PLAYER_REGEN_ENABLED`, checking `UnitAffectingCombat` as well as `InCombatLockdown`.

### Changed
- The beast tooltip no longer prints `kills seen`. It shows `skinned: N` and the top 4 skin materials for that creature as `Name xN`, using the name stored at loot time, with fallback `item <id>`. Kills remain in `/mp skindiag` and the saved totals.

### Added
- `/mp skindiag copy` and a **Copy skinning diagnostics** button next to Skinning (experimental) open a compact dump (header, counts/accounting, last ~20 steps) in the same copyable popup as the bug report, so it can be Ctrl+A / Ctrl+C pasted into Discord. The popup path does not print the dump to chat. It still opens when the collector is off and says so in the text.

## [0.3.4-beta] - 2026-11-11

### Changed
- The skinning recorder is on by default: a fresh install records from the first corpse with no setup. A one-time migration switches the previous default on for an existing install, and an explicit off — un-ticking Skinning (experimental) in settings or `/nt skin off` — is stored as the player's own choice (`NodeTrailDB.skinning.skinUserSet`), so it survives `/reload` and later updates and the migration never overrides it. `/nt skin status` reports the current state. Correction: that last claim is only true for offs recorded on 0.3.4 or later, when `skinUserSet` exists. An explicit off set under 0.3.3 or earlier is indistinguishable from a player who never touched the setting, so the one-time migration turns those older offs back on once.

### Fixed
- Skinning counts every skin once again, whichever way the recorder saw it. A successful skin is normally reported as a cast with no corpse pinned to it followed by the skin loot window, and only the pinned path incremented the per-creature total — so the window marked the corpse skinned (its items were recorded and its loot was correct) while the skinned count the beast panel prints stayed behind. Live: 5 Plainstriders skinned, the panel said `kills seen: 18 · skinned: 3`. The window now counts the corpse it marks, and a corpse already counted — by the cast path, by a re-opened window, or by the schema 1 → 2 seeding — is never counted twice. A skin window with no successful cast behind it still marks and counts nothing.
- Skinning now counts a skin even when the corpse had no loot, and the skin loot attaches to the corpse that was actually skinned. A corpse with nothing in it produces a `LOOT_OPENED`/`LOOT_CLOSED` pair in the same instant, and the recorder used to treat that empty window as "the corpse the player just looted" — so the cast was pinned to the empty corpse and the real skin window was filed as ordinary corpse loot. The corpse you skinned was never marked skinned, which also kept it out of the skinning farming circles. A real run that reported `kills=8 corpse-windows=3 skin-windows=1 skin-casts=2 | lost casts=1` now reports `lost casts=0` with the skinned corpse carrying its own skin items.
- The skinning tooltip no longer forgets a creature once 100 newer corpses land behind it. Kills, skinned count and skinning item counts are kept per creature id and never evicted, so a beast you have skinned dozens of times shows its totals instead of `no observations here yet`; the 100-record window is now only the source of the farming-circle positions. An existing save is upgraded in place on the next load — its totals are seeded from the corpses it still holds, every record is kept, and the upgrade happens exactly once.

## [0.3.3-beta] - 2026-11-11

### Added
- Touchstone can score and gate gear for a chosen spec (`/up spec`, and a Gear for picker under Touchstone in settings) even when you are talented into a different one. Auto still follows your current talents. A spec without a sourced profile would stay silent (`no sourced weights for <spec> yet`) rather than guessing another pack.
- Wowhead is the sole source for every shipped Touchstone spec. All 28 Forever specs (including Feral Cat) use the published stat-priority list as an order-only, cap-aware profile: tiers are compared in published order, the first differing tier decides, and there are no invented numeric weights. Per-spec caps come from each page (for example melee hit is 8% for Arms / Rogue / Feral Cat / Enhancement and 9% for Fury / Retribution / Hunter; Rogue then has a second Hit cap at 17% for poisons). When the client can be read, gains past a cap do not count and losses that drop below a cap do; otherwise the verdict says cap status unknown and still ranks the stat. Each profile records its Wowhead URL and the page's updated date (pages fetched 2026-11-11). The lists live in `data/wowhead_stat_priorities.json`; `tools/gen_wowhead_priorities.py` regenerates the Lua tables, so an update is a data change.
- Tank defaults follow Wowhead's published variants: Protection Warrior and Protection Paladin use the Balanced list, and Feral Bear (which has no Balanced list) uses Defensive. The Gear for picker also exposes Defensive and Offensive as `Protection (Balanced)` / `Protection (Defensive)` / `Protection (Offensive)` and `Feral (Bear, Defensive)` / `Feral (Bear, Offensive)`.
- Enhancement keeps Wowhead's published order as written, with no extra tiers. Its verdicts append a caveat — `Wowhead list predates the Nov 10 Mental Dexterity hotfix; Intellect may be overrated. Hit past the listed 8% melee minimum is not scored.` — from a per-profile `caveat` field (`data/wowhead_profile_caveats.json`, citing the official Forever hotfix notes). Remove that entry and regenerate when the Wowhead page is updated.
- Leveling-only tags on a list (Elemental `Strength (Only while leveling)`, Restoration Shaman `Spell Damage (Only while leveling)`) apply only below level 60.

### Fixed
- Defense skill is the Classic `UnitDefense` total (`base + armorBonus`), so a 440-cap window can close and a later tier such as Armor can decide.
- Expertise is no longer converted with an unsourced rating-per-percent of 10. Forever percent tooltip text is compared directly to Wowhead's 6.5% / 14% caps; a rating-only line reports cap status unknown.
- Caster 17% spell-hit caps read `GetSpellHitModifier` (and spell hit rating), not melee hit chance. Expertise current is only taken from APIs that return a percent (`GetExpertisePercent` or `GetCombatRatingBonus`). Weapon skill is read as a skill total (`UnitAttackBothHands`), not `GetCombatRating(CR_WEAPON_SKILL)`.
- Enhancement follows Wowhead's numbered list exactly: hit past the listed 8% melee minimum is not scored, and that is noted in the caveat. The Mental Dexterity caveat cites the official Forever hotfix notes (`https://news.blizzard.com/en-us/article/24315281/wow-forever-hotfixes-november-10-2026`).
- `/up spec` with no argument names a recorded `/up role` when Auto is in effect (precedence is chosen spec > `/up role` > talents). `/up reset` also clears a chosen Gear-for spec (back to Auto) and does not clear `/up role` or the log.
- Arcane and Fire Mage Hit caps are scored as spell hit. `hitKind` is taken from the spec profile family (every Hit tier on a spell profile is spell), not from caps-map keywords, so a 17% cap that mentions Arcane Focus or Precision uses `GetSpellHitModifier`.
- Combat-rating reads no longer invent a `CR_*` index when the client does not expose one (`CR_EXPERTISE`, `CR_HIT_MELEE`, and any other guessed `CR_*` fallback).
- Mixed percent-vs-rating Expertise is a trade-off with cap status unknown, not a comparison that treats the missing percent as 0.
- Dual-wield weapon skill uses the lower of the two hands from `UnitAttackBothHands` only when an off-hand weapon is equipped (`OffhandHasWeapon`, or slot 17 as `INVTYPE_WEAPON` / `INVTYPE_WEAPONOFFHAND`). The unarmed skill Classic reports in the off-hand slots for a two-hander or a shield is ignored.
- An item that has both percent Expertise text and `ITEM_MOD_EXPERTISE_RATING` uses the percent only.
- Expertise percent text matches Forever item wording (`Reduces the chance for your attacks to be dodged or parried by N%`).

## [0.3.2-beta] - 2026-11-11

### Added
- `/mp idea` (also `/mpack idea`, and a Suggest an idea button next to Report a bug) opens a movable popup with a pre-filled, already-selected idea to copy into #mightiepack-ideas. Addon version, client version, and an Area line (NodeTrail / Touchstone / Skinning / General, or a single area if given as `/mp idea nodetrail`; only the first word after `idea` is used) are filled in; character names, realms, class, level, zone, and Lua errors are left out. WoW cannot write the clipboard, so the player presses Ctrl+C.

### Fixed
- The Report a bug / Suggest an idea popup now shows the pre-filled text in a typable, selectable EditBox (a font is applied, the box has a real size, and the frame is toplevel above the Options window) and has a single Close button.
- The MightiePack options page uses a vertical flow so the skinning-circle status no longer overlaps its checkbox, Alchemy's Scan now sits under its status, and Feedback has Report a bug and Suggest an idea side by side.
- The skinning tooltip no longer hides known skin/leather details when the unit is not a Beast (for example Cursed Darkhound, a Demon). Known records are shown regardless of creature type; the empty "no observations" hint stays Beast-only when we have no data for that NPC.

## [0.3.1-beta] - 2026-11-11

### Added
- `/mp bug` (also `/mpack bug`, and a Report a bug button) opens a movable popup with a pre-filled, already-selected report to copy into #mightiepack-bugs. Addon version, client version, enabled modules, class and level, zone/map, and the last MightiePack Lua error are filled in; character names and realms are left out. WoW cannot write the clipboard, so the player presses Ctrl+C.

## [0.3.0-beta]

### Added
- Skinning farming circles: closed routes built from the character's own recorded
  skins, per zone, drawn on the world map and the minimap, shown only once a zone
  has skinning data and only to a character with Skinning.
- Herb tooltip drop rates and pick counts per node.
- Touchstone gear advice inside the pack: a two-tier verdict where Strength,
  Spell Power, Agility and Intellect decide, and Armor and Stamina break ties only.

### Changed
- The world-map route is parented to `WorldMapFrame` and projected onto the visible
  map rect; children of the map canvas are not composited on this client, which is
  why the route used to be invisible.
- The minimap route is drawn from the zone's real yard scale (measured at three
  points in the Barrens) instead of a fixed map fraction.
- The waypoint arrow is off by default and a stored "on" from an earlier build is
  migrated off once.
- Auto-refresh re-plans every 5 gathers.

### Fixed
- Tooltip panels no longer advertise Alchemy recipes the character cannot make; the
  recipe-uses line is parked behind a default-off switch until the client's recipe
  API can be trusted again.
- Beast tooltip shows skinning yields only.
- Toasts no longer outlive their intended lifetime.

## [0.2.0]
- NodeTrail herb routing, map and minimap overlays, recorder.
