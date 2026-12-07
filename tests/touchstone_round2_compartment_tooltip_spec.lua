-- touchstone_round2_compartment_tooltip_spec.lua — Jia round-2 audit VB-4.
--
-- THE COMPARTMENT'S OnLeave MUST ONLY HIDE A TOOLTIP IT OWNS.
--
-- The addon-compartment entry's funcOnEnter parks GameTooltip on the
-- compartment button; its funcOnLeave hid GameTooltip UNCONDITIONALLY.
-- GameTooltip is a shared surface: if anything else has taken it over
-- between enter and leave (another addon's hover, a re-anchor by the
-- client's own UI), the compartment's leave slammed a tooltip it no
-- longer owned shut. The fix asks the tooltip who owns it and only hides
-- it when the answer is still the compartment button.
--   C1 enter then leave, still the owner  -> the tooltip hides (unchanged).
--   C2 enter, another surface takes over, then leave -> the tooltip is
--      NOT hidden. FAILS pre-fix.
--
-- Run from the repo root:
--   lua5.1 tests/touchstone_round2_compartment_tooltip_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

-- The tooltip, modelled with the one fact under test: who owns it now.
local tooltip = { _owner = nil, _hides = 0 }
function tooltip:SetOwner(owner) self._owner = owner end
function tooltip:GetOwner() return self._owner end
function tooltip:AddLine() end
function tooltip:Show() end
function tooltip:Hide() self._hides = self._hides + 1 end
_G.GameTooltip = tooltip

-- The compartment: captures the entry the module registers.
local entry
_G.AddonCompartmentFrame = {
  RegisterAddon = function(self, e) entry = e end,
}

local chunk, err = loadfile(root .. "/MightiePack/Modules/Touchstone/Integration.lua")
check(chunk ~= nil, "loadfile Integration.lua: " .. tostring(err))
if not chunk then os.exit(1) end
local okLoad, loadErr = pcall(chunk, "MightiePack", {})
check(okLoad, "load Integration.lua: " .. tostring(loadErr))

local SF = _G.StatForge
check(type(SF) == "table" and type(SF.RegisterCompartment) == "function",
  "the integration module loads")
if type(SF) ~= "table" or type(SF.RegisterCompartment) ~= "function" then
  io.stderr:write("cannot continue without the integration module\n")
  os.exit(1)
end

check(SF.RegisterCompartment() == true, "the compartment entry registers")
check(type(entry) == "table" and type(entry.funcOnEnter) == "function"
  and type(entry.funcOnLeave) == "function",
  "the entry carries funcOnEnter and funcOnLeave")
if type(entry) ~= "table" then os.exit(1) end

local btn = { name = "compartment button" }
local other = { name = "someone else's anchor" }

-- C1: our tooltip, our leave — hides, as it always has.
entry.funcOnEnter(btn)
check(tooltip._owner == btn, "C1 funcOnEnter parks the tooltip on the button")
entry.funcOnLeave(btn)
check(tooltip._hides == 1, "C1 funcOnLeave hides the tooltip it still owns")

-- C2: enter, then another surface takes the tooltip, then leave — the
-- tooltip must survive.
entry.funcOnEnter(btn)
tooltip:SetOwner(other)   -- another addon's hover re-anchors it
entry.funcOnLeave(btn)
check(tooltip._hides == 1,
  "C2 funcOnLeave does NOT hide a tooltip another surface now owns")

if failed > 0 then
  io.stderr:write(tostring(failed) .. " of " .. tostring(checks) .. " check(s) failed\n")
  os.exit(1)
end
print("touchstone_round2_compartment_tooltip_spec: ok (" .. tostring(checks) .. " checks)")
