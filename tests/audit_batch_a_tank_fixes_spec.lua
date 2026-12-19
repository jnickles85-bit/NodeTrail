-- audit_batch_a_tank_fixes_spec.lua — Behavioural specs for Audit Batch A:
--   T-01: Paladin SP fold drops Healing/3 entirely (Healing -> ZERO in both
--         Threat and Tank), re-bases all 5 measured Paladin slopes to the
--         Dec 18-19 in-game reads, and re-bases Tank.SOF anchor (84 / 32 / 0.10,
--         healConversion = 0).
--   T-02: Prot Paladin live totals prefer Holy SP (totals.tank.spellPower) over
--         min-school bonusDamage and read live melee hit without double-counting
--         Precision (+3%).
--   T-03: Warrior and Paladin Threat do not double-count baseline Agi/Int into
--         all-in GetCritChance()/GetSpellCritChance(); Paladin melee abilities
--         use totals.meleeCrit (GetCritChance), not spell crit.
--   T-04: Paladin holy_strike_weapon ("hs") computes weaponTerm > 0; Warrior
--         heroic_strike has weaponM = 1.0 (matching Bear Maul).
--   T-05: pairFoldJudgements breaks ties between Authority judgements by
--         Authority margin so a candidate strictly beating two unequal rings
--         picks the weaker ring (slot 12) instead of defaulting to slot 11.
--
-- Run from the repo root:  lua5.1 tests/audit_batch_a_tank_fixes_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"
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
  return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= (eps or 1e-9)
end

_G.UnitLevel = function() return 49 end
assert(loadfile(TOUCH .. "Constants.lua"))()
assert(loadfile(TOUCH .. "Weights.lua"))()
assert(loadfile(TOUCH .. "ChestAdvisor/StatOrders.lua"))()
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
_G.Verdict = V
local A = assert(loadfile(TOUCH .. "ChestAdvisor/Arbitration.lua"))()
_G.Arbitration = A

local pkg = { Models = {} }
local Tank = assert(loadfile(MODELS .. "Tank.lua"))("MightiePack", pkg)
local Threat = assert(loadfile(MODELS .. "Threat.lua"))("MightiePack", pkg)
local TA = assert(loadfile(MODELS .. "TankAuthority.lua"))("MightiePack", pkg)

local function abilityById(sheet, id)
  for _, a in ipairs(sheet.abilities or {}) do
    if a.id == id then return a end
  end
  return nil
end

local palSpec = {
  class = "PALADIN", weightsKey = "prot", level = 49, context = "dungeon",
  role = "spell", clientRole = "TANK", tankPosture = "balanced",
}
local warSpec = {
  class = "WARRIOR", weightsKey = "prot", level = 49, context = "dungeon",
  role = "melee", clientRole = "TANK", tankPosture = "balanced",
}

local function palTotals(extra)
  local t = {
    level = 49, pool = 0, regenCasting = 0, crit = 10, meleeCrit = 12, haste = 0,
    hpPerStamina = 15, bonusHealing = 160, bonusDamage = 84,
    stats = {
      Strength = 170, Agility = 75, Stamina = 220, Intellect = 130,
      Spirit = 95, Armor = 3400,
    },
    tank = {
      hpMax = 3800, armor = 3400, defense = 250, dodge = 6, parry = 6,
      blockChance = 12, blockValue = 45, hpPerStamina = 15, level = 49,
      spellPower = 84, bonusHealing = 160,
    },
  }
  if type(extra) == "table" then
    for k, v in pairs(extra) do t[k] = v end
  end
  return t
end

-- ═══════════════════════════════════════════════════════════════════════════
-- T-01: Drop Healing/3 from damage fold; Healing -> ZERO; 5 slopes; Tank SOF
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- 1. Healing is ZERO (not priced, not refused) in both Threat and Tank AM1.
  check(Threat.wordClass("Healing", 49, palSpec) == "zero",
    "T-01: Threat classifies Healing as zero (got " .. tostring(Threat.wordClass("Healing", 49, palSpec)) .. ")")
  check(Tank.wordClass("Healing", palSpec, 49, { am1 = true }) == "zero",
    "T-01: Tank AM1 classifies Healing as zero (got " .. tostring(Tank.wordClass("Healing", palSpec, 49, { am1 = true })) .. ")")

  -- 2. Combined Rune Sword (+43 SD/+43 Heal) strictly beats split Bludgeon
  --    (+27 SD/+80 Heal) on BOTH Threat and Tank AM1 survival, and pure Healing
  --    delta produces 0 margin without refusing.
  local runeStats = { SpellDamage = 43, Healing = 43 }
  local bludgeonStats = { SpellDamage = 27, Healing = 80 }
  local thRuneVsBludgeon = Threat.judge(runeStats, bludgeonStats, palSpec, palTotals())
  check(type(thRuneVsBludgeon) == "table" and thRuneVsBludgeon.margin > 0,
    "T-01: Threat prefers Rune Sword (+43/+43) over Bludgeon (+27/+80) (margin="
      .. tostring(thRuneVsBludgeon and thRuneVsBludgeon.margin) .. ")")

  local thPureHeal = Threat.judge({ Healing = 80 }, {}, palSpec, palTotals())
  check(type(thPureHeal) == "table" and thPureHeal.margin == 0,
    "T-01: Threat scores pure Healing delta as 0 without refusing (got "
      .. tostring(thPureHeal and thPureHeal.margin) .. ")")

  local tkRuneVsBludgeon = Tank.judge(runeStats, bludgeonStats, palSpec, palTotals(), { am1 = true })
  check(type(tkRuneVsBludgeon) == "table" and tkRuneVsBludgeon.margin > 0,
    "T-01: Tank AM1 prefers Rune Sword (+43/+43) over Bludgeon (+27/+80) (margin="
      .. tostring(tkRuneVsBludgeon and tkRuneVsBludgeon.margin) .. ")")

  local tkPureHeal = Tank.judge({ Healing = 80 }, {}, palSpec, palTotals(), { am1 = true })
  check(type(tkPureHeal) == "table" and tkPureHeal.margin == 0,
    "T-01: Tank AM1 scores pure Healing delta as 0 without refusing (got "
      .. tostring(tkPureHeal and tkPureHeal.margin) .. ")")

  -- 3. Changing baseline bonusHealing must NOT shift Threat TPS or margins.
  local thLowH = Threat.judge({ SpellDamage = 43 }, {}, palSpec, palTotals({ bonusHealing = 0 }))
  local thHighH = Threat.judge({ SpellDamage = 43 }, {}, palSpec, palTotals({ bonusHealing = 600 }))
  check(type(thLowH) == "table" and type(thHighH) == "table"
    and near(thLowH.margin, thHighH.margin, 1e-12),
    "T-01: baseline bonusHealing does not dilute Threat SP margin ("
      .. tostring(thLowH and thLowH.margin) .. " vs " .. tostring(thHighH and thHighH.margin) .. ")")

  -- 4. Five re-measured Paladin slopes (Dec 18-19 in-game reads).
  local s4549 = Threat.SHEETS["45-49"]
  check(near(abilityById(s4549, "seal_of_fury").k, 0.10, 1e-12),
    "T-01: seal_of_fury k = 0.10 (got " .. tostring(abilityById(s4549, "seal_of_fury").k) .. ")")
  check(near(abilityById(s4549, "judgement").k, 0.35, 1e-12),
    "T-01: judgement k = 0.35 (got " .. tostring(abilityById(s4549, "judgement").k) .. ")")
  check(near(abilityById(s4549, "consecration").k, 0.35 / 8, 1e-12),
    "T-01: consecration k = 0.35/8 = 0.04375 (got " .. tostring(abilityById(s4549, "consecration").k) .. ")")
  check(near(abilityById(s4549, "holy_strike_holy").k, 0.19, 1e-12),
    "T-01: holy_strike_holy k = 0.19 (got " .. tostring(abilityById(s4549, "holy_strike_holy").k) .. ")")
  check(near(abilityById(s4549, "holy_shield").k, 0.07, 1e-12),
    "T-01: holy_shield k = 0.07 (got " .. tostring(abilityById(s4549, "holy_shield").k) .. ")")

  -- 5. Tank.SOF anchor re-base: (84, 32), slope 0.10, healConversion = 0.
  check(Tank.SOF.anchorSpellPower == 84 and Tank.SOF.anchorValue == 32
    and near(Tank.SOF.slope, 0.10, 1e-12) and Tank.SOF.healConversion == 0,
    "T-01: Tank.SOF re-based to anchor (84, 32), slope 0.10, healConversion 0")
  check(near(Tank.soFValue(84, 0), 32, 1e-12)
    and near(Tank.soFValue(84, 500), 32, 1e-12)
    and near(Tank.soFValue(127, 43), 36.3, 1e-12),
    "T-01: Tank.soFValue ignores Healing and scales at 0.10/SP from (84, 32)")

  -- 6. TankAuthority does NOT fall back on a combined (+SD/+Heal) item, and
  --    scores both survival and threat margins positive for Rune vs Bludgeon
  --    (balanced keeps NOT_UPGRADE because +0.23% survival < 0.5% floor;
  --    threat-first promotes it to UPGRADE on +1.4% threat).
  local vTA, _, detTA = TA.decide(
    { SpellDamage = 43, Healing = 43, Stamina = 10 },
    { SpellDamage = 27, Healing = 80, Stamina = 10 },
    palSpec, palTotals(), "Chest")
  check((vTA == "UPGRADE" or vTA == "NOT_UPGRADE")
    and type(detTA) == "table" and type(detTA.tankAuthority) == "table"
    and detTA.tankAuthority.survival.margin > 0 and detTA.tankAuthority.threat.margin > 0,
    "T-01: TankAuthority prices Rune vs Bludgeon without falling back (v=" .. tostring(vTA) .. ")")
  local palSpecTF = {
    class = "PALADIN", weightsKey = "prot", level = 49, context = "dungeon",
    role = "spell", clientRole = "TANK", tankPosture = "threat-first",
  }
  local vTF = TA.decide(
    { SpellDamage = 43, Healing = 43, Stamina = 10 },
    { SpellDamage = 27, Healing = 80, Stamina = 10 },
    palSpecTF, palTotals(), "Chest")
  check(vTF == "UPGRADE",
    "T-01: TankAuthority (threat-first) promotes Rune vs Bludgeon to UPGRADE (got " .. tostring(vTF) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- T-02: Prot Paladin live Holy SP baseline & live Hit (no Precision double-count)
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- 1. Holy SP baseline: totals.tank.spellPower (GetSpellBonusDamage(2)) wins
  --    over totals.bonusDamage (min across schools 2..7).
  local totLowMin = palTotals({ bonusDamage = 40 })
  totLowMin.tank.spellPower = 180
  local totSame = palTotals({ bonusDamage = 180 })
  totSame.tank.spellPower = 180
  local r1 = Threat.judge({ SpellPower = 20 }, {}, palSpec, totLowMin)
  local r2 = Threat.judge({ SpellPower = 20 }, {}, palSpec, totSame)
  check(type(r1) == "table" and type(r2) == "table" and near(r1.margin, r2.margin, 1e-12),
    "T-02: Threat uses totals.tank.spellPower (Holy) instead of min-school bonusDamage ("
      .. tostring(r1 and r1.margin) .. " vs " .. tostring(r2 and r2.margin) .. ")")

  -- 2. Live melee hit: when player already has 6% melee hit (capped for dungeon
  --    melee/ranged), +10 Hit rating (+1%) should only help spell-hit Consecration,
  --    yielding a much smaller margin than at 3% hit (Precision only).
  local savedHitFn = V.playerHitPercent
  local totLive = palTotals()
  totLive.tank.hit = nil

  V.playerHitPercent = function(kind) return kind == "melee" and 3 or 0 end
  local hitAt3 = Threat.judge({ Hit = 10 }, {}, palSpec, totLive)

  V.playerHitPercent = function(kind) return kind == "melee" and 6 or 0 end
  local hitAt6 = Threat.judge({ Hit = 10 }, {}, palSpec, totLive)

  -- Precision double-count guard: at live hit = 3% (which ALREADY includes
  -- Precision +3%), the margin for +10 Hit MUST match an explicit threat
  -- snapshot with gear hit = 0 (where Precision +3% is added once -> 3% total).
  -- If Precision were double-counted (3 + 3 = 6%), hitAt3 would wrongly equal hitAt6!
  local totRefZero = palTotals()
  totRefZero.threat = {
    spellPower = 84, intellect = 130, strength = 170, agility = 75,
    crit = 10, meleeCrit = 12, hit = 0, blockChance = 12,
  }
  local hitRefZero = Threat.judge({ Hit = 10 }, {}, palSpec, totRefZero)
  V.playerHitPercent = savedHitFn

  check(type(hitAt3) == "table" and type(hitAt6) == "table" and type(hitRefZero) == "table",
    "T-02: live hit probes return valid verdicts")
  if type(hitAt3) == "table" and type(hitAt6) == "table" and type(hitRefZero) == "table" then
    check(hitAt3.margin > hitAt6.margin * 1.5,
      "T-02: live 6% hit caps dungeon melee hit, reducing Hit value vs 3% ("
        .. string.format("%.5f vs %.5f", hitAt3.margin, hitAt6.margin) .. ")")
    check(near(hitAt3.margin, hitRefZero.margin, 1e-9),
      "T-02: live 3% hit does NOT double-count Precision (live="
        .. string.format("%.5f", hitAt3.margin) .. ", ref0+prec3="
        .. string.format("%.5f", hitRefZero.margin) .. ")")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- T-03: Crit double-count (Warrior & Paladin) + Paladin totals.meleeCrit
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- 1. Paladin: changing baseline Agility or Intellect while holding all-in
  --    totals.crit and totals.meleeCrit fixed MUST NOT change a +14 Crit margin.
  local pA = palTotals()
  pA.stats.Agility = 20
  pA.stats.Intellect = 20
  local pB = palTotals()
  pB.stats.Agility = 220
  pB.stats.Intellect = 260
  local mA = Threat.judge({ Crit = 14 }, {}, palSpec, pA)
  local mB = Threat.judge({ Crit = 14 }, {}, palSpec, pB)
  check(type(mA) == "table" and type(mB) == "table" and near(mA.margin, mB.margin, 1e-12),
    "T-03: Paladin Threat does not double-count baseline Agi/Int into all-in crit ("
      .. tostring(mA and mA.margin) .. " vs " .. tostring(mB and mB.margin) .. ")")

  -- 2. Paladin: totals.meleeCrit actually governs melee ability crit (higher
  --    meleeCrit dilutes the marginal value of +20 Agility while leaving spell
  --    crit fixed).
  local pLowMC = palTotals({ crit = 10, meleeCrit = 5 })
  local pHighMC = palTotals({ crit = 10, meleeCrit = 35 })
  local rLowMC = Threat.judge({ Agility = 20 }, {}, palSpec, pLowMC)
  local rHighMC = Threat.judge({ Agility = 20 }, {}, palSpec, pHighMC)
  check(type(rLowMC) == "table" and type(rHighMC) == "table"
    and rLowMC.margin > rHighMC.margin + 1e-4,
    "T-03: Paladin melee abilities read totals.meleeCrit ("
      .. tostring(rLowMC and rLowMC.margin) .. " vs " .. tostring(rHighMC and rHighMC.margin) .. ")")

  -- 3. Warrior: changing baseline Agility while holding all-in crit fixed MUST
  --    NOT double-count Agility into crit% and dilute +14 Crit rating.
  local wA = {
    level = 49,
    threat = {
      attackPower = 400, weaponDps = 40, weaponSpeed = 2.0,
      crit = 15, hit = 3, expertise = 0, blockValue = 40,
      strength = 170, agility = 20, level = 49,
    },
  }
  local wB = {
    level = 49,
    threat = {
      attackPower = 400, weaponDps = 40, weaponSpeed = 2.0,
      crit = 15, hit = 3, expertise = 0, blockValue = 40,
      strength = 170, agility = 240, level = 49,
    },
  }
  local wmA = Threat.judge({ Crit = 14 }, {}, warSpec, wA)
  local wmB = Threat.judge({ Crit = 14 }, {}, warSpec, wB)
  check(type(wmA) == "table" and type(wmB) == "table" and near(wmA.margin, wmB.margin, 1e-12),
    "T-03: Warrior Threat does not double-count baseline Agility into all-in crit ("
      .. tostring(wmA and wmA.margin) .. " vs " .. tostring(wmB and wmB.margin) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- T-04: Paladin holy_strike_weapon ("hs") & Warrior heroic_strike weaponM = 1
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- 1. Paladin holy_strike_weapon produces non-zero threat in terms.
  local probe = Threat.judge({ Strength = 10 }, {}, palSpec, palTotals())
  check(type(probe) == "table" and type(probe.terms) == "table"
    and (probe.terms.holy_strike_weapon or 0) > 0,
    "T-04: Paladin holy_strike_weapon contributes positive TPS (got "
      .. tostring(probe and probe.terms and probe.terms.holy_strike_weapon) .. ")")

  -- 2. Warrior heroic_strike carries weaponM = 1.0 (not 0), so AP/Strength
  --    meaningfully scales Heroic Strike damage.
  local wSheet = Threat.WARRIOR_SHEETS["45-49"]
  local hs = abilityById(wSheet, "heroic_strike")
  check(hs ~= nil and near(hs.weaponM, 1.0, 1e-12),
    "T-04: Warrior heroic_strike weaponM = 1.0 (got " .. tostring(hs and hs.weaponM) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- T-05: pairFoldJudgements Authority-margin tie-break (picks weaker ring)
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- Load ChestAdvisor in a minimal sandbox to invoke the real pairFoldJudgements
  -- helper (or scan).
  local savedCreateFrame = _G.CreateFrame
  local savedSlash = _G.SlashCmdList
  _G.CreateFrame = function()
    local f = {}
    function f:RegisterEvent() end
    function f:SetScript() end
    function f:UnregisterAllEvents() end
    return f
  end
  _G.SlashCmdList = _G.SlashCmdList or {}
  assert(loadfile(TOUCH .. "ChestAdvisor/ChestAdvisor.lua"))()
  local CA = _G.ChestAdvisor
  _G.CreateFrame = savedCreateFrame
  _G.SlashCmdList = savedSlash

  check(type(CA) == "table" and type(CA._pairFoldJudgements) == "function",
    "T-05: ChestAdvisor exports _pairFoldJudgements for pair-fold testing")
  if type(CA) == "table" and type(CA._pairFoldJudgements) == "function" then
    local candLines = { "Big Tank Ring", "Finger", "+20 Stamina", "+12 Defense" }
    local strongRingLines = { "Strong Ring", "Finger", "+16 Stamina", "+8 Defense" }
    local weakRingLines = { "Weak Ring", "Finger", "+4 Stamina" }

    -- Both judgements are UPGRADE with 0 pool-share loss (candidate dominates
    -- both rings). Slot 11 has the STRONG ring (+3% margin); slot 12 has the
    -- WEAK ring (+14% margin). The fold MUST pick slot 12 (the weaker ring).
    local jSlot11 = {
      v = "UPGRADE", r = "better survival (+3.0%)", slot = 11,
      link = "|cff0070dd|Hitem:1001|h[Strong Ring]|h|r", lines = strongRingLines,
      det = {
        tankAuthority = {
          posture = "balanced", upgrade = true,
          survival = { margin = 0.03, band = 0.005, state = "pos" },
          threat = { margin = 0.005, band = 0.002, state = "pos" },
        },
      },
    }
    local jSlot12 = {
      v = "UPGRADE", r = "better survival (+14.0%)", slot = 12,
      link = "|cff0070dd|Hitem:1002|h[Weak Ring]|h|r", lines = weakRingLines,
      det = {
        tankAuthority = {
          posture = "balanced", upgrade = true,
          survival = { margin = 0.14, band = 0.005, state = "pos" },
          threat = { margin = 0.02, band = 0.002, state = "pos" },
        },
      },
    }
    local win, lose = CA._pairFoldJudgements(jSlot11, jSlot12, candLines, palSpec)
    check(win == jSlot12 and lose == jSlot11,
      "T-05: TankAuthority pair fold picks weaker ring in slot 12 (got slot "
        .. tostring(win and win.slot) .. ")")

    -- Threat-first posture breaks ties by threat margin first.
    local tf11 = {
      v = "UPGRADE", r = "threat-first", slot = 11,
      link = "link11", lines = strongRingLines,
      det = {
        tankAuthority = {
          posture = "threat-first", upgrade = true,
          survival = { margin = 0.10, band = 0.005, state = "pos" },
          threat = { margin = 0.02, band = 0.002, state = "pos" },
        },
      },
    }
    local tf12 = {
      v = "UPGRADE", r = "threat-first", slot = 12,
      link = "link12", lines = weakRingLines,
      det = {
        tankAuthority = {
          posture = "threat-first", upgrade = true,
          survival = { margin = 0.02, band = 0.005, state = "pos" },
          threat = { margin = 0.15, band = 0.002, state = "pos" },
        },
      },
    }
    local winTF = CA._pairFoldJudgements(tf11, tf12, candLines, palSpec)
    check(winTF == tf12,
      "T-05: threat-first posture breaks TankAuthority tie by threat margin (got slot "
        .. tostring(winTF and winTF.slot) .. ")")

    -- Single-axis authorities (Caster/Healer/Physical) also break ties by margin.
    local c11 = {
      v = "UPGRADE", r = "+2% dps", slot = 11, link = "c11", lines = strongRingLines,
      det = { casterAuthority = { margin = 0.02, band = 0.005, upgrade = true } },
    }
    local c12 = {
      v = "UPGRADE", r = "+9% dps", slot = 12, link = "c12", lines = weakRingLines,
      det = { casterAuthority = { margin = 0.09, band = 0.005, upgrade = true } },
    }
    local winC = CA._pairFoldJudgements(c11, c12, candLines, palSpec)
    check(winC == c12,
      "T-05: CasterAuthority pair fold picks larger margin in slot 12 (got slot "
        .. tostring(winC and winC.slot) .. ")")
  end
end

if failed == 0 then
  print(string.format("audit_batch_a_tank_fixes_spec: %d check(s), 0 failed", checks))
  print("audit_batch_a_tank_fixes_spec: ok")
else
  print(string.format("audit_batch_a_tank_fixes_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
