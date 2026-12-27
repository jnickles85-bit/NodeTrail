-- options_inert_row_spec.lua — round-2 audit B3: a module that
-- REFUSED to run must not show as ticked and on in Pack Settings.
--
-- The defect: when the standalone Touchstone folder is installed, the
-- module's Enable refuses and sets def.inert — but SyncOptionsRows
-- read only the SAVED setting. Saved on + refused in fact rendered
-- as: box ticked, state word "on", and the Gear-for sub-row shown, a
-- row claiming a running module that never started.
--
-- What this pins, driving the real refusal (MightiePackTouchstoneSkip
-- set, EnableModules, then SyncOptionsRows). The detection record the
-- harness installs on pkg.TouchstoneDetection models Bootstrap.detect()
-- faithfully (audit round 2, B13 reads it as a second witness):
-- present = true with the detector's path when the standalone is
-- installed, present = false when a detector answers "absent", and
-- present = nil with path "unknown" when no detector exists:
--   * the saved setting keeps its meaning — IsModuleEnabled still
--     answers true; the running state is a SEPARATE check
--     (pkg.IsModuleInert);
--   * the row reflects the running state: box unticked, the state
--     word says "inactive, standalone Touchstone installed", and
--     Gear-for is hidden;
--   * recovery is honest too: skip cleared, Enable succeeds, and the
--     row goes back to ticked / "on" / Gear-for shown;
--   * saved off reads "off" as before.
--
-- Fails on unmodified main: the inert leg renders ticked and "on".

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

local pkg = {}
local function loadFile(path)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

-- Forager / OnTheGrind / Whispers / TownList are pinned off here: this spec's panel-wide
-- "on" checks are scoped to the Touchstone row, and all four default ON now.
MightiePackDB = { modules = { Touchstone = true, Forager = false, OnTheGrind = false, Whispers = false, TownList = false }, seen = { firstRun = true }, bugCount = 0 }

loadFile("Core.lua")
loadFile("Modules.lua")
loadFile("Theme.lua")
loadFile("BugReport.lua")
loadFile("Options.lua")

local boxes = pkg.optionsBoxes
check(type(boxes) == "table", "the options boxes exist")
check(type(pkg.IsModuleInert) == "function",
  "the pack exposes a separate running-state check (pkg.IsModuleInert)")

-- Every text the panel carries, gathered from the panel subtree: the
-- state words are FontStrings under the module card, and what the row
-- SAYS is the behaviour under test, wherever exactly it sits.
local function panelTexts()
  local out = {}
  local function walk(node, depth)
    if type(node) ~= "table" or depth > 8 then return end
    if type(node.text) == "string" and type(node.GetText) == "function" then
      out[#out + 1] = node.text
    end
    if type(node.children) == "table" then
      for _, child in ipairs(node.children) do walk(child, depth + 1) end
    end
  end
  walk(pkg.optionsPanel, 0)
  return out
end
local function panelSays(needle)
  for _, text in ipairs(panelTexts()) do
    if text == needle then return true end
  end
  return false
end

local INERT_WORD = "inactive, standalone Touchstone installed"

-- ── The refusal: standalone folder installed, module saved on ─────────
-- The record Bootstrap.detect() writes when a detector finds the
-- standalone folder: present = true, path = the detector that answered.
MightiePackTouchstoneSkip = true
pkg.TouchstoneDetection = { path = "C_AddOns.DoesAddOnExist", present = true, skip = true }
check(pcall(pkg.EnableModules), "EnableModules runs")
local def = pkg.modules and pkg.modules.Touchstone
check(type(def) == "table" and def.inert == true,
  "precondition: the refusal set def.inert")
check(pkg.IsModuleEnabled("Touchstone") == true,
  "the SAVED setting still reads on — IsModuleEnabled's meaning is unchanged")
if type(pkg.IsModuleInert) == "function" then
  check(pkg.IsModuleInert("Touchstone") == true,
    "the running-state check reports the module inert")
  check(pkg.IsModuleInert("Forager") == false,
    "a module that never refused is not inert")
end

pkg.SyncOptionsRows()
check(type(boxes.Touchstone) == "table" and boxes.Touchstone:GetChecked() == false,
  "the inert module's box is UNTICKED (the saved setting does not paint it on)")
check(panelSays(INERT_WORD),
  "the state word says the running state: '" .. INERT_WORD .. "'")
check(not panelSays("on"),
  "no row claims 'on' while the module refused to run")
check(type(boxes.GearForRow) == "table" and boxes.GearForRow:IsShown() == false,
  "Gear-for is hidden while Touchstone is inert")
check(type(boxes.GearFor) == "table" and boxes.GearFor:IsShown() == false,
  "the Gear-for button is hidden too")

-- ── Recovery: skip cleared, the module really starts ──────────────────
-- The record Bootstrap.detect() writes when a detector answers
-- "absent": present = false. B13 trusts exactly this answer.
MightiePackTouchstoneSkip = nil
pkg.TouchstoneDetection = { path = "C_AddOns.DoesAddOnExist", present = false, skip = false }
check(pcall(pkg.EnableModules), "EnableModules runs again")
check(type(def) == "table" and def.inert == nil,
  "a successful Enable clears the inert mark")
pkg.SyncOptionsRows()
check(boxes.Touchstone:GetChecked() == true,
  "the recovered module's box is ticked again")
check(panelSays("on"), "the state word reads 'on' again")
check(not panelSays(INERT_WORD), "the inert word is gone")
check(boxes.GearForRow:IsShown() == true and boxes.GearFor:IsShown() == true,
  "Gear-for is shown again while Touchstone runs")

-- ── No detector: the answer is unknown, and unknown stays inert ───────
-- Bootstrap.detect() with no detector at all: present = nil, path
-- "unknown". Even with the global skip copy lost, B13's second witness
-- (the record itself) keeps the module inert — never a double load on
-- a guess.
MightiePackTouchstoneSkip = nil
pkg.TouchstoneDetection = { path = "unknown", present = nil, skip = true }
-- A fresh session: Bootstrap re-detects at load and Enable re-runs, so
-- the harness clears the loaded mark the successful Enable left behind.
def.loaded = nil
check(pcall(pkg.EnableModules), "EnableModules runs with unknown detection")
check(type(def) == "table" and def.inert == true,
  "unknown detection keeps the module inert (B13's second witness)")
if type(pkg.IsModuleInert) == "function" then
  check(pkg.IsModuleInert("Touchstone") == true,
    "the running-state check reports inert on unknown detection")
end
pkg.SyncOptionsRows()
check(type(boxes.Touchstone) == "table" and boxes.Touchstone:GetChecked() == false,
  "the box is unticked while detection is unknown")

-- Restore the known-absent record so the saved-off leg starts clean.
pkg.TouchstoneDetection = { path = "C_AddOns.DoesAddOnExist", present = false, skip = false }
check(pcall(pkg.EnableModules), "EnableModules runs once a detector can answer again")
check(type(def) == "table" and def.inert == nil,
  "a detector answering 'absent' clears the inert mark again")

-- ── Saved off: the ordinary off state, unchanged ───────────────────────
pkg.SetModuleEnabled("Touchstone", false)
pkg.SyncOptionsRows()
check(boxes.Touchstone:GetChecked() == false, "saved off unticks the box")
check(not panelSays("on"), "saved off shows no 'on'")
check(boxes.GearForRow:IsShown() == false, "Gear-for hides when Touchstone is off")

if failed == 0 then
  print("options_inert_row_spec: ok")
else
  print(("options_inert_row_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
