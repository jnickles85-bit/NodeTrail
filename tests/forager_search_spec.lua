-- forager_search_spec.lua — the Materials page search box (owner request,
-- Dec 26, 2026: "I need a search bar for the materials page in Forager
-- look up").
--
-- What this pins:
--   1. THE FILTER IS A CASE-INSENSITIVE SUBSTRING ON THE MATERIAL NAME
--      (trimmed), and an empty or blank query matches everything.
--   2. NO QUERY == TODAY: ListRows with no query, "" or blank is the same
--      list, row for row, as the page shipped.
--   3. A QUERY NARROWS THE LIST: only matching materials, the page's own
--      order kept, a category whose materials all miss hides its header,
--      and the "not your professions" divider shows only when that group
--      still has a match.
--   4. A QUERY THAT MATCHES NOTHING renders an empty list with no error.
--   5. THE BOX IS THE PACK'S OWN EDIT-BOX KIT at the top of the list panel
--      (T.EditBox, single line), the list's scroll sits below it, typing
--      repaints the rows live through Render, and clearing it restores the
--      full list exactly as it was. Selection on a filtered row selects that
--      material and its answer shows, the same as unfiltered.
--   6. THE BOX FOLLOWS THE MODULE: hidden when Forager is off.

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

C_Map.GetPlayerMapPosition = function() return { GetXY = function() return 0.40, 0.60 end } end
GetRealZoneText = function() return "Elwynn Forest" end
GetSubZoneText = function() return "" end

local function loadInto(pkg, path)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

local pkg = {}
loadInto(pkg, "Theme.lua")
loadInto(pkg, "Modules/Forager/Data.lua")
loadInto(pkg, "Modules/Forager/Core.lua")
local host = C.NewFrame("Frame", nil, UIParent)
host:SetSize(928, 576)
pkg.Window = {
  UI = pkg.Theme,
  hosts = { forager = host },
  MODULE_OFF_TEXT = { forager = "Forager is off." },
  OnSelect = function() end,
}
pkg.IsModuleEnabled = function() return true end
loadInto(pkg, "Window/ForagerTab.lua")
local TAB, T, FG = pkg.Window.ForagerTab, pkg.Theme, pkg.Forager
check(type(TAB) == "table", "the Forager tab registered")
check(type(TAB.MatchesQuery) == "function", "TAB.MatchesQuery exists")

-- ── 1. the matcher ──────────────────────────────────────────────────────
if type(TAB.MatchesQuery) ~= "function" then
  check(false, "TAB.MatchesQuery is missing — the matcher checks cannot run")
else
check(TAB.MatchesQuery("Linen Cloth", "linen") == true, "lowercase substring matches")
check(TAB.MatchesQuery("Linen Cloth", "LINEN") == true, "match is case-insensitive")
check(TAB.MatchesQuery("Linen Cloth", "Cloth") == true, "a word from the middle matches")
check(TAB.MatchesQuery("Linen Cloth", "  linen  ") == true, "the query is trimmed")
check(TAB.MatchesQuery("Linen Cloth", "linen cloth") == true, "a multi-word substring matches")
check(TAB.MatchesQuery("Linen Cloth", "silk") == false, "a non-match is false")
check(TAB.MatchesQuery("Khadgar's Whisker", "khadgar") == true, "apostrophe names match on their stem")
check(TAB.MatchesQuery("Linen Cloth", "") == true, "an empty query matches everything")
check(TAB.MatchesQuery("Linen Cloth", "   ") == true, "a blank query matches everything")
check(TAB.MatchesQuery("Linen Cloth", nil) == true, "nil query matches everything")
end

-- ── model: ListRows with and without a query ────────────────────────────
FG._profs = { Herbalism = 100, Tailoring = 100, Mining = 100 }
FG.RecordFind("Linen Cloth", { zone = "Elwynn Forest", sub = "Goldshire", x = 0.42, y = 0.65 })
FG.SelectMaterial("Linen Cloth")

local function rowsEqual(a, b)
  if #a ~= #b then return false end
  for i = 1, #a do
    local x, y = a[i], b[i]
    if x.name ~= y.name or x.header ~= y.header or x.dimmed ~= y.dimmed
      or (x.divider == true) ~= (y.divider == true) then
      return false
    end
  end
  return true
end

local full = TAB.ListRows(FG._profs)
check(#full > 5, "the unfiltered list has rows (" .. #full .. ")")
check(rowsEqual(full, TAB.ListRows(FG._profs, "")), "empty query == the full list, row for row")
check(rowsEqual(full, TAB.ListRows(FG._profs, "   ")), "blank query == the full list")
check(rowsEqual(full, TAB.ListRows(FG._profs, nil)), "no query == the full list")

-- a query that hits (Linen Cloth is a cloth material in the data)
local q = TAB.ListRows(FG._profs, "linen")
local names, headers = {}, {}
for _, r in ipairs(q) do
  if r.header then headers[#headers + 1] = r.header end
  if r.name then names[#names + 1] = r.name end
end
local sawLinen = false
for _, n in ipairs(names) do if n == "Linen Cloth" then sawLinen = true end end
check(sawLinen, "the matching material is in the filtered list")
check(#names < #full, "the filtered list is narrower than the full one")
check(#headers == 1 and headers[1] == "Cloth", "only the group with a match keeps its header")
for _, n in ipairs(names) do
  check(n:lower():find("linen", 1, true) ~= nil, "every filtered row matches the query: " .. tostring(n))
end

-- ordering: matches keep the page's own order (a subsequence of the full list)
local lastPos = 0
local ordered = true
for _, n in ipairs(names) do
  local pos = nil
  for i, fr in ipairs(full) do
    if fr.name == n then pos = i; break end
  end
  if not pos or pos <= lastPos then ordered = false end
  lastPos = pos or lastPos
end
check(ordered, "filtered rows follow the page's own order")

-- a query that hits nothing
local empty = TAB.ListRows(FG._profs, "zzzz-nothing-matches")
check(#empty == 0, "a query matching nothing renders an empty list")
-- and the divider is only there when the 'other' group matches
local noDivider = TAB.ListRows(FG._profs, "linen")
for _, r in ipairs(noDivider) do
  check(r.divider ~= true, "no divider when the 'other' group has no match")
end

-- ── 2. the page: box built, layout, live filter, restore ────────────────
check(TAB.Render() == true, "the tab renders")
local w = TAB.widgets
check(type(w) == "table", "the tab built its widgets")
check(type(w.searchBox) == "table", "the Materials page has a search box")
check(type(w.searchBox) == "table" and w.searchBox.kind == "EditBox",
  "the search box is an EditBox from the pack's kit (got " ..
  tostring(type(w.searchBox) == "table" and w.searchBox.kind) .. ")")
check(type(w.searchBox) == "table" and w.searchBox:IsShown(), "the search box is shown")
check(type(w.scroll) == "table", "the list scroll exists")
check(type(T.EditBox) == "function", "the box came from the pack's T.EditBox kit")

-- the field sits at the top of the list panel, the box fills it, the scroll hangs below
if type(w.searchBox) == "table" and type(w.searchField) == "table" and type(w.scroll) == "table" then
  local fx, _, _, fpx, fy = w.searchField:GetPoint(1)
  check(fx == "TOPLEFT" and type(fy) == "number" and fy < 0,
    "the search field is anchored at the list panel's top (" .. tostring(fx) .. ", " .. tostring(fy) .. ")")
  check(w.searchBox:GetAllPoints() == w.searchField,
    "the edit box fills the field (SetAllPoints on the field)")
  local sx, _, _, spx, sy = w.scroll:GetPoint(1)
  check(sx == "TOPLEFT" and type(sy) == "number" and sy < fy,
    "the list scroll starts BELOW the search field (field y=" .. tostring(fy) .. ", scroll y=" .. tostring(sy) .. ")")
else
  check(false, "no search field / box / scroll to lay out")
end
check(type(w.searchField) == "table" and w.searchField:IsShown(), "the search field is shown (visible before the first keystroke)")
check(type(w.searchHint) == "table", "the empty box carries a hint label")
if type(w.searchHint) == "table" then
  check(w.searchHint:GetText() == TAB.SEARCH_HINT, "the hint reads: " .. tostring(TAB.SEARCH_HINT))
  check(w.searchHint:IsShown(), "the hint shows while the box is empty")
end

local function rowLabels()
  local out = {}
  for _, btn in ipairs(w.rows or {}) do
    if type(btn) == "table" and btn:IsShown() and type(btn.label) == "table" then
      out[#out + 1] = btn.label:GetText() or ""
    end
  end
  return out
end
local function labelsEqual(a, b)
  if #a ~= #b then return false end
  for i = 1, #a do if a[i] ~= b[i] then return false end end
  return true
end

if type(w.searchBox) ~= "table" then
  check(false, "no search box on the Materials page — the filter checks cannot run")
else
local before = rowLabels()
check(#before > 5, "rows painted before typing (" .. #before .. ")")
check(type(w.searchHint) == "table" and w.searchHint:IsShown(), "the hint shows with the empty box")

-- type: the box's text is the filter; OnTextChanged repaints
w.searchBox:SetText("linen")
C.FireScript(w.searchBox, "OnTextChanged")
local after = rowLabels()
check(#after < #before and #after > 0, "typing narrows the painted rows (" .. #after .. " < " .. #before .. ")")
check(type(w.searchHint) == "table" and w.searchHint:IsShown() == false, "the hint hides once there is text")
local hasLinen, onlyLinen = false, true
for _, t in ipairs(after) do
  if t == "Linen Cloth" then hasLinen = true end
  if t ~= "Cloth" and not t:lower():find("linen", 1, true) then onlyLinen = false end
end
check(hasLinen, "the Linen Cloth row is painted under the query")
check(onlyLinen, "only matching rows (and the one header) are painted")

-- clearing the box restores the full list exactly as before
w.searchBox:SetText("")
C.FireScript(w.searchBox, "OnTextChanged")
local restored = rowLabels()
check(labelsEqual(restored, before), "clearing the box restores the list exactly as it was")
check(type(w.searchHint) == "table" and w.searchHint:IsShown(), "the hint comes back when the box is cleared")

-- a query that matches nothing: no rows, no error
w.searchBox:SetText("zzzz-nothing-matches")
local okNothing = pcall(function() C.FireScript(w.searchBox, "OnTextChanged") end)
check(okNothing, "a no-match query repaints without error")
check(#rowLabels() == 0, "a no-match query paints no rows")
check(w.searchBox:IsShown(), "the search box stays up with no matches")

-- selecting a filtered row selects that material and its answer shows
w.searchBox:SetText("linen")
C.FireScript(w.searchBox, "OnTextChanged")
local linenRow = nil
for _, btn in ipairs(w.rows or {}) do
  if type(btn) == "table" and btn:IsShown() and btn._material == "Linen Cloth" then
    linenRow = btn; break
  end
end
check(linenRow ~= nil, "the filtered row carries its material")
FG.SelectMaterial("Peacebloom")
if linenRow then C.FireScript(linenRow, "OnClick") end
check(FG.SelectedMaterial() == "Linen Cloth", "clicking a filtered row selects that material")
check(type(w.bandName) == "table" and w.bandName:GetText() == "Linen Cloth",
  "the answer panel shows the filtered selection (band=" ..
  tostring(type(w.bandName) == "table" and w.bandName:GetText()) .. ")")

-- clearing again: the full list, and the box keeps the same object
w.searchBox:SetText("")
C.FireScript(w.searchBox, "OnTextChanged")
check(labelsEqual(rowLabels(), before), "cleared once more: the full list again")

end

-- ── 3. the box follows the module ───────────────────────────────────────
pkg.IsModuleEnabled = function() return false end
TAB.Render()
check(type(w.searchBox) == "table" and w.searchBox:IsShown() == false,
  "the search box hides when Forager is off")
check(type(w.searchField) == "table" and w.searchField:IsShown() == false,
  "the search field hides when Forager is off")
check(type(w.searchBox) == "table" and w.searchBox:IsVisible() == false,
  "nothing of the search bar is visible while Forager is off (parent-aware)")
pkg.IsModuleEnabled = function() return true end
TAB.Render()
check(type(w.searchBox) == "table" and w.searchBox:IsShown() == true,
  "the search box comes back when Forager is on")
check(type(w.searchField) == "table" and w.searchField:IsShown() == true,
  "the search field (the box's parent) is shown again after off -> on")
check(type(w.searchBox) == "table" and w.searchBox:IsVisible() == true,
  "the search box is really on screen after off -> on (parent-aware)")
check(type(w.searchHint) == "table" and w.searchHint:IsVisible() == true,
  "the hint is on screen again after off -> on")

if failed > 0 then
  io.stderr:write(failed .. " failure(s)\n")
  os.exit(1)
end
print("forager_search_spec: all checks passed")
