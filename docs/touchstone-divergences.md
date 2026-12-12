# Touchstone: where the pack's copy diverges from the pin

The vendored Touchstone under `MightiePack/Modules/Touchstone/` is generated from a
named StatForge commit (`SOURCE_REF` in `tools/sync_touchstone.py`). Five of the
sixteen files are that commit's blobs, byte for byte. Eleven carry a patch, and every
patch names its reason in its own header.

**A file that differs from the pin is not a divergence. It is a failed copy check.**
This document records *behaviour* that differs on purpose — the things a reader of the
pin would answer differently — and the places where a seam exists but cannot carry
what the pack does. A patched file with no entry here means its patch carries the
pack's own product surface (the registry, the row model, the ledger drawing, the
Settings flow), which is additive and answers nothing differently.

The mechanism that keeps this honest is `tools/sync_touchstone.py --verify-shipped`:
it hashes the five pristine files against the pin's blobs (`COPY:`) and reverses each
of the eleven patches back to the pin's blob (`PATCH:`). Both messages name the file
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
  largest of the ten.)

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

## 5. The Protection paladin weight table is repriced for the Forever client — **permanent, by owner decision (2026-12-06)**

**What differs.** `Weights.lua`'s `PALADIN.tank` table (the transferred
`presets['paladin-prot'].survival`). The pin prices a Classic-era survival shape —
Defense 1.3 on top, Dodge 1.1, Parry 0.9, and spell power, Intellect, Agility and
weapon damage all at 0. The pack prices the table for this client, where a
Protection paladin's damage and threat are almost all Holy and scale off spell
power (Consecration, Judgement, Holy Strike, Holy Shield, Seal of Fury,
Retribution Aura): Stamina 1.0, Spell Power and Holy Power 0.8, Strength and
Block 0.5, Defense and Dodge 0.4, Armor 0.35, Hit, Parry and HP5 0.3, Agility
and Intellect 0.2, weapon damage 3.0 (half of Retribution's 6.0 — a tank's
weapon is the smaller half of its threat). Defense is demoted, not zeroed:
Weights carries one table for all levels, and endgame Protection still climbs
to the 440 cap, which the tier lists carry as a cap rather than a weight.

| question | pin | pack |
|---|---|---|
| does a Protection paladin's +spell-power piece score as a gain anywhere the pack prices? | no — SPOW and SPHOLY are 0 | yes — both 0.8, second only to Stamina |
| which word tops the tank table? | Defense (1.3) | Stamina (1.0) |
| what is the tank weapon path's dominance vocabulary? | Strength, Stamina, Hit, HP5, Defense, Dodge, Parry | those, plus Agility, Intellect, WeaponDps, HolyPower, SpellPower |

**Why it is deliberate, not stale.** Blizzard's Nov 17 hotfix note on the
Soulforge set says it is "leaning more into Paladin tanks favoring Spell Power
as their primary stat", and the order the table now follows is Neo's Forever
research (build 71309): Stamina > Spell Power > weapon damage / Strength
(early) > Block > Hit / Agility > Intellect (pool) > Defense (tiebreaker while
leveling). Every key the reprice moved is declared in the table's `directional`
set with a DIRECTIONAL note, the convention HIT's override established, and the
table's `source` string names the overrides as NOT sourced from the pack. No
other table in the file changes.

**Where it lives.** `Weights.lua.patch` — the `PALADIN.tank` table only. The
fixture that pins it is `tests/touchstone_prot_paladin_reprice_spec.lua`: the
resolved table and its directional set, the tank weapon vocabulary, the three
tasked pairs through the weighted seam (where the pack's numbers decide), and
the same pairs through the shipped path (where the order profiles decide, and
whose reads the reprice does not move).

**What it would take to retire.** Upstream repricing the transferred table for
this client, or the owner ruling the pack's prices wrong. Until then the
pack's table stands.

## 6. The Protection paladin leveling list follows Neo's order, not the compiled sheet's — **permanent, by owner decision (2026-12-06)**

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
sheet Dec 6, 2026), which carries Neo's Forever Protection paladin leveling
order (research on build 71309):

| question | compiled sheet line (before) | amendment line (now) |
|---|---|---|
| what tops the Protection leveling list? | Defense (capped 440) | Stamina |
| where does Spell Power rank? | third, behind Defense and Stamina | second |
| where does Defense rank? | first | last — tiebreaker only while leveling, still capped at 440 |
| is Spirit ranked? | no | no — dead for Protection (mana comes from Shield Specialization block procs) |
| is Armor ranked? | yes, tied with Block Chance | no — the amendment does not name it, so it is unranked while leveling |

The full order as encoded: Stamina > Spell Power > Weapon Damage / Strength
(tied) > Block Chance > Hit (the doc's 5% same-level melee cap) > Agility >
Intellect > Defense (440 cap). Two of the amendment's own notes ride in the
line as notes only — weapon damage and Strength *lead* at levels 1–19, and
Block Chance is a damage stat from 40 — because the tier format has no
level-band field; they do not change the ranking at other levels. Hit stands
alone ahead of Agility rather than tied with it: a capped stat tied with
others takes its own tier under the generator's standing rule.

**Why it is deliberate, not stale.** The owner's ruling (Dec 6, 2026), on Neo's
research and Blizzard's Nov 17, 2026 Soulforge hotfix note ("leaning more into
Paladin tanks favoring Spell Power as their primary stat for dealing damage").
The record is marked DIRECTIONAL in its order note and in the emitted source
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

**What it would take to retire.** The owner ruling Neo's order wrong for
leveling, or the sheet's compiled line being revised to match (the record
then points back at the compiled line and this entry goes).

---

## Keeping this document true

- A new behaviour divergence needs an entry here **in the same commit** as the patch
  hunk that causes it, marked permanent or pending.
- A retired divergence is deleted, not annotated: the entry describes what the shipped
  bytes do today.
- `--verify-shipped` proves the *files* are the pin plus their patches. It cannot
  prove that a patch's contents are intended — that is this document's job, and it is
  why every patch carries a named reason at the top.
