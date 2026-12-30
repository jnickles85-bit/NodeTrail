-- tests/support/wowclient.lua — a client model that can answer questions about
-- GEOMETRY and MOUSE, which the old per-spec mocks could not.
--
-- Why this file exists (card t_ea66cd84): the four outer tab buttons were dead
-- in the live client while every spec stayed green. `window_tabs_spec` could not
-- see the bug because its mock answered three questions badly:
--
--   * frames had NO RECT (GetLeft/GetTop returned nil unless a spec typed a
--     number in) — so "does anything cover the tab row?" was unanswerable;
--   * `EnableMouse` was accepted and forgotten — so "is this control clickable?"
--     was unanswerable;
--   * `Show`/`Hide` flipped a flag and fired nothing — so the Pack Settings
--     build hook (`panel:SetScript("OnShow", …)`, the only caller that can build
--     the rows from cold) could never run, and a panel that never builds in the
--     client kept a green suite.
--
-- This model answers all three, using WoW's own rules, and it is deliberately
-- measurable rather than agreeable:
--
--   1. A frame's rect is computed from its anchors (one or two points, relative
--      to any region, with offsets), not from numbers a spec typed in.
--   2. A frame is BORN shown. `Show()` on an already-shown frame is a no-op that
--      fires nothing; `OnShow` fires only on a false -> true transition of the
--      frame's OWN visible flag, and `OnHide` on true -> false. A hidden
--      ancestor makes a descendant invisible without touching its own flag,
--      exactly like the client (so a child re-shown under a hidden parent does
--      not fire OnShow).
--   3. A new frame's level is its parent's level + 1; a frame is never drawn
--      below its parent's strata. Mouse hit-testing picks the topmost VISIBLE,
--      MOUSE-ENABLED frame under the point, ordered by strata then level then
--      creation order — the same ordering the client uses to decide which frame
--      gets the click.
--   4. `Button` is mouse-enabled from birth (the client's default); a plain
--      `Frame` is not. `EnableMouse(false)` really disables it.
--   5. STRATA IS COMPARED, not just level (card t_5d0cc41a). Strata is a
--      per-frame attribute here: an explicit `SetFrameStrata` is honoured as
--      written, even when it ranks BELOW the parent's, because that is what the
--      owner's client reported on 58118b0 (`StatForgeMainFrame` read MEDIUM
--      inside a DIALOG window, and the window's own 0.96 fill drew over the
--      whole body). Strata beats level outright, so `SetFrameLevel` on the child
--      can never lift it back above a fill that sits in a higher strata. `level`
--      alone is the weaker of the two orderings and it hid this defect for two
--      cards; `C.StrataCover` / `C.ZOrderHazards` now answer it directly, and
--      `SetParent` records the comparison at the moment of the move.
--   6. DRAWN is a separate question from VISIBLE (`C.Drawn`): a region is
--      painted only when the frame that owns it has a non-zero rect. A
--      height-less frame shows every flag as true and paints nothing.
--   7. SCRIPT TYPES ARE PER-KIND (the blank-window bug, Dec 5, 2026). The
--      client's script table is not one list for every frame: the click
--      family (OnClick, OnDoubleClick, PreClick, PostClick) belongs to
--      Button and its CheckButton child, and `SetScript` with a script
--      the kind does not carry THROWS on the real client. The vendored
--      summary tiles were plain Frames given an OnClick; the throw
--      landed inside createMainFrame before the content frame existed,
--      every page rendered empty, and this model — whose SetScript
--      accepted anything — kept the suite green throughout. SetScript
--      here validates the same way, as narrowly as the evidence
--      supports: the click family is the proven case (the owner's
--      client threw on exactly it, and every other click receiver in
--      the pack is born a Button), while the hover scripts
--      (OnEnter/OnLeave) stay universal because the client's Frame
--      table itself carries them.
--
-- It is not a Blizzard emulator: it models the API surface this pack calls.
-- Anything it does not model is absent rather than silently benign, so a spec
-- that depends on it fails loudly.

local C = {}

C.charWidth = 0.55   -- one glyph at font size N is charWidth * N wide
C.lineHeight = 1.35  -- one line at font size N is lineHeight * N tall
C.defaultFontSize = 12

-- Every frame ever created, in creation order (the client's tie-break).
C.allFrames = {}
C.createCount = 0

-- Card t_5d0cc41a: every SetParent that left the moved frame under an
-- ancestor's fill, recorded at the moment of the move (see C.StrataCover).
C.reparentHazards = {}

-- B-03 combat-entry model (card t_c35ce91e): a frame born with a secure
-- template (SecureActionButtonTemplate) is PROTECTED — the client refuses
-- Show()/Hide() on it once InCombatLockdown() is true. Every such call made
-- while lockdown holds is recorded here so a spec can require zero:
--   { frame = <frame>, name = <frame name>, action = "Show" | "Hide" }.
C.protectedCalls = {}

-- UIParent taint trap: specs that assert "we never touch UIParent" turn this on.
C.trackUIParent = false
C.uiParentCalls = {}

C.STRATA = {
  BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4,
  DIALOG = 5, FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8,
}

local function strataRank(name)
  return C.STRATA[name] or C.STRATA.MEDIUM
end
C.StrataRank = strataRank

-- ── Addon message channel (Modules/Whispers/Comm.lua) ───────────────────────
-- The client surface the MightiePack comm channel speaks to:
--   C_ChatInfo.RegisterAddonMessagePrefix(prefix)
--   C_ChatInfo.SendAddonMessage(prefix, text, channel, target)
--   C_ChatInfo.InChatMessagingLockdown()          (restricted-state read)
-- and an optional C_BattleNet.SendGameData for the Battle.net branch.
-- C.addon holds the recorded state: `registered` (prefix -> true), `sent` (one
-- entry per AddonMessage call: prefix, text, channel, target), `lockdown`
-- (what InChatMessagingLockdown answers) and `refuse` (when set, the next
-- SendAddonMessage RAISES that error text — the client refusing a send).
C.addon = { registered = {}, sent = {}, lockdown = false, refuse = nil, refuseTimes = 0 }

function C.ResetAddon()
  C.addon.registered = {}
  C.addon.sent = {}
  C.addon.lockdown = false
  C.addon.refuse = nil
  C.addon.refuseTimes = 0
end

-- The addon messages sent so far on one prefix (optionally filtered by target).
function C.AddonSent(prefix, target)
  local out = {}
  for _, entry in ipairs(C.addon.sent) do
    if (prefix == nil or entry.prefix == prefix)
      and (target == nil or entry.target == target) then
        out[#out + 1] = entry
    end
  end
  return out
end

-- ── Chat ────────────────────────────────────────────────────────────────────
C.chat = {}
local function say(msg) C.chat[#C.chat + 1] = tostring(msg) end
C.Say = say
function C.ClearChat() for i = #C.chat, 1, -1 do C.chat[i] = nil end end
function C.ChatHas(needle)
  for _, m in ipairs(C.chat) do
    if m:find(needle, 1, true) then return true end
  end
  return false
end

-- ── Region geometry ─────────────────────────────────────────────────────────
-- Points name a place on a frame: which edge/centre it fixes on X and on Y.
local POINT = {
  TOPLEFT     = { x = "left",   y = "top" },
  TOP         = { x = "center", y = "top" },
  TOPRIGHT    = { x = "right",  y = "top" },
  LEFT        = { x = "left",   y = "center" },
  CENTER      = { x = "center", y = "center" },
  RIGHT       = { x = "right",  y = "center" },
  BOTTOMLEFT  = { x = "left",   y = "bottom" },
  BOTTOM      = { x = "center", y = "bottom" },
  BOTTOMRIGHT = { x = "right",  y = "bottom" },
}

local function parentOf(f)
  if type(f.parent) == "table" then return f.parent end
  return nil
end

local function parentScale(f)
  local p = parentOf(f)
  if not p then return 1 end
  return C.Scale(p)
end

--- Effective scale: the frame's own scale times every ancestor's (the client
--- scales a child by its parent's scale).
function C.Scale(f)
  if type(f) ~= "table" then return 1 end
  local own = f.scale
  if type(own) ~= "number" then return parentScale(f) end
  local cache = f._scaleCache
  if type(cache) == "number" then return cache end
  local s = own * parentScale(f)
  f._scaleCache = s
  return s
end

local function invalidateScale(f)
  f._scaleCache = nil
  for _, c in ipairs(f.children or {}) do invalidateScale(c) end
end

--- The rect of a REGION in screen coordinates: left, bottom, right, top, where
--- UIParent's top-left is (0,0) and y grows downward (a frame at the screen top
--- has top = 0 and bottom = -height), matching the client's GetTop/GetBottom.
function C.Rect(f)
  if type(f) ~= "table" then return { left = 0, right = 0, top = 0, bottom = 0, width = 0, height = 0 } end
  if f._rectCache then return f._rectCache end
  local s = C.Scale(f)
  local w = (type(f.width) == "number") and f.width or 0
  local h = (type(f.height) == "number") and f.height or 0
  local left, right, top, bottom

  if type(f._allPoints) == "table" or f._allPoints == true then
    local rel = (type(f._allPoints) == "table") and f._allPoints or parentOf(f)
    if type(rel) == "table" then
      local r = C.Rect(rel)
      left, right, top, bottom = r.left, r.right, r.top, r.bottom
    end
  end

  if not left then
    local points = f.points or {}
    local xLeft, xRight, xCenter, yTop, yBottom, yCenter
    for _, p in ipairs(points) do
      local name, rel, relPoint, ox, oy = p[1], p[2], p[3], p[4], p[5]
      local spec = POINT[name]
      if spec then
        -- `SetPoint("LEFT", strip, "LEFT", x, 0)` — the two-argument form in the
        -- real API is SetPoint(point, x, y): relative to the parent.
        if type(rel) == "number" then rel, relPoint, ox, oy = parentOf(f), name, rel, relPoint
        elseif type(rel) == "string" then rel, relPoint, ox, oy = parentOf(f), rel, relPoint, ox
        end
        if type(rel) ~= "table" then rel = parentOf(f) end
        relPoint = relPoint or name
        ox, oy = tonumber(ox) or 0, tonumber(oy) or 0
        ox, oy = ox * s, oy * s
        local rrel
        if type(rel) == "table" then rrel = C.Rect(rel)
        else rrel = { left = 0, right = 0, top = 0, bottom = 0 } end
        local rspec = POINT[relPoint] or POINT.CENTER
        local ax, ay
        if rspec.x == "left" then ax = rrel.left
        elseif rspec.x == "right" then ax = rrel.right
        else ax = (rrel.left + rrel.right) / 2 end
        if rspec.y == "top" then ay = rrel.top
        elseif rspec.y == "bottom" then ay = rrel.bottom
        else ay = (rrel.top + rrel.bottom) / 2 end
        local px, py = ax + ox, ay + oy
        if spec.x == "left" then xLeft = px
        elseif spec.x == "right" then xRight = px
        else xCenter = px end
        if spec.y == "top" then yTop = py
        elseif spec.y == "bottom" then yBottom = py
        else yCenter = py end
      end
    end
    -- Solve the axis constraints: an explicit size is honoured where fewer than
    -- two anchors fix the axis (the client's rule).
    if xLeft and xRight then
      left, right = xLeft, xRight
    elseif xLeft and xCenter then
      left = xLeft; right = 2 * xCenter - xLeft
    elseif xRight and xCenter then
      right = xRight; left = 2 * xCenter - xRight
    elseif xLeft then
      left = xLeft; right = xLeft + w * s
    elseif xRight then
      right = xRight; left = xRight - w * s
    elseif xCenter then
      left = xCenter - (w * s) / 2; right = xCenter + (w * s) / 2
    else
      local p = parentOf(f)
      left = p and C.Rect(p).left + 0 or 0
      right = left + w * s
    end
    if yTop and yBottom then
      top, bottom = yTop, yBottom
    elseif yTop and yCenter then
      top = yTop; bottom = 2 * yCenter - yTop
    elseif yBottom and yCenter then
      bottom = yBottom; top = 2 * yCenter - yBottom
    elseif yTop then
      top = yTop; bottom = yTop - h * s
    elseif yBottom then
      bottom = yBottom; top = yBottom + h * s
    elseif yCenter then
      top = yCenter + (h * s) / 2; bottom = yCenter - (h * s) / 2
    else
      local p = parentOf(f)
      top = p and C.Rect(p).top or 0
      bottom = top - h * s
    end
  end

  local r = {
    left = left, right = right, top = top, bottom = bottom,
    width = right - left, height = top - bottom,
  }
  f._rectCache = r
  return r
end

local function invalidateRect(f)
  f._rectCache = nil
  for _, c in ipairs(f.children or {}) do invalidateRect(c) end
end

--- Do two rects share any interior area? Touching edges do not count (a control
--- flush against another one does not steal its clicks).
function C.Overlaps(a, b)
  local ra, rb = C.Rect(a), C.Rect(b)
  local w = math.min(ra.right, rb.right) - math.max(ra.left, rb.left)
  local h = math.min(ra.top, rb.top) - math.max(ra.bottom, rb.bottom)
  return w > 0.01 and h > 0.01, w, h
end

--- Is the point inside the rect? A frame's HIT rect is what answers
--- here (the mouse's question): the painted rect adjusted by the
--- frame's hit-rect insets, when it has any.
function C.Contains(region, x, y)
  local r = C.Rect(region)
  local left, right, top, bottom = r.left, r.right, r.top, r.bottom
  local h = type(region) == "table" and region.hitInsets or nil
  if type(h) == "table" then
    left = left + (h[1] or 0)
    right = right - (h[2] or 0)
    top = top - (h[3] or 0)
    bottom = bottom + (h[4] or 0)
  end
  return x >= left and x <= right and y <= top and y >= bottom
end

-- ── Visibility ──────────────────────────────────────────────────────────────
--- Own flag only: does this frame's own `shown` say it is shown?
function C.SelfShown(f)
  if type(f) ~= "table" then return false end
  return f.shown == true
end

--- Shown AND every ancestor shown: what the player can see and click.
function C.Visible(f)
  if type(f) ~= "table" or f.shown ~= true then return false end
  local p = parentOf(f)
  if not p then return true end
  return C.Visible(p)
end

--- DRAWN, not just visible: would the client actually paint this REGION?
---
--- The client draws a frame's regions (its textures and font strings) only
--- when that frame has a real rect: a frame whose width or height resolves to
--- zero paints none of its own regions, however large the regions themselves
--- are. A frame given one anchor and a SetWidth -- and no height -- is such a
--- frame. `IsVisible` cannot see this (the flags are all true), which is how
--- the ledger's verdict gutter shipped empty on 7439f02 with every spec green.
---
--- The rule is modelled for a region's OWNING frame only, which is the case
--- this pack has hit; nothing here claims a zero-size frame hides its child
--- FRAMES. A region with no area of its own (an empty string, an unsized
--- texture) is not drawn either.
local REGION_KIND = { Texture = true, FontString = true }
function C.Drawn(region)
  if type(region) ~= "table" or not C.Visible(region) then return false, "not visible" end
  local owner = parentOf(region)
  if REGION_KIND[region.kind] and type(owner) == "table" then
    local o = C.Rect(owner)
    if not (o.width > 0 and o.height > 0) then
      return false, ("its frame has no area (%.1f x %.1f)"):format(o.width, o.height)
    end
  end
  local r = C.Rect(region)
  if not (r.width > 0 and r.height > 0) then
    return false, ("it has no area of its own (%.1f x %.1f)"):format(r.width, r.height)
  end
  return true
end

local function fire(f, script, ...)
  local fn = type(f.scripts) == "table" and f.scripts[script]
  local hooks = type(f.hooks) == "table" and f.hooks[script] or nil
  local any = false
  if type(fn) == "function" then
    any = true
    -- Extra arguments reach the handler: a wheel event's delta is part of the
    -- behaviour under test (card t_4e5ad8a4), and a handler that only ever saw
    -- the script name could not be exercised at all.
    local ok, err = pcall(fn, f, ...)
    if not ok then C.lastScriptError = tostring(err) end
  end
  -- Frame:HookScript hooks run AFTER the frame's own script, in registration
  -- order, exactly as the client runs them (a HookScript post-hook composes
  -- with the template's handler instead of replacing it).
  if type(hooks) == "table" then
    for _, hook in ipairs(hooks) do
      if type(hook) == "function" then
        any = true
        local ok, err = pcall(hook, f, ...)
        if not ok then C.lastScriptError = tostring(err) end
      end
    end
  end
  return any
end
C.FireScript = fire

-- ── Frame construction ──────────────────────────────────────────────────────
-- Rule 7's tables: the click family, and the kinds whose script table
-- carries it (CheckButton derives from Button in the client).
local CLICK_SCRIPTS = { OnClick = true, OnDoubleClick = true,
  PreClick = true, PostClick = true }
local BUTTON_KINDS = { Button = true, CheckButton = true }

-- Record a Show/Hide on a PROTECTED frame while the client's combat lockdown
-- is live (B-03 combat-entry pin). The client refuses the call; the model
-- keeps the frame's state unchanged in the caller's eyes but keeps the
-- evidence: C.protectedCalls grows one entry per refused call.
local function noteProtectedCall(f, action)
  if type(f) ~= "table" or f.secure ~= true then return end
  local lockdown = rawget(_G, "InCombatLockdown")
  if type(lockdown) ~= "function" then return end
  local ok, locked = pcall(lockdown)
  if ok and locked == true then
    C.protectedCalls[#C.protectedCalls + 1] = {
      frame = f, name = f.Name, action = action,
    }
  end
end

local function newFrame(kind, name, parent, template)
  C.createCount = C.createCount + 1
  local f = {
    kind = kind or "Frame",
    Name = name,
    template = template,
    children = {},
    scripts = {},
    points = {},
    shown = true,          -- frames are BORN shown
    width = 0,
    height = 0,
    parent = nil,
    mouse = (kind == "Button"),
    level = nil,           -- nil -> parent level + 1
    strata = nil,          -- nil -> inherit the parent's
    _order = C.createCount,
  }
  -- Rule 7 (see the header): the click family is a Button script type.
  -- The real client throws on SetScript with a script the frame's kind
  -- does not carry; so does this model, with the same blast radius —
  -- the error propagates out of whatever build pass made the call.
  function f:SetScript(n, fn)
    if CLICK_SCRIPTS[n] and not BUTTON_KINDS[self.kind] then
      error(("'%s' script is not available on a %s (Button scripts only)"):format(
        tostring(n), tostring(self.kind)), 2)
    end
    self.scripts[n] = fn
  end
  function f:GetScript(n) return self.scripts[n] end
  -- Frame:HookScript — a post-hook that runs after the frame's own handler
  -- (SetScript replaces it; HookScript composes with it). The click family is
  -- Button-only here too, like SetScript. A SecureActionButtonTemplate button
  -- (B-03) must be hooked with this, never SetScript, or the template's own
  -- OnClick — the secure action — is clobbered.
  function f:HookScript(n, fn)
    if CLICK_SCRIPTS[n] and not BUTTON_KINDS[self.kind] then
      error((("'%s' script is not available on a %s (Button scripts only)")):format(
        tostring(n), tostring(self.kind)), 2)
    end
    if type(fn) ~= "function" then return end
    self.hooks = self.hooks or {}
    self.hooks[n] = self.hooks[n] or {}
    self.hooks[n][#self.hooks[n] + 1] = fn
  end
  function f:GetHooks(n)
    local list = type(self.hooks) == "table" and self.hooks[n] or nil
    return list or {}
  end
  function f:HasScript(n) return self.scripts[n] ~= nil end
  function f:SetPoint(...) self.points[#self.points + 1] = { ... }; invalidateRect(self) end
  function f:ClearAllPoints() self.points = {}; self._allPoints = nil; invalidateRect(self) end
  function f:GetNumPoints() return #self.points end
  function f:GetPoint(i)
    local p = self.points[i or 1]
    if not p then return nil end
    return p[1], p[2], p[3], p[4], p[5]
  end
  function f:SetAllPoints(rel) self._allPoints = rel or true; self.points = {}; invalidateRect(self) end
  function f:GetAllPoints() return self._allPoints end
  function f:SetSize(w, h) self.width, self.height = w, h; invalidateRect(self) end
  function f:SetWidth(w) self.width = w; invalidateRect(self) end
  function f:SetHeight(h) self.height = h; invalidateRect(self) end
  function f:GetWidth() return C.Rect(self).width end
  function f:GetHeight() return C.Rect(self).height end
  function f:SetScale(sc) self.scale = sc; invalidateScale(self); invalidateRect(self) end
  function f:GetScale() return C.Scale(self) end
  function f:Show()
    noteProtectedCall(self, "Show")
    if self.shown == true then return end   -- already shown: no event fires
    self.shown = true
    fire(self, "OnShow")
  end
  function f:Hide()
    noteProtectedCall(self, "Hide")
    if self.shown ~= true then return end   -- already hidden: no event fires
    self.shown = false
    fire(self, "OnHide")
  end
  function f:IsShown() return self.shown == true end
  -- The client's SetShown is the Show/Hide pair in one call, and the pack's
  -- marker path uses it (ChestAdvisor's anchorMarker suppresses a marker with
  -- SetShown(false)). Added when tests/touchstone_shipped_seam_spec.lua became
  -- the first spec to drive a real ChestAdvisor.scan() headlessly.
  function f:SetShown(flag)
    if flag then self:Show() else self:Hide() end
  end
  function f:IsVisible() return C.Visible(self) end
  function f:EnableMouse(flag)
    if flag == nil then flag = true end
    self.mouse = flag and true or false
  end
  function f:IsMouseEnabled() return self.mouse == true end
  -- The client's hit-rect insets: the mouse's shape of a frame need not
  -- be its painted shape (a checkbox's label is the classic case — the
  -- box is 24 wide, the control answers for the words beside it).
  -- Positive insets shrink the hit rect, negative ones grow it;
  -- C.Contains applies them, so C.MouseOwnerAt answers with the same
  -- shape the client hit-tests. Added for the Pack Settings tooltip
  -- fix (the kit checkbox extends its hit rect over its label).
  function f:SetHitRectInsets(l, r, t, b)
    self.hitInsets = { l or 0, r or 0, t or 0, b or 0 }
  end
  function f:GetHitRectInsets()
    local h = self.hitInsets or { 0, 0, 0, 0 }
    return h[1], h[2], h[3], h[4]
  end
  function f:EnableMouseWheel() end
  -- Keyboard: the client delivers keys to a keyboard-enabled frame's
  -- OnKeyDown; SetPropagateKeyboardInput decides whether the key
  -- also reaches the game. The model records the flag and the call
  -- count (the SetClipsChildren pattern) so a spec can require WHEN
  -- propagation was set — at creation, or only after a key arrived.
  function f:EnableKeyboard(flag) self.keyboard = flag and true or false end
  function f:SetPropagateKeyboardInput(flag)
    self.propagate = flag and true or false
    self.propagateCalls = (self.propagateCalls or 0) + 1
  end
  function f:GetPropagateKeyboardInput() return self.propagate == true end
  -- SecureActionButtonTemplate surface (B-03 / M-06 specs): a secure button
  -- carries its action in attributes (`type` = "macro", `macrotext`). The
  -- model records them so a spec can read the action back and can prove a
  -- button was built only out of combat.
  f.attributes = {}
  function f:SetAttribute(k, v) self.attributes[k] = v end
  function f:GetAttribute(k) return self.attributes[k] end
  function f:RegisterForClicks(...) self.clicks = { ... } end
  -- Card t_4e5ad8a4: clipping is the only thing that stops a scrolled content
  -- frame's tail from painting outside its viewport (nothing clips a child to its
  -- parent by default). The model records the flag so a spec can require it,
  -- rather than trusting that the call was made.
  function f:SetClipsChildren(v) self.clipsChildren = v and true or false end
  function f:GetClipsChildren() return self.clipsChildren == true end
  function f:SetMouseClickEnabled() end
  function f:SetFrameStrata(s) self.strata = s end
  function f:GetName() return self.Name end
  function f:GetFrameStrata()
    if self.strata then return self.strata end
    local p = parentOf(self)
    if p then return p:GetFrameStrata() end
    return "MEDIUM"
  end
  function f:SetFrameLevel(l) self.level = l end
  function f:GetFrameLevel()
    -- Frozen at birth, exactly like the client: a frame's level is set once
    -- (parent level + 1) and a later SetParent does NOT re-level it. Deriving
    -- the level from the CURRENT parent would silently repair every reparent,
    -- which is the class of bug this model must be able to see (a body moved
    -- into a window keeps the level it was born with, so it can end up level
    -- with -- or below -- the frame whose backdrop fills that window).
    if type(self.level) == "number" then return self.level end
    return self._bornLevel or 1
  end
  function f:Raise() end
  function f:Lower() end
  function f:SetToplevel() end
  function f:SetClampedToScreen() end
  -- SetUserPlaced (client layout-cache ownership — Layout B Defect 2): record
  -- the flag so a spec can require the frame to opt OUT of the layout cache
  -- (StartMoving sets it; the client restores a user-placed named frame's cached
  -- anchor + size at PLAYER_LOGIN).
  function f:SetUserPlaced(v)
    self.userPlaced = v and true or false
    self.userPlacedCalls = (self.userPlacedCalls or 0) + 1
  end
  -- The frame's resize bounds: the modern 4-arg SetResizeBounds (and the legacy
  -- SetMinResize / SetMaxResize pair) are recorded so a spec can require the
  -- bounds to match the rail state at the moment the width changes.
  function f:SetResizeBounds(minW, minH, maxW, maxH)
    self.resizeBounds = { minW, minH, maxW, maxH }
    self.resizeBoundCalls = (self.resizeBoundCalls or 0) + 1
  end
  function f:SetMinResize(minW, minH) self.minResize = { minW, minH } end
  function f:SetMaxResize(maxW, maxH) self.maxResize = { maxW, maxH } end
  function f:SetMovable() end
  function f:RegisterForDrag() end
  function f:StartMoving() end
  function f:StopMovingOrSizing() end
  function f:SetDontSavePosition() end
  function f:GetLeft() return type(self.left) == "number" and self.left or C.Rect(self).left end
  function f:GetRight() return type(self.right) == "number" and self.right or C.Rect(self).right end
  function f:GetTop() return type(self.top) == "number" and self.top or C.Rect(self).top end
  function f:GetBottom() return type(self.bottom) == "number" and self.bottom or C.Rect(self).bottom end
  function f:GetCenter()
    local r = C.Rect(self)
    return (r.left + r.right) / 2, (r.top + r.bottom) / 2
  end
  function f:SetBackdrop(bd) self.backdrop = bd; self.hasBackdrop = true end
  function f:SetBackdropColor(r, g, b, a) self.backdropColor = { r, g, b, a } end
  function f:GetBackdropColor() local c = self.backdropColor or {}; return c[1], c[2], c[3], c[4] end
  function f:SetBackdropBorderColor(r, g, b, a) self.backdropBorderColor = { r, g, b, a } end
  function f:GetBackdrop() return self.backdrop end
  function f:SetScrollChild(child) self.scrollChild = child end
  function f:GetVerticalScroll() return self.vscroll or 0 end
  function f:SetVerticalScroll(v) self.vscroll = v end
  function f:SetButtonState(state, lock) self.buttonState = state; self.buttonStateLock = lock end
  function f:GetButtonState() return self.buttonState end
  function f:RegisterEvent(ev)
    self._registered = self._registered or {}
    self._registered[ev] = true
  end
  function f:RegisterUnitEvent(ev, unit)
    self._registered = self._registered or {}
    self._registered[ev] = unit or true
  end
  function f:UnregisterEvent(ev)
    if self._registered then self._registered[ev] = nil end
  end
  function f:IsEventRegistered() return false end
  function f:SetText(t) self.text = tostring(t or "") end
  function f:GetText() return self.text end
  -- The EditBox's text insets (real client API; the pack's visible text-input
  -- treatment sets them). Recorded so a spec can read them back.
  function f:SetTextInsets(l, r, t, b) self.textInsets = { l, r, t, b } end
  -- The EditBox caret (the TownList bag shift-click puts it at 0 so a typed
  -- quantity lands before the prefilled link). Focus is a plain flag here:
  -- SetFocus/ClearFocus do NOT fire the focus scripts, so a spec that wants
  -- OnEditFocusGained drives it explicitly (as the TownList specs do).
  function f:SetCursorPosition(pos) self.cursorPos = tonumber(pos) or 0 end
  function f:GetCursorPosition() return self.cursorPos or 0 end
  function f:SetFocus() self.focused = true end
  function f:ClearFocus() self.focused = false end
  function f:HasFocus() return self.focused == true end
  function f:SetNormalTexture(tex) self.normalTexture = tex or true end
  function f:GetNormalTexture() return self.normalTexture end
  function f:SetPushedTexture(tex) self.pushedTexture = tex or true end
  function f:GetPushedTexture() return self.pushedTexture end
  function f:SetHighlightTexture(tex)
    -- The client makes a highlight REGION and returns it from
    -- GetHighlightTexture; a boolean would crash any code that colours it
    -- (Touchstone's button helper does: `ht:SetVertexColor(...)`).
    if type(self._highlight) ~= "table" and type(self.CreateTexture) == "function" then
      self._highlight = self:CreateTexture(nil, "HIGHLIGHT")
    end
    if type(self._highlight) == "table" and type(self._highlight.SetTexture) == "function" then
      self._highlight:SetTexture(tex)
    end
    self.highlightTexture = self._highlight or true
  end
  function f:GetHighlightTexture() return self.highlightTexture end
  function f:SetDisabledTexture(tex) self.disabledTexture = tex or true end
  -- Enable / Disable / IsEnabled (the client's Button enable state). A Button
  -- is born enabled; Disable() and Enable() fire the OnDisable / OnEnable
  -- scripts only on the transition, exactly as the client does — the pack's
  -- Theme.Button state machine and the Upgrades tab's Equip button both read
  -- the state back with IsEnabled (card t_d580ef0c: a bank or combat row's
  -- button must be disabled, with a reason, and never equip).
  function f:Enable()
    if self.enabled == false then
      self.enabled = true
      fire(self, "OnEnable")
    end
    self.enabled = true
  end
  function f:Disable()
    if self.enabled ~= false then
      self.enabled = false
      fire(self, "OnDisable")
    end
  end
  function f:IsEnabled() return self.enabled ~= false end
  function f:GetChildren()
    local out = {}
    for i, c in ipairs(self.children) do out[i] = c end
    return out
  end
  function f:GetNumChildren() return #self.children end
  function f:GetParent() return self.parent end
  function f:SetParent(p)
    if type(self.parent) == "table" then
      local kids = self.parent.children
      for i = #kids, 1, -1 do
        if kids[i] == self then table.remove(kids, i) end
      end
    end
    self.parent = p
    if type(p) == "table" and type(p.children) == "table" then
      p.children[#p.children + 1] = self
    end
    invalidateScale(self)
    invalidateRect(self)
    -- Card t_5d0cc41a: the reparent is where this class of defect is born. A
    -- move does not re-level the frame and does not touch its strata, so a body
    -- that arrived at MEDIUM is drawn UNDER a DIALOG parent's fill from this
    -- moment on — and no frame level can lift it back. The comparison is made
    -- here, at the move, and `C.ZOrderHazards()` can re-walk the live tree for
    -- the same answer when a fill is attached (or removed) afterwards.
    local hazard = C.StrataCover(self)
    if hazard then C.reparentHazards[#C.reparentHazards + 1] = hazard end
  end

  function f:CreateFontString(_, layer, fontTemplate)
    local fs = newFrame("FontString", nil, f)
    fs.text = ""
    fs.mouse = false
    -- The draw layer is recorded (the client's CreateFontString takes one, and
    -- T.Label always passes "OVERLAY"): a plate drawn on ARTWORK can then be
    -- told apart from the text above it (Item 2).
    fs.drawLayer = layer or "ARTWORK"
    if type(fontTemplate) == "string" then
      fs.fontPath, fs.size, fs.fontFlags = fontTemplate, C.defaultFontSize, ""
    end

    -- Card t_4e5ad8a4: a FontString's HEIGHT is its RENDERED height, and a
    -- wrapped string renders taller than one line. This model used to answer one
    -- line for every string, which is exactly the assumption the list tabs were
    -- making -- so a spec built on it could not see a wrapped reason running out
    -- of its row. Lines are counted the way the client lays them out: an explicit
    -- "\n" ends a line, and a string with a width wraps at that width.
    -- Its WIDTH, when the caller never set one, is the string's own width (the
    -- client's GetWidth), not zero: an overlap check is only as good as the rect
    -- it is given, and a zero-width label made every check against it vacuous.
    local function measure(self)
      if not self.fontPath then self.height = 0; return end
      local size = self.size or C.defaultFontSize
      local text = tostring(self.text or "")
      if text == "" then self.height = 0; return end
      local limit = tonumber(self.explicitWidth)
      local lines, widest = 0, 0
      for para in string.gmatch(text .. "\n", "(.-)\n") do
        local w = #para * size * C.charWidth
        if w > widest then widest = w end
        local n = 1
        if limit and limit > 0 then
          n = math.max(1, math.ceil(w / limit))
        end
        lines = lines + n
      end
      -- Line spacing (FontString:SetSpacing) adds its value between every
      -- pair of lines, exactly as the client renders it: N lines carry
      -- N-1 gaps. A string that never set it measures as before.
      local spacing = tonumber(self.spacing) or 0
      self.height = lines * size * C.lineHeight + (lines - 1) * spacing
      if not limit then self.width = widest end
    end
    fs.__measure = measure

    function fs:SetText(t) self.text = tostring(t or ""); measure(self); invalidateRect(self) end
    function fs:GetText() return self.text end
    function fs:SetSpacing(v) self.spacing = tonumber(v) or 0; measure(self); invalidateRect(self) end
    function fs:GetSpacing() return tonumber(self.spacing) or 0 end
    function fs:SetTextColor(...) self.color = { ... } end
    function fs:GetTextColor() local c = self.color or {}; return c[1], c[2], c[3], c[4] end
    function fs:SetJustifyH(j) self.justify = j end
    function fs:SetJustifyV(j) self.justifyV = j end
    function fs:SetWordWrap(v) self.wordWrap = v end
    local inheritedSetSize, inheritedSetWidth = fs.SetSize, fs.SetWidth
    function fs:SetSize(w, h) inheritedSetSize(self, w, h); measure(self) end
    function fs:SetWidth(w)
      inheritedSetWidth(self, w)
      self.explicitWidth = w
      measure(self)
    end
    function fs:SetFont(path, size, flags)
      self.fontPath, self.size, self.fontFlags = path, size, flags
      measure(self)
    end
    function fs:GetFont() return self.fontPath, self.size, self.fontFlags end
    function fs:SetFontObject(obj)
      if type(obj) == "table" then
        self.fontPath, self.size = obj.path or "FontObject", obj.size or C.defaultFontSize
      end
      measure(self)
    end
    -- The client lays the string out inside the width the FontString currently
    -- carries: a pooled FontString that still holds the previous text's
    -- SetWidth answers GetStringWidth with that narrow width for a longer new
    -- string. C.widthAwareStringWidth turns that behaviour on for specs that
    -- pin measure-after-reset (the Whispers bubble lane); the default stays the
    -- model's older natural-width answer so the rest of the suite is unmoved.
    -- With word wrap off the string renders on one line, so its string width
    -- is the natural width whatever width the FontString carries.
    function fs:GetStringWidth()
      if not self.fontPath then return 0 end
      local natural = #self.text * (self.size or C.defaultFontSize) * C.charWidth
      if not C.widthAwareStringWidth then
        return natural
      end
      if self.wordWrap == false then
        return natural
      end
      local limit = tonumber(self.explicitWidth)
      if not limit or limit <= 0 then limit = C.Rect(self).width end
      if limit and limit > 0 then
        return math.min(natural, limit)
      end
      return natural
    end
    -- The client's GetStringHeight: the height the text renders at given
    -- the string's CURRENT width — for an anchored string, the width its
    -- anchors give it (C.Rect), not only an explicit SetWidth. Same line
    -- model as measure() above; it exists so layout code that stacks by
    -- measured height (Forager's answer column) can be exercised here
    -- exactly as the client would lay it out.
    function fs:GetStringHeight()
      if not self.fontPath then return 0 end
      local size = self.size or C.defaultFontSize
      local text = tostring(self.text or "")
      if text == "" then return 0 end
      local limit = tonumber(self.explicitWidth)
      if not limit or limit <= 0 then limit = C.Rect(self).width end
      local lines = 0
      for para in string.gmatch(text .. "\n", "(.-)\n") do
        local w = #para * size * C.charWidth
        local n = 1
        if limit and limit > 0 then
          n = math.max(1, math.ceil(w / limit))
        end
        lines = lines + n
      end
      if lines == 0 then return 0 end
      local spacing = tonumber(self.spacing) or 0
      return lines * size * C.lineHeight + (lines - 1) * spacing
    end
    function fs:GetHeight()
      if not self.fontPath then return 0 end
      return self.height or 0
    end
    f.children[#f.children + 1] = fs
    return fs
  end
  function f:CreateTexture(_, _, layer)
    local t = newFrame("Texture", nil, f)
    t.layer = layer
    t.sublevel = 0
    t.mouse = false
    function t:SetTexture(v) self.texture = v end
    function t:GetTexture() return self.texture end
    function t:SetColorTexture(...) self.colorTexture = { ... } end
    function t:SetVertexColor(...) self.vertexColor = { ... } end
    function t:SetTexCoord(...) self.texCoord = { ... } end
    function t:SetDrawLayer(l, sub) self.layer = l self.sublevel = sub or 0 end
    function t:GetDrawLayer() return self.layer, self.sublevel or 0 end
    function t:SetBlendMode() end
    function t:SetAlpha(a) self.alpha = a end
    function t:GetAlpha() return self.alpha or 1 end
    return t
  end
  function f:SetAlpha(a) self.alpha = a end
  function f:GetAlpha() return self.alpha or 1 end

  -- Template surface: what the client's template would have given the frame.
  local tmpl = tostring(template or ""):lower()
  -- B-03: a SecureActionButtonTemplate button is a PROTECTED frame — the
  -- client refuses Show()/Hide() on it while InCombatLockdown() is true.
  if tmpl:find("secureactionbutton", 1, true) then f.secure = true end
  if tmpl:find("backdroptemplate", 1, true) then f.hasBackdrop = true end
  if tmpl:find("uipanelclosbutton", 1, true) or tmpl:find("uipanelclosebutton", 1, true) then
    f.width, f.height = 32, 32
    f.normalTexture = true
    f.points[#f.points + 1] = { "TOPRIGHT", -5, -5 }
  end
  if tmpl:find("uipanelbuttontemplate", 1, true) then
    f.width, f.height = 100, 22
    f.normalTexture = true
  end
  if tmpl:find("uicheckbuttontemplate", 1, true) then
    f.width, f.height = 24, 24
    f.normalTexture = true
  end
  -- The checked state belongs to the CheckButton KIND (it derives from
  -- Button in the client), not to any template: a templateless
  -- CheckButton still answers GetChecked/SetChecked.
  if kind == "CheckButton" then
    function f:SetChecked(v) self.checked = v and true or false end
    function f:GetChecked() return self.checked == true end
  end
  if tmpl:find("scrollframe", 1, true) then
    -- The scroll template ships a scrollbar: two children, so the caller's
    -- "leave room for the bar" branch is exercised.
    local bar = newFrame("Slider", nil, f)
    bar.width, bar.height = 16, 100
    f.children[#f.children + 1] = bar
    f.scrollBar = bar
  end

  -- Slider surface (the Settings scale slider). The model keeps the RANGE and
  -- the VALUE; everything positional still comes from the anchors, so a spec can
  -- read where the slider sits. SetValue does not fire OnValueChanged: the
  -- handler signature differs (self, value) and a fake value would make the
  -- tab's silent-refresh path look tested when it is not.
  if kind == "Slider" then
    local lo, hi, step = 0, 1, 0
    function f:SetOrientation(o) self.orientation = o end
    function f:SetMinMaxValues(a, b) lo, hi = tonumber(a) or 0, tonumber(b) or 0 end
    function f:GetMinMaxValues() return lo, hi end
    function f:SetValueStep(s) step = tonumber(s) or 0 end
    function f:GetValueStep() return step end
    function f:SetObeyStepOnDrag() end
    function f:SetThumbTexture(t) self.thumb = t end
    function f:SetValue(v)
      v = tonumber(v) or 0
      if v < lo then v = lo end
      if v > hi then v = hi end
      self.value = v
    end
    function f:GetValue() return self.value or 0 end
  end

  if type(parent) == "table" then
    f.parent = parent
    if type(parent.children) == "table" then parent.children[#parent.children + 1] = f end
  end
  -- The client's birth level: parent + 1, and it sticks for the frame's life.
  f._bornLevel = (type(parent) == "table" and parent:GetFrameLevel() or 0) + 1
  -- The client publishes a NAMED frame as a global. Without this the model
  -- cannot see a module that reaches its own frame through `_G["StatForgeMainFrame"]`
  -- (MightiePack's attach path does exactly that).
  if type(name) == "string" and name ~= "" then rawset(_G, name, f) end
  C.allFrames[#C.allFrames + 1] = f
  return f
end

C.NewFrame = newFrame

-- ── Mouse hit-testing ───────────────────────────────────────────────────────
-- Card t_5d0cc41a. An explicit strata is taken as written and is NOT clamped up
-- to the parent's. That is the behaviour the owner measured on his client
-- (`StatForgeMainFrame` reporting MEDIUM while its parent read DIALOG, with the
-- parent's fill drawn over the body). Clamping here would silently repair the
-- exact reparent this model exists to see, which is how a green suite shipped
-- the dimmed Touchstone tab.
local function effStrata(f)
  if type(f.strata) == "string" then return strataRank(f.strata) end
  local p = parentOf(f)
  if p then return effStrata(p) end
  return strataRank("MEDIUM")
end

--- Draw/mouse order key: strata, then level, then creation order. A frame drawn
--- later is on top and gets the click.
function C.DrawKey(f)
  return effStrata(f), f:GetFrameLevel(), f._order or 0
end

local function better(a, b)
  local as, al, ao = C.DrawKey(a)
  local bs, bl, bo = C.DrawKey(b)
  if as ~= bs then return as > bs end
  if al ~= bl then return al > bl end
  return ao > bo
end
C.DrawsAbove = better

-- ── Z-ORDER HAZARDS: a fill in a higher strata covers the child ─────────────
-- Card t_5d0cc41a. The window painted its own 0.96 fill in DIALOG; the
-- reparented Touchstone body kept MEDIUM. Strata outranks level, so the fill
-- drew over the entire body — header, inner strip and list — and every alpha
-- read 1.00 because nothing was faded. `DrawsAbove` cannot see it from the
-- body's side when the fill belongs to an ANCESTOR (the ancestor is excluded
-- from covering-frame detectors by definition), so this answers the question
-- that was actually being asked: does any frame lose to an ancestor's fill
-- purely because of strata?

--- The alpha of the fill a frame paints behind its content (its backdrop's bg
--- texture), or nil when it paints none. Alpha 0 is "no fill": a texture that
--- paints nothing cannot cover anything.
function C.FillAlpha(f)
  if type(f) ~= "table" or type(f.backdrop) ~= "table" then return nil end
  local bgFile = f.backdrop.bgFile
  if type(bgFile) ~= "string" or bgFile == "" then return nil end
  local c = f.backdropColor
  local a = 1
  if type(c) == "table" and type(c[4]) == "number" then a = c[4] end
  if a <= 0 then return nil end
  return a
end

--- Share of `f`'s own rect that lies inside `host`'s rect (0..1).
function C.CoveredFraction(f, host)
  local a, b = C.Rect(f), C.Rect(host)
  local area = (a.right - a.left) * (a.top - a.bottom)
  if area <= 0 then return 0 end
  local w = math.min(a.right, b.right) - math.max(a.left, b.left)
  local h = math.min(a.top, b.top) - math.max(a.bottom, b.bottom)
  if w <= 0 or h <= 0 then return 0 end
  return (w * h) / area
end

--- The ancestor that covers `f` purely on STRATA, or nil.
--- Only a frame that set its OWN strata can lose this way (a frame that never
--- set one inherits its parent's, which is the same rank). `host` must paint a
--- fill with alpha > 0 and cover at least half of `f`.
--- Returns { frame, host, strata, hostStrata, fillAlpha, coverage }.
function C.StrataCover(f)
  if type(f) ~= "table" or type(f.strata) ~= "string" then return nil end
  local own = strataRank(f.strata)
  local p = parentOf(f)
  while type(p) == "table" do
    local alpha = C.FillAlpha(p)
    if alpha and strataRank(p:GetFrameStrata()) > own then
      local cov = C.CoveredFraction(f, p)
      if cov >= 0.5 then
        return {
          frame = f, host = p, strata = f.strata,
          hostStrata = p:GetFrameStrata(), fillAlpha = alpha, coverage = cov,
        }
      end
    end
    p = parentOf(p)
  end
  return nil
end

--- Every frame in the live tree that draws under an ancestor's fill. Empty is
--- the invariant: no hosted frame anywhere loses to strata.
function C.ZOrderHazards()
  local out = {}
  for _, f in ipairs(C.allFrames) do
    local h = C.StrataCover(f)
    if h then out[#out + 1] = h end
  end
  return out
end

function C.DescribeZOrderHazards()
  local function name(f)
    return tostring(f.Name or "?") .. "/" .. tostring(f.kind or "?")
  end
  local parts = {}
  for _, h in ipairs(C.ZOrderHazards()) do
    parts[#parts + 1] = name(h.frame) .. " (" .. h.strata .. ") under "
      .. name(h.host) .. " (" .. tostring(h.hostStrata) .. ", fill alpha "
      .. string.format("%.2f", h.fillAlpha) .. ", covered "
      .. string.format("%.0f%%", h.coverage * 100) .. ")"
  end
  return table.concat(parts, "; ")
end

--- Every visible, mouse-enabled frame whose rect contains the point, topmost
--- first. This is the list the client walks to decide who owns a click.
function C.MouseStack(x, y)
  local out = {}
  for _, f in ipairs(C.allFrames) do
    if f.mouse == true and C.Visible(f) and C.Contains(f, x, y) then
      out[#out + 1] = f
    end
  end
  table.sort(out, function(a, b) return better(a, b) end)
  return out
end

--- `GetMouseFocus()` at a point, or nil when the world would get the click.
function C.MouseOwnerAt(x, y)
  return C.MouseStack(x, y)[1]
end

local function label(f)
  return (f.Name or "?") .. "/" .. tostring(f.kind)
end

--- The chain Jeremy's `/run` prints: the mouse owner and its ancestors, each
--- with its frame level. This is the evidence that names a click-eater.
function C.MouseChain(x, y)
  local owner = C.MouseOwnerAt(x, y)
  local parts = {}
  local p = owner
  for _ = 1, 8 do
    if type(p) ~= "table" then break end
    parts[#parts + 1] = label(p) .. "/L" .. tostring(p:GetFrameLevel())
    p = p:GetParent()
  end
  return owner, table.concat(parts, " <- ")
end

--- The centre of a region's rect — where a player's click lands.
function C.Centre(f)
  local r = C.Rect(f)
  return (r.left + r.right) / 2, (r.top + r.bottom) / 2
end

--- A real click at (x, y): the topmost visible mouse-enabled frame owns
--- it (C.MouseStack order), then OnMouseDown, OnClick and OnMouseUp fire
--- on the owner ONLY — so an occluding catcher swallows the click
--- exactly as it would in the client. Returns the owner, or nil when
--- the world would get the click.
function C.Click(x, y)
  local owner = C.MouseOwnerAt(x, y)
  if owner == nil then
    return nil
  end
  fire(owner, "OnMouseDown", "LeftButton")
  fire(owner, "OnClick", "LeftButton")
  fire(owner, "OnMouseUp", "LeftButton")
  return owner
end

-- ── Installing the client into _G ───────────────────────────────────────────
function C.Install(opts)
  opts = opts or {}
  local screenW = opts.width or 1920
  local screenH = opts.height or 1080
  C.allFrames = {}
  C.createCount = 0
  C.chat = {}
  C.reparentHazards = {}
  C.protectedCalls = {}

  CreateFrame = function(kind, name, parent, template)
    return newFrame(kind, name, parent, template)
  end

  UIParent = newFrame("Frame", "UIParent")
  UIParent.width, UIParent.height = screenW, screenH
  UIParent.left, UIParent.top = 0, 0
  UIParent.shown = true
  if C.trackUIParent then
    local function trap(what)
      return function() C.uiParentCalls[#C.uiParentCalls + 1] = what end
    end
    UIParent.Show = trap("Show")
    UIParent.Hide = trap("Hide")
    UIParent.SetPoint = trap("SetPoint")
    UIParent.SetSize = trap("SetSize")
  end

  WorldFrame = newFrame("Frame", "WorldFrame")
  UISpecialFrames = { "GameMenuFrame", "WorldMapFrame" }
  SlashCmdList = {}
  StaticPopupDialogs = {}
  GameTooltip = newFrame("Frame", "GameTooltip")
  GameTooltip.SetOwner = function() end
  GameTooltip.SetText = function() end
  GameTooltip.AddLine = function() end
  GameTooltip.ClearLines = function() end
  GameTooltip.GetName = function() return "GameTooltip" end

  DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) say(m) end, GetName = function() return "ChatFrame1" end }
  C.ClearChat()

  CopyTable = function(t)
    if type(t) ~= "table" then return t end
    local r = {}
    for k, v in pairs(t) do r[k] = CopyTable(v) end
    return r
  end

  time = function() return 1700000000 end
  GetTime = function() return 0 end
  GetLocale = function() return "enUS" end
  GetUnitName = function() return "Testchar" end
  GetRealmName = function() return "Testrealm" end
  GetBuildInfo = function() return "1", "15", "0", "16001", "x" end
  IsAddOnLoaded = function() return false end
  UnitExists = function() return false end
  UnitAffectingCombat = function() return false end
  InCombatLockdown = function() return false end
  GetSpellInfo = function(id)
    if id == 2259 then return "Alchemy" end
    if id == 2366 then return "Herb Gathering" end
    if id == 8613 then return "Skinning" end
    return nil
  end
  C_Map = { GetBestMapForUnit = function() return 1429 end }
  C_Timer = { After = function() end, NewTimer = function() return { Cancel = function() end } end }
  -- The addon message channel (Comm.lua). Only the addon-message surface is
  -- mocked — SendChatMessage stays absent on purpose, so a spec that expects
  -- "No sender API" still gets it.
  C.ResetAddon()
  C_ChatInfo = {
    RegisterAddonMessagePrefix = function(prefix)
      C.addon.registered[prefix] = true
      return true
    end,
    SendAddonMessage = function(prefix, text, channel, target)
      if C.addon.refuse ~= nil then
        local message = C.addon.refuse
        C.addon.refuseTimes = (C.addon.refuseTimes or 0) + 1
        if C.addon.refuseOnce == true then
          C.addon.refuse = nil
        end
        error(message)
      end
      C.addon.sent[#C.addon.sent + 1] = {
        prefix = prefix, text = text, channel = channel, target = target,
      }
      return true
    end,
    InChatMessagingLockdown = function()
      return C.addon.lockdown == true
    end,
  }
  C_BattleNet = {
    SendGameData = function(gameAccountID, prefix, text)
      C.addon.sent[#C.addon.sent + 1] = {
        prefix = prefix, text = text, channel = "WHISPER", gameAccountID = gameAccountID,
      }
      return true
    end,
  }
  ReloadUI = function() end
  OKAY, CANCEL = "OKAY", "CANCEL"
  IsShiftKeyDown = function() return false end
  issecurevariable = function() return true end
  hooksecurefunc = function() end

  return C
end

--- M-06 / B-03 seam: replace the default no-op with the client-HONEST
--- hooksecurefunc POST-HOOK model. The original runs first with the caller's
--- arguments and its return values come back unchanged; the hook runs after
--- it and can neither swallow nor replace the original. Accepts
--- hooksecurefunc("Global", fn) and hooksecurefunc(table, "Method", fn); a
--- target that is not a function right now raises (as the client does), so
--- callers must guard as the addon does. Opt-in because older specs rely on
--- the no-op never touching their stubs.
function C.InstallPostHooks()
  hooksecurefunc = function(a, b, c)
    local holder, key, fn
    if type(a) == "table" then
      holder, key, fn = a, b, c
    else
      holder, key, fn = _G, a, b
    end
    if type(holder) ~= "table" or type(key) ~= "string" then
      error("hooksecurefunc: bad target", 2)
    end
    local orig = holder[key]
    if type(orig) ~= "function" or type(fn) ~= "function" then
      error("hooksecurefunc: '" .. tostring(key) .. "' is not a function", 2)
    end
    holder[key] = function(...)
      local r1, r2, r3, r4 = orig(...)
      fn(...)
      return r1, r2, r3, r4
    end
  end
end

return C
