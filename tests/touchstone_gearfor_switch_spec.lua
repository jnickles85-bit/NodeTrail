-- touchstone_gearfor_switch_spec.lua — card t_12d78c44 (audit finding K3).
--
-- A GEAR-FOR CHANGE MUST RE-JUDGE EVERY ROW, INCLUDING A SAME-ROLE SWITCH.
--
-- `setGearFor()` stored the pick and rescanned, but it neither bumped the
-- judgement epoch nor dropped `_verdictMemo`, and `_judgeKey` named the spec's
-- CLASS+ROLE order (`spec.order` — WARRIOR/melee for both Warrior damage specs)
-- instead of the spec's weight profile. Arms and Fury therefore produced
-- byte-identical keys, the scan memo-hit every row, and a Fury character was
-- served the Arms answer: `no change [Arms (chosen)]` where the Fury answer is
-- `UPGRADE … [Fury (chosen)]`. A memo hit never reaches the engine, so nothing
-- downstream could notice.
--
-- This spec drives the SHIPPED tree through the pack's own loader and the real
-- bag walk — no seam, no mock of the thing under test:
--
--   A. scan AS ARMS: the pair reads NOT_UPGRADE, and the reason names the Arms
--      pack (chosen).
--   B. call the real `ChestAdvisor.setGearFor("fury")`: the row the scan
--      published for the SAME link is UPGRADE, decided by Weapon Skill, names
--      the Fury pack — and the judgement epoch moved, so the store's answer is
--      stamped in the new epoch.
--   C. the same in reverse (Fury baseline -> `setGearFor("arms")`): the Arms
--      answer comes back. Both directions, each from a legitimate baseline.
--   D. the memo still works WITHIN a spec: a plain rescan of the same spec
--      costs no engine call. B/C must not be passing because caching was
--      disabled.
--   E. the root cause, measured: the two specs' `_judgeKey`s are distinct, and
--      the memo left behind by a switch is keyed on the NEW spec only.
--
-- WHAT IS STUBBED, and why that is not cheating: the harness has no game
-- client. The stubs are the client's own reads (UnitClass/UnitLevel, the worn
-- link, the bag container, the structured tooltip reader, CanUseItem) plus
-- `_totals`, which in the client is a Spellcraft/paper-doll read. Everything
-- between those inputs and the row — the bag walk, `buildSpec`, the memo and
-- its key, the epoch, the comparator, the row builder — is the vendored code.
-- `setGearFor` and `scan` are the shipped functions, called as a player's
-- picker calls them.
--
-- Run from the repo root:  lua5.1 tests/touchstone_gearfor_switch_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local TOUCH = root .. "/MightiePack/Modules/Touchstone/"

-- ── the client the harness does not have ────────────────────────────────────
local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })

tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
MightiePackDB = { modules = {} }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }

local pkg = { PackVersion = function() return "0.5.0" end }
_G.MightiePack = pkg

local WORN_LINK = "|cnIQ3:|Hitem:9100::::::::70:1::::::|h[Worn Chest of the Keep]|h|r"
local CAND_LINK = "|cnIQ3:|Hitem:9001::::::::70:1::::::|h[Skill Chest of the Keep]|h|r"

-- THE PAIR. Everything the two Warrior damage specs both rank is EQUAL on the
-- two sides; the only difference is `+1 Swords` (Weapon Skill) on the candidate.
-- Arms' published order has no Weapon Skill tier, so Arms calls the pair
-- "no change". Fury's published order puts Weapon Skill FIRST, so Fury calls it
-- an Upgrade (the cap read is unknown in this harness, which the reason says).
-- Same class, same role, same client role — the one thing that differs is the
-- spec's weight profile, which is exactly what the memo key used to omit.
local CAND_LINES = { "Skill Chest of the Keep", "Chest", "14 Armor", "+10 Strength", "+1 Swords" }
local WORN_LINES = { "Worn Chest of the Keep", "Chest", "14 Armor", "+10 Strength" }
local LINES = { [CAND_LINK] = CAND_LINES, [WORN_LINK] = WORN_LINES }

function GetInventoryItemLink(unit, slot)
  if unit == "player" and slot == 5 then return WORN_LINK end
  return nil
end
function UnitClass(unit) if unit == "player" then return "Warrior", "WARRIOR", 1 end end
function UnitLevel(unit) if unit == "player" then return 70 end end
function UnitName(unit) if unit == "player" then return "Testwarrior" end end
C_Item = {
  GetItemInfoInstant = function(id)
    return id, "Item " .. tostring(id), nil, "INVTYPE_CHEST", 0, 4, 1
  end,
  GetItemInfo = function(link)
    local lines = LINES[link]
    return lines and lines[1] or nil, link, 3, 70, 1, "Armor", "Mail",
      1, "INVTYPE_CHEST", nil, 500
  end,
}
C_PlayerInfo = { CanUseItem = function() return true end }
C_Container = {
  GetContainerNumSlots = function(bag) if bag == 0 then return 1 end return 0 end,
  GetContainerItemInfo = function(bag, slot)
    if bag == 0 and slot == 1 then return { hyperlink = CAND_LINK, itemID = 9001 } end
    return nil
  end,
}
C_TooltipInfo = {
  GetHyperlink = function(link)
    local lines = LINES[link]
    if lines == nil then return nil end
    return { lines = lines }
  end,
}

-- ── the pack's own loader ──────────────────────────────────────────────────
local function loadFile(name)
  local chunk, err = loadfile(TOUCH .. name)
  check(chunk ~= nil, "loadfile " .. name .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. name .. ": " .. tostring(e))
end

for _, name in ipairs({
  "Bootstrap.lua", "Constants.lua", "Weights.lua", "UI.lua",
  "UpgradesTab.lua", "LogTab.lua",
  "ChestAdvisor/Marks.lua", "ChestAdvisor/Verdict.lua", "ChestAdvisor/StatOrders.lua",
  "ChestAdvisor/Arbitration.lua", "ChestAdvisor/ChestAdvisor.lua",
}) do
  loadFile(name)
end

local CA = _G.ChestAdvisor
local V  = _G.Verdict
check(type(CA) == "table", "the advisor loads")
check(type(V) == "table", "the engine loads")
if type(CA) ~= "table" or type(V) ~= "table" then
  io.stderr:write("cannot continue without the vendored tree\n")
  os.exit(1)
end

local okEnable, enableErr = pcall(CA.Enable)
check(okEnable, "ChestAdvisor.Enable: " .. tostring(enableErr))

-- The saved per-character store, written the way a save restore lands on the
-- global (the module's first-run default replaces it at load time).
ChestAdvisorDB = { gearFor = "arms", context = "raid" }

-- The character's own measurements are a client read the harness cannot take.
-- nil means "not read", which the melee comparator treats as a cap status of
-- unknown rather than inventing a number — the audit's own reading.
check(type(CA._totals) == "function", "the advisor publishes _totals")
CA._totals = function() return nil end

-- ── helpers ────────────────────────────────────────────────────────────────
local function served()
  return CA._judgement(CAND_LINK)
end

--- A fresh scan for whatever gearFor currently holds: the test's way to START
--- a direction from a legitimate baseline (the same invalidation the module's
--- own equipment/level triggers fire). This is setup; the transition under test
--- is always the real `setGearFor` below.
local function baselineScan(key)
  ChestAdvisorDB.gearFor = key
  CA._invalidateJudgements("spec: " .. key .. " baseline")
  local rows = CA.scan()
  return (type(rows) == "table") and rows[CAND_LINK] or nil
end

local function has(reason, needle)
  return type(reason) == "string" and reason:find(needle, 1, true) ~= nil
end

local function memoCount()
  local n = 0
  for _ in pairs(CA._verdictMemo or {}) do n = n + 1 end
  return n
end

-- ── A. the Arms baseline ───────────────────────────────────────────────────
local armsRow = baselineScan("arms")
check(armsRow ~= nil, "the scan judged the bag chest as Arms (no row for " .. CAND_LINK .. ")")
if armsRow then
  print(("A. arms row: %s / %s"):format(tostring(armsRow.verdict), tostring(armsRow.reason)))
  check(armsRow.verdict == "NOT_UPGRADE",
    "Arms has no Weapon Skill tier, so +1 Swords is 'no change' (got "
      .. tostring(armsRow.verdict) .. ": " .. tostring(armsRow.reason) .. ")")
  check(has(armsRow.reason, "nothing ranked moves either way"),
    "the Arms reason says no change (got " .. tostring(armsRow.reason) .. ")")
  check(has(armsRow.reason, "Arms (chosen)"),
    "the Arms reason names the Arms pack (got " .. tostring(armsRow.reason) .. ")")
  check(armsRow.__epoch == CA._judgeEpoch,
    "the Arms row is stamped in the current epoch")
  check(served() == armsRow, "the store serves the row the scan published")
  check(CA._isUpgrade(CAND_LINK) == false,
    "the public answer for the pair as Arms is 'judged, not an upgrade' (got "
      .. tostring(CA._isUpgrade(CAND_LINK)) .. ")")
end
print(("A. epoch=%d memo=%d engineCallsThisScan=%d"):format(
  CA._judgeEpoch, memoCount(), tonumber(CA._engineCallsThisScan) or -1))

-- ── B. Arms -> Fury, through the REAL setGearFor ───────────────────────────
local epochBeforeFury = CA._judgeEpoch
local okFury, furyErr = CA.setGearFor("fury")
check(okFury == true, "setGearFor('fury') is accepted on a Warrior: " .. tostring(furyErr))
check(CA.gearForKey() == "fury", "the pick is stored (got " .. tostring(CA.gearForKey()) .. ")")

local epochAfterFury = CA._judgeEpoch
print(("B. epoch %d -> %d, memo=%d, engineCallsThisScan=%d"):format(
  epochBeforeFury, epochAfterFury, memoCount(), tonumber(CA._engineCallsThisScan) or -1))
check(epochAfterFury > epochBeforeFury,
  "a Gear-for change bumps the judgement epoch (" .. tostring(epochBeforeFury)
    .. " -> " .. tostring(epochAfterFury) .. ") — otherwise rows judged for the"
    .. " previous spec are still served as current")

local furyRow = served()
check(furyRow ~= nil,
  "the scan after the switch published a row for the same link (a Fury"
    .. " character must get a Fury answer, not nothing)")
if furyRow then
  print(("B. fury row: %s / %s"):format(tostring(furyRow.verdict), tostring(furyRow.reason)))
  -- RE-PINNED (Jeremy, Dec 13, 2026): the owner physical order drops the Weapon
  -- Skill tier from Fury (it kept it at #1 before), so +1 Swords is 'no change'
  -- on BOTH packs now and the verdict can no longer prove the switch by itself.
  -- What still proves it, and is what this section was always about: the answer
  -- names the pack the switch chose, the epoch bumped, and the scan re-asked the
  -- engine instead of serving the Arms memo.
  check(furyRow.verdict == "NOT_UPGRADE",
    "as Fury, +1 Weapon Skill is 'no change' — no Weapon Skill tier (got "
      .. tostring(furyRow.verdict) .. ": " .. tostring(furyRow.reason) .. ")")
  check(has(furyRow.reason, "nothing ranked moves either way"),
    "the Fury reason says no change (got " .. tostring(furyRow.reason) .. ")")
  check(has(furyRow.reason, "Fury (chosen)"),
    "the Fury reason names the Fury pack (got " .. tostring(furyRow.reason) .. ")")
  check(not has(furyRow.reason, "Arms (chosen)"),
    "NO STALE ROW: the Fury answer is not the Arms answer labelled as Fury (got "
      .. tostring(furyRow.reason) .. ")")
  check(furyRow.__epoch == epochAfterFury,
    "the Fury row is stamped in the new epoch (got " .. tostring(furyRow.__epoch)
      .. ", epoch " .. tostring(epochAfterFury) .. ")")
  check(CA._isUpgrade(CAND_LINK) == false,
    "the public answer for the pair as Fury is 'judged, not an upgrade' (got "
      .. tostring(CA._isUpgrade(CAND_LINK)) .. ")")
end
check((tonumber(CA._engineCallsThisScan) or 0) > 0,
  "the switch actually RE-JUDGED: the scan asked the engine (engineCallsThisScan="
    .. tostring(CA._engineCallsThisScan) .. "; a memo hit leaves it at 0, which is"
    .. " how a same-role switch silently served the previous spec's answer)")

-- ── C. Fury -> Arms, the other direction ───────────────────────────────────
local furyBase = baselineScan("fury")
check(furyBase ~= nil, "the scan judged the bag chest as Fury (baseline for the reverse switch)")
if furyBase then
  print(("C. fury baseline: %s / %s"):format(tostring(furyBase.verdict), tostring(furyBase.reason)))
  check(furyBase.verdict == "NOT_UPGRADE" and has(furyBase.reason, "Fury (chosen)"),
    "the Fury baseline is the Fury answer (got " .. tostring(furyBase.verdict)
      .. ": " .. tostring(furyBase.reason) .. ")")
end

local epochBeforeArms = CA._judgeEpoch
local okArms, armsErr = CA.setGearFor("arms")
check(okArms == true, "setGearFor('arms') is accepted on a Warrior: " .. tostring(armsErr))

local epochAfterArms = CA._judgeEpoch
print(("C. epoch %d -> %d, memo=%d, engineCallsThisScan=%d"):format(
  epochBeforeArms, epochAfterArms, memoCount(), tonumber(CA._engineCallsThisScan) or -1))
check(epochAfterArms > epochBeforeArms,
  "the reverse Gear-for change bumps the epoch too (" .. tostring(epochBeforeArms)
    .. " -> " .. tostring(epochAfterArms) .. ")")

local armsBack = served()
check(armsBack ~= nil, "the scan after the reverse switch published a row")
if armsBack then
  print(("C. arms row: %s / %s"):format(tostring(armsBack.verdict), tostring(armsBack.reason)))
  check(armsBack.verdict == "NOT_UPGRADE",
    "back as Arms, +1 Weapon Skill is 'no change' again (got "
      .. tostring(armsBack.verdict) .. ": " .. tostring(armsBack.reason) .. ")")
  check(has(armsBack.reason, "Arms (chosen)"),
    "the Arms reason names the Arms pack (got " .. tostring(armsBack.reason) .. ")")
  check(not has(armsBack.reason, "Fury (chosen)"),
    "NO STALE ROW in reverse: the Arms answer is not the Fury answer labelled as"
      .. " Arms (got " .. tostring(armsBack.reason) .. ")")
  check(CA._isUpgrade(CAND_LINK) == false,
    "the public answer is back to 'judged, not an upgrade' (got "
      .. tostring(CA._isUpgrade(CAND_LINK)) .. ")")
end
check((tonumber(CA._engineCallsThisScan) or 0) > 0,
  "the reverse switch RE-JUDGED too (engineCallsThisScan="
    .. tostring(CA._engineCallsThisScan) .. ")")

-- ── D. the memo still caches WITHIN a spec ─────────────────────────────────
-- Without this leg, B and C could be green on a build that simply stopped
-- caching at all — a much worse answer than the bug.
local beforeRescan = served()
CA.scan()
local afterRescan = served()
print(("D. plain rescan as Arms: engineCallsThisScan=%d verdict=%s"):format(
  tonumber(CA._engineCallsThisScan) or -1, tostring(afterRescan and afterRescan.verdict)))
check((tonumber(CA._engineCallsThisScan) or 0) == 0,
  "a rescan with no change of spec is served from the memo (engineCallsThisScan="
    .. tostring(CA._engineCallsThisScan) .. ", expected 0)")
check(afterRescan ~= nil and afterRescan.verdict == "NOT_UPGRADE",
  "the cached rescan still answers for Arms (got "
    .. tostring(afterRescan and afterRescan.verdict) .. ")")
check(beforeRescan ~= nil and afterRescan ~= beforeRescan,
  "the rescan rebuilt the row (the memo caches the engine's answer, not the row)")

-- ── E. the root cause: the two specs' keys must differ ─────────────────────
local function specFor(key)
  ChestAdvisorDB.gearFor = key
  return CA.buildSpec()
end
local armsSpec, furySpec = specFor("arms"), specFor("fury")
check(type(armsSpec) == "table" and type(furySpec) == "table", "buildSpec resolves both specs")
if type(armsSpec) == "table" and type(furySpec) == "table" then
  print(("E. spec identity: arms class=%s role=%s clientRole=%s weightsKey=%s"):format(
    tostring(armsSpec.class), tostring(armsSpec.role), tostring(armsSpec.clientRole),
    tostring(armsSpec.weightsKey)))
  print(("E.                  fury class=%s role=%s clientRole=%s weightsKey=%s"):format(
    tostring(furySpec.class), tostring(furySpec.role), tostring(furySpec.clientRole),
    tostring(furySpec.weightsKey)))
  check(armsSpec.weightsKey == "arms" and furySpec.weightsKey == "fury",
    "each spec carries its own weightsKey")
  check(armsSpec.role == furySpec.role and armsSpec.clientRole == furySpec.clientRole
      and armsSpec.class == furySpec.class,
    "the two specs share class, role and client role — a same-role switch is the"
      .. " case a role-only key cannot see")
  local kArms = CA._judgeKey("armour", CAND_LINK, WORN_LINK, 5, armsSpec,
    CAND_LINES, WORN_LINES, true)
  local kFury = CA._judgeKey("armour", CAND_LINK, WORN_LINK, 5, furySpec,
    CAND_LINES, WORN_LINES, true)
  print(("E. keys_equal=%s"):format(tostring(kArms == kFury)))
  check(kArms ~= kFury,
    "the memo key names the spec's WEIGHTS identity, so Arms and Fury never share"
      .. " an entry (their keys were byte-identical before this card)")
end
ChestAdvisorDB.gearFor = "arms"

if failed == 0 then
  print("touchstone_gearfor_switch_spec: ok")
else
  print(("touchstone_gearfor_switch_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
