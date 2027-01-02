-- tank_leveling_threat_share_spec.lua — owner ruling (Jan 2, 2027, amended):
--   1. Sub-60 Protection Warrior leveling threat reweight:
--      T.LEVELING_WEAPON_THREAT_SHARE = 0.50 applied to the pure weapon+AP-fed
--      leg (wm * swing + kAP * ap). Gated on ctx.key == "leveling" AND level < 60,
--      Warrior only. Dungeon, raid, and all level-60 outputs stay untouched.
--   2. Weapon-pair threat "about even" band cap inside T.postureVerdict:
--      T.WEAPON_THREAT_BAND_CAP = 0.025 (weapon pairs only; non-weapon bands
--      untouched). No negative-threat veto.
--   3. Proof Inspector surfaces both declared assumptions on tankTracks.threat.
--
-- Run from the repo root: lua5.1 tests/tank_leveling_threat_share_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"
local MODELS = root .. "/MightiePack/Modules/Models/"
local PI_PATH = root .. "/MightiePack/Modules/ProofInspector/Core.lua"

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
    and math.abs(a - b) <= (eps or 1e-9)
end

local function loadMod(path, pkg)
  local fn, err = loadfile(path)
  if not fn then error(err) end
  return fn("MightiePack", pkg)
end

assert(loadfile(TOUCH .. "Constants.lua"))()
assert(loadfile(TOUCH .. "Weights.lua"))()
assert(loadfile(TOUCH .. "ChestAdvisor/StatOrders.lua"))()
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
_G.Verdict = V
assert(loadfile(TOUCH .. "ChestAdvisor/Arbitration.lua"))()

local pkg = { Models = {} }
pkg.Models.Physical = loadMod(MODELS .. "Physical.lua", pkg)
local Tank = loadMod(MODELS .. "Tank.lua", pkg)
pkg.Models.Tank = Tank
local Threat = loadMod(MODELS .. "Threat.lua", pkg)
pkg.Models.Threat = Threat
local TA = loadMod(MODELS .. "TankAuthority.lua", pkg)
pkg.Models.TankAuthority = TA
local PI = loadMod(PI_PATH, pkg)
pkg.ProofInspector = PI

local function wspec(ctx, level, posture)
  return {
    class = "WARRIOR",
    role = "TANK",
    weightsKey = "prot",
    context = ctx or "leveling",
    level = level or 15,
    tankPosture = posture or "balanced",
  }
end

local tot15 = {
  level = 15,
  tank = {
    hpMax = 760, armor = 680, defense = 75, dodge = 4.5, parry = 5.0,
    blockChance = 10.0, blockValue = 12, hpPerStamina = 10, level = 15,
  },
  threat = {
    strength = 38, agility = 24, attackPower = 76,
    weaponDps = 13.5, weaponSpeed = 2.3,
    crit = 5.0, hit = 0.0, expertise = 0.0, blockValue = 12, level = 15,
  },
}

-- ── 1. Named declared constants & stamp records ──────────────────────────────
do
  check(Threat.LEVELING_WEAPON_THREAT_SHARE == 0.50,
    "1. Threat.LEVELING_WEAPON_THREAT_SHARE == 0.50")
  check(Threat.WEAPON_THREAT_BAND_CAP == 0.025,
    "1. Threat.WEAPON_THREAT_BAND_CAP == 0.025")
  local hasShare, hasCap = false, false
  for _, line in ipairs(Threat.WARRIOR_STAMP.declaredCells or {}) do
    if line:find("50%", 1, true) and line:find("weapon+AP", 1, true) then hasShare = true end
    if line:find("2.5%", 1, true) and line:find("band cap", 1, true) then hasCap = true end
  end
  check(hasShare, "1. WARRIOR_STAMP.declaredCells documents declared 50% leveling weapon+AP share")
  check(hasCap, "1. WARRIOR_STAMP.declaredCells documents declared 2.5% weapon-pair band cap")
end

-- ── 2. Live Case 1: Kris of Orgrimmar vs Ironpatch Blade at L15 leveling ───────
do
  local kris = { WeaponDps = 8.0, WeaponSpeed = 1.5, Stamina = 2, Intellect = 5, Spirit = 3 }
  local ironpatch = { WeaponDps = 13.5, WeaponSpeed = 2.3, Strength = 6 }
  local spBal = wspec("leveling", 15, "balanced")
  local tok, clause, det, fb = TA.decide(kris, ironpatch, spBal, tot15, "main hand")
  check(fb == nil, "2. Kris vs Ironpatch produces an authority verdict (no fallback)")
  check(type(det) == "table" and type(det.tankAuthority) == "table",
    "2. Kris vs Ironpatch returns tankAuthority detail")
  local ta = det.tankAuthority
  local verdictLine = tostring(ta.verdict) .. " — " .. tostring(clause)
  print("LIVE_CASE_KRIS_L15: " .. verdictLine)
  check(tok == "NOT_UPGRADE" and ta.verdict == "Not an upgrade",
    "2. Kris vs Ironpatch is NOT_UPGRADE under balanced posture (got " .. tostring(tok) .. ")")
  check(ta.survival.margin > 0.02,
    string.format("2. Kris survival positive ~+2.6%% (got %+.3f%%)", ta.survival.margin * 100))
  check(ta.threat.margin <= -0.13 and ta.threat.margin >= -0.18,
    string.format("2. Kris threat inside amended [-18%%, -13%%] band (got %+.3f%%)", ta.threat.margin * 100))
  check(near(ta.threat.band, 0.025, 1e-12),
    string.format("2. Kris threat band capped at 2.5%% (got %.4f%%)", ta.threat.band * 100))
  check(type(ta.threat.rawBand) == "number" and ta.threat.rawBand > 0.025,
    string.format("2. Kris rawBand preserved > 2.5%% (got %s)", tostring(ta.threat.rawBand)))
  check(ta.threat.state == "neg", "2. Kris threat state is neg under capped 2.5% band")
  check(ta.threat.levelingWeaponShare == 0.50,
    "2. Kris tankAuthority.threat.levelingWeaponShare == 0.50")

  -- No negative-threat veto: survival-first still promotes Kris.
  local spSurv = wspec("leveling", 15, "survival-first")
  local tokS, _, detS = TA.decide(kris, ironpatch, spSurv, tot15, "main hand")
  check(tokS == "UPGRADE" and detS.tankAuthority.threat.state == "neg",
    "2. survival-first still promotes Kris (no negative-threat veto)")

  -- Proof Inspector surfaces both declared assumptions.
  local proof = PI.BuildProof({
    link = "|Hitem:1001|h[Kris of Orgrimmar]|h",
    name = "Kris of Orgrimmar",
    wornLink = "|Hitem:1002|h[Ironpatch Blade]|h",
    wornName = "Ironpatch Blade",
    slotWord = "main hand",
    isWeapon = true,
    verdict = tok,
    reason = verdictLine,
    candStats = kris,
    eqStats = ironpatch,
    spec = spBal,
    totals = tot15,
    detail = det,
  })
  local note = type(proof.tankTracks) == "table"
    and type(proof.tankTracks.threat) == "table"
    and proof.tankTracks.threat.declaredNote or nil
  check(type(note) == "string"
      and note:find("50%", 1, true) ~= nil
      and note:find("2.5%", 1, true) ~= nil
      and note:find("declared", 1, true) ~= nil,
    "2. Proof Inspector threat declaredNote labels 50% share and 2.5% band cap (got "
      .. tostring(note) .. ")")
end

-- ── 3. Defensive sidegrade survives inside the 2.5% weapon-pair cap ──────────
do
  -- Pure postureVerdict pins (B23-01: cap scoped to sub-60 Warrior leveling weapon pairs):
  local gOk = Threat.postureVerdict("balanced",
    { margin = 0.05, band = 0.005 },
    { margin = -0.01, band = 0.06 },
    "leveling",
    { isWeaponPair = true, kit = "prot_warrior", level = 15 })
  check(gOk.upgrade == true and near(gOk.tBand, 0.025, 1e-12)
      and gOk.tBandCapped == true and gOk.tNeg == false,
    "3. sub-60 Warrior leveling weapon pair -1% threat (raw 6% band) / +5% survival promotes under balanced")

  local gFail = Threat.postureVerdict("balanced",
    { margin = 0.05, band = 0.005 },
    { margin = -0.03, band = 0.06 },
    "leveling",
    { isWeaponPair = true, kit = "prot_warrior", level = 15 })
  check(gFail.upgrade == false and near(gFail.tBand, 0.025, 1e-12)
      and gFail.tBandCapped == true and gFail.tNeg == true,
    "3. sub-60 Warrior leveling weapon pair -3% threat (raw 6% band) is rejected under capped 2.5% band")

  local gNonW = Threat.postureVerdict("balanced",
    { margin = 0.05, band = 0.005 },
    { margin = -0.03, band = 0.06 },
    "leveling")
  check(gNonW.upgrade == true and near(gNonW.tBand, 0.06, 1e-12)
      and gNonW.tBandCapped == nil and gNonW.tNeg == false,
    "3. non-weapon pair keeps uncapped 6% band untouched")

  -- Negative postureVerdict scope checks (must stay uncapped at 0.06):
  for _, case in ipairs({
    { "L60 Warrior leveling", "leveling", { isWeaponPair = true, kit = "prot_warrior", level = 60 } },
    { "L15 Warrior dungeon",  "dungeon",  { isWeaponPair = true, kit = "prot_warrior", level = 15 } },
    { "L15 Warrior raid",     "raid",     { isWeaponPair = true, kit = "prot_warrior", level = 15 } },
    { "L60 Paladin leveling", "leveling", { isWeaponPair = true, kit = "prot_paladin", level = 60 } },
    { "L15 Paladin leveling", "leveling", { isWeaponPair = true, kit = "prot_paladin", level = 15 } },
    { "L60 Bear leveling",    "leveling", { isWeaponPair = true, kit = "prot_bear",    level = 60 } },
    { "L15 Bear leveling",    "leveling", { isWeaponPair = true, kit = "prot_bear",    level = 15 } },
  }) do
    local g = Threat.postureVerdict("balanced",
      { margin = 0.05, band = 0.005 },
      { margin = -0.03, band = 0.06 },
      case[2], case[3])
    check(near(g.tBand, 0.06, 1e-12) and g.tBandCapped == nil and g.tNeg == false and g.upgrade == true,
      "3. B23-01 uncapped for " .. case[1])
  end

  -- Live TankAuthority weapon-pair sidegrade: small threat dip (~-1%) with
  -- strong survival gain (~+5%) promotes under balanced posture.
  local candSide = { WeaponDps = 13.0, WeaponSpeed = 2.0, Stamina = 4, Strength = 6 }
  local eqSide = { WeaponDps = 13.5, WeaponSpeed = 2.3, Strength = 6 }
  local tokSide, clauseSide, detSide = TA.decide(
    candSide, eqSide, wspec("leveling", 15, "balanced"), tot15, "main hand"
  )
  check(tokSide == "UPGRADE",
    "3. TankAuthority defensive sidegrade promotes (got " .. tostring(tokSide)
      .. " / " .. tostring(clauseSide) .. ")")
  check(detSide.tankAuthority.survival.margin > 0.04
      and detSide.tankAuthority.threat.margin < 0
      and detSide.tankAuthority.threat.margin > -0.025
      and detSide.tankAuthority.threat.state == "neu"
      and near(detSide.tankAuthority.threat.band, 0.025, 1e-12),
    string.format("3. sidegrade margins/band (surv=%+.3f%% threat=%+.3f%% band=%.3f%%)",
      detSide.tankAuthority.survival.margin * 100,
      detSide.tankAuthority.threat.margin * 100,
      detSide.tankAuthority.threat.band * 100))
end

-- ── 4. Slower, harder-hitting weapon with less Stamina shows positive threat ─
do
  local slowHard = { WeaponDps = 16.0, WeaponSpeed = 2.6, Stamina = 0 }
  local fastSta  = { WeaponDps = 13.5, WeaponSpeed = 2.0, Stamina = 4 }
  local j = Threat.judge(slowHard, fastSta, wspec("leveling", 15, "balanced"), tot15,
    { modeledWeapon = true })
  check(type(j) == "table" and j.margin > 0,
    string.format("4. slower harder-hitting weapon has positive threat (got %+.3f%%)",
      (j and j.margin or 0) * 100))
  local gate = Threat.postureVerdict("threat-first",
    { margin = -0.01, band = 0.005 },
    { margin = j.margin, band = j.band },
    "leveling",
    { isWeaponPair = true, kit = "prot_warrior", level = 15 })
  check(gate.tPos == true,
    string.format("4. slower harder-hitting weapon is tPos under 2.5%% cap (margin=%+.3f%% rawBand=%.3f%%)",
      j.margin * 100, j.band * 100))
end

-- ── 5. L60 invariance, prepareScorer agreement, and kit scoping ──────────────
do
  local snap60 = {
    strength = 170 * 60 / 47, agility = 75 * 60 / 47, attackPower = 2 * 170 * 60 / 47,
    weaponDps = 50, weaponSpeed = 2.0, crit = 5, hit = 0, expertise = 0, blockValue = 25, level = 60,
  }
  local L60_REF = {
    leveling = 1177.5898443268,
    dungeon  = 1062.6933864345,
    raid     = 963.1373548440,
  }
  for _, ck in ipairs({ "leveling", "dungeon", "raid" }) do
    local j = Threat.judge({ Strength = 15 }, { Stamina = 15 },
      wspec(ck, 60, "balanced"), { level = 60, threat = snap60 })
    check(type(j) == "table" and near(j.threatEq, L60_REF[ck], 1e-6),
      string.format("5. L60 %s threatEq unchanged (expected %.6f got %.6f)",
        ck, L60_REF[ck], j and j.threatEq or -1))
    check(j.levelingWeaponShareApplied == nil,
      "5. L60 " .. ck .. " does NOT apply leveling weapon share")
  end

  -- prepareScorer at L15 leveling matches Threat.judge.
  local j15 = Threat.judge(
    { WeaponDps = 8.0, WeaponSpeed = 1.5, Stamina = 2 },
    { WeaponDps = 13.5, WeaponSpeed = 2.3, Strength = 6 },
    wspec("leveling", 15, "balanced"), tot15, { modeledWeapon = true }
  )
  local sc15 = Threat.prepareScorer(
    wspec("leveling", 15, "balanced"), tot15,
    { modeledWeapon = true, wornWeapon = { dps = 13.5, speed = 2.3 } }
  )
  check(type(sc15) == "table", "5. prepareScorer succeeds at L15 leveling")
  local ev15 = sc15.evaluateDelta({ WeaponDps = 8.0 - 13.5, WeaponSpeed = 1.5 - 2.3, Stamina = 2, Strength = -6 })
  check(near(ev15.margin, j15.margin, 1e-12) and near(ev15.band, j15.band, 1e-12),
    string.format("5. prepareScorer agrees with judge at L15 leveling (%.10f vs %.10f)",
      ev15.margin, j15.margin))

  -- Bear & Paladin leveling are untouched (no levelingWeaponShareApplied).
  local bearTot = {
    level = 15,
    threat = {
      strength = 38, agility = 24, attackPower = 90,
      weaponDps = 13.5, crit = 5, hit = 0, expertise = 0, level = 15,
    },
  }
  local jb = Threat.judge({ Strength = 6 }, {},
    { class = "DRUID", role = "TANK", weightsKey = "feral_bear", context = "leveling", level = 15 },
    bearTot)
  check(type(jb) == "table" and jb.levelingWeaponShareApplied == nil,
    "5. Bear L15 leveling has no Warrior reweight applied")

  local palTot = {
    level = 15,
    threat = {
      spellPower = 20, bonusHealing = 20, intellect = 30, strength = 35, agility = 20,
      attackPower = 70, weaponDps = 13.5, weaponSpeed = 2.4, crit = 5, meleeCrit = 5,
      hit = 0, blockChance = 10, manaPool = 400, level = 15,
    },
  }
  local jp = Threat.judge({ Strength = 6 }, {},
    { class = "PALADIN", role = "TANK", weightsKey = "prot", context = "leveling", level = 15 },
    palTot)
  check(type(jp) == "table" and jp.levelingWeaponShareApplied == nil,
    "5. Paladin L15 leveling has no Warrior reweight applied")
end

-- ── 6. B23-01: Band cap strictly scoped (L60 Paladin/Bear pins + grid sweep) ─
do
  local function makeTotals(cls, lv)
    local sc = lv / 60
    return {
      level = lv,
      tank = {
        hpMax = math.floor(6500 * sc), armor = math.floor(8000 * sc),
        defense = 5 * lv, dodge = 10, parry = (cls == "DRUID") and 0 or 10,
        blockChance = (cls == "DRUID") and 0 or 15,
        blockValue = (cls == "DRUID") and 0 or math.floor(100 * sc),
        hpPerStamina = 10, level = lv,
        spellPower = (cls == "PALADIN") and math.floor(180 * sc) or nil,
        bonusHealing = (cls == "PALADIN") and math.floor(200 * sc) or nil,
        weaponSpeed = 2.0, hit = 0,
      },
      threat = {
        spellPower = math.floor(180 * sc), bonusHealing = math.floor(200 * sc),
        intellect = math.floor(120 * sc), strength = math.floor(180 * sc),
        agility = math.floor(90 * sc), attackPower = math.floor(360 * sc),
        weaponDps = 50 * sc, weaponSpeed = 2.0, crit = 5, meleeCrit = 5,
        hit = 0, expertise = 0, blockChance = 15, blockValue = math.floor(100 * sc),
        manaPool = math.floor(3000 * sc), level = lv,
      },
    }
  end

  local CLASSES = {
    { cls = "WARRIOR", key = "prot",       slot = "main hand",
      cand = { WeaponDps = 12, WeaponSpeed = 1.4, Stamina = 2 },
      eq   = { WeaponDps = 50, WeaponSpeed = 2.8, Strength = 10 } },
    { cls = "PALADIN", key = "prot",       slot = "main hand",
      cand = { WeaponDps = 12, WeaponSpeed = 1.4, Stamina = 2 },
      eq   = { WeaponDps = 50, WeaponSpeed = 2.8, Strength = 10 } },
    { cls = "DRUID",   key = "feral_bear", slot = "two-hand",
      cand = { WeaponDps = 12, WeaponSpeed = 2.5, Stamina = 2 },
      eq   = { WeaponDps = 50, WeaponSpeed = 2.5, Strength = 10 } },
  }

  -- Explicit L60 Paladin and L60 Bear pins where raw band exceeds 2.5%.
  for _, row in ipairs({ CLASSES[2], CLASSES[3] }) do
    local sp60 = {
      class = row.cls, role = "TANK", weightsKey = row.key,
      context = "leveling", level = 60, tankPosture = "balanced",
    }
    local tot60 = makeTotals(row.cls, 60)
    local j = Threat.judge(row.cand, row.eq, sp60, tot60, { modeledWeapon = true })
    local _, _, det = TA.decide(row.cand, row.eq, sp60, tot60, row.slot)
    local ta = det.tankAuthority.threat
    check(j.band > 0.025,
      string.format("6. B23-01 L60 %s raw band > 2.5%% (got %.4f%%)", row.cls, j.band * 100))
    check(ta.band == j.band and ta.rawBand == nil and ta.bandSource == j.bandSource
        and tostring(ta.bandSource):find("capped", 1, true) == nil,
      string.format("6. B23-01 L60 %s stays RAW/uncapped (j=%.4f%% ta=%.4f%% src=%s)",
        row.cls, j.band * 100, ta.band * 100, tostring(ta.bandSource)))
  end

  -- Full 3 classes x 4 levels x 3 contexts sweep (36 cells).
  local rawOver25Outside, uncappedViolations, cappedWarriorLeveling = 0, 0, 0
  for _, c in ipairs(CLASSES) do
    for _, lv in ipairs({ 15, 40, 59, 60 }) do
      for _, ctx in ipairs({ "leveling", "dungeon", "raid" }) do
        local sp = {
          class = c.cls, role = "TANK", weightsKey = c.key,
          context = ctx, level = lv, tankPosture = "balanced",
        }
        local tot = makeTotals(c.cls, lv)
        local j = Threat.judge(c.cand, c.eq, sp, tot, { modeledWeapon = true })
        local _, _, det = TA.decide(c.cand, c.eq, sp, tot, c.slot)
        local ta = det.tankAuthority.threat
        local inScope = (c.cls == "WARRIOR" and ctx == "leveling" and lv < 60)
        if not inScope then
          if j.band > 0.025 then rawOver25Outside = rawOver25Outside + 1 end
          if ta.band ~= j.band or ta.rawBand ~= nil or ta.bandSource ~= j.bandSource then
            uncappedViolations = uncappedViolations + 1
          end
        elseif j.band > 0.025 and ta.band == 0.025 then
          cappedWarriorLeveling = cappedWarriorLeveling + 1
        end
      end
    end
  end
  check(rawOver25Outside > 0 and uncappedViolations == 0 and cappedWarriorLeveling == 3,
    string.format("6. B23-01 36-cell sweep: rawOver25Outside=%d uncappedViolations=%d cappedWarriorLeveling=%d",
      rawOver25Outside, uncappedViolations, cappedWarriorLeveling))
end

-- ── 7. B23-02: Non-weapon L15 Warrior leveling pin (+6 Str vs +6 Sta ring) ──
do
  local _, clL, detL = TA.decide({ Strength = 6 }, { Stamina = 6 },
    wspec("leveling", 15, "balanced"), tot15, "Finger")
  local _, _, detD = TA.decide({ Strength = 6 }, { Stamina = 6 },
    wspec("dungeon", 15, "balanced"), tot15, "Finger")
  local taL = detL.tankAuthority.threat
  local taD = detD.tankAuthority.threat
  print(string.format("NON_WEAPON_PIN_L15: Str6 vs Sta6 Finger leveling=%+.10f (%+.2f%%) vs dungeon=%+.10f (%+.2f%%) | %s",
    taL.margin, taL.margin * 100, taD.margin, taD.margin * 100, tostring(clL)))
  check(near(taL.margin, 0.0441909994, 1e-6),
    string.format("7. B23-02 L15 leveling +6 Str ring margin pinned 0.0441909994 (got %.10f)", taL.margin))
  check(near(taD.margin, 0.0210001738, 1e-6),
    string.format("7. B23-02 L15 dungeon +6 Str ring margin pinned 0.0210001738 (got %.10f)", taD.margin))
  check(taL.margin > taD.margin and taL.levelingWeaponShare == 0.50 and taL.rawBand == nil,
    "7. B23-02 leveling reweight boosts +6 Str ring vs dungeon with non-weapon band untouched")
end

print(("tank_leveling_threat_share_spec: %d checks, %d failed"):format(checks, failed))
if failed > 0 then os.exit(1) end
