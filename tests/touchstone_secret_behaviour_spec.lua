-- touchstone_secret_behaviour_spec.lua — audit round 2, PR F (B-tests).
--
-- The companion to touchstone_secret_guard_spec.lua. That file greps the
-- shipped Verdict.lua for the guard's shape; this one BEHAVES: it loads
-- the real Verdict.lua against a client whose hit readers return SECRET
-- numbers and proves the refusal happens at runtime —
--
--   * playerHitPercent answers nil (never the secret sum) when either
--     half of the read is secret, for both the melee and spell branches;
--   * with ordinary numbers it answers the ordinary sum;
--   * with no issecretvalue on the client at all, ordinary reads still
--     work (the guard must not invent a refusal).
--
-- The grep spec can pass on a file whose guard is wired to the wrong
-- branch; this one cannot. (chestadvisor_secret_values_spec.lua drives
-- the wider evaluate() surface; this file pins the two hit branches and
-- the no-issecretvalue client by name.)

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."

local failed = 0
local function check(cond, msg)
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local SECRET = 42.125001
local secrets = { [SECRET] = true }
function issecretvalue(v) return secrets[v] == true end

local meleeMod, spellMod, ratingBonus = 1.5, 2.5, 0.25
GetHitModifier = function() return meleeMod end
GetSpellHitModifier = function() return spellMod end
GetCombatRatingBonus = function() return ratingBonus end
CR_HIT_MELEE = 6
CR_HIT_SPELL = 8
GetExpertisePercent = function() return 0 end
UnitDefense = function() return 300, 0 end
UnitAttackBothHands = function() return 300, 0, 0, 0 end
OffhandHasWeapon = function() return false end
UnitLevel = function() return 60 end

local chunk, err = loadfile(root
  .. "/MightiePack/Modules/Touchstone/ChestAdvisor/Verdict.lua")
check(chunk ~= nil, "loadfile Verdict.lua: " .. tostring(err))
local Verdict
if chunk then
  local ok, v = pcall(chunk)
  check(ok, "load Verdict.lua: " .. tostring(v))
  Verdict = (ok and v) or _G.Verdict
end
check(type(Verdict) == "table"
  and type(Verdict.playerHitPercent) == "function",
  "Verdict.playerHitPercent loaded")
if type(Verdict) ~= "table" or type(Verdict.playerHitPercent) ~= "function" then
  os.exit(1)
end

-- Ordinary reads: the sum is the sum.
local melee = Verdict.playerHitPercent("melee")
check(type(melee) == "number" and math.abs(melee - (1.5 + 0.25)) < 1e-9,
  "ordinary melee read answers bonus + modifier, got " .. tostring(melee))
local spell = Verdict.playerHitPercent("spell")
check(type(spell) == "number" and math.abs(spell - (2.5 + 0.25)) < 1e-9,
  "ordinary spell read answers bonus + modifier, got " .. tostring(spell))

-- A secret modifier refuses the whole read, per branch.
meleeMod = SECRET
check(Verdict.playerHitPercent("melee") == nil,
  "a secret melee modifier refuses the melee read")
meleeMod = 1.5
spellMod = SECRET
check(Verdict.playerHitPercent("spell") == nil,
  "a secret spell modifier refuses the spell read")
spellMod = 2.5

-- A secret rating bonus refuses both branches.
ratingBonus = SECRET
check(Verdict.playerHitPercent("melee") == nil,
  "a secret rating bonus refuses the melee read")
check(Verdict.playerHitPercent("spell") == nil,
  "a secret rating bonus refuses the spell read")
ratingBonus = 0.25

-- No issecretvalue on the client: ordinary reads still answer.
issecretvalue = nil
local plain = Verdict.playerHitPercent("melee")
check(type(plain) == "number" and math.abs(plain - 1.75) < 1e-9,
  "without issecretvalue, ordinary reads still answer, got "
  .. tostring(plain))

if failed == 0 then
  print("touchstone_secret_behaviour_spec: ok")
else
  print(("touchstone_secret_behaviour_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
