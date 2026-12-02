-- forager_answer_merge_spec.lua — design §2.2/§7.2 / R1: floor plus
-- memory, read as one answer.
--
--   * a fresh account gets the floor alone: zones, no finds;
--   * once a find exists, its zone is marked inside the same answer,
--     and a find in a zone the floor does not list still answers;
--   * a material with no sourced floor shows the honest gap — and the
--     memory layer still records it (Felcloth is the shipped case);
--   * an unknown material has no answer at all.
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
-- The tab file registers itself on pkg.Window; a bare table is enough —
-- this spec drives its pure line builder, not the window.
pkg.Window = {}
loadFile("Window/ForagerTab.lua")

local FG = pkg.Forager
local TAB = pkg.Window and pkg.Window.ForagerTab
check(type(FG) == "table", "pkg.Forager exists")

ForagerDB = nil

-- ── Fresh account: the floor alone ─────────────────────────────────────
local ans = FG.Answer("Peacebloom", {})
check(type(ans) == "table", "Peacebloom has an answer")
check(ans and ans.gap == false, "Peacebloom's floor is sourced: no gap")
check(ans and #ans.zones == 6, "the floor lists its six sourced zones (got "
  .. tostring(ans and #ans.zones) .. ")")
check(ans and next(ans.found) == nil, "a fresh account has no finds to mark")

-- ── A find marks its zone inside the same answer ───────────────────────
FG.RecordFind("Peacebloom", { zone = "Westfall", sub = "Moonbrook", x = 0.42, y = 0.61 })
ans = FG.Answer("Peacebloom", {})
check(type(ans.found["Westfall"]) == "table" and #ans.found["Westfall"] == 1,
  "the found zone is marked in the answer")
check(ans.found["Westfall"][1].sub == "Moonbrook", "the find names its subzone")

-- The tab's rendered lines carry the mark in plain words (§7.2).
check(type(TAB) == "table" and type(TAB.AnswerLines) == "function",
  "the tab exposes its answer lines")
if type(TAB) == "table" and type(TAB.AnswerLines) == "function" then
  local marked, plain = false, false
  for _, line in ipairs(TAB.AnswerLines("Peacebloom", {})) do
    if line.text:find("Westfall", 1, true) and line.text:find("found this here before", 1, true) then
      marked = true
    end
    if line.text:find("Elwynn Forest", 1, true) and not line.text:find("found", 1, true) then
      plain = true
    end
  end
  check(marked, "the rendered answer marks the found zone in plain words")
  check(plain, "an unfound floor zone renders without the mark")
end

-- ── A find where the floor does not reach still answers ────────────────
FG.RecordFind("Peacebloom", { zone = "Duskwood", x = 0.30, y = 0.30 })
ans = FG.Answer("Peacebloom", {})
check(type(ans.found["Duskwood"]) == "table",
  "a find in an unlisted zone is part of the answer (memory sharpens the floor)")

-- ── The honest gap: listed, gapped, still recorded ─────────────────────
local fel = FG.Answer("Felcloth", {})
check(type(fel) == "table" and fel.gap == true and #fel.zones == 0,
  "Felcloth ships with no sourced floor: the answer is the honest gap")
check(FG.Covered("Felcloth") == false,
  "a gapped material with no finds is not covered (no button)")
FG.RecordFind("Felcloth", { zone = "Felwood", x = 0.50, y = 0.50 })
fel = FG.Answer("Felcloth", {})
check(fel.gap == true and type(fel.found["Felwood"]) == "table",
  "the gapped material still records, and its find answers")
check(FG.Covered("Felcloth") == true,
  "once the player has found it, the material is covered")

-- ── Unknown material: no answer ────────────────────────────────────────
check(FG.Answer("Mooncloth", {}) == nil, "a material outside the guide has no answer")
check(FG.Covered("Mooncloth") == false, "and is not covered")

if failed == 0 then
  print("forager_answer_merge_spec: ok")
else
  print(("forager_answer_merge_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
