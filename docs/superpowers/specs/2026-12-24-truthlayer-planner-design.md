# Self-Calibrating Truth Layer + Full-Character Upgrade Planner ("Road to Raid-Ready") — Scoped Design

**Date:** 2026-12-24  
**Author:** Neon (scoped & verified against `main @ 22ac649a` / `v0.4.41`)  
**Base Commit:** `22ac649a1e4e26dd558c789781381077a808751e` (`v0.4.41`, post-PR #408 Live AH Upgrade Scanner & PR #409 Calm UI batch)  
**Target Client:** WoW Classic Forever (`1.60.1`, `## Interface: 16001`)  
**Status:** Draft for Jeremy's approval (scoping + design only — zero production code in this pass)

---

## 1. Executive Summary & Why This Pairing

Jeremy picked the pairing from Section 8 of the v3.2 audit: **#1 Self-Calibrating Truth Layer** underneath **#2 Full-Character Upgrade Planner ("Road to Raid-Ready")**, specifically to *"help with in game info for the team."*

This document scopes both halves against the **actual codebase at `22ac649a`**, reshaping both the original v3.2 vision and Bruce's starting shape wherever source verification revealed hard constraints, empty catalogs, or hidden seams:

- **Truth Layer first (Slice 1 — cut small):** Generalize `SpiritCal` into a version-stamped, per-character, out-of-combat-only calibration engine (`Modules/Models/TruthLayer.lua`) and prove the full pipe end-to-end on **one new high-leverage quantity: `intCritSlope` (Intellect → Spell Crit %/Int)** — which is already proven off by ~13.5% at L34 against the live client (`Arbitration.lua:136` vs `Healer.lua:573`), feeds **3 models / 15 specs** (`Caster`, `Healer`, `Threat`), and collapses their `±30%` sub-60 extrapolation band when measured. Slice 1 also closes `SpiritCal`'s existing plug-and-play gap (currently 100% slash-only `/mp cal`) and plugs a clean serializer into `BugReport.lua`'s copy-popup machinery (requesting the private **MPX exporter spec** before locking the wire format).
- **Upgrade Planner second (Phases 2–4):** Surface the **Home-tab Top-3 Attainable Upgrades** inside the **`728 × 112 px` unused bottom band** of `HearthTab.lua` (`y = -496..-608`), anchored to **real live breakpoints** (Defense 435/440, Hit, Expertise, Slot Health — zero invented "hours" or Classic loot tables), fed strictly by truth-grounded routes: **Bags (Tier 0)** → **Live Quest Log (completed + in-progress)** → **Cached #408 AH Scan (verdict-ranked per Contract 7)** → **Observed Known Crafts (Phase 3)** → **Observed/Cited `Sources` Drops (Phase 4)**, with `GearRadar + StatFocus` honest gap leads whenever `< 3` concrete upgrades are known.

---

## 2. What Changed From the v3.2 Vision & Bruce's Starting Shape — and Why

| # | Prior Assumption (v3.2 Vision or Starting Shape) | Reality Verified in `22ac649a` | Scope / Design Change |
|---|---|---|---|
| 1 | **Build order:** v3.2 pitched Planner (#2) first as flagship. | Bruce proposed Truth Layer first as plumbing. Codebase recon confirms `SpiritCal` is slash-only today, `intPerCrit` is proven inaccurate sub-60, and the Planner's trustworthiness rests on calibrated models + honest export. | **Adopted Bruce's order (Truth Layer Slice 1 → Planner Phase 2).** Slice 1 is tiny, immediately improves 15 specs, fixes the plug-and-play gap, and unlocks team calibration exports right away. |
| 2 | **Drop / Quest / Craft catalogs:** v3.2 imagined *"Quest X in Plaguelands (+3.4%, 25 min), Craft Y (60% mats), BRD Emperor run"* assuming `Sources` held static gear tables. | **`Modules/Sources/Data.lua:51-52` has literally `0` rows (`SD.rows = {}`)** by Forever truth doctrine (Wowhead Classic tables are prohibited without Forever `basis`). `Forager/Data.lua` has 64 raw mats by name (zero itemIDs, zero recipes, no Enchanting). `XpOverlay` scans **completed quests only** (`XpOverlay/Core.lua:650-655`). | **Zero fabricated Classic DBs.** Planner routes are strictly **live-observed / truth-backed**: **(0) Bags**, **(1) Live Quest Log (completed + in-progress)**, **(2) Cached #408 AH scan**, **(3) Observed known recipes (`C_TradeSkillUI`, Phase 3)**, **(4) Observed/cited `Sources` drops (Phase 4)**, plus **GearRadar + StatFocus honest gap leads** when `< 3` concrete items exist. |
| 3 | **Missing Route 0 (Bags):** Bruce's list named `quest/craft/drop/AH`. | `ChestAdvisor` and `BestSet` (`Modules/Models/BestSet.lua`) already judge owned bag items. Recommending an AH purchase or farm while a stronger piece sits unequipped in the player's bags breaks trust. | **Added Route 0 — `Bag` (`Ready now — in bags`, 1-click equip via existing `UpgradesTabEquipRow` / Best-in-Bags).** Bag upgrades outrank external farm/buy advice for the same slot. |
| 4 | **AH Scanner (#408) availability away from AH:** Starting shape assumed Planner reads #408 directly. | **`AuctionUpgrades/Core.lua:2143-2157, 2541-2544` wipes `scan.upgrades` and `lastCache` on `AUCTION_HOUSE_CLOSED`** with no timestamp and no persistence. Opening Home outside the AH sees zero AH results. | **Phase 2 adds a small, non-destructive last-scan snapshot** in `AuctionUpgrades/Core.lua` (retains verdict-only results across `AUCTION_HOUSE_CLOSED` with timestamp + gear/spec/level epoch invalidation). Strictly respects **Contract 7** (no `% per gold` ranking). |
| 5 | **Plug-and-play gap on `SpiritCal`:** Hard constraint forbids typed-command-only features. | `SpiritCal` today is **100% slash-only** (`/mp cal` in `Core.lua:1014-1020`, `SpiritCal.lua:728-750`) with zero UI buttons anywhere. Meanwhile `Options.lua` has only **~50 px (~1.5 rows)** before overlapping its footer (`Hark-A-19`). | **Slice 1 wraps `Options.lua` in `T.ScrollList` (fixing `Hark-A-19`) and adds clickable Truth Layer controls** (status, Measure/Cancel/Reset, Copy Export) — zero slash-only features. |
| 6 | **Per-character calibration store:** `SpiritCal` stores on `ChestAdvisorDB.spiritCal`. | `ChestAdvisorDB` is Touchstone's per-char SavedVariable (ownership collision if standalone Touchstone is installed; forces `{ role = {} }` corrupt repair). No spec blocks adding a pack-owned `SavedVariablesPerCharacter` global. | **Recommend dedicated `MightiePackCharDB`** (`## SavedVariablesPerCharacter: ChestAdvisorDB, MightiePackCharDB`) with transparent read-through migration of existing `ChestAdvisorDB.spiritCal` records (alternative `MightiePackDB.truthLayer.chars[charKey]` offered in §9 Q2). |
| 7 | **Milestone & effort framing:** v3.2 pitched *"marginal gain per hour of effort"* (`25 min`, `40g`). | No empirical time-to-complete data exists on Forever; inventing minutes contradicts the pack's honesty contract. | **Replace invented hours with real engine milestones (`Defense X/440`, `Hit X/8%`, `Expertise X/6.5%`, `Slot Health N/17`, respecting manual Context per Contract 3) and factual effort tags** (`Ready now`, `Turn in now`, `In quest log`, `At AH · <buyout> (<age>)`, `Craftable now / X/Y mats`, `Observed drop`). |
| 8 | **Home tab placement:** Starting shape did not pick exact pixels; cramming into the `480×144` Co-Pilot Suggestions box would crowd existing suggestions. | `HearthTab.lua:19` hardcodes `BODY_H = 444` inside a `728 × 608` host, leaving **`728 × 112 px` completely empty** (`y = -496..-608`). | **Place Top-3 Upgrades + Milestone Header in a full-width `728 × 104 px` bottom band** (`y = -504..-608`), preserving portrait, stat tiles, professions, Co-Pilot Suggestions, and `tests/hearth_home_spec.lua`. |
| 9 | **`ChestAdvisor._judgeQuestReward` drops authority structs:** Calling `_judgeQuestReward` alone hides margin/band/fallback metadata. | Verified in `ChestAdvisor.lua:7656-7678`: `done()` copies `weighted`, `profile`, `arbitration`, etc., but **strips `*Authority` and `*Fallback` tables** from `qrow`. | **Planner uses `ChestAdvisor._judgeQuestReward` for canonical verdict parity (zero vendored edits)**, extracts rank identically to `AuctionUpgrades.ExtractRank`, and reads cap/milestone deltas from parsed candidate vs worn stats (or `StatFocus` / model `prepareScorer` on confirmed `UPGRADE`s only). |

---

## 3. Hard Constraints (Non-Negotiable Invariants)

1. **Out-of-combat measurement only (Dec 24 live probe wall):** On Forever `16001`, unit stats and power go fully secret in combat and are open out of combat. Every Truth Layer reader and Planner live scan MUST gate on `pkg.InCombat()` (fail-closed — throwing counts as combat, per `tests/combat_delegation_guard_spec.lua`) and screen every WoW API return with `pcall` + `issecretvalue`. In combat, cached read-only state stands and zero live stat APIs are called.
2. **No addon comms, no combat-log dependency, library-free:** Zero `SendAddonMessage` / `C_ChatInfo`, zero `COMBAT_LOG_EVENT*`, zero Ace/LibStub/external libraries.
3. **Contract 7 preserved verbatim:** AH hover verdicts (`ChestAdvisor._ahRowFor`) stay verdict-only; PR #408 (`AuctionUpgrades`) and the Planner NEVER compute or rank by upgrade-per-gold (`% / g`). Gold buyout is displayed purely as factual effort context and at most a final tiebreaker (matching `AuctionUpgrades.CompareUpgradeRows:425-464`). Upgrade-per-gold stays separate (#3) and opt-in.
4. **Refusals stay refusals (Contract 1):** The Planner NEVER ranks an `UNKNOWN`, `BLOCKED`, `TRADE_OFF`, or `NOT_UPGRADE` item as an upgrade.
5. **Plug-and-play (Contract 15):** Every Truth Layer and Planner action (status, measure, cancel, reset, export, inspect, navigate) is reachable via clickable UI controls. Slash commands (`/mp cal`, `/mp plan`) are power-user aliases only, using `pkg.SlashShort` (never hard-coded `/mp`).
6. **Zero vendored Touchstone edits & no workflow files:** `tools/sync_touchstone.py --verify-shipped` MUST remain **`COPY 4 / PATCH 12`**, exit 0. `.github/workflows/*` untouched.
7. **Theme & test guard compliance:** Zero inline colour/texture literals outside `Theme.lua`; all new UI files added to `WINDOW_FILES` in `tests/theme_tokens_spec.lua` and `tests/fixtures/theme_guard_files.txt` (`tools/gen_theme_guard_files.py`); new `.lua` entries inserted **before** `Modules/AuctionUpgrades/Panel.lua` in `MightiePack.toc` (pinned by `tests/umbrella_spec.lua:36`); `NodeTrailDB` never touched; `luac5.1 -p` and `luacheck MightiePack` 0 warnings/errors.

---

## 4. Phased Delivery Plan & First Buildable Slice

```
Phase 0 (Pre-flight: MPX spec intake — zero code)
   │
   ▼
Phase 1 [SLICE 1 — BUILD FIRST]: Truth Layer Core + `intCritSlope` End-to-End + Calibration UI + Options Scroll
   │   • Modules/Models/TruthLayer.lua (generalizes SpiritCal; schema=1; MightiePackCharDB)
   │   • First new metric: intCritSlope -> Caster / Healer / Threat (via _totals wrapper, 0 vendored edits)
   │   • Copyable export popup (reusing BugReport.lua) wired to MPX-aligned serializer
   │   • Clickable Calibration controls in Pack Settings + Options.lua T.ScrollList (Hark-A-19)
   ▼
Phase 2: Upgrade Planner Core + Home Tab Top-3 Band (Bags + Live Quest Log + Cached #408 AH + Honest Gap Leads)
   │   • Modules/Planner/Core.lua (verdict-only candidate aggregator + Milestone calculator)
   │   • Shared Quest-Log reward scan (completed + in-progress quests, pending 10s 16001 probe)
   │   • Minimal AuctionUpgrades last-scan retention (timestamp + epoch invalidation, Contract 7 intact)
   │   • HearthTab.lua 728x104 bottom band ("ROAD AHEAD — TOP 3 UPGRADES" + live Milestone header)
   ▼
Phase 3: Truth Layer Metric Expansion + Planner Craft Route (Observed Known Recipes)
   │   • Truth Layer metrics #2-#4: agiCritSlope (Physical + Threat), agiDodgeSlope (Tank), spPerInt/apPerInt
   │   • Passive Profession-window recipe observer (C_TradeSkillUI -> Touchstone judge -> bag mats -> OTG prices -> Forager lookup)
   ▼
Phase 4: Planner Drop Route (Earned/Cited `Sources` Lane) + Optional Expanded View
       • Sources.ForSlot(slot, level) over validated SourceData + observed drops (basis required, 0 Classic guesses)
       • Optional "View all / Unjudgeable items" drawer if Home top-3 proves players want deeper drill-down
```

### First Buildable Slice (Phase 1) — Cut Small & Provable

Everything in Slice 1 is strictly scoped to prove the **Truth Layer pipe** end-to-end with zero bloat and zero vendored edits:

| Deliverable | Files Touched (Build Pass — Not This PR) | Acceptance Proof |
|---|---|---|
| 1. General calibration store & 2-point passive/guided engine | `MightiePack/Modules/Models/TruthLayer.lua` (new) | Version-stamped `MightiePackCharDB.truthLayer` (`schema = 1`, `_corrupt` guard); fail-closed on combat, secrets, `gearComplete == false`, confounder delta, small `|dX|`, out-of-range slope; drift-replace + chat announce (`> DRIFT_TOLERANCE`). |
| 2. `SpiritCal` compatibility bridge | `MightiePack/Modules/Models/SpiritCal.lua` (thin bridge) | Existing `ChestAdvisorDB.spiritCal` records migrate/read seamlessly; `/mp cal` and all existing `tests/spirit_cal*` specs remain 100% green. |
| 3. **ONE** new calibrated metric end-to-end: **`intCritSlope`** | `TruthLayer.lua` + `Caster.lua`, `Healer.lua`, `Threat.lua` | Measures `dSpellCrit / dInt` out of combat (`UnitStat(4)` + `GetSpellCritChance(school)`, guard `gearStats.Crit` unchanged, `|dInt| >= 5`); injects `totals.truth.intCritSlope` via zero-vendored-edit `ChestAdvisor._totals` wrapper; consumed by `Caster` (9 specs), `Healer` (5 specs), `Threat` (Prot Pal), collapsing sub-60 `±30%` `intCritScale` leg when measured; falls back cleanly to declared `intPerCrit60*(L/60)` when unmeasured. |
| 4. Export pipeline (MPX-aligned) | `BugReport.lua` (export `pkg.OpenCopyPopup` + "Select All" button) + `TruthLayer.Serialize()` | Click **"Copy Calibration Export"** → opens Lodge copy popup with zero-PII, version-stamped payload (wire format locked to Bruce/Jeremy's MPX spec upon receipt). |
| 5. Plug-and-play UI + `Options.lua` scroll fix | `Options.lua` (`T.ScrollList` wrapper + Calibration section), `Core.lua` (`/mp status` probe line), `MightiePack.toc`, `.luacheckrc` | No slash-only controls: status readout, `Measure Int→Crit` / `Measure Spirit` / `Cancel` / `Reset` / `Copy Export` buttons in Pack Settings (reachable from Home in 1 click). |
| 6. Deterministic Lua 5.1 test suite | `tests/truth_layer_spec.lua` (new) + `tests/theme_tokens_spec.lua` + `tests/fixtures/theme_guard_files.txt` | Covers store repair, combat/secret/confounder fail-closed gates, drift detection, `intCritSlope` consumption across `Caster`/`Healer`/`Threat`, SpiritCal bridge, export determinism, and `COPY 4 / PATCH 12` pin intact. |

---

## 5. Self-Calibrating Truth Layer — Data Model, Mechanics & Export Format

### 5.1 Why `intCritSlope` Is the First New Metric (Ranked Evaluation)

Codebase audit of all 4 authority models + `Threat.lua` ranked the top 3 out-of-combat measurable candidates:

| Rank | Metric | Out-of-Combat 16001 APIs | Guard Conditions | Models / Specs Fed | Why Ranked Here |
|---|---|---|---|---|---|
| **1 (Slice 1)** | **`intCritSlope`** (`% spell crit / 1 Int`) | `UnitStat("player", 4)` + `GetSpellCritChance(school)` *(already proven 4 dp in `Probe.lua:141`, `Arbitration.lua:136`)* | Same `level`, `talents`, `auraHash`, `gearComplete ~= false`, `dGearCrit == 0`, `|dInt| >= 5`, range `[0.002, 0.25]`, `driftTol = 0.0005` | **3 models / 15 specs**: `Caster.lua:619`, `Healer.lua:573` (+ Holy Pal Illumination), `Threat.lua:2822` (Prot Pal) | **Already proven wrong on live Forever** (see Spike §8: L34 Holy Pal formula `30.60 Int/%` vs measured `34.72 Int/%`, +13.5% slope error), eliminates `±30%` sub-60 `intCritScale` uncertainty band across 3 models, single confounder (`Crit`), reuses `SpiritCal`'s exact `UnitStat(4)` sample point. |
| **2 (Phase 3)** | **`agiCritSlope`** (`% phys crit / 1 Agi`) | `UnitStat("player", 2)` + `GetCritChance()` (or `GetRangedCritChance()` for Hunter) | Same guards + `dGearCrit == 0`, `|dAgi| >= 5`, channel tag (`melee`/`ranged`), range `[0.005, 0.50]` | **2 models / 19 specs**: `Physical.lua:1040`, `Threat.lua:1122,2085,2825` | High value (also fixes unscaled `T.AGI_PER_CRIT = 20` on Prot Pal Threat at `Threat.lua:2825`), slightly behind #1 because it requires channel tagging (`melee` vs `ranged`) and serves 2 models vs 3. |
| **3 (Phase 3)** | **`agiDodgeSlope`** (`% dodge / 1 Agi`) | `UnitStat("player", 2)` + `GetDodgeChance()` | Same guards + **2 confounders** (`dGearDodge == 0` AND `dGearDefense == 0`), `|dAgi| >= 5`, range `[0.005, 0.50]` | **1 model / 8 specs**: `Tank.lua:807` (currently hardcodes `20` for Pal, War, AND Bear) | Great tank win in Phase 3; ranks #3 for Slice 1 because it hits 1 model and guards 2 gear stats. |

*(Note: `hpPerStamina` is already live-read via `UnitHPPerStamina("player")` in `ChestAdvisor.lua:3882` & `Tank.lua:497`, and armor mitigation already queries `C_PaperDollInfo.GetArmorEffectiveness` in `Tank.lua:760`, so neither needs Slice 1 plumbing.)*

### 5.2 Version-Stamped Per-Character Data Model (`MightiePackCharDB.truthLayer`)

Stored in a dedicated pack-owned `SavedVariablesPerCharacter` table (`MightiePackCharDB`), protected by the pack's standard `_corrupt` preservation guard (`Core.lua:238-272`).

```lua
MightiePackCharDB = {
  schema = 1,
  truthLayer = {
    schema = 1,
    -- Version stamp of the environment that produced stored records.
    -- Records whose build/interface/level/talents no longer match are NEVER silently served;
    -- GetMetric() fails closed to nil (model falls back to declared constant + uncertainty band).
    env = {
      addonVersion = "0.4.42",      -- pkg.PackVersion()
      clientVersion = "1.60.1",     -- select(1, GetBuildInfo())
      clientBuild   = "70862",      -- select(2, GetBuildInfo())
      interface     = 16001,        -- select(4, GetBuildInfo())
    },
    metrics = {
      -- Keyed by canonical metric ID: "spiritSlope", "intCritSlope", (Phase 3: "agiCritSlope", "agiDodgeSlope", ...)
      intCritSlope = {
        value        = 0.0288,      -- measured slope (% spell crit per 1 Intellect)
        unit         = "pct_per_int",
        source       = "passive",   -- "passive" | "guided"
        -- Validity key (all 5 must match live character on read; mismatch -> nil / fail-closed)
        class        = "PALADIN",
        level        = 34,
        talents      = "0/25/0",    -- TruthLayer.ReadTalentFingerprint()
        clientBuild  = "70862",
        interface    = 16001,
        -- Provenance & audit trail (feeds export + drift diagnostics)
        dX           = 12,          -- abs(x2 - x1), must be >= spec.minDelta
        x1           = 100,         -- Intellect at baseline
        x2           = 112,         -- Intellect at swap
        y1           = 5.4200,      -- GetSpellCritChance(school) at baseline
        y2           = 5.7656,      -- GetSpellCritChance(school) at swap
        school       = 2,           -- Spell school index sampled (Holy=2 / Arcane=7 / etc.)
        guards       = {
          gearCrit   = 0,           -- gearStats.Crit verified identical across swap
          auraHash   = "...",       -- sorted non-secret helpful aura hash (identical across swap)
        },
        measuredAt   = 1798171200,  -- time() epoch seconds (nil-safe if unavailable)
        addonVersion = "0.4.42",
        driftReplaces = 0,          -- count of drift replacements since last clear
      },
      -- spiritSlope mirrors the same envelope (+ mp5, baseSlope, castingRatio)
    },
  },
}
```

### 5.3 Fail-Closed State Machine & Drift Policy (Generalizing `SpiritCal`)

Every metric registers a declarative descriptor in `TruthLayer.METRICS[id]`:

```lua
{
  id             = "intCritSlope",
  label          = "Intellect -> Spell Crit",
  unit           = "pct_per_int",
  minDelta       = 5,
  minSlope       = 0.002,
  maxSlope       = 0.25,
  driftTolerance = 0.0005, -- %/Int (~1.7% relative at L34); beyond this = measured world moved
  confounders    = { "Crit" }, -- gearStats keys that MUST be identical across p1 -> p2
  readXY         = function(pt) return pt.intellect, pt.spellCrit end,
  reopenOnChange = nil, -- SpiritCal sets { "mp5" } here per Contract 5!
}
```

**Invariants:**
1. **Combat wall:** `ReadPoint()` returns `nil, "in combat"` immediately when `pkg.InCombat()` is true. Events during combat (`PLAYER_EQUIPMENT_CHANGED`, `UNIT_AURA`) do zero stat reads; `PLAYER_REGEN_ENABLED` schedules a debounced (`0.5s`) reseed.
2. **Secret wall:** Every `UnitStat`, `GetSpellCritChance`, `GetManaRegen`, `UnitLevel`, `UnitClass`, and `C_UnitAuras` return is `pcall`'d and screened with `issecretvalue`. Any secret return aborts the sample (`nil, "<field> is secret"`).
3. **Strict confounder & completeness gating:** A pair `(p1, p2)` is rejected unless `p1.gearComplete ~= false`, `p2.gearComplete ~= false`, `p1.level == p2.level`, `p1.talents == p2.talents`, `p1.auraHash == p2.auraHash`, every declared confounder in `gearStats` is equal (`p1.gearStats[k] == p2.gearStats[k]`), `|x2 - x1| >= minDelta`, and `slope` is finite within `[minSlope, maxSlope]`.
4. **Build/level/talent invalidation on read:** `TruthLayer.Get(metricId, level, talents)` returns `nil` if `rec.level ~= level`, `rec.talents ~= talents`, `rec.class ~= liveClass`, or `rec.clientBuild ~= liveBuild` (a Forever client patch automatically invalidates old measurements so stale pre-hotfix numbers can NEVER silently poison verdicts!).
5. **Drift replacement & cache invalidation:** Just like `SpiritCal.lua:632-641`, passive baselines keep collecting out of combat; if a fresh qualified swap disagrees with the standing record by `> driftTolerance`, the new measurement replaces it, prints a single calm notice, and calls `ChestAdvisor._invalidateJudgements("TRUTH_CAL")` so `ChestAdvisor._totalsCache` and `_verdictMemo` refresh immediately.
6. **Zero-vendored-edit `_totals` injection:** `TruthLayer.Install(ChestAdvisor)` wraps `ChestAdvisor._totals` (exact pattern of `SpiritCal.Install`, `SpiritCal.lua:444-474`, using a `_inReadPoint` re-entrancy guard) and attaches `value.truth = { intCritSlope = ..., spiritSlope = ..., ... }` (while also keeping `value.spiritSlope` / `value.spiritSlopeCasting` populated for backward compatibility with `Arbitration.lua` and `Healer.lua`).
7. **Model consumption (`Caster.lua`, `Healer.lua`, `Threat.lua`):**
   - When `num(totals.truth.intCritSlope)`: `dIntCrit = d.dInt * totals.truth.intCritSlope` and the sub-60 `±30%` `Int->Crit level extrapolation` perturbation leg (`Caster.lua:709-712`, `Healer.lua:691-694`, `Threat.lua:365`) is **omitted** because the slope is measured at the character's exact level rather than extrapolated from L60.
   - When `totals.truth.intCritSlope == nil`: exact existing behavior (`prof.intPerCrit60 * (level / 60)` + `±30%` sub-60 band). **Zero regression when uncalibrated.**

### 5.4 Export Format (MPX-Ready — Spec Requested Before Locking Wire Syntax)

`MPX` has **zero references** in this repo (verified across `MightiePack/`, `docs/`, `tests/`, `tools/`, `evidence/`). Per Bruce's note (*"The export should learn from the private MPX exporter format in the lab rather than inventing a second one blind — ask for the spec if you want it"*):

- **Request to Bruce / Jeremy:** Please share the **private MPX exporter spec** (header envelope, field delimiters, escaping, versioning/checksum if any, and PII rules) before Slice 1 build begins.
- **Architecture:** Keep `TruthLayer.ExportPayload()` cleanly decoupled into:
  1. `TruthLayer.CollectExportSnapshot()` — produces a canonical, zero-PII Lua table (explicitly omitting character name and realm, honoring `BugReport.lua:142`).
  2. `TruthLayer.Serialize(snapshot, format)` — a single pure serializer function that will implement the exact MPX wire grammar once provided.
- **Provisional shape (for review until MPX spec arrives — NOT a competing standard):**
  ```text
  # MP-TRUTH v1 | addon=0.4.42 | client=1.60.1 (build 70862, if=16001)
  # CHAR class=PALADIN level=34 talents=0/25/0
  METRIC id=intCritSlope val=0.028800 unit=pct_per_int src=passive dX=12 x1=100 x2=112 y1=5.4200 y2=5.7656 school=2 gearCrit=0
  METRIC id=spiritSlope val=0.037500 unit=mana_s_per_spi src=passive dX=10 x1=82 x2=92 y1=14.1000 y2=14.4750 mp5=0 bSlope=0.1250 ratio=0.300
  ```
- **UX (Plug-and-Play):** Export opens via `pkg.OpenCopyPopup("truthExport", { title = "Calibration Export", ... }, text)` — extracting `BugReport.lua:655`'s proven combat-safe copy popup onto `pkg` and adding a **"Select All"** `T.Button` beside `"Close"`.

---

## 6. Full-Character Upgrade Planner — Architecture, Feeds & UI

### 6.1 What the Planner Consumes From Each Module (Line-Verified)

| Module | Exact Surface Consumed | What It Gives the Planner | Gap / Additive Plumbing Needed | Contract / Guardrail |
|---|---|---|---|---|
| **Touchstone (`ChestAdvisor` / `Verdict`)** | `ChestAdvisor._judgeQuestReward(...)`, `ChestAdvisor.buildSpec()`, `readOffHandSpec()`, `_readWornLinks()`, `ChestAdvisor.getVerdicts()`, `Verdict.playerHitPercent/ExpertisePercent/DefenseSkill` | Canonical verdict (`UPGRADE` / `NOT_UPGRADE` / `TRADE_OFF` / `BLOCKED` / `UNKNOWN`), bag verdicts, and live cap values. | **Zero vendored edits.** Resolve `_judgeQuestReward` & `_readWornLinks` at call time (`tests/touchstone_loadorder_spec.lua`). Never read stripped `*Authority` fields from `qrow`; parse rank via shared `ExtractRank` helper. | Contract 1 (refusals stay refusals), `COPY 4 / PATCH 12`. |
| **`BestSet`** (`Modules/Models/BestSet.lua`) | `BS.SearchLive()` *(cached/deferred only!)* + `StatForge.UpgradesTabEquipRow` | **Route 0 (`Bag`)**: confirms whether an equippable upgrade is already in bags (and handles multi-slot combo swaps like 2H vs MH+OH or double rings). | **Never call `BS.SearchLive()` synchronously on Home refresh** (audit `R-29` freeze risk). Consume cached `ChestAdvisor.getVerdicts()` for instant single-slot bag upgrades and trigger deferred `C_Timer.After(0)` `BestSet` only when explicitly requested or idle out of combat. | Contract 6 (bags only, bank excluded), Contract 10 (out-of-combat equip, visible reason). |
| **`GearRadar`** (`Modules/GearRadar/Core.lua`) | `pkg.GearRadar.Scan()` (`slots`, `emptyCount`, `wrongArmorCount`, `outleveledCount`, `unenchantedCount`, `avgIlvl`) | Slot weakness severity (`empty`, `wrong_armor`, `outleveled`), tie-breaking urgency, and **Honest Gap Leads** when `< 3` concrete upgrades exist. | None for Phase 2 — already combat-cached and debounced. | Out-of-combat cache on combat lockdown. |
| **`StatFocus`** (`Modules/Models/StatFocus.lua`) | `pkg.Models.StatFocus.ReadLive()` (`regime`, `seek`, `helpful`, `capped`, `unmeasured`, `context`, `specName`) | Powers the **Milestone Header** (`below 440 def`, `building hit`, `mana-bound`, `unmeasured: Spirit`) and gap-lead stat advice. | None for Phase 2 — already combat-cached; note `regime` respects manual `context` (Contract 3). | Contract 3 (manual context only, zero `IsInInstance` inference), Contract 8 (`judge()` margins). |
| **`XpOverlay` / Quest Log** (`Modules/XpOverlay/Core.lua`) | `C_QuestLog.GetNumQuestLogEntries`, `GetInfo`, `IsComplete`, `GetQuestLogChoiceInfo(idx, qid)`, `GetQuestLogRewardInfo(idx, qid)` | **Route 1 (`Quest`)**: live upgrades from completed quests (`Turn in now`) **and** in-progress log quests (`In quest log`). | Extend `XpOverlay` (or factor a small shared `QuestRewardScanner`) so incomplete log quests are also inspected without mutating selected quest. **Requires 10-second live 16001 probe** on `GetQuestLogChoiceInfo(idx, qid)` for incomplete quests (`Hark-A-26`/`R-32`). | Contract 11 (mark/advise only — never accept/choose/claim quests). |
| **`AuctionUpgrades` (#408)** (`Modules/AuctionUpgrades/Core.lua`) | `pkg.AuctionUpgrades.GetLastSnapshot()` *(new additive getter)*, `ExtractRank`, `CompareUpgradeRows`, `OpenInAH` | **Route 2 (`AH`)**: live-verified AH upgrades with slot, Touchstone rank, exact buyout/bid, and listing count. | **Additive change in Phase 2:** Stop wiping the last scan summary on `AUCTION_HOUSE_CLOSED` (`Core.lua:2543`). Keep a timestamped `lastSnapshot = { scannedAt, judgeEpoch, specKey, level, upgrades }` (re-invalidated on `PLAYER_EQUIPMENT_CHANGED`, `PLAYER_LEVEL_UP`, spec change, or > 4h staleness). | **Contract 7 (strict):** Verdict-ranked ONLY. Buyout is informational effort text, NEVER `% per gold`. |
| **`Forager`** (`Modules/Forager/Core.lua`) | `Forager.Answer(matName)`, `Forager.OpenLookup(matName)`, `Forager.Professions()` | Phase 3 Craft route: clicking a missing raw material (`Thorium Ore`, `Runecloth`, etc.) jumps straight to Forager Lookup + recorded spots. | Phase 3: add `Enchanting` to `KNOWN_PROFS` only if enchant crafting is later added; Phase 2 already uses `GearRadar.CraftingMaterialForSlot` + `Forager.OpenLookup`. | Contract 12 (no map route drawing; Lookup + spots only). |
| **`OnTheGrind/PriceSources`** (`Modules/OnTheGrind/PriceSources.lua`) | `PS.Available()`, `PS.GetValue(itemID, sourceKey)`, `O.EffectiveSourceKey()`, `O.FormatMoney()` | Phase 3 Craft route: estimates gold cost of **missing craft reagents** when Auctionator or TSM is installed. | **Watch `0` sentinel:** `PS.GetValue` returns `0` for unknown/missing prices and falls back to `VendorValue` (sell price). Planner MUST only show estimated mat cost when an AH price source (`Auctionator` or `TSM_*`) is available AND every missing reagent returns `> 0`; otherwise show honest `"need X/Y mats"` with no fake gold figure. | Contract 13; never mix price into Touchstone verdict rank. |
| **`Sources`** (`Modules/Sources/Core.lua` & `Data.lua`) | `SRC.For(itemID)`, `SRC.All(itemID)`, `MightiePackDB.sources.seen`, `pkg.SourceData` | Phase 4 **Route 4 (`Drop`)**: observed player drops + any future Forever-cited `SourceData` rows carrying a real `basis`. | Phase 4 adds a reverse query `SRC.CandidateItemsForSlot(equipLoc, level)` restricted strictly to items with validated `basis` (zero unverified Classic tables). | Forever truth doctrine (`Data.lua:3-22`). |
| **`TruthLayer`** (`Modules/Models/TruthLayer.lua`) | `TL.StatusSummary()`, `TL.Get(...)` | Automatically sharpens every Touchstone verdict the Planner ranks; surfaces a 1-click calibration status badge if a spec-relevant metric (`Spirit` for healers, `Int→Crit` for casters/healers/Prot Pal) is unmeasured. | Delivered in **Slice 1** before Planner Phase 2 starts. | Out-of-combat only; fail-closed. |

### 6.2 How the Planner Treats Refusals & Set-Bonus Work

This is a hard architectural boundary:

1. **Single-judge law:** Every Planner candidate (`Bag`, `Quest`, `AH`, `Craft`, `Drop`) passes through the canonical Touchstone judge (`ChestAdvisor._judgeQuestReward`, matching `AuctionUpgrades/Core.lua:885` and `XpOverlay/Core.lua:555`). The Planner **never** writes parallel stat math or weight tables.
2. **Strict Upgrade whitelist:**
   - `verdict == "UPGRADE"` → eligible for Top-3 ranking.
   - `verdict == "NOT_UPGRADE"` / `"TRADE_OFF"` → excluded from Top-3.
   - `verdict == "UNKNOWN"` / `"BLOCKED"` (refusals: set bonuses, procs, stat-bearing `Use:`, unverified API keys, unreadable/uncached items, level-blocked, G0–G6 / W1 gates) → **NEVER ranked as an upgrade**.
3. **Transparent unranked disclosure:** Refused candidates encountered in the player's bags, quest log, or AH scan are counted (deduped by itemID) into an unranked side-bucket `plan.refused = { { link, name, route, reason }, ... }`. The Home band footer shows a muted, non-ranked count when non-zero (e.g., `2 skipped by judge (set/proc)`), whose hover tooltip lists the exact Touchstone refusal reason — so the player is never confused why a famous set piece or proc trinket didn't appear in Top-3, while guaranteeing refusals stay refusals.
4. **Automatic inheritance of Fleet Set-Bonus Phases 1 & 2 (zero Planner coupling):**
   - **Today (`22ac649a`):** Set items (`"Set: ..."` / `"(0/M)"`) fail closed to `"UNKNOWN"` in `Verdict.lua:970-976, 2589-2592`. They land in `plan.refused`, never Top-3.
   - **When Fleet Set-Bonus Phase 1 (`(0/M)` carve-out) ships:** A `(0/M)` set piece with no active bonus flip begins returning `"UPGRADE"` / `"NOT_UPGRADE"` from Touchstone directly — the Planner immediately ranks eligible `UPGRADE`s with zero Planner code changes.
   - **When Fleet Set-Bonus Phase 2 (single-tier bonus-flip pricing) ships:** Same — priced bonus flips flow straight out of the canonical judge into Top-3, while any multi-tier or unmodeled set bonus that Touchstone still refuses stays in `plan.refused`.

### 6.3 Milestone Framing & Ranking Rule

- **Milestone Header (100% live engine state, respects manual `Context` per Contract 3):**
  - **Leveling context:** `Milestone: Leveling Gear Health · <clean>/<total> slots current` (+ `Spirit uncalibrated` link if healer & unmeasured).
  - **Tank (Dungeon / Raid):** `Milestone: Crit Immunity — Defense <cur>/<435|440> (<short> to cap)` (or `Crit-immune ✓ · <weak> weak slot(s)`).
  - **Physical DPS (Dungeon / Raid):** `Milestone: Hit <cur>/<6|8%> · Expertise <cur>/<5.5|6.5%>` (or `Caps met ✓ · Seek <top StatFocus>`).
  - **Caster DPS (Dungeon / Raid):** `Milestone: Spell Hit <cur>/<6|17%>` (or `Hit capped ✓ · Seek <top StatFocus>`).
  - **Healer (Dungeon / Raid):** `Milestone: <Mana-bound | Throughput-bound> · Spirit <calibrated | unmeasured>`.
- **Ranking Order (Contract 7 compliant — zero price-per-gold math):**
  1. **Actionability tier (2 buckets only):**
     - **Immediate (`Bag`, `Quest: Turn in now`, `Craft: Craftable now`)** get a subtle priority boost ONLY when tied or to ensure you never miss a free/owned upgrade — *open design question §9 Q6 lets Jeremy choose pure Touchstone gain vs Immediate-first!*
     - **Recommended default (§9 Q6):** **Sort by Touchstone gain (`ExtractRank` tier desc → primary `%` margin desc → secondary ilvl delta desc)** across all attainable routes, with **one guaranteed slot-1 pin for an owned `Bag` upgrade if one beats any external candidate for that same slot** (per-slot dominance: if you have a `+4%` Bag ring and a `+2%` AH ring for the same slot, only the Bag ring shows!).
  2. **Per-slot deduplication:** Keep at most **1 top candidate per equipment slot** in the Top-3 (except rings/trinkets if both slots are upgraded), so 3 different AH cloaks never crowd out Chest and Weapon upgrades.
  3. **Milestone badge:** When an upgrade's stat delta reduces an open cap deficit (`dDefense > 0` while under 435/440, `dHit > 0` while under hit cap, `dExpertise > 0` while under expertise cap, or resolves a Gear Radar `empty`/`wrong_armor` flag), tag the row with a compact milestone chip (e.g., `→ 440 Def`, `→ Hit cap`, `Fixes empty`).

### 6.4 Home Tab UI Sketch (`Window/HearthTab.lua` — Inside Existing `960 × 640`)

Using the **`728 × 112 px` unused space** below `BODY_H = 444` (`y = -496..-608`):

```
+-----------------------------------------------------------------------------+
| [Sidebar 200px] | HOME HEADER (y: 0..-52)                     [Refresh]     |
|                 | +---------------+ +-------------------------------------+ |
|  HEARTH         | |               | | Name / Level / Spec / Guild         | |
|   > Home        | |   3D Model    | | [============ XP + Turn-in =======] | |
|                 | |   236 x 444   | | [Gold]          [Gear Radar]        | |
|  TOUCHSTONE     | |               | | [Bag Space]     [Quest Upgrades]    | |
|    Upgrades     | |               | | [Professions 480 x 88]              | |
|    Log          | |               | | [Co-Pilot Suggestions 480 x 144]    | |
|    Gear Radar   | +---------------+ +-------------------------------------+ |
|    Settings     |  <-- 8px gap (y: -496..-504) -->                          |
|                 | +-------------------------------------------------------+ |
|  FORAGER        | | ROAD AHEAD · Milestone: Def 425/440 (15 to cap) [Cal] | |
|    Lookup       | | 1. [icon] Shield of X  +4.2% ->440 Def  BAG · Now [>] | |
|                 | | 2. [icon] Helm of Y    +2.8%            QUEST · Log[>]| |
|  INTERFACE      | | 3. [icon] Belt of Z    +1.9%            AH · 18g 4m[>]| |
|    Calm UI      | | (2 skipped by judge: set/proc)         [728 x 104 px] | |
|                 | +-------------------------------------------------------+ |
|  Report a bug   |                                                           |
|  Pack Settings  |                                                           |
+-----------------------------------------------------------------------------+
```

- **Row height:** 3 rows × `24 px` (`2 px` gap = `76 px`) + `20 px` header + `8 px` padding = **`104 px`** — fits inside the `112 px` bottom margin with `8 px` breathing room and **zero changes** to `PORTRAIT_W`, `BODY_H`, tiles, professions, or Co-Pilot Suggestions.
- **Row click actions (100% plug-and-play):**
  - `Bag` row → navigates to `Upgrades` (or invokes Best-in-Bags / 1-click Equip out of combat).
  - `Quest` row → opens Quest Log focused on that `questID` (if safe out of combat) or navigates to `Upgrades`.
  - `AH` row → if AH is open, calls `pkg.AuctionUpgrades.OpenInAH(entry)`; if AH is closed, tooltip notes `"Visit an Auctioneer to view listing (scanned Xm ago)"`.
  - `Craft` row (Phase 3) → jumps to `Forager.OpenLookup(missingMat)` for the first missing raw material.
  - `Gap Lead` row → jumps to `GearRadar` (or `Forager` if a crafting material matches).
  - `[Cal]` header pill → opens Pack Settings scrolled to the Calibration section (or shows a quick status tooltip when all spec-relevant metrics are calibrated).

---

## 7. Risks That Could Kill It & Concrete Mitigations

| # | Risk | Severity | Why It Kills Trust / Builds | Concrete Mitigation |
|---|---|---|---|---|
| 1 | **Combat-secret wall & `/reload` in combat** | High | Any live `UnitStat` / `GetSpellCritChance` / `C_QuestLog` / `BestSet` call in combat hits secret values or throws, poisoning calibration or tainting frames. | Hard `pkg.InCombat()` gate at every entry point + `pcall` + `issecretvalue` on every return. In combat, Planner renders its last out-of-combat snapshot read-only; Truth Layer never seeds or computes in combat and defers to `PLAYER_REGEN_ENABLED`. |
| 2 | **Empty `Sources/Data.lua` temptation ("just import Classic BiS")** | High | Importing unverified Classic loot/quest tables violates Forever truth doctrine and causes players to farm items that don't exist or have different stats on Forever. | Zero unverified static catalogs. Phases 2–3 run 100% on live character state (Bags, Quest Log, Live AH, Known Recipes). Phase 4 `Drop` route requires `basis` on every row. Honest Gap Leads fill `< 3` slots transparently. |
| 3 | **Contract 7 creep (price-per-gold smuggling)** | High | Mixing AH gold prices into Planner ranking breaks Contract 7 and blurs into #3 (opt-in Market Lens). | Planner sorts strictly by Touchstone verdict rank (`ExtractRank`); gold buyout is displayed solely as passive effort text and never enters any score/ratio. Pinned by unit test (`tests/planner_spec.lua`). |
| 4 | **`BestSet.SearchLive()` frame freeze on Home refresh** | Medium | Running `BestSet.SearchLive()` inside `Hearth`'s `0.3s` refresh burst freezes the frame on bag/XP/money events (exact class of audit `R-29`). | Planner Phase 2 reads already-computed `ChestAdvisor.getVerdicts()` for zero-cost Bag upgrades; `BestSet` combo integration runs only via deferred `C_Timer.After(0)` on `BAG_UPDATE_DELAYED` / `PLAYER_EQUIPMENT_CHANGED` with a latch-proof busy flag. |
| 5 | **Stale AH / Craft / Calibration snapshots** | Medium | Recommending a sold AH item from yesterday or serving a pre-hotfix `intCritSlope` erodes trust fast. | Truth Layer keys records on `(class, level, talents, clientBuild, interface)` and auto-replaces on `> driftTolerance`. AH snapshots carry `scannedAt` + `judgeEpoch` + `specKey`, display age (`4m ago`), and expire on equip/level/spec change or TTL (`4h`). |
| 6 | **Live 16001 API unknowns (`GetQuestLogChoiceInfo` on incomplete quests / `Hark-A-26`, `C_TradeSkillUI` schematics)** | Medium | If Forever's `GetQuestLogChoiceInfo(idx, qid)` ignores `qid` and reads the selected quest, rewards could attach to the wrong quest. | Gate Phase 2's in-progress quest scan behind a **10-second live client probe** (also closes `Hark-A-26`/`R-32`). If 16001 ignores `qid`, Phase 2 ships completed-quest upgrades (already proven) and degrades cleanly without wrong attribution. Same probe gates Phase 3 `C_TradeSkillUI`. |
| 7 | **Repo guard regressions (`Hark-A-19`, `umbrella_spec`, `theme_tokens_spec`, `COPY 4 / PATCH 12`)** | Low–Med | Adding Options controls overflows the `608 px` host; appending to end of `.toc` breaks `umbrella_spec.lua:36`; any `T.NewFrame` file missing from `WINDOW_FILES` fails CI. | Slice 1 wraps `Options.lua` in `T.ScrollList` first; new `.lua` files insert before `Modules/AuctionUpgrades/Panel.lua`; every build PR runs `gen_theme_guard_files.py`, full Lua 5.1 spec suite, `luacheck`, and `--verify-shipped` (`COPY 4 / PATCH 12`). |

---

## 8. Read-Only Verification Spike Results (Labelled Spike — Zero Production Code)

To verify two core design claims before asking Jeremy to approve Slice 1, a throwaway read-only Lua 5.1 spike was run against the unmodified `22ac649a` tree (`lua5.1` loading the full `MightiePack.toc` in harness order):

- **Spike 1 — L34 Paladin `intPerCrit` formula error:** `Healer.lua:92,573` computes `54.0 * (34 / 60) = 30.60 Int/%` (`0.03268 %/Int`). `Arbitration.lua:136` recorded the live Forever L34 Paladin measurement as `0.0288 %/Int` (`34.72 Int/%`). The hardcoded linear formula overstates Intellect→Crit by **+13.5% relative** (equivalently `-11.9%` on `Int/%`) — proving `intCritSlope` fixes a real live Forever error today.
- **Spike 2 — Uncalibrated sub-60 `Caster.judge` baseline:** On a L34 Frost Mage (`+10 Int` vs `+4 SP`), `Caster.judge` returned `state=NOT_UPGRADE, margin=-1.1763%, band=±0.5008%` with the `±30%` sub-60 `intCritScale` leg active (`Caster.lua:709-712`).
- **Spike 3 — Zero-vendored-edit `_totals` propagation:** Wrapping `ChestAdvisor._totals` to attach `value.truth = { intCritSlope = 0.0288 }` propagates cleanly through every `with*Totals` shallow copy (`TankAuthority.lua:215`, `CasterAuthority.lua:332`, `PhysicalAuthority.lua:409`, `HealerAuthority.lua:427`, `StatFocus.lua:535`, `BestSet.lua:3417`) with zero edits under `MightiePack/Modules/Touchstone/`.
- **Spike 4 — Vendored pin & TOC parity at `22ac649a`:** 12 patch files in `tools/touchstone-patches/`, `COPY 4 / PATCH 12` pin intact, full TOC loads cleanly under Lua 5.1.5.

---

## 9. Open Design Questions for Jeremy (With Recommendations)

1. **Private MPX Exporter Spec (Blocking Slice 1 Wire Format):**
   - *Question:* Can Bruce/Jeremy share the private MPX exporter format spec so `TruthLayer.Serialize()` emits the exact expected format on day one instead of a provisional format?
   - *Recommendation:* **Share MPX spec before Slice 1 build starts**; keep the internal `TruthLayer` data model decoupled from the serializer so swapping/aligning the wire grammar is a 1-function job.

2. **Per-Character Calibration Store Location:**
   - *Options:*
     - **(A — Recommended)** New `## SavedVariablesPerCharacter: ChestAdvisorDB, MightiePackCharDB` → `MightiePackCharDB.truthLayer` (clean pack ownership, zero collision with standalone Touchstone, automatic per-character isolation, transparent read-through migration of `ChestAdvisorDB.spiritCal`).
     - **(B)** Account-wide `MightiePackDB.truthLayer.chars[realm..name]` (zero `.toc` SV edit, easier cross-alt empirical pooling later, slightly more key/secret-name boilerplate).
     - **(C)** Keep piggybacking on `ChestAdvisorDB.truthLayer` (matches `SpiritCal`/`OffSpec` today, but couples pack plumbing to Touchstone's SV).
   - *Recommendation:* **Option A (`MightiePackCharDB`)** — cleanest per-character ownership with zero TOC test breakage (`umbrella_spec.lua` and `no_nodetrail_keys_spec.lua` only pin `SavedVariables:`, not `SavedVariablesPerCharacter:`).

3. **Uncertainty Band on Measured `intCritSlope`:**
   - *Options:*
     - **(A — Recommended)** When `totals.truth.intCritSlope` is measured at the character's exact level/build, **drop the `±30%` sub-60 `intCritScale` extrapolation leg** (`Caster.lua:709`, `Healer.lua:691`, `Threat.lua:365`) — `GetSpellCritChance` is deterministic to 4 dp (`Arbitration.lua:136`), so there is no extrapolation uncertainty left.
     - **(B)** Replace `±30%` with a small residual measurement band (e.g. `±2%`) to match `SpiritCal`'s `pt.spirit` conservatism.
   - *Recommendation:* **Option A** — unlike Spirit casting regen (where fight-window and drink assumptions still carry `±30%` variance), `GetSpellCritChance / dInt` is an exact character-sheet linear slope verified to 4 decimal places.

4. **Home Tab Top-3 Placement (`Window/HearthTab.lua`):**
   - *Options:*
     - **(A — Recommended)** Dedicated full-width **`728 × 104 px` bottom band** (`ROAD AHEAD — TOP 3 UPGRADES` + Milestone Header) inside the existing `112 px` empty bottom margin (`y = -504..-608`), keeping portrait, stat tiles, professions, and Co-Pilot Suggestions untouched.
     - **(B)** Replace or merge with the `480 × 144 px` Co-Pilot Suggestions box (narrower rows, loses existing bag-space / crafting / radar suggestions).
   - *Recommendation:* **Option A** — uses dead space, preserves `hearth_home_spec.lua`, and gives each upgrade row `712 px` to read cleanly without truncation.

5. **AH Scan Snapshot Lifetime Across `/reload` (Phase 2):**
   - *Options:*
     - **(A — Recommended for Phase 2)** Retain `AuctionUpgrades`'s last scan **in-memory across `AUCTION_HOUSE_CLOSED`** (timestamped, invalidated on equip/level/spec change or `4h` TTL) — zero SV bloat, always fresh within the current play session.
     - **(B)** Persist last AH snapshot into `MightiePackCharDB` so Top-3 AH rows survive `/reload` / relog (with strict TTL + staleness badge).
   - *Recommendation:* **Option A for Phase 2**, revisit Option B only if players report losing AH plans across `/reload` in playtesting.

6. **Cross-Route Ordering in the Top-3 List (`Bag` vs `Quest` vs `AH` vs `Craft`):**
   - *Options:*
     - **(A — Recommended)** **Pure Touchstone gain order** (`ExtractRank` tier desc → `%` margin desc → ilvl delta desc) across all routes, with **per-slot dominance** (an owned `Bag` upgrade for slot X automatically suppresses weaker external routes for slot X) and factual route/effort chips (`BAG · Now`, `QUEST · Turn in`, `AH · 18g 4m`).
     - **(B)** Strict two-tier sort: all `Immediate` items (`Bag`, `Turn in now`, `Craftable now`) always above all `In-progress / AH / Craft` items regardless of gain size.
   - *Recommendation:* **Option A** — a `+0.6%` bag swap shouldn't bury a `+8.4%` ready-to-turn-in quest weapon or AH upgrade, while per-slot dominance prevents ever recommending a weaker external item for a slot you already have an upgrade for in bags.

---

*End of scoping & design document. No production files were modified; build and merge go-aheads remain Jeremy's word alone.*
