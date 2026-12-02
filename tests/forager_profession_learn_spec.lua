-- forager_profession_learn_spec.lua — design §5.1: the profession
-- check stays live.
--
--   * a character who LEARNS Skinning mid-session starts seeing the
--     tooltip line without a reload (SKILL_LINES_CHANGED refreshes the
--     cached professions through the module's real event frame);
--   * a skill-up flips a too-high verdict on the next ask (exercised
--     with the verification flag flipped inside the spec — the shipped
--     flag stays off until the formula is verified in-client).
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

-- ── A mutable skill book ───────────────────────────────────────────────
local skills = {}
GetNumSkillLines = function() return #skills + 1 end
GetSkillLineInfo = function(i)
  if i == 1 then return "Professions", true end
  local s = skills[i - 1]
  if not s then return nil end
  return s.name, false, false, s.rank, 0, 0, 300
end

local eventFrame
CreateFrame = function()
  local f = { events = {}, scripts = {} }
  function f:RegisterEvent(e) self.events[e] = true end
  function f:SetScript(n, fn) self.scripts[n] = fn end
  eventFrame = f
  return f
end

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
check(FG.EnableRuntime() == true, "the runtime starts")
check(eventFrame.events.SKILL_LINES_CHANGED == true,
  "the runtime listens for skill changes")

-- ── Before: no Skinning, no line ───────────────────────────────────────
check(FG.Professions()["Skinning"] == nil, "the character starts without Skinning")
check(FG.TooltipLine(13, "Beast") == nil, "and the tooltip is silent for them")

-- ── Learn Skinning mid-session: the line appears, no reload ────────────
skills[#skills + 1] = { name = "Skinning", rank = 100 }
eventFrame.scripts.OnEvent(eventFrame, "SKILL_LINES_CHANGED")
check(FG.Professions()["Skinning"] == 100, "the refresh picked up the new profession")
check(FG.TooltipLine(13, "Beast") == "Skins: Light Leather · sometimes Light Hide",
  "the new skinner sees the line on the next hover (got "
    .. tostring(FG.TooltipLine(13, "Beast")) .. ")")

-- ── A skill-up flips the verdict ───────────────────────────────────────
FG.VERIFIED_FORMULA = true
check(FG.TooltipLine(30, "Beast") == "Skins: Heavy Leather · too high for your skinning yet",
  "at skill 100 a level 30 beast is too high (with the flag on, in-spec)")
skills[1].rank = 200
eventFrame.scripts.OnEvent(eventFrame, "SKILL_LINES_CHANGED")
check(FG.TooltipLine(30, "Beast")
    == "Skins: Heavy Leather · sometimes Medium Leather · sometimes Heavy Hide",
  "after the skill-up to 200 the same beast answers plainly")
FG.VERIFIED_FORMULA = false

if failed == 0 then
  print("forager_profession_learn_spec: ok")
else
  print(("forager_profession_learn_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
