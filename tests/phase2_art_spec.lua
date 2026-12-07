-- phase2_art_spec.lua — Phase 2 (Jeremy's go, Dec 5, 2026; fix pass the
-- same day, after his in-game verdict on the groundwork build).
--
-- The MasterCraft-style finish draws with the CLIENT'S OWN Blizzard art,
-- referenced by file ID and never shipped. After the fix pass the seven
-- slots come in three shapes, and this spec pins all three:
--
--   PROBED (frameBorder, sidebarBg, cardBorder, medallion): a numeric
--     primary AND backup file ID in Theme.lua's T.art, and nowhere else.
--     Resolution is a probe — T.ArtFile believes only SetTexture's own
--     `true` on a scratch texture. Primary carried -> primary; only
--     backup carried -> backup; neither -> nil, and T.ArtApply then
--     HIDES the art texture and answers false, so the caller keeps the
--     pack's current art and nothing renders blank.
--
--   FLAT BY CHOICE (tabHi): no IDs at all. Both texture picks for the
--     slot probed fine and depicted wrong on the owner's client (136580
--     rendered blue-teal; 130762, the dialog button's highlight, depicts
--     a red-toned streak — a probe proves a file loads, never what it
--     depicts). The owner's ruling closed the slot to files: its chosen
--     art is the flat gold plate itself, the tabGlow colour token
--     painted by T.ArtFlat — a plate that can never go missing. Like
--     the other by-choice slots, T.ArtFile resolves it to nil on every
--     client without probing; unlike them, ArtFlat then PAINTS it.
--
--   BY CHOICE (tileBg, closeButton): no IDs at all. The groundwork's
--     textures probed fine and rendered wrong (a red plate on the
--     tiles; a pale blue X on the close button), so these slots wear
--     the pack's own art BY CHOICE — T.ArtFile resolves them to nil on
--     every client without probing, and T.ArtReport's lines state the
--     choice instead of dressing it up as a fallback.
--
-- T.ArtReport states the outcome per slot, which is what `/mp texcheck`
-- prints for the owner's in-game verification.
--
-- On main (no T.art, no seam, no texcheck) every leg below fails. On
-- the groundwork build the fix-pass legs fail in their own shape: the
-- tiles and close button still carry IDs, the tab primary is the blue
-- one, and there is no ArtFlat and no by-choice report. On the fix-pass
-- build the flat-by-choice legs fail in theirs: the tab slot still
-- carries 130762 as a probed primary and its report dresses the plate
-- up as a mere backup.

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
    function t:SetColorTexture(r, g, b, a)
      self.colour = { r, g, b, a }
      return true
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
local PROBED = { "frameBorder", "sidebarBg", "cardBorder", "medallion" }
local CHOICE = { "tileBg", "closeButton" }

local function reportLine(T, label)
  for _, l in ipairs(T.ArtReport()) do
    if l:find(label, 1, true) then return l end
  end
  return nil
end

-- ── A. The registration ──────────────────────────────────────────────────
local allKnown = {}
local T0 = loadTheme(allKnown)
check(type(T0) == "table", "Theme.lua loads")
if type(T0) == "table" then
  check(type(T0.art) == "table", "the theme registers T.art")
  check(type(T0.artOrder) == "table" and #T0.artOrder == #SLOTS,
    "T.artOrder names every slot, once")
  if type(T0.art) == "table" then
    for _, slot in ipairs(PROBED) do
      local spec = T0.art[slot]
      check(type(spec) == "table", "slot registered: " .. slot)
      if type(spec) == "table" then
        check(type(spec.primary) == "number", slot .. ": primary is a file ID")
        check(type(spec.backup) == "number", slot .. ": backup is a file ID")
        check(spec.primary ~= spec.backup,
          slot .. ": the backup is a different file than the primary")
        check(type(spec.label) == "string" and spec.label ~= "",
          slot .. ": the slot carries its report label")
        check(spec.choice == nil, slot .. ": a probed slot is not a by-choice slot")
        if type(spec.primary) == "number" then
          allKnown[spec.primary] = true
          allKnown[spec.backup] = true
        end
      end
    end
    -- The tab glow: no file at all — the flat gold plate is the chosen
    -- art, named by its colour token.
    local tab = T0.art.tabHi
    check(type(tab) == "table", "slot registered: tabHi")
    if type(tab) == "table" then
      check(tab.primary == nil and tab.backup == nil,
        "tabHi: no file IDs — the flat plate is the chosen art, never a probed file")
      check(tab.choice == "flat", "tabHi: the slot is the flat plate by choice")
      check(tab.flat == "tabGlow", "tabHi: the flat plate names the tabGlow token")
      check(type(tab.note) == "string"
        and tab.note:find("by choice", 1, true) ~= nil
        and tab.note:find("flat gold plate", 1, true) ~= nil,
        "tabHi: the slot carries its honest report sentence")
      check(type(tab.label) == "string" and tab.label ~= "",
        "tabHi: the slot carries its report label")
    end
    check(type(T0.pack) == "table" and type(T0.pack.tabGlow) == "table",
      "the theme registers the tabGlow colour token the flat plate paints with")
    if type(T0.pack) == "table" and type(T0.pack.tabGlow) == "table" then
      -- The plate's alpha is the readability ruling (Dec 6, 2026): the
      -- current entry's word is dark (navActiveText / panelDeep) and
      -- sits on this plate, so the plate is a real gold plate — 0.88,
      -- not the 0.38 wash that read muddy brown over the dark sidebar
      -- and left the word dark on dark in game.
      check(T0.pack.tabGlow.alpha == 0.88,
        "tabGlow: the active plate's alpha is 0.88 — a real gold plate under the dark word")
    end
    -- The by-choice slots: a choice and a report sentence, no IDs.
    for _, slot in ipairs(CHOICE) do
      local spec = T0.art[slot]
      check(type(spec) == "table", "slot registered: " .. slot)
      if type(spec) == "table" then
        check(spec.choice == "pack", slot .. ": the slot is pack art by choice")
        check(spec.primary == nil and spec.backup == nil,
          slot .. ": a by-choice slot carries no file IDs")
        check(type(spec.note) == "string" and spec.note:find("by choice", 1, true) ~= nil,
          slot .. ": the slot carries its honest report sentence")
        check(type(spec.label) == "string" and spec.label ~= "",
          slot .. ": the slot carries its report label")
      end
    end
    check(type(T0.art.frameBorder) == "table"
      and type(T0.art.frameBorder.edge) == "number",
      "the frame slot states its backdrop edge size")
    check(type(T0.art.cardBorder) == "table"
      and type(T0.art.cardBorder.edge) == "number",
      "the card slot states its backdrop edge size")
  end
  check(type(T0.ArtFile) == "function", "the theme exposes T.ArtFile")
  check(type(T0.ArtApply) == "function", "the theme exposes T.ArtApply")
  check(type(T0.ArtFlat) == "function", "the theme exposes T.ArtFlat")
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
    for _, slot in ipairs(PROBED) do
      local spec = T0.art[slot]
      if type(spec) == "table" then
        for _, id in ipairs({ spec.primary, spec.backup }) do
          check(text:find(tostring(id), 1, true) == nil,
            rel .. " does not restate the " .. slot .. " ID " .. tostring(id))
        end
      end
    end
    local tab = T0.art.tabHi
    if type(tab) == "table" and type(tab.primary) == "number" then
      check(text:find(tostring(tab.primary), 1, true) == nil,
        rel .. " does not restate the tabHi ID " .. tostring(tab.primary))
    end
    -- The retired IDs are gone from every consumer too.
    for _, id in ipairs({ 136580, 130782, 130828, 312922, 384754, 384752, 384753, 130762 }) do
      check(text:find(tostring(id), 1, true) == nil,
        rel .. " does not restate the retired ID " .. id)
    end
  end
  -- And the wiring is really there: each surface reaches its slot
  -- through the seam, by name — and the closed slots are really closed.
  local win = readFile(root .. "/MightiePack/Window.lua") or ""
  check(win:find('ArtFile("frameBorder")', 1, true) ~= nil,
    "the window frame reaches the frameBorder slot")
  check(win:find('ArtFile("sidebarBg")', 1, true) ~= nil,
    "the sidebar reaches the sidebarBg slot")
  check(win:find('ArtApply(hi, "tabHi")', 1, true) ~= nil,
    "the nav glow reaches the tabHi slot")
  check(win:find('ArtFlat(hi, "tabHi")', 1, true) ~= nil,
    "the nav glow's flat plate is wired in the window")
  check(win:find('ArtFile("closeButton")', 1, true) == nil,
    "the close button no longer reaches for a texture file")
  check(win:find("UIPanelCloseButton", 1, true) ~= nil,
    "the close button is the client's template button")
  local ui = readFile(root .. "/MightiePack/Modules/Touchstone/UI.lua") or ""
  check(ui:find('ArtApply(art, "medallion")', 1, true) ~= nil,
    "the medallion reaches the medallion slot")
  check(ui:find("tileBg", 1, true) == nil,
    "the tiles no longer reach for a texture file")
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
  for _, slot in ipairs(PROBED) do
    check(TA.ArtFile(slot) == TA.art[slot].primary,
      slot .. ": a carried primary is the resolved file")
  end
  check(TA.ArtFile("tabHi") == nil,
    "tabHi: the flat plate is chosen on every client — no file resolves, even a carried one")
  for _, slot in ipairs(CHOICE) do
    check(TA.ArtFile(slot) == nil,
      slot .. ": a by-choice slot resolves to nil even on a full client")
  end
  local lines = TA.ArtReport()
  check(#lines == #SLOTS, "the report is one line per slot")
  check(lines[1]:find("loaded", 1, true) ~= nil
    and lines[1]:find("(primary)", 1, true) ~= nil,
    "the report states a loaded primary as the one in use: " .. tostring(lines[1]))
  local tabLine = reportLine(TA, "Active tab glow")
  check(tabLine ~= nil and tabLine:find("by choice", 1, true) ~= nil
    and tabLine:find("flat gold plate", 1, true) ~= nil
    and tabLine:find("fallback", 1, true) == nil,
    "the report states the tab glow's plate as a choice, never a fallback: "
      .. tostring(tabLine))
  for _, slot in ipairs(CHOICE) do
    local line = reportLine(TA, TA.art[slot].label)
    check(line ~= nil and line:find("by choice", 1, true) ~= nil
      and line:find("fallback", 1, true) == nil,
      slot .. ": the report states the choice, never a fallback: " .. tostring(line))
  end
  -- ArtApply on a carried slot sets the texture and answers true.
  local tex = { shown = false }
  function tex:SetTexture(id) self.texture = id return allKnown[id] == true end
  function tex:Hide() self.shown = false end
  function tex:Show() self.shown = true end
  check(TA.ArtApply(tex, "cardBorder") == true, "ArtApply answers true on a carried slot")
  check(tex.texture == TA.art.cardBorder.primary and tex.shown == true,
    "ArtApply sets the primary and shows the texture")
  -- ArtFlat paints the tab glow's plate even here: the plate is the
  -- slot's chosen art, not a stand-in for a missing file.
  local flat = { shown = true }
  function flat:SetTexture(id) self.texture = id return allKnown[id] == true end
  function flat:SetColorTexture(r, g, b, a) self.colour = { r, g, b, a } return true end
  function flat:Hide() self.shown = false end
  function flat:Show() self.shown = true end
  check(type(TA.ArtFlat) == "function" and TA.ArtFlat(flat, "tabHi") == true
    and type(flat.colour) == "table",
    "ArtFlat paints the tab glow's plate on a full client too — the choice, not a fallback")
  if type(flat.colour) == "table" then
    check(flat.colour[4] == 0.88,
      "ArtFlat paints the tabHi plate at the tabGlow alpha (0.88), end to end")
  end
  -- The scope of the plate fix, AS AMENDED by round-2 audit B17: the
  -- stated alpha originally applied in ArtFlat only, with T.R's craft
  -- resolution deliberately untouched. B17 reversed that scoping —
  -- the dead letter was the bug, not the plate — so T.R now resolves
  -- a craft token's stated alpha itself (theme_craft_alpha_spec pins
  -- the family), ArtFlat's private re-application is gone, and the
  -- plate above still paints the identical 0.88 end to end.
  check(select(4, TA.R("tabGlow")) == 0.88,
    "T.R resolves the tabGlow token's stated alpha itself (round-2 B17)")
else
  check(false, "scenario B1 needs T.ArtFile")
end

-- ── B2. A client missing a slot's primary: its backup wins ───────────────
-- Per slot, with a file table holding ONLY that slot's backup: the two
-- border slots share each other's files as backups by design, so a
-- single "all backups" table cannot express "every primary missing" —
-- per-slot tables say exactly the thing being pinned.
if type(T0) == "table" and type(T0.art) == "table" then
  for _, slot in ipairs(PROBED) do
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
    local line = reportLine(TB, "Sidebar backdrop")
    check(line ~= nil and line:find("MISSING", 1, true) ~= nil
      and line:find("(backup)", 1, true) ~= nil,
      "the report names the missing primary and the backup in use: " .. tostring(line))
  else
    check(false, "scenario B2's report leg needs T.ArtReport")
  end
else
  check(false, "scenario B2 needs the registration")
end

-- ── B2b. The tab glow's flat plate, by choice ────────────────────────────
-- The slot names no file, so no client state changes anything: no file
-- resolves, and the flat plate — a colour token, painted by ArtFlat —
-- is simply what the slot wears.
local TF = loadTheme({})
if type(TF) == "table" and type(TF.ArtFile) == "function" then
  check(TF.ArtFile("tabHi") == nil,
    "tabHi: the by-choice slot resolves to nil (the flat plate is not a file)")
  local tex = { shown = false }
  function tex:SetTexture(id) self.texture = id return false end
  function tex:SetColorTexture(r, g, b, a) self.colour = { r, g, b, a } return true end
  function tex:Hide() self.shown = false end
  function tex:Show() self.shown = true end
  check(type(TF.ArtFlat) == "function" and TF.ArtFlat(tex, "tabHi") == true,
    "ArtFlat paints the tab glow's flat plate")
  check(type(tex.colour) == "table" and tex.colour[1] > tex.colour[3],
    "the flat plate is a WARM gold (red over blue), not the retired teal")
  check(tex.shown == true, "ArtFlat shows the plate it painted")
  local line = reportLine(TF, "Active tab glow")
  check(line ~= nil and line:find("by choice", 1, true) ~= nil
    and line:find("flat gold plate", 1, true) ~= nil
    and line:find("MISSING", 1, true) == nil
    and line:find("fallback", 1, true) == nil,
    "the report states the plate as the choice — nothing probed, nothing missing: "
      .. tostring(line))
  -- ArtFlat is the tab glow's alone: probed and by-choice slots refuse.
  check(type(TF.ArtFlat) == "function" and TF.ArtFlat(tex, "medallion") == false,
    "ArtFlat refuses a probed slot (its backup is a file)")
  check(type(TF.ArtFlat) == "function" and TF.ArtFlat(tex, "tileBg") == false,
    "ArtFlat refuses a by-choice slot (it wears no plate at all)")
else
  check(false, "scenario B2b needs T.ArtFile")
end

-- ── B3. A client carrying nothing: the fallback is total ────────────────
local TC = loadTheme({})
if type(TC) == "table" and type(TC.ArtFile) == "function" then
  for _, slot in ipairs(PROBED) do
    check(TC.ArtFile(slot) == nil,
      slot .. ": an uncarried slot resolves to nil (the fallback contract)")
  end
  check(TC.ArtFile("tabHi") == nil,
    "tabHi: an uncarried slot resolves to nil (the fallback contract)")
  local tabLineC = reportLine(TC, "Active tab glow")
  check(tabLineC ~= nil and tabLineC:find("by choice", 1, true) ~= nil
    and tabLineC:find("fallback", 1, true) == nil,
    "tabHi: even on an empty client the report states the choice, not a fallback: "
      .. tostring(tabLineC))
  for _, slot in ipairs(CHOICE) do
    check(TC.ArtFile(slot) == nil,
      slot .. ": a by-choice slot resolves to nil on an empty client too")
    local line = reportLine(TC, TC.art[slot].label)
    check(line ~= nil and line:find("by choice", 1, true) ~= nil
      and line:find("fallback", 1, true) == nil,
      slot .. ": even on an empty client the report states the choice, not a fallback: "
        .. tostring(line))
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
