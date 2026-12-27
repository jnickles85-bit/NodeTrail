-- window_nav_plate_heal_spec.lua — the nav plate's self-heal (Dec 6, 2026).
--
-- The defect, from the owner's client on v0.3.78: the active sidebar
-- entry's word was dark on dark. The word is dark BY DESIGN — it sits
-- on the flat gold plate (the tabHi art) — but the plate is built once,
-- behind a pcall at button creation, and that one build failed
-- silently on his client, leaving the plate missing for the whole
-- session. Nothing in .71–.78 changed a colour; the plate simply never
-- arrived.
--
-- The fix, pinned here against the real PaintNav:
--   A. SELF-HEAL. A plate refused at build is rebuilt by the next
--      paint that finds its entry current, through the same creation
--      path; the word then wears navActiveText (the designed dark on
--      gold), the plate shows, and the build is marked lazy — on the
--      button and on the theme flag /mp texcheck reports. Entries that
--      were never current are NOT healed: the heal belongs to the
--      current entry alone.
--   B. FALLBACK. When creation keeps refusing (every call fails), the
--      current entry's word falls back to the light `text` token
--      instead of navActiveText — never dark on dark — and PaintNav
--      stays safe to call, paint after paint, with no error.
--   C. LAYER. However the plate is built — at the button build or by
--      the heal — it records BACKGROUND at a sublevel strictly above
--      the backdrop fill's 0 (the client's fill is a BACKGROUND,0
--      texture, per the live platediag walks of Dec 7, 2026; tied
--      there, the fill can draw over the plate).
--
-- The client's refusal is modelled where the client would do it: the
-- nav buttons' CreateTexture answers the plate's BACKGROUND call with
-- an error, once (A) or always (B). Only buttons parented to the
-- sidebar are sabotaged; every other texture in the build is real.
--
-- Harness: tests/support/wowclient.lua, the real pack loaded from its
-- TOC, as in window_phase1_structure_spec.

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
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

local pkg = {}

-- ── The sabotage: a client that refuses the plate's texture ──────────────
-- mode "once": each sidebar button's first BACKGROUND CreateTexture
-- errors, later calls behave. mode "always": every one errors.
-- mode "off": the client cooperates again.
local sabotage = { mode = "once", spent = {} }
local realCreateFrame = CreateFrame
CreateFrame = function(kind, name, parent, template)
  local f = realCreateFrame(kind, name, parent, template)
  if type(f) == "table" and kind == "Button"
    and type(pkg.Window) == "table" and pkg.Window.sidebar ~= nil
    and parent == pkg.Window.sidebar
    and type(f.CreateTexture) == "function" then
    local real = f.CreateTexture
    f.CreateTexture = function(self, a, layer, ...)
      if layer == "BACKGROUND" and sabotage.mode ~= "off" then
        if sabotage.mode == "always" or not sabotage.spent[self] then
          sabotage.spent[self] = true
          error("the client refused this texture (spec sabotage)")
        end
      end
      return real(self, a, layer, ...)
    end
  end
  return f
end

local function loadFile(path)
  if not path:match("%.lua$") then return end -- harness: skip non-.lua TOC entries (client loads .xml)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

MightiePackDB = { modules = { Touchstone = true }, seen = { firstRun = true }, bugCount = 0 }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }

local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
local tocText = toc:read("*a")
toc:close()
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") then loadFile(t) end
end
check(pcall(pkg.EnableModules), "the enabled modules start (as they do at login)")

local W, T = pkg.Window, pkg.Theme
local CA = rawget(_G, "ChestAdvisor")
check(type(W) == "table" and type(T) == "table" and type(CA) == "table",
  "the window, the theme and the advisor exist")

C_Item = {
  GetItemInfo = function() return nil end,
  GetItemIconByID = function(id) return "Interface\\Icons\\INV_Test_" .. tostring(id) end,
}
CA.getVerdicts = function() return {} end

local function colourOf(btn)
  if type(btn) ~= "table" or type(btn.label) ~= "table" then return nil end
  local ok, r, g, b, a = pcall(btn.label.GetTextColor, btn.label)
  if not ok then return nil end
  return { r, g, b, a }
end
local function sameColour(got, want, msg)
  check(type(got) == "table" and type(want) == "table"
    and math.abs((got[1] or -1) - want[1]) < 0.001
    and math.abs((got[2] or -1) - want[2]) < 0.001
    and math.abs((got[3] or -1) - want[3]) < 0.001
    and math.abs((got[4] or -1) - (want[4] or 1)) < 0.001, msg)
end
local function tokenColour(token)
  local r, g, b, a = T.R(token)
  return { r, g, b, a }
end

-- ── A. Refused at build, healed on the next paint ─────────────────────────
W.Open("touchstone")
local nav = W.navButtons or {}
local up = nav.upgrades
check(type(up) == "table", "A: the Upgrades entry exists")
if type(up) == "table" then
  check(type(up.artHi) == "table",
    "A: the current entry's plate exists after the open — the heal rebuilt it")
  check(up.artHiLazy == true,
    "A: the healed plate is marked as built lazily, on the button")
  check(type(up.artHi) == "table" and up.artHi:IsShown() == true,
    "A: the healed plate is shown for the current entry")
  local ct = type(up.artHi) == "table" and up.artHi.colorTexture or nil
  check(type(ct) == "table"
    and math.abs(ct[1] - 0.855) < 0.001 and math.abs(ct[2] - 0.690) < 0.001
    and math.abs(ct[3] - 0.365) < 0.001 and math.abs(ct[4] - 0.24) < 0.001,
    "A: the healed plate is the tabGlow gold at its stated 0.24 alpha")
  local hLayer, hSub
  if type(up.artHi) == "table" and type(up.artHi.GetDrawLayer) == "function" then
    hLayer, hSub = up.artHi:GetDrawLayer()
  end
  check(hLayer == "BACKGROUND" and type(hSub) == "number" and hSub > 0,
    "A: the healed plate's draw layer is BACKGROUND at a sublevel above "
      .. "the backdrop fill's 0 — got "
      .. tostring(hLayer) .. "," .. tostring(hSub))
  sameColour(colourOf(up), tokenColour("navActiveText"),
    "A: with the plate under it, the word wears navActiveText (hearthCream)")
  local r, g, b = T.R("navActiveText")
  check(math.abs(r - 0.973) < 0.001 and math.abs(g - 0.906) < 0.001
    and math.abs(b - 0.749) < 0.001,
    "A: navActiveText resolves to hearthCream (0.973, 0.906, 0.749)")
end
check(T.navPlateLazyBuilt == true,
  "A: the theme flag records the lazy build for /mp texcheck")
-- The heal belongs to the current entry alone: Log was never current.
if type(nav.log) == "table" then
  check(nav.log.artHi == nil,
    "A: an entry that was never current keeps its missing plate — no heal")
  sameColour(colourOf(nav.log), tokenColour("navIdleText"),
    "A: the inactive entry's word wears navIdleText")
end
-- texcheck says the plate arrived late.
C.ClearChat()
check(type(SlashCmdList) == "table"
  and type(SlashCmdList.MIGHTIEPACK) == "function",
  "A: the /mp dispatcher is registered")
if type(SlashCmdList) == "table" and type(SlashCmdList.MIGHTIEPACK) == "function" then
  SlashCmdList.MIGHTIEPACK("texcheck")
  local line
  for _, m in ipairs(C.chat) do
    if m:find("Active tab glow", 1, true) then line = m end
  end
  check(line ~= nil and line:find("built lazily", 1, true) ~= nil,
    "A: /mp texcheck's tabHi line reports the lazy build: " .. tostring(line))
end

-- ── B. Permanently unavailable: the light word, and no error ──────────────
sabotage.mode = "always"
if type(up) == "table" then
  up.artHi = nil  -- the plate is lost again, and now it cannot be rebuilt
  local okPaint = pcall(W.PaintNav, "upgrades")
  check(okPaint, "B: PaintNav does not error when creation keeps refusing")
  check(up.artHi == nil, "B: the plate is still missing after the failed heal")
  sameColour(colourOf(up), tokenColour("text"),
    "B: the current entry's word falls back to the light text token")
  local r, g, b = T.R("text")
  check(math.abs(r - 0.918) < 0.001 and math.abs(g - 0.898) < 0.001
    and math.abs(b - 0.855) < 0.001,
    "B: the text token still resolves to (0.918, 0.898, 0.855)")
  local okAgain = pcall(W.PaintNav, "upgrades")
  check(okAgain and up.artHi == nil,
    "B: PaintNav is safe to call again — still no plate, still no error")
  sameColour(colourOf(up), tokenColour("text"),
    "B: the fallback word survives repeated paints")
end
if type(nav.log) == "table" then
  local okLog = pcall(W.PaintNav, "log")
  check(okLog and nav.log.artHi == nil,
    "B: painting an inactive entry attempts no heal and raises nothing")
  sameColour(colourOf(nav.log), tokenColour("navIdleText"),
    "B: the inactive entry still wears navIdleText")
end
-- And when the client cooperates again, the very next paint heals.
sabotage.mode = "off"
if type(up) == "table" then
  check(pcall(W.PaintNav, "upgrades"), "B: the recovery paint runs clean")
  check(type(up.artHi) == "table" and up.artHi:IsShown() == true,
    "B: the plate is back on the next paint once creation succeeds again")
  -- (artHi is re-read here: the heal built a fresh texture.)
  sameColour(colourOf(up), tokenColour("navActiveText"),
    "B: the word is dark on gold again — the designed look, restored")
end

if failed == 0 then
  print("window_nav_plate_heal_spec: ok")
else
  print(("window_nav_plate_heal_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
