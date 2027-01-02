-- tank_hp5_sustained_spec.lua — owner ruling (Jan 2, 2027, amended):
--   1. HP5 sustained-only pricing across all levels, contexts, and tank specs:
--      TTD numerator becomes EH + HP5 * (HP5_SUSTAINED_WINDOW_SEC / 5) with
--      Tank.HP5_SUSTAINED_WINDOW_SEC = 60 (declared). EH itself is unchanged
--      (zero burst/spike credit).
--   2. HP5 moves from UNMEASURED_ORDER / UNMEASURED_SHIELD into PRICED_SHIELD
--      and PRICED_BEAR.
--   3. Proof Inspector and Tank.STAMP record the measured rate HP5/5 HP/s
--      (wowsims/forever PR #655) and declared 60 s sustained window.
--
-- Run from the repo root: lua5.1 tests/tank_hp5_sustained_spec.lua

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

local function makeSpec(cls, key, ctx, level, posture)
  return {
    class = cls,
    role = "TANK",
    weightsKey = key,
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

-- ── 1. Constants, word class, and STAMP ──────────────────────────────────────
do
  check(Tank.HP5_SUSTAINED_WINDOW_SEC == 60, "1. Tank.HP5_SUSTAINED_WINDOW_SEC == 60")
  check(Tank.UNMEASURED_SHIELD.HP5 == nil, "1. HP5 removed from UNMEASURED_SHIELD")
  local inOrder = false
  for _, w in ipairs(Tank.UNMEASURED_ORDER) do
    if w == "HP5" then inOrder = true end
  end
  check(not inOrder and #Tank.UNMEASURED_ORDER == 15,
    "1. HP5 removed from UNMEASURED_ORDER (15 remaining)")
  for _, row in ipairs({
    { "WARRIOR", "prot", 15 },
    { "WARRIOR", "prot", 60 },
    { "PALADIN", "prot", 49 },
    { "DRUID", "feral_bear", 60 },
  }) do
    local sp = makeSpec(row[1], row[2], "raid", row[3])
    check(Tank.wordClass("HP5", sp, row[3], nil) == "priced",
      "1. HP5 priced (4-arg) for " .. row[1] .. "." .. row[2] .. " L" .. row[3])
    check(Tank.wordClass("HP5", sp, row[3], { am1 = true, unmeasured = true }) == "priced",
      "1. HP5 priced (am1+unmeasured) for " .. row[1] .. "." .. row[2] .. " L" .. row[3])
  end
  local hasMeasured, hasDeclared = false, false
  for _, line in ipairs(Tank.STAMP.measuredCells or {}) do
    if line:find("HP5/5 HP/s", 1, true) and line:find("wowsims/forever PR #655", 1, true) then
      hasMeasured = true
    end
  end
  for _, line in ipairs(Tank.STAMP.declaredCells or {}) do
    if line:find("HP5_SUSTAINED_WINDOW_SEC = 60 s", 1, true) then
      hasDeclared = true
    end
  end
  check(hasMeasured, "1. Tank.STAMP.measuredCells records HP5/5 HP/s (wowsims/forever PR #655)")
  check(hasDeclared, "1. Tank.STAMP.declaredCells records HP5_SUSTAINED_WINDOW_SEC = 60 s")
end

-- ── 2. Live Case 2: Subterranean Cape at L15 Prot Warrior ────────────────────
do
  local cape = { Armor = 2, Strength = 2, HP5 = 5 }
  local worn = { Agility = 1, Stamina = 1 }
  local sp15 = makeSpec("WARRIOR", "prot", "leveling", 15, "balanced")
  local tok, clause, det, fb = TA.decide(cape, worn, sp15, tot15, "Back")
  check(fb == nil, "2. Subterranean Cape produces an authority verdict (no fallback)")
  local ta = det.tankAuthority
  local verdictLine = tostring(ta.verdict) .. " — " .. tostring(clause)
  print("LIVE_CASE_CAPE_L15: " .. verdictLine)
  check(tok == "UPGRADE" and ta.verdict == "Upgrade",
    "2. Subterranean Cape promotes under balanced posture (got " .. tostring(tok) .. ")")
  check(ta.survival.margin > 0.005 and ta.survival.state == "pos",
    string.format("2. Cape survival decisively positive (got %+.3f%% band %.3f%%)",
      ta.survival.margin * 100, ta.survival.band * 100))
  check(#(ta.ignored or {}) == 0 and clause:find("not measured", 1, true) == nil,
    "2. Cape has empty ignored list and no unmeasured tail")

  -- Higher HP L15 pool still nets positive and promotes.
  local tot15Hi = {
    level = 15,
    tank = {
      hpMax = 1150, armor = 680, defense = 75, dodge = 4.5, parry = 5.0,
      blockChance = 10.0, blockValue = 12, hpPerStamina = 10, level = 15,
    },
    threat = tot15.threat,
  }
  local tokHi, _, detHi = TA.decide(cape, worn, sp15, tot15Hi, "Back")
  check(tokHi == "UPGRADE" and detHi.tankAuthority.survival.margin > 0,
    string.format("2. Cape still promotes at 1150 HP L15 (got %s %+.3f%%)",
      tostring(tokHi), detHi.tankAuthority.survival.margin * 100))

  -- Proof Inspector wording: HP5 bar note + survival.hp5Note, not in unmeasured.
  local proof = PI.BuildProof({
    link = "|Hitem:2001|h[Subterranean Cape]|h",
    name = "Subterranean Cape",
    wornLink = "|Hitem:2002|h[Worn Cloak]|h",
    wornName = "Worn Cloak",
    slotWord = "Back",
    verdict = tok,
    reason = verdictLine,
    candStats = cape,
    eqStats = worn,
    spec = sp15,
    totals = tot15,
    detail = det,
  })
  local hp5Bar = nil
  for _, b in ipairs(proof.tankTracks.survival.bars or {}) do
    if b.word == "HP5" then hp5Bar = b end
  end
  check(hp5Bar ~= nil, "2. Proof Inspector emits HP5 bar on survival track")
  check(type(hp5Bar and hp5Bar.note) == "string"
      and hp5Bar.note:find("HP5/5 HP/s", 1, true) ~= nil
      and hp5Bar.note:find("wowsims/forever PR #655", 1, true) ~= nil
      and hp5Bar.note:find("60 s", 1, true) ~= nil,
    "2. HP5 bar note carries measured rate, source, and declared 60 s window (got "
      .. tostring(hp5Bar and hp5Bar.note) .. ")")
  local sNote = proof.tankTracks.survival.hp5Note
  check(type(sNote) == "string"
      and sNote:find("HP5/5 HP/s", 1, true) ~= nil
      and sNote:find("wowsims/forever PR #655", 1, true) ~= nil
      and sNote:find("60 s", 1, true) ~= nil,
    "2. Proof Inspector survival.hp5Note carries measured rate, source, and declared 60 s window")
  local unmHasHP5 = false
  for _, u in ipairs(proof.unmeasured or {}) do
    if tostring(u):find("HP5", 1, true) then unmHasHP5 = true end
  end
  check(not unmHasHP5, "2. Proof Inspector unmeasured list does not include HP5")
end

-- ── 3. EH burst invariance across specs and contexts ─────────────────────────
do
  local specs = {
    { "WARRIOR", "prot", 60, { hpMax = 6500, armor = 8000, defense = 440, dodge = 15, parry = 14, blockChance = 18, blockValue = 120, hpPerStamina = 10, level = 60 }, nil },
    { "PALADIN", "prot", 60, { hpMax = 6500, armor = 8000, defense = 440, dodge = 14, parry = 12, blockChance = 22, blockValue = 110, hpPerStamina = 10, level = 60, spellPower = 180, bonusHealing = 200 }, { am1 = true } },
    { "DRUID", "feral_bear", 60, { hpMax = 8000, armor = 14000, defense = 415, dodge = 25, parry = 0, blockChance = 0, blockValue = 0, hpPerStamina = 10, level = 60 }, nil },
  }
  for _, row in ipairs(specs) do
    for _, ctx in ipairs({ "leveling", "dungeon", "raid" }) do
      local sp = makeSpec(row[1], row[2], ctx, row[3])
      local tot = { level = row[3], tank = row[4] }
      local sc = Tank.prepareScorer(sp, tot, row[5])
      check(type(sc) == "table", "3. prepareScorer OK for " .. row[1] .. "/" .. ctx)
      local ev = sc.evaluateDelta({ HP5 = 12 })
      check(ev.cp.eh == ev.ep.eh,
        "3. EH strictly identical for pure +12 HP5 (" .. row[1] .. "/" .. ctx .. ")")
      local wantRatio = (ev.ep.eh + 12 * (60 / 5)) / ev.ep.eh
      check(near(ev.cp.ttd / ev.ep.ttd, wantRatio, 1e-12),
        string.format("3. TTD ratio exact for %s/%s (got %.12f want %.12f)",
          row[1], ctx, ev.cp.ttd / ev.ep.ttd, wantRatio))
      local j = Tank.judge({ HP5 = 12 }, {}, sp, tot, row[5])
      check(type(j) == "table" and j.driving == "regeneration",
        "3. driving == regeneration for pure +12 HP5 (" .. row[1] .. "/" .. ctx .. ", got "
          .. tostring(j and j.driving) .. ")")
    end
  end
end

-- ── 4. L60 raid +12 HP5 calibration (+0.2% to +0.6%, beaten by Sta/Armor) ────
do
  for _, hp in ipairs({ 6500, 10000 }) do
    local tot60 = {
      level = 60,
      tank = {
        hpMax = hp, armor = (hp == 6500 and 8000 or 10000), defense = 440,
        dodge = 15, parry = 14, blockChance = 18, blockValue = 120,
        hpPerStamina = 10, level = 60,
      },
    }
    local sp60 = makeSpec("WARRIOR", "prot", "raid", 60, "balanced")
    local j = Tank.judge({ HP5 = 12 }, {}, sp60, tot60)
    check(type(j) == "table" and j.margin >= 0.002 and j.margin <= 0.006,
      string.format("4. L60 raid +12 HP5 at %d HP in [0.2%%, 0.6%%] (got %+.3f%%)",
        hp, j and j.margin * 100 or -1))
    -- Real Stamina/Armor piece beats +12 HP5 decisively.
    local jVsReal = Tank.judge({ HP5 = 12 }, { Stamina = 20, Armor = 200 }, sp60, tot60)
    check(type(jVsReal) == "table" and jVsReal.state == "NOT_UPGRADE" and jVsReal.margin < -0.01,
      string.format("4. L60 raid +12 HP5 loses to +20 Sta +200 Armor at %d HP (got %s %+.3f%%)",
        hp, tostring(jVsReal and jVsReal.state), jVsReal and jVsReal.margin * 100 or 0))
  end
end

print(("tank_hp5_sustained_spec: %d checks, %d failed"):format(checks, failed))
if failed > 0 then os.exit(1) end
