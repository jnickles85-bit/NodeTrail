-- touchstone_s4_labels_spec.lua — card t_d7cf1998 (S4, labels/UI):
-- two judgement words only ("Upgrade" / "Not an upgrade", the reason on the
-- line), the bracket line in the Upgrades panel, notifications on Upgrade
-- only, Trade-off / Downgrade / Sidegrade retired.
--
-- Design: C:/Users/Player/Jia/MightiePack/hermes-laptop/2026-12-16-s4-labels-ui-design.md
-- (lena, card t_9b7c092e), §10.1 S4-AC1 .. S4-AC10.
--
-- Run from the repo root:  lua5.1 tests/touchstone_s4_labels_spec.lua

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
local PLAYER_CLASS = { name = "Paladin", token = "PALADIN", id = 2 }
function UnitClass(unit)
  if unit == "player" then return PLAYER_CLASS.name, PLAYER_CLASS.token, PLAYER_CLASS.id end
end
local PLAYER_LEVEL = 48
function UnitLevel(unit) if unit == "player" then return PLAYER_LEVEL end end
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
  loadFile(MODELS .. "Threat.lua", "Threat.lua")
  loadFile(MODELS .. "TankAuthority.lua", "TankAuthority.lua")
  local CA = _G.ChestAdvisor
  if type(CA) == "table" and type(CA.Enable) == "function" then pcall(CA.Enable) end
  return CA
end
local pkg = { PackVersion = function() return "0.5.0" end, Models = {} }
_G.MightiePack = pkg
local CA = loadStack(pkg)
local V = _G.Verdict
local T = pkg.Models and pkg.Models.Tank
local TH = pkg.Models and pkg.Models.Threat
local TA = pkg.Models and pkg.Models.TankAuthority
local UI = CA and CA.tooltipUI
local SF = _G.StatForge
check(type(CA) == "table" and type(V) == "table" and type(UI) == "table",
  "the shipped stack loads")
check(type(T) == "table" and type(TH) == "table" and type(TA) == "table",
  "the models and the authority load")
if type(CA) ~= "table" or type(V) ~= "table" or type(UI) ~= "table" then
  print(("touchstone_s4_labels_spec: %d checks, %d failed (cannot continue)")
    :format(checks, failed))
  os.exit(1)
end

-- ── helpers ────────────────────────────────────────────────────────────────
local function plain(t)
  return (tostring(t):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end
local function linesOf(row)
  local out = {}
  for _, l in ipairs(CA.tooltipLines(row) or {}) do out[#out + 1] = plain(l.text) end
  return out
end
local function rawLines(row)
  return CA.tooltipLines(row) or {}
end
local FORBIDDEN = { "trade-off", "tradeoff", "sidegrade", "downgrade", "no change", "your call" }
local function cleanWord(label, s)
  local low = tostring(s):lower()
  for _, w in ipairs(FORBIDDEN) do
    check(low:find(w, 1, true) == nil,
      label .. ": retired word '" .. w .. "' rendered: " .. tostring(s))
  end
end
local function cleanLines(label, lines)
  local joined = table.concat(lines, "\n")
  cleanWord(label, joined)
  check(joined:find("Weights:", 1, true) == nil, label .. ": no bracket line on a tooltip")
  check(joined:find("45-49", 1, true) == nil, label .. ": no bracket key on a tooltip")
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
local function specFor(ctx, lv, posture, over)
  local s = { class = "PALADIN", weightsKey = "prot", level = lv or 48,
    context = ctx or "dungeon", role = "spell", clientRole = "TANK",
    profileSource = "talents", talentTree = "Protection",
    order = V.classRoleOrder("PALADIN", "spell"),
    tankPosture = posture }
  if type(over) == "table" then for k, v in pairs(over) do s[k] = v end end
  return s
end
local STA15 = { "Test Shoulder A", "Plate", "400 Armor", "+15 Stamina" }
local STA5  = { "Test Shoulder B", "Plate", "400 Armor", "+5 Stamina" }
local RING = { "Iridium Circle of the Bandit", "Binds when equipped", "Finger",
  "+3 Agility", "+7 Stamina", "Equip: +8 Attack Power.", "Requires Level 38" }
local VANA = { "Vanadium Loop of the Knight", "Soulbound", "Finger",
  "+5 Strength", "+9 Stamina",
  "Equip: Increases damage and healing done by magical spells and effects by up to 4.",
  "Requires Level 46" }
local function slash(msg)
  chat = {}
  local fn = SlashCmdList.CHESTADVISOR
  local ok, err = pcall(fn, msg)
  check(ok, "/up " .. tostring(msg) .. " ran: " .. tostring(err))
  return table.concat(chat, "\n")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- A. S4-AC1 — the two-word map
-- ═══════════════════════════════════════════════════════════════════════════
do
  local w = UI.words
  check(w.UPGRADE == "Upgrade", "A. UPGRADE -> Upgrade")
  check(w.NOT_UPGRADE == "Not an upgrade", "A. NOT_UPGRADE -> Not an upgrade")
  check(w.TRADE_OFF == "Not an upgrade", "A. TRADE_OFF -> Not an upgrade")
  check(w.UNKNOWN == "Can't judge", "A. UNKNOWN -> Can't judge")
  check(w.BLOCKED == "Blocked", "A. BLOCKED -> Blocked")
  check(w.DOWNGRADE == nil and w.NO_CHANGE == nil and w.SIDEGRADE == nil,
    "A. DOWNGRADE / NO_CHANGE / SIDEGRADE keys do not exist")
  local n, keys = 0, {}
  for k in pairs(w) do n = n + 1; keys[#keys + 1] = k end
  check(n == 5, "A. the words table carries exactly five keys (got " .. n .. ": "
    .. table.concat(keys, ",") .. ")")

  check(UI.word("UPGRADE") == "Upgrade" and UI.word("TRADE_OFF") == "Not an upgrade"
    and UI.word("NOT_UPGRADE") == "Not an upgrade", "A. word() maps the tokens")
  check(UI.wordFor({ verdict = "TRADE_OFF" }) == "Not an upgrade", "A. wordFor token row")
  check(UI.wordFor({ verdict = "TRADE_OFF", arbitration = { state = "SIDEGRADE" } }) == "Not an upgrade",
    "A. wordFor an arbitration SIDEGRADE row reads Not an upgrade")
  check(UI.wordFor("UPGRADE") == "Upgrade", "A. wordFor a bare token")
  check(UI.wordFor({ verdict = "UNKNOWN" }) == "Can't judge", "A. wordFor UNKNOWN")
  check(UI.entryWord({ verdict = "TRADE_OFF", arbState = "SIDEGRADE" }) == "Not an upgrade",
    "A. entryWord on a stored SIDEGRADE entry")
  check(UI.entryWord({ verdict = "UPGRADE" }) == "Upgrade", "A. entryWord on an UPGRADE entry")
  check(UI.tradeOffTail == nil, "A. tradeOffTail is retired")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- B. S4-AC2 / AC3 / AC8 — the tooltip renderer, one fixture per branch
-- ═══════════════════════════════════════════════════════════════════════════
do
  local function one(label, row, wantText, wantColour)
    local lines = linesOf(row)
    check(type(lines[1]) == "string", label .. ": a line renders")
    if wantText ~= nil then
      check(lines[1] == wantText, label .. ": line is '" .. tostring(wantText)
        .. "' (got '" .. tostring(lines[1]) .. "')")
    end
    if wantColour ~= nil then
      local raw = rawLines(row)[1]
      check(type(raw) == "table" and raw.colour == wantColour,
        label .. ": colour is " .. wantColour .. " (got " .. tostring(raw and raw.colour) .. ")")
    end
    cleanLines(label, lines)
    return lines
  end

  -- authority UPGRADE / NOT_UPGRADE clauses (S4-AC8: the clause is the model's)
  one("B. authority upgrade",
    { verdict = "UPGRADE", reason = "survival +7.3% · costs threat (-1.8%)" },
    "Upgrade — survival +7.3% · costs threat (-1.8%)", "green")
  one("B. authority not-upgrade",
    { verdict = "NOT_UPGRADE", reason = "net loss (survival -0.9% · threat -0.5%)" },
    "Not an upgrade — net loss (survival -0.9% · threat -0.5%)", "grey")
  one("B. authority veto clause",
    { verdict = "NOT_UPGRADE", reason = "better on survival (+7.5%), costs threat (-0.9%)" },
    "Not an upgrade — better on survival (+7.5%), costs threat (-0.9%)", "grey")

  -- ladder order-walk trade-off (the S4-AC3 shape: decided by ... — +A vs −B)
  one("B. ladder trade-off",
    { verdict = "TRADE_OFF", reason = "decided by Stamina [Protection (chosen)] — +5 Intellect vs −7 Stamina" },
    "Not an upgrade — decided by Stamina [Protection (chosen)] — +5 Intellect vs −7 Stamina", "grey")

  -- ladder downgrade / no change
  one("B. ladder downgrade",
    { verdict = "NOT_UPGRADE", reason = "decided by Stamina vs Wild Leather Cloak [Protection (chosen)]" },
    "Not an upgrade — decided by Stamina vs Wild Leather Cloak [Protection (chosen)]", "grey")
  one("B. ladder no change",
    { verdict = "NOT_UPGRADE", reason = "nothing ranked moves either way [Protection (chosen)]" },
    "Not an upgrade — nothing ranked moves either way [Protection (chosen)]", "grey")

  -- weighted loss and weighted zero (the S4-AC3 weighted-zero line)
  one("B. weighted loss",
    { verdict = "NOT_UPGRADE", weighted = -16, profile = "Retribution" },
    "Not an upgrade — weighted -16 [Retribution]", "grey")
  local zeroReason = V.weightedReason({ total = 0 }, { name = "Retribution" }, "no change")
  check(zeroReason == "weighted 0 [Retribution] — equal to what's equipped",
    "B. weightedReason zero line (got " .. tostring(zeroReason) .. ")")
  one("B. weighted zero",
    { verdict = "NOT_UPGRADE", reason = zeroReason },
    "Not an upgrade — weighted 0 [Retribution] — equal to what's equipped", "grey")

  -- model veto (a legacy-shaped TRADE_OFF row still reads Not an upgrade)
  one("B. model veto",
    { verdict = "TRADE_OFF",
      reason = "the tank model prices this swap as a survivability loss (health, -6.05%)" },
    nil, "grey")

  -- arbitration SIDEGRADE (with the detail view open so the survival line is
  -- not folded to the Shift marker)
  local savedShift = IsShiftKeyDown
  IsShiftKeyDown = function() return true end
  local side = one("B. arbitration SIDEGRADE",
    { verdict = "TRADE_OFF", reason = "Raid healing: inside the band either way.",
      arbitration = { state = "SIDEGRADE", context = "raid", driving = "healing" } },
    "Not an upgrade — raid healing, too close to call on output", "grey")
  IsShiftKeyDown = savedShift

  -- BLOCKED / cannot-equip / eligibility / UNKNOWN / lower-material / empty slot
  one("B. blocked", { verdict = "BLOCKED", reason = V.REASON.G0 },
    "Blocked — your two-handed weapon uses both hands.", "grey")
  one("B. cannot equip", { verdict = "UNKNOWN", reason = "cannot equip — requires level 60" },
    nil, "grey")
  local lines = linesOf({ verdict = "UNKNOWN", reason = "x" })
  check(lines[1] == "Can't judge — x", "B. unknown line (got " .. tostring(lines[1]) .. ")")
  one("B. lower material", { verdict = "NOT_UPGRADE", reason = "cloth: you're wearing plate" },
    "Not an upgrade — cloth: you're wearing plate", "grey")
  one("B. empty slot", { verdict = "UPGRADE", reason = "nothing equipped in that slot; this item would fill it" },
    "Upgrade — nothing equipped in that slot; this item would fill it", "green")

  -- S4-AC8: weighted never puts a trade list in the word slot
  local wr = UI.weighted({
    verdict = "TRADE_OFF", decidedBy = "Stamina", profile = "Protection (chosen)",
    tradeOffText = "+Intellect vs −Stamina",
  })
  check(type(wr) == "table" and wr.word == "Not an upgrade",
    "B. AC8: weighted word slot is the two-word map (got " .. tostring(wr and wr.word) .. ")")
  check(type(wr) == "table" and type(wr.head) == "string"
    and wr.head:sub(1, #"+Intellect vs −Stamina") == "+Intellect vs −Stamina",
    "B. AC8: the trade list leads the reason (got " .. tostring(wr and wr.head) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- C. S4-AC2 — legacy stored strings are cleaned on display, never migrated
-- ═══════════════════════════════════════════════════════════════════════════
do
  local l1 = linesOf({ verdict = "TRADE_OFF",
    reason = "trade-off: better on some stats, worse on others — better on X (1 vs 0)" })
  check(l1[1] == "Not an upgrade — better on some stats, worse on others — better on X",
    "C. legacy trade-off: lead stripped and the raw-values tail trimmed (got "
      .. tostring(l1[1]) .. ")")
  cleanLines("C. legacy lower", l1)

  local l2 = linesOf({ verdict = "TRADE_OFF",
    reason = "Trade-off — the tank model prices this swap as a survivability loss" })
  check(l2[1] == "Not an upgrade — the tank model prices this swap as a survivability loss",
    "C. legacy Trade-off em-dash lead stripped (got " .. tostring(l2[1]) .. ")")
  cleanLines("C. legacy emdash", l2)

  check(UI.displayReason({ verdict = "TRADE_OFF",
    reason = "trade-off: better on some stats, worse on others" })
    == "better on some stats, worse on others", "C. displayReason strips the legacy lead")
  check(UI.displayReason({ verdict = "UPGRADE", reason = "upgrade: better on Strength" })
    == "better on Strength", "C. displayReason strips the legacy upgrade: lead")
  cleanWord("C. displayReason", UI.displayReason({ verdict = "TRADE_OFF",
    reason = "Trade-off: +4 Healing Power vs −8 Spirit" }))

  -- /up log: the stored entry keeps its bytes, the chat line is clean
  ChestAdvisorDB.log = {
    { link = "|cffffffff|Hitem:1001:0:0:0:0:0:0:0|h[Old Thing]|h|r", verdict = "TRADE_OFF",
      slot = 5, slotName = "chest", at = 1797000000,
      reason = "trade-off: better on some stats, worse on others — better on Intellect (1 vs 0)" },
    { link = "|cffffffff|Hitem:1002:0:0:0:0:0:0:0|h[Older Thing]|h|r", verdict = "TRADE_OFF",
      arbState = "SIDEGRADE", slot = 5, slotName = "chest", at = 1797000000,
      reason = "Trade-off — the model was declined" },
  }
  local out = slash("log")
  check(out:find("Old Thing", 1, true) ~= nil, "C. /up log lists the stored entry")
  cleanWord("C. /up log", out)
  check(out:find("Not an upgrade", 1, true) ~= nil, "C. /up log prints Not an upgrade")
  ChestAdvisorDB.log = nil
end

-- ═══════════════════════════════════════════════════════════════════════════
-- D. S4-AC2 — rowText headlines carry no verdict-word lead
-- ═══════════════════════════════════════════════════════════════════════════
do
  local LEAD = { "Trade-off", "Sidegrade", "Upgrade", "Not an upgrade", "No change", "Downgrade" }
  local function head(label, row, wantText)
    local h, d = UI.rowText(row)
    check(type(h) == "string", label .. ": a headline")
    if wantText ~= nil then
      check(h == wantText, label .. ": headline '" .. tostring(wantText) .. "' (got '"
        .. tostring(h) .. "')")
    end
    if type(h) == "string" then
      for _, w in ipairs(LEAD) do
        check(h:sub(1, #w) ~= w, label .. ": headline does not lead with '" .. w .. "': " .. h)
      end
      cleanWord(label .. " headline", h)
    end
    if type(d) == "string" then cleanWord(label .. " detail", d) end
    return h, d
  end

  head("D. arbitrated SIDEGRADE", { verdict = "TRADE_OFF",
    arbitration = { state = "SIDEGRADE", context = "raid", driving = "healing" } },
    "raid healing, too close to call on output.")
  head("D. arbitrated upgrade", { verdict = "UPGRADE",
    arbitration = { state = "UPGRADE", context = "dungeon", driving = "crit" } },
    "dungeon healing, decided by the crit chance it carries.")
  local j1 = { gain = 4, gainLabel = "Healing Power", loss = 8, lossLabel = "Spirit" }
  head("D. reverse tier", { verdict = "TRADE_OFF", judgement = { reverseTiered = j1 } },
    "+4 Healing Power doesn't outweigh −8 Spirit.")
  local j2 = { gain = 28, gainWord = "Intellect", loss = 12, word = "Healing", pool = 62 }
  head("D. mirror fence", { verdict = "TRADE_OFF", judgement = { mirrorFenced = j2 } },
    "+28 Intellect against −12 Healing — too close for the top-stat rule to settle.")
  head("D. weighted ahead", { verdict = "UPGRADE", weighted = 12 },
    "ahead on the weighted total (+12).")
  head("D. weighted behind", { verdict = "NOT_UPGRADE", weighted = -12 },
    "behind on the weighted total (-12).")
  head("D. weighted level", { verdict = "NOT_UPGRADE", weighted = 0 },
    "the weighted total is level (0).")
  head("D. no change", { verdict = "NOT_UPGRADE", orderOutcome = "no change" },
    "nothing ranked moves either way.")
  head("D. decided-by upgrade", { verdict = "UPGRADE", decidedBy = "Stamina" },
    "decided by Stamina.")
  head("D. decided-by downgrade", { verdict = "NOT_UPGRADE", decidedBy = "Stamina" },
    "decided by Stamina.")
  head("D. tiebreak", { verdict = "UPGRADE", tiebreak = "+64 Armor, +2 Stamina" },
    "decided by the tiebreaker (+64 Armor, +2 Stamina).")
  head("D. plain trade", { verdict = "TRADE_OFF",
    judgement = { sized = { gains = { { amount = 4, label = "Healing Power" } },
      losses = { { amount = 8, label = "Spirit" } } } } },
    "+4 Healing Power vs −8 Spirit.")
  -- a legacy stored tradeOffText on the row is stripped too
  local h = head("D. legacy trade text", { verdict = "TRADE_OFF",
    tradeOffText = "Trade-off: +4 Healing Power vs −8 Spirit" },
    "+4 Healing Power vs −8 Spirit.")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- E. S4-AC5 — the bracket line (panel only, never a tooltip)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local function weightsFor(class, gear, ctx, posture, lv)
    PLAYER_CLASS = class
    PLAYER_LEVEL = lv or 48
    ChestAdvisorDB = freshDB()
    ChestAdvisorDB.gearFor = gear
    ChestAdvisorDB.context = ctx or "dungeon"
    ChestAdvisorDB.tankPosture = posture
    return CA.weightsLine()
  end
  local PAL = { name = "Paladin", token = "PALADIN", id = 2 }
  local WAR = { name = "Warrior", token = "WARRIOR", id = 1 }
  check(weightsFor(PAL, "prot", "dungeon", "balanced")
      == "Weights: level 45-49 · dungeon · posture Balanced",
    "E. PALADIN prot L48 dungeon balanced (got "
      .. tostring(weightsFor(PAL, "prot", "dungeon", "balanced")) .. ")")
  check(weightsFor(PAL, "prot", "dungeon", "survival-first")
      == "Weights: level 45-49 · dungeon · posture Survival-first",
    "E. posture label Survival-first")
  check(weightsFor(PAL, "prot", "dungeon", "threat-first")
      == "Weights: level 45-49 · dungeon · posture Threat-first",
    "E. posture label Threat-first")
  check(weightsFor(PAL, "prot", "raid", "balanced")
      == "Weights: level 45-49 · raid · posture Balanced", "E. context word follows")
  local holyLine = weightsFor(PAL, "holy", "dungeon", "balanced")
  check(holyLine == "Weights: priority ladder · dungeon",
    "E. HOLY paladin: priority ladder (got " .. tostring(holyLine) .. ")")
  -- Card t_48df0c04: WARRIOR prot is owned by the Tank authority now, so the
  -- pure read answers the bracket form with the spec's own key (no posture
  -- field on weightsFor). The weightsLine path for a WARRIOR is pinned with the
  -- client class switched in touchstone_s3_tank_authority_rest_spec section B.
  local warSpec = { class = "WARRIOR", weightsKey = "prot", level = 48,
    context = "dungeon", role = "melee", clientRole = "TANK" }
  local warW = TA.weightsFor(warSpec)
  check(type(warW) == "table" and warW.mode == "bracket" and warW.bracket == "45-49"
      and warW.level == 48 and warW.weightsKey == "prot" and warW.posture == nil,
    "E. WARRIOR prot: the Tank authority owns it now (t_48df0c04) — bracket, own key, no posture"
      .. " (got " .. tostring(warW and warW.weightsKey) .. ")")
  check(TA.weightsFor({ class = "WARRIOR", weightsKey = "arms", level = 48,
      context = "dungeon", role = "melee", clientRole = "DAMAGER" }) == nil,
    "E. WARRIOR arms: the Tank authority declines (a physical profile, ladder/tier line)")
  check(TA.weightsFor({ class = "PALADIN", weightsKey = "feral_bear", level = 48,
      context = "dungeon", role = "melee", clientRole = "TANK" }) == nil,
    "E. PALADIN feral_bear: class-first — the bear key is not a paladin key, the authority declines")
  check(weightsFor(PAL, "prot", "dungeon", nil)
      == "Weights: level 45-49 · dungeon · posture Balanced",
    "E. absent posture reads as Balanced (got "
      .. tostring(weightsFor(PAL, "prot", "dungeon", nil)) .. ")")
  -- Re-pinned by the S3 tank-rest card (t_548679f5, design t_6468ba77 D12):
  -- the two extra PALADIN tank keys are owned by the Tank authority, so the
  -- panel line is the bracket line with the posture clause (posture is live
  -- for all three paladin tank keys).
  check(weightsFor(PAL, "prot_defensive", "dungeon", "balanced")
      == "Weights: level 45-49 · dungeon · posture Balanced",
    "E. prot_defensive: bracket line + posture clause (got "
      .. tostring(weightsFor(PAL, "prot_defensive", "dungeon", "balanced")) .. ")")
  check(weightsFor(PAL, "prot_offensive", "dungeon", "balanced")
      == "Weights: level 45-49 · dungeon · posture Balanced",
    "E. prot_offensive: bracket line + posture clause (got "
      .. tostring(weightsFor(PAL, "prot_offensive", "dungeon", "balanced")) .. ")")

  -- the authority read is pure: no totals, no judge, no client read
  PLAYER_CLASS = PAL
  PLAYER_LEVEL = 48
  ChestAdvisorDB = freshDB()
  ChestAdvisorDB.gearFor = "prot"
  ChestAdvisorDB.context = "dungeon"
  local spec = CA.buildSpec()
  local wf = TA.weightsFor(spec)
  check(type(wf) == "table" and wf.mode == "bracket" and wf.bracket == "45-49"
    and wf.level == 48 and wf.weightsKey == "prot",
    "E. TankAuthority.weightsFor answers the bracket form")
  local reads, judges = 0, 0
  local origRT, origTJ = T.ReadTotals, TH.judge
  T.ReadTotals = function(...) reads = reads + 1; return origRT(...) end
  TH.judge = function(...) judges = judges + 1; return origTJ(...) end
  TA.weightsFor(spec)
  T.ReadTotals, TH.judge = origRT, origTJ
  check(reads == 0 and judges == 0,
    "E. weightsFor is pure (reads=" .. reads .. " judges=" .. judges .. ")")
  check(TA.weightsFor({ class = "PALADIN", weightsKey = "holy", level = 48 }) == nil,
    "E. weightsFor answers nil when the ladder decides")

  -- the panel draws it, and the drawn label is the state
  ChestAdvisorDB = freshDB()
  ChestAdvisorDB.gearFor = "prot"
  ChestAdvisorDB.context = "dungeon"
  ChestAdvisorDB.tankPosture = "balanced"
  check(type(SF) == "table" and type(SF.ShowMain) == "function",
    "E. StatForge UI is loaded")
  SF.ShowMain("upgrades")
  local st = SF.UpgradesTabState()
  check(st.weightsLine == "Weights: level 45-49 · dungeon · posture Balanced",
    "E. UpgradesTabState().weightsLine equals the drawn line (got "
      .. tostring(st.weightsLine) .. ")")
  check(st.weightsLineShown == true, "E. weightsLineShown is true")
  -- and no tooltip of a bracketed spec carries the line
  local rows = 0
  for _, pair in ipairs({ { STA15, STA5 }, { RING, VANA } }) do
    local v, r, d = V.evaluate(pair[1], pair[2], specFor("dungeon", 48, "balanced"), nil, "Shoulder", totalsAt(48))
    local row = { verdict = v, reason = r }
    local ls = linesOf(row)
    cleanLines("E. tooltip " .. tostring(v), ls)
    rows = rows + 1
  end
  check(rows == 2, "E. two tooltip fixtures checked for the bracket key")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- F. S4-AC6 — the panel's vocabulary
-- ═══════════════════════════════════════════════════════════════════════════
do
  if type(SF) == "table" and type(SF.UpgradesTabSetFilter) == "function" then
    SF.UpgradesTabSetFilter("all")
    check(SF.UpgradesTabState().toggleLabel == "Showing: All", "F. Showing: All")
    SF.UpgradesTabSetFilter("upgrade")
    check(SF.UpgradesTabState().toggleLabel == "Showing: Upgrades", "F. Showing: Upgrades")
    SF.UpgradesTabSetFilter("notupgrade")
    check(SF.UpgradesTabState().toggleLabel == "Showing: Not an upgrade", "F. Showing: Not an upgrade")
    check(SF.UpgradesTabState().filter == "NOTUPGRADE", "F. not-upgrade filter key is NOTUPGRADE")
    SF.UpgradesTabSetFilter("unknown")
    check(SF.UpgradesTabState().toggleLabel == "Showing: Can't judge", "F. Showing: Can't judge")
    SF.UpgradesTabSetFilter("tradeoff")
    check(SF.UpgradesTabState().toggleLabel == "Showing: Not an upgrade"
      and SF.UpgradesTabState().filter == "NOTUPGRADE", "F. tradeoff alias lands on not-upgrade")
    SF.UpgradesTabSetFilter("refused")
    check(SF.UpgradesTabState().toggleLabel == "Showing: Not an upgrade"
      and SF.UpgradesTabState().filter == "NOTUPGRADE", "F. refused alias lands on not-upgrade")
    SF.UpgradesTabSetFilter("all")
  else
    check(false, "F. UpgradesTab filter API is present")
  end

  -- the summary adds notUpgrade; the buckets add up
  local W = rawget(_G, "MightiePack") and _G.MightiePack.Window or nil
  W = W or rawget(_G, "Window")
  local saved = CA.getVerdicts
  CA.getVerdicts = function()
    return {
      ["a"] = { verdict = "UPGRADE" },
      ["b"] = { verdict = "TRADE_OFF" },
      ["c"] = { verdict = "NOT_UPGRADE" },
      ["d"] = { verdict = "UNKNOWN" },
      ["e"] = { verdict = "BLOCKED" },
    }
  end
  local sum = nil
  if type(W) ~= "table" or type(W.Summary) ~= "function" then
    -- the window owns W.Summary; this spec's slice does not load the pack's
    -- window, so load the three files it needs on demand.
    for _, rel in ipairs({ "Core.lua", "Theme.lua", "Window.lua" }) do
      local chunk = loadfile(root .. "/MightiePack/" .. rel)
      if chunk then pcall(chunk, "MightiePack", pkg) end
    end
    W = pkg.Window or W
  end
  if type(W) == "table" and type(W.Summary) == "function" then sum = W.Summary() end
  CA.getVerdicts = saved
  check(type(sum) == "table", "F. W.Summary() answers")
  if type(sum) == "table" then
    check(sum.upgrade == 1 and sum.tradeoff == 1 and sum.refused == 1
      and sum.unknown == 1 and sum.blocked == 1, "F. summary buckets")
    check(sum.notUpgrade == sum.tradeoff + sum.refused,
      "F. notUpgrade == tradeoff + refused (got " .. tostring(sum.notUpgrade) .. ")")
    check(sum.upgrade + sum.notUpgrade + sum.unknown + sum.blocked == sum.total,
      "F. the tiles add up to the total")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- G. S4-AC4 — markers on UPGRADE only
-- ═══════════════════════════════════════════════════════════════════════════
do
  check(CA.markerGlyphs.upgrade == "+", "G. the upgrade glyph is +")
  check(CA.markerGlyphs.tradeoff == nil, "G. the trade-off glyph is gone")
  local L = "|cffffffff|Hitem:9001:0:0:0:0:0:0:0|h[Mark Fixture]|h|r"
  CA._judgements = CA._judgements or {}
  local function kindFor(verdict)
    CA._judgements[L] = { verdict = verdict, __epoch = CA._judgeEpoch }
    local ok, k = pcall(CA._markKind, L)
    if not ok then return "ERR:" .. tostring(k) end
    return k
  end
  check(kindFor("UPGRADE") == "arrow", "G. _markKind: UPGRADE -> arrow")
  check(kindFor("TRADE_OFF") == nil, "G. _markKind: TRADE_OFF -> nil")
  check(kindFor("NOT_UPGRADE") == nil, "G. _markKind: NOT_UPGRADE -> nil")
  check(kindFor("UNKNOWN") == nil, "G. _markKind: UNKNOWN -> nil")
  check(kindFor("BLOCKED") == nil, "G. _markKind: BLOCKED -> nil")
  CA._judgements[L] = { verdict = "TRADE_OFF", __epoch = CA._judgeEpoch }
  check(CA._isUpgrade(L) == false, "G. _isUpgrade: TRADE_OFF -> false")
  CA._judgements[L] = { verdict = "UNKNOWN", __epoch = CA._judgeEpoch }
  check(CA._isUpgrade(L) == nil, "G. _isUpgrade: UNKNOWN -> nil")
  CA._judgements[L] = { verdict = "UPGRADE", __epoch = CA._judgeEpoch }
  check(CA._isUpgrade(L) == true, "G. _isUpgrade: UPGRADE -> true")
  CA._judgements[L] = nil

  if type(CA.questState) == "function" then
    local qs = CA.questState()
    check(type(qs) == "table" and qs.tradeoffs == nil, "G. questState() has no tradeoffs counter")
  end

  -- source guards: the chip locals and the retired word are gone
  local f = io.open(TOUCH .. "ChestAdvisor/ChestAdvisor.lua", "r")
  local srcText = f and f:read("*a") or ""
  if f then f:close() end
  check(srcText:find("local TRADEOFF_", 1, true) == nil, "G. no TRADEOFF_ locals in ChestAdvisor.lua")
  check(srcText:find('markerGlyphs = { upgrade = "+", tradeoff', 1, true) == nil,
    "G. markerGlyphs carries no tradeoff key")
  check(srcText:find("function TOOLTIP_UI.tradeOffTail", 1, true) == nil
    and srcText:find("TOOLTIP_UI.tradeOffTail(", 1, true) == nil,
    "G. tradeOffTail is gone from the source")
  check(srcText:find("TRADEOFF_R", 1, true) == nil
    or srcText:find("local TRADEOFF_R", 1, true) == nil, "G. the chip colour locals are gone")
  check(srcText:find('words.SIDEGRADE', 1, true) == nil, "G. words.SIDEGRADE is gone")
  check(srcText:find('words.DOWNGRADE', 1, true) == nil, "G. words.DOWNGRADE is gone")
  check(srcText:find('words.NO_CHANGE', 1, true) == nil, "G. words.NO_CHANGE is gone")

  -- the overlays: no OS?, no off-spec trade-off line
  local off = io.open(root .. "/MightiePack/Modules/OffSpec/Core.lua", "r")
  local offText = off and off:read("*a") or ""
  if off then off:close() end
  check(offText:find('"trade-off"', 1, true) == nil, "G. OffSpec has no trade-off kind word")
  local lr = io.open(root .. "/MightiePack/Modules/LootRoll/Core.lua", "r")
  local lrText = lr and lr:read("*a") or ""
  if lr then lr:close() end
  check(lrText:find('or "OS?"', 1, true) == nil, "G. LootRoll has no OS? tag branch")
  local qr = io.open(root .. "/MightiePack/Modules/QuestRewards/Core.lua", "r")
  local qrText = qr and qr:read("*a") or ""
  if qr then qr:close() end
  check(qrText:find('or "OS?"', 1, true) == nil, "G. QuestRewards has no OS? tag branch")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- H. S4-AC7 — Upgrades-only mode: UPGRADE only
-- ═══════════════════════════════════════════════════════════════════════════
do
  local saved = UI.detail
  local function withDetail(mode)
    ChestAdvisorDB.tooltip = { detail = mode }
  end
  withDetail("upgrades")
  local tLines = linesOf({ verdict = "TRADE_OFF", reason = "decided by Stamina [Protection (chosen)]" })
  check(#tLines == 0, "H. upgrades mode: a TRADE_OFF row yields no line")
  local nLines = linesOf({ verdict = "NOT_UPGRADE", reason = "decided by Stamina [Protection (chosen)]" })
  check(#nLines == 0, "H. upgrades mode: a NOT_UPGRADE row yields no line")
  local uLines = linesOf({ verdict = "UPGRADE", reason = "better on Strength" })
  check(#uLines >= 1 and uLines[1]:sub(1, 7) == "Upgrade", "H. upgrades mode: an UPGRADE row keeps its line")
  withDetail("full")
  check(UI.detail() == "full", "H. detail restored")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- I. S4-AC2 — help / settings strings
-- ═══════════════════════════════════════════════════════════════════════════
do
  local help = slash("help")
  check(help:find("A green arrow marks an upgrade. Nothing is marked when an item is not an upgrade.", 1, true) ~= nil,
    "I. the help marks sentence is the new one")
  check(help:find("an amber square", 1, true) == nil, "I. the help no longer mentions the amber square")
  check(help:find("a trade-off, or no mark", 1, true) == nil, "I. the /up rescan help no longer names a trade-off")
  check(help:find("(an upgrade, or no mark)", 1, true) ~= nil, "I. the /up rescan help reads (an upgrade, or no mark)")

  local f = io.open(TOUCH .. "OptionsTab.lua", "r")
  local opt = f and f:read("*a") or ""
  if f then f:close() end
  check(opt:find("Colorblind-safe markers (+ on upgrades)", 1, true) ~= nil,
    "I. the glyphs setting label is reworded")
  check(opt:find("nothing is marked when an item is not an upgrade.", 1, true) ~= nil,
    "I. the About text is reworded")
  check(opt:find("call out Off-spec upgrades and trade-offs", 1, true) == nil,
    "I. the off-spec description no longer names trade-offs")
  local ui = io.open(TOUCH .. "UI.lua", "r")
  local uit = ui and ui:read("*a") or ""
  if ui then ui:close() end
  check(uit:find("an amber |cffffffffsquare|r", 1, true) == nil,
    "I. the window About text no longer mentions the amber square")
  check(uit:find("Nothing is marked when an item is not an upgrade.", 1, true) ~= nil,
    "I. the window About text carries the new sentence")

  -- Pack Settings (MightiePack/Options.lua, shipped .toc:58) carries its own
  -- hover tooltips, and Vera F1 (card t_06d60235) measured three of them still
  -- naming the retired amber badge / OS? pill / off-spec trade-off. Pin the
  -- three byte-exact and scan every tip line in the source for the retired
  -- words, so none of the three strings can come back.
  local of = io.open(root .. "/MightiePack/Options.lua", "r")
  local ops = of and of:read("*a") or ""
  if of then of:close() end
  check(ops ~= "", "I. MightiePack/Options.lua is readable")
  check(ops:find("Marks Group Loot Roll popups with Touchstone's green upgrade arrow while the roll timer is up. Applies immediately; on by default.", 1, true) ~= nil,
    "I. Options.lua dungeon loot roll tip is the new string")
  check(ops:find("Stamps a sky-blue OS+ pill on Quest Turn-in and Quest Log reward icons when a reward is an upgrade for your configured Off-spec. Applies live; on by default.", 1, true) ~= nil,
    "I. Options.lua quest reward off-spec tip is the new string")
  check(ops:find("Optional second spec for this character (also /mp offspec <spec|off>). When an item is not a Main-spec upgrade, tooltips call out Off-spec upgrades so hybrids do not vendor off-spec gear. Applies live.", 1, true) ~= nil,
    "I. Options.lua off-spec tip is the new string")
  local TIP_BAD = { "trade-off", "tradeoff", "sidegrade", "downgrade", "no change",
    "your call", "os?", "amber" }
  local tipLines = 0
  for line in ops:gmatch("[^\n]+") do
    if line:find("tip(self", 1, true) and not line:find("function tip", 1, true) then
      tipLines = tipLines + 1
      local low = line:lower()
      for _, w in ipairs(TIP_BAD) do
        check(low:find(w, 1, true) == nil,
          "I. Options.lua tip names retired '" .. w .. "': " .. line)
      end
    end
  end
  check(tipLines >= 9, "I. Options.lua tip lines scanned (got " .. tipLines .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- J. S4-AC9 — profile name
-- ═══════════════════════════════════════════════════════════════════════════
do
  local function specName(list, key)
    for _, e in ipairs(list or {}) do
      if e.key == key then return e.name, e end
    end
  end
  local pn = specName(CA.GEAR_SPECS.PALADIN, "prot")
  check(pn == "Protection", "J. GEAR_SPECS.PALADIN[prot].name == Protection (got " .. tostring(pn) .. ")")
  local wn = specName(CA.GEAR_SPECS.WARRIOR, "prot")
  check(wn == "Protection", "J. GEAR_SPECS.WARRIOR[prot].name == Protection (got " .. tostring(wn) .. ")")

  for _, ctx in ipairs({ "raid", "dungeon", "leveling" }) do
    for _, cls in ipairs({ "PALADIN", "WARRIOR" }) do
      local s = specFor(ctx, 48, "balanced", {
        class = cls, role = cls == "PALADIN" and "spell" or "melee",
        order = V.classRoleOrder(cls, cls == "PALADIN" and "spell" or "melee") })
      local p = V.profileFor(s)
      check(type(p) == "table" and p.name == "Protection",
        "J. " .. cls .. " " .. ctx .. " order-profile name is Protection (got "
          .. tostring(type(p) == "table" and p.name) .. ")")
    end
  end
  -- the base (raid) profile still carries the provenance variant
  check(type(V.WEIGHTS.PALADIN.prot) == "table" and V.WEIGHTS.PALADIN.prot.variant == "Balanced",
    "J. PALADIN prot base profile variant stays Balanced")
  check(type(V.WEIGHTS.WARRIOR.prot) == "table" and V.WEIGHTS.WARRIOR.prot.variant == "Balanced",
    "J. WARRIOR prot base profile variant stays Balanced")

  -- the L48 Prot fallback reason reads [Protection (chosen)]: a Threat-refused
  -- word (spell penetration) — S5 makes the Intellect pair an authority answer
  -- with the tail, so the fallback is cut over to a word the Threat model
  -- still refuses at L48 (axis threat).
  local PEN = { "Test Shoulder Pen", "Plate", "400 Armor", "+5 Spell Penetration" }
  local PLAIN = { "Test Shoulder Plain", "Plate", "400 Armor" }
  local s = specFor("dungeon", 48, "balanced", { profileSource = "chosen" })
  local v, r = V.evaluate(PEN, PLAIN, s, nil, "Shoulder", totalsAt(48))
  check(type(r) == "string" and r:find("[Protection (chosen)]", 1, true) ~= nil,
    "J. the ladder fallback reason reads [Protection (chosen)] (" .. tostring(v) .. " | " .. tostring(r) .. ")")
  check(type(r) == "string" and r:find("Protection (Balanced)", 1, true) == nil,
    "J. no (Balanced) in the ladder reason")
  check(type(r) == "string" and r:find(" — judged by priority — spell penetration not measured for tanks", 1, true) ~= nil,
    "J. the fallback carries the A3 sentence naming the refusing word (" .. tostring(r) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- K. S4-AC10 — frozen strings and tokens
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- The gate's clause grammar is byte-identical (S2 §4.2 rows).
  local g = TH.postureVerdict("survival-first", { margin = 0.073, band = 0.0005 },
    { margin = -0.018, band = 0.0005 }, "dungeon")
  check(type(g) == "table" and g.upgrade == true
    and g.reason == "Upgrade — survival +7.3% · costs threat (-1.8%)",
    "K. posture gate upgrade clause (got " .. tostring(g and g.reason) .. ")")
  local gv = TH.postureVerdict("balanced", { margin = 0.075, band = 0.0005 },
    { margin = -0.009, band = 0.0005 }, "dungeon")
  check(type(gv) == "table" and gv.upgrade == false
    and gv.reason == "Not an upgrade — better on survival (+7.5%), costs threat (-0.9%)",
    "K. posture gate veto clause (got " .. tostring(gv and gv.reason) .. ")")
  local g2 = TH.postureVerdict("balanced", { margin = -0.009, band = 0.0005 },
    { margin = -0.005, band = 0.0005 }, "dungeon")
  check(type(g2) == "table" and g2.upgrade == false
    and g2.reason == "Not an upgrade — net loss (survival -0.9% · threat -0.5%)",
    "K. posture gate net-loss clause (got " .. tostring(g2 and g2.reason) .. ")")

  -- Tokens unchanged: a control sweep of evaluate on the authority scope.
  local tokens = {}
  local pairsToTry = {
    { STA15, STA5 }, { STA5, STA15 }, { RING, VANA }, { VANA, RING },
  }
  for i, p in ipairs(pairsToTry) do
    local v, r, d = V.evaluate(p[1], p[2], specFor("dungeon", 48, "balanced"), nil,
      i <= 2 and "Shoulder" or "Finger", totalsAt(48))
    tokens[#tokens + 1] = v
    check(v == "UPGRADE" or v == "NOT_UPGRADE",
      "K. authority token is UPGRADE or NOT_UPGRADE (case " .. i .. ": " .. tostring(v) .. ")")
    check(type(d) == "table" and type(d.tankAuthority) == "table",
      "K. the authority record is on the detail (case " .. i .. ")")
    local row = { verdict = v, reason = r }
    local line = linesOf(row)[1]
    local word = v == "UPGRADE" and "Upgrade" or "Not an upgrade"
    check(type(line) == "string" and line:sub(1, #word) == word,
      "K. tooltip leads with the token's word (case " .. i .. ": " .. tostring(line) .. ")")
    check(type(line) == "string" and line:sub(#word + 6) == r,
      "K. renderer adds only the word and the em dash (case " .. i .. ")")
  end
  check(#tokens == 4, "K. the token sweep ran four cases")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- L. Vera F1 follow-ups (card t_06d60235) — N1 survival tie sentence, N2 dead
--    `no change` head branch
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- N1: equal Stamina and Armor on an arbitration SIDEGRADE reads one plain
  -- sentence; the retired phrase is gone.
  local tie = UI.survivalLine({ state = "SIDEGRADE",
    survival = { dHP = 0, dMitigation = 0 } })
  check(tie == "Survival: health and damage taken are a wash either way.",
    "L. N1: the equal-survival line is reworded (got " .. tostring(tie) .. ")")
  cleanWord("L. N1 tie", tie)
  local move = UI.survivalLine({ state = "SIDEGRADE",
    survival = { dHP = 40, dMitigation = -0.002 } })
  check(move == "Survival: +40 health, 0.2 % more damage taken — a wash either way.",
    "L. N1: a moving survival line keeps its numbers (got " .. tostring(move) .. ")")
  check(UI.survivalLine({ state = "UPGRADE",
    survival = { dHP = 0, dMitigation = 0 } }) == nil,
    "L. N1: survivalLine answers SIDEGRADE only")

  -- the same tie through the whole tooltip surface (Shift = detail view)
  local savedShiftL = IsShiftKeyDown
  IsShiftKeyDown = function() return true end
  local tieLines = linesOf({ verdict = "TRADE_OFF",
    reason = "Raid healing: inside the band either way.",
    arbitration = { state = "SIDEGRADE", context = "raid", driving = "healing",
      survival = { dHP = 0, dMitigation = 0 } } })
  IsShiftKeyDown = savedShiftL
  cleanLines("L. N1 tooltip", tieLines)
  check(table.concat(tieLines, "\n"):find(
      "Survival: health and damage taken are a wash either way.", 1, true) ~= nil,
    "L. N1: the tooltip prints the reworded survival line")

  -- N2: a hand-built row carrying decidedBy + orderOutcome "no change" (the
  -- only shape that could reach the deleted branch) now renders the decided-by
  -- head; a live no-change order row carries no decidedBy at all.
  local hand = UI.weighted({ verdict = "NOT_UPGRADE", decidedBy = "Stamina",
    orderOutcome = "no change", profile = "Protection" })
  check(type(hand) == "table" and hand.word == "Not an upgrade",
    "L. N2: the hand-built row keeps the two-word word (got "
      .. tostring(hand and hand.word) .. ")")
  check(type(hand) == "table" and hand.head == "decided by Stamina [Protection]",
    "L. N2: the head is the decided-by line (got " .. tostring(hand and hand.head) .. ")")
  if type(hand) == "table" and type(hand.head) == "string" then
    cleanWord("L. N2 head", hand.head)
  end

  local f = io.open(TOUCH .. "ChestAdvisor/ChestAdvisor.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check(src:find('row.verdict == "NOT_UPGRADE" and row.orderOutcome == "no change"', 1, true) == nil,
    "L. N2: the dead no-change branch is deleted from TOOLTIP_UI.weighted")
  check(src:find('head = "no change"', 1, true) == nil,
    "L. N2: no head literal 'no change' remains in the source")
  check(src:find('"health and damage taken are a wash either way."', 1, true) ~= nil,
    "L. N1: the reworded survival sentence is in the shipped source")
  check(src:find('"no change to health or damage taken"', 1, true) == nil,
    "L. N1: the old survival sentence is gone from the shipped source")

  -- B4-23 (F-09, ruling B4-C3): intentional vocabulary divergence across surfaces.
  -- ChestAdvisor renders SIDEGRADE as "Not an upgrade" (S4 two-word UI ruling),
  -- whereas Arbitration.lua's FLIP_WORDS keeps "a sidegrade" and ProofInspector
  -- renders "Sidegrade" for the detailed inspection panel.
  check(src:find('NOT_UPGRADE = "Not an upgrade"', 1, true) ~= nil,
    "B4-23: ChestAdvisor keeps S4 wording 'Not an upgrade'")
  local af = io.open(TOUCH .. "ChestAdvisor/Arbitration.lua", "r")
  local asrc = af and af:read("*a") or ""
  if af then af:close() end
  check(asrc:find('SIDEGRADE = "a sidegrade"', 1, true) ~= nil,
    "B4-23: Arbitration.lua intentionally retains 'a sidegrade' in FLIP_WORDS")
  local pf = io.open(root .. "/MightiePack/Modules/ProofInspector/Core.lua", "r")
  local psrc = pf and pf:read("*a") or ""
  if pf then pf:close() end
  check(psrc:find('"Sidegrade"', 1, true) ~= nil,
    "B4-23: ProofInspector intentionally retains 'Sidegrade' label")
end

print(("touchstone_s4_labels_spec: %d checks, %d failed"):format(checks, failed))
if failed > 0 then os.exit(1) end
