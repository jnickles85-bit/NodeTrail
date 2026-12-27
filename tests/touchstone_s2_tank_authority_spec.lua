-- touchstone_s2_tank_authority_spec.lua — verdict core S2 (card t_794d4051):
-- THE TANK AUTHORITY for a Protection paladin's priced armour pairs.
--
-- Design: `2026-12-16-s2-tank-authority-design.md` (lena, card t_d72bccbe),
-- sections 3-11; director rulings D12(a)/(b) on the card. For a pair
-- `TankAuthority.owns(spec, slotWord)` is true for (PALADIN + weightsKey
-- "prot" + a string, non-weapon slot word + LEGACY_ORDER_DECIDES false), the
-- verdict is the posture gate `Threat.postureVerdict(posture, survivalAxis,
-- threatAxis, context)` over `Tank.judge(..., { am1 = true })` and
-- `Threat.judge(...)`, with the A2 rule as the verdict rule (a gain needs more
-- than max(band, 0.5%); a loss is decisive below -band). The ladder stays the
-- fallback.
--
-- What this spec pins (design section 11, items 1-12):
--   A. SCOPE (AC1) — owns() matrix and byte-for-byte ladder identity for every
--      out-of-scope spec / slot.
--   B. A2 vs THE JUDGE'S STATE (AC2) — the ring pair (Tank.judge SIDEGRADE at
--      -0.913%, band 0.047% -> NOT_UPGRADE net loss); the band / 0.5% floors.
--   C. POSTURE TABLE (AC4) — every row of the A7(b) §5 table through the pure
--      gate and the evaluate-level pairs, exact token + exact tooltip line.
--   D. THREAT-NEUTRAL AXIS (AC4) — no threat word moved: margin 0, pricedMove
--      false, tNeu, non-blocking, "<tw> +0.0% (about even)".
--   E. TWO WORDS, CLAUSE REASON (AC3) — only UPGRADE / NOT_UPGRADE, the gate's
--      sentence minus its lead-in, tooltip line and pill word, d fields nil.
--   F. FALLBACK AND A3 (AC5) — the ladder unchanged plus the A3 sentence for a
--      refused WORD; structural refusals carry no sentence.
--   G. LEGACY SEAMS (AC6) — suppressed for the authority scope, live for
--      WARRIOR prot / DRUID bear.
--   H. GATES AND MATERIAL (AC7) — gates 1..8c answer first; allow() runs on the
--      authority's answer; withIgnored() attaches.
--   I. POSTURE SETTING (AC8) — key, words, default, absent-not-created,
--      invalid-repaired, /up posture strings, invalidation + scan, judge key,
--      buildSpec's three paths, /up reset, help line, read surface.
--   J. NO WEIGHTS (AC9) — WEIGHT_SCHEMA_ONLY unchanged, tankWeaponOrder
--      unchanged, BLC 0.5 on the two tank tables, no weights call on the
--      authority path.
--   K. SHADOW RETIRED (AC10) — /up shadow gone, Verdict.verdictShadow nil, no
--      wrapper, TOC clean, ChestAdvisorDB.shadow untouched.
--   L. CLIENT READS (AC4) — zero Tank.ReadTotals with a tank snapshot, at most
--      one per epoch with live-shape totals.
--
-- Fixtures: the S0 §7 L48/L49 reference totals (scaled by level/47) for the
-- evaluate-level legs; bare stat pairs through `TankAuthority.decide` for the
-- pure-table legs. Every pinned number below came from a run of this tree on
-- the Lua 5.1 binary CI uses.
-- Run from the repo root: lua5.1 tests/touchstone_s2_tank_authority_spec.lua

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
  return type(a) == "number" and type(b) == "number"
    and math.abs(a - b) <= (eps or 1e-9)
end
local function fmt(v, r) return tostring(v) .. " | " .. tostring(r):sub(1, 110) end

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
check(type(CA) == "table" and type(V) == "table" and type(V.evaluate) == "function",
  "the shipped stack loads")
check(type(T) == "table" and type(T.judge) == "function", "the Tank model is on pkg.Models")
check(type(TH) == "table" and type(TH.judge) == "function", "the Threat model is on pkg.Models")
check(type(TA) == "table" and type(TA.owns) == "function" and type(TA.decide) == "function",
  "TankAuthority is on pkg.Models")
check(V.tankAuthority == TA, "the authority is published on Verdict.tankAuthority")
if type(CA) ~= "table" or type(V) ~= "table" or type(T) ~= "table" or type(TH) ~= "table"
  or type(TA) ~= "table" then
  print(("touchstone_s2_tank_authority_spec: %d checks, %d failed (cannot continue: a module did not load)")
    :format(checks, failed))
  os.exit(1)
end

-- ── Fixtures ────────────────────────────────────────────────────────────────
-- The S0 §7 reference character scaled by level/47 (the shadow/AM1 sheet).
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
local function liveTotals(lv)
  local t = totalsAt(lv)
  t.tank = nil
  return t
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
local function war48(ctx, lv)
  return { class = "WARRIOR", weightsKey = "prot", level = lv or 48,
    context = ctx or "dungeon", role = "melee", clientRole = "TANK",
    profileSource = "talents", order = V.classRoleOrder("WARRIOR", "melee") }
end

local RING = { "Iridium Circle of the Bandit", "Binds when equipped", "Finger",
  "+3 Agility", "+7 Stamina", "Equip: +8 Attack Power.", "Requires Level 38" }
local VANA = { "Vanadium Loop of the Knight", "Soulbound", "Finger",
  "+5 Strength", "+9 Stamina",
  "Equip: Increases damage and healing done by magical spells and effects by up to 4.",
  "Requires Level 46" }

-- The owner's L48 pairs (S0 §7).
local KHAN = { "Khan's Mantle", "Soulbound", "Shoulder", "Leather", "194 Armor",
  "+12 Agility", "Durability 50 / 50" }
local PADS = { "Berylline Pads", "Soulbound", "Shoulder", "Cloth", "39 Armor",
  "+5 Stamina", "+10 Intellect",
  "Equip: Increases damage and healing done by magical spells and effects by up to 7.",
  "Durability 48 / 50" }
local CAPE = { "Darktide Cape", "Soulbound", "Back", "28 Armor", "+6 Agility", "+7 Stamina" }
local CLOAK = { "Wild Leather Cloak of the Physician", "Soulbound", "Back", "33 Armor",
  "+9 Stamina", "+5 Intellect",
  "Equip: Increases healing done by up to 8 and damage done by up to 3 for all magical spells and effects.",
  "Requires Level 45" }
local PURE_KHAN = { "Khan's Mantle (pure tank words)", "Soulbound", "Shoulder",
  "Leather", "194 Armor", "+12 Agility" }
local PURE_PADS = { "Berylline Pads (pure tank words)", "Soulbound", "Shoulder",
  "39 Armor", "+5 Stamina" }
local PURE_CAPE = { "Darktide Cape (pure tank words)", "Soulbound", "Back",
  "28 Armor", "+6 Agility", "+7 Stamina" }
local PURE_CLOAK = { "Wild Leather Cloak (pure tank words)", "Soulbound", "Back",
  "33 Armor", "+9 Stamina" }

-- The posture-table pairs (test plan item 3; tooltip lines, L48 dungeon).
local STA15 = { "Test Shoulder A", "Plate", "400 Armor", "+15 Stamina" }
local STA5  = { "Test Shoulder B", "Plate", "400 Armor", "+5 Stamina" }
local SP20  = { "Test Shoulder C", "Plate", "400 Armor",
  "Equip: Increases damage and healing done by magical spells and effects by up to 20." }
local STR1  = { "Test Shoulder D", "Plate", "400 Armor", "+1 Strength" }

local function eval(cand, eq, spec, slot, totals, api)
  return V.evaluate(cand, eq, spec, api, slot, totals)
end
local function tooltipLine(v, r)
  local row = { verdict = v, reason = r }
  local lines = CA.tooltipLines(row)
  local text = type(lines) == "table" and type(lines[1]) == "table" and lines[1].text or ""
  text = tostring(text):gsub("^|c%x%x%x%x%x%x%x%x", ""):gsub("|r$", "")
  return text, CA.tooltipUI.wordFor(row)
end
local function slash(msg)
  chat = {}
  local fn = SlashCmdList.CHESTADVISOR
  local ok, err = pcall(fn, msg)
  check(ok, "/up " .. tostring(msg) .. " ran: " .. tostring(err))
  return table.concat(chat, "\n")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- A. SCOPE (AC1)
-- ═══════════════════════════════════════════════════════════════════════════
do
  check(TA.owns(specFor(), "Shoulder") == true, "A. owns: PALADIN prot + Shoulder")
  check(TA.owns(specFor(), "Chest") == true, "A. owns: PALADIN prot + Chest")
  check(TA.owns(specFor(), "off hand") == true, "A. owns: off hand is an armour slot here")
  check(TA.owns(specFor(), "Finger") == true, "A. owns: Finger")
  check(TA.owns(specFor("dungeon", 60), "Head") == true, "A. owns: level 60 Head")

  -- S3 tank-rest re-pin (t_548679f5): PALADIN prot_defensive / prot_offensive
  -- are now owned by this authority (the S3 tank-rest spec covers them).
  -- Card t_48df0c04: the five remaining tank keys joined too — WARRIOR prot,
  -- prot_defensive, prot_offensive and DRUID feral_bear, feral_bear_offensive —
  -- each by its OWN class row (class first). The out-of-scope rows are now the
  -- non-tank keys of those classes and the other classes.
  check(TA.owns({ class = "WARRIOR", weightsKey = "prot_defensive", level = 48,
    context = "dungeon", role = "melee" }, "Shoulder") == true,
    "A. owns: WARRIOR prot_defensive is owned by the WARRIOR row (t_48df0c04)")
  check(TA.owns({ class = "WARRIOR", weightsKey = "prot_offensive", level = 48,
    context = "dungeon", role = "melee" }, "Shoulder") == true,
    "A. owns: WARRIOR prot_offensive is owned by the WARRIOR row (t_48df0c04)")
  check(TA.owns(specFor(nil, nil, nil, { weightsKey = "holy" }), "Shoulder") == false,
    "A. owns: Holy paladin is not in scope")
  check(TA.owns(specFor(nil, nil, nil, { weightsKey = "ret" }), "Shoulder") == false,
    "A. owns: Ret paladin is not in scope")
  check(TA.owns(war48(), "Shoulder") == true,
    "A. owns: WARRIOR prot is owned by the WARRIOR row (t_48df0c04)")
  check(TA.owns({ class = "DRUID", weightsKey = "feral_bear", level = 48,
    context = "dungeon", role = "melee" }, "Shoulder") == true,
    "A. owns: DRUID bear is owned by the DRUID row (t_48df0c04)")
  check(TA.owns({ class = "DRUID", weightsKey = "feral_bear_offensive", level = 48,
    context = "dungeon", role = "melee" }, "Shoulder") == true,
    "A. owns: DRUID feral_bear_offensive is owned by the DRUID row (t_48df0c04)")
  -- Class-first collision rows: the key name alone is never enough.
  check(TA.owns({ class = "WARRIOR", weightsKey = "feral_bear", level = 48,
    context = "dungeon", role = "melee" }, "Shoulder") == false,
    "A. owns: WARRIOR + feral_bear is not in scope (class first)")
  check(TA.owns({ class = "PALADIN", weightsKey = "feral_bear", level = 48,
    context = "dungeon", role = "melee" }, "Shoulder") == false,
    "A. owns: PALADIN + feral_bear is not in scope (class first)")
  check(TA.owns({ class = "DRUID", weightsKey = "prot", level = 48,
    context = "dungeon", role = "melee" }, "Shoulder") == false,
    "A. owns: DRUID + prot is not in scope (class first)")
  check(TA.owns({ class = "WARRIOR", weightsKey = "arms", level = 48,
    context = "dungeon", role = "melee" }, "Shoulder") == false,
    "A. owns: WARRIOR arms is not a tank key")
  check(TA.owns({ class = "DRUID", weightsKey = "feral_cat", level = 48,
    context = "dungeon", role = "melee" }, "Shoulder") == false,
    "A. owns: DRUID feral_cat is not a tank key")
  check(TA.owns({ class = "MAGE", weightsKey = "fire", level = 48,
    context = "dungeon", role = "spell" }, "Shoulder") == false,
    "A. owns: other classes are not in scope")
  check(TA.owns(nil, "Shoulder") == false, "A. owns: nil spec")
  check(TA.owns(specFor(), nil) == false, "A. owns: nil slot word")
  -- Phase 1B: Prot Paladin slot 16 1H ("main hand", "one-hand") is now owned;
  -- "two-hand", "ranged", and "off hand weapon" remain out of scope.
  check(TA.owns(specFor(), "main hand") == true, "A. owns: main hand is owned in Phase 1B")
  check(TA.owns(specFor(), "one-hand") == true, "A. owns: one-hand is owned in Phase 1B")
  check(TA.owns(specFor(), "MAIN HAND") == true, "A. owns: weapon slots compare lowercased (MAIN HAND)")
  check(TA.owns(specFor(), "two-hand") == false, "A. owns: two-hand remains out of scope for Prot Paladin")
  check(TA.owns(specFor(), "ranged") == false, "A. owns: ranged is a weapon slot")
  check(TA.owns(specFor(), "off hand weapon") == false, "A. owns: off hand weapon is out of scope")
  check(TA.owns(specFor(), "Ranged") == false, "A. owns: weapon slots compare lowercased (Ranged)")
  -- weightsKey resolved through Verdict.weightsKeyFor when the spec has none.
  local bareSpec = { class = "PALADIN", clientRole = "TANK", role = "spell", level = 48 }
  local wk = V.weightsKeyFor(bareSpec)
  check(TA.owns(bareSpec, "Shoulder") == (wk == "prot"),
    "A. owns: a spec without weightsKey resolves through Verdict.weightsKeyFor (got " .. tostring(wk) .. ")")
  -- LEGACY_ORDER_DECIDES switches the scope off (test instrumentation).
  V.LEGACY_ORDER_DECIDES = true
  local legOwns = TA.owns(specFor(), "Shoulder")
  V.LEGACY_ORDER_DECIDES = false
  check(legOwns == false, "A. owns: false while Verdict.LEGACY_ORDER_DECIDES is true")

  -- Out-of-scope pairs are byte-for-byte the base answer: evaluate with the
  -- authority armed and with Verdict.tankAuthority = nil must agree, and no
  -- authority field may appear in the detail.
  local function identical(label, cand, eq, spec, slot, tot)
    V.tankAuthority = nil
    local bv, br, bd = eval(cand, eq, spec, slot, tot)
    V.tankAuthority = TA
    local av, ar, ad = eval(cand, eq, spec, slot, tot)
    check(bv == av and br == ar,
      "A. " .. label .. ": byte-identical to base (" .. fmt(bv, br) .. " vs " .. fmt(av, ar) .. ")")
    check(type(ad) ~= "table" or (ad.tankAuthority == nil and ad.tankFallback == nil),
      "A. " .. label .. ": no authority record in the detail")
  end
  local T49 = totalsAt(49)
  identical("holy", RING, VANA, specFor("dungeon", 49, nil, { weightsKey = "holy" }), "Finger", T49)
  identical("ret", RING, VANA, specFor("dungeon", 49, nil, { weightsKey = "ret" }), "Finger", T49)
  -- Card t_48df0c04: warrior prot and druid bear are owned now; the
  -- out-of-scope rows of those two classes are arms / feral_cat.
  identical("warrior arms", RING, VANA, { class = "WARRIOR", weightsKey = "arms", level = 49,
    context = "dungeon", role = "melee", order = V.classRoleOrder("WARRIOR", "melee") }, "Finger", T49)
  identical("druid feral_cat", RING, VANA, { class = "DRUID", weightsKey = "feral_cat", level = 49,
    context = "dungeon", role = "melee", order = V.classRoleOrder("DRUID", "melee") }, "Finger", T49)
  -- Phase 1B: "Main Hand" / "One-Hand" are owned for Prot Paladin; "Two-Hand", "Ranged", and "Off Hand Weapon" remain out of scope.
  identical("weapon slot (two-hand)", RING, VANA, specFor("dungeon", 49), "Two-Hand", T49)
  identical("weapon slot (ranged)", RING, VANA, specFor("dungeon", 49), "Ranged", T49)
  identical("weapon slot (off hand weapon)", RING, VANA, specFor("dungeon", 49), "Off Hand Weapon", T49)
  identical("nil slot word", RING, VANA, specFor("dungeon", 49), nil, T49)
  V.LEGACY_ORDER_DECIDES = true
  identical("LEGACY_ORDER_DECIDES pair", RING, VANA, specFor("dungeon", 49), "Finger", T49)
  V.LEGACY_ORDER_DECIDES = false

  -- S3 tank-rest re-pin (t_548679f5): the two extra PALADIN tank keys answer
  -- from the authority now (design t_6468ba77); pin token, clause and the key
  -- the authority reports, and the authority record replaces the ladder's on
  -- the detail.
  -- Phase 1B re-pin (Hammer removal + Holy Strike 2.4x norm / rank curve / holy = true): Ring vs Vana threat -0.3% -> -0.4%.
  for _, row in ipairs({
    { key = "prot_defensive", clause = "net loss (survival -0.9% · threat -0.4%)" },
    { key = "prot_offensive", clause = "net loss (survival -0.9% · threat -0.4%)" },
  }) do
    local sp = specFor("dungeon", 49, nil, { weightsKey = row.key })
    local av, ar, ad = eval(RING, VANA, sp, "Finger", T49)
    check(av == "NOT_UPGRADE" and ar == row.clause,
      "A. " .. row.key .. ": the authority answers NOT_UPGRADE | " .. row.clause
        .. " (got " .. fmt(av, ar) .. ")")
    local a = type(ad) == "table" and ad.tankAuthority
    check(type(a) == "table" and a.weightsKey == row.key and a.posture == "balanced",
      "A. " .. row.key .. ": detail.tankAuthority.weightsKey = " .. row.key
        .. " (got " .. tostring(a and a.weightsKey) .. ")")
    check(type(ad) ~= "table" or ad.tankFallback == nil,
      "A. " .. row.key .. ": no tankFallback on an authority answer")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- B. THE A2 RULE OVER THE GATE, NEVER THE JUDGE'S STATE (AC2)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local spec = specFor("dungeon", 49)
  local T49 = totalsAt(49)
  local cand, eq = V.statTable(RING, "candidate"), V.statTable(VANA, "worn")
  local s = T.judge(cand, eq, spec, T49, { am1 = true })
  check(type(s) == "table", "B. Tank.judge(am1) answers the ring pair")
  check(near(s.margin * 100, -0.8750, 0.001),
    "B. Tank margin is about -0.875% (got " .. string.format("%.4f", s.margin * 100) .. ")")
  check(near(s.band * 100, 0.0356, 0.001),
    "B. Tank band is about 0.036% (got " .. string.format("%.4f", s.band * 100) .. ")")
  check(s.state == "SIDEGRADE", "B. Tank.judge's own state is SIDEGRADE (1% floor) (got " .. tostring(s.state) .. ")")
  local t = TH.judge(cand, eq, spec, T49)
  -- t_0acffaae re-pin (paladin target-avoidance channel): margin -0.401%,
  -- band 0.026% (was -0.397% / 0.027% after Phase 1B).
  check(type(t) == "table" and near(t.margin * 100, -0.401, 0.001) and near(t.band * 100, 0.026, 0.001)
      and t.state == "neg",
    "B. Threat.judge: margin about -0.401%, band 0.026%, state neg (got "
      .. string.format("%.3f / %.3f / %s", t.margin * 100, t.band * 100, tostring(t.state)) .. ")")

  local tok, clause, d = TA.decide(cand, eq, spec, T49, "Finger")
  check(tok == "NOT_UPGRADE", "B. decide: the ring pair is NOT_UPGRADE (got " .. tostring(tok) .. ")")
  check(clause == "net loss (survival -0.9% · threat -0.4%)",
    "B. decide: clause is the gate's net-loss clause (got " .. tostring(clause) .. ")")
  local a = type(d) == "table" and d.tankAuthority
  check(type(a) == "table" and a.source == "tankAuthority" and a.posture == "balanced"
      and a.upgrade == false and a.verdict == "Not an upgrade" and a.context == "dungeon"
      and a.weightsKey == "prot" and a.level == 49 and a.bracket == "45-49",
    "B. detail.tankAuthority carries the section 3.6 identity fields")
  check(type(a) == "table" and a.survival.state == "neg" and a.survival.judgeState == "SIDEGRADE"
      and type(a.survival.driving) == "string" and type(a.survival.reason) == "string"
      and type(a.survival.byContext) == "table",
    "B. survival block: A2 state neg, judge state SIDEGRADE recorded, driving/reason/byContext")
  check(type(a) == "table" and a.threat.state == "neg" and a.threat.judgeState == "neg"
      and a.threat.pricedMove == true and type(a.threat.stamp) == "table"
      and type(a.threat.reason) == "string" and type(a.threat.byContext) == "table",
    "B. threat block: state neg, judge state neg, pricedMove true, stamp table")
  check(type(a) == "table" and near(a.survival.margin, s.margin) and near(a.survival.band, s.band)
      and near(a.threat.margin, t.margin) and near(a.threat.band, t.band),
    "B. the detail's margins and bands are the models' own numbers")

  -- At the evaluate seam too: token, clause, and the detail keys left nil.
  local v, r, de = eval(RING, VANA, spec, "Finger", T49)
  check(v == "NOT_UPGRADE" and r == "net loss (survival -0.9% · threat -0.4%)",
    "B. evaluate: NOT_UPGRADE with the clause (" .. fmt(v, r) .. ")")
  check(type(de) == "table" and de.arbitration == nil and de.weighted == nil
      and de.total == nil and de.decidedBy == nil and de.orderOutcome == nil
      and de.tradeOffText == nil,
    "B. evaluate detail: arbitration/weighted/total/decidedBy/orderOutcome/tradeOffText are nil")
  local line, word = tooltipLine(v, r)
  check(line == "Not an upgrade — net loss (survival -0.9% · threat -0.4%)",
    "B. tooltip line: Not an upgrade — <clause> (got " .. tostring(line) .. ")")
  check(word == "Not an upgrade", "B. pill word: Not an upgrade (got " .. tostring(word) .. ")")

  -- The A2 floors (design D2): a gain needs > max(band, 0.5%), a loss is
  -- decisive below -band (no 1% floor, no 0.5% floor on the loss side).
  local function gate(posture, sNet, sBand, tNet, tBand, ctx)
    local g = TH.postureVerdict(posture, { margin = sNet, band = sBand },
      { margin = tNet, band = tBand }, ctx or "raid")
    return g
  end
  check(gate("balanced", 0.003, 0.0005, 0, 0.0005).upgrade == false,
    "B. A2: a +0.3% gain inside the 0.5% floor never upgrades")
  check(gate("balanced", 0.006, 0.0005, 0, 0.0005).upgrade == true,
    "B. A2: a +0.6% gain above max(band, 0.5%) upgrades")
  check(gate("balanced", 0.006, 0.008, 0, 0.0005).upgrade == false,
    "B. A2: a gain inside its own band never upgrades")
  check(gate("balanced", -0.003, 0.0005, 0, 0.0005).sNeg == true
      and gate("balanced", -0.003, 0.0005, 0, 0.0005).reason
        == "Not an upgrade — net loss (survival -0.3% · threat +0.0%)",
    "B. A2: a -0.3% loss outside its band is decisive (no 1% floor) — net loss")
  -- The pure-tank Cape at L48 dungeon is that case at the evaluate seam: Tank
  -- margin about -0.698% (band 0.073%) is a SIDEGRADE for Tank.judge (1% floor)
  -- and a decisive LOSS for the authority.
  local spec48 = specFor("dungeon", 48)
  local T48 = totalsAt(48)
  local sc = T.judge(V.statTable(PURE_CAPE, "candidate"), V.statTable(PURE_CLOAK, "worn"), spec48, T48, { am1 = true })
  check(sc.state == "SIDEGRADE" and sc.margin < -0.0068 and sc.margin > -0.0071,
    "B. pure-tank Cape L48 dungeon: Tank.judge SIDEGRADE at about -0.698% (got "
      .. tostring(sc.state) .. " " .. string.format("%.4f%%", sc.margin * 100) .. ")")
  local vc, rc = eval(PURE_CAPE, PURE_CLOAK, spec48, "Back", T48)
  -- Phase 1B re-pin (Hammer removal + Holy Strike normalization): threat +0.1%.
  check(vc == "NOT_UPGRADE" and rc == "net loss (survival -0.7% · threat +0.1%)",
    "B. the same pair is NOT_UPGRADE (net loss) under the authority (" .. fmt(vc, rc) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- C. THE POSTURE TABLE (AC4) — every row of A7(b) §5 / design §4.2
-- ═══════════════════════════════════════════════════════════════════════════
do
  local function row(posture, s, sb, t, tb, ctx, wantUp, wantClause, label)
    local g = TH.postureVerdict(posture, { margin = s, band = sb }, { margin = t, band = tb },
      ctx or "raid")
    check(type(g) == "table", label .. ": the gate answers")
    local token = g.upgrade and "UPGRADE" or "NOT_UPGRADE"
    check(token == wantUp, label .. ": token " .. wantUp .. " (got " .. token .. ")")
    local lead = g.verdict .. " — "
    local clause = g.reason
    if clause:sub(1, #lead) == lead then clause = clause:sub(#lead + 1) end
    check(clause == wantClause, label .. ": clause '" .. wantClause .. "' (got '" .. tostring(clause) .. "')")
    return g
  end
  local pos, neg, neu = "UPGRADE", "NOT_UPGRADE", "NOT_UPGRADE"
  -- row 1: survival-led upgrade, threat positive
  for _, p in ipairs({ "survival-first", "balanced", "threat-first" }) do
    row(p, 0.073, 0.010, 0.017, 0.010, "raid", pos, "survival +7.3% · threat +1.7%", p .. " row 1")
  end
  -- row 2: survival-led upgrade, threat neutral
  for _, p in ipairs({ "survival-first", "balanced", "threat-first" }) do
    row(p, 0.023, 0.010, 0.000, 0.010, "raid", pos,
      "survival +2.3% · threat +0.0% (about even)", p .. " row 2")
  end
  -- row 3: Survival-first upgrade with a decisive threat loss
  row("survival-first", 0.073, 0.010, -0.018, 0.010, "raid", pos,
    "survival +7.3% · costs threat (-1.8%)", "survival-first row 3")
  -- row 4: Threat-first promotion (survival about even)
  row("threat-first", 0.004, 0.010, 0.017, 0.010, "raid", pos,
    "threat +1.7% · survival about even (+0.4%)", "threat-first row 4")
  row("survival-first", 0.004, 0.010, 0.017, 0.010, "raid", neu,
    "about even (survival +0.4% · threat +1.7%)", "survival-first row 4 (no promotion)")
  row("balanced", 0.004, 0.010, 0.017, 0.010, "raid", neu,
    "about even (survival +0.4% · threat +1.7%)", "balanced row 4 (no promotion)")
  -- row 5: Balanced / Threat-first veto (sPos and tNeg)
  row("balanced", 0.073, 0.010, -0.018, 0.010, "raid", neu,
    "better on survival (+7.3%), costs threat (-1.8%)", "balanced row 5 veto")
  row("threat-first", 0.073, 0.010, -0.018, 0.010, "raid", neu,
    "better on survival (+7.3%), costs threat (-1.8%)", "threat-first row 5 veto")
  -- row 6: Threat-first — survival loss, threat gain
  row("threat-first", -0.023, 0.010, 0.041, 0.010, "raid", neu,
    "better on threat (+4.1%), costs survival (-2.3%)", "threat-first row 6")
  row("balanced", -0.023, 0.010, 0.041, 0.010, "raid", neu,
    "net loss (survival -2.3% · threat +4.1%)", "balanced row 6")
  row("survival-first", -0.023, 0.010, 0.041, 0.010, "raid", neu,
    "net loss (survival -2.3% · threat +4.1%)", "survival-first row 6")
  -- row 7: survival loss
  for _, p in ipairs({ "survival-first", "balanced", "threat-first" }) do
    row(p, -0.009, 0.001, -0.005, 0.001, "raid", neu,
      "net loss (survival -0.9% · threat -0.5%)", p .. " row 7 (ring numbers)")
  end
  -- row 8: survival about even — sNeu+tNeg is a net loss (threat lost);
  -- sNeu+tNeu reads as "about even".
  for _, p in ipairs({ "survival-first", "balanced", "threat-first" }) do
    row(p, 0.001, 0.010, -0.007, 0.001, "raid", neu,
      "net loss (survival +0.1% · threat -0.7%)", p .. " row 8 (sNeu+tNeg)")
    row(p, 0.001, 0.010, 0.001, 0.010, "raid", neu,
      "about even (survival +0.1% · threat +0.1%)", p .. " row 8 (both even)")
  end
  -- leveling spells the threat axis "damage/threat" (the shipped gate's word)
  row("survival-first", 0.073, 0.010, -0.018, 0.010, "leveling", pos,
    "survival +7.3% · costs damage/threat (-1.8%)", "leveling row 3")
  row("balanced", 0.073, 0.010, -0.018, 0.010, "leveling", neu,
    "better on survival (+7.3%), costs damage/threat (-1.8%)", "leveling row 5")

  -- The evaluate-level pairs (L48 dungeon reference totals), exact tooltip
  -- lines and pill words.
  local T48 = totalsAt(48)
  local function evalRow(label, cand, eq, posture, wantTok, wantLine, wantWord)
    local v, r = eval(cand, eq, specFor("dungeon", 48, posture), "Shoulder", T48)
    check(v == wantTok, label .. ": token " .. wantTok .. " (got " .. tostring(v) .. ")")
    local line, word = tooltipLine(v, r)
    check(line == wantLine, label .. ": tooltip line '" .. wantLine .. "' (got '" .. tostring(line) .. "')")
    check(word == wantWord, label .. ": pill word '" .. wantWord .. "' (got '" .. tostring(word) .. "')")
    return v, r
  end
  -- Phase 1B re-pin (Hammer removal + Holy Strike 2.4x norm / rank curve / holy = true): P1 (+7.4% / -2.0%), P2 (+0.3% / +2.0%), BlockChance (+5.7%).
  -- P1: {Stamina=15} vs {SpellPower=20} — survival +7.4%, threat -2.0% tNeg.
  evalRow("P1 survival-first", STA15, SP20, "survival-first", "UPGRADE",
    "Upgrade — survival +7.4% · costs threat (-2.0%)", "Upgrade")
  evalRow("P1 balanced veto", STA15, SP20, "balanced", "NOT_UPGRADE",
    "Not an upgrade — better on survival (+7.4%), costs threat (-2.0%)", "Not an upgrade")
  evalRow("P1 threat-first veto", STA15, SP20, "threat-first", "NOT_UPGRADE",
    "Not an upgrade — better on survival (+7.4%), costs threat (-2.0%)", "Not an upgrade")
  -- P2: {SpellPower=20} vs {Strength=1} — sNeu +0.3%, tPos +2.0%.
  evalRow("P2 survival-first", SP20, STR1, "survival-first", "NOT_UPGRADE",
    "Not an upgrade — about even (survival +0.3% · threat +2.0%)", "Not an upgrade")
  evalRow("P2 balanced", SP20, STR1, "balanced", "NOT_UPGRADE",
    "Not an upgrade — about even (survival +0.3% · threat +2.0%)", "Not an upgrade")
  evalRow("P2 threat-first promo", SP20, STR1, "threat-first", "UPGRADE",
    "Upgrade — threat +2.0% · survival about even (+0.3%)", "Upgrade")
  -- BlockChance pair: sNeu +0.3%, tPos +6.1% (t_0acffaae re-pin: the
  -- paladin target-avoidance channel lowers the melee denominator; was +5.7%).
  local BCR = { "Test Shoulder E", "Plate", "400 Armor", "+25 Block Rating" }
  evalRow("BlockChance balanced", BCR, STR1, "balanced", "NOT_UPGRADE",
    "Not an upgrade — about even (survival +0.3% · threat +6.1%)", "Not an upgrade")
  evalRow("BlockChance threat-first", BCR, STR1, "threat-first", "UPGRADE",
    "Upgrade — threat +6.1% · survival about even (+0.3%)", "Upgrade")
  -- Pure survival gain with the threat axis neutral, and a pure survival loss.
  evalRow("Stamina gain, threat neutral", STA15, STA5, "balanced", "UPGRADE",
    "Upgrade — survival +5.2% · threat +0.0% (about even)", "Upgrade")
  evalRow("Stamina loss, threat neutral", STA5, STA15, "balanced", "NOT_UPGRADE",
    "Not an upgrade — net loss (survival -5.2% · threat +0.0%)", "Not an upgrade")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- D. THE THREAT-NEUTRAL AXIS (AC4): no threat word moved
-- ═══════════════════════════════════════════════════════════════════════════
do
  local T48 = totalsAt(48)
  -- Moving only Stamina / Armor / BonusArmor: Threat declares those zero.
  local cases = {
    { label = "Stamina only", cand = STA15, eq = STA5 },
    { label = "BonusArmor only", cand = { "BA Shoulder", "Plate", "400 Armor", "+150 Bonus Armor" },
      eq = { "Plain Shoulder", "Plate", "400 Armor" } },
    { label = "Armor + Stamina", cand = { "Arm Shoulder", "Plate", "450 Armor", "+5 Stamina" },
      eq = { "Plate Shoulder", "Plate", "400 Armor" } },
  }
  for _, c in ipairs(cases) do
    local v, r, d = eval(c.cand, c.eq, specFor("dungeon", 48, "balanced"), "Shoulder", T48)
    local a = type(d) == "table" and d.tankAuthority
    check(type(a) == "table", "D. " .. c.label .. ": the authority priced the pair")
    check(a.threat.margin == 0 and a.threat.pricedMove == false and a.threat.state == "neu"
        and a.threat.judgeState == "neu" and type(a.threat.band) == "number" and a.threat.band >= 0,
      "D. " .. c.label .. ": threat margin 0, pricedMove false, tNeu, numeric band")
    check(type(r) == "string" and r:find("threat +0.0% (about even)", 1, true) ~= nil,
      "D. " .. c.label .. ": clause carries 'threat +0.0% (about even)' (got " .. tostring(r) .. ")")
    if c.label == "Stamina only" then
      check(v == "UPGRADE", "D. Stamina only: survival decides — UPGRADE (got " .. tostring(v) .. ")")
    end
  end
  -- Threat-first does NOT promote on a threat-neutral non-dominating pair:
  -- +1 Armor vs +1 Spirit (survival-neutral trade-off, threat-neutral) stays
  -- about even under every posture (tPos false). A pure +1 Armor with zero
  -- losses strictly dominates on survival under every posture.
  local tiny = { "Tiny Shoulder", "Plate", "401 Armor" }
  local plate = { "Plate Shoulder", "Plate", "400 Armor" }
  local plateSpi = { "Plate Shoulder", "Plate", "400 Armor", "+1 Spirit" }
  for _, p in ipairs({ "survival-first", "balanced", "threat-first" }) do
    local v, r, d = eval(tiny, plateSpi, specFor("dungeon", 48, p), "Shoulder", T48)
    check(v == "NOT_UPGRADE", "D. " .. p .. ": a non-dominating +1 Armor pair cannot be promoted (got " .. fmt(v, r) .. ")")
    local a = type(d) == "table" and d.tankAuthority
    check(type(a) == "table" and a.threat.state == "neu" and a.threat.pricedMove == false
        and a.survival.state == "neu",
      "D. " .. p .. ": both axes neu, no threat word moved")
    local vd = eval(tiny, plate, specFor("dungeon", 48, p), "Shoulder", T48)
    check(vd == "UPGRADE", "D. " .. p .. ": pure zero-loss +1 Armor strictly dominates on survival")
  end
  -- Leveling spells the neutral threat word "damage/threat".
  local vL, rL = eval(STA15, STA5, specFor("leveling", 48, "balanced"), "Shoulder", totalsAt(48))
  check(vL == "UPGRADE" and rL:find("damage/threat +0.0% (about even)", 1, true) ~= nil,
    "D. leveling: the clause reads 'damage/threat +0.0% (about even)' (got " .. tostring(rL) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- E. TWO WORDS, CLAUSE REASON (AC3)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local T48 = totalsAt(48)
  local pairsToSweep = {
    { RING, VANA, specFor("dungeon", 49), "Finger", totalsAt(49) },
    { PURE_KHAN, PURE_PADS, specFor("dungeon", 48), "Shoulder", T48 },
    { PURE_CAPE, PURE_CLOAK, specFor("dungeon", 48), "Back", T48 },
    { STA15, SP20, specFor("dungeon", 48, "survival-first"), "Shoulder", T48 },
    { STA15, SP20, specFor("dungeon", 48, "balanced"), "Shoulder", T48 },
    { SP20, STR1, specFor("dungeon", 48, "threat-first"), "Shoulder", T48 },
    { STA15, STA5, specFor("dungeon", 48), "Shoulder", T48 },
    { STA5, STA15, specFor("dungeon", 48), "Shoulder", T48 },
    { PURE_KHAN, PURE_PADS, specFor("raid", 48), "Shoulder", T48 },
    { PURE_CAPE, PURE_CLOAK, specFor("raid", 48), "Back", T48 },
  }
  for i, p in ipairs(pairsToSweep) do
    local v, r, d = eval(p[1], p[2], p[3], p[4], p[5])
    check(v == "UPGRADE" or v == "NOT_UPGRADE",
      "E. pair " .. i .. ": only the two words (got " .. tostring(v) .. ")")
    local a = type(d) == "table" and d.tankAuthority
    check(type(a) == "table", "E. pair " .. i .. ": priced by the authority")
    check(type(d) == "table" and d.arbitration == nil and d.weighted == nil
        and d.total == nil and d.decidedBy == nil and d.orderOutcome == nil
        and d.tradeOffText == nil,
      "E. pair " .. i .. ": the ladder detail fields are nil")
    local line, word = tooltipLine(v, r)
    local wantWord = v == "UPGRADE" and "Upgrade" or "Not an upgrade"
    local prefix = wantWord .. " — "
    check(word == wantWord, "E. pair " .. i .. ": pill word " .. wantWord .. " (got " .. tostring(word) .. ")")
    check(line:sub(1, #prefix) == prefix,
      "E. pair " .. i .. ": the tooltip line starts with the word and an em dash (got " .. tostring(line) .. ")")
    check(r == line:sub(#prefix + 1),
      "E. pair " .. i .. ": the stored reason is exactly the line's clause (got " .. tostring(r) .. ")")
    -- every section 3.6 identity field is present on each priced answer
    check(a.source == "tankAuthority" and type(a.posture) == "string" and type(a.upgrade) == "boolean"
        and (a.verdict == "Upgrade" or a.verdict == "Not an upgrade")
        and type(a.context) == "string" and a.weightsKey == "prot"
        and type(a.level) == "number" and type(a.bracket) == "string"
        and type(a.survival) == "table" and type(a.threat) == "table",
      "E. pair " .. i .. ": detail.tankAuthority has the section 3.6 fields")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- F. FALLBACK AND THE A3 SENTENCE (AC5)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local function control(cand, eq, spec, slot, tot)
    local saved = V.tankAuthority
    V.tankAuthority = nil
    local bv, br, bd = eval(cand, eq, spec, slot, tot)
    V.tankAuthority = saved
    return bv, br, bd
  end
  local SUFFIX = " — judged by priority — "
  local function fallbackWord(label, cand, eq, spec, slot, tot, wantWord, wantLabel, wantAxis)
    local bv, br = control(cand, eq, spec, slot, tot)
    local av, ar, ad = eval(cand, eq, spec, slot, tot)
    check(av == bv, "F. " .. label .. ": the ladder token is unchanged (" .. tostring(av) .. " vs " .. tostring(bv) .. ")")
    local suffix = SUFFIX .. wantLabel .. " not measured for tanks"
    check(type(ar) == "string" and ar:sub(-#suffix) == suffix,
      "F. " .. label .. ": the reason ends with the A3 sentence (got " .. tostring(ar):sub(-90) .. ")")
    check(ar == br .. suffix, "F. " .. label .. ": the ladder reason is otherwise untouched")
    local f = type(ad) == "table" and ad.tankFallback
    check(type(f) == "table" and f.word == wantWord and f.cause == "moves_unpriced"
        and f.axis == (wantAxis or "survival") and f.posture == "balanced" and f.suffix == true
        and type(f.why) == "string"
        and type(f.ignored) == "table" and table.concat(f.ignored, ",") == wantWord,
      "F. " .. label .. ": d.tankFallback = { word " .. wantWord .. ", moves_unpriced, axis "
        .. (wantAxis or "survival") .. ", suffix true, ignored {word} }")
    return av, ar, ad
  end
  local function answered(label, cand, eq, spec, slot, tot, wantTok, wantClause)
    local v, r, d = eval(cand, eq, spec, slot, tot)
    check(v == wantTok and r == wantClause,
      "F. " .. label .. ": " .. wantTok .. " | " .. wantClause .. " (got " .. fmt(v, r) .. ")")
    check(type(d) == "table" and type(d.tankAuthority) == "table" and d.tankFallback == nil,
      "F. " .. label .. ": d.tankAuthority present, d.tankFallback absent")
    return v, r, d
  end

  local T48 = totalsAt(48)
  -- S5 (card t_01d1eaec): the unmeasured words (Intellect, Spirit, Hit, Crit)
  -- are IGNORED AND NAMED, so the owner's real-tooltip L48 pairs and the
  -- constructed Hit/Crit pairs are authority answers now — the tail replaces
  -- the A3 sentence. Tail honesty (fix card t_34331b91): Intellect / Hit / Crit
  -- are threat-priced, so those answers carry NO tail (Spirit / MP5 still do).
  -- Phase 1B re-pin (Hammer removal + Holy Strike normalization).
  answered("Mantle dungeon", KHAN, PADS, specFor("dungeon", 48), "Shoulder", T48,
    "NOT_UPGRADE", "net loss (survival +0.0% · threat -0.5%)")
  answered("Mantle raid", KHAN, PADS, specFor("raid", 48), "Shoulder", T48,
    "NOT_UPGRADE", "net loss (survival +0.1% · threat -0.5%)")
  answered("Cape dungeon", CAPE, CLOAK, specFor("dungeon", 48), "Back", T48,
    "NOT_UPGRADE", "net loss (survival -0.7% · threat -0.2%)")
  -- P3 (Int + Sta): the authority's UPGRADE, no tail (Intellect is priced).
  answered("P3 Int+Sta", { "P3 A", "Plate", "400 Armor", "+10 Stamina", "+5 Intellect" },
    { "P3 B", "Plate", "400 Armor", "+5 Stamina" }, specFor("dungeon", 48), "Shoulder", T48,
    "UPGRADE", "survival +2.6% · threat +0.0% (about even)")
  answered("Hit", { "T", "Plate", "400 Armor", "+10 Hit Rating" }, { "E", "Plate", "400 Armor" },
    specFor("dungeon", 48), "Shoulder", T48,
    -- t_0acffaae re-pin: Hit threat +0.9% (was +0.8% pre-avoidance-channel).
    "NOT_UPGRADE", "about even (survival +0.0% · threat +0.9%)")
  answered("Crit", { "T", "Plate", "400 Armor",
      "Equip: Improves your chance to get a critical strike by 1%." }, { "E", "Plate", "400 Armor" },
    specFor("dungeon", 48), "Shoulder", T48,
    -- t_0acffaae re-pin: Crit threat +0.7% (was +0.8%).
    "NOT_UPGRADE", "about even (survival +0.0% · threat +0.7%)")

  -- The Threat-refused words still fall back: ladder + the A3 sentence, now on
  -- the THREAT axis with the ignored word on the fallback record (S5: the
  -- axis was "survival" before).
  fallbackWord("Expertise rating", { "T", "Plate", "400 Armor", "+5 Expertise Rating" },
    { "E", "Plate", "400 Armor" }, specFor("dungeon", 48), "Shoulder", T48,
    "ExpertiseRating", "expertise rating", "threat")
  fallbackWord("Spell penetration", { "T", "Plate", "400 Armor", "+5 Spell Penetration" },
    { "E", "Plate", "400 Armor" }, specFor("dungeon", 48), "Shoulder", T48,
    "SpellPenetration", "spell penetration", "threat")
  -- Low-bracket Spirit (L15, bracket 15-19: Threat refuses it too, Tank always did).
  fallbackWord("Spirit L15", { "T", "Plate", "100 Armor", "+5 Spirit" },
    { "E", "Plate", "100 Armor" }, specFor("dungeon", 15), "Shoulder", totalsAt(15),
    "Spirit", "spirit", "threat")

  -- Structural refusals: ladder unchanged, NO sentence, cause on the detail.
  local function structural(label, spec_, tot, wantCause)
    local bv, br = control(STA15, STA5, spec_, "Shoulder", tot)
    local av, ar, ad = eval(STA15, STA5, spec_, "Shoulder", tot)
    check(av == bv and ar == br,
      "F. " .. label .. ": ladder control-equal (" .. fmt(av, ar) .. " vs " .. fmt(bv, br) .. ")")
    local f = type(ad) == "table" and ad.tankFallback
    check(type(f) == "table" and f.cause == wantCause and f.suffix == false and f.word == nil,
      "F. " .. label .. ": d.tankFallback cause " .. wantCause .. ", suffix false (got "
        .. tostring(f and f.cause) .. "/" .. tostring(f and tostring(f.suffix)) .. ")")
  end
  structural("no totals", specFor("dungeon", 48), nil, "no_totals")
  structural("secret totals", specFor("dungeon", 48), { secret = true }, "secret_totals")
  local emptyTank = totalsAt(48); emptyTank.tank = {}
  structural("empty tank snapshot", specFor("dungeon", 48), emptyTank, "incomplete_totals")
  local noThreat = totalsAt(48); noThreat.crit = nil; noThreat.bonusDamage = nil
  structural("threat totals incomplete", specFor("dungeon", 48), noThreat, "incomplete_totals")
  -- in combat: no snapshot can be had, so Tank gets tank = {} and refuses.
  do
    local live = liveTotals(48)
    T._cachedTank = nil
    local savedCombat = InCombatLockdown
    InCombatLockdown = function() return true end
    local bv, br = control(STA15, STA5, specFor("dungeon", 48), "Shoulder", live)
    local av, ar, ad = eval(STA15, STA5, specFor("dungeon", 48), "Shoulder", live)
    InCombatLockdown = savedCombat
    T._cachedTank = nil
    check(av == bv and ar == br, "F. in combat: ladder control-equal (" .. fmt(av, ar) .. ")")
    local f = type(ad) == "table" and ad.tankFallback
    check(type(f) == "table" and f.cause == "incomplete_totals" and f.suffix == false,
      "F. in combat: structural refusal (incomplete_totals, no sentence) (got " .. tostring(f and f.cause) .. ")")
  end
  -- moves_nothing: no sentence, no named word.
  do
    local sameA = { "Same A", "Plate", "400 Armor", "+5 Stamina" }
    local sameB = { "Same B", "Plate", "400 Armor", "+5 Stamina" }
    local bv, br = control(sameA, sameB, specFor("dungeon", 48), "Shoulder", T48)
    local av, ar, ad = eval(sameA, sameB, specFor("dungeon", 48), "Shoulder", T48)
    check(av == bv and ar == br, "F. moves_nothing: ladder control-equal (" .. fmt(av, ar) .. ")")
    local f = type(ad) == "table" and ad.tankFallback
    check(type(f) == "table" and f.cause == "moves_nothing" and f.suffix == false and f.word == nil,
      "F. moves_nothing: cause moves_nothing, no word, suffix false")
    check(type(ar) == "string" and ar:find("judged by priority", 1, true) == nil,
      "F. moves_nothing: no A3 sentence in the reason")
  end
  -- Ladder words stay for fallback pairs (TRADE_OFF / UPGRADE above).
end

-- ═══════════════════════════════════════════════════════════════════════════
-- G. LEGACY SEAMS SUPPRESSED FOR THE SCOPE, LIVE FOR OTHER TANKS (AC6)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local calls = { arbitrate = 0, veto = 0 }
  local origArb, origVeto = V.arbitrateModel, V.modelVetoUpgrade
  V.arbitrateModel = function(...) calls.arbitrate = calls.arbitrate + 1; return origArb(...) end
  V.modelVetoUpgrade = function(...) calls.veto = calls.veto + 1; return origVeto(...) end
  local T48 = totalsAt(48)
  local A_CAND = { "Khan's Mantle", "Soulbound", "Shoulder", "Leather", "194 Armor", "+12 Agility" }
  local A_EQ = { "Gemshale Pauldrons", "Soulbound", "Shoulder", "Plate", "347 Armor", "+5 Strength", "+10 Stamina" }
  local D_CAND = { "Tank Test Shoulders", "Soulbound", "Shoulder", "Plate", "547 Armor", "+10 Stamina" }

  -- Prot priced pair (the ring): the authority answered, seams never ran.
  calls.arbitrate, calls.veto = 0, 0
  local v1, r1, d1 = eval(RING, VANA, specFor("dungeon", 49), "Finger", totalsAt(49))
  check(v1 == "NOT_UPGRADE" and type(d1) == "table" and type(d1.tankAuthority) == "table",
    "G. prot priced pair: the authority token is returned (" .. fmt(v1, r1) .. ")")
  check(calls.arbitrate == 0 and calls.veto == 0,
    "G. prot priced pair: neither legacy seam was called (arb " .. calls.arbitrate
      .. ", veto " .. calls.veto .. ")")

  -- Prot fallback pairs whose ladder is TRADE_OFF and UPGRADE (S5 re-pin: the
  -- real Mantle pair is an authority answer now; a Threat-refused word — Haste
  -- vs Stamina / vs plain — still falls back, so the seam-suppression pins
  -- stand on the authority's own fallback path): suppressed, so the ladder
  -- word stands and no legacy arbitration/veto rewrites it.
  local HASTE5 = { "Test Shoulder Haste", "Plate", "400 Armor", "+5 Haste Rating" }
  local HSTA5 = { "Test Shoulder B", "Plate", "400 Armor", "+5 Stamina" }
  local PLAIN = { "E", "Plate", "400 Armor" }
  calls.arbitrate, calls.veto = 0, 0
  local v2, r2, d2 = eval(HASTE5, HSTA5, specFor("dungeon", 48), "Shoulder", T48)
  check(v2 == "TRADE_OFF" and d2.arbitration == nil and d2.upgradeVetoed == nil,
    "G. prot fallback (dungeon): ladder TRADE_OFF, no arbitration detail (got " .. fmt(v2, r2) .. ")")
  check(type(d2.tankFallback) == "table" and d2.tankFallback.axis == "threat"
      and d2.tankFallback.word == "Haste",
    "G. prot fallback (dungeon): d.tankFallback axis threat, word Haste")
  check(calls.arbitrate == 0 and calls.veto == 0,
    "G. prot fallback (dungeon): neither legacy seam was called (arb " .. calls.arbitrate
      .. ", veto " .. calls.veto .. ")")
  calls.arbitrate, calls.veto = 0, 0
  local v3, r3 = eval(HASTE5, PLAIN, specFor("raid", 48), "Shoulder", T48)
  check(v3 == "UPGRADE",
    "G. prot fallback (raid): the ladder UPGRADE is not vetoed by the legacy seam (got " .. fmt(v3, r3) .. ")")
  check(calls.arbitrate == 0 and calls.veto == 0,
    "G. prot fallback (raid): neither legacy seam was called (arb " .. calls.arbitrate
      .. ", veto " .. calls.veto .. ")")

  -- WARRIOR prot: owned by the Tank authority since card t_48df0c04 (all eight
  -- tank keys). The legacy seams are reachable only with the authority switched
  -- off (the control-run knob): with it off the veto still answers (raid)...
  local savedTA = V.tankAuthority
  V.tankAuthority = nil
  calls.arbitrate, calls.veto = 0, 0
  local wv, wr, wd = eval(A_CAND, A_EQ, war48("raid"), "Shoulder", T48)
  check(wv == "TRADE_OFF" and type(wd) == "table" and wd.upgradeVetoed == true
      and type(wd.veto) == "table" and wd.veto.state == "NOT_UPGRADE",
    "G. WARRIOR prot raid (authority off): the veto answers as at base ("
      .. fmt(wv, wr) .. ")")
  check(calls.veto > 0, "G. WARRIOR prot raid (authority off): modelVetoUpgrade was asked (got "
    .. calls.veto .. ")")
  check(calls.arbitrate == 0, "G. WARRIOR prot raid (authority off): arbitrateModel not asked (got "
    .. calls.arbitrate .. ")")
  -- ...and arbitrateModel still answers (dungeon, big-armour pair).
  calls.arbitrate, calls.veto = 0, 0
  local wd2, wr2, wdd = eval(D_CAND, A_EQ, war48(), "Shoulder", T48)
  check(wd2 == "UPGRADE" and type(wdd) == "table" and type(wdd.arbitration) == "table"
      and wdd.arbitration.state == "UPGRADE",
    "G. WARRIOR prot dungeon (authority off): arbitrateModel answers as at base ("
      .. fmt(wd2, wr2) .. ")")
  check(calls.arbitrate > 0, "G. WARRIOR prot dungeon (authority off): arbitrateModel was asked (got "
    .. calls.arbitrate .. ")")
  V.tankAuthority = savedTA

  -- DRUID bear (tank_arbitration_spec's fixture): owned by the Tank authority
  -- since card t_48df0c04; with the authority off the legacy seams still answer.
  calls.arbitrate, calls.veto = 0, 0
  local bearSpec = { class = "DRUID", weightsKey = "feral_bear", context = "raid",
    level = 60, playerDefense = 420 }
  local bearTot = { level = 60, pool = 0, regenCasting = 0, crit = 5, bonusHealing = 0,
    bonusDamage = 0, haste = 0, hpPerStamina = 15,
    stats = { Strength = 220, Agility = 140, Stamina = 480, Intellect = 40, Spirit = 60, Armor = 9000 },
    tank = { hpMax = 8500, armor = 9000, defense = 420, dodge = 22, parry = 0,
      blockChance = 0, blockValue = 0, hpPerStamina = 15, level = 60 } }
  local bStam = { "BearStam1", "Leather", "400 Armor", "+21 Stamina" }
  local bDef = { "BearDef15", "Leather", "400 Armor", "+20 Stamina", "Equip: Increased Defense +15." }
  local bv, br, bd
  V.tankAuthority = nil
  bv, br, bd = eval(bStam, bDef, bearSpec, "Chest", bearTot)
  V.tankAuthority = savedTA
  check(bv == "NOT_UPGRADE", "G. DRUID bear (authority off): the base answer stands (" .. fmt(bv, br) .. ")")
  check(calls.arbitrate + calls.veto > 0,
    "G. DRUID bear (authority off): a legacy seam answered the pair (arb "
      .. calls.arbitrate .. ", veto " .. calls.veto .. ")")
  check(type(bd) ~= "table" or (bd.tankAuthority == nil and bd.tankFallback == nil),
    "G. DRUID bear (authority off): no authority record on the detail")
  -- With the authority armed the bear pair is owned: the seams stay silent and
  -- the authority records its own fallback (this fixture carries no threat
  -- snapshot, so the threat sheet refuses incomplete_totals).
  calls.arbitrate, calls.veto = 0, 0
  local abv, abr, abd = eval(bStam, bDef, bearSpec, "Chest", bearTot)
  check(calls.arbitrate == 0 and calls.veto == 0,
    "G. DRUID bear armed: neither legacy seam was called (arb " .. calls.arbitrate
      .. ", veto " .. calls.veto .. ")")
  check(type(abd) == "table" and abd.tankAuthority == nil and type(abd.tankFallback) == "table"
      and abd.tankFallback.cause == "incomplete_totals" and abv == "TRADE_OFF",
    "G. DRUID bear armed: the authority owns the pair — ladder TRADE_OFF, d.tankFallback incomplete_totals ("
      .. fmt(abv, abr) .. ")")

  V.arbitrateModel, V.modelVetoUpgrade = origArb, origVeto
end

-- ═══════════════════════════════════════════════════════════════════════════
-- H. GATES AND MATERIAL (AC7)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local T48 = totalsAt(48)
  -- Gates 1..8c answer before the authority: gate 5's unknown word suppresses.
  local vg, rg, dg = eval({ "T", "Plate", "400 Armor", "+7 Bananas" }, STA5, specFor("dungeon", 48), "Shoulder", T48)
  check(vg == "UNKNOWN" and type(rg) == "string" and rg:find("Bananas", 1, true) ~= nil,
    "H. gate 5: an unknown word still refuses UNKNOWN (" .. fmt(vg, rg) .. ")")
  check(type(dg) ~= "table" or (dg.tankAuthority == nil and dg.tankFallback == nil),
    "H. gate 5: the authority did not run on a suppressed pair")
  -- gate 8b: an unpriced word on the WORN side still refuses.
  local vw, rw = eval(STA5, { "E", "Plate", "400 Armor", "+5 Bananas" }, specFor("dungeon", 48), "Shoulder", T48)
  check(vw == "UNKNOWN", "H. gate 8b: an unknown word on the worn side refuses (got " .. tostring(vw) .. ")")

  -- allow() runs on the authority's answer. The shipped allow() softens a
  -- lower-material TRADE_OFF only — an UPGRADE is NOT softened by a worse
  -- material at this base (the fk/verdict-material-upgrade rule, Verdict.lua's
  -- allow(): "A ranked-stat Upgrade is not softened by a worse armor material").
  -- So the leg proves the call: lowerArmorReason is asked once and the answer
  -- equals what allow() produces, exactly as on the weighted path.
  local cloth = { "Cloth Shoulder", "Cloth", "50 Armor", "+15 Stamina" }
  local plate = { "Plate Shoulder", "Plate", "400 Armor" }
  local allowCalls = 0
  local origLower = V.lowerArmorReason
  V.lowerArmorReason = function(...)
    allowCalls = allowCalls + 1
    return origLower(...)
  end
  local va, ra, da = eval(cloth, plate, specFor("dungeon", 48), "Shoulder", T48)
  V.lowerArmorReason = origLower
  check(allowCalls == 1, "H. allow(): lowerArmorReason ran once on the authority's answer (got " .. allowCalls .. ")")
  check(va == "UPGRADE" and type(da) == "table" and type(da.tankAuthority) == "table",
    "H. allow(): a lower-material authority UPGRADE is not softened at this base (" .. fmt(va, ra) .. ")")
  check(ra == "survival +2.9% · threat +0.0% (about even)",
    "H. allow(): the authority clause survived the gate (got " .. tostring(ra) .. ")")

  -- withIgnored(): an unmapped api key the profile does not price is disclosed
  -- on the authority's answer (suffix + d.unverifiedIgnored).
  local function wrap(raw)
    local words, _, unmapped = V.apiStats(raw)
    return { words = words, unmapped = unmapped }
  end
  local api = { candidate = wrap({ ITEM_MOD_STAMINA_SHORT = 15, RESISTANCE2_NAME = 15 }),
    worn = wrap({ ITEM_MOD_STAMINA_SHORT = 5 }) }
  local vi, ri, di = eval(STA15, STA5, specFor("dungeon", 48), "Shoulder", T48, api)
  check(vi == "UPGRADE" and type(ri) == "string"
      and ri:find("(ignored: Fire Resistance, not verified)", 1, true) ~= nil,
    "H. withIgnored: the ignored-key suffix attaches (" .. fmt(vi, ri) .. ")")
  check(type(di) == "table" and type(di.unverifiedIgnored) == "table"
      and di.unverifiedIgnored[1] == "Fire Resistance"
      and type(di.tankAuthority) == "table",
    "H. withIgnored: d.unverifiedIgnored carries the label and the authority detail rides along")

  -- withIgnored() on a FALLBACK pair: the A3 sentence and the ignored suffix
  -- both land, in that order. S5 re-pin: the fixture is cut over to a
  -- Threat-refused word (Haste) — the Intellect version is an authority answer
  -- now, and the authority answer + ignored-key ordering is pinned right after.
  local apiM = { candidate = wrap({ ITEM_MOD_STAMINA_SHORT = 10, RESISTANCE2_NAME = 15 }),
    worn = wrap({ ITEM_MOD_STAMINA_SHORT = 5 }) }
  local vif, rif, dif = eval({ "T", "Plate", "400 Armor", "+10 Stamina", "+5 Haste Rating" },
    { "E", "Plate", "400 Armor", "+5 Stamina" }, specFor("dungeon", 48), "Shoulder", T48, apiM)
  check(vif == "UPGRADE" and type(dif) == "table" and type(dif.tankFallback) == "table"
      and dif.tankFallback.suffix == true and dif.tankFallback.axis == "threat"
      and dif.tankFallback.word == "Haste",
    "H. fallback + ignored key: the fallback and the ignored label both recorded")
  check(type(rif) == "string"
      and rif:find(" — judged by priority — haste not measured for tanks", 1, true) ~= nil
      and rif:find("(ignored: Fire Resistance, not verified)", 1, true) ~= nil
      and rif:find("haste not measured for tanks", 1, true) < rif:find("(ignored: Fire Resistance", 1, true),
    "H. fallback + ignored key: both the A3 sentence and the ignored suffix are on the reason ("
      .. tostring(rif):sub(-120) .. ")")
  -- S5: on an AUTHORITY answer the ignored-key suffix comes AFTER the tail.
  -- Tail honesty (t_34331b91): the fixture moves from Intellect (threat-priced,
  -- dropped from the tail) to Spirit (Threat calls it zero — stays named).
  local via, viaR, dia = eval({ "T", "Plate", "400 Armor", "+10 Stamina", "+5 Spirit" },
    { "E", "Plate", "400 Armor", "+5 Stamina" }, specFor("dungeon", 48), "Shoulder", T48, apiM)
  check(via == "UPGRADE"
      and viaR == "survival +2.6% · threat +0.0% (about even) (Spirit not measured for tanks)"
        .. " (ignored: Fire Resistance, not verified)",
    "H. authority + ignored key: the tail comes before the ignored suffix (" .. fmt(via, viaR) .. ")")
  check(type(dia) == "table" and type(dia.tankAuthority) == "table"
      and dia.tankAuthority.ignoredNote == "Spirit not measured for tanks"
      and type(dia.unverifiedIgnored) == "table" and dia.unverifiedIgnored[1] == "Fire Resistance",
    "H. authority + ignored key: ignoredNote and unverifiedIgnored both on the detail")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- I. THE POSTURE SETTING (AC8)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local origScan, origInval = CA.scan, CA._invalidateJudgements
  local scans, invals = 0, {}
  CA.scan = function(...) scans = scans + 1; return origScan(...) end
  CA._invalidateJudgements = function(why)
    invals[#invals + 1] = why
    return origInval(why)
  end

  -- default + absent-not-created
  ChestAdvisorDB = freshDB()
  check(CA.tankPosture() == "balanced", "I. default posture is balanced (got " .. tostring(CA.tankPosture()) .. ")")
  check(ChestAdvisorDB.tankPosture == nil, "I. reading the default does not create the key")
  -- invalid repaired in place
  ChestAdvisorDB.tankPosture = "heroic"
  check(CA.tankPosture() == "balanced", "I. an invalid stored value reads as balanced")
  check(ChestAdvisorDB.tankPosture == "balanced", "I. an invalid stored value is repaired in place")
  -- read surface shape
  check(type(CA.tankPostureOptions) == "table" and #CA.tankPostureOptions == 3,
    "I. tankPostureOptions has the three postures")
  check(CA.tankPostureOptions[1].word == "survival-first" and CA.tankPostureOptions[2].word == "balanced"
      and CA.tankPostureOptions[3].word == "threat-first",
    "I. tankPostureOptions words are survival-first, balanced, threat-first")
  check(CA.tankPostureOptions[2].label == "Balanced"
      and CA.tankPostureOptions[2].meaning == "survival promotes; a decisive threat loss vetoes; threat never promotes",
    "I. the balanced option's label and meaning are the design's")

  -- /up posture strings
  ChestAdvisorDB = freshDB()
  local bare = slash("posture")
  check(bare:find("tank posture is balanced — survival promotes; a decisive threat loss vetoes; threat never promotes"
      .. "  (change with /up posture survival-first||balanced||threat-first)", 1, true) ~= nil,
    "I. /up posture bare prints the word, meaning and change hint (got " .. bare .. ")")
  scans, invals = 0, {}
  local set = slash("posture SURVIVAL-FIRST")
  check(ChestAdvisorDB.tankPosture == "survival-first", "I. /up posture is case-insensitive and stores the canonical word")
  check(set:find("tank posture survival-first — survival decides; threat is shown but never vetoes or promotes", 1, true) ~= nil,
    "I. /up posture <word> confirms with the meaning (got " .. set .. ")")
  check(scans == 1 and #invals == 1 and invals[1] == "posture survival-first",
    "I. a real change invalidates the judgements and rescans (scans " .. scans .. ", inval "
      .. tostring(invals[1]) .. ")")
  scans, invals = 0, {}
  local same = slash("posture survival-first")
  check(scans == 0 and #invals == 0,
    "I. setting the same posture again is not a change (scans " .. scans .. ")")
  local bad = slash("posture heroic")
  check(ChestAdvisorDB.tankPosture == "survival-first", "I. an invalid word changes nothing")
  check(bad:find("tank posture must be one of: survival-first, balanced, threat-first (got 'heroic'); nothing changed", 1, true) ~= nil,
    "I. the refused word is quoted back (got " .. bad:sub(1, 120) .. ")")
  local usage = slash("posture survival-first extra")
  check(usage:find("usage: /up posture <survival-first||balanced||threat-first>", 1, true) ~= nil,
    "I. a malformed command prints usage (got " .. usage:sub(1, 120) .. ")")
  ChestAdvisorDB.tankPosture = "balanced"

  -- help line + no shadow line
  local help = slash("help")
  check(help:find("  /up posture <survival-first||balanced||threat-first>  how much a threat loss may veto or a threat gain may promote (tank specs; persisted per character; default balanced)", 1, true) ~= nil,
    "I. the help line is the design's exact line")
  check(help:find("/up shadow", 1, true) == nil, "I. the help text has no /up shadow line")

  -- /up reset leaves the posture
  ChestAdvisorDB.tankPosture = "threat-first"
  slash("reset")
  check(ChestAdvisorDB.tankPosture == "threat-first",
    "I. /up reset does not clear the tank posture (got " .. tostring(ChestAdvisorDB.tankPosture) .. ")")

  -- _judgeKey includes the posture
  local k1 = CA._judgeKey("armour", "a", "b", "Shoulder", specFor("dungeon", 48, "balanced"), STA15, STA5, true)
  local k2 = CA._judgeKey("armour", "a", "b", "Shoulder", specFor("dungeon", 48, "threat-first"), STA15, STA5, true)
  check(k1 ~= k2, "I. _judgeKey distinguishes the postures")
  local k4 = CA._judgeKey("armour", "a", "b", "Shoulder", specFor("dungeon", 48, "survival-first"), STA15, STA5, true)
  check(k4 ~= k1 and k4 ~= k2, "I. _judgeKey distinguishes survival-first from the other two")
  -- buildSpec always writes the canonical word, so a built spec never carries
  -- nil here; an absent field is its own key (never served for another posture).
  local k3 = CA._judgeKey("armour", "a", "b", "Shoulder", specFor("dungeon", 48, nil), STA15, STA5, true)
  check(k3 ~= k2 and k3 ~= k4, "I. _judgeKey with an absent posture is not served for another posture")

  -- buildSpec carries the posture on the fallback, chosen and talents paths
  ChestAdvisorDB = freshDB()
  ChestAdvisorDB.tankPosture = "threat-first"
  local fbSpec = CA.buildSpec()
  check(type(fbSpec) == "table" and fbSpec.tankPosture == "threat-first",
    "I. buildSpec fallback path carries tankPosture")
  ChestAdvisorDB.gearFor = "prot"
  local chosenSpec = CA.buildSpec()
  check(type(chosenSpec) == "table" and chosenSpec.profileSource == "chosen"
      and chosenSpec.tankPosture == "threat-first",
    "I. buildSpec chosen path carries tankPosture")
  ChestAdvisorDB.gearFor = "auto"
  local savedAuto, savedFrom = CA.autoTalentPick, CA.specFromTalents
  CA.autoTalentPick = function()
    return { entry = { orderWord = "spell", role = "TANK", name = "Protection",
      weightsKey = "prot" }, tree = "Protection" }
  end
  CA.specFromTalents = function() return nil end
  local talentsSpec = CA.buildSpec()
  CA.autoTalentPick, CA.specFromTalents = savedAuto, savedFrom
  check(type(talentsSpec) == "table" and talentsSpec.profileSource == "talents"
      and talentsSpec.tankPosture == "threat-first",
    "I. buildSpec talents path carries tankPosture (got " .. tostring(talentsSpec and talentsSpec.profileSource) .. ")")
  -- and the spec read back from the settings agrees
  ChestAdvisorDB = freshDB()
  check(CA.buildSpec().tankPosture == "balanced", "I. a fresh character's built spec carries balanced")

  -- source: all three buildSpec return paths carry the field (one line each)
  local f = io.open(TOUCH .. "ChestAdvisor/ChestAdvisor.lua", "r")
  local srcText = f and f:read("*a") or ""
  if f then f:close() end
  local n = 0
  for _ in srcText:gmatch("tankPosture = postureWord%(%)(,)") do n = n + 1 end
  check(n == 3, "I. buildSpec writes tankPosture = postureWord() on all three paths (found " .. n .. ")")

  CA.scan, CA._invalidateJudgements = origScan, origInval
  ChestAdvisorDB = freshDB()
end

-- ═══════════════════════════════════════════════════════════════════════════
-- J. NO WEIGHTS CHANGE, NO WEIGHT READ (AC9)
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- WEIGHT_SCHEMA_ONLY still the two held words
  local n = 0
  for _ in pairs(V.WEIGHT_SCHEMA_ONLY) do n = n + 1 end
  check(V.WEIGHT_SCHEMA_ONLY.BonusArmor == true and V.WEIGHT_SCHEMA_ONLY.BlockChance == true and n == 2,
    "J. WEIGHT_SCHEMA_ONLY is still exactly BonusArmor + BlockChance")
  -- tankWeaponOrder list unchanged
  local tw = V.tankWeaponOrder("PALADIN", "spell", "TANK")
  check(type(tw) == "table" and table.concat(tw, ",") == "Strength,Agility,Stamina,Intellect,Hit,Defense,Dodge,Parry,HolyPower,SpellPower",
    "J. tankWeaponOrder is the pinned list (got " .. tostring(type(tw) == "table" and table.concat(tw, ",")) .. ")")
  -- BLC still 0.5 on the two tank tables
  local pt, wt = V.weightsFor("PALADIN", "tank", "TANK"), V.weightsFor("WARRIOR", "tank", "TANK")
  check(type(pt) == "table" and pt.BLC == 0.5, "J. PALADIN.tank BLC is still 0.5")
  check(type(wt) == "table" and wt.BLC == 0.5, "J. WARRIOR.tank BLC is still 0.5")

  -- The authority path reads no weight table: TankAuthority.lua may expose the
  -- pure weightsFor read (S4 D15, for the Upgrades panel's bracket line) but
  -- otherwise mentions none of the weights API, and a decide() run with
  -- StatForge.Weights removed and Verdict.weightsFor wrapped answers
  -- identically without calling it.
  local f = io.open(MODELS .. "TankAuthority.lua", "r")
  local taSrc = f and f:read("*a") or ""
  if f then f:close() end
  -- Strip the comments: the header NAMES the weights API to say it never
  -- touches it. The code must not call it. S4 D15 allows the one pure
  -- weightsFor(spec) read; every other weights identifier stays forbidden.
  local taCode = taSrc:gsub("%-%-[^\n]*", "")
  check(taSrc ~= "" and taCode:find("weightsFor", 1, true) ~= nil
      and taCode:find("WEIGHT_KEYS", 1, true) == nil
      and taCode:find("StatForge", 1, true) == nil and taCode:find("WEIGHT_SCHEMA_ONLY", 1, true) == nil
      and taCode:find("Weights", 1, true) == nil,
    "J. TankAuthority.lua's code names weightsFor (S4 D15 pure read) and never WEIGHT_KEYS / StatForge / Weights / WEIGHT_SCHEMA_ONLY")
  local savedWeights = StatForgeDB and rawget(_G, "StatForge")
  local store = rawget(_G, "StatForge")
  local savedTables = type(store) == "table" and store.Weights or nil
  local calls = 0
  local origW = V.weightsFor
  V.weightsFor = function(...) calls = calls + 1; return origW(...) end
  if type(store) == "table" then store.Weights = nil end
  local spec = specFor("dungeon", 49)
  local tok, clause = TA.decide(V.statTable(RING, "candidate"), V.statTable(VANA, "worn"), spec, totalsAt(49), "Finger")
  if type(store) == "table" then store.Weights = savedTables end
  V.weightsFor = origW
  -- Phase 1B re-pin (Hammer removal + Holy Strike normalization): threat -0.4%.
  check(tok == "NOT_UPGRADE" and clause == "net loss (survival -0.9% · threat -0.4%)",
    "J. decide() answers with StatForge.Weights absent (" .. fmt(tok, clause) .. ")")
  check(calls == 0, "J. weightsFor is never called on the authority path (got " .. calls .. ")")
  _ = savedWeights
end

-- ═══════════════════════════════════════════════════════════════════════════
-- K. THE S1 SHADOW REPORT IS RETIRED (AC10)
-- ═══════════════════════════════════════════════════════════════════════════
do
  check(V.verdictShadow == nil, "K. Verdict.verdictShadow is nil")
  check(V.__verdictShadowWrapped == nil, "K. Verdict.evaluate is not wrapped")
  check(io.open(MODELS .. "VerdictShadow.lua", "r") == nil, "K. Models/VerdictShadow.lua is deleted")
  local toc = io.open(root .. "/MightiePack/MightiePack.toc", "r")
  local tocText = toc and toc:read("*a") or ""
  if toc then toc:close() end
  check(tocText:find("VerdictShadow", 1, true) == nil, "K. the TOC no longer lists VerdictShadow.lua")
  local threatAt = tocText:find("Modules/Models/Threat.lua", 1, true)
  local taAt = tocText:find("Modules/Models/TankAuthority.lua", 1, true)
  check(threatAt ~= nil and taAt ~= nil and taAt > threatAt,
    "K. the TOC lists Modules/Models/TankAuthority.lua after Threat.lua")
  -- /up shadow answers unknown command
  local savedShadow = { total = 7, moved = {} }
  ChestAdvisorDB.shadow = savedShadow
  local out = slash("shadow")
  check(out:find("unknown command: shadow", 1, true) ~= nil,
    "K. /up shadow answers 'unknown command: shadow' (got " .. out:sub(1, 90) .. ")")
  check(type(ChestAdvisorDB.shadow) == "table" and ChestAdvisorDB.shadow.total == 7,
    "K. ChestAdvisorDB.shadow is left untouched")
  -- an authority-scoped evaluate writes nothing to the shadow store either
  local v = eval(RING, VANA, specFor("dungeon", 49), "Finger", totalsAt(49))
  check(v == "NOT_UPGRADE" and ChestAdvisorDB.shadow.total == 7,
    "K. a priced authority pair does not touch ChestAdvisorDB.shadow")
  ChestAdvisorDB.shadow = nil
end

-- ═══════════════════════════════════════════════════════════════════════════
-- L. CLIENT READS (AC4): no extra Tank.ReadTotals
-- ═══════════════════════════════════════════════════════════════════════════
do
  local names = { "UnitHealthMax", "UnitArmor", "UnitDefense", "UnitDefenseSkill",
    "GetDodgeChance", "GetParryChance", "GetBlockChance", "GetShieldBlock",
    "UnitHPPerStamina", "issecretvalue", "GetSpellBonusDamage", "GetSpellBonusHealing" }
  local old = {}
  for _, n in ipairs(names) do old[n] = rawget(_G, n) end
  local oldLevel = UnitLevel
  _G.UnitHealthMax = function() return 3024 end
  _G.UnitArmor = function() return 3537, 4000 end
  _G.UnitDefense = function() return 233, 100 end
  _G.UnitDefenseSkill = function() return 233 end
  _G.UnitLevel = function() return 48 end
  _G.GetDodgeChance = function() return 4.2 end
  _G.GetParryChance = function() return 4.7 end
  _G.GetBlockChance = function() return 4.7 end
  _G.GetShieldBlock = function() return 39 end
  _G.UnitHPPerStamina = function() return 15 end
  _G.issecretvalue = function() return false end
  _G.GetSpellBonusDamage = function() return 95 end
  _G.GetSpellBonusHealing = function() return 129 end

  local count = 0
  local origRead = T.ReadTotals
  T.ReadTotals = function(...) count = count + 1; return origRead(...) end

  -- totals already carrying a tank block: zero reads for N calls.
  T._cachedTank = nil
  count = 0
  local T48 = totalsAt(48)
  for i = 1, 3 do
    local v, r, d = eval(STA15, STA5, specFor("dungeon", 48), "Shoulder", T48)
    check(v == "UPGRADE" and type(d) == "table" and type(d.tankAuthority) == "table",
      "L. leg " .. i .. ": priced from the supplied tank snapshot")
  end
  check(count == 0, "L. totals.tank present: zero Tank.ReadTotals calls for 3 evaluates (got " .. count .. ")")

  -- live-shape totals (no tank block): at most ONE read for N calls in the
  -- epoch; the next pair reuses Tank._cachedTank.
  T._cachedTank = nil
  count = 0
  local live = liveTotals(48)
  for i = 1, 3 do
    local v, r, d = eval(STA15, STA5, specFor("dungeon", 48), "Shoulder", live)
    check(v == "UPGRADE" and type(d) == "table" and type(d.tankAuthority) == "table",
      "L. live leg " .. i .. ": priced from one snapshot")
  end
  check(count == 1, "L. live-shape totals: exactly one Tank.ReadTotals call for 3 evaluates (got " .. count .. ")")
  check(type(T._cachedTank) == "table", "L. the snapshot is served from Tank._cachedTank")
  count = 0
  local v4 = eval(STA15, STA5, specFor("dungeon", 48), "Shoulder", live)
  check(v4 == "UPGRADE" and count == 0, "L. the next pair pays no read (got " .. count .. ")")

  -- Threat triggers no reads: the counter only ever counts Tank.ReadTotals.
  T._cachedTank = nil
  count = 0
  TH.judge(V.statTable(STA15, "candidate"), V.statTable(STA5, "worn"), specFor("dungeon", 48), live)
  check(count == 0, "L. Threat.judge triggers no Tank.ReadTotals call")

  T.ReadTotals = origRead
  T._cachedTank = nil
  _G.UnitLevel = oldLevel
  for _, n in ipairs(names) do _G[n] = old[n] end
  ChestAdvisorDB = freshDB()
end

if failed == 0 then
  print(string.format("touchstone_s2_tank_authority_spec: %d check(s), 0 failed", checks))
  print("touchstone_s2_tank_authority_spec: ok")
else
  print(string.format("touchstone_s2_tank_authority_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
