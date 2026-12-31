-- touchstone_s2_tank_authority_corpus_spec.lua — verdict core S2 (card
-- t_794d4051), design section 9: THE CORPUS COUNTS for the PR body, and the
-- anchor rows of the S2 verdict.
--
-- The corpus is fixed and named here (no live data): the four S0/S1 L48 pairs
-- x leveling/dungeon/raid, the Iridium/Vanadium ring pair at L47 and at the
-- L49 reference x leveling/dungeon/raid, the constructed coverage pairs at
-- 45-49, and the coverage rows (Expertise, SpellPenetration, low-bracket
-- Spirit, and Intellect/Hit/Crit — the last three are authority answers since
-- S5), a no-move pair — every entry under each of the three postures.
--
-- S5 (card t_01d1eaec): unmeasured tank words no longer block the authority.
-- Spirit / MP5 / Intellect / Hit / Crit are IGNORED AND NAMED, so the L48 real
-- Mantle/Cape fixtures and the Intellect/Hit/Crit coverage rows are authority
-- answers; only the Threat-refused words (ExpertiseRating, SpellPenetration,
-- Spirit L15) and the no-move pair still fall back. The counts printed below
-- moved from 20 priced / 13 fallback per posture to 29 / 4.
--
-- Tail honesty (fix card t_34331b91, Bruce review): a word the THREAT axis
-- prices (Intellect, Hit, Crit) leaves the ignored list, so those answers
-- carry NO tail and ignored = {} / ignoredNote = nil; Spirit and MP5 (Threat
-- zero/refused) stay named. Verdict counts do not move — only clause strings.
--
-- For each entry the spec runs the CONTROL (Verdict.tankAuthority = nil: the
-- pre-S2 ladder) and the AUTHORITY (the shipped answer) and prints:
--   1. pairs: total / priced / fallback, per context and per bracket;
--   2. fallback by cause and by named word;
--   3. moved = ladder token ~= authority token, by transition, with the
--      before/after words and reasons for every moved fixture row;
--   4. posture flips: pairs whose token differs between postures.
-- The owner's S1 live sample (28 then 240 pairs, 2026-12-15 sitting) is prior
-- evidence quoted in the PR body, not re-run here (it is not in this repo).
--
-- MP5 has no tooltip line the parser reads (a "+10 MP5" line comes back as a
-- proc and gate 5 refuses the pair UNKNOWN), so its corpus entry is driven at
-- `TankAuthority.decide` with stat tables; it is reported separately and in
-- the fallback word counts.
--
-- Run from the repo root: lua5.1 tests/touchstone_s2_tank_authority_corpus_spec.lua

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

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })
tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
MightiePackDB = { modules = {} }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
ChestAdvisorDB = { gearFor = "auto", context = "dungeon", role = {}, tooltip = { detail = "full" } }
InCombatLockdown = function() return false end
UnitAffectingCombat = function() return false end
TooltipDataProcessor = { AddTooltipPostCall = function() end }
Enum = { TooltipDataType = { Item = 0 } }
CreateColor = function(r, g, b) return { GetRGB = function() return r, g, b end } end
function GetInventoryItemID() return nil end
function UnitClass(unit) if unit == "player" then return "Paladin", "PALADIN", 2 end end
function UnitLevel(unit) if unit == "player" then return 48 end end
function UnitName(unit) if unit == "player" then return "Fixturechar" end end
C_Item = { GetItemInfoInstant = function(id) return id, "Item " .. tostring(id), nil, "INVTYPE_SHOULDER", 0, 14, 4 end,
  GetItemInfo = function() return nil end, GetItemStats = function() return {} end }
C_PlayerInfo = { CanUseItem = function() return true end }
C_TooltipInfo = { GetHyperlink = function() return nil end }

local pkg = { PackVersion = function() return "0.5.0" end, Models = {} }
_G.MightiePack = pkg
local function loadFile(path, label)
  local chunk, err = loadfile(path)
  check(chunk ~= nil, "loadfile " .. label .. ": " .. tostring(err))
  if chunk then
    local ok, e = pcall(chunk, "MightiePack", pkg)
    check(ok, "load " .. label .. ": " .. tostring(e))
  end
end
for _, name in ipairs({
  "Bootstrap.lua", "Constants.lua", "Weights.lua", "UI.lua",
  "UpgradesTab.lua", "LogTab.lua",
  "ChestAdvisor/Marks.lua", "ChestAdvisor/Verdict.lua",
  "ChestAdvisor/StatOrders.lua", "ChestAdvisor/Arbitration.lua",
  "ChestAdvisor/ChestAdvisor.lua", "GearAPI.lua",
}) do loadFile(TOUCH .. name, name) end
loadFile(MODELS .. "Tank.lua", "Tank.lua")
loadFile(MODELS .. "Threat.lua", "Threat.lua")
loadFile(MODELS .. "TankAuthority.lua", "TankAuthority.lua")
local CA = _G.ChestAdvisor
if type(CA) == "table" and type(CA.Enable) == "function" then pcall(CA.Enable) end
local V = _G.Verdict
local TA = pkg.Models and pkg.Models.TankAuthority
check(type(CA) == "table" and type(V) == "table" and type(TA) == "table",
  "the shipped stack + the Tank authority load")
if type(V) ~= "table" or type(TA) ~= "table" then
  print(("touchstone_s2_tank_authority_corpus_spec: %d checks, %d failed (cannot continue)")
    :format(checks, failed))
  os.exit(1)
end

-- ── Fixtures ────────────────────────────────────────────────────────────────
local function totalsAt(lv)
  local rr = lv / 47
  return { level = lv, pool = 0, regenCasting = 0, crit = 5, haste = 0,
    hpPerStamina = 15, bonusHealing = 200, bonusDamage = 159,
    stats = { Strength = 170, Agility = 75, Stamina = 190, Intellect = 130,
      Spirit = 95, Armor = 3100 },
    tank = { hpMax = 15 * 190 * rr, armor = 3100 * rr, defense = 5 * lv,
      dodge = 75 * rr / (20 * lv / 60), parry = 5, blockChance = 5,
      blockValue = 0.9 * lv, hpPerStamina = 15, level = lv } }
end
local function bracketFor(level)
  local B = { { 9, "1-9" }, { 14, "10-14" }, { 19, "15-19" }, { 24, "20-24" },
    { 29, "25-29" }, { 34, "30-34" }, { 39, "35-39" }, { 44, "40-44" },
    { 49, "45-49" }, { 54, "50-54" }, { 59, "55-59" }, { 60, "60" } }
  for _, b in ipairs(B) do if level <= b[1] then return b[2] end end
  return "60"
end
local function specFor(ctx, lv, posture)
  return { class = "PALADIN", weightsKey = "prot", level = lv or 48, context = ctx or "dungeon",
    role = "spell", clientRole = "TANK", profileSource = "talents",
    talentTree = "Protection", order = V.classRoleOrder("PALADIN", "spell"),
    tankPosture = posture }
end

local KHAN = { "Khan's Mantle", "Soulbound", "Shoulder", "Leather", "194 Armor", "+12 Agility", "Durability 50 / 50" }
local PADS = { "Berylline Pads", "Soulbound", "Shoulder", "Cloth", "39 Armor", "+5 Stamina", "+10 Intellect",
  "Equip: Increases damage and healing done by magical spells and effects by up to 7.", "Durability 48 / 50" }
local CAPE = { "Darktide Cape", "Soulbound", "Back", "28 Armor", "+6 Agility", "+7 Stamina" }
local CLOAK = { "Wild Leather Cloak of the Physician", "Soulbound", "Back", "33 Armor", "+9 Stamina", "+5 Intellect",
  "Equip: Increases healing done by up to 8 and damage done by up to 3 for all magical spells and effects.",
  "Requires Level 45" }
local PURE_KHAN = { "Khan's Mantle (pure tank words)", "Soulbound", "Shoulder", "Leather", "194 Armor", "+12 Agility" }
local PURE_PADS = { "Berylline Pads (pure tank words)", "Soulbound", "Shoulder", "39 Armor", "+5 Stamina" }
local PURE_CAPE = { "Darktide Cape (pure tank words)", "Soulbound", "Back", "28 Armor", "+6 Agility", "+7 Stamina" }
local PURE_CLOAK = { "Wild Leather Cloak (pure tank words)", "Soulbound", "Back", "33 Armor", "+9 Stamina" }
local RING = { "Iridium Circle of the Bandit", "Binds when equipped", "Finger", "+3 Agility", "+7 Stamina",
  "Equip: +8 Attack Power.", "Requires Level 38" }
local VANA = { "Vanadium Loop of the Knight", "Soulbound", "Finger", "+5 Strength", "+9 Stamina",
  "Equip: Increases damage and healing done by magical spells and effects by up to 4.", "Requires Level 46" }

local STA15 = { "Test Shoulder A", "Plate", "400 Armor", "+15 Stamina" }
local STA5  = { "Test Shoulder B", "Plate", "400 Armor", "+5 Stamina" }
local STA10 = { "Test Shoulder S10", "Plate", "400 Armor", "+10 Stamina" }
local SP20  = { "Test Shoulder C", "Plate", "400 Armor",
  "Equip: Increases damage and healing done by magical spells and effects by up to 20." }
local SP5   = { "Test Shoulder SP5", "Plate", "400 Armor",
  "Equip: Increases damage and healing done by magical spells and effects by up to 5." }
local SP40  = { "Test Shoulder SP40", "Plate", "400 Armor",
  "Equip: Increases damage and healing done by magical spells and effects by up to 40." }
local STR1  = { "Test Shoulder D", "Plate", "400 Armor", "+1 Strength" }
local HEAL83 = { "Test Shoulder Heal", "Plate", "400 Armor",
  "Equip: Increases healing done by up to 8 and damage done by up to 3 for all magical spells and effects." }
local BCR   = { "Test Shoulder E", "Plate", "400 Armor", "+25 Block Rating" }
local BA150 = { "Test Shoulder BA", "Plate", "400 Armor", "+150 Bonus Armor" }
local PLAIN = { "Test Shoulder Plain", "Plate", "400 Armor" }
local INT5  = { "Test Shoulder Int", "Plate", "400 Armor", "+5 Intellect" }
local HIT10 = { "Test Shoulder Hit", "Plate", "400 Armor", "+10 Hit Rating" }
local CRIT1 = { "Test Shoulder Crit", "Plate", "400 Armor",
  "Equip: Improves your chance to get a critical strike by 1%." }
local EXP5  = { "Test Shoulder Exp", "Plate", "400 Armor", "+5 Expertise Rating" }
local PEN5  = { "Test Shoulder Pen", "Plate", "400 Armor", "+5 Spell Penetration" }
local SAME5 = { "Test Shoulder Same", "Plate", "400 Armor", "+5 Stamina" }
local SPI5_15 = { "Test Shoulder SPI15", "Plate", "100 Armor", "+5 Spirit" }
local PLAIN_15 = { "Test Shoulder P15", "Plate", "100 Armor" }

-- ── The corpus ──────────────────────────────────────────────────────────────
local CORPUS = {}
local function add(e) e.id = #CORPUS + 1; CORPUS[#CORPUS + 1] = e; return e end
for _, ctx in ipairs({ "leveling", "dungeon", "raid" }) do
  add({ label = "L48 Mantle real", cand = KHAN, eq = PADS, ctx = ctx, lv = 48, slot = "Shoulder" })
  add({ label = "L48 Cape real", cand = CAPE, eq = CLOAK, ctx = ctx, lv = 48, slot = "Back" })
  add({ label = "L48 Mantle pure-tank", cand = PURE_KHAN, eq = PURE_PADS, ctx = ctx, lv = 48, slot = "Shoulder" })
  add({ label = "L48 Cape pure-tank", cand = PURE_CAPE, eq = PURE_CLOAK, ctx = ctx, lv = 48, slot = "Back" })
  add({ label = "Ring L47", cand = RING, eq = VANA, ctx = ctx, lv = 47, slot = "Finger" })
  add({ label = "Ring L49", cand = RING, eq = VANA, ctx = ctx, lv = 49, slot = "Finger" })
end
add({ label = "sPos+tPos (Sta+SP vs Sta+SP)", cand = { "P", "Plate", "400 Armor", "+15 Stamina",
  "Equip: Increases damage and healing done by magical spells and effects by up to 20." },
  eq = { "Q", "Plate", "400 Armor", "+5 Stamina",
  "Equip: Increases damage and healing done by magical spells and effects by up to 5." },
  ctx = "dungeon", lv = 48, slot = "Shoulder" })
add({ label = "sPos+tNeu (Stamina only)", cand = STA15, eq = STA5, ctx = "dungeon", lv = 48, slot = "Shoulder" })
add({ label = "sPos+tNeg (Sta vs SP: Balanced veto)", cand = STA15, eq = SP20, ctx = "dungeon", lv = 48, slot = "Shoulder" })
add({ label = "sNeu+tPos (SP vs Str: Threat-first promo only)", cand = SP20, eq = STR1, ctx = "dungeon", lv = 48, slot = "Shoulder" })
add({ label = "sNeg+tPos (SP vs Sta)", cand = SP20, eq = STA10, ctx = "dungeon", lv = 48, slot = "Shoulder" })
add({ label = "BonusArmor only", cand = BA150, eq = PLAIN, ctx = "dungeon", lv = 48, slot = "Shoulder" })
add({ label = "BlockChance pair", cand = BCR, eq = STR1, ctx = "dungeon", lv = 48, slot = "Shoulder" })
add({ label = "SpellPower/Healing pair (AM1 SoF)", cand = SP40, eq = STR1, ctx = "dungeon", lv = 48, slot = "Shoulder" })
add({ label = "fallback: Intellect", cand = INT5, eq = PLAIN, ctx = "dungeon", lv = 48, slot = "Shoulder" })
add({ label = "fallback: Hit", cand = HIT10, eq = PLAIN, ctx = "dungeon", lv = 48, slot = "Shoulder" })
add({ label = "fallback: Crit", cand = CRIT1, eq = PLAIN, ctx = "dungeon", lv = 48, slot = "Shoulder" })
add({ label = "fallback: Expertise", cand = EXP5, eq = PLAIN, ctx = "dungeon", lv = 48, slot = "Shoulder" })
add({ label = "fallback: SpellPenetration", cand = PEN5, eq = PLAIN, ctx = "dungeon", lv = 48, slot = "Shoulder" })
add({ label = "fallback: Spirit L15", cand = SPI5_15, eq = PLAIN_15, ctx = "dungeon", lv = 15, slot = "Shoulder" })
add({ label = "no-move pair", cand = SAME5, eq = SAME5, ctx = "dungeon", lv = 48, slot = "Shoulder" })

local POSTURES = { "survival-first", "balanced", "threat-first" }

-- ── Run every entry under every posture ─────────────────────────────────────
local function runPair(entry, posture)
  local spec = specFor(entry.ctx, entry.lv, posture)
  local tot = totalsAt(entry.lv)
  local saved = V.tankAuthority
  V.tankAuthority = nil
  local bv, br, bd = V.evaluate(entry.cand, entry.eq, spec, nil, entry.slot, tot)
  V.tankAuthority = saved
  local av, ar, ad = V.evaluate(entry.cand, entry.eq, spec, nil, entry.slot, tot)
  local priced = type(ad) == "table" and type(ad.tankAuthority) == "table"
  local fb = type(ad) == "table" and ad.tankFallback or nil
  return {
    before = bv, beforeReason = br,
    token = av, reason = ar,
    detail = type(ad) == "table" and ad or nil,
    priced = priced, fb = fb,
    bracket = bracketFor(entry.lv), ctx = entry.ctx, lv = entry.lv,
  }
end

local results = {}
for _, posture in ipairs(POSTURES) do
  results[posture] = {}
  for _, entry in ipairs(CORPUS) do
    results[posture][entry.id] = runPair(entry, posture)
  end
end

-- The MP5 entry has no tooltip line on this parser (gate 5 reads "+10 MP5" as
-- a proc): drive it at decide with stat tables and report it separately.
local mp5Spec = specFor("dungeon", 15, "balanced")
local mTok, mClause, mDetail, mFb = TA.decide({ MP5 = 5 }, {}, mp5Spec, totalsAt(15), "Shoulder")
check(mTok == nil and type(mFb) == "table" and mFb.cause == "moves_unpriced"
    and mFb.word == "MP5" and mFb.suffix == true and mFb.axis == "threat"
    and type(mFb.ignored) == "table" and #mFb.ignored == 1 and mFb.ignored[1] == "MP5",
  "MP5 (decide-level, L15): fallback moves_unpriced naming MP5 on the threat axis, ignored {MP5} (got "
    .. tostring(mFb and mFb.cause) .. "/" .. tostring(mFb and mFb.word)
    .. "/axis " .. tostring(mFb and mFb.axis) .. ")")
-- S5: at L48 MP5 is inside the 20-24 bracket's zero column — the authority
-- answers with the tail.
do
  local tok45, clause45 = TA.decide({ MP5 = 5 }, {}, specFor("dungeon", 48, "balanced"), totalsAt(48), "Shoulder")
  check(tok45 == "NOT_UPGRADE"
      and clause45 == "about even (survival +0.0% · threat +0.0%) (MP5 not measured for tanks)",
    "MP5 (decide-level, L48): the authority answers with the tail (got " .. tostring(tok45) .. " | " .. tostring(clause45) .. ")")
end

-- ── 1. Pairs: total / priced / fallback, per context and per bracket ────────
local function tally(posture)
  local t = { total = 0, priced = 0, fallback = 0, byCtx = {}, byBracket = {},
    fbCause = {}, fbWord = {}, transitions = {}, moved = {} }
  local function bump(map, key)
    map[key] = (map[key] or 0) + 1
  end
  for _, entry in ipairs(CORPUS) do
    local r = results[posture][entry.id]
    t.total = t.total + 1
    local c = t.byCtx[r.ctx] or { total = 0, priced = 0, fallback = 0 }
    local b = t.byBracket[r.bracket] or { total = 0, priced = 0, fallback = 0 }
    c.total = c.total + 1
    b.total = b.total + 1
    if r.priced then
      t.priced = t.priced + 1
      c.priced = c.priced + 1
      b.priced = b.priced + 1
      if r.token ~= r.before then
        local tr = tostring(r.before) .. "->" .. tostring(r.token)
        bump(t.transitions, tr)
        t.moved[#t.moved + 1] = { entry = entry, r = r, tr = tr }
      end
    else
      t.fallback = t.fallback + 1
      c.fallback = c.fallback + 1
      b.fallback = b.fallback + 1
      local cause = (r.fb and r.fb.cause) or "unknown"
      bump(t.fbCause, cause)
      local word = (r.fb and r.fb.word) or "none"
      bump(t.fbWord, cause .. " " .. tostring(word))
    end
    t.byCtx[r.ctx] = c
    t.byBracket[r.bracket] = b
  end
  return t
end

local tallies = {}
for _, posture in ipairs(POSTURES) do tallies[posture] = tally(posture) end

print("")
print("== S2 TANK AUTHORITY CORPUS (Lua 5.1; " .. #CORPUS .. " evaluate-level fixtures x 3 postures, + 1 decide-level MP5) ==")
for _, posture in ipairs(POSTURES) do
  local t = tallies[posture]
  print(("-- posture %s: pairs %d, priced %d, fallback %d"):format(posture, t.total, t.priced, t.fallback))
  for _, ctx in ipairs({ "leveling", "dungeon", "raid" }) do
    local c = t.byCtx[ctx]
    if c then print(("   context %-8s total %d  priced %d  fallback %d"):format(ctx, c.total, c.priced, c.fallback)) end
  end
  for _, br in ipairs({ "15-19", "45-49" }) do
    local b = t.byBracket[br]
    if b then print(("   bracket %-6s total %d  priced %d  fallback %d"):format(br, b.total, b.priced, b.fallback)) end
  end
end
-- The MP5 decide-level entry, counted in the balanced fallback words only.
local mp5Key = "moves_unpriced MP5"
print("-- fallback by cause and word (balanced; + 1 decide-level MP5 -> moves_unpriced mp5):")
local bt = tallies.balanced
local causes, words = {}, {}
for k, n in pairs(bt.fbCause) do causes[#causes + 1] = k end
table.sort(causes)
for _, k in ipairs(causes) do print(("   cause %-16s %d"):format(k, bt.fbCause[k])) end
local wk = {}
for k, n in pairs(bt.fbWord) do wk[#wk + 1] = k end
wk[#wk + 1] = mp5Key
table.sort(wk)
for _, k in ipairs(wk) do
  local n = bt.fbWord[k] or 0
  if k == mp5Key then n = n + 1 end
  print(("   word  %-28s %d"):format(k, n))
end
print("-- moved transitions (balanced):")
local trk = {}
for k in pairs(bt.transitions) do trk[#trk + 1] = k end
table.sort(trk)
for _, k in ipairs(trk) do print(("   %-24s %d"):format(k, bt.transitions[k])) end
print("-- moved fixtures in detail (balanced; BEFORE = ladder, AFTER = authority):")
table.sort(bt.moved, function(a, b) return a.entry.id < b.entry.id end)
for _, m in ipairs(bt.moved) do
  print(("   [%s | %s | bracket %s | L%d] %s"):format(m.r.before, m.r.token, m.r.bracket, m.entry.lv, m.entry.label))
  print(("      BEFORE %s | %s"):format(tostring(m.r.before), tostring(m.r.beforeReason)))
  print(("      AFTER  %s | %s"):format(tostring(m.r.token), tostring(m.r.reason)))
end
print("-- posture flips (token differs between postures):")
local function flips(a, b)
  local n, names = 0, {}
  for _, entry in ipairs(CORPUS) do
    local ra, rb = results[a][entry.id], results[b][entry.id]
    if ra.token ~= rb.token then n = n + 1; names[#names + 1] = entry.label end
  end
  return n, names
end
for _, pair in ipairs({ { "survival-first", "balanced" }, { "balanced", "threat-first" },
  { "survival-first", "threat-first" } }) do
  local n, names = flips(pair[1], pair[2])
  print(("   %s vs %s: %d (%s)"):format(pair[1], pair[2], n, table.concat(names, "; ")))
end
print("")

-- ── Assertions on the corpus ────────────────────────────────────────────────
do
  -- Every priced token is one of the two words (never TRADE_OFF), and every
  -- moved expectation is an authority-priced pair (AC11).
  for _, posture in ipairs(POSTURES) do
    for _, entry in ipairs(CORPUS) do
      local r = results[posture][entry.id]
      if r.priced then
        check(r.token == "UPGRADE" or r.token == "NOT_UPGRADE",
          posture .. " '" .. entry.label .. "': priced token is one of the two words (got " .. tostring(r.token) .. ")")
      else
        check(r.token == r.before,
          posture .. " '" .. entry.label .. "': a fallback pair keeps the ladder token ("
            .. tostring(r.token) .. " vs " .. tostring(r.before) .. ")")
      end
    end
  end

  local function res(label, posture, ctx)
    for _, entry in ipairs(CORPUS) do
      if entry.label == label and (ctx == nil or entry.ctx == ctx) then
        return results[posture or "balanced"][entry.id], entry
      end
    end
    error("no corpus entry " .. label .. " / " .. tostring(ctx))
  end

  -- Anchor 1: the ring pair moves TRADE_OFF -> NOT_UPGRADE in every context,
  -- at L47 and at the L49 reference, with the net-loss clause.
  local ringCount = 0
  for _, posture in ipairs(POSTURES) do
    for _, entry in ipairs(CORPUS) do
      if entry.label == "Ring L47" or entry.label == "Ring L49" then
        local r = results[posture][entry.id]
        ringCount = ringCount + 1
        check(r.before == "TRADE_OFF" and r.token == "NOT_UPGRADE",
          posture .. " " .. entry.label .. " [" .. entry.ctx .. "]: TRADE_OFF -> NOT_UPGRADE (got "
            .. tostring(r.before) .. " -> " .. tostring(r.token) .. ")")
        check(type(r.reason) == "string" and r.reason:find("^net loss %(survival "), 
          posture .. " " .. entry.label .. " [" .. entry.ctx .. "]: the net-loss clause (got " .. tostring(r.reason) .. ")")
        check(type(r.detail) == "table" and r.detail.arbitration == nil,
          posture .. " " .. entry.label .. ": no arbitration table on the authority's answer")
      end
    end
  end
  check(ringCount == 18, "the ring anchors covered 6 fixtures x 3 postures (got " .. ringCount .. ")")

  -- Anchor 2 (S5, card t_01d1eaec; tail honesty t_34331b91): the L48
  -- real-tooltip pairs ANSWER on the Tank authority; their only unmeasured
  -- word is Intellect, which Threat prices, so the clause carries NO tail; the
  -- ladder tokens they kept before S5 (TRADE_OFF / UPGRADE) moved to
  -- NOT_UPGRADE in every context and posture.
  -- B3-08 + C1-9 re-pin (RF 1.80x all threat + Shieldsworn 6s HS + free HS proc).
  local MOVED = {
    ["L48 Mantle real"] = {
      leveling = "net loss (survival -0.0% · damage/threat -0.3%)",
      dungeon = "net loss (survival +0.0% · threat -0.3%)",
      raid = "net loss (survival +0.1% · threat -0.3%)",
    },
    ["L48 Cape real"] = {
      leveling = "net loss (survival -0.8% · damage/threat -0.1%)",
      dungeon = "net loss (survival -0.7% · threat -0.1%)",
      raid = "net loss (survival -0.7% · threat -0.1%)",
    },
  }
  local anchorCount = 0
  for _, posture in ipairs(POSTURES) do
    for _, entry in ipairs(CORPUS) do
      local want = MOVED[entry.label] and MOVED[entry.label][entry.ctx]
      if want then
        local r = results[posture][entry.id]
        anchorCount = anchorCount + 1
        check(r.priced == true and r.fb == nil,
          posture .. " " .. entry.label .. " [" .. entry.ctx .. "]: the authority answered, no tankFallback")
        check(r.token == "NOT_UPGRADE" and r.reason == want,
          posture .. " " .. entry.label .. " [" .. entry.ctx .. "]: NOT_UPGRADE | " .. want
            .. " (got " .. tostring(r.token) .. " | " .. tostring(r.reason) .. ")")
        local a = type(r.detail) == "table" and r.detail.tankAuthority
        check(type(a) == "table" and type(a.ignored) == "table" and #a.ignored == 0
            and a.ignoredNote == nil,
          posture .. " " .. entry.label .. " [" .. entry.ctx .. "]: Intellect is threat-priced — ignored {}, ignoredNote nil")
      end
    end
  end
  check(anchorCount == 18, "Anchor 2 covered 2 fixtures x 3 contexts x 3 postures (got " .. anchorCount .. ")")

  -- Anchor 3: pure-tank Mantle raid UPGRADE -> NOT_UPGRADE (about even).
  do
    local r = res("L48 Mantle pure-tank", "balanced", "raid")
    check(r.before == "UPGRADE" and r.token == "NOT_UPGRADE",
      "pure-tank Mantle raid: UPGRADE -> NOT_UPGRADE (got " .. tostring(r.before) .. " -> " .. tostring(r.token) .. ")")
    check(r.reason == "about even (survival +0.1% · threat +0.3%)",
      "pure-tank Mantle raid: the about-even clause (got " .. tostring(r.reason) .. ")")
  end
  -- Anchor 4: pure-tank Cape raid UPGRADE -> NOT_UPGRADE (net loss).
  do
    local r = res("L48 Cape pure-tank", "balanced", "raid")
    check(r.before == "UPGRADE" and r.token == "NOT_UPGRADE",
      "pure-tank Cape raid: UPGRADE -> NOT_UPGRADE (got " .. tostring(r.before) .. " -> " .. tostring(r.token) .. ")")
    -- Phase 1B re-pin (Hammer removal + Holy Strike normalization): threat +0.1%.
    check(r.reason == "net loss (survival -0.7% · threat +0.1%)",
      "pure-tank Cape raid: the net-loss clause (got " .. tostring(r.reason) .. ")")
  end
  -- Anchor 5: the P2 (+20 SpellPower vs +1 Strength) pair flips NOT_UPGRADE
  -- under Balanced to UPGRADE ONLY under Threat-first.
  do
    local entry
    for _, e in ipairs(CORPUS) do if e.label == "sNeu+tPos (SP vs Str: Threat-first promo only)" then entry = e end end
    check(entry ~= nil, "the P2 corpus entry exists")
    if entry then
      local sf, ba, tf = results["survival-first"][entry.id], results["balanced"][entry.id], results["threat-first"][entry.id]
      check(sf.token == "NOT_UPGRADE" and ba.token == "NOT_UPGRADE" and tf.token == "UPGRADE",
        "P2: NOT_UPGRADE under survival-first and Balanced, UPGRADE under Threat-first (got "
          .. sf.token .. "/" .. ba.token .. "/" .. tf.token .. ")")
      -- B3-08 + C1-9 re-pin (RF 1.80x all threat + Shieldsworn 6s HS + free HS proc): threat +1.6%.
      check(tf.reason == "threat +1.6% · survival about even (+0.3%)",
        "P2 Threat-first clause (got " .. tostring(tf.reason) .. ")")
    end
  end
  -- The P1 pair (Stamina vs SpellPower): only Survival-first upgrades it.
  do
    local entry
    for _, e in ipairs(CORPUS) do if e.label == "sPos+tNeg (Sta vs SP: Balanced veto)" then entry = e end end
    if entry then
      local sf, ba, tf = results["survival-first"][entry.id], results["balanced"][entry.id], results["threat-first"][entry.id]
      check(sf.token == "UPGRADE" and ba.token == "NOT_UPGRADE" and tf.token == "NOT_UPGRADE",
        "P1: UPGRADE only under Survival-first (got " .. sf.token .. "/" .. ba.token .. "/" .. tf.token .. ")")
    end
  end
  -- The threat-neutral and the fallback coverage rows exist and read as named.
  do
    local r = res("sPos+tNeu (Stamina only)", "balanced")
    check(r.priced and r.reason:find("threat +0.0% (about even)", 1, true) ~= nil,
      "Stamina-only pair: priced with the neutral threat clause")
    local r2 = res("BonusArmor only", "balanced")
    check(r2.priced and r2.token == "UPGRADE", "BonusArmor-only pair is priced UPGRADE")
    local r3 = res("BlockChance pair", "balanced")
    check(r3.priced and r3.token == "NOT_UPGRADE", "BlockChance pair is priced NOT_UPGRADE (Balanced)")
    local r4 = res("SpellPower/Healing pair (AM1 SoF)", "balanced")
    check(r4.priced, "the SpellPower/Healing pair is priced through the AM1 SoF term")
    local r5 = res("no-move pair", "balanced")
    check(not r5.priced and r5.fb and r5.fb.cause == "moves_nothing" and r5.fb.suffix == false,
      "the no-move pair falls back moves_nothing with no sentence")
    -- S5: the Threat-refused words keep their fallback (now on the threat axis,
    -- ignored word on the record); Intellect / Hit / Crit now ANSWER (no tail —
    -- Threat prices all three; tail honesty t_34331b91).
    local words = { ["fallback: Expertise"] = "ExpertiseRating",
      ["fallback: SpellPenetration"] = "SpellPenetration", ["fallback: Spirit L15"] = "Spirit" }
    for label, word in pairs(words) do
      local rr = res(label, "balanced")
      check(not rr.priced and rr.fb and rr.fb.cause == "moves_unpriced" and rr.fb.word == word
          and rr.fb.suffix == true and rr.fb.axis == "threat"
          and type(rr.fb.ignored) == "table" and table.concat(rr.fb.ignored, ",") == word,
        label .. ": fallback moves_unpriced naming " .. word .. " on the threat axis, ignored {" .. word .. "} (got "
          .. tostring(rr.fb and rr.fb.word) .. "/axis " .. tostring(rr.fb and rr.fb.axis) .. ")")
    end
    local answered = {
      ["fallback: Intellect"] = { "NOT_UPGRADE",
        "about even (survival +0.0% · threat +0.0%)", "" },
      -- t_0acffaae re-pin (paladin target-avoidance channel): Hit +0.9%, Crit +0.7%.
      ["fallback: Hit"] = { "NOT_UPGRADE",
        "about even (survival +0.0% · threat +0.9%)", "" },
      ["fallback: Crit"] = { "NOT_UPGRADE",
        "about even (survival +0.0% · threat +0.7%)", "" },
    }
    for label, want in pairs(answered) do
      local rr = res(label, "balanced")
      check(rr.priced and rr.fb == nil and rr.token == want[1] and rr.reason == want[2],
        label .. ": the authority answers " .. want[1] .. " | " .. want[2] .. " (got "
          .. tostring(rr.token) .. " | " .. tostring(rr.reason) .. ")")
      local a = type(rr.detail) == "table" and rr.detail.tankAuthority
      check(type(a) == "table" and table.concat(a.ignored or {}, ",") == want[3]
          and (want[3] ~= "" or a.ignoredNote == nil),
        label .. ": ignored {" .. want[3] .. "} (and ignoredNote nil when empty)")
    end
  end
  -- The bracket counts add up to the total (no pair lost).
  for _, posture in ipairs(POSTURES) do
    local t = tallies[posture]
    local sum = 0
    for _, b in pairs(t.byBracket) do sum = sum + b.total end
    check(sum == t.total, posture .. ": the bracket counts sum to the total (" .. sum .. " vs " .. t.total .. ")")
  end
end

if failed == 0 then
  print(string.format("touchstone_s2_tank_authority_corpus_spec: %d check(s), 0 failed", checks))
  print("touchstone_s2_tank_authority_corpus_spec: ok")
else
  print(string.format("touchstone_s2_tank_authority_corpus_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
