-- MightiePack / Models / VerdictShadow — verdict core S1: the shadow report.
--
-- WHAT IT IS. The approved verdict-core spec (§6 S1, owner ruling B) says the
-- Tank model gets authority over a Prot Paladin's armour pairs only after the
-- owner has seen how many verdicts would move and which ones. This module is
-- that observation: for every armour pair the advisor checks for a
-- PALADIN / prot spec, it computes the "core verdict" BESIDE the shipped one
-- and records the comparison in `ChestAdvisorDB.shadow`.
--
-- IT OBSERVES; IT NEVER DECIDES. The shipped verdict, reason, row, tooltip and
-- notification are today's bytes. `Verdict.evaluate` is wrapped as a
-- pass-through: the original answers first, its return values are passed back
-- untouched, and only then — Prot Paladin, armour slot, a real shipped verdict
-- word — is the pair scored beside it and counted. `S.armed = false` skips
-- even the observation (the spec uses it as the control).
--
-- THE CORE VERDICT (Prot Paladin only; spec §1, §4, §5, §11 A2/A3):
--   * The inputs are the ones `evaluate` already received — the candidate and
--     equipped line lists, the spec (class / weightsKey / context / level) and
--     the totals. The lines are read through the comparator's OWN parser
--     (`Verdict.statTable`, one parser in this repo); no tooltip read is added
--     here.
--   * No per-pair client read either. The live `ChestAdvisor._totals()` snapshot
--     carries no `tank` block, and `Tank.judge` would otherwise call
--     `Tank.ReadTotals` — which out of combat re-reads ~9 client values on
--     EVERY call (it caches only in combat). So the shadow hands judge a totals
--     copy carrying the snapshot the model already took in this evaluate
--     (`Tank._cachedTank`, filled by the shipped trade-off/veto call) — or,
--     when there is none, ONE `Tank.ReadTotals(spec)` call whose result the
--     model's own cache and events then serve for the rest of the epoch. See
--     `withTankTotals` below.
--   * The Tank model is the calculator (spec §5: `Tank.judge`). If it prices
--     every moved word (its `judge` returns a verdict table — not a refusal
--     such as `moves_unpriced`):
--         Upgrade                     iff margin > max(band, 0.5%)   (A2)
--         Not an upgrade — net loss   iff margin < -band
--         Not an upgrade — about even otherwise
--     The 0.5% gain floor and the band rule are A2; they apply to the
--     SHADOW's answer only, never to the shipped engine. `T.FLOOR = 1%` is
--     NOT an input here — A2 retired it as a verdict input.
--   * If the model refuses (an unpriced word — Intellect, spell power,
--     healing, … — no totals, or a raise), the core verdict IS the shipped
--     ladder word, recorded as a fallback: never a silent zero, never a model
--     guess (spec §5 / A3).
--   * No other model takes part; no promotion-by-model; no threat axis yet
--     (A1/A9).
--
-- THE STORE is `ChestAdvisorDB.shadow` (per-character SavedVariables, so it
-- survives /reload with no new declaration):
--   total / byContext       pairs checked, per scan context
--   matrix[shipped][core]   transition counts (every cell adds up to total)
--   moved                   ring buffer of the last S.LIMIT moved pairs
--   movedTotal              moved pairs seen since the reset (>= #moved)
--   reasons[why]            fallback pairs counted by why the model refused
--                           (moves_unpriced, incomplete_totals, no_model, raise, ...)
--   brackets[label]         { pairs, priced, fallback } per level bracket
--                           (spec §2 edges, 1-9 .. 60; AM2 coverage)
--
-- `/up shadow` prints the report; `/up shadow reset` clears it.

local _, pkg = ...

local S = {}
S.name = "verdictShadow"
S.LIMIT = 100          -- ring buffer: the last N moved pairs
S.PRINT_LIMIT = 20     -- moved pairs `/up shadow` prints
S.FLOOR_MIN = 0.005    -- A2: an Upgrade needs more than max(band, 0.5%)
S.SPEC_CLASS = "PALADIN"
S.SPEC_KEY = "prot"
S.CORE_UPGRADE = "Upgrade"
S.CORE_LOSS = "Not an upgrade — net loss"
S.CORE_EVEN = "Not an upgrade — about even"
S.FALLBACK_TAG = " (fallback)"
S.armed = true

local CONTEXT_WORDS = { leveling = true, dungeon = true, raid = true }
local SHIPPED_ORDER = { "UPGRADE", "NOT_UPGRADE", "TRADE_OFF" }
local SHIPPED_WORDS = {}
for _, w in ipairs(SHIPPED_ORDER) do SHIPPED_WORDS[w] = true end

-- The core-verdict labels in print order. The fallback labels follow the
-- shipped words so the matrix always reads in the same order.
local CORE_LABEL_ORDER = {
  S.CORE_UPGRADE,
  S.CORE_LOSS,
  S.CORE_EVEN,
  "UPGRADE" .. S.FALLBACK_TAG,
  "NOT_UPGRADE" .. S.FALLBACK_TAG,
  "TRADE_OFF" .. S.FALLBACK_TAG,
}

-- The level brackets the by-bracket coverage section reports (spec §2, the
-- FLB edges: the first bracket whose upTo >= level wins; 60 is its own bucket).
-- A pair is filed by `spec.level`, the level the shipped spec was built for —
-- no new client read. AM2 (spec §11): the sub-20 hole must be visible in the
-- data, so the report names every bracket.
S.BRACKETS = {
  { label = "1-9",   upTo = 9 },
  { label = "10-14", upTo = 14 },
  { label = "15-19", upTo = 19 },
  { label = "20-24", upTo = 24 },
  { label = "25-29", upTo = 29 },
  { label = "30-34", upTo = 34 },
  { label = "35-39", upTo = 39 },
  { label = "40-44", upTo = 44 },
  { label = "45-49", upTo = 49 },
  { label = "50-54", upTo = 54 },
  { label = "55-59", upTo = 59 },
  { label = "60",    upTo = 60 },
}
S.UNKNOWN_BRACKET = "unknown"
local BRACKET_ORDER = {}
for _, b in ipairs(S.BRACKETS) do BRACKET_ORDER[#BRACKET_ORDER + 1] = b.label end

--- The bracket label for a character level, or nil when the level is not a
--- number (the caller files that under S.UNKNOWN_BRACKET). A level past 60
--- (the Classic cap) files under "60".
function S.bracketFor(level)
  if type(level) ~= "number" or level ~= level then return nil end
  for _, b in ipairs(S.BRACKETS) do
    if level <= b.upTo then return b.label end
  end
  return "60"
end

-- The fallback reasons the report lists first, in this order (the causes the
-- Tank model's judge and the shadow's own guards produce). Any other reason a
-- saved store carries is printed after these, sorted, so nothing is dropped.
local REASON_ORDER = {
  "moves_unpriced",
  "incomplete_totals",
  "secret_totals",
  "no_totals",
  "moves_nothing",
  "not_tank_spec",
  "no_output",
  "no_model",
  "raise",
  "no_numbers",
  "refused",
}

-- Weapon slots are not part of this report: they are Tier C (compareWeapon)
-- and a weapon pair has no slot word on its evaluate call today. Guarded here
-- so a direct caller can never fold a weapon pair into an armour count.
local WEAPON_SLOTS = { ["main hand"] = true, ranged = true }

local function verdictTable()
  local V = rawget(_G, "Verdict")
  if type(V) == "table" then return V end
  return nil
end

--- True when this spec is the one the shadow reports on: PALADIN / prot,
--- resolved the way the Tank model resolves its own profile (the spec's own
--- weightsKey first, then Verdict.weightsKeyFor).
function S.applies(spec)
  if type(spec) ~= "table" then return false end
  if spec.class ~= S.SPEC_CLASS then return false end
  local key = spec.weightsKey
  if type(key) ~= "string" then
    local V = verdictTable()
    if V ~= nil and type(V.weightsKeyFor) == "function" then
      local ok, k = pcall(V.weightsKeyFor, spec)
      if ok then key = k end
    end
  end
  return key == S.SPEC_KEY
end

-- The scan context: the spec's own context word, else the advisor's default.
local function contextOf(spec)
  local c = type(spec) == "table" and spec.context or nil
  if type(c) == "string" and CONTEXT_WORDS[c] then return c end
  return "leveling"
end

-- The line list of one side, in the same two shapes `Verdict.evaluate` takes:
-- a bare line list, or the { canUse = …, line = L } wrapper.
local function linesOf(side)
  if type(side) ~= "table" then return nil end
  local line = rawget(side, "line")
  if type(line) == "table" then return line end
  local _, first = next(side)
  if type(first) == "string" then return side end
  return nil
end

-- De-coloured, whitespace-collapsed text of one tooltip line (report names).
local function plain(line)
  if type(line) ~= "string" then return "" end
  local s = line:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  s = s:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
  return s
end

-- The item's name for the report: the tooltip's first real line (the client's
-- line list starts with the item name), else "?".
local function nameOf(lines)
  if type(lines) ~= "table" then return "?" end
  for i = 1, #lines do
    local n = plain(lines[i])
    if n ~= "" then return n end
  end
  return "?"
end

local function emptyStore()
  return { total = 0, byContext = {}, matrix = {}, moved = {}, movedTotal = 0,
           reasons = {}, brackets = {} }
end

-- The store, created on the first recorded pair when `create` is true. A
-- non-table value in the saved slot is replaced, never trusted.
local function store(create)
  local db = rawget(_G, "ChestAdvisorDB")
  if type(db) ~= "table" then return nil end
  local sh = db.shadow
  if type(sh) == "table" then return sh end
  if not create then return nil end
  sh = emptyStore()
  db.shadow = sh
  return sh
end

-- Repair a saved store's shape so a hand-edited or partial save can never
-- break a scan (every field has one default, in one place).
local function touch(sh)
  if type(sh.total) ~= "number" then sh.total = 0 end
  if type(sh.movedTotal) ~= "number" then sh.movedTotal = 0 end
  if type(sh.byContext) ~= "table" then sh.byContext = {} end
  if type(sh.matrix) ~= "table" then sh.matrix = {} end
  if type(sh.moved) ~= "table" then sh.moved = {} end
  if type(sh.reasons) ~= "table" then sh.reasons = {} end
  if type(sh.brackets) ~= "table" then sh.brackets = {} end
  while #sh.moved > S.LIMIT do table.remove(sh.moved, 1) end
  return sh
end

-- The Tank model, when loaded.
local function tankModel()
  local Models = type(pkg) == "table" and pkg.Models or nil
  local Tank = type(Models) == "table" and Models.Tank or nil
  if type(Tank) ~= "table" or type(Tank.judge) ~= "function" then return nil end
  return Tank
end

--- A totals table the Tank model can price WITHOUT reading the client again.
---
--- The shadow must add no per-pair client read (card constraint: "no new API
--- calls; reuse what evaluate already has"). `Tank.judge` -> `resolveTankTotals`
--- calls `Tank.ReadTotals` whenever `totals.tank` is absent, and out of combat
--- that reader re-reads ~9 client values on EVERY call (it serves its cache
--- only in combat). So, before judging:
---   * totals already carries a tank table  -> unchanged (no read);
---   * the model already holds a snapshot   -> reuse `Tank._cachedTank` (the
---     shipped trade-off arbitration / upgrade veto in this same evaluate took
---     it, so this is the common case);
---   * otherwise ask the model's own reader ONCE — it caches the snapshot in
---     `Tank._cachedTank` and the model's own events (gear, level, stats,
---     regen) invalidate it, so the rest of the epoch costs nothing.
--- Returns a shallow copy of `totals` with `tank = snapshot`. When no snapshot
--- can be had (in combat with no cache, an incomplete read), judge gets
--- `tank = {}` so it refuses `incomplete_totals` instead of calling its reader
--- a second time; a secret totals table is passed through untouched (judge
--- refuses `secret_totals` before it would read).
local function withTankTotals(spec, totals)
  if type(totals) ~= "table" then return totals end
  if totals.secret == true then return totals end
  if type(totals.tank) == "table" then return totals end
  local Tank = tankModel()
  if Tank == nil or type(Tank.ReadTotals) ~= "function" then return totals end
  local snap = Tank._cachedTank
  if type(snap) ~= "table" then
    local ok, res = pcall(Tank.ReadTotals, spec)
    if ok and type(res) == "table" then snap = res end
  end
  local copy = {}
  for k, v in pairs(totals) do copy[k] = v end
  copy.tank = type(snap) == "table" and snap or {}
  return copy
end

--- The core verdict for one pair (spec §1/§4/§5, A2/A3), pure.
---
--- Returns { core, key, label, fallback, margin, band, why }:
---   core      the answer word: Upgrade / Not an upgrade — net loss /
---             Not an upgrade — about even, or the shipped word on fallback
---   key       UPGRADE | NOT_UPGRADE (or the shipped token on fallback) —
---             the token-level outcome, what "moved" compares
---   label     the word the report prints (fallback words carry " (fallback)")
---   fallback  true when the Tank model refused and the ladder word stands
function S.coreVerdict(candStats, eqStats, spec, totals, shipped)
  shipped = type(shipped) == "string" and shipped or "UNKNOWN"
  local function fallback(why)
    return { core = shipped, key = shipped, label = shipped .. S.FALLBACK_TAG,
             fallback = true, why = why }
  end
  local Tank = tankModel()
  if Tank == nil then return fallback("no_model") end
  local ok, res, why, cause = pcall(Tank.judge,
    type(candStats) == "table" and candStats or {},
    type(eqStats) == "table" and eqStats or {},
    spec, withTankTotals(spec, totals), { am1 = true })
  if not ok then return fallback("raise") end
  if type(res) ~= "table" then
    return fallback(type(cause) == "string" and cause or (type(why) == "string" and why or "refused"))
  end
  local margin, band = res.margin, res.band
  if type(margin) ~= "number" or type(band) ~= "number"
    or margin ~= margin or band ~= band then
    return fallback("no_numbers")
  end
  local floorGain = band > S.FLOOR_MIN and band or S.FLOOR_MIN
  local core, key
  if margin > floorGain then
    core, key = S.CORE_UPGRADE, "UPGRADE"
  elseif margin < -band then
    core, key = S.CORE_LOSS, "NOT_UPGRADE"
  else
    core, key = S.CORE_EVEN, "NOT_UPGRADE"
  end
  return { core = core, key = key, label = core, fallback = false,
           margin = margin, band = band }
end

--- Record one checked pair. Observation only: returns true when the pair was
--- recorded, false when it is not this report's business (another spec, a
--- weapon slot, no shipped verdict word, unreadable lines).
function S.observe(candidate, equipped, spec, apiBySide, slotWord, shipped, totals)
  if not S.applies(spec) then return false end
  if type(slotWord) ~= "string" or WEAPON_SLOTS[slotWord] then return false end
  if not SHIPPED_WORDS[shipped] then return false end
  local V = verdictTable()
  if V == nil or type(V.statTable) ~= "function" then return false end
  local candLines = linesOf(candidate)
  if type(candLines) ~= "table" or #candLines == 0 then return false end
  local eqLines = linesOf(equipped)
  local api = type(apiBySide) == "table" and apiBySide or nil
  -- The comparator's own parser, on the same lines and the same client-read
  -- words the verdict was decided on (no second parser, no new read).
  local okC, candStats = pcall(V.statTable, candLines, "candidate", api and api.candidate or nil)
  local okE, eqStats = pcall(V.statTable, eqLines, "worn", api and api.worn or nil)
  if not okC or type(candStats) ~= "table" then return false end
  if not okE or type(eqStats) ~= "table" then return false end
  local sh = store(true)
  if sh == nil then return false end
  sh = touch(sh)
  local ctx = contextOf(spec)
  local core = S.coreVerdict(candStats, eqStats, spec, totals, shipped)
  sh.total = sh.total + 1
  sh.byContext[ctx] = (tonumber(sh.byContext[ctx]) or 0) + 1
  -- Coverage by level bracket (AM2, spec §11): every recorded pair lands in
  -- exactly one bucket, so the bracket counts add up to the total.
  local level = type(spec.level) == "number" and spec.level or nil
  local bracket = S.bracketFor(level) or S.UNKNOWN_BRACKET
  local b = sh.brackets[bracket]
  if type(b) ~= "table" then
    b = { pairs = 0, priced = 0, fallback = 0 }
    sh.brackets[bracket] = b
  end
  b.pairs = (tonumber(b.pairs) or 0) + 1
  if core.fallback then
    b.fallback = (tonumber(b.fallback) or 0) + 1
    local why = type(core.why) == "string" and core.why or "refused"
    sh.reasons[why] = (tonumber(sh.reasons[why]) or 0) + 1
  else
    b.priced = (tonumber(b.priced) or 0) + 1
  end
  local row = sh.matrix[shipped]
  if type(row) ~= "table" then
    row = {}
    sh.matrix[shipped] = row
  end
  row[core.label] = (tonumber(row[core.label]) or 0) + 1
  if core.key ~= shipped then
    sh.movedTotal = sh.movedTotal + 1
    sh.moved[#sh.moved + 1] = {
      cand = nameOf(candLines),
      worn = nameOf(eqLines),
      slot = slotWord,
      context = ctx,
      level = type(spec.level) == "number" and spec.level or nil,
      shipped = shipped,
      core = core.label,
      margin = core.margin,
      band = core.band,
    }
    while #sh.moved > S.LIMIT do table.remove(sh.moved, 1) end
  end
  return true
end

local function pct(x)
  return string.format("%+.2f%%", x * 100)
end

local EMPTY_REPORT = "verdict shadow: no Prot Paladin pairs recorded yet"
  .. " — it records every armour pair Touchstone checks for a Protection paladin"
  .. " on the Protection profile only (Protection Defensive and Protection"
  .. " Offensive profiles record nothing)"

--- The printed report: totals, per-context counts, the transition matrix and
--- the first S.PRINT_LIMIT moved pairs. Plain text, one string.
function S.report()
  local sh = store(false)
  if type(sh) ~= "table" then
    return EMPTY_REPORT
  end
  if type(sh.total) ~= "number" or sh.total <= 0 then
    return EMPTY_REPORT
  end
  sh = touch(sh)
  local total = sh.total
  local movedTotal = sh.movedTotal
  local lines = {}
  lines[#lines + 1] = "verdict shadow — Prot Paladin core verdict beside the shipped one"
    .. " (observation only; shipped verdicts are unchanged)"
  lines[#lines + 1] = string.format("pairs checked: %d  (leveling %d, dungeon %d, raid %d)",
    total,
    tonumber(sh.byContext.leveling) or 0,
    tonumber(sh.byContext.dungeon) or 0,
    tonumber(sh.byContext.raid) or 0)
  lines[#lines + 1] = string.format("moved: %d of %d", movedTotal, total)
  -- Why the shadow fell back: only rows that actually happened.
  lines[#lines + 1] = "fallback reasons:"
  local reasons = type(sh.reasons) == "table" and sh.reasons or {}
  local seenReason, anyReason = {}, false
  local function reasonRow(why, n)
    if type(n) == "number" and n > 0 then
      lines[#lines + 1] = string.format("  %s: %d", why, n)
      anyReason = true
    end
  end
  for _, why in ipairs(REASON_ORDER) do
    seenReason[why] = true
    reasonRow(why, tonumber(reasons[why]))
  end
  local extraReasons = {}
  for why in pairs(reasons) do
    if not seenReason[why] and type(why) == "string" then extraReasons[#extraReasons + 1] = why end
  end
  table.sort(extraReasons)
  for _, why in ipairs(extraReasons) do reasonRow(why, tonumber(reasons[why])) end
  if not anyReason then lines[#lines + 1] = "  (none recorded)" end
  -- Coverage by level bracket (AM2, spec §11): pairs, priced, fallback.
  lines[#lines + 1] = "by bracket:"
  local brackets = type(sh.brackets) == "table" and sh.brackets or {}
  local anyBracket, seenBracket = false, {}
  for label, b in pairs(brackets) do
    if type(label) == "string" then
      seenBracket[label] = true
      if type(b) == "table" and (tonumber(b.pairs) or 0) > 0 then anyBracket = true end
    end
  end
  if anyBracket then
    lines[#lines + 1] = string.format("  %-8s %6s %7s %8s", "bracket", "pairs", "priced", "fallback")
    local function bracketRow(label)
      local b = brackets[label]
      if type(b) ~= "table" then b = {} end
      lines[#lines + 1] = string.format("  %-8s %6d %7d %8d", label,
        tonumber(b.pairs) or 0, tonumber(b.priced) or 0, tonumber(b.fallback) or 0)
    end
    for _, label in ipairs(BRACKET_ORDER) do
      seenBracket[label] = true
      bracketRow(label)
    end
    if type(brackets[S.UNKNOWN_BRACKET]) == "table" then
      seenBracket[S.UNKNOWN_BRACKET] = true
      bracketRow(S.UNKNOWN_BRACKET)
    end
    local extraBrackets = {}
    for label in pairs(brackets) do
      if type(label) == "string" and not seenBracket[label] then
        extraBrackets[#extraBrackets + 1] = label
      end
    end
    table.sort(extraBrackets)
    for _, label in ipairs(extraBrackets) do bracketRow(label) end
  else
    lines[#lines + 1] = "  (none recorded)"
  end
  lines[#lines + 1] = "transition (shipped -> core verdict):"
  for _, shipped in ipairs(SHIPPED_ORDER) do
    local row = sh.matrix[shipped]
    if type(row) == "table" then
      local seen = {}
      for _, label in ipairs(CORE_LABEL_ORDER) do
        local n = tonumber(row[label])
        if n ~= nil and n > 0 then
          lines[#lines + 1] = string.format("  %s -> %s: %d", shipped, label, n)
          seen[label] = true
        end
      end
      local rest = {}
      for label in pairs(row) do
        if not seen[label] and type(label) == "string" then rest[#rest + 1] = label end
      end
      table.sort(rest)
      for _, label in ipairs(rest) do
        local n = tonumber(row[label]) or 0
        if n > 0 then
          lines[#lines + 1] = string.format("  %s -> %s: %d", shipped, label, n)
        end
      end
    end
  end
  local moved = sh.moved
  local shown = #moved
  if shown > S.PRINT_LIMIT then shown = S.PRINT_LIMIT end
  lines[#lines + 1] = string.format(
    "moved pairs (oldest first; showing %d of %d buffered, %d moved in total):",
    shown, #moved, movedTotal)
  for i = 1, shown do
    local e = moved[i]
    if type(e) == "table" then
      local detail = ""
      if type(e.margin) == "number" and type(e.band) == "number" then
        detail = string.format(" [margin %s, band %.2f%%]", pct(e.margin), e.band * 100)
      end
      lines[#lines + 1] = string.format("  %d) %s  %s  %s vs %s: %s -> %s%s",
        i, tostring(e.context), tostring(e.slot), tostring(e.cand), tostring(e.worn),
        tostring(e.shipped), tostring(e.core), detail)
    end
  end
  lines[#lines + 1] = "reset: /up shadow reset"
  return table.concat(lines, "\n")
end

--- Clear the report. Always succeeds when there is a store to clear.
function S.reset()
  local db = rawget(_G, "ChestAdvisorDB")
  if type(db) == "table" then db.shadow = nil end
  return true
end

--- `/up shadow [reset]` — the command body the slash dispatch calls. The
--- subword is matched case-insensitively, like every other `/up` subcommand.
function S.command(msg)
  local rest = tostring(msg or ""):gsub("^%s+", "")
  local word, tail = rest:match("^(%S+)%s*(.*)$")
  if word ~= nil and word:lower() == "shadow" then rest = tail end
  local w = rest:lower():gsub("%s+$", "")
  if w == "" then return true, S.report() end
  if w == "reset" then
    S.reset()
    return true, "verdict shadow report cleared"
  end
  return false, "usage: /up shadow [reset]"
end

-- Install the pass-through wrapper. The original answers FIRST and its values
-- are returned untouched; observation happens after, inside pcall, so nothing
-- the shadow does can change, delay into an error, or reorder a verdict.
local function install()
  local V = verdictTable()
  if V == nil then return false end
  V.verdictShadow = S
  if type(V.evaluate) ~= "function" then return false end
  if V.__verdictShadowWrapped == true then return true end
  local orig = V.evaluate
  V.evaluate = function(candidate, equipped, spec, apiBySide, slotWord, totals)
    local v, r, d = orig(candidate, equipped, spec, apiBySide, slotWord, totals)
    if S.armed ~= false and S.applies(spec) and type(slotWord) == "string"
      and not WEAPON_SLOTS[slotWord] and SHIPPED_WORDS[v] then
      pcall(S.observe, candidate, equipped, spec, apiBySide, slotWord, v, totals)
    end
    return v, r, d
  end
  V.__verdictShadowWrapped = true
  return true
end

if type(pkg) == "table" then
  pkg.Models = pkg.Models or {}
  pkg.VerdictShadow = S
end

install()

return S
