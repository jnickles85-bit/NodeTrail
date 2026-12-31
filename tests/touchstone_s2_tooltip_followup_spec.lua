-- touchstone_s2_tooltip_followup_spec.lua — S2 tooltip follow-up (card t_f60a908b).
--
-- The owner's first S2 playtest (Protection paladin, L48, main e6c5f00) found
-- three tooltip/display defects that the S2 spec's bare-row helper did not
-- exercise:
--   1. A3 (card t_794d4051 / design A3): a fallback row rendered by the
--      WEIGHTED branch rebuilt its headline from row fields and dropped the
--      " — judged by priority — <label> not measured for tanks" sentence.
--   2. The two-opponent fold alt line showed a priced Tank-authority alt's
--      word but not its gate clause.
--   3. Single pipes in the /up help and usage option lists are eaten by the
--      chat renderer (|t is a texture escape, |r a colour reset); doubling
--      them (||) is the client's literal pipe.
--
-- What this spec pins:
--   A. FALLBACK HEADLINES (AC1) — full-shaped rows (the fields the scan sets)
--      for a fallback TRADE_OFF, a fallback downgrade and a fallback
--      decided-by UPGRADE end with the exact A3 sentence; priced authority
--      rows still read "Upgrade — <clause>" / "Not an upgrade — <clause>" with
--      no A3 sentence. (S5, card t_01d1eaec: the fallback fixtures are cut over
--      to Threat-refused words — Haste / Expertise Rating — because the
--      unmeasured words now answer on the authority; a new leg pins the
--      authority line that carries the tail — a Spirit pair, since Intellect /
--      Hit / Crit are threat-priced and drop out of the tail — fix card
--      t_34331b91.)
--   B. NO DOUBLE SENTENCE (AC2) — ordinal branches (reason printed whole)
--      carry the A3 sentence exactly once.
--   C. FOLD ALT LINE (AC3) — a priced authority alt carries its clause
--      (through the real quest-fold path, pairAltRecord included); a ladder
--      alt renders byte-identically to before.
--   D. PIPE ESCAPING (AC4) — the /up posture and /up context bare/usage
--      strings (and the help lines) carry || raw, which the chat renderer
--      shows as the literal option list.
--
-- Run from the repo root: lua5.1 tests/touchstone_s2_tooltip_followup_spec.lua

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
local chat = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) chat[#chat + 1] = m end }
local function freshDB()
  return { gearFor = "auto", context = "dungeon", role = {}, tooltip = { detail = "full" } }
end
ChestAdvisorDB = freshDB()
InCombatLockdown = function() return false end
UnitAffectingCombat = function() return false end
TooltipDataProcessor = { AddTooltipPostCall = function() end }
Enum = { TooltipDataType = { Item = 0 } }
CreateColor = function(r, g, b)
  return { GetRGB = function() return r, g, b end }
end
function GetInventoryItemID() return nil end
function UnitClass(unit) if unit == "player" then return "Paladin", "PALADIN", 2 end end
function UnitLevel(unit) if unit == "player" then return 48 end end
function UnitName(unit) if unit == "player" then return "Fixturechar" end end
C_Item = {
  GetItemInfoInstant = function(id) return id, "Item " .. tostring(id), nil, "INVTYPE_SHOULDER", 0, 14, 4 end,
  GetItemInfo = function() return nil end,
  GetItemStats = function() return {} end,
}
C_PlayerInfo = { CanUseItem = function() return true end }
C_TooltipInfo = { GetHyperlink = function() return nil end }

local TOUCH_FILES = {
  "Bootstrap.lua", "Constants.lua", "Weights.lua", "UI.lua",
  "UpgradesTab.lua", "LogTab.lua",
  "ChestAdvisor/Marks.lua", "ChestAdvisor/Verdict.lua",
  "ChestAdvisor/StatOrders.lua",
  "ChestAdvisor/Arbitration.lua", "ChestAdvisor/ChestAdvisor.lua",
  "GearAPI.lua",
}
local function loadFile(path, label, pkg)
  local chunk, err = loadfile(path)
  check(chunk ~= nil, "loadfile " .. label .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. label .. ": " .. tostring(e))
end
local pkg = { PackVersion = function() return "0.5.0" end, Models = {} }
_G.MightiePack = pkg
for _, name in ipairs(TOUCH_FILES) do loadFile(TOUCH .. name, name, pkg) end
loadFile(MODELS .. "Tank.lua", "Tank.lua", pkg)
loadFile(MODELS .. "Threat.lua", "Threat.lua", pkg)
loadFile(MODELS .. "TankAuthority.lua", "TankAuthority.lua", pkg)
local CA = _G.ChestAdvisor
local V = _G.Verdict
if type(CA) == "table" and type(CA.Enable) == "function" then pcall(CA.Enable) end
check(type(CA) == "table" and type(V) == "table", "the shipped stack loads")
if type(CA) ~= "table" or type(V) ~= "table" then
  print(("touchstone_s2_tooltip_followup_spec: %d check(s), %d failed (cannot continue)")
    :format(checks, failed))
  os.exit(1)
end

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
local function specFor(ctx, lv, posture)
  return { class = "PALADIN", weightsKey = "prot", level = lv or 48,
    context = ctx or "dungeon", role = "spell", clientRole = "TANK",
    profileSource = "talents", talentTree = "Protection",
    order = V.classRoleOrder("PALADIN", "spell"),
    tankPosture = posture }
end
local function link(id, name)
  return ("|cffffffff|Hitem:%d:0:0:0:0:0:0:0|h[%s]|h|r"):format(id, name)
end
local function plain(text)
  return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end
local function headline(row)
  local lines = CA.tooltipLines(row)
  local first = type(lines) == "table" and lines[1] and lines[1].text or ""
  return plain(first), lines
end
local function plainLines(lines)
  local parts = {}
  for _, l in ipairs(lines or {}) do
    parts[#parts + 1] = plain(type(l) == "table" and l.text or l)
  end
  return table.concat(parts, "\n")
end
local function countOf(haystack, needle)
  local n = 0
  local pos = 1
  while true do
    local i = haystack:find(needle, pos, true)
    if i == nil then break end
    n = n + 1
    pos = i + 1
  end
  return n
end
local function slash(msg)
  chat = {}
  local fn = SlashCmdList.CHESTADVISOR
  local ok, err = pcall(fn, msg)
  check(ok, "/up " .. tostring(msg) .. " ran: " .. tostring(err))
  return table.concat(chat, "\n")
end
-- What the chat renderer shows: the client collapses an escaped pair (||)
-- into one literal pipe.
local function chatShown(s) return (s:gsub("||", "|")) end

-- ── Fixtures ────────────────────────────────────────────────────────────────
local T48 = totalsAt(48)
local CAPE = { "Darktide Cape", "Soulbound", "Back", "28 Armor", "+6 Agility", "+7 Stamina" }
local CLOAK = { "Wild Leather Cloak of the Physician", "Soulbound", "Back", "33 Armor",
  "+9 Stamina", "+5 Intellect",
  "Equip: Increases healing done by up to 8 and damage done by up to 3 for all magical spells and effects.",
  "Requires Level 45" }
local P3A = { "P3 A", "Plate", "400 Armor", "+10 Stamina", "+5 Spirit" }
local P3B = { "P3 B", "Plate", "400 Armor", "+5 Stamina" }
local DOWNA = { "Cand Shoulder", "Plate", "400 Armor", "+5 Intellect" }
local DOWNB = { "Worn Shoulder", "Plate", "400 Armor", "+20 Stamina", "+5 Strength" }
local STA15 = { "Test Shoulder A", "Plate", "400 Armor", "+15 Stamina" }
local STA5  = { "Test Shoulder B", "Plate", "400 Armor", "+5 Stamina" }
-- S5 re-pin: the unmeasured fixtures above are authority answers now; the
-- fallback-headline legs run on Threat-refused words, where the ladder + A3
-- sentence still answer. Tail honesty (t_34331b91): P3A is a Spirit pair, so
-- the authority line still carries a tail.
local PLAIN = { "Test Shoulder Plain", "Plate", "400 Armor" }
local HASTE5 = { "Test Shoulder Haste", "Plate", "400 Armor", "+5 Haste Rating" }
local EXP5 = { "Test Shoulder Exp", "Plate", "400 Armor", "+5 Expertise Rating" }
local RING = { "Iridium Circle of the Bandit", "Binds when equipped", "Finger",
  "+3 Agility", "+7 Stamina", "Equip: +8 Attack Power.", "Requires Level 38" }
local VANA = { "Vanadium Loop of the Knight", "Soulbound", "Finger",
  "+5 Strength", "+9 Stamina",
  "Equip: Increases damage and healing done by magical spells and effects by up to 4.",
  "Requires Level 46" }

-- The scan's row shape: the fields the bag/quest walk copies off the detail.
local function scanRow(v, r, d, cand, eq, wornLink, extra)
  local row = {
    verdict = v, reason = r,
    lines = cand, chestWornLines = eq, wornLink = wornLink,
    class = "PALADIN", role = "spell",
  }
  if type(d) == "table" then
    row.weighted = d.total or d.weighted
    row.profile = d.profile
    row.decidedBy = d.decidedBy
    row.decidedByLabel = d.decidedByLabel
    row.orderOutcome = d.orderOutcome
    row.caveat = d.caveat
    row.tradeOffText = d.tradeOffText
    row.tiebreak = d.tiebreak
  end
  if type(extra) == "table" then
    for k, val in pairs(extra) do row[k] = val end
  end
  return row
end

local SUFFIX = " — judged by priority — haste not measured for tanks"
local SUFFIX_EXP = " — judged by priority — expertise rating not measured for tanks"
local TAIL_SPI = " (Spirit not measured for tanks)"

-- ═══════════════════════════════════════════════════════════════════════════
-- A. FALLBACK HEADLINES (AC1)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local spec = specFor("dungeon", 48)
  local function evalRow(cand, eq, slot)
    local v, r, d = V.evaluate(cand, eq, spec, nil, slot, T48)
    return v, r, d
  end
  local function endsWith(s, tail)
    return type(s) == "string" and #s >= #tail and s:sub(-#tail) == tail
  end

  -- 1. fallback TRADE_OFF: a Threat-refused word (haste) — ladder TRADE_OFF.
  -- (S5: the Intellect pairs used to stand here; they are authority answers now.)
  local vt, rt, dt = evalRow(HASTE5, STA5, "Shoulder")
  check(vt == "TRADE_OFF", "A. fallback TRADE_OFF: evaluate TRADE_OFF (got " .. tostring(vt) .. ")")
  check(type(dt.tankFallback) == "table" and dt.tankFallback.suffix == true
      and dt.tankFallback.word == "Haste" and dt.tankFallback.axis == "threat",
    "A. fallback TRADE_OFF: d.tankFallback = Haste / threat / suffix")
  local rtRow = scanRow(vt, rt, dt, HASTE5, STA5, link(9301, "Test Shoulder B"))
  local rtHead, rtLines = headline(rtRow)
  check(endsWith(rtHead, SUFFIX),
    "A. fallback TRADE_OFF headline ends with the A3 sentence (got " .. rtHead .. ")")
  check(rtHead:find("^Not an upgrade — %+Haste vs ") ~= nil,
    "A. fallback TRADE_OFF headline is the weighted Not-an-upgrade line (got " .. rtHead .. ")")
  check(rtHead:find("decided by Stamina", 1, true) ~= nil,
    "A. fallback TRADE_OFF headline names the decider (weighted branch) (got " .. rtHead .. ")")
  check(countOf(plainLines(rtLines), "judged by priority") == 1,
    "A. fallback TRADE_OFF: the A3 sentence appears exactly once")

  -- 2. fallback downgrade (expertise refused): ladder NOT_UPGRADE decided by Stamina.
  local vd, rd, dd = evalRow(EXP5, STA5, "Shoulder")
  check(vd == "NOT_UPGRADE", "A. fallback downgrade: evaluate NOT_UPGRADE (got " .. tostring(vd) .. ")")
  check(type(dd.tankFallback) == "table" and dd.tankFallback.suffix == true
      and dd.tankFallback.word == "ExpertiseRating",
    "A. fallback downgrade: d.tankFallback = ExpertiseRating / suffix")
  local rdRow = scanRow(vd, rd, dd, EXP5, STA5, link(9302, "Test Shoulder B"))
  local rdHead = headline(rdRow)
  check(rdHead:find("^Not an upgrade — ") ~= nil,
    "A. fallback downgrade headline is the weighted Not-an-upgrade line (got " .. rdHead .. ")")
  check(endsWith(rdHead, SUFFIX_EXP),
    "A. fallback downgrade headline ends with the A3 sentence (got " .. rdHead .. ")")
  check(rdHead:find("decided by Stamina", 1, true) ~= nil,
    "A. fallback downgrade headline names the decider (got " .. rdHead .. ")")

  -- 3. fallback decided-by UPGRADE (haste refused): the weighted branch.
  local vu, ru, du = evalRow(HASTE5, PLAIN, "Shoulder")
  check(vu == "UPGRADE", "A. fallback UPGRADE: evaluate UPGRADE (got " .. tostring(vu) .. ")")
  check(type(du.tankFallback) == "table" and du.tankFallback.suffix == true
      and du.tankFallback.word == "Haste",
    "A. fallback UPGRADE: d.tankFallback = Haste / suffix")
  local ruRow = scanRow(vu, ru, du, HASTE5, PLAIN, link(9303, "Test Shoulder Plain"))
  local ruHead = headline(ruRow)
  check(ruHead:find("^Upgrade — ") ~= nil,
    "A. fallback UPGRADE headline is the weighted Upgrade line (got " .. ruHead .. ")")
  check(endsWith(ruHead, SUFFIX),
    "A. fallback UPGRADE headline ends with the A3 sentence (got " .. ruHead .. ")")
  check(ruHead:find("decided by Haste", 1, true) ~= nil,
    "A. fallback UPGRADE headline names the decider (got " .. ruHead .. ")")

  -- 3b. S5 authority answers with the ignored words named (the tail rides the
  -- reason; no A3 sentence, the tail appears exactly once). Tail honesty
  -- (t_34331b91): the fixture is a Spirit pair — Intellect / Hit / Crit are
  -- threat-priced and drop out of the tail.
  local va2, ra2, da2 = evalRow(P3A, P3B, "Shoulder")
  check(va2 == "UPGRADE" and ra2 == "survival +2.6% · threat +0.0% (about even)" .. TAIL_SPI,
    "A. authority UPGRADE with tail: clause (got " .. tostring(va2) .. " | " .. tostring(ra2) .. ")")
  local ra2Head, ra2Lines = headline(scanRow(va2, ra2, da2, P3A, P3B, link(9306, "P3 B")))
  check(ra2Head == "Upgrade — survival +2.6% · threat +0.0% (about even)" .. TAIL_SPI,
    "A. authority UPGRADE line carries the tail (got " .. ra2Head .. ")")
  check(countOf(plainLines(ra2Lines), "judged by priority") == 0,
    "A. authority UPGRADE with tail: no A3 sentence")
  check(countOf(plainLines(ra2Lines), "not measured for tanks") == 1,
    "A. authority UPGRADE with tail: the tail appears exactly once")

  -- 4. Priced Tank-authority rows: the clause, never an A3 sentence.
  local va, ra, da = evalRow(STA15, STA5, "Shoulder")
  check(va == "UPGRADE" and ra == "survival +5.2% · threat +0.0% (about even)",
    "A. priced authority UPGRADE: evaluate clause (" .. tostring(va) .. " | " .. tostring(ra) .. ")")
  local raHead, raLines = headline(scanRow(va, ra, da, STA15, STA5, link(9304, "Test Shoulder B")))
  check(raHead == "Upgrade — survival +5.2% · threat +0.0% (about even)",
    "A. priced authority UPGRADE line: Upgrade — <clause> (got " .. raHead .. ")")
  check(countOf(plainLines(raLines), "judged by priority") == 0,
    "A. priced authority UPGRADE: no A3 sentence")

  -- Phase 1B re-pin: Hammer removed + Holy Strike normalized x2.4 rank curve + holy = true.
  local vn, rn, dn = evalRow(RING, VANA, "Finger")
  check(vn == "NOT_UPGRADE" and rn == "net loss (survival -0.9% · threat -0.4%)",
    "A. priced authority NOT_UPGRADE: evaluate clause (" .. tostring(vn) .. " | " .. tostring(rn) .. ")")
  local rnHead, rnLines = headline(scanRow(vn, rn, dn, RING, VANA, link(9305, "Vanadium Loop of the Knight")))
  check(rnHead == "Not an upgrade — net loss (survival -0.9% · threat -0.4%)",
    "A. priced authority NOT_UPGRADE line: Not an upgrade — <clause> (got " .. rnHead .. ")")
  check(countOf(plainLines(rnLines), "judged by priority") == 0,
    "A. priced authority NOT_UPGRADE: no A3 sentence")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- B. NO DOUBLE SENTENCE ON ORDINAL BRANCHES (AC2)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local spec = specFor("dungeon", 48)
  local function whole(row, label, suffix)
    local head, lines = headline(row)
    local all = plainLines(lines)
    check(countOf(all, "judged by priority") == 1,
      label .. ": the A3 sentence appears exactly once (got " .. countOf(all, "judged by priority") .. ")")
    check(head:sub(-#suffix) == suffix,
      label .. ": headline ends with the A3 sentence (got " .. head .. ")")
  end
  -- S5 re-pin: the bare rows stand on Threat-refused words, whose fallback
  -- still carries the ladder reason + the A3 sentence.
  local vt, rt = V.evaluate(HASTE5, STA5, spec, nil, "Shoulder", T48)
  local vu, ru = V.evaluate(HASTE5, PLAIN, spec, nil, "Shoulder", T48)
  local vd, rd = V.evaluate(EXP5, STA5, spec, nil, "Shoulder", T48)
  whole({ verdict = vt, reason = rt }, "B. ordinal TRADE_OFF bare row", SUFFIX)
  whole({ verdict = vu, reason = ru }, "B. ordinal UPGRADE bare row", SUFFIX)
  whole({ verdict = vd, reason = rd }, "B. ordinal plain-reason bare row", SUFFIX_EXP)
end

-- ═══════════════════════════════════════════════════════════════════════════
-- C. THE FOLD ALT LINE (AC3) — driven through the real quest-fold path, so
-- pairAltRecord's plumbing and pairAltLine's rendering are both under test.
-- ═══════════════════════════════════════════════════════════════════════════
do
  local RING_L = link(9401, "Iridium Circle of the Bandit")
  local VANA_L = link(9402, "Vanadium Loop of the Knight")
  local BASE_L = link(9403, "Basalt Signet")
  local TOPAZ_L = link(9201, "Topaz Ring of the Gorilla")
  local BLOOD_L = link(9202, "Bloodsport Band")
  local ARCH_L = link(9203, "Archaeic Stone of the Bandit")
  local LINES = {
    [RING_L] = RING,
    [VANA_L] = VANA,
    [BASE_L] = { "Basalt Signet", "Soulbound", "Finger", "+6 Stamina" },
    [TOPAZ_L] = { "Topaz Ring of the Gorilla", "Finger", "+8 Strength", "+8 Intellect" },
    [BLOOD_L] = { "Bloodsport Band", "Finger", "+6 Stamina", "+22 Attack Power" },
    [ARCH_L] = { "Archaeic Stone of the Bandit", "Finger",
      "+4 Agility", "+8 Stamina", "50 Armor", "+9 Attack Power" },
  }
  C_Item.GetItemInfoInstant = function(id)
    return id, "Item " .. tostring(id), nil, "INVTYPE_FINGER", 0, 14, 4
  end
  C_Item.GetItemInfo = function(l)
    local lines = LINES[l]
    if not lines then return nil end
    return lines[1], l, 3, 48, 1, "Armor", "Misc", 1, "INVTYPE_FINGER", nil, 500
  end
  C_TooltipInfo = {
    GetHyperlink = function(l)
      local lines = LINES[l]
      if lines == nil then return nil end
      return { lines = lines }
    end,
  }
  local function setTotals(t)
    CA._totals = function()
      local copy = {}
      for k, v in pairs(t) do copy[k] = v end
      return copy
    end
  end

  -- Priced Tank-authority fold: Iridium Circle vs two worn rings; the
  -- Vanadium judgement loses and its clause must explain the alt line.
  setTotals(T48)
  local spec = specFor("dungeon", 48)
  local vq, rq, qrow = CA._judgeQuestReward(RING_L, "INVTYPE_FINGER", 9401, spec,
    { [11] = VANA_L, [12] = BASE_L }, spec, nil, nil)
  check(vq == "UPGRADE", "C. priced fold: quest judge UPGRADE (got " .. tostring(vq) .. " | " .. tostring(rq) .. ")")
  check(type(qrow) == "table" and type(qrow.pairAlt) == "table"
      and qrow.pairAlt.verdict == "NOT_UPGRADE"
      and qrow.pairAlt.wornLink == VANA_L,
    "C. priced fold: the Vanadium judgement rides the row as pairAlt")
  check(type(qrow.pairAlt.tankAuthority) == "table",
    "C. priced fold: pairAltRecord carried the authority marker from the detail")
  local lines = CA.tooltipLines(qrow)
  local altLine = nil
  for _, l in ipairs(lines or {}) do
    local text = plain(type(l) == "table" and l.text or l)
    if text:find(" vs Vanadium Loop of the Knight", 1, true) then altLine = text end
  end
  check(altLine ~= nil, "C. priced fold: the Full tooltip carries the Vanadium alt line")
  if altLine then
    -- Phase 1B re-pin: Hammer removed + Holy Strike normalized x2.4 rank curve + holy = true.
    check(altLine:find(" — net loss (survival -0.9% · threat -0.4%) — ", 1, true) ~= nil,
      "C. priced fold: the alt line carries the authority clause (got " .. altLine .. ")")
    check(altLine == "Not an upgrade vs Vanadium Loop of the Knight"
        .. " — net loss (survival -0.9% · threat -0.4%)"
        .. " — +3 Agi, +8 AttackPower, -4 Healing, -4 Spell Damage, \226\128\166",
      "C. priced fold: exact alt line = word vs item — clause — deltas (got " .. altLine .. ")")
  end

  -- Ladder fold (Enhancement shaman Topaz pair): the alt line is byte-identical
  -- to the pre-card rendering — no authority marker, no clause appended.
  local ENH_TOTALS = {
    stats = { Strength = 150, Agility = 120, Stamina = 130,
      Intellect = 114, Spirit = 105, Armor = 2000,
      Healing = 100, SpellDamage = 30, Defense = 350,
      Crit = 140, MP5 = 40, Hit = 100, Haste = 100, ExpertiseRating = 100,
      AttackPower = 400, Block = 100, Dodge = 100, Parry = 100 },
  }
  setTotals(ENH_TOTALS)
  local enhSpec = { class = "SHAMAN", role = "melee", clientRole = "DAMAGER",
    order = V.classRoleOrder("SHAMAN", "melee"), level = 45,
    weightsKey = "enhancement", context = "leveling", name = "Enhancement" }
  local ve, re, erow = CA._judgeQuestReward(TOPAZ_L, "INVTYPE_FINGER", 9201, enhSpec,
    { [11] = BLOOD_L, [12] = ARCH_L }, enhSpec, nil, nil)
  check(ve == "TRADE_OFF", "C. ladder fold: quest judge TRADE_OFF (got " .. tostring(ve) .. " | " .. tostring(re) .. ")")
  check(type(erow) == "table" and type(erow.pairAlt) == "table"
      and erow.pairAlt.tankAuthority == nil,
    "C. ladder fold: pairAlt has no authority marker")
  local elines = CA.tooltipLines(erow)
  local eAlt = nil
  for _, l in ipairs(elines or {}) do
    local text = plain(type(l) == "table" and l.text or l)
    if text:find(" vs Bloodsport Band", 1, true) then eAlt = text end
  end
  check(eAlt == "Not an upgrade vs Bloodsport Band — +Strength, +Intellect vs −Attack Power"
      .. " — decided by Strength & Intellect & Attack Power & Spell Damage"
      .. " — -22 AttackPower, +8 Int, -6 Sta, +8 Str",
    "C. ladder fold: the alt line renders as expected on Maxroll Enhancement leveling (got " .. tostring(eAlt) .. ")")

  -- Restore the paladin totals for any later caller.
  setTotals(T48)
end

-- ═══════════════════════════════════════════════════════════════════════════
-- D. PIPE ESCAPING IN THE CHAT STRINGS (AC4)
-- ═══════════════════════════════════════════════════════════════════════════
do
  ChestAdvisorDB = freshDB()
  local POSTURE = "survival-first|balanced|threat-first"
  local CONTEXT = "leveling|dungeon|raid"

  local bare = slash("posture")
  check(bare:find("survival-first||balanced||threat-first", 1, true) ~= nil,
    "D. /up posture bare emits doubled pipes (got " .. bare .. ")")
  check(chatShown(bare):find(POSTURE, 1, true) ~= nil,
    "D. /up posture bare renders the literal option list (got " .. chatShown(bare) .. ")")

  local usage = slash("posture survival-first extra")
  check(usage:find("usage: /up posture <survival-first||balanced||threat-first>", 1, true) ~= nil,
    "D. /up posture usage emits doubled pipes (got " .. usage .. ")")
  check(chatShown(usage):find("usage: /up posture <" .. POSTURE .. ">", 1, true) ~= nil,
    "D. /up posture usage renders the literal option list (got " .. chatShown(usage) .. ")")

  local cbare = slash("context")
  check(cbare:find("leveling||dungeon||raid", 1, true) ~= nil,
    "D. /up context bare emits doubled pipes (got " .. cbare .. ")")
  check(chatShown(cbare):find(CONTEXT, 1, true) ~= nil,
    "D. /up context bare renders the literal option list (got " .. chatShown(cbare) .. ")")

  local cusage = slash("context bogus extra")
  check(cusage:find("usage: /up context <leveling||dungeon||raid>", 1, true) ~= nil,
    "D. /up context usage emits doubled pipes (got " .. cusage .. ")")
  check(chatShown(cusage):find("usage: /up context <" .. CONTEXT .. ">", 1, true) ~= nil,
    "D. /up context usage renders the literal option list (got " .. chatShown(cusage) .. ")")

  local help = slash("help")
  check(help:find("  /up posture <survival-first||balanced||threat-first>", 1, true) ~= nil,
    "D. help emits the posture option list with doubled pipes")
  check(help:find("  /up context <leveling||dungeon||raid>", 1, true) ~= nil,
    "D. help emits the context option list with doubled pipes")
  check(chatShown(help):find("  /up posture <" .. POSTURE .. ">", 1, true) ~= nil,
    "D. help renders the literal posture option list")
  check(chatShown(help):find("  /up context <" .. CONTEXT .. ">", 1, true) ~= nil,
    "D. help renders the literal context option list")
end

print("")
if failed > 0 then
  print(("touchstone_s2_tooltip_followup_spec: %d of %d check(s) failed"):format(failed, checks))
  os.exit(1)
end
print(("touchstone_s2_tooltip_followup_spec: %d check(s), 0 failed — ok"):format(checks))
