# Tank 2H-to-1H+Shield Swap in Best in Bags — Design Spec

**Date:** 2026-12-26
**Base commit:** `b80ca3d` (`origin/main`)
**Scope:** Best in Bags (`BestSet.lua`, `Tank.lua`, `Threat.lua`, `BestSetView.lua`)

## Problem

When a Protection Paladin or Protection Warrior is wearing a two-hander (`worn16Is2H == true`) and runs **Find best set**, `BestSet.lua` (~line 2175) locks both slots 16 and 17 as `"weapon_locked"`. Bagged 1H weapons and shields are never judged, resulting in a silent "About even — keep what you're wearing" with zero weapons in the judged pool.

## Ruling

Disclosure-only is not enough. Best in Bags must judge bagged `1H + shield/off-hand` bundles against the worn 2H incumbent and propose the best swap by name (or report an honest about-even with the weapon bundles counted in `stats.evaluatedStates`).

## Design & Audit Findings

### 1. Pricing Worn 2H Incumbent vs Bagged 1H + Shield/Off-hand

- Incumbent bundle is `{ mh = worn16, oh = nil }` priced under the existing `Tank.prepareScorer` + `Threat.prepareScorer` with `modeledWeapon = true`, `wornWeapon = { dps, speed, is2H = true }`, and `baseOhIsShield = false`.
- Raw stats flow through the existing `pricedVec` / `diffPriced` accumulator (`isStatStickWeapon = false` so `WeaponDps` and `WeaponSpeed` flow directly into `netDelta`, identical to 1H modeled tank weapons). `oh = nil` naturally contributes 0 shield armor/block/OH stats.
- Non-numeric shield state rides `net._weaponCfg = { ohIsShield = true|false }` through beam search, Pareto dominance, and prune-pass reversion.

### 2. Speed Curve & Shield-Gated Terms Audit (verified on `b80ca3d`)

- **Speed curve (3.4–3.8s 2H):**
  - `Tank.lua`: `swingsPerSec = landProb / speed` (SoF only) — positive, no clamp/negative/division edge, and gated off on 2H anyway.
  - `Threat.lua` (Paladin): white `rate * weaponDamage = mainDPS` (linear); `seal_of_fury` `1 / weaponSpeed` (faster 1H procs more often); `holy_strike_weapon` `wdn * weaponSpeed + (ap/14) * 2.4` (linear, no edge).
  - `Threat.lua` (Warrior): `hsRate = min(0.20, 1 / speed)` -> for 3.4–3.8s `1 / speed` is 0.263–0.294 > 0.20, so `hsRate = 0.20`, `white = 1 / speed - 0.20 > 0`; rage-flooded perturbation `hsCap = 1.0` gives `white = 0`, no negative weights or division edges.
- **Shield-gated terms (MUST gate on `ohIsShield`):**
  - `Tank.lua` Block mitigation: gated on `prof.canBlock and hasShield`. On a 2H incumbent (`hasShield = false`), `blockFactor = 1.0`. When transitioning `baseOhIsShield == false` -> `hasShield == true` with live `tk.blockChance <= 0` (client `GetBlockChance()` returns 0 without a shield), restore Classic base shield block chance `max(0, 5.0 + 0.04 * (defSkill - 5 * attackerLevel)) + dBlockChancePct`.
  - `Tank.lua` Seal of Fury absorb (R-1: requires a shield): gated on `tk.soFActive and hasShield`. On a 2H incumbent, `absorbFrac = 0`.
  - `Tank.lua` Perturbations: trigger boss-swing ±25% and SoF perturbations whenever `ohIsShield` changes from baseline.
  - `Threat.lua` Paladin `holy_shield` and `reckoning`: gated on `hasShield` (`blockEvents = 0`, `reckonEvents = 0` when `hasShield = false`). When transitioning `baseOhIsShield == false` -> `hasShield == true` with live `snap.blockChance <= 0`, use `sheet.reference.blockChance` (matching existing absent-`blockChance` fallback).
  - `Threat.lua` Warrior `shield_slam` and `revenge`: when `hasShield = false`, `shield_slam` rate = 0 (requires a shield) and `revenge` uses dodge+parry rate `min(0.20, (dodge + parry) / 100)` without block/Shield Specialization procs.

### 3. Gate Symmetry Check

Baseline probe on `b80ca3d` (before shield gating) confirmed that Prot Paladin L48 & L60 Dungeon/Balanced with live 2H totals (`blockChance = 0`) failed the Balanced gate (`sPos = true, tNeg = true`, threat `-2.68%` to `-4.95%`) because 1H+shield received zero Holy Shield / Reckoning credit while losing raw 2H weapon DPS. With `ohIsShield` gating, equipping a shield unlocks Holy Shield + Reckoning (Paladin) and Shield Slam (Warrior), resolving the asymmetry without loosening the downside gate.

### 4. Wiring & Scope Guard

- Scope-guarded strictly to `authority == "tank" and (spec.class == "WARRIOR" or spec.class == "PALADIN") and type(raw16) == "table" and worn16Is2H`.
- Druid Bear (2H or 1H), 1H-worn tanks, and physical/caster/healer cross-config paths are untouched.
- Candidate pool: `bundle1HMH` (`INVTYPE_WEAPON`, `INVTYPE_WEAPONMAINHAND`) × (`{ empty }` ∪ `bundleOHArmour` (`INVTYPE_SHIELD`, `INVTYPE_HOLDABLE`)). `allow2H = false`, `canDW = false`.
- `(1H, nil)` is scored cleanly as a candidate with `ohIsShield = false` (handles `oh = nil` without crashes or special-casing; dominated by `(1H, shield)` whenever a shield is present).
- Pareto guards preserve `ohIsShield` distinctness in `weaponCfgsCompatibleForDom` and `isShield` distinctness in `dominatesSingle`.
- Prune pass reverts `_weaponCfg = baseWeaponCfg` when testing dropping the atomic cross-config bundle.

### 5. Edge Cases & Blocker Disclosures

- **No 1H and no shield/OH in bags:** slots 16 & 17 stay `"weapon_locked"`; verbatim rider:
  `"Weapons weren't judged: you're wearing a two-hander and have no one-hander or shield in your bags"`
- **Shield/OH in bags, NO 1H in bags:** weapon candidate pool empty; slots 16 & 17 stay `"weapon_locked"`; no-1H rider:
  `"Weapons weren't judged: you're wearing a two-hander and have no one-hander in your bags"`
- **Disclosure surface:** returned as `result.weaponNote`, appended/used in `result.reason` on `nothing_searchable` and `about_even` (never a silent about-even), and rendered in `BestSetView.lua` on proposals too.
- **Unreadable/speedless worn 2H:** if bags have no 1H, lock 16 & 17 as `"weapon_locked"` with the rider (preserves Spec #12 compatibility); if bags DO have a 1H, lock 16 as `"unreadable_worn"` and 17 as `"weapon_locked"` (clean armour-search degradation).
