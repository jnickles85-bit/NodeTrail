-- MightiePack Calm UI — Smoked Walnut & Double Gold Chat frame & tab skin.
-- Draws BACKGROUND/BORDER textures directly on ChatFrame1..N so text always
-- sits above the walnut fill even at frame level 0. Differentiates active vs.
-- idle tabs via FCFTab_UpdateColors. Never recolors chat channels or fonts.

local _, pkg = ...
local C = pkg.CalmUI
local T = pkg.Theme
if type(C) ~= "table" or type(T) ~= "table" then return end

local CH = {}
C.Chat = CH
CH._tabHooked = false

-- Private weak-keyed chrome registries (matches Nameplates.lua taint hygiene,
-- audit N-10): never write custom fields onto Blizzard ChatFrame/Tab tables.
local FRAME_SKINS = setmetatable({}, { __mode = "k" })
local TAB_SKINS = setmetatable({}, { __mode = "k" })

function CH.GetFrameSkin(frame)
  return FRAME_SKINS[frame]
end

function CH.GetTabSkin(tab)
  return TAB_SKINS[tab]
end

local TAB_ART_KEYS = {
  "Left", "Middle", "Right",
  "ActiveLeft", "ActiveMiddle", "ActiveRight",
  "HighlightLeft", "HighlightMiddle", "HighlightRight",
}

local function makeBorderSet(host, pad, r, g, b, a)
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
    pcall(top.SetPoint, top, "TOPLEFT", host, "TOPLEFT", -pad, pad)
    pcall(top.SetPoint, top, "TOPRIGHT", host, "TOPRIGHT", pad, pad)
    if type(top.SetHeight) == "function" then pcall(top.SetHeight, top, 1) end
  end
  if bot and type(bot.SetPoint) == "function" then
    pcall(bot.SetPoint, bot, "BOTTOMLEFT", host, "BOTTOMLEFT", -pad, -pad)
    pcall(bot.SetPoint, bot, "BOTTOMRIGHT", host, "BOTTOMRIGHT", pad, -pad)
    if type(bot.SetHeight) == "function" then pcall(bot.SetHeight, bot, 1) end
  end
  if left and type(left.SetPoint) == "function" then
    pcall(left.SetPoint, left, "TOPLEFT", host, "TOPLEFT", -pad, pad)
    pcall(left.SetPoint, left, "BOTTOMLEFT", host, "BOTTOMLEFT", -pad, -pad)
    if type(left.SetWidth) == "function" then pcall(left.SetWidth, left, 1) end
  end
  if right and type(right.SetPoint) == "function" then
    pcall(right.SetPoint, right, "TOPRIGHT", host, "TOPRIGHT", pad, pad)
    pcall(right.SetPoint, right, "BOTTOMRIGHT", host, "BOTTOMRIGHT", pad, -pad)
    if type(right.SetWidth) == "function" then pcall(right.SetWidth, right, 1) end
  end
  set.top, set.bot, set.left, set.right = top, bot, left, right
  return set
end

local function paintTabState(tab, selected)
  local ts = type(tab) == "table" and TAB_SKINS[tab] or nil
  if not ts or not ts._bg then return end
  local r, g, b, a
  if selected then
    r, g, b, a = T.Craft("wood", 0.94)
  else
    r, g, b, a = T.Craft("woodDeep", 0.78)
  end
  if type(ts._bg.SetColorTexture) == "function" then
    pcall(ts._bg.SetColorTexture, ts._bg, r, g, b, a)
  end
  if ts._edge and type(ts._edge.SetColorTexture) == "function" then
    local er, eg, eb, ea = T.Craft(selected and "gold" or "goldDim", 1)
    pcall(ts._edge.SetColorTexture, ts._edge, er, eg, eb, ea)
  end
end

local function skinTab(tab)
  if type(tab) ~= "table" or TAB_SKINS[tab] then return end
  for _, k in ipairs(TAB_ART_KEYS) do
    local reg = tab[k]
    if type(reg) == "table" and type(reg.SetAlpha) == "function" then
      pcall(reg.SetAlpha, reg, 0)
    end
  end
  if type(tab.CreateTexture) ~= "function" then return end
  local ok, bg = pcall(tab.CreateTexture, tab, nil, "BACKGROUND")
  if not ok or type(bg) ~= "table" then return end
  if type(bg.SetPoint) == "function" then
    pcall(bg.SetPoint, bg, "TOPLEFT", tab, "TOPLEFT", 2, -4)
    pcall(bg.SetPoint, bg, "BOTTOMRIGHT", tab, "BOTTOMRIGHT", -2, 0)
  end
  local ts = { _bg = bg }
  local okE, edge = pcall(tab.CreateTexture, tab, nil, "BORDER")
  if okE and type(edge) == "table" then
    if type(edge.SetPoint) == "function" then
      pcall(edge.SetPoint, edge, "TOPLEFT", bg, "TOPLEFT", 0, 0)
      pcall(edge.SetPoint, edge, "TOPRIGHT", bg, "TOPRIGHT", 0, 0)
    end
    if type(edge.SetHeight) == "function" then pcall(edge.SetHeight, edge, 1) end
    ts._edge = edge
  end
  TAB_SKINS[tab] = ts
  paintTabState(tab, true)
end

local function ensureTabHook()
  if CH._tabHooked then return end
  CH._tabHooked = true
  local hsf = rawget(_G, "hooksecurefunc")
  if type(hsf) == "function" and type(rawget(_G, "FCFTab_UpdateColors")) == "function" then
    pcall(hsf, "FCFTab_UpdateColors", function(tab, selected)
      if C.IsSubEnabled("chat") and type(tab) == "table" and TAB_SKINS[tab] then
        paintTabState(tab, selected == true)
      end
    end)
  end
end

function CH.SkinChatFrame(frame, tab)
  if not C.IsSubEnabled("chat") then
    return false
  end
  if type(frame) ~= "table" then
    return false
  end
  ensureTabHook()
  if not FRAME_SKINS[frame] then
    if type(frame.CreateTexture) ~= "function" then return false end
    local skin = { _isLayerBg = true }
    local okB, bg = pcall(frame.CreateTexture, frame, nil, "BACKGROUND")
    if okB and type(bg) == "table" then
      local r, g, b, a = T.Craft("woodDeep", 0.94)
      if type(bg.SetColorTexture) == "function" then pcall(bg.SetColorTexture, bg, r, g, b, a) end
      if type(bg.SetPoint) == "function" then
        pcall(bg.SetPoint, bg, "TOPLEFT", frame, "TOPLEFT", -6, 6)
        pcall(bg.SetPoint, bg, "BOTTOMRIGHT", frame, "BOTTOMRIGHT", 6, -6)
      end
      skin._bg = bg
    end
    local or1, og1, ob1, oa1 = T.Craft("gold", 1)
    skin._outer = makeBorderSet(frame, 6, or1, og1, ob1, oa1)
    local ir1, ig1, ib1, ia1 = T.Craft("goldDim", 1)
    skin._inner = makeBorderSet(frame, 3, ir1, ig1, ib1, ia1)
    FRAME_SKINS[frame] = skin
  end
  if type(tab) == "table" then
    skinTab(tab)
  end
  return true
end

function CH.ApplyAll()
  if not C.IsSubEnabled("chat") then return false end
  local n = tonumber(rawget(_G, "NUM_CHAT_WINDOWS")) or 10
  for i = 1, n do
    local frame = rawget(_G, "ChatFrame" .. i)
    local tab = rawget(_G, "ChatFrame" .. i .. "Tab")
    if type(frame) == "table" then
      CH.SkinChatFrame(frame, tab)
    end
  end
  return true
end

C.RegisterSub("chat", {
  needsReloadOnDisable = true,
  Enable = CH.ApplyAll,
  Apply = CH.ApplyAll,
  Disable = function() end,
})
