-- phase2_art_spec.lua — Phase 2 groundwork (Jeremy's go, Dec 5, 2026).
--
-- The MasterCraft-style finish draws with the CLIENT'S OWN Blizzard art,
-- referenced by file ID and never shipped. This spec pins the two halves
-- of that bargain:
--
--   A. THE REGISTRATION. Theme.lua's T.art names seven slots, each with a
--      numeric primary AND backup file ID (this client's file table is a
--      fork's, not retail's, so one ID per slot is a hope, not a plan).
--      The IDs live in the theme and NOWHERE else — the window, the core
--      and the vendored body all reach them through the theme's seam.
--
--   B. THE FALLBACK SEAM. Resolution is a probe: T.ArtFile believes only
--      SetTexture's own `true` on a scratch texture. Primary carried ->
--      primary; only backup carried -> backup; neither -> nil, and
--      T.ArtApply then HIDES the art texture and answers false, so the
--      caller keeps the pack's current art and nothing renders blank.
--      T.ArtReport states the probe's answers per slot, which is what
--      `/mp texcheck` prints for the owner's in-game verification.
--
-- On main (no T.art, no seam, no texcheck) every leg below fails.

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local function readFile(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local text = f:read("*a")
  f:close()
  return text
end

-- A fake client whose file table is exactly the `known` set: its
-- textures answer SetTexture(id) with true only for a carried ID —
-- the modern client's own contract, which is the seam's one witness.
local function fakeCreateFrame(known)
  local function newTex()
    local t = { shown = true }
    function t:SetTexture(id)
      self.texture = id
      return known[id] == true
    end
    function t:Hide() self.shown = false end
    function t:Show() self.shown = true end
    return t
  end
  return function()
    local f = {}
    function f:CreateTexture() return newTex() end
    function f:Hide() self.hidden = true end
    return f
  end
end

-- Load a fresh Theme.lua against a fake client with the given file
-- table. Fresh per scenario: the probe and the resolution cache are
-- per-load state, exactly as they are per client session.
local function loadTheme(known)
  _G.CreateFrame = fakeCreateFrame(known)
  local pkg = {}
  local chunk, err = loadfile(root .. "/MightiePack/Theme.lua")
  check(chunk ~= nil, "loadfile Theme.lua: " .. tostring(err))
  if not chunk then return nil end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load Theme.lua: " .. tostring(e))
  if not ok then return nil end
  return pkg.Theme
end

local SLOTS = {
  "frameBorder", "sidebarBg", "tabHi", "tileBg",
  "cardBorder", "medallion", "closeButton",
}

-- ── A. The registration ──────────────────────────────────────────────────
local allKnown = {}
local T0 = loadTheme(allKnown)
check(type(T0) == "table", "Theme.lua loads")
if type(T0) == "table" then
  check(type(T0.art) == "table", "the theme registers T.art")
  check(type(T0.artOrder) == "table" and #T0.artOrder == #SLOTS,
    "T.artOrder names every slot, once")
  if type(T0.art) == "table" then
    for _, slot in ipairs(SLOTS) do
      local spec = T0.art[slot]
      check(type(spec) == "table", "slot registered: " .. slot)
      if type(spec) == "table" then
        check(type(spec.primary) == "number", slot .. ": primary is a file ID")
        check(type(spec.backup) == "number", slot .. ": backup is a file ID")
        check(spec.primary ~= spec.backup,
          slot .. ": the backup is a different file than the primary")
        check(type(spec.label) == "string" and spec.label ~= "",
          slot .. ": the slot carries its report label")
        if type(spec.primary) == "number" then
          allKnown[spec.primary] = true
          allKnown[spec.backup] = true
          if type(spec.pushed) == "number" then allKnown[spec.pushed] = true end
          if type(spec.highlight) == "number" then allKnown[spec.highlight] = true end
        end
      end
    end
    local close = T0.art.closeButton
    check(type(close) == "table" and type(close.pushed) == "number"
      and type(close.highlight) == "number",
      "the close slot registers its pushed and highlight states too")
    check(type(T0.art.frameBorder) == "table"
      and type(T0.art.frameBorder.edge) == "number",
      "the frame slot states its backdrop edge size")
    check(type(T0.art.cardBorder) == "table"
      and type(T0.art.cardBorder.edge) == "number",
      "the card slot states its backdrop edge size")
  end
  check(type(T0.ArtFile) == "function", "the theme exposes T.ArtFile")
  check(type(T0.ArtApply) == "function", "the theme exposes T.ArtApply")
  check(type(T0.ArtReport) == "function", "the theme exposes T.ArtReport")
end

-- The IDs live in the theme and nowhere else: no consumer restates one.
if type(T0) == "table" and type(T0.art) == "table" then
  local consumers = {
    "MightiePack/Window.lua",
    "MightiePack/Core.lua",
    "MightiePack/Modules/Touchstone/UI.lua",
    "MightiePack/Modules/Touchstone/UpgradesTab.lua",
  }
  for _, rel in ipairs(consumers) do
    local text = readFile(root .. "/" .. rel) or ""
    check(text ~= "", rel .. " is readable")
    for _, slot in ipairs(SLOTS) do
      local spec = T0.art[slot]
      if type(spec) == "table" then
        for _, id in ipairs({ spec.primary, spec.backup }) do
          check(text:find(tostring(id), 1, true) == nil,
            rel .. " does not restate the " .. slot .. " ID " .. tostring(id))
        end
      end
    end
  end
  -- And the wiring is really there: each surface reaches its slot
  -- through the seam, by name.
  local win = readFile(root .. "/MightiePack/Window.lua") or ""
  check(win:find('ArtFile("frameBorder")', 1, true) ~= nil,
    "the window frame reaches the frameBorder slot")
  check(win:find('ArtFile("sidebarBg")', 1, true) ~= nil,
    "the sidebar reaches the sidebarBg slot")
  check(win:find('ArtApply(hi, "tabHi")', 1, true) ~= nil,
    "the nav glow reaches the tabHi slot")
  check(win:find('ArtFile("closeButton")', 1, true) ~= nil,
    "the close button reaches the closeButton slot")
  local ui = readFile(root .. "/MightiePack/Modules/Touchstone/UI.lua") or ""
  check(ui:find('ArtApply(art, "medallion")', 1, true) ~= nil,
    "the medallion reaches the medallion slot")
  check(ui:find('ArtApply(art, "tileBg")', 1, true) ~= nil,
    "the tiles reach the tileBg slot")
  local upg = readFile(root .. "/MightiePack/Modules/Touchstone/UpgradesTab.lua") or ""
  check(upg:find('ArtFile("cardBorder")', 1, true) ~= nil,
    "the cards reach the cardBorder slot")
  local core = readFile(root .. "/MightiePack/Core.lua") or ""
  check(core:find('"texcheck"', 1, true) ~= nil,
    "the /mp texcheck subcommand is wired in Core.lua")
end

-- ── B1. A client that carries everything: primaries win ─────────────────
local TA = loadTheme(allKnown)
if type(TA) == "table" and type(TA.ArtFile) == "function" then
  for _, slot in ipairs(SLOTS) do
    check(TA.ArtFile(slot) == TA.art[slot].primary,
      slot .. ": a carried primary is the resolved file")
  end
  local lines = TA.ArtReport()
  check(#lines == #SLOTS, "the report is one line per slot")
  check(lines[1]:find("loaded", 1, true) ~= nil
    and lines[1]:find("(primary)", 1, true) ~= nil,
    "the report states a loaded primary as the one in use: " .. tostring(lines[1]))
  -- ArtApply on a carried slot sets the texture and answers true.
  local tex = { shown = false }
  function tex:SetTexture(id) self.texture = id return allKnown[id] == true end
  function tex:Hide() self.shown = false end
  function tex:Show() self.shown = true end
  check(TA.ArtApply(tex, "tileBg") == true, "ArtApply answers true on a carried slot")
  check(tex.texture == TA.art.tileBg.primary and tex.shown == true,
    "ArtApply sets the primary and shows the texture")
else
  check(false, "scenario B1 needs T.ArtFile")
end

-- ── B2. A client missing a slot's primary: its backup wins ───────────────
-- Per slot, with a file table holding ONLY that slot's backup: the two
-- border slots share each other's files as backups by design, so a
-- single "all backups" table cannot express "every primary missing" —
-- per-slot tables say exactly the thing being pinned.
if type(T0) == "table" and type(T0.art) == "table" then
  for _, slot in ipairs(SLOTS) do
    local only = { [T0.art[slot].backup] = true }
    local TB = loadTheme(only)
    if type(TB) == "table" and type(TB.ArtFile) == "function" then
      check(TB.ArtFile(slot) == TB.art[slot].backup,
        slot .. ": with the primary missing, the backup is the resolved file")
    else
      check(false, "scenario B2 needs T.ArtFile (" .. slot .. ")")
    end
  end
  -- The report's wording for the shape, on the sidebar slot (whose
  -- primary is no other slot's backup, so one table can hold the case).
  local TB = loadTheme({ [T0.art.sidebarBg.backup] = true })
  if type(TB) == "table" and type(TB.ArtReport) == "function" then
    local line
    for _, l in ipairs(TB.ArtReport()) do
      if l:find("Sidebar backdrop", 1, true) then line = l end
    end
    check(line ~= nil and line:find("MISSING", 1, true) ~= nil
      and line:find("(backup)", 1, true) ~= nil,
      "the report names the missing primary and the backup in use: " .. tostring(line))
  else
    check(false, "scenario B2's report leg needs T.ArtReport")
  end
else
  check(false, "scenario B2 needs the registration")
end

-- ── B3. A client carrying nothing: the fallback is total ────────────────
local TC = loadTheme({})
if type(TC) == "table" and type(TC.ArtFile) == "function" then
  for _, slot in ipairs(SLOTS) do
    check(TC.ArtFile(slot) == nil,
      slot .. ": an uncarried slot resolves to nil (the fallback contract)")
  end
  local lines = TC.ArtReport()
  check(lines[1]:find("using the pack's own art (fallback)", 1, true) ~= nil,
    "the report states the fallback plainly: " .. tostring(lines[1]))
  local tex = { shown = true }
  function tex:SetTexture(id) self.texture = id return false end
  function tex:Hide() self.shown = false end
  function tex:Show() self.shown = true end
  check(TC.ArtApply(tex, "medallion") == false,
    "ArtApply answers false on an uncarried slot")
  check(tex.shown == false and tex.texture == nil,
    "ArtApply hides the art texture and sets nothing — the current art stands")
else
  check(false, "scenario B3 needs T.ArtFile")
end

_G.CreateFrame = nil

if failed == 0 then
  print("phase2_art_spec: ok")
else
  print(("phase2_art_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
