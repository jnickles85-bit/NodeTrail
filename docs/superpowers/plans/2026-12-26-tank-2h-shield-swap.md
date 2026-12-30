# Tank 2H-to-1H+Shield Swap in Best in Bags Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make Best in Bags evaluate and rank bagged `1H + shield/off-hand` bundles against a worn 2H for Protection Paladin and Protection Warrior, with honest shield-gated scoring and clear blocker disclosures when weapon candidates are absent.

**Architecture:** Extend `Tank.prepareScorer` and `Threat.prepareScorer` with an opt-in `mode.baseOhIsShield` flag and per-candidate `netStatDelta._weaponCfg.ohIsShield` state so shield-only survival/threat channels (Block, Seal of Fury absorb, Holy Shield, Reckoning, Shield Slam, Revenge block procs) turn off on the 2H incumbent and turn on for `1H + shield` bundles. Wire a tightly scope-guarded `useTank2HBundle` path in `BestSet.lua` (reusing `makeWeaponBundleStage`, beam search, downside gate, and atomic cross-config pruning) plus rider disclosure in `BestSet.lua` and `BestSetView.lua`.

**Tech Stack:** Lua 5.1.5 (`C:\Users\Player\tools\lua51\lua5.1.exe`), luac 5.1 (`C:\Users\Player\tools\lua51\luac5.1.exe`), standalone Lua spec harness under `tests/`.

**Spec:** `docs/superpowers/specs/2026-12-26-tank-2h-shield-swap-design.md`

## Global Constraints

- Lua 5.1 syntax and compatibility (`lua5.1.exe` / `luac5.1.exe`). Zero edits to vendored Touchstone files (`tools/sync_touchstone.py --verify-shipped` stays clean).
- Zero behaviour change for Druid Bear (2H or 1H), 1H-worn Prot Paladin / Prot Warrior, Physical cross-config bundles, Caster/Healer stat-stick bundles, and every existing caller that omits `mode.baseOhIsShield`.
- Verbatim empty-bags rider string: `"Weapons weren't judged: you're wearing a two-hander and have no one-hander or shield in your bags"` (stored as `BS.TANK_2H_NO_WEAPONS_NOTE`).
- Shield-only (no 1H) rider string: `"Weapons weren't judged: you're wearing a two-hander and have no one-hander in your bags"` (stored as `BS.TANK_2H_NO_1H_NOTE`). Never produce a silent about-even when weapons couldn't be judged.
- Existing `best_set_engine_spec.lua` Spec #12 (`wornBySlot[16]` 2H without DPS/speed lines, shield-only bags -> `lockedSlots[16] == "weapon_locked"`, `lockedSlots[17] == "weapon_locked"`, no shield proposed) must continue passing without weakening its assertions.
- Run tests with `C:\Users\Player\tools\lua51\lua5.1.exe <spec>`.

## Review Focus

- **Live 2H totals (`blockChance == 0`, `blockValue == 0`):** On the live WoW client while wearing a 2H, `GetBlockChance()` and `GetShieldBlock()` return `0`; transitioning `ohIsShield: false -> true` must still grant base shield block chance in `Tank.lua` and `Threat.lua` so shields without `+Block Rating` unlock Block, Holy Shield, and Reckoning (tested in Task 1 & Task 2).
- **Holdable (off-hand frill) vs Shield (`INVTYPE_HOLDABLE` vs `INVTYPE_SHIELD`):** A holdable is NOT a shield (`ohIsShield = false`); it must NOT unlock shield-gated survival/threat channels and must NOT Pareto-dominate a shield in `prefilterPairCandidates` or `pruneBundleOptions` (tested in Task 2).
- **Prune-pass atomicity and `_weaponCfg` reversion:** When a winning proposal contains `(1H, shield)` plus an armour swap (e.g., ring), the prune pass must treat `(1H, shield)` as an atomic `crossConfigBundle` and revert `net._weaponCfg = baseWeaponCfg` when testing dropping the bundle (tested in Task 2).
- **Mutating shared `ZERO_DELTA` tables:** Attaching `ohIsShield` to delta tables in `Tank.lua` / `Threat.lua` must never mutate module-level `ZERO_DELTA` / `ZERO_WARRIOR_DELTA` constants (tested in Task 1).
- **3.4–3.8s 2H speed edge cases:** Both `Tank.prepareScorer` and `Threat.prepareScorer` (Paladin & Warrior) must return finite positive outputs and valid bands for 3.4–3.8s 2H incumbents and 1.6–2.8s 1H candidates (tested in Task 1).

---

### Task 1: Shield-Gated `ohIsShield` Support in Tank and Threat Scorers

**Files:**
- Modify: `MightiePack/Modules/Models/Tank.lua:840-960, 1055-1155`
- Modify: `MightiePack/Modules/Models/Threat.lua:1100-1240, 2890-3045, 3290-3445`
- Test: `tests/best_set_prepare_scorer_tank_spec.lua`

**Interfaces:**
- Consumes: existing `Tank.prepareScorer(spec, totals, mode)` and `Threat.prepareScorer(spec, totals, mode)`
- Produces:
  - `Tank.prepareScorer(spec, totals, mode)` honors `mode.baseOhIsShield` (boolean; omitted/`nil`/`true` keeps exact existing behavior; `false` prices baseline without a shield). `scoreDelta(net)` and `evaluateDelta(net)` read optional `net._weaponCfg.ohIsShield` (boolean, defaults to `baseOhIsShield`).
  - `Threat.prepareScorer(spec, totals, mode)` honors `mode.baseOhIsShield` (boolean; omitted/`nil`/`true` keeps exact existing behavior; `false` prices baseline without a shield). `scoreDelta(net)` and `evaluateDelta(net)` read optional `net._weaponCfg.ohIsShield` (boolean, defaults to `baseOhIsShield`).

- [ ] **Step 1: Write failing TDD tests in `tests/best_set_prepare_scorer_tank_spec.lua`**

Append a new test section at the end of `tests/best_set_prepare_scorer_tank_spec.lua` testing:
1. **Paladin `Tank.prepareScorer` with `baseOhIsShield = false`:**
   - Baseline (`{}`) has `baseMeta.blockTerm == 1.0` and `baseMeta.absorbTerm == 1.0` even when `totals.tank.blockChance == 16` and `totals.tank.blockValue == 85` (2H gets zero free block and zero free SoF absorb).
   - Scoring a candidate with `_weaponCfg = { ohIsShield = true }` + shield stats (`Armor = 2000, Block = 55, WeaponDps = -17, WeaponSpeed = -1.6`) produces `cp.blockTerm > 1.0` and `cp.absorbTerm > 1.0`, and `evaluateDelta` includes boss-swing/SoF perturbations in a finite positive margin (`minMargin > 0.10`).
   - With live 2H totals (`totals.tank.blockChance = 0, blockValue = 0`) and a shield with `Armor = 1600, Block = 32` (zero `BlockChance` rating), `_weaponCfg = { ohIsShield = true }` still yields `cp.blockTerm > 1.0` (Classic base shield block chance restored).
   - Scoring a candidate with `_weaponCfg = { ohIsShield = false }` (e.g., holdable or 1H-only) keeps `cp.blockTerm == 1.0` and `cp.absorbTerm == 1.0`.
2. **Paladin `Threat.prepareScorer` with `baseOhIsShield = false`:**
   - Baseline (`{}`) has `baseMeta.holy_shield == 0` and `baseMeta.reckoning == 0` even when `totals.tank.blockChance == 16`.
   - Candidate with `_weaponCfg = { ohIsShield = true }` has `cp.holy_shield > 0` and `cp.reckoning > 0` — both when `totals.tank.blockChance == 16` AND when live `totals.tank.blockChance == 0`.
   - Candidate with `_weaponCfg = { ohIsShield = false }` keeps `cp.holy_shield == 0` and `cp.reckoning == 0`.
   - Balanced-gate probe on Jeremy's Prot Paladin L60 & L48 Dungeon cases (2H 3.6s vs 1H 2.0s + shield with live `blockChance = 0, blockValue = 0`): `sEv.minMargin > 0.005` AND `not (tEv.maxMargin < 0 or tEv.margin < -tEv.band)` (passes Balanced gate!).
3. **Warrior `Threat.prepareScorer` with `baseOhIsShield = false`:**
   - Baseline (`{}`) at L60 has `baseMeta.shield_slam == 0` and `baseMeta.revenge` strictly lower than a `baseOhIsShield = true` scorer's `baseMeta.revenge`.
   - Candidate with `_weaponCfg = { ohIsShield = true }` + shield `Block = 55` has `cp.shield_slam > 0` and higher `cp.revenge`, yielding a decisive positive threat margin against a 3.6s 2H.
   - Candidate with `_weaponCfg = { ohIsShield = false }` keeps `cp.shield_slam == 0`.
4. **3.4–3.8s 2H speed audit & non-mutation guard:**
   - Test speeds `3.4`, `3.6`, `3.8` on both Paladin and Warrior `Tank.prepareScorer` + `Threat.prepareScorer`: finite positive `baseM`, valid bands, and subsequent calls to a default scorer (omitting `baseOhIsShield`) match pre-existing behavior identically (verifying `ZERO_DELTA` / `ZERO_WARRIOR_DELTA` were never mutated).

- [ ] **Step 2: Run test to verify RED**

Run: `C:\Users\Player\tools\lua51\lua5.1.exe tests/best_set_prepare_scorer_tank_spec.lua`
Expected: FAIL on the new `baseOhIsShield = false` assertions (existing 276 checks pass; new assertions fail because `Tank.lua` and `Threat.lua` do not gate on `ohIsShield` yet).

- [ ] **Step 3: Implement `ohIsShield` gating in `MightiePack/Modules/Models/Tank.lua`**

In `Tank.lua`:
- In `computeOutput(tk, prof, ctx, d, p, mitFn)`:
  - Compute `local baseHasShield = (tk.baseOhIsShield ~= false)` and `local hasShield = (d.ohIsShield ~= nil) and (d.ohIsShield == true) or baseHasShield`.
  - Gate block mitigation on `if prof.canBlock and hasShield then`. Inside it:
    - If `not baseHasShield and (not num(tk.blockChance) or tk.blockChance <= 0)`:
      `bcPct = math.max(0, 5.0 + 0.04 * (defSkill - 5 * attackerLevel)) + d.dBlockChancePct`
    - Else keep exact existing `bcPct = (num(tk.blockChance) and tk.blockChance or 0) + d.dBlockChancePct + d.dDefense * 0.04`.
  - Gate Seal of Fury absorb on `if tk.soFActive and hasShield then`.
- In `perturbations(tk, prof, d)`:
  - Compute `local baseHasShield = (tk.baseOhIsShield ~= false)` and `local shieldChanged = (d.ohIsShield ~= nil) and ((d.ohIsShield == true) ~= baseHasShield)`.
  - Include boss swing ±25% when `prof.canBlock and (shieldChanged or d.dBlock ~= 0 or d.dBlockChancePct ~= 0 or d.dStr ~= 0 or d.dDefense ~= 0)`.
  - Include SoF perturbations when `tk.soFActive and (shieldChanged or d.dSoFPerSwing ~= 0 or (d.dWeaponSpeed or 0) ~= 0)`.
- In `T.prepareScorer(spec, totals, mode)`:
  - Set `effTk.baseOhIsShield = (type(mode) ~= "table" or mode.baseOhIsShield ~= false)`.
  - Add a local helper `deltaFromNet(netStatDelta)` that builds a fresh `candD = buildCandDelta(net or {}, nil, effTk.soFActive, modeledWeapon)` and sets `candD.ohIsShield = (type(net) == "table" and type(net._weaponCfg) == "table" and net._weaponCfg.ohIsShield ~= nil) and (net._weaponCfg.ohIsShield == true) or effTk.baseOhIsShield`. Use `deltaFromNet` in both `scoreDelta` and `evaluateDelta`. Never mutate `ZERO_DELTA`.

- [ ] **Step 4: Implement `ohIsShield` gating in `MightiePack/Modules/Models/Threat.lua`**

In `Threat.lua`:
- In Paladin `computeThreat(snap, sheet, ctx, d, p)`:
  - `local hasShield = (d.ohIsShield ~= false)`
  - If `hasShield`:
    - Determine `local baseBC`: when `d.baseOhIsShield == false` and `(not num(snap.blockChance) or snap.blockChance <= 0)`, use `sheet.reference.blockChance or 5`; otherwise keep exact existing `snap.blockChance or sheet.reference.blockChance or 0`.
    - Compute `bcPct`, `blockEvents`, and `reckonEvents` as before.
  - Else (`not hasShield`): `blockEvents = 0`, `reckonEvents = 0`.
- In Warrior `computeWarriorThreat(snap, sheet, ctx, d, p)`:
  - `local hasShield = (d.ohIsShield ~= false)`
  - When computing ability `rate`:
    - If `id == "shield_slam" and not hasShield` then `rate = 0`.
    - If `a.rateKind == "revenge"`: when `not hasShield`, use `math.min(T.WARRIOR_REVENGE_RATE_CAP, ((sheet.reference.dodge or 4) + (sheet.reference.parry or 5)) / 100)`; when `hasShield`, keep `sheet.revengeRate or 0`.
- In `T.prepareScorer(spec, totals, mode)`:
  - `local baseOhIsShield = (type(mode) ~= "table" or mode.baseOhIsShield ~= false)`
  - Build a fresh `baseZeroDelta` copying `kit.zeroDelta` with `ohIsShield = baseOhIsShield` and `baseOhIsShield = baseOhIsShield`. Use `baseZeroDelta` for `baseM` and `perturbEntries[i].base` (never mutate `kit.zeroDelta`).
  - In `deltaFromNet(netStatDelta)`: when `type(netStatDelta) ~= "table"`, return `baseZeroDelta`; otherwise call `kit.buildDelta(netStatDelta, EMPTY_STATS, activeMode)` and attach `d.ohIsShield` (from `netStatDelta._weaponCfg.ohIsShield` if present, else `baseOhIsShield`) and `d.baseOhIsShield = baseOhIsShield`.

- [ ] **Step 5: Run tests to verify GREEN and syntax check**

Run:
`C:\Users\Player\tools\lua51\luac5.1.exe -p MightiePack/Modules/Models/Tank.lua MightiePack/Modules/Models/Threat.lua`
`C:\Users\Player\tools\lua51\lua5.1.exe tests/best_set_prepare_scorer_tank_spec.lua`
`C:\Users\Player\tools\lua51\lua5.1.exe tests/touchstone_a7d_phase1a_weapons_spec.lua`
`C:\Users\Player\tools\lua51\lua5.1.exe tests/touchstone_a7d_phase1b_paladin_weapons_spec.lua`
Expected: 0 failures across all three specs, pristine output.

- [ ] **Step 6: Commit Task 1**

```bash
git add MightiePack/Modules/Models/Tank.lua MightiePack/Modules/Models/Threat.lua tests/best_set_prepare_scorer_tank_spec.lua
git commit -m "feat(tank): gate shield-only survival and threat channels on ohIsShield"
```

---

### Task 2: Wire Tank 2H-to-1H+Shield Bundle Search, Blocker Riders, and UI Disclosure

**Files:**
- Modify: `MightiePack/Modules/Models/BestSet.lua`
- Modify: `MightiePack/Modules/Window/BestSetView.lua`
- Create: `tests/best_set_tank_2h_swap_spec.lua`
- Modify: `tests/best_set_view_spec.lua`
- Modify: `CHANGELOG.md`

**Interfaces:**
- Consumes: Task 1's `Tank.prepareScorer` and `Threat.prepareScorer` (`mode.baseOhIsShield = false`, `net._weaponCfg = { ohIsShield = true|false }`).
- Produces:
  - `BS.TANK_2H_NO_WEAPONS_NOTE = "Weapons weren't judged: you're wearing a two-hander and have no one-hander or shield in your bags"`
  - `BS.TANK_2H_NO_1H_NOTE = "Weapons weren't judged: you're wearing a two-hander and have no one-hander in your bags"`
  - `BS.FindBestSet(input)` returns `result.weaponNote` (string or `nil`) and surfaces `weaponBlocker` in `result.reason` on `nothing_searchable` and `about_even`; judges `1H + shield/off-hand` bundles for Prot Paladin and Prot Warrior wearing a 2H.
  - `BestSetView.lua` renders `res.weaponNote` on proposal panels (`panel.weaponNoteLabel`) and exposes `BSV.State().weaponNote`.

- [ ] **Step 1: Write failing TDD tests in `tests/best_set_tank_2h_swap_spec.lua` and `tests/best_set_view_spec.lua`**

Create `tests/best_set_tank_2h_swap_spec.lua` covering the full test matrix + Review Focus:
1. **Core (RED):** Prot Paladin L60 & L48, Dungeon/Balanced, wearing 2H (live totals `blockChance = 0, blockValue = 0`), 1H sword + shield in bags -> `status == "proposal"`, slots 16 & 17 unlocked, proposes the 1H sword (slot 16) and shield (slot 17) by exact item ID/name, `stats.evaluatedStates > 1`, `weaponNote == nil`.
2. **Prot Warrior parity:** Prot Warrior L60, Dungeon/Balanced, wearing 2H, 1H + shield in bags -> `status == "proposal"`, proposes 1H + shield by name, `stats.evaluatedStates > 1`.
3. **Multiple combos:** 2× 1H weapons + 2× shields in bags (4 combos + 1H-only) -> all 4 `(1H, shield)` bundles evaluated (`stats.evaluatedStates >= 5`), best 1H + best shield proposed by name (test both bag orderings to verify Pareto/prefilter fairness).
4. **Gate rejection:** Strong 2H (e.g., 75 DPS 3.6s +40 Str +40 Sta +50 SP) vs very weak 1H (14 DPS 2.6s) + tiny shield (200 Armor +5 Block) -> `status == "about_even"`, `cause == "under_gate"`, WITH `stats.evaluatedStates >= 2` (bundles counted in judged pool) and `weaponNote == nil`.
5. **1H-only (no shield) and Holdable (frill, not shield):**
   - Bag has only a 1H weapon (no shield/holdable) -> `(1H, nil)` scored cleanly without crashing, `oh = nil` handled cleanly (`stats.evaluatedStates >= 2`).
   - Bag has a 1H + Holdable (`INVTYPE_HOLDABLE`, high Stamina) AND a 1H + Shield (`INVTYPE_SHIELD`) -> Holdable does NOT unlock shield-gated value and does NOT Pareto-dominate the Shield; the `(1H, Shield)` bundle wins!
6. **Prune-pass atomicity:** Bag has a winning `(1H, Shield)` bundle PLUS a ring upgrade -> both the 1H and shield stay paired atomically (never drops only one half of the 2H->1H+shield bundle); and when a chest upgrade is huge while a marginal `(1H, Shield)` bundle fails pruneEps, dropping the bundle drops BOTH 16 & 17 together cleanly.
7. **Rider disclosures:**
   - Empty bags (no 1H, no shield) -> `lockedSlots[16] == "weapon_locked"`, `lockedSlots[17] == "weapon_locked"`, `weaponNote == "Weapons weren't judged: you're wearing a two-hander and have no one-hander or shield in your bags"`, `reason` contains that exact string.
   - Non-weapon bag item only (e.g. weak ring that loses, causing `about_even`) -> `status == "about_even"`, `weaponNote == BS.TANK_2H_NO_WEAPONS_NOTE`, `reason` contains the verbatim rider (never a silent about-even!).
   - Shield-only in bags (no 1H) -> no crash, `lockedSlots[16] == "weapon_locked"`, `lockedSlots[17] == "weapon_locked"`, `weaponNote == BS.TANK_2H_NO_1H_NOTE`, `reason` contains `weaponNote`.
   - Non-weapon winning upgrade (e.g., strong ring) + no 1H/shield -> `status == "proposal"` for the ring AND `weaponNote == BS.TANK_2H_NO_WEAPONS_NOTE`.
8. **Guards (zero behaviour change):**
   - Druid Bear wearing 2H -> `lockedSlots[16] == nil`, `lockedSlots[17] == "weapon_locked"`, picks 2H upgrade, ignores 1H/shield, `weaponNote == nil`.
   - Prot Paladin & Prot Warrior wearing 1H + Shield -> `lockedSlots[16] == nil`, `lockedSlots[17] == nil`, ignores bagged 2H, `weaponNote == nil`.

In `tests/best_set_view_spec.lua`, add a section verifying:
- When a `proposal` result carries `weaponNote`, `BSV.State().weaponNote` equals that note and `host.bestSetPanel.weaponNoteLabel` is shown with that text.
- When a subsequent `about_even` or clean `proposal` result has `weaponNote == nil`, `weaponNoteLabel` is hidden and cleared.

- [ ] **Step 2: Run new specs to verify RED**

Run:
`C:\Users\Player\tools\lua51\lua5.1.exe tests/best_set_tank_2h_swap_spec.lua`
`C:\Users\Player\tools\lua51\lua5.1.exe tests/best_set_view_spec.lua`
Expected: FAIL (Core RED: `best_set_tank_2h_swap_spec.lua` fails because slots 16 & 17 are `weapon_locked` and riders don't exist; `best_set_view_spec.lua` fails because `weaponNoteLabel` / `state.weaponNote` don't exist).

- [ ] **Step 3: Implement `useTank2HBundle` and blocker riders in `MightiePack/Modules/Models/BestSet.lua`**

Implement in `BestSet.lua`:
1. Export constants `BS.TANK_2H_NO_WEAPONS_NOTE` and `BS.TANK_2H_NO_1H_NOTE` with the exact Global Constraints copy.
2. Add `weaponNote = nil` to `makeBaseResult`.
3. In `dominatesSingle(a, b, pricedList)`: add `if (a.isShield == true) ~= (b.isShield == true) then return false end`.
4. In `weaponCfgsCompatibleForDom(wa, wb)`: add `if (wa.ohIsShield == true) ~= (wb.ohIsShield == true) then return false end`.
5. Update `makeWeaponBundleStage(...)` to accept `isTank2HBundle` (as the final parameter, defaulting to `false`):
   - When `isTank2HBundle` is true, build `weaponCfg = { ohIsShield = (not ohEntry.isEmpty) and (ohEntry.item.isShield == true) }` for every `(mhEntry, ohEntry)` option.
   - Note: `allow2H` is passed as `false` and `canDW` as `false` for `useTank2HBundle`.
6. In `BS.FindBestSet`:
   - Add local `useTank2HBundle = false`, `weaponBlocker = nil`.
   - Add a small local helper `scanBagsForTank2H(rawBags)` that checks whether `rawBags` contains any usable 1H MH candidate (`INVTYPE_WEAPON`, `INVTYPE_WEAPONMAINHAND`, or slotHint 16 non-2H) and any usable OH armour candidate (`INVTYPE_SHIELD`, `INVTYPE_HOLDABLE`).
   - In the `elseif authority == "tank" and (spec.class == "WARRIOR" or spec.class == "PALADIN") then` branch:
     - Keep `not worn16Is2H` byte-identical.
     - When `type(raw16) == "table" and worn16Is2H`:
       - Parse `item16 = parseItem(raw16, "worn", true)`.
       - If `item16 == nil or item16.secret or item16.unreadable`: `lockedSlots[16] = "unreadable_worn"; lockedSlots[17] = "weapon_locked"`.
       - Elseif `item16.sup ~= nil`: `lockedSlots[16] = "suppressive_worn"; lockedSlots[17] = "weapon_locked"`.
       - Elseif `not num(item16.stats.WeaponDps) or item16.stats.WeaponDps <= 0 or not num(item16.stats.WeaponSpeed) or item16.stats.WeaponSpeed <= 0`:
         - Check `hasAny1H, hasAnyOH = scanBagsForTank2H(input.bagItems)`:
           - If `not hasAny1H`: lock 16 & 17 as `"weapon_locked"` and set `weaponBlocker = hasAnyOH and BS.TANK_2H_NO_1H_NOTE or BS.TANK_2H_NO_WEAPONS_NOTE` (preserves Spec #12!).
           - Else: `lockedSlots[16] = "unreadable_worn"; lockedSlots[17] = "weapon_locked"`.
       - Elseif `not classifier.inspectItem(item16.stats, "modeled")`: `lockedSlots[16] = "refused_worn"; lockedSlots[17] = "weapon_locked"`.
       - Else:
         - `preParsedBundle16 = item16`
         - `useTank2HBundle = true`
         - `baseWeaponCfg = { ohIsShield = false }`
         - `wornWeapon = { dps = item16.stats.WeaponDps, speed = item16.stats.WeaponSpeed, is2H = true, isDagger = false }`
   - In `authority == "tank"` scorer preparation:
     - When `useTank2HBundle`: pass `tankMode = { am1 = true, unmeasured = BEST_SET_MODE.unmeasured, modeledWeapon = true, wornWeapon = wornWeapon, baseOhIsShield = false }` and `threatMode = { modeledWeapon = true, wornWeapon = wornWeapon, baseOhIsShield = false }`.
     - On `incomplete_totals` failure when `useTank2HBundle`: degrade cleanly (`lockedSlots[16] = "unreadable_worn"`, `lockedSlots[17] = "weapon_locked"`, `useTank2HBundle = false`, `preParsedBundle16 = nil`, `baseWeaponCfg = nil`, re-prepare with `BEST_SET_TANK_MODE` / `nil`).
   - In worn slot parsing:
     - When `s == 16 and useTank2HBundle and preParsedBundle16 ~= nil`: attach `equipSlot = 16`, `isModeledWeapon = true`, `pricedVec = buildPricedVec(item.stats, pricedList, false, false)`, `parsedWorn[16] = item`.
   - `local useWeaponBundle = useStatStickBundle or usePhysicalBundle or useTank2HBundle`
   - In bag parsing under `elseif useWeaponBundle ...`:
     - `candIs2H`: unchanged guard `(useStatStickBundle or isCrossConfigMelee)` -> tanks skip 2H bag candidates.
     - `candIs1HMH`: add `elseif useTank2HBundle` branch (or share the DPS/speed check with `isStatStickWeapon = false` in `buildPricedVec` so `WeaponDps` and `WeaponSpeed` ARE in `item.pricedVec`!).
     - `candIsOHArmour`: widen guard to `if useStatStickBundle or isCrossConfigMelee or useTank2HBundle then`, set `item.isShield = (loc == "INVTYPE_SHIELD")` and add to `bundleOHArmour`.
   - When building the bundle stage:
     - If `useTank2HBundle and #bundle1HMH == 0`:
       - `lockedSlots[16] = "weapon_locked"; lockedSlots[17] = "weapon_locked"`
       - `weaponBlocker = (#bundleOHArmour > 0) and BS.TANK_2H_NO_1H_NOTE or BS.TANK_2H_NO_WEAPONS_NOTE`
     - Else pass `useTank2HBundle` as the last argument to `makeWeaponBundleStage`.
   - Beam init: `if (usePhysicalBundle or useTank2HBundle) and baseWeaponCfg ~= nil then initNet._weaponCfg = baseWeaponCfg end`.
   - Prune pass `revertWeaponCfgForDrop`: `if not (usePhysicalBundle or useTank2HBundle) or type(baseWeaponCfg) ~= "table" then return end`.
   - Result wiring (`nothing_searchable`, `about_even`, `proposal`):
     - Set `r.weaponNote = weaponBlocker`.
     - On `nothing_searchable`: if `weaponBlocker ~= nil`, `r.reason = weaponBlocker`.
     - On `about_even`: if `weaponBlocker ~= nil`, `r.reason = r.reason .. " " .. weaponBlocker`.

- [ ] **Step 4: Wire `weaponNote` display in `MightiePack/Modules/Window/BestSetView.lua` and update `CHANGELOG.md`**

In `BestSetView.lua`:
- Track `weaponNote = nil` in `state`.
- Create `panel.weaponNoteLabel` in `BSV.build(host)` styled with `warning` or `ledgerMuted` token color (small font, left-justified, hidden initially).
- On `proposal` render: if `type(res.weaponNote) == "string" and res.weaponNote ~= ""`, position and show `panel.weaponNoteLabel` between `ignoredLabel` and `enchantLabel`, advancing `y = y - 18`, and store `state.weaponNote = res.weaponNote`; else hide/clear.
- On non-proposal render: hide/clear `panel.weaponNoteLabel` and set `state.weaponNote = (type(res) == "table" and type(res.weaponNote) == "string" and res.weaponNote ~= "") and res.weaponNote or nil`.
- Expose `weaponNote = state.weaponNote` in `BSV.State()`.

In `CHANGELOG.md`:
- Add a concise bullet under `[Unreleased]` describing Best in Bags judging bagged 1H + shield/off-hand bundles against a worn 2H for Prot Paladin and Prot Warrior.

- [ ] **Step 5: Run tests and syntax check**

Run:
`C:\Users\Player\tools\lua51\luac5.1.exe -p MightiePack/Modules/Models/BestSet.lua MightiePack/Modules/Window/BestSetView.lua`
`C:\Users\Player\tools\lua51\lua5.1.exe tests/best_set_tank_2h_swap_spec.lua`
`C:\Users\Player\tools\lua51\lua5.1.exe tests/best_set_engine_spec.lua`
`C:\Users\Player\tools\lua51\lua5.1.exe tests/best_set_view_spec.lua`
`C:\Users\Player\tools\lua51\lua5.1.exe tests/touchstone_a7d_phase1a_weapons_spec.lua`
`C:\Users\Player\tools\lua51\lua5.1.exe tests/touchstone_a7d_phase1b_paladin_weapons_spec.lua`
`C:\Users\Player\tools\lua51\lua5.1.exe tests/touchstone_a7d_phase2_weapons_spec.lua`
Expected: 0 failures across all specs, pristine output.

- [ ] **Step 6: Commit Task 2**

```bash
git add MightiePack/Modules/Models/BestSet.lua MightiePack/Modules/Window/BestSetView.lua tests/best_set_tank_2h_swap_spec.lua tests/best_set_view_spec.lua CHANGELOG.md
git commit -m "feat(bestset): judge 1H+shield bundles against worn 2H for Prot Paladin and Warrior"
```
