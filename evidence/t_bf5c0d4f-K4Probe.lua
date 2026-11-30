-- K4Probe — a READ-ONLY live probe for card t_bf5c0d4f (audit finding K4).
--
-- THE QUESTION. The arbitration model has one measured spell record: Holy Light rank 5,
-- level 34, measured on a Paladin. The pack's totals read used to pick it by level alone,
-- so an offline harness priced a level-34 Restoration Druid with it. Two things must be
-- answered on the LIVE client, and neither can be read from outside the game:
--
--   1. What does this client return for that spell's COST when the character is not a
--      paladin? (`C_Spell.GetSpellPowerCost(19939)`.) If it answers with a cost, the
--      harness was faithful and the class gate is the only guard; if it answers nil, the
--      pre-fix build declined for a different reason and the card must say so.
--   2. What did the INSTALLED MightiePack read for this character? (`ChestAdvisor._totals()`.)
--
-- WHAT IT DOES NOT DO: it calls accessor APIs, prints, and stores its own SavedVariables.
-- No file writes, no network, no protected calls, no changes to any other addon's data.
--
-- Run it by logging in (it fires on PLAYER_LOGIN) or by typing `/k4probe` at any time.
-- The result reaches disk as WTF/Account/<account>/SavedVariables/K4ProbeDB.lua on the
-- next /reload or logout.

K4Probe = K4Probe or {}
local P = K4Probe

--- Describe one value without ever touching a SECRET: the secret check comes first and
--- is the only operation performed on it (`tostring(secret)` is itself a read).
local function describe(v)
  if v == nil then return "nil" end
  local t = type(v)
  if issecretvalue and issecretvalue(v) then return "SECRET(" .. t .. ")" end
  if t ~= "number" and t ~= "string" and t ~= "boolean" then return "<" .. t .. ">" end
  local s = tostring(v)
  if #s > 70 then s = s:sub(1, 67) .. "..." end
  return t .. "(" .. s .. ")"
end

local SPELL_ID = 19939

--- One pcall'd call, every return value described. Never raises.
--- The argc ladder avoids unpack() on purpose: this ships to a client whose Lua
--- version is explicitly not assumed.
local function call(label, fn, a1, a2)
  if type(fn) ~= "function" then return label .. " = ABSENT" end
  local argc = select("#", a1, a2)
  local res = { n = 0 }
  local function grab(ok, ...)
    res[1] = ok
    local n = select("#", ...)
    res.n = n
    for i = 1, n do res[i + 1] = select(i, ...) end
  end
  if argc == 0 then grab(pcall(fn))
  elseif argc == 1 then grab(pcall(fn, a1))
  else grab(pcall(fn, a1, a2)) end
  if not res[1] then return label .. " = THREW(" .. describe(res[2]) .. ")" end
  if res.n == 0 then return label .. " = (no value)" end
  local parts = {}
  for i = 2, res.n + 1 do parts[#parts + 1] = describe(res[i]) end
  return label .. " = " .. table.concat(parts, " | ")
end

local function tableFields(t, max)
  local parts, n = {}, 0
  for k, v in pairs(t) do
    n = n + 1
    if n > (max or 12) then parts[#parts + 1] = "..."; break end
    parts[#parts + 1] = tostring(k) .. "=" .. describe(v)
  end
  table.sort(parts)
  if n == 0 then return "{}" end
  return "{" .. table.concat(parts, ", ") .. "}"
end

function P.Run(reason)
  local lines = {}
  local function add(s) lines[#lines + 1] = s end

  add("=== K4 live probe (card t_bf5c0d4f) at " .. tostring(date("%Y-%m-%dT%H:%M:%S"))
    .. " reason=" .. tostring(reason) .. " ===")
  add(call("GetBuildInfo", _G.GetBuildInfo))
  add(call("WOW_PROJECT_ID", function() return WOW_PROJECT_ID end))
  add(call("UnitName", _G.UnitName, "player"))
  add(call("UnitClass", _G.UnitClass, "player"))
  add(call("UnitLevel", _G.UnitLevel, "player"))

  -- 1. THE CLIENT'S OWN ANSWER FOR THE PALADIN'S MEASURED SPELL.
  local cs = rawget(_G, "C_Spell")
  if type(cs) == "table" then
    local okCost, costs = pcall(function() return cs.GetSpellPowerCost and cs.GetSpellPowerCost(SPELL_ID) end)
    add("C_Spell.GetSpellPowerCost(" .. SPELL_ID .. ") ok=" .. tostring(okCost)
      .. " type=" .. type(costs))
    if okCost and type(costs) == "table" then
      add("  #costs=" .. describe(#costs))
      if type(costs[1]) == "table" then add("  cost[1]=" .. tableFields(costs[1])) end
    elseif okCost then
      add("  returned " .. describe(costs))
    else
      add("  threw " .. describe(costs))
    end
    local okInfo, info = pcall(function() return cs.GetSpellInfo and cs.GetSpellInfo(SPELL_ID) end)
    add("C_Spell.GetSpellInfo(" .. SPELL_ID .. ") ok=" .. tostring(okInfo)
      .. " type=" .. type(info))
    if okInfo and type(info) == "table" then
      add("  info.name=" .. describe(info.name) .. " castTime=" .. describe(info.castTime)
        .. " minRange=" .. describe(info.minRange))
    elseif okInfo then
      add("  returned " .. describe(info))
    else
      add("  threw " .. describe(info))
    end
  else
    add("C_Spell = ABSENT")
  end
  add(call("GetSpellInfo(" .. SPELL_ID .. ") [legacy]", _G.GetSpellInfo, SPELL_ID))
  add(call("IsSpellKnown(" .. SPELL_ID .. ")", _G.IsSpellKnown, SPELL_ID))
  add(call("IsPlayerSpell(" .. SPELL_ID .. ")", _G.IsPlayerSpell, SPELL_ID))

  -- 2. WHAT THE INSTALLED PACK READ FOR THIS CHARACTER.
  local CA = rawget(_G, "ChestAdvisor")
  local ARB = rawget(_G, "Arbitration")
  if type(ARB) == "table" and type(ARB.SPELL_RECORDS) == "table" then
    local names = {}
    for i = 1, #ARB.SPELL_RECORDS do
      local r = ARB.SPELL_RECORDS[i]
      names[#names + 1] = tostring(r.name) .. " id=" .. tostring(r.spellID)
        .. " rank=" .. tostring(r.rank) .. " level=" .. tostring(r.level)
        .. " source=" .. tostring(r.source)
    end
    add("Arbitration.SPELL_RECORDS (" .. #ARB.SPELL_RECORDS .. "): "
      .. table.concat(names, " ; "))
  else
    add("Arbitration.SPELL_RECORDS = ABSENT")
  end
  if type(CA) == "table" and type(CA._totals) == "function" then
    CA._totalsCache = nil
    local ok, totals, why = pcall(CA._totals)
    add("ChestAdvisor._totals ok=" .. tostring(ok) .. " type=" .. type(totals)
      .. " why=" .. describe(why))
    if ok and type(totals) == "table" then
      add("  totals.secret=" .. describe(totals.secret)
        .. " class=" .. describe(totals.class)
        .. " level=" .. describe(totals.level)
        .. " pool=" .. describe(totals.pool)
        .. " bonusHealing=" .. describe(totals.bonusHealing))
      local sp = totals.spell
      if type(sp) == "table" then
        add("  totals.spell name=" .. describe(sp.name) .. " id=" .. describe(sp.id)
          .. " rank=" .. describe(sp.rank) .. " cost=" .. describe(sp.cost)
          .. " castTimeMs=" .. describe(sp.castTimeMs))
      else
        add("  totals.spell = " .. describe(sp))
      end
      add("  totals.spellWhy = " .. describe(totals.spellWhy))
    end
    -- The build under test, so the reading says which bytes answered.
    add("ChestAdvisor._spellRecordClass = " .. describe(type(CA._spellRecordClass)))
  else
    add("ChestAdvisor._totals = ABSENT (is MightiePack enabled?)")
  end

  -- 3. PERSIST (the client writes SavedVariables on /reload or logout) and echo.
  K4ProbeDB = K4ProbeDB or {}
  local runs = K4ProbeDB.runs
  if type(runs) ~= "table" then runs = {}; K4ProbeDB.runs = runs end
  table.insert(runs, { at = tostring(date("%Y-%m-%dT%H:%M:%S")), reason = tostring(reason), lines = lines })
  for i = #runs, 6, -1 do runs[i] = nil end   -- newest first, bounded

  for _, l in ipairs(lines) do
    if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99K4|r " .. l) end
  end
  if DEFAULT_CHAT_FRAME then
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99K4|r saved to K4ProbeDB — /reload or log out to write it to disk")
  end
  return lines
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function() pcall(P.Run, "PLAYER_LOGIN") end)

SLASH_K4PROBE1 = "/k4probe"
SlashCmdList.K4PROBE = function(msg) pcall(P.Run, "slash " .. tostring(msg)) end
