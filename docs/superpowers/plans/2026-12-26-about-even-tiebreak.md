# About-Even Tie-Break Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Break symmetric "about even" ties inside the core verdict classification pass with the adopted Lean-First tie-break ladder, neutral/amber wording, and Proof Inspector trace — while keeping `isUpgrade == false`, zero bag arrows, and `COPY 4 / PATCH 12`.

**Architecture:** A new pack-owned pure-Lua engine (`MightiePack/Modules/Models/TieBreak.lua`) implements the single-track modeled ladder, Tank dual-track ladder, weapon base-metric dead-heat check, set-tier post-ablation/proc-skip handling, unmeasured-leg caveat, calibration nudge, order-path Stamina→Incumbent tie-break, and shared wording formatters. All four Authorities (`HealerAuthority`, `CasterAuthority`, `PhysicalAuthority`, `TankAuthority`) and `Verdict.lua` attach `detail.tieBreak` once inside verdict classification; `ChestAdvisor.lua`, `UpgradesTab.lua`, and `ProofInspector` render strictly from `tieBreak` with zero re-derivation.

**Tech Stack:** Lua 5.1 (WoW Classic Forever 16001), `luac5.1`, standalone Lua 5.1 specs (`tests/*.lua`), `Theme.lua` tokens, `tools/sync_touchstone.py --verify-shipped` (`COPY 4 / PATCH 12`).

**Spec:** `docs/superpowers/specs/2026-12-26-about-even-tiebreak-design.md`

## Global Constraints
- **Single-point attachment:** `tieBreak` attaches ONCE inside core verdict classification immediately after the band gate settles on `about_even`; no UI layer re-derives the winner.
- **Verdict & Arrow discipline:** Verdict token stays `"NOT_UPGRADE"` (`isUpgrade == false`, `auth.state == "neu"`). Zero bag arrows (`_markKind == nil`, `GearAPI.IsUpgrade == false`).
- **Exact payload contract:** `{ winner = "candidate"|"worn", winnerItem, loserItem, rung, symmetric (false ONLY for "incumbent"), basis = { deltaPct, bandPct, floorPct = 0.25, measuredOnly, ... }, calibrationNudge = nil | { legs, metricIds, favorsLoser, primaryLeg }, rungsEvaluated = { ... } }`.
- **Exact wording:** Drop `"Not an upgrade"` prefix on tie-broken pairs. Candidate wins: `"About even — lean: [Item] (<metrics>)"`; worn wins: `"About even — keep [Worn] (<metrics>)"`. Neutral/amber color (`TOOLTIP_AMBER` / `ledgerTradeoff`). When `rung ~= "modeled_lean"`, detail adds `"tie-break: [Item] (<reason>)"`. Unmeasured loser leg adds `"measured stats only — [Loser] has unmeasured [leg]"`. Calibration nudge adds `" · Calibrate [leg] to confirm"`.
- **Acceptance example (byte-exact):**
  - Forward: `"About even — lean: Belt of Arugal (healing +0.9% · band ±1.5%)"`
  - Reversed: `"About even — keep Belt of Arugal (healing −0.9% · band ±1.5%)"`
- **No S4 forbidden words:** Never emit `"trade-off"`, `"tradeoff"`, `"sidegrade"`, `"downgrade"`, `"no change"`, or `"your call"` in tie-break display strings (`tests/touchstone_s4_labels_spec.lua` must pass).
- **Lua 5.1 200-local limit:** Do NOT add top-level `local` declarations to `ChestAdvisor.lua` or `Verdict.lua`.
- **Theme purity:** Zero inline RGB triples, `#RRGGBB`, `|cAARRGGBB`, or texture paths outside `Theme.lua` (`tests/theme_tokens_spec.lua` must pass).
- **Patch lane discipline:** Never touch the 4 COPY files (`Arbitration.lua`, `Constants.lua`, `GearAPI.lua`, `Probe.lua`). Regenerate `.patch` files for any edited file in `MightiePack/Modules/Touchstone/` preserving header comments; `python tools/sync_touchstone.py --verify-shipped` MUST report `COPY 4 / PATCH 12`.
- **Existing authority clauses preserved:** Authority `clause` strings returned from `decide()` keep their existing `"about even (...)"` grammar so all existing authority/dominance/weapon specs stay green; display layers read `tieBreak` for the adopted wording.

## Review Focus
1. **Flip Symmetry under cap boundaries (`priority_stat`)**: When checking whether a priority stat (Hit, Expertise, Defense) is capped, check both sides' effective clamped delta (`clampedWindowDelta`) symmetrically so flipping `(cand, eq)` never skips the stat in one direction and uses it in the other.
2. **Tank `balanced` / `survival-first` Tradeoff vs net loss vs eligible `about_even`**: Verify `sPos + tNeg` (Tradeoff) and `sNeg` / `tNeg` (net loss) NEVER attach `tieBreak`, while `sState == "neu" and not tNeg` attaches `tieBreak` cleanly with `modeled_lean` → `off_track_lean` → posture stat → `incumbent`.
3. **Negative zero (`-0.0%`) and Unicode minus (`−`) in tooltip headlines**: Format `deltaPct` so `-0.04%` rounds to `+0.0%` (never `−0.0%`), and negative non-zero values in tooltip headlines render with U+2212 (`−`, e.g. `−0.9%`) matching the acceptance example.
4. **Order-path `tiebreak_stamina` / `tiebreak_incumbent` compatibility**: `Verdict.orderVerdict` sets `decidedBy = "tiebreak_stamina" | "tiebreak_incumbent"` and `detail.tieBreak`, while keeping `orderOutcome = "no change"` and `reason` compatible with `touchstone_gearfor_switch_spec.lua`, and `ChestAdvisor.lua` `TOOLTIP_UI.weighted` avoids printing raw `"decided by tiebreak_incumbent"`.
5. **Lua 5.1 200-local limit and Proof Inspector panel geometry**: Zero new top-level locals in `Verdict.lua` / `ChestAdvisor.lua`, and the `"Band Tie-Break"` section in `ProofInspector/Panel.lua` flows cleanly into scroll content height without overlapping the Uncertainty Ruler or Context Strip.

---

### Task 1: Core Tie-Break Engine (`MightiePack/Modules/Models/TieBreak.lua`) & Invariant Specs

**Files:**
- Create: `MightiePack/Modules/Models/TieBreak.lua`
- Modify: `MightiePack/MightiePack.toc` (add `Modules/Models/TieBreak.lua` directly before `Modules/Models/TankAuthority.lua`)
- Test: `tests/about_even_tiebreak_core_spec.lua`

**Interfaces:**
- Consumes: `Verdict` (optional at call time: `Verdict.profileFor`, `Verdict.classRoleOrder`, `Verdict.orderStatLabel`, `Verdict.currentCapPercent`, `Verdict.currentCapValue`, `Verdict.clampedWindowDelta`, `Verdict.ranksAsDifferent`), `pkg.Models.TruthLayer` (optional metric labels).
- Produces (`pkg.Models.TieBreak` & `Verdict.tieBreak`):
  - `TB.FLOOR = 0.0025` (`0.25%`)
  - `TB.FLOOR_PCT = 0.25`
  - `TB.resolveSingleTrack(opts)` → `tieBreak` table.
    `opts = { candStats, eqStats, candName, wornName, spec, totals, margin, band, bandSource, axisLabel, ignored, isWeapon, slotWord, weaponMeta, weaponNumbers = { cand, worn }, setPlan, hasEffectSetBonus, candProc, eqProc }`.
  - `TB.resolveTank(opts)` → `tieBreak` table.
    `opts = { candStats, eqStats, candName, wornName, spec, totals, posture, context, sMargin, sBand, sBandSource, tMargin, tBand, tBandSource, ignored, isWeapon, slotWord, weaponNumbers = { cand, worn }, setPlan, hasEffectSetBonus, candProc, eqProc }`.
  - `TB.resolveOrderTie(candStats, eqStats, candName, wornName)` → `decidedBy` (`"tiebreak_stamina"` | `"tiebreak_incumbent"`), `tieBreak` table.
  - `TB.formatHeadline(tb, opts)` → string (e.g. `"About even — lean: Belt of Arugal (healing +0.9% · band ±1.5%)"` / `"About even — keep Belt of Arugal (healing −0.9% · band ±1.5%)"`, with `" · Calibrate [leg] to confirm"` tail if `tb.calibrationNudge` is set; `opts.omitPrefix = true` returns `"lean: ..."` / `"keep ..."` for UpgradesTab `rowText`; `opts.compact = true` returns `"About even — lean: [Item]"` / `"About even — keep [Worn]"` for Proof Inspector headline).
  - `TB.formatDetailLine(tb)` → string or `nil` (`"tie-break: [Item] (wins on Healing Power, priority #1)"` when `tb.rung ~= "modeled_lean"`, `nil` when `tb.rung == "modeled_lean"`).
  - `TB.formatCaveat(tb)` → string or `nil` (`"measured stats only — [Loser] has unmeasured [leg]"` when `tb.basis.measuredOnly` and `tb.basis.unmeasuredLegs` non-empty).
  - `TB.formatCalibrationTail(tb)` → string (`" · Calibrate [leg] to confirm"` when `tb.calibrationNudge` present, else `""`).

- [ ] **Step 1:** Write `tests/about_even_tiebreak_core_spec.lua` covering:
  - Rung 1 `modeled_lean`: `+0.9%` vs `−0.9%` (band `±1.5%`, Belt of Arugal vs Scaled Leather Belt of the Owl) produces exact payload fields, `symmetric == true`, `formatHeadline` exact acceptance strings in both directions, `formatDetailLine == nil`.
  - Dead-heat `priority_stat`: `|delta| < 0.25%` picks first uncapped priority stat (`priorityRank`, `statLabel`), skips capped Hit/Expertise/Defense symmetrically in both directions, `formatDetailLine` returns `"tie-break: [Item] (wins on Healing Power, priority #1)"`.
  - Dead-heat `weapon_metric`: higher `WeaponDps` wins ahead of stat priority; on DPS tie, slow-MH specs (Arms, Ret, Combat Rogue MH, Enhancement MH, MM Hunter ranged) break tie on higher `maxDamage` (top-end); non-slow specs (Healer/Caster/Feral/OH) skip top-end; 2H vs 1H+OH diffs combined bundle stats/DPS only.
  - Dead-heat `stamina`: higher Stamina wins globally at all levels when priority stats tie; `symmetric == true`.
  - Dead-heat `incumbent`: worn stays when Stamina ties; `symmetric == false` (ONLY rung with `symmetric == false`).
  - Tank dual-track ladder: primary lean (`modeled_lean`) → secondary lean (`off_track_lean`) → posture-aware dead-heat stat (Survival/Balanced: uncapped Defense → Armor → Stamina; Threat-first: uncapped Hit → Expertise → threat stat) → `incumbent`.
  - Set-tier crossings: `postAblation = true` annotated in `basis` and `rungsEvaluated`; flat-stat set bonuses join `priority_stat`; proc/effect set bonuses (`hasEffectSetBonus = true`) skip `priority_stat` (`status = "skipped"`) → `stamina` → `incumbent`.
  - Unmeasured leg on losing item: `basis.measuredOnly = true`, `formatCaveat` returns `"measured stats only — [Loser] has unmeasured [leg]"`, winner still named.
  - Calibration nudge: fires ONLY when an unmeasured/uncalibrated leg (`Int->Crit`, `Spirit`, `Agi->Crit`, `Agi->Dodge`, `Int->SP`, `Int->AP`) is wide enough that measuring it would likely push `|delta|` outside the band; sets `{ legs, favorsLoser, primaryLeg }`; never withholds winner; `formatHeadline` appends `" · Calibrate [leg] to confirm"`; does NOT fire on already-calibrated `"measured residual"` bands or narrow uncalibrated pairs.
  - Order-path `resolveOrderTie`: Stamina → Incumbent only (`"tiebreak_stamina"` / `"tiebreak_incumbent"`), never runs priority order.
  - **Required Invariant 1 (Flip Symmetry)**: Parameterized sweep across `modeled_lean`, `off_track_lean`, `weapon_metric` (DPS + slow-MH top-end), `priority_stat` (including capped-stat skip), `stamina`, and `order tiebreak_stamina` verifying `fwd.winnerItem == rev.winnerItem` and `fwd.symmetric == true and rev.symmetric == true` on every pair; and verifying `incumbent` has `symmetric == false`.
  - **Required Invariant 2 (No Sign Inversion)**: Parameterized sweep across single-track modeled pairs with `|delta| >= 0.25%` (including cases where the losing item has higher top priority stat and higher Stamina!) asserting `winner == (delta > 0 and "candidate" or "worn")` and `rung == "modeled_lean"`.
  - Negative-zero rounding check: `-0.0002` formats as `+0.0%` (never `−0.0%`).
- [ ] **Step 2:** Run `C:\Users\Player\tools\lua51\lua5.1.exe tests\about_even_tiebreak_core_spec.lua` to verify FAIL before implementation.
- [ ] **Step 3:** Implement `MightiePack/Modules/Models/TieBreak.lua` and register it in `MightiePack/MightiePack.toc` right before `Modules/Models/TankAuthority.lua`.
- [ ] **Step 4:** Run `lua5.1.exe tests\about_even_tiebreak_core_spec.lua` and `luac5.1.exe -p MightiePack\Modules\Models\TieBreak.lua` to verify PASS; commit.

---

### Task 2: Authority & Verdict Attachment Seams (`*Authority.lua`, `Verdict.lua` + Patch Lane)

**Files:**
- Modify: `MightiePack/Modules/Models/HealerAuthority.lua`
- Modify: `MightiePack/Modules/Models/CasterAuthority.lua`
- Modify: `MightiePack/Modules/Models/PhysicalAuthority.lua`
- Modify: `MightiePack/Modules/Models/TankAuthority.lua`
- Modify: `MightiePack/Modules/Touchstone/ChestAdvisor/Verdict.lua` (+ regenerate `tools/touchstone-patches/ChestAdvisor__Verdict.lua.patch`)
- Test: `tests/about_even_tiebreak_verdict_spec.lua`

**Interfaces:**
- Consumes: `pkg.Models.TieBreak` / `Verdict.tieBreak` (Task 1).
- Produces:
  - `HA.decide(cand, eq, spec, totals, slotWord, tieCtx)`: when `state == "neu"`, calls `TB.resolveSingleTrack(...)` once and sets `detail.tieBreak = tb` and `detail.healerAuthority.tieBreak = tb`.
  - `CA.decide(cand, eq, spec, totals, slotWord, tieCtx)`: when `state == "neu"`, calls `TB.resolveSingleTrack(...)` once and sets `detail.tieBreak = tb` and `detail.casterAuthority.tieBreak = tb`.
  - `PA.decide(cand, eq, spec, totals, slotWord, weaponMeta, tieCtx)`: when `state == "neu"`, calls `TB.resolveSingleTrack(...)` once and sets `detail.tieBreak = tb` and `detail.physicalAuthority.tieBreak = tb`.
  - `TA.decide(cand, eq, spec, totals, slotWord, tieCtx)`: ONLY when `not gate.upgrade and not gate.sNeg and not gate.tNeg and not (gate.sPos and gate.tNeg) and not (gate.sNeg and gate.tPos)`, calls `TB.resolveTank(...)` once and sets `detail.tieBreak = tb` and `detail.tankAuthority.tieBreak = tb`. NEVER attaches `tieBreak` on Tradeoff (`sPos and tNeg`, `sNeg and tPos`) or net loss (`sNeg` or `tNeg`).
  - `Verdict.evaluate` & `Verdict.compareWeapon`: build lightweight `tieCtx` (`candName`, `wornName`, `setPlan`, `hasEffectSetBonus`, `weaponNumbers`, `isWeapon`, `candProc`, `eqProc`, `slotWord`, `weaponMeta`) without adding top-level locals in `Verdict.lua`, and pass it to the 4 Authorities.
  - `Verdict.orderVerdict`: on explicit tie state (`firstKind == nil` after `universalTiebreak == nil`), calls `Verdict.tieBreak.resolveOrderTie` (if loaded) and attaches `decidedBy = "tiebreak_stamina" | "tiebreak_incumbent"` and `detail.tieBreak` while keeping `verdict = "NOT_UPGRADE"`, `orderOutcome = "no change"`, and existing `reason`.

- [ ] **Step 1:** Write `tests/about_even_tiebreak_verdict_spec.lua` testing end-to-end `Verdict.evaluate` and `Verdict.compareWeapon`:
  - L26 Resto druid Belt of Arugal vs Scaled Leather Belt of the Owl (forward & reversed) through `Verdict.evaluate`: `verdict == "NOT_UPGRADE"`, `detail.tieBreak.winnerItem == "Belt of Arugal"` in BOTH directions, `rung == "modeled_lean"`, `symmetric == true`, `formatHeadline` exact acceptance match!
  - Caster (`MAGE.frost`) and Physical (`WARRIOR.arms`, `ROGUE.combat`) about-even pairs attaching `detail.tieBreak` with `modeled_lean`, `priority_stat` (capped Hit skipped), `stamina`, `incumbent`.
  - Tank (`PALADIN.prot`, `WARRIOR.prot`) across all 3 postures: eligible `about_even` attaches `detail.tieBreak` (`modeled_lean`, `off_track_lean`, posture stat, `incumbent`), while Tradeoff (`sPos + tNeg` under balanced; `sNeg + tPos` under threat-first) and net loss (`sNeg` or `tNeg`) leave `detail.tieBreak == nil`!
  - Weapons through `Verdict.compareWeapon`: dead-heat higher Weapon DPS wins; Arms Warrior slow-MH top-end breaks DPS tie; 2H vs 1H+OH bundle diffs combined stats only.
  - Set-tier crossing through `Verdict.evaluate`: post-ablation delta used, `basis.postAblation == true`, flat-stat set bonus joins `priority_stat`, `rungsEvaluated` annotated `"post-ablation"`.
  - Order-path explicit tie state through `Verdict.orderVerdict`: Stamina wins with `detail.decidedBy == "tiebreak_stamina"`; equal Stamina yields `detail.decidedBy == "tiebreak_incumbent"`; never re-runs priority order.
  - End-to-end Flip Symmetry and No Sign Inversion checks across `Verdict.evaluate`.
- [ ] **Step 2:** Run `lua5.1.exe tests\about_even_tiebreak_verdict_spec.lua` to verify FAIL.
- [ ] **Step 3:** Implement the attachment seams in `HealerAuthority.lua`, `CasterAuthority.lua`, `PhysicalAuthority.lua`, `TankAuthority.lua`, and `Verdict.lua`.
- [ ] **Step 4:** Regenerate `tools/touchstone-patches/ChestAdvisor__Verdict.lua.patch` (preserving header comments), run `python tools/sync_touchstone.py --verify-shipped` (must report `COPY 4 / PATCH 12`), run `luac5.1.exe -p` on all 5 edited files, and run `about_even_tiebreak_verdict_spec.lua` + existing authority/dominance/weapon/order specs. Commit.

---

### Task 3: Tooltip, Upgrades Tab, & UI Surfaces (`ChestAdvisor.lua`, `UpgradesTab.lua` + Patch Lane)

**Files:**
- Modify: `MightiePack/Modules/Touchstone/ChestAdvisor/ChestAdvisor.lua` (+ regenerate `tools/touchstone-patches/ChestAdvisor__ChestAdvisor.lua.patch`)
- Modify: `MightiePack/Modules/Touchstone/UpgradesTab.lua` (+ regenerate `tools/touchstone-patches/UpgradesTab.lua.patch`)
- Test: `tests/about_even_tiebreak_ui_spec.lua`

**Interfaces:**
- Consumes: `row.tieBreak` (from `detail.tieBreak`, Task 2), `Verdict.tieBreak` formatters (Task 1).
- Produces:
  - `ChestAdvisor.lua`: copies `tieBreak` from `detail` into `row.tieBreak`, `row.judgement.tieBreak`, `pairAlt.tieBreak`, and `judgeQuestReward` `row.tieBreak`.
  - `TOOLTIP_UI.wordFor(row)`: returns `"About even"` when `type(row) == "table" and type(row.tieBreak) == "table"` and `row.verdict == "NOT_UPGRADE"`.
  - `TOOLTIP_UI.weighted(row, order, profile)`: ignores `row.decidedBy == "tiebreak_stamina" or row.decidedBy == "tiebreak_incumbent"` so order-path tie-broken rows do not print raw `"decided by tiebreak_incumbent"`.
  - `verdictLines(row, order, profile)`: when `type(row.tieBreak) == "table"` and `row.verdict == "NOT_UPGRADE"`:
    - Emits headline line with `TOOLTIP_AMBER` (`colour = "amber"`), dropping `"Not an upgrade"` prefix: `TOOLTIP_AMBER .. TOOLTIP_PREFIX .. TB.formatHeadline(row.tieBreak)`.
    - When `showDetail`: emits `TB.formatDetailLine(row.tieBreak)` (when `rung ~= "modeled_lean"`) and `TB.formatCaveat(row.tieBreak)` (when `basis.measuredOnly`) as muted `TOOLTIP_GREY` detail lines.
    - Never alters `row.verdict` (`"NOT_UPGRADE"`), `_isUpgrade` (`false`), or `_markKind` (`nil`).
  - `TOOLTIP_UI.rowText(row)`: when `type(row.tieBreak) == "table"` and `row.verdict == "NOT_UPGRADE"`, returns `(TB.formatHeadline(row.tieBreak, { omitPrefix = true }), detailParts)`.
  - `UpgradesTab.lua`: copies `tieBreak = row.tieBreak` onto `tabRow`; tints tie-broken non-upgrade pills using `ledgerTradeoff` (amber pill with `pillText` contrast) instead of `ledgerRefused` red-brown or `ledgerUpgrade` green (strictly via `Theme.lua` ledger tokens).

- [ ] **Step 1:** Write `tests/about_even_tiebreak_ui_spec.lua` verifying:
  - Acceptance example rendered through `ChestAdvisor.tooltipLines`:
    - Forward: `"About even — lean: Belt of Arugal (healing +0.9% · band ±1.5%)"`, `colour == "amber"`, zero `"Not an upgrade"` prefix.
    - Reversed: `"About even — keep Belt of Arugal (healing −0.9% · band ±1.5%)"`, `colour == "amber"`, zero `"Not an upgrade"` prefix.
  - Bag arrow guard: `_isUpgrade(link) == false`, `_markKind(link) == nil`, `GearAPI.IsUpgrade(link) == false` on tie-broken candidate-win row.
  - Non-`modeled_lean` rung (`priority_stat`): `showDetail == true` adds `"tie-break: Belt of Arugal (wins on Healing Power, priority #1)"`; `modeled_lean` adds NO tie-break detail line.
  - Unmeasured leg on losing item: renders `"measured stats only — [Item] has unmeasured [leg]"`.
  - Calibration nudge: headline appends `" · Calibrate [leg] to confirm"`.
  - Order-path `tiebreak_stamina` / `tiebreak_incumbent` renders cleanly without raw `"decided by tiebreak_incumbent"`.
  - `TOOLTIP_UI.wordFor` returns `"About even"` for tie-broken rows and `"Not an upgrade"` for ordinary non-upgrades.
  - `TOOLTIP_UI.rowText` returns clean tie-break headline without forbidden S4 lead words.
  - `UpgradesTab` preserves `tieBreak` on `tabRow` and tints pill amber (`ledgerTradeoff`) without inline RGB literals.
- [ ] **Step 2:** Run `lua5.1.exe tests\about_even_tiebreak_ui_spec.lua` to verify FAIL.
- [ ] **Step 3:** Implement changes in `ChestAdvisor.lua` (zero new top-level locals!) and `UpgradesTab.lua`.
- [ ] **Step 4:** Regenerate `tools/touchstone-patches/ChestAdvisor__ChestAdvisor.lua.patch` and `tools/touchstone-patches/UpgradesTab.lua.patch` (preserving header comments), verify `python tools/sync_touchstone.py --verify-shipped` (`COPY 4 / PATCH 12`), run `luac5.1.exe -p`, `about_even_tiebreak_ui_spec.lua`, `touchstone_s4_labels_spec.lua`, `touchstone_gearfor_switch_spec.lua`, and `theme_tokens_spec.lua`. Commit.

---

### Task 4: Proof Inspector Integration (`ProofInspector/Core.lua`, `ProofInspector/Panel.lua`)

**Files:**
- Modify: `MightiePack/Modules/ProofInspector/Core.lua`
- Modify: `MightiePack/Modules/ProofInspector/Panel.lua`
- Test: `tests/about_even_tiebreak_proof_spec.lua`

**Interfaces:**
- Consumes: `snapshot.detail.tieBreak` (Task 2), `pkg.Models.TieBreak` / `Verdict.tieBreak` (Task 1), `Theme.lua` tokens.
- Produces:
  - `ProofInspector/Core.lua`:
    - `proof.tieBreak = detail.tieBreak` (direct read, NEVER re-derived!).
    - When `type(proof.tieBreak) == "table"` and `snapshot.verdict == "NOT_UPGRADE"`: sets `proof.verdictWord` to `TB.formatHeadline(proof.tieBreak, { compact = true })` (e.g. `"About even — lean: Belt of Arugal"` / `"About even — keep Belt of Arugal"`).
  - `ProofInspector/Panel.lua`:
    - `verdictToken(verdictWord, mode)`: maps `"About even*"` to `"ledgerTradeoff"` (neutral/amber token, zero inline RGB).
    - Directly beneath the Uncertainty Ruler (the band-gate row inside `HOW CLEAR IS THE CALL?`), when `type(proof.tieBreak) == "table"`, renders a `"Band Tie-Break"` step displaying:
      - Step title `"Band Tie-Break"` (plus `"(post-ablation)"` when `tb.basis.postAblation == true`).
      - Every rung in `tb.rungsEvaluated` in order, showing `[decided]` / `[tied]` / `[skipped]` status and note.
      - Unmeasured caveat line if `tb.basis.measuredOnly` (`"measured stats only — [Loser] has unmeasured [leg]"`).
      - Calibration nudge line naming the exact leg(s) (and whether it favors the loser) when `tb.calibrationNudge ~= nil`.
    - Also renders `"Band Tie-Break"` in `ORDER` mode when `proof.tieBreak` is present on an explicit order-path tie.

- [ ] **Step 1:** Write `tests/about_even_tiebreak_proof_spec.lua` verifying:
  - `PI.BuildProof` passes `detail.tieBreak` straight through without re-deriving the winner (proven by injecting a canary `winnerItem` in `detail.tieBreak` and verifying `proof.tieBreak.winnerItem` and `proof.verdictWord` use it verbatim!).
  - `Panel.Show(proof)` renders `"Band Tie-Break"` step under the Uncertainty Ruler showing decided, tied, and skipped rungs from `rungsEvaluated`.
  - Set-tier crossing renders `"post-ablation"` annotation in the Band Tie-Break trace.
  - Unmeasured-leg caveat and calibration nudge leg name both render inside the Band Tie-Break block.
  - `verdictWordFS` uses neutral/amber color token (`ledgerTradeoff`) and does not overlap `contextRoleFS` or scroll content.
  - Order-path tie renders `"Band Tie-Break"` with `stamina` / `incumbent` trace.
- [ ] **Step 2:** Run `lua5.1.exe tests\about_even_tiebreak_proof_spec.lua` to verify FAIL.
- [ ] **Step 3:** Implement changes in `MightiePack/Modules/ProofInspector/Core.lua` and `MightiePack/Modules/ProofInspector/Panel.lua`.
- [ ] **Step 4:** Run `luac5.1.exe -p`, `about_even_tiebreak_proof_spec.lua`, `proof_inspector_core_spec.lua`, `proof_inspector_panel_spec.lua`, `proof_inspector_seam_spec.lua`, and `theme_tokens_spec.lua`. Commit.
