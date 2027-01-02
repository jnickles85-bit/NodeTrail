-- tests/evidence_pr2_spec.lua
--
-- Pins Evidence PR 2 (feat/evidence-pr2):
--   Part A1/A3 — Verdict.weightsFor second return `meta`:
--     - leastCertain (DRUID.damager)
--     - spec-level bridged only (5 dynamic bridged specs + DRUID.damager + PALADIN.shockadin = 7 total;
--       per-key bridged SRC tables stay unflagged)
--     - 5 self-declared placeholders (DRUID.melee/tank, SHAMAN.melee,
--       HUNTER.melee/survival); WARRIOR.tank unflagged
--     - narrowed f17Fallback (arms->melee NOT flagged; unknown weightsKey flagged;
--       MAGE/WARLOCK with weightsKey absent -> flagged; F-17 dedicated keys NOT flagged)
--   Part A2 — weightsMeta attachment sites + reverse-tier lift reclassification:
--     - orderVerdict attaches weightsMeta ONLY when reverseTierLifted ~= nil
--       (reclassifies order/Medium -> weights/Low with weights_transfer)
--     - weightedVerdict numeric non-order branch attaches weightsMeta
--     - weightedResolution returns wMeta as 3rd value; evaluate (legacy) and
--       equalClaimOnStats (non-order weapon) attach it
--     - tankWeaponOrder returns words only (no meta)
--   Part B — ChestAdvisor tooltip seam:
--     - Low tag, Medium+disagreement tag, High & ordinary Medium silence
--     - Shift expansion lines + onModifierChanged swap via pre-call
--     - shiftHint dedup pin: "(Shift: details)" appears exactly once on Shift up
--     - Refusals (UNKNOWN/BLOCKED) & upgrades-only suppressed rows stay silent
--       and never call VE.Evaluate
--     - _evidenceMemo cache hit on repeat hover + Shift toggle; invalidated on
--       _invalidateJudgements
--     - scan() never calls VE.Evaluate and leaves _evidenceMemo empty
--     - pair-fold winner-jk pin: ring pair fold (slot 11 vs slot 12, slot 12 wins)
--       records slot 12's _judgeKey and renders slot 12's evidence
--     - zero new fields on verdicts[link], ChestAdvisorDB.diag.rows, ChestAdvisorDB.log
--   Part C — trinket-reason trim in VerdictEvidence.lua:
--     - phrase-anchored cut after "could not be placed" / "could not be priced"
--       (exact live Roogug string + set-tier string keeping earlier "(2)")
--     - short gearWhy byte-identical
--     - long payload-free gearWhy capped to 87 + "..." (90 chars)
--     - totals.gearIncompleteWhy untouched
--
-- Run from repo root:  lua tests/evidence_pr2_spec.lua

local here = (arg and arg[0] or "tests/evidence_pr2_spec.lua")
  :match("^(.*)[/\\][^/\\]*$") or "."
local root = here:gsub("[/\\]tests$", "")
if root == "tests" then root = "." end
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"
local MODELS = root .. "/MightiePack/Modules/Models/"

local checks, failed = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local function eq(a, b, msg)
  check(a == b, string.format("%s (got %s, want %s)", tostring(msg), tostring(a), tostring(b)))
end

local function plain(s)
  return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local function countSubstr(s, sub)
  local n, pos = 0, 1
  while true do
    local a, b = s:find(sub, pos, true)
    if not a then break end
    n = n + 1
    pos = b + 1
  end
  return n
end

local function loaded(path, ...)
  local chunk, err = loadfile(path)
  if not chunk then error("loadfile " .. path .. ": " .. tostring(err)) end
  return chunk(...)
end

-- ============================================================================
-- Part A + Part C (pure Lua load: Weights + Verdict + VerdictEvidence)
-- ============================================================================
_G.UnitLevel = function() return 60 end
_G.StatForge = {}
local SF_W = loaded(TOUCH .. "Weights.lua")
local V = loaded(TOUCH .. "ChestAdvisor/Verdict.lua")
_G.Verdict = V
local pkg = { Models = {} }
local VE = loaded(MODELS .. "VerdictEvidence.lua", "MightiePack", pkg)
local Caster = loaded(MODELS .. "Caster.lua", "MightiePack", pkg)

-- ── Part A1 / A3: weightsFor second return `meta` ───────────────────────────
do
  -- DRUID.damager (Balance) -> leastCertain + bridged, not f17Fallback
  local tbl, meta = V.weightsFor("DRUID", "spell", "DAMAGER", "balance")
  eq(tbl, SF_W.DRUID.damager, "A1: DRUID balance resolves DRUID.damager")
  check(type(meta) == "table", "A1: weightsFor returns meta table")
  eq(meta.leastCertain, true, "A1: DRUID.damager leastCertain=true")
  eq(meta.bridged, true, "A1: DRUID.damager bridged=true")
  eq(meta.f17Fallback, nil, "A3: DRUID balance canonical -> f17Fallback=nil")

  -- All 5 dynamic spec-level bridged specs (plus DRUID.damager above = 6 total)
  local bridgedCases = {
    { "WARRIOR", "melee", "DAMAGER", "fury",          SF_W.WARRIOR.melee },
    { "HUNTER",  "melee", "DAMAGER", "beast_mastery", SF_W.HUNTER.melee },
    { "ROGUE",   "melee", "DAMAGER", "assassination", SF_W.ROGUE.melee },
    { "ROGUE",   "melee", "DAMAGER", "subtlety",      SF_W.ROGUE.melee },
    { "PRIEST",  "spell", "HEALER",  "disc",          SF_W.PRIEST.healer },
  }
  for _, c in ipairs(bridgedCases) do
    local t, m = V.weightsFor(c[1], c[2], c[3], c[4])
    eq(t, c[5], "A1: bridged case " .. c[1] .. "." .. c[4] .. " resolves expected table")
    eq(m and m.bridged, true, "A1: bridged case " .. c[1] .. "." .. c[4] .. " sets bridged=true")
    eq(m and m.leastCertain, nil, "A1: bridged case " .. c[1] .. "." .. c[4] .. " not leastCertain")
    eq(m and m.f17Fallback, nil, "A3: bridged case " .. c[1] .. "." .. c[4] .. " canonical -> f17Fallback=nil")
  end

  -- B7-02: Shockadin follows resolver (ChestAdvisor GEAR_SPECS: PALADIN, melee, DAMAGER, weightsKey="shockadin")
  do
    local tShock, mShock = V.weightsFor("PALADIN", "melee", "DAMAGER", "shockadin")
    eq(tShock, SF_W.PALADIN.melee, "A1/B7-02: Shockadin resolves PALADIN.melee")
    eq(mShock and mShock.key, "melee", "A1/B7-02: Shockadin meta.key is melee")
    eq(mShock and mShock.bridged, true, "A1/B7-02/B8-02: Shockadin bridged (order-only kit borrowing Ret's table)")
    eq(mShock and mShock.f17Fallback, nil, "A3/B7-02: Shockadin canonical -> f17Fallback=nil")
  end

  -- Per-key bridged SRC tables MUST NOT set bridged=true
  local srcCases = {
    { "PALADIN", "spell", "HEALER",  "holy" },
    { "SHAMAN",  "spell", "DAMAGER", "elemental" },
    { "SHAMAN",  "spell", "HEALER",  "resto" },
    { "DRUID",   "spell", "HEALER",  "resto" },
    { "DRUID",   "spell", nil,       "resto" },
    { "PRIEST",  "spell", "HEALER",  "holy" },
    { "PRIEST",  "spell", "DAMAGER", "shadow" },
    { "WARRIOR", "melee", "TANK",    "prot" },
  }
  for _, c in ipairs(srcCases) do
    local t, m = V.weightsFor(c[1], c[2], c[3], c[4])
    check(t ~= nil and type(m) == "table", "A1: SRC case " .. c[1] .. "." .. c[4] .. " resolves")
    eq(m and m.bridged, nil, "A1: SRC per-key-bridged " .. c[1] .. "." .. c[4] .. " bridged=nil")
    eq(m and m.f17Fallback, nil, "A3: SRC " .. c[1] .. "." .. c[4] .. " (" .. tostring(c[3]) .. ") f17Fallback=nil")
  end

  -- 5 self-declared placeholder keys; WARRIOR.tank is NOT placeholder
  local placeholders = {
    { "DRUID",  "melee", "DAMAGER", "feral_cat" },
    { "DRUID",  "melee", "TANK",    "feral_bear" },
    { "SHAMAN", "melee", "DAMAGER", "enhancement" },
    { "HUNTER", "melee", "DAMAGER", "marksmanship" },
    { "HUNTER", "melee", "DAMAGER", "survival" },
  }
  for _, c in ipairs(placeholders) do
    local _, m = V.weightsFor(c[1], c[2], c[3], c[4])
    eq(m and m.placeholder, true, "A1: placeholder " .. c[1] .. "." .. c[4] .. " sets placeholder=true")
  end
  do
    local _, m = V.weightsFor("WARRIOR", "melee", "TANK", "prot")
    eq(m and m.placeholder, nil, "A1: WARRIOR.tank is NOT marked placeholder")
  end

  -- Narrowed f17Fallback pins
  do
    local _, mArms = V.weightsFor("WARRIOR", "melee", "DAMAGER", "arms")
    eq(mArms and mArms.f17Fallback, nil, "A3: WARRIOR arms->melee NOT flagged f17Fallback")

    local _, mUnkW = V.weightsFor("WARRIOR", "melee", "DAMAGER", "gladiator")
    eq(mUnkW and mUnkW.f17Fallback, true, "A3: unknown WARRIOR weightsKey flagged f17Fallback")

    local _, mUnkM = V.weightsFor("MAGE", "spell", "DAMAGER", "chronomancy")
    eq(mUnkM and mUnkM.f17Fallback, true, "A3: unknown MAGE weightsKey flagged f17Fallback")

    local tMageNil, mMageNil = V.weightsFor("MAGE", "spell", "DAMAGER", nil)
    eq(tMageNil, SF_W.MAGE.spell, "A3: MAGE with nil weightsKey resolves MAGE.spell")
    eq(mMageNil and mMageNil.f17Fallback, true, "A3: MAGE with nil weightsKey flagged f17Fallback")

    local tLockNil, mLockNil = V.weightsFor("WARLOCK", "spell", "DAMAGER", nil)
    eq(tLockNil, SF_W.WARLOCK.spell, "A3: WARLOCK with nil weightsKey resolves WARLOCK.spell")
    eq(mLockNil and mLockNil.f17Fallback, true, "A3: WARLOCK with nil weightsKey flagged f17Fallback")

    local _, mFire = V.weightsFor("MAGE", "spell", "DAMAGER", "fire")
    eq(mFire and mFire.f17Fallback, nil, "A3: F-17 dedicated MAGE.fire NOT flagged f17Fallback")

    local _, mDestro = V.weightsFor("WARLOCK", "spell", "DAMAGER", "destruction")
    eq(mDestro and mDestro.f17Fallback, nil, "A3: F-17 dedicated WARLOCK.destruction NOT flagged f17Fallback")

    local _, mSurv = V.weightsFor("HUNTER", "melee", "DAMAGER", "survival")
    eq(mSurv and mSurv.f17Fallback, nil, "A3: F-17 dedicated HUNTER.survival NOT flagged f17Fallback")
  end
end

-- ── Part A2: weightsMeta attachment sites + lift reclassification ───────────
do
  -- 1. orderVerdict reverse-tier lift -> attaches weightsMeta & reclassifies order/Medium -> weights/Low
  -- Exact lift fixture shape from touchstone_a7c_schema_split_spec.lua (PALADIN prot, dungeon L41).
  local liftSpec = { class = "PALADIN", weightsKey = "prot", role = "spell",
    clientRole = "TANK", level = 41, context = "dungeon" }
  local liftProf = V.profileFor(liftSpec)
  local liftPool = { Strength = 108, Agility = 45, Stamina = 140, Intellect = 89,
    Spirit = 83, Armor = 955, Defense = 205, Crit = 90, MP5 = 20, Hit = 40,
    AttackPower = 300, Healing = 92, SpellDamage = 43, BlockChance = 20 }
  local lv, _, ld = V.orderVerdict(
    { Stamina = 107, BlockChance = 40, Intellect = 41 },
    { Stamina = 100, BlockChance = 30, Intellect = 50 },
    liftSpec, nil, liftProf, nil, liftPool)
  eq(lv, "UPGRADE", "A2: reverse-tier lift fixture yields UPGRADE")
  check(type(ld) == "table" and ld.reverseTierLifted ~= nil, "A2: reverseTierLifted populated on lift")
  check(type(ld) == "table" and type(ld.weightsMeta) == "table", "A2: weightsMeta attached when lifted ~= nil")
  local evLift = VE.Evaluate({ verdict = lv, detail = ld, spec = liftSpec, totals = { level = 41 }, checkGuide = false })
  eq(evLift.engine, "weights", "A2: lifted verdict reclassifies engine order -> weights")
  eq(evLift.tier, "low", "A2: lifted verdict reclassifies tier Medium -> Low")
  local hasWT = false
  for _, g in ipairs(evLift.structuralGaps) do
    if g.code == "weights_transfer" then hasWT = true end
  end
  check(hasWT, "A2: lifted verdict carries weights_transfer gap")

  -- 2. Ordinary orderVerdict (no lift) -> weightsMeta is nil, stays order/Medium
  local spec = { class = "PALADIN", role = "melee", clientRole = "DAMAGER", weightsKey = "ret", level = 60, context = "raid" }
  local prof = V.profileFor(spec)
  local ov, _, od = V.orderVerdict({ Strength = 10 }, { Strength = 2 }, spec, nil, prof, false, nil)
  eq(ov, "UPGRADE", "A2: ordinary orderVerdict returns UPGRADE")
  eq(od and od.reverseTierLifted, nil, "A2: ordinary orderVerdict has no reverseTierLifted")
  eq(od and od.weightsMeta, nil, "A2: ordinary orderVerdict does NOT attach weightsMeta")
  local evOrd = VE.Evaluate({ verdict = ov, detail = od, spec = spec, totals = { level = 60 }, checkGuide = false })
  eq(evOrd.engine, "order", "A2: ordinary orderVerdict stays engine=order")
  eq(evOrd.tier, "medium", "A2: ordinary orderVerdict stays tier=medium")

  -- 3. weightedVerdict numeric (non-order) profile attaches weightsMeta
  local savedProf = V.WEIGHTS.DRUID.balance
  V.WEIGHTS.DRUID.balance = { name = "Balance (num)", w = { Intellect = 1, Stamina = 0.3 } }
  local nSpec = { class = "DRUID", role = "spell", clientRole = "DAMAGER", weightsKey = "balance", level = 60 }
  local nv, _, nd = V.weightedVerdict({ Intellect = 10 }, { Intellect = 2 }, nSpec)
  V.WEIGHTS.DRUID.balance = savedProf
  eq(nv, "UPGRADE", "A2: numeric weightedVerdict returns UPGRADE")
  check(type(nd) == "table" and type(nd.weightsMeta) == "table" and nd.weightsMeta.leastCertain == true,
    "A2: numeric weightedVerdict attaches weightsMeta (leastCertain=true)")

  -- 4. weightedResolution under LEGACY_DOMINANCE_DECIDES attaches weightsMeta
  local savedLegacy = V.LEGACY_DOMINANCE_DECIDES
  V.LEGACY_DOMINANCE_DECIDES = true
  local legSpec = {
    class = "DRUID", role = "spell", clientRole = "DAMAGER", weightsKey = "balance",
    order = { "Intellect", "Stamina" }, level = 60,
  }
  local evL, _, edL = V.evaluate(
    { canUse = true, line = { "Hat", "+20 Intellect" } },
    { line = { "Old Hat", "+2 Stamina" } },
    legSpec
  )
  V.LEGACY_DOMINANCE_DECIDES = savedLegacy
  eq(evL, "UPGRADE", "A2: legacy weightedResolution returns UPGRADE")
  check(type(edL) == "table" and type(edL.weightsMeta) == "table" and edL.weightsMeta.leastCertain == true,
    "A2: legacy evaluate attaches weightsMeta from weightedResolution")

  -- 5. compareWeapon non-order equalClaimOnStats attaches weightsMeta
  local savedMageFire = V.WEIGHTS.MAGE.fire
  V.WEIGHTS.MAGE.fire = nil
  local savedWOrder = V.ORDERS.MAGE
  V.ORDERS.MAGE = { spell = { "Intellect" } }
  local wSpec = { class = "MAGE", role = "spell", clientRole = "DAMAGER", weightsKey = "fire", order = { "Intellect" }, level = 60 }
  local cwV, _, cwD = V.compareWeapon(
    { "Staff A", "Two-Hand", "Staff", "10 - 10 Damage", "Speed 2.00", "(5.0 damage per second)", "+20 Spell Power" },
    { "Staff B", "Two-Hand", "Staff", "10 - 10 Damage", "Speed 2.00", "(5.0 damage per second)" },
    true, wSpec, true
  )
  V.WEIGHTS.MAGE.fire = savedMageFire
  V.ORDERS.MAGE = savedWOrder
  if cwV == "UPGRADE" then
    check(type(cwD) == "table" and type(cwD.weightsMeta) == "table",
      "A2: compareWeapon equalClaimOnStats attaches weightsMeta")
  end

  -- 6. tankWeaponOrder returns array of strings only (no meta)
  local tw, tw2 = V.tankWeaponOrder("PALADIN", "spell", "TANK")
  check(type(tw) == "table" and type(tw[1]) == "string", "A2: tankWeaponOrder returns stat words")
  eq(tw2, nil, "A2: tankWeaponOrder returns no second meta value")
end

-- ── Part C: trinket-reason trim in VerdictEvidence.lua (B7-01) ──────────────
do
  -- Exact live producer string recorded at Verdict.lua:2893 (no quotes around Use: payload)
  local livePlaced = "the item in the trinket slot: a line on it could not be placed (Use: Raise the severed head of Roogug, Horrifying and Silencing all Swine within 15 yds for 5 sec. (5 |4Min:Min; Cooldown))"
  local naiveCap = livePlaced:sub(1, 87) .. "..."
  check(#livePlaced > 90 and naiveCap:find("(Use:", 1, true) ~= nil,
    "C/B7-01: non-vacuity — livePlaced exceeds 90 chars and naive cap leaves (Use: payload")
  local tot1 = { level = 60, gearComplete = false, gearIncompleteWhy = livePlaced }
  local ev1 = VE.Evaluate({
    verdict = "UPGRADE",
    detail = { casterAuthority = { context = "raid", weightsKey = "fire", level = 60, ignored = {}, stamp = Caster.STAMP } },
    spec = { class = "MAGE", weightsKey = "fire", level = 60, context = "raid", magePrecisionRank = 0, igniteRank = 0 },
    totals = tot1,
    checkGuide = false,
  })
  eq(ev1.structuralGaps[1] and ev1.structuralGaps[1].text,
    "Worn gear read incomplete (the item in the trinket slot: a line on it could not be placed)",
    "C/B7-01: live 'could not be placed' string trims cleanly at phrase-anchored ' ('")
  eq(tot1.gearIncompleteWhy, livePlaced, "C: totals.gearIncompleteWhy untouched")

  -- Set-tier 'could not be priced' form carries an earlier ' (' (the tier key) that must be kept
  local liveSetPriced = "the item in the chest slot: the (2) Set tier of Stormrage could not be priced (Equip: Increases healing done by spells and effects by up to 44.)"
  local totSet = { level = 60, gearComplete = false, gearIncompleteWhy = liveSetPriced }
  local evSet = VE.Evaluate({
    verdict = "UPGRADE",
    detail = { casterAuthority = { context = "raid", weightsKey = "fire", level = 60, ignored = {}, stamp = Caster.STAMP } },
    spec = { class = "MAGE", weightsKey = "fire", level = 60, context = "raid", magePrecisionRank = 0, igniteRank = 0 },
    totals = totSet,
    checkGuide = false,
  })
  eq(evSet.structuralGaps[1] and evSet.structuralGaps[1].text,
    "Worn gear read incomplete (the item in the chest slot: the (2) Set tier of Stormrage could not be priced)",
    "C/B7-01: set-tier 'could not be priced' keeps earlier '(2)' and drops '(Equip: ...)'")
  eq(totSet.gearIncompleteWhy, liveSetPriced, "C/B7-01: set-tier totals.gearIncompleteWhy untouched")

  local shortWhy = "slot 10 unreadable"
  local ev2 = VE.Evaluate({
    verdict = "UPGRADE",
    detail = { casterAuthority = { context = "raid", weightsKey = "fire", level = 60, ignored = {}, stamp = Caster.STAMP } },
    spec = { class = "MAGE", weightsKey = "fire", level = 60, context = "raid", magePrecisionRank = 0, igniteRank = 0 },
    totals = { level = 60, gearComplete = false, gearIncompleteWhy = shortWhy },
    checkGuide = false,
  })
  eq(ev2.structuralGaps[1] and ev2.structuralGaps[1].text,
    "Worn gear read incomplete (" .. shortWhy .. ")", "C: short gearWhy passes through byte-identical")

  local longNoParen = string.rep("x", 120)
  local ev3 = VE.Evaluate({
    verdict = "UPGRADE",
    detail = { casterAuthority = { context = "raid", weightsKey = "fire", level = 60, ignored = {}, stamp = Caster.STAMP } },
    spec = { class = "MAGE", weightsKey = "fire", level = 60, context = "raid", magePrecisionRank = 0, igniteRank = 0 },
    totals = { level = 60, gearComplete = false, gearIncompleteWhy = longNoParen },
    checkGuide = false,
  })
  eq(ev3.structuralGaps[1] and ev3.structuralGaps[1].text,
    "Worn gear read incomplete (" .. string.rep("x", 87) .. "...)", "C: long payload-free gearWhy capped to 87 + ...")
end

-- ============================================================================
-- Part B: ChestAdvisor tooltip seam, Shift swap, cache, scan budget, fold winner, SV
-- ============================================================================
local function makeTexture()
  local t = {}
  for _, m in ipairs({ "SetPoint", "SetAllPoints", "SetTexture", "SetColorTexture",
    "SetTexCoord", "SetSize", "Hide", "Show", "SetBlendMode", "SetDesaturated" }) do
    t[m] = function() end
  end
  return t
end

local function makeFontString()
  local fs = { text = "" }
  fs.SetPoint = function() end
  fs.SetAllPoints = function() end
  fs.SetText = function(_, v) fs.text = v end
  fs.GetText = function() return fs.text end
  fs.SetTextColor = function() end
  fs.Hide = function() end
  fs.Show = function() end
  return fs
end

local frames = {}
local function makeFrame(kind, name)
  local f = { kind = kind, name = name, events = {}, scripts = {}, children = {} }
  f.RegisterEvent = function(_, e) f.events[e] = true end
  f.UnregisterEvent = function(_, e) f.events[e] = nil end
  f.IsEventRegistered = function(_, e) return f.events[e] == true end
  f.SetScript = function(_, k, fn) f.scripts[k] = fn end
  f.GetScript = function(_, k) return f.scripts[k] end
  f.HookScript = function() end
  f.CreateTexture = function() return makeTexture() end
  f.CreateFontString = function() return makeFontString() end
  frames[#frames + 1] = f
  if name then _G[name] = f end
  setmetatable(f, { __index = function() return function() end end })
  return f
end

local preCall, postCall = nil, nil
local shift = false
local bagItems = {}
local wornItems = {}
local itemMeta = {}
local itemLinesMap = {}
local apiStatsMap = {}

local function resetClient()
  frames = {}
  preCall, postCall = nil, nil
  shift = false
  bagItems, wornItems, itemMeta, itemLinesMap, apiStatsMap = {}, {}, {}, {}, {}
  SlashCmdList = setmetatable({}, { __newindex = function(t, k, v) rawset(t, k, v) end })
  DEFAULT_CHAT_FRAME = { AddMessage = function() end }
  CreateFrame = makeFrame
  UIParent = makeFrame("Frame", "UIParent")
  MightiePackTouchstoneSkip = nil
  StatForge, StatForgeDB, ChestAdvisor, ChestAdvisorDB, MightiePackDB = nil, nil, nil, nil, nil
  C_AddOns = { DoesAddOnExist = function() return false end }
  GetAddOnInfo, IsAddOnLoaded = nil, nil
  _G.ChestAdvisor_Frame = nil
  hooksecurefunc = function() end
  IsShiftKeyDown = function() return shift end
  UnitClass = function() return "Mage", "MAGE" end
  UnitLevel = function() return 60 end
  GetTime = function() return 1000 end
  time = function() return 1700000000 end
  InCombatLockdown = function() return false end
  UnitAffectingCombat = function() return false end
  C_PlayerInfo = { CanUseItem = function() return true end }
  GetInventoryItemLink = function(_, slot) return wornItems[slot] end
  GetInventoryItemID = function(_, slot)
    local l = wornItems[slot]
    return l and tonumber(l:match("item:(%d+)")) or nil
  end
  GetContainerNumSlots = function(bag)
    local list = bagItems[bag]
    return type(list) == "table" and #list or 0
  end
  C_Container = {
    GetContainerNumSlots = GetContainerNumSlots,
    GetContainerItemLink = function(bag, slot)
      return bagItems[bag] and bagItems[bag][slot] or nil
    end,
    GetContainerItemID = function(bag, slot)
      local l = bagItems[bag] and bagItems[bag][slot] or nil
      return l and tonumber(l:match("item:(%d+)")) or nil
    end,
    GetContainerItemInfo = function(bag, slot)
      local l = bagItems[bag] and bagItems[bag][slot] or nil
      if not l then return nil end
      return { hyperlink = l, itemID = tonumber(l:match("item:(%d+)")) }
    end,
  }
  C_Item = {
    GetItemInfoInstant = function(x)
      local id = type(x) == "number" and x or tonumber(tostring(x):match("item:(%d+)"))
      local m = id and itemMeta[id] or nil
      if not m then return nil end
      return id, m.type or "Armor", m.subType or "Cloth", m.loc, m.icon or 0
    end,
    GetItemInfo = function(x)
      local id = type(x) == "number" and x or tonumber(tostring(x):match("item:(%d+)"))
      local m = id and itemMeta[id] or nil
      if not m then return nil end
      return m.name or ("Item " .. id), x, 2, 60, 1, m.type or "Armor", m.subType or "Cloth", 1, m.loc
    end,
    GetItemStats = function(link)
      local id = tonumber(tostring(link):match("item:(%d+)"))
      return id and apiStatsMap[id] or nil
    end,
  }
  C_TooltipInfo = {
    GetHyperlink = function(link)
      local lines = itemLinesMap[link]
      if not lines then return nil end
      local out = {}
      for i, text in ipairs(lines) do out[i] = { leftText = text } end
      return { lines = out }
    end,
  }
  TooltipDataProcessor = {
    AddTooltipPreCall = function(_, fn) preCall = fn end,
    AddTooltipPostCall = function(_, fn) postCall = fn end,
  }
  Enum = { TooltipDataType = { Item = 0 } }
  CreateColor = function(r, g, b) return { GetRGB = function() return r, g, b end } end
end

resetClient()
local mpPkg = { Print = function() end, Models = {} }
_G.MightiePack = mpPkg
local VENDORED = {
  "Constants.lua", "Weights.lua", "UI.lua", "OptionsTab.lua", "UpgradesTab.lua",
  "LogTab.lua", "Diagnostics.lua", "Probe.lua", "ChestAdvisor/Marks.lua",
  "ChestAdvisor/Verdict.lua", "ChestAdvisor/StatOrders.lua", "ChestAdvisor/Arbitration.lua",
  "ChestAdvisor/ChestAdvisor.lua", "GearAPI.lua", "Integration.lua", "Core.lua",
}
loaded(TOUCH .. "Bootstrap.lua", "MightiePack", mpPkg)
for _, f in ipairs(VENDORED) do loaded(TOUCH .. f, "MightiePack", mpPkg) end
local VE2 = loaded(MODELS .. "VerdictEvidence.lua", "MightiePack", mpPkg)
local Caster2 = loaded(MODELS .. "Caster.lua", "MightiePack", mpPkg)
mpPkg.Models.VerdictEvidence = VE2
mpPkg.Models.Caster = Caster2

ChestAdvisorDB = { role = { MAGE = "spell" }, gearFor = "fire", gearForBySpec = { MAGE = "fire" }, context = "raid", tooltip = { detail = "full" } }
local okEn, errEn = pcall(ChestAdvisor.Enable, ChestAdvisor)
check(okEn, "B: ChestAdvisor.Enable succeeded: " .. tostring(errEn))
check(type(preCall) == "function", "B: pre-call installed")

-- Wrap VE2.Evaluate with a call counter
local evalCalls = 0
local origEvaluate = VE2.Evaluate
VE2.Evaluate = function(input)
  evalCalls = evalCalls + 1
  return origEvaluate(input)
end

-- Stub totals helper cleanly for deterministic unit test
local fakeTotals = { level = 60, gearComplete = true, stats = { Intellect = 200, Crit = 100 } }
ChestAdvisor._totals = function() return fakeTotals end

-- Helper to invoke preCall on a synthetic item data table
local function hover(link, tip)
  local data = { hyperlink = link, lines = { { leftText = "Item" } } }
  preCall(tip or {}, data)
  return data
end

-- ── B1/B2: default tag (Low, Medium+disagreement, silence on High/ordinary Medium) ──
do
  local spec = { class = "MAGE", weightsKey = "fire", level = 60, context = "raid",
    magePrecisionRank = 0, _traitMeta = { state = "ok", scanned = { magePrecisionRank = true, igniteRank = true }, explicit = {}, missing = {}, rankZero = { magePrecisionRank = true, igniteRank = true }, unreadable = {} } }

  local linkLow = "|cff1eff00|Hitem:9001:0:0:0:0:0:0:0|h[Low Mantle]|h|r"
  local linkDis = "|cff1eff00|Hitem:9002:0:0:0:0:0:0:0|h[Dis Mantle]|h|r"
  local linkHi  = "|cff1eff00|Hitem:9003:0:0:0:0:0:0:0|h[High Mantle]|h|r"
  local linkMed = "|cff1eff00|Hitem:9004:0:0:0:0:0:0:0|h[Med Mantle]|h|r"
  local linkUnk = "|cff1eff00|Hitem:9005:0:0:0:0:0:0:0|h[Unk Mantle]|h|r"
  local linkBlk = "|cff1eff00|Hitem:9006:0:0:0:0:0:0:0|h[Blk Shield]|h|r"
  local linkArbLow = "|cff1eff00|Hitem:9007:0:0:0:0:0:0:0|h[Arb Low Staff]|h|r"
  local linkFoldLow = "|cff1eff00|Hitem:9008:0:0:0:0:0:0:0|h[Fold Low Staff]|h|r"

  local epoch = ChestAdvisor._judgeEpoch
  ChestAdvisor._verdictMemo = {
    jk_low = { "UPGRADE", "lifted", { total = 1.0, reverseTierLifted = {}, weightsMeta = { leastCertain = true } } },
    jk_dis = { "UPGRADE", "caster DPS +1.5%", { casterAuthority = { context = "raid", weightsKey = "fire", level = 60, ignored = {}, gearComplete = true, stamp = Caster2.STAMP, traitMeta = spec._traitMeta } } },
    jk_hi  = { "UPGRADE", "caster DPS +2.0%", { casterAuthority = { context = "raid", weightsKey = "fire", level = 60, ignored = {}, gearComplete = true, stamp = Caster2.STAMP, traitMeta = spec._traitMeta } } },
    jk_med = { "UPGRADE", "decided by Intellect", { orderOutcome = "upgrade", decidedBy = "Intellect" } },
    jk_arblow = { "UPGRADE", "Raid healing: an upgrade. (confidence low: test)", { arbitration = { state = "UPGRADE", context = "raid", driving = "healing", confidence = "low", lowWhy = { "test" } } } },
    jk_foldlow = { "UPGRADE", "upgrade: better on Intellect (judged, with an unpriced on-hit effect)", { weightsMeta = { placeholder = true } } },
  }
  local rLow = { id = 9001, verdict = "UPGRADE", reason = "lifted", __epoch = epoch }
  local rDis = { id = 9002, verdict = "UPGRADE", reason = "caster DPS +1.5%", __epoch = epoch,
    lines = { "Dis Mantle", "+40 Intellect" }, chestWornLines = { "Old Mantle", "+1% Crit" }, slotWord = "shoulder" }
  local rHi  = { id = 9003, verdict = "UPGRADE", reason = "caster DPS +2.0%", __epoch = epoch,
    lines = { "High Mantle", "+40 Intellect" }, chestWornLines = { "Old Mantle", "+10 Intellect" }, slotWord = "shoulder" }
  local rMed = { id = 9004, verdict = "UPGRADE", reason = "decided by Intellect", decidedBy = "Intellect", __epoch = epoch,
    lines = { "Med Mantle", "+10 Intellect" }, chestWornLines = { "Old Mantle", "+5 Intellect" }, slotWord = "shoulder" }
  local rUnk = { id = 9005, verdict = "UNKNOWN", reason = "unreadable", __epoch = epoch }
  local rBlk = { id = 9006, verdict = "BLOCKED", reason = "slot closed", __epoch = epoch }
  local rArbLow = { id = 9007, verdict = "UPGRADE", reason = "Raid healing: an upgrade. (confidence low: test)", __epoch = epoch,
    arbitration = { state = "UPGRADE", context = "raid", driving = "healing", confidence = "low", lowWhy = { "test" } } }
  local rFoldLow = { id = 9008, verdict = "UPGRADE", reason = "upgrade: better on Intellect (judged, with an unpriced on-hit effect)", __epoch = epoch }

  ChestAdvisor._rowJudgeKey = setmetatable({
    [rLow] = "jk_low", [rDis] = "jk_dis", [rHi] = "jk_hi", [rMed] = "jk_med",
    [rArbLow] = "jk_arblow", [rFoldLow] = "jk_foldlow",
  }, { __mode = "k" })
  ChestAdvisor.__verdicts = {
    [linkLow] = rLow, [linkDis] = rDis, [linkHi] = rHi, [linkMed] = rMed,
    [linkUnk] = rUnk, [linkBlk] = rBlk, [linkArbLow] = rArbLow, [linkFoldLow] = rFoldLow,
  }

  -- Low confidence tag (Shift up)
  evalCalls = 0
  local dLow = hover(linkLow)
  local lineLow = plain(dLow.lines[2].leftText)
  check(lineLow:find(" \194\183 Low confidence (Shift: details)", 1, true) ~= nil,
    "B2: Low row appends muted Low confidence tag (got " .. lineLow .. ")")
  check(dLow.lines[2].leftText:find("|cff9d9d9d \194\183 Low confidence (Shift: details)|r", 1, true) ~= nil,
    "B2: Low tag rendered in TOOLTIP_GREY with reset")
  eq(evalCalls, 1, "B3: first hover calls VE.Evaluate once")

  -- Cache hit on repeat hover + Shift toggle
  local dLow2 = hover(linkLow)
  eq(evalCalls, 1, "B3: second hover hits _evidenceMemo (0 extra Evaluate calls)")
  shift = true
  local dLowShift = hover(linkLow)
  eq(evalCalls, 1, "B3: Shift toggle hits _evidenceMemo (0 extra Evaluate calls)")
  check(#dLowShift.lines >= 4, "B2: Shift held appends expanded evidence lines (got " .. #dLowShift.lines .. ")")
  check(plain(dLowShift.lines[3].leftText):find("Confidence: Low", 1, true) == 1,
    "B2: Shift line 1 shows Confidence: Low")
  check(plain(dLowShift.lines[4].leftText):find("Source: Classic Era transfer weights", 1, true) == 1,
    "B2: Shift line 2 shows Source")
  shift = false

  -- Shift swap via onModifierChanged
  local refreshes = 0
  local fakeTip = {
    IsShown = function() return true end,
    GetPrimaryTooltipData = function() return dLowShift end,
    RefreshDataNextUpdate = function() refreshes = refreshes + 1 end,
  }
  eq(ChestAdvisor._tooltipUI.onModifierChanged("LSHIFT", fakeTip), true,
    "B2: onModifierChanged requests rebuild on Shift for evidence tooltip")
  eq(refreshes, 1, "B2: RefreshDataNextUpdate invoked once")

  -- Medium + guide polarity disagreement tag (need magePrecisionRank=0 scanned via PlayerTraits stub)
  mpPkg.Models.PlayerTraits = { EnrichSpec = function(s)
    local c = {}
    for k, v in pairs(s) do c[k] = v end
    c.magePrecisionRank = 0
    c._traitMeta = spec._traitMeta
    return c
  end }
  ChestAdvisor._verdictMemo.jk_dis[3].casterAuthority.traitMeta = spec._traitMeta
  -- Stub buildSpec's class/role check by setting traitMeta directly on authority (already set)
  local dDis = hover(linkDis)
  local lineDis = plain(dDis.lines[2].leftText)
  check(lineDis:find(" \194\183 differs from guide (Shift: details)", 1, true) ~= nil,
    "B2: Medium + guide disagreement appends differs from guide tag (got " .. lineDis .. ")")

  -- High confidence -> silent (no tag)
  local dHi = hover(linkHi)
  local lineHi = plain(dHi.lines[2].leftText)
  check(lineHi:find("Low confidence", 1, true) == nil and lineHi:find("differs from guide", 1, true) == nil,
    "B2: High row stays silent on Shift up (got " .. lineHi .. ")")

  -- Ordinary Medium -> silent (no tag)
  local dMed = hover(linkMed)
  local lineMed = plain(dMed.lines[2].leftText)
  check(lineMed:find("Low confidence", 1, true) == nil and lineMed:find("differs from guide", 1, true) == nil,
    "B2: ordinary Medium row stays silent on Shift up (got " .. lineMed .. ")")

  -- shiftHint dedup pin: arbitrated Low row renders "(Shift: details)" EXACTLY ONCE
  local dArb = hover(linkArbLow)
  local lineArb = plain(dArb.lines[2].leftText)
  eq(countSubstr(lineArb, "(Shift: details)"), 1,
    "B2: arbitrated Low row dedups (Shift: details) to exactly 1 (got: " .. lineArb .. ")")

  -- shiftHint dedup pin: folded-clause Low row renders "(Shift: details)" EXACTLY ONCE
  local dFold = hover(linkFoldLow)
  local lineFold = plain(dFold.lines[2].leftText)
  eq(countSubstr(lineFold, "(Shift: details)"), 1,
    "B2: folded-clause Low row dedups (Shift: details) to exactly 1 (got: " .. lineFold .. ")")

  -- Refusals (UNKNOWN, BLOCKED) stay silent AND never call VE.Evaluate
  local callsBeforeRef = evalCalls
  local dUnk = hover(linkUnk)
  local dBlk = hover(linkBlk)
  eq(evalCalls, callsBeforeRef, "B2: UNKNOWN/BLOCKED never call VE.Evaluate")
  check(plain(dUnk.lines[2].leftText):find("Shift: details", 1, true) == nil, "B2: UNKNOWN has no tag")
  check(plain(dBlk.lines[2].leftText):find("Shift: details", 1, true) == nil, "B2: BLOCKED has no tag")

  -- Upgrades-only suppressed row never calls VE.Evaluate
  ChestAdvisorDB.tooltip = { detail = "upgrades" }
  local linkNot = "|cff1eff00|Hitem:9009:0:0:0:0:0:0:0|h[Bad Mantle]|h|r"
  local rNot = { id = 9009, verdict = "NOT_UPGRADE", reason = "worse", __epoch = epoch }
  ChestAdvisor.__verdicts[linkNot] = rNot
  local callsBeforeSup = evalCalls
  local dSup = hover(linkNot)
  eq(#dSup.lines, 1, "B2: upgrades-only suppresses NOT_UPGRADE line")
  eq(evalCalls, callsBeforeSup, "B2: upgrades-only suppressed row never calls VE.Evaluate")
  ChestAdvisorDB.tooltip = { detail = "full" }

  -- Invalidation clears _evidenceMemo and _rowJudgeKey
  ChestAdvisor._invalidateJudgements("test")
  eq(next(ChestAdvisor._evidenceMemo), nil, "B3: _invalidateJudgements clears _evidenceMemo")
  eq(ChestAdvisor._rowJudgeKey[rLow], nil, "B3: _invalidateJudgements clears _rowJudgeKey")
end

-- ── B1/B3: real scan() budget + winner-jk across ring pair fold + zero SV leak ──
do
  local ringCand = "|cff1eff00|Hitem:9100:0:0:0:0:0:0:0|h[Cand Ring]|h|r"
  local ring1    = "|cff1eff00|Hitem:9101:0:0:0:0:0:0:0|h[Worn Ring One]|h|r"
  local ring2    = "|cff1eff00|Hitem:9102:0:0:0:0:0:0:0|h[Worn Ring Two]|h|r"
  itemMeta[9100] = { name = "Cand Ring", loc = "INVTYPE_FINGER", subType = "Miscellaneous" }
  itemMeta[9101] = { name = "Worn Ring One", loc = "INVTYPE_FINGER", subType = "Miscellaneous" }
  itemMeta[9102] = { name = "Worn Ring Two", loc = "INVTYPE_FINGER", subType = "Miscellaneous" }
  itemLinesMap[ringCand] = { "Cand Ring", "Finger", "+15 Intellect" }
  itemLinesMap[ring1]    = { "Worn Ring One", "Finger", "+20 Intellect" } -- candidate LOSES vs ring1
  itemLinesMap[ring2]    = { "Worn Ring Two", "Finger", "+5 Intellect" }  -- candidate BEATS ring2 (slot 12 WINS fold!)
  bagItems[0] = { ringCand }
  wornItems[11] = ring1
  wornItems[12] = ring2

  -- Ensure scan() calls VE.Evaluate ZERO times and leaves _evidenceMemo empty
  ChestAdvisor._invalidateJudgements("pre-scan")
  evalCalls = 0
  ChestAdvisor.scan()
  eq(evalCalls, 0, "B3: scan() NEVER calls VE.Evaluate")
  eq(next(ChestAdvisor._evidenceMemo), nil, "B3: scan() leaves _evidenceMemo empty")

  local row = ChestAdvisor.__verdicts[ringCand]
  check(type(row) == "table", "B1: scan produced row for Cand Ring")
  eq(row.wornLink, ring2, "B1: ring2 (slot 12) won the pair fold")
  local jk = ChestAdvisor._rowJudgeKey[row]
  check(type(jk) == "string" and jk:find(ring2, 1, true) ~= nil and jk:find(ring1, 1, true) == nil,
    "B1: _rowJudgeKey[row] stores slot 12 winner's _judgeKey (got " .. tostring(jk) .. ")")

  -- Stamp distinct weightsMeta onto slot 12's memo detail and slot 11's memo detail
  -- to prove hover renders the WINNER's (slot 12) evidence, not slot 11's!
  local jk11 = nil
  for k, v in pairs(ChestAdvisor._verdictMemo) do
    if k:find(ring1, 1, true) and k:find(ringCand, 1, true) then
      jk11 = k
      if type(v[3]) == "table" then
        v[3].weightsMeta = nil
        v[3].casterAuthority = { context = "raid", weightsKey = "fire", level = 60, ignored = {}, gearComplete = true, stamp = Caster2.STAMP }
      end
    elseif k == jk and type(v[3]) == "table" then
      v[3].weightsMeta = { leastCertain = true }
    end
  end
  check(jk11 ~= nil and jk11 ~= jk, "B1: distinct memo keys exist for slot 11 and slot 12")
  shift = true
  local dWin = hover(ringCand)
  shift = false
  local joined = {}
  for _, ld in ipairs(dWin.lines) do joined[#joined + 1] = plain(ld.leftText) end
  local joinedText = table.concat(joined, "\n")
  check(joinedText:find("cross-class bridge", 1, true) ~= nil,
    "B1: hover after pair fold renders slot 12 winner's evidence (got:\n" .. joinedText .. ")")

  -- B7-03: mirror case — slot 11 WINS, slot 12 (the loser) is judged LAST
  local ringCandM = "|cff1eff00|Hitem:9200:0:0:0:0:0:0:0|h[Mirror Cand Ring]|h|r"
  local ring1M    = "|cff1eff00|Hitem:9201:0:0:0:0:0:0:0|h[Mirror Ring One]|h|r"
  local ring2M    = "|cff1eff00|Hitem:9202:0:0:0:0:0:0:0|h[Mirror Ring Two]|h|r"
  itemMeta[9200] = { name = "Mirror Cand Ring", loc = "INVTYPE_FINGER", subType = "Miscellaneous" }
  itemMeta[9201] = { name = "Mirror Ring One", loc = "INVTYPE_FINGER", subType = "Miscellaneous" }
  itemMeta[9202] = { name = "Mirror Ring Two", loc = "INVTYPE_FINGER", subType = "Miscellaneous" }
  itemLinesMap[ringCandM] = { "Mirror Cand Ring", "Finger", "+15 Intellect" }
  itemLinesMap[ring1M]    = { "Mirror Ring One", "Finger", "+5 Intellect" }  -- candidate BEATS ring1M (slot 11 WINS!)
  itemLinesMap[ring2M]    = { "Mirror Ring Two", "Finger", "+20 Intellect" } -- candidate LOSES vs ring2M (judged LAST!)
  bagItems[0] = { ringCandM }
  wornItems[11] = ring1M
  wornItems[12] = ring2M

  ChestAdvisor._invalidateJudgements("pre-scan-mirror")
  evalCalls = 0
  ChestAdvisor.scan()
  eq(evalCalls, 0, "B3/B7-03: mirror scan() never calls VE.Evaluate")

  local rowM = ChestAdvisor.__verdicts[ringCandM]
  check(type(rowM) == "table", "B7-03: mirror scan produced row for Mirror Cand Ring")
  eq(rowM.wornLink, ring1M, "B7-03: ring1M (slot 11) won the mirror pair fold")
  local jkM = ChestAdvisor._rowJudgeKey[rowM]
  check(type(jkM) == "string" and jkM:find(ring1M, 1, true) ~= nil and jkM:find(ring2M, 1, true) == nil,
    "B7-03: _rowJudgeKey[rowM] stores slot 11 winner's _judgeKey, not last-judged slot 12 (got " .. tostring(jkM) .. ")")

  local jk2M = nil
  for k, v in pairs(ChestAdvisor._verdictMemo) do
    if k:find(ring2M, 1, true) and k:find(ringCandM, 1, true) then
      jk2M = k
      if type(v[3]) == "table" then
        v[3].weightsMeta = nil
        v[3].casterAuthority = { context = "raid", weightsKey = "fire", level = 60, ignored = {}, gearComplete = true, stamp = Caster2.STAMP }
      end
    elseif k == jkM and type(v[3]) == "table" then
      v[3].weightsMeta = { leastCertain = true }
    end
  end
  check(jk2M ~= nil and jk2M ~= jkM, "B7-03: distinct memo keys exist for slot 11 winner and slot 12 loser")
  shift = true
  local dWinM = hover(ringCandM)
  shift = false
  local joinedM = {}
  for _, ld in ipairs(dWinM.lines) do joinedM[#joinedM + 1] = plain(ld.leftText) end
  local joinedTextM = table.concat(joinedM, "\n")
  check(joinedTextM:find("cross-class bridge", 1, true) ~= nil,
    "B7-03: mirror hover renders slot 11 winner's evidence, not last-judged slot 12 (got:\n" .. joinedTextM .. ")")

  -- Zero new SavedVariables serialization across verdicts[link], diag.rows, and ChestAdvisorDB.log
  local forbidden = { weightsMeta = true, evidence = true, candStats = true, eqStats = true, _judgeKey = true, detail = true }
  for k in pairs(row) do
    check(not forbidden[k], "B1: verdicts[link] must NOT carry serialized field " .. tostring(k))
  end
  if type(SlashCmdList.CHESTADVISOR) == "function" then
    pcall(SlashCmdList.CHESTADVISOR, "diag")
  end
  if type(ChestAdvisorDB.diag) == "table" and type(ChestAdvisorDB.diag.rows) == "table" then
    for _, dr in ipairs(ChestAdvisorDB.diag.rows) do
      for k in pairs(dr) do
        check(not forbidden[k], "B1: ChestAdvisorDB.diag.rows entry must NOT carry " .. tostring(k))
      end
    end
  end
  -- Trigger logDisagreement on a negative row
  local badLink = "|cff1eff00|Hitem:9103:0:0:0:0:0:0:0|h[Bad Ring]|h|r"
  ChestAdvisor.__verdicts[badLink] = { id = 9103, verdict = "NOT_UPGRADE", reason = "worse", role = "spell", __epoch = ChestAdvisor._judgeEpoch }
  if type(ChestAdvisor._logDisagreement) == "function" then
    wornItems[11] = badLink
    pcall(ChestAdvisor._logDisagreement, 11)
  end
  if type(ChestAdvisorDB.log) == "table" then
    for _, le in ipairs(ChestAdvisorDB.log) do
      for k in pairs(le) do
        check(not forbidden[k], "B1: ChestAdvisorDB.log entry must NOT carry " .. tostring(k))
      end
    end
  end
end

-- ── B5-25 / B7-06: _tooltipEvidenceFor catches throws in _totals / pairStatTables / apiStats ──
do
  local spec = { class = "MAGE", weightsKey = "fire", level = 60, context = "raid" }
  local origTotals = ChestAdvisor._totals
  local origPair = Verdict.pairStatTables
  local origApi = Verdict.apiStats
  local origGetItemStats = C_Item.GetItemStats

  -- 1. Throw in ChestAdvisor._totals
  local throwCountTotals = 0
  local rThrowT = { id = 9301, verdict = "UPGRADE", reason = "test",
    lines = { "T1", "+10 Intellect" }, chestWornLines = { "T0", "+5 Intellect" } }
  ChestAdvisor._rowJudgeKey[rThrowT] = "jk_b706_totals"
  ChestAdvisor._evidenceMemo["jk_b706_totals"] = nil
  ChestAdvisor._totals = function()
    throwCountTotals = throwCountTotals + 1
    error("simulated _totals throw")
  end
  local okT, resT = pcall(ChestAdvisor._tooltipEvidenceFor, rThrowT, spec)
  check(okT and resT == nil, "B7-06: throw in _totals returns nil without propagating")
  eq(ChestAdvisor._evidenceMemo["jk_b706_totals"], false, "B7-06: _totals throw caches false sentinel")
  local okT2, resT2 = pcall(ChestAdvisor._tooltipEvidenceFor, rThrowT, spec)
  check(okT2 and resT2 == nil and throwCountTotals == 1,
    "B7-06: repeat call after _totals throw hits cached false sentinel")
  ChestAdvisor._totals = origTotals

  -- 2. Throw in Verdict.pairStatTables
  local throwCountPair = 0
  local rThrowP = { id = 9302, verdict = "UPGRADE", reason = "test",
    lines = { "P1", "+10 Intellect" }, chestWornLines = { "P0", "+5 Intellect" } }
  ChestAdvisor._rowJudgeKey[rThrowP] = "jk_b706_pair"
  ChestAdvisor._evidenceMemo["jk_b706_pair"] = nil
  Verdict.pairStatTables = function()
    throwCountPair = throwCountPair + 1
    error("simulated pairStatTables throw")
  end
  local okP, resP = pcall(ChestAdvisor._tooltipEvidenceFor, rThrowP, spec)
  check(okP and resP == nil, "B7-06: throw in Verdict.pairStatTables returns nil without propagating")
  eq(ChestAdvisor._evidenceMemo["jk_b706_pair"], false, "B7-06: pairStatTables throw caches false sentinel")
  eq(throwCountPair, 1, "B7-06: pairStatTables was invoked once")
  Verdict.pairStatTables = origPair

  -- 3. Throw in Verdict.apiStats
  local throwCountApi = 0
  local rThrowA = { id = 9303, verdict = "UPGRADE", reason = "test",
    lines = { "A1", "+10 Intellect" }, chestWornLines = { "A0", "+5 Intellect" } }
  ChestAdvisor._rowJudgeKey[rThrowA] = "jk_b706_api"
  ChestAdvisor._evidenceMemo["jk_b706_api"] = nil
  C_Item.GetItemStats = function() return { ITEM_MOD_INTELLECT_SHORT = 10 } end
  Verdict.apiStats = function()
    throwCountApi = throwCountApi + 1
    error("simulated apiStats throw")
  end
  local okA, resA = pcall(ChestAdvisor._tooltipEvidenceFor, rThrowA, spec)
  check(okA and resA == nil, "B7-06: throw in Verdict.apiStats returns nil without propagating")
  eq(ChestAdvisor._evidenceMemo["jk_b706_api"], false, "B7-06: apiStats throw caches false sentinel")
  eq(throwCountApi, 1, "B7-06: apiStats was invoked once")
  Verdict.apiStats = origApi
  C_Item.GetItemStats = origGetItemStats
end

print(string.format("%d check(s), %d failed", checks, failed))
if failed > 0 then os.exit(1) end
