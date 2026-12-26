-- Calm UI Task 4: Smoked Walnut & Double Gold Tooltips and Chat frame skins.

local function loadChunk(path, ...)
  local chunk, err = loadfile(path)
  assert(chunk, "loadfile(" .. path .. "): " .. tostring(err))
  return chunk(...)
end

_G.MightiePackDB = nil
_G.SlashCmdList = {}
_G.DEFAULT_CHAT_FRAME = { AddMessage = function() end }

local setFontCalls = 0
local channelColorCalls = 0
_G.ChangeChatColor = function() channelColorCalls = channelColorCalls + 1 end

local function makeFrame(name, lvl)
  local textures = {}
  local f = {
    _name = name,
    _level = lvl or 10,
    _shown = true,
    _textures = textures,
    _points = {},
    _scripts = {},
  }
  function f:GetFrameLevel() return self._level end
  function f:SetFrameLevel(l) self._level = l end
  function f:GetFrameStrata() return "MEDIUM" end
  function f:SetFrameStrata(s) self._strata = s end
  function f:SetAllPoints(target) self._allPoints = target end
  function f:ClearAllPoints() self._points = {} end
  function f:SetPoint(...) self._points[#self._points + 1] = { ... } end
  function f:SetHeight(h) self._h = h end
  function f:SetWidth(w) self._w = w end
  function f:Show() self._shown = true end
  function f:Hide() self._shown = false end
  function f:SetAlpha(a) self._alpha = a end
  function f:SetFont() setFontCalls = setFontCalls + 1 end
  function f:HookScript(ev, fn) self._scripts[ev] = fn end
  function f:CreateTexture(_, layer)
    local t = { _layer = layer, _points = {} }
    function t:SetColorTexture(r, g, b, a) t._r, t._g, t._b, t._a = r, g, b, a end
    function t:SetAllPoints(target) t._allPoints = target end
    function t:ClearAllPoints() t._points = {} end
    function t:SetPoint(...) t._points[#t._points + 1] = { ... } end
    function t:SetHeight(h) t._h = h end
    function t:SetWidth(w) t._w = w end
    function t:Show() t._shown = true end
    function t:Hide() t._shown = false end
    textures[#textures + 1] = t
    return t
  end
  return f
end

local createdFrames = {}
_G.CreateFrame = function(_, name, parent)
  local f = makeFrame(name or ("Anon" .. (#createdFrames + 1)), parent and parent._level or 10)
  f._parent = parent
  createdFrames[#createdFrames + 1] = f
  return f
end

-- Review #3: GameTooltip at frame level 0 uses BACKGROUND textures directly (never an opaque child frame at level 0 covering text!).
_G.GameTooltip = makeFrame("GameTooltip", 0)
_G.GameTooltip.NineSlice = makeFrame("GameTooltipNineSlice", 1)
_G.GameTooltipStatusBar = makeFrame("GameTooltipStatusBar", 0)
_G.ChatFrame1 = makeFrame("ChatFrame1", 0)
_G.ChatFrame1Tab = makeFrame("ChatFrame1Tab", 1)
_G.NUM_CHAT_WINDOWS = 1

local pkg = {}
loadChunk("MightiePack/ErrorHandler.lua", "MightiePack", pkg)
loadChunk("MightiePack/Core.lua", "MightiePack", pkg)
loadChunk("MightiePack/Modules.lua", "MightiePack", pkg)
loadChunk("MightiePack/Theme.lua", "MightiePack", pkg)
loadChunk("MightiePack/Modules/CalmUI/Core.lua", "MightiePack", pkg)
loadChunk("MightiePack/Modules/CalmUI/Tooltips.lua", "MightiePack", pkg)
loadChunk("MightiePack/Modules/CalmUI/Chat.lua", "MightiePack", pkg)

local fails = 0
local function check(cond, msg)
  if not cond then
    io.stderr:write("FAIL: " .. msg .. "\n")
    fails = fails + 1
  end
end

local C = pkg.CalmUI
local T = pkg.Theme

-- Master OFF -> SkinTooltip & SkinChatFrame do nothing.
createdFrames = {}
check(C.Tooltips.SkinTooltip(_G.GameTooltip) == false, "Tooltips OFF returns false without skinning")
check(C.Chat.SkinChatFrame(_G.ChatFrame1, _G.ChatFrame1Tab) == false, "Chat OFF returns false without skinning")
check(#createdFrames == 0, "zero frames created by chrome skins while master OFF")

-- Enable master -> skin GameTooltip & ChatFrame1.
pkg.SetModuleEnabled("CalmUI", true)
check(C.Tooltips.ApplyAll() == true, "Tooltips.ApplyAll returns true when enabled")
local ttSkin = C.Tooltips.GetSkin(_G.GameTooltip)
check(ttSkin ~= nil, "GameTooltip skin stored in weak-keyed registry")
check(rawget(_G.GameTooltip, "_calmSkin") == nil, "GameTooltip frame table is NOT mutated with _calmSkin (N-10)")
local sbSkin = C.Tooltips.GetBarSkin(_G.GameTooltipStatusBar)
check(sbSkin ~= nil, "GameTooltipStatusBar skin stored in weak-keyed registry")
check(rawget(_G.GameTooltipStatusBar, "_calmBarSkin") == nil,
  "GameTooltipStatusBar frame table is NOT mutated with _calmBarSkin (N-10)")
check(_G.GameTooltip.NineSlice._alpha == 0, "GameTooltip NineSlice muted cleanly")
local wr, wg, wb = T.Craft("woodDeep", 0.94)
local bg = ttSkin and ttSkin._bg
check(bg and math.abs(bg._r - wr) < 0.005 and math.abs(bg._g - wg) < 0.005 and math.abs(bg._b - wb) < 0.005,
  "GameTooltip backdrop uses Theme woodDeep craft colour")
check(ttSkin and ttSkin._outer ~= nil and ttSkin._inner ~= nil,
  "GameTooltip has double gold outer+inner border")

check(C.Chat.SkinChatFrame(_G.ChatFrame1, _G.ChatFrame1Tab) == true, "SkinChatFrame returns true when enabled")
local chSkin = C.Chat.GetFrameSkin(_G.ChatFrame1)
local tabSkin = C.Chat.GetTabSkin(_G.ChatFrame1Tab)
check(chSkin ~= nil, "ChatFrame1 skin stored in weak-keyed registry")
check(rawget(_G.ChatFrame1, "_calmSkin") == nil, "ChatFrame1 frame table is NOT mutated with _calmSkin (N-10)")
check(chSkin and chSkin._isLayerBg == true, "Chat backdrop uses direct BACKGROUND layer (safe even at frame level 0)")
check(ttSkin and ttSkin._isLayerBg == true, "Tooltip backdrop uses direct BACKGROUND layer (safe even at frame level 0)")
check(tabSkin ~= nil and tabSkin._bg ~= nil, "ChatFrame1Tab walnut/gold skin stored in weak-keyed registry")
check(rawget(_G.ChatFrame1Tab, "_calmTabBg") == nil and rawget(_G.ChatFrame1Tab, "_calmTabEdge") == nil,
  "ChatFrame1Tab frame table is NOT mutated with _calmTabBg/_calmTabEdge (N-10)")
check(channelColorCalls == 0, "Chat skin never calls ChangeChatColor")
check(setFontCalls == 0, "Tooltips and Chat skins make ZERO SetFont calls (Fonts owns fonts)")

if fails > 0 then
  io.stderr:write(string.format("calm_ui_chrome_spec: %d failure(s)\n", fails))
  os.exit(1)
end
print("calm_ui_chrome_spec: ok")
