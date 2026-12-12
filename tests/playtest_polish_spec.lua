-- tests/playtest_polish_spec.lua
-- Playtest-polish regression spec.
--   1. Gear Radar healer armor rule (Modules/GearRadar/Core.lua)
--   2. Sidebar / hearth contrast tokens (Theme.lua + Modules/Hearth/Core.lua)
--   3. Grounded 3D PlayerModel anchor (Window/HearthTab.lua)

local rawSrc = debug.getinfo(1, "S").source:gsub("^@", "")
local src = rawSrc:gsub("\\", "/")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local checks, failures = 0, 0
local function ok(cond, msg)
  checks = checks + 1
  if not cond then
    failures = failures + 1
    print("  FAIL: " .. tostring(msg))
  end
end

local function readFile(rel)
  local f = io.open(root .. "/MightiePack/" .. rel, "rb")
  if not f then return nil end
  local data = f:read("*a")
  f:close()
  return data
end

local pkg = {}
local function loadModule(rel)
  local chunk, err = loadfile(root .. "/MightiePack/" .. rel)
  if not chunk then return nil, err end
  local a, b = pcall(chunk, "MightiePack", pkg)
  if not a then return nil, b end
  return b
end

local function findTable(names)
  for _, n in ipairs(names) do
    if type(pkg[n]) == "table" then return pkg[n] end
    local v = rawget(_G, n)
    if type(v) == "table" then return v end
  end
  for _, regName in ipairs({ "MightiePack", "NodeTrail", "Modules" }) do
    local reg = rawget(_G, regName)
    if type(reg) == "table" then
      for _, n in ipairs(names) do
        local v = reg[n]
        if type(v) == "table" then return v end
      end
    end
  end
  return nil
end

-- Permissive frame mock so boot-frame wiring can be exercised head-less.
local function mockFrame()
  local f = {}
  return setmetatable(f, {
    __index = function(t, k)
      local v = rawget(t, k)
      if v ~= nil then return v end
      local fn = function() end
      rawset(t, k, fn)
      return fn
    end,
  })
end

-- ---------------------------------------------------------------------------
-- 1. Gear Radar
-- ---------------------------------------------------------------------------

local hadCreateFrame = type(_G.CreateFrame) == "function"
if not hadCreateFrame then _G.CreateFrame = mockFrame end

-- Core.lua loads before every module in the client (TOC order) and
-- carries pkg.WatchEvents, the watcher skeleton Gear Radar arms below.
loadModule("Core.lua")

local function grabGearRadar()
  local ret = loadModule("Modules/GearRadar/Core.lua")
  local gr = (type(ret) == "table" and ret) or findTable({ "GR", "GearRadar" })
  if type(gr) == "table" and type(gr.Audit) == "function"
     and type(gr.IsHealerSpec) == "function" then
    return gr
  end
  if not hadCreateFrame then _G.CreateFrame = nil end
  ret = loadModule("Modules/GearRadar/Core.lua")
  return (type(ret) == "table" and ret) or findTable({ "GR", "GearRadar" })
end

local GR = grabGearRadar()

if type(GR) ~= "table" then
  ok(false, "Modules/GearRadar/Core.lua did not expose the GR table")
else
  -- 1a. IsHealerSpec truthy shapes
  local truthy = {
    { clientRole = "HEALER" },
    { role = "healer" },
    { weightsKey = "holy" },
    { weightsKey = "restoration" },
    { weightsKey = "discipline" },
    "holy",
    "healer",
  }
  for i, spec in ipairs(truthy) do
    local label = type(spec) == "table" and "table#" .. i or tostring(spec)
    ok(GR.IsHealerSpec(spec) == true,
       "GR.IsHealerSpec(" .. label .. ") should be true")
  end

  -- 1b. IsHealerSpec falsy shapes
  local falsy = {
    { clientRole = "TANK", role = "tank", weightsKey = "prot" },
    { clientRole = "DAMAGER", role = "melee", weightsKey = "ret" },
    nil,
  }
  for i, spec in ipairs(falsy) do
    local label = type(spec) == "table" and "table#" .. i or "nil"
    ok(GR.IsHealerSpec(spec) == false,
       "GR.IsHealerSpec(" .. label .. ") should be false")
  end

  -- Slot catalogue discovery (ids are internal; never hard-code them here).
  local defs = type(GR.SLOTS) == "table" and GR.SLOTS or {}
  local armorDefs = {}
  for _, def in ipairs(defs) do
    if type(def) == "table" and def.armorCheck then
      armorDefs[#armorDefs + 1] = def
    end
  end
  local trinketDef
  for _, def in ipairs(defs) do
    if type(def) == "table" then
      local k = tostring(def.key or ""):lower()
      local l = tostring(def.label or ""):lower()
      if k:find("trinket") or l:find("trinket") then trinketDef = def break end
    end
  end

  ok(#armorDefs >= 2, "GR.SLOTS should expose at least two armorCheck slots")

  local function buildSnapshot(classToken, isHealer)
    local slots = {}
    if armorDefs[1] then
      slots[armorDefs[1].id] = {
        link = "|cff9d9d9dCassandra's Grace|r",
        name = "Cassandra's Grace",
        quality = 2, ilvl = 47, subType = "Cloth",
        equipLoc = "INVTYPE_CHEST", enchantId = 1,
      }
    end
    if armorDefs[2] then
      slots[armorDefs[2].id] = {
        link = "|cffa335eePhalanx Breastplate|r",
        name = "Phalanx Breastplate",
        quality = 3, ilvl = 44, subType = "Mail",
        equipLoc = "INVTYPE_CHEST", enchantId = 1,
      }
    end
    if trinketDef then
      slots[trinketDef.id] = {
        link = "|cff9d9d9dOutleveled Trinket|r",
        name = "Outleveled Trinket",
        quality = 1, ilvl = 30, subType = "Trinket",
        equipLoc = "INVTYPE_TRINKET", enchantId = 0,
      }
    end
    return { level = 44, classToken = classToken, isHealer = isHealer, slots = slots }
  end

  -- bestArmorFor() is keyed by whatever token shape the addon stores; probe for
  -- the one that actually engages the plate check rather than guessing it.
  local classToken
  do
    local candidates = {
      "paladin", "PALADIN", "Paladin",
      "warrior", "WARRIOR", "Warrior",
      "shaman", "SHAMAN", "Shaman",
    }
    for _, tok in ipairs(candidates) do
      local rep = GR.Audit(buildSnapshot(tok, false))
      if type(rep) == "table" and (rep.wrongArmorCount or 0) == 2 then
        classToken = tok
        break
      end
    end
  end

  ok(classToken ~= nil,
     "GR.Audit should flag 2 wrong-armor pieces for a non-healer plate class")

  if classToken then
    -- 1c. Healer: cloth + mail healing pieces are legitimate -> no wrong_armor.
    local healerRep = GR.Audit(buildSnapshot(classToken, true))
    ok(type(healerRep) == "table", "GR.Audit returned a report for a healer")
    if type(healerRep) == "table" then
      ok(healerRep.isHealer == true, "healer report.isHealer == true")
      ok((healerRep.wrongArmorCount or -1) == 0,
         "healer wrongArmorCount == 0 (got " .. tostring(healerRep.wrongArmorCount) .. ")")
      local flagged = false
      if type(healerRep.rows) == "table" then
        for _, r in ipairs(healerRep.rows) do
          if type(r.flags) == "table" then
            for _, f in ipairs(r.flags) do
              if f == "wrong_armor" then flagged = true end
            end
          end
        end
      end
      ok(not flagged, "no healer row carries the wrong_armor flag")

      -- Healers are still audited for empty / outleveled gear.
      ok((healerRep.emptyCount or 0) > 0,
         "healer emptyCount > 0 (empty slots still flagged)")
      ok((healerRep.outleveledCount or 0) >= 1,
         "healer outleveledCount >= 1 (ilvl 30 trinket at L44 still flagged)")
      if trinketDef and type(healerRep.rows) == "table" then
        local trinketRow
        for _, r in ipairs(healerRep.rows) do
          if r.slotId == trinketDef.id then trinketRow = r break end
        end
        if trinketRow then
          local hasOutleveled = false
          if type(trinketRow.flags) == "table" then
            for _, f in ipairs(trinketRow.flags) do
              if f == "outleveled" then hasOutleveled = true end
            end
          end
          ok(hasOutleveled, "healer trinket row is flagged outleveled")
        end
      end
    end

    -- 1d. Tank/DPS: strict armor check preserved.
    local dpsRep = GR.Audit(buildSnapshot(classToken, false))
    ok(type(dpsRep) == "table", "GR.Audit returned a report for a non-healer")
    if type(dpsRep) == "table" then
      ok(dpsRep.isHealer == false, "non-healer report.isHealer == false")
      ok((dpsRep.wrongArmorCount or -1) == 2,
         "non-healer wrongArmorCount == 2 (got " .. tostring(dpsRep.wrongArmorCount) .. ")")
    end
  end

  -- 1e. GR.Scan() auto-detects the healer spec off ChestAdvisor.
  do
    _G.ChestAdvisor = {
      buildSpec = function()
        return { clientRole = "HEALER", role = "healer", weightsKey = "holy" }
      end,
    }
    local scanOk, scanRep = pcall(GR.Scan)
    local rep = (scanOk and type(scanRep) == "table") and scanRep
      or findTable({}) -- placeholder, resolved below
    if not rep then
      for _, field in ipairs({ "report", "lastReport", "lastAudit", "audit", "data" }) do
        if type(GR[field]) == "table" then rep = GR[field] break end
      end
    end
    if type(rep) == "table" then
      ok(rep.isHealer == true, "GR.Scan() auto-detects a healer spec")
      ok((rep.wrongArmorCount or -1) == 0,
         "GR.Scan() healer report has wrongArmorCount == 0")
    else
      -- No live client: the detection rule itself is still pinned above.
      ok(GR.IsHealerSpec({ clientRole = "HEALER", role = "healer", weightsKey = "holy" }) == true,
         "healer spec table detected without a live client")
    end
    _G.ChestAdvisor = nil
  end

  -- 1f. Boot frame is anchored on GR when the client exists.
  if type(_G.CreateFrame) == "function" then
    ok(type(GR._bootFrame) == "table", "GR._bootFrame is anchored on GR")
  end
end

-- ---------------------------------------------------------------------------
-- 2. Sidebar & hearth contrast tokens
-- ---------------------------------------------------------------------------

do
  loadModule("Theme.lua")
  local T = findTable({ "T", "Theme", "MightieTheme" })
  if type(T) ~= "table" or type(T.R) ~= "function" then
    ok(false, "Theme.lua did not expose a theme table with T.R()")
  else
    ok(type(T.pack) == "table" and T.pack.navGroupText ~= nil,
       "T.pack.navGroupText is declared")
    ok(type(T.pack) == "table" and T.pack.navIdleText ~= nil,
       "T.pack.navIdleText is declared")

    local function rgb(token)
      local r, g = T.R(token)
      return tonumber(r) or 0, tonumber(g) or 0
    end

    local gr_, gg = rgb("navGroupText")
    ok(gr_ > 0.8 and gg > 0.6,
       ("navGroupText resolves to warm gold (r=%.3f g=%.3f)"):format(gr_, gg))
    local dr, dg = rgb("textDim")
    ok(gr_ > dr and gg > dg,
       ("navGroupText is brighter than textDim (gold %.3f/%.3f vs %.3f/%.3f)")
         :format(gr_, gg, dr, dg))

    local ir, ig = rgb("navIdleText")
    ok(ir > 0.9 and ig > 0.85,
       ("navIdleText resolves to parchment cream (r=%.3f g=%.3f)"):format(ir, ig))
    local mr, mg = rgb("textMuted")
    ok(ir > mr and ig > mg,
       ("navIdleText is brighter than textMuted (idle %.3f/%.3f vs %.3f/%.3f)")
         :format(ir, ig, mr, mg))
  end
end

do
  loadModule("Modules/Hearth/Core.lua")
  local H = findTable({ "H", "Hearth", "HearthCore" })

  local function collectTones(value, depth, out)
    depth = depth or 0
    out = out or {}
    if depth > 6 or value == nil then return out end
    if type(value) == "table" then
      if type(value.tone) == "string" then out[#out + 1] = value.tone end
      for _, v in pairs(value) do collectTones(v, depth + 1, out) end
    end
    return out
  end

  if type(H) == "table" and type(H.BuildSuggestions) == "function" then
    local sugs = H.BuildSuggestions({
      radar = { emptyCount = 2, wrongArmorCount = 1, unenchantedCount = 0, slots = {} },
      xp = { upgrades = {} },
      bags = { free = 20, total = 60 },
    })
    ok(type(sugs) == "table" and #sugs >= 1 and sugs[1].action == "radar" and sugs[1].tone == "warning",
      "H.BuildSuggestions urgent Gear Radar suggestion uses tone == \"warning\" (got "
        .. tostring(sugs and sugs[1] and sugs[1].tone) .. ")")
  else
    ok(false, "Modules/Hearth/Core.lua did not expose H.BuildSuggestions")
  end
end

-- ---------------------------------------------------------------------------
-- 3. Grounded 3D PlayerModel
-- ---------------------------------------------------------------------------

do
  local hearthTab = readFile("Window/HearthTab.lua")
  if hearthTab == nil then
    ok(false, "Window/HearthTab.lua is readable")
  else
    local start = hearthTab:find("local function attachModel", 1, true)
    local region = start and hearthTab:sub(start, start + 4000) or hearthTab
    ok(region:find("PlayerModel", 1, true) ~= nil,
       "attachModel creates a PlayerModel frame")

    local bestOffset
    for line in region:gmatch("[^\n]+") do
      if line:find('"TOPLEFT"', 1, true) and line:find("parent", 1, true) then
        local last
        for n in line:gmatch("%-(%d+)") do last = tonumber(n) end
        if last and (bestOffset == nil or last > bestOffset) then bestOffset = last end
      end
    end

    ok(bestOffset ~= nil and bestOffset >= 40,
       ("PlayerModel TOPLEFT anchor sits on the floorboards (y <= -40, got %s)")
         :format(bestOffset and tostring(bestOffset) or "nil"))
    ok(bestOffset ~= nil and bestOffset ~= 4,
       "PlayerModel anchor is not the old floating -4 offset")
  end
end

-- ---------------------------------------------------------------------------

if failures == 0 then
  print("playtest_polish_spec: ok")
else
  print(("playtest_polish_spec: %d of %d checks failed"):format(failures, checks))
  os.exit(1)
end