-- touchstone_shockadin_spec.lua — card t_42499400 (Dec 27, 2026):
-- A SHOCKADIN SPEC SELECTION WITH ITS OWN JUDGING KIT.
--
-- Jeremy's paladin (Mightie Stank) plays a Shockadin: a Ret-tree damage build
-- (Holy Shock + deep Retribution, 23/0/28, W9). The picker had no entry for
-- it: Auto resolved him to Retribution, Retribution judges as a melee list
-- that ranks Spell Damage BELOW Strength, and Holy is the healer kit.
--
-- What this spec pins (all RED on base 691d4fe):
--   A. THE PICKER — ChestAdvisor.GEAR_SPECS.PALADIN carries Shockadin
--      (key "shockadin", name "Shockadin", role DAMAGER, weightsKey
--      "shockadin", orderWord melee); lookupSpec finds it; parseSpecArg
--      resolves "shockadin" / "shock" / "shock paladin" / "Shockadin" onto it,
--      and the paladin aliases that already existed still resolve to ret/
--      holy/prot.
--   B. THE KIT — Verdict.WEIGHTS.PALADIN.shockadin parses as an order-only
--      kit (kind = "order", no numeric weights) with a tier order, a source
--      that says it is DIRECTIONAL and order-only, intellectCotl, a leveling
--      list and a dungeon list. Spell Power / Spell Damage / Holy Power share
--      the Spell Damage tier; Spell Penetration is NOT ranked (W2: it does
--      nothing for the Paladin); Hit keeps the melee 8% cap and Expertise the
--      6.5% soft cap. The LEVELING list is the doc's own Shockadin line
--      (docs/forever-l60-stat-priorities-2026-11-29.txt: "Shockadin build:
--      Weapon DPS > Hit 8% > Spell Power > Crit > Expertise 6.5%") — Weapon
--      DPS, Hit (doc's same-level 5% weapon cap), Spell Damage, Crit (the one
--      crit stat), Expertise 6.5%, and nothing past Expertise (card
--      t_078078f5, Ruth's HOLD fix on PR #451).
--   C. THE JUDGING — with the shockadin kit the paladin's gear prices spell
--      power and spell crit: a +10 Spell Power, a +10 Holy Damage and a
--      +14 Critical Strike Rating each read UPGRADE with the spell tier named;
--      and Spell Power against Strength reads better than it does under the
--      Retribution kit (an UPGRADE decided by Spell Damage there, NOT_UPGRADE
--      decided by Strength under ret), which is the gap the card is about.
--   D. UNTOUCHED — the ret / holy / prot / prot_defensive / prot_offensive
--      kits keep their tier orders and their Expertise pricing (card
--      t_0acffaae, PR #446, pins the Threat-side Expertise numbers in its own
--      spec; here the paladin kits' Expertise TIERS are pinned unchanged).
--
-- Run from the repo root:  lua5.1 tests/touchstone_shockadin_spec.lua

local here = (arg and arg[0] or "tests/touchstone_shockadin_spec.lua")
  :match("^(.*)[/\\][^/\\]*$") or "."
local root = here:gsub("[/\\]tests$", "")
if root == "tests" then root = "." end
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local function fileExists(path)
  local f = io.open(path, "r")
  if f then f:close() return true end
  return false
end

if not fileExists(TOUCH .. "ChestAdvisor/ChestAdvisor.lua") then
  io.stderr:write("FAIL: the vendored Touchstone is absent — nothing to check\n")
  os.exit(1)
end

-- ── the WoW stub (the same shape tests/gear_for_spec.lua drives) ───────────
local chat, frames = {}, {}

local function makeTexture()
  local t = {}
  for _, m in ipairs({ "SetPoint", "SetAllPoints", "SetTexture", "SetColorTexture",
    "SetTexCoord", "SetSize", "Hide", "Show", "SetBlendMode", "SetDesaturated" }) do
    t[m] = function() end
  end
  return t
end

local function makeFontString()
  local fs = { text = "", shown = true }
  fs.SetPoint = function() end
  fs.SetAllPoints = function() end
  fs.SetText = function(_, v) fs.text = v end
  fs.GetText = function() return fs.text end
  fs.SetTextColor = function() end
  fs.SetWidth = function() end
  fs.SetJustifyH = function() end
  fs.SetWordWrap = function() end
  fs.SetNonSpaceWrap = function() end
  fs.Hide = function() fs.shown = false end
  fs.Show = function() fs.shown = true end
  fs.IsShown = function() return fs.shown == true end
  return fs
end

local function makeFrame(kind, name, parent, template)
  local f = { kind = kind, name = name, parent = parent, template = template,
              events = {}, scripts = {}, children = {},
              shown = true, enabled = true, text = nil, points = {} }
  if kind == "CheckButton" then
    f.Text = makeFontString()
    f.text = f.Text
    f.checked = false
    f.SetChecked = function(_, v) f.checked = v and true or false end
    f.GetChecked = function() return f.checked end
  end
  f.RegisterEvent = function(_, e) f.events[e] = true end
  f.UnregisterEvent = function(_, e) f.events[e] = nil end
  f.IsEventRegistered = function(_, e) return f.events[e] == true end
  f.SetScript = function(_, k, fn) f.scripts[k] = fn end
  f.GetScript = function(_, k) return f.scripts[k] end
  f.HookScript = function() end
  f.CreateTexture = function() return makeTexture() end
  f.CreateFontString = function() return makeFontString() end
  f.SetPoint = function(_, ...) f.points[#f.points + 1] = { ... } end
  f.ClearAllPoints = function() f.points = {} end
  f.SetSize = function() end
  f.SetWidth = function() end
  f.SetHeight = function() end
  f.SetText = function(_, v) f.text = v end
  f.GetText = function() return f.text end
  f.Hide = function() f.shown = false end
  f.Show = function() f.shown = true end
  f.IsShown = function() return f.shown == true end
  f.Enable = function() f.enabled = true end
  f.Disable = function() f.enabled = false end
  f.IsEnabled = function() return f.enabled end
  frames[#frames + 1] = f
  if name then _G[name] = f end
  setmetatable(f, { __index = function() return function() end end })
  return f
end

local classToken, classDisplay = "PALADIN", "Paladin"
local specIdx, specName, specRole = 3, "Retribution", "DAMAGER"

local function resetEnv()
  chat, frames = {}, {}
  SlashCmdList = setmetatable({}, {
    __newindex = function(t, k, v) rawset(t, k, v) end,
  })
  DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) chat[#chat + 1] = m end }
  CreateFrame = makeFrame
  UIParent = makeFrame("Frame", "UIParent")
  frames = {}
  MightiePackTouchstoneSkip = nil
  StatForge, StatForgeDB, ChestAdvisor, ChestAdvisorDB = nil, nil, nil, nil
  MightiePackDB = nil
  C_AddOns = { DoesAddOnExist = function() return false end }
  GetAddOnInfo, IsAddOnLoaded = nil, nil
  _G.ChestAdvisor_Frame = nil
  hooksecurefunc = function() end
  TooltipDataProcessor = { AddTooltipPostCall = function() end }
  Enum = { TooltipDataType = { Item = 0 } }
  UnitClass = function() return classDisplay, classToken end
  UnitLevel = function() return 60 end
  C_SpecializationInfo = {
    GetSpecialization = function() return specIdx end,
    GetSpecializationInfo = function(i)
      return i, specName, "desc", 0, specRole
    end,
  }
end

local function loaded(path, ...)
  local chunk, err = loadfile(path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return false end
  local ok, runErr = pcall(chunk, ...)
  check(ok, "load " .. path .. ": " .. tostring(runErr))
  return ok
end

local VENDORED = {
  "Constants.lua", "Weights.lua", "UI.lua", "OptionsTab.lua", "UpgradesTab.lua", "LogTab.lua",
  "Diagnostics.lua", "Probe.lua", "ChestAdvisor/Verdict.lua",
  "ChestAdvisor/ChestAdvisor.lua", "Integration.lua", "Core.lua",
}

resetEnv()
local pkg = { Print = function(_, msg) chat[#chat + 1] = tostring(msg) end }
loaded(TOUCH .. "Bootstrap.lua", "MightiePack", pkg)
for _, name in ipairs(VENDORED) do
  loaded(TOUCH .. name, "MightiePack", pkg)
end
check(type(ChestAdvisor) == "table", "the vendored ChestAdvisor loaded")
check(type(Verdict) == "table", "Verdict loaded")

ChestAdvisorDB = { role = {} }
local okEnable, enableErr = pcall(ChestAdvisor.Enable, ChestAdvisor)
check(okEnable, "ChestAdvisor.Enable runs: " .. tostring(enableErr))

local V = Verdict

-- ═══════════════════════════════════════════════════════════════════════════
-- A. THE PICKER — Shockadin is an entry in GEAR_SPECS.PALADIN
-- ═══════════════════════════════════════════════════════════════════════════
local list = ChestAdvisor.specsFor("PALADIN")
check(type(list) == "table", "PALADIN has a registry list")
local shockEntry, keys = nil, {}
for _, e in ipairs(list or {}) do
  keys[#keys + 1] = e.key
  if e.key == "shockadin" then shockEntry = e end
end
check(shockEntry ~= nil, "the PALADIN picker list includes Shockadin")
check(shockEntry ~= nil and shockEntry.key == "shockadin", "Shockadin key is shockadin")
check(shockEntry ~= nil and shockEntry.name == "Shockadin", "Shockadin display name is Shockadin")
check(shockEntry ~= nil and shockEntry.role == "DAMAGER", "Shockadin role is DAMAGER")
check(shockEntry ~= nil and shockEntry.weightsKey == "shockadin", "Shockadin weightsKey is shockadin")
check(shockEntry ~= nil and shockEntry.orderWord == "melee",
  "Shockadin order word is melee (a seal-swinging Ret-tree DAMAGER)")
check(shockEntry ~= nil and shockEntry.talentName == nil,
  "Shockadin carries no talentName: Auto stays on the tree-point pick")
check(ChestAdvisor.lookupSpec("PALADIN", "shockadin") == shockEntry,
  "lookupSpec finds the Shockadin entry")
-- the five paladin picks that were there before are still there
for _, k in ipairs({ "holy", "prot", "prot_defensive", "prot_offensive", "ret" }) do
  local found = false
  for _, e in ipairs(list or {}) do if e.key == k then found = true end end
  check(found, "the PALADIN picker still carries " .. k)
end

-- ── aliases resolve ────────────────────────────────────────────────────────
check(ChestAdvisor.parseSpecArg("PALADIN", "shockadin") == "shockadin",
  "'shockadin' resolves to the Shockadin pick")
check(ChestAdvisor.parseSpecArg("PALADIN", "Shockadin") == "shockadin",
  "'Shockadin' (mixed case) resolves to the Shockadin pick")
check(ChestAdvisor.parseSpecArg("PALADIN", "shock") == "shockadin",
  "'shock' resolves to the Shockadin pick")
check(ChestAdvisor.parseSpecArg("PALADIN", "shock paladin") == "shockadin",
  "'shock paladin' resolves to the Shockadin pick")
check(ChestAdvisor.parseSpecArg("PALADIN", "shocka") == "shockadin",
  "a unique prefix ('shocka') resolves to the Shockadin pick")
check(ChestAdvisor.parseSpecArg("PALADIN", "ret") == "ret"
    and ChestAdvisor.parseSpecArg("PALADIN", "retribution") == "ret",
  "the ret / retribution aliases still resolve to Retribution")
check(ChestAdvisor.parseSpecArg("PALADIN", "holy") == "holy"
    and ChestAdvisor.parseSpecArg("PALADIN", "healer") == "holy",
  "the holy / healer aliases still resolve to Holy")
check(ChestAdvisor.parseSpecArg("PALADIN", "prot") == "prot"
    and ChestAdvisor.parseSpecArg("PALADIN", "offensive") == "prot_offensive"
    and ChestAdvisor.parseSpecArg("PALADIN", "defensive") == "prot_defensive",
  "the protection aliases still resolve to their paladin variants")
check(ChestAdvisor.parseSpecArg("PALADIN", "shock") ~= "ret"
    and ChestAdvisor.parseSpecArg("PALADIN", "shock") ~= "holy",
  "the Shockadin alias never falls onto Retribution or Holy")
check(ChestAdvisor.parseSpecArg("WARRIOR", "shock") == nil,
  "the Shockadin alias is a paladin word only")

-- ═══════════════════════════════════════════════════════════════════════════
-- B. THE KIT — Verdict.WEIGHTS.PALADIN.shockadin
-- ═══════════════════════════════════════════════════════════════════════════
local pal = V.WEIGHTS and V.WEIGHTS.PALADIN
local kit = pal and pal.shockadin
check(type(kit) == "table", "Verdict.WEIGHTS.PALADIN.shockadin exists")
-- RED-on-base guard: without the kit every pin below fails on its own line
-- instead of stopping at the first index into a nil table.
if type(kit) ~= "table" then
  kit = { name = "", kind = "", source = "", tiers = {},
          leveling = { tiers = {} }, dungeon = { tiers = {} } }
end
local function names(p)
  local t = {}
  for _, x in ipairs(p.tiers or {}) do t[#t + 1] = x.name end
  return table.concat(t, ",")
end
check(kit.name == "Shockadin", "the kit is named Shockadin")
check(kit.kind == "order", "the kit is an order kit (kind = order)")
check(kit.w == nil and kit.tiebreak == nil, "the kit invents no numeric weights and no tiebreak list")
check(V.isOrderProfile(kit), "Verdict.isOrderProfile accepts the Shockadin kit")
check(kit.source:find("DIRECTIONAL", 1, true) ~= nil,
  "the kit's source says the order is DIRECTIONAL")
check(kit.source:find("Order-only", 1, true) ~= nil, "the kit's source says Order-only")
check(kit.source:find("retribution/stat-priority-pve-dps", 1, true) ~= nil,
  "the kit's source anchors on the Wowhead Retribution page")
check(kit.source:find("W15", 1, true) ~= nil and kit.source:find("W21", 1, true) ~= nil,
  "the kit's source cites the Shockadin lines W15 and W21")
check(kit.intellectCotl == true, "Intellect is annotated for Champion of the Light")
check(names(kit) ==
    "Hit,Expertise,Weapon DPS,Crit,Haste,Weapon Skill,Spell Damage,Strength,Agility,Intellect,"
    .. "Attack Power,Stamina",
  "the Shockadin raid order is the Ret list with Spell Damage lifted above Strength (got "
    .. names(kit) .. ")")
-- Spell Damage is the spell-power tier: Spell Power, Spell Damage and Holy Power
local spellTier
for _, t in ipairs(kit.tiers) do
  if t.name == "Spell Damage" then spellTier = t end
end
check(spellTier ~= nil, "the kit carries a Spell Damage tier")
check(spellTier and #spellTier.stats == 3
    and spellTier.stats[1] == "SpellPower" and spellTier.stats[2] == "SpellDamage"
    and spellTier.stats[3] == "HolyPower",
  "the Spell Damage tier carries SpellPower, SpellDamage and HolyPower")
-- Spell Penetration is not ranked (W2: it does nothing for the Paladin)
for _, t in ipairs(kit.tiers) do
  for _, w in ipairs(t.stats or {}) do
    check(w ~= "SpellPenetration", "the Shockadin kit ranks no Spell Penetration tier")
  end
end
-- Hit keeps the melee 8% cap; Expertise the 6.5% soft cap
check(kit.tiers[1] and kit.tiers[1].name == "Hit" and kit.tiers[1].capPercent == 8
    and kit.tiers[1].hitKind == "melee",
  "Hit is tier 1 on the melee 8% cap")
check(kit.tiers[2] and kit.tiers[2].name == "Expertise" and kit.tiers[2].capPercent == 6.5
    and kit.tiers[2].valueUnit == "percent",
  "Expertise is tier 2 on the 6.5% soft cap")
-- Spell Damage stands ABOVE Strength on this kit (the Ret list has the reverse)
local iSpell, iStr
for i, t in ipairs(kit.tiers) do
  if t.name == "Spell Damage" then iSpell = i end
  if t.name == "Strength" then iStr = i end
end
check(iSpell ~= nil and iStr ~= nil and iSpell < iStr,
  "Spell Damage stands above Strength on the Shockadin kit")

check(type(kit.leveling) == "table" and kit.leveling.context == "leveling"
    and kit.leveling.kind == "order" and #(kit.leveling.tiers or {}) > 0,
  "the kit carries a leveling list")
check(type(kit.dungeon) == "table" and kit.dungeon.context == "dungeon"
    and kit.dungeon.kind == "order" and #(kit.dungeon.tiers or {}) > 0,
  "the kit carries a dungeon list")
check(names(kit.leveling) == "Weapon DPS,Hit,Spell Damage,Crit,Expertise",
  "the Shockadin leveling order is the doc's Shockadin line: Weapon DPS > Hit > "
    .. "Spell Power > Crit > Expertise (got " .. names(kit.leveling) .. ")")
check(#(kit.leveling.tiers or {}) == 5,
  "the Shockadin leveling list carries only the five tiers the doc's Shockadin line names (got "
    .. tostring(#(kit.leveling.tiers or {})) .. ")")
check(kit.leveling.tiers[1] and kit.leveling.tiers[1].name == "Weapon DPS"
    and kit.leveling.tiers[1].stats[1] == "WeaponDps",
  "the Shockadin leveling list leads with Weapon DPS")
check(kit.leveling.tiers[2] and kit.leveling.tiers[2].capPercent == 5
    and kit.leveling.tiers[2].hitKind == "melee",
  "the Shockadin leveling Hit uses the doc's same-level 5% weapon cap")
check(kit.leveling.tiers[3] and kit.leveling.tiers[3].name == "Spell Damage"
    and #(kit.leveling.tiers[3].stats or {}) == 3
    and kit.leveling.tiers[3].stats[1] == "SpellPower"
    and kit.leveling.tiers[3].stats[2] == "SpellDamage"
    and kit.leveling.tiers[3].stats[3] == "HolyPower",
  "the Shockadin leveling Spell Power tier stands third and carries SpellPower, SpellDamage and HolyPower")
check(kit.leveling.tiers[4] and kit.leveling.tiers[4].name == "Crit"
    and kit.leveling.tiers[4].stats[1] == "Crit",
  "the Shockadin leveling Crit stands fourth (the single crit stat, pricing spell crit)")
check(kit.leveling.tiers[5] and kit.leveling.tiers[5].name == "Expertise"
    and kit.leveling.tiers[5].capPercent == 6.5 and kit.leveling.tiers[5].valueUnit == "percent",
  "the Shockadin leveling Expertise is the last tier, on the doc's 6.5% cap")
check(kit.leveling.intellectCotl == nil,
  "the Shockadin leveling list ranks no Intellect, so it carries no Champion of the Light note")
-- the doc's Shockadin line ranks nothing past Expertise: no tier is invented
-- for Strength, Intellect, Agility, Attack Power, Stamina, Haste or Weapon Skill
do
  local outOfLine = { Strength = true, Intellect = true, Agility = true,
    AttackPower = true, Stamina = true, Haste = true, WeaponSkill = true,
    SpellPenetration = true }
  for _, t in ipairs(kit.leveling.tiers or {}) do
    for _, w in ipairs(t.stats or {}) do
      check(outOfLine[w] == nil,
        "the Shockadin leveling list ranks no word the doc's Shockadin line leaves out (found " .. tostring(w) .. ")")
    end
  end
end
do
  local lvSource = type(kit.leveling) == "table" and type(kit.leveling.source) == "string"
    and kit.leveling.source or ""
  check(lvSource:find("Shockadin build: Weapon DPS > Hit 8% > Spell Power > Crit > Expertise 6.5%", 1, true) ~= nil,
    "the Shockadin leveling source quotes the doc's Shockadin line")
  check(lvSource:find("forever-l60-stat-priorities-2026-11-29.txt", 1, true) ~= nil,
    "the Shockadin leveling source cites the priorities doc")
  check(lvSource:find("Mightie's WoW Forever level 60", 1, true) ~= nil,
    "the Shockadin leveling source names the doc line its order comes from")
  check(lvSource:find("no source publishes", 1, true) == nil,
    "the Shockadin leveling source no longer claims no source publishes a Shockadin leveling order")
  check(lvSource:find("DIRECTIONAL", 1, true) == nil,
    "the Shockadin leveling order is the doc's own line, so its source claims no directional reading")
  check(lvSource:find("unranked", 1, true) ~= nil,
    "the Shockadin leveling source says what the doc's Shockadin line leaves unranked")
  check(lvSource:find("Order-only", 1, true) ~= nil,
    "the Shockadin leveling source still says Order-only")
  check(lvSource:find("Leveling context below 60 only", 1, true) ~= nil,
    "the Shockadin leveling source says when it applies")
end
-- the raid list is not the doc's Shockadin line: its source says so plainly
do
  local raidSource = type(kit.source) == "string" and kit.source or ""
  check(raidSource:find("that line is this kit's LEVELING list", 1, true) ~= nil,
    "the raid source says the doc's Shockadin line is the leveling list, not the raid list")
  check(raidSource:find("the owner's call", 1, true) ~= nil,
    "the raid source flags the raid-list question as the owner's call")
end
check(kit.dungeon.tiers[1] and kit.dungeon.tiers[1].capPercent == 6
    and kit.dungeon.tiers[1].hitKind == "melee",
  "the Shockadin dungeon Hit uses the level-62 6% cap")

-- the kit resolves for the spec the picker builds
local function shockSpec(over)
  local s = { class = "PALADIN", weightsKey = "shockadin", role = "melee",
    clientRole = "DAMAGER", context = "raid", level = 60,
    playerHitPercent = 8, playerSpellHitPercent = 17, playerExpertisePercent = 6.5 }
  for k, v in pairs(over or {}) do s[k] = v end
  return s
end
check(V.profileFor(shockSpec()) == kit, "profileFor resolves the shockadin weightsKey to the kit")
check(V.weightsKeyFor(shockSpec()) == "shockadin", "weightsKeyFor names the shockadin kit")
check(V.profileFor(shockSpec({ context = "leveling", level = 14 })) == kit.leveling,
  "Leveling below 60 resolves the Shockadin leveling list")
check(V.profileFor(shockSpec({ context = "dungeon", level = 60 })) == kit.dungeon,
  "Dungeon resolves the Shockadin dungeon list")
check(V.profileFor(shockSpec({ context = "raid", level = 60 })) == kit,
  "Raid keeps the Shockadin raid list")
-- the client-role path never invents a Shockadin: DAMAGER still defaults to ret
check(V.PROFILE_ROLE.PALADIN.DAMAGER == "ret",
  "PROFILE_ROLE.PALADIN.DAMAGER still defaults to ret (Shockadin is opt-in)")
check(V.ROLE_WEIGHT_ALIAS.PALADIN.melee == "ret" and V.ROLE_WEIGHT_ALIAS.PALADIN.spell == "holy"
    and V.ROLE_WEIGHT_ALIAS.PALADIN.tank == "prot",
  "ROLE_WEIGHT_ALIAS.PALADIN is untouched")
check(V.profileFor({ class = "PALADIN", role = "melee", clientRole = "DAMAGER",
    context = "raid", level = 60 }) == pal.ret,
  "a DAMAGER paladin with no weightsKey still judges on Retribution")

-- ═══════════════════════════════════════════════════════════════════════════
-- C. THE JUDGING — spell power, Holy Power and spell crit move the verdict
-- ═══════════════════════════════════════════════════════════════════════════
local BASE = { "Base Vest", "Plate", "200 Armor", "+10 Stamina", "+10 Intellect", "+10 Strength" }
local function withLine(extra)
  local t = { "Cand Vest", "Plate", "200 Armor", "+10 Stamina", "+10 Intellect", "+10 Strength", extra }
  return t
end
local function judge(up, eq, wk)
  local ok, v, r, d = pcall(V.evaluate, up, eq, shockSpec({ weightsKey = wk }), nil, "Chest")
  if not ok then return "ERROR: " .. tostring(v), nil, nil end
  return v, (type(d) == "table" and d.decidedBy) or nil, r
end

do
  local v, by = judge(withLine("+10 Spell Power"), BASE, "shockadin")
  check(v == "UPGRADE", "C. +10 Spell Power is an UPGRADE on the Shockadin kit (got " .. tostring(v) .. ")")
  check(by == "Spell Damage", "C. +10 Spell Power is decided by the Spell Damage tier (got " .. tostring(by) .. ")")

  local v2, by2 = judge(withLine("+10 Holy Damage"), BASE, "shockadin")
  check(v2 == "UPGRADE", "C. +10 Holy Damage is an UPGRADE on the Shockadin kit (got " .. tostring(v2) .. ")")
  check(by2 == "Spell Damage", "C. +10 Holy Damage is decided by the Spell Damage tier (got " .. tostring(by2) .. ")")

  local v3, by3 = judge(withLine("+1 Spell Damage"), BASE, "shockadin")
  check(v3 == "UPGRADE" and by3 == "Spell Damage",
    "C. +1 Spell Damage is an UPGRADE decided by Spell Damage (got " .. tostring(v3) .. " / " .. tostring(by3) .. ")")
end

-- spell crit: Crit is the single crit stat for melee and spells (W3), ranked at
-- tier 4 on this kit — a crit gain must move the verdict on the paladin.
do
  local plain = { "Plain Vest", "Plate", "200 Armor", "+10 Stamina" }
  local critUp = { "Crit Vest", "Plate", "200 Armor", "+10 Stamina", "+14 Critical Strike Rating" }
  local v, by = judge(critUp, plain, "shockadin")
  check(v == "UPGRADE", "C. +14 Critical Strike Rating is an UPGRADE on the Shockadin kit (got " .. tostring(v) .. ")")
  check(by == "Crit", "C. +14 Critical Strike Rating is decided by the Crit tier (got " .. tostring(by) .. ")")
  local down, byD = judge(plain, critUp, "shockadin")
  check(down == "NOT_UPGRADE" and byD == "Crit",
    "C. losing the Crit is NOT_UPGRADE decided by Crit (got " .. tostring(down) .. " / " .. tostring(byD) .. ")")
end

-- THE GAP THE CARD IS ABOUT: Spell Power over Strength.
-- Under the Shockadin kit the spell side is the higher tier AND the kit's
-- named dominance (Verdict.STAT_DOMINANCE.PALADIN.shockadin, card t_3086d661;
-- BOUNDED by ratioCap 1.5, card t_15d4929f — Jeremy's call (b)) sets an
-- opposing Strength difference aside while the trade is not lopsided, so the
-- pair is an UPGRADE decided by Spell Damage; under the Retribution kit the
-- same pair is NOT_UPGRADE decided by Strength. (It read TRADE_OFF before the
-- dominance ruling: the first differing tier was a gain and Strength was a
-- ranked loss below it, and an order-only walk calls that a Trade-off — the
-- tooltip word for which is "Not an upgrade".)
do
  local strVest = { "Str Vest", "Plate", "200 Armor", "+10 Strength" }
  local spVest = { "SP Vest", "Plate", "200 Armor", "+10 Spell Power" }
  local vs, bys = judge(spVest, strVest, "shockadin")
  local vr, byr = judge(spVest, strVest, "ret")
  check(vs == "UPGRADE" and bys == "Spell Damage",
    "C. Shockadin: +10 Spell Power against +10 Strength is an UPGRADE decided by Spell Damage (got "
      .. tostring(vs) .. " / " .. tostring(bys) .. ")")
  check(vr ~= "UPGRADE" and vr ~= "TRADE_OFF" and byr == "Strength",
    "C. Retribution: the same pair is NOT_UPGRADE decided by Strength (got "
      .. tostring(vr) .. " / " .. tostring(byr) .. ")")
  check(vs ~= vr, "C. the Shockadin kit and the Retribution kit judge the SP-vs-Str pair differently")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- D. UNTOUCHED — the other paladin kits keep their order and their caps
-- ═══════════════════════════════════════════════════════════════════════════
check(names(pal.ret) ==
    "Hit,Expertise,Weapon DPS,Crit,Haste,Weapon Skill,Strength,Spell Damage,Agility,"
    .. "Intellect,Attack Power,Spell Penetration,Stamina",
  "Retribution's raid order is untouched (got " .. names(pal.ret) .. ")")
check(names(pal.holy) ==
    "Healing Power,Crit,Intellect,MP5,Haste,Spirit,Stamina",
  "Holy's raid order is untouched (got " .. names(pal.holy) .. ")")
check(pal.prot.variant == "Balanced" and pal.prot_offensive.variant == "Offensive"
    and pal.prot_defensive.variant == "Defensive",
  "the three Protection variants are untouched")
check(names(pal.prot) ~= names(pal.prot_defensive) and names(pal.prot) ~= names(pal.prot_offensive)
    and names(pal.prot_defensive) ~= names(pal.prot_offensive),
  "the three Protection variants keep their three distinct orders")
-- the paladin Expertise pricing (card t_0acffaae, PR #446) is untouched: every
-- paladin kit that ranks Expertise keeps its tier(s) at the 6.5% / 14% caps
-- (Holy, the healer kit, never ranked Expertise — W1: heals cannot miss).
check(not names(pal.holy):find("Expertise", 1, true), "D. Holy still ranks no Expertise")
for _, key in ipairs({ "ret", "prot", "prot_defensive", "prot_offensive", "shockadin" }) do
  local p = pal[key] or { tiers = {} }
  local seen = {}
  for _, t in ipairs(p.tiers) do
    for _, w in ipairs(t.stats or {}) do
      if w == "Expertise" then seen[#seen + 1] = t end
    end
  end
  check(#seen >= 1, "D. PALADIN." .. key .. " still ranks Expertise")
  check(seen[1] and seen[1].capPercent == 6.5 and seen[1].valueUnit == "percent",
    "D. PALADIN." .. key .. " Expertise soft cap is 6.5% (got " .. tostring(seen[1] and seen[1].capPercent) .. ")")
  if #seen > 1 then
    check(seen[2].capPercent == 14 and seen[2].afterPercent == 6.5,
      "D. PALADIN." .. key .. " Expertise hard cap is 14% after 6.5%")
  end
end
-- the Threat-side Expertise model that #446 pinned is not touched by this card:
-- tests/threat_paladin_expertise_spec.lua (85 checks) still passes as shipped,
-- and this card edits no Model file at all.
check(names(pal.ret.leveling) ==
    "Weapon DPS,Hit,Expertise,Strength & Spell Damage & Holy Damage,Intellect,Crit,"
    .. "Agility & Attack Power,Stamina",
  "D. the Retribution leveling order is untouched (got " .. names(pal.ret.leveling) .. ")")

if failed > 0 then
  io.stderr:write(("touchstone_shockadin_spec: %d check(s), %d failed\n"):format(checks, failed))
  os.exit(1)
end
print(("touchstone_shockadin_spec: %d check(s), 0 failed"):format(checks))
print("touchstone_shockadin_spec: ok")
