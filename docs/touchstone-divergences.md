# Touchstone: where the pack's copy diverges from the pin

The vendored Touchstone under `MightiePack/Modules/Touchstone/` is generated from a
named StatForge commit (`SOURCE_REF` in `tools/sync_touchstone.py`). Four of the
sixteen files are that commit's blobs, byte for byte. Twelve carry a patch, and every
patch names its reason in its own header.

**A file that differs from the pin is not a divergence. It is a failed copy check.**
This document records *behaviour* that differs on purpose — the things a reader of the
pin would answer differently — and the places where a seam exists but cannot carry
what the pack does. A patched file with no entry here means its patch carries the
pack's own product surface (the registry, the row model, the ledger drawing, the
Settings flow), which is additive and answers nothing differently.

The mechanism that keeps this honest is `tools/sync_touchstone.py --verify-shipped`:
it hashes the four pristine files against the pin's blobs (`COPY:`) and reverses each
of the twelve patches back to the pin's blob (`PATCH:`). Both messages name the file
and the patch, and both run in CI on every pull request.

---

## 1. The equal-dps melee tier — **permanent, by owner decision (2026-11-17)**

**What differs.** On a weapon pair whose weapon damage per second is EQUAL, the pack
lets the spec's weighted profile decide the Step 1 verdict and quotes the tier that
decided it. Upstream does not: at the pin, no weight decides a Step 1 verdict
(Contract Y), and the pair returns the order's own answer.

| pair | StatForge `eebfba4` | MightiePack |
|---|---|---|
| `+12 Weapon Skill` vs the equipped weapon, at equal dps, Retribution | `UNKNOWN` — *"cannot classify: 12 Weapon Skill (the weapons tie on damage per second, but that line could not be placed; on the hovered item)"* | `UPGRADE` — decided by the Weapon Skill tier |

Measured, not remembered: the left column is the pin's own `Verdict.compareWeapon` on
that pair (Constants + Weights + Verdict from `eebfba4`, no pack code loaded), the
right column is the pack's `ChestAdvisor/Verdict.lua` on the same two line sets. The
fixture is `tests/touchstone_reader_pin_spec.lua` leg 6 (`SKILL_CAND` / `SKILL_WORN`),
which asserts the pack's answer.

**Why it is deliberate, not stale.** The pack's shipped verdict engine is the
weighted/order-profile layer (1,732 lines in `ChestAdvisor__Verdict.lua.patch`, the
pack's own code). Upstream retired that model on purpose and replaced it with the
order-decides cascade plus Step 3's arbitration. The pack has not followed, and that
is a decision: two copies must not answer the same pair differently *inside one
client*, so the module's own answer is the one this pack ships. The owner ruled the
divergence permanent on 2026-11-17.

**Where it lives.** `ChestAdvisor__Verdict.lua.patch` — the `Verdict.weightedVerdict`
block and the equal-dps arm of `Verdict.evaluate`. The fixture that pins it is
`tests/touchstone_weights_spec.lua` (the live case: `+12 Weapon Skill` at equal dps
is a `Downgrade`/`UPGRADE` off the weighted total, with the profile named) and
`tests/touchstone_tiebreak_spec.lua` for the tier-name wording.

**What it would take to retire.** Upstream answering the question the tier answers —
*on an equal-dps pair, does Weapon Skill decide?* — in a form the pack can call.
Until then the pack's answer stands, and this entry stays.

### 1a. The trade-off seam is CALLED from that replacement region — **carried, as upstream calls it**

**What differs.** Nothing, any more — and that is the entry. Upstream's Step 3 arbitration
(`Verdict.arbitrate`, gated on `Arbitration.ENABLED` and on a `trade_off` state with totals
present) is reached from the pack's `Verdict.evaluate` exactly as it is from upstream's, and the
row it produces carries the model's table (`row.arbitration`), its token and its sentence.

**Why it was missing, and what to look for.** The weighted layer replaces upstream's gate-9
region **whole** (card `t_3a744b4a`). The first cut of that replacement did not carry the
arbitration call across with it: the definition of `Verdict.arbitrate` stayed in the file, its
one caller vanished, and the old side of the hunk still ended `return allowedV, allowedR` while
the new side ended without it. That is an **omission in the replacement region, not anchor
drift** — which is exactly why nothing complained: the patch applied, the digest matched, the
suite ran. A later re-pin then brought `Arbitration.ENABLED = true` in a pristine file, and the
pack would have shipped a seam that was ON in a file nobody reads.

The guard is `Verdict.arbitrate(` occurring **twice** in the shipped file — the definition and
the call — plus `tests/touchstone_shipped_seam_spec.lua`, which drives a real
`ChestAdvisor.scan()` through the vendored tree and fails if a row does not come out arbitrated.
A re-cut of the region must carry the call again; the patch header in
`tools/touchstone-patches/ChestAdvisor__Verdict.lua.patch` says so at the top of the file.

**The one pack-side shape.** Upstream returns the model's table as `evaluate`'s third value.
The pack's third value is the weighted record (`total`, `profile`, `decidedBy`, …), so the
model's table rides **on** it (`d.arbitration`) and `ChestAdvisor.lua` publishes that as
`row.arbitration` — for the bag row and the quest-reward row alike. The tooltip asks the
arbitration first and the weighted line second, so the model's word is the one both the window's
ledger row and the tooltip headline print.

---

## 2. Seam limitations (not divergences)

These are places where an upstream seam exists but is observation-only, or where no
seam exists at all. The pack therefore keeps its own code; nothing here answers a
question differently, so nothing here is a behaviour divergence.

### `ChestAdvisor.OnToast` — observation-only

Upstream publishes `ChestAdvisor.OnToast(fn)`: a host can *observe* each toast phase
(`show`, `end`) but cannot replace the panel, its queue, its timers or its trace. The
pack needs all four — its toast is the surface its own `/up toasts` / `/up testtoast`
/ `/up toastdebug` commands drive, and its tests measure the panel's real on-screen
time — so the pack keeps its own toast block rather than half-adopting a hook that
cannot carry it.

Consequences, stated plainly:

- the pack ships its own toast code (queue, fade, countdown, trace) rather than a
  thin observer on upstream's;
- `/up toasts`, `/up testtoast` and `/up toastdebug` are the pack's commands; they
  document and drive the pack's toast;
- 114 anchor lines around those commands — the ruling's measured figure — are in
  `ChestAdvisor__ChestAdvisor.lua.patch` and cannot be absorbed by the seam as it
  stands. (The file's patch measures 1,185 added/removed lines in total; the
  registry, the engine, the fold and this toast block are what makes it the
  largest of the eleven.)

If upstream ever lets a host *own* the toast rather than observe it, this section
shrinks to the commands and the patch loses the block.

### The presentation layers — no seam, or no model

- **The measured row stack** (`UI.lua`, 46 lines): `SF.PageRows` / `SF.StackRow`.
  Upstream has no row model at all — its tabs use a fixed pitch — so a row that grows
  to a wrapped reason and a page measured to the viewport have nowhere else to live.
- **The ledger drawing and the row stacks** (`UpgradesTab.lua`, `LogTab.lua`): the
  ranked row stack, the verdict gutter, the change column, the hairline rules.
  Upstream has no ledger and no seam for one. The Upgrades row's WORD comes from the
  row (`TOOLTIP_UI.wordFor`, card `t_c8970547`), not from the stored token: upstream
  has no arbitration to name, so its ledger could only ever print the token's word.
- **The Settings flow** (`OptionsTab.lua`): `host.blocks` + `relayout`, and the About
  block's accent repaint. The window owns the layout; upstream ships no hook for it.

These are the pack's product surface. They add; they do not re-answer anything
upstream answers.

---

## 3. The disagreement log records the arbitration state — **pending**

**What differs.** A `ChestAdvisorDB.log` entry written by the pack carries one field
upstream's writer does not: `arbState`, the state the engine arbitrated that pair to
(`UPGRADE`, `NOT_UPGRADE`, `SIDEGRADE`), or nil when no model answered. Every reader of
a stored entry — the Log tab and `/up log` — asks the advisor's
`TOOLTIP_UI.entryWord`, which reads that field through `wordFor`, the same helper the
window row and the tooltip headline read (card `t_c8970547`). Upstream stores the token
only, so its log can only print the token's word.

| surface | `TRADE_OFF` + `arbState = "SIDEGRADE"` |
|---|---|
| the window's ledger row | `Sidegrade` |
| the tooltip headline | `Sidegrade — raid healing, inside the band on throughput` |
| the Log tab row | `Sidegrade` |
| `/up log` | `… Sidegrade role=… link=… reason=Raid healing: under the band either way …` |

**Why the record, and not a label.** The log is the player's evidence of what the
advisor said about the item he wore. Its `reason` field is already the ARBITRATED
sentence (the engine rewrites it before the row reaches any surface), so a log that
printed the token's word would name one entry two ways — "Trade-off" over a reason that
says "under the band either way". Labelling the column instead would have made the log
permanently apologise for a one-field gap.

**What an old entry does.** An entry written before the field existed has no `arbState`
key, and `entryWord` then answers the token's word — exactly what that entry recorded,
never a judgement re-derived from it. There is no migration step: the field is additive
and every reader tolerates its absence.
`tests/touchstone_log_entry_word_spec.lua` pins both shapes, and round-trips the old
one through a save-shaped literal unchanged.

**What it would take to retire.** Upstream recording the arbitration state in its own
log entry (and reading it back in `LogTab.lua`). Until then the pack's entry carries it.


---

## 4. `GearAPI.OnChanged` fires on a changed answer set, not only on a re-judge — **pending**

**What differs.** The pin fires the public `GearAPI.OnChanged` surface from `scan()` only
when `ChestAdvisor._engineCallsThisScan > 0` — that is, only when the comparator actually
ran. The pack fires it in one more case: the set of judged links is not the one the
previous scan left. Selling, mailing, banking or equipping an item takes it out of the
bag walk while every link still in the bags answers from the judgement memo, so the pin's
scan rebuilds a smaller verdict store with zero engine calls and says nothing. A scan
whose answer set is identical still fires **nothing**, exactly as the pin promises, and a
scan that re-judged still fires once.

| scan | engine calls | judged links | pin | pack |
|---|---|---|---|---|
| a bag refresh with nothing changed | 0 | same set | silent | silent |
| a new item looted | ≥1 | +1 | fires | fires |
| an item sold / mailed / banked | 0 | −1 | **silent** | fires |
| every judged item gone | 0 | empty | **silent** | fires |

**Why.** The card is audit K5: an open Upgrades or Log tab showed the previous scan's rows
after the bag arrows had already moved. The listener the pack adds
(`SF.WatchAdvisorChanges`, registered from `SF.EnableIntegrations`) repaints the open tab
through `SF.RefreshActiveTab` — the same entry point the tab toggle and the Log tab's own
hooks already use — so the window agrees with the arrows. A listener alone cannot cover
the shrink case: there is no event to listen to, because the pin's gate is the engine
counter and the engine did not run.

**Who else could notice.** A third-party consumer of `GearAPI.OnChanged` now receives one
call it would not have received upstream: a scan that removed a row without re-judging.
That call says "my answers changed", which is true, and every reader of the surface
(`GetGain`, `IsUpgrade`) already answers nil for a link that is no longer in the store.
No verdict, weight or mark changes.

**What it would take to retire.** Upstream firing `OnChanged` on a changed answer set
(the same comparison, at the same tail site), or the window subscribing to something
finer-grained than "the scan finished".


---

## 5. The Protection paladin weight table is repriced for the Forever client — **permanent, by owner decision (2026-12-06; repriced again 2026-12-13)**

**What differs.** `Weights.lua`'s `PALADIN.tank` table (the transferred
`presets['paladin-prot'].survival`). The pin prices a Classic-era survival shape —
Defense 1.3 on top, Dodge 1.1, Parry 0.9, and spell power, Intellect, Agility and
weapon damage all at 0. The pack prices the table for this client, where a
Protection paladin's damage and threat are almost all Holy and scale off spell
power (Consecration, Judgement, Holy Strike, Holy Shield, Seal of Fury,
Retribution Aura): Stamina 1.0, Defense 1.2, Spell Power and Holy Power 0.8,
Hit 0.8, Dodge 0.65, Parry 0.6, Block 0.5, Agility 0.35, Intellect 0.2,
Strength 0.15, Armor 0.35, weapon damage and HP5 0. Defense stands at the
published floor (ForeverUpgrades and the WoWForeverBiSList EP set print
1.2–1.74), not zeroed: Weights carries one table for all levels, and the tier
lists carry the endgame caps themselves (435 dungeon, 440 raid) as caps
rather than weights.

| question | pin | pack |
|---|---|---|
| does a Protection paladin's +spell-power piece score as a gain anywhere the pack prices? | no — SPOW and SPHOLY are 0 | yes — both 0.8, second only to Stamina |
| which word tops the tank table? | Defense (1.3) | Stamina (1.0) |
| what is the tank weapon path's dominance vocabulary? | Strength, Stamina, Hit, HP5, Defense, Dodge, Parry | Strength, Agility, Stamina, Intellect, Hit, Defense, Dodge, Parry, HolyPower, SpellPower |

**Why it is deliberate, not stale.** The Dec 13, 2026 Prot priorities review
(Wowhead's and Maxroll's Forever Protection guides lead; ForeverUpgrades and
the WoWForeverBiSList EP sets publish the numbers) found the Dec 6 table's
Defense, Hit, Dodge, Parry and Agility far below every published set, its HP5
priced by no source, and its Blizzard Nov 17 citation unable to carry any
number — the note names a direction, not a weight, so that citation is retired
on this table. Armor keeps the Dec 6 table's 0.35: the reprice's first cut
dropped it to 0.08 as inert cleanup, but the premise was wrong — the reverse
tier's B-floor gain counting spends the price — and the cut flipped the
owner's Dec 8, 2026 ruled Sash/Chain reads, so the owner's Dec 13, 2026
ruling kept 0.35. Defense takes the published floor with no rescale (pre-cap
crit immunity is a binary threshold — Gemini Neon's ruling, adopted by the
owner); Dodge, Parry and Agility are DIRECTIONAL rescaled values (the Dec 1,
2026 Stamina change, 10 → 15 health per point, and the lead guides' own
placement). Every key the reprice moved is declared in the table's
`directional` set with a DIRECTIONAL note, the convention HIT's override
established, and the table's `source` string names the overrides as NOT
sourced from the pack. No other table in the file changes.

**Where it lives.** `Weights.lua.patch` — the `PALADIN.tank` table only. The
fixture that pins it is `tests/touchstone_prot_paladin_reprice_spec.lua`: the
resolved table and its directional set, the tank weapon vocabulary, the three
tasked pairs through the weighted seam (where the pack's numbers decide), and
the same pairs through the shipped path (where the order profiles decide, and
whose reads the reprice does not move).

**What it would take to retire.** Upstream repricing the transferred table for
this client, or the owner ruling the pack's prices wrong. Until then the
pack's table stands.

## 6. The Protection paladin leveling list follows the owner's amendment lines, not the compiled sheet's — **permanent, by owner decision (2026-12-06, amended 2026-12-13)**

**What differs.** The `leveling` list nested in the three PALADIN Protection
packs (`prot`, `prot_defensive`, `prot_offensive` — one record in
`data/leveling_stat_priorities.json`, emitted into all three by the generator).
Every other leveling list in the generated region is its spec's line in the
owner's compiled priority sheet (Nov 29, 2026). The Protection record pointed
at the sheet's compiled Protection line — Defense 440 first — so at leveling
levels, where no character is near 440, every +Defense point outranked Stamina
and Spell Power on the shipped path (the order profiles lead armour verdicts;
the Protection weight reprice in `Weights.lua` moved none of them). The record
now points at the sheet's Protection *leveling amendment* line (added to the
sheet Dec 6, 2026; superseded by the amendment line of Dec 13, 2026), which
carries the Dec 2026 Prot priorities review's leveling order:

| question | compiled sheet line (before) | amendment line (now) |
|---|---|---|
| what tops the Protection leveling list? | Defense (capped 440) | Stamina |
| where does Spell Power rank? | third, behind Defense and Stamina | second |
| where does Defense rank? | first | third, and FLAT — one position, no cap chase while leveling; still capped at 440 by the sheet's standing rule |
| is Spirit ranked? | no | no — dead for Protection (mana comes from Shield Specialization block procs) |
| is Armor ranked? | yes, tied with Block Chance | yes — fourth (Maxroll's defensive leveling list ranks it third) |

The full order as encoded: Stamina > Spell Power > Defense > Armor > Hit
(the doc's 5% same-level melee cap) > Block Chance > Expertise (6.5%) >
Intellect > Parry / Dodge (tied) > Agility > Crit > Haste > Strength / Weapon
Damage (tied, bottom). Hit stands alone ahead of Armor's neighbours rather
than tied with them: a capped stat tied with others takes its own tier under
the generator's standing rule.

**Why it is deliberate, not stale.** The owner's rulings (Dec 6, 2026, then
Dec 13, 2026 on the Prot priorities review: Wowhead's and Maxroll's Forever
Protection guides lead, the published weight sets corroborate, Gemini Neon
ruled the open questions — Defense flat at third with no cap chase while
leveling, Expertise holding its place across the whole 1–60 range). The
record is marked DIRECTIONAL in its order note and in the emitted source
string, the convention the weight tables' directional overrides use. Holy and
Retribution keep their own leveling lists (the sheet's Holy and Retribution
lines); no other class's list changes, and the StatOrders register is
untouched — ruling D1 still describes the published claims; this entry is the
pack's own leveling list for one spec, diverging from the sheet's compiled
line on the owner's word.

**Where it lives.** `data/leveling_stat_priorities.json` (the Protection
record) and the sheet's amendment line, emitted into `ChestAdvisor/Verdict.lua`
by `tools/gen_wowhead_priorities.py`; the vendored diff rides
`ChestAdvisor__Verdict.lua.patch`. The fixture that pins it is
`tests/touchstone_prot_leveling_order_spec.lua`: the encoded order, the four
leveling pairs through the shipped path, the leveling-to-dungeon handoff, and
the Holy/Retribution lists' unchanged sequences.

**What it would take to retire.** The owner ruling the review's order wrong
for leveling, or the sheet's compiled line being revised to match (the record
then points back at the compiled line and this entry goes).

## 7. Protection paladin carries a Dungeon-context list — **permanent, by owner decision (2026-12-13)**

**What differs.** The three PALADIN Protection packs (`prot`, `prot_defensive`,
`prot_offensive`) each carry a nested `dungeon` order, selected by
`Verdict.dungeonListFor` when the Context setting is Dungeon, at any level. PR #316
later extended explicit dungeon lists to all 33 specs (Protection
Paladin's hand-tuned dungeon list below still stands as the owner-ruled
one). Upstream has no such selection: at the pin, Dungeon and Raid read the
same endgame list. The
dungeon order is Wowhead's Balanced list (the pack's own endgame list, which
the Raid context still reads) adapted to level-62 dungeon bosses: Stamina >
Spell Power > Hit (to 6% total) > Defense (to 435) > Armor > Block Chance >
Expertise (to 6.5%) > Agility > Defense (after 435) > Parry /
Dodge (tied) > Crit > Hit (to 11% total) > Haste > Strength > Intellect.
Intellect stands dead last, below Strength — the exact tail of Wowhead's
Balanced list and of the shipped Raid list. Both lead sources bury it for
Protection (Maxroll below Agility, Wowhead last), and the review's first
draft, which stood it eighth, was the reviewer's own deviation. The
owner's first correction stood it just above Strength, but that failed
its acceptance drive: the walk's minor-loss relief forgives a loss only
on a profile's last tier (`Verdict.MINOR_LOSS_BOTTOM_TIERS = 1`), so the
Dec 8, 2026 ruled Sash/Chain reads restored only when the owner's
Option A ruling of Dec 13, 2026 stood Intellect dead last — the reviewer
had assumed lower tiers shared softer fence handling, and the builder
caught the miss. A bundled bottom tier tying Intellect with Strength
(Option B) was considered and parked as a possible future follow-up for
Dungeon and Raid together. Defense stands
twice, as on the Balanced list; the walk's window clamp judges a swap at the
pre-cap position whenever either side of it is below the cap and at the
post-cap position only when both sides stay capped, so a swap can never
quietly drop the tank under crit immunity.

| question | pin | pack |
|---|---|---|
| does the Dungeon context have its own Protection list? | no — Dungeon reads the raid list | yes — the Balanced list adapted at the level-62 caps (435 / 6% / 11%) |
| what Defense cap does a dungeon verdict use? | 440 | 435 |

**Why it is deliberate, not stale.** No source publishes a dungeon-only
ordered list (the Dec 13, 2026 research says so plainly); the level-62 caps
are Wowhead's own cap-table figures, and the placement changes are the
review's rulings (Gemini Neon, adopted by the owner). The record is marked
DIRECTIONAL in its order note and source string.

**Where it lives.** `data/dungeon_stat_priorities.json` (one record, emitted
into all three Protection packs by `tools/gen_wowhead_priorities.py`) and
`Verdict.dungeonListFor` beside the leveling selection; the vendored diff
rides `ChestAdvisor__Verdict.lua.patch`. The fixture that pins it is
`tests/touchstone_prot_dungeon_order_spec.lua`: the encoded order, the
context resolution, representative pairs in Dungeon against their Raid
reads, and the cap-aware Defense drives (under-cap, both-capped, and the
444 → 436 straddle at the raid cap).

**What it would take to retire.** A published dungeon-only Protection list
the owner adopts (the record then re-sources to it), or the owner ruling the
adaptation wrong.

---

## 8. The Tank authority answers a Protection paladin's priced armour pair — **permanent, by design (2026-12-16, card t_794d4051)**

**What differs.** For an armour pair the Tank authority owns (`PALADIN` + weightsKey
`prot` + a string, non-weapon slot word; `Verdict.LEGACY_ORDER_DECIDES` off) the
shipped `Verdict.evaluate` answers from the two-axis model instead of the
order/weighted cascade: `Tank.judge(..., { am1 = true })` (survival, AM1 words + the
Seal of Fury absorb) and `Threat.judge(...)` go through
`Threat.postureVerdict(posture, {margin,band}, {margin,band}, context)`, and the verdict
is the gate's A2 rule (a gain needs more than max(band, 0.5%), a loss is decisive below
-band). Priced pairs emit only `UPGRADE` / `NOT_UPGRADE` (never `TRADE_OFF`) with the
gate's clause as the reason; a refused word (`moves_unpriced`, e.g. Intellect) falls
back to the ladder with ` — judged by priority — <word> not measured for tanks`. The
pin has no such authority: its `evaluate` answers every pair through the order cascade.
The 'ladder' column below is the pack's own ladder with the authority switched off
(`Verdict.tankAuthority = nil`); the pin answers through its order cascade with no
authority at all.

| pair (L48 reference totals, dungeon) | ladder (authority off) | MightiePack |
|---|---|---|
| Darktide Cape (pure tank words) vs Wild Leather Cloak (pure tank words) | `TRADE_OFF` | `NOT_UPGRADE` — net loss (survival -0.7% · threat +0.2%) |
| Khan's Mantle (pure tank words) vs Berylline Pads (pure tank words), raid | `UPGRADE` | `NOT_UPGRADE` — about even (survival +0.1% · threat +0.3%) |
| Iridium Circle of the Bandit vs Vanadium Loop of the Knight, L49 reference | `TRADE_OFF` | `NOT_UPGRADE` — net loss (survival -0.9% · threat -0.5%) |

**Where it lives.** `ChestAdvisor__Verdict.lua.patch` (the hook at the top of the
non-legacy gate-9 block, the A3 sentence and `d.tankFallback` at the ladder exit, and the
suppression of the legacy `arbitrateModel` / `modelVetoUpgrade` seams for this scope);
`Modules/Models/TankAuthority.lua` (`Verdict.tankAuthority`); the posture setting
(`ChestAdvisorDB.tankPosture`, `/up posture`) rides `ChestAdvisor__ChestAdvisor.lua.patch`.

**Pinned by.** `tests/touchstone_s2_tank_authority_spec.lua` (scope, A2 vs the judge's
state, the posture table, fallback/A3, seams, gates/material, the posture setting, no
weights, shadow retired, client reads), `tests/touchstone_s2_tank_authority_corpus_spec.lua`
(the corpus counts), `tests/tank_arbitration_spec.lua` and
`tests/touchstone_tank_upgrade_veto_spec.lua` (the legacy veto now exercised on a WARRIOR
prot fixture, the Prot fixtures on the authority).

**What it would take to retire.** Upstream owning a two-axis tank authority (not planned);
the scope grows deliberately by design (S3 other specs, S4 labels/UI, A7(d) weapons).

---

## 9. The Upgrades tab equips a row into the slot its verdict judged — **permanent, by design (2026-12-18, card t_d580ef0c)**

**What differs.** Upstream's Upgrades tab is a judge only: its rows carry no equip
affordance and nothing in the vendored tree calls the client's equip surface. The
pack's rows carry a small `Equip` button in the slot column that runs the client's own
slot-targeted equip — the bag item onto the cursor
(`C_Container.PickupContainerItem(bag, slot)`) and the equipment slot clicked
(`PickupInventoryItem(equipSlot)`), which makes the client swap the two. The
destination comes from the verdict row's own record: the pin's verdict record has no
slot field, and its `invSlot` is the pair's FIRST member, so the pack adds
`equipSlot` — `ChestAdvisor._judgedEquipSlot(invSlot, wornLink, wornLinks)`, the worn
slot holding the opponent the verdict named, or the first EMPTY candidate when the
opponent is empty (an occupied slot 11 + empty 12 equips into 12, never into the worn
ring's slot).

**Why it is deliberate, not stale.** It is the pack's own product surface (the owner's
design of 2026-12-18): the tab judged a row and could not hand the player the piece.
It judges nothing new — the button acts on the verdict the row already shows, one
equip per click, and the equip-triggered `PLAYER_EQUIPMENT_CHANGED` rescan the pin
already has re-judges the list. A bank row's button is disabled with a visible reason
and never equips; in combat the button is disabled and a click refuses cleanly. No
addon-side BoE dialog (the client's own popup is inherited) and no new keybind.

**Where it lives.** `UpgradesTab.lua.patch` (the button, its label and reason, the
`bindEquip` / `equipRow` / `equipSurfaces` / `isBankBag` helpers, the `rowHeight` and
`SF.UpgradesTabState` changes) and `ChestAdvisor__ChestAdvisor.lua.patch`
(`ChestAdvisor._judgedEquipSlot` and the `equipSlot` field on the scan's verdict
record).

**Pinned by.** `tests/upgrades_equip_button_spec.lua` — the real scan, the real window
and the row's own `OnClick` handler against a recording client: empty-pair → 12,
pair-with-both (the fold names the slot-12 ring) → 12, weapons → 16 / 17 / 18, bank
disabled and silent, combat silent and error-free, a refused row with no button, the
legacy pickup global when the namespace is absent. The client surface itself is probed
at click time and recorded in `SF.UpgradesTabLastEquip()`; the harness stubs those
calls, so the live client's own answer is the owner's in-game run.

**What it would take to retire.** Upstream shipping an equip affordance of its own;
until then the pack's button and its `equipSlot` record stand, and this entry stays.

---

## 10. The Fury warrior ladder is a corrected transcription, not the pin's — **permanent, by owner decision (2026-12-22)**

**What differs.** The pin's `ORDERS["WH-fury"]` in `ChestAdvisor/StatOrders.lua`
reads "Weapon Skill until 305", "Hit Chance until **9%**", "Critical Strike Chance",
"Strength", "Agility", "Stamina". The shipped row reads "Weapon Skill until 305",
"Hit Chance until **8%**", "**Expertise until 6.5%**", "Critical Strike Chance",
"Strength", "Agility", "Stamina". No other ORDERS row changes.

**Why it is deliberate, not stale.** The 9% figure is Maxroll's, filed under a
Wowhead (`WH-`) provenance id — no Wowhead Fury page in force prints it. Wowhead's
Fury guide (W5, 2026-12-19 — the newest Fury page in the Warrior reference dossier)
prints Hit 8% with the Expertise step after it, and the pack's own Physical model
already judges Fury at raid `yellowMiss` 8.0, so the pin's ladder contradicted the
pack's model on a shipped surface. The correction is a transcription fix against
the page the row cites; it is **not** a claim that every Wowhead page prints 8% —
the pages disagree (dossier conflicts C-08/C-11), and W5 is the authority for this
row by the owner's ruling of 2026-12-22. Nothing at runtime reads
`StatOrders.CLAIMS`/`get` today (the file loads and publishes `_G.StatOrders`;
the compiled Verdict tiers, which already pin Fury Hit at 8%, are the verdict
path), so this entry corrects the published-claims register the pack ships, and
any future reader of the register gets the in-force order.

**Where it lives.** `tools/touchstone-patches/ChestAdvisor__StatOrders.lua.patch`
(new patch, 2026-12-22) and the `PATCHED` list entry in
`tools/sync_touchstone.py`. StatOrders.lua was COPY-lane pristine until this
patch; `--verify-shipped` now reads COPY 4 / PATCH 12.

**Pinned by.** `tests/statorders_fury_ladder_spec.lua` — the exact WH-fury
sequence, and a whole-table check that every other ORDERS row is byte-identical
to its pin sequence.

**What it would take to retire.** Upstream correcting the WH-fury row to the
W5 order, or a re-pin carrying the correction; until then the patch and this
entry stand.

---

## 11. The Priest ladders follow the owner's Dec 22, 2026 ruling, not the pin's — **permanent, by owner decision (2026-12-22)**

**What differs.** Three shipped surfaces answer Priest ladder questions
differently from the pin, by one ruling (the Dec 22, 2026 Priest reference
dossier; conflicts C-21/C-23, and C-22 for the Weights note):

- The compiled **Holy** tiers (`ChestAdvisor/Verdict.lua`, generated region)
  stand Healing Power → Intellect → Spirit → MP5 → Crit → Haste → Stamina in
  all three contexts. The pin's stand Healing Power → Crit → MP5 → Spirit →
  Haste → Intellect → Stamina (the Nov 29 compiled-doc order).
- The compiled **Shadow** tiers no longer rank Spell Penetration. The pin's
  rank it second in the raid and dungeon lists and bundle it with Intellect
  while leveling. The shipped lists name it instead: a `PRIEST.shadow`
  profile caveat reads "Spell Penetration is named, not measured: it is not
  ranked for Shadow and no price is invented for it."
- The **StatOrders register** rows `WH-holy-pr` and `WH-shadow` read as the
  tiers now do (the Holy row gains the Haste step it never carried; the
  Shadow row gains Haste and carries no Penetration entry — a comment above
  the row says Penetration is deliberately not encoded). `WH-disc` is **not**
  changed by this entry: its disagreement with Discipline's compiled tiers
  stands, deliberately, as a separate unruled question.
- A comment at the `Weights.lua` `PRIEST.healer` table declares that
  Discipline is served by that table deliberately (BRIDGED from
  priest-holy, as the file's coverage ledger already records). No weights
  number changes.

**Why it is deliberate, not stale.** The Holy order is the Wowhead order in
the Priest reference dossier (C-21). On the one swap — the Wowhead page's own
numbering stands MP5 (3) above Spirit (4) — the owner's ruling follows the
dossier candidate and stands Spirit above MP5; the data record carries the
dated ruling sentence so the swap is not "corrected" back. Intellect's move
from sixth to second is live: the tier walk is lexicographic (first differing
tier decides), so Holy verdicts move. Spell Penetration's tier was an
owner-adopted insertion of Dec 13, 2026 that the Wowhead page never ranked,
and the pack prices Penetration nowhere (the Caster model names it
unmeasured); ranking it second contradicted the pack's own model, so the
ruling retires it to named-unmeasured. The tiers are owner-ruled orders now,
not transcriptions of any single page. The register half of this entry moves
no verdict — nothing at runtime reads the register (re-verified 2026-12-22;
the compiled tiers are the verdict path) — it corrects the published-claims
register, as §10 did for Fury. The Weights comment likewise moves nothing:
no `presets['priest-disc']` exists in the cited source and the pack models
no Disc-only mechanic (Power Word: Shield is unmodeled), so a separate Disc
table would be invented numbers; the sharing is declared at the table
instead of standing silent.

**Where it lives.** The tier changes live in the pack-owned data files
(`data/wowhead_stat_priorities.json`, `data/leveling_stat_priorities.json`
with the owner's priority doc `docs/forever-l60-stat-priorities-2026-11-29.txt`
amended and its recorded sha256 updated, `data/dungeon_stat_priorities.json`,
`data/wowhead_profile_caveats.json`), regenerated into `Verdict.lua` by
`tools/gen_wowhead_priorities.py` and carried by the re-cut
`tools/touchstone-patches/ChestAdvisor__Verdict.lua.patch`. The register
rows are new hunks in the existing
`tools/touchstone-patches/ChestAdvisor__StatOrders.lua.patch` (the §10
patch), and the Weights comment rides an extension of
`tools/touchstone-patches/Weights.lua.patch`. All three files were already
PATCH-lane; `--verify-shipped` still reads COPY 4 / PATCH 12.

**Pinned by.** `tests/priest_pr2_ladders_spec.lua` — the exact Holy and
Shadow tier sequences in all three contexts, Penetration's absence from
every Shadow tier, the caveat text, the two register rows, and
Discipline's tiers unchanged; and the extended
`tests/statorders_fury_ladder_spec.lua` §B, whose whole-table pins now lock
the two ruled Priest rows alongside the Fury correction.

**What it would take to retire.** Upstream publishing the ruled Holy order
and an unranked Penetration, or a re-pin carrying them; a published
`presets['priest-disc']` (or another dossier-grade Disc source) would open
the separate Disc weights question. Until then the patches and this entry
stand.

---

## 12. Set-bonus blocks are read, and a crossing tier is priced or disclosed — **permanent, by owner decision (2026-12-24 Phase 1 / 2026-12-25 Phases 2A and 2B)**

**What the pin does.** Every non-blank tooltip line must be classified or it
suppresses the pair, and `Verdict.reconciliationSafe` answers false for any
`Set: …` line (gate C1 / AC-E8): a set header carries digits and matches no
clause, the piece names are digit-free chrome, and the `(k) Set:` tier lines are
suppressive BY DESIGN. On this client there is no set API, so a pin-side pair
touching a set item always refuses with `cannot classify: <the block's first
unplaceable line>`.

**What the pack does instead.** Three phases of one owner-ruled feature:
Phase 1 (2026-12-24) made a provably INACTIVE `(0/M)` candidate block inert
chrome; Phase 2A (2026-12-25) generalised it into a pair-level planner
(`Verdict.extractSetBlock` / `Verdict.setBlockPlan`) that admitted zero-delta
swaps; Phase 2B (2026-12-25, the owner-ruled **Option A**) fills the crossing
branch. Every crossed tier is priced from the tooltip's own text through the
same `parseLine_` the item's stats use (one retry as `"Equip: " .. body` when
the body carries no `equip:`/`use:`/`set:` prefix), and lands in one of three
buckets: a **priced** stat word (one with a weight key) folds into the side the
tier lands on and is disclosed through `d.setBonus` + the arithmetic tag; a
**named-not-priced** word (a resistance, Haste, a status-resist sentence) leaves
the pair judged on its own stats and stays in the partial-read channel; an
**effect** (proc, activated sentence, chrome, anything unplaceable) still fails
closed, naming that crossing tier line. Live character totals are deliberately
NOT touched (the sheet totals already include active set bonuses); weapon sets
and an empty worn side stay refused. `gearStats` attribution was REOPENED once,
for ACTIVE worn tiers only (card t_0a571ca5, 2026-12-25 — the worn-completeness
read of PR #414 had kept tier stats out on purpose): each worn set's ACTIVE
tiers (`k` ≤ the header's equipped count) are priced by the same Phase 2B tier
reader (`Verdict.wornSetTierAttribution`) and folded into `gearStats` ONCE PER
SET, an active tier that does not price fails the worn completeness read by
name instead of being silently omitted, and inactive tiers stay chrome.
`statTable`, the pair path and `apiStatsOf` are unchanged.

**Where it lives.** `ChestAdvisor/Verdict.lua` and `ChestAdvisor/ChestAdvisor.lua`
— both already PATCH-lane, so `--verify-shipped` still reads COPY 4 / PATCH 12.

**Pinned by.** `tests/touchstone_set_block_plan_2a_spec.lua` (the planner),
`tests/touchstone_set_block_2b_spec.lua` (pricing, the fold, the disclosure and
the tooltip tag), `tests/touchstone_inactive_set_carveout_spec.lua` (Phase 1
pins, updated where 2B deliberately superseded them),
`tests/touchstone_worn_completeness_named_families_spec.lua` (the worn-read
completeness half) and `tests/touchstone_active_set_tier_gearstats_spec.lua`
(active-tier `gearStats` attribution, once per set, unpriced active tier
flagged).

**What it would take to retire.** Upstream gaining a set-bonus source (a set
API, or a priced tier table) and pricing set tiers itself; until then every
set-bonus pair the pin refuses is judged (or disclosed) here, and this entry and
the two patches stand.

---

## 13. The loot-roll tooltip judges the rolled item on the hover — **permanent, by design (2026-12-25, card t_c5218d74)**

**What the pin does.** Nothing. A rolled item is not in the bags, so the pin's
tooltip surfaces — all keyed by a row the bag scan, the quest reward refresh or
the auction hover built — have no row for it; the roll window's tooltip (a
`SetLootRollItem(rollID)` tooltip that dispatches as `Enum.TooltipDataType.Item`,
with the link readable through `tip:GetItem()`) printed nothing at all.

**What the pack does instead.** `ChestAdvisor._lootRollRowFor` is the auction
surface's on-demand builder (`_ahRowFor`), second instance: it judges an
uncached link through the same `judgeQuestReward` comparator while a shown
`GroupLootFrame1..N` owns the link (`frame.rollID` → `GetLootRollItemLink`),
caches the decided row under the judge epoch (served only while a shown roll
frame still owns the link, dropped on `LOOT_ROLLS_COMPLETE`), never stores an
UNKNOWN row, and leaves out-of-scope rolls (a potion, a recipe: no judged slot)
silent. When the tooltip's owner is a shown roll frame (or a child of one) and
the seam cannot be read, `_lootRollRefusalRow` returns an unstored
`{ verdict = "UNKNOWN", reason = … }` row, which the pin's own renderer words
as "Can't judge — <reason>". `Modules/LootRoll/Core.lua` is untouched: the
badges' guardrail 2 (no comms, no GameTooltip taint) still holds literally.

**Where it lives.** `ChestAdvisor/ChestAdvisor.lua` (PATCH lane);
`--verify-shipped` still reads COPY 4 / PATCH 12.

**Pinned by.** `tests/touchstone_loot_roll_tooltip_spec.lua` (the verdict line
for the owner's reported pair, an upgrade roll, every fail-closed refusal, the
epoch/cache/`LOOT_ROLLS_COMPLETE` lifecycle, the no-tooltip-mutation and
no-duplicated-math pins, and the bag/AH/quest hover lines byte-for-byte against
the base commit).

**What it would take to retire.** Upstream gaining a loot-roll hover surface of
its own — or the roll window ceasing to render through a `TooltipDataProcessor`
Item tooltip; until then this entry and the patch stand.

---

## 14. Proof Inspector Stage 1 patch-lane seams — **additive, by design**

**What differs.** Four additive seams in the PATCH lane feed the pack's
Proof Inspector without altering Touchstone's verdict math or tooltip output:

- **`Verdict.parsePairSnapshot` (`ChestAdvisor/Verdict.lua`):** exposes the
  already-parsed per-side stat tables (`candStats`, `eqStats`, `itemDelta`,
  `setBonus`, `setDelta`, `ignored`) from a pair without re-parsing tooltips.
- **`ChestAdvisor._inspectPair(link, slotOverride)` (`ChestAdvisor/ChestAdvisor.lua`):**
  captures a frozen out-of-combat snapshot (verdict, detail, model authority
  records, per-context margins, dual-slot alternates, and totals) for pure-Lua
  counterfactual ablation in `Modules/ProofInspector/Core.lua`, failing closed
  in combat.
- **`UpgradesTab.lua` & `LogTab.lua` `Why?` triggers:** add per-row `Why?`
  buttons in the right-hand column (preserving Shift-click chat linking and
  growing `rowHeight` for the button) plus an Upgrades header `"Proof Inspector"`
  button.

**Where it lives.** `ChestAdvisor__Verdict.lua.patch`,
`ChestAdvisor__ChestAdvisor.lua.patch`, `UpgradesTab.lua.patch`, and
`LogTab.lua.patch`; `--verify-shipped` stays COPY 4 / PATCH 12.

**Pinned by.** `tests/proof_inspector_seam_spec.lua` and
`tests/proof_inspector_entries_spec.lua`.

---

## 15. A Shockadin's spell-damage gain decides before opposing Strength — **BOUNDED (ratioCap 1.5), armed by Jeremy's word (b), Dec 28 2026; permanent (cards t_3086d661 / t_15d4929f)**

**The ruling.** Jeremy's call **(b)**, Dec 28 2026 (cards t_3086d661 /
t_15d4929f): the Shockadin dominance row ships **bounded**. Five riders came
with the ruling (the consult was made out to Neon at Jeremy's word):
bidirectional fence; uniform schema (an optional ratio cap on the dominance
row, default unbounded); Stamina is not Strength; trigger hygiene (+Healing
lines, armor-type mismatches); source strings. The row is LIVE and ARMED by
his word — not pending.

**What differs.** `Verdict.STAT_DOMINANCE.PALADIN.shockadin` (PATCH lane,
`ChestAdvisor__Verdict.lua.patch`, inside the existing
`Verdict.STAT_DOMINANCE` table) names the three Spell Damage words
(`SpellPower`, `SpellDamage`, `HolyPower`) as dominant over **Strength only**,
and carries the optional numeric field **`ratioCap = 1.5`**. A Shockadin pair
whose candidate gains spell damage has the opposing Strength difference set
aside before the tier walk while the fence below holds, and the pair reads
**UPGRADE decided by Spell Damage** where the shipped pack (3ca42c5) read a
Trade-off — the tooltip word "Not an upgrade". The generalised
profile-derived rollout's highest uncapped tier on these lists is Weapon DPS
(no armour carries it) and its pool fence refuses an 11-point Strength loss,
so the generalised map could not deliver the finding.

**The fence** (`Verdict.setAsideWithMap`, one loop for both dominance
sources). The side ahead on a Spell Damage word decides before an opposing
dominated stat only while that side's **whole ranked trade is not lopsided**:
its total ranked loss (the dominated difference included) is no more than
`ratioCap` x its total ranked gain, both in the pack's own **tier-weighted
whole points** (`Verdict.lopsidedTierRank` — tier positions and the item's own
numbers, no invented weights), counted over every stat the profile in force
ranks. `1.5` is the pack's own owner-set lopsided bar
(`Verdict.LOPSIDED_LOSS_RATIO`): the dominance holds exactly while the normal
walk would not have called the trade lopsided. Past the cap the fence refuses
— the Spell Damage difference is set aside and the pair is weighed as it
stands. The fence evaluates **both directions**: a worn modest spell-power
piece does not lock the slot against a large Strength piece with no spell
power, and a modest Strength swap still loses to the worn spell-power piece.

**Numbers on the live pairs** (Dungeon, 12 positions: Spell Damage 6/12,
Strength 5/12, Agility 4/12, Intellect 3/12, Stamina 1/12):

| pair | gained | lost | ratio | verdict |
|---|---|---|---|---|
| 1 Lead Surveyor's Mantle | 15 SP + 14 Int = 132 | 11 Str + 11 Sta = 66 | 0.50 | UPGRADE by Spell Damage |
| 2 Courier's Clasp | 3 SP + 10 Int = 48 | 6 Str + 10 Sta = 40 | 0.83 | UPGRADE by Spell Damage |
| 3 Woodseed Hoop | 2 SP + 10 Int = 42 | 5 Str + 9 Sta = 34 | 0.81 | UPGRADE by Spell Damage |
| 4 Supple Scorpid Leggings | 12 SP + 4 Sta = 76 | 18 Str + 18 Agi = 162 | 2.13 | refused → NOT_UPGRADE by Strength |
| 4 without the worn Agility line | 76 | 18 Str = 90 | 1.18 | UPGRADE by Spell Damage |

**Schema (rider 2).** The bound is ONE optional numeric field on the row,
`ratioCap`, default unbounded: `WARRIOR.arms` / `WARRIOR.fury` carry none and
keep the amounts-blind Nov 29 rule byte for byte (+1 Strength for -50 Agility
is still an UPGRADE for both, pinned). No second ruleset lives in the table.

**Stamina is not Strength (rider 3).** Stamina is **not** a dominated stat:
trading survivability for damage at 55 is not the offense-for-offense swap
Strength is. A Stamina loss counts on the fence's loss side and then stays in
the walk, judged by the kit's normal rules — the bottom-tier minor-loss relief
forgives it only while the ranked gains above it cover the points lost (+1
Spell Power against -50 Stamina is NOT_UPGRADE decided by Stamina; the three
live pairs keep their Stamina losses forgiven by that relief, not by the row).

**Trigger hygiene (rider 4).** Pure +Healing lines never stamp a damage
Upgrade: they parse to `Healing` (and, for the combined damage-and-healing
sentence, `SpellDamage` beside it), and the row names only the Spell Damage
words — a healing-only piece is judged as it stands (pinned: "+20 Healing" and
the healing sentence both read NOT_UPGRADE decided by Strength, no set-aside).
Armor-type mismatches are pinned in both directions: a proportionate cloth
spell drop over worn plate reads UPGRADE by Spell Damage (the settled
Featherbead ruling — armor type never softens an Upgrade), a disproportionate
one is refused and reads NOT_UPGRADE decided by Strength, and the lower-armor
soft cost still converts a Trade-off on worn plate into NOT_UPGRADE.

**Scope.** Keyed by `weightsKey = "shockadin"` only — Retribution, Holy and the
three Protection kits return the same tokens on the same pairs. Agility is NOT
dominated (Supple Scorpid Leggings vs Warbear Woolies is held by Agility, and
the refusal above keeps it NOT_UPGRADE: strip the worn Agility line and the
pair reads UPGRADE), and Intellect is NOT dominated (the Champion-of-the-Light
bridge stays priced).

**Source strings (rider 5).** The Shockadin kit's raid, dungeon and leveling
`source` texts state the ORDER-OVERRIDE and its bound; the leveling text notes
Strength and Stamina are unranked on that list, so the row is inert there.

**Pinned by.** `tests/touchstone_shockadin_dungeon_sp_spec.lua` (pairs 1-3,
the Scorpid control as NOT_UPGRADE exactly with the Proof word "Not an
upgrade", the bound in both directions, the Stamina treatment, trigger
hygiene, the schema, the source strings, the other paladin kits, the Proof
ladder) and `tests/touchstone_shockadin_spec.lua` (the SP-vs-Str pair
UPGRADE).

---

## Keeping this document true

- A new behaviour divergence needs an entry here **in the same commit** as the patch
  hunk that causes it, marked permanent or pending.
- A retired divergence is deleted, not annotated: the entry describes what the shipped
  bytes do today.
- `--verify-shipped` proves the *files* are the pin plus their patches. It cannot
  prove that a patch's contents are intended — that is this document's job, and it is
  why every patch carries a named reason at the top.
