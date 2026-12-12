-- kit_tooltip_spec.lua — audit Hark-A-05 review legs.
--
-- T.Tooltip / T.HideTooltip (Theme.lua) replaced the eight identical
-- GameTooltip blocks in Pack Settings. The helper's contract, driven
-- against a recording GameTooltip:
--   * SetOwner(owner, "ANCHOR_RIGHT"), SetText(title), one wrapped
--     AddLine in the theme's text colour for a non-empty body, Show;
--   * a nil/empty body adds no line; a nil owner does nothing;
--   * HideTooltip hides; with no GameTooltip both are no-ops.

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

-- Minimal client for Theme.lua: font objects + a frame factory whose
-- widgets tolerate every kit call (the page_header_spec pattern).
local function newWidget(kind)
  local w = { _kind = kind, _scripts = {} }
  local mt = { __index = function()
    return function() return nil end
  end }
  setmetatable(w, mt)
  w.SetScript = function(self, k, f) self._scripts[k] = f end
  w.GetScript = function(self, k) return self._scripts[k] end
  return w
end
CreateFrame = function(kind) return newWidget(kind) end
GetBuildInfo = function() return "1.60.1", "71309", "Dec 4 2026", 16001 end

local calls = {}
GameTooltip = {
  SetOwner = function(self, owner, anchor)
    calls[#calls + 1] = { "SetOwner", owner, anchor }
  end,
  SetText = function(self, t) calls[#calls + 1] = { "SetText", t } end,
  AddLine = function(self, t, r, g, b, wrap)
    calls[#calls + 1] = { "AddLine", t, r, g, b, wrap }
  end,
  Show = function(self) calls[#calls + 1] = { "Show" } end,
  Hide = function(self) calls[#calls + 1] = { "Hide" } end,
}

local pkg = {}
local chunk = assert(loadfile(root .. "/MightiePack/Theme.lua"))
chunk("MightiePack", pkg)
local T = pkg.Theme
check(type(T) == "table" and type(T.Tooltip) == "function",
  "T.Tooltip exists")

local owner = newWidget("Button")
T.Tooltip(owner, "Gear for", "Which spec Touchstone scores.")
check(#calls == 4, "a full tooltip makes four calls (got " .. #calls .. ")")
check(calls[1][1] == "SetOwner" and calls[1][2] == owner
  and calls[1][3] == "ANCHOR_RIGHT", "the owner and anchor are stated")
check(calls[2][1] == "SetText" and calls[2][2] == "Gear for",
  "the title is the tooltip text")
check(calls[3][1] == "AddLine" and calls[3][2] == "Which spec Touchstone scores."
  and calls[3][6] == true, "the body is one wrapped line")
local tr, tg, tb = T.R("text")
check(calls[3][3] == tr and calls[3][4] == tg and calls[3][5] == tb,
  "the body takes the theme's text colour")
check(calls[4][1] == "Show", "the tooltip shows last")

calls = {}
T.Tooltip(owner, "Title only", nil)
check(#calls == 3 and calls[3][1] == "Show",
  "a nil body adds no line")
calls = {}
T.Tooltip(owner, "Title only", "")
check(#calls == 3, "an empty body adds no line")
calls = {}
T.Tooltip(nil, "T", "B")
check(#calls == 0, "a nil owner does nothing")

calls = {}
T.HideTooltip()
check(#calls == 1 and calls[1][1] == "Hide", "HideTooltip hides")

local saved = GameTooltip
GameTooltip = nil
T.Tooltip(owner, "T", "B")
T.HideTooltip()
GameTooltip = saved
check(true, "no GameTooltip: both helpers are quiet no-ops")

if failed > 0 then
  io.stderr:write("kit_tooltip_spec: " .. failed .. " failure(s)\n")
  os.exit(1)
end
print("kit_tooltip_spec: all checks passed")
