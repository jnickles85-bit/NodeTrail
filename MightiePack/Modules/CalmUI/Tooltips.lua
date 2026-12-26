-- MightiePack Calm UI — Smoked Walnut & Double Gold Tooltip skin.
-- Draws BACKGROUND/BORDER textures directly on each tooltip so the backdrop
-- always renders strictly behind tooltip text even at frame level 0 or after
-- Blizzard re-levels GameTooltip. Never alters tooltip lines or fonts.

local _, pkg = ...
local C = pkg.CalmUI
local T = pkg.Theme
if type(C) ~= "table" or type(T) ~= "table" then return end

local TT = {}
C.Tooltips = TT
TT._backdropHooked = false

-- Private weak-keyed chrome registries (matches Nameplates.lua taint hygiene,
-- audit N-10): never write custom fields onto Blizzard tooltip/status-bar frames.
local SKINS = setmetatable({}, { __mode = "k" })
local BAR_SKINS = setmetatable({}, { __mode = "k" })

function TT.GetSkin(tt)
  return SKINS[tt]
end

function TT.GetBarSkin(sb)
  return BAR_SKINS[sb]
end

local TARGET_TOOLTIPS = {
  "GameTooltip",
  "ItemRefTooltip",
  "ShoppingTooltip1",
  "ShoppingTooltip2",
}

local function makeBorderSet(host, inset, r, g, b, a)
  local set = {}
  local function edge()
    if type(host.CreateTexture) ~= "function" then return nil end
    local ok, tex = pcall(host.CreateTexture, host, nil, "BORDER")
    if not ok or type(tex) ~= "table" then return nil end
    if type(tex.SetColorTexture) == "function" then
      pcall(tex.SetColorTexture, tex, r, g, b, a)
    end
    return tex
  end
  local top, bot, left, right = edge(), edge(), edge(), edge()
  if top and type(top.SetPoint) == "function" then
    pcall(top.SetPoint, top, "TOPLEFT", host, "TOPLEFT", inset, -inset)
    pcall(top.SetPoint, top, "TOPRIGHT", host, "TOPRIGHT", -inset, -inset)
    if type(top.SetHeight) == "function" then pcall(top.SetHeight, top, 1) end
  end
  if bot and type(bot.SetPoint) == "function" then
    pcall(bot.SetPoint, bot, "BOTTOMLEFT", host, "BOTTOMLEFT", inset, inset)
    pcall(bot.SetPoint, bot, "BOTTOMRIGHT", host, "BOTTOMRIGHT", -inset, inset)
    if type(bot.SetHeight) == "function" then pcall(bot.SetHeight, bot, 1) end
  end
  if left and type(left.SetPoint) == "function" then
    pcall(left.SetPoint, left, "TOPLEFT", host, "TOPLEFT", inset, -inset)
    pcall(left.SetPoint, left, "BOTTOMLEFT", host, "BOTTOMLEFT", inset, inset)
    if type(left.SetWidth) == "function" then pcall(left.SetWidth, left, 1) end
  end
  if right and type(right.SetPoint) == "function" then
    pcall(right.SetPoint, right, "TOPRIGHT", host, "TOPRIGHT", -inset, -inset)
    pcall(right.SetPoint, right, "BOTTOMRIGHT", host, "BOTTOMRIGHT", -inset, inset)
    if type(right.SetWidth) == "function" then pcall(right.SetWidth, right, 1) end
  end
  set.top, set.bot, set.left, set.right = top, bot, left, right
  return set
end

local function muteNineSlice(tt)
  local ns = type(tt) == "table" and tt.NineSlice or nil
  if type(ns) == "table" and type(ns.SetAlpha) == "function" then
    pcall(ns.SetAlpha, ns, 0)
  end
end

local function skinStatusBar()
  local sb = rawget(_G, "GameTooltipStatusBar")
  if type(sb) ~= "table" or BAR_SKINS[sb] then return end
  if type(sb.CreateTexture) ~= "function" then return end
  local okT, bg = pcall(sb.CreateTexture, sb, nil, "BACKGROUND")
  if okT and type(bg) == "table" then
    local r, g, b, a = T.Craft("barCavity", 1)
    if type(bg.SetColorTexture) == "function" then pcall(bg.SetColorTexture, bg, r, g, b, a) end
    if type(bg.SetPoint) == "function" then
      pcall(bg.SetPoint, bg, "TOPLEFT", sb, "TOPLEFT", -1, 1)
      pcall(bg.SetPoint, bg, "BOTTOMRIGHT", sb, "BOTTOMRIGHT", 1, -1)
    end
  end
  local gr, gg, gb, ga = T.Craft("goldDim", 1)
  local border = makeBorderSet(sb, -1, gr, gg, gb, ga)
  BAR_SKINS[sb] = { _bg = bg, _border = border, _isLayerBg = true }
end

local function ensureBackdropHook()
  if TT._backdropHooked then return end
  TT._backdropHooked = true
  local hsf = rawget(_G, "hooksecurefunc")
  if type(hsf) == "function" and type(rawget(_G, "SharedTooltip_SetBackdropStyle")) == "function" then
    pcall(hsf, "SharedTooltip_SetBackdropStyle", function(tt)
      if C.IsSubEnabled("tooltips") and type(tt) == "table" and SKINS[tt] then
        muteNineSlice(tt)
      end
    end)
  end
end

function TT.SkinTooltip(tt)
  if not C.IsSubEnabled("tooltips") then
    return false
  end
  if type(tt) ~= "table" then
    return false
  end
  muteNineSlice(tt)
  ensureBackdropHook()
  if not SKINS[tt] then
    if type(tt.CreateTexture) ~= "function" then return false end
    local skin = { _isLayerBg = true }
    local okB, bg = pcall(tt.CreateTexture, tt, nil, "BACKGROUND")
    if okB and type(bg) == "table" then
      local r, g, b, a = T.Craft("woodDeep", 0.94)
      if type(bg.SetColorTexture) == "function" then pcall(bg.SetColorTexture, bg, r, g, b, a) end
      if type(bg.SetAllPoints) == "function" then pcall(bg.SetAllPoints, bg, tt) end
      skin._bg = bg
    end
    local or1, og1, ob1, oa1 = T.Craft("gold", 1)
    skin._outer = makeBorderSet(tt, 0, or1, og1, ob1, oa1)
    local ir1, ig1, ib1, ia1 = T.Craft("goldDim", 1)
    skin._inner = makeBorderSet(tt, 3, ir1, ig1, ib1, ia1)
    SKINS[tt] = skin
    if type(tt.HookScript) == "function" then
      pcall(tt.HookScript, tt, "OnShow", function(self)
        if C.IsSubEnabled("tooltips") then
          muteNineSlice(self)
        end
      end)
    end
  end
  return true
end

function TT.ApplyAll()
  if not C.IsSubEnabled("tooltips") then return false end
  for _, name in ipairs(TARGET_TOOLTIPS) do
    local tt = rawget(_G, name)
    if type(tt) == "table" then
      TT.SkinTooltip(tt)
    end
  end
  skinStatusBar()
  return true
end

C.RegisterSub("tooltips", {
  needsReloadOnDisable = true,
  Enable = TT.ApplyAll,
  Apply = TT.ApplyAll,
  Disable = function() end,
})
