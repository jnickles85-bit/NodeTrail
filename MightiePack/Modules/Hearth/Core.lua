-- MightiePack / Modules / Hearth — Adventurer's Hearth Home Dashboard (Phase 5 PR #2).
--
-- Aggregates live character overview data (gold, bag space, experience +
-- pending turn-in XP & quest upgrades from XpOverlay, weakest-slot audit from
-- GearRadar, crafting material bridge from Forager, live professions, and
-- unified Co-Pilot next-step suggestions) into one cached snapshot.
--
-- Forever client boundaries:
--   * Out-of-combat live reader (`Snapshot`); serves cached snapshot during
--     `InCombatLockdown()` with zero live API calls.
--   * Every client return screened with `issecretvalue` + `pcall`.
--   * Zero addon comms, zero NodeTrailDB access, zero vendored-file edits.
--   * Event invalidation arms on `ADDON_LOADED` (zero work before load).

local _, pkg = ...

local H = {}
pkg.Hearth = H

local function num(v)
  return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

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

local function safeStr(v)
  if safeIsSecret(v) or type(v) ~= "string" or v == "" then return nil end
  return v
end

-- ── Money formatting ──────────────────────────────────────────────────────
--- Format copper into plain text (`"48g 72s 15c"`, `"12s 5c"`, or `"0c"`).
function H.FormatMoney(copper)
  local total = num(copper) and math.floor(math.max(0, copper)) or 0
  local g = math.floor(total / 10000)
  local s = math.floor((total % 10000) / 100)
  local c = total % 100
  if g > 0 then
    return ("%dg %ds %dc"):format(g, s, c)
  elseif s > 0 then
    return ("%ds %dc"):format(s, c)
  end
  return ("%dc"):format(c)
end

local GOLD_ICON   = "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:2:0|t"
local SILVER_ICON = "|TInterface\\MoneyFrame\\UI-SilverIcon:12:12:2:0|t"
local COPPER_ICON = "|TInterface\\MoneyFrame\\UI-CopperIcon:12:12:2:0|t"

--- Format copper with inline WoW coin icons.
function H.FormatMoneyIcons(copper)
  local total = num(copper) and math.floor(math.max(0, copper)) or 0
  local g = math.floor(total / 10000)
  local s = math.floor((total % 10000) / 100)
  local c = total % 100
  if g > 0 then
    return ("%d%s %d%s %d%s"):format(g, GOLD_ICON, s, SILVER_ICON, c, COPPER_ICON)
  elseif s > 0 then
    return ("%d%s %d%s"):format(s, SILVER_ICON, c, COPPER_ICON)
  end
  return ("%d%s"):format(c, COPPER_ICON)
end

-- ── Bag space reader ──────────────────────────────────────────────────────
--- Returns `(freeSlots, totalSlots)` across bags 0..4, guarded against secrets.
function H.ReadBagSpace()
  local cc = rawget(_G, "C_Container")
  local numSlotsFn = (type(cc) == "table" and type(cc.GetContainerNumSlots) == "function")
    and cc.GetContainerNumSlots or rawget(_G, "GetContainerNumSlots")
  local freeSlotsFn = (type(cc) == "table" and type(cc.GetContainerNumFreeSlots) == "function")
    and cc.GetContainerNumFreeSlots or rawget(_G, "GetContainerNumFreeSlots")
  if type(numSlotsFn) ~= "function" or type(freeSlotsFn) ~= "function" then
    return 0, 0
  end
  local rawBags = rawget(_G, "NUM_BAG_SLOTS")
  local lastBag = (not safeIsSecret(rawBags) and num(rawBags) and rawBags >= 0)
    and math.floor(rawBags) or 4
  local free, total = 0, 0
  for bag = 0, lastBag do
    local okT, n = pcall(numSlotsFn, bag)
    local okF, f = pcall(freeSlotsFn, bag)
    if okT and not safeIsSecret(n) and num(n) and n > 0 then
      total = total + math.floor(n)
      if okF and not safeIsSecret(f) and num(f) and f >= 0 then
        free = free + math.min(math.floor(f), math.floor(n))
      end
    end
  end
  return free, total
end

-- ── Profession reader ─────────────────────────────────────────────────────
local PROF_FALLBACK_ICON = {
  Alchemy        = "Interface\\Icons\\Trade_Alchemy",
  Blacksmithing  = "Interface\\Icons\\Trade_BlackSmithing",
  Cooking        = "Interface\\Icons\\INV_Misc_Food_15",
  Enchanting     = "Interface\\Icons\\Trade_Engraving",
  Engineering    = "Interface\\Icons\\Trade_Engineering",
  ["First Aid"]  = "Interface\\Icons\\Spell_Holy_SealOfSacrifice",
  Fishing        = "Interface\\Icons\\Trade_Fishing",
  Herbalism      = "Interface\\Icons\\Trade_Herbalism",
  Leatherworking = "Interface\\Icons\\Trade_LeatherWorking",
  Mining         = "Interface\\Icons\\Trade_Mining",
  Skinning       = "Interface\\Icons\\INV_Misc_Pelt_Wolf_01",
  Tailoring      = "Interface\\Icons\\Trade_Tailoring",
}

--- Read the character's live professions: `{ { name, icon, rank, maxRank, primary }, ... }`.
--- `primary` is set by slot — the client's first two slots are the
--- primaries — so the Home panel can give primaries its full slots and
--- ride the secondaries on a compact row (audit V6).
function H.ReadProfessions()
  local out = {}
  local getProfs = rawget(_G, "GetProfessions")
  local getInfo = rawget(_G, "GetProfessionInfo")
  if type(getProfs) == "function" and type(getInfo) == "function" then
    local ok, p1, p2, s1, s2, s3, s4, s5 = pcall(getProfs)
    if ok then
      -- Seven slots in the order the client names them (audit T-R1): two
      -- primaries then five secondaries. The old read bound six returns in
      -- the 3.3.5 order and dropped the fifth secondary entirely, so a
      -- profession in that slot simply did not exist here.
      local slots = { p1, p2, s1, s2, s3, s4, s5 }
      for i = 1, 7 do
        local slot = slots[i]
        if type(slot) == "number" and not safeIsSecret(slot) then
          local okI, name, icon, rank, maxRank = pcall(getInfo, slot)
          local cleanName = okI and safeStr(name) or nil
          -- Only professions the character actually has: the client can name
          -- a secondary slot it has never trained, and a 0 / 300 row is a
          -- profession the player does not have. Learning one grants skill 1,
          -- so a readable rank of exactly 0 is not a row. A rank we cannot
          -- read (nil, or a secret value) is not evidence of absence: the
          -- profession stays and its rank reads as unknown, because dropping
          -- it would hide a profession the player has. Forager resolves the
          -- same case the same way.
          local known = (not safeIsSecret(rank)) and num(rank)
          local r = known and math.floor(rank) or nil
          if cleanName and (r == nil or r > 0) then
            local m = (not safeIsSecret(maxRank) and num(maxRank) and maxRank > 0)
              and math.floor(maxRank) or 300
            local ic = (not safeIsSecret(icon) and (type(icon) == "string" or type(icon) == "number"))
              and icon or PROF_FALLBACK_ICON[cleanName]
            out[#out + 1] = { name = cleanName, icon = ic, rank = r, maxRank = m,
              primary = i <= 2 }
          end
        end
      end
    end
  end
  if #out > 0 then return out end

  local FG = pkg.Forager
  if type(FG) == "table" and type(FG.Professions) == "function" then
    local okP, profs = pcall(FG.Professions)
    if okP and type(profs) == "table" then
      local SECONDARY = { Cooking = true, ["First Aid"] = true, Fishing = true }
      local names = {}
      for k in pairs(profs) do
        if type(k) == "string" then names[#names + 1] = k end
      end
      table.sort(names)
      for _, name in ipairs(names) do
        local known = num(profs[name])
        local r = known and math.floor(profs[name]) or nil
        -- Forager already refuses an untrained slot at read time, so a 0 that
        -- arrives here means "present, rank unreadable", not "not trained".
        if r == nil or r >= 0 then
          out[#out + 1] = {
            name = name,
            icon = PROF_FALLBACK_ICON[name],
            rank = (r and r > 0) and r or nil,
            maxRank = 300,
            primary = not SECONDARY[name],
          }
        end
      end
    end
  end
  return out
end

-- ── XP & Turn-in summary reader ───────────────────────────────────────────
function H.ReadXP()
  local cur, max, rested = 0, 0, 0
  local uxp = rawget(_G, "UnitXP")
  local umax = rawget(_G, "UnitXPMax")
  local urest = rawget(_G, "GetXPExhaustion")
  if type(uxp) == "function" then
    local ok, v = pcall(uxp, "player")
    if ok and not safeIsSecret(v) and num(v) and v >= 0 then cur = math.floor(v) end
  end
  if type(umax) == "function" then
    local ok, v = pcall(umax, "player")
    if ok and not safeIsSecret(v) and num(v) and v >= 0 then max = math.floor(v) end
  end
  if type(urest) == "function" then
    local ok, v = pcall(urest)
    if ok and not safeIsSecret(v) and num(v) and v > 0 then rested = math.floor(v) end
  end

  local turnInXP, turnInCount, upgrades = 0, 0, {}
  local XO = pkg.XpOverlay
  local xoEnabled = type(XO) == "table" and (type(XO.Enabled) ~= "function" or XO.Enabled() == true)
  if xoEnabled and type(XO.cache) == "table" then
    if num(XO.cache.total) and XO.cache.total > 0 then turnInXP = math.floor(XO.cache.total) end
    if num(XO.cache.count) and XO.cache.count > 0 then turnInCount = math.floor(XO.cache.count) end
    if type(XO.cache.upgrades) == "table" then upgrades = XO.cache.upgrades end
  end
  return {
    cur = cur,
    max = max,
    rested = rested,
    turnInXP = turnInXP,
    turnInCount = turnInCount,
    upgrades = upgrades,
  }
end

-- ── Co-Pilot Suggestions builder (pure) ───────────────────────────────────
local function materialIconFor(matName)
  if type(matName) ~= "string" then return "Interface\\Icons\\Trade_Mining" end
  local low = matName:lower()
  if low:find("cloth", 1, true) then return "Interface\\Icons\\INV_Fabric_Silk_02" end
  if low:find("leather", 1, true) or low:find("hide", 1, true) then
    return "Interface\\Icons\\INV_Misc_LeatherScrap_05"
  end
  return "Interface\\Icons\\Trade_Mining"
end

--- Build up to 4 prioritized Co-Pilot suggestions from a character snapshot.
function H.BuildSuggestions(snap)
  local list = {}
  if type(snap) ~= "table" then return list end

  -- 1. Ready-to-turn-in quest gear upgrades (up to 2)
  local xp = type(snap.xp) == "table" and snap.xp or {}
  local upgrades = type(xp.upgrades) == "table" and xp.upgrades or {}
  local addedUpgrades = 0
  for _, u in ipairs(upgrades) do
    if addedUpgrades >= 2 or #list >= 4 then break end
    if type(u) == "table" then
      local qTitle = tostring(u.questTitle or "Quest")
      local iName = tostring(u.itemName or "Reward")
      if u.kind == "offspec" then
        list[#list + 1] = {
          title = ("Off-spec upgrade: %s"):format(iName),
          -- The spec name carries its own parenthetical ("Protection (Balanced)"),
          -- so wrapping it in another pair printed "(Protection (Balanced))" — a
          -- doubled paren in game. An em dash instead, the same separator the
          -- tooltip's own head line uses.
          detail = ('Completed quest "%s" — %s'):format(qTitle, tostring(u.specName or "Off-spec")),
          icon = "Interface\\Icons\\INV_Misc_Book_09",
          action = "upgrades",
          tone = "accent",
        }
      else
        list[#list + 1] = {
          title = ('Turn in "%s" for %s'):format(qTitle, iName),
          detail = "Main-spec Upgrade ready to turn in",
          icon = "Interface\\Icons\\INV_Misc_Book_09",
          action = "upgrades",
          tone = "success",
        }
      end
      addedUpgrades = addedUpgrades + 1
    end
  end

  -- 2. First weak Gear Radar armor slot with a matching Forager crafting material
  local radar = type(snap.radar) == "table" and snap.radar or nil
  local GR = pkg.GearRadar
  if radar and type(radar.slots) == "table" and #list < 4
    and type(GR) == "table" and type(GR.CraftingMaterialForSlot) == "function" then
    for _, row in ipairs(radar.slots) do
      local okM, mat = pcall(GR.CraftingMaterialForSlot, row, radar.level, radar.bestArmor, radar.classToken)
      if okM and type(mat) == "string" and mat ~= "" then
        list[#list + 1] = {
          title = ("Replace %s — Farm %s"):format(tostring(row.slotLabel or "Armor"), mat),
          detail = tostring(row.detail or "Weak armor slot flagged by Gear Radar"),
          icon = materialIconFor(mat),
          action = "forager",
          material = mat,
          tone = "warning",
        }
        break
      end
    end
  end

  -- 3. General Gear Radar summary (urgent slots or missing enchants)
  if radar and #list < 4 then
    local urgent = (radar.emptyCount or 0) + (radar.wrongArmorCount or 0)
    if urgent > 0 then
      list[#list + 1] = {
        title = ("%d urgent gear slot%s in Gear Radar"):format(urgent, urgent == 1 and "" or "s"),
        detail = "Empty or below-class armor slots waiting for upgrades",
        icon = "Interface\\Icons\\INV_Chest_Plate06",
        action = "radar",
        tone = "warning",
      }
    elseif (radar.unenchantedCount or 0) > 0 then
      local ench = radar.unenchantedCount
      list[#list + 1] = {
        title = ("%d enchantable slot%s unenchanted"):format(ench, ench == 1 and "" or "s"),
        detail = "Open Gear Radar to inspect missing enchants",
        icon = "Interface\\Icons\\Trade_Engraving",
        action = "radar",
        tone = "accent",
      }
    end
  end

  -- 4. Low bag space warning
  local bags = type(snap.bags) == "table" and snap.bags or nil
  if bags and (bags.total or 0) > 0 and (bags.free or 0) <= 4 and #list < 4 then
    list[#list + 1] = {
      title = ("Running low on bag space (%d free)"):format(bags.free or 0),
      detail = "Clear grey items or vendor before your next run",
      icon = "Interface\\Icons\\INV_Misc_Bag_08",
      action = "none",
      tone = "warning",
    }
  end

  -- 5. Clean state fallback
  if #list == 0 then
    list[#list + 1] = {
      title = "Gear & quests look sharp",
      detail = "No urgent slots or pending quest upgrades right now.",
      icon = "Interface\\Icons\\INV_Misc_Lantern_01",
      action = "radar",
      tone = "success",
    }
  end

  return list
end

-- ── Out-of-combat snapshot ────────────────────────────────────────────────
H._cachedSnapshot = nil

--- Build a complete character overview snapshot out of combat.
--- During combat lockdown, returns the cached snapshot without calling APIs.
function H.Snapshot()
  if inCombat() then return H._cachedSnapshot end

  -- M1 (Dec 14 2026): a REAL nil, not a placeholder. The Home tab and the
  -- probe line both print "name unknown" for an unread name — but they could
  -- never fire, because this default made every snapshot look read.
  local charName = nil
  local unFn = rawget(_G, "UnitName")
  if type(unFn) == "function" then
    local ok, n = pcall(unFn, "player")
    local cn = ok and safeStr(n) or nil
    if cn then charName = cn end
  end

  -- M1: same for the level: "level unknown" was unreachable while this
  -- said 1.
  local level = nil
  local ulFn = rawget(_G, "UnitLevel")
  if type(ulFn) == "function" then
    local ok, l = pcall(ulFn, "player")
    if ok and not safeIsSecret(l) and num(l) and l > 0 then level = math.floor(l) end
  end

  local className, classToken = nil, nil
  local ucFn = rawget(_G, "UnitClass")
  if type(ucFn) == "function" then
    local ok, cn, tok = pcall(ucFn, "player")
    if ok then
      className = safeStr(cn)
      classToken = safeStr(tok)
    end
  end

  local guild = nil
  local gFn = rawget(_G, "GetGuildInfo")
  if type(gFn) == "function" then
    local ok, gn = pcall(gFn, "player")
    if ok then guild = safeStr(gn) end
  end

  local zone = nil
  local zFn = rawget(_G, "GetRealZoneText")
  if type(zFn) == "function" then
    local ok, zn = pcall(zFn)
    if ok then zone = safeStr(zn) end
  end

  local money = 0
  local mFn = rawget(_G, "GetMoney")
  if type(mFn) == "function" then
    local ok, mv = pcall(mFn)
    if ok and not safeIsSecret(mv) and num(mv) and mv >= 0 then money = math.floor(mv) end
  end

  local freeBags, totalBags = H.ReadBagSpace()
  local xp = H.ReadXP()
  local profs = H.ReadProfessions()

  local radar = nil
  local GR = pkg.GearRadar
  if type(GR) == "table" and type(GR.Scan) == "function" then
    local okR, rep = pcall(GR.Scan)
    if okR and type(rep) == "table" then radar = rep end
  end

  local offSpec = nil
  local OS = pkg.OffSpec
  if type(OS) == "table" and type(OS.Label) == "function" then
    local okO, lbl = pcall(OS.Label)
    if okO and type(lbl) == "string" and lbl ~= "" and lbl ~= "Off" then
      offSpec = lbl
    end
  end

  local snap = {
    name = charName,
    level = level,
    className = className,
    classToken = classToken,
    guild = guild,
    zone = zone,
    money = money,
    bags = { free = freeBags, total = totalBags },
    xp = xp,
    profs = profs,
    radar = radar,
    offSpec = offSpec,
  }
  snap.suggestions = H.BuildSuggestions(snap)
  H._cachedSnapshot = snap
  return snap
end

--- One-line diagnostic summary for `/mp status`.
function pkg.HearthProbeLine()
  local snap = H.Snapshot()
  if type(snap) ~= "table" then
    return "hearth: ready (no snapshot yet)"
  end
  local nSug = type(snap.suggestions) == "table" and #snap.suggestions or 0
  -- A status line states only what it established (audit F12 + C21):
  -- a class the client never answered is "class unknown", not the
  -- snapshot's "Adventurer" placeholder wearing a class's clothes,
  -- and an unread level is "level unknown", not L1.
  local levelPart = (type(snap.level) == "number")
    and ("L" .. snap.level) or "level unknown"
  local classPart = snap.className or snap.classToken or "class unknown"
  return ("hearth: %s %s, %d suggestion%s"):format(
    levelPart, tostring(classPart),
    nSug, nSug == 1 and "" or "s")
end

H.DEBOUNCE_SECONDS = 0.3
H._bootFrame = nil
H._eventFrame = nil
H._refreshPending = false

-- Cache invalidation & debounced live repaint hook (self-armed on
-- ADDON_LOADED; zero work before load) — the shared skeleton is
-- pkg.WatchEvents (audit Bruce-P4); this module states its events
-- and keeps its repaint machinery here, beside the watcher.
local function homeShowing()
  local W = pkg.Window
  return type(W) == "table"
    and W._packPage == "home"
    and (type(W.IsOn) ~= "function" or W.IsOn("touchstone"))
end
local function flushRefresh()
  H._refreshPending = false
  if inCombat() or not homeShowing() then return end
  local W = pkg.Window
  if type(W.HearthTab) == "table"
    and type(W.HearthTab.Refresh) == "function" then
    -- The model reloads only when something that can change
    -- it happened since the last paint (audit A-22). The
    -- flag is NOT cleared here: Refresh clears it at the
    -- moment it spends the reload (A-22 review), so a flag
    -- raised while Home was closed cannot survive a Show
    -- and buy a second reload, and a repaint that never
    -- happens cannot lose it.
    local ok, err = pcall(W.HearthTab.Refresh, nil, H._modelStale == true)
    if not ok and type(pkg.ReportCaughtError) == "function" then
      pkg.ReportCaughtError("the Home repaint", err)
    end
  end
end

if type(pkg.WatchEvents) == "function" then
  pkg.WatchEvents({
    events = {
      "PLAYER_ENTERING_WORLD", "PLAYER_EQUIPMENT_CHANGED",
      "UNIT_MODEL_CHANGED",
      "PLAYER_LEVEL_UP", "PLAYER_XP_UPDATE",
      "PLAYER_MONEY", "BAG_UPDATE_DELAYED", "QUEST_LOG_UPDATE",
      "SKILL_LINES_CHANGED", "PLAYER_REGEN_ENABLED",
    },
    onBoot = function(boot) H._bootFrame = boot end,
    onArmed = function(evf) H._eventFrame = evf end,
    onEvent = function(evf, ev, unit)
      -- Flag model staleness BEFORE the skips below (audit
      -- A-22): an equipment change in combat still has to
      -- reload the model on the post-combat repaint.
      -- L8 (Dec 14 2026): screen the unit before comparing it. A secret
      -- string reports type(v) == "string" and an unreadable unit is not
      -- Home's business either way.
      local isPlayer = (not safeIsSecret(unit)) and unit == "player"
      if ev == "PLAYER_EQUIPMENT_CHANGED"
        or ev == "PLAYER_ENTERING_WORLD"
        or (ev == "UNIT_MODEL_CHANGED" and isPlayer) then
        H._modelStale = true
      end
      -- Another unit's model change is not Home's business:
      -- don't even schedule the repaint (busy areas fire
      -- this constantly for everyone in sight).
      if ev == "UNIT_MODEL_CHANGED" and not isPlayer then return end
      -- Never clear H._cachedSnapshot here: keep the last-good
      -- snapshot available if combat starts before the next paint.
      -- Skip scheduling entirely while in combat or when Home is closed.
      if inCombat() or not homeShowing() then return end
      if H._refreshPending then return end
      H._refreshPending = true
      -- M3 (Dec 14 2026): the flag must never latch. If BOTH scheduling
      -- arms fail there is no flushRefresh coming to clear it, and live
      -- Home updates would stop for the rest of the session (the Forager
      -- and XpOverlay debouncers reset the same way).
      local ct = rawget(_G, "C_Timer")
      local scheduled = false
      if type(ct) == "table" and type(ct.After) == "function" then
        scheduled = pcall(ct.After, H.DEBOUNCE_SECONDS, flushRefresh)
      end
      if not scheduled and type(evf.SetScript) == "function" then
        local elapsed = 0
        scheduled = pcall(evf.SetScript, evf, "OnUpdate", function(self, dt)
          elapsed = elapsed + (num(dt) and dt or 0)
          if elapsed >= H.DEBOUNCE_SECONDS then
            pcall(self.SetScript, self, "OnUpdate", nil)
            flushRefresh()
          end
        end)
      end
      if not scheduled then H._refreshPending = false end
    end,
  })
end

return H
