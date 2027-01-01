-- townlist_trigger_spec.lua — the TownList trigger state machine
-- (pkg.TownList.Trigger). Pure: every client fact is a field in `facts`.
--
-- Pins:
--   T1  rested false→true pops, but only with >=1 actionable entry — a pop with
--       nothing actionable is not queued up to fire later;
--   T2  initial login while rested pops; login while not rested does not, and
--       the next rested edge does;
--   T3  a reload never pops (and consumes the edge);
--   T4  taxi and combat suppress the pop;
--   T5  autoPopup off suppresses the pop; an absent fact means ON;
--   T6  Dismiss latches the dismiss to the major zone: same zone never
--       re-pops, not even across an inn doorway (rested false→true);
--   T7  the latch clears on a zone change;
--   T8  the latch clears after the long un-rested cooldown (and not before);
--   T9  losing rested does NOT auto-hide the window;
--   T10 combat auto-hides the window WITHOUT setting the latch, and the window
--       returns when combat ends if it is still eligible;
--   T11 a zone change while the window is open leaves it open.
--
-- Run from the repo root:  lua5.1 tests/townlist_trigger_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)[/\\]tests[/\\][^/\\]+$") or "."

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local H = dofile(root .. "/tests/support/townlist.lua")
local _, T = H.Load(root)
local Trigger = T.Trigger

local ZONE = "Duskwood"
local ZONE2 = "Westfall"

local function facts(over)
  local f = {
    resting = true,
    zone = ZONE,
    actionable = 1,
    autoPopup = true,
    now = 100,
  }
  for key, value in pairs(over or {}) do
    f[key] = value
  end
  return f
end

-- ── T1: the rested edge ─────────────────────────────────────────────────────
local st = Trigger.New()
check(st.visible == false, "T1: a fresh state is hidden")
check(Trigger.Update(st, facts({ now = 100 })) == "show", "T1: rested false->true pops")
check(st.visible == true, "T1: the state follows the pop")
check(Trigger.Update(st, facts({ now = 101 })) == "none", "T1: nothing changes while still rested and open")
check(st.visible == true, "T1: still open")

local quiet = Trigger.New()
check(Trigger.Update(quiet, facts({ actionable = 0, now = 100 })) == "none",
  "T1: no actionable entry -> no pop")
check(quiet.visible == false and quiet.lastResting == true, "T1: the rested edge is consumed")
check(Trigger.Update(quiet, facts({ actionable = 2, now = 101 })) == "none",
  "T1: becoming actionable while still rested does not pop mid-rest")
check(Trigger.Update(quiet, facts({ actionable = 2, resting = false, now = 102 })) == "none",
  "T1: walking out is silent")
check(Trigger.Update(quiet, facts({ actionable = 2, resting = true, now = 103 })) == "show",
  "T1: the next rested edge pops")

-- ── T2: login while rested ──────────────────────────────────────────────────
local login = Trigger.New()
check(Trigger.Update(login, facts({ initialLogin = true, now = 200 })) == "show",
  "T2: initial login while rested pops")

local loginPrimed = Trigger.New()
loginPrimed.lastResting = true -- state seeded from IsResting at login
check(Trigger.Update(loginPrimed, facts({ initialLogin = true, now = 200 })) == "show",
  "T2: initialLogin pops even when the state was primed with lastResting")
local primedNoFlag = Trigger.New()
primedNoFlag.lastResting = true
check(Trigger.Update(primedNoFlag, facts({ now = 200 })) == "none",
  "T2: without the login flag a primed state does not pop")

local loginAwake = Trigger.New()
check(Trigger.Update(loginAwake, facts({ initialLogin = true, resting = false, now = 210 })) == "none",
  "T2: initial login while not rested does not pop")
check(loginAwake.visible == false, "T2: still hidden after a non-rested login")
check(Trigger.Update(loginAwake, facts({ resting = true, now = 220 })) == "show",
  "T2: the first rested edge after a non-rested login pops")

-- ── T3: reload ──────────────────────────────────────────────────────────────
local reload = Trigger.New()
check(Trigger.Update(reload, facts({ reloading = true, initialLogin = true, now = 300 })) == "none",
  "T3: a reload never pops, even rested and flagged as login")
check(reload.visible == false and reload.lastResting == true, "T3: the reload consumes the rested edge")
check(Trigger.Update(reload, facts({ now = 301 })) == "none",
  "T3: nothing pops after the reload while still resting")
check(Trigger.Update(reload, facts({ resting = false, now = 302 })) == "none", "T3: leaving is silent")
check(Trigger.Update(reload, facts({ resting = true, now = 303 })) == "show",
  "T3: only leaving and re-entering rested pops after a reload")

-- ── T4: taxi and combat suppress the pop ────────────────────────────────────
local taxi = Trigger.New()
check(Trigger.Update(taxi, facts({ onTaxi = true, now = 400 })) == "none", "T4: taxi suppresses the pop")
check(taxi.visible == false, "T4: no window on the taxi")

local taxi2 = Trigger.New()
check(Trigger.Update(taxi2, facts({ onTaxi = true, now = 400 })) == "none", "T4: taxi pop suppressed")
check(Trigger.Update(taxi2, facts({ onTaxi = false, now = 401 })) == "none",
  "T4: landing after the taxi does not replay the swallowed edge")

local fight = Trigger.New()
check(Trigger.Update(fight, facts({ inCombat = true, now = 500 })) == "none", "T4: combat suppresses the pop")
check(fight.visible == false, "T4: no window in combat")
check(Trigger.Update(fight, facts({ now = 501 })) == "show", "T4: the pop lands when combat ends")

-- ── T5: the Auto-open setting ───────────────────────────────────────────────
local off = Trigger.New()
check(Trigger.Update(off, facts({ autoPopup = false, now = 600 })) == "none",
  "T5: autoPopup off suppresses the pop")
check(off.visible == false, "T5: nothing pops with Auto-open off")
check(Trigger.Update(off, facts({ now = 601 })) == "none",
  "T5: turning Auto-open back on mid-rest does not replay the swallowed edge")

local defaultOn = Trigger.New()
local f = facts({ now = 700 })
f.autoPopup = nil
check(Trigger.Update(defaultOn, f) == "show", "T5: an absent autoPopup fact reads as ON")

-- ── T6: the dismiss latch (same major zone) ─────────────────────────────────
local dis = Trigger.New()
check(Trigger.Update(dis, facts({ now = 800 })) == "show", "T6: setup — pops in the zone")
check(Trigger.Dismiss(dis, ZONE) == "hide", "T6: Dismiss reports hide")
check(dis.visible == false and dis.dismissedZone == ZONE, "T6: the dismiss latches to the major zone")
check(Trigger.Update(dis, facts({ now = 801 })) == "none", "T6: nothing re-pops while resting in the same zone")
check(dis.visible == false, "T6: still closed")
check(Trigger.Update(dis, facts({ resting = false, now = 802 })) == "none", "T6: leaving the inn is silent")
check(Trigger.Update(dis, facts({ resting = true, now = 803 })) == "none",
  "T6: an inn doorway crossing (rested false->true, same zone) never re-pops")
check(Trigger.Update(dis, facts({ resting = false, now = 804 })) == "none", "T6: out again")
check(Trigger.Update(dis, facts({ resting = true, now = 805 })) == "none", "T6: and back again — still latched")

-- ── T7: zone change clears the latch ────────────────────────────────────────
check(Trigger.Update(dis, facts({ resting = true, zone = ZONE2, now = 806 })) == "none",
  "T7: a zone change clears the latch but does not pop by itself")
check(dis.dismissedZone == nil, "T7: the latch is cleared on the zone change")
check(Trigger.Update(dis, facts({ resting = false, zone = ZONE2, now = 807 })) == "none", "T7: out — new zone")
check(Trigger.Update(dis, facts({ resting = true, zone = ZONE2, now = 808 })) == "show",
  "T7: the rested edge in the new zone pops")

-- ── T8: the long un-rested cooldown ─────────────────────────────────────────
local cd = Trigger.New()
check(Trigger.Update(cd, facts({ now = 1000 })) == "show", "T8: setup — pops")
Trigger.Dismiss(cd, ZONE)
check(Trigger.Update(cd, facts({ resting = false, now = 1010 })) == "none", "T8: leaves the inn at 1010")
local cooldown = Trigger.UNRESTED_COOLDOWN
check(cooldown >= 600, "T8: the un-rested cooldown is a long one")
local almost = 1010 + cooldown - 1
check(Trigger.Update(cd, facts({ resting = true, now = almost })) == "none",
  "T8: one second short of the cooldown — the latch holds")
check(cd.dismissedZone == ZONE, "T8: the latch is still set")
check(Trigger.Update(cd, facts({ resting = false, now = almost + 1 })) == "none", "T8: out again")
local after = almost + 1 + cooldown
check(Trigger.Update(cd, facts({ resting = true, now = after })) == "show",
  "T8: a long un-rested stretch clears the latch and the rested edge pops")

-- the cooldown also fires when the gap happens between two updates
local cd2 = Trigger.New()
Trigger.Update(cd2, facts({ now = 2000 }))
Trigger.Dismiss(cd2, ZONE)
Trigger.Update(cd2, facts({ resting = false, now = 2010 }))
check(Trigger.Update(cd2, facts({ resting = true, now = 2010 + cooldown + 5 })) == "show",
  "T8: a single long gap counts as a long un-rested stretch")

-- a short hop out does NOT clear the latch
local cd3 = Trigger.New()
Trigger.Update(cd3, facts({ now = 3000 }))
Trigger.Dismiss(cd3, ZONE)
Trigger.Update(cd3, facts({ resting = false, now = 3010 }))
check(Trigger.Update(cd3, facts({ resting = true, now = 3010 + cooldown - 5 })) == "none",
  "T8: a short un-rested hop keeps the latch")

-- ── T9: losing rested does not auto-hide ────────────────────────────────────
local stay = Trigger.New()
check(Trigger.Update(stay, facts({ now = 4000 })) == "show", "T9: setup — pops")
check(Trigger.Update(stay, facts({ resting = false, now = 4001 })) == "none",
  "T9: losing rested does not hide the window")
check(stay.visible == true, "T9: the window is still open out in the world")
check(Trigger.Update(stay, facts({ resting = false, now = 4002 })) == "none", "T9: still open, still quiet")

-- ── T10: combat auto-hide without the latch ─────────────────────────────────
local cb = Trigger.New()
check(Trigger.Update(cb, facts({ now = 5000 })) == "show", "T10: setup — pops")
check(Trigger.Update(cb, facts({ inCombat = true, now = 5001 })) == "hide",
  "T10: combat auto-hides the window")
check(cb.visible == false, "T10: the window is closed")
check(cb.dismissedZone == nil, "T10: combat auto-hide does NOT set the latch")
check(Trigger.Update(cb, facts({ now = 5002 })) == "show",
  "T10: the window returns when combat ends while still eligible")
check(cb.visible == true, "T10: visible again")

-- combat ends but the player has left the inn: no re-show
local cb2 = Trigger.New()
Trigger.Update(cb2, facts({ now = 5100 }))
Trigger.Update(cb2, facts({ inCombat = true, now = 5101 }))
check(Trigger.Update(cb2, facts({ resting = false, now = 5102 })) == "none",
  "T10: combat ending outside a rested zone does not re-show")
check(cb2.visible == false, "T10: still hidden")
check(Trigger.Update(cb2, facts({ resting = true, now = 5103 })) == "show",
  "T10: the next rested edge still pops (no latch was set)")

-- combat ending while on a taxi stays quiet
local cb3 = Trigger.New()
Trigger.Update(cb3, facts({ now = 5200 }))
Trigger.Update(cb3, facts({ inCombat = true, now = 5201 }))
check(Trigger.Update(cb3, facts({ onTaxi = true, now = 5202 })) == "none",
  "T10: combat ending on a taxi does not re-show")

-- ── T11: a zone change while visible leaves it open ─────────────────────────
local zon = Trigger.New()
Trigger.Update(zon, facts({ now = 6000 }))
check(Trigger.Update(zon, facts({ zone = ZONE2, now = 6001 })) == "none",
  "T11: a zone change while open reports no change")
check(zon.visible == true, "T11: the window stays open across the zone change")

-- ── B4-43: transient empty zone does not clear dismissedZone ────────────────
do
  local tz = Trigger.New()
  Trigger.Update(tz, facts({ zone = ZONE, now = 7000 }))
  Trigger.Dismiss(tz, ZONE)
  check(tz.dismissedZone == ZONE, "B4-43 setup: dismissed in Duskwood")
  Trigger.Update(tz, facts({ zone = "", resting = false, now = 7001 }))
  check(tz.zone == ZONE and tz.dismissedZone == ZONE,
    "B4-43: transient empty zone preserves state.zone and state.dismissedZone")
  check(Trigger.Update(tz, facts({ zone = "", resting = true, now = 7002 })) == "none",
    "B4-43: transient empty zone does not bypass dismissedZone latch")
end

-- ── A state is plain serialisable data ──────────────────────────────────────
local plain = Trigger.New()
check(plain.visible == false and plain.lastResting == false, "T.0: New() starts hidden and un-rested")
check(plain.zone == "" and plain.dismissedZone == nil and plain.inCombat == false,
  "T.0: New() has a clean latch and combat flag")

if failed == 0 then
  print(("townlist_trigger_spec: ok (%d checks)"):format(checks))
else
  print(("townlist_trigger_spec: %d failure(s)"):format(failed))
  os.exit(1)
end
