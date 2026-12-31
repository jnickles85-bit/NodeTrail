-- Upgrades view fixes (Dec 5, 2026): the filter button names the state
-- it is in, a row's reason leads with the deciding factor in one line
-- (detail underneath, 3 visible lines at most), and an off-hand item
-- blocked by an equipped two-hander is its own verdict kind, Blocked.
--
-- World: a level-24 Resto Druid in Leveling with a two-handed staff
-- equipped and five bag items covering every shape the fixes touch —
-- the Trogg Scepter (leveling veto on a weapon pair), the Native Branch
-- of Stamina (off-hand, two-hander equipped), a shield (same gate), a
-- plain refused mace, and an axe the druid cannot use (a genuine Can't
-- judge). A second scenario swaps the two-hander for a one-hander: the
-- shield's Can't judge must come back, proving Blocked belongs to the
-- two-hander alone.

local root = "."
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })

local failures, checks = 0, 0
local function check(cond, msg)
	checks = checks + 1
	if not cond then
		failures = failures + 1
		print("FAIL: " .. msg)
	end
end
local function eq(a, b, msg)
	check(a == b, ("%s (got %s, want %s)"):format(msg, tostring(a), tostring(b)))
end

tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
MightiePackDB = { modules = {} }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
-- Use Priest Holy (PR #401 preserves Healing Power strictly above Spirit so the
-- Trogg Scepter leveling veto stays live; Maxroll Resto Druid ties them).
ChestAdvisorDB = { gearFor = "holy", context = "leveling" }

local pkg = { PackVersion = function() return "0.5.0" end }
_G.MightiePack = pkg

InCombatLockdown = function() return false end
UnitAffectingCombat = function() return false end
TooltipDataProcessor = { AddTooltipPostCall = function() end }
Enum = { TooltipDataType = { Item = 0 } }
CreateColor = function(r, g, b) return { GetRGB = function() return r, g, b end } end

local function link(id, name)
	return ("|cnIQ3:|Hitem:%d::::::::24:1::::::|h[%s]|h|r"):format(id, name)
end

local STAFF = link(9301, "Worn Elder Staff")
local HANDMACE = link(9307, "Worn Hand Mace")
local TROGG = link(9302, "Trogg Scepter")
local BRANCH = link(9303, "Native Branch of Stamina")
local SHIELD = link(9304, "Bark Shield")
local MACE = link(9305, "Cracked Mace")
local AXE = link(9306, "Heavy Axe")

local LINES = {
	[STAFF] = { "Worn Elder Staff", "Two-Hand  Staff",
		"31 - 45 Damage  Speed 2.50", "(15.2 damage per second)", "+8 Spirit" },
	[HANDMACE] = { "Worn Hand Mace", "One-Hand  Mace",
		"20 - 30 Damage  Speed 2.50", "(10.0 damage per second)", "+8 Spirit" },
	[TROGG] = { "Trogg Scepter", "One-Hand  Mace",
		"15 - 25 Damage  Speed 2.50", "(8.0 damage per second)", "+7 Spirit",
		"Equip: Increases healing done by up to 33 for all magical spells and effects" },
	[BRANCH] = { "Native Branch of Stamina", "Held In Off-hand", "+5 Stamina" },
	[SHIELD] = { "Bark Shield", "Shield", "12 Armor", "+3 Stamina" },
	[MACE] = { "Cracked Mace", "One-Hand  Mace", "+3 Intellect" },
	[AXE] = { "Heavy Axe", "Two-Hand  Axe", "20 - 30 Damage  Speed 2.50",
		"(10.0 damage per second)", "+5 Strength" },
}
local TOKEN = {
	[9301] = "INVTYPE_2HWEAPON", [9302] = "INVTYPE_WEAPON",
	[9303] = "INVTYPE_HOLDABLE", [9304] = "INVTYPE_SHIELD",
	[9305] = "INVTYPE_WEAPON", [9306] = "INVTYPE_2HWEAPON",
	[9307] = "INVTYPE_WEAPON",
}

local WORN = { [16] = STAFF }
local WORN_IDS = { [16] = 9301 }
function GetInventoryItemLink(unit, slot)
	if unit == "player" then return WORN[slot] end
	return nil
end
function GetInventoryItemID(unit, slot)
	if unit == "player" then return WORN_IDS[slot] end
	return nil
end
function UnitClass(unit) if unit == "player" then return "Priest", "PRIEST", 5 end end
function UnitLevel(unit) if unit == "player" then return 24 end end
function UnitName(unit) if unit == "player" then return "Testpriest" end end
C_Item = {
	GetItemInfoInstant = function(id)
		return id, "Item " .. tostring(id), nil, TOKEN[id] or "INVTYPE_HOLDABLE", 0, 14, 4
	end,
	GetItemInfo = function(l)
		local lines = LINES[l]
		local id = l and tonumber(l:match("item:(%d+)")) or nil
		return lines and lines[1] or nil, l, 3, 24, 1, "Weapon", "Mace",
			1, (id and TOKEN[id]) or "INVTYPE_HOLDABLE", nil, 500
	end,
}
C_PlayerInfo = { CanUseItem = function(x)
	if tostring(x):find("9306", 1, true) then return false end
	return true
end }

local BAG = {
	[1] = { hyperlink = TROGG, itemID = 9302 },
	[2] = { hyperlink = BRANCH, itemID = 9303 },
	[3] = { hyperlink = SHIELD, itemID = 9304 },
	[4] = { hyperlink = MACE, itemID = 9305 },
	[5] = { hyperlink = AXE, itemID = 9306 },
}
C_Container = {
	GetContainerNumSlots = function(bag) if bag == 0 then return 5 end return 0 end,
	GetContainerItemInfo = function(bag, slot)
		if bag == 0 then return BAG[slot] end
		return nil
	end,
}
C_TooltipInfo = {
	GetHyperlink = function(l)
		local lines = LINES[l]
		if lines == nil then return nil end
		return { lines = lines }
	end,
}

local function loadFile(name)
	local chunk, err = loadfile(TOUCH .. name)
	assert(chunk, "loadfile " .. name .. ": " .. tostring(err))
	local ok, e = pcall(chunk, "MightiePack", pkg)
	assert(ok, "load " .. name .. ": " .. tostring(e))
end
for _, name in ipairs({
	"Bootstrap.lua", "Constants.lua", "Weights.lua", "UI.lua",
	"UpgradesTab.lua", "LogTab.lua",
	"ChestAdvisor/Marks.lua", "ChestAdvisor/Verdict.lua", "ChestAdvisor/StatOrders.lua",
	"ChestAdvisor/Arbitration.lua", "ChestAdvisor/ChestAdvisor.lua", "GearAPI.lua",
}) do loadFile(name) end

local CA = _G.ChestAdvisor
assert(type(CA) == "table", "advisor loaded")
local Verdict = _G.Verdict
assert(type(Verdict) == "table", "verdict module loaded")
assert(pcall(CA.Enable), "advisor enables")
ChestAdvisorDB.gearFor = "holy"
ChestAdvisorDB.context = "leveling"
-- Totals with NO spell reading: the healer model declines, and the
-- leveling role hint is the note the row carries (Jeremy's live state).
CA._totals = function()
	return {
		pool = 900, level = 24, regenMeasured = false,
		stats = { Intellect = 60, Spirit = 55 },
	}
end

local rows = CA.scan()
local function byName(name)
	-- The scan result is keyed by item link; the bracketed name rides in it.
	for l, row in pairs(rows) do
		if type(l) == "string" and l:find(name, 1, true) ~= nil then
			return row
		end
	end
	return nil
end

-- ── The Trogg Scepter: the leveling veto leads the row ─────────────────
local trogg = byName("Trogg Scepter")
check(trogg ~= nil, "trogg row exists")
eq(trogg.verdict, "TRADE_OFF", "trogg keeps its Trade-off verdict")
check(trogg.judgement ~= nil and trogg.judgement.levelingVetoed ~= nil,
	"trogg judgement carries the veto mark")
eq(trogg.judgement.levelingVetoed.word, "WeaponDps", "veto arm is weapon DPS")
eq(trogg.judgement.levelingVetoed.pool, 15.2, "veto pool is the staff's 15.2 DPS")
local headline, detail = CA.tooltipUI.rowText(trogg)
eq(headline, "Not worth it: gives up 47% of your weapon DPS (15.2 now) for +33 Healing Power.",
	"trogg headline names the 47% weapon DPS loss and the 15.2 pool (Jeremy's example, byte for byte)")
check(detail ~= nil and detail:find("+33 Healing Power vs \226\136\1461 Spirit", 1, true) ~= nil,
	"trogg detail leads with the sized trade (+33 Healing Power vs -1 Spirit)")
check(detail ~= nil and detail:find("not forgiven past a tenth", 1, true) ~= nil,
	"trogg detail carries the leveling note")
check(detail ~= nil and detail:find("Type /up role spell", 1, true) ~= nil,
	"trogg detail carries the healer-model note (the role hint)")
-- The tooltip keeps the FULL existing text, veto clause and all.
local tipText = {}
for _, line in ipairs(CA.tooltipLines(trogg)) do tipText[#tipText + 1] = line.text end
local tipJoined = table.concat(tipText, "\n")
check(tipJoined:find("more than a tenth", 1, true) ~= nil,
	"trogg tooltip keeps the full veto clause (tooltip text unchanged)")
check(tipJoined:find("Type /up role spell", 1, true) ~= nil,
	"trogg tooltip keeps the role hint")

-- ── Blocked: its own kind, engine reason kept, display translated ─────
local branch = byName("Native Branch of Stamina")
check(branch ~= nil, "branch row exists")
eq(branch.verdict, "BLOCKED", "native branch verdict is Blocked, not Can't judge")
eq(branch.reason, Verdict.REASON.G0, "stored reason stays the engine's named G0 rule")
eq(CA.tooltipUI.displayReason(branch), "Blocked: your two-handed weapon uses both hands.",
	"blocked display reason is Jeremy's sentence")
eq(CA.tooltipUI.wordFor(branch), "Blocked", "blocked pill word")
local shield = byName("Bark Shield")
eq(shield.verdict, "BLOCKED",
	"with a two-hander equipped, every off-hand candidate is Blocked (G0 fires before the shield gate)")
local axe = byName("Heavy Axe")
eq(axe.verdict, "UNKNOWN", "a genuine Can't judge (cannot equip) stays Can't judge")

-- ── The tab: subheader counts Blocked as judged; the label names state ─
local SF = _G.StatForge
SF.ShowMain("upgrades")
local st = SF.UpgradesTabState()
check(st.subheader ~= nil
	and st.subheader:sub(1, #"5 judged \194\183 0 worth taking") == "5 judged \194\183 0 worth taking",
	"subheader counts all five rows as judged, Blocked included (got " .. tostring(st.subheader) .. ")")
eq(st.toggleLabel, "Showing: All", "filter button opens on the current state: All")
eq(st.filter, "ALL", "filter state opens unfiltered")

local function pooledRow(name)
	-- Texts are set for every admitted row in the layout pass; a row
	-- past the page's shown count is hidden but still carries its text.
	for i = 1, 8 do
		local row = _G["TouchstoneUpgradeRow" .. i]
		if row ~= nil and row.itemName:GetText() == name then
			return row
		end
	end
	return nil
end
local function shownLines(fs)
	local _, size = fs:GetFont()
	local spacing = (fs.GetSpacing ~= nil) and fs:GetSpacing() or 0
	local lineH = size * 1.35 + spacing
	return math.floor((fs:GetHeight() + spacing) / lineH + 0.5)
end

local troggRow = pooledRow("Trogg Scepter")
check(troggRow ~= nil, "trogg pooled row rendered")
eq(troggRow.reason:GetText(),
	"Not worth it: gives up 47% of your weapon DPS (15.2 now) for +33 Healing Power.",
	"pooled trogg row leads with the headline")
check(troggRow.detail:IsShown(), "trogg detail string is shown under the headline")
check(troggRow.detail:GetText():find("+33 Healing Power", 1, true) ~= nil,
	"trogg detail string carries the trade")
eq(troggRow.reason:GetSpacing(), 2, "reason text carries +2px line spacing")
eq(troggRow.detail:GetSpacing(), 2, "detail text carries +2px line spacing")
check(shownLines(troggRow.reason) + shownLines(troggRow.detail) <= 3,
	"trogg visible reason caps at 3 lines total")

local branchRow = pooledRow("Native Branch of Stamina")
check(branchRow ~= nil, "branch pooled row rendered")
eq(branchRow.verdictWord:GetText(), "Blocked", "branch pill reads Blocked")
eq(branchRow.reason:GetText(), "Blocked: your two-handed weapon uses both hands.",
	"branch row shows the blocked sentence")
local function pillRGB(row)
	local vc = row.pillMid.vertexColor
	if type(vc) ~= "table" then return nil end
	return vc[1], vc[2], vc[3]
end
local br, bg, bb = pillRGB(branchRow)
local sr, sg, sb = pillRGB(pooledRow("Bark Shield"))
check(br == sr and bg == sg and bb == sb, "blocked pill uses the same grey as the other dim pill")
local tr, tg, tb = pillRGB(troggRow)
local trw, tgw, tbw = troggRow.verdictWord:GetTextColor()
local brw, bgw, bbw = branchRow.verdictWord:GetTextColor()
check(trw == brw and tgw == bgw and tbw == bbw,
  "blocked pill word wears the same dim paper tint as the unmarked trogg row (S4)")
check(troggRow.verdictWord:GetText() == "Not an upgrade",
  "the trogg pill reads Not an upgrade (S4)")

-- ── Filter legs: the label always follows the state ────────────────────
local function admitted()
	return SF.UpgradesTabState().admitted
end
eq(admitted(), 5, "all five rows admitted unfiltered")
SF.UpgradesTabToggleFilter()
st = SF.UpgradesTabState()
eq(st.toggleLabel, "Showing: Upgrades", "button toggles to Upgrades and says so")
eq(admitted(), 0, "no upgrades in this bag")
SF.UpgradesTabToggleFilter()
eq(SF.UpgradesTabState().toggleLabel, "Showing: All", "button toggles back to All")
eq(admitted(), 5, "all rows back")
SF.UpgradesTabSetFilter("tradeoff")
st = SF.UpgradesTabState()
eq(st.toggleLabel, "Showing: Not an upgrade", "tile-set filter names itself on the button")
eq(admitted(), 2, "tradeoff alias lands on the not-upgrade bucket (trogg + mace)")
SF.UpgradesTabToggleFilter()
eq(SF.UpgradesTabState().toggleLabel, "Showing: All",
	"from a tile-set filter, the button returns to All (the flagged interpretation)")
SF.UpgradesTabSetFilter("refused")
eq(admitted(), 2, "refused alias also lands on the not-upgrade bucket (Blocked excluded)")
eq(SF.UpgradesTabState().toggleLabel, "Showing: Not an upgrade", "refused alias label")
SF.UpgradesTabSetFilter("unknown")
eq(admitted(), 1, "can't judge admits the axe alone — Blocked is not counted there")
eq(SF.UpgradesTabState().toggleLabel, "Showing: Can't judge", "can't judge label")
SF.UpgradesTabSetFilter("all")
eq(admitted(), 5, "Blocked shows under All")

-- ── Scenario B: one-hander equipped — the shield is Can't judge again ─
WORN[16] = HANDMACE
WORN_IDS[16] = 9307
CA._invalidateJudgements()
rows = CA.scan()
shield = byName("Bark Shield")
eq(shield.verdict, "UNKNOWN",
	"one-hander equipped: the shield's class gate reads Can't judge again")
branch = byName("Native Branch of Stamina")
check(branch.verdict ~= "BLOCKED",
	"one-hander equipped: the branch is judged on its merits, not Blocked")

-- ── Scenario C: the level gate is Blocked (Jeremy, Dec 5, 2026) ───────
-- Two more bag items. The Slime-encrusted Pads require level 30 and this
-- druid is 24: the client says no and the item's own lines name the bar,
-- so the row is Blocked with the level named — a known reason, not
-- missing data. The Mooncloth Vest is priest-only: the family's class
-- member stays Can't judge. Only the level member moved.
local PADS = link(9308, "Slime-encrusted Pads")
local ROBE = link(9309, "Mooncloth Vest")
LINES[PADS] = { "Slime-encrusted Pads", "Shoulder  Cloth", "12 Armor",
	"Requires Level 30", "+4 Stamina" }
LINES[ROBE] = { "Mooncloth Vest", "Chest  Cloth", "20 Armor",
	"Classes: Priest", "+6 Intellect" }
TOKEN[9308] = "INVTYPE_SHOULDER"
TOKEN[9309] = "INVTYPE_CHEST"
BAG[6] = { hyperlink = PADS, itemID = 9308 }
BAG[7] = { hyperlink = ROBE, itemID = 9309 }
C_Container.GetContainerNumSlots = function(bag) if bag == 0 then return 7 end return 0 end
C_PlayerInfo.CanUseItem = function(x)
	local s = tostring(x)
	if s:find("9306", 1, true) or s:find("9308", 1, true)
		or s:find("9309", 1, true) then return false end
	return true
end
CA._invalidateJudgements()
rows = CA.scan()
local pads = byName("Slime-encrusted Pads")
check(pads ~= nil, "pads row exists")
eq(pads.verdict, "BLOCKED", "level-gated pads are Blocked, not Can't judge")
eq(pads.reason, "cannot equip \226\128\148 requires level 30",
	"stored reason stays the family's own sentence")
eq(CA.tooltipUI.displayReason(pads), "Blocked: requires level 30.",
	"display reason names the level (Jeremy's sentence, the item's own number)")
eq(CA.tooltipUI.wordFor(pads), "Blocked", "pads pill word is Blocked")
local padsTip = {}
for _, line in ipairs(CA.tooltipLines(pads)) do padsTip[#padsTip + 1] = line.text end
check(table.concat(padsTip, "\n"):find("Blocked \226\128\148 requires level 30.", 1, true) ~= nil,
	"pads tooltip names the level cause, not the two-hander's")
local robe = byName("Mooncloth Vest")
check(robe ~= nil, "robe row exists")
eq(robe.verdict, "UNKNOWN", "the class member of the family stays Can't judge")
check(type(robe.reason) == "string"
	and robe.reason:find("cannot equip", 1, true) ~= nil,
	"robe keeps its family sentence (got " .. tostring(robe.reason) .. ")")
-- The helper itself: the level member, and only the level member.
eq(Verdict.cannotEquipLevel(LINES[PADS], { level = 24 }), 30,
	"cannotEquipLevel names the bar")
eq(Verdict.cannotEquipLevel(LINES[PADS], { level = 30 }), nil,
	"at the required level there is no bar")
eq(Verdict.cannotEquipLevel(LINES[ROBE], { level = 24, classDisplay = "Druid" }), nil,
	"the class member is not the level member")
-- Counting at the tab: Blocked counts as judged, never as Can't judge.
SF.ShowMain("upgrades")
eq(SF.UpgradesTabState().admitted, 7, "all seven rows admitted unfiltered")
SF.UpgradesTabSetFilter("unknown")
eq(SF.UpgradesTabState().admitted, 3,
	"can't judge admits the shield, the axe and the robe — the pads are Blocked now")
SF.UpgradesTabSetFilter("all")

print(("upgrades_view_fixes_spec: %d checks, %d failures"):format(checks, failures))
if failures > 0 then os.exit(1) end
