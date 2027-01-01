local addonName, pkg = ...

-- In-game bug report and idea popups: a selectable EditBox the player
-- copies with Ctrl+C. WoW addons cannot write the clipboard and cannot
-- post to Discord; this file never pretends otherwise.
--
-- Permanent Discord invites for testers who are not yet in the server.
-- Leave nil until Mightie provides one that does not expire; the popup
-- hint then just names the channel.
pkg.BUG_DISCORD_INVITE = nil
pkg.IDEA_DISCORD_INVITE = nil

local IDEA_AREA_CHOICE = "NodeTrail / Touchstone / Skinning / General"
local IDEA_AREA_ALIASES = {
  nodetrail = "NodeTrail",
  nt = "NodeTrail",
  node = "NodeTrail",
  touchstone = "Touchstone",
  ts = "Touchstone",
  skinning = "Skinning",
  skin = "Skinning",
  general = "General",
  pack = "General",
  mightiepack = "General",
  umbrella = "General",
}

local function safeStr(v)
  if type(v) ~= "string" then return nil end
  if v == "" then return nil end
  return v
end

-- The popup's metrics are the theme's size tokens (Theme.lua's T.size),
-- read through this guarded lookup: the shipped TOC loads Theme.lua
-- before this file, but a Theme-less harness loads this file alone, and
-- there the fallback IS the token's value (the tokenisation batch's
-- rule: the number lives in the theme, the guard keeps the file
-- loadable without it).
-- The no-theme harness values for the two theme numbers this file
-- reads inline (the shipped order always has the theme): the popup's
-- backdrop alpha and the fallback edit box's font size. Named once so
-- they cannot drift from each other; the tokens are T.alpha.popup and
-- T.size.editFont.
local POPUP_ALPHA_FALLBACK = 0.97
local EDIT_FONT_FALLBACK = 13

local function sizeToken(key, fallback)
  local T = pkg.Theme
  if type(T) == "table" and type(T.size) == "table"
    and type(T.size[key]) == "number" then
    return T.size[key]
  end
  return fallback
end

local function sanitize(text)
  if type(pkg.Sanitize) == "function" then
    local ok, s = pcall(pkg.Sanitize, text)
    if ok then return s end
  end
  return tostring(text or "")
end

local function addonVersion()
  -- The pack version through the ONE token strip (audit round 2, B11):
  -- PackVersion maps the packager token to "dev" and removes the tag's v,
  -- so this report can never print "@project-version@" or a doubled v.
  if type(pkg.PackVersion) == "function" then
    local ok, v = pcall(pkg.PackVersion)
    if ok and safeStr(v) then return v end
  end
  if type(pkg.GetAddOnMeta) == "function" then
    local ok, v = pcall(pkg.GetAddOnMeta, addonName or "MightiePack", "Version")
    if ok and safeStr(v) then return v end
  end
  if type(C_AddOns) == "table" and type(C_AddOns.GetAddOnMetadata) == "function" then
    local ok, v = pcall(C_AddOns.GetAddOnMetadata, addonName or "MightiePack", "Version")
    if ok and safeStr(v) then
      if v:find("^@.*@$") then return "dev" end
      return v
    end
  end
  if type(GetAddOnMetadata) == "function" then
    local ok, v = pcall(GetAddOnMetadata, addonName or "MightiePack", "Version")
    if ok and safeStr(v) then
      if v:find("^@.*@$") then return "dev" end
      return v
    end
  end
  return "unknown"
end

-- GetBuildInfo: standard is (version, build, date, tocversion). The Forever
-- client has also been observed to return (major, minor, patch, build, ...).
local function clientBits()
  local version, build, interface = "unknown", "unknown", "unknown"
  if type(GetBuildInfo) == "function" then
    local ok, a, b, c, d = pcall(GetBuildInfo)
    if ok then
      if type(a) == "string" and a:find("%d+%.%d+") then
        version = a
        if b ~= nil and tostring(b) ~= "" then build = tostring(b) end
        if d ~= nil and tostring(d) ~= "" then interface = tostring(d) end
      elseif type(a) == "string" and type(b) == "string" and type(c) == "string"
        and a ~= "" and not a:find("%s") then
        version = a .. "." .. b .. "." .. c
        if d ~= nil and tostring(d) ~= "" then build = tostring(d) end
      else
        if safeStr(a) then version = a end
        if b ~= nil and tostring(b) ~= "" then build = tostring(b) end
        if d ~= nil and tostring(d) ~= "" then interface = tostring(d) end
      end
    end
  end
  if interface == "unknown" and type(pkg.GetAddOnMeta) == "function" then
    local ok, i = pcall(pkg.GetAddOnMeta, addonName or "MightiePack", "Interface")
    if ok and safeStr(i) then interface = i end
  end
  return version, build, interface
end

local function enabledModules()
  local names = {}
  if type(pkg.moduleOrder) == "table" and type(pkg.IsModuleEnabled) == "function" then
    for _, name in ipairs(pkg.moduleOrder) do
      local ok, on = pcall(pkg.IsModuleEnabled, name)
      if ok and on then
        local title = name
        local def = pkg.modules and pkg.modules[name]
        if type(def) == "table" and safeStr(def.title) then
          title = def.title
        end
        names[#names + 1] = title
      end
    end
  end
  if #names == 0 then return "none" end
  return table.concat(names, ", ")
end

-- Class and level only. Names and realms are never written here.
local function characterLine()
  local class = "unknown"
  if type(UnitClass) == "function" then
    local ok, a, b = pcall(UnitClass, "player")
    if ok then
      local loc, token = safeStr(a), safeStr(b)
      if loc and token then
        if loc == loc:upper() and token ~= token:upper() then
          class = token
        else
          class = loc
        end
      else
        class = loc or token or "unknown"
      end
    end
  end
  local level = "unknown"
  if type(UnitLevel) == "function" then
    local ok, lvl = pcall(UnitLevel, "player")
    if ok and type(lvl) == "number" then
      level = tostring(lvl)
    end
  end
  return class .. " " .. level
end

local function zoneLine()
  local zone = "unknown"
  if type(GetRealZoneText) == "function" then
    local ok, z = pcall(GetRealZoneText)
    if ok and safeStr(z) then zone = z end
  end
  local mapId
  if type(C_Map) == "table" and type(C_Map.GetBestMapForUnit) == "function" then
    local ok, id = pcall(C_Map.GetBestMapForUnit, "player")
    if ok and (type(id) == "number" or (type(id) == "string" and id ~= "")) then
      mapId = tostring(id)
    end
  end
  if mapId then
    return zone .. " (" .. mapId .. ")"
  end
  return zone
end

local function firstLines(text, n)
  local out = {}
  for line in tostring(text or ""):gmatch("[^\r\n]+") do
    if not line:match("^stack traceback") then
      out[#out + 1] = line
      if #out >= n then break end
    end
  end
  return table.concat(out, "\n")
end

local function looksLikeOurError(text)
  return tostring(text or ""):find("MightiePack", 1, true) ~= nil
end

local function fromBugGrabber()
  if type(BugGrabber) ~= "table" then return nil end
  local db
  if type(BugGrabber.GetDB) == "function" then
    local ok, r = pcall(BugGrabber.GetDB, BugGrabber)
    if ok then db = r end
  end
  if type(db) ~= "table" and type(BugGrabber.errors) == "table" then
    db = BugGrabber.errors
  end
  if type(db) ~= "table" then return nil end
  for i = #db, 1, -1 do
    local e = db[i]
    local msg, stack = "", ""
    if type(e) == "table" then
      msg = tostring(e.message or e.error or e.err or "")
      stack = tostring(e.stack or e.stacktrace or "")
    elseif type(e) == "string" then
      msg = e
    end
    local combined = msg .. "\n" .. stack
    if looksLikeOurError(combined) then
      local body = firstLines(sanitize(msg), 8)
      local extra = firstLines(sanitize(stack), 6)
      if extra ~= "" then
        body = body .. "\n" .. extra
      end
      return body
    end
  end
  return nil
end

local function luaErrorText()
  -- The pack's own capture first (S5-05): it is a module-local in
  -- ErrorHandler.lua, written only during THIS session, while
  -- BugGrabber's store persists across sessions — so when both hold a
  -- pack error, BugGrabber's may be last session's, and the fresh
  -- caught error the dev wrappers just surfaced would never show.
  -- BugGrabber stays the fallback for errors the capture never saw
  -- (thrown before the handler installed, or in another session).
  local captured
  if type(pkg.GetCapturedLuaError) == "function" then
    local okC, e = pcall(pkg.GetCapturedLuaError)
    if okC then captured = e end
  end
  if safeStr(captured) then return captured end
  local grabbed
  local ok, r = pcall(fromBugGrabber)
  if ok then grabbed = r end
  if safeStr(grabbed) then return grabbed end
  return "none"
end

function pkg.CopyHint()
  local hint = "Press Ctrl+C to copy, then paste in #mightiepack-bugs on Discord"
  local invite = pkg.BUG_DISCORD_INVITE
  if type(invite) == "string" and invite ~= "" then
    hint = hint .. ": " .. invite
  end
  return hint
end

function pkg.IdeaCopyHint()
  local hint = "Press Ctrl+C to copy, then paste it into #mightiepack-ideas."
  local invite = pkg.IDEA_DISCORD_INVITE
  if type(invite) == "string" and invite ~= "" then
    hint = hint .. ": " .. invite
  end
  return hint
end

function pkg.BuildBugReport()
  local ok, text = pcall(function()
    local version = addonVersion()
    local ver, build, interface = clientBits()
    local err = luaErrorText()
    local errBlock
    if err == "none" then
      errBlock = "Lua error: none"
    else
      errBlock = "Lua error:\n" .. err
    end
    return table.concat({
      "MightiePack bug report",
      "Addon version: " .. version,
      "Client version: " .. ver .. " (build " .. build .. ", interface " .. interface .. ")",
      "Module(s): " .. enabledModules(),
      "Character: " .. characterLine(),
      "Zone/map: " .. zoneLine(),
      "Steps to reproduce:",
      "",
      "Expected:",
      "",
      "Actual:",
      "",
      errBlock,
      "Screenshot: (attach in Discord)",
    }, "\n")
  end)
  if ok and type(text) == "string" then
    return text
  end
  return "MightiePack bug report\nAddon version: unknown\n(report builder failed)\nSteps to reproduce:\n\nExpected:\n\nActual:\n\nLua error: unknown\nScreenshot: (attach in Discord)"
end

-- Map a /mp idea argument to a single area, or the choice list when
-- missing/unknown. Only the first token of the rest is considered
-- (e.g. `/mp idea nodetrail please` fills NodeTrail). Never echoes the
-- raw argument (it is player-typed).
function pkg.ParseIdeaArea(arg)
  local s = safeStr(arg)
  if not s then return IDEA_AREA_CHOICE end
  local token = s:match("^%s*(%S+)")
  if not token then return IDEA_AREA_CHOICE end
  token = token:lower()
  return IDEA_AREA_ALIASES[token] or IDEA_AREA_CHOICE
end

function pkg.BuildIdeaReport(areaArg)
  local ok, text = pcall(function()
    local version = addonVersion()
    local ver, build, interface = clientBits()
    local area = pkg.ParseIdeaArea(areaArg)
    return table.concat({
      "**MightiePack idea**",
      "Addon version: " .. version,
      "Client version: " .. ver .. " (build " .. build .. ", interface " .. interface .. ")",
      "Area: " .. area,
      "",
      "What would you like:",
      "",
      "Why / what problem it solves:",
      "",
      "Nice-to-have details:",
    }, "\n")
  end)
  if ok and type(text) == "string" then
    return text
  end
  return "**MightiePack idea**\nAddon version: unknown\n(report builder failed)\nArea: " .. IDEA_AREA_CHOICE .. "\n\nWhat would you like:\n\nWhy / what problem it solves:\n\nNice-to-have details:"
end

-- Shared, combat-safe copy popup (plain Frame + EditBox, no secure
-- templates or SetAttribute). Creation is idempotent per key. Escape
-- and OnHide clear focus so the EditBox cannot trap the keyboard.
local copyPopups = {}

local function ensureCopyPopup(key, opts)
  local p = copyPopups[key]
  if p and p.frame then
    return p
  end
  p = {}
  -- The pack theme (QW4): this popup's palette comes from the same
  -- tokens as the window's. Resolved per build, guarded everywhere —
  -- a missing theme degrades the flat fallback, never errors.
  local T = pkg.Theme

  local parent = rawget(_G, "UIParent")
  local okF, created = pcall(CreateFrame, "Frame", opts.frameName, parent, "BackdropTemplate")
  if not okF or not created then
    created = CreateFrame("Frame", opts.frameName, parent)
  end
  local frame = created
  -- Hide at birth (audit round 2, B5): a frame is born shown, and the build
  -- below is long — a popup that throws midway must not leave a visible
  -- half-built frame on screen. It is hidden again at the end of a complete
  -- build, and shown only by openCopyPopup.
  if type(frame.Hide) == "function" then pcall(frame.Hide, frame) end
  p.frame = frame
  local popupW = sizeToken("popupW", 520)
  local popupH = sizeToken("popupH", 460)
  -- Size with both SetSize and SetWidth/SetHeight: some 16001 paths
  -- implement only one of them.
  if type(frame.SetSize) == "function" then pcall(frame.SetSize, frame, popupW, popupH) end
  if type(frame.SetWidth) == "function" then pcall(frame.SetWidth, frame, popupW) end
  if type(frame.SetHeight) == "function" then pcall(frame.SetHeight, frame, popupH) end
  if type(frame.SetPoint) == "function" then frame:SetPoint("CENTER") end
  -- The Settings / Interface Options canvas is itself a DIALOG (often
  -- toplevel). A plain DIALOG popup without SetToplevel sits under it, so
  -- clicks and keyboard go to Options and a second Close from that window
  -- can show through the empty inner area. Prefer FULLSCREEN_DIALOG.
  if type(frame.SetFrameStrata) == "function" then
    if not pcall(frame.SetFrameStrata, frame, "FULLSCREEN_DIALOG") then
      pcall(frame.SetFrameStrata, frame, "DIALOG")
    end
  end
  if type(frame.SetToplevel) == "function" then pcall(frame.SetToplevel, frame, true) end
  if type(frame.SetFrameLevel) == "function" then pcall(frame.SetFrameLevel, frame, 100) end
  if type(frame.SetMovable) == "function" then pcall(frame.SetMovable, frame, true) end
  if type(frame.EnableMouse) == "function" then pcall(frame.EnableMouse, frame, true) end
  if type(frame.RegisterForDrag) == "function" then pcall(frame.RegisterForDrag, frame, "LeftButton") end
  if type(frame.SetScript) == "function" then
    frame:SetScript("OnDragStart", function(self)
      if type(self.StartMoving) == "function" then self:StartMoving() end
    end)
    frame:SetScript("OnDragStop", function(self)
      if type(self.StopMovingOrSizing) == "function" then self:StopMovingOrSizing() end
    end)
  end
  -- The craft skin (Concept A Phase 4): the popup takes the window's own
  -- anatomy — fill drawn from the rounded panel art, tinted the same deep
  -- panel the flat fill used, and a ring of panel-edge slices in the card
  -- line gold — when the Touchstone body's art path is available. The
  -- tints are the theme's tokens (QW4): the fill is "bg" at the window's
  -- opacity, the ring is the craft card-line gold (goldDim). If the art
  -- cannot be resolved, the flat backdrop below stands.
  local skinned = false
  local SFg = rawget(_G, "StatForge")
  local skinPieces = {}
  local function claimedAssetPath(name)
    if type(T) ~= "table" or type(T.AssetPath) ~= "function" then return nil end
    local okP, path = pcall(T.AssetPath, name)
    if not okP or type(path) ~= "string" or path == "" then return nil end
    if type(pkg.assetRoot) ~= "string" or pkg.assetRoot == "" then
      return nil
    end
    if path:sub(1, #pkg.assetRoot) ~= pkg.assetRoot then return nil end
    return path
  end
  local fillPath = claimedAssetPath("panel-fill.tga")
  local ringPath = claimedAssetPath("panel-edge.tga")
  if fillPath and ringPath and type(frame.CreateTexture) == "function" then
    local okSkin = pcall(function()
      local T3, CORNER = 1 / 3, T.size.artCorner
      local function slice(host, layer, path, coords, point, relPoint,
                           x, y, w, h, point2, relPoint2, x2, y2, r, g, b, a)
        local t = host:CreateTexture(nil, layer)
        t:SetTexture(path)
        t:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
        t:SetVertexColor(r, g, b, a)
        if w then t:SetSize(w, h) end
        t:SetPoint(point, host, relPoint, x, y)
        if point2 then t:SetPoint(point2, host, relPoint2, x2, y2) end
        skinPieces[#skinPieces + 1] = t
        return t
      end
      local FR, FG, FB, FA = T.R("bg", (type(T.alpha) == "table" and T.alpha.popup) or POPUP_ALPHA_FALLBACK)
      slice(frame, "BACKGROUND", fillPath, { 0, T3, 0, T3 }, "TOPLEFT", "TOPLEFT", 0, 0, CORNER, CORNER, nil, nil, nil, nil, FR, FG, FB, FA)
      slice(frame, "BACKGROUND", fillPath, { 2 * T3, 1, 0, T3 }, "TOPRIGHT", "TOPRIGHT", 0, 0, CORNER, CORNER, nil, nil, nil, nil, FR, FG, FB, FA)
      slice(frame, "BACKGROUND", fillPath, { 0, T3, 2 * T3, 1 }, "BOTTOMLEFT", "BOTTOMLEFT", 0, 0, CORNER, CORNER, nil, nil, nil, nil, FR, FG, FB, FA)
      slice(frame, "BACKGROUND", fillPath, { 2 * T3, 1, 2 * T3, 1 }, "BOTTOMRIGHT", "BOTTOMRIGHT", 0, 0, CORNER, CORNER, nil, nil, nil, nil, FR, FG, FB, FA)
      slice(frame, "BACKGROUND", fillPath, { T3, 2 * T3, 0, T3 }, "TOPLEFT", "TOPLEFT", CORNER, 0, nil, nil, "TOPRIGHT", "TOPRIGHT", -CORNER, 0, FR, FG, FB, FA):SetHeight(CORNER)
      slice(frame, "BACKGROUND", fillPath, { T3, 2 * T3, 2 * T3, 1 }, "BOTTOMLEFT", "BOTTOMLEFT", CORNER, 0, nil, nil, "BOTTOMRIGHT", "BOTTOMRIGHT", -CORNER, 0, FR, FG, FB, FA):SetHeight(CORNER)
      slice(frame, "BACKGROUND", fillPath, { 0, T3, T3, 2 * T3 }, "TOPLEFT", "TOPLEFT", 0, -CORNER, nil, nil, "BOTTOMLEFT", "BOTTOMLEFT", 0, CORNER, FR, FG, FB, FA):SetWidth(CORNER)
      slice(frame, "BACKGROUND", fillPath, { 2 * T3, 1, T3, 2 * T3 }, "TOPRIGHT", "TOPRIGHT", 0, -CORNER, nil, nil, "BOTTOMRIGHT", "BOTTOMRIGHT", 0, CORNER, FR, FG, FB, FA):SetWidth(CORNER)
      slice(frame, "BACKGROUND", fillPath, { T3, 2 * T3, T3, 2 * T3 }, "TOPLEFT", "TOPLEFT", CORNER, -CORNER, nil, nil, "BOTTOMRIGHT", "BOTTOMRIGHT", -CORNER, CORNER, FR, FG, FB, FA)
      local RR, RG, RB = T.Craft("goldDim")
      slice(frame, "BORDER", ringPath, { 0, T3, 0, T3 }, "TOPLEFT", "TOPLEFT", 0, 0, CORNER, CORNER, nil, nil, nil, nil, RR, RG, RB, 1)
      slice(frame, "BORDER", ringPath, { 2 * T3, 1, 0, T3 }, "TOPRIGHT", "TOPRIGHT", 0, 0, CORNER, CORNER, nil, nil, nil, nil, RR, RG, RB, 1)
      slice(frame, "BORDER", ringPath, { 0, T3, 2 * T3, 1 }, "BOTTOMLEFT", "BOTTOMLEFT", 0, 0, CORNER, CORNER, nil, nil, nil, nil, RR, RG, RB, 1)
      slice(frame, "BORDER", ringPath, { 2 * T3, 1, 2 * T3, 1 }, "BOTTOMRIGHT", "BOTTOMRIGHT", 0, 0, CORNER, CORNER, nil, nil, nil, nil, RR, RG, RB, 1)
      slice(frame, "BORDER", ringPath, { T3, 2 * T3, 0, T3 }, "TOPLEFT", "TOPLEFT", CORNER, 0, nil, nil, "TOPRIGHT", "TOPRIGHT", -CORNER, 0, RR, RG, RB, 1):SetHeight(CORNER)
      slice(frame, "BORDER", ringPath, { T3, 2 * T3, 2 * T3, 1 }, "BOTTOMLEFT", "BOTTOMLEFT", CORNER, 0, nil, nil, "BOTTOMRIGHT", "BOTTOMRIGHT", -CORNER, 0, RR, RG, RB, 1):SetHeight(CORNER)
      slice(frame, "BORDER", ringPath, { 0, T3, T3, 2 * T3 }, "TOPLEFT", "TOPLEFT", 0, -CORNER, nil, nil, "BOTTOMLEFT", "BOTTOMLEFT", 0, CORNER, RR, RG, RB, 1):SetWidth(CORNER)
      slice(frame, "BORDER", ringPath, { 2 * T3, 1, T3, 2 * T3 }, "TOPRIGHT", "TOPRIGHT", 0, -CORNER, nil, nil, "BOTTOMRIGHT", "BOTTOMRIGHT", 0, CORNER, RR, RG, RB, 1):SetWidth(CORNER)
      p.ringDrawn = true
    end)
    skinned = okSkin and p.ringDrawn == true
    if not skinned then
      -- Roll back the partial 9-slice (audit round 2, B5): pieces drawn
      -- before the failure are hidden, so the flat fallback below never
      -- paints over a half-drawn skin.
      for _, t in ipairs(skinPieces) do
        if type(t) == "table" then
          if type(t.Hide) == "function" then pcall(t.Hide, t) end
          if type(t.SetTexture) == "function" then pcall(t.SetTexture, t, nil) end
        end
      end
      skinPieces = {}
      p.ringDrawn = nil
    end
  end
  if not skinned and type(frame.SetBackdrop) == "function"
    and type(T) == "table" and type(T.tex) == "table"
    and type(T.R) == "function" then
    pcall(frame.SetBackdrop, frame, {
      -- AC-N7 (card t_ea66cd84): the same unresolved path the main window had.
      -- On the owner's client UI-DialogBox-Background paints nothing, so this
      -- popup was see-through too. T.tex.solid (WHITE8X8) resolves there and
      -- is tinted by SetBackdropColor below.
      bgFile = T.tex.solid,
      edgeFile = T.tex.edge,
      tile = false, edgeSize = 1,
      insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    -- The tint the comment above always promised and the code never made:
    -- the theme's "bg" (the redesign's deep panel), at window opacity,
    -- and its "border" for the edge (QW4 — the values are the tokens').
    if type(frame.SetBackdropColor) == "function" then
      local r, g, b, a = T.R("bg", (type(T.alpha) == "table" and T.alpha.popup) or POPUP_ALPHA_FALLBACK)
      pcall(frame.SetBackdropColor, frame, r, g, b, a)
    end
    if type(frame.SetBackdropBorderColor) == "function" then
      local r, g, b, a = T.R("border", 1)
      pcall(frame.SetBackdropBorderColor, frame, r, g, b, a)
    end
  end

  local titleFont = (type(T) == "table" and type(T.font) == "table"
    and T.font.display) or "GameFontNormalLarge"
  local title = frame:CreateFontString(nil, "OVERLAY", titleFont)
  -- The pack's heading serif, like every other heading in the window
  -- (QW8): the body's own applier, guarded — a client without it keeps
  -- the font object the title was created with.
  -- Prefer the pack's own heading applier, which survives Touchstone being
  -- disabled or inert; fall back to the vendored one only when it is absent
  -- or declines (returns false).
  local headingApplied = false
  if type(T) == "table" and type(T.HeadingFont) == "function" then
    local okH, res = pcall(T.HeadingFont, title)
    headingApplied = okH and res ~= false
  end
  if not headingApplied and type(SFg) == "table"
    and type(SFg.ApplyHeadingFont) == "function" then
    pcall(SFg.ApplyHeadingFont, title)
  end
  title:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -16)
  title:SetText(opts.title)

  local popupEditW = sizeToken("popupEditW", 488)
  local popupEditH = sizeToken("popupEditH", 320)
  local hintFont = (type(T) == "table" and type(T.font) == "table"
    and T.font.hint) or "GameFontHighlightSmall"
  local hintFS = frame:CreateFontString(nil, "OVERLAY", hintFont)
  hintFS:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -40)
  hintFS:SetWidth(popupEditW)
  p.hintFS = hintFS

  -- The edit box is the kit's now (audit A-05): T.EditBox owns the
  -- font cascade a templateless box needs on this client, the text
  -- colour and the escape plumbing; the popup keeps its anchors and
  -- its size (the layout is the popup's own).
  local edit = nil
  if type(T) == "table" and type(T.EditBox) == "function" then
    edit = T.EditBox(frame, {
      name = opts.editName,
      onEscape = function()
        if type(frame.Hide) == "function" then frame:Hide() end
      end,
    })
  end
  if type(edit) ~= "table" then
    -- Without the theme (a harness shape, never the shipped TOC
    -- order) the box is built raw, with the font cascade's spine:
    -- a client font object, else the box's own file stated directly
    -- at the same size the kit's token carries.
    edit = CreateFrame("EditBox", opts.editName, frame)
    if type(edit) == "table" then
      local applied = false
      if type(edit.SetFontObject) == "function" then
        for _, fontName in ipairs({ "ChatFontNormal", "GameFontHighlight", "GameFontNormal" }) do
          local font = rawget(_G, fontName)
          if font ~= nil and pcall(edit.SetFontObject, edit, font) then
            applied = true
            break
          end
        end
      end
      if not applied and type(edit.SetFont) == "function" then
        pcall(edit.SetFont, edit, "Fonts\\FRIZQT__.TTF",
          (type(T) == "table" and type(T.size) == "table" and T.size.editFont) or EDIT_FONT_FALLBACK, "")
      end
      if type(edit.SetTextColor) == "function" then
        -- Plain white, stated as values (never a literal triple at
        -- the call site — the token guard's rule, audit round 2 V-B).
        local wr, wg, wb, wa = 1, 1, 1, 1
        pcall(edit.SetTextColor, edit, wr, wg, wb, wa)
      end
      if type(edit.EnableMouse) == "function" then pcall(edit.EnableMouse, edit, true) end
      if type(edit.EnableKeyboard) == "function" then pcall(edit.EnableKeyboard, edit, true) end
      if type(edit.SetMultiLine) == "function" then pcall(edit.SetMultiLine, edit, true) end
      if type(edit.SetAutoFocus) == "function" then pcall(edit.SetAutoFocus, edit, false) end
      if type(edit.SetTextInsets) == "function" then
        local ins = sizeToken("editInset", 6)
        pcall(edit.SetTextInsets, edit, ins, ins, ins, ins)
      end
      if type(edit.SetScript) == "function" then
        edit:SetScript("OnEscapePressed", function(self)
          if type(self.ClearFocus) == "function" then self:ClearFocus() end
          if type(frame.Hide) == "function" then frame:Hide() end
        end)
      end
    end
  end
  if type(edit) == "table" then
    -- Dual-anchor so a multiline EditBox still has a real rect if SetHeight
    -- is ignored. Leave a row at the bottom for the single Close button.
    edit:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -72)
    edit:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -16, 48)
    if type(edit.SetSize) == "function" then pcall(edit.SetSize, edit, popupEditW, popupEditH) end
    if type(edit.SetWidth) == "function" then pcall(edit.SetWidth, edit, popupEditW) end
    if type(edit.SetHeight) == "function" then pcall(edit.SetHeight, edit, popupEditH) end
    p.editBox = edit
  end
  if type(frame.SetScript) == "function" then
    frame:SetScript("OnHide", function()
      if edit and type(edit.ClearFocus) == "function" then
        edit:ClearFocus()
      end
    end)
  end

  -- Exactly one Close button (named, so tests can count it). Do not also
  -- create a UIPanelCloseButton.
  local closeBtn = nil
  if type(T) == "table" and type(T.Button) == "function" then
    closeBtn = T.Button(frame, "Close", {
      name = opts.frameName .. "Close",
      onClick = function() frame:Hide() end,
    })
  end
  if type(closeBtn) ~= "table" then
    -- Without the theme, the template button the kit replaced.
    closeBtn = CreateFrame("Button", opts.frameName .. "Close", frame, "UIPanelButtonTemplate")
    if type(closeBtn) == "table" then
      if type(closeBtn.SetText) == "function" then pcall(closeBtn.SetText, closeBtn, "Close") end
      if type(closeBtn.SetScript) == "function" then
        pcall(closeBtn.SetScript, closeBtn, "OnClick", function() frame:Hide() end)
      end
    end
  end
  local btnW = sizeToken("popupCloseW", 96)
  local btnH = 24
  if type(T) == "table" and type(T.space) == "table"
    and type(T.space.lg) == "number" then
    btnH = T.space.lg
  end
  local btnGap = 8
  if type(T) == "table" and type(T.space) == "table"
    and type(T.space.sm) == "number" then
    btnGap = T.space.sm
  end

  if opts.showSelectAll == true then
    local function selectAllClick()
      if type(edit) == "table" then
        if type(edit.SetFocus) == "function" then pcall(edit.SetFocus, edit) end
        if type(edit.HighlightText) == "function" then pcall(edit.HighlightText, edit) end
      end
    end
    local selectAllBtn = nil
    if type(T) == "table" and type(T.Button) == "function" then
      selectAllBtn = T.Button(frame, "Select All", {
        name = opts.frameName .. "SelectAll",
        onClick = selectAllClick,
      })
    end
    if type(selectAllBtn) ~= "table" then
      selectAllBtn = CreateFrame("Button", opts.frameName .. "SelectAll", frame, "UIPanelButtonTemplate")
      if type(selectAllBtn) == "table" then
        if type(selectAllBtn.SetText) == "function" then pcall(selectAllBtn.SetText, selectAllBtn, "Select All") end
        if type(selectAllBtn.SetScript) == "function" then
          pcall(selectAllBtn.SetScript, selectAllBtn, "OnClick", selectAllClick)
        end
      end
    end
    local halfShift = (btnW + btnGap) / 2
    if type(selectAllBtn) == "table" then
      selectAllBtn:SetPoint("BOTTOM", frame, "BOTTOM", -halfShift, 16)
      if type(selectAllBtn.SetSize) == "function" then
        pcall(selectAllBtn.SetSize, selectAllBtn, btnW, btnH)
      end
      p.selectAllBtn = selectAllBtn
    end
    if type(closeBtn) == "table" then
      closeBtn:SetPoint("BOTTOM", frame, "BOTTOM", halfShift, 16)
      if type(closeBtn.SetSize) == "function" then
        pcall(closeBtn.SetSize, closeBtn, btnW, btnH)
      end
      p.closeBtn = closeBtn
    end
  elseif type(closeBtn) == "table" then
    closeBtn:SetPoint("BOTTOM", frame, "BOTTOM", 0, 16)
    if type(closeBtn.SetSize) == "function" then
      pcall(closeBtn.SetSize, closeBtn, btnW, btnH)
    end
    p.closeBtn = closeBtn
  end

  if type(frame.Hide) == "function" then
    pcall(frame.Hide, frame)
  end

  if type(tinsert) == "function" and type(UISpecialFrames) == "table" then
    pcall(tinsert, UISpecialFrames, opts.frameName)
  end

  copyPopups[key] = p
  return p
end

-- The two popups both sit at CENTER; opening one hides the other so
-- they never stack on top of each other.
local function hideOtherCopyPopups(exceptKey)
  for k, p in pairs(copyPopups) do
    if k ~= exceptKey and p and p.frame and type(p.frame.Hide) == "function" then
      pcall(p.frame.Hide, p.frame)
    end
  end
end

local function openCopyPopup(key, opts, text, failMsg)
  local ok, err = pcall(function()
    hideOtherCopyPopups(key)
    local p = ensureCopyPopup(key, opts)
    if p.editBox and type(p.editBox.SetText) == "function" then
      p.editBox:SetText(text)
    end
    if p.hintFS and type(p.hintFS.SetText) == "function" then
      if type(opts.hintFn) == "function" then
        pcall(p.hintFS.SetText, p.hintFS, opts.hintFn())
      elseif type(opts.hint) == "string" then
        pcall(p.hintFS.SetText, p.hintFS, opts.hint)
      end
    end
    if p.frame and type(p.frame.Show) == "function" then
      -- Re-assert strata/toplevel each open: the Options window may have
      -- raised itself since the frame was created.
      if type(p.frame.SetFrameStrata) == "function" then
        if not pcall(p.frame.SetFrameStrata, p.frame, "FULLSCREEN_DIALOG") then
          pcall(p.frame.SetFrameStrata, p.frame, "DIALOG")
        end
      end
      if type(p.frame.SetToplevel) == "function" then pcall(p.frame.SetToplevel, p.frame, true) end
      if type(p.frame.Raise) == "function" then pcall(p.frame.Raise, p.frame) end
      p.frame:Show()
    end
    if p.editBox and type(p.editBox.SetFocus) == "function" then
      pcall(p.editBox.SetFocus, p.editBox)
    end
    if p.editBox and type(p.editBox.HighlightText) == "function" then
      pcall(p.editBox.HighlightText, p.editBox)
    end
  end)
  if not ok and type(pkg.Print) == "function" then
    pkg.Print((failMsg or "could not open popup: ") .. tostring(err))
  end
end

function pkg.OpenCopyPopup(key, opts, text, failMsg)
  return openCopyPopup(key, opts, text, failMsg or "could not open popup: ")
end

function pkg.OpenBugReport()
  openCopyPopup("bug", {
    frameName = "MightiePackBugReportFrame",
    editName = "MightiePackBugReportEdit",
    title = "Report a bug",
    hintFn = pkg.CopyHint,
  }, pkg.BuildBugReport(), "could not open the bug report: ")
end

function pkg.OpenIdeaReport(areaArg)
  openCopyPopup("idea", {
    frameName = "MightiePackIdeaFrame",
    editName = "MightiePackIdeaEdit",
    title = "Suggest an idea",
    hintFn = pkg.IdeaCopyHint,
  }, pkg.BuildIdeaReport(areaArg), "could not open the idea form: ")
end

