-- The PR #22 secret-values guard must be present in the shipped Verdict.lua.
-- CI cannot clone the private StatForge source, so this is a file-level check
-- that the playerHitPercent path still refuses secret numbers.

local function read(path)
  local f, err = io.open(path, "r")
  assert(f, "could not open " .. path .. ": " .. tostring(err))
  local t = f:read("*a")
  f:close()
  return t
end

local function check(cond, msg)
  if not cond then
    io.stderr:write("FAIL " .. msg .. "\n")
    os.exit(1)
  end
end

local path = "MightiePack/Modules/Touchstone/ChestAdvisor/Verdict.lua"
local text = read(path)
local start = text:find("function Verdict.playerHitPercent", 1, true)
check(start ~= nil, path .. " defines Verdict.playerHitPercent")
local nxt = text:find("\nfunction ", start + 1, true)
local body = text:sub(start, nxt and (nxt - 1) or #text)
local preface = text:sub(math.max(1, start - 2500), start - 1)

check(preface:find("local function isSecretNumber", 1, true) ~= nil,
  "isSecretNumber helper sits above playerHitPercent")
check(preface:find("issecretvalue", 1, true) ~= nil,
  "isSecretNumber calls issecretvalue")
check(preface:find("local function pcallNumber", 1, true) ~= nil,
  "pcallNumber helper sits above playerHitPercent")
check(body:find("pcallNumber(GetHitModifier)", 1, true) ~= nil,
  "melee branch reads GetHitModifier through pcallNumber")
check(body:find("pcallNumber(GetSpellHitModifier)", 1, true) ~= nil,
  "spell branch reads GetSpellHitModifier through pcallNumber")
check(body:find("if bSec or mSec then return nil end", 1, true) ~= nil,
  "playerHitPercent refuses the sum when either half is secret")

-- Combat defer lives in ChestAdvisor.scan
local ca = read("MightiePack/Modules/Touchstone/ChestAdvisor/ChestAdvisor.lua")
check(ca:find("UnitAffectingCombat", 1, true) ~= nil,
  "ChestAdvisor.scan still consults UnitAffectingCombat")
check(ca:find("InCombatLockdown", 1, true) ~= nil,
  "ChestAdvisor.scan still consults InCombatLockdown")

-- Batch 4 PR 2 (B4-15, B4-17, B4-19): secret-screening checks across Touchstone.
check(ca:find("issecretvalue(canUseV)", 1, true) == nil,
  "ChestAdvisor.lua has no bare issecretvalue(canUseV) call")
check(ca:find("safeIsSecret(lt)", 1, true) ~= nil and ca:find("safeIsSecret(rt)", 1, true) ~= nil,
  "ChestAdvisor.lua TooltipLines screens left and right text")
check(ca:find("if totalsCombatNow() then", 1, true) ~= nil,
  "ChestAdvisor.lua toast combat hold uses totalsCombatNow()")
check(ca:find("if safeIsSecret(name) then", 1, true) ~= nil,
  "ChestAdvisor.lua readTotals screens UnitBuff names")

local ut = read("MightiePack/Modules/Touchstone/UpgradesTab.lua")
local idPos = ut:find("local function itemIdentity", 1, true)
local secPos = ut:find("local function safeIsSecret", 1, true)
check(secPos ~= nil and idPos ~= nil and secPos < idPos,
  "UpgradesTab.lua hoists safeIsSecret above itemIdentity")
check(ut:find("not safeIsSecret(r[2])", 1, true) ~= nil
  and ut:find("not safeIsSecret(r[4])", 1, true) ~= nil,
  "UpgradesTab.lua itemIdentity screens r[2] and r[4]")
check(ut:find("not okCur or safeIsSecret(has) or has ~= false", 1, true) ~= nil,
  "UpgradesTab.lua equipRow fails closed on pre-pickup CursorHasItem()")
check(ut:find("not okCur or safeIsSecret(has) or has ~= true", 1, true) ~= nil,
  "UpgradesTab.lua equipRow verifies CursorHasItem() == true after pickup")

local lt = read("MightiePack/Modules/Touchstone/LogTab.lua")
check(lt:find("if isSec(link) then", 1, true) ~= nil
  and lt:find("not isSec(n)", 1, true) ~= nil,
  "LogTab.lua itemName screens link and GetItemInfo name")

local cs = read("MightiePack/Modules/Touchstone/Constants.lua")
check(cs:find("rawget(_G, \"issecretvalue\")", 1, true) ~= nil,
  "Constants.lua SF.CharKey screens probe values for secrets")

print("ok")
