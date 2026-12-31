-- physical_hybrids_warrior_spec.lua — Batch 3 PR 5a:
--   * Shared multi-channel refactor (melee vs hybridSpellDps, P.SPELL_BASE_MISS)
--   * B3-24: Enhancement spell channel split (exempt from pExp, Agi-crit, mHaste)
--   * B3-25: Enhancement NaturePower (0.75) / FirePower (0.25) + ±15% band
--   * B3-28 (Physical half): Maelstrom Weapon, Tidal Focus, Elemental Devastation
--   * C1-2: Retribution Holy spell channel split + live spec.cotlRank
--   * C1-7: Warrior fury ohPenalty=0.625 (dwSpecRank 0..5), arms/fury critMult=2.20
--           (impaleRank 0..2), Trap 1 (ReadTotals OH divisor), Trap 2 (critMultDelta)
--   * ReadTotals spellHit / spellCrit + secret screening + purity guard
--
-- Run from the repo root:  lua5.1 tests/physical_hybrids_warrior_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."
local MODELS = root .. "/MightiePack/Modules/Models/"

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end
local function near(a, b, eps)
  return type(a) == "number" and type(b) == "number"
    and math.abs(a - b) <= (eps or 1e-6)
end
local function withGlobals(overrides, fn)
  local saved, sent = {}, {}
  for k, v in pairs(overrides) do
    local cur = rawget(_G, k)
    saved[k] = (cur == nil) and sent or cur
    rawset(_G, k, v)
  end
  local ok, err = pcall(fn)
  for k, v in pairs(saved) do
    rawset(_G, k, (v == sent) and nil or v)
  end
  if not ok then error(err, 2) end
end

local pkg = { Models = {} }
local P = assert(loadfile(MODELS .. "Physical.lua"))("MightiePack", pkg)
local UNMEAS = { unmeasured = true }

local function makeTotals(opts)
  local o = opts or {}
  local lvl = o.level or 60
  return {
    level = lvl,
    physical = {
      attackPower = o.attackPower or 800,
      weaponDps = o.weaponDps or 45,
      weaponSpeed = o.weaponSpeed or 2.6,
      ohWeaponDps = o.ohWeaponDps,
      ohWeaponSpeed = o.ohWeaponSpeed,
      spellPower = o.spellPower or 0,
      spellHit = o.spellHit,
      spellCrit = o.spellCrit,
      crit = o.crit or 20,
      hit = o.hit or 6,
      expertise = o.expertise or 0,
      haste = o.haste or 0,
      level = lvl,
    },
  }
end

-- ── 1. Purity guard & exported constants ────────────────────────────────────
do
  local f = io.open(MODELS .. "Physical.lua", "r")
  local code = f and f:read("*a") or ""
  if f then f:close() end
  check(code:find('rawget(_G, "C_Traits")', 1, true) == nil, "purity: no rawget C_Traits in Physical.lua")
  check(code:find("GetNodeInfo", 1, true) == nil, "purity: no GetNodeInfo in Physical.lua")
  check(code:find("GetTalentInfo", 1, true) == nil, "purity: no GetTalentInfo in Physical.lua")
  check(code:find("GetNumTalentTabs", 1, true) == nil, "purity: no GetNumTalentTabs in Physical.lua")

  check(P.DW_OH_PENALTY == 0.50, "constant: P.DW_OH_PENALTY stays 0.50")
  check(type(P.SPELL_BASE_MISS) == "table"
    and P.SPELL_BASE_MISS.leveling == 4.0
    and P.SPELL_BASE_MISS.dungeon == 6.0
    and P.SPELL_BASE_MISS.raid == 17.0,
    "constant: P.SPELL_BASE_MISS = { leveling=4, dungeon=6, raid=17 }")
  check(P.CONTEXTS.leveling.spellMiss == 4.0
    and P.CONTEXTS.dungeon.spellMiss == 6.0
    and P.CONTEXTS.raid.spellMiss == 17.0,
    "constant: P.CONTEXTS carries spellMiss")
  check(P.PERTURB.critMultDelta == 0.15 and P.PERTURB.critMultAlt == nil,
    "constant: P.PERTURB.critMultDelta = 0.15 replaces critMultAlt")
  check(P.MAELSTROM_SPELL_HIT[0] == 0 and P.MAELSTROM_SPELL_HIT[1] == 1
    and P.MAELSTROM_SPELL_HIT[2] == 3 and P.MAELSTROM_SPELL_HIT[3] == 5
    and P.MAELSTROM_SPELL_HIT[4] == 7 and P.MAELSTROM_SPELL_HIT[5] == 9,
    "constant: P.MAELSTROM_SPELL_HIT table")
  check(P.MAELSTROM_LB_DMG_PER_STACK[0] == 0 and P.MAELSTROM_LB_DMG_PER_STACK[5] == 0.15,
    "constant: P.MAELSTROM_LB_DMG_PER_STACK table")
end

-- ── 2. B3-24: Enhancement spell channel split ───────────────────────────────
do
  local enhRaid = { class = "SHAMAN", weightsKey = "enhancement", context = "raid", level = 60, maelstromWeaponRank = 0 }
  local tot = makeTotals({ attackPower = 800, weaponDps = 40, crit = 20, hit = 8, spellHit = 0, spellCrit = 10, spellPower = 100 })
  local jBase = P.judge({ SpellPower = 10 }, {}, enhRaid, tot, UNMEAS)
  check(type(jBase) == "table", "B3-24: Enhancement +10 SP judges in raid")
  local cp, ep = jBase.byContext.raid.cp, jBase.byContext.raid.ep
  -- Spell channel uses raid spellMiss=17%, spellCrit=10% (1.50x -> mSpellCrit=1.05).
  check(near(ep.pSpellHit, 0.83, 1e-9), "B3-24: raid pSpellHit = 0.83 with 0 spellHit and MW 0/5")
  check(near(ep.mSpellCrit, 1.05, 1e-9), "B3-24: mSpellCrit = 1 + 0.10*0.50 = 1.05")
  check(near(cp.hybridSpellDps - ep.hybridSpellDps, (10 * 0.10) * 0.83 * 1.05, 1e-9),
    "B3-24: +10 SP scales only by pSpellHit*mSpellCrit (no pExp, no mHaste)")
  -- Expertise and Haste move ONLY meleeDps, never hybridSpellDps.
  local jExp = P.judge({ Expertise = 2 }, {}, enhRaid, tot, UNMEAS)
  check(near(jExp.byContext.raid.cp.hybridSpellDps, jExp.byContext.raid.ep.hybridSpellDps, 1e-12)
    and jExp.byContext.raid.cp.meleeDps > jExp.byContext.raid.ep.meleeDps,
    "B3-24: Expertise moves melee channel only, not hybridSpellDps")
  local jHaste = P.judge({ Haste = 50 }, {}, enhRaid, tot, UNMEAS)
  check(near(jHaste.byContext.raid.cp.hybridSpellDps, jHaste.byContext.raid.ep.hybridSpellDps, 1e-12)
    and jHaste.byContext.raid.cp.meleeDps > jHaste.byContext.raid.ep.meleeDps,
    "B3-24: Haste moves melee channel only, not hybridSpellDps")
  local jAgi = P.judge({ Agility = 20 }, {}, enhRaid, tot, UNMEAS)
  check(near(jAgi.byContext.raid.cp.hybridSpellDps, jAgi.byContext.raid.ep.hybridSpellDps, 1e-12)
    and jAgi.byContext.raid.cp.meleeDps > jAgi.byContext.raid.ep.meleeDps,
    "B3-24: Agility moves melee crit only, not hybridSpellDps")
  -- spec.playerSpellHitPercent override works.
  local enhHit = { class = "SHAMAN", weightsKey = "enhancement", context = "raid", level = 60,
    maelstromWeaponRank = 0, playerSpellHitPercent = 5 }
  local jHit = P.judge({ SpellPower = 10 }, {}, enhHit, tot, UNMEAS)
  check(near(jHit.byContext.raid.ep.pSpellHit, 0.88, 1e-9),
    "B3-24: spec.playerSpellHitPercent=5 lifts raid pSpellHit to 0.88")
  -- Int->spellCrit uses Shaman intPerCrit60 = 59.2.
  local jInt = P.judge({ Intellect = 59.2 }, {}, enhRaid, tot, UNMEAS)
  check(near(jInt.byContext.raid.cp.mSpellCrit - jInt.byContext.raid.ep.mSpellCrit, 0.005, 1e-9),
    "B3-24: +59.2 Int adds +1% spell crit -> +0.005 mSpellCrit on Enhancement")
end

-- ── 3. B3-25: Enhancement NaturePower / FirePower pricing + ±15% band ───────
do
  local enh = { class = "SHAMAN", weightsKey = "enhancement", context = "dungeon", level = 60 }
  local profEnh = P.SPEC_PROFILES.SHAMAN.enhancement
  check(profEnh.spellSchools.NaturePower == 0.75 and profEnh.spellSchools.FirePower == 0.25,
    "B3-25: SHAMAN.enhancement spellSchools = { NaturePower=0.75, FirePower=0.25 }")
  check(P.wordClass("NaturePower", profEnh, UNMEAS) == "priced", "B3-25: NaturePower priced")
  check(P.wordClass("FirePower", profEnh, UNMEAS) == "priced", "B3-25: FirePower priced")
  check(P.wordClass("FrostPower", profEnh, UNMEAS) == "unmeasured", "B3-25: FrostPower stays unmeasured")
  check(P.wordClass("NaturePower", P.SPEC_PROFILES.WARRIOR.arms, UNMEAS) == "unmeasured",
    "B3-25: NaturePower stays unmeasured for arms")

  local tot = makeTotals({ attackPower = 800, weaponDps = 40, crit = 20, hit = 6, spellHit = 0, spellPower = 100 })
  local sc = P.prepareScorer(enh, tot, UNMEAS)
  check(type(sc) == "table" and sc.pricedWords.NaturePower == true and sc.pricedWords.FirePower == true,
    "B3-25: prepareScorer().pricedWords exposes NaturePower & FirePower for BestSet")

  local jNat = P.judge({ NaturePower = 40 }, {}, enh, tot, UNMEAS)
  local jFire = P.judge({ FirePower = 40 }, {}, enh, tot, UNMEAS)
  local jSp30 = P.judge({ SpellPower = 30 }, {}, enh, tot, UNMEAS)
  local jSp10 = P.judge({ SpellPower = 10 }, {}, enh, tot, UNMEAS)
  check(near(jNat.margin, jSp30.margin, 1e-9), "B3-25: +40 NaturePower == +30 SpellPower (0.75 share)")
  check(near(jFire.margin, jSp10.margin, 1e-9), "B3-25: +40 FirePower == +10 SpellPower (0.25 share)")
  check(jNat.bandSource == "Enhancement school share +15%" or jNat.bandSource == "Enhancement school share -15%",
    "B3-25: NaturePower band includes ±15% school share shift (got " .. tostring(jNat.bandSource) .. ")")
  -- With both moving identically (+40 each = +40 generic SP), school shifts cancel!
  local jBoth = P.judge({ NaturePower = 40, FirePower = 40 }, {}, enh, tot, UNMEAS)
  local jSp40 = P.judge({ SpellPower = 40 }, {}, enh, tot, UNMEAS)
  check(near(jBoth.margin, jSp40.margin, 1e-9), "B3-25: +40 Nature + 40 Fire == +40 SpellPower")
end

-- ── 4. B3-28 (Physical half): MW / TF / Elemental Devastation ───────────────
do
  local tot = makeTotals({ attackPower = 800, weaponDps = 40, crit = 20, hit = 0, spellHit = 0, spellCrit = 20, spellPower = 100 })
  -- Fallback MW rank by level: 5 at >=40, level-34 at 35..39, 0 below 35.
  local j40 = P.judge({ SpellPower = 10 }, {}, { class = "SHAMAN", weightsKey = "enhancement", context = "raid", level = 40 }, makeTotals({ level = 40, hit = 0, spellHit = 0 }), UNMEAS)
  local j37 = P.judge({ SpellPower = 10 }, {}, { class = "SHAMAN", weightsKey = "enhancement", context = "raid", level = 37 }, makeTotals({ level = 37, hit = 0, spellHit = 0 }), UNMEAS)
  local j30 = P.judge({ SpellPower = 10 }, {}, { class = "SHAMAN", weightsKey = "enhancement", context = "raid", level = 30 }, makeTotals({ level = 30, hit = 0, spellHit = 0 }), UNMEAS)
  check(near(j40.byContext.raid.ep.pSpellHit, 0.92, 1e-9), "B3-28: MW fallback L40 -> 5/5 (+9% spell hit -> 17-9=8% miss)")
  check(near(j37.byContext.raid.ep.pSpellHit, 0.88, 1e-9), "B3-28: MW fallback L37 -> 3/5 (+5% spell hit -> 17-5=12% miss)")
  check(near(j30.byContext.raid.ep.pSpellHit, 0.83, 1e-9), "B3-28: MW fallback L30 -> 0/5 (+0% spell hit -> 17% miss)")

  -- Explicit MW rank < 5 scales Enhancement spell base by (1 + 5*perStack) / 1.75.
  local jMw5 = P.judge({ SpellPower = 10 }, {}, { class = "SHAMAN", weightsKey = "enhancement", context = "raid", level = 60, maelstromWeaponRank = 5 }, tot, UNMEAS)
  local jMw0 = P.judge({ SpellPower = 10 }, {}, { class = "SHAMAN", weightsKey = "enhancement", context = "raid", level = 60, maelstromWeaponRank = 0 }, tot, UNMEAS)
  local expectedBase0 = 50 * (1.0 / 1.75) + 100 * 0.10
  local expectedOut0 = expectedBase0 * 0.83 * 1.10
  check(near(jMw0.byContext.raid.ep.hybridSpellDps, expectedOut0, 1e-9),
    "B3-28: explicit MW 0/5 scales enhSpellBase by 1/1.75")
  check(near(jMw5.byContext.raid.ep.hybridSpellDps, (50 + 10) * 0.92 * 1.10, 1e-9),
    "B3-28: explicit MW 5/5 keeps enhSpellBase unscaled (1.0) and +9% spell hit")

  -- Tidal Focus: silent +1..5% hit offset on BOTH melee and spell hit (never deducted).
  local jTf0 = P.judge({ AttackPower = 20 }, {}, { class = "SHAMAN", weightsKey = "enhancement", context = "raid", level = 60, tidalFocusRank = 0, maelstromWeaponRank = 0 }, tot, UNMEAS)
  local jTf5 = P.judge({ AttackPower = 20 }, {}, { class = "SHAMAN", weightsKey = "enhancement", context = "raid", level = 60, tidalFocusRank = 5, maelstromWeaponRank = 0 }, tot, UNMEAS)
  check(near(jTf5.byContext.raid.ep.pHit - jTf0.byContext.raid.ep.pHit, 0.05, 1e-9),
    "B3-28: Tidal Focus 5/5 adds +5% melee hit offset")
  check(near(jTf5.byContext.raid.ep.pSpellHit - jTf0.byContext.raid.ep.pSpellHit, 0.05, 1e-9),
    "B3-28: Tidal Focus 5/5 adds +5% spell hit offset")

  -- Elemental Devastation: +3/6/9% melee crit weighted by effSpellCritPct / 100.
  local jEd0 = P.judge({ Strength = 10 }, {}, { class = "SHAMAN", weightsKey = "enhancement", context = "raid", level = 60, elementalDevastationRank = 0 }, tot, UNMEAS)
  local jEd3 = P.judge({ Strength = 10 }, {}, { class = "SHAMAN", weightsKey = "enhancement", context = "raid", level = 60, elementalDevastationRank = 3 }, tot, UNMEAS)
  -- spellCrit = 20%, ED 3/3 -> +9% * 0.20 = +1.8% melee crit -> mCrit rises by 0.018.
  check(near(jEd3.byContext.raid.ep.mCrit - jEd0.byContext.raid.ep.mCrit, 0.018, 1e-9),
    "B3-28: Elemental Devastation 3/3 at 20% spell crit adds +1.8% melee crit")
end

-- ── 5. C1-2: Retribution Holy spell channel + live cotlRank ─────────────────
do
  local tot = makeTotals({ attackPower = 700, weaponDps = 50, weaponSpeed = 3.3, crit = 15, hit = 4, spellHit = 0, spellCrit = 12, spellPower = 60 })
  local retRaid = { class = "PALADIN", weightsKey = "ret", context = "raid", level = 60 }
  local jSp = P.judge({ SpellPower = 20 }, {}, retRaid, tot, UNMEAS)
  local ep = jSp.byContext.raid.ep
  check(near(ep.pSpellHit, 0.83, 1e-9), "C1-2: Ret raid pSpellHit = 0.83")
  check(near(ep.mSpellCrit, 1.06, 1e-9), "C1-2: Ret mSpellCrit = 1 + 0.12*0.50 = 1.06")
  local jExp = P.judge({ Expertise = 3 }, {}, retRaid, tot, UNMEAS)
  check(near(jExp.byContext.raid.cp.hybridSpellDps, jExp.byContext.raid.ep.hybridSpellDps, 1e-12),
    "C1-2: Expertise does not affect Ret Holy spell channel")
  local jHaste = P.judge({ Haste = 50 }, {}, retRaid, tot, UNMEAS)
  check(near(jHaste.byContext.raid.cp.hybridSpellDps, jHaste.byContext.raid.ep.hybridSpellDps, 1e-12),
    "C1-2: Melee Haste does not affect Ret Holy spell channel")
  -- Paladin intPerCrit60 = 59.9.
  local jInt = P.judge({ Intellect = 59.9 }, {}, { class = "PALADIN", weightsKey = "ret", context = "raid", level = 60, cotlRank = 0 }, tot, UNMEAS)
  check(near(jInt.byContext.raid.cp.mSpellCrit - jInt.byContext.raid.ep.mSpellCrit, 0.005, 1e-9),
    "C1-2: +59.9 Int adds +1% spell crit -> +0.005 mSpellCrit on Ret")
  -- Live cotlRank overrides baked 0.60.
  local jCotl0 = P.judge({ Intellect = 10 }, {}, { class = "PALADIN", weightsKey = "ret", context = "raid", level = 60, cotlRank = 0 }, tot, UNMEAS)
  local jCotl3 = P.judge({ Intellect = 10 }, {}, { class = "PALADIN", weightsKey = "ret", context = "raid", level = 60, cotlRank = 3 }, tot, UNMEAS)
  local jCotl5 = P.judge({ Intellect = 10 }, {}, { class = "PALADIN", weightsKey = "ret", context = "raid", level = 60, cotlRank = 5 }, tot, UNMEAS)
  local jCotlFb = P.judge({ Intellect = 10 }, {}, retRaid, tot, UNMEAS)
  check(near(jCotl5.margin, jCotlFb.margin, 1e-12), "C1-2: cotlRank=5 matches baked fallback 0.60")
  check(jCotl0.margin < jCotl3.margin and jCotl3.margin < jCotl5.margin,
    "C1-2: live cotlRank scales monotonically (0 < 3 < 5)")
  -- HolyPower remains priced.
  local jHp = P.judge({ HolyPower = 20 }, {}, retRaid, tot, UNMEAS)
  check(near(jHp.margin, jSp.margin, 1e-9) and #(jHp.ignored or {}) == 0,
    "C1-2: HolyPower remains priced identically to SpellPower on Ret")
end

-- ── 6. C1-7: Warrior DPS constants + Trap 1 + Trap 2 ───────────────────────
do
  local profFury = P.SPEC_PROFILES.WARRIOR.fury
  local profArms = P.SPEC_PROFILES.WARRIOR.arms
  check(profFury.ohPenalty == 0.625 and profFury.critMult == 2.20,
    "C1-7: WARRIOR.fury ohPenalty=0.625, critMult=2.20")
  check(profArms.critMult == 2.20, "C1-7: WARRIOR.arms critMult=2.20")

  -- Trap 1: P.ReadTotals uses effectiveOhPenalty for Fury (0.625), dwSpecRank overrides, Rogue stays 0.50.
  local function testOhRead(spec, ohAvg, wantOhDps, label)
    P._cachedPhysical = nil
    withGlobals({
      UnitLevel = function() return 60 end,
      UnitAttackPower = function() return 700, 0, 0 end, -- AP/14 = 50
      GetCritChance = function() return 20 end,
      GetMeleeHaste = function() return 0 end,
      UnitAttackSpeed = function() return 2.4, 2.0 end,
      UnitDamage = function() return 240, 240, ohAvg, ohAvg end,
    }, function()
      local snap = P.ReadTotals(spec)
      check(type(snap) == "table" and near(snap.ohWeaponDps, wantOhDps, 1e-6),
        label .. " (got " .. tostring(snap and snap.ohWeaponDps) .. ", want " .. tostring(wantOhDps) .. ")")
    end)
  end
  -- (40 + 50) * pen * 2.0
  testOhRead({ class = "WARRIOR", weightsKey = "fury" }, 90 * 0.625 * 2.0, 40.0,
    "Trap 1: ReadTotals Fury default uses 0.625")
  testOhRead({ class = "WARRIOR", weightsKey = "fury", dwSpecRank = 0 }, 90 * 0.50 * 2.0, 40.0,
    "Trap 1: ReadTotals Fury dwSpecRank=0 uses 0.50")
  testOhRead({ class = "WARRIOR", weightsKey = "fury", dwSpecRank = 3 }, 90 * 0.575 * 2.0, 40.0,
    "Trap 1: ReadTotals Fury dwSpecRank=3 uses 0.575")
  testOhRead({ class = "ROGUE", weightsKey = "combat" }, 90 * 0.75 * 2.0, 40.0,
    "Trap 1: ReadTotals Combat Rogue uses 0.75 (B3-06)")
  testOhRead({ class = "ROGUE", weightsKey = "combat", dwSpecRank = 5 }, 90 * 0.75 * 2.0, 40.0,
    "Trap 1: ReadTotals Combat Rogue ignores dwSpecRank and stays 0.75")
  testOhRead({ class = "ROGUE", weightsKey = "assassination" }, 90 * 0.50 * 2.0, 40.0,
    "Trap 1: ReadTotals Assassination Rogue stays 0.50 (B3-06)")
  testOhRead({ class = "ROGUE", weightsKey = "subtlety" }, 90 * 0.50 * 2.0, 40.0,
    "Trap 1: ReadTotals Subtlety Rogue stays 0.50 (B3-06)")

  -- Trap 1 in computeOutput: Fury OH weapon swap uses 0.625 vs dwSpecRank=0 using 0.50.
  local totDW = makeTotals({ attackPower = 700, weaponDps = 50, weaponSpeed = 2.4, ohWeaponDps = 40, ohWeaponSpeed = 2.0, crit = 20, hit = 6 })
  local ohMode = { unmeasured = true, modeledWeapon = true, weaponSlot = "oh" }
  local jFury5 = P.judge({ WeaponDps = 50, WeaponSpeed = 2.0 }, { WeaponDps = 40, WeaponSpeed = 2.0 },
    { class = "WARRIOR", weightsKey = "fury", context = "dungeon", level = 60 }, totDW, ohMode)
  local jFury0 = P.judge({ WeaponDps = 50, WeaponSpeed = 2.0 }, { WeaponDps = 40, WeaponSpeed = 2.0 },
    { class = "WARRIOR", weightsKey = "fury", context = "dungeon", level = 60, dwSpecRank = 0 }, totDW, ohMode)
  check(jFury5.margin > jFury0.margin,
    "C1-7: Fury 5/5 DW Spec (0.625) values OH +10 DPS higher than 0/5 (0.50)")

  -- Trap 2: critMultDelta = 0.15 gives non-zero band relative to resolved critMult (even at 2.20!).
  local jArmsCrit = P.judge({ Crit = 14 }, {}, { class = "WARRIOR", weightsKey = "arms", context = "dungeon", level = 60 },
    makeTotals({ attackPower = 900, weaponDps = 60, crit = 20, hit = 6 }), UNMEAS)
  check(jArmsCrit.band > 0 and (jArmsCrit.bandSource == "crit multiplier low" or jArmsCrit.bandSource == "crit multiplier high"),
    "Trap 2: Arms critMult=2.20 emits non-zero critMultDelta band (got " .. tostring(jArmsCrit.band) .. " / " .. tostring(jArmsCrit.bandSource) .. ")")
  -- impaleRank overrides critMult (0 -> 2.00, 1 -> 2.10, 2 -> 2.20).
  local jImp0 = P.judge({ Crit = 14 }, {}, { class = "WARRIOR", weightsKey = "arms", context = "dungeon", level = 60, impaleRank = 0 },
    makeTotals({ attackPower = 900, weaponDps = 60, crit = 20, hit = 6 }), UNMEAS)
  local jImp1 = P.judge({ Crit = 14 }, {}, { class = "WARRIOR", weightsKey = "arms", context = "dungeon", level = 60, impaleRank = 1 },
    makeTotals({ attackPower = 900, weaponDps = 60, crit = 20, hit = 6 }), UNMEAS)
  check(jImp0.margin < jImp1.margin and jImp1.margin < jArmsCrit.margin,
    "C1-7: impaleRank 0 < 1 < 2 increases Crit margin")
end

-- ── 7. ReadTotals spellHit / spellCrit & secret screening ───────────────────
do
  P._cachedPhysical = nil
  local sawSchool = nil
  withGlobals({
    UnitLevel = function() return 60 end,
    UnitAttackPower = function() return 700, 0, 0 end,
    GetCritChance = function() return 18 end,
    GetMeleeHaste = function() return 0 end,
    UnitAttackSpeed = function() return 3.3, nil end,
    UnitDamage = function() return 330, 330, 0, 0 end,
    GetSpellBonusDamage = function(s) return s == 2 and 55 or 0 end,
    GetSpellCritChance = function(s) sawSchool = s; return 11.5 end,
    Verdict = {
      playerHitPercent = function(k) return k == "spell" and 4.5 or 6.0 end,
      playerExpertisePercent = function() return 1.0 end,
    },
  }, function()
    local snap = P.ReadTotals({ class = "PALADIN", weightsKey = "ret" })
    check(type(snap) == "table" and snap.hit == 6.0 and snap.spellHit == 4.5
      and snap.spellCrit == 11.5 and sawSchool == 2,
      "ReadTotals: Ret reads spellHit=4.5 and GetSpellCritChance(2)=11.5")
  end)

  P._cachedPhysical = nil
  withGlobals({
    UnitLevel = function() return 60 end,
    UnitAttackPower = function() return 700, 0, 0 end,
    GetCritChance = function() return 18 end,
    GetMeleeHaste = function() return 0 end,
    UnitAttackSpeed = function() return 2.6, nil end,
    UnitDamage = function() return 260, 260, 0, 0 end,
    GetSpellBonusDamage = function(s) return s == 4 and 40 or 0 end,
    GetSpellCritChance = function(s) sawSchool = s; return 14.2 end,
    Verdict = { playerHitPercent = function() return 3.0 end },
  }, function()
    local snap = P.ReadTotals({ class = "SHAMAN", weightsKey = "enhancement" })
    check(type(snap) == "table" and snap.spellCrit == 14.2 and sawSchool == 4,
      "ReadTotals: Enhancement reads GetSpellCritChance(4)=14.2")
  end)

  local SECRET = {}
  P._cachedPhysical = nil
  withGlobals({
    issecretvalue = function(v) return v == SECRET end,
    UnitLevel = function() return 60 end,
    UnitAttackPower = function() return 700, 0, 0 end,
    GetCritChance = function() return 18 end,
    GetMeleeHaste = function() return 0 end,
    UnitAttackSpeed = function() return 2.6, nil end,
    UnitDamage = function() return 260, 260, 0, 0 end,
    GetSpellCritChance = function() return SECRET end,
    Verdict = { playerHitPercent = function(k) return k == "spell" and SECRET or 3.0 end },
  }, function()
    local snap = P.ReadTotals({ class = "SHAMAN", weightsKey = "enhancement" })
    check(snap == nil, "ReadTotals: secret spellHit/spellCrit fails closed (nil)")
  end)
  P._cachedPhysical = nil
end

io.stdout:write(string.format("physical_hybrids_warrior_spec: %d checks, %d failed\n", checks, failed))
os.exit(failed == 0 and 0 or 1)
