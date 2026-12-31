-- MightiePack / OffSpec — Dual-Spec / Off-Spec Gear Verdicts.
--
-- Lets hybrid classes (Paladin, Warrior, Shaman, Druid — and any class
-- collecting a second gear set) pick an optional per-character off-spec
-- (stored in ChestAdvisorDB.offSpec, default nil/off). When hovering an
-- item that is NOT an upgrade for your active Main spec, Touchstone's own
-- link-generic judge (ChestAdvisor._judgeQuestReward) evaluates it against
-- your Off-spec; an off-spec UPGRADE (the only verdict that surfaces — S4)
-- earns a callout line directly under the main verdict, carrying the
-- judge's own reason (its margin phrase):
--
--   Off-spec upgrade (Feral (Cat)) — physical +6.2% · band ±1.0%
--
-- Guardrails (Forever / Midnight client):
--   1. ZERO DUPLICATED VERDICT MATH: reuses ChestAdvisor.specsFor,
--      parseSpecArg, buildSpec, _readWornLinks, and _judgeQuestReward.
--   2. RE-ENTRANCY & SCAN-TOOLTIP SAFE: an internal `evaluating` lock plus
--      scan-tooltip exclusion prevents any recursion when ChestAdvisor's
--      own scan tooltip fires during evaluation.
--   3. SECRET-VALUE & COMBAT SAFE: every client read is pcall'd and
--      screened through issecretvalue; zero addon comms; zero work before
--      ADDON_LOADED.
--   4. LIVE SETTING: /mp offspec <spec|off> and the Pack Settings "Off-spec"
--      cycler button apply immediately with no UI reload.

local addonName, pkg = ...

local OS = {}
pkg.OffSpec = OS

-- The tooltip line's colour is a theme role, not a local constant
-- (audit A-08): the offSpecUp / offSpecTrade tokens, the same ones the
-- loot-roll and quest-reward pills read, so the three surfaces cannot
-- drift apart. White if the theme is somehow absent — visibly plain,
-- never a hidden second copy of the palette.
local function offSpecRGB(up)
  local T = pkg.Theme
  if type(T) == "table" and type(T.R) == "function" then
    local ok, r, g, b = pcall(T.R, up and "offSpecUp" or "offSpecTrade")
    if ok and type(r) == "number" and type(g) == "number" and type(b) == "number" then
      return r, g, b
    end
  end
  local pal = type(T) == "table" and T.craftPalette or nil
  local c = type(pal) == "table" and pal[up and "skyBlue" or "slateBlue"] or nil
  if type(c) == "table" then return c[1], c[2], c[3] end
  return 1, 1, 1
end

local LINE_PREFIX    = "Off-spec "

OS._runtime = false
OS._hooked = false
OS._evaluating = false

-- ── Safety & client helpers ───────────────────────────────────────────────
local function safeIsSecret(v)
  if v == nil then return false end
  local fn = rawget(_G, "issecretvalue")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn, v)
  return ok and res == true
end

-- Combat read (S4-01): delegates to the pack's one fail-closed helper,
-- pkg.InCombat (Core.lua). The local body below answers only when Core.lua
-- never loaded (a bare spec harness); it keeps the same fail-closed
-- polarity -- a throwing read counts as combat.
local function inCombat()
  if type(pkg.InCombat) == "function" then return pkg.InCombat() end
  local fn = rawget(_G, "InCombatLockdown")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn)
  if not ok or res then return true end
  return false
end

local function playerClass()
  local fn = rawget(_G, "UnitClass")
  if type(fn) ~= "function" then return nil end
  local ok, _, token = pcall(fn, "player")
  if ok and type(token) == "string" and not safeIsSecret(token) and token ~= "" then
    return token
  end
  return nil
end

local function itemIDOf(link)
  if type(link) ~= "string" or safeIsSecret(link) then return nil end
  local id = link:match("item:(%d+)")
  return id and tonumber(id) or nil
end

local function equipLocation(id)
  if type(id) ~= "number" or safeIsSecret(id) then return nil end
  local ci = rawget(_G, "C_Item")
  if type(ci) == "table" and type(ci.GetItemInfoInstant) == "function" then
    local ok, _, _, _, loc = pcall(ci.GetItemInfoInstant, id)
    if ok and type(loc) == "string" and not safeIsSecret(loc) and loc ~= "" then
      return loc
    end
  end
  local fn = rawget(_G, "GetItemInfoInstant")
  if type(fn) == "function" then
    local ok, _, _, _, loc = pcall(fn, id)
    if ok and type(loc) == "string" and not safeIsSecret(loc) and loc ~= "" then
      return loc
    end
  end
  return nil
end

local function touchstoneReady()
  if type(pkg.IsModuleEnabled) == "function" and not pkg.IsModuleEnabled("Touchstone") then
    return false
  end
  if type(pkg.IsModuleInert) == "function" and pkg.IsModuleInert("Touchstone") then
    return false
  end
  local ca = rawget(_G, "ChestAdvisor")
  if type(ca) ~= "table" then return false end
  if type(ca._judgeQuestReward) ~= "function" then return false end
  if type(ca.buildSpec) ~= "function" then return false end
  if type(ca._readWornLinks) ~= "function" then return false end
  return true
end

-- ── Per-character persistence (ChestAdvisorDB.offSpec) ────────────────────
local function ensureDB()
  local db = rawget(_G, "ChestAdvisorDB")
  if type(db) ~= "table" then
    -- Audit O7 follow-up: the same repair Modules.lua's guard makes, made
    -- here too because this path is reachable while Touchstone is inert and
    -- that guard never runs. The corrupt value is kept under `_corrupt`, one
    -- line is said, and the replacement carries the vendored seed's shape
    -- (`role = {}`) rather than a bare {}.
    local repaired = (db ~= nil) and { _corrupt = db, role = {} } or { role = {} }
    rawset(_G, "ChestAdvisorDB", repaired)
    if db ~= nil and type(pkg) == "table" and type(pkg.Print) == "function" then
      pkg.Print("ChestAdvisorDB was not a table; the old value was kept under "
        .. "ChestAdvisorDB._corrupt and the store was reset.")
    end
    return repaired
  end
  return db
end

--- Available spec entries for the player's class (from ChestAdvisor.specsFor).
function OS.SpecsForPlayer()
  local cls = playerClass()
  local ca = rawget(_G, "ChestAdvisor")
  if type(cls) ~= "string" or type(ca) ~= "table" or type(ca.specsFor) ~= "function" then
    return {}
  end
  local ok, list = pcall(ca.specsFor, cls)
  if ok and type(list) == "table" then return list end
  return {}
end

--- Current off-spec entry `{ key, name, role, weightsKey, orderWord }`, or nil.
function OS.Get()
  local db = rawget(_G, "ChestAdvisorDB")
  local key = type(db) == "table" and db.offSpec or nil
  if type(key) ~= "string" or key == "" then return nil end
  local cls = playerClass()
  local ca = rawget(_G, "ChestAdvisor")
  if type(cls) ~= "string" or type(ca) ~= "table" or type(ca.lookupSpec) ~= "function" then
    return nil
  end
  local ok, entry = pcall(ca.lookupSpec, cls, key)
  if ok and type(entry) == "table" then return entry end
  return nil
end

--- Current saved off-spec key, or nil when off.
function OS.GetKey()
  local entry = OS.Get()
  return entry and entry.key or nil
end

--- Display label for Pack Settings button and chat messages.
function OS.Label()
  local entry = OS.Get()
  if type(entry) == "table" and type(entry.name) == "string" and entry.name ~= "" then
    return entry.name
  end
  return "Off"
end

local function notifyChange()
  if type(pkg.RefreshOffSpecUI) == "function" then
    pcall(pkg.RefreshOffSpecUI)
  end
  local sf = rawget(_G, "StatForge")
  if type(sf) == "table" and type(sf.RefreshOffSpecSettings) == "function" then
    pcall(sf.RefreshOffSpecSettings)
  end
  if type(pkg.LootRoll) == "table" and type(pkg.LootRoll.Refresh) == "function" then
    pcall(pkg.LootRoll.Refresh)
  end
  if type(pkg.QuestRewards) == "table" and type(pkg.QuestRewards.Refresh) == "function" then
    pcall(pkg.QuestRewards.Refresh)
  end
  if type(pkg.XpOverlay) == "table" and type(pkg.XpOverlay.RequestRefresh) == "function" then
    pcall(pkg.XpOverlay.RequestRefresh, true)
  end
end

--- Set the character's off-spec by key or alias (e.g. "holy", "prot",
--- "bear", "ele", "resto") or clear it with "off" / "none" / "clear" / nil.
--- Returns (ok, entryOrNil, errMsg).
function OS.Set(arg)
  local db = ensureDB()
  if arg == nil then
    db.offSpec = nil
    notifyChange()
    return true, nil, nil
  end
  local raw = tostring(arg):lower():gsub("^%s+", ""):gsub("%s+$", "")
  if raw == "" or raw == "off" or raw == "none" or raw == "clear" then
    db.offSpec = nil
    notifyChange()
    return true, nil, nil
  end
  local cls = playerClass()
  local ca = rawget(_G, "ChestAdvisor")
  if type(cls) ~= "string" or type(ca) ~= "table" or type(ca.parseSpecArg) ~= "function" then
    return false, nil, "Touchstone spec list is not available"
  end
  local okParse, key = pcall(ca.parseSpecArg, cls, arg)
  if not okParse or type(key) ~= "string" then
    return false, nil, "unknown spec '" .. tostring(arg) .. "'"
  end
  if key == "auto" then
    db.offSpec = nil
    notifyChange()
    return true, nil, nil
  end
  local entry = type(ca.lookupSpec) == "function" and ca.lookupSpec(cls, key) or nil
  if type(entry) ~= "table" then
    return false, nil, "spec '" .. tostring(arg) .. "' is not valid for " .. tostring(cls)
  end
  db.offSpec = entry.key
  notifyChange()
  return true, entry, nil
end

-- ── Spec construction & link evaluation ───────────────────────────────────
--- Build an evaluation spec table for the off-spec by cloning `mainSpec`
--- (keeping level, context, and live cap overrides) and swapping in the
--- off-spec's OWN identity: weightsKey, role, clientRole, name, labels,
--- talent tree, recorded role and stat order.
---
--- H5 (Jeremy, Dec 14 2026): the clone used to carry the MAIN spec's
--- identity fields, so an off-spec was judged partly as the character's
--- active spec. Every identity field is now taken from `entry` or
--- cleared, and only the shared character/environment fields (class,
--- level, context, caps, pools) still come from `mainSpec`.
function OS.BuildSpec(mainSpec, entry)
  entry = entry or OS.Get()
  if type(mainSpec) ~= "table" or type(entry) ~= "table" then return nil end
  local out = {}
  for k, v in pairs(mainSpec) do out[k] = v end
  out.weightsKey = entry.weightsKey or entry.key
  out.role = entry.orderWord or mainSpec.role
  out.clientRole = entry.role or mainSpec.clientRole
  -- Identity: the name Verdict.substantiated and the rogue weapon policy
  -- read is `spec.name`, and the label the line prints is `profileLabel`.
  out.name = entry.name
  out.profileLabel = entry.name
  out.profileSource = "offspec"
  out.specSource = "offspec"
  out.specName = entry.name
  -- `talentTree` is what Verdict reads as "the talents named this spec"
  -- (specNamesHealer). An off-spec is never the character's ACTIVE tree,
  -- so inheriting the main spec's tree answers for the wrong spec.
  out.talentTree = nil
  -- `recordedRole` is what /up role recorded for the ACTIVE spec. An
  -- explicitly chosen Healer off-spec opts into healing evaluation in
  -- every context; any other off-spec records nothing, so it can never
  -- inherit the main spec's "spell" (or be blocked by its "melee").
  out.recordedRole = (out.clientRole == "HEALER" and (out.role == "spell" or out.role == "healer"))
    and "spell" or nil
  local V = rawget(_G, "Verdict")
  if type(V) == "table" and type(V.classRoleOrder) == "function" then
    local okOrd, ord = pcall(V.classRoleOrder, out.class, out.role)
    -- A failed or nil lookup CLEARS the order: leaving the clone's value
    -- in place would judge a spell off-spec on the main spec's melee order.
    out.order = (okOrd and type(ord) == "table") and ord or nil
  end
  return out
end

--- Per-link evaluation memo (audit A-25); see OS.EvaluateLink.
OS._evalCache = {}

--- Evict every memoised off-spec verdict (H6, Dec 14 2026). The memo is
--- keyed on the judgement epoch, and neither combat ending nor item-data
--- arrival moves that epoch -- so a verdict judged while the structured
--- read withheld a secret field would otherwise be replayed forever. The
--- LootRoll re-judge paths call this before they refresh.
function OS.ClearCache()
  OS._evalCache = {}
end

--- Evaluate `link` against the character's configured off-spec.
--- Returns nil when off-spec is unset, Touchstone is off, the off-spec
--- matches the active main spec, the link is non-gear/secret, or the
--- item is already a Main-spec UPGRADE.
--- Otherwise, when the off-spec verdict is UPGRADE, returns:
---   { verdict, reason, specName, specKey, mainVerdict, line, tooltipLine }
function OS.EvaluateLink(link)
  if OS._evaluating then return nil end
  if type(link) ~= "string" or safeIsSecret(link) or link == "" then return nil end
  local entry = OS.Get()
  if type(entry) ~= "table" then return nil end
  if not touchstoneReady() then return nil end

  local id = itemIDOf(link)
  local loc = type(id) == "number" and equipLocation(id) or nil
  if loc == nil then return nil end

  local ca = rawget(_G, "ChestAdvisor")
  local okMain, mainSpec = pcall(ca.buildSpec)
  if not okMain or type(mainSpec) ~= "table" then return nil end

  local offKey = entry.weightsKey or entry.key
  local mainKey = mainSpec.weightsKey
  if mainKey == nil then
    local V = rawget(_G, "Verdict")
    if type(V) == "table" and type(V.weightsKeyFor) == "function" then
      local okWk, wk = pcall(V.weightsKeyFor, mainSpec)
      if okWk then mainKey = wk end
    end
  end
  -- Audit A-25: per-link memo, checked only after every guard above
  -- (secret, off-spec unset, Touchstone off, non-gear) has had its say.
  -- The judges below move only when the judgement epoch (gear, talents,
  -- spec, context), the chosen off-spec or the active main spec does —
  -- all three are in the key, so a hit replays the stored answer (a
  -- stored nil is a real answer) instead of judging again. Item-data
  -- arrival does NOT move the epoch (it only rescans), so an answer
  -- built on an UNKNOWN or an errored judge is never stored — see
  -- memoStore's decisive flag.
  local epoch = (type(ca) == "table" and type(ca._judgeEpoch) == "number")
    and ca._judgeEpoch or nil
  if epoch ~= nil then
    local hit = OS._evalCache[link]
    if type(hit) == "table" and hit.epoch == epoch
      and hit.offKey == offKey and hit.mainKey == mainKey then
      return hit.result
    end
  end
  local function memoStore(result, decisive)
    if epoch ~= nil and decisive ~= false then
      local n = 0
      for _ in pairs(OS._evalCache) do n = n + 1 end
      if n >= 64 then OS._evalCache = {} end
      OS._evalCache[link] = { epoch = epoch, offKey = offKey,
        mainKey = mainKey, result = result }
    end
    return result
  end

  if mainKey ~= nil and mainKey == offKey then return memoStore(nil) end

  local offSpec = OS.BuildSpec(mainSpec, entry)
  if type(offSpec) ~= "table" then return nil end

  -- The judges' raw outcomes, recorded for memoStore's decisive flag:
  -- an answer built on an UNKNOWN (item data not loaded yet) or an
  -- errored judge is shown for this render, exactly as before, but
  -- never stored — the next render re-judges (Hark's review, #280).
  local judgeOkM, judgeMain, judgeOkO, judgeOff = true, nil, true, nil
  local judgeOkWorn = true

  OS._evaluating = true
  local okEval, result = pcall(function()
    local okWorn, wornLinks = pcall(ca._readWornLinks)
    judgeOkWorn = okWorn and type(wornLinks) == "table"
    if not okWorn or type(wornLinks) ~= "table" then wornLinks = {} end

    local offHandSpec, offSpecOffHand, mainHandLoc, wornOffLoc = nil, nil, nil, nil
    local V = rawget(_G, "Verdict")
    if type(V) == "table" and type(V.offHandGate) == "function" then
      if type(ca.readOffHandSpec) == "function" then
        local okOff, off = pcall(ca.readOffHandSpec)
        if okOff then offHandSpec = off end
      end
      -- T-11a: derive off-hand identity from the off-spec itself (role, name,
      -- weightsKey, classDisplay, level) so shields/holdables follow the
      -- off-spec's own offHandGate / shieldPolicy rules rather than main spec's.
      offSpecOffHand = {
        class = offSpec.class or mainSpec.class
          or (type(offHandSpec) == "table" and offHandSpec.class or nil),
        role = entry.role or offSpec.clientRole,
        name = entry.name or offSpec.name,
        weightsKey = entry.weightsKey or entry.key or offSpec.weightsKey,
        level = offSpec.level or mainSpec.level,
        classDisplay = offSpec.classDisplay or mainSpec.classDisplay
          or (type(offHandSpec) == "table" and offHandSpec.classDisplay or nil),
      }
      local ml = wornLinks[16]
      if type(ml) == "string" then mainHandLoc = equipLocation(itemIDOf(ml)) end
      local ol = wornLinks[17]
      if type(ol) == "string" then wornOffLoc = equipLocation(itemIDOf(ol)) end
    end

    local okM, mainVerdict = pcall(ca._judgeQuestReward,
      link, loc, id, mainSpec, wornLinks, offHandSpec, mainHandLoc, wornOffLoc)
    if not okM and type(pkg.ReportCaughtError) == "function" then
      pkg.ReportCaughtError("the off-spec judge (main spec)", mainVerdict)
    end
    judgeOkM, judgeMain = okM, mainVerdict
    if okM and mainVerdict == "UPGRADE" then
      return nil
    end

    local okO, offVerdict, offReason = pcall(ca._judgeQuestReward,
      link, loc, id, offSpec, wornLinks, offSpecOffHand, mainHandLoc, wornOffLoc)
    if not okO and type(pkg.ReportCaughtError) == "function" then
      pkg.ReportCaughtError("the off-spec judge", offVerdict)
    end
    judgeOkO, judgeOff = okO, offVerdict
    if not okO or offVerdict ~= "UPGRADE" then
      return nil
    end

    local line = LINE_PREFIX .. "upgrade (" .. tostring(entry.name) .. ")"
    -- The tooltip surface's fuller line (owner ruling, Dec 22 2026): the
    -- same callout carrying the judge's reason — its margin phrase — so a
    -- player deciding whether to keep an item for the off-spec sees the
    -- size of the win, not just the word. `line` stays bare: the loot-roll
    -- and quest-reward pills and the post-call fallback render it exactly
    -- as they always have.
    local tooltipLine = line
    if type(offReason) == "string" and offReason ~= "" then
      tooltipLine = line .. " — " .. offReason
    end
    return {
      verdict = offVerdict,
      reason = offReason,
      specName = entry.name,
      specKey = entry.key,
      mainVerdict = okM and mainVerdict or nil,
      line = line,
      tooltipLine = tooltipLine,
    }
  end)
  OS._evaluating = false

  if not okEval then return nil end
  -- H6: an in-combat judgement is NOT decisive. A secret field withheld
  -- from the structured read drops a worn line whole, so the same pair can
  -- judge differently once combat ends -- and neither combat ending nor
  -- item-data arrival moves the epoch the memo is keyed on. Compute and
  -- return the result either way (a live render wants an answer), and let
  -- a clean pre-combat entry still be read above; just never STORE an
  -- in-combat one.
  local decisive = not inCombat()
    and judgeOkM and judgeOkO and judgeOkWorn
    and judgeMain ~= "UNKNOWN" and judgeOff ~= "UNKNOWN"
  return memoStore(result, decisive)
end


-- ── Tooltip hook ──────────────────────────────────────────────────────────
local function isScanTooltip(tip)
  if type(tip) ~= "table" then return true end
  if type(tip.GetName) == "function" then
    local ok, name = pcall(tip.GetName, tip)
    if ok and type(name) == "string" and name:lower():find("scan", 1, true) ~= nil then
      return true
    end
  end
  return false
end

local function tooltipHasOffSpecLine(tip)
  if type(tip) ~= "table" then return false end
  if type(tip.GetName) ~= "function" or type(tip.NumLines) ~= "function" then return false end
  local okN, name = pcall(tip.GetName, tip)
  local okC, count = pcall(tip.NumLines, tip)
  if not okN or type(name) ~= "string" or not okC or type(count) ~= "number" then return false end
  for i = 1, count do
    local fs = rawget(_G, name .. "TextLeft" .. i)
    if type(fs) == "table" and type(fs.GetText) == "function" then
      local okT, text = pcall(fs.GetText, fs)
      if okT and type(text) == "string" and not safeIsSecret(text)
        and text:sub(1, #LINE_PREFIX) == LINE_PREFIX then
        return true
      end
    end
  end
  return false
end

local function extractTooltipLink(tip, data)
  if type(data) == "table" then
    local hl = data.hyperlink
    if type(hl) == "string" and not safeIsSecret(hl) and hl ~= "" then
      return hl
    end
  end
  if type(tip) == "table" and type(tip.GetItem) == "function" then
    local ok, _, link = pcall(tip.GetItem, tip)
    if ok and type(link) == "string" and not safeIsSecret(link) and link ~= "" then
      return link
    end
  end
  return nil
end

function OS._onTooltipItem(tip, data)
  if OS._evaluating then return end
  if isScanTooltip(tip) then return end
  if tooltipHasOffSpecLine(tip) then return end
  local link = extractTooltipLink(tip, data)
  if link == nil then return end
  local res = OS.EvaluateLink(link)
  if type(res) ~= "table" or type(res.line) ~= "string" then return end
  local r, g, b = offSpecRGB(res.verdict == "UPGRADE")
  if type(tip.AddLine) == "function" then
    pcall(tip.AddLine, tip, res.line, r, g, b, true)
  end
end

-- The pre-call's line-data mark, the sibling of Touchstone's own
-- TOOLTIP_UI.LINE_MARK: how a rebuilt tooltip's data list recognises the
-- line this module put there (see OS._onTooltipItemPreCall).
local OS_LINE_MARK = "__mightiePackOffSpec"

-- A colour object for the client's line-data model, the shape the vendored
-- pre-call builds: CreateColor when the client has it, else the one method
-- the render path calls.
local function dataLineColour(r, g, b)
  local cc = rawget(_G, "CreateColor")
  if type(cc) == "function" then
    local ok, colour = pcall(cc, r, g, b)
    if ok and type(colour) == "table" then return colour end
  end
  return { GetRGB = function() return r, g, b end }
end

-- Touchstone's line-data mark, read from the table the vendored module
-- publishes (ChestAdvisor._tooltipUI.LINE_MARK) so the two cannot drift;
-- the literal is only a fallback for a build that does not publish it.
local function touchstoneLineMark()
  local ca = rawget(_G, "ChestAdvisor")
  local ui = type(ca) == "table" and ca._tooltipUI or nil
  if type(ui) == "table" and type(ui.LINE_MARK) == "string" and ui.LINE_MARK ~= "" then
    return ui.LINE_MARK
  end
  return "__touchstoneVerdict"
end

--- The pre-call (owner ruling, Dec 22 2026): the off-spec line belongs
--- directly under Touchstone's verdict, inside the item's own line list.
--- The post-call above appends at the very end of the rendered tooltip,
--- where the line landed under other addons' blocks (MasterCraft's table,
--- in the owner's screenshot). Mirrors the vendored pre-call's discipline:
--- the item's own (primary) data only, rebuild-safe (a cached data table
--- is reused on TOOLTIP_DATA_UPDATE, so our marked tail is stripped and
--- rebuilt, never duplicated), and never returns true (a pre-call that
--- returns true terminates the tooltip).
function OS._onTooltipItemPreCall(tip, data)
  if OS._evaluating then return end
  if isScanTooltip(tip) then return end
  if type(data) ~= "table" or type(data.lines) ~= "table" then return end
  if type(tip) == "table" and type(tip.GetPrimaryTooltipData) == "function" then
    local ok, primary = pcall(tip.GetPrimaryTooltipData, tip)
    if ok and primary ~= nil and primary ~= data then return end
  end
  local lines = data.lines
  while #lines > 0 and type(lines[#lines]) == "table" and lines[#lines][OS_LINE_MARK] do
    lines[#lines] = nil
  end
  for i = 1, #lines do
    local ld = lines[i]
    if type(ld) == "table" and ld[OS_LINE_MARK] then return end
  end
  local link = extractTooltipLink(tip, data)
  if link == nil then return end
  local res = OS.EvaluateLink(link)
  if type(res) ~= "table" then return end
  local text = (type(res.tooltipLine) == "string" and res.tooltipLine) or res.line
  if type(text) ~= "string" then return end
  -- Directly under the verdict: after the LAST line carrying Touchstone's
  -- mark (the verdict headline and its detail lines). No marked line —
  -- the main verdict was suppressed, or Touchstone is inert — the line
  -- goes at the end of the item's own list, still above every block a
  -- post-call appends.
  local mark = touchstoneLineMark()
  local at = #lines
  for i = 1, #lines do
    local ld = lines[i]
    if type(ld) == "table" and ld[mark] then at = i end
  end
  local r, g, b = offSpecRGB(res.verdict == "UPGRADE")
  table.insert(lines, at + 1, {
    leftText = text,
    leftColor = dataLineColour(r, g, b),
    wrapText = true,
    [OS_LINE_MARK] = true,
  })
end

function OS.InstallTooltipHook()
  if OS._hooked then return true end
  local proc = rawget(_G, "TooltipDataProcessor")
  local enum = rawget(_G, "Enum")
  local dataType = type(enum) == "table" and type(enum.TooltipDataType) == "table"
    and enum.TooltipDataType.Item or nil
  if type(proc) == "table" and dataType ~= nil then
    local installed = false
    if type(proc.AddTooltipPreCall) == "function" then
      -- The pre-call places the line; the post-call stays registered as
      -- the fallback for surfaces the pre-call cannot reach. The two can
      -- never print the line twice: _onTooltipItem reads the rendered
      -- lines first, and the pre-call's line carries the same
      -- "Off-spec " lead it looks for.
      if pcall(proc.AddTooltipPreCall, dataType, OS._onTooltipItemPreCall) then
        installed = true
      end
    end
    if type(proc.AddTooltipPostCall) == "function" then
      if pcall(proc.AddTooltipPostCall, dataType, OS._onTooltipItem) then
        installed = true
      end
    end
    if installed then
      OS._hooked = true
      return true
    end
  end
  local hookedAny = false
  for _, tipName in ipairs({ "GameTooltip", "ItemRefTooltip" }) do
    local tip = rawget(_G, tipName)
    if type(tip) == "table" and type(tip.HookScript) == "function" then
      local ok = pcall(tip.HookScript, tip, "OnTooltipSetItem", function(self)
        OS._onTooltipItem(self, nil)
      end)
      if ok then hookedAny = true end
    end
  end
  if hookedAny then OS._hooked = true end
  return hookedAny
end

--- Slash handler for `/mp offspec [spec|off]`.
function OS.HandleSlash(rest)
  local arg = type(rest) == "string" and rest:gsub("^%s+", ""):gsub("%s+$", "") or ""
  if arg == "" then
    local list = OS.SpecsForPlayer()
    local keys = {}
    for _, e in ipairs(list) do keys[#keys + 1] = e.key end
    pkg.Print("off-spec: " .. OS.Label()
      .. (#keys > 0 and (" (options: " .. table.concat(keys, ", ") .. ", off)") or ""))
    return
  end
  local ok, entry, err = OS.Set(arg)
  if not ok then
    pkg.Print("off-spec: " .. tostring(err or "invalid spec"))
    return
  end
  if entry then
    pkg.Print("off-spec set to " .. tostring(entry.name) .. " (applies live)")
  else
    pkg.Print("off-spec cleared (off)")
  end
end

--- One-line diagnostic for `/mp status`.
function OS.ProbeLine()
  return "off-spec: " .. OS.Label()
end
pkg.OffSpecProbeLine = function() return OS.ProbeLine() end

function OS.EnableRuntime()
  if OS._runtime then return true end
  OS._runtime = true
  OS.InstallTooltipHook()
  return true
end

-- Self-arm on MightiePack ADDON_LOADED (zero work before addon load).
do
  local cf = rawget(_G, "CreateFrame")
  if type(cf) == "function" then
    local okB, boot = pcall(cf, "Frame")
    if okB and type(boot) == "table" then
      if type(boot.RegisterEvent) == "function" then
        pcall(boot.RegisterEvent, boot, "ADDON_LOADED")
      end
      if type(boot.SetScript) == "function" then
        pcall(boot.SetScript, boot, "OnEvent", function(_, event, arg1)
          if event == "ADDON_LOADED" and arg1 == addonName then
            pcall(OS.EnableRuntime)
            if type(boot.UnregisterEvent) == "function" then
              pcall(boot.UnregisterEvent, boot, "ADDON_LOADED")
            end
          end
        end)
      end
    end
  end
end
