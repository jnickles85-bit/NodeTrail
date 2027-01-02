-- upgrades_equip_button_spec.lua — card t_d580ef0c.
--
-- WHAT THIS PINS. The Upgrades tab's per-row Equip button: one click equips
-- the row's bag item into the slot its verdict was judged against.
--
-- The destination is the advisor's own record of the slot the judgement used
-- (`equipSlot`, written by the real scan):
--   * an EMPTY finger pair (11 worn, 12 empty) equips into 12 — never into 11,
--     which would swap the worn ring out and leave the empty finger empty;
--   * a pair with BOTH fingers worn, where the fold's winning opponent was the
--     slot-12 ring, equips into 12;
--   * the weapon rows target their own slots: main hand 16, off hand 17,
--     ranged 18;
--   * a BANK row keeps its verdict and its row, its button is disabled with a
--     visible reason, and it never equips;
--   * in COMBAT the button is disabled, a click refuses cleanly, makes no
--     client call and raises no error;
--   * a row whose verdict is not an Upgrade carries no button at all.
--
-- WHAT IT DRIVES. The real advisor scan (ChestAdvisor.scan through the real
-- container / item / tooltip stubs), the real window (SF.ShowMain("upgrades")
-- -> UpgradesTab buildRows / buildRow / layout), and the real equip path: the
-- button's own OnClick handler fires the tab's equip function, which calls the
-- client's pickup surface. The only thing stubbed is the client itself — the
-- two equip calls are recorded, which is how the destination slot is read.
--
-- Run from the repo root:  lua5.1 tests/upgrades_equip_button_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    print("FAIL: " .. msg)
  end
end
local function eq(a, b, msg)
  check(a == b, ("%s (got %s, want %s)"):format(msg, tostring(a), tostring(b)))
end

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })

local TOUCH = root .. "/MightiePack/Modules/Touchstone/"

tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
MightiePackDB = { modules = {} }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
ChestAdvisorDB = { gearFor = "combat", context = "leveling" }

local pkg = { PackVersion = function() return "0.5.0" end }
_G.MightiePack = pkg

local COMBAT = false
InCombatLockdown = function() return COMBAT end
UnitAffectingCombat = function() return COMBAT end
TooltipDataProcessor = { AddTooltipPostCall = function() end }
Enum = { TooltipDataType = { Item = 0 } }
CreateColor = function(r, g, b) return { GetRGB = function() return r, g, b end } end

local function link(id, name)
  return ("|cnIQ3:|Hitem:%d::::::::70:1::::::|h[%s]|h|r"):format(id, name)
end

-- ── the items ────────────────────────────────────────────────────────────────
local R_STRONG  = link(9701, "Band of the Tiger")     -- +20 Agility, worn finger 0
local R_WEAK    = link(9702, "Cracked Band")          -- +3 Agility, worn finger 1
local R_CAND    = link(9703, "Ring of the Bear")      -- +8 Agility, the bag candidate
local R_STRONG2 = link(9704, "Band of the Boar")      -- +18 Agility, second strong ring
local R_WORSE   = link(9705, "Chipped Band")          -- +1 Agility, a refused candidate
local MH_WORN   = link(9710, "Warlord's Sword")       -- 24.0 dps main hand
local MH_CAND   = link(9711, "Keen Main-Hand Blade")  -- 30.0 dps main hand
local OH_WORN   = link(9712, "Worn Shiv")             -- 6.0 dps off hand
local OH_CAND   = link(9713, "Off Hand Dagger")       -- 14.0 dps off hand
local RW_WORN   = link(9714, "Old Bow")               -- 12.0 dps ranged
local RW_CAND   = link(9715, "Hunter's Bow")          -- 22.0 dps ranged
local BANK_RING = link(9716, "Gem Set Band")          -- +9 Agility, in the bank

local LINES = {
  [R_STRONG]  = { "Band of the Tiger", "Finger", "+20 Agility", "Item Level 40" },
  [R_WEAK]    = { "Cracked Band", "Finger", "+3 Agility", "Item Level 30" },
  [R_CAND]    = { "Ring of the Bear", "Finger", "+8 Agility", "Item Level 40" },
  [R_STRONG2] = { "Band of the Boar", "Finger", "+18 Agility", "Item Level 40" },
  [R_WORSE]   = { "Chipped Band", "Finger", "+1 Agility", "Item Level 20" },
  [MH_WORN]   = { "Warlord's Sword", "Main Hand  Sword", "40 - 56 Damage  Speed 2.00", "(24.0 damage per second)", "Durability 65 / 65" },
  [MH_CAND]   = { "Keen Main-Hand Blade", "Main Hand  Sword", "50 - 70 Damage  Speed 2.00", "(30.0 damage per second)", "Durability 65 / 65" },
  [OH_WORN]   = { "Worn Shiv", "Off Hand  Dagger", "10 - 14 Damage  Speed 2.00", "(6.0 damage per second)", "Durability 40 / 40" },
  [OH_CAND]   = { "Off Hand Dagger", "Off Hand  Dagger", "24 - 32 Damage  Speed 2.00", "(14.0 damage per second)", "Durability 55 / 55" },
  [RW_WORN]   = { "Old Bow", "Ranged  Bow", "20 - 30 Damage  Speed 2.00", "(12.0 damage per second)", "Durability 40 / 40" },
  [RW_CAND]   = { "Hunter's Bow", "Ranged  Bow", "36 - 50 Damage  Speed 2.00", "(22.0 damage per second)", "Durability 55 / 55" },
  [BANK_RING] = { "Gem Set Band", "Finger", "+9 Agility", "Item Level 40" },
}
local TOKEN = {
  [9701] = "INVTYPE_FINGER", [9702] = "INVTYPE_FINGER", [9703] = "INVTYPE_FINGER",
  [9704] = "INVTYPE_FINGER", [9705] = "INVTYPE_FINGER", [9716] = "INVTYPE_FINGER",
  [9710] = "INVTYPE_WEAPONMAINHAND", [9711] = "INVTYPE_WEAPONMAINHAND",
  [9712] = "INVTYPE_WEAPONOFFHAND", [9713] = "INVTYPE_WEAPONOFFHAND",
  [9714] = "INVTYPE_RANGED", [9715] = "INVTYPE_RANGED",
}

local WORN, WORN_IDS = {}, {}
function GetInventoryItemLink(unit, slot)
  if unit == "player" then return WORN[slot] end
  return nil
end
function GetInventoryItemID(unit, slot)
  if unit == "player" then return WORN_IDS[slot] end
  return nil
end
function UnitClass(unit) if unit == "player" then return "Rogue", "ROGUE", 4 end end
function UnitLevel(unit) if unit == "player" then return 40 end end
function UnitName(unit) if unit == "player" then return "Testrogue" end end
C_Item = {
  GetItemInfoInstant = function(id)
    return id, "Item " .. tostring(id), nil, TOKEN[id] or "INVTYPE_FINGER", 0, 14, 4
  end,
  GetItemInfo = function(l)
    local lines = LINES[l]
    local id = l and tonumber(l:match("item:(%d+)")) or nil
    return lines and lines[1] or nil, l, 3, 70, 1, "Armor", "Misc",
      1, (id and TOKEN[id]) or "INVTYPE_FINGER", nil, 500
  end,
}
C_PlayerInfo = { CanUseItem = function() return true end }

-- ── the containers, and the client's equip surface (the one thing stubbed) ───
local BAGS = { [0] = {}, [-1] = {} }
local EQUIP_LOG = {}
local function resetEquipLog() EQUIP_LOG = {} end

C_Container = {
  GetContainerNumSlots = function(bag) return #(BAGS[bag] or {}) end,
  GetContainerItemInfo = function(bag, slot) return (BAGS[bag] or {})[slot] end,
  -- The client's slot-targeted equip, step one: the bag item onto the cursor.
  PickupContainerItem = function(bag, slot)
    EQUIP_LOG[#EQUIP_LOG + 1] = { api = "C_Container.PickupContainerItem", bag = bag, slot = slot }
  end,
}
-- Step two: the equipment slot click that swaps the cursor item into THAT slot.
function PickupInventoryItem(invSlot)
  EQUIP_LOG[#EQUIP_LOG + 1] = { api = "PickupInventoryItem", slot = invSlot }
end
C_TooltipInfo = {
  GetHyperlink = function(l)
    local lines = LINES[l]
    if lines == nil then return nil end
    return { lines = lines }
  end,
}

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
  "ChestAdvisor/Arbitration.lua", "ChestAdvisor/ChestAdvisor.lua", "GearAPI.lua",
}) do loadFile(name) end

local CA = _G.ChestAdvisor
local SF = _G.StatForge
check(type(CA) == "table", "the advisor loads")
check(type(SF) == "table", "the tab module loads")
if type(CA) ~= "table" or type(SF) ~= "table" then
  io.stderr:write("cannot continue without the vendored tree\n")
  os.exit(1)
end
check(pcall(CA.Enable), "ChestAdvisor.Enable")
ChestAdvisorDB.gearFor = "combat"
ChestAdvisorDB.context = "leveling"
local TOTALS = {
  stats = { Strength = 90, Agility = 130, Stamina = 95,
    Intellect = 40, Spirit = 45, Armor = 900, AttackPower = 220 },
}
CA._totals = function() local t = {} for k, v in pairs(TOTALS) do t[k] = v end return t end

for i = 1, 8 do _G["Bag0Slot" .. i] = CreateFrame("Button", "Bag0Slot" .. i) end

-- One world: the worn gear, what sits in the backpack and in the bank, then
-- the real scan and a real window render.
local function world(opt)
  WORN, WORN_IDS = {}, {}
  for s, l in pairs(opt.worn or {}) do
    WORN[s] = l
    WORN_IDS[s] = tonumber(l:match("item:(%d+)"))
  end
  BAGS[0] = {}
  for i, it in ipairs(opt.bag or {}) do
    BAGS[0][i] = { hyperlink = it.link, itemID = it.id }
  end
  BAGS[-1] = {}
  for i, it in ipairs(opt.bank or {}) do
    BAGS[-1][i] = { hyperlink = it.link, itemID = it.id }
  end
  if opt.bankShown then
    _G.BankFrame = CreateFrame("Frame", "BankFrame")
    _G.BankFrame.IsShown = function() return true end
  else
    _G.BankFrame = nil
  end
  COMBAT = opt.combat and true or false
  resetEquipLog()
  CA._invalidateJudgements("equip button spec")
  local verdicts = CA.scan()
  SF.ShowMain("upgrades")
  return verdicts or {}
end

-- The pooled row that is showing this item name (the layout binds by name).
local function pooledRowNamed(name)
  for i = 1, 12 do
    local row = _G["TouchstoneUpgradeRow" .. i]
    if type(row) == "table" and type(row.itemName) == "table"
      and row.itemName:GetText() == name then
      return row
    end
  end
  return nil
end

-- One click on a row's Equip button, through the button's own OnClick handler.
local function clickEquip(row)
  resetEquipLog()
  C.lastScriptError = nil
  C.FireScript(row.equip, "OnClick")
  return EQUIP_LOG
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- A. THE EMPTY PAIR: slot 11 worn, slot 12 EMPTY. The verdict reads UPGRADE via
--    "no finger equipped"; the destination is the EMPTY member, 12 — slot 11
--    belongs to the worn ring and must not be swapped out.
-- ═══════════════════════════════════════════════════════════════════════════════
print("== A. empty finger pair (11 worn, 12 empty)")
local verdicts = world({ worn = { [11] = R_STRONG }, bag = { { link = R_CAND, id = 9703 } } })
local rec = verdicts[R_CAND]
check(type(rec) == "table" and rec.verdict == "UPGRADE",
  "A: the empty-pair ring is an UPGRADE (got " .. tostring(type(rec) == "table" and rec.verdict or rec) .. ")")
eq(rec and rec.wornLink, nil, "A: the empty-pair verdict names no opponent")
eq(rec and rec.invSlot, 11, "A: the record's invSlot is still the pair's first member")
eq(rec and rec.equipSlot, 12, "A: the advisor records the EMPTY member (12) as the judged slot")

local rowA = pooledRowNamed("Ring of the Bear")
check(rowA ~= nil, "A: the row was built and bound")
check(type(rowA) == "table" and type(rowA.equip) == "table",
  "A: the row carries an Equip button")
if type(rowA) == "table" and type(rowA.equip) == "table" then
  check(rowA.equip:IsShown(), "A: the button is shown on an Upgrade row")
  check(rowA.equip:IsEnabled(), "A: the button is enabled outside combat and bags")
  check(rowA.equip:IsMouseEnabled(), "A: the button takes a click (mouse enabled)")
  check(C.Drawn(rowA.equip), "A: the button is drawn (it has a real rect)")
  check(C.Drawn(rowA.equipLabel), "A: the button's label is drawn")
  eq(rowA.equipLabel:GetText(), "Equip", "A: the button says Equip")
  check(type(rowA.equipNote) == "table" and not rowA.equipNote:IsShown(),
    "A: no reason line shows on a row that can equip")
  -- The button sits in the right-hand column, under the slot word.
  local equipRect, changeRect = C.Rect(rowA.equip), C.Rect(rowA.change)
  check(equipRect.top <= changeRect.bottom + 0.01,
    ("A: the button hangs under the slot word (button top %.1f, slot word bottom %.1f)")
      :format(equipRect.top, changeRect.bottom))
  check(math.abs(equipRect.right - changeRect.right) < 0.01,
    ("A: the button is right-aligned in the slot column (button right %.1f, slot word right %.1f)")
      :format(equipRect.right, changeRect.right))
  -- The click lands on the button, not on the row underneath it.
  local bx, by = C.Centre(rowA.equip)
  check(C.MouseOwnerAt(bx, by) == rowA.equip,
    "A: the topmost mouse-enabled frame at the button's centre IS the Equip button")

  local log = clickEquip(rowA)
  eq(#log, 2, "A: one click makes exactly two client calls (pickup, then the slot) — no partial chain")
  eq(log[1] and log[1].api, "C_Container.PickupContainerItem", "A: step one is the bag pickup")
  eq(log[1] and log[1].bag, 0, "A: the pickup names the backpack")
  eq(log[1] and log[1].slot, 1, "A: the pickup names the bag slot the verdict recorded")
  eq(log[2] and log[2].api, "PickupInventoryItem", "A: step two is the slot click")
  eq(log[2] and log[2].slot, 12, "A: the empty member (12) is the destination — never the worn 11")
  local last = SF.UpgradesTabLastEquip()
  check(type(last) == "table" and last.ok == true, "A: the attempt is recorded as made")
  eq(last and last.dest, 12, "A: the recorded destination is 12")
  check(type(last) == "table" and type(last.api) == "string"
    and last.api:find("PickupContainerItem", 1, true) ~= nil
    and last.api:find("PickupInventoryItem", 1, true) ~= nil,
    "A: the recorded API names both calls (" .. tostring(last and last.api) .. ")")
  check(C.lastScriptError == nil, "A: the click raised no error (" .. tostring(C.lastScriptError) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- B. THE PAIR WITH BOTH: slot 11 holds a strong ring, slot 12 a weak one. The
--    two-opponent fold judges the candidate against each and keeps the better
--    verdict — the slot-12 judgement — so the destination is 12.
-- ═══════════════════════════════════════════════════════════════════════════════
print("== B. pair with both fingers worn (the fold names the slot-12 opponent)")
verdicts = world({ worn = { [11] = R_STRONG, [12] = R_WEAK }, bag = { { link = R_CAND, id = 9703 } } })
rec = verdicts[R_CAND]
check(type(rec) == "table" and rec.verdict == "UPGRADE",
  "B: the ring is an UPGRADE against the weaker finger (got " .. tostring(type(rec) == "table" and rec.verdict or rec) .. ")")
eq(rec and rec.wornLink, R_WEAK, "B: the verdict named the slot-12 ring as its opponent")
eq(rec and rec.invSlot, 11, "B: invSlot is still the pair's first member (the trap)")
eq(rec and rec.equipSlot, 12, "B: the advisor records the slot of the named opponent (12)")

local rowB = pooledRowNamed("Ring of the Bear")
check(rowB ~= nil and type(rowB.equip) == "table", "B: the row carries an Equip button")
if rowB ~= nil and type(rowB.equip) == "table" then
  local logB = clickEquip(rowB)
  eq(#logB, 2, "B: one click, two client calls")
  eq(logB[2] and logB[2].slot, 12, "B: the destination is the slot-12 opponent, not invSlot (11)")
  eq(SF.UpgradesTabLastEquip() and SF.UpgradesTabLastEquip().dest, 12,
    "B: the recorded destination is 12")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- C. WEAPON ROWS: main hand 16, off hand 17, ranged 18 — each its own slot.
-- ═══════════════════════════════════════════════════════════════════════════════
print("== C1. main-hand weapon row")
verdicts = world({ worn = { [16] = MH_WORN }, bag = { { link = MH_CAND, id = 9711 } } })
rec = verdicts[MH_CAND]
check(type(rec) == "table" and rec.verdict == "UPGRADE",
  "C1: the main-hand weapon is an UPGRADE (got " .. tostring(type(rec) == "table" and rec.verdict or rec) .. ")")
eq(rec and rec.equipSlot, 16, "C1: the advisor records main hand (16)")
local rowC1 = pooledRowNamed("Keen Main-Hand Blade")
check(rowC1 ~= nil and type(rowC1.equip) == "table" and rowC1.equip:IsShown(),
  "C1: the weapon row carries a shown Equip button")
if rowC1 ~= nil and type(rowC1.equip) == "table" then
  local logC1 = clickEquip(rowC1)
  eq(#logC1, 2, "C1: one click, two client calls")
  eq(logC1[2] and logC1[2].slot, 16, "C1: the destination is the main-hand slot (16)")
end

print("== C2. off-hand weapon row")
verdicts = world({ worn = { [16] = MH_WORN, [17] = OH_WORN }, bag = { { link = OH_CAND, id = 9713 } } })
rec = verdicts[OH_CAND]
check(type(rec) == "table" and rec.verdict == "UPGRADE",
  "C2: the off-hand weapon is an UPGRADE (got " .. tostring(type(rec) == "table" and rec.verdict or rec) .. ")")
eq(rec and rec.equipSlot, 17, "C2: the advisor records off hand (17)")
local rowC2 = pooledRowNamed("Off Hand Dagger")
check(rowC2 ~= nil and type(rowC2.equip) == "table" and rowC2.equip:IsShown(),
  "C2: the off-hand row carries a shown Equip button")
if rowC2 ~= nil and type(rowC2.equip) == "table" then
  local logC2 = clickEquip(rowC2)
  eq(#logC2, 2, "C2: one click, two client calls")
  eq(logC2[2] and logC2[2].slot, 17, "C2: the destination is the off-hand slot (17)")
end

print("== C3. ranged weapon row")
verdicts = world({ worn = { [16] = MH_WORN, [17] = OH_WORN, [18] = RW_WORN }, bag = { { link = RW_CAND, id = 9715 } } })
rec = verdicts[RW_CAND]
check(type(rec) == "table" and rec.verdict == "UPGRADE",
  "C3: the ranged weapon is an UPGRADE (got " .. tostring(type(rec) == "table" and rec.verdict or rec) .. ")")
eq(rec and rec.equipSlot, 18, "C3: the advisor records ranged (18)")
local rowC3 = pooledRowNamed("Hunter's Bow")
check(rowC3 ~= nil and type(rowC3.equip) == "table" and rowC3.equip:IsShown(),
  "C3: the ranged row carries a shown Equip button")
if rowC3 ~= nil and type(rowC3.equip) == "table" then
  local logC3 = clickEquip(rowC3)
  eq(#logC3, 2, "C3: one click, two client calls")
  eq(logC3[2] and logC3[2].slot, 18, "C3: the destination is the ranged slot (18)")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- D. THE BANK ROW: the verdict and the row stay, the button is disabled with a
--    visible reason, and it never equips — not even if the handler is called.
-- ═══════════════════════════════════════════════════════════════════════════════
print("== D. bank row")
verdicts = world({
  worn = { [11] = R_STRONG },
  bankShown = true,
  bank = { { link = BANK_RING, id = 9716 } },
})
rec = verdicts[BANK_RING]
check(type(rec) == "table" and rec.verdict == "UPGRADE",
  "D: the bank ring is still judged — an UPGRADE (got " .. tostring(type(rec) == "table" and rec.verdict or rec) .. ")")
eq(rec and rec.bag, -1, "D: the verdict row is the bank container's (-1)")
eq(rec and rec.equipSlot, 12, "D: its judged slot is still recorded (12)")
local rowD = pooledRowNamed("Gem Set Band")
check(rowD ~= nil, "D: the bank row is built and listed")
if rowD ~= nil and type(rowD.equip) == "table" then
  check(rowD.equip:IsShown(), "D: the bank row still carries the button")
  check(not rowD.equip:IsEnabled(), "D: the bank row's button is DISABLED")
  check(type(rowD.equipNote) == "table" and rowD.equipNote:IsShown(),
    "D: the disabled button shows its reason")
  eq(rowD.equipNote and rowD.equipNote:GetText(), "In your bank",
    "D: the reason names the bank")
  local logD = clickEquip(rowD)
  eq(#logD, 0, "D: clicking a bank row's button makes NO client call")
  check(C.lastScriptError == nil, "D: the click raised no error (" .. tostring(C.lastScriptError) .. ")")
  eq(SF.UpgradesTabLastEquip() and SF.UpgradesTabLastEquip().refused, "bank",
    "D: the attempt is recorded as refused for the bank")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- E. COMBAT: the button is disabled, the click refuses cleanly — no client
--    call, no error, no partial equip.
-- ═══════════════════════════════════════════════════════════════════════════════
print("== E. combat")
-- The character's state: the scan ran out of combat and the row is listed; then
-- the fight starts. (ChestAdvisor.scan defers while in combat, so the verdict
-- set the player is looking at is the pre-fight one.)
verdicts = world({
  worn = { [11] = R_STRONG },
  bag = { { link = R_CAND, id = 9703 } },
})
local rowE = pooledRowNamed("Ring of the Bear")
check(rowE ~= nil and type(rowE.equip) == "table", "E: the row is drawn before the fight")
if rowE ~= nil and type(rowE.equip) == "table" then
  check(rowE.equip:IsEnabled(), "E: the button is armed out of combat")
  -- combat starts between two renders: the button still looks armed, so the
  -- CLICK ITSELF must refuse — no client call, no error, no partial equip.
  COMBAT = true
  local logStale = clickEquip(rowE)
  eq(#logStale, 0, "E: a click on a stale armed button in combat makes NO client call")
  check(C.lastScriptError == nil,
    "E: the in-combat click raised no error (" .. tostring(C.lastScriptError) .. ")")
  local lastE = SF.UpgradesTabLastEquip()
  eq(lastE and lastE.refused, "combat", "E: the attempt is recorded as refused for combat")
  eq(lastE and lastE.ok, nil, "E: nothing was equipped")
  eq(lastE and lastE.api, nil, "E: no equip surface was called")
  -- and the next render disables the button and names the reason
  SF.ShowMain("upgrades")
  local rowE2 = pooledRowNamed("Ring of the Bear")
  check(rowE2 ~= nil and type(rowE2.equip) == "table", "E: the row is still drawn in combat")
  if rowE2 ~= nil and type(rowE2.equip) == "table" then
    check(not rowE2.equip:IsEnabled(), "E: in combat the button is DISABLED")
    check(type(rowE2.equipNote) == "table" and rowE2.equipNote:IsShown(),
      "E: the disabled button shows its reason")
    eq(rowE2.equipNote and rowE2.equipNote:GetText(), "In combat", "E: the reason names combat")
    local logE = clickEquip(rowE2)
    eq(#logE, 0, "E: the disabled in-combat button makes NO client call")
    check(C.lastScriptError == nil,
      "E: the disabled-button click raised no error (" .. tostring(C.lastScriptError) .. ")")
  end
end

-- and out of combat the same row comes back armed and equips
COMBAT = false
SF.ShowMain("upgrades")
local rowE3 = pooledRowNamed("Ring of the Bear")
check(rowE3 ~= nil and type(rowE3.equip) == "table" and rowE3.equip:IsEnabled(),
  "E: out of combat the button is enabled again")
if rowE3 ~= nil and type(rowE3.equip) == "table" then
  check(type(rowE3.equipNote) == "table" and not rowE3.equipNote:IsShown(),
    "E: the combat reason is gone out of combat")
  local logE3 = clickEquip(rowE3)
  eq(#logE3, 2, "E: out of combat the same click equips (two client calls)")
  eq(logE3[2] and logE3[2].slot, 12, "E: and still targets the judged slot (12)")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- F. A ROW WHOSE VERDICT IS NOT AN UPGRADE CARRIES NO BUTTON.
-- ═══════════════════════════════════════════════════════════════════════════════
print("== F. a refused row carries no button")
verdicts = world({
  worn = { [11] = R_STRONG, [12] = R_STRONG2 },
  bag = { { link = R_WORSE, id = 9705 } },
})
rec = verdicts[R_WORSE]
check(type(rec) == "table" and rec.verdict == "NOT_UPGRADE",
  "F: the weaker ring is refused (got " .. tostring(type(rec) == "table" and rec.verdict or rec) .. ")")
local rowF = pooledRowNamed("Chipped Band")
check(rowF ~= nil, "F: the refused row is still listed")
if rowF ~= nil and type(rowF.equip) == "table" then
  check(not rowF.equip:IsShown(), "F: a not-an-upgrade row draws NO Equip button")
  local logF = clickEquip(rowF)
  eq(#logF, 0, "F: and a click on it makes no client call")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- G. THE PROBE: when C_Container.PickupContainerItem is absent, the legacy
--    global PickupContainerItem is the surface used — and the record names it.
-- ═══════════════════════════════════════════════════════════════════════════════
print("== G. the legacy pickup global is used when the namespace is absent")
verdicts = world({ worn = { [11] = R_STRONG }, bag = { { link = R_CAND, id = 9703 } } })
local rowG = pooledRowNamed("Ring of the Bear")
local savedCPickup = C_Container.PickupContainerItem
C_Container.PickupContainerItem = nil
function PickupContainerItem(bag, slot)
  EQUIP_LOG[#EQUIP_LOG + 1] = { api = "PickupContainerItem", bag = bag, slot = slot }
end
if rowG ~= nil and type(rowG.equip) == "table" then
  local logG = clickEquip(rowG)
  eq(#logG, 2, "G: one click, two client calls")
  eq(logG[1] and logG[1].api, "PickupContainerItem", "G: the legacy global answered the pickup")
  eq(logG[2] and logG[2].slot, 12, "G: the destination is unchanged (12)")
  local lastG = SF.UpgradesTabLastEquip()
  check(type(lastG) == "table" and type(lastG.api) == "string"
    and lastG.api:find("PickupContainerItem", 1, true) ~= nil,
    "G: the recorded API names the surface that answered (" .. tostring(lastG and lastG.api) .. ")")
else
  check(false, "G: the row carries an Equip button")
end
C_Container.PickupContainerItem = savedCPickup
PickupContainerItem = nil

-- ═══════════════════════════════════════════════════════════════════════════════
-- H. B5-29 (B4-H-08): equipRow pickup failure + B4-15 post-pickup verification.
-- ═══════════════════════════════════════════════════════════════════════════════
print("== H. pickup failure and B4-15 post-pickup cursor verification")
do
  local savedPickup = C_Container.PickupContainerItem
  local savedCursor = rawget(_G, "CursorHasItem")
  local savedIsSec = rawget(_G, "issecretvalue")
  local rItem = {
    verdict = "UPGRADE", bag = 0, slot = 1, equipSlot = 12,
    link = R_CAND, invSlot = 11,
  }

  -- (a) PickupContainerItem throws -> refused == "pickupfailed", slotFn not called.
  resetEquipLog()
  C_Container.PickupContainerItem = function()
    error("simulated pickup throw")
  end
  local okA = SF.UpgradesTabEquipRow(rItem)
  local lastA = SF.UpgradesTabLastEquip()
  eq(okA, false, "H(a): throwing PickupContainerItem returns false")
  eq(lastA and lastA.refused, "pickupfailed", "H(a): refused == 'pickupfailed'")
  eq(#EQUIP_LOG, 0, "H(a): PickupInventoryItem is never called when pickup throws")

  -- (b) B4-15 post-pickup verification: bagFn succeeds, CursorHasItem returns
  --     false / nil / secret / throws -> refused == "pickupfailed", slotFn never called.
  local SEC = setmetatable({ __secret = true }, {
    __eq = function() error("compared secret sentinel", 2) end,
  })
  rawset(_G, "issecretvalue", function(v) return rawequal(v, SEC) end)
  local cases = {
    { label = "false",  fn = function() return false end },
    { label = "nil",    fn = function() return nil end },
    { label = "secret", fn = function() return SEC end },
    { label = "throws", fn = function() error("cursor error") end },
  }
  for _, c in ipairs(cases) do
    resetEquipLog()
    local picked = false
    C_Container.PickupContainerItem = function(bag, slot)
      picked = true
      EQUIP_LOG[#EQUIP_LOG + 1] = { api = "C_Container.PickupContainerItem", bag = bag, slot = slot }
    end
    rawset(_G, "CursorHasItem", function()
      if not picked then return false end
      return c.fn()
    end)
    local okB = SF.UpgradesTabEquipRow(rItem)
    local lastB = SF.UpgradesTabLastEquip()
    eq(okB, false, ("H(b:%s): returns false"):format(c.label))
    eq(lastB and lastB.refused, "pickupfailed", ("H(b:%s): refused == 'pickupfailed'"):format(c.label))
    eq(#EQUIP_LOG, 1, ("H(b:%s): only bag pickup ran; PickupInventoryItem never called"):format(c.label))
    eq(EQUIP_LOG[1] and EQUIP_LOG[1].api, "C_Container.PickupContainerItem",
      ("H(b:%s): logged call is bag pickup"):format(c.label))
  end

  -- Sanity: when CursorHasItem returns true after pickup, equip completes.
  resetEquipLog()
  local pickedOk = false
  C_Container.PickupContainerItem = function(bag, slot)
    pickedOk = true
    EQUIP_LOG[#EQUIP_LOG + 1] = { api = "C_Container.PickupContainerItem", bag = bag, slot = slot }
  end
  rawset(_G, "CursorHasItem", function()
    if not pickedOk then return false end
    pickedOk = false
    return true
  end)
  local okC = SF.UpgradesTabEquipRow(rItem)
  eq(okC, true, "H(c): non-secret true after pickup allows equip to complete")
  eq(#EQUIP_LOG, 2, "H(c): both pickup and slot click ran")
  eq(EQUIP_LOG[2] and EQUIP_LOG[2].api, "PickupInventoryItem", "H(c): second call is PickupInventoryItem")

  C_Container.PickupContainerItem = savedPickup
  rawset(_G, "CursorHasItem", savedCursor)
  rawset(_G, "issecretvalue", savedIsSec)
end

print(("upgrades_equip_button_spec: %d checks, %d failures"):format(checks, failed))
if failed > 0 then os.exit(1) end
