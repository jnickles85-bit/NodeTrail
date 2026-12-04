-- window_reason_wrap_spec.lua — Phase 0 of the visual pass (Jeremy's
-- screenshot, 2026-12-04): a long verdict reason ran past its card's right
-- edge and was clipped by the viewport instead of wrapping inside the card
-- (Silkstream Cuffs on the Upgrades tab).
--
-- The mechanism: a pooled row's name/reason width was computed ONCE, when the
-- row was built, from whatever listWidth() returned at that moment — the 780
-- fallback if the host had not settled, or a wider window's width — and no
-- layout pass ever set it again. The card tracks the window (it is anchored
-- to the row, whose parent is re-width'd every pass); the text column did
-- not. At a narrower width the reason kept wrapping at the stale width, its
-- lines ran past the card's right edge, and the viewport clipped them.
--
-- The fix this pins, in BOTH tabs (the two lists cannot drift apart): the
-- text column's width comes from one helper that buildRow takes its first
-- width from and every layout pass re-applies to each pooled row BEFORE
-- heights are measured.
--
-- What this file pins, for Upgrades and for Log, across a resize cycle
-- (birth width -> wide -> default -> minimum -> wide again):
--   W1 the text column ends where the design puts it at EVERY width: the
--      reason's right edge sits at the card's right edge minus the change
--      column, the card pad and the 8-unit gap (110 + 10 + 8 = 128 with the
--      harness's default tokens — no theme is loaded here);
--   W2 no overflow: the reason's right edge never passes the card's right
--      edge, at the minimum and the default window widths in particular;
--   W3 the reason's set width MOVES when the window moves — narrower at the
--      minimum than at the default, wider again back at the wide stop;
--   W4 the row grows to fit: the reason wraps deeper at the minimum width
--      than at the default, the row is taller there, the row still contains
--      its reason, and the next row stays clear of it;
--   W5 the premise: the fixture reason wraps to more than one line at every
--      stop, so the assertions above are about a wrapped reason.

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })

local EPS = 0.6
-- The design's text-column inset from the card's right edge: the change
-- column (110) + the card pad (10) + the gap (8), at the harness defaults.
local TEXT_INSET = 128

local pkg = { PackVersion = function() return "0.5.0" end }
_G.MightiePack = pkg

local function loadFile(path)
  local chunk, err = loadfile(root .. "/MightiePack/Modules/Touchstone/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

StatForgeDB = { ui = { scale = 1 }, firstUse = false }

tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

-- A realistic long reason in the shape the fences now write: two sentences,
-- long enough to wrap at every width this spec visits.
local LONG_REASON =
  "+Intellect vs -Healing — the 2 Healing you'd give up is only 3% of the 62 you have, " ..
  "and the 5 Intellect you'd gain is 4% of your 134, so the top-stat loss does not settle it. " ..
  "The fence names the loss rather than forgiving it."

local SHORT_REASON = "more spell power than the equipped robe"

local UPGRADE_LINKS = {
  { link = "[Amber Chain Vest]", id = 1001, slotWord = "Chest", reason = LONG_REASON },
  { link = "[Mystic Robe]", id = 1002, slotWord = "Chest", reason = SHORT_REASON },
  { link = "[Ragged Leather Gloves]", id = 1003, slotWord = "Hands", reason = SHORT_REASON },
  { link = "[Truesteel Leather Pants]", id = 1004, slotWord = "Legs", reason = SHORT_REASON },
}

local LOG_ENTRIES = {
  { at = 1700000000, slotName = "Chest", link = "[Amber Chain Vest]", verdict = "TRADE_OFF", reason = LONG_REASON },
  { at = 1700000060, slotName = "Hands", link = "[Mystic Robe]", verdict = "UPGRADE", reason = SHORT_REASON },
  { at = 1700000120, slotName = "Legs", link = "[Ragged Leather Gloves]", verdict = "UPGRADE", reason = SHORT_REASON },
}

ChestAdvisor = {
  getVerdicts = function()
    local out = {}
    for _, row in ipairs(UPGRADE_LINKS) do
      out[row.link] = { verdict = "UPGRADE", id = row.id, slotWord = row.slotWord, reason = row.reason }
    end
    return out
  end,
  getLog = function() return LOG_ENTRIES end,
}

loadFile("Constants.lua")
loadFile("UI.lua")
loadFile("UpgradesTab.lua")
loadFile("LogTab.lua")

local SF = _G.StatForge
check(type(SF) == "table", "the module loads")

local function findNamed(frame, name, seen)
  if type(frame) ~= "table" then return nil end
  if frame.Name == name then return frame end
  seen = seen or {}
  if seen[frame] then return nil end
  seen[frame] = true
  for _, child in ipairs(frame:GetChildren()) do
    local hit = findNamed(child, name, seen)
    if hit then return hit end
  end
  return nil
end

SF.ShowMain("upgrades")

local content = SF.GetContentFrame()
check(type(content) == "table", "the window built its content frame")
local main = content and content:GetParent()

--- The modelled body, as in window_list_rows_spec: the vendored frame is
--- SetAllPoints(host) and the rail is re-anchored to the frame's top-left, so
--- the content runs beside it. Widths: 1256 wide, 936 the default modelled
--- window body, 776 the minimum this spec drives the window to.
local function setBody(width, height)
  if type(main) ~= "table" then return end
  main:SetSize(width, height)
  local rail = SF.Chrome() and SF.Chrome().strip
  if type(rail) == "table" then
    rail:ClearAllPoints()
    rail:SetPoint("TOPLEFT", main, "TOPLEFT", 12, -8)
    rail:SetPoint("BOTTOMLEFT", main, "BOTTOMLEFT", 12, 16)
    rail:SetWidth(176)
  end
end

local function lineHeight()
  return C.defaultFontSize * C.lineHeight
end

--- The assertions that must hold at EVERY stop of the resize cycle.
local function checkStop(label, row)
  local reasonRect, cardRect = C.Rect(row.reason), C.Rect(row.card)
  local gap = cardRect.right - reasonRect.right
  check(math.abs(gap - TEXT_INSET) <= EPS,
    label .. ": W1 the reason's right edge sits " .. TEXT_INSET
      .. " inside the card's right edge (gap " .. string.format("%.1f", gap) .. ")")
  check(reasonRect.right <= cardRect.right + EPS,
    label .. ": W2 the reason does not pass the card's right edge (reason "
      .. string.format("%.1f", reasonRect.right) .. ", card "
      .. string.format("%.1f", cardRect.right) .. ")")
  check(row.reason:GetHeight() > lineHeight() * 1.5,
    label .. ": W5 the fixture reason wraps to more than one line (got "
      .. string.format("%.1f", row.reason:GetHeight()) .. ")")
end

--- Run one tab through the cycle. Returns the measurements the growth
--- assertions compare, or nil when the row cannot be found.
local function cycleTab(label, tabId, rowName)
  -- Birth stop: the pool is built under whatever body is current.
  SF.SelectTab(tabId)
  local row = findNamed(main, rowName)
  check(type(row) == "table", label .. ": row 1 exists (" .. rowName .. ")")
  if type(row) ~= "table" then return nil end
  checkStop(label .. "@birth", row)

  -- Wide stop.
  setBody(1256, 505)
  SF.SelectTab(tabId)
  row = findNamed(main, rowName)
  checkStop(label .. "@wide", row)
  local wideW = row.reason:GetWidth()

  -- Default stop.
  setBody(936, 505)
  SF.SelectTab(tabId)
  row = findNamed(main, rowName)
  checkStop(label .. "@default", row)
  local defW, defReasonH, defRowH = row.reason:GetWidth(), row.reason:GetHeight(), row:GetHeight()

  -- Minimum stop.
  setBody(776, 505)
  SF.SelectTab(tabId)
  row = findNamed(main, rowName)
  checkStop(label .. "@minimum", row)
  local minW, minReasonH, minRowH = row.reason:GetWidth(), row.reason:GetHeight(), row:GetHeight()

  -- W3 — the set width tracks the window, in both directions of the cycle.
  check(defW < wideW - EPS,
    label .. ": W3 the reason's width narrows with the window (wide "
      .. string.format("%.1f", wideW) .. ", default " .. string.format("%.1f", defW) .. ")")
  check(minW < defW - EPS,
    label .. ": W3 the reason's width narrows again at the minimum (default "
      .. string.format("%.1f", defW) .. ", minimum " .. string.format("%.1f", minW) .. ")")

  -- W4 — the row grows to fit the deeper wrap, and still contains it.
  check(minReasonH > defReasonH + EPS,
    label .. ": W4 the reason wraps deeper at the minimum (reason height "
      .. string.format("%.1f", defReasonH) .. " -> " .. string.format("%.1f", minReasonH) .. ")")
  check(minRowH > defRowH + EPS,
    label .. ": W4 the row grows to fit (row height "
      .. string.format("%.1f", defRowH) .. " -> " .. string.format("%.1f", minRowH) .. ")")
  local rowRect, reasonRect = C.Rect(row), C.Rect(row.reason)
  check(rowRect.bottom <= reasonRect.bottom + EPS,
    label .. ": W4 the row's bottom (" .. string.format("%.1f", rowRect.bottom)
      .. ") is at or below the reason's bottom (" .. string.format("%.1f", reasonRect.bottom) .. ")")
  local rows = row:GetParent():GetChildren()
  local row2 = rows[2]
  check(type(row2) == "table", label .. ": a second row exists")
  if type(row2) == "table" then
    check(not C.Overlaps(row.reason, row2),
      label .. ": W4 the wrapped reason does not overlap the next row")
  end

  -- Back to wide: the width opens up again (tracking is not a ratchet).
  setBody(1256, 505)
  SF.SelectTab(tabId)
  row = findNamed(main, rowName)
  checkStop(label .. "@wide-again", row)
  check(row.reason:GetWidth() > minW + EPS,
    label .. ": W3 the reason's width opens back up at the wide stop (minimum "
      .. string.format("%.1f", minW) .. ", wide " .. string.format("%.1f", row.reason:GetWidth()) .. ")")

  return true
end

cycleTab("Upgrades", "upgrades", "TouchstoneUpgradeRow1")
cycleTab("Log", "log", "TouchstoneLogRow1")

if failed > 0 then
  io.stderr:write(tostring(failed) .. " check(s) failed\n")
  os.exit(1)
end
print("window_reason_wrap_spec: ok")
