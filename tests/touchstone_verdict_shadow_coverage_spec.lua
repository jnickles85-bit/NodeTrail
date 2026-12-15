-- touchstone_verdict_shadow_coverage_spec.lua — S1 follow-up (card t_7785939a):
-- `/up shadow` gains the fallback reasons line and the coverage-by-level-bracket
-- section (Bruce's AM2, spec §11: "the S1 shadow report must report coverage BY
-- BRACKET. Sub-20 brackets are weapon-led and WDN is refused in v1").
--
-- What this spec pins:
--   A. BRACKETS — the spec §2 / FLB edges (1-9 .. 60; first upTo >= level wins).
--   B. FALLBACK REASONS — counted by why the Tank model refused:
--      moves_unpriced (Spirit — the owner's boots pair), incomplete_totals
--      (no tank snapshot), no_model (no Tank model loaded), raise (judge threw).
--      The reasons add up to the fallback count; priced pairs count none.
--   C. BY BRACKET — pairs, priced and fallback per bracket from spec.level;
--      the bracket counts sum to the total; a pair with no level files under
--      "unknown" so nothing is lost.
--   D. THE REPORT — prints a `fallback reasons:` section (only non-zero rows) and
--      a `by bracket:` table (bracket, pairs, priced, fallback); the printed
--      bracket rows sum to the total.
--   E. ZERO FALLBACKS — the reasons section says (none recorded), no cause rows.
--   F. OLD STORE (AC2) — a saved store from v0.4.16 without `reasons` or
--      `brackets` loads and reports zero-safe (no error, sections present), and
--      the next recorded pair initialises both; corrupt slots are repaired.
--   G. OWNER'S 192-PAIR FIXTURE (AC4) — the first real /up shadow report shape
--      on v0.4.16-beta (Prot Paladin, level 48: 192 pairs, leveling 58, dungeon
--      134, raid 0; moved 0 of 192; 16/92/84 all fallback) prints the reasons
--      line and the bracket row; and a driven all-fallback run records the same
--      shape.
--
-- No shipped verdict moves: every check here reads the shadow store / report,
-- never the shipped return values (the S1 spec pins those unchanged).
-- Run from the repo root: lua5.1 tests/touchstone_verdict_shadow_coverage_spec.lua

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
local function fmt(v, r) return tostring(v) .. " | " .. tostring(r):sub(1, 100) end

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })
tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
MightiePackDB = { modules = {} }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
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
function UnitName(unit) if unit == "player" then return "Mightie Stank" end end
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

local function loadStack(pkg)
  local function loadFile(path, label)
    local chunk, err = loadfile(path)
    check(chunk ~= nil, "loadfile " .. label .. ": " .. tostring(err))
    if not chunk then return end
    local ok, e = pcall(chunk, "MightiePack", pkg)
    check(ok, "load " .. label .. ": " .. tostring(e))
  end
  for _, name in ipairs(TOUCH_FILES) do loadFile(TOUCH .. name, name) end
  loadFile(MODELS .. "Tank.lua", "Tank.lua")
  loadFile(MODELS .. "VerdictShadow.lua", "VerdictShadow.lua")
  local CA = _G.ChestAdvisor
  if type(CA) == "table" and type(CA.Enable) == "function" then pcall(CA.Enable) end
  return CA
end
local pkg = { PackVersion = function() return "0.5.0" end, Models = {} }
_G.MightiePack = pkg
local CA = loadStack(pkg)
local V = _G.Verdict
local S = pkg.VerdictShadow
local T = pkg.Models and pkg.Models.Tank
check(type(CA) == "table" and type(V) == "table" and type(V.evaluate) == "function",
  "the shipped stack loads")
check(type(S) == "table" and type(S.coreVerdict) == "function",
  "VerdictShadow is on pkg.VerdictShadow")
check(type(T) == "table" and type(T.judge) == "function", "the Tank model is on pkg.Models")
if type(V) ~= "table" or type(S) ~= "table" or type(T) ~= "table" then
  print(("touchstone_verdict_shadow_coverage_spec: %d checks, %d failed (cannot continue)")
    :format(checks, failed))
  os.exit(1)
end

-- ── The L48 character sheet (the S0 §7 point) ─────────────────────────
local function totalsFor(level)
  local lv = level or 48
  local rr = lv / 47
  return { level = lv, pool = 0, regenCasting = 0, crit = 5, haste = 0,
    hpPerStamina = 15, bonusHealing = 200, bonusDamage = 159,
    stats = { Strength = 170, Agility = 75, Stamina = 190, Intellect = 130,
              Spirit = 95, Armor = 3100 },
    tank = { hpMax = 15 * 190 * rr, armor = 3100 * rr, defense = 5 * lv,
             dodge = 75 * rr / (20 * lv / 60), parry = 5, blockChance = 5,
             blockValue = 0.9 * lv, hpPerStamina = 15, level = lv } }
end
local function totals48() return totalsFor(48) end
local function specFor(ctx, level)
  return { class = "PALADIN", weightsKey = "prot", level = level or 48, context = ctx,
    role = "spell", clientRole = "TANK", profileSource = "talents",
    talentTree = "Protection", order = V.classRoleOrder("PALADIN", "spell") }
end

-- ── Fixtures ──────────────────────────────────────────────────────────
local PADS = { "Berylline Pads", "Soulbound", "Shoulder", "Cloth", "39 Armor",
  "+5 Stamina", "+10 Intellect",
  "Equip: Increases damage and healing done by magical spells and effects by up to 7.",
  "Durability 48 / 50" }
local PURE_PADS = { "Berylline Pads (pure tank words)", "Soulbound", "Shoulder",
  "39 Armor", "+5 Stamina" }
local KHAN = { "Khan's Mantle", "Soulbound", "Shoulder", "Leather", "194 Armor",
  "+12 Agility", "Durability 50 / 50" }
local CAPE = { "Darktide Cape", "Soulbound", "Back", "28 Armor", "+6 Agility", "+7 Stamina" }
local CLOAK = { "Wild Leather Cloak of the Physician", "Soulbound", "Back", "33 Armor",
  "+9 Stamina", "+5 Intellect",
  "Equip: Increases healing done by up to 8 and damage done by up to 3 for all magical spells and effects.",
  "Requires Level 45" }
-- The owner's boots pair: the Tank survivability model refuses it (Spirit is
-- not a word it prices) — "the pair moves Spirit, which the tank survivability
-- model does not price" (card t_7785939a).
local WHALE = { "Bonelink Sabatons of the Whale", "Soulbound", "Feet", "Mail",
  "223 Armor", "+15 Stamina", "+5 Spirit" }
local MAHARISHI = { "Boots of the Maharishi", "Soulbound", "Feet", "Cloth",
  "61 Armor", "+9 Stamina", "+9 Intellect" }

local FB = " (fallback)"
local SHIPPED_ORDER = { "UPGRADE", "NOT_UPGRADE", "TRADE_OFF" }
local function shadowStore()
  local db = ChestAdvisorDB
  return type(db) == "table" and db.shadow or nil
end
local function resetShadow()
  S.reset()
  S.armed = true
end
local function slash(msg)
  C.ClearChat()
  local fn = type(SlashCmdList) == "table" and SlashCmdList.CHESTADVISOR or nil
  check(type(fn) == "function", "/up slash handler registered")
  if type(fn) ~= "function" then return "" end
  local ok, err = pcall(fn, msg)
  check(ok, "/up " .. tostring(msg) .. " ran: " .. tostring(err))
  return table.concat(C.chat, "\n")
end
local function has(text, needle, label)
  check(text:find(needle, 1, true) ~= nil, label .. " — missing " .. tostring(needle))
end
local function lacks(text, needle, label)
  check(text:find(needle, 1, true) == nil, label .. " — unexpected " .. tostring(needle))
end
local function isShippedWord(v)
  return v == "UPGRADE" or v == "NOT_UPGRADE" or v == "TRADE_OFF"
end
local function sumOver(t, field)
  local n = 0
  if type(t) ~= "table" then return 0 end
  for _, b in pairs(t) do
    if type(b) == "table" and type(b[field]) == "number" then n = n + b[field] end
  end
  return n
end
local function sumReasons(sh)
  local n = 0
  if type(sh) ~= "table" or type(sh.reasons) ~= "table" then return 0 end
  for _, v in pairs(sh.reasons) do
    if type(v) == "number" then n = n + v end
  end
  return n
end

-- ── A: the bracket edges (spec §2, FLB) ────────────────────────────────
do
  local WANT = { "1-9", "10-14", "15-19", "20-24", "25-29", "30-34",
    "35-39", "40-44", "45-49", "50-54", "55-59", "60" }
  check(type(S.BRACKETS) == "table" and #S.BRACKETS == #WANT,
    "A. S.BRACKETS carries the 12 spec §2 brackets")
  for i, label in ipairs(WANT) do
    local b = type(S.BRACKETS) == "table" and S.BRACKETS[i] or nil
    check(type(b) == "table" and b.label == label,
      "A. bracket #" .. i .. " is " .. label .. " (got "
        .. tostring(type(b) == "table" and b.label) .. ")")
  end
  local EDGES = {
    { 1, "1-9" }, { 9, "1-9" }, { 10, "10-14" }, { 14, "10-14" },
    { 15, "15-19" }, { 19, "15-19" }, { 20, "20-24" }, { 24, "20-24" },
    { 25, "25-29" }, { 29, "25-29" }, { 30, "30-34" }, { 34, "30-34" },
    { 35, "35-39" }, { 39, "35-39" }, { 40, "40-44" }, { 44, "40-44" },
    { 45, "45-49" }, { 48, "45-49" }, { 49, "45-49" }, { 50, "50-54" },
    { 54, "50-54" }, { 55, "55-59" }, { 59, "55-59" }, { 60, "60" },
    { 61, "60" },
  }
  check(type(S.bracketFor) == "function", "A. S.bracketFor is published")
  for _, e in ipairs(EDGES) do
    local got = type(S.bracketFor) == "function" and S.bracketFor(e[1]) or nil
    check(got == e[2], "A. bracketFor(" .. e[1] .. ") == " .. e[2]
      .. " (got " .. tostring(got) .. ")")
  end
  check(type(S.bracketFor) == "function" and S.bracketFor(nil) == nil
    and S.bracketFor("48") == nil and S.bracketFor(0 / 0) == nil,
    "A. a missing / non-numeric / NaN level has no bracket (nil)")
  check(type(S.UNKNOWN_BRACKET) == "string" and S.UNKNOWN_BRACKET ~= "",
    "A. S.UNKNOWN_BRACKET names the no-level bucket")
end

-- ── B: fallback reasons counted by cause ───────────────────────────────
do
  -- B1. moves_unpriced — the owner's boots pair (Spirit is not a tank word).
  resetShadow()
  local vb, rb = V.evaluate(WHALE, MAHARISHI, specFor("dungeon"), nil, "feet", totals48())
  check(isShippedWord(vb), "B1. the boots pair has a shipped verdict word to record (got "
    .. fmt(vb, rb) .. ")")
  local sh = shadowStore()
  check(type(sh) == "table" and sh.total == 1, "B1. the boots pair was recorded (total 1, got "
    .. tostring(type(sh) == "table" and sh.total) .. ")")
  check(type(sh) == "table" and type(sh.reasons) == "table" and sh.reasons.moves_unpriced == 1,
    "B1. the boots pair is counted as moves_unpriced (got "
      .. tostring(type(sh) == "table" and type(sh.reasons) == "table" and sh.reasons.moves_unpriced) .. ")")
  check(type(sh) == "table" and sh.movedTotal == 0,
    "B1. a fallback pair does not move (movedTotal 0)")
  local direct = S.coreVerdict({ Spirit = 5 }, { Spirit = 0 }, specFor("dungeon"), totals48(), "NOT_UPGRADE")
  check(type(direct) == "table" and direct.fallback == true and direct.why == "moves_unpriced",
    "B1. coreVerdict names the cause moves_unpriced (got " .. tostring(type(direct) == "table" and direct.why) .. ")")

  -- B2. incomplete_totals — no tank snapshot (live-shape totals, unreadable hp).
  resetShadow()
  local savedHealth = UnitHealthMax
  UnitHealthMax = function() return nil end
  T._cachedTank = nil
  local live = totals48()
  live.tank = nil
  local vi, ri = V.evaluate(KHAN, PURE_PADS, specFor("dungeon"), nil, "shoulders", live)
  UnitHealthMax = savedHealth
  T._cachedTank = nil
  check(isShippedWord(vi), "B2. the no-snapshot pair has a shipped verdict word (got " .. fmt(vi, ri) .. ")")
  sh = shadowStore()
  check(type(sh) == "table" and type(sh.reasons) == "table" and sh.reasons.incomplete_totals == 1,
    "B2. a pair with no tank snapshot is counted as incomplete_totals (got "
      .. tostring(type(sh) == "table" and type(sh.reasons) == "table" and sh.reasons.incomplete_totals) .. ")")
  local otherReason = type(sh) == "table" and type(sh.reasons) == "table"
    and tonumber(sh.reasons.moves_unpriced) or nil
  check(otherReason == nil,
    "B2. the incomplete_totals pair is not also counted under another reason")

  -- B3. no_model — the Tank model is not loaded.
  resetShadow()
  local savedTank = pkg.Models.Tank
  pkg.Models.Tank = nil
  local vn, rn = V.evaluate(KHAN, PURE_PADS, specFor("dungeon"), nil, "shoulders", totals48())
  pkg.Models.Tank = savedTank
  check(isShippedWord(vn), "B3. the no-model pair has a shipped verdict word (got " .. fmt(vn, rn) .. ")")
  sh = shadowStore()
  check(type(sh) == "table" and type(sh.reasons) == "table" and sh.reasons.no_model == 1,
    "B3. with no Tank model the pair is counted as no_model (got "
      .. tostring(type(sh) == "table" and type(sh.reasons) == "table" and sh.reasons.no_model) .. ")")

  -- B4. raise — the Tank model's judge throws.
  resetShadow()
  pkg.Models.Tank = { name = "tank", judge = function() error("boom") end }
  local vr, rr = V.evaluate(KHAN, PURE_PADS, specFor("dungeon"), nil, "shoulders", totals48())
  pkg.Models.Tank = savedTank
  check(isShippedWord(vr), "B4. the raising-judge pair has a shipped verdict word (got " .. fmt(vr, rr) .. ")")
  sh = shadowStore()
  check(type(sh) == "table" and type(sh.reasons) == "table" and sh.reasons.raise == 1,
    "B4. a judge that throws is counted as raise (got "
      .. tostring(type(sh) == "table" and type(sh.reasons) == "table" and sh.reasons.raise) .. ")")

  -- B5. A priced pair counts no reason; reasons sum == fallback count.
  resetShadow()
  V.evaluate(KHAN, PURE_PADS, specFor("dungeon"), nil, "shoulders", totals48())
  sh = shadowStore()
  check(type(sh) == "table" and sumReasons(sh) == 0,
    "B5. a priced pair records no fallback reason (got "
      .. tostring(type(sh) == "table" and sumReasons(sh)) .. ")")
  -- Drive two different causes into one store: sum(reasons) == fallback pairs.
  V.evaluate(WHALE, MAHARISHI, specFor("dungeon"), nil, "feet", totals48())
  pkg.Models.Tank = nil
  V.evaluate(KHAN, PURE_PADS, specFor("dungeon"), nil, "shoulders", totals48())
  pkg.Models.Tank = savedTank
  sh = shadowStore()
  check(type(sh) == "table" and sumReasons(sh) == 2,
    "B5. the reasons sum to the fallback pairs (2, got "
      .. tostring(type(sh) == "table" and sumReasons(sh)) .. ")")
  check(type(sh) == "table" and type(sh.brackets) == "table"
    and sumOver(sh.brackets, "fallback") == 2 and sumOver(sh.brackets, "priced") == 1
    and sumOver(sh.brackets, "pairs") == 3,
    "B5. the bracket counters agree: 3 pairs, 1 priced, 2 fallback")
end

-- ── C: by-bracket counters from spec.level ──────────────────────────────
do
  resetShadow()
  -- Priced at level 8 (1-9), fallback at 12 (10-14), priced at 48 (45-49),
  -- fallback at 48, priced at 60 (60).
  V.evaluate(KHAN, PURE_PADS, specFor("dungeon", 8), nil, "shoulders", totalsFor(48))
  V.evaluate(WHALE, MAHARISHI, specFor("dungeon", 12), nil, "feet", totalsFor(48))
  V.evaluate(KHAN, PURE_PADS, specFor("dungeon", 48), nil, "shoulders", totals48())
  V.evaluate(WHALE, MAHARISHI, specFor("dungeon", 48), nil, "feet", totals48())
  V.evaluate(KHAN, PURE_PADS, specFor("dungeon", 60), nil, "shoulders", totalsFor(60))
  -- A pair with no level files under the unknown bucket (counted, not lost).
  local okObs = S.observe({ line = KHAN }, { line = PURE_PADS },
    { class = "PALADIN", weightsKey = "prot", context = "dungeon", role = "spell",
      order = V.classRoleOrder("PALADIN", "spell") },
    nil, "shoulders", "TRADE_OFF", totals48())
  check(okObs == true, "C. observe records a pair with no level")
  local sh = shadowStore()
  check(type(sh) == "table" and sh.total == 6, "C. six pairs recorded (got "
    .. tostring(type(sh) == "table" and sh.total) .. ")")
  local B = type(sh) == "table" and sh.brackets or {}
  local function bget(label) local b = B[label] return type(b) == "table" and b or {} end
  check(bget("1-9").pairs == 1 and bget("1-9").priced == 1 and bget("1-9").fallback == 0,
    "C. 1-9: 1 pair, priced 1, fallback 0")
  check(bget("10-14").pairs == 1 and bget("10-14").priced == 0 and bget("10-14").fallback == 1,
    "C. 10-14: 1 pair, priced 0, fallback 1")
  check(bget("45-49").pairs == 2 and bget("45-49").priced == 1 and bget("45-49").fallback == 1,
    "C. 45-49: 2 pairs, priced 1, fallback 1")
  check(bget("60").pairs == 1 and bget("60").priced == 1 and bget("60").fallback == 0,
    "C. 60: 1 pair, priced 1, fallback 0")
  check(bget(S.UNKNOWN_BRACKET).pairs == 1 and bget(S.UNKNOWN_BRACKET).priced == 1,
    "C. a level-less pair files under " .. tostring(S.UNKNOWN_BRACKET))
  check(sumOver(B, "pairs") == 6, "C. the bracket pairs sum to the total (6, got "
    .. tostring(sumOver(B, "pairs")) .. ")")
  check(sumOver(B, "priced") + sumOver(B, "fallback") == 6,
    "C. priced + fallback across brackets == total (6)")
  local coherent = true
  for _, b in pairs(B) do
    if type(b) == "table" then
      local p, q, f = tonumber(b.pairs) or 0, tonumber(b.priced) or 0, tonumber(b.fallback) or 0
      if p ~= q + f then coherent = false end
    end
  end
  check(coherent, "C. every bracket has pairs == priced + fallback")
end

-- ── D: the printed report: reasons line + by-bracket table ─────────────
local function bracketRows(report)
  local start = report:find("by bracket:\n", 1, true)
  if start == nil then return nil end
  local body = report:sub(start + #"by bracket:\n")
  local stop = body:find("\ntransition (shipped -> core verdict):", 1, true)
  if stop == nil then return nil end
  body = body:sub(1, stop - 1)
  local rows = {}
  for line in (body .. "\n"):gmatch("([^\n]*)\n") do
    local label, p, q, f = line:match("^  (%S+)%s+(%d+)%s+(%d+)%s+(%d+)$")
    if label ~= nil and label ~= "bracket" then
      rows[#rows + 1] = { label = label, pairs = tonumber(p), priced = tonumber(q), fallback = tonumber(f) }
    end
  end
  return rows
end

do
  resetShadow()
  V.evaluate(KHAN, PURE_PADS, specFor("dungeon"), nil, "shoulders", totals48())
  V.evaluate(CAPE, CLOAK, specFor("raid"), nil, "back", totals48())
  V.evaluate(WHALE, MAHARISHI, specFor("dungeon"), nil, "feet", totals48())
  local report = slash("shadow")
  has(report, "pairs checked: 3  (leveling 0, dungeon 2, raid 1)", "D. total line unchanged")
  has(report, "moved: 1 of 3", "D. moved line unchanged")
  has(report, "fallback reasons:", "D1. the report prints the fallback reasons section")
  has(report, "  moves_unpriced: 2", "D1. reasons row: moves_unpriced 2")
  -- Only non-zero rows: no cause that did not happen is printed.
  lacks(report, "incomplete_totals", "D1. a zero reason is not printed")
  lacks(report, "no_model", "D1. a zero reason is not printed")
  lacks(report, "raise:", "D1. a zero reason is not printed")
  -- The reason section carries counts only: not the words of the pair.
  local reasonsAt = report:find("fallback reasons:\n", 1, true)
  local bracketAt = report:find("by bracket:\n", 1, true)
  check(reasonsAt ~= nil and bracketAt ~= nil and reasonsAt < bracketAt,
    "D1. fallback reasons section precedes the by-bracket section")
  if reasonsAt ~= nil and bracketAt ~= nil then
    local reasonsBody = report:sub(reasonsAt + #"fallback reasons:\n", bracketAt - 1)
    local rowsSeen = 0
    for line in reasonsBody:gmatch("([^\n]+)") do
      rowsSeen = rowsSeen + 1
      check(line:match("^  %S+: %d+$") ~= nil, "D1. reason row shape `  <why>: <n>` (got " .. line .. ")")
    end
    check(rowsSeen == 1, "D1. exactly the one non-zero reason row is printed (got "
      .. rowsSeen .. ")")
  end
  has(report, "by bracket:", "D2. the report prints the by bracket section")
  has(report, "  bracket   pairs  priced fallback", "D2. the bracket table header names its columns")
  local rows = bracketRows(report)
  check(rows ~= nil and #rows == 12,
    "D2. the bracket table has the 12 spec §2 rows (got " .. tostring(rows and #rows) .. ")")
  local sumP, sumQ, sumF, seen49 = 0, 0, 0, nil
  if rows ~= nil then
    for _, r in ipairs(rows) do
      sumP, sumQ, sumF = sumP + r.pairs, sumQ + r.priced, sumF + r.fallback
      if r.label == "45-49" then seen49 = r end
    end
  end
  check(sumP == 3, "D2. the printed bracket rows sum to the total (3, got " .. tostring(sumP) .. ")")
  check(sumQ == 1 and sumF == 2, "D2. the printed priced + fallback counts (1 priced, 2 fallback)")
  check(seen49 ~= nil and seen49.pairs == 3 and seen49.priced == 1 and seen49.fallback == 2,
    "D2. the 45-49 row reads 3 pairs, 1 priced, 2 fallback")
  local row19 = nil
  if rows ~= nil then
    for _, r in ipairs(rows) do if r.label == "1-9" then row19 = r end end
  end
  check(row19 ~= nil and row19.pairs == 0 and row19.priced == 0 and row19.fallback == 0,
    "D2. an empty bracket is printed as a zero row")
end

-- ── E: zero fallbacks — the section says so, with no cause rows ────────
do
  resetShadow()
  V.evaluate(KHAN, PURE_PADS, specFor("dungeon"), nil, "shoulders", totals48())
  local report = slash("shadow")
  has(report, "fallback reasons:\n  (none recorded)", "E. no fallback -> the section says (none recorded)")
  lacks(report, "moves_unpriced:", "E. no cause row when nothing fell back")
  local rows = bracketRows(report)
  check(rows ~= nil and #rows == 12, "E. the bracket table is still printed")
end

-- ── F: an old store (v0.4.16) without reasons/brackets loads zero-safe ─
do
  S.armed = true
  ChestAdvisorDB.shadow = {
    total = 4,
    byContext = { dungeon = 4 },
    matrix = { TRADE_OFF = { ["UPGRADE" .. FB] = 4 } },
    moved = {},
    movedTotal = 0,
  }
  local report = slash("shadow")
  has(report, "pairs checked: 4  (leveling 0, dungeon 4, raid 0)",
    "F1. an old store still reports its totals")
  has(report, "UPGRADE" .. FB .. ": 4", "F1. an old store still reports its matrix")
  has(report, "fallback reasons:\n  (none recorded)",
    "F1. an old store reports zero-safe fallback reasons")
  has(report, "by bracket:\n  (none recorded)",
    "F1. an old store reports zero-safe by-bracket coverage")
  local sh = shadowStore()
  check(type(sh) == "table" and sh.total == 4, "F1. the old store was not altered by reading")
  -- The next recorded pair initialises both fields on the old store.
  V.evaluate(WHALE, MAHARISHI, specFor("dungeon"), nil, "feet", totals48())
  sh = shadowStore()
  check(type(sh) == "table" and sh.total == 5, "F2. the old store continues counting (total 5)")
  check(type(sh) == "table" and type(sh.reasons) == "table" and sh.reasons.moves_unpriced == 1,
    "F2. the old store gains the reasons field on the next pair")
  check(type(sh) == "table" and type(sh.brackets) == "table"
    and type(sh.brackets["45-49"]) == "table" and sh.brackets["45-49"].pairs == 1
    and sh.brackets["45-49"].fallback == 1,
    "F2. the old store gains the bracket counters on the next pair")
  report = slash("shadow")
  has(report, "  moves_unpriced: 1", "F2. the report now prints the recorded reason")
  local fRows = bracketRows(report)
  local f49 = nil
  if fRows ~= nil then
    for _, r in ipairs(fRows) do if r.label == "45-49" then f49 = r end end
  end
  check(f49 ~= nil and f49.pairs == 1 and f49.priced == 0 and f49.fallback == 1,
    "F2. the report now prints the recorded bracket row (45-49: 1 / 0 / 1)")
  -- Corrupt slots are repaired by touch(), never trusted.
  ChestAdvisorDB.shadow = {
    total = 2, byContext = { dungeon = 2 }, matrix = {}, moved = {}, movedTotal = 0,
    reasons = "garbage", brackets = 7,
  }
  local repaired = slash("shadow")
  has(repaired, "fallback reasons:\n  (none recorded)",
    "F3. a corrupt reasons slot is repaired and reports zero-safe")
  has(repaired, "by bracket:\n  (none recorded)",
    "F3. a corrupt brackets slot is repaired and reports zero-safe")
  sh = shadowStore()
  check(type(sh) == "table" and type(sh.reasons) == "table" and type(sh.brackets) == "table",
    "F3. touch() replaced the corrupt slots with tables")
  V.evaluate(KHAN, PURE_PADS, specFor("dungeon"), nil, "shoulders", totals48())
  check(type(sh) == "table" and type(sh.brackets) == "table"
    and type(sh.brackets["45-49"]) == "table" and sh.brackets["45-49"].priced == 1,
    "F3. recording works on the repaired store")
end

-- ── G (AC4): the owner's 192-pair all-fallback report shape ────────────
do
  -- The owner's first real /up shadow (v0.4.16-beta, Prot Paladin, level 48;
  -- card t_7785939a):
  --   pairs checked: 192 (leveling 58, dungeon 134, raid 0); moved: 0 of 192;
  --   UPGRADE->UPGRADE (fallback) 16; NOT_UPGRADE->NOT_UPGRADE (fallback) 92;
  --   TRADE_OFF->TRADE_OFF (fallback) 84.
  -- Every pair refused: the Tank survival model prices no Spirit/Intellect,
  -- so the store shape is seeded as the v0.5 shadow would have recorded it.
  S.armed = true
  ChestAdvisorDB.shadow = {
    total = 192,
    byContext = { leveling = 58, dungeon = 134, raid = 0 },
    matrix = {
      UPGRADE = { ["UPGRADE" .. FB] = 16 },
      NOT_UPGRADE = { ["NOT_UPGRADE" .. FB] = 92 },
      TRADE_OFF = { ["TRADE_OFF" .. FB] = 84 },
    },
    moved = {},
    movedTotal = 0,
    reasons = { moves_unpriced = 192 },
    brackets = { ["45-49"] = { pairs = 192, priced = 0, fallback = 192 } },
  }
  local owner = slash("shadow")
  has(owner, "pairs checked: 192  (leveling 58, dungeon 134, raid 0)",
    "G1. the owner's total / per-context line")
  has(owner, "moved: 0 of 192", "G1. the owner's moved line (0 of 192)")
  has(owner, "UPGRADE -> UPGRADE" .. FB .. ": 16", "G1. the owner's UPGRADE fallback cell")
  has(owner, "NOT_UPGRADE -> NOT_UPGRADE" .. FB .. ": 92", "G1. the owner's NOT_UPGRADE fallback cell")
  has(owner, "TRADE_OFF -> TRADE_OFF" .. FB .. ": 84", "G1. the owner's TRADE_OFF fallback cell")
  has(owner, "fallback reasons:", "G1. the owner's report prints the fallback reasons line")
  has(owner, "  moves_unpriced: 192",
    "G1. the owner's all-fallback report names its reason: moves_unpriced 192")
  lacks(owner, "TRADE_OFF -> TRADE_OFF: ", "G1. no non-fallback cell is printed for an all-fallback run")
  local rows = bracketRows(owner)
  local sumP, g49 = 0, nil
  if rows ~= nil then
    for _, r in ipairs(rows) do
      sumP = sumP + r.pairs
      if r.label == "45-49" then g49 = r end
    end
  end
  check(g49 ~= nil and g49.pairs == 192 and g49.priced == 0 and g49.fallback == 192,
    "G1. the owner's bracket row reads 192 pairs / 0 priced / 192 fallback")
  check(sumP == 192, "G1. the owner's by-bracket counts sum to the total (192, got " .. tostring(sumP) .. ")")
  -- G2: the same shape produced by the real recording path (all fallback).
  resetShadow()
  for i = 1, 3 do
    V.evaluate(WHALE, MAHARISHI, specFor("dungeon"), nil, "feet", totals48())
  end
  local driven = slash("shadow")
  has(driven, "pairs checked: 3  (leveling 0, dungeon 3, raid 0)", "G2. driven all-fallback total")
  has(driven, "moved: 0 of 3", "G2. driven all-fallback moved 0")
  has(driven, "  UPGRADE -> UPGRADE" .. FB .. ": 3", "G2. driven all-fallback matrix cell")
  has(driven, "fallback reasons:\n  moves_unpriced: 3",
    "G2. the driven all-fallback run prints its reasons line")
  has(driven, "moved pairs (oldest first; showing 0 of 0 buffered, 0 moved in total):",
    "G2. the driven all-fallback run has no moved pairs")
  local dRows = bracketRows(driven)
  local d49 = nil
  if dRows ~= nil then
    for _, r in ipairs(dRows) do if r.label == "45-49" then d49 = r end end
  end
  check(d49 ~= nil and d49.pairs == 3 and d49.priced == 0 and d49.fallback == 3,
    "G2. the driven run's bracket row reads 3 / 0 / 3")
end

print(("touchstone_verdict_shadow_coverage_spec: %d checks, %d failed"):format(checks, failed))
os.exit(failed == 0 and 0 or 1)
