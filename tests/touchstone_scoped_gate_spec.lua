-- touchstone_scoped_gate_spec.lua — THE SCOPED AC-C GATE AND THE
-- BONUS-ARMOR KEY (v0.3.61-beta; Jeremy's ruling, Dec 5, 2026; the
-- key UNMAPPED again in v0.3.63-beta, Jeremy's ruling the same day).
--
-- THE DEFECTS THIS PINS. The AC-C gates (evaluate 5a/8a, the weapon
-- path's pair) were DEAD in the shipped build: ChestAdvisor.apiStatsOf
-- captured Verdict.apiStats' SECOND return (the named-word set) into
-- the wrapper's `unmapped` field instead of the THIRD (the unverified-
-- key array), so the gates were fed a set whose length is always 0.
-- The Dec 5 measurement (item-shaped corpus, 2,574 cases) priced the
-- repair: the capture alone, gates unscoped, would refuse 69% of
-- pairs; SCOPED — a key refuses only when the profile in force prices
-- the stat it names — it refused 126, all of them the bonus-armor key
-- on the seven Armor-pricing tank lists, 42 of them worn-side slot
-- locks. Jeremy ruled the scoped revival, the disclosure note for the
-- rest ("ignored: Fire Resistance, not verified"), and the bonus-armor
-- mapping that removed the last refusals. THE MAPPING'S FATE: it
-- shipped probe-pending, and the owner's live probe the same evening
-- (a worn item with two armor numbers) read NO such key —
-- C_Item.GetItemStats on this client returns template stats only,
-- enchants entirely excluded, so the bonus armor never reaches the
-- read. Unproven is not confirmed: Jeremy pulled the mapping in
-- v0.3.63, the key is unverified again, and the gate's end state for
-- it is exactly the measured variant-2 behaviour pinned below.
--
-- WHAT THIS PINS:
--   1. apiStats' shape: ITEM_MOD_ARMOR_SHORT is UNVERIFIED again
--      (apiStatWord returns nil for it); it files into the unverified
--      array (third return) beside the resistance keys.
--   2. The tank bonus-armor pair REFUSES, candidate and worn side —
--      the measured variant-2 outcome on the profiles that price
--      Armor (the worn side is the slot lock) — and the same key on
--      a profile that does not price Armor (Ret) JUDGES with the
--      note "ignored: Armor, not verified".
--   3. The Ret resistance pair judges WITH the note, on the reason and
--      on the detail, candidate and worn side alike in shape (the
--      worn-side leg is the measurement's F4 sample).
--   4. A weapon pair notes on the ORDER branch (which never consulted
--      the unmapped list before this cut) — the measurement's W1
--      sample, verbatim.
--   5. The scoped refusal still fires when a profile DOES price the
--      word a key names (a constructed profile pricing Fire
--      Resistance): armour candidate side, armour worn side, and the
--      weapon order branch, each with the exact refusal string; an
--      UNPRICED key on that same profile judges with the note.
--   6. A bare comparator spec (no profile in force) prices nothing:
--      no refusal, the note still discloses.
--   7. THE CAPTURE, on the shipped ChestAdvisor: _apiStatsOf's wrapper
--      carries the unverified-key ARRAY in `unmapped` — not the
--      named-word set the defect fed the gates.
--
-- Run from the repo root:  lua5.1 tests/touchstone_scoped_gate_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

_G.UnitLevel = function() return 60 end
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()

-- The wrapper exactly as the repaired apiStatsOf builds it.
local function wrap(raw)
  if raw == nil then return nil end
  local words, _, unmapped = V.apiStats(raw)
  return { words = words, unmapped = unmapped }
end
local function apiFor(candRaw, wornRaw)
  local c, w = wrap(candRaw), wrap(wornRaw)
  if c == nil and w == nil then return nil end
  return { candidate = c, worn = w }
end

local TOTALS60 = { stats = { Strength = 260, Agility = 220, Stamina = 280,
  Intellect = 200, Spirit = 180, Armor = 4000, Defense = 400, Crit = 200,
  MP5 = 60, Hit = 120, Haste = 120, ExpertiseRating = 120, AttackPower = 700,
  Block = 120, Dodge = 120, Parry = 120 }, bonusHealing = 300,
  bonusDamage = 150, level = 60 }

local CAND_CHEST = { "Cand Hauberk", "Chest  Mail", "150 Armor",
  "+16 Strength", "+10 Stamina" }
local WORN_CHEST = { "Worn Hauberk", "Chest  Mail", "150 Armor",
  "+12 Strength", "+10 Stamina" }
local CAND_RAW = { RESISTANCE0_NAME = 150, ITEM_MOD_STRENGTH_SHORT = 16,
  ITEM_MOD_STAMINA_SHORT = 10 }
local WORN_RAW = { RESISTANCE0_NAME = 150, ITEM_MOD_STRENGTH_SHORT = 12,
  ITEM_MOD_STAMINA_SHORT = 10 }
local CAND_SWORD = { "Cand Sword", "Two-Hand  Sword",
  "60 - 90 Damage  Speed 3.00", "(25.0 damage per second)",
  "+16 Strength", "+10 Stamina" }
local WORN_SWORD = { "Worn Sword", "Two-Hand  Sword",
  "50 - 80 Damage  Speed 3.00", "(21.7 damage per second)",
  "+12 Strength", "+10 Stamina" }
local CAND_SWORD_RAW = { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 25.0,
  ITEM_MOD_STRENGTH_SHORT = 16, ITEM_MOD_STAMINA_SHORT = 10 }
local WORN_SWORD_RAW = { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 21.7,
  ITEM_MOD_STRENGTH_SHORT = 12, ITEM_MOD_STAMINA_SHORT = 10 }

local function copy(t) local o = {} for k, v in pairs(t) do o[k] = v end return o end

-- ── 1. apiStats' shape ──────────────────────────────────────────────
do
  local words, named, unmapped = V.apiStats({
    RESISTANCE0_NAME = 100, ITEM_MOD_INTELLECT_SHORT = 12,
    ITEM_MOD_ARMOR_SHORT = 40, RESISTANCE2_NAME = 15 })
  check(words.Armor == 100, "RESISTANCE0 still reads as Armor")
  check(words.Intellect == 12, "ITEM_MOD_INTELLECT_SHORT still reads")
  check(V.apiStatWord("ITEM_MOD_ARMOR_SHORT") == nil,
    "ITEM_MOD_ARMOR_SHORT is unverified again (apiStatWord returns nil; "
    .. "the v0.3.63 unmapping)")
  check(words.BonusArmor == nil,
    "no BonusArmor word is read from the armor key")
  check(type(named) == "table" and named.BonusArmor == nil,
    "the named set (return 2) does not carry BonusArmor from this key")
  check(type(unmapped) == "table" and #unmapped == 2
    and unmapped[1] == "ITEM_MOD_ARMOR_SHORT"
    and unmapped[2] == "RESISTANCE2_NAME",
    "the unverified array (return 3) carries the armor key and the "
    .. "resistance key")
end

-- ── 2. The tank bonus-armor pair refuses (variant-2 end state) ──────
do
  local spec = { class = "PALADIN", weightsKey = "prot", level = 60,
    context = "dungeon", clientRole = "DAMAGER" }
  local cr = copy(CAND_RAW); cr.ITEM_MOD_ARMOR_SHORT = 150
  local v, r = V.evaluate({ canUse = true, line = CAND_CHEST },
    { line = WORN_CHEST }, spec, apiFor(cr, WORN_RAW), "chest", TOTALS60)
  check(v == "UNKNOWN" and r == "cannot classify: ITEM_MOD_ARMOR_SHORT "
    .. "(a client stat key this addon has not verified; on the hovered item)",
    "tank bonus-armor pair refuses on the candidate side (got: "
    .. tostring(r) .. ")")
  local wr = copy(WORN_RAW); wr.ITEM_MOD_ARMOR_SHORT = 150
  local v2, r2 = V.evaluate({ canUse = true, line = CAND_CHEST },
    { line = WORN_CHEST }, spec, apiFor(CAND_RAW, wr), "chest", TOTALS60)
  check(v2 == "UNKNOWN" and r2 == "cannot classify: ITEM_MOD_ARMOR_SHORT "
    .. "(a client stat key this addon has not verified; on the equipped item)",
    "tank bonus-armor pair refuses on the worn side — the slot lock (got: "
    .. tostring(r2) .. ")")
  -- The same key where Armor is not priced: judged, with the note.
  local rspec = { class = "PALADIN", weightsKey = "ret", level = 60,
    context = "dungeon", clientRole = "DAMAGER" }
  local v3, r3, d3 = V.evaluate({ canUse = true, line = CAND_CHEST },
    { line = WORN_CHEST }, rspec, apiFor(cr, WORN_RAW), "chest", TOTALS60)
  check(v3 == "UPGRADE", "Ret bonus-armor pair judges (got " .. tostring(v3) .. ")")
  local RET_CAVEAT = " — Spell Penetration is named, not measured: it is not ranked for Retribution and no price is invented for it."
  check(r3 == "decided by Strength [Retribution]" .. RET_CAVEAT .. " (ignored: Armor, not verified)",
    "Ret pair reason carries the Armor note (got: " .. tostring(r3) .. ")")
  check(type(d3) == "table" and type(d3.unverifiedIgnored) == "table"
    and #d3.unverifiedIgnored == 1 and d3.unverifiedIgnored[1] == "Armor",
    "Ret pair detail carries the Armor label as data")
end

-- ── 3. The Ret resistance pair judges with the note (F4 shape) ──────
do
  local spec = { class = "PALADIN", weightsKey = "ret", level = 60,
    context = "dungeon", clientRole = "DAMAGER" }
  local wr = copy(WORN_RAW); wr.RESISTANCE2_NAME = 15
  -- The worn fixture carries the line the item actually prints
  -- (audit S2-03): before the resistance clause, this line was
  -- unplaceable and the pair refused on it — "cannot classify:
  -- +15 Fire Resistance (on the equipped item)" — before the
  -- scoped gate's disclosure could ever apply. The fixture used
  -- to omit the line, which is why the spec read the disclosure
  -- the live client never produced.
  local WORN_CHEST_RESIST = { "Worn Hauberk", "Chest  Mail", "150 Armor",
    "+12 Strength", "+10 Stamina", "+15 Fire Resistance" }
  local v, r, d = V.evaluate({ canUse = true, line = CAND_CHEST },
    { line = WORN_CHEST_RESIST }, spec, apiFor(CAND_RAW, wr), "chest", TOTALS60)
  check(v == "UPGRADE", "Ret resist pair judges (got " .. tostring(v) .. ")")
  local RET_CAVEAT = " — Spell Penetration is named, not measured: it is not ranked for Retribution and no price is invented for it."
  check(r == "decided by Strength [Retribution]" .. RET_CAVEAT .. " (ignored: Fire Resistance, not verified)",
    "Ret pair reason carries the note (got: " .. tostring(r) .. ")")
  check(type(d) == "table" and type(d.unverifiedIgnored) == "table"
    and #d.unverifiedIgnored == 1 and d.unverifiedIgnored[1] == "Fire Resistance",
    "Ret pair detail carries the ignored label as data")
  -- The same TEXT line on the CANDIDATE side (Ara's review nit on
  -- group 8): the leg above drives the worn side's printed line;
  -- the candidate side was previously driven only as an api key
  -- (§5). The parse is side-agnostic — this leg pins it.
  local cr = copy(CAND_RAW); cr.RESISTANCE2_NAME = 15
  local CAND_CHEST_RESIST = { "Cand Hauberk", "Chest  Mail", "150 Armor",
    "+16 Strength", "+10 Stamina", "+15 Fire Resistance" }
  local v2, r2, d2 = V.evaluate({ canUse = true, line = CAND_CHEST_RESIST },
    { line = WORN_CHEST }, spec, apiFor(cr, WORN_RAW), "chest", TOTALS60)
  check(v2 == "UPGRADE",
    "Ret resist pair judges with the line on the candidate (got "
    .. tostring(v2) .. ")")
  check(r2 == "decided by Strength [Retribution]" .. RET_CAVEAT .. " (ignored: Fire Resistance, not verified)",
    "candidate-side reason carries the note (got: " .. tostring(r2) .. ")")
  check(type(d2) == "table" and type(d2.unverifiedIgnored) == "table"
    and #d2.unverifiedIgnored == 1 and d2.unverifiedIgnored[1] == "Fire Resistance",
    "candidate-side detail carries the ignored label as data")
end

-- ── 4. The weapon pair notes on the order branch (W1 shape) ─────────
do
  local spec = { class = "PALADIN", weightsKey = "ret", level = 60,
    context = "dungeon", clientRole = "DAMAGER" }
  local cr = copy(CAND_SWORD_RAW); cr.RESISTANCE2_NAME = 15
  local v, r, d = V.compareWeapon(CAND_SWORD, WORN_SWORD, true, spec, true,
    apiFor(cr, WORN_SWORD_RAW), nil, TOTALS60)
  check(v == "UPGRADE", "weapon resist pair judges (got " .. tostring(v) .. ")")
  local RET_CAVEAT = " — Spell Penetration is named, not measured: it is not ranked for Retribution and no price is invented for it."
  check(r == "decided by Weapon DPS [Retribution]" .. RET_CAVEAT .. " (ignored: Fire Resistance, not verified)",
    "weapon pair reason carries the note from the order branch (got: " .. tostring(r) .. ")")
  check(type(d) == "table" and type(d.unverifiedIgnored) == "table"
    and d.unverifiedIgnored[1] == "Fire Resistance",
    "weapon pair detail carries the ignored label as data")
end

-- ── 5. The scoped refusal, on a profile that prices the word ────────
do
  V.WEIGHTS.PALADIN.testfire = {
    name = "Test Fire", kind = "order",
    tiers = {
      { name = "Fire Resistance", stats = { "FireResistance" } },
      { name = "Intellect", stats = { "Intellect" } },
    },
  }
  local spec = { class = "PALADIN", weightsKey = "testfire", level = 60,
    context = "dungeon", clientRole = "DAMAGER" }
  local cr = copy(CAND_RAW); cr.RESISTANCE2_NAME = 15
  local v1, r1 = V.evaluate({ canUse = true, line = CAND_CHEST },
    { line = WORN_CHEST }, spec, apiFor(cr, WORN_RAW), "chest", TOTALS60)
  check(v1 == "UNKNOWN" and r1 == "cannot classify: RESISTANCE2_NAME "
    .. "(a client stat key this addon has not verified; on the hovered item)",
    "priced key refuses on the armour candidate side (got: " .. tostring(r1) .. ")")
  local wr = copy(WORN_RAW); wr.RESISTANCE2_NAME = 15
  local v2, r2 = V.evaluate({ canUse = true, line = CAND_CHEST },
    { line = WORN_CHEST }, spec, apiFor(CAND_RAW, wr), "chest", TOTALS60)
  check(v2 == "UNKNOWN" and r2 == "cannot classify: RESISTANCE2_NAME "
    .. "(a client stat key this addon has not verified; on the equipped item)",
    "priced key refuses on the armour worn side (got: " .. tostring(r2) .. ")")
  local sr = copy(CAND_SWORD_RAW); sr.RESISTANCE2_NAME = 15
  local v3, r3 = V.compareWeapon(CAND_SWORD, WORN_SWORD, true, spec, true,
    apiFor(sr, WORN_SWORD_RAW), nil, TOTALS60)
  check(v3 == "UNKNOWN" and r3 == "cannot classify: RESISTANCE2_NAME "
    .. "(a client stat key this addon has not verified; on the hovered item)",
    "priced key refuses on the weapon order branch (got: " .. tostring(r3) .. ")")
  local fr = copy(CAND_RAW); fr.RESISTANCE4_NAME = 15
  local v4, r4 = V.evaluate({ canUse = true, line = CAND_CHEST },
    { line = WORN_CHEST }, spec, apiFor(fr, WORN_RAW), "chest", TOTALS60)
  check(v4 ~= "UNKNOWN" and type(r4) == "string"
    and r4:sub(-#" (ignored: Frost Resistance, not verified)")
      == " (ignored: Frost Resistance, not verified)",
    "unpriced key on a pricing profile judges with the note (got: " .. tostring(r4) .. ")")
  V.WEIGHTS.PALADIN.testfire = nil
end

-- ── 6. A bare comparator spec prices nothing ────────────────────────
-- With no profile in force, nothing is priced, so the AC-C gate itself
-- must not refuse: the pair still ends UNKNOWN, but for the engine's
-- own no-weights reason — never the cannot-classify one.
do
  local cr = copy(CAND_RAW); cr.RESISTANCE2_NAME = 15
  local v, r = V.evaluate({ canUse = true, line = CAND_CHEST },
    { line = WORN_CHEST }, { order = { "Strength", "Stamina" } },
    apiFor(cr, WORN_RAW), "chest", nil)
  check(v == "UNKNOWN" and type(r) == "string"
    and r:find("cannot classify", 1, true) == nil,
    "bare spec is not refused by the gate (got: " .. tostring(r) .. ")")
  check(type(r) == "string"
    and r:find("no stat weights", 1, true) ~= nil,
    "bare spec ends on the no-weights reason (got: " .. tostring(r) .. ")")
end

-- ── 7. THE CAPTURE, on the shipped ChestAdvisor ─────────────────────
do
  local C = dofile(root .. "/tests/support/wowclient.lua")
  C.Install({ width = 1920, height = 1080 })
  tinsert = table.insert
  tremove = table.remove
  wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
  MightiePackDB = { modules = {} }
  StatForgeDB = { ui = { scale = 1 }, firstUse = false }
  ChestAdvisorDB = { gearFor = "auto", context = "dungeon", role = {} }
  local pkg = { PackVersion = function() return "0.5.0" end }
  _G.MightiePack = pkg
  InCombatLockdown = function() return false end
  UnitAffectingCombat = function() return false end
  TooltipDataProcessor = { AddTooltipPostCall = function() end }
  Enum = { TooltipDataType = { Item = 0 } }
  CreateColor = function(r, g, b)
    return { GetRGB = function() return r, g, b end }
  end
  function GetInventoryItemID() return nil end
  function UnitClass(unit) if unit == "player" then return "Paladin", "PALADIN", 2 end end
  function UnitLevel(unit) if unit == "player" then return 40 end end
  function UnitName(unit) if unit == "player" then return "Fixturechar" end end
  C_Item = {
    GetItemInfoInstant = function(id)
      return id, "Item " .. tostring(id), nil, "INVTYPE_CHEST", 0, 14, 4
    end,
    GetItemInfo = function() return nil end,
    GetItemStats = function()
      return { RESISTANCE0_NAME = 100, ITEM_MOD_INTELLECT_SHORT = 12,
        RESISTANCE2_NAME = 15 }
    end,
  }
  C_PlayerInfo = { CanUseItem = function() return true end }
  C_TooltipInfo = { GetHyperlink = function() return nil end }
  local function loadFile(name)
    local chunk, err = loadfile(TOUCH .. name)
    check(chunk ~= nil, "loadfile " .. name .. ": " .. tostring(err))
    if not chunk then return end
    local ok, e = pcall(chunk, "MightiePack", pkg)
    check(ok, "load " .. name .. ": " .. tostring(e))
  end
  for _, name in ipairs({
    "Bootstrap.lua", "Constants.lua", "Weights.lua", "UI.lua",
    "UpgradesTab.lua", "LogTab.lua",
    "ChestAdvisor/Marks.lua", "ChestAdvisor/Verdict.lua",
    "ChestAdvisor/StatOrders.lua",
    "ChestAdvisor/Arbitration.lua", "ChestAdvisor/ChestAdvisor.lua",
    "GearAPI.lua",
  }) do loadFile(name) end
  local CA = _G.ChestAdvisor
  check(type(CA) == "table" and type(CA._apiStatsOf) == "function",
    "ChestAdvisor loads and exposes the capture hook")
  if type(CA) == "table" and type(CA._apiStatsOf) == "function" then
    local w = CA._apiStatsOf("item:4242")
    check(type(w) == "table" and type(w.words) == "table"
      and w.words.Armor == 100 and w.words.Intellect == 12,
      "the wrapper carries the mapped words")
    check(type(w) == "table" and type(w.unmapped) == "table"
      and #w.unmapped == 1 and w.unmapped[1] == "RESISTANCE2_NAME",
      "the wrapper's unmapped is the unverified-key ARRAY (the capture, repaired)")
    check(type(w) == "table" and type(w.unmapped) == "table"
      and w.unmapped.Intellect == nil,
      "the wrapper's unmapped is NOT the named-word set (the defect's shape)")
  end
end

-- ── 9. The resistance clause's shapes (S2-03) ───────────────────────
-- The clause that makes §3's real shape possible, driven at the
-- parser: each school line places as its KNOWN, unpriced word;
-- "All Resistances" fans out to all six at the same value; the
-- Equip: form places the same way; and a spelling the allowlist
-- does not carry still refuses, fail-closed.
do
  local schools = {
    { "Holy", "HolyResistance" }, { "Fire", "FireResistance" },
    { "Nature", "NatureResistance" }, { "Frost", "FrostResistance" },
    { "Shadow", "ShadowResistance" }, { "Arcane", "ArcaneResistance" },
  }
  for _, pair in ipairs(schools) do
    local st, unk = V.statTable({ "Item", "+15 " .. pair[1] .. " Resistance" })
    check(type(st) == "table" and st[pair[2]] == 15 and unk == nil,
      "9: '+15 " .. pair[1] .. " Resistance' places as " .. pair[2]
      .. " (got " .. tostring(type(st) == "table" and st[pair[2]] or nil)
      .. ", unknown " .. tostring(unk) .. ")")
  end
  local stAll, unkAll = V.statTable({ "Item", "+5 All Resistances" })
  check(unkAll == nil, "9: '+5 All Resistances' places (unknown "
    .. tostring(unkAll) .. ")")
  for _, pair in ipairs(schools) do
    check(type(stAll) == "table" and stAll[pair[2]] == 5,
      "9: 'All Resistances' carries 5 to " .. pair[2])
  end
  local stEq = V.statTable({ "Item", "Equip: +7 Fire Resistance" })
  check(type(stEq) == "table" and stEq.FireResistance == 7,
    "9: the Equip: form places as Fire Resistance")
  local stBad, unkBad = V.statTable({ "Item", "+15 Frost Resist" })
  check(type(stBad) == "table" and stBad.FrostResistance == nil,
    "9: the near-miss spelling places nothing")
  check(unkBad ~= nil and tostring(unkBad):find("Frost Resist", 1, true) ~= nil,
    "9: a spelling the allowlist does not carry still refuses "
    .. "(unknown " .. tostring(unkBad) .. ")")
  -- Unpriced means unpriced: a resistance-only candidate against a
  -- plain worn item is judged on the lines that are priced — the
  -- resistance contributes nothing and blocks nothing.
  local spec = { class = "PALADIN", weightsKey = "ret", level = 60,
    context = "dungeon", clientRole = "DAMAGER" }
  local v, r = V.evaluate({ canUse = true, line = CAND_CHEST },
    { line = { "Worn Hauberk", "Chest  Mail", "150 Armor",
      "+12 Strength", "+10 Stamina", "+15 Fire Resistance" } },
    spec, apiFor(CAND_RAW, WORN_RAW), "chest", TOTALS60)
  check(v == "UPGRADE", "9: the resistance line neither prices nor "
    .. "blocks (got " .. tostring(v) .. ": " .. tostring(r) .. ")")
end

io.stdout:write(string.format("scoped gate spec: %d checks, %d failed\n", checks, failed))
os.exit(failed == 0 and 0 or 1)
