-- MightiePack / XpOverlay — the turn-in XP overlay (idea card
-- bruce/2026-12-05-xp-bar-turnin-overlay-idea.md; Jeremy's build word
-- Dec 6, 2026, with Hark's guardrails adopted verbatim).
--
-- One question, answered where it is asked: "What is my turn-in run
-- worth?" Sum the reward XP of every quest in the log that is COMPLETE
-- (ready to hand in) and draw that amount as a gold segment on the XP
-- bar, starting at the player's current XP. Not a module in the
-- registry's sense — it has no page and no verdicts — just a pack
-- feature with a Pack Settings toggle, on by default.
--
-- THE GUARDRAILS (Hark's, adopted by Jeremy Dec 6, 2026):
--
--   1. OUR OWN FRAME ONLY. The overlay is a frame this file creates,
--      parented to UIParent and anchored TO the XP bar. It never
--      re-parents, resizes, hooks or SetScripts any Blizzard frame, and
--      never hooks a Blizzard bar function: the bar is READ (geometry,
--      visibility) at refresh time and otherwise left alone.
--   2. FAIL QUIET. When no Blizzard XP bar is found — hidden, or
--      replaced by Edit Mode / ElvUI / ClassicUI Forever / ForeverUI —
--      there is no overlay, no error and no chat. /mp status reports
--      which bar frame discovery found.
--   3. DISTINCT FROM RESTED XP. Rested XP shades the bar pale blue;
--      this segment is the pack's warm craft gold (Theme tokens
--      xpSegment / xpSegmentMark), so the two can never be confused.
--   4. OVERFLOW. When current XP + pending turn-in XP passes the next
--      level, the segment caps at the bar's end, a bright mark stands
--      at the cap, and the tooltip states the total and the remainder
--      into the next level.
--   5. HIDDEN WHEN THERE IS NOTHING TO SAY: at max level, and when no
--      quest in the log is complete.
--   6. THROTTLED REFRESH on QUEST_LOG_UPDATE and PLAYER_XP_UPDATE,
--      coalesced. In combat there is NO quest-log scan — a refresh
--      redraws from the cached totals only, and the deferred scan runs
--      on PLAYER_REGEN_ENABLED.
--   7. A Pack Settings toggle ("Turn-in XP overlay"), ON by default,
--      persisted in MightiePackDB like the pack's other settings.
--
-- THE API SURFACE, proven by Jeremy's in-game probes (Dec 6, 2026) —
-- this fork's mix, not any other client's: enumerate with
-- C_QuestLog.GetNumQuestLogEntries + C_QuestLog.GetInfo (whose table
-- carries title / questID / isHeader and NO isComplete field);
-- completion is C_QuestLog.IsComplete(questID); the reward is the
-- LEGACY global GetQuestLogRewardXP(questID), which returns the XP
-- twice — the FIRST return is the value — and answers for incomplete
-- quests too, so the IsComplete filter is what counts. The legacy
-- GetNumQuestLogEntries / GetQuestLogTitle are NIL on this client and
-- are never used here.
--
-- DISCOVERY V2 (v0.3.77-beta): the first discovery guessed frame names
-- this fork does not carry — Jeremy's client answered "xp bar: none"
-- while his log held twelve finished quests. His probes mapped the
-- real bar: the modern Mainline status-tracking system, where the XP
-- bar lives inside the named global MainStatusTrackingBarContainer
-- as an UNNAMED pooled wrapper (a sibling container,
-- SecondaryStatusTrackingBarContainer, holds the second bar), and
-- the widget itself is the wrapper's StatusBar descendant. Discovery
-- now walks those containers and judges candidates by the only reads
-- this client allows on a bar: its object type, its visibility, its
-- width, and its fill texture's file id — the XP bar's is 8143695,
-- proven live. The bar's own numbers are SECRET values on this
-- client (a probe that tried to compare them errored on the spot),
-- so neither discovery nor the draw ever reads the bar's current
-- amount or its range; the player's XP comes from UnitXP, as before.
-- Pooled frames are reused without notice, so discovery runs again
-- on every refresh and a pick is never trusted past the draw that
-- made it — a combat redraw re-anchors to the cached pick only.

local addonName, pkg = ...

local XO = {}
pkg.XpOverlay = XO

-- The cached scan: { total = <xp>, count = <quests>, upgrades = { ... } }.
-- Draws and tooltip hovers read this and only this, which is what makes a
-- combat redraw scan-free.
XO.cache = { total = 0, count = 0, upgrades = {} }
XO.MAX_TOOLTIP_UPGRADES = 6
-- The last draw's outcome, kept for the tooltip and the probe line.
XO.state = { visible = false }
-- The bar frame discovery last found (a name, or nil when none).
XO.barName = nil
-- The cached pick: the bar frame the last full discovery chose, and
-- the description it chose it under. A combat redraw re-anchors to
-- this and nothing else — discovery is refresh work, and no refresh
-- work beyond a redraw happens in combat (guardrail 6).
XO._bar = nil
XO._barDesc = nil

local THROTTLE = 0.2 -- seconds of pending time before a refresh runs

-- ── Settings ──────────────────────────────────────────────────────────
local function featureSettings()
  if type(pkg.GetSettings) ~= "function" then return nil end
  local ok, s = pcall(pkg.GetSettings)
  if not ok or type(s) ~= "table" then return nil end
  if s.xpOverlay ~= nil and type(s.xpOverlay) ~= "table" then
    -- A non-table sub-key gets the root store's discipline (audit
    -- F6 / Hark S3-08): keep the value under _corrupt, say so once,
    -- and only then reset — the old shape replaced it silently.
    -- Kept values do not nest: corrupting the same key twice
    -- overwrites the first kept value (Ara's group-8 review note).
    local bad = s.xpOverlay
    s.xpOverlay = {}
    if type(s._corrupt) == "table" then
      s._corrupt.xpOverlay = bad
    elseif s._corrupt == nil then
      s._corrupt = { xpOverlay = bad }
    else
      s._corrupt = { kept = s._corrupt, xpOverlay = bad }
    end
    if type(pkg.Print) == "function" then
      pkg.Print("MightiePackDB.xpOverlay was not a table; the old value was kept under "
        .. "MightiePackDB._corrupt.xpOverlay and the setting was reset.")
    end
  end
  if type(s.xpOverlay) ~= "table" then s.xpOverlay = {} end
  if s.xpOverlay.enabled == nil then s.xpOverlay.enabled = true end
  return s.xpOverlay
end

--- The toggle's state: ON unless the saved setting says otherwise.
function XO.Enabled()
  local s = featureSettings()
  if type(s) == "table" then return s.enabled and true or false end
  return true
end

--- Write the toggle and apply it now (no reload): off hides the
--- overlay; on rescans (out of combat) and redraws.
function XO.SetEnabled(on)
  on = on and true or false
  local s = featureSettings()
  if type(s) == "table" then s.enabled = on end
  if on then
    if XO._runtime then
      if XO.InCombat() then
        -- Turning on mid-fight (audit round 2, B-sibling of guardrail 6):
        -- draw from the cache only — no scan and no bar discovery — and
        -- let the deferred-scan flag carry the real scan to
        -- PLAYER_REGEN_ENABLED, exactly like a combat refresh.
        XO._scanDeferred = true
        XO.Draw(true)
      else
        XO.Scan()
        XO.Draw()
      end
    end
  else
    if type(XO.overlay) == "table" and type(XO.overlay.Hide) == "function" then
      pcall(XO.overlay.Hide, XO.overlay)
    end
    XO.state = { visible = false }
  end
  if type(XO._applyOnUpdate) == "function" then pcall(XO._applyOnUpdate) end
  return on
end

-- Combat read (S4-01): delegates to pkg.InCombat (Core.lua); the local
-- body below answers only when Core.lua never loaded (a bare spec
-- harness) and keeps the same fail-closed polarity.
function XO.InCombat()
  if type(pkg.InCombat) == "function" then return pkg.InCombat() end
  if type(InCombatLockdown) ~= "function" then return false end
  local ok, v = pcall(InCombatLockdown)
  if not ok or v then return true end
  return false
end

-- ── Bar discovery ─────────────────────────────────────────────────────
-- Named candidates first, in the order this fork's family of clients
-- carries them; then the modern manager's children, preferring a child
-- whose name speaks of XP; then the container walk (discovery v2, see
-- the header). Discovery READS globals and child lists only — nothing
-- here touches the found frame (guardrail 1).
local BAR_CANDIDATES = { "MainMenuExpBar", "StatusTrackingBar", "ExperienceBar" }

-- The XP bar's fill texture on this client, proven by Jeremy's probe
-- (Dec 6, 2026): of the twelve pooled StatusBars across both tracking
-- containers, exactly one was visible — width 891, this texture.
-- Hidden pooled bars can carry it too, so the texture is a preference
-- among VISIBLE candidates, never the test on its own.
local XP_BAR_TEXTURE = 8143695
local BAR_CONTAINERS = {
  "MainStatusTrackingBarContainer", "SecondaryStatusTrackingBarContainer",
}

local function isFrame(x)
  return type(x) == "table" or type(x) == "userdata"
end

--- Guarded method read for the walk: a frame here may be any pooled
--- object the client hands back, so every call is pcall-wrapped and a
--- surprise reads as "no answer", never as an error (guardrail 2).
local function mcall(obj, name, ...)
  if not isFrame(obj) then return nil end
  local f = obj[name]
  if type(f) ~= "function" then return nil end
  local ok, r = pcall(f, obj, ...)
  if not ok then return nil end
  return r
end

--- A frame's children as a list. The client returns them as varargs;
--- this pack's test harness returns a single array instead, so one
--- lone return that is itself a plain list is the list, not a child
--- (a frame never looks like one: it carries children of its own).
local function childrenOf(f)
  if not isFrame(f) or type(f.GetChildren) ~= "function" then return {} end
  local res = { pcall(f.GetChildren, f) }
  if not res[1] then return {} end
  local out = {}
  for i = 2, #res do out[#out + 1] = res[i] end
  if #out == 1 and type(out[1]) == "table" then
    local only = out[1]
    if type(only[1]) == "table"
      or (only[1] == nil and only.GetChildren == nil and only.children == nil) then
      local arr = {}
      for _, c in ipairs(only) do arr[#arr + 1] = c end
      return arr
    end
  end
  return out
end

--- Every StatusBar-typed descendant of a root frame, in walk order.
local function collectBars(f, out, seen, depth)
  if not isFrame(f) or seen[f] or depth > 10 then return end
  seen[f] = true
  for _, child in ipairs(childrenOf(f)) do
    if isFrame(child) then
      if mcall(child, "GetObjectType") == "StatusBar" then
        out[#out + 1] = child
      end
      collectBars(child, out, seen, depth + 1)
    end
  end
end

--- The fill texture's file id — a plain number this client answers
--- freely, unlike the bar's own (secret) numbers, which the walk
--- never asks for.
local function barTextureID(bar)
  local tex = mcall(bar, "GetStatusBarTexture")
  if not isFrame(tex) then return nil end
  return tonumber(mcall(tex, "GetTexture"))
end

local function describePick(containerName, texture)
  if texture then
    return ("%s > StatusBar (texture %d)"):format(containerName, texture)
  end
  return ("%s > StatusBar"):format(containerName)
end

--- The container walk. Candidates are StatusBar descendants of the
--- two tracking containers that are VISIBLE (the IsVisible chain is
--- the client's own answer, ancestors included) with a real width.
--- Selection: a visible candidate wearing the XP texture wins; a
--- single visible candidate is accepted without it; several visible
--- candidates with no texture match is a guess between live bars,
--- and discovery refuses to guess — no pick, fail quiet.
local function findContainerBar()
  local visible = {}
  for _, cname in ipairs(BAR_CONTAINERS) do
    local container = rawget(_G, cname)
    if isFrame(container) then
      local bars = {}
      collectBars(container, bars, {}, 0)
      for _, bar in ipairs(bars) do
        if mcall(bar, "IsVisible") == true then
          local w = tonumber(mcall(bar, "GetWidth"))
          if w and w > 0 then
            visible[#visible + 1] = {
              bar = bar, container = cname, texture = barTextureID(bar),
            }
          end
        end
      end
    end
  end
  if #visible == 0 then return nil, nil end
  for _, cand in ipairs(visible) do
    if cand.texture == XP_BAR_TEXTURE then
      return cand.bar, describePick(cand.container, cand.texture)
    end
  end
  if #visible == 1 then
    local cand = visible[1]
    return cand.bar, describePick(cand.container, cand.texture)
  end
  return nil, nil
end

--- A directly-named or manager-child candidate counts only when it
--- is actually on screen (outside audit MP-4): visible, with a real
--- width — the same test the container walk applies below. A hidden
--- pooled bar wearing a candidate's name, or sitting in the manager
--- wearing XP's, is not the player's XP bar; an overlay anchored to
--- it would paint on nothing. Both reads go through mcall, so a
--- surprise answers "not live", never an error.
local function candidateLive(f)
  if mcall(f, "IsVisible") ~= true then return false end
  local w = tonumber(mcall(f, "GetWidth"))
  return w ~= nil and w > 0
end

--- Selection order (MP-4, with Jeremy's ruling A on top): a live
--- named global, then a live manager child (XP-named first), then
--- the container walk. Only when all three find nothing live does
--- discovery fall back to the first candidate from the first two
--- paths that EXISTS but is not live — Draw then classifies it
--- "bar-hidden", keeping "your bar exists but is hidden" distinct
--- from "no bar exists" (the P8 pin). The fallback is a last
--- resort only: it never outranks a live bar from any source,
--- the container walk included.
function XO.FindBar()
  local hiddenFallback, hiddenName = nil, nil
  for _, name in ipairs(BAR_CANDIDATES) do
    local f = rawget(_G, name)
    if type(f) == "table" then
      if candidateLive(f) then return f, name end
      if not hiddenFallback then hiddenFallback, hiddenName = f, name end
    end
  end
  local mgr = rawget(_G, "StatusTrackingBarManager")
  if type(mgr) == "table" and type(mgr.GetChildren) == "function" then
    local res = { pcall(mgr.GetChildren, mgr) }
    if res[1] then
      local firstBar, firstName = nil, nil
      for i = 2, #res do
        local child = res[i]
        if type(child) == "table" and type(child.GetObjectType) == "function" then
          local okT, kind = pcall(child.GetObjectType, child)
          if okT and kind == "StatusBar" then
            local cname = nil
            if type(child.GetName) == "function" then
              local okN, n = pcall(child.GetName, child)
              if okN and type(n) == "string" and n ~= "" then cname = n end
            end
            if candidateLive(child) then
              if cname and cname:lower():find("xp", 1, true) then
                return child, cname
              end
              if not firstBar then
                firstBar, firstName = child, cname or "StatusTrackingBarManager child"
              end
            elseif not hiddenFallback then
              hiddenFallback = child
              hiddenName = cname or "StatusTrackingBarManager child"
            end
          end
        end
      end
      if firstBar then return firstBar, firstName end
    end
  end
  local cbar, cdesc = findContainerBar()
  if cbar then return cbar, cdesc end
  if hiddenFallback then return hiddenFallback, hiddenName end
  return nil, nil
end

-- ── Quest-upgrade bridge (Phase 4 PR #4: Touchstone x XpOverlay) ──────
-- Scans completed quests' reward items out of combat using Touchstone's own
-- ChestAdvisor._judgeQuestReward and pkg.OffSpec.EvaluateLink seams — zero
-- duplicated math, zero vendored edits, and never mutates the player's
-- selected quest in the Quest Log.
local function safeIsSecret(v)
  if v == nil then return false end
  local fn = rawget(_G, "issecretvalue")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn, v)
  return ok and res == true
end

--- A number safe to compare (H9, Dec 14 2026) — the H8 helper, same order:
--- secret FIRST (a secret reports type(v) == "number" and throws on any
--- comparison), then type, then NaN.
local function safeNum(v)
  if safeIsSecret(v) then return nil end
  if type(v) ~= "number" or v ~= v then return nil end
  return v
end

local function touchstoneReady()
  local ca = rawget(_G, "ChestAdvisor")
  if type(ca) ~= "table"
    or type(ca._judgeQuestReward) ~= "function"
    or type(ca.buildSpec) ~= "function"
    or type(ca._readWornLinks) ~= "function" then
    return false
  end
  if type(pkg.IsModuleEnabled) == "function" then
    local ok, on = pcall(pkg.IsModuleEnabled, "Touchstone")
    if not (ok and on == true) then return false end
  end
  if type(pkg.IsModuleInert) == "function" then
    local ok, inert = pcall(pkg.IsModuleInert, "Touchstone")
    if ok and inert == true then return false end
  end
  return true
end

local function itemIDOf(link)
  if type(link) ~= "string" or safeIsSecret(link) then return nil end
  local id = link:match("item:(%d+)")
  return id and tonumber(id) or nil
end

local function itemEquipLoc(itemID)
  if type(itemID) ~= "number" or safeIsSecret(itemID) then return nil end
  local ci = rawget(_G, "C_Item")
  if type(ci) == "table" and type(ci.GetItemInfoInstant) == "function" then
    local ok, _, _, _, loc = pcall(ci.GetItemInfoInstant, itemID)
    if ok and type(loc) == "string" and not safeIsSecret(loc)
      and loc ~= "" and loc ~= "INVTYPE_NON_EQUIP" and loc ~= "INVTYPE_BAG" then
      return loc
    end
  end
  local fn = rawget(_G, "GetItemInfoInstant")
  if type(fn) == "function" then
    local ok, _, _, _, loc = pcall(fn, itemID)
    if ok and type(loc) == "string" and not safeIsSecret(loc)
      and loc ~= "" and loc ~= "INVTYPE_NON_EQUIP" and loc ~= "INVTYPE_BAG" then
      return loc
    end
  end
  return nil
end

local function resolveItemLink(itemID)
  if type(itemID) ~= "number" or safeIsSecret(itemID) then return nil, nil end
  local ci = rawget(_G, "C_Item")
  if type(ci) == "table" and type(ci.GetItemInfo) == "function" then
    local ok, name, link = pcall(ci.GetItemInfo, itemID)
    if ok and not safeIsSecret(name) and not safeIsSecret(link)
      and type(link) == "string" and link ~= "" then
      return type(name) == "string" and name or nil, link
    end
  end
  local fn = rawget(_G, "GetItemInfo")
  if type(fn) == "function" then
    local ok, name, link = pcall(fn, itemID)
    if ok and not safeIsSecret(name) and not safeIsSecret(link)
      and type(link) == "string" and link ~= "" then
      return type(name) == "string" and name or nil, link
    end
  end
  return nil, nil
end

local function deferItemLoad(itemID)
  if type(itemID) ~= "number" or safeIsSecret(itemID) then return end
  XO._deferredItems = XO._deferredItems or {}
  if XO._deferredItems[itemID] then return end
  local item = rawget(_G, "Item")
  if type(item) ~= "table" or type(item.CreateFromItemID) ~= "function" then return end
  local ok, obj = pcall(item.CreateFromItemID, item, itemID)
  if not ok or type(obj) ~= "table" or type(obj.ContinueOnItemLoad) ~= "function" then return end
  XO._deferredItems[itemID] = true
  local okReg = pcall(obj.ContinueOnItemLoad, obj, function()
    XO._deferredItems[itemID] = nil
    if XO.Enabled() then XO.RequestRefresh(true) end
  end)
  if not okReg then XO._deferredItems[itemID] = nil end
end

--- Evaluate reward items for already-completed quests out of combat.
--- Returns a sorted list of ready-to-turn-in gear upgrades (Main-spec
--- upgrades first, then Off-spec upgrades). Fails quiet when Touchstone
--- or quest reward APIs are absent.
function XO.ScanQuestUpgrades(completedQuests)
  if XO.InCombat() then return {} end
  if type(completedQuests) ~= "table" or #completedQuests == 0 then return {} end
  if not touchstoneReady() then return {} end

  local numChoicesFn = rawget(_G, "GetNumQuestLogChoices")
  local choiceInfoFn = rawget(_G, "GetQuestLogChoiceInfo")
  local numRewardsFn = rawget(_G, "GetNumQuestLogRewards")
  local rewardInfoFn = rawget(_G, "GetQuestLogRewardInfo")
  if not (type(numChoicesFn) == "function" and type(choiceInfoFn) == "function")
    and not (type(numRewardsFn) == "function" and type(rewardInfoFn) == "function") then
    return {}
  end

  local ca = rawget(_G, "ChestAdvisor")

  -- Audit A-24: per-reward verdict memo across scans, keyed by
  -- ChestAdvisor's judgement epoch — gear, talents, spec and context
  -- changes bump it, and a new epoch starts a fresh memo. Item-data
  -- arrival does NOT bump the epoch (it only rescans), which is why
  -- UNKNOWN is never stored below: a verdict read from unloaded item
  -- data must be re-judged once the data lands, not replayed. The
  -- scan still walks and screens every reward on every pass (the
  -- secret screens and item-load defers run exactly as before); it
  -- just stops re-judging rewards whose verdict cannot have moved.
  local epoch = (type(ca) == "table" and type(ca._judgeEpoch) == "number")
    and ca._judgeEpoch or nil
  if epoch ~= XO._verdictMemoEpoch then
    XO._verdictMemo = {}
    XO._verdictMemoEpoch = epoch
  end

  local okSpec, mainSpec = pcall(ca.buildSpec)
  if not okSpec or type(mainSpec) ~= "table" then return {} end

  local okWorn, wornLinks = pcall(ca._readWornLinks)
  if not okWorn or type(wornLinks) ~= "table" then wornLinks = {} end

  local offHandSpec, mainHandLoc, wornOffLoc = nil, nil, nil
  local V = rawget(_G, "Verdict")
  if type(V) == "table" and type(V.offHandGate) == "function" then
    if type(ca.readOffHandSpec) == "function" then
      local okOff, off = pcall(ca.readOffHandSpec)
      if okOff then offHandSpec = off end
    end
    local ml = wornLinks[16]
    if type(ml) == "string" then mainHandLoc = itemEquipLoc(itemIDOf(ml)) end
    local ol = wornLinks[17]
    if type(ol) == "string" then wornOffLoc = itemEquipLoc(itemIDOf(ol)) end
  end

  local osMod = pkg.OffSpec
  local hasOffSpec = type(osMod) == "table" and type(osMod.EvaluateLink) == "function"

  local mainUpgrades, offUpgrades = {}, {}
  local seen = {}

  local function inspectReward(q, rawName, itemID)
    if safeIsSecret(q.questID) or type(q.questID) ~= "number" then return end
    if safeIsSecret(itemID) or type(itemID) ~= "number" or itemID <= 0 then return end
    local key = tostring(q.questID) .. ":" .. tostring(itemID)
    if seen[key] then return end
    seen[key] = true

    local loc = itemEquipLoc(itemID)
    if not loc then return end

    local resolvedName, link = resolveItemLink(itemID)
    if not link then
      deferItemLoad(itemID)
      return
    end
    local displayName = resolvedName
      or (not safeIsSecret(rawName) and type(rawName) == "string" and rawName ~= "" and rawName)
      or link:match("%[(.-)%]")
      or ("Item " .. tostring(itemID))

    local okM, verdict
    local memoK = (epoch ~= nil) and (epoch .. "|" .. key) or nil
    if memoK ~= nil and XO._verdictMemo[memoK] ~= nil then
      okM, verdict = true, XO._verdictMemo[memoK]
    else
      okM, verdict = pcall(ca._judgeQuestReward,
        link, loc, itemID, mainSpec, wornLinks, offHandSpec, mainHandLoc, wornOffLoc)
      if okM and memoK ~= nil and type(verdict) == "string"
        and verdict ~= "UNKNOWN" then
        XO._verdictMemo[memoK] = verdict
      end
    end
    if not okM and type(pkg.ReportCaughtError) == "function" then
      pkg.ReportCaughtError("the turn-in XP judge", verdict)
    end
    if okM and verdict == "UPGRADE" then
      mainUpgrades[#mainUpgrades + 1] = {
        questID = q.questID,
        questTitle = q.title,
        itemID = itemID,
        itemName = displayName,
        link = link,
        kind = "upgrade",
      }
      return
    end

    if hasOffSpec then
      local okO, res = pcall(osMod.EvaluateLink, link)
      if okO and type(res) == "table" and res.verdict == "UPGRADE" then
        offUpgrades[#offUpgrades + 1] = {
          questID = q.questID,
          questTitle = q.title,
          itemID = itemID,
          itemName = displayName,
          link = link,
          kind = "offspec",
          specName = res.specName,
        }
      end
    end
  end

  for _, q in ipairs(completedQuests) do
    local qid = q.questID
    if type(numChoicesFn) == "function" and type(choiceInfoFn) == "function" then
      local okN, n = pcall(numChoicesFn, qid)
      if okN and not safeIsSecret(n) and type(n) == "number" and n > 0 then
        for idx = 1, n do
          local okI, name, _, _, _, _, itemID = pcall(choiceInfoFn, idx, qid)
          if okI then inspectReward(q, name, itemID) end
        end
      end
    end
    if type(numRewardsFn) == "function" and type(rewardInfoFn) == "function" then
      local okN, n = pcall(numRewardsFn, qid)
      if okN and not safeIsSecret(n) and type(n) == "number" and n > 0 then
        for idx = 1, n do
          local okI, name, _, _, _, _, itemID = pcall(rewardInfoFn, idx, qid)
          if okI then inspectReward(q, name, itemID) end
        end
      end
    end
  end

  local out = {}
  for _, u in ipairs(mainUpgrades) do out[#out + 1] = u end
  for _, u in ipairs(offUpgrades) do out[#out + 1] = u end
  return out
end

-- ── The scan ──────────────────────────────────────────────────────────
--- Sum the turn-in XP: every log entry that is not a header, whose
--- quest IsComplete, contributes the FIRST return of
--- GetQuestLogRewardXP. Any surprise in the API leaves the previous
--- cache standing rather than zeroing the display on a bad read.
function XO.Scan()
  -- H9: a direct call in combat must not touch the quest log at all. This
  -- mirrors XO.ScanQuestUpgrades' own guard — the cache stands, upgrades
  -- included, and PLAYER_REGEN_ENABLED carries the scan.
  if XO.InCombat() then return XO.cache end
  local cq = rawget(_G, "C_QuestLog")
  local reward = rawget(_G, "GetQuestLogRewardXP")
  if type(cq) ~= "table"
    or type(cq.GetNumQuestLogEntries) ~= "function"
    or type(cq.GetInfo) ~= "function"
    or type(cq.IsComplete) ~= "function"
    or type(reward) ~= "function" then
    return XO.cache
  end
  local okN, nRaw = pcall(cq.GetNumQuestLogEntries)
  local n = okN and safeNum(nRaw) or nil
  if n == nil or n < 0 then return XO.cache end
  local total, count = 0, 0
  local completedQuests = {}
  for i = 1, n do
    local okI, info = pcall(cq.GetInfo, i)
    local questID = okI and type(info) == "table" and safeNum(info.questID) or nil
    if okI and type(info) == "table" and not safeIsSecret(info.isHeader)
      and not info.isHeader and questID ~= nil then
      local okC, done = pcall(cq.IsComplete, questID)
      if okC and not safeIsSecret(done) and done then
        local title = (not safeIsSecret(info.title) and type(info.title) == "string" and info.title ~= "")
          and info.title or ("Quest " .. tostring(questID))
        completedQuests[#completedQuests + 1] = { questID = questID, title = title }
        -- The parenthesis TRUNCATES the call to its first return: this
        -- client hands the XP back twice, and the first is the value.
        local okR, xpRaw = pcall(function() return (reward(questID)) end)
        local xp = okR and safeNum(xpRaw) or nil
        if xp ~= nil then
          total = total + xp
          count = count + 1
        end
      end
    end
  end
  local upgrades = XO.ScanQuestUpgrades(completedQuests)
  XO.cache = { total = total, count = count, upgrades = upgrades }
  return XO.cache
end

-- ── Small guarded reads ───────────────────────────────────────────────
local function call(obj, name, ...)
  local t = type(obj)
  if t ~= "table" and t ~= "userdata" then return nil end
  local f = obj[name]
  if type(f) ~= "function" then return nil end
  local ok, r = pcall(f, obj, ...)
  if not ok then return nil end
  return r
end

local function playerXP()
  if type(UnitXP) ~= "function" or type(UnitXPMax) ~= "function" then
    return nil, nil
  end
  local okC, cur = pcall(UnitXP, "player")
  local okM, max = pcall(UnitXPMax, "player")
  if not okC or not okM then return nil, nil end
  -- Screened with the file's own safeIsSecret (audit S4-03): this
  -- path deliberately runs in combat (the PLAYER_XP_UPDATE redraw),
  -- where these reads may come back secret — a secret value must
  -- never reach Draw's compares and division. A secret read is
  -- UNREADABLE, not zero and not max level: the third return says
  -- so, and Draw keeps its last state for it. Hearth screens the
  -- same two APIs the same way (Hearth/Core.lua ReadXP). Whether
  -- the APIs actually go secret in combat on 16001 is an open
  -- in-game probe; the screen is correct either way.
  if safeIsSecret(cur) or safeIsSecret(max) then
    return nil, nil, true
  end
  return tonumber(cur), tonumber(max)
end

local function fmtNum(n)
  local s = tostring(math.floor(tonumber(n) or 0))
  local sign = ""
  if s:sub(1, 1) == "-" then sign, s = "-", s:sub(2) end
  local parts = {}
  while #s > 3 do
    parts[#parts + 1] = s:sub(-3)
    s = s:sub(1, -4)
  end
  parts[#parts + 1] = s
  local out = {}
  for i = #parts, 1, -1 do out[#out + 1] = parts[i] end
  return sign .. table.concat(out, ",")
end
XO.FormatNumber = fmtNum

-- ── The draw ──────────────────────────────────────────────────────────
--- Repaint the overlay from the cached totals and the player's current
--- XP. Reads the bar's geometry and visibility; writes only to our own
--- frame. Every "nothing to say" case hides the overlay and says why
--- in XO.state (guardrails 2 and 5).
---
--- Discovery runs again on EVERY full draw — pooled bar frames are
--- reused without notice, so a pick is never trusted past the draw
--- that made it. The one exception is the combat redraw (cachedOnly):
--- it re-anchors to the cached pick and performs no discovery at all,
--- because in combat a refresh is a redraw and nothing more.
function XO.Draw(cachedOnly)
  local frame = XO.overlay
  local prev = XO.state
  local st = { visible = false }
  XO.state = st
  if type(frame) ~= "table" then return st end
  local function hide()
    if type(frame.Hide) == "function" then pcall(frame.Hide, frame) end
    return st
  end

  if not XO.Enabled() then st.reason = "off" return hide() end

  local bar, name
  if cachedOnly then
    bar, name = XO._bar, XO._barDesc
  else
    bar, name = XO.FindBar()
    XO._bar, XO._barDesc = bar, name
  end
  XO.barName = name
  if not isFrame(bar) then st.reason = "no-bar" return hide() end

  -- H9: Blizzard's StatusBar can answer with secret values on 16001. An
  -- unreadable read is NOT evidence the bar is hidden (S4-03): keep the last
  -- state and let the next readable draw pick it up.
  local shown = call(bar, "IsShown")
  if safeIsSecret(shown) then XO.state = prev return prev end
  if shown == false then st.reason = "bar-hidden" return hide() end
  local visible = call(bar, "IsVisible")
  if safeIsSecret(visible) then XO.state = prev return prev end
  if visible == false then st.reason = "bar-hidden" return hide() end

  local cache = XO.cache or { total = 0, count = 0 }
  if (cache.count or 0) <= 0 or (cache.total or 0) <= 0 then
    st.reason = "no-quests"
    return hide()
  end

  local cur, max, xpSecret = playerXP()
  if xpSecret then
    -- Unreadable, not absent (S4-03): the XP reads came back secret,
    -- so this draw has nothing honest to paint. Keep the last state
    -- exactly as it stood — no hide, no repaint on numbers we
    -- cannot see — and let the next readable draw pick up from it.
    -- There is no no-prior-state case to handle here: XO.state is
    -- module-local and only ever holds tables, so prev always is
    -- one. (Ara's review on group 8: an earlier shape carried a
    -- "secret" reason + hide fallback for that case — unreachable,
    -- and dropped rather than left as dead weight.)
    XO.state = prev
    return prev
  end
  if type(cur) ~= "number" or type(max) ~= "number" or max <= 0 then
    st.reason = "max-level" -- a zero XP max is the max-level read
    return hide()
  end
  if cur < 0 or cur >= max then st.reason = "max-level" return hide() end

  local rawW, rawH = call(bar, "GetWidth"), call(bar, "GetHeight")
  if safeIsSecret(rawW) or safeIsSecret(rawH) then XO.state = prev return prev end
  local bw = tonumber(rawW)
  local bh = tonumber(rawH)
  if not bw or not bh or bw <= 0 or bh <= 0 then
    st.reason = "bar-hidden"
    return hide()
  end

  local startFrac = cur / max
  local endFrac = (cur + cache.total) / max
  local overflow = 0
  if endFrac > 1 then
    overflow = cur + cache.total - max
    endFrac = 1
  end
  -- Reaching the next level EXACTLY is still reaching it (audit round 2,
  -- B16): endFrac == 1 with nothing to spare. Overflow alone used to gate
  -- both the level-up mark and the tooltip's level line, so an exact-level
  -- haul drew a full segment that claimed nothing.
  local reachesLevel = (cur + cache.total) >= max
  local w = bw * (endFrac - startFrac)
  if w <= 0 then st.reason = "no-quests" return hide() end

  -- Our frame takes the bar's strata and a level just above it, so the
  -- segment sits ON the bar rather than under the next frame over.
  local strata = call(bar, "GetFrameStrata")
  if not safeIsSecret(strata) and type(strata) == "string"
    and type(frame.SetFrameStrata) == "function" then
    pcall(frame.SetFrameStrata, frame, strata)
  end
  -- A secret level is skipped, not a reason to hide: the segment still
  -- belongs on the bar, it just cannot be layered precisely this pass.
  local rawLvl = call(bar, "GetFrameLevel")
  local lvl = (not safeIsSecret(rawLvl)) and tonumber(rawLvl) or nil
  if lvl and type(frame.SetFrameLevel) == "function" then
    pcall(frame.SetFrameLevel, frame, lvl + 5)
  end

  if type(frame.ClearAllPoints) == "function" then pcall(frame.ClearAllPoints, frame) end
  if type(frame.SetPoint) == "function" then
    pcall(frame.SetPoint, frame, "TOPLEFT", bar, "TOPLEFT", bw * startFrac, 0)
  end
  if type(frame.SetSize) == "function" then pcall(frame.SetSize, frame, w, bh) end

  if type(XO.mark) == "table" then
    if overflow > 0 or reachesLevel then
      if type(XO.mark.Show) == "function" then pcall(XO.mark.Show, XO.mark) end
    else
      if type(XO.mark.Hide) == "function" then pcall(XO.mark.Hide, XO.mark) end
    end
  end
  if type(frame.Show) == "function" then pcall(frame.Show, frame) end

  st.visible = true
  st.total, st.count = cache.total, cache.count
  st.upgrades = type(cache.upgrades) == "table" and cache.upgrades or {}
  st.startFrac, st.endFrac = startFrac, endFrac
  st.overflow = overflow
  st.reachesLevel = reachesLevel
  local lvlNow = nil
  if type(UnitLevel) == "function" then
    local okL, l = pcall(UnitLevel, "player")
    -- Screened like the XP reads (S4-03): a secret level is
    -- unreadable, so the state carries no next level for this draw
    -- rather than a number built on a value we cannot see.
    if okL and not safeIsSecret(l) then lvlNow = tonumber(l) end
  end
  st.nextLevel = lvlNow and (lvlNow + 1) or nil
  XO.state = st
  return st
end

-- ── The tooltip ───────────────────────────────────────────────────────
--- The hover readout's content, separated from the GameTooltip calls
--- so the words are one function's work: the total, the quest count,
--- on overflow the level the turn-ins reach and the remainder into it
--- (guardrail 4), and any ready-to-turn-in gear upgrades Touchstone found.
function XO.TooltipData()
  local st = XO.state
  if type(st) ~= "table" or not st.visible then return nil end
  local lines = {}
  local lineTokens = {}
  local function addLine(text, token)
    lines[#lines + 1] = text
    lineTokens[#lineTokens + 1] = token or "text"
  end

  addLine(("%s XP from %d completed quest%s"):format(
    fmtNum(st.total), st.count, st.count == 1 and "" or "s"), "text")

  if (st.overflow or 0) > 0 then
    if st.nextLevel then
      addLine(("Enough to reach level %d, with %s XP to spare")
        :format(st.nextLevel, fmtNum(st.overflow)), "xpSegment")
    else
      addLine(("Enough to level, with %s XP to spare")
        :format(fmtNum(st.overflow)), "xpSegment")
    end
  elseif st.reachesLevel then
    -- The exact-level edge (B16): the level line without a remainder —
    -- there is nothing to spare, and saying so would be wrong by one word.
    if st.nextLevel then
      addLine(("Enough to reach level %d"):format(st.nextLevel), "xpSegment")
    else
      addLine("Enough to level", "xpSegment")
    end
  end

  local upgrades = type(st.upgrades) == "table" and st.upgrades or {}
  if #upgrades > 0 then
    addLine(("Ready-to-turn-in gear upgrades (%d):"):format(#upgrades), "textMuted")
    local cap = XO.MAX_TOOLTIP_UPGRADES or 6
    local shown = math.min(#upgrades, cap)
    for i = 1, shown do
      local u = upgrades[i]
      if u.kind == "offspec" then
        addLine(("  %s — %s (Off-spec: %s)"):format(
          tostring(u.questTitle or "Quest"),
          tostring(u.itemName or "Item"),
          tostring(u.specName or "Off-spec")), "accent")
      else
        addLine(("  %s — %s (Upgrade)"):format(
          tostring(u.questTitle or "Quest"),
          tostring(u.itemName or "Item")), "success")
      end
    end
    if #upgrades > cap then
      addLine(("  ...and %d more"):format(#upgrades - cap), "textMuted")
    end
  end

  return { title = "Turn-in XP", lines = lines, lineTokens = lineTokens, upgrades = upgrades }
end

local function onEnter(self)
  local data = XO.TooltipData()
  if not data or not GameTooltip then return end
  GameTooltip:SetOwner(self, "ANCHOR_TOP")
  GameTooltip:SetText(data.title)
  -- Tooltip colours come strictly from Theme.lua tokens (audit round 2, V-B).
  local T = pkg.Theme
  local hasTheme = type(T) == "table" and type(T.R) == "function"
  local tokens = type(data.lineTokens) == "table" and data.lineTokens or {}
  for i, line in ipairs(data.lines) do
    local tok = tokens[i] or "text"
    if hasTheme then
      local r, g, b = T.R(tok)
      GameTooltip:AddLine(line, r, g, b, true)
    else
      GameTooltip:AddLine(line)
    end
  end
  GameTooltip:Show()
end

local function onLeave()
  if GameTooltip then GameTooltip:Hide() end
end

-- ── The probe line ────────────────────────────────────────────────────
--- What /mp status reports for this feature: the bar frame discovery
--- found on this client (guardrail 2), or that none was found, plus
--- ready-to-turn-in quest upgrades when present.
function XO.ProbeLine()
  -- H9: never walk Blizzard's container tree in combat — report the last
  -- discovery instead.
  local bar, name
  if XO.InCombat() then
    bar, name = XO._bar, XO._barDesc
  else
    bar, name = XO.FindBar()
    XO.barName = name
  end
  local found = "none"
  if type(bar) == "table" then found = name or "unnamed bar frame" end
  local base = ("xp bar: %s (turn-in overlay %s)")
    :format(found, XO.Enabled() and "on" or "off")
  local upgrades = type(XO.cache) == "table" and type(XO.cache.upgrades) == "table"
    and XO.cache.upgrades or nil
  if upgrades and #upgrades > 0 then
    return base .. (", %d quest upgrade%s ready"):format(#upgrades, #upgrades == 1 and "" or "s")
  end
  return base
end

-- The pack-level probe surface is /mp status (Core.lua); it calls this
-- when it exists, so the line and the feature can never disagree.
pkg.XpOverlayProbeLine = function() return XO.ProbeLine() end

-- ── Refresh machinery ─────────────────────────────────────────────────
-- Events ask; the throttle decides. A burst of QUEST_LOG_UPDATEs at
-- login coalesces into one scan; a refresh is a scan (out of combat)
-- and/or a redraw, never more than the pending flags asked for.
XO._pendingScan = false
XO._pendingDraw = false
XO._scanDeferred = false
XO._pendingElapsed = 0

function XO.RequestRefresh(wantScan)
  if wantScan then XO._pendingScan = true end
  XO._pendingDraw = true
end

local function processPending()
  local wantScan = XO._pendingScan
  local wantDraw = XO._pendingDraw
  XO._pendingScan, XO._pendingDraw = false, false
  if wantScan then
    if XO.InCombat() then
      -- Combat: no quest-log work at all. The draw below still runs,
      -- from the cache, and the scan waits for PLAYER_REGEN_ENABLED.
      XO._scanDeferred = true
    else
      local ok, err = pcall(XO.Scan)
      if ok then
        XO._scanDeferred = false
      elseif type(pkg.ReportCaughtError) == "function" then
        pcall(pkg.ReportCaughtError, "XpOverlay.Scan", err)
      end
    end
  end
  if wantDraw then
    -- In combat the draw is a redraw only: the cached pick and the
    -- cached totals, no discovery walk and no scan (guardrail 6).
    local ok, err
    if XO.InCombat() then
      ok, err = pcall(XO.Draw, true)
    else
      ok, err = pcall(XO.Draw)
    end
    if not ok and type(pkg.ReportCaughtError) == "function" then
      pcall(pkg.ReportCaughtError, "XpOverlay.Draw", err)
    end
  end
end
XO.ProcessPending = processPending

local function onUpdate(_, elapsed)
  -- Nothing queued means nothing to decide (audit T-R6): this runs every
  -- frame, and the saved toggle is a settings read. Check the pending
  -- flags first — the cheap test — so an idle overlay costs one table
  -- lookup per frame instead of a GetSettings call.
  if not (XO._pendingScan or XO._pendingDraw) then return end
  -- Off means off (audit round 2): no pending work runs while the feature
  -- is disabled — the frame idles until the toggle turns it back on.
  if not XO.Enabled() then return end
  XO._pendingElapsed = XO._pendingElapsed + (tonumber(elapsed) or 0)
  if XO._pendingElapsed < THROTTLE then return end
  XO._pendingElapsed = 0
  processPending()
end

local function onEvent(_, event)
  -- Off means off (audit round 2): a disabled overlay ignores quest events
  -- entirely — no scan is queued, no draw is queued, nothing wakes on
  -- PLAYER_REGEN_ENABLED for a feature the player turned off.
  if not XO.Enabled() then return end
  if event == "QUEST_LOG_UPDATE" then
    XO.RequestRefresh(true)
  elseif event == "PLAYER_XP_UPDATE" then
    XO.RequestRefresh(false)
  elseif event == "PLAYER_REGEN_ENABLED" then
    if XO._scanDeferred then XO.RequestRefresh(true)
    else XO.RequestRefresh(false) end
  elseif event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_LEVEL_UP"
    or event == "PLAYER_EQUIPMENT_CHANGED" then
    XO.RequestRefresh(true)
  end
end

-- ── Painting ──────────────────────────────────────────────────────────
local function paint()
  local T = pkg.Theme
  if type(T) ~= "table" or type(T.R) ~= "function" then return end
  local function paintTex(tex, token)
    if type(tex) ~= "table" or type(tex.SetColorTexture) ~= "function" then return end
    -- T.R resolves the token's stated alpha itself since round-2
    -- audit B17; this painter used to re-read the token's alpha field
    -- by hand because T.R dropped it. The painted values are the
    -- identical ones (xp_turnin_overlay_spec's P12 pins them).
    local r, g, b, a = T.R(token)
    pcall(tex.SetColorTexture, tex, r, g, b, a)
  end
  paintTex(XO.seg, "xpSegment")
  paintTex(XO.mark, "xpSegmentMark")
end

-- ── Runtime ───────────────────────────────────────────────────────────
--- The feature's single initialisation point: build our frame and its
--- event frame, then take the first scan and draw. Returns false only
--- when the client refuses the frames outright.
function XO.EnableRuntime()
  if XO._runtime then return true end
  if type(CreateFrame) ~= "function" then return false end

  local frame = XO.overlay
  if type(frame) ~= "table" then
    local okF, created = pcall(CreateFrame, "Frame", "MightiePackXpOverlay", UIParent)
    if not okF or type(created) ~= "table" then return false end
    frame = created
    XO.overlay = frame
  end

  if type(frame.CreateTexture) == "function" then
    if type(XO.seg) ~= "table" then
      local okS, seg = pcall(frame.CreateTexture, frame, nil, "ARTWORK")
      if okS and type(seg) == "table" then
        XO.seg = seg
        if type(seg.SetAllPoints) == "function" then pcall(seg.SetAllPoints, seg, frame) end
      end
    end
    if type(XO.mark) ~= "table" then
      local okM, mark = pcall(frame.CreateTexture, frame, nil, "OVERLAY")
      if okM and type(mark) == "table" then
        XO.mark = mark
        -- The level-up mark: a bright strip standing at the segment's
        -- capped end (guardrail 4), full bar height, on OUR frame.
        if type(mark.SetPoint) == "function" then
          pcall(mark.SetPoint, mark, "TOPRIGHT", frame, "TOPRIGHT", 0, 0)
          pcall(mark.SetPoint, mark, "BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
        end
        if type(mark.SetWidth) == "function" then pcall(mark.SetWidth, mark, 4) end
        if type(mark.Hide) == "function" then pcall(mark.Hide, mark) end
      end
    end
  end
  paint()

  if type(frame.EnableMouse) == "function" then pcall(frame.EnableMouse, frame, true) end
  if type(frame.SetScript) == "function" then
    pcall(frame.SetScript, frame, "OnEnter", onEnter)
    pcall(frame.SetScript, frame, "OnLeave", onLeave)
  end
  if type(frame.Hide) == "function" then pcall(frame.Hide, frame) end

  local okE, events = pcall(CreateFrame, "Frame")
  if not okE or type(events) ~= "table" then return false end
  XO.events = events
  if type(events.SetScript) == "function" then
    pcall(events.SetScript, events, "OnEvent", onEvent)
  end
  -- The OnUpdate exists only while the feature is on (audit P5): off
  -- used to idle it at one flag lookup per frame, forever. SetEnabled
  -- re-applies this whenever the toggle flips.
  XO._applyOnUpdate = function()
    if type(events.SetScript) == "function" then
      pcall(events.SetScript, events, "OnUpdate", XO.Enabled() and onUpdate or nil)
    end
  end
  XO._applyOnUpdate()
  if type(events.RegisterEvent) == "function" then
    for _, ev in ipairs({
      "QUEST_LOG_UPDATE", "PLAYER_XP_UPDATE", "PLAYER_REGEN_ENABLED",
      "PLAYER_ENTERING_WORLD", "PLAYER_LEVEL_UP", "PLAYER_EQUIPMENT_CHANGED",
    }) do
      pcall(events.RegisterEvent, events, ev)
    end
  end

  XO._runtime = true
  -- H9 / audit Medium #2: a /reload IN COMBAT must defer like every other
  -- combat path — no scan and no container discovery, just a cached draw —
  -- and let PLAYER_REGEN_ENABLED carry the scan. XO.SetEnabled gets this
  -- right; this arm did not.
  if XO.InCombat() then
    XO._scanDeferred = true
    XO.Draw(true)
  else
    XO.Scan()
    XO.Draw()
  end
  return true
end

-- Self-start on the pack's own load, like Core.lua's loader: the
-- feature is not a registry module (it has no page), so it arms itself
-- when MightiePack finishes loading.
if type(CreateFrame) == "function" then
  local okB, boot = pcall(CreateFrame, "Frame")
  if okB and type(boot) == "table" then
    if type(boot.RegisterEvent) == "function" then
      pcall(boot.RegisterEvent, boot, "ADDON_LOADED")
    end
    if type(boot.SetScript) == "function" then
      pcall(boot.SetScript, boot, "OnEvent", function(_, event, arg1)
        if event == "ADDON_LOADED" and arg1 == addonName then
          pcall(XO.EnableRuntime)
          if type(boot.UnregisterEvent) == "function" then
            pcall(boot.UnregisterEvent, boot, "ADDON_LOADED")
          end
        end
      end)
    end
  end
end
