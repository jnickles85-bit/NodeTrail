-- forager_button_gate_spec.lua — design §7.4 / R4: the profession-
-- window buttons.
--
--   * the integration is fail-quiet: without the trade-skill selection
--     surface there is nothing to attach to, and attaching says so
--     instead of erroring;
--   * a button appears beside a reagent ONLY when the module covers
--     that material (floor or a recorded find) — no dead buttons;
--   * clicking it lands the lookup on that material and opens the
--     pack window on the Forager tab (FG.OpenLookup's contract).
--
-- The 1.60.1 trade-skill frame's real row structure cannot be verified
-- from outside the client (design §9); this spec pins the module's side
-- of the contract against the legacy surface the pack's .luacheckrc
-- already anticipates, with every client call guarded in the module.
--
-- Fails on unmodified main: Modules/Forager does not exist there.

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

-- ── Client surface: buttons, the trade-skill frame, its reagents ───────
local function newButton()
  local b = { shown = false, scripts = {} }
  function b:Show() self.shown = true end
  function b:Hide() self.shown = false end
  function b:SetPoint(...) self.point = { ... } end
  function b:ClearAllPoints() self.point = nil end
  function b:SetSize() end
  function b:SetScript(n, fn) self.scripts[n] = fn end
  function b:CreateFontString()
    local fs = {}
    function fs:SetPoint() end
    function fs:SetText(t) self.text = t end
    return fs
  end
  return b
end
CreateFrame = function() return newButton() end

TradeSkillFrame = {}
local reagents = { [1] = "Mageweave Cloth", [2] = "Felcloth", [3] = "Mooncloth" }
for i = 1, 8 do
  _G["TradeSkillReagent" .. i] = {}
end
GetTradeSkillSelectionIndex = function() return 7 end
GetTradeSkillReagentInfo = function(_, i) return reagents[i] end

local pkg = {}
local function loadFile(path)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

loadFile("Modules/Forager/Data.lua")
loadFile("Modules/Forager/Core.lua")
local FG = pkg.Forager
check(type(FG) == "table", "pkg.Forager exists")

ForagerDB = nil

-- ── Fail-quiet: no selection surface, no attach, no error ──────────────
check(FG.AttachReagentButtons() == false,
  "without TradeSkillFrame_SetSelection there is nothing to attach to")

local hooked = nil
hooksecurefunc = function(name, fn) hooked = { name = name, fn = fn } end
TradeSkillFrame_SetSelection = function() end
check(FG.AttachReagentButtons() == true, "with the surface present, the hook attaches")
check(type(hooked) == "table" and hooked.name == "TradeSkillFrame_SetSelection",
  "the hook is on the selection surface")

-- ── Coverage decides the buttons ───────────────────────────────────────
hooked.fn()
local b1, b2, b3 = FG._reagentButtons[1], FG._reagentButtons[2], FG._reagentButtons[3]
check(type(b1) == "table" and b1.shown == true and b1._material == "Mageweave Cloth",
  "a covered reagent (Mageweave Cloth, floor zones) gets its button")
check(type(b2) == "table" and b2.shown == false,
  "Felcloth — in the guide but with no floor and no find — gets no button yet")
check(type(b3) == "table" and b3.shown == false,
  "a material outside the guide gets no button")

-- A find covers it: the same refresh now shows Felcloth's button.
FG.RecordFind("Felcloth", { zone = "Felwood", x = 0.5, y = 0.5 })
FG.RefreshReagentButtons()
check(b2.shown == true and b2._material == "Felcloth",
  "once the player has found Felcloth, its button appears")

-- ── The click lands the lookup ─────────────────────────────────────────
local openedTab = nil
pkg.Window = { Open = function(tab) openedTab = tab end }
b1.scripts.OnClick(b1)
check(FG.SelectedMaterial() == "Mageweave Cloth",
  "clicking lands the lookup on the reagent's material")
check(openedTab == "forager", "and opens the pack window on the Forager tab")

if failed == 0 then
  print("forager_button_gate_spec: ok")
else
  print(("forager_button_gate_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
