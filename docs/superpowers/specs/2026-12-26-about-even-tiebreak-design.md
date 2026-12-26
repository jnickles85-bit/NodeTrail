# About-Even Tie-Break Design Specification

**Date:** 2026-12-26  
**Status:** Adopted in full by Jeremy (joint design: Bruce + Neon Lean-First refinement)  
**Target Branch:** `feat/about-even-tiebreak` (off `origin/main` @ `e7480b8`)

## 1. Problem Statement

Symmetric "about even" verdicts inside an authority's perturbation band currently never call a winner (e.g. Belt of Arugal vs Scaled Leather Belt of the Owl on a L26 Resto druid reads `+0.9%` one way and `−0.9%` the other, both `"Not an upgrade — about even (healing ±0.9% · band ±1.5%)"`). Players need a deterministic, honest tie-break that calls the better item without falsely marking it as a decisive Upgrade or causing sign inversions.

## 2. Verified Attachment Seams (`origin/main` @ `e7480b8`)

Verified against the repository before coding:

1. **Core Verdict Classification (`MightiePack/Modules/Models/*Authority.lua` + `Verdict.lua`)**:
   - Four pack-owned authority modules perform the band gate + strict dominance classification:
     - `MightiePack/Modules/Models/HealerAuthority.lua` (`HA.decide`, `L446-L528`)
     - `MightiePack/Modules/Models/CasterAuthority.lua` (`CA.decide`, `L420-L499`)
     - `MightiePack/Modules/Models/PhysicalAuthority.lua` (`PA.decide`, `L509-L598`)
     - `MightiePack/Modules/Models/TankAuthority.lua` (`TA.decide`, `L505-L587`)
   - `MightiePack/Modules/Touchstone/ChestAdvisor/Verdict.lua` invokes all four from `Verdict.evaluate` (`L13722-L13837`) and `Verdict.compareWeapon` (`L16270-L16353`), where `candLines`/`eqLines` (item display names), `setPlan` (Phase 2B crossing tiers), and `candNumbers`/`wornNumbers` (weapon DPS & top-end damage) are in scope.
   - `Verdict.pairStatTables` (`Verdict.lua:4091-4121`) already folds priced flat-stat set-tier crossings into `candStats`/`eqStats` when `setBonusAblating == false`, so authority margins are already post-ablation.
   - Explicit order-path tie state sits at `Verdict.orderVerdict` (`Verdict.lua:11850-L11867`) after `firstKind == nil` and `Verdict.universalTiebreak` returns `nil`.
   - Note on token vocabulary: Touchstone's closed verdict token remains `"NOT_UPGRADE"` (`isUpgrade == false`, `auth.state == "neu"`, semantic classification `about_even`), preserving `Marks.lua`, `GearAPI.IsUpgrade`, toasts, and all existing regression tests on `clause` prefixes.

2. **Formatters & UI Surfaces (`ChestAdvisor.lua`, `UpgradesTab.lua`)**:
   - `ChestAdvisor.lua` builds verdict rows at `judgeQuestReward` (`L7789-L7820`), `pairAltRecord` (`L7225-L7260`), bag walk (`L12235-L12310`), and `_inspectPair` (`L9678-L9990`).
   - Tooltip rendering sits in `verdictLines` (`ChestAdvisor.lua:5525-L5760`); UpgradesTab row composition sits in `TOOLTIP_UI.wordFor` (`L2728`), `TOOLTIP_UI.rowText` (`L3411`), and `UpgradesTab.lua` (`buildRows` `L624-L685`, pill tinting `L1665-L1705`).
   - All three vendored files (`Verdict.lua`, `ChestAdvisor.lua`, `UpgradesTab.lua`) are already in the 12-file PATCH lane; zero COPY-lane files are touched, keeping `verify-shipped` at `COPY 4 / PATCH 12`.

3. **Proof Inspector (`ProofInspector/Core.lua`, `ProofInspector/Panel.lua`)**:
   - `ProofInspector/Core.lua` (`buildModeledProof`, `L1010-L1240`) reads `snapshot.detail` directly.
   - `ProofInspector/Panel.lua` (`L1110-L1180`) renders the Uncertainty Ruler (`HOW CLEAR IS THE CALL?`) where the `"Band Tie-Break"` step attaches directly beneath the band-gate row.

## 3. Adopted Tie-Break Specification

### 3.1 Invariant Verdict Semantics
- Verdict classification stays `about_even` (Touchstone token `"NOT_UPGRADE"`, `isUpgrade == false`, `auth.state == "neu"`).
- A `tieBreak` payload attaches **ONCE** inside the core verdict classification pass, immediately after the band gate + strict dominance check settles on `about_even`, before any formatter or serializer runs.
- Headline, detail arithmetic, UpgradesTab, and Proof Inspector all read `tieBreak`; **no UI layer re-derives the winner**.
- No bag arrow for tie-break winners in v1.

### 3.2 Payload Shape
```lua
tieBreak = {
  winner = "candidate" | "worn",
  winnerItem = "<winning item display name>",
  loserItem = "<losing item display name>",
  rung = "modeled_lean" | "off_track_lean" | "weapon_metric" | "priority_stat" | "stamina" | "incumbent",
  symmetric = true | false, -- false ONLY when rung == "incumbent"
  basis = {
    deltaPct = number,      -- signed %, e.g. 0.9 or -0.9
    bandPct = number,       -- %, e.g. 1.5
    floorPct = 0.25,        -- fixed dead-heat floor
    measuredOnly = boolean, -- true if losing item carries unmeasured leg(s)
    unmeasuredLegs = { string... } | nil,
    postAblation = boolean, -- true when set-tier crossing was folded
    axisLabel = string,     -- "healing" | "caster DPS" | "physical DPS" | "survival" | "threat"
    secondaryDeltaPct = number | nil,
    secondaryBandPct = number | nil,
    secondaryAxisLabel = string | nil,
    statWord = string | nil,
    statLabel = string | nil,
    priorityRank = number | nil,
    deltaStat = number | nil,
  },
  calibrationNudge = nil | {
    legs = { string... },
    metricIds = { string... },
    favorsLoser = boolean,
    primaryLeg = string,
  },
  rungsEvaluated = {
    { rung = string, status = "decided" | "tied" | "skipped", winner = "candidate"|"worn"|nil, note = string },
    ...
  },
}
```

### 3.3 Modeled Single-Track Ladder
1. **Modeled Lean (`modeled_lean`)**: `|delta| >= 0.25%` (fixed dead-heat floor) → positive side wins (`margin > 0` → `"candidate"`, `margin < 0` → `"worn"`). `symmetric = true`.
2. **Dead-Heat Core (`|delta| < 0.25%`)**:
   - **Weapon Base-Metric Check (`weapon_metric`, modeled weapons only)**: Higher `WeaponDps` wins; on DPS tie for slow-MH specs (Arms, Ret, Enhancement MH, Rogue MH, Marksmanship/Survival Hunter ranged), higher top-end (`maxDamage`) wins. 2H vs 1H+OH diffs the combined bundle only. `symmetric = true`.
   - **Effective Top-Priority Stat (`priority_stat`)**: First **uncapped** priority stat in the spec's priority order where the pair differs cleanly (skipping capped stats via `Verdict.currentCapPercent`/`currentCapValue` + `clampedWindowDelta` symmetrically, skipping Stamina so Rung 3 owns it cleanly on non-tank specs, and skipping this rung if a proc/effect set bonus crossed). Flat-stat set bonuses are already folded in and join this diff. `symmetric = true`.
   - **Stamina (`stamina`)**: Higher Stamina; global, all levels. `symmetric = true`.
   - **Incumbent (`incumbent`)**: Worn item stays; only direction-dependent rung, dead last. `symmetric = false`.

### 3.4 Tank Dual-Track Ladder
- **Never** tie-break across a Tradeoff verdict or decisive loss. Eligible **only** when the primary track is inside its band and the secondary track is not forcing a Tradeoff or decisive net loss (`not gate.upgrade and not gate.sNeg and not gate.tNeg and not (gate.sPos and gate.tNeg) and not (gate.sNeg and gate.tPos)`).
- Ladder:
  1. **Primary-track lean (`modeled_lean`)**: `|primaryMargin| >= 0.25%` → positive side wins.
  2. **Secondary-track lean (`off_track_lean`)**: `|secondaryMargin| >= 0.25%` → positive side wins.
  3. **Posture-aware dead-heat stat (`priority_stat`)**:
     - Survival / Balanced posture: uncapped `Defense`, then `Armor` (combined `Armor + BonusArmor`), then `Stamina`.
     - Threat posture (`threat-first`): uncapped `Hit`, `Expertise`, then spec's threat stat (`SpellPower`/`HolyPower` for Prot Paladin; `Strength`/`Agility`/`Crit`/`AttackPower` for Warrior/Bear).
  4. **Incumbent (`incumbent`)**: worn stays (`symmetric = false`).

### 3.5 Edge Rulings
- **Order-path pairs**: Modeled ladder does NOT apply. Only on an explicit order-path tie state (`firstKind == nil` after `universalTiebreak == nil` in `Verdict.orderVerdict`), run **Stamina → Incumbent** under `decidedBy` provenance (`"tiebreak_stamina"` / `"tiebreak_incumbent"`). Never re-run priority order there.
- **Set-tier crossings**: Lean uses the **post-ablation** delta (already folded by `pairStatTables`). Dead-heat core: flat-stat set bonuses join `priority_stat`; proc/effect set bonuses skip `priority_stat` → `stamina` → `incumbent`. Proof trace annotated `"post-ablation"`.
- **Unmeasured leg on losing item**: Still name the measured winner; set `basis.measuredOnly = true` and print caveat `"measured stats only — [LoserItem] has unmeasured [leg]"`.
- **Calibration nudge**: Only when an unmeasured/uncalibrated leg on this pair is wide enough that measuring it would likely push `|delta|` outside the band. Headline gets compact tail `" · Calibrate [leg] to confirm"`; Proof Inspector names the exact leg and whether it favors the loser. Never withholds the winner.

### 3.6 Wording & Visuals
- Drop `"Not an upgrade"` prefix on tie-broken pairs.
- Candidate wins: `"About even — lean: [Item] (<metrics>)"`
- Worn wins: `"About even — keep [Worn] (<metrics>)"`
- Neutral/amber color (`TOOLTIP_AMBER` in tooltips, `ledgerTradeoff` in UpgradesTab & Proof Inspector) — neither Upgrade green nor Downgrade red.
- When `rung ~= "modeled_lean"`, detail adds one short reason line: `"tie-break: [Item] (wins on Healing Power, priority #1)"` (or `wins on Stamina`, `wins on Weapon DPS`, `wins on top-end damage`, `wins on threat lean`, `incumbent kept`).
- **Acceptance example (L26 Resto druid, Belt of Arugal vs Scaled Leather Belt of the Owl)**:
  - Forward hover: `"About even — lean: Belt of Arugal (healing +0.9% · band ±1.5%)"`
  - Reversed hover: `"About even — keep Belt of Arugal (healing −0.9% · band ±1.5%)"`

### 3.7 Required Invariants
1. **Flip Symmetry**: Every symmetric rung (`symmetric == true`) names the exact same `winnerItem` when candidate and worn are swapped.
2. **No Sign Inversion**: On any single-track modeled pair with `|delta| >= 0.25%`, `winner` strictly matches `delta`'s sign (`delta > 0` → `"candidate"`, `delta < 0` → `"worn"`).
