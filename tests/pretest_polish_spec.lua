-- pretest_polish_spec.lua — pins:
--   A. `/mp status` live-model probe (`pkg.ModelsProbeLine()`):
--      * formats Physical, Tank, and Caster live totals cleanly when APIs answer
--      * respects `ENABLED = false` (`phys[off]`, etc.)
--      * reports `unavailable` cleanly when APIs are missing or return secret values
--      * prints cleanly inside `/mp status` output
--   B. Pack Settings UI polish (`Theme.Button` + `Options.lua`):
--      * stale `XP BAR` heading is renamed to `FEATURES`
--      * Pack Settings buttons (`GearFor`, `OffSpec`, `Report a bug`, `Suggest an idea`)
--        are themed dark-ledger & gold via `T.Button` (backdrop + hover tokens,
--        no `UIPanelButtonTemplate` red chrome)
--
-- Run from the repo root:  lua5.1 tests/pretest_polish_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)[/\\]tests[/\\][^/\\]+$") or "."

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
GetAddOnMetadata = function(name, what)
  if name ~= "MightiePack" then return nil end
  if what == "Version" then return "0.3.92" end
  if what == "Interface" then return "16001" end
  return nil
end
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

local printed = {}
DEFAULT_CHAT_FRAME = {
  AddMessage = function(_, m) printed[#printed + 1] = tostring(m) end,
  GetName = function() return "ChatFrame1" end,
}

MightiePackDB = { modules = { Touchstone = true, Forager = true }, seen = { firstRun = true }, bugCount = 0 }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }

local pkg = {}
local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
local tocText = toc:read("*a")
toc:close()
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") and t:match("%.lua$") then -- harness: skip non-.lua TOC entries (client loads .xml)
    local chunk, err = loadfile(root .. "/MightiePack/" .. t)
    check(chunk ~= nil, "loadfile " .. t .. ": " .. tostring(err))
    if chunk then
      local ok, e = pcall(chunk, "MightiePack", pkg)
      check(ok, "load " .. t .. ": " .. tostring(e))
    end
  end
end
pkg.EnableModules()

-- ═══════════════════════════════════════════════════════════════════════════════
-- A. LIVE-MODEL PROBE IN /mp status
-- ═══════════════════════════════════════════════════════════════════════════════
do
  check(type(pkg.ModelsProbeLine) == "function", "A1. Core exposes pkg.ModelsProbeLine")

  -- 1. Live non-secret numbers across Physical, Tank, Caster
  _G.InCombatLockdown = function() return false end
  _G.issecretvalue = function() return false end
  _G.UnitClass = function() return "Paladin", "PALADIN" end
  _G.UnitLevel = function() return 60 end
  _G.UnitAttackPower = function() return 800, 40, 0 end
  -- UnitDamage includes AP/14 (840/14 = 60); avg 290 / 2.5 = 116 -> base 56.0 dps.
  _G.UnitDamage = function() return 260, 320, 0, 0, 0, 0, 1.0 end
  _G.UnitAttackSpeed = function() return 2.5, nil end
  _G.GetCritChance = function() return 24.5 end
  _G.GetHitModifier = function() return 6.0 end
  _G.UnitHealthMax = function() return 7200 end
  _G.UnitArmor = function() return 500, 7500 end
  _G.UnitDefense = function() return 300, 115 end
  _G.GetDodgeChance = function() return 13.5 end
  _G.GetParryChance = function() return 11.0 end
  _G.GetBlockChance = function() return 16.5 end
  _G.GetShieldBlock = function() return 125 end
  _G.GetSpellBonusDamage = function() return 420 end
  _G.GetSpellBonusHealing = function() return 510 end
  _G.UnitPowerMax = function() return 6400 end
  _G.GetManaRegen = function() return 90, 42 end
  _G.GetSpellCritChance = function() return 17.5 end
  _G.GetSpellHitModifier = function() return 8.0 end
  _G.UnitSpellHaste = function() return 3.0 end
  pkg.Models.Physical._cachedPhysical = nil
  pkg.Models.Tank._cachedTank = nil
  pkg.Models.Caster._cachedCaster = nil
  pkg.Models.Healer._cachedHealer = nil

  local line = pkg.ModelsProbeLine()
  check(type(line) == "string" and line:find("models (4 registered):", 1, true) ~= nil,
    "A2. Probe reports 4 registered models: " .. tostring(line))
  check(line:find("phys[AP 840, dps 56.0, crit 24.5%, hit 6.0%]", 1, true) ~= nil,
    "A3. Probe formats Physical live stats: " .. tostring(line))
  check(line:find("tank[HP 7200, arm 7500, def 415, d/p/b 13.5/11.0/16.5% bv 125]", 1, true) ~= nil,
    "A4. Probe formats Tank live stats: " .. tostring(line))
  check(line:find("caster[SP 420, crit 17.5%, hit 8.0%, haste 3.0%]", 1, true) ~= nil,
    "A5. Probe formats Caster live stats: " .. tostring(line))
  check(line:find("heal[mana 6400, +heal 510, crit 17.5%, haste 3.0%]", 1, true) ~= nil,
    "A5b. Probe formats Healer live stats: " .. tostring(line))

  -- 2. `/mp status` emits the models probe line
  printed = {}
  SlashCmdList.MIGHTIEPACK("status")
  local foundStatus = false
  for _, m in ipairs(printed) do
    if m:find("models (4 registered):", 1, true) then foundStatus = true break end
  end
  check(foundStatus, "A6. `/mp status` prints the live-models probe line")

  -- 3. Disabled model prints [off]; secret value prints [unavailable]
  pkg.Models.Physical.ENABLED = false
  pkg.Models.Caster._cachedCaster = nil
  _G.issecretvalue = function(v) return v == 420 end
  local line2 = pkg.ModelsProbeLine()
  pkg.Models.Physical.ENABLED = true
  _G.issecretvalue = function() return false end
  check(type(line2) == "string" and line2:find("phys[off]", 1, true) ~= nil,
    "A7. Disabled model prints phys[off]: " .. tostring(line2))
  check(type(line2) == "string" and line2:find("caster[unavailable]", 1, true) ~= nil,
    "A8. Secret caster value prints caster[unavailable]: " .. tostring(line2))
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- B. PACK SETTINGS UI POLISH (FEATURES HEADING + T.Button DARK-GOLD THEME)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local W = pkg.Window
  local T = pkg.Theme
  local panel = pkg.optionsPanel
  W.Open("settings")

  local function textsUnder(frame, out)
    out = out or {}
    if type(frame) ~= "table" or type(frame.GetChildren) ~= "function" then return out end
    for _, kid in ipairs(frame:GetChildren()) do
      if type(kid) == "table" and type(kid.GetText) == "function" then
        local ok, t = pcall(kid.GetText, kid)
        if ok and type(t) == "string" and t ~= "" then out[#out + 1] = t end
      end
      textsUnder(kid, out)
    end
    return out
  end
  local allTexts = textsUnder(panel)
  local hasFeatures, hasStaleXp = false, false
  for _, t in ipairs(allTexts) do
    if t == "FEATURES" then hasFeatures = true end
    if t == "XP BAR" then hasStaleXp = true end
  end
  check(hasFeatures, "B1. Pack Settings carries the FEATURES heading")
  check(not hasStaleXp, "B2. Stale XP BAR heading is gone")

  -- Options.lua no longer creates Blizzard-red UIPanelButtonTemplate buttons
  local f = assert(io.open(root .. "/MightiePack/Options.lua", "r"))
  local optSrc = f:read("*a")
  f:close()
  check(optSrc:find("UIPanelButtonTemplate", 1, true) == nil,
    "B3. Options.lua uses T.Button instead of UIPanelButtonTemplate")

  -- Buttons have dark-ledger backdrop & change to hover tokens on OnEnter/OnLeave
  local offBtn = pkg.optionsBoxes and pkg.optionsBoxes.OffSpec
  check(type(offBtn) == "table" and offBtn.hasBackdrop == true,
    "B4. Off-spec button carries pack dark-ledger backdrop")
  if type(offBtn) == "table" then
    local br0, bg0, bb0 = offBtn:GetBackdropColor()
    local er, eg, eb = T.R("cardBg")
    check(br0 == er and bg0 == eg and bb0 == eb, "B5. Button starts with T.R('cardBg') fill")
    local onEnter = offBtn.scripts and offBtn.scripts.OnEnter
    local onLeave = offBtn.scripts and offBtn.scripts.OnLeave
    check(type(onEnter) == "function" and type(onLeave) == "function",
      "B6. Button wires hover OnEnter/OnLeave handlers")
    if type(onEnter) == "function" and type(onLeave) == "function" then
      onEnter(offBtn)
      local hr, hg, hb = offBtn:GetBackdropColor()
      local erh, egh, ebh = T.R("cardBgHover")
      check(hr == erh and hg == egh and hb == ebh, "B7. Hover raises fill to T.R('cardBgHover')")
      onLeave(offBtn)
      local lr, lg, lb = offBtn:GetBackdropColor()
      check(lr == er and lg == eg and lb == eb, "B8. Leave restores fill to T.R('cardBg')")
    end
  end
end

if failed == 0 then
  print(string.format("pretest_polish_spec: %d check(s), 0 failed", checks))
  print("pretest_polish_spec: ok")
else
  print(string.format("pretest_polish_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
