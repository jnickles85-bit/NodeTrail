-- touchstone_s3_healer_rest_authority_spec.lua — card t_d3f4dc3c (S3): the Healer
-- authority for the remaining four healer profiles — SHAMAN resto, DRUID resto,
-- PRIEST holy, PRIEST disc (one table of owned class -> weights key pairs; the
-- Holy gate, band, word classes, clauses and fallback unchanged).
--
-- Design: C:/Users/Player/Jia/MightiePack/hermes-laptop/2026-12-17-s3-healer-rest-design.md
-- (lena, card t_48831355), §14 S3H-AC1 .. S3H-AC14, §15.1 sections A-M.
-- Director rulings on the design's flags (Mira, 2026-12-17): F1 the band stays
-- on the about-even clause; F2 `spPerSpirit` stays gated behind a measured
-- slope (one Spirit rule for the family); F3 the paladin's wide dungeon band
-- does not generalise (accepted, model physics); F4 weapons out (A7(d) open);
-- F5 baseline = the owner's paladin totals on four other sheets; F6
-- "spPerSpirit" added to H.STAMP.declaredCells; F7 HA.SPEC_CLASS / HA.SPEC_KEY
-- removed (HA.OWNED_KEYS is the one source of truth); F8 "healing" stays the
-- axis noun for all five profiles.
--
-- What this spec pins (design §15.1 sections A-M):
--   A. SCOPE (S3H-AC1) — the owns matrix of §3.3, healingContext parity,
--      OWNED_KEYS shape, the removed constants, the nil control,
--      out-of-scope byte-identical.
--   B. WORDS (S3H-AC2) — 7/43/4 over Verdict.KNOWN, wordClass matrix,
--      UNMEASURED_ORDER, precedence, the tail for all four profiles.
--   C. FLAG SCOPE (S3H-AC3) — 4-arg parity against the 4827cc4 base snapshot
--      (4 profiles x 3 contexts x 8 fixtures = 96 cells), no `ignored` key,
--      only HealerAuthority passes the flag (source scan over the TOC).
--   D. THE GATE (S3H-AC4) — A2 arithmetic at the boundary, FLOOR = 0.005,
--      judgeState recorded never read.
--   E. ANCHORS (S3H-AC6) — the §12.1-§12.4 rows at decide level + the
--      evaluate-level control (today's ladder tokens).
--   F. PER-PROFILE DIFFERENCES (S3H-AC7) — Int 9 / Crit 1% / Heal 10 /
--      Heal 20 / raid MP5 / Spirit 0.10 / the regen sweep row.
--   G. SPIRIT (S3H-AC2, D6) — no slope named, slope 0.00 priced no tail,
--      slope 0.10 priced, the 4-arg refusal.
--   H. WEAPONS (S3H-AC8, D11) — slot matrix, refused words, the walk, the
--      Sword Skill glove line + d.healerFallback, compareWeapon unchanged.
--   I. FALLBACK + A3 (S3H-AC8) — every cause, the sentence bytes, no tail on
--      a fallback, d.healerAuthority absent.
--   J. DATA HONESTY (S3H-AC11) — H.STAMP incl. spPerSpirit, stamp on the
--      detail, no client read, the totals refusals.
--   K. HOOK AND LEGACY SEAMS (S3H-AC9) — silent for an owned pair, live for
--      a leveling no-role spec of the four classes.
--   L. PANEL LINE (S3H-AC10) — weightsLine() per §10 for the four, paladin
--      and non-owned rows unchanged, weightsFor pure.
--   M. CLAUSE SHAPES (S3H-AC5) — the literal lines of §7.1-§7.4.
--
-- Run from the repo root: lua5.1 tests/touchstone_s3_healer_rest_authority_spec.lua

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
local function fmt(v, r)
  return tostring(v) .. " | " .. tostring(r):sub(1, 150)
end
local function join(list)
  return table.concat(list or {}, ",")
end
local function countKeys(t)
  local n = 0
  for _ in pairs(t or {}) do n = n + 1 end
  return n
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
local PLAYER_LEVEL = 49
function UnitClass(unit) if unit == "player" then return "Paladin", "PALADIN", 2 end end
function UnitLevel(unit) if unit == "player" then return PLAYER_LEVEL end end
function UnitName(unit) if unit == "player" then return "Mightie Heal" end end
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
loadFile(MODELS .. "Healer.lua", "Healer.lua", pkg)
loadFile(MODELS .. "HealerAuthority.lua", "HealerAuthority.lua", pkg)
local CA = _G.ChestAdvisor
local V = _G.Verdict
if type(CA) == "table" and type(CA.Enable) == "function" then pcall(CA.Enable) end
local T = pkg.Models and pkg.Models.Tank
local TA = pkg.Models and pkg.Models.TankAuthority
local H = pkg.Models and pkg.Models.Healer
local HA = pkg.Models and pkg.Models.HealerAuthority
local UI = CA and CA.tooltipUI
check(type(CA) == "table" and type(V) == "table" and type(UI) == "table", "the shipped stack loads")
check(type(H) == "table" and type(HA) == "table" and type(TA) == "table" and type(T) == "table",
  "the models and both authorities load")
check(pkg.Models.HealerAuthority == HA, "the authority is published on pkg.Models.HealerAuthority")
check(V.healerAuthority == HA, "the authority is published on Verdict.healerAuthority")
if type(CA) ~= "table" or type(V) ~= "table" or type(H) ~= "table" or type(HA) ~= "table" then
  print(("touchstone_s3_healer_rest_authority_spec: %d checks, %d failed (cannot continue)"):format(checks, failed))
  os.exit(1)
end

-- ── Helpers and fixtures ────────────────────────────────────────────────────
local MODE = { unmeasured = true }

local PROFILES = {
  { tag = "shaman", name = "SHAMAN resto", class = "SHAMAN", key = "resto", tree = "Restoration" },
  { tag = "druid", name = "DRUID resto", class = "DRUID", key = "resto", tree = "Restoration" },
  { tag = "holy", name = "PRIEST holy", class = "PRIEST", key = "holy", tree = "Holy" },
  { tag = "disc", name = "PRIEST disc", class = "PRIEST", key = "disc", tree = "Discipline" },
}
local PALADIN_HOLY = { tag = "paladin", name = "PALADIN holy", class = "PALADIN", key = "holy", tree = "Holy" }
local ALL_FIVE = { PALADIN_HOLY, PROFILES[1], PROFILES[2], PROFILES[3], PROFILES[4] }

local function applyOver(s, over)
  if type(over) == "table" then
    for k, v in pairs(over) do
      -- `false` REMOVES the field (a Lua table literal cannot carry a nil
      -- value, so `{ talentTree = nil }` would silently keep the default).
      if v == false then s[k] = nil else s[k] = v end
    end
  end
  return s
end
local function specFor(p, ctx, lv, over)
  local s = { class = p.class, weightsKey = p.key, level = lv or 49,
    context = ctx or "dungeon", role = "spell", clientRole = "HEALER",
    profileSource = "talents", talentTree = p.tree,
    order = V.classRoleOrder(p.class, "spell") }
  return applyOver(s, over)
end
local function otherSpec(class, key, ctx, over, role, clientRole)
  local s = { class = class, weightsKey = key, level = 49, context = ctx or "dungeon",
    role = role or "spell", clientRole = clientRole or "HEALER",
    profileSource = "talents", order = V.classRoleOrder(class, role or "spell") }
  return applyOver(s, over)
end
-- The owner's L49 totals (design §9, F5): level 49, pool 2735, bonusHealing
-- 205, crit 21.9, haste 15.0, regenCasting 0, Intellect 119, Spirit 95. No
-- Spirit slope unless a leg passes one. The same declared numbers on each
-- profile sheet.
local function ownerTotals(over)
  local t = { level = 49, pool = 2735, bonusHealing = 205, crit = 21.9, haste = 15.0,
    regenCasting = 0, stats = { Intellect = 119, Spirit = 95 } }
  if type(over) == "table" then for k, v in pairs(over) do t[k] = v end end
  return t
end
-- The S5-canonical stat tables (§12.1).
local WALL = { Armor = 126, Block = 3, Healing = 6, SpellDamage = 11, MP5 = 3 }
local PROPHET = { Intellect = 9, Spirit = 5 }

local function decide(cand, eq, spec, tot, slot)
  return HA.decide(cand, eq, spec, tot or ownerTotals(), slot or "Off Hand")
end
local function evaluate(cand, eq, spec, slot, tot)
  return V.evaluate(cand, eq, spec, nil, slot or "Shoulder", tot or ownerTotals())
end
local function control(cand, eq, spec, slot, tot)
  local saved = V.healerAuthority
  V.healerAuthority = nil
  local bv, br, bd = V.evaluate(cand, eq, spec, nil, slot or "Shoulder", tot or ownerTotals())
  V.healerAuthority = saved
  return bv, br, bd
end
local function plain(text)
  return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end
-- Parsed tooltip-line fixtures (the repo corpus's own) -> stat tables.
local function statsOf(lines, mode)
  return V.statTable(lines, mode, nil) or {}
end
local function decideParsed(candL, eqL, spec, lv, slot)
  return HA.decide(statsOf(candL, "candidate"), statsOf(eqL, "worn"), spec,
    ownerTotals({ level = lv or 49 }), slot or "Shoulder")
end

local WALL_L = { "Wall of Water", "Binds when picked up", "Off Hand", "Shield", "126 Armor",
  "+3 Block", "Equip: Increases healing done by up to 6 and damage done by up to 11 for all magical spells and effects." }
local PROPHET_L = { "British Shield of the Prophet", "Binds when picked up", "Off Hand", "Shield",
  "196 Armor", "+9 Intellect", "+5 Spirit" }
local KHAN = { "Khan's Mantle", "Soulbound", "Shoulder", "Leather", "194 Armor", "+12 Agility", "Durability 50 / 50" }
local PADS = { "Berylline Pads", "Soulbound", "Shoulder", "Cloth", "39 Armor", "+5 Stamina", "+10 Intellect",
  "Equip: Increases damage and healing done by magical spells and effects by up to 7.", "Durability 48 / 50" }
local CAPE = { "Darktide Cape", "Soulbound", "Back", "28 Armor", "+6 Agility", "+7 Stamina" }
local CLOAK = { "Wild Leather Cloak of the Physician", "Soulbound", "Back", "33 Armor", "+9 Stamina", "+5 Intellect",
  "Equip: Increases healing done by up to 8 and damage done by up to 3 for all magical spells and effects.",
  "Requires Level 45" }
local RING = { "Iridium Circle of the Bandit", "Binds when equipped", "Finger", "+3 Agility", "+7 Stamina",
  "Equip: +8 Attack Power.", "Requires Level 38" }
local VANA = { "Vanadium Loop of the Knight", "Soulbound", "Finger", "+5 Strength", "+9 Stamina",
  "Equip: Increases damage and healing done by magical spells and effects by up to 4.", "Requires Level 46" }

-- ═══════════════════════════════════════════════════════════════════════════
-- A. SCOPE (S3H-AC1) — the owns matrix of §3.3, publication, nil control
-- ═══════════════════════════════════════════════════════════════════════════
do
  local OWN = (type(HA.OWNED_KEYS) == "table") and HA.OWNED_KEYS or {}
  check(type(HA.OWNED_KEYS) == "table", "A. HA.OWNED_KEYS is the published ownership table")
  check(type(OWN.PALADIN) == "table" and OWN.PALADIN.holy == true and countKeys(OWN.PALADIN) == 1,
    "A. OWNED_KEYS.PALADIN = { holy } (the live profile, unchanged)")
  check(type(OWN.SHAMAN) == "table" and OWN.SHAMAN.resto == true and countKeys(OWN.SHAMAN) == 1,
    "A. OWNED_KEYS.SHAMAN = { resto }")
  check(type(OWN.DRUID) == "table" and OWN.DRUID.resto == true and countKeys(OWN.DRUID) == 1,
    "A. OWNED_KEYS.DRUID = { resto }")
  check(type(OWN.PRIEST) == "table" and OWN.PRIEST.holy == true and OWN.PRIEST.disc == true
    and countKeys(OWN.PRIEST) == 2, "A. OWNED_KEYS.PRIEST = { holy, disc }")
  check(countKeys(OWN) == 4,
    "A. OWNED_KEYS is the four healer classes / five class->key pairs (got " .. countKeys(OWN) .. " classes)")
  check(OWN.PALADIN ~= nil and OWN.PALADIN.holy == true
    and OWN.PRIEST ~= nil and OWN.PRIEST.holy == true,
    "A. the key collision is explicit: PALADIN holy and PRIEST holy are separate class rows")
  check(HA.SPEC_CLASS == nil and HA.SPEC_KEY == nil,
    "A. HA.SPEC_CLASS / HA.SPEC_KEY are removed (D13 / F7)")
  check(HA.name == "healerAuthority", "A. HA.name is healerAuthority (got " .. tostring(HA.name) .. ")")
  check(HA.FLOOR == 0.005, "A. HA.FLOOR is the A2 0.5% floor (got " .. tostring(HA.FLOOR) .. ")")
  local haKeys = {}
  for k in pairs(HA) do haKeys[#haKeys + 1] = k end
  table.sort(haKeys)
  check(join(haKeys) == "FLOOR,ModeForSlot,OWNED_KEYS,decide,gate,name,owns,weightsFor",
    "A. the HA surface is OWNED_KEYS in place of the two scalars + ModeForSlot, no new constant (got " .. join(haKeys) .. ")")

  local trueCases, falseCases = {}, {}
  for _, p in ipairs(PROFILES) do
    trueCases[#trueCases + 1] = { p.name .. " Shoulder, dungeon", specFor(p, "dungeon"), "Shoulder" }
    trueCases[#trueCases + 1] = { p.name .. " Off Hand, dungeon", specFor(p, "dungeon"), "Off Hand" }
    trueCases[#trueCases + 1] = { p.name .. " Shoulder, raid", specFor(p, "raid"), "Shoulder" }
    trueCases[#trueCases + 1] = { p.name .. " lowercase slot word", specFor(p, "dungeon"), "shoulder" }
    trueCases[#trueCases + 1] = { p.name .. " leveling + talentTree", specFor(p, "leveling"), "Shoulder" }
    trueCases[#trueCases + 1] = { p.name .. " leveling, no tree, /up role spell", specFor(p, "leveling", 49, { talentTree = false, recordedRole = "spell" }), "Shoulder" }
    trueCases[#trueCases + 1] = { p.name .. " dungeon, no tree, no role", specFor(p, "dungeon", 49, { talentTree = false }), "Shoulder" }
    -- Verdict.weightsKeyFor resolves the key from the talent tree for the two
    -- nature classes only (a priest's tree read is nil at this base; buildSpec
    -- always carries a weightsKey, so the real priest spec has one).
    if p.tag == "shaman" or p.tag == "druid" then
      trueCases[#trueCases + 1] = { p.name .. " weightsKey resolved by Verdict.weightsKeyFor", specFor(p, "dungeon", 49, { weightsKey = false }), "Shoulder" }
    end

    falseCases[#falseCases + 1] = { p.name .. " Ranged", specFor(p, "dungeon"), "Ranged" }
    falseCases[#falseCases + 1] = { p.name .. " nil slot word", specFor(p, "dungeon"), nil }
    falseCases[#falseCases + 1] = { p.name .. " numeric slot word", specFor(p, "dungeon"), 7 }
    falseCases[#falseCases + 1] = { p.name .. " leveling, no tree, no role", specFor(p, "leveling", 49, { talentTree = false }), "Shoulder" }
    falseCases[#falseCases + 1] = { p.name .. " leveling, no tree, /up role melee", specFor(p, "leveling", 49, { talentTree = false, recordedRole = "melee" }), "Shoulder" }
    falseCases[#falseCases + 1] = { p.name .. " dungeon, recorded melee, role melee", specFor(p, "dungeon", 49, { recordedRole = "melee", role = "melee" }), "Shoulder" }
  end
  -- Off-spec keys of the four healer classes.
  falseCases[#falseCases + 1] = { "SHAMAN elemental", otherSpec("SHAMAN", "elemental", "dungeon", { talentTree = "Elemental" }), "Shoulder" }
  falseCases[#falseCases + 1] = { "SHAMAN enhancement", otherSpec("SHAMAN", "enhancement", "dungeon", { talentTree = "Enhancement" }), "Shoulder" }
  falseCases[#falseCases + 1] = { "DRUID balance", otherSpec("DRUID", "balance", "dungeon", { talentTree = "Balance" }), "Shoulder" }
  falseCases[#falseCases + 1] = { "DRUID feral_cat", otherSpec("DRUID", "feral_cat", "dungeon", { talentTree = "Feral Combat" }), "Shoulder" }
  falseCases[#falseCases + 1] = { "DRUID feral_bear", otherSpec("DRUID", "feral_bear", "dungeon", { talentTree = "Feral Combat" }, "spell", "TANK"), "Shoulder" }
  falseCases[#falseCases + 1] = { "PRIEST shadow", otherSpec("PRIEST", "shadow", "dungeon", { talentTree = "Shadow" }), "Shoulder" }
  falseCases[#falseCases + 1] = { "PALADIN prot", specFor(PALADIN_HOLY, "dungeon", 49, { weightsKey = "prot", clientRole = "TANK", talentTree = "Protection" }), "Shoulder" }
  falseCases[#falseCases + 1] = { "PALADIN ret", specFor(PALADIN_HOLY, "dungeon", 49, { weightsKey = "ret", talentTree = "Retribution" }), "Shoulder" }
  -- The class half of class+key (D1 / S3H-AC1): a key owned for another class is
  -- NOT owned here — PALADIN/PRIEST share "holy", SHAMAN/DRUID share "resto".
  -- The 4th field (true) makes the loop below also pin weightsFor == nil.
  falseCases[#falseCases + 1] = { "SHAMAN with the shared key holy (key alone is not enough)",
    otherSpec("SHAMAN", "holy", "dungeon", { talentTree = "Holy" }), "Shoulder", true }
  falseCases[#falseCases + 1] = { "PRIEST with the shared key resto (key alone is not enough)",
    otherSpec("PRIEST", "resto", "dungeon", { talentTree = "Restoration" }), "Shoulder", true }
  falseCases[#falseCases + 1] = { "MAGE with an owned key (holy)",
    otherSpec("MAGE", "holy", "dungeon", { talentTree = "Holy" }), "Shoulder", true }
  -- Other classes / off profiles.
  falseCases[#falseCases + 1] = { "MAGE frost", otherSpec("MAGE", "frost", "dungeon", { talentTree = "Frost" }), "Shoulder" }
  falseCases[#falseCases + 1] = { "WARRIOR arms", otherSpec("WARRIOR", "arms", "dungeon", { talentTree = "Arms" }), "Shoulder" }
  falseCases[#falseCases + 1] = { "WARRIOR prot", otherSpec("WARRIOR", "prot", "dungeon", { talentTree = "Protection" }, "spell", "TANK"), "Shoulder" }
  falseCases[#falseCases + 1] = { "SHAMAN resto, clientRole DAMAGE (not a healer)", specFor(PROFILES[1], "dungeon", 49, { clientRole = "DAMAGE" }), "Shoulder" }
  falseCases[#falseCases + 1] = { "nil spec", nil, "Shoulder" }
  falseCases[#falseCases + 1] = { "non-table spec", "SHAMAN", "Shoulder" }

  for _, c in ipairs(trueCases) do
    check(HA.owns(c[2], c[3]) == true, "A. owns is true for " .. c[1]
      .. " (got " .. tostring(HA.owns(c[2], c[3])) .. ")")
  end
  for _, c in ipairs(falseCases) do
    local owned = HA.owns(c[2], c[3])
    local ok = owned == false
    local msg = "A. owns is false for " .. c[1] .. " (got " .. tostring(owned) .. ")"
    if c[4] then
      local wf = HA.weightsFor(c[2])
      ok = ok and wf == nil
      msg = msg .. " and weightsFor is nil (got " .. tostring(wf) .. ")"
    end
    check(ok, msg)
  end
  local savedLegacy = V.LEGACY_ORDER_DECIDES
  V.LEGACY_ORDER_DECIDES = true
  for _, p in ipairs(PROFILES) do
    check(HA.owns(specFor(p, "dungeon"), "Shoulder") == false,
      "A. " .. p.name .. ": owns is false while Verdict.LEGACY_ORDER_DECIDES is true")
  end
  V.LEGACY_ORDER_DECIDES = savedLegacy
  for _, p in ipairs(PROFILES) do
    check(HA.owns(specFor(p, "dungeon"), "Shoulder") == true,
      "A. " .. p.name .. ": owns reads LEGACY_ORDER_DECIDES at call time (true again after restore)")
  end

  -- healingContext parity (§3.3): the gate is a function of the spec's role
  -- shape, not of the class — identical for all five healer profiles, and
  -- H.applies (the model's own gate) answers the same for each.
  local CTX_ROWS = {
    { "dungeon", { context = "dungeon" }, true },
    { "raid", { context = "raid" }, true },
    { "leveling + talentTree", { context = "leveling" }, true },
    { "leveling, no tree, /up role spell", { context = "leveling", talentTree = false, recordedRole = "spell" }, true },
    { "leveling, no tree, no role", { context = "leveling", talentTree = false }, false },
    { "dungeon, recorded melee, role melee", { context = "dungeon", recordedRole = "melee", role = "melee" }, false },
  }
  for _, p in ipairs(ALL_FIVE) do
    for _, r in ipairs(CTX_ROWS) do
      local s = specFor(p, "leveling", 49, { context = r[2].context })
      if r[2].talentTree == false then s.talentTree = nil end
      if r[2].recordedRole ~= nil then s.recordedRole = r[2].recordedRole end
      if r[2].role ~= nil then s.role = r[2].role end
      check(V.healingContext(s) == r[3], "A. healingContext " .. p.name .. " / " .. r[1] .. " is "
        .. tostring(r[3]) .. " (got " .. tostring(V.healingContext(s)) .. ")")
      check(H.applies(s) == r[3], "A. H.applies " .. p.name .. " / " .. r[1] .. " is "
        .. tostring(r[3]) .. " (got " .. tostring(H.applies(s)) .. ")")
    end
  end

  -- decide declines a Ranged pair (stays out of scope in Phase 0): all four returns nil.
  for _, p in ipairs(PROFILES) do
    local t, r, d, fb = HA.decide(WALL, PROPHET, specFor(p, "dungeon"), ownerTotals(), "Ranged")
    check(t == nil and r == nil and d == nil and fb == nil,
      "A. " .. p.name .. ": decide declines a Ranged pair (all four returns nil)")
  end

  -- The published hook is read at CALL time: `Verdict.healerAuthority = nil`
  -- is the control run (ladder + the legacy healer seams, as at 4827cc4).
  local sDun = specFor(PROFILES[1], "dungeon")
  for _, p in ipairs(PROFILES) do
    local s = specFor(p, "dungeon")
    local cv, cr = control(WALL_L, PROPHET_L, s, "Off Hand")
    check(cv == "TRADE_OFF", "A. control (authority nil) " .. p.name
      .. ": shield Wall vs Prophet, dungeon is today's TRADE_OFF (got " .. fmt(cv, cr) .. ")")
    local av, ar, ad = evaluate(WALL_L, PROPHET_L, s, "Off Hand")
    check(av ~= cv or ar ~= cr, "A. " .. p.name
      .. ": the authority differs from the control on the shield pair (" .. fmt(av, ar) .. ")")
    check(type(ad) == "table" and type(ad.healerAuthority) == "table"
      and ad.healerAuthority.weightsKey == p.key,
      "A. " .. p.name .. ": d.healerAuthority.weightsKey is the spec's own key " .. p.key)
  end

  -- Out of scope is byte-identical armed vs control, with no authority record.
  local function identical(label, cand, eq, spec, slot, tot)
    local bv, br = control(cand, eq, spec, slot, tot)
    local av, ar, ad = evaluate(cand, eq, spec, slot, tot)
    check(bv == av and br == ar,
      "A. " .. label .. ": byte-identical to the control (" .. fmt(bv, br) .. " vs " .. fmt(av, ar) .. ")")
    check(type(ad) ~= "table" or (ad.healerAuthority == nil and ad.healerFallback == nil),
      "A. " .. label .. ": no healer authority record on the detail")
    return av, ar
  end
  local HEAL10 = { "Test Shoulder", "Plate", "400 Armor",
    "Equip: Increases healing done by up to 10 and damage done by up to 5 for all magical spells and effects." }
  local PLAIN = { "Test Shoulder B", "Plate", "400 Armor" }
  identical("PRIEST shadow", HEAL10, PLAIN, otherSpec("PRIEST", "shadow", "dungeon", { talentTree = "Shadow" }))
  identical("SHAMAN elemental", HEAL10, PLAIN, otherSpec("SHAMAN", "elemental", "dungeon", { talentTree = "Elemental" }))
  identical("DRUID balance", HEAL10, PLAIN, otherSpec("DRUID", "balance", "dungeon", { talentTree = "Balance" }))
  identical("DRUID feral_bear", HEAL10, PLAIN, otherSpec("DRUID", "feral_bear", "dungeon", { talentTree = "Feral Combat" }, "spell", "TANK"))
  identical("PALADIN prot", HEAL10, PLAIN,
    specFor(PALADIN_HOLY, "dungeon", 49, { weightsKey = "prot", clientRole = "TANK", talentTree = "Protection" }))
  identical("PALADIN ret", HEAL10, PLAIN,
    specFor(PALADIN_HOLY, "dungeon", 49, { weightsKey = "ret", talentTree = "Retribution" }))
  identical("WARRIOR prot", HEAL10, PLAIN,
    otherSpec("WARRIOR", "prot", "dungeon", { talentTree = "Protection" }, "spell", "TANK"))
  identical("leveling no-role SHAMAN resto", HEAL10, PLAIN,
    specFor(PROFILES[1], "leveling", 49, { talentTree = false }))
  identical("leveling no-role PRIEST disc", HEAL10, PLAIN,
    specFor(PROFILES[4], "leveling", 49, { talentTree = false }))
  identical("SHAMAN resto Ranged", HEAL10, PLAIN, specFor(PROFILES[1], "dungeon"), "Ranged")
  check(HA.owns(sDun, "Shoulder") == true, "A. owns is read at call time (shaman shoulder is owned)")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- B. THE WORD TABLE (S3H-AC2)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local ORDER = {
    "Armor", "Stamina", "Strength", "Agility",
    "Block", "BlockChance", "BonusArmor", "Defense", "Dodge", "Parry",
    "Hit", "HP5", "Expertise", "ExpertiseRating", "SpellPenetration",
    "SpellDamage",
    "HolyPower", "FirePower", "FrostPower", "ShadowPower", "NaturePower", "ArcanePower",
    "AttackPower", "RangedAttackPower", "FeralAttackPower",
    "HolyResistance", "FireResistance", "NatureResistance", "FrostResistance",
    "ShadowResistance", "ArcaneResistance",
    "Herbalism", "Mining", "Skinning", "Fishing", "Cooking", "FirstAid", "Enchanting",
    "Alchemy", "Blacksmithing", "Leatherworking", "Tailoring", "Engineering",
  }
  local LABELS = {
    "Armor", "Stamina", "Strength", "Agility",
    "Block", "Block Chance", "Bonus Armor", "Defense", "Dodge", "Parry",
    "Hit", "HP5", "Expertise", "Expertise Rating", "Spell Penetration",
    "Spell Damage",
    "Holy Power", "Fire Power", "Frost Power", "Shadow Power", "Nature Power", "Arcane Power",
    "Attack Power", "RangedAttackPower", "Feral AP",
    "Holy Resistance", "Fire Resistance", "Nature Resistance", "Frost Resistance",
    "Shadow Resistance", "Arcane Resistance",
    "Herbalism", "Mining", "Skinning", "Fishing", "Cooking", "FirstAid", "Enchanting",
    "Alchemy", "Blacksmithing", "Leatherworking", "Tailoring", "Engineering",
  }
  local PRICED = { "Healing", "SpellPower", "Intellect", "Crit", "Haste", "MP5", "Spirit" }
  local WEAPON = { "WeaponDps", "WeaponSpeed", "WeaponSkill", "WandDps" }

  check(#ORDER == 43, "B. the design §5.1 list has 43 words (got " .. #ORDER .. ")")
  local actual = type(H.UNMEASURED_ORDER) == "table" and H.UNMEASURED_ORDER or {}
  check(#actual == 43, "B. H.UNMEASURED_ORDER has 43 words (got " .. #actual .. ")")
  check(join(actual) == join(ORDER), "B. H.UNMEASURED_ORDER order is §5.1's canonical order")
  check(type(H.UNMEASURED) == "table" and countKeys(H.UNMEASURED) == 43,
    "B. H.UNMEASURED is a 43-key set (got " .. countKeys(H.UNMEASURED) .. ")")
  for i, w in ipairs(ORDER) do
    check(H.UNMEASURED[w] == true, "B. H.UNMEASURED[" .. w .. "] is true")
    check(H.wordClass(w) == "refused", "B. wordClass(" .. w .. ") without the flag is refused (got "
      .. tostring(H.wordClass(w)) .. ")")
    check(H.wordClass(w, MODE) == "unmeasured", "B. wordClass(" .. w .. ", mode) is unmeasured (got "
      .. tostring(H.wordClass(w, MODE)) .. ")")
    check(H.wordClass(w, {}) == "refused", "B. wordClass(" .. w .. ", {}) is refused")
    check(V.orderStatLabel(w) == LABELS[i], "B. tail label for " .. w .. " is " .. LABELS[i]
      .. " (got " .. tostring(V.orderStatLabel(w)) .. ")")
  end
  for _, w in ipairs(PRICED) do
    check(H.wordClass(w) == "priced", "B. wordClass(" .. w .. ") is priced (got " .. tostring(H.wordClass(w)) .. ")")
    check(H.wordClass(w, MODE) == "priced", "B. PRECEDENCE: " .. w .. " stays priced under the flag (got "
      .. tostring(H.wordClass(w, MODE)) .. ")")
    check(H.UNMEASURED[w] == nil, "B. " .. w .. " is not on the unmeasured list")
  end
  for _, w in ipairs(WEAPON) do
    check(H.wordClass(w) == "refused", "B. " .. w .. " is refused (got " .. tostring(H.wordClass(w)) .. ")")
    check(H.wordClass(w, MODE) == "refused", "B. " .. w .. " stays refused under the flag (got "
      .. tostring(H.wordClass(w, MODE)) .. ")")
    check(H.UNMEASURED[w] == nil, "B. " .. w .. " is not on the unmeasured list")
  end
  check(H.wordClass("Xyz", MODE) == "refused", "B. an unknown word is refused under the flag")
  check(H.wordClass(nil, MODE) == "refused", "B. nil is refused under the flag")
  check(H.wordClass(42, MODE) == "refused", "B. a non-string is refused under the flag")
  check(H.wordClass("Spirit", nil) == "priced", "B. wordClass(\"Spirit\", nil) is priced")
  check(H.wordClass("Spirit", { unmeasured = false }) == "priced",
    "B. wordClass(\"Spirit\", { unmeasured = false }) is priced")
  check(H.wordClass("Spirit", MODE) == "priced", "B. wordClass(\"Spirit\", mode) is priced")

  -- The tally over Verdict.KNOWN at L49 (read from the shipped source: it is a
  -- file-local table there): priced 7 / unmeasured 43 / refused 4 / none left.
  -- The lists are module-level, so the class of a word is the same for every
  -- profile (design D5): the per-profile check below is the tail order.
  local function knownWords()
    local f = io.open(TOUCH .. "ChestAdvisor/Verdict.lua", "r")
    local text = f and f:read("*a") or ""
    if f then f:close() end
    local i = text:find("local KNOWN = {", 1, true)
    local j = i and text:find("\n}", i, true)
    if not i or not j then return {} end
    local out = {}
    for line in text:sub(i, j):gmatch("[^\r\n]+") do
      if not line:match("^%s*%-%--") then
        local w = line:match('%["([%w]+)"%s*%]%s*=%s*true')
        if w then out[#out + 1] = w end
      end
    end
    return out
  end
  local known = knownWords()
  check(#known == 54, "B. Verdict.KNOWN is the 54-word list (got " .. #known .. ")")
  local tally, tallyNoFlag = { priced = 0, unmeasured = 0, refused = 0 }, { priced = 0, unmeasured = 0, refused = 0 }
  for _, w in ipairs(known) do
    local c = H.wordClass(w, MODE) or "refused"
    tally[c] = (tally[c] or 0) + 1
    local c2 = H.wordClass(w) or "refused"
    tallyNoFlag[c2] = (tallyNoFlag[c2] or 0) + 1
  end
  check(tally.priced == 7 and tally.unmeasured == 43 and tally.refused == 4,
    "B. over KNOWN under the flag: 7 priced / 43 unmeasured / 4 refused (got "
      .. tally.priced .. "/" .. tally.unmeasured .. "/" .. tally.refused .. ")")
  check(tallyNoFlag.priced == 7 and tallyNoFlag.unmeasured == 0 and tallyNoFlag.refused == 47,
    "B. over KNOWN without the flag: 7 priced / 0 unmeasured / 47 refused (got "
      .. tallyNoFlag.priced .. "/" .. tallyNoFlag.unmeasured .. "/" .. tallyNoFlag.refused .. ")")

  -- One multi-word pair per profile: the ignored tail comes back in the
  -- canonical UNMEASURED_ORDER, whoever the spec is. BLOOM RE-PIN (Dec 22,
  -- 2026): the druid's row drops Spirit from the tail — Bloom prices the
  -- druid's Spirit, so it is no longer unmeasured for that profile. The
  -- other three profiles keep the original row, Spirit included.
  for _, p in ipairs(PROFILES) do
    local t, c, d = decide(WALL, PROPHET, specFor(p, "dungeon"), ownerTotals(), "Off Hand")
    local a = type(d) == "table" and d.healerAuthority or nil
    local wantIgnored = "Armor,Block,SpellDamage,Spirit"
    local wantNote = "Armor, Block, Spell Damage, Spirit not measured for healers"
    if p.tag == "druid" then
      wantIgnored = "Armor,Block,SpellDamage"
      wantNote = "Armor, Block, Spell Damage not measured for healers"
    elseif p.tag == "holy" then
      wantIgnored = "Armor,Block,SpellDamage"
      wantNote = "Armor, Block, Spell Damage, Spirit regen not measured for healers"
    end
    check(t == "NOT_UPGRADE" and type(a) == "table" and join(a.ignored) == wantIgnored,
      "B. " .. p.name .. ": ignored order is " .. wantIgnored .. " (got "
        .. (a and join(a.ignored) or "nil") .. ")")
    check(type(a) == "table" and a.ignoredNote == wantNote,
      "B. " .. p.name .. ": ignoredNote labels")
    check(type(c) == "string" and c:sub(-#(" (" .. wantNote .. ")")) == " (" .. wantNote .. ")",
      "B. " .. p.name .. ": the tail is last on the clause (" .. tostring(c) .. ")")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- C. FLAG SCOPE / SHIPPED PATH BYTE-IDENTICAL (S3H-AC3)
-- ═══════════════════════════════════════════════════════════════════════════
-- The 4-argument `H.judge` was run on the 4827cc4 base tree for the 8 control
-- pairs x 3 contexts x 4 profiles = 96 cells and recorded here verbatim:
-- state | margin% | band% | bandSource | driving | context, or `nil | cause |
-- why` for a refusal. The cell format is what this spec recomputes, so a
-- single changed digit in the shipped 4-arg path fails here by name.
-- RE-PIN (Dec 22, 2026, Bloom pricing): the 21 druid cells that moved were
-- re-recorded from the Bloom tree — every druid margin now divides by a
-- fight total that includes the equipped Bloom, and the Spirit5 cells are
-- judged on the Bloom leg instead of refused. All other cells are the
-- original 4827cc4 recording, untouched.
local PARITY = {
  ["shaman/Heal10/plain/leveling"] = "SIDEGRADE|0.5783|0.2079|base heal low|healing|leveling",
  ["shaman/Heal20/plain/leveling"] = "UPGRADE|1.1567|0.4158|base heal low|healing|leveling",
  ["shaman/Crit14/plain/leveling"] = "SIDEGRADE|0.4507|0.1183|crit multiplier high|spell crit|leveling",
  ["shaman/Haste10/plain/leveling"] = "SIDEGRADE|0.7930|0.0787|haste scaling low|haste|leveling",
  ["shaman/MP5-10/plain/leveling"] = "SIDEGRADE|0.0000|0.0000|nil|healing|leveling",
  ["shaman/Int9/plain/leveling"] = "SIDEGRADE|0.0839|0.0252|Int->Crit level extrapolation +30%|spell crit|leveling",
  ["shaman/SP40/plain/leveling"] = "UPGRADE|2.3133|0.8316|base heal low|healing|leveling",
  ["shaman/Spirit5/plain/leveling"] = "nil|spirit_slope_unmeasured|Spirit moves and the regen slope is unmeasured",
  ["shaman/Heal10/plain/dungeon"] = "SIDEGRADE|0.5783|0.2079|base heal low|healing|dungeon",
  ["shaman/Heal20/plain/dungeon"] = "UPGRADE|1.1567|0.4158|base heal low|healing|dungeon",
  ["shaman/Crit14/plain/dungeon"] = "SIDEGRADE|0.5833|0.1326|fight length short|spell crit|dungeon",
  ["shaman/Haste10/plain/dungeon"] = "SIDEGRADE|0.0232|0.7698|fight length short|mana|dungeon",
  ["shaman/MP5-10/plain/dungeon"] = "SIDEGRADE|2.1040|2.1040|fight length short|mana|dungeon",
  ["shaman/Int9/plain/dungeon"] = "UPGRADE|5.0501|4.9662|fight length short|mana|dungeon",
  ["shaman/SP40/plain/dungeon"] = "UPGRADE|2.3133|0.8316|base heal low|healing|dungeon",
  ["shaman/Spirit5/plain/dungeon"] = "nil|spirit_slope_unmeasured|Spirit moves and the regen slope is unmeasured",
  ["shaman/Heal10/plain/raid"] = "SIDEGRADE|0.5783|0.2079|base heal low|healing|raid",
  ["shaman/Heal20/plain/raid"] = "UPGRADE|1.1567|0.4158|base heal low|healing|raid",
  ["shaman/Crit14/plain/raid"] = "UPGRADE|1.4197|0.2080|Water Shield lockout short (D-10)|mana|raid",
  ["shaman/Haste10/plain/raid"] = "SIDEGRADE|0.1693|0.0321|fight length short|mana|raid",
  ["shaman/MP5-10/plain/raid"] = "UPGRADE|15.3754|2.9118|fight length short|mana|raid",
  ["shaman/Int9/plain/raid"] = "UPGRADE|5.2146|0.0835|Int->Crit level extrapolation -30%|mana|raid",
  ["shaman/SP40/plain/raid"] = "UPGRADE|2.3133|0.8316|base heal low|healing|raid",
  ["shaman/Spirit5/plain/raid"] = "nil|spirit_slope_unmeasured|Spirit moves and the regen slope is unmeasured",
  ["druid/Heal10/plain/leveling"] = "SIDEGRADE|0.6405|0.2214|base heal low|healing|leveling",
  ["druid/Heal20/plain/leveling"] = "UPGRADE|1.2810|0.4427|base heal low|healing|leveling",
  ["druid/Crit14/plain/leveling"] = "SIDEGRADE|0.4450|0.1171|crit multiplier high|spell crit|leveling",
  ["druid/Haste10/plain/leveling"] = "SIDEGRADE|0.3770|0.1208|HoT share high|haste|leveling",
  ["druid/MP5-10/plain/leveling"] = "SIDEGRADE|0.0000|0.0000|nil|healing|leveling",
  ["druid/Int9/plain/leveling"] = "SIDEGRADE|0.0819|0.0246|Int->Crit level extrapolation +30%|spell crit|leveling",
  ["druid/SP40/plain/leveling"] = "UPGRADE|2.5620|0.8854|base heal low|healing|leveling",
  ["druid/Spirit5/plain/leveling"] = "SIDEGRADE|0.0662|0.0329|Bloom expiration rate low|healing|leveling",
  ["druid/Heal10/plain/dungeon"] = "SIDEGRADE|0.6368|0.2184|base heal low|healing|dungeon",
  ["druid/Heal20/plain/dungeon"] = "UPGRADE|1.2736|0.4367|base heal low|healing|dungeon",
  ["druid/Crit14/plain/dungeon"] = "SIDEGRADE|0.4424|0.1165|crit multiplier high|spell crit|dungeon",
  ["druid/Haste10/plain/dungeon"] = "SIDEGRADE|0.0000|0.0000|nil|healing|dungeon",
  ["druid/MP5-10/plain/dungeon"] = "UPGRADE|2.1536|0.5310|fight length short|mana|dungeon",
  ["druid/Int9/plain/dungeon"] = "UPGRADE|4.9310|0.6699|fight length short|mana|dungeon",
  ["druid/SP40/plain/dungeon"] = "UPGRADE|2.5471|0.8734|base heal low|healing|dungeon",
  ["druid/Spirit5/plain/dungeon"] = "SIDEGRADE|0.0964|0.0478|Bloom expiration rate low|healing|dungeon",
  ["druid/Heal10/plain/raid"] = "SIDEGRADE|0.5466|0.1535|base heal low|healing|raid",
  ["druid/Heal20/plain/raid"] = "UPGRADE|1.0933|0.3069|base heal low|healing|raid",
  ["druid/Crit14/plain/raid"] = "SIDEGRADE|0.3798|0.1019|crit multiplier high|spell crit|raid",
  ["druid/Haste10/plain/raid"] = "SIDEGRADE|0.0000|0.0000|nil|healing|raid",
  ["druid/MP5-10/plain/raid"] = "UPGRADE|18.4878|4.0545|fight length short|mana|raid",
  ["druid/Int9/plain/raid"] = "UPGRADE|4.2331|0.2218|base heal low|mana|raid",
  ["druid/SP40/plain/raid"] = "UPGRADE|2.1866|0.6139|base heal low|healing|raid",
  ["druid/Spirit5/plain/raid"] = "SIDEGRADE|0.8277|0.3785|Bloom expiration rate low|healing|raid",
  ["holy/Heal10/plain/leveling"] = "SIDEGRADE|0.6667|0.2330|base heal low|healing|leveling",
  ["holy/Heal20/plain/leveling"] = "UPGRADE|1.3335|0.4661|base heal low|healing|leveling",
  ["holy/Crit14/plain/leveling"] = "SIDEGRADE|0.4507|0.1183|crit multiplier high|spell crit|leveling",
  ["holy/Haste10/plain/leveling"] = "SIDEGRADE|0.7930|0.0787|haste scaling low|haste|leveling",
  ["holy/MP5-10/plain/leveling"] = "SIDEGRADE|0.0000|0.0000|nil|healing|leveling",
  ["holy/Int9/plain/leveling"] = "SIDEGRADE|0.0835|0.0250|Int->Crit level extrapolation +30%|spell crit|leveling",
  ["holy/SP40/plain/leveling"] = "UPGRADE|2.6669|0.9321|base heal low|healing|leveling",
  ["holy/Spirit5/plain/leveling"] = "SIDEGRADE|0.0833|0.0291|base heal low|healing|leveling",
  ["holy/Heal10/plain/dungeon"] = "SIDEGRADE|0.6667|0.2330|base heal low|healing|dungeon",
  ["holy/Heal20/plain/dungeon"] = "UPGRADE|1.3335|0.4661|base heal low|healing|dungeon",
  ["holy/Crit14/plain/dungeon"] = "SIDEGRADE|0.4507|0.1183|crit multiplier high|spell crit|dungeon",
  ["holy/Haste10/plain/dungeon"] = "SIDEGRADE|0.0000|0.0000|nil|healing|dungeon",
  ["holy/MP5-10/plain/dungeon"] = "UPGRADE|2.1938|0.5484|fight length short|mana|dungeon",
  ["holy/Int9/plain/dungeon"] = "UPGRADE|5.0236|0.0263|Int->Crit level extrapolation +30%|mana|dungeon",
  ["holy/SP40/plain/dungeon"] = "UPGRADE|2.6669|0.9321|base heal low|healing|dungeon",
  ["holy/Spirit5/plain/dungeon"] = "SIDEGRADE|0.0833|0.0291|base heal low|healing|dungeon",
  ["holy/Heal10/plain/raid"] = "SIDEGRADE|0.6667|0.2330|base heal low|healing|raid",
  ["holy/Heal20/plain/raid"] = "UPGRADE|1.3335|0.4661|base heal low|healing|raid",
  ["holy/Crit14/plain/raid"] = "SIDEGRADE|0.4507|0.1183|crit multiplier high|spell crit|raid",
  ["holy/Haste10/plain/raid"] = "SIDEGRADE|0.0000|0.0000|nil|healing|raid",
  ["holy/MP5-10/plain/raid"] = "UPGRADE|21.9378|5.4845|fight length short|mana|raid",
  ["holy/Int9/plain/raid"] = "UPGRADE|5.0236|0.0263|Int->Crit level extrapolation +30%|mana|raid",
  ["holy/SP40/plain/raid"] = "UPGRADE|2.6669|0.9321|base heal low|healing|raid",
  ["holy/Spirit5/plain/raid"] = "SIDEGRADE|0.0833|0.0291|base heal low|healing|raid",
  ["disc/Heal10/plain/leveling"] = "SIDEGRADE|0.7275|0.2494|base heal low|healing|leveling",
  ["disc/Heal20/plain/leveling"] = "UPGRADE|1.4550|0.4987|base heal low|healing|leveling",
  ["disc/Crit14/plain/leveling"] = "SIDEGRADE|0.6257|0.1244|crit multiplier high|spell crit|leveling",
  ["disc/Haste10/plain/leveling"] = "SIDEGRADE|0.7930|0.0787|haste scaling low|haste|leveling",
  ["disc/MP5-10/plain/leveling"] = "SIDEGRADE|0.0000|0.0000|nil|healing|leveling",
  ["disc/Int9/plain/leveling"] = "SIDEGRADE|0.1159|0.0348|Int->Crit level extrapolation -30%|spell crit|leveling",
  ["disc/SP40/plain/leveling"] = "UPGRADE|2.9100|0.9974|base heal low|healing|leveling",
  ["disc/Spirit5/plain/leveling"] = "nil|spirit_slope_unmeasured|Spirit moves and the regen slope is unmeasured",
  ["disc/Heal10/plain/dungeon"] = "SIDEGRADE|0.7275|0.2494|base heal low|healing|dungeon",
  ["disc/Heal20/plain/dungeon"] = "UPGRADE|1.4550|0.4987|base heal low|healing|dungeon",
  ["disc/Crit14/plain/dungeon"] = "SIDEGRADE|0.6257|0.1244|crit multiplier high|spell crit|dungeon",
  ["disc/Haste10/plain/dungeon"] = "SIDEGRADE|0.0000|0.0000|nil|healing|dungeon",
  ["disc/MP5-10/plain/dungeon"] = "UPGRADE|2.1938|0.5484|fight length short|mana|dungeon",
  ["disc/Int9/plain/dungeon"] = "UPGRADE|5.0576|0.0365|Int->Crit level extrapolation -30%|mana|dungeon",
  ["disc/SP40/plain/dungeon"] = "UPGRADE|2.9100|0.9974|base heal low|healing|dungeon",
  ["disc/Spirit5/plain/dungeon"] = "nil|spirit_slope_unmeasured|Spirit moves and the regen slope is unmeasured",
  ["disc/Heal10/plain/raid"] = "SIDEGRADE|0.7275|0.2494|base heal low|healing|raid",
  ["disc/Heal20/plain/raid"] = "UPGRADE|1.4550|0.4987|base heal low|healing|raid",
  ["disc/Crit14/plain/raid"] = "SIDEGRADE|0.6257|0.1244|crit multiplier high|spell crit|raid",
  ["disc/Haste10/plain/raid"] = "SIDEGRADE|0.0000|0.0000|nil|healing|raid",
  ["disc/MP5-10/plain/raid"] = "UPGRADE|21.9378|5.4845|fight length long|mana|raid",
  ["disc/Int9/plain/raid"] = "UPGRADE|5.0576|0.0365|Int->Crit level extrapolation -30%|mana|raid",
  ["disc/SP40/plain/raid"] = "UPGRADE|2.9100|0.9974|base heal low|healing|raid",
  ["disc/Spirit5/plain/raid"] = "nil|spirit_slope_unmeasured|Spirit moves and the regen slope is unmeasured",
}
do
  local PAIRS = {
    { "Heal10/plain", { Healing = 10 }, {} },
    { "Heal20/plain", { Healing = 20 }, {} },
    { "Crit14/plain", { Crit = 14 }, {} },
    { "Haste10/plain", { Haste = 10 }, {} },
    { "MP5-10/plain", { MP5 = 10 }, {} },
    { "Int9/plain", { Intellect = 9 }, {} },
    { "SP40/plain", { SpellPower = 40 }, {} },
    { "Spirit5/plain", { Spirit = 5 }, {} },
  }
  local function cell(res, why, cause)
    if type(res) ~= "table" then
      return string.format("nil|%s|%s", tostring(cause), tostring(why))
    end
    return string.format("%s|%.4f|%.4f|%s|%s|%s", tostring(res.state), res.margin * 100,
      res.band * 100, tostring(res.bandSource), tostring(res.driving), tostring(res.context))
  end
  local cells = 0
  for _, p in ipairs(PROFILES) do
    for _, ctx in ipairs({ "leveling", "dungeon", "raid" }) do
      for _, pair in ipairs(PAIRS) do
        local key = p.tag .. "/" .. pair[1] .. "/" .. ctx
        local s = specFor(p, ctx)
        local r1, w1, c1 = H.judge(pair[2], pair[3], s, ownerTotals())
        local got = cell(r1, w1, c1)
        cells = cells + 1
        check(got == PARITY[key], "C. 4-arg parity vs 4827cc4 for " .. key
          .. " (got " .. got .. " ; want " .. tostring(PARITY[key]) .. ")")
        if type(r1) == "table" then
          check(r1.ignored == nil, "C. no `ignored` key on the 4-arg result (" .. key .. ")")
        end
        -- the 5th argument changes nothing unless it carries `unmeasured = true`
        for _, m in ipairs({ {}, { am1 = true }, { unmeasured = false } }) do
          local r2, w2, c2 = H.judge(pair[2], pair[3], s, ownerTotals(), m)
          check(cell(r2, w2, c2) == got, "C. a non-unmeasured mode changes nothing (" .. key .. ")")
          if type(r2) == "table" then
            check(r2.ignored == nil, "C. no `ignored` key without the flag (" .. key .. ")")
            check(r2.reason == r1.reason, "C. the diagnostic reason is unchanged (" .. key .. ")")
          end
        end
      end
    end
  end
  check(cells == 96, "C. the parity sweep ran 96 cells (got " .. cells .. ")")

  -- With the flag the judge answers where it refused, carrying `ignored` in the
  -- canonical order, and ignores unmeasured words in the margin.
  for _, p in ipairs(PROFILES) do
    local sDun = specFor(p, "dungeon")
    local jm = H.judge({ Armor = 126, Block = 3, Healing = 6 }, {}, sDun, ownerTotals(), MODE)
    check(type(jm) == "table" and join(jm.ignored) == "Armor,Block",
      "C. " .. p.name .. ": under the flag a mixed pair answers with ignored in canonical order (got "
        .. tostring(type(jm) == "table" and join(jm.ignored)) .. ")")
    local jp = H.judge({ Healing = 10 }, {}, sDun, ownerTotals(), MODE)
    check(type(jp) == "table" and type(jp.ignored) == "table" and #jp.ignored == 0,
      "C. " .. p.name .. ": under the flag a priced-only pair carries ignored = {}")
    local jo = H.judge({ WeaponDps = 5 }, {}, sDun, ownerTotals(), MODE)
    check(jo == nil, "C. " .. p.name .. ": under the flag a weapon word still refuses")
  end

  -- Source scan over the TOC (the shipped set): ONE authority table per lane
  -- passes the flag and only the model files read `mode.unmeasured`. Four
  -- lanes on this tree (caster #363, healer-rest #365, physical #364):
  -- TankAuthority -> Tank, CasterAuthority -> Caster, HealerAuthority -> Healer,
  -- PhysicalAuthority -> Physical.
  local tocF = io.open(root .. "/MightiePack/MightiePack.toc", "r")
  local toc = tocF and tocF:read("*a") or ""
  if tocF then tocF:close() end
  local flagAssign, modeRead, modeNames, files = {}, {}, {}, 0
  for line in toc:gmatch("[^\r\n]+") do
    local rel = line:match("^(.+%.lua)%s*$")
    if rel then
      files = files + 1
      local f = io.open(root .. "/MightiePack/" .. rel, "r")
      local text = f and f:read("*a") or ""
      if f then f:close() end
      for _ in text:gmatch("unmeasured%s*=%s*true") do flagAssign[#flagAssign + 1] = rel end
      if text:find("mode%.unmeasured") then modeRead[#modeRead + 1] = rel end
      if text:find("HEALER_MODE") then modeNames[#modeNames + 1] = rel end
    end
  end
  check(files >= 50, "C. the TOC scan read the shipped .lua files (got " .. files .. ")")
  check(#flagAssign == 5
    and flagAssign[1] == "Modules/Models/TankAuthority.lua"
    and flagAssign[2] == "Modules/Models/CasterAuthority.lua"
    and flagAssign[3] == "Modules/Models/HealerAuthority.lua"
    and flagAssign[4] == "Modules/Models/PhysicalAuthority.lua"
    and flagAssign[5] == "Modules/Models/BestSet.lua",
    "C. the ONLY shipped files passing unmeasured = true are the four authority lanes + BestSet (got "
      .. join(flagAssign) .. ")")
  check(#modeRead == 4 and modeRead[1] == "Modules/Models/Physical.lua"
    and modeRead[2] == "Modules/Models/Tank.lua"
    and modeRead[3] == "Modules/Models/Caster.lua"
    and modeRead[4] == "Modules/Models/Healer.lua",
    "C. only Physical.lua, Tank.lua, Caster.lua and Healer.lua read mode.unmeasured (got " .. join(modeRead) .. ")")
  check(#modeNames == 1 and modeNames[1] == "Modules/Models/HealerAuthority.lua",
    "C. only HealerAuthority.lua names HEALER_MODE (got " .. join(modeNames) .. ")")
  local haF = io.open(MODELS .. "HealerAuthority.lua", "r")
  local haSrc = haF and haF:read("*a") or ""
  if haF then haF:close() end
  check(haSrc:find("HEALER_MODE = { unmeasured = true }", 1, true) ~= nil,
    "C. HealerAuthority passes the flag through ONE table: HEALER_MODE = { unmeasured = true }")
  check(haSrc:find("ReadTotals%(") == nil,
    "C. HealerAuthority.lua calls no totals reader (no client read of its own)")
  local healerF = io.open(MODELS .. "Healer.lua", "r")
  local healerSrc = healerF and healerF:read("*a") or ""
  if healerF then healerF:close() end
  check(healerSrc:find("HEALER_MODE", 1, true) == nil,
    "C. Healer.lua never names HEALER_MODE — it only reads mode.unmeasured")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- D. THE GATE (S3H-AC4) — A2 arithmetic, FLOOR, judgeState never read
-- ═══════════════════════════════════════════════════════════════════════════
do
  local GATES = {
    { 0.0100, 0.0100, "NOT_UPGRADE", "neu", "margin == band is not above the band" },
    { 0.0101, 0.0100, "UPGRADE", "pos", "margin just above the band upgrades" },
    { 0.0050, 0.0020, "NOT_UPGRADE", "neu", "margin exactly at the 0.5% floor is not above it" },
    { 0.0051, 0.0020, "UPGRADE", "pos", "margin above max(band, 0.5%) upgrades" },
    { 0.0040, 0.0010, "NOT_UPGRADE", "neu", "the 0.5% floor outranks a narrow band" },
    { 0.0040, 0.0040, "NOT_UPGRADE", "neu", "margin == band (both below the floor)" },
    { 0.0000, 0.0000, "NOT_UPGRADE", "neu", "a zero margin is about even" },
    { -0.0020, 0.0020, "NOT_UPGRADE", "neu", "margin == -band is not a net loss" },
    { -0.0021, 0.0020, "NOT_UPGRADE", "neg", "margin below -band is a net loss" },
    { -0.0004, 0.0001, "NOT_UPGRADE", "neg", "there is no floor on losses" },
    { -0.0100, 0.0100, "NOT_UPGRADE", "neu", "a loss inside the band is about even" },
  }
  for _, g in ipairs(GATES) do
    local tok, state = HA.gate(g[1], g[2])
    check(tok == g[3] and state == g[4], "D. gate(" .. g[1] .. ", " .. g[2] .. ") -> "
      .. g[3] .. "/" .. g[4] .. " [" .. g[5] .. "] (got " .. tostring(tok) .. "/" .. tostring(state) .. ")")
  end
  local t0, s0 = HA.gate(nil, 0.01)
  check(t0 == nil and s0 == nil, "D. gate refuses a non-numeric margin")
  local t1, s1 = HA.gate(0.02, nil)
  check(t1 == nil and s1 == nil, "D. gate refuses a non-numeric band")

  -- judgeState is recorded and never read: a stubbed judge whose own state
  -- contradicts its numbers cannot move the verdict.
  local origJudge = H.judge
  local function stub(margin, band, judgeState)
    H.judge = function()
      return { model = "healer", state = judgeState, reason = "stub", driving = "healing",
        margin = margin, band = band, bandSource = "stub", context = "dungeon",
        confidence = "low", byContext = {}, ignored = {} }
    end
  end
  for _, p in ipairs(PROFILES) do
    local sDun = specFor(p, "dungeon")
    stub(0.0010, 0.0005, "UPGRADE")
    local tokA, clauseA, detA = HA.decide({ Healing = 10 }, { Intellect = 5 }, sDun, ownerTotals(), "Shoulder")
    check(tokA == "NOT_UPGRADE" and detA.healerAuthority.state == "neu"
      and detA.healerAuthority.judgeState == "UPGRADE",
      "D. " .. p.name .. ": a judge state of UPGRADE does not upgrade a 0.10% margin (got "
        .. tostring(tokA) .. " " .. tostring(clauseA) .. ")")
    stub(0.0500, 0.0010, "SIDEGRADE")
    local tokB, clauseB, detB = HA.decide({ Healing = 10 }, { Intellect = 5 }, sDun, ownerTotals(), "Shoulder")
    check(tokB == "UPGRADE" and detB.healerAuthority.state == "pos"
      and detB.healerAuthority.judgeState == "SIDEGRADE",
      "D. " .. p.name .. ": a judge state of SIDEGRADE does not hold back a +5% margin (got "
        .. tostring(tokB) .. " " .. tostring(clauseB) .. ")")
    stub(-0.0021, 0.0020, "SIDEGRADE")
    local tokC, clauseC, detC = HA.decide({ Healing = 10 }, { Intellect = 5 }, sDun, ownerTotals(), "Shoulder")
    check(tokC == "NOT_UPGRADE" and detC.healerAuthority.state == "neg"
      and clauseC == "net loss (healing -0.2%)",
      "D. " .. p.name .. ": below -band the clause is net loss (got " .. tostring(clauseC) .. ")")
    stub(0.0040, 0.0040, "UPGRADE")
    local tokD, clauseD = HA.decide({ Healing = 10 }, { Intellect = 5 }, sDun, ownerTotals(), "Shoulder")
    check(tokD == "NOT_UPGRADE" and clauseD == "about even (healing +0.4% · band ±0.4%)",
      "D. " .. p.name .. ": the about-even clause carries the band (F1) (got " .. tostring(clauseD) .. ")")
    -- a margin +0.451% / band 0.118% reads about even even though the judge's
    -- own symmetric-floor state says SIDEGRADE (judgeState is never an input).
    stub(0.00451, 0.00118, "SIDEGRADE")
    local tokE, clauseE, detE = HA.decide({ Crit = 14 }, { Intellect = 5 }, sDun, ownerTotals(), "Shoulder")
    check(tokE == "NOT_UPGRADE" and detE.healerAuthority.state == "neu"
      and clauseE == "about even (healing +0.5% · band ±0.1%)",
      "D. " .. p.name .. ": +0.451% / band 0.118% is about even (got " .. tostring(clauseE) .. ")")
  end
  H.judge = origJudge
end

-- ═══════════════════════════════════════════════════════════════════════════
-- E. THE ANCHORS (S3H-AC6) — §12.1-§12.4 decide-level rows + evaluate control
-- ═══════════════════════════════════════════════════════════════════════════
local OWNER_TAIL = " (Armor, Block, Spell Damage, Spirit not measured for healers)"
local OWNER_NOTE = "Armor, Block, Spell Damage, Spirit not measured for healers"
local OWNER_IGNORED = "Armor,Block,SpellDamage,Spirit"
-- BLOOM RE-PIN (Dec 22, 2026): the druid's tail drops Spirit — Bloom
-- prices it, so it is not named unmeasured on a druid row.
local DRUID_TAIL = " (Armor, Block, Spell Damage not measured for healers)"
local DRUID_NOTE = "Armor, Block, Spell Damage not measured for healers"
local DRUID_IGNORED = "Armor,Block,SpellDamage"
local HOLY_TAIL = " (Armor, Block, Spell Damage, Spirit regen not measured for healers)"
local HOLY_NOTE = "Armor, Block, Spell Damage, Spirit regen not measured for healers"
local KHAN_TAIL = " (Armor, Stamina, Agility not measured for healers)"
local KHAN_NOTE = "Armor, Stamina, Agility not measured for healers"
local KHAN_IGNORED = "Armor,Stamina,Agility"
local RING_TAIL = " (Stamina, Strength, Agility, Attack Power not measured for healers)"
local RING_NOTE = "Stamina, Strength, Agility, Attack Power not measured for healers"
local RING_IGNORED = "Stamina,Strength,Agility,AttackPower"
do
  local function checkAnchor(label, t, c, det, row)
    check(t == row.tok, "E. " .. label .. ": token " .. row.tok .. " (got " .. tostring(t) .. ")")
    check(c == row.clause, "E. " .. label .. ": line exact (got " .. tostring(c) .. ")")
    local d = type(det) == "table" and det.healerAuthority or nil
    check(type(d) == "table", "E. " .. label .. ": d.healerAuthority present")
    if type(d) ~= "table" then return end
    check(near(d.margin * 100, row.margin, 5e-4), "E. " .. label .. ": margin " .. row.margin
      .. "% (got " .. string.format("%.4f", d.margin * 100) .. ")")
    check(near(d.band * 100, row.band, 5e-4), "E. " .. label .. ": band " .. row.band
      .. "% (got " .. string.format("%.4f", d.band * 100) .. ")")
    check(d.bandSource == row.src, "E. " .. label .. ": bandSource " .. tostring(row.src)
      .. " (got " .. tostring(d.bandSource) .. ")")
    check(d.driving == row.driving, "E. " .. label .. ": driving " .. tostring(row.driving)
      .. " (got " .. tostring(d.driving) .. ")")
    check(d.judgeState == row.js, "E. " .. label .. ": judgeState " .. tostring(row.js)
      .. " (got " .. tostring(d.judgeState) .. ")")
    check(d.state == row.state, "E. " .. label .. ": state " .. tostring(row.state)
      .. " (got " .. tostring(d.state) .. ")")
    check(join(d.ignored) == row.ign, "E. " .. label .. ": ignored [" .. row.ign
      .. "] (got [" .. join(d.ignored) .. "])")
    check(d.ignoredNote == row.note, "E. " .. label .. ": ignoredNote (got " .. tostring(d.ignoredNote) .. ")")
    check(d.weightsKey == row.wk, "E. " .. label .. ": weightsKey " .. row.wk
      .. " (got " .. tostring(d.weightsKey) .. ")")
    check(d.context == row.ctx, "E. " .. label .. ": context " .. row.ctx
      .. " (got " .. tostring(d.context) .. ")")
    check(d.level == row.lv, "E. " .. label .. ": level " .. row.lv .. " (got " .. tostring(d.level) .. ")")
    check(d.bracket == "45-49", "E. " .. label .. ": bracket 45-49 (got " .. tostring(d.bracket) .. ")")
    check(d.axis == "healing" and d.source == "healerAuthority", "E. " .. label .. ": axis/source")
    check(d.upgrade == (row.tok == "UPGRADE"), "E. " .. label .. ": upgrade flag")
    check(d.verdict == (row.tok == "UPGRADE" and "Upgrade" or "Not an upgrade"), "E. " .. label .. ": verdict word")
    check(rawequal(d.stamp, H.STAMP) and d.stamp.state == "formula-derived from a declared sheet"
      and d.stamp.verified == false, "E. " .. label .. ": stamp is H.STAMP")
  end
  local function runRows(p, rows)
    for _, row in ipairs(rows) do
      local spec = specFor(p, row.ctx, row.lv)
      local t, c, det
      if row.parsed then
        t, c, det = decideParsed(row.cand, row.eq, spec, row.lv, row.slot)
      else
        local tot = ownerTotals({ level = row.lv })
        if type(row.tot) == "table" then for k, v in pairs(row.tot) do tot[k] = v end end
        t, c, det = HA.decide(row.cand, row.eq, spec, tot, row.slot or "Off Hand")
      end
      checkAnchor(p.name .. " " .. row.label, t, c, det, row)
    end
  end
  local function shield(p, dir, ctx, tok, clause, margin, band, src, driving, js, state, tailset)
    local cand, eq = WALL, PROPHET
    if dir == "Prophet vs Wall" then cand, eq = PROPHET, WALL end
    local ts = tailset or { tail = OWNER_TAIL, ign = OWNER_IGNORED, note = OWNER_NOTE }
    return { label = dir .. " " .. ctx, ctx = ctx, cand = cand, eq = eq, slot = "Off Hand", lv = 49,
      tok = tok, clause = clause .. ts.tail, margin = margin, band = band, src = src,
      driving = driving, js = js, state = state, ign = ts.ign, note = ts.note, wk = p.key }
  end
  local DRUID_TS = { tail = DRUID_TAIL, ign = DRUID_IGNORED, note = DRUID_NOTE }
  local HOLY_TS = { tail = HOLY_TAIL, ign = DRUID_IGNORED, note = HOLY_NOTE }

  -- §12.1 SHAMAN resto (re-pinned Batch 3 PR 4: Water Shield D-10 + Tidal Focus)
  runRows(PROFILES[1], {
    shield(PROFILES[1], "Wall vs Prophet", "leveling", "NOT_UPGRADE",
      "about even (healing +0.3% · band ±0.1%)", 0.2632, 0.1246, "base heal low", "healing", "SIDEGRADE", "neu"),
    shield(PROFILES[1], "Wall vs Prophet", "dungeon", "NOT_UPGRADE",
      "net loss (healing -4.1%)", -4.0771, 1.8664, "fight length short", "mana", "NOT_UPGRADE", "neg"),
    shield(PROFILES[1], "Prophet vs Wall", "leveling", "NOT_UPGRADE",
      "net loss (healing -0.3%)", -0.2638, 0.1248, "base heal low", "healing", "SIDEGRADE", "neg"),
    shield(PROFILES[1], "Prophet vs Wall", "dungeon", "NOT_UPGRADE",
      "about even (healing +4.7% · band ±4.9%)", 4.6856, 4.9490, "fight length short", "mana", "SIDEGRADE", "neu"),
    { label = "L48 Mantle Khan vs Pads, dungeon", ctx = "dungeon", lv = 48, slot = "Shoulder", parsed = true,
      cand = KHAN, eq = PADS, tok = "NOT_UPGRADE", clause = "net loss (healing -6.0%)" .. KHAN_TAIL,
      margin = -5.9949, band = 5.3052, src = "fight length short", driving = "mana", js = "NOT_UPGRADE", state = "neg",
      ign = KHAN_IGNORED, note = KHAN_NOTE, wk = "resto" },
    { label = "L48 Mantle Khan vs Pads, leveling", ctx = "leveling", lv = 48, slot = "Shoulder", parsed = true,
      cand = KHAN, eq = PADS, tok = "NOT_UPGRADE", clause = "net loss (healing -0.5%)" .. KHAN_TAIL,
      margin = -0.5114, band = 0.1490, src = "base heal low", driving = "healing", js = "SIDEGRADE", state = "neg",
      ign = KHAN_IGNORED, note = KHAN_NOTE, wk = "resto" },
    { label = "L48 Cape Darktide vs Cloak, dungeon", ctx = "dungeon", lv = 48, slot = "Back", parsed = true,
      cand = CAPE, eq = CLOAK, tok = "NOT_UPGRADE", clause = "net loss (healing -3.3%)" .. KHAN_TAIL,
      margin = -3.2656, band = 2.7415, src = "fight length short", driving = "mana", js = "NOT_UPGRADE", state = "neg",
      ign = KHAN_IGNORED, note = KHAN_NOTE, wk = "resto" },
    { label = "L47 Ring Iridium vs Vana, leveling", ctx = "leveling", lv = 47, slot = "Finger", parsed = true,
      cand = RING, eq = VANA, tok = "NOT_UPGRADE", clause = "net loss (healing -0.2%)" .. RING_TAIL,
      margin = -0.2457, band = 0.0873, src = "base heal low", driving = "healing", js = "SIDEGRADE", state = "neg",
      ign = RING_IGNORED, note = RING_NOTE, wk = "resto" },
  })

  -- §12.2 DRUID resto — re-pinned Batch 3 PR 4 (B3-31 HoT share + C1-10 scaled Bloom).
  runRows(PROFILES[2], {
    shield(PROFILES[2], "Wall vs Prophet", "leveling", "NOT_UPGRADE",
      "about even (healing +0.2% · band ±0.1%)", 0.2360, 0.1102, "base heal low", "healing", "SIDEGRADE", "neu", DRUID_TS),
    shield(PROFILES[2], "Wall vs Prophet", "dungeon", "NOT_UPGRADE",
      "net loss (healing -4.0%)", -4.0084, 0.1570, "fight length short", "mana", "NOT_UPGRADE", "neg", DRUID_TS),
    shield(PROFILES[2], "Prophet vs Wall", "leveling", "NOT_UPGRADE",
      "net loss (healing -0.2%)", -0.2366, 0.1104, "base heal low", "healing", "SIDEGRADE", "neg", DRUID_TS),
    shield(PROFILES[2], "Prophet vs Wall", "dungeon", "UPGRADE",
      "healing +4.6%", 4.6262, 0.6928, "fight length short", "mana", "UPGRADE", "pos", DRUID_TS),
    { label = "L48 Mantle Khan vs Pads, dungeon", ctx = "dungeon", lv = 48, slot = "Shoulder", parsed = true,
      cand = KHAN, eq = PADS, tok = "NOT_UPGRADE", clause = "net loss (healing -5.9%)" .. KHAN_TAIL,
      margin = -5.9052, band = 0.1131, src = "base heal low", driving = "mana", js = "NOT_UPGRADE", state = "neg",
      ign = KHAN_IGNORED, note = KHAN_NOTE, wk = "resto" },
    { label = "L48 Cape Darktide vs Cloak, leveling", ctx = "leveling", lv = 48, slot = "Back", parsed = true,
      cand = CAPE, eq = CLOAK, tok = "NOT_UPGRADE", clause = "net loss (healing -0.6%)" .. KHAN_TAIL,
      margin = -0.5741, band = 0.1812, src = "base heal low", driving = "healing", js = "SIDEGRADE", state = "neg",
      ign = KHAN_IGNORED, note = KHAN_NOTE, wk = "resto" },
    { label = "L47 Ring Iridium vs Vana, dungeon", ctx = "dungeon", lv = 47, slot = "Finger", parsed = true,
      cand = RING, eq = VANA, tok = "NOT_UPGRADE", clause = "net loss (healing -0.3%)" .. RING_TAIL,
      margin = -0.2703, band = 0.0916, src = "base heal low", driving = "healing", js = "SIDEGRADE", state = "neg",
      ign = RING_IGNORED, note = RING_NOTE, wk = "resto" },
  })

  -- §12.3 PRIEST holy (PRI-01: spPerSpirit throughput leg priced without slope, Spirit regen leg disclosed)
  runRows(PROFILES[3], {
    shield(PROFILES[3], "Wall vs Prophet", "leveling", "NOT_UPGRADE",
      "about even (healing +0.2% · band ±0.1%)", 0.2330, 0.1106, "base heal low", "healing", "SIDEGRADE", "neu", HOLY_TS),
    shield(PROFILES[3], "Wall vs Prophet", "dungeon", "NOT_UPGRADE",
      "net loss (healing -4.1%)", -4.0549, 0.1651, "fight length short", "mana", "NOT_UPGRADE", "neg", HOLY_TS),
    shield(PROFILES[3], "Prophet vs Wall", "leveling", "NOT_UPGRADE",
      "net loss (healing -0.2%)", -0.2335, 0.1108, "base heal low", "healing", "SIDEGRADE", "neg", HOLY_TS),
    shield(PROFILES[3], "Prophet vs Wall", "dungeon", "UPGRADE",
      "healing +4.7%", 4.6910, 0.1163, "base heal low", "mana", "UPGRADE", "pos", HOLY_TS),
    { label = "L48 Mantle Khan vs Pads, dungeon", ctx = "dungeon", lv = 48, slot = "Shoulder", parsed = true,
      cand = KHAN, eq = PADS, tok = "NOT_UPGRADE", clause = "net loss (healing -6.0%)" .. KHAN_TAIL,
      margin = -6.0277, band = 0.1576, src = "base heal low", driving = "mana", js = "NOT_UPGRADE", state = "neg",
      ign = KHAN_IGNORED, note = KHAN_NOTE, wk = "holy" },
    { label = "L48 Cape Darktide vs Cloak, dungeon", ctx = "dungeon", lv = 48, slot = "Back", parsed = true,
      cand = CAPE, eq = CLOAK, tok = "NOT_UPGRADE", clause = "net loss (healing -3.3%)" .. KHAN_TAIL,
      margin = -3.3222, band = 0.1854, src = "base heal low", driving = "mana", js = "NOT_UPGRADE", state = "neg",
      ign = KHAN_IGNORED, note = KHAN_NOTE, wk = "holy" },
    { label = "Spirit 5 vs plain, no slope, leveling", ctx = "leveling", lv = 49, cand = { Spirit = 5 }, eq = {},
      slot = "Shoulder", tok = "UPGRADE",
      clause = "healing +0.1% (Spirit regen not measured for healers)",
      margin = 0.0833, band = 0.0291, src = "base heal low", driving = "healing", js = "SIDEGRADE", state = "pos",
      ign = "", note = "Spirit regen not measured for healers", wk = "holy" },
    { label = "Spirit 10 vs plain, slope 0.10, dungeon", ctx = "dungeon", lv = 49, cand = { Spirit = 10 }, eq = {},
      slot = "Shoulder", tot = { spiritSlopeCasting = 0.10 }, tok = "UPGRADE", clause = "healing +1.3%",
      margin = 1.2654, band = 0.3296, src = "Spirit regen slope high", driving = "mana", js = "UPGRADE", state = "pos",
      ign = "", wk = "holy" },
    { label = "Spirit 10 vs plain, slope 0.00, dungeon", ctx = "dungeon", lv = 49, cand = { Spirit = 10 }, eq = {},
      slot = "Shoulder", tot = { spiritSlopeCasting = 0.0 }, tok = "UPGRADE",
      clause = "healing +0.2%",
      margin = 0.1667, band = 0.0583, src = "base heal low", driving = "healing", js = "SIDEGRADE", state = "pos",
      ign = "", wk = "holy" },
  })

  -- §12.4 PRIEST disc (re-pinned Batch 3 PR 4: B3-09 Divine Aegis D-7)
  runRows(PROFILES[4], {
    shield(PROFILES[4], "Wall vs Prophet", "leveling", "NOT_UPGRADE",
      "about even (healing +0.3% · band ±0.1%)", 0.3201, 0.1494, "base heal low", "healing", "SIDEGRADE", "neu"),
    shield(PROFILES[4], "Wall vs Prophet", "dungeon", "NOT_UPGRADE",
      "net loss (healing -4.0%)", -3.9715, 0.1651, "fight length short", "mana", "NOT_UPGRADE", "neg"),
    shield(PROFILES[4], "Prophet vs Wall", "leveling", "NOT_UPGRADE",
      "net loss (healing -0.3%)", -0.3211, 0.1498, "base heal low", "healing", "SIDEGRADE", "neg"),
    shield(PROFILES[4], "Prophet vs Wall", "dungeon", "UPGRADE",
      "healing +4.6%", 4.5990, 0.1572, "base heal low", "mana", "UPGRADE", "pos"),
    { label = "L48 Mantle Khan vs Pads, dungeon", ctx = "dungeon", lv = 48, slot = "Shoulder", parsed = true,
      cand = KHAN, eq = PADS, tok = "NOT_UPGRADE", clause = "net loss (healing -6.1%)" .. KHAN_TAIL,
      margin = -6.1035, band = 0.1684, src = "base heal low", driving = "mana", js = "NOT_UPGRADE", state = "neg",
      ign = KHAN_IGNORED, note = KHAN_NOTE, wk = "disc" },
    { label = "L48 Cape Darktide vs Cloak, dungeon", ctx = "dungeon", lv = 48, slot = "Back", parsed = true,
      cand = CAPE, eq = CLOAK, tok = "NOT_UPGRADE", clause = "net loss (healing -3.4%)" .. KHAN_TAIL,
      margin = -3.3884, band = 0.1982, src = "base heal low", driving = "mana", js = "NOT_UPGRADE", state = "neg",
      ign = KHAN_IGNORED, note = KHAN_NOTE, wk = "disc" },
    { label = "Heal 20 vs plain, leveling", ctx = "leveling", lv = 49, cand = { Healing = 20 }, eq = {},
      slot = "Shoulder", tok = "UPGRADE", clause = "healing +1.5%",
      margin = 1.4550, band = 0.4987, src = "base heal low", driving = "healing", js = "UPGRADE", state = "pos",
      ign = "", wk = "disc" },
    { label = "Crit 1% vs Heal 6, leveling", ctx = "leveling", lv = 49, cand = { Crit = 14 }, eq = { Healing = 6 },
      slot = "Shoulder", tok = "NOT_UPGRADE", clause = "about even (healing +0.2% · band ±0.2%)",
      margin = 0.1864, band = 0.1505, src = "base heal low", driving = "spell crit", js = "SIDEGRADE", state = "neu",
      ign = "", wk = "disc" },
  })

  -- Evaluate level: the control column (today's ladder tokens) and the
  -- authority's line (the tooltip parse carries no MP5 — the api read is
  -- silent — so the dungeon margin is the no-MP5 one, as in the Holy spec).
  local EVAL = {
    { p = PROFILES[1], dgClause = "net loss (healing -4.7%)" .. OWNER_TAIL,
      lvClause = "about even (healing +0.3% · band ±0.1%)" .. OWNER_TAIL },
    { p = PROFILES[2], dgClause = "net loss (healing -4.7%)" .. DRUID_TAIL,
      lvClause = "about even (healing +0.2% · band ±0.1%)" .. DRUID_TAIL },
    { p = PROFILES[3], dgClause = "net loss (healing -4.7%)" .. HOLY_TAIL,
      lvClause = "about even (healing +0.2% · band ±0.1%)" .. HOLY_TAIL },
    { p = PROFILES[4], dgClause = "net loss (healing -4.6%)" .. OWNER_TAIL,
      lvClause = "about even (healing +0.3% · band ±0.1%)" .. OWNER_TAIL },
  }
  local treeWord = { "Restoration", "Restoration", "Holy", "Discipline" }
  for i, row in ipairs(EVAL) do
    local p = row.p
    local tree = treeWord[i]
    local sDun, sLev = specFor(p, "dungeon"), specFor(p, "leveling")
    -- Wall vs Prophet
    local cv, cr = control(WALL_L, PROPHET_L, sDun, "Off Hand")
    local dgWallDrv = (i == 2) and ("Spirit [" .. tree .. " (talents)]") or ("Healing Power [" .. tree .. " (talents)]")
    check(cv == "TRADE_OFF" and tostring(cr):find("decided by " .. dgWallDrv, 1, true) ~= nil,
      "E. control " .. p.name .. " Wall vs Prophet dungeon: today's TRADE_OFF (got " .. fmt(cv, cr) .. ")")
    local av, ar, ad = evaluate(WALL_L, PROPHET_L, sDun, "Off Hand")
    check(av == "NOT_UPGRADE" and ar == row.dgClause,
      "E. evaluate " .. p.name .. " Wall vs Prophet dungeon: line exact (got " .. fmt(av, ar) .. ")")
    check(type(ad) == "table" and type(ad.healerAuthority) == "table"
      and ad.healerAuthority.weightsKey == p.key and ad.healerFallback == nil,
      "E. " .. p.name .. " dungeon: detail weightsKey " .. p.key .. ", no fallback")
    local cvL, crL = control(WALL_L, PROPHET_L, sLev, "Off Hand")
    local lvDrvWord = (i == 1 or i == 3) and ("Healing Power [" .. tree .. " (talents)]")
      or ((i == 4) and ("Spirit & Spell Damage & Healing Power [" .. tree .. " (talents)]")
      or ("Spirit & Healing Power [" .. tree .. " (talents)]"))
    check(cvL == "TRADE_OFF" and tostring(crL):find("decided by " .. lvDrvWord, 1, true) ~= nil,
      "E. control " .. p.name .. " Wall vs Prophet leveling: today's TRADE_OFF (got " .. fmt(cvL, crL) .. ")")
    local avL, arL = evaluate(WALL_L, PROPHET_L, sLev, "Off Hand")
    check(avL == "NOT_UPGRADE" and arL == row.lvClause,
      "E. evaluate " .. p.name .. " Wall vs Prophet leveling: line exact (got " .. fmt(avL, arL) .. ")")
    -- Prophet vs Wall
    local rcv, rcr = control(PROPHET_L, WALL_L, sDun, "Off Hand")
    local rcvL, rcrL = control(PROPHET_L, WALL_L, sLev, "Off Hand")
    local rav, rar, rad = evaluate(PROPHET_L, WALL_L, sDun, "Off Hand")
    local ravL, rarL = evaluate(PROPHET_L, WALL_L, sLev, "Off Hand")
    local tail = (i == 2) and DRUID_TAIL or ((i == 3) and HOLY_TAIL or OWNER_TAIL)
    local dgWant = (i == 1 or i == 3) and ("healing +4.7%" .. tail) or ("healing +4.6%" .. tail)
    local dgTok = (i == 1) and "NOT_UPGRADE" or "UPGRADE"
    if i == 1 then dgWant = "about even (healing +4.7% · band ±4.9%)" .. tail end
    local lvWant = "net loss (healing -" .. ((i == 2 or i == 3) and "0.2%" or "0.3%") .. ")" .. tail
    check(rav == dgTok and rar == dgWant,
      "E. evaluate " .. p.name .. " Prophet vs Wall dungeon: the authority's " .. dgTok .. " (got " .. fmt(rav, rar) .. ")")
    check(ravL == "NOT_UPGRADE" and rarL == lvWant,
      "E. evaluate " .. p.name .. " Prophet vs Wall leveling: the authority's net loss (got " .. fmt(ravL, rarL) .. ")")
    check(type(rad) == "table" and type(rad.healerAuthority) == "table" and rad.healerFallback == nil,
      "E. " .. p.name .. " Prophet vs Wall: d.healerAuthority present")
    if i == 1 then
      -- Batch 4 PR 6 (SHM-08, Wowhead 2026-12-27): Resto Shaman ranks Intellect
      -- above Spirit/MP5, so Prophet vs Wall dungeon is now UPGRADE by Intellect
      -- (leveling stays TRADE_OFF).
      check(rcv == "UPGRADE" and rcvL == "TRADE_OFF",
        "E. control " .. p.name .. " Prophet vs Wall: UPGRADE dungeon / TRADE_OFF leveling (got "
          .. tostring(rcv) .. "/" .. tostring(rcvL) .. ")")
    else
      -- i == 3 (PRIEST holy) joins i == 4 (disc) on Intellect from
      -- Dec 22, 2026 (Priest PR 2): the ruled Holy order stands Intellect
      -- second, so this pair — tied on Healing Power — is now decided at
      -- Intellect where the Nov 29 order decided it at Spirit. The
      -- verdict (UPGRADE) is unchanged in both contexts.
      local drvWord = (i == 3 or i == 4) and ("Intellect [" .. tree .. " (talents)]") or ("Spirit [" .. tree .. " (talents)]")
      check(rcv == "UPGRADE" and tostring(rcr):find("decided by " .. drvWord, 1, true) ~= nil,
        "E. control " .. p.name .. " Prophet vs Wall dungeon: today's UPGRADE by " .. drvWord .. " (got " .. fmt(rcv, rcr) .. ")")
      -- On Maxroll Dec 2026 leveling, Druid Resto and Priest Disc tie Spirit
      -- with Healing Power, so Prophet vs Wall leveling reads TRADE_OFF there;
      -- Priest Holy preserves PR #401 (UPGRADE by Intellect).
      if i == 2 or i == 4 then
        check(rcvL == "TRADE_OFF",
          "E. control " .. p.name .. " Prophet vs Wall leveling: today's TRADE_OFF (Maxroll tier-1 tie) (got " .. fmt(rcvL, rcrL) .. ")")
      else
        check(rcvL == "UPGRADE" and tostring(rcrL):find("decided by " .. drvWord, 1, true) ~= nil,
          "E. control " .. p.name .. " Prophet vs Wall leveling: today's UPGRADE by " .. drvWord .. " (got " .. fmt(rcvL, rcrL) .. ")")
      end
    end
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- F. PER-PROFILE DIFFERENCES (S3H-AC7)
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- Int 9 dungeon: +5.02% / band 0.026% for all four (no Illumination refund —
  -- F3); the paladin row (+5.21% / 5.12%) is unchanged.
  local INT9 = {
    { PROFILES[1], 5.0501, 4.9662, "fight length short", "healing +5.1%" },
    { PROFILES[2], 4.9310, 0.6699, "fight length short", "healing +4.9%" },
    { PROFILES[3], 5.0236, 0.0263, "Int->Crit level extrapolation +30%", "healing +5.0%" },
    { PROFILES[4], 5.0576, 0.0365, "Int->Crit level extrapolation -30%", "healing +5.1%" },
  }
  for _, r in ipairs(INT9) do
    local p = r[1]
    local t, c, d = HA.decide({ Intellect = 9 }, {}, specFor(p, "dungeon"), ownerTotals(), "Shoulder")
    local a = type(d) == "table" and d.healerAuthority or nil
    check(t == "UPGRADE" and c == r[5],
      "F. " .. p.name .. " Int 9 dungeon: Upgrade — " .. r[5] .. " (got " .. fmt(t, c) .. ")")
    check(type(a) == "table" and near(a.margin * 100, r[2], 5e-4) and near(a.band * 100, r[3], 5e-4)
      and a.bandSource == r[4],
      "F. " .. p.name .. " Int 9 dungeon: margin " .. r[2] .. " / band " .. r[3] .. " / " .. r[4]
        .. " (got " .. string.format("%.4f / %.4f / %s", a and a.margin * 100 or 0, a and a.band * 100 or 0,
          tostring(a and a.bandSource)) .. ")")
  end
  local tP, cP, dP = HA.decide({ Intellect = 9 }, {}, specFor(PALADIN_HOLY, "dungeon"), ownerTotals(), "Shoulder")
  local aP = type(dP) == "table" and dP.healerAuthority or nil
  check(tP == "UPGRADE" and cP == "healing +5.2%" and type(aP) == "table"
    and near(aP.margin * 100, 5.1830, 5e-4) and near(aP.band * 100, 5.1001, 5e-4),
    "F. PALADIN holy Int 9 dungeon re-pinned (B3-01): +5.2% / band 5.10% (got " .. fmt(tP, cP) .. ")")

  -- Crit 1%: +0.4507% / band 0.1183% in every context for shaman and both
  -- priests → strict dominance promotes zero-loss Crit gain above the 0.5%
  -- floor. The druid reads +0.4% instead (Bloom re-pin, Dec 22, 2026): its
  -- margin divides by a fight total that includes the equipped Bloom, so
  -- the same Crit gain lands at 0.4454/0.1171 (leveling) and 0.4473/0.1176
  -- (dungeon/raid) — still a dominance UPGRADE, one rounding step lower.
  local CRIT1 = {
    shaman = {
      clause = { "healing +0.5%", "healing +0.6%", "healing +1.4%" },
      m = { 0.4507, 0.5833, 1.4197 }, b = { 0.1183, 0.1326, 0.2080 },
      js = { "SIDEGRADE", "SIDEGRADE", "UPGRADE" },
    },
    druid  = {
      clause = { "healing +0.4%", "healing +0.4%", "healing +0.4%" },
      m = { 0.4450, 0.4424, 0.3798 }, b = { 0.1171, 0.1165, 0.1019 },
      js = { "SIDEGRADE", "SIDEGRADE", "SIDEGRADE" },
    },
    holy   = {
      clause = { "healing +0.5%", "healing +0.5%", "healing +0.5%" },
      m = { 0.4507, 0.4507, 0.4507 }, b = { 0.1183, 0.1183, 0.1183 },
      js = { "SIDEGRADE", "SIDEGRADE", "SIDEGRADE" },
    },
    disc   = {
      clause = { "healing +0.6%", "healing +0.6%", "healing +0.6%" },
      m = { 0.6257, 0.6257, 0.6257 }, b = { 0.1244, 0.1244, 0.1244 },
      js = { "SIDEGRADE", "SIDEGRADE", "SIDEGRADE" },
    },
  }
  for _, p in ipairs(PROFILES) do
    local want = CRIT1[p.tag]
    for i, ctx in ipairs({ "leveling", "dungeon", "raid" }) do
      local t, c, d = HA.decide({ Crit = 14 }, {}, specFor(p, ctx), ownerTotals(), "Shoulder")
      local a = type(d) == "table" and d.healerAuthority or nil
      check(t == "UPGRADE" and c == want.clause[i],
        "F. " .. p.name .. " Crit 1% " .. ctx .. ": UPGRADE " .. want.clause[i] .. " (got " .. fmt(t, c) .. ")")
      check(type(a) == "table" and near(a.margin * 100, want.m[i], 5e-4) and near(a.band * 100, want.b[i], 5e-4)
        and a.state == "pos" and a.judgeState == want.js[i],
        "F. " .. p.name .. " Crit 1% " .. ctx .. ": margin " .. want.m[i] .. " / band " .. want.b[i] .. " / pos")
    end
  end
  -- Crit 2% dungeon (re-pinned Batch 3 PR 4).
  local CRIT2 = {
    shaman = { 1.1643, 0.2630, "healing +1.2%" },
    druid  = { 0.8848, 0.2330, "healing +0.9%" },
    holy   = { 0.9013, 0.2367, "healing +0.9%" },
    disc   = { 1.2513, 0.2488, "healing +1.3%" },
  }
  for _, p in ipairs(PROFILES) do
    local t, c, d = HA.decide({ Crit = 28 }, {}, specFor(p, "dungeon"), ownerTotals(), "Shoulder")
    local a = type(d) == "table" and d.healerAuthority or nil
    check(t == "UPGRADE" and c == CRIT2[p.tag][3] and type(a) == "table"
      and near(a.margin * 100, CRIT2[p.tag][1], 5e-4) and near(a.band * 100, CRIT2[p.tag][2], 5e-4),
      "F. " .. p.name .. " Crit 2% dungeon: Upgrade — " .. CRIT2[p.tag][3] .. " / band " .. CRIT2[p.tag][2] .. "% (got " .. fmt(t, c) .. ")")
  end

  -- Heal 10 leveling: +0.6 / +0.6 / +0.7 / +0.7%.
  local HEAL10 = {
    { PROFILES[1], 0.5783, 0.2079, "healing +0.6%" },
    { PROFILES[2], 0.6410, 0.2218, "healing +0.6%" }, -- Bloom re-pin (Dec 22, 2026)
    { PROFILES[3], 0.6667, 0.2330, "healing +0.7%" },
    { PROFILES[4], 0.7275, 0.2494, "healing +0.7%" },
  }
  for _, r in ipairs(HEAL10) do
    local p = r[1]
    local t, c, d = HA.decide({ Healing = 10 }, {}, specFor(p, "leveling"), ownerTotals(), "Shoulder")
    local a = type(d) == "table" and d.healerAuthority or nil
    check(t == "UPGRADE" and c == r[4], "F. " .. p.name .. " Heal 10 leveling: " .. r[4]
      .. " (got " .. fmt(t, c) .. ")")
    check(type(a) == "table" and near(a.margin * 100, r[2], 5e-4) and near(a.band * 100, r[3], 5e-4),
      "F. " .. p.name .. " Heal 10 leveling: margin " .. r[2] .. " / band " .. r[3]
        .. " (got " .. string.format("%.4f / %.4f", a and a.margin * 100 or 0, a and a.band * 100 or 0) .. ")")
  end
  -- Heal 20 disc: +1.5% (the largest relative gain per point of Healing).
  for _, ctx in ipairs({ "leveling", "dungeon" }) do
    local t, c, d = HA.decide({ Healing = 20 }, {}, specFor(PROFILES[4], ctx), ownerTotals(), "Shoulder")
    local a = type(d) == "table" and d.healerAuthority or nil
    check(t == "UPGRADE" and c == "healing +1.5%" and type(a) == "table"
      and near(a.margin * 100, 1.4550, 5e-4) and near(a.band * 100, 0.4987, 5e-4),
      "F. PRIEST disc Heal 20 " .. ctx .. ": Upgrade — healing +1.5% / band 0.4987% (got " .. fmt(t, c) .. ")")
  end

  -- Raid MP5 10 vs Heal 6: +21.5% / band 5.5% for shaman and holy priest;
  -- the disc sheet measures +21.4056% → the clause reads +21.4%; the druid
  -- measures +21.3042% / band 5.4226% → +21.3% and a 5.4% band reading
  -- after the Bloom re-pin (Dec 22, 2026).
  local MP5R = {
    { PROFILES[1], 14.9751, 2.9017, "healing +15.0%", "2.9%" },
    { PROFILES[2], 18.0878, 4.0521, "healing +18.1%", "4.1%" },
    { PROFILES[3], 21.4500, 5.4625, "healing +21.5%", "5.5%" },
    { PROFILES[4], 21.4056, 5.4605, "healing +21.4%", "5.5%" },
  }
  for _, r in ipairs(MP5R) do
    local p = r[1]
    local t, c, d = HA.decide({ MP5 = 10 }, { Healing = 6 }, specFor(p, "raid"), ownerTotals(), "Shoulder")
    local a = type(d) == "table" and d.healerAuthority or nil
    check(t == "UPGRADE" and c == r[4], "F. " .. p.name .. " raid MP5 10 vs Heal 6: " .. r[4]
      .. " (got " .. fmt(t, c) .. ")")
    check(type(a) == "table" and near(a.margin * 100, r[2], 5e-4) and near(a.band * 100, r[3], 5e-4)
      and string.format("%.1f%%", a.band * 100) == r[5],
      "F. " .. p.name .. " raid MP5 10 vs Heal 6: margin " .. r[2] .. " / band " .. r[3]
        .. " (got " .. string.format("%.4f / %.4f", a and a.margin * 100 or 0, a and a.band * 100 or 0) .. ")")
  end
  -- Dungeon MP5 10 vs Heal 6 (re-pinned Batch 3 PR 4).
  local MP5D = {
    { PROFILES[1], "NOT_UPGRADE", "about even (healing +1.7% · band ±2.1%)", 1.7497, 2.0967 },
    { PROFILES[2], "UPGRADE", "healing +1.8%", 1.7631, 0.5307 },
    { PROFILES[3], "UPGRADE", "healing +1.8%", 1.7850, 0.5465 },
    { PROFILES[4], "UPGRADE", "healing +1.7%", 1.7477, 0.5465 },
  }
  for _, r in ipairs(MP5D) do
    local p = r[1]
    local t, c, d = HA.decide({ MP5 = 10 }, { Healing = 6 }, specFor(p, "dungeon"), ownerTotals(), "Shoulder")
    local a = type(d) == "table" and d.healerAuthority or nil
    check(t == r[2] and c == r[3], "F. " .. p.name .. " dungeon MP5 10 vs Heal 6: " .. r[3]
      .. " (got " .. fmt(t, c) .. ")")
    check(type(a) == "table" and near(a.margin * 100, r[4], 5e-4) and near(a.band * 100, r[5], 2e-3),
      "F. " .. p.name .. " dungeon MP5 10 vs Heal 6: margin " .. r[4] .. " / band " .. r[5] .. "% (got "
        .. string.format("%.4f / %.4f", a and a.margin * 100 or 0, a and a.band * 100 or 0) .. ")")
  end

  -- Spirit 10, slope 0.10, dungeon (re-pinned Batch 3 PR 4).
  local SPI = {
    { PROFILES[1], 1.0520, 1.0520, "healing +1.1%", "fight length short" },
    { PROFILES[2], 1.2696, 0.3230, "healing +1.3%", "Spirit regen slope low" },
    { PROFILES[3], 1.2654, 0.3296, "healing +1.3%", "Spirit regen slope high" },
    { PROFILES[4], 1.0969, 0.3291, "healing +1.1%", "Spirit regen slope high" },
  }
  for _, r in ipairs(SPI) do
    local p = r[1]
    local t, c, d = HA.decide({ Spirit = 10 }, {}, specFor(p, "dungeon"),
      ownerTotals({ spiritSlopeCasting = 0.10 }), "Shoulder")
    local a = type(d) == "table" and d.healerAuthority or nil
    check(t == "UPGRADE" and c == r[4], "F. " .. p.name .. " Spirit 10 slope 0.10 dungeon: " .. r[4]
      .. " (got " .. fmt(t, c) .. ")")
    check(type(a) == "table" and near(a.margin * 100, r[2], 5e-4) and near(a.band * 100, r[3], 5e-4)
      and a.bandSource == r[5],
      "F. " .. p.name .. " Spirit 10 slope 0.10 dungeon: margin " .. r[2] .. " / band " .. r[3] .. " / " .. r[5]
        .. " (got " .. string.format("%.4f / %.4f / %s", a and a.margin * 100 or 0, a and a.band * 100 or 0,
          tostring(a and a.bandSource)) .. ")")
  end

  -- regenCasting sweep row at 12 for disc (re-pinned Batch 3 PR 4: Divine Aegis).
  local tD, cD, dD = HA.decide({ Intellect = 9 }, {}, specFor(PROFILES[4], "dungeon"),
    ownerTotals({ regenCasting = 12 }), "Shoulder")
  local aD = type(dD) == "table" and dD.healerAuthority or nil
  check(tD == "UPGRADE" and cD == "healing +4.5%" and type(aD) == "table"
    and near(aD.margin * 100, 4.4828, 5e-4) and near(aD.band * 100, 4.3669, 5e-4),
    "F. PRIEST disc Int 9 dungeon at regen 12: still Upgrade (4.48% vs band 4.37%) (got " .. fmt(tD, cD) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- G. SPIRIT (S3H-AC2, D6) — one rule for the family, one Bloom exception
-- ═══════════════════════════════════════════════════════════════════════════
-- BLOOM RE-PIN (Dec 22, 2026): the druid leaves the family rule. Its Spirit
-- is priced by the Bloom leg with or without a slope, so the no-slope legs
-- judge it (dominance UPGRADE on the Bloom amount, nothing ignored, no
-- tail), the 4-arg judge answers instead of refusing, and slope 0.00 still
-- pays the Bloom amount. Shaman and both priests keep the original rule.
do
  -- Druid no-slope expectations per context: { clause, margin%, band% }.
  local DRUID_NOSLOPE = {
    leveling = { "healing +0.1%", 0.0662, 0.0329 },
    dungeon  = { "healing +0.1%", 0.0964, 0.0478 },
  }
  for _, p in ipairs(PROFILES) do
    -- No slope: unmeasured-named, dSpirit zeroed (margin 0, band 0) — except
    -- the druid, whose Bloom leg prices the move (see the header note).
    for _, ctx in ipairs({ "leveling", "dungeon" }) do
      local t, c, d = HA.decide({ Spirit = 5 }, {}, specFor(p, ctx), ownerTotals(), "Shoulder")
      local a = type(d) == "table" and d.healerAuthority or nil
      if p.tag == "druid" then
        local want = DRUID_NOSLOPE[ctx]
        check(t == "UPGRADE" and c == want[1],
          "G. DRUID resto Spirit 5 no slope " .. ctx .. ": Bloom-priced " .. want[1] .. ", no tail (got " .. fmt(t, c) .. ")")
        check(type(a) == "table" and near(a.margin * 100, want[2], 5e-4) and near(a.band * 100, want[3], 5e-4)
          and join(a.ignored) == "",
          "G. DRUID resto " .. ctx .. ": dSpirit preserved -> margin " .. want[2] .. "%, band " .. want[3] .. "%, ignored {}")
      elseif p.tag == "holy" then
        check(t == "UPGRADE" and c == "healing +0.1% (Spirit regen not measured for healers)",
          "G. PRIEST holy Spirit 5 no slope " .. ctx .. ": spPerSpirit-priced healing +0.1% + regen note (PRI-01, got " .. fmt(t, c) .. ")")
        check(type(a) == "table" and near(a.margin * 100, 0.0833, 5e-4) and near(a.band * 100, 0.0291, 5e-4)
          and join(a.ignored) == "" and a.ignoredNote == "Spirit regen not measured for healers"
          and a.spiritRegenUnmeasured == true,
          "G. PRIEST holy " .. ctx .. ": dSpirit preserved -> margin 0.0833%, band 0.0291%, ignored {}, regen disclosed")
      else
        check(t == "NOT_UPGRADE" and c == "about even (healing +0.0% · band ±0.0%) (Spirit not measured for healers)",
          "G. " .. p.name .. " Spirit 5 no slope " .. ctx .. ": about even + tail (got " .. fmt(t, c) .. ")")
        check(type(a) == "table" and near(a.margin, 0, 1e-12) and near(a.band, 0, 1e-12)
          and join(a.ignored) == "Spirit",
          "G. " .. p.name .. " " .. ctx .. ": dSpirit zeroed -> margin 0, band 0, ignored {Spirit}")
      end
    end
    -- The 4-arg judge still refuses Spirit without a slope for shaman/disc;
    -- druid (Bloom) and priest holy (spPerSpirit, PRI-01) price throughput.
    local r, w, cause = H.judge({ Spirit = 5 }, {}, specFor(p, "leveling"), ownerTotals())
    if p.tag == "druid" then
      check(type(r) == "table" and near(r.margin * 100, 0.0662, 5e-4),
        "G. DRUID resto 4-arg judge: judged on Bloom without a slope (got " .. tostring(cause) .. ")")
    elseif p.tag == "holy" then
      check(type(r) == "table" and near(r.margin * 100, 0.0833, 5e-4),
        "G. PRIEST holy 4-arg judge: judged on spPerSpirit without a slope (PRI-01, got " .. tostring(cause) .. ")")
    else
      check(r == nil and cause == "spirit_slope_unmeasured"
        and w == "Spirit moves and the regen slope is unmeasured",
        "G. " .. p.name .. " 4-arg judge: spirit_slope_unmeasured (got " .. tostring(cause) .. ": " .. tostring(w) .. ")")
    end

    -- Slope 0.00: priced, no tail. The holy priest's declared 0.25 is the
    -- family's only spPerSpirit term: +0.1667% / band 0.0583%. The druid's
    -- Bloom term pays +0.0780% / band 0.0271% at slope 0.00.
    local t0, c0, d0 = HA.decide({ Spirit = 10 }, {}, specFor(p, "dungeon"),
      ownerTotals({ spiritSlopeCasting = 0.0 }), "Shoulder")
    local a0 = type(d0) == "table" and d0.healerAuthority or nil
    if p.tag == "holy" then
      check(t0 == "UPGRADE" and c0 == "healing +0.2%",
        "G. PRIEST holy Spirit 10 slope 0.00 dungeon: dominance UPGRADE +0.2%, no tail (got " .. fmt(t0, c0) .. ")")
      check(type(a0) == "table" and near(a0.margin * 100, 0.1667, 5e-4) and near(a0.band * 100, 0.0583, 5e-4)
        and #a0.ignored == 0 and a0.spiritRegenUnmeasured == nil,
        "G. PRIEST holy slope 0.00: +0.1667% / band 0.0583%, nothing ignored, no regen note")
    elseif p.tag == "druid" then
      check(t0 == "UPGRADE" and c0 == "healing +0.2%",
        "G. DRUID resto Spirit 10 slope 0.00 dungeon: dominance UPGRADE +0.2%, no tail (got " .. fmt(t0, c0) .. ")")
      check(type(a0) == "table" and near(a0.margin * 100, 0.1928, 5e-4) and near(a0.band * 100, 0.0955, 5e-4)
        and #a0.ignored == 0,
        "G. DRUID resto slope 0.00: +0.1928% / band 0.0955% (the scaled Bloom term), nothing ignored")
    else
      check(t0 == "NOT_UPGRADE" and c0 == "about even (healing +0.0% · band ±0.0%)",
        "G. " .. p.name .. " Spirit 10 slope 0.00 dungeon: about even +0.0%, no tail (got " .. fmt(t0, c0) .. ")")
      check(type(a0) == "table" and near(a0.margin, 0, 1e-12) and #a0.ignored == 0,
        "G. " .. p.name .. " slope 0.00: 0.0000%, nothing ignored (no spPerSpirit term)")
    end
    check(type(c0) == "string" and c0:find("not measured for healers", 1, true) == nil,
      "G. " .. p.name .. " slope 0.00: no tail (a slope is present)")

    -- Slope 0.10, leveling: the holy priest moves (+0.1667%) and the druid
    -- moves on Bloom (+0.1237% — regen pays nothing in the 0 s window);
    -- shaman and disc stay at +0.0%. No tail anywhere.
    local tL, cL = HA.decide({ Spirit = 10 }, {}, specFor(p, "leveling"),
      ownerTotals({ spiritSlopeCasting = 0.10 }), "Shoulder")
    if p.tag == "holy" then
      check(tL == "UPGRADE" and cL == "healing +0.2%",
        "G. PRIEST holy Spirit 10 slope 0.10 leveling: dominance UPGRADE +0.2% (got " .. fmt(tL, cL) .. ")")
    elseif p.tag == "druid" then
      check(tL == "UPGRADE" and cL == "healing +0.1%",
        "G. DRUID resto Spirit 10 slope 0.10 leveling: dominance UPGRADE +0.1% on Bloom (got " .. fmt(tL, cL) .. ")")
    else
      check(tL == "NOT_UPGRADE" and cL == "about even (healing +0.0% · band ±0.0%)",
        "G. " .. p.name .. " Spirit 10 slope 0.10 leveling: about even +0.0% (got " .. fmt(tL, cL) .. ")")
    end
    -- Slope 0.10, raid: re-pinned Batch 3 PR 4 (shaman +7.7%, druid +10.9%, holy +11.2%, disc +11.0%).
    local tR, cR = HA.decide({ Spirit = 10 }, {}, specFor(p, "raid"),
      ownerTotals({ spiritSlopeCasting = 0.10 }), "Shoulder")
    local wantRaidSpi = ({ shaman = "healing +7.7%", druid = "healing +10.9%", holy = "healing +11.2%", disc = "healing +11.0%" })[p.tag]
    check(tR == "UPGRADE" and cR == wantRaidSpi,
      "G. " .. p.name .. " Spirit 10 slope 0.10 raid: Upgrade " .. wantRaidSpi
        .. " (got " .. fmt(tR, cR) .. ")")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- H. THE WEAPON STORY (S3H-AC8, D11)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local A3 = " — judged by priority — weapon skill not measured for healers"
  local GLOVE_SWORD = { "Glove of the Sword", "Soulbound", "Hands", "Plate", "300 Armor", "+5 Sword Skill" }
  local GLOVE_PLAIN = { "Plain Glove", "Soulbound", "Hands", "Plate", "300 Armor" }
  local SWORD_A = { "Blade A", "One-Hand", "Sword", "Speed 2.60", "(13.8 damage per second)" }
  local SWORD_B = { "Blade B", "One-Hand", "Sword", "Speed 2.60", "(13.8 damage per second)", "+5 Intellect" }
  for _, p in ipairs(PROFILES) do
    local sDun = specFor(p, "dungeon")
    check(HA.owns(sDun, "Main Hand") == true, "H. " .. p.name .. ": owns(spec, \"Main Hand\") == true (A7(d) Phase 0)")
    check(HA.owns(sDun, "Ranged") == false, "H. " .. p.name .. ": owns(spec, \"Ranged\") == false")
    check(HA.owns(sDun, "Off Hand") == true, "H. " .. p.name .. ": owns(spec, \"Off Hand\") == true")

    for _, w in ipairs({ "WeaponDps", "WeaponSpeed", "WeaponSkill", "WandDps" }) do
      local t, c, d, fb = HA.decide({ [w] = 5 }, {}, sDun, ownerTotals(), "Shoulder")
      check(t == nil and c == nil and d == nil, "H. " .. p.name .. ": " .. w .. " is refused by the authority")
      check(type(fb) == "table" and fb.cause == "moves_unpriced" and fb.word == w and fb.suffix == true,
        "H. " .. p.name .. ": " .. w .. ": fallback names the word with suffix=true (got "
          .. tostring(fb and fb.cause) .. "/" .. tostring(fb and fb.word) .. ")")
    end
    -- The walk goes through the classifier, never through the unmeasured list.
    local _, _, _, fb2 = HA.decide({ WeaponDps = 5, Intellect = 5 }, {}, sDun, ownerTotals(), "Shoulder")
    check(type(fb2) == "table" and fb2.word == "WeaponDps" and fb2.cause == "moves_unpriced"
      and fb2.suffix == true and #fb2.ignored == 0,
      "H. " .. p.name .. ": { WeaponDps, Intellect } names WeaponDps (got " .. tostring(fb2 and fb2.word) .. ")")
    local _, _, _, fb3 = HA.decide({ Armor = 126, WeaponDps = 5 }, {}, sDun, ownerTotals(), "Shoulder")
    check(type(fb3) == "table" and fb3.word == "WeaponDps" and join(fb3.ignored) == "Armor",
      "H. " .. p.name .. ": a mixed pair records the ignored word beside the refused one (got "
        .. tostring(fb3 and fb3.word) .. " ignored=" .. join(fb3 and fb3.ignored) .. ")")

    -- The +5 Sword Skill glove: the evaluate-level line and the fallback record.
    local av, ar, ad = evaluate(GLOVE_SWORD, GLOVE_PLAIN, sDun, "Hands")
    check(av == "NOT_UPGRADE" and ar == "nothing ranked moves either way [" .. p.tree
      .. " (talents)] — judged by priority — weapon skill not measured for healers",
      "H. " .. p.name .. ": the Sword Skill glove line exact (got " .. fmt(av, ar) .. ")")
    check(type(ar) == "string" and ar:sub(-#A3) == A3,
      "H. " .. p.name .. ": the A3 sentence bytes exact on the glove")
    local fb = type(ad) == "table" and ad.healerFallback or nil
    check(type(fb) == "table", "H. " .. p.name .. ": the glove carries d.healerFallback")
    if type(fb) == "table" then
      check(fb.axis == "healing", "H. " .. p.name .. ": fallback.axis = healing (got " .. tostring(fb.axis) .. ")")
      check(fb.word == "WeaponSkill", "H. " .. p.name .. ": fallback.word = WeaponSkill (got " .. tostring(fb.word) .. ")")
      check(fb.cause == "moves_unpriced", "H. " .. p.name .. ": fallback.cause = moves_unpriced (got " .. tostring(fb.cause) .. ")")
      check(fb.suffix == true, "H. " .. p.name .. ": fallback.suffix = true")
      check(fb.context == "dungeon", "H. " .. p.name .. ": fallback.context = dungeon (got " .. tostring(fb.context) .. ")")
      check(type(fb.ignored) == "table" and #fb.ignored == 0, "H. " .. p.name .. ": fallback.ignored = {} for a weapon word")
      check(type(fb.why) == "string" and fb.why ~= "", "H. " .. p.name .. ": fallback.why is the model's own sentence")
      check(fb.posture == nil, "H. " .. p.name .. ": no posture on a healer fallback")
    end
    check(type(ad) == "table" and ad.healerAuthority == nil, "H. " .. p.name .. ": d.healerAuthority is absent on a fallback")

    -- A7(d) Phase 0: same-config 1H Main Hand stat-stick weapon pair is owned by HealerAuthority.
    local wv, wr, wd = evaluate(SWORD_B, SWORD_A, sDun, "Main Hand")
    local wantWep = (p.tag == "druid") and "healing +2.7%" or "healing +2.8%"
    check(wv == "UPGRADE" and wr == wantWep,
      "H. " .. p.name .. ": A7(d) Phase 0 same-config 1H weapon pair judged by healerAuthority (" .. fmt(wv, wr) .. ")")
    check(type(wd) == "table" and type(wd.healerAuthority) == "table" and wd.healerFallback == nil,
      "H. " .. p.name .. ": A7(d) Phase 0 weapon pair carries healerAuthority record")
  end
  local vf = io.open(TOUCH .. "ChestAdvisor/Verdict.lua", "r")
  local vsrc = vf and vf:read("*a") or ""
  if vf then vf:close() end
  check(vsrc:find("function Verdict.compareWeapon", 1, true) ~= nil, "H. compareWeapon is still defined")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- I. FALLBACK + A3 (S3H-AC8)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local sDun = specFor(PROFILES[1], "dungeon")

  -- moves_unpriced: the word and the suffix.
  local t, c, d, fb = HA.decide({ WeaponSkill = 5 }, {}, sDun, ownerTotals(), "Shoulder")
  check(t == nil and d == nil and type(fb) == "table" and fb.cause == "moves_unpriced"
    and fb.word == "WeaponSkill" and fb.suffix == true and fb.axis == "healing"
    and fb.context == "dungeon" and type(fb.ignored) == "table",
    "I. moves_unpriced record shape")
  local _, _, _, fbu = HA.decide({ Xyz = 5 }, {}, sDun, ownerTotals(), "Shoulder")
  check(type(fbu) == "table" and fbu.cause == "moves_unpriced" and fbu.word == "Xyz" and fbu.suffix == true,
    "I. an unknown word is moves_unpriced naming Xyz (got " .. tostring(fbu and fbu.word) .. ")")

  -- Structural causes for all four: no word, no suffix, no detail.
  for _, p in ipairs(PROFILES) do
    local s = specFor(p, "dungeon")
    local _, _, dn, fbn = HA.decide({}, {}, s, ownerTotals(), "Shoulder")
    check(dn == nil and type(fbn) == "table" and fbn.cause == "moves_nothing"
      and fbn.word == nil and fbn.suffix == false,
      "I. " .. p.name .. " moves_nothing: no word, suffix false (got " .. tostring(fbn and fbn.cause) .. ")")
    local _, _, d1, fb1 = HA.decide({ Healing = 10 }, {}, s, nil, "Shoulder")
    check(d1 == nil and type(fb1) == "table" and fb1.cause == "no_totals" and fb1.word == nil and fb1.suffix == false,
      "I. " .. p.name .. " no_totals (got " .. tostring(fb1 and fb1.cause) .. ")")
    local _, _, d2, fb2 = HA.decide({ Healing = 10 }, {}, s, { secret = true }, "Shoulder")
    check(d2 == nil and type(fb2) == "table" and fb2.cause == "secret_totals" and fb2.word == nil and fb2.suffix == false,
      "I. " .. p.name .. " secret_totals (got " .. tostring(fb2 and fb2.cause) .. ")")
    local _, _, d3, fb3 = HA.decide({ Healing = 10 }, {}, s, { level = 49 }, "Shoulder")
    check(d3 == nil and type(fb3) == "table" and fb3.cause == "incomplete_totals" and fb3.word == nil and fb3.suffix == false,
      "I. " .. p.name .. " incomplete_totals (got " .. tostring(fb3 and fb3.cause) .. ")")
  end

  -- raise / no_output / no_model, through a stubbed model.
  local origJudge = H.judge
  H.judge = function() error("boom") end
  local _, _, _, fbr = HA.decide({ Healing = 10 }, {}, sDun, ownerTotals(), "Shoulder")
  check(type(fbr) == "table" and fbr.cause == "raise" and fbr.suffix == false and fbr.word == nil,
    "I. raise (got " .. tostring(fbr and fbr.cause) .. ")")
  H.judge = function() return { model = "healer", state = "SIDEGRADE", reason = "x" } end
  local _, _, _, fbo = HA.decide({ Healing = 10 }, {}, sDun, ownerTotals(), "Shoulder")
  check(type(fbo) == "table" and fbo.cause == "no_output" and fbo.suffix == false,
    "I. no_output (got " .. tostring(fbo and fbo.cause) .. ")")
  H.judge = origJudge
  local savedModel = pkg.Models.Healer
  pkg.Models.Healer = nil
  local _, _, _, fbm = HA.decide({ Healing = 10 }, {}, sDun, ownerTotals(), "Shoulder")
  pkg.Models.Healer = savedModel
  check(type(fbm) == "table" and fbm.cause == "no_model" and fbm.axis == nil and fbm.suffix == false,
    "I. no_model: axis nil, suffix false (got " .. tostring(fbm and fbm.cause) .. "/" .. tostring(fbm and fbm.axis) .. ")")
  check(HA.decide({ Healing = 10 }, {}, sDun, ownerTotals(), "Shoulder") ~= nil,
    "I. the model is restored after the no_model leg")

  -- The A3 sentence through evaluate: a refused word appends the sentence to
  -- the ladder's own reason, byte for byte; a structural refusal appends
  -- nothing; no ignored tail rides a fallback line.
  local A3 = " — judged by priority — weapon skill not measured for healers"
  local WSF = { "A", "Plate", "400 Armor", "+9 Intellect", "+5 Sword Skill" }
  local SPI5 = { "B", "Plate", "400 Armor", "+5 Spirit" }
  for _, p in ipairs(PROFILES) do
    local s = specFor(p, "dungeon")
    local cv, cr = control(WSF, SPI5, s)
    local av, ar, ad = evaluate(WSF, SPI5, s)
    check(av == "TRADE_OFF" and cv == "TRADE_OFF", "I. " .. p.name .. ": the WSkill/Int-vs-Spirit pair keeps the ladder's TRADE_OFF (got "
      .. fmt(av, ar) .. ")")
    check(ar == tostring(cr) .. A3, "I. " .. p.name .. ": the A3 sentence bytes exact (got " .. tostring(ar) .. ")")
    check(type(ad) == "table" and type(ad.healerFallback) == "table"
      and ad.healerFallback.cause == "moves_unpriced" and ad.healerFallback.word == "WeaponSkill"
      and ad.healerFallback.suffix == true and ad.healerAuthority == nil,
      "I. " .. p.name .. ": evaluate records d.healerFallback and no d.healerAuthority")
    check(tostring(ar):find(" not measured for healers%)") == nil
      and tostring(ar):find("judged by priority", 1, true) ~= nil,
      "I. " .. p.name .. ": no ignored tail rides a fallback line (the A3 sentence is not a tail)")
    local pv, pr, pd = evaluate({ "A", "Plate", "400 Armor" }, { "B", "Plate", "400 Armor" }, s)
    check(pv == "NOT_UPGRADE", "I. " .. p.name .. ": a structural fallback still takes the ladder's answer (got "
      .. fmt(pv, pr) .. ")")
    check(type(pd) == "table" and type(pd.healerFallback) == "table" and pd.healerFallback.cause == "moves_nothing"
      and pd.healerFallback.suffix == false and pd.healerAuthority == nil,
      "I. " .. p.name .. ": plain vs plain: d.healerFallback cause moves_nothing, no suffix, no d.healerAuthority (got "
        .. tostring(type(pd) == "table" and pd.healerFallback and pd.healerFallback.cause) .. ")")
    check(tostring(pr):find("judged by priority", 1, true) == nil,
      "I. " .. p.name .. ": a structural fallback appends no A3 sentence (got " .. tostring(pr) .. ")")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- J. DATA HONESTY (S3H-AC11)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local sDun = specFor(PROFILES[1], "dungeon")
  check(type(H.STAMP) == "table", "J. H.STAMP is a table")
  check(H.STAMP.state == "formula-derived from a declared sheet",
    "J. H.STAMP.state (got " .. tostring(H.STAMP.state) .. ")")
  check(H.STAMP.verified == false, "J. H.STAMP.verified == false")
  check(H.STAMP.unverified == true, "J. H.STAMP.unverified == true")
  check(type(H.STAMP.states) == "table" and #H.STAMP.states == 3
    and H.STAMP.states[1] == "measured on live characters"
    and H.STAMP.states[2] == "formula-derived from a declared sheet"
    and H.STAMP.states[3] == "unverified", "J. H.STAMP carries A5's three-state vocabulary")
  check(type(H.STAMP.measuredCells) == "table" and #H.STAMP.measuredCells == 0,
    "J. H.STAMP.measuredCells is empty — nothing is measured on live characters")
  check(type(H.STAMP.declaredCells) == "table" and #H.STAMP.declaredCells == 14,
    "J. H.STAMP.declaredCells names the 14 declared cells (got " .. #(H.STAMP.declaredCells or {}) .. ")")
  local hasSp, hasWandWeight, hasBloom, hasWs = false, false, false, false
  for _, cellName in ipairs(H.STAMP.declaredCells or {}) do
    if cellName == "spPerSpirit" then hasSp = true end
    if cellName == "bloomPerSpirit" then hasBloom = true end
    if cellName == "wand Shoot weight (leveling/dungeon/raid)" then hasWandWeight = true end
    if cellName == "wsManaPoolRefund (Water Shield, D-10)" then hasWs = true end
  end
  check(hasSp, "J. H.STAMP.declaredCells now names spPerSpirit (D9 / F6)")
  check(hasBloom, "J. H.STAMP.declaredCells now names bloomPerSpirit (Bloom pricing, Dec 22, 2026)")
  check(hasWandWeight, "J. H.STAMP.declaredCells now names wand Shoot weight (leveling/dungeon/raid) (A7d Phase 2)")
  check(hasWs, "J. H.STAMP.declaredCells now names wsManaPoolRefund (Water Shield, D-10)")

  for _, p in ipairs(PROFILES) do
    local _, _, det = decide(WALL, PROPHET, specFor(p, "dungeon"), ownerTotals(), "Off Hand")
    check(type(det) == "table" and det.healerAuthority ~= nil and rawequal(det.healerAuthority.stamp, H.STAMP),
      "J. " .. p.name .. ": d.healerAuthority.stamp is H.STAMP")
  end

  -- No client read: H.ReadTotals is never reached on a pair with a totals table.
  local origRT = H.ReadTotals
  local reads = 0
  H.ReadTotals = function(...) reads = reads + 1; return origRT(...) end
  for _, p in ipairs(PROFILES) do
    HA.decide(WALL, PROPHET, specFor(p, "dungeon"), ownerTotals(), "Off Hand")
    HA.decide({ Healing = 10 }, {}, specFor(p, "dungeon"), ownerTotals(), "Shoulder")
    HA.decide({ Healing = 10 }, {}, specFor(p, "dungeon"), nil, "Shoulder")
  end
  H.ReadTotals = origRT
  check(reads == 0, "J. the authority performs zero H.ReadTotals calls on a totals table (got " .. reads .. ")")

  -- The three totals refusals reach the ladder, no sentence, no authority record.
  for _, p in ipairs(PROFILES) do
    local s = specFor(p, "dungeon")
    local cv, cr = control(WALL_L, PROPHET_L, s, "Off Hand", { secret = true })
    local av, ar, ad = evaluate(WALL_L, PROPHET_L, s, "Off Hand", { secret = true })
    check(av == cv and ar == cr, "J. secret_totals " .. p.name .. ": the ladder answers unchanged ("
      .. fmt(av, ar) .. ")")
    check(type(ad) == "table" and ad.healerAuthority == nil and type(ad.healerFallback) == "table"
      and ad.healerFallback.cause == "secret_totals" and ad.healerFallback.suffix == false,
      "J. secret_totals " .. p.name .. ": d.healerFallback recorded, d.healerAuthority absent")
    check(tostring(ar):find("judged by priority", 1, true) == nil,
      "J. secret_totals " .. p.name .. ": no A3 sentence")

    local cv2, cr2 = control(WALL_L, PROPHET_L, s, "Off Hand", { level = 49 })
    local av2, ar2, ad2 = evaluate(WALL_L, PROPHET_L, s, "Off Hand", { level = 49 })
    check(av2 == cv2 and ar2 == cr2, "J. incomplete_totals " .. p.name .. ": the ladder answers unchanged ("
      .. fmt(av2, ar2) .. ")")
    check(type(ad2) == "table" and ad2.healerAuthority == nil and type(ad2.healerFallback) == "table"
      and ad2.healerFallback.cause == "incomplete_totals" and ad2.healerFallback.suffix == false,
      "J. incomplete_totals " .. p.name .. ": d.healerFallback recorded, d.healerAuthority absent")
    check(tostring(ar2):find("judged by priority", 1, true) == nil,
      "J. incomplete_totals " .. p.name .. ": no A3 sentence")

    -- nil totals through evaluate: no_totals, the ladder unchanged.
    local saved = V.healerAuthority
    V.healerAuthority = nil
    local bv, br = V.evaluate(WALL_L, PROPHET_L, s, nil, "Off Hand", nil)
    V.healerAuthority = saved
    local nv, nr, nd = V.evaluate(WALL_L, PROPHET_L, s, nil, "Off Hand", nil)
    check(nv == bv and nr == br, "J. no_totals " .. p.name .. ": the ladder answers unchanged (" .. fmt(nv, nr) .. ")")
    check(type(nd) == "table" and nd.healerAuthority == nil and type(nd.healerFallback) == "table"
      and nd.healerFallback.cause == "no_totals" and nd.healerFallback.suffix == false,
      "J. no_totals " .. p.name .. ": d.healerFallback recorded, d.healerAuthority absent")
    check(tostring(nr):find("judged by priority", 1, true) == nil,
      "J. no_totals " .. p.name .. ": no A3 sentence")
  end
  check(HA.decide(WALL, PROPHET, sDun, ownerTotals(), "Off Hand") ~= nil, "J. the authority answers again after the legs")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- K. THE HOOK AND THE LEGACY SEAMS (S3H-AC9)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local WSF = { "A", "Plate", "400 Armor", "+9 Intellect", "+5 Sword Skill" }
  local SPI5 = { "B", "Plate", "400 Armor", "+5 Spirit" }
  local function countSeamCalls(cand, eq, spec, slot, tot)
    local counts = { arbitrate = 0, arbitrateModel = 0 }
    local origA, origM = V.arbitrate, V.arbitrateModel
    V.arbitrate = function(...) counts.arbitrate = counts.arbitrate + 1; return origA(...) end
    V.arbitrateModel = function(...) counts.arbitrateModel = counts.arbitrateModel + 1; return origM(...) end
    local v, r, d = V.evaluate(cand, eq, spec, nil, slot or "Shoulder", tot or ownerTotals())
    V.arbitrate, V.arbitrateModel = origA, origM
    return counts.arbitrate, counts.arbitrateModel, v, r, d
  end

  for _, p in ipairs(PROFILES) do
    local sDun = specFor(p, "dungeon")
    -- Owned spec: the authority falls back (a refused word) and the TWO legacy
    -- healer seams are silent — the ladder answers with the A3 sentence.
    local aA, aM, av, ar, ad = countSeamCalls(WSF, SPI5, sDun)
    check(aA == 0 and aM == 0, "K. " .. p.name .. ": neither legacy healer seam runs on a fallback (got "
      .. aA .. "/" .. aM .. ")")
    check(av == "TRADE_OFF" and tostring(ar):find("judged by priority — weapon skill not measured for healers", 1, true) ~= nil,
      "K. " .. p.name .. ": the ladder answered and the A3 sentence was appended (got " .. fmt(av, ar) .. ")")
    -- Control (authority nil): the seams DO run — this is what the guards stop.
    local saved = V.healerAuthority
    V.healerAuthority = nil
    local cA, cM = countSeamCalls(WSF, SPI5, sDun)
    local cv, cr = evaluate(WSF, SPI5, sDun)
    V.healerAuthority = saved
    check(cA + cM >= 1, "K. control (authority nil) " .. p.name .. ": the legacy healer seam runs (got "
      .. cA .. "/" .. cM .. ")")
    check(cv == "TRADE_OFF" and tostring(cr):find("not measured for healers", 1, true) == nil,
      "K. control " .. p.name .. ": no A3 sentence (got " .. fmt(cv, cr) .. ")")

    -- An owned pair never produces d.arbitration (the v1 seam would write it).
    local wv, wr, wd = evaluate(WALL_L, PROPHET_L, sDun, "Off Hand")
    check(type(wd) == "table" and wd.arbitration == nil, "K. " .. p.name
      .. ": an owned pair never carries d.arbitration (got " .. fmt(wv, wr) .. ")")
  end

  -- The control on the shaman shield pair in the dungeon reaches the legacy
  -- seam exactly as at 4827cc4: TRADE_OFF, the ladder's own reason.
  local sShaman = specFor(PROFILES[1], "dungeon")
  local cv, cr = control(WALL_L, PROPHET_L, sShaman, "Off Hand")
  check(cv == "TRADE_OFF"
    and tostring(cr):sub(1, #"decided by Healing Power [Restoration (talents)]") == "decided by Healing Power [Restoration (talents)]"
    and tostring(cr):find("so the top-stat rule does not forgive it", 1, true) ~= nil,
    "K. control shaman shield dungeon: today's TRADE_OFF, reason unchanged (got " .. fmt(cv, cr) .. ")")
  check(tostring(cr):find("not measured for healers", 1, true) == nil and tostring(cr):find("judged by priority", 1, true) == nil,
    "K. control shaman shield dungeon: the legacy reason carries neither a tail nor the A3 sentence")

  -- A leveling spec with no role and no talent tree of the four classes is
  -- NOT owned: the ladder + HEALER_ROLE_HINT, the legacy seams stay live, and
  -- the answer is byte-identical to the control.
  for _, p in ipairs(PROFILES) do
    local sLevNoRole = specFor(p, "leveling", 49, { talentTree = false })
    check(HA.owns(sLevNoRole, "Shoulder") == false, "K. " .. p.name .. ": a leveling no-role spec is not owned")
    local av2, ar2, ad2 = evaluate(WALL_L, PROPHET_L, sLevNoRole, "Off Hand")
    local bv2, br2 = control(WALL_L, PROPHET_L, sLevNoRole, "Off Hand")
    check(av2 == bv2 and ar2 == br2, "K. " .. p.name .. " leveling no-role: byte-identical armed vs control ("
      .. fmt(av2, ar2) .. ")")
    check(type(ar2) == "string" and ar2:find(V.HEALER_ROLE_HINT, 1, true) ~= nil,
      "K. " .. p.name .. " leveling no-role: still gets HEALER_ROLE_HINT (got " .. tostring(ar2) .. ")")
    local lA, lM = countSeamCalls(WALL_L, PROPHET_L, sLevNoRole, "Off Hand")
    check(lA + lM >= 1, "K. " .. p.name .. " leveling no-role: a legacy seam is still live (got " .. lA .. "/" .. lM .. ")")
    check(type(ad2) ~= "table" or (ad2.healerAuthority == nil and ad2.healerFallback == nil),
      "K. " .. p.name .. " leveling no-role: no healer authority record")
  end

  -- Source: the hook sits after the tank hook, before the weighted cascade;
  -- the two legacy seams carry the guard; the veto is gated on not healingContext.
  local vf = io.open(TOUCH .. "ChestAdvisor/Verdict.lua", "r")
  local vsrc = vf and vf:read("*a") or ""
  if vf then vf:close() end
  local iTank = vsrc:find("local TA = Verdict.tankAuthority", 1, true)
  local iHealer = vsrc:find("local HA = Verdict.healerAuthority", 1, true)
  local iWeighted = vsrc:find("local v, r, d = Verdict.weightedVerdict(", 1, true)
  check(iTank ~= nil and iHealer ~= nil and iWeighted ~= nil
    and iTank < iHealer and iHealer < iWeighted,
    "K. the healer hook sits after the tank hook and before the weighted cascade")
  local _, nGuards = vsrc:gsub("and not healerAuthorityOwns", "")
  check(nGuards == 2, "K. exactly the two legacy healer seams are guarded (got " .. nGuards .. ")")
  local _, nFull = vsrc:gsub("and not healerAuthorityOwns and not casterAuthorityOwns and not physicalAuthorityOwns then", "")
  check(nFull == 2, "K. both legacy healer seams carry the full four-authority conjunction (got " .. nFull .. ")")
  local iVeto = vsrc:find("and not Verdict.healingContext(spec_) and not authorityOwns", 1, true)
  check(iVeto ~= nil, "K. the model veto is still gated on not healingContext / not authorityOwns")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- L. THE PANEL LINE (S3H-AC10)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local function setClass(name, token)
    UnitClass = function(unit) if unit == "player" then return name, token, 2 end end
    if type(CA._clearClassCache) == "function" then pcall(CA._clearClassCache) end
    ChestAdvisorDB = freshDB()
  end
  local function line(gear, ctx, role)
    ChestAdvisorDB = freshDB()
    ChestAdvisorDB.gearFor = gear
    ChestAdvisorDB.context = ctx or "dungeon"
    ChestAdvisorDB.role = role or {}
    return CA.weightsLine()
  end
  local function row(cls, tok, gear, ctx, role, want)
    setClass(cls, tok)
    local got = line(gear, ctx, role)
    check(got == want, "L. " .. cls .. " " .. gear .. " " .. (ctx or "dungeon")
      .. (role and (" role=" .. tostring(role[tok])) or "") .. ": " .. want .. " (got " .. tostring(got) .. ")")
  end
  -- PALADIN — unchanged (holy owned; prot posture; ret/auto on the ladder).
  row("Paladin", "PALADIN", "holy", "dungeon", nil, "Weights: level 45-49 · dungeon")
  row("Paladin", "PALADIN", "holy", "raid", nil, "Weights: level 45-49 · raid")
  row("Paladin", "PALADIN", "holy", "leveling", nil, "Weights: priority ladder · leveling")
  row("Paladin", "PALADIN", "holy", "leveling", { PALADIN = "spell" }, "Weights: level 45-49 · leveling")
  row("Paladin", "PALADIN", "prot", "dungeon", nil, "Weights: level 45-49 · dungeon · posture Balanced")
  row("Paladin", "PALADIN", "ret", "dungeon", nil, "Weights: priority ladder · dungeon")
  row("Paladin", "PALADIN", "auto", "dungeon", nil, "Weights: priority ladder · dungeon")
  -- SHAMAN — resto owned; elemental on the ladder.
  row("Shaman", "SHAMAN", "resto", "dungeon", nil, "Weights: level 45-49 · dungeon")
  row("Shaman", "SHAMAN", "resto", "raid", nil, "Weights: level 45-49 · raid")
  row("Shaman", "SHAMAN", "resto", "leveling", nil, "Weights: priority ladder · leveling")
  row("Shaman", "SHAMAN", "resto", "dungeon", { SHAMAN = "spell" }, "Weights: level 45-49 · dungeon")
  row("Shaman", "SHAMAN", "elemental", "dungeon", nil, "Weights: priority ladder · dungeon")
  -- DRUID — resto owned; balance / feral_cat on the ladder.
  row("Druid", "DRUID", "resto", "dungeon", nil, "Weights: level 45-49 · dungeon")
  row("Druid", "DRUID", "resto", "raid", nil, "Weights: level 45-49 · raid")
  row("Druid", "DRUID", "balance", "dungeon", nil, "Weights: priority ladder · dungeon")
  row("Druid", "DRUID", "feral_cat", "dungeon", nil, "Weights: priority ladder · dungeon")
  -- PRIEST — holy and disc owned; shadow on the ladder; disc leveling no role → ladder.
  row("Priest", "PRIEST", "holy", "dungeon", nil, "Weights: level 45-49 · dungeon")
  row("Priest", "PRIEST", "holy", "raid", nil, "Weights: level 45-49 · raid")
  row("Priest", "PRIEST", "holy", "leveling", { PRIEST = "spell" }, "Weights: level 45-49 · leveling")
  row("Priest", "PRIEST", "disc", "dungeon", nil, "Weights: level 45-49 · dungeon")
  row("Priest", "PRIEST", "disc", "raid", nil, "Weights: level 45-49 · raid")
  row("Priest", "PRIEST", "disc", "leveling", nil, "Weights: priority ladder · leveling")
  row("Priest", "PRIEST", "shadow", "dungeon", nil, "Weights: priority ladder · dungeon")
  row("Priest", "PRIEST", "auto", "dungeon", nil, "Weights: priority ladder · dungeon")

  -- The control (authority nil) puts a owned priest back on the ladder; the
  -- authority is restored afterwards.
  setClass("Priest", "PRIEST")
  local saved = V.healerAuthority
  V.healerAuthority = nil
  local ctrlLine = line("holy", "dungeon")
  V.healerAuthority = saved
  check(ctrlLine == "Weights: priority ladder · dungeon",
    "L. control (authority nil) priest holy: the ladder line (got " .. tostring(ctrlLine) .. ")")
  check(line("holy", "dungeon") == "Weights: level 45-49 · dungeon", "L. the authority is restored")

  -- weightsFor per profile: the spec's own key, posture false, pure.
  local reads, judges = 0, 0
  local origRT, origHJ = H.ReadTotals, H.judge
  H.ReadTotals = function(...) reads = reads + 1; return origRT(...) end
  H.judge = function(...) judges = judges + 1; return origHJ(...) end
  for _, p in ipairs(PROFILES) do
    local wf = HA.weightsFor(specFor(p, "dungeon"))
    check(type(wf) == "table" and wf.mode == "bracket" and wf.bracket == "45-49" and wf.level == 49
      and wf.weightsKey == p.key and wf.posture == false,
      "L. " .. p.name .. ": weightsFor answers the bracket form, weightsKey " .. p.key .. ", posture = false (got "
        .. tostring(wf and wf.weightsKey) .. "/" .. tostring(wf and wf.posture) .. ")")
  end
  H.ReadTotals, H.judge = origRT, origHJ
  check(reads == 0 and judges == 0, "L. weightsFor is pure (reads=" .. reads .. " judges=" .. judges .. ")")
  check(HA.weightsFor({ class = "PALADIN", weightsKey = "prot", level = 49, context = "dungeon",
    role = "spell", clientRole = "TANK" }) == nil, "L. weightsFor is nil for a prot spec")
  check(HA.weightsFor({ class = "PRIEST", weightsKey = "shadow", level = 49, context = "dungeon",
    role = "spell", clientRole = "HEALER", talentTree = "Shadow" }) == nil, "L. weightsFor is nil for a shadow priest")
  check(HA.weightsFor({ class = "SHAMAN", weightsKey = "elemental", level = 49, context = "dungeon",
    role = "spell", clientRole = "HEALER", talentTree = "Elemental" }) == nil, "L. weightsFor is nil for an elemental shaman")
  -- A priest and a paladin with the same key still get their own row's key.
  local wfPriest = HA.weightsFor(specFor(PROFILES[3], "dungeon"))
  local wfPaladin = HA.weightsFor(specFor(PALADIN_HOLY, "dungeon"))
  check(type(wfPriest) == "table" and wfPriest.weightsKey == "holy"
    and type(wfPaladin) == "table" and wfPaladin.weightsKey == "holy",
    "L. both holy rows report the key holy (the profile is chosen by class)")

  -- No tooltip gains the line.
  local rowPlain = { verdict = "NOT_UPGRADE",
    reason = "net loss (healing -4.0%)" .. OWNER_TAIL }
  local lines = CA.tooltipLines(rowPlain) or {}
  local joined = {}
  for _, l in ipairs(lines) do joined[#joined + 1] = plain(l.text) end
  local text = table.concat(joined, "\n")
  check(text ~= "", "L. the tooltip renders the healer row")
  check(text:find("Weights:", 1, true) == nil, "L. no tooltip line carries Weights:")
  check(text:find("45-49", 1, true) == nil, "L. no tooltip line carries the bracket key")
  check(text:find("net loss (healing -4.0%)", 1, true) ~= nil,
    "L. the tooltip carries the stored reason as-is (got " .. text:sub(1, 160) .. ")")
  setClass("Paladin", "PALADIN")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- M. CLAUSE SHAPES — the literal lines of §7.1-§7.4 (S3H-AC5)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local function lineOf(tok, clause)
    if tok == nil then return "<no answer>" end
    if tok == "UPGRADE" then return "Upgrade — " .. tostring(clause) end
    return "Not an upgrade — " .. tostring(clause)
  end
  local function exact(label, cand, eq, spec, tok, wantLine, tot)
    local t, c
    if type(cand) == "table" and cand.__parsed then
      t, c = decideParsed(cand.lines, eq.lines, spec, cand.lv, cand.slot)
    else
      t, c = HA.decide(cand, eq, spec, tot or ownerTotals(), "Off Hand")
    end
    check(t == tok, "M. " .. label .. ": token " .. tok .. " (got " .. tostring(t) .. ")")
    check(t == "UPGRADE" or t == "NOT_UPGRADE", "M. " .. label .. ": one of the two spec words only (got "
      .. tostring(t) .. ")")
    check(t ~= "TRADE_OFF", "M. " .. label .. ": never TRADE_OFF")
    check(lineOf(t, c) == wantLine, "M. " .. label .. ": line exact (want " .. wantLine
      .. ", got " .. tostring(lineOf(t, c)) .. ")")
  end

  -- §7.1 SHAMAN resto (re-pinned Batch 3 PR 4)
  local sLev, sDun = specFor(PROFILES[1], "leveling"), specFor(PROFILES[1], "dungeon")
  exact("S1 Wall vs Prophet leveling", WALL, PROPHET, sLev, "NOT_UPGRADE",
    "Not an upgrade — about even (healing +0.3% · band ±0.1%)" .. OWNER_TAIL)
  exact("S2 Wall vs Prophet dungeon", WALL, PROPHET, sDun, "NOT_UPGRADE",
    "Not an upgrade — net loss (healing -4.1%)" .. OWNER_TAIL)
  exact("S3 Prophet vs Wall dungeon", PROPHET, WALL, sDun, "NOT_UPGRADE",
    "Not an upgrade — about even (healing +4.7% · band ±4.9%)" .. OWNER_TAIL)
  exact("S4 Heal 10 leveling", { Healing = 10 }, {}, sLev, "UPGRADE", "Upgrade — healing +0.6%")
  exact("S5 Crit 1% dungeon", { Crit = 14 }, {}, sDun, "UPGRADE",
    "Upgrade — healing +0.6%")
  exact("S6 Int 9 dungeon", { Intellect = 9 }, {}, sDun, "UPGRADE", "Upgrade — healing +5.1%")
  exact("S7 Spirit 5 leveling", { Spirit = 5 }, {}, sLev, "NOT_UPGRADE",
    "Not an upgrade — about even (healing +0.0% · band ±0.0%) (Spirit not measured for healers)")
  exact("S8 Haste 10 leveling", { Haste = 10 }, {}, sLev, "UPGRADE", "Upgrade — healing +0.8%")
  exact("S9 L48 Mantle Khan vs Pads dungeon", { __parsed = true, lines = KHAN, lv = 48, slot = "Shoulder" },
    { __parsed = true, lines = PADS }, specFor(PROFILES[1], "dungeon", 48), "NOT_UPGRADE",
    "Not an upgrade — net loss (healing -6.0%)" .. KHAN_TAIL)

  -- §7.2 DRUID resto — shield lines re-pinned for Bloom (Dec 22, 2026):
  -- the tail drops Spirit (priced via Bloom) and leveling reads +0.2%.
  sLev, sDun = specFor(PROFILES[2], "leveling"), specFor(PROFILES[2], "dungeon")
  exact("D1 Wall vs Prophet leveling", WALL, PROPHET, sLev, "NOT_UPGRADE",
    "Not an upgrade — about even (healing +0.2% · band ±0.1%)" .. DRUID_TAIL)
  exact("D2 Wall vs Prophet dungeon", WALL, PROPHET, sDun, "NOT_UPGRADE",
    "Not an upgrade — net loss (healing -4.0%)" .. DRUID_TAIL)
  exact("D3 Prophet vs Wall dungeon", PROPHET, WALL, sDun, "UPGRADE",
    "Upgrade — healing +4.6%" .. DRUID_TAIL)
  exact("D4 Heal 10 leveling", { Healing = 10 }, {}, sLev, "UPGRADE", "Upgrade — healing +0.6%")
  exact("D5 Int 9 dungeon", { Intellect = 9 }, {}, sDun, "UPGRADE", "Upgrade — healing +4.9%")
  exact("D6 MP5 10 vs Heal 6 leveling", { MP5 = 10 }, { Healing = 6 }, sLev, "NOT_UPGRADE",
    "Not an upgrade — net loss (healing -0.4%)")
  exact("D7 MP5 10 vs Heal 6 dungeon", { MP5 = 10 }, { Healing = 6 }, sDun, "UPGRADE", "Upgrade — healing +1.8%")
  exact("D8 L48 Mantle Khan vs Pads dungeon", { __parsed = true, lines = KHAN, lv = 48, slot = "Shoulder" },
    { __parsed = true, lines = PADS }, specFor(PROFILES[2], "dungeon", 48), "NOT_UPGRADE",
    "Not an upgrade — net loss (healing -5.9%)" .. KHAN_TAIL)

  -- §7.3 PRIEST holy (PRI-01: Spirit throughput priced without slope, regen disclosed)
  sLev, sDun = specFor(PROFILES[3], "leveling"), specFor(PROFILES[3], "dungeon")
  exact("H1 Wall vs Prophet leveling", WALL, PROPHET, sLev, "NOT_UPGRADE",
    "Not an upgrade — about even (healing +0.2% · band ±0.1%)" .. HOLY_TAIL)
  exact("H2 Wall vs Prophet dungeon", WALL, PROPHET, sDun, "NOT_UPGRADE",
    "Not an upgrade — net loss (healing -4.1%)" .. HOLY_TAIL)
  exact("H3 Prophet vs Wall dungeon", PROPHET, WALL, sDun, "UPGRADE",
    "Upgrade — healing +4.7%" .. HOLY_TAIL)
  exact("H4 Heal 10 leveling", { Healing = 10 }, {}, sLev, "UPGRADE", "Upgrade — healing +0.7%")
  exact("H5 Crit 1% vs Heal 6 leveling", { Crit = 14 }, { Healing = 6 }, sLev, "NOT_UPGRADE",
    "Not an upgrade — about even (healing +0.0% · band ±0.1%)")
  exact("H6 MP5 10 vs Heal 6 leveling", { MP5 = 10 }, { Healing = 6 }, sLev, "NOT_UPGRADE",
    "Not an upgrade — net loss (healing -0.4%)")
  exact("H7 MP5 10 vs Heal 6 dungeon", { MP5 = 10 }, { Healing = 6 }, sDun, "UPGRADE", "Upgrade — healing +1.8%")
  exact("H8 Spirit 10 slope 0.10 dungeon", { Spirit = 10 }, {}, sDun, "UPGRADE", "Upgrade — healing +1.3%",
    ownerTotals({ spiritSlopeCasting = 0.10 }))
  exact("H9 Spirit 10 slope 0.00 dungeon", { Spirit = 10 }, {}, sDun, "UPGRADE",
    "Upgrade — healing +0.2%", ownerTotals({ spiritSlopeCasting = 0.0 }))
  exact("H10 Spirit 5 no slope leveling", { Spirit = 5 }, {}, sLev, "UPGRADE",
    "Upgrade — healing +0.1% (Spirit regen not measured for healers)")

  -- §7.4 PRIEST disc (re-pinned Batch 3 PR 4: Divine Aegis)
  sLev, sDun = specFor(PROFILES[4], "leveling"), specFor(PROFILES[4], "dungeon")
  exact("P1 Wall vs Prophet leveling", WALL, PROPHET, sLev, "NOT_UPGRADE",
    "Not an upgrade — about even (healing +0.3% · band ±0.1%)" .. OWNER_TAIL)
  exact("P2 Wall vs Prophet dungeon", WALL, PROPHET, sDun, "NOT_UPGRADE",
    "Not an upgrade — net loss (healing -4.0%)" .. OWNER_TAIL)
  exact("P3 Prophet vs Wall dungeon", PROPHET, WALL, sDun, "UPGRADE",
    "Upgrade — healing +4.6%" .. OWNER_TAIL)
  exact("P4 Heal 10 leveling", { Healing = 10 }, {}, sLev, "UPGRADE", "Upgrade — healing +0.7%")
  exact("P5 Heal 20 leveling", { Healing = 20 }, {}, sLev, "UPGRADE", "Upgrade — healing +1.5%")
  exact("P6 Crit 1% vs Heal 6 leveling", { Crit = 14 }, { Healing = 6 }, sLev, "NOT_UPGRADE",
    "Not an upgrade — about even (healing +0.2% · band ±0.2%)")
  exact("P7 MP5 10 vs Heal 6 leveling", { MP5 = 10 }, { Healing = 6 }, sLev, "NOT_UPGRADE",
    "Not an upgrade — net loss (healing -0.4%)")
  exact("P8 MP5 10 vs Heal 6 dungeon", { MP5 = 10 }, { Healing = 6 }, sDun, "UPGRADE", "Upgrade — healing +1.7%")
  exact("P9 L48 Mantle Khan vs Pads dungeon", { __parsed = true, lines = KHAN, lv = 48, slot = "Shoulder" },
    { __parsed = true, lines = PADS }, specFor(PROFILES[4], "dungeon", 48), "NOT_UPGRADE",
    "Not an upgrade — net loss (healing -6.1%)" .. KHAN_TAIL)

  -- The literals: U+00B7 middle dot, U+00B1 plus-minus, U+2014 em dash, and an
  -- ASCII hyphen-minus inside the signed percentage; the tail is last; two
  -- tokens only.
  local _, c1 = decide(WALL, PROPHET, specFor(PROFILES[3], "leveling"))
  c1 = type(c1) == "string" and c1 or ""
  check(c1:find("\194\183", 1, true) ~= nil, "M. the clause separator is U+00B7")
  check(c1:find("\194\177", 1, true) ~= nil, "M. the band sign is U+00B1")
  check(c1:find("\226\128\148", 1, true) == nil, "M. the clause itself carries no em dash (it lives in the lead)")
  local _, c2 = decide(PROPHET, WALL, specFor(PROFILES[4], "leveling"))
  c2 = type(c2) == "string" and c2 or ""
  check(c2:find("healing -0.3%", 1, true) ~= nil, "M. the minus inside the percentage is ASCII hyphen-minus")
  check(c2:find("\226\136\146", 1, true) == nil, "M. never the U+2212 trade-off minus")
  check(c1:sub(-#HOLY_TAIL) == HOLY_TAIL, "M. the ignored tail is last (PRIEST holy discloses Spirit regen per PRI-01)")
  check(c1:find("%) %(Armor") ~= nil, "M. the clause's band parenthetical closes before the tail")
  for _, w in ipairs({ "Trade-off", "trade-off", "Sidegrade", "Downgrade", "no change" }) do
    check(c1:lower():find(w:lower(), 1, true) == nil, "M. the clause never says " .. w)
  end
end

print(("touchstone_s3_healer_rest_authority_spec: %d check(s), %d failed%s"):format(
  checks, failed, failed == 0 and " — ok" or ""))
os.exit(failed == 0 and 0 or 1)
