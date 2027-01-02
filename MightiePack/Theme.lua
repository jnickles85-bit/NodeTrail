-- MightiePack — the pack's ONE design vocabulary (card t_2d2c37b0).
--
-- Before this file, the window had three palettes in play at once: the
-- window's own gold/brown chrome (Window.lua's COLOR table), the vendored
-- Touchstone body's cyan-on-near-black brand (StatForge.Colors), and the
-- options panel's grey. Three palettes inside one frame is what "a panel of
-- panels" looks like, and no amount of per-widget tidying fixes it — the
-- values themselves disagree.
--
-- This file is the single place the pack states a design value:
--
--   colour     T.Brand() (the body's own table) + T.pack (our four-component
--              tokens, DERIVED from the brand at load, never re-typed)
--   fonts      T.font   — the client's font objects, by name
--   heading    T.headingFont — the one shipped face (EB Garamond), headings only
--   spacing    T.space  — one 8px grid, named
--   sizes      T.size   — window, bands, rows, insets
--   textures   T.tex    — the two or three the window may draw with
--   insets     T.inset  — backdrop insets and hairline width
--   list       T.list   — the item list's metrics (the vendored UpgradesTab
--              reads these, so the list's spacing is the window's spacing)
--
-- Consumption rule: `T.R(name, alpha)` for colour, `T.font` for a font object,
-- `T.space`/`T.size` for every offset. A colour triple written inline in a
-- window file is a second palette; tests/theme_tokens_spec.lua fails on one.
--
-- WHAT THIS IS NOT: it is not a copy of another addon's skin. The values below
-- are Touchstone's own brand (the pack's product), which the vendored body
-- already shipped; the window adopts them so the frame and its content are one
-- voice. No icon, string or palette is borrowed from any other addon.

local _, pkg = ...

local T = {}
pkg.Theme = T

-- ── Colour ────────────────────────────────────────────────────────────────
-- The one colour table in play is the vendored body's, looked up live: if the
-- body loads AFTER the window (a spec's order, or a client where the module
-- arrives late), the window still paints with the body's real values rather
-- than with a snapshot that has already drifted.
T.fallback = {
  accent = { 0.855, 0.690, 0.365 },
  accentDim = { 0.480, 0.385, 0.200 },
  bg = { 0.055, 0.052, 0.047 },
  surface = { 0.086, 0.082, 0.075 },
  surfaceHover = { 0.125, 0.118, 0.106 },
  border = { 0.200, 0.180, 0.145 },
  text = { 0.918, 0.898, 0.855 },
  textMuted = { 0.640, 0.610, 0.555 },
  textDim = { 0.420, 0.395, 0.355 },
  success = { 0.133, 0.773, 0.369 },
  warning = { 0.961, 0.620, 0.043 },
  danger = { 0.937, 0.267, 0.267 },
  white = { 1, 1, 1 },
  black = { 0, 0, 0 },
}

--- The brand table the whole pack paints from: the body's, when it is loaded.
--- tests/theme_tokens_spec.lua asserts this returns StatForge.Colors itself, so
--- "the window matches the body" is one table rather than two matching copies.
function T.Brand()
  local sf = rawget(_G, "StatForge")
  if type(sf) == "table" and type(sf.Colors) == "table" then return sf.Colors end
  return nil
end

function T.Dim(name)
  local brand = T.Brand()
  local c = type(brand) == "table" and brand[name] or nil
  return c or T.fallback[name] or T.fallback.white
end

-- Pack-only tokens, written as DERIVATIONS (a brand colour + an alpha), not as
-- copies: `windowBg` is "the body's bg at our alpha", resolved on every read.
-- That is what makes this file's numbers follow the brand instead of freezing
-- a snapshot of it — and it means the theme can load before the body does
-- (it does: the TOC puts this file before the vendored block, so the item list
-- can read T.list at load).
T.pack = {
  -- The window's own field: deep wood, a shade deeper than the sidebar so
  -- the sidebar reads as the frame's furniture and the field as its room.
  -- (Was the body's bg; the warm overhaul — Jeremy's Dec 2, 2026 ruling
  -- that the blue-grey look reads "outer spacey" and is out, pack-wide —
  -- moves the pack's own surfaces onto the craft palette's woods.)
  windowBg = { craft = "woodDeep", alpha = 0.97 },
  -- The sidebar: the pack's brand block and navigation live on it.
  sidebarBg = { craft = "wood", alpha = 1 },
  -- One hairline, used for the plates' edges and every section rule.
  hairline = { base = "border", alpha = 0.85 },
  -- Nav plates: nothing at rest, a leather tint on hover, the deep wood
  -- recess on the current entry. The accent bar is the only saturated
  -- element.
  tabOff = { base = "black", alpha = 0.0 },
  tabHover = { craft = "leather", alpha = 0.55 },
  tabActive = { craft = "woodDeep", alpha = 0.92 },
  tabUnder = { craft = "gold", alpha = 1 },  -- the Concept A render draws it GOLD (2026-11-30); pack-owned, not the body's accent
  -- The tab glow's flat plate (Phase 2): a plain gold wash, painted from
  -- this token by T.ArtFlat. A token, not a texture, so it can never go
  -- missing itself — which is why the owner ruled it the tab slot's
  -- chosen art outright (Dec 5, 2026) after the slot's texture picks
  -- each depicted the wrong thing on his client.
  -- The active nav plate (Phase 5 Hearth & Walnut Lodge): a warm ember
  -- wash over smoked walnut, paired with the glowing gold left bar and
  -- crisp cream text (`navActiveText = hearthCream`) with drop shadow.
  tabGlow = { craft = "gold", alpha = 0.24 },
  -- The status dot, one colour per real state (see Window.Status).
  dotOff = { base = "textDim", alpha = 1 },
  dotMissing = { base = "danger", alpha = 1 },
  dotWaiting = { base = "warning", alpha = 1 },
  dotEmpty = { base = "textMuted", alpha = 1 },
  dotScored = { base = "accentDim", alpha = 1 },
  dotVerdict = { base = "success", alpha = 1 },
  -- Pack Settings: a card surface for the sections, and its rule. The
  -- craft panel is the warm near-black the redesign already draws with.
  panelBg = { craft = "panel", alpha = 0.85 },
  sectionRule = { base = "border", alpha = 0.55 },
  -- Forager's two panels (the lookup page): a raised fill for the list
  -- panel and a firmer border than the hairline, so each panel reads as
  -- its own surface against the window field (windowBg) rather than as
  -- text floating on it. Neutral derivations for now — the window
  -- overhaul warms the bases, not these names.
  panelFill = { base = "surface", alpha = 0.9 },
  panelBorder = { base = "border", alpha = 0.9 },
  -- The answer panel's header band (the Forager decoration pass): a
  -- leather plaque the selected material's name sits on, distinct from
  -- the panel's own fill the way a hovered nav entry is from the field.
  panelBand = { craft = "leather", alpha = 1 },

  -- ── The ledger's surfaces (card t_07f778ca, PART B) ─────────────────────
  -- The drawing the owner picked from the pictures is the pack's OWN sheet, not
  -- the body's brand, so these resolve from T.ledgerPalette (absolute values)
  -- rather than from the brand. They are named here, once, so every primitive
  -- (T.Fill, T.Rule, T.Swatch, T.Text) reaches them through the one accessor
  -- T.R — no second colour lookup and no literal at a call site.
  ledgerBg        = { ledger = "bg" },
  ledgerBand      = { ledger = "band" },
  ledgerSurface   = { ledger = "surface" },
  ledgerRaised    = { ledger = "raised" },
  ledgerLine      = { ledger = "line" },
  ledgerLine2     = { ledger = "line2" },
  ledgerText      = { ledger = "text" },
  ledgerMuted     = { ledger = "muted" },
  ledgerDim       = { ledger = "dim" },
  ledgerUpgrade   = { ledger = "upgrade" },
  ledgerTradeoff  = { ledger = "tradeoff" },
  ledgerNoUpgrade = { ledger = "noupgrade" },
  ledgerBlocked   = { ledger = "blocked" },
  ledgerRefused   = { ledger = "refused" },

  -- ── Concept A Phase 2: the card surfaces (Nov 30) ───────────────────────
  -- The summary band moves off the ledger slate (its Phase 1 miss — the one
  -- blue-grey strip in the deployed screenshots) and the verdict rows become
  -- cards: a panel fill, a goldDim edge at rest, gold on hover. The vendored
  -- tabs read these through the same T.R the ledger tokens use.
  craftBand       = { craft = "panel" },
  cardBg          = { craft = "panel" },
  cardBgHover     = { craft = "panelRaised" },
  cardLine        = { craft = "goldDim" },
  cardLineHover   = { craft = "gold" },
  -- The deep sheet — the Whispers transcript pane, search strip, new-target
  -- strip and the floating icon's face (card t_d9f5b030, Dec 27 2026).
  -- `panelDeep` is a T.craft entry, NOT a pack token: a caller that handed the
  -- bare name to T.Fill / T.Panel had T.pack.panelDeep == nil, so T.R fell
  -- through T.Dim (the brand has no such colour) to the white fallback and
  -- those surfaces painted solid white in the live client while the mock
  -- suite stayed green. Declared here under the craft entry's own name (the
  -- way hearthCream is), so the tokens a caller passes state a pack colour
  -- and T.R("panelDeep") resolves the deep sheet.
  panelDeep       = { craft = "panelDeep" },
  pillText        = { craft = "panelDeep" },
  -- Dark backdrop for off-spec icon pills (OS+ / OS?) on Quest Rewards and
  -- Group Loot Rolls. Declared in T.pack so T.R("offSpecPillBg") resolves to
  -- #0E0D0C instead of falling back to white (panelDeep lives in T.craft).
  offSpecPillBg   = { craft = "panelDeep", alpha = 0.92 },
  -- The pill TEXT colours and the OffSpec tooltip line (audit A-08): one
  -- role, one token, so the three surfaces cannot drift apart.
  offSpecUp       = { craft = "skyBlue" },
  offSpecTrade    = { craft = "slateBlue" },
  -- The CURRENT nav entry's word (Phase 5 Hearth & Walnut Lodge): warm
  -- glowing cream with drop shadow over the recessed ember-gold plate.
  navActiveText   = { craft = "hearthCream" },
  -- Sidebar group headers (HEARTH / TOUCHSTONE / FORAGER) and idle nav
  -- entries over the dark walnut wood grain: warm hammered brass & cream
  -- parchment so labels read crisply without straining against timber.
  navGroupText    = { craft = "gold" },
  navIdleText     = { ledger = "text" },
  -- Phase 5 Hearth & Walnut Lodge tokens: warm cream headings, hammered
  -- brass filigree trim, crimson-wax accent buttons, and sunken bar cavity.
  hearthCream     = { craft = "hearthCream" },
  brassEdge       = { craft = "brass" },
  crimsonBg       = { craft = "crimson" },
  crimsonBgHover  = { craft = "crimsonHover" },
  barCavity       = { craft = "barCavity" },
  -- The Whispers toast preview's sender name (Whispers P1b, Dec 27 2026).
  whisperRose     = { craft = "whisperRose" },
  -- The keyword EditBox's focused border: whisperRose at 65% — the alpha
  -- lives on the token (Options.lua reads it through T.R), not at the call.
  whisperRoseEdge = { craft = "whisperRose", alpha = 0.65 },
  -- ── Whispers standalone shell design tokens ──────────────────────────────
  -- Espresso-charcoal, burnished-gold, and whisperRose tokens for the
  -- refactored standalone Whispers window, floating orb, and toast card.
  -- Named separately from shared brand/main-window keys (whisperTextMuted,
  -- bgSidebar) so StatForge.Colors.textMuted and Window.lua's walnut rail
  -- are never shadowed.
  bgCanvas             = { craft = "bgCanvas", alpha = 0.99 },
  bgSidebar            = { craft = "bgSidebar", alpha = 0.99 },
  bgHeader             = { craft = "bgHeader", alpha = 0.99 },
  tabActiveFill        = { craft = "tabActiveFill" },
  bgBubbleIn           = { craft = "bgBubbleIn" },
  bgBubbleOut          = { craft = "bgBubbleOut" },
  bgInput              = { craft = "bgInput" },
  bgToast              = { craft = "bgToast", alpha = 0.94 },
  borderFrame          = { craft = "borderFrame" },
  borderSubtle         = { craft = "borderSubtle" },
  borderFocus          = { craft = "borderFocus" },
  borderBubbleOut      = { craft = "borderBubbleOut" },
  goldActive           = { craft = "goldActive" },
  goldEyebrow          = { craft = "goldEyebrow" },
  whisperTextPrimary   = { craft = "whisperTextPrimary" },
  whisperTextSecondary = { craft = "whisperTextSecondary" },
  whisperTextMuted     = { craft = "whisperTextMuted" },
  statusOnline         = { craft = "statusOnline" },
  statusSeen           = { craft = "statusSeen" },
  rowSelectedGrad      = { craft = "goldActive", alpha = 0.30 },
  orbBg                = { craft = "bgToast", alpha = 1 },
  -- ── Whispers visual polish (Card B, Dec 27 2026) ─────────────────────────
  -- Neon's tonal-elevation set, Bruce-amended: every colour the restyled
  -- messenger hands the theme, as a token (W16 guards the call sites; the
  -- panelDeep defect is what a bare craft name at a call site costs).
  bubbleIn        = { craft = "bubbleIn" },
  bubbleOut       = { craft = "bubbleOut" },
  -- Whispers polish #2 (Dec 28 2026): borderless, class-tinted bubbles. Each
  -- wash token states its dark base fill AND the class wash strength: incoming
  -- = the sender's class washed over bubbleIn at 0.20, outgoing = the player's
  -- own class washed over bubbleOut at 0.32 (deeper — his side is the richer
  -- colour of the two). Both alphas hold textPrimary above 4.5:1 over the
  -- brightest RAID_CLASS_COLORS entry (W33 computes every class).
  bubbleWashIn    = { craft = "bubbleIn", alpha = 0.20 },
  bubbleWashOut   = { craft = "bubbleOut", alpha = 0.32 },
  -- The failed-line wash: dangerMuted at 0.28 over the outgoing base. The
  -- failed bubble is TINTED, not outlined — the rim is gone; the words ("Not
  -- sent — <reason>") and the Retry / Discard buttons carry the state.
  bubbleWashFailed = { craft = "dangerMuted", alpha = 0.28 },
  -- Group timestamp: the clock beside the sender name is the timestamp token
  -- at 45% — the time dims, the names keep full strength.
  textTime        = { craft = "textMeta", alpha = 0.45 },
  rowHover        = { craft = "rowHover" },
  rowSelected     = { craft = "rowSelected" },
  toastCard       = { craft = "toastCard", alpha = 0.96 },
  textPrimary     = { craft = "textPrimary" },
  textSecondary   = { craft = "textSecondary" },
  textMeta        = { craft = "textMeta" },
  statusGreen     = { craft = "statusGreen" },
  sendIdle        = { craft = "sendIdle" },
  dangerMuted     = { craft = "dangerMuted" },
  -- The Del hover faces as tokens (Whispers Layout B, Dec 28 2026). The
  -- T.Dropdown's danger row is a T.Button, and T.Button paints its face from
  -- a token — the alpha lives on the token, so the 0.14 wash and the 0.65 edge
  -- are stated here once instead of being re-typed per call site.
  dangerWash      = { craft = "dangerMuted", alpha = 0.14 },
  dangerEdge      = { craft = "dangerMuted", alpha = 0.65 },
  -- The two craft entries the polish pass names directly (Bruce's amendment 1:
  -- `panel` = frame/rail/header/footer, `goldDim` = selected bar / active Pin).
  -- Neither had a T.pack token before — T.R("panel") resolved to the WHITE
  -- fallback exactly the way `panelDeep` used to (W16 caught both).
  panel           = { craft = "panel" },
  goldDim         = { craft = "goldDim" },
  -- The turn-in XP overlay's segment (Modules/XpOverlay): the craft
  -- gold family, stated warm and near-opaque so it can never be read
  -- as the rested-XP shading, which is a pale blue extension of the
  -- bar. The mark is the brighter gold, for the level-up cap.
  xpSegment       = { craft = "gold", alpha = 0.9 },
  xpSegmentMark   = { craft = "goldBright", alpha = 1 },
  -- Calm UI semantic combat tokens (Option A: Calm Craft, Loud Alerts).
  plateNormal        = { craft = "plateNormal" },
  plateNormalDark    = { craft = "plateNormalDark" },
  plateNeutral       = { craft = "plateNeutral" },
  plateCaster        = { craft = "plateCaster" },
  plateCasterDark    = { craft = "plateCasterDark" },
  plateCasterEdge    = { craft = "plateCasterEdge" },
  plateEliteEdge     = { craft = "gold" },
  plateAggro         = { craft = "plateAggro" },
  plateAggroPulse    = { craft = "plateAggroPulse" },
  plateKickGlow      = { craft = "goldBright" },
  plateKickPulse     = { craft = "plateKickPulse" },
  plateCastBar       = { craft = "plateCastBar" },
  plateCastBarBright = { craft = "plateCastBarBright" },
  dotExpireBorder    = { craft = "dotExpireBorder" },
}

--- r, g, b, a for a token name. A pack token is resolved against the brand on
--- every read; a brand name resolves to the body's own value. An unknown name
--- is white, never nil: a nil in SetTextColor raises in the client, and a
--- design pass must not turn a typo into a broken window.
function T.R(name, alpha)
  local spec = T.pack[name]
  if type(spec) == "table" and type(spec.ledger) == "string" then
    -- A ledger token: absolute, from the pack's own palette (PART B).
    return T.Ledger(spec.ledger, alpha)
  end
  if type(spec) == "table" and type(spec.craft) == "string" then
    -- A craft token: absolute, from the redesign's pack-owned palette.
    -- The token's stated alpha is the default, exactly as in the base
    -- branch below (round-2 audit B17): this branch used to hand
    -- T.Craft the caller's alpha and nothing else, and the craft
    -- palette carries no alpha of its own, so every stated alpha —
    -- tabHover 0.55, tabActive 0.92, panelBg 0.85, xpSegment 0.9 —
    -- was a dead letter and painted opaque. A caller may still
    -- override; silence now means the stated alpha.
    local a = alpha
    if a == nil then a = spec.alpha end
    return T.Craft(spec.craft, a)
  end
  if type(spec) == "table" and type(spec.base) == "string" then
    local c = T.Dim(spec.base)
    local a = alpha
    if a == nil then a = spec.alpha or 1 end
    return c[1], c[2], c[3], a
  end
  local c = T.Dim(name)
  if type(c) ~= "table" then return 1, 1, 1, (alpha ~= nil) and alpha or 1 end
  local a = alpha
  if a == nil then a = c[4] or 1 end
  return c[1], c[2], c[3], a
end

-- ── The ledger's palette (card t_07f778ca, PART B) ────────────────────────
-- The drawing the owner picked from the pictures (V1 · Ledger, with V4's
-- summary line as the strip under the tab bar) is a FLAT, RULED sheet: one dark
-- language, no border art, no icons, no corner radius, no shadow.
--
-- These colours are stated as ABSOLUTE values because they are the pack's own
-- drawing, not the body's brand. T.Brand() still returns StatForge.Colors for
-- the body's own widgets (tests/theme_tokens_spec.lua holds that line); the
-- ledger tokens are ours and are read through `T.Ledger(name)`, a separate
-- accessor, so the two palettes cannot silently shadow each other.
--
-- The client cannot express letter-spacing or CSS border-radius natively;
-- FontString drop shadows (`SetShadowColor`/`SetShadowOffset`) ARE native
-- and applied by `T.TextShadow` so text pops cleanly over textured timber.
T.ledgerPalette = {
  bg        = { 0.090, 0.075, 0.063 },        -- #171310  the sheet (warm, Dec 2 overhaul)
  band      = { 0.118, 0.098, 0.075 },        -- #1e1913  a section band
  surface   = { 0.149, 0.125, 0.098 },        -- #262019  a raised row
  raised    = { 0.196, 0.165, 0.122 },        -- #322a1f  an open / hovered surface
  line      = { 1.000, 1.000, 1.000, 0.075 }, -- white @ 7.5%: the row rule
  line2     = { 1.000, 1.000, 1.000, 0.120 }, -- white @ 12%: a section rule
  text      = { 0.929, 0.890, 0.796 },        -- #ede3cb  parchment
  muted     = { 0.702, 0.643, 0.529 },        -- #b3a487
  dim       = { 0.529, 0.478, 0.388 },        -- #877a63
  -- One Ledger (StatForge audit C2): the ledger's verdict colours ARE the
  -- palette's success / warning, the same pair the tooltip line, the bag arrow
  -- glow and the trade-off chip draw (was #6fcf97 / #e6a94c). The Dec 2 warm
  -- overhaul warms the sheet around them; the pair itself is the vendored
  -- parity line (Constants.lua) and does not move.
  upgrade   = { 0.133, 0.773, 0.369 },        -- #22C55E
  tradeoff  = { 0.961, 0.620, 0.043 },        -- #F59E0B
  noupgrade = { 0.604, 0.549, 0.455 },        -- #9a8c74  a warm grey, not the slate
  -- The pill tints (Jeremy, Dec 5, 2026): Blocked, Can't judge and Not an
  -- upgrade shared one tan pill, so the three kinds read as one. Blocked
  -- takes a true neutral grey (its specced colour), Not an upgrade its own
  -- muted red-brown; Can't judge keeps the cardLine tan it already had.
  blocked   = { 0.502, 0.502, 0.502 },        -- #808080  a true neutral grey
  refused   = { 0.482, 0.271, 0.208 },        -- #7B4535  a muted red-brown
  black     = { 0, 0, 0 },                    -- true black: the label shadow
                                              -- (T.TextShadow) and the window
                                              -- body's transparent clear read it
                                              -- through T.Ledger (audit A-09 fix —
                                              -- the token was missing and the
                                              -- accessor's white fallback painted
                                              -- white shadows; Hark's review)
}

--- r, g, b, a for a ledger token. Unknown is white, never nil, for the same
--- reason T.R is: a nil colour raises in SetTextColor.
function T.Ledger(name, alpha)
  local c = T.ledgerPalette[name]
  if type(c) ~= "table" then return 1, 1, 1, (alpha ~= nil) and alpha or 1 end
  local a = alpha
  if a == nil then a = c[4] or 1 end
  return c[1], c[2], c[3], a
end

-- ── The craft palette (Concept A, approved 2026-11-30) ─────────────────────
-- The MasterCraft-pattern redesign's pack-owned colours. The body's brand
-- (SF.Colors) migrated to the same values upstream, so hosted and standalone
-- paint one product; these tokens stay pack-owned for the surfaces the render
-- assigns to the PACK (the tab underline, the host claim), so a future brand
-- change cannot silently repaint them — the Nov 14 underline lesson, kept.
T.craftPalette = {
  gold       = { 0.855, 0.690, 0.365 },  -- #DAB05D  the accent of the redesign
  goldBright = { 0.965, 0.820, 0.480 },  -- #F6D17A  primary-button highlights
  goldDim    = { 0.480, 0.385, 0.200 },  -- #7A6233  rules and quiet trim
  panel      = { 0.086, 0.082, 0.075 },  -- #161513  a raised surface
  panelRaised = { 0.125, 0.118, 0.106 }, -- #201E1B  an open / hovered surface
  panelDeep  = { 0.055, 0.052, 0.047 },  -- #0E0D0C  the sheet
  -- The warm overhaul's woods and leather (Dec 2, 2026): the frame's
  -- furniture. The sidebar is wood, the field is the deeper wood, a
  -- hovered nav entry is leather.
  wood         = { 0.216, 0.157, 0.102 },  -- #37281A  the sidebar
  woodDeep     = { 0.106, 0.078, 0.055 },  -- #1B140E  the window field
  leather      = { 0.322, 0.227, 0.133 },  -- #523A22  a hover tint
  -- Phase 5 Hearth & Walnut Lodge accents (100% original MightiePack palette):
  hearthCream  = { 0.973, 0.906, 0.749 },  -- #F8E7BF  warm candlelit cream
  brass        = { 0.651, 0.498, 0.235 },  -- #A67F3C  hammered antique brass
  crimson      = { 0.380, 0.125, 0.094 },  -- #612018  crimson-wax button base
  crimsonHover = { 0.486, 0.165, 0.125 },  -- #7C2A20  crimson-wax button hover
  barCavity    = { 0.043, 0.031, 0.024 },  -- #0B0806  sunken progress cavity
  -- Whispers P1b (Jeremy's ruling, Dec 27 2026): the toast preview's sender
  -- name wears the reference messenger's pink. The pack palette carried no
  -- pink, and a literal in Window.lua would be a second palette, so the one
  -- value is stated here and reached through T.R("whisperRose").
  whisperRose  = { 0.851, 0.420, 0.541 },  -- #D96B8A  unread launcher ring & badge
  -- Whispers standalone shell palette (espresso-charcoal + burnished gold):
  bgCanvas             = { 0.086, 0.071, 0.059 },  -- #16120F  main chat viewport (alpha 0.99)
  bgSidebar            = { 0.114, 0.090, 0.075 },  -- #1D1713  left contact list panel (alpha 0.99)
  bgHeader             = { 0.133, 0.106, 0.086 },  -- #221B16  window chrome & contact header (alpha 0.99)
  tabActiveFill        = { 0.180, 0.141, 0.102 },  -- #2E241A  active mode tab pill fill
  bgBubbleIn           = { 0.157, 0.125, 0.106 },  -- #28201B  incoming bubble (all senders)
  bgBubbleOut          = { 0.231, 0.141, 0.176 },  -- #3B242D  outgoing bubble (rich whisperRose)
  bgInput              = { 0.071, 0.055, 0.047 },  -- #120E0C  search & composer input well
  bgToast              = { 0.086, 0.071, 0.063 },  -- #161210  floating toast card (alpha 0.94) & orb disc
  borderFrame          = { 0.659, 0.518, 0.290 },  -- #A8844A  outer frame & toast border (matches Home)
  borderSubtle         = { 0.306, 0.243, 0.188 },  -- #4E3E30  warm bronze-brown hairlines
  borderFocus          = { 0.784, 0.643, 0.365 },  -- #C8A45D  active focus ring
  borderBubbleOut      = { 0.549, 0.345, 0.416 },  -- #8C586A  outgoing bubble rose-gold hairline
  goldActive           = { 0.831, 0.686, 0.353 },  -- #D4AF5A  active tab, selection bar, send arrow
  goldEyebrow          = { 0.659, 0.541, 0.322 },  -- #A88A52  title pill & utility icons
  whisperTextPrimary   = { 0.929, 0.894, 0.835 },  -- #EDE4D5  message body & active labels
  whisperTextSecondary = { 0.620, 0.565, 0.502 },  -- #9E9080  previews, sublines, notes
  whisperTextMuted     = { 0.522, 0.471, 0.408 },  -- #857868  timestamps, disabled labels, rail stamp/glyph, search icons, resize grip, offline dot, system line, "· You" (3.78-4.50:1)
  statusOnline         = { 0.290, 0.871, 0.502 },  -- #4ADE80  online presence dot
  statusSeen           = { 0.420, 0.686, 0.482 },  -- #6BAF7B  muted sage Seen label
  -- Whispers visual polish (Card B, Dec 27 2026) — Neon's tonal-elevation set
  -- as Bruce amended it against the pack. The messenger separates its surfaces
  -- by TONE, not by borders, so its dark room needs its own steps; every one is
  -- stated here, reached through a T.pack token and never written at a call
  -- site (the panelDeep lesson, see Whispers/Window.lua's header).
  bubbleIn     = { 0.110, 0.102, 0.094 },  -- #1C1A18  incoming bubble
  bubbleOut    = { 0.137, 0.090, 0.110 },  -- #23171C  outgoing bubble / quiet-primary
  rowHover     = { 0.118, 0.106, 0.102 },  -- #1E1B1A  rail row, hovered
  rowSelected  = { 0.141, 0.114, 0.106 },  -- #241D1B  rail row, selected
  toastCard    = { 0.098, 0.090, 0.086 },  -- #191716  toast card fill
  textPrimary  = { 0.929, 0.910, 0.882 },  -- #EDE8E1  bubble body, front glyph
  textSecondary= { 0.620, 0.592, 0.557 },  -- #9E978E  ghost button labels
  -- Bruce's amendment 2: the spec's metadata grey (#6E6861) measured ~3.5:1 on
  -- panelDeep — under the 4.5:1 floor. #847D73 is ~4.8:1 on the same sheet.
  textMeta     = { 0.518, 0.490, 0.451 },  -- #847D73  timestamps, previews, hints
  statusGreen  = { 0.408, 0.722, 0.471 },  -- #68B878  the Seen read line
  -- Whispers' red is NOT the brand's danger (#EF4444): registering the spec's
  -- #C95858 as T.pack.danger would have shadowed StatForge.Colors.danger for
  -- every T.R("danger") caller in the pack (GearRadar's urgent tint,
  -- ProofInspector, BestSetView, the status dots), so it is named for its one
  -- home instead. Same value, no pack-wide repaint.
  dangerMuted  = { 0.788, 0.345, 0.345 },  -- #C95858  Del / x hover
  sendIdle     = { 0.094, 0.086, 0.082 },  -- #181615  Send button at rest, box empty
  -- Off-spec verdict colours (audit A-08): the one cool pair in the palette,
  -- stated here once. The OffSpec tooltip line and the OS+ / OS? pills in
  -- LootRoll and QuestRewards read them through the offSpecUp / offSpecTrade
  -- tokens; the literal tables they used to keep in three modules are gone.
  skyBlue      = { 0.450, 0.780, 1.000 },  -- #73C7FF  off-spec upgrade
  slateBlue    = { 0.650, 0.760, 0.880 },  -- #A6C2E0  off-spec trade-off
  -- Calm UI combat palette (semantic use names so hues can be tuned cleanly):
  plateNormal        = { 0.620, 0.278, 0.247 }, -- #9E473F  muted terracotta melee bar
  plateNormalDark    = { 0.490, 0.200, 0.173 }, -- #7D332C  muted terracotta shadow
  plateNeutral       = { 0.950, 0.820, 0.050 }, -- #F2D10D  stock WoW neutral yellow bar
  plateCaster        = { 0.220, 0.596, 1.000 }, -- #3898FF  bright mana-blue caster bar
  plateCasterDark    = { 0.141, 0.420, 0.722 }, -- #246BB8  mana-blue shadow
  plateCasterEdge    = { 0.431, 0.757, 1.000 }, -- #6EC1FF  crisp mana-blue caster border
  plateAggro         = { 0.937, 0.267, 0.267 }, -- #EF4444  role-aware aggro alert red
  plateAggroPulse    = { 0.988, 0.647, 0.647 }, -- #FCA5A5  aggro pulse peak
  plateKickPulse     = { 1.000, 0.953, 0.769 }, -- #FFF3C4  interruptible cast pulse peak
  plateCastBar       = { 0.851, 0.467, 0.024 }, -- #D97706  amber cast bar base
  plateCastBarBright = { 0.984, 0.749, 0.141 }, -- #FBBF24  amber cast bar bright
  dotExpireBorder    = { 0.961, 0.620, 0.043 }, -- #F59E0B  expiring DoT border highlight
}

--- r, g, b, a for a craft token. Unknown is white, never nil (see T.Ledger).
function T.Craft(name, alpha)
  local c = T.craftPalette[name]
  if type(c) ~= "table" then return 1, 1, 1, (alpha ~= nil) and alpha or 1 end
  local a = alpha
  if a == nil then a = c[4] or 1 end
  return c[1], c[2], c[3], a
end

-- Bundled OFL font paths for Calm UI's 3-slot font picker (kept in Theme.lua so
-- zero AddOns/Interface paths live outside the single token file).
T.calmFonts = {
  nunito      = "Interface\\AddOns\\MightiePack\\Fonts\\Nunito-Bold.ttf",
  comic_neue  = "Interface\\AddOns\\MightiePack\\Fonts\\ComicNeue-Bold.ttf",
  fredoka     = "Interface\\AddOns\\MightiePack\\Fonts\\Fredoka-SemiBold.ttf",
  quicksand   = "Interface\\AddOns\\MightiePack\\Fonts\\Quicksand-Bold.ttf",
  eb_garamond = "Interface\\AddOns\\MightiePack\\Fonts\\EBGaramond-SemiBold.ttf",
}

--- Set a FontString's size, keeping the client's own font file and flags.
--- `size` is a number of pixels (T.list.nameSize and friends).
---
--- WoW's font surface is SetFont(path, size, flags) and NOTHING else: there is
--- no weight axis ("semibold" is not selectable), no letter-spacing, and no
--- shadow. The drawing's weight therefore comes from SIZE and COLOUR — the
--- verdict word carries the colour, the name carries the size — which is the
--- information design the owner stated. The path is read from the client's own
--- font object, so T.SetFont never names a font file. (The one shipped
--- face, for headings only, is T.headingFont below.)
function T.SetFont(fs, size, flags)
  if type(fs) ~= "table" or type(size) ~= "number" then return false end
  -- GetFont is read directly, NOT through T.call: the helper keeps only the
  -- first result of the call it wraps, and GetFont's third result is the
  -- font's own flags — through the helper they arrived as nil, and every
  -- restyle silently reset the flags to "". (The helper's shape is
  -- deliberate and stays: its only other caller is the SetFont call below.)
  if type(fs.GetFont) ~= "function" then return false end
  local ok, path, _, baseFlags = pcall(fs.GetFont, fs)
  if not ok or type(path) ~= "string" or path == "" then return false end
  return T.call(fs, "SetFont", path, size, flags or baseFlags or "")
end

--- The heading serif, named once (audit Hark-A-11). The pack ships this
--- face (Fonts/, OFL) and the vendored side already reads the same file
--- through SF.HeadingFontPath; pack page titles take it here so Home and
--- Gear Radar headings match the Touchstone pages instead of the window
--- swapping faces between tabs. Garamond's x-height runs small next to
--- the client's faces, so headings take +2 to hold their visual size —
--- the vendored painter's rule, mirrored. Unlike T.SetFont above (which
--- restyles a label in the client's own face), this one names the file:
--- the serif IS the pack's file, by design.
T.fontFiles = { heading = "EBGaramond-SemiBold.ttf" }
function T.FontPath(name)
  if type(name) ~= "string" or name == "" then return nil end
  return "Interface\\AddOns\\" .. tostring(pkg.addonName or "MightiePack")
    .. "\\Fonts\\" .. name
end
T.headingFont = T.FontPath(T.fontFiles.heading)
function T.HeadingFont(fs)
  if type(fs) ~= "table" or type(fs.SetFont) ~= "function" then return false end
  local size = 14
  if type(fs.GetFont) == "function" then
    local ok, _, s2 = pcall(fs.GetFont, fs)
    if ok and type(s2) == "number" and s2 > 0 then size = s2 end
  end
  local ok, set = pcall(fs.SetFont, fs, T.headingFont, size + 2, "")
  return ok and set ~= false
end

-- The vendored body reads this global (through UpgradesTab's patch) to take the
-- item list's metrics from here instead of carrying a second set of numbers.
-- A plain addon-scoped global, published at load, so it does not depend on the
-- body having created StatForge yet — this file loads BEFORE the vendored block.
MightiePackTheme = T
pkg.ThemeGlobalName = "MightiePackTheme"

-- ── Fonts: the client's font objects, by name ─────────────────────────────
T.font = {
  display = "GameFontNormalLarge",   -- the pack's name
  heading = "GameFontNormal",        -- a section heading, a tab label
  body = "GameFontNormal",           -- a row's name
  small = "GameFontNormalSmall",     -- the status line, a row's reason
  hint = "GameFontHighlightSmall",   -- a sentence under a heading
  quiet = "GameFontDisableSmall",    -- "off", "not installed"
}

-- ── Spacing: one grid, named ──────────────────────────────────────────────
-- Every offset in the window is one of these. A number that is not (0 or) a
-- multiple of `grid` is how layouts drift: the chrome spec checks alignment.
T.space = {
  grid = 8,
  hair = 1,
  xs = 4,
  sm = 8,
  md = 16,
  lg = 24,
  xl = 32,
}

-- ── Sizes ─────────────────────────────────────────────────────────────────
T.size = {
  windowW = 960,
  windowH = 640,
  sidebarW = 200,     -- the sidebar's column: brand, nav, settings at its foot
  versionSize = 9,    -- the size the sidebar's version label is SET at: below
                      -- its font object's own size, so name + version fit the
                      -- sidebar's column (see Window.lua's brand block)
  tabH = 32,
  closeBtn = 32,      -- the close button's size when the client refused the
                      -- UIPanelCloseButton template and the fallback art is
                      -- drawn instead (the template's own size, stated here
                      -- so Window.lua names no pixel of its own)
  underline = 2,      -- the current entry's accent bar
  bodyPad = 20,       -- the ledger's body inset (card t_07f778ca, PART B)
  rowPitch = 32,      -- one settings row (a 24px control, 8px of air)
  subIndent = 24,     -- a sub-option under its module
  sectionGap = 24,
  windowEdge = 1,     -- the frame's hairline border
  ringInset = 5,      -- the window ring's inner hairline, inset from the frame edge
  foragerBandH = 22,  -- the Forager answer panel's header band
  foragerRowH = 18,   -- one Forager list/answer row (deliberately NOT snapped
                      -- to the 24 grid: the owner's in-game density check decides)
  foragerPanelX = 216, -- the Forager answer panel's left edge
  foragerListW = 192, -- the Forager material list's one column width: the
                      -- scroll frame, its content and its rows all take it
  popupW = 520,       -- the bug / idea popup's frame width
  popupH = 460,       -- the bug / idea popup's frame height
  popupEditW = 488,   -- the popup's EditBox width (the hint spans it too)
  popupEditH = 320,   -- the popup's EditBox height
  foragerAnswerRows = 56, -- the answer panel's line pool. The column
                      -- scrolls, so the pool is not the visible window:
                      -- it covers the longest answer, and an answer longer
                      -- than the pool states its tail in the last
                      -- slot instead of dropping it silently
  foragerListRows = 80, -- the Forager list pool's cap (Window/ForagerTab.lua):
                      -- covers the worst-case ListRows length the shipped Data.lua
                      -- can produce (currently 70 across 64 materials + headers + divider),
                      -- asserted by tests/round2_robust_spec.lua
  gearForW = 220,     -- the Pack Settings "Gear for" button's width
  editFont = 13,      -- the popup edit box's font size (audit V11)
  editInset = 6,      -- the popup edit box's text insets (audit V11)
  popupCloseW = 96,   -- the popup Close button's width (audit V11)
  checkOverhang = 2,  -- the checkbox tick's overhang past the box
  scrollThumbMin = 18, -- the scroll cue thumb's minimum height
  scrollCueW = 2,      -- the scroll cue track/thumb width
  scrollCueGutter = 12, -- the strip at a scroll list's right edge the cue
                      -- owns outright: callers size their rows/content to
                      -- width − this, so the cue never draws over a card
                      -- (Hark's #290 review asked for the reservation;
                      -- the owner's v0.4.8-beta test confirmed the cue
                      -- sat in the way without it)
  pinButtonW = 120,   -- the Forager "Show on map" button's width
  pinButtonH = 22,    -- ... and its height
  diamond = 7,        -- the Forager category headers' diamond ornament size
  artCorner = 24,     -- the panel art's corner slice, stated once: the window
                      -- fill, the frame ring, slice9, the sidebar and the bug
                      -- popup all slice the shipped art at this corner
  -- The ledger's columns and rows, from the approved drawing (V1 · Ledger).
  verdictGutter = 88, -- the marker above the verdict word, both in its colour
  changeCol = 110,    -- the right-aligned change column
  rowPadTop = 11,
  rowPadBottom = 12,
  rowRule = 1,        -- one hairline between rows
}

-- ── Chat prefixes ─────────────────────────────────────────────────────────
-- The pack's two chat voices, stated once: pkg.Print's green name and the
-- dev reporter's red one. Core.lua and ErrorHandler.lua load BEFORE this
-- file, so they resolve these at call time through pkg.Theme and fall back
-- to the plain name when the theme is absent — the colour lives here only.
T.chatPrefix = "|cff33ff99MightiePack|r: "
T.chatPrefixDev = "|cffff6b6bMightiePack dev|r: "

-- ── Alphas ────────────────────────────────────────────────────────────────
-- Stated opacities that are not a colour token's own derivation.
T.alpha = {
  ringInner = 0.45,   -- the window ring's inner hairline, dimmed against the outer
  shadow = 0.85,      -- label drop shadow, ordinary labels (audit A-09)
  disabled = 0.55,    -- a disabled kit button's dim (audit A-06)
  popup = 0.97,       -- the bug / idea popup's backdrop alpha (audit V11)
  shadowStrong = 1,   -- label drop shadow, display/heading labels (audit A-09)
  tileLeather = 0.50, -- the Lodge leather field over the window fill (audit A-09)
  tileWood = 0.55,    -- the Lodge wood field over the sidebar fill (audit A-09)
  watermark = 0.16,   -- the Home crest watermark behind the character block (audit A-09)
  sheen = 0.14,       -- the button sheen's alpha (audit A-09 — the site Hark's review caught still literal)
}

-- ── Textures: the only paths the window may name ──────────────────────────
T.tex = {
  solid = "Interface\\Buttons\\WHITE8X8",
  edge = "Interface\\Buttons\\WHITE8X8",
  close = "Interface\\Buttons\\UI-Panel-MinimizeButton-Up",
  check = "Interface\\Buttons\\UI-CheckBox-Check",
  -- The Home stat tiles' icons (audit V1): stated here so HearthTab —
  -- now inside the literal guard's file list — names no path of its own.
  tileGold     = "Interface\\Icons\\INV_Misc_Coin_01",
  tileRadar    = "Interface\\Icons\\INV_Chest_Plate06",
  tileBags     = "Interface\\Icons\\INV_Misc_Bag_08",
  tileUpgrades = "Interface\\Icons\\INV_Misc_Book_09",
  -- The icon bevel crop T.IconFrame applies, as data, so a bare icon
  -- texture (Gear Radar's list rows) crops from the same statement.
  iconCrop = { 0.08, 0.92, 0.08, 0.92 },
  -- The client's class-icon sheet (Item 3, Dec 28 2026): every class icon is
  -- one cell of this sheet, cut by the client's own CLASS_ICON_TCOORDS — read
  -- only through T.ClassIcon, never named at a call site.
  classIcon = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES",
  raidIcons = "Interface\\TargetingFrame\\UI-RaidTargetingIcons",
}

-- ── Blizzard art (Phase 2 groundwork, Jeremy's go Dec 5, 2026) ────────────
-- The MasterCraft-style finish, drawn with the CLIENT'S OWN art: every
-- texture below is Blizzard's, named by file ID and referenced from the
-- game client at runtime. Nothing is extracted, copied or shipped — the
-- repo holds seven numbers per slot, never a pixel. (Another addon's
-- files are never used either; MasterCraft is a style reference only.)
--
-- A probed slot carries a PRIMARY and a BACKUP id, because this client's
-- file table is a fork's, not retail's: an id that exists on retail may
-- not exist here. Resolution is a probe, not a hope — T.ArtFile asks
-- SetTexture itself, on a scratch texture, and believes only its `true`.
-- A slot that resolves draws Blizzard art; a slot that does not leaves
-- the pack's current art (the Phase 1 flat/token surfaces) exactly as it
-- stands, so nothing ever renders blank. Two variations on that shape,
-- both from the owner's in-game verdicts on the earlier builds: a slot
-- that wears the pack's own art BY CHOICE (spec.choice), which is never
-- probed at all and whose report line says so — and the tab glow, whose
-- chosen art is the flat gold plate itself (spec.choice with spec.flat,
-- painted by T.ArtFlat): a colour token, so it can never go missing,
-- and never depicts anything the owner has not already seen.
-- `/mp texcheck` prints one line per slot.
--
-- The ids (wago.tools, all long-standing files, present since 6.0.1):
--   131072 UI-DialogBox-Border        137057 UI-Tooltip-Border
--   131071 UI-DialogBox-Background    137056 UI-Tooltip-Background
--   136430 Minimap-TrackingBorder     130656 UI-Achievement-IconFrame
-- Retired (Dec 5, 2026), each for what it did on this client: 136580
-- UI-Character-Tab-Highlight (the tab glow's first pick) renders
-- BLUE-TEAL against the warm palette; 130828 UI-Panel-Button-Up (the
-- tiles' plate) renders as a red slab that never fills the tile;
-- 384754 UI-Toast-CloseButton-Up renders as a pale blue X in a light
-- box; and 130762 UI-DialogBox-Button-Highlight (the tab glow's second
-- pick) LOADS fine — texcheck proved that — but the file depicts a
-- red-toned streak on this client, and the gold tint only deepens it.
-- A probe proves a file loads, never what it depicts: that lesson
-- closed the tab slot to textures entirely, by the owner's ruling.
T.art = {
  -- The window's frame: the classic dialog border, an edge file by
  -- design (it tiles as a backdrop edge, which a sliced ring cannot).
  frameBorder = { label = "Window frame", primary = 131072, backup = 137057, edge = 32 },
  -- The sidebar's skin: the dialog panel's own fill, tiled.
  sidebarBg = { label = "Sidebar backdrop", primary = 131071, backup = 137056 },
  -- The current nav entry's glow: the flat gold plate BY CHOICE (the
  -- owner's ruling, Dec 5, 2026). Both texture picks for this slot
  -- probed fine and depicted wrong on his client (a blue-teal wash,
  -- then a red-toned streak), so the slot is closed to files: the
  -- tabGlow token plate (T.ArtFlat) is its chosen art on every client,
  -- never probed, and the report line says so.
  tabHi = { label = "Active tab glow", choice = "flat", flat = "tabGlow",
    note = "using the flat gold plate, by choice" },
  -- The tiles wear the pack's flat art BY CHOICE (fix pass): the
  -- panel-button plate probed fine and rendered wrong, so this slot
  -- resolves to pack art on every client and is never probed.
  tileBg = { label = "Tile background", choice = "pack",
    note = "using the pack's flat tile art, by choice" },
  -- A card's border: the tooltip's edge file — a thin gold rule made
  -- to tile along a backdrop edge at small sizes.
  cardBorder = { label = "Card border", primary = 137057, backup = 131072, edge = 16 },
  -- The header medallion's ring: the minimap tracking button's ring —
  -- a true circle with a clear centre for the class badge.
  medallion = { label = "Header medallion", primary = 136430, backup = 130656 },
  -- The close button is the client's UIPanelCloseButton template BY
  -- CHOICE (fix pass): the toast glyph probed fine and rendered as a
  -- pale blue X, so the slot is closed — the template (the red X in
  -- the brass square the pack shipped with) is the button.
  closeButton = { label = "Close button", choice = "pack",
    note = "using the client's template close button, by choice" },
}
T.artOrder = {
  "frameBorder", "sidebarBg", "tabHi", "tileBg",
  "cardBorder", "medallion", "closeButton",
}

-- slot -> { primaryOk, backupOk, using = <id or nil>, via = "primary"|"backup" }
-- A by-choice slot's entry is { choice = <its choice> } and nothing else.
T.artStatus = {}

-- Set by Window.lua when its PaintNav self-heal builds a nav plate that
-- the button's first build failed to make (Dec 6, 2026): the plate
-- arrived late, on a repaint. T.ArtReport's tabHi line says so, so a
-- healed plate is never mistaken for one that was always there.
T.navPlateLazyBuilt = false

local artProbeTex
local function artProbe()
  if artProbeTex then return artProbeTex end
  if type(CreateFrame) ~= "function" then return nil end
  local ok, host = pcall(CreateFrame, "Frame")
  if not ok or type(host) ~= "table" or type(host.CreateTexture) ~= "function" then
    return nil
  end
  local okT, tex = pcall(host.CreateTexture, host, nil, "BACKGROUND")
  if not okT or type(tex) ~= "table" or type(tex.SetTexture) ~= "function" then
    return nil
  end
  if type(host.Hide) == "function" then pcall(host.Hide, host) end
  if type(tex.Hide) == "function" then pcall(tex.Hide, tex) end
  artProbeTex = tex
  return tex
end

--- Does THIS client carry file `id`? The only witness believed is
--- SetTexture's own return: on this client it answers true only when
--- the file is there. A client (or a spec) whose SetTexture answers
--- anything else is treated as "not carried" — the fallback's side.
function T.ArtLoads(id)
  if type(id) ~= "number" then return false end
  local tex = artProbe()
  if not tex then return false end
  local ok, r = pcall(tex.SetTexture, tex, id)
  return ok and r == true
end

--- The file id a slot draws with on this client: the primary when the
--- client carries it, else the backup, else nil — nil being the whole
--- fallback contract: the caller draws the pack's current art instead.
--- Resolved once per slot and remembered (T.artStatus), so the window
--- and `/mp texcheck` can never disagree about what was found.
function T.ArtFile(slot)
  local spec = T.art[slot]
  if type(spec) ~= "table" then return nil end
  local st = T.artStatus[slot]
  if type(st) == "table" then return st.using end
  if spec.choice then
    -- By choice, not by probe: this slot's art was settled by the
    -- owner's verdict, not by what the client carries. Nothing is
    -- probed — the answer was a ruling, not a missing file — and the
    -- report line says exactly that.
    T.artStatus[slot] = { choice = spec.choice }
    return nil
  end
  st = {
    primaryOk = T.ArtLoads(spec.primary),
    backupOk = T.ArtLoads(spec.backup),
  }
  if st.primaryOk then
    st.using, st.via = spec.primary, "primary"
  elseif st.backupOk then
    st.using, st.via = spec.backup, "backup"
  end
  T.artStatus[slot] = st
  return st.using
end

--- Set `tex` to a slot's resolved art. Returns true when the texture
--- now wears Blizzard art; false when the slot did not resolve (or the
--- texture itself refused), in which case the texture is hidden and
--- whatever the caller drew beneath it — the current art — stands.
function T.ArtApply(tex, slot)
  if type(tex) ~= "table" then return false end
  local id = T.ArtFile(slot)
  local ok = false
  if id and type(tex.SetTexture) == "function" then
    local okc, r = pcall(tex.SetTexture, tex, id)
    ok = okc and r == true
  end
  if ok then
    if type(tex.Show) == "function" then pcall(tex.Show, tex) end
    return true
  end
  if type(tex.Hide) == "function" then pcall(tex.Hide, tex) end
  return false
end

--- The flat plate: a slot whose art is a colour token (spec.flat)
--- rather than a file. When the slot resolved no file, ArtFlat paints
--- `tex` with the token's colour and answers true — a plate that can
--- never go missing itself. For the tab glow, the by-choice slot, no
--- file is ever probed, so the plate paints on every client: it is
--- the slot's chosen art, not a stand-in. A slot with no flat token,
--- or one whose file DID resolve, answers false and leaves the
--- texture exactly as it found it.
function T.ArtFlat(tex, slot)
  if type(tex) ~= "table" then return false end
  local spec = T.art[slot]
  if type(spec) ~= "table" or type(spec.flat) ~= "string" then return false end
  if T.ArtFile(slot) ~= nil then return false end
  if type(tex.SetColorTexture) ~= "function" then return false end
  -- The plate paints at its token's STATED alpha. T.R resolves a
  -- craft token's stated alpha itself since round-2 audit B17, so the
  -- value arrives resolved; this function used to re-apply the stated
  -- alpha by hand (Dec 6, 2026) because T.R dropped it — that private
  -- workaround is gone, and the plate paints the identical colour and
  -- alpha it always did (phase2_art_spec pins it end to end).
  local r, g, b, a = T.R(spec.flat)
  local ok = pcall(tex.SetColorTexture, tex, r, g, b, a)
  if not ok then return false end
  if type(tex.Show) == "function" then pcall(tex.Show, tex) end
  return true
end

--- One line per slot, in T.artOrder: what was probed, what answered,
--- and what the window is therefore wearing. `/mp texcheck` prints
--- these verbatim; resolving here means the report is the client's
--- live answer even if the window was never opened. A by-choice slot's
--- line states the choice and names no file: nothing was probed, and
--- the report does not pretend otherwise.
function T.ArtReport()
  local lines = {}
  for _, slot in ipairs(T.artOrder) do
    local spec = T.art[slot]
    if type(spec) == "table" then
      T.ArtFile(slot)
      local st = T.artStatus[slot] or {}
      local function mark(ok) return ok and "loaded" or "MISSING" end
      if spec.choice then
        local line = ("%s: %s"):format(spec.label, tostring(spec.note))
        if slot == "tabHi" and T.navPlateLazyBuilt then
          line = line .. " (plate built lazily, on a repaint)"
        end
        lines[#lines + 1] = line
      else
        local using
        if st.using then
          using = ("using %d (%s)"):format(st.using, tostring(st.via))
        else
          using = "using the pack's own art (fallback)"
        end
        lines[#lines + 1] = ("%s: %d %s, backup %d %s - %s"):format(
          spec.label, spec.primary, mark(st.primaryOk),
          spec.backup, mark(st.backupOk), using)
      end
    end
  end
  return lines
end

-- ── Insets ────────────────────────────────────────────────────────────────
T.inset = {
  edge = { left = 1, right = 1, top = 1, bottom = 1 },
  -- NOTHING between a flat fill and its frame (card t_07f778ca, the outline
  -- defect). `panel` (8px) is still published because it is the inset a
  -- border-art backdrop would need, but a flat WHITE8X8 fill with it paints an
  -- 8px transparent ring around the window.
  panel = { left = 8, right = 8, top = 8, bottom = 8 },
  zero = { left = 0, right = 0, top = 0, bottom = 0 },
}

-- ── The item list's metrics ───────────────────────────────────────────────
-- Read by the vendored UpgradesTab (through its patch), so the list's spacing
-- IS the window's spacing instead of a second set of numbers inside a file we
-- do not own. rowMin is a FLOOR: the row model measures the wrapped reason and
-- grows (card t_4e5ad8a4); rowMin is what a one-line row keeps.
--
-- The ledger keys (gutter, change, padTop, padBottom, rule, nameSize,
-- reasonSize, labelSize, nameGapX) are the V1 drawing's own metrics (card
-- t_07f778ca, PART B). They point at T.size / T.fontSize rather than restating
-- the numbers, so a column width is stated once.
T.list = {
  rowMin = 34,
  mark = 14,
  inset = 6,
  nameGap = 1,     -- between a row's name and its reason
  gutter = T.size.verdictGutter,
  change = T.size.changeCol,
  padTop = T.size.rowPadTop,
  padBottom = T.size.rowPadBottom,
  rule = T.size.rowRule,
  nameGapX = 12,   -- the verdict gutter's own air, before the name
  nameSize = 15,
  reasonSize = 12,
  labelSize = 10,
  -- Concept A Phase 2 card metrics (Nov 30): the row is a CARD now — its own
  -- floor, the air between cards, the card's inner padding, the item icon and
  -- the verdict pill that replaced the gutter.
  cardMin = 64,
  cardGap = 6,
  cardPad = 10,
  icon = 36,
  pillH = 16,
  pillSize = 11,
}

-- ── The kit: the three primitives every surface is built from ─────────────
-- These live here, beside the tokens, for one reason: a helper that names a
-- token is part of the vocabulary. When they lived in the window's own file,
-- Options.lua could not reach them before the window loaded and grew its own
-- copies — which is how "one panel" became three. Nothing here states a value;
-- every number and colour comes from the tables above.
local function call(obj, name, ...)
  local f = type(obj) == "table" and obj[name]
  if type(f) ~= "function" then return false end
  local ok, r = pcall(f, obj, ...)
  if not ok then return false end
  return true, r
end
T.call = call

--- CreateFrame with the template guarded: a client (or a spec's fake client)
--- without BackdropTemplate must still get a usable frame.
function T.NewFrame(kind, name, parent, template)
  if type(CreateFrame) ~= "function" then return nil end
  if template ~= nil then
    local ok, f = pcall(CreateFrame, kind, name, parent, template)
    if ok and type(f) == "table" then return f end
  end
  local ok, f = pcall(CreateFrame, kind, name, parent)
  if ok and type(f) == "table" then return f end
  return nil
end

--- Apply a crisp WoW drop shadow so labels pop cleanly off textured wood and
--- leather surfaces. Safe on headless test stubs (guards missing methods).
function T.TextShadow(fs, strong)
  if type(fs) ~= "table" then return fs end
  local r, g, b = T.Ledger("black")
  call(fs, "SetShadowColor", r, g, b, strong and T.alpha.shadowStrong or T.alpha.shadow)
  call(fs, "SetShadowOffset", 1, -1)
  return fs
end

--- The character-name class colour (audit A-09): the ONE sanctioned read
--- of the client's class-colour table, named here so no surface reaches
--- for RAID_CLASS_COLORS on its own. Returns r, g, b, or nil when the
--- table or the class entry is unavailable.
function T.ClassColor(classToken)
  local cc = rawget(_G, "RAID_CLASS_COLORS")
  local e = (type(cc) == "table" and type(classToken) == "string")
    and cc[classToken] or nil
  if type(e) == "table" and type(e.r) == "number"
    and type(e.g) == "number" and type(e.b) == "number" then
    return e.r, e.g, e.b
  end
  return nil
end

--- The class-coloured bubble wash (Whispers polish #2, Dec 28 2026): a
--- borderless bubble's fill is the speaker's class colour washed over the dark
--- base fill at the wash token's own alpha. `washToken` states BOTH the base
--- fill and the wash strength (bubbleWashIn: bubbleIn @0.20, bubbleWashOut:
--- bubbleOut @0.32); `classToken` comes from the conversation record / the
--- character's runtime and is read through T.ClassColor. No class known — a
--- Battle.net thread, a legacy record, a token the client's table does not
--- name — returns the base fill untouched (the neutral fallback), never a
--- guessed class. Returns r, g, b, 1: one opaque colour for the plate.
function T.ClassWash(washToken, classToken)
  local br, bg, bb, wa = T.R(washToken)
  local cr, cg, cb = T.ClassColor(classToken)
  if cr == nil then
    return br, bg, bb, 1
  end
  return br + (cr - br) * wa, bg + (cg - bg) * wa, bb + (cb - bb) * wa, 1
end

--- A flat wash: `overToken` at `alpha` over `baseToken` — the failed-send
--- bubble fill (dangerMuted over the dark base; no stroke). Returns r, g, b, 1.
function T.Wash(baseToken, overToken, alpha)
  local br, bg, bb = T.R(baseToken)
  local wr, wg, wb = T.R(overToken)
  local a = tonumber(alpha) or 1
  return br + (wr - br) * a, bg + (wg - bg) * a, bb + (wb - bb) * a, 1
end

--- The client's class-icon sheet and the cell for a class token (Item 3,
--- Dec 28 2026): the rail draws the standard class icon beside a contact's
--- name. The sheet is T.tex.classIcon; the cell is the client's own
--- CLASS_ICON_TCOORDS[classTag] (english class token -> { left, right, top,
--- bottom }), read through rawget so a headless harness stays unaffected and
--- this module never reaches for the global itself.
---
--- Answers `path, left, right, top, bottom`, or nil for anything the client's
--- table does not name: a Battle.net thread, a saved record from before
--- classes were kept, a hand-edited or garbage value, a non-string, a value
--- that is not a four-number cell. A nil answer means NO icon — never a
--- placeholder, never a guessed class.
function T.ClassIcon(classTag)
  if type(classTag) ~= "string" or classTag == "" then
    return nil
  end
  local coords = rawget(_G, "CLASS_ICON_TCOORDS")
  if type(coords) ~= "table" then
    return nil
  end
  local cell = coords[classTag]
  if type(cell) ~= "table" then
    return nil
  end
  local left, right, top, bottom = tonumber(cell[1]), tonumber(cell[2]), tonumber(cell[3]), tonumber(cell[4])
  if left == nil or right == nil or top == nil or bottom == nil then
    return nil
  end
  return T.tex.classIcon, left, right, top, bottom
end

--- A FontString. `fontToken` is a T.font key (or a raw client font-object name,
--- for the vendored body's own callers).
function T.Label(parent, fontToken, text)
  if type(parent) ~= "table" or type(parent.CreateFontString) ~= "function" then
    return nil
  end
  local font = T.font[fontToken] or fontToken
  local ok, fs = pcall(parent.CreateFontString, parent, nil, "OVERLAY", font)
  if not ok or type(fs) ~= "table" then return nil end
  call(fs, "SetText", text or "")
  T.TextShadow(fs, fontToken == "display" or fontToken == "heading")
  return fs
end

--- A label coloured from the theme in one call.
function T.Text(parent, fontToken, colorToken, text, alpha)
  local fs = T.Label(parent, fontToken, text)
  if type(fs) ~= "table" then return nil end
  local r, g, b, a = T.R(colorToken, alpha)
  call(fs, "SetTextColor", r, g, b, a)
  return fs
end

--- Paint an EXISTING frame as a flat fill, from tokens. This is the one place
--- the inset rule lives (card t_07f778ca):
---
---   * a backdrop with a bgFile and no edgeFile is a FLAT FILL. Its inset band
---     is empty, so `insets` is {0,0,0,0}. An 8px inset there paints the fill
---     8px inside the frame and leaves a transparent ring around it — the
---     owner's "box outline larger than the window", widest above the title bar;
---   * a backdrop with BOTH a bgFile and an edgeFile reserves that band for the
---     hairline, so `insets` is the hairline width: the fill starts exactly
---     where the border art ends.
---
--- opts: { edge = <colour token or false>, alpha = <0..1> }
function T.FillBackdrop(f, colourToken, opts)
  if type(f) ~= "table" or type(f.SetBackdrop) ~= "function" then return f end
  opts = opts or {}
  local edge = type(opts.edge) == "string" and opts.edge or nil
  local bd = { bgFile = T.tex.solid, tile = false, insets = T.inset.zero }
  if edge then
    bd.edgeFile = T.tex.edge
    bd.edgeSize = T.size.windowEdge
    bd.insets = T.inset.edge
  end
  pcall(f.SetBackdrop, f, bd)
  local r, g, b, a = T.R(colourToken or "windowBg", opts.alpha)
  call(f, "SetBackdropColor", r, g, b, a)
  if edge then
    local er, eg, eb, ea = T.R(edge)
    call(f, "SetBackdropBorderColor", er, eg, eb, ea)
  end
  return f
end

--- A flat fill: no border art, so NO INSETS. Insets would shrink the fill
--- inside its frame and leave a transparent ring between fill and border —
--- the 2026-11-14 outline defect.
---
--- Use it for every flat-filled surface (the window fill, the title band, a
--- section plate, a summary strip). Add `opts.edge` only when the surface also
--- draws a 1px border, and then the fill and the border coincide by
--- construction.
---
--- opts: { name, kind, edge = <colour token>, alpha }
function T.Fill(parent, colourToken, opts)
  opts = opts or {}
  local kind = opts.kind or "Frame"
  local f = T.NewFrame(kind, opts.name, parent or nil, "BackdropTemplate")
    or T.NewFrame(kind, opts.name, parent or nil)
  if not f then return nil end
  return T.FillBackdrop(f, colourToken, opts)
end

--- A panel: solid fill, optional hairline border, both from tokens.
--- opts: { bg = <colour token>, edge = <colour token> | false }
---
--- Kept as the name the tab files already use; the WORK is T.Fill's, so a
--- panel can never re-introduce the 8px inset ring (card t_07f778ca).
function T.Panel(parent, opts)
  opts = opts or {}
  local edge = opts.edge
  if edge ~= false then edge = (type(edge) == "string") and edge or "hairline" end
  return T.Fill(parent, opts.bg or "panelBg", {
    name = opts.name,
    kind = opts.kind,
    alpha = opts.alpha,
    edge = edge,
  })
end

--- A solid rule in a token colour, `height` tall (one hairline by default).
--- The caller anchors it; the kit owns the colour and the thickness.
function T.Rule(parent, colorToken, height)
  if type(parent) ~= "table" or type(parent.CreateTexture) ~= "function" then
    return nil
  end
  local ok, tex = pcall(parent.CreateTexture, parent, nil, "ARTWORK")
  if not ok or type(tex) ~= "table" then return nil end
  local r, g, b, a = T.R(colorToken or "hairline")
  call(tex, "SetColorTexture", r, g, b, a)
  call(tex, "SetHeight", height or T.space.hair)
  return tex
end

--- A token-coloured solid rectangle of a given size (a dot, an underline).
function T.Swatch(parent, colorToken, w, h)
  local tex = T.Rule(parent, colorToken, h)
  if type(tex) == "table" then call(tex, "SetWidth", w) end
  return tex
end

-- ── Drawn ornaments: the shipped panel art, tinted ────────────────────────
-- The window's ring and the sidebar's skin are slices of the body's shipped
-- art (panel-edge / panel-fill), resolved through SF.AssetPath and tinted
-- from tokens. These helpers give the tab files the same discipline: a path
-- is only ever the body's own art, a colour is only ever a token, and an
-- unresolvable path is a quiet nil — the caller keeps its flat surface,
-- exactly as the sidebar does when its art cannot be resolved.

local ART_CORNER = T.size.artCorner  -- the panel art's corner slice (token)

local function artPath(name)
  local sf = rawget(_G, "StatForge")
  if type(sf) == "table" and type(sf.AssetPath) == "function" then
    local ok, p = pcall(sf.AssetPath, name)
    if ok and type(p) == "string" and p ~= "" then return p end
  end
  return nil
end

--- The guarded asset-path helper (audit round 2, B4): the ONLY route a
--- pack surface may take to SF.AssetPath. Pcall'd, and a host that answers
--- nil (or a non-string, or an empty string) is NOT cached as a path — the
--- caller gets nil and keeps its flat fallback, and a later call may still
--- succeed once the body has loaded. Window.lua's fill/ring/sidebar and
--- BugReport.lua's popup skin all resolve through here.
function T.AssetPath(name)
  return artPath(name)
end

local function artTexture(host, path, layer)
  if type(host) ~= "table" or type(host.CreateTexture) ~= "function" then
    return nil
  end
  local ok, t = pcall(host.CreateTexture, host, nil, layer or "ARTWORK")
  if not ok or type(t) ~= "table" then return nil end
  call(t, "SetTexture", path)
  return t
end

--- Four brass corner accents for a panel: the corner slices of the shipped
--- panel-edge ring, tinted from a token, one at each of the host's corners.
--- Returns the four textures, or nil when the art cannot be resolved (the
--- panel then keeps its plain border — no substitute shape is invented).
function T.Corners(host, colorToken)
  local path = artPath("panel-edge.tga")
  if not path then return nil end
  local r, g, b, a = T.R(colorToken or "cardLine")
  local T3 = 1 / 3
  local corners = {
    { coords = { 0, T3, 0, T3 }, point = "TOPLEFT" },
    { coords = { 2 * T3, 1, 0, T3 }, point = "TOPRIGHT" },
    { coords = { 0, T3, 2 * T3, 1 }, point = "BOTTOMLEFT" },
    { coords = { 2 * T3, 1, 2 * T3, 1 }, point = "BOTTOMRIGHT" },
  }
  local pieces = {}
  for _, c in ipairs(corners) do
    local t = artTexture(host, path, "ARTWORK")
    if not t then return nil end
    call(t, "SetTexCoord", c.coords[1], c.coords[2], c.coords[3], c.coords[4])
    call(t, "SetVertexColor", r, g, b, a)
    call(t, "SetSize", ART_CORNER, ART_CORNER)
    call(t, "SetPoint", c.point, host, c.point, 0, 0)
    pieces[#pieces + 1] = t
  end
  return pieces
end

--- The header strip's own silhouette (panel-band.tga: filled, rounded at
--- the top, square at the bottom where it meets the content), drawn as one
--- texture over the whole host and tinted from a token. Returns the
--- texture, or nil when the art cannot be resolved.
function T.BandFill(host, colorToken)
  local path = artPath("panel-band.tga")
  if not path then return nil end
  local t = artTexture(host, path, "ARTWORK")
  if not t then return nil end
  local r, g, b, a = T.R(colorToken or "panelBand")
  call(t, "SetVertexColor", r, g, b, a)
  call(t, "SetAllPoints", host)
  return t
end

--- A small diamond: the pack's solid swatch turned 45 degrees, the
--- rotation being the client's own texture transform. Where a surface
--- cannot rotate (a spec's fake client), the call is guarded and the
--- swatch stands square — the shape is never faked with another texture.
function T.Diamond(parent, colorToken, size)
  local tex = T.Swatch(parent, colorToken, size, size)
  if type(tex) == "table" then call(tex, "SetRotation", math.pi / 4) end
  return tex
end

--- The pack's own Media files, named once (audit Hark-A-21): every
--- call site asks for a name from this table, so renaming a file or
--- retheming the pack's art is a one-line change here instead of a
--- hunt for string literals across the window files. The files
--- themselves live in `MightiePack/Media/`.
T.media = {
  barFill = "bar-fill.tga",             -- the button sheen / bar fill
  crest = "crest.tga",                  -- the pack crest (window + Home)
  filigreeCorner = "filigree-corner.tga", -- the kit's corner ornament
  hearthScene = "hearth-scene.tga",     -- Home's cabin backdrop
  leatherTile = "leather-tile.tga",     -- the window's ground tile
  navSep = "nav-sep.tga",               -- the sidebar's nav separator
  plaqueBg = "plaque-bg.tga",           -- the name plaque's carved plate
  woodTile = "wood-tile.tga",           -- the sidebar's wood tile
}

--- Resolve a pack-owned media texture path under `MightiePack/Media/`.
--- Unlike `T.AssetPath` (which points into the optional vendored Touchstone
--- folder), `T.MediaPath` belongs to the pack itself and stays valid even
--- when Touchstone is disabled.
--- Resolve a pack-owned media texture path under `MightiePack/Media/`.
--- Unlike `T.AssetPath` (which points into the optional vendored Touchstone
--- folder), `T.MediaPath` belongs to the pack itself and stays valid even
--- when Touchstone is disabled.
function T.MediaPath(name)
  if type(name) ~= "string" or name == "" then return nil end
  return "Interface\\AddOns\\" .. tostring(pkg.addonName or "MightiePack")
    .. "\\Media\\" .. name
end

--- ── Whispers' own media (Card B, Dec 27 2026) ────────────────────────────
--- The floating icon's glyph and its medallion disc live with the module
--- (`MightiePack/Modules/Whispers/Media/`), not in the pack's shared Media
--- folder: they are the messenger's one vendored exception. Named here for the
--- same reason T.media is — no call site spells a .tga, and the guard in
--- tests/theme_tokens_spec.lua holds both tables to the same rule.
---   whisper-glyph-back/ front  WhisperMessenger's own glyph (MIT; see
---                              Modules/Whispers/LICENSE_WHISPERS)
---   whisper-disc               the white circular alpha mask the medallion's
---                              ring and its face are both drawn from
---   whisper-bubble             the white rounded-rectangle mask the transcript
---                              bubbles are sliced from (Item 2: 24x24, 8px
---                              corner radius — the corners at the art's
---                              thirds)
---   whisper-grip               the resize grip's corner glyph (polish #2: 18x18,
---                              three diagonal ticks in the bottom-right corner;
---                              hover-only, tinted from a theme token)
T.whispersMedia = {
  glyphBack = "whisper-glyph-back.tga",
  glyphFront = "whisper-glyph-front.tga",
  disc = "whisper-disc.tga",
  bubble = "whisper-bubble.tga",
  grip = "whisper-grip.tga",
  -- Layout B (Dec 28 2026): the "+ New" pencil that moves into the rail's
  -- search row — own art, 32x32 white RGB + alpha mask, drawn at 16px and
  -- tinted textSecondary -> textPrimary (Modules/Whispers/LICENSE_WHISPERS).
  pencil = "whisper-pencil.tga",
  -- Standalone shell monochrome UI glyphs (white RGB + alpha mask, tinted
  -- from Theme tokens; see Modules/Whispers/LICENSE_WHISPERS).
  compose = "whisper-compose.tga",
  roster = "whisper-roster.tga",
  trash = "whisper-trash.tga",
  gear = "whisper-gear.tga",
  search = "whisper-search.tga",
  link = "whisper-link.tga",
  emoji = "whisper-emoji.tga",
  send = "whisper-send.tga",
  orbSpeech = "whisper-orb-speech.tga",
  -- 9-slice rounded-corner masks (white RGB + AA alpha, tinted from tokens).
  roundFill = "whisper-round-fill.tga",
  roundBorder = "whisper-round-border.tga",
  frameEdge = "whisper-frame-edge.tga",
  -- 128x128 4x4 full-color graphical emoji sprite sheet (32x32 cells).
  emojiAtlas = "whisper-emoji-atlas.tga",
}

--- Resolve a Whispers module media texture path.
function T.WhispersMediaPath(name)
  if type(name) ~= "string" or name == "" then return nil end
  return "Interface\\AddOns\\" .. tostring(pkg.addonName or "MightiePack")
    .. "\\Modules\\Whispers\\Media\\" .. name
end

local function disablePixelSnap(tex)
  if type(tex) ~= "table" then return end
  call(tex, "SetSnapToPixelGrid", false)
  call(tex, "SetTexelSnappingBias", 0)
end

local TILE_LISTS = setmetatable({}, { __mode = "k" })

--- Create a repeating tiled texture from `MightiePack/Media/<mediaName>` that
--- updates its `SetTexCoord` ratios on resize/show so wood & leather grain
--- stays crisp instead of stretching.
function T.Tile(parent, mediaName, tileW, tileH, opts)
  if type(parent) ~= "table" or type(parent.CreateTexture) ~= "function" then
    return nil
  end
  local path = T.MediaPath(mediaName)
  if not path then return nil end
  opts = opts or {}
  local ok, tex = pcall(parent.CreateTexture, parent, nil,
    opts.layer or "BACKGROUND", nil, opts.sublevel or 2)
  if not ok or type(tex) ~= "table" then return nil end
  disablePixelSnap(tex)
  call(tex, "SetTexture", path, "REPEAT", "REPEAT")
  if type(opts.tint) == "string" then
    local r, g, b, a = T.R(opts.tint, opts.alpha)
    call(tex, "SetVertexColor", r, g, b, a)
  elseif type(opts.alpha) == "number" then
    call(tex, "SetAlpha", opts.alpha)
  end
  call(tex, "SetAllPoints", parent)
  local tw = (type(tileW) == "number" and tileW > 0) and tileW or 128
  local th = (type(tileH) == "number" and tileH > 0) and tileH or 128
  local entry = { tex = tex, tw = tw, th = th }
  local function updateEntry(e)
    local okW, w = call(parent, "GetWidth")
    local okH, h = call(parent, "GetHeight")
    if okW and okH and type(w) == "number" and type(h) == "number" and w > 0 and h > 0 then
      call(e.tex, "SetTexCoord", 0, w / e.tw, 0, h / e.th)
    end
  end
  updateEntry(entry)
  local list = TILE_LISTS[parent]
  if type(list) ~= "table" then
    list = {}
    TILE_LISTS[parent] = list
    if type(parent.HookScript) == "function" then
      local function updateAll()
        for _, e in ipairs(list) do
          updateEntry(e)
        end
      end
      pcall(parent.HookScript, parent, "OnSizeChanged", updateAll)
      pcall(parent.HookScript, parent, "OnShow", updateAll)
    end
  end
  list[#list + 1] = entry
  return tex
end

--- Four curled antique-brass filigree corners from `Media/filigree-corner.tga`,
--- tinted from a theme token. Pack-owned: works whether Touchstone is on or off.
function T.FiligreeCorners(host, colorToken, size)
  if type(host) ~= "table" or type(host.CreateTexture) ~= "function" then
    return nil
  end
  local path = T.MediaPath(T.media.filigreeCorner)
  if not path then return nil end
  local r, g, b, a = T.R(colorToken or "brassEdge")
  local sz = (type(size) == "number" and size > 0) and size or 14
  local defs = {
    { point = "TOPLEFT",     coords = { 0, 1, 0, 1 }, ox = -1, oy = 1  },
    { point = "TOPRIGHT",    coords = { 1, 0, 0, 1 }, ox = 1,  oy = 1  },
    { point = "BOTTOMLEFT",  coords = { 0, 1, 1, 0 }, ox = -1, oy = -1 },
    { point = "BOTTOMRIGHT", coords = { 1, 0, 1, 0 }, ox = 1,  oy = -1 },
  }
  local pieces = {}
  for _, d in ipairs(defs) do
    local ok, tex = pcall(host.CreateTexture, host, nil, "OVERLAY", nil, 2)
    if not ok or type(tex) ~= "table" then
      for _, prev in ipairs(pieces) do call(prev, "Hide") end
      return nil
    end
    disablePixelSnap(tex)
    call(tex, "SetTexture", path)
    call(tex, "SetTexCoord", d.coords[1], d.coords[2], d.coords[3], d.coords[4])
    call(tex, "SetVertexColor", r, g, b, a)
    call(tex, "SetSize", sz, sz)
    call(tex, "SetPoint", d.point, host, d.point, d.ox, d.oy)
    pieces[#pieces + 1] = tex
  end
  return pieces
end

--- A brass-bordered native WoW icon slot that trims Blizzard's built-in grey
--- icon bevel via the `T.tex.iconCrop` ratios.
function T.IconFrame(parent, iconPath, size)
  local sz = (type(size) == "number" and size > 0) and size or 28
  local box = T.Panel(parent, { bg = "barCavity", edge = "brassEdge" })
  if type(box) ~= "table" then return nil, nil end
  call(box, "SetSize", sz, sz)
  local tex = nil
  if type(box.CreateTexture) == "function" then
    local ok, t = pcall(box.CreateTexture, box, nil, "ARTWORK")
    if ok and type(t) == "table" then
      call(t, "SetPoint", "TOPLEFT", box, "TOPLEFT", T.space.hair, -T.space.hair)
      call(t, "SetPoint", "BOTTOMRIGHT", box, "BOTTOMRIGHT", -T.space.hair, T.space.hair)
      local crop = type(T.tex) == "table" and T.tex.iconCrop or nil
      if type(crop) == "table" then
        call(t, "SetTexCoord", crop[1], crop[2], crop[3], crop[4])
      end
      if iconPath then call(t, "SetTexture", iconPath) end
      tex = t
    end
  end
  box.icon = tex
  return box, tex
end

--- A pack-themed button: dark-ledger fill (`cardBg`) with a 1px warm-gold
--- hairline (`cardLine`), or `opts.style == "crimson"` for warm crimson-wax
--- action buttons (`crimsonBg` + `brassEdge` + `hearthCream` label). Adds a
--- subtle vertical bevel sheen from `Media/bar-fill.tga` and drop-shadowed
--- label text while keeping `SetText`/`GetText` and optional callbacks intact.
function T.Button(parent, text, opts)
  opts = opts or {}
  local isCrimson = (opts.style == "crimson")
  local baseBg    = opts.bg        or (isCrimson and "crimsonBg"      or "cardBg")
  local hoverBg   = opts.bgHover   or (isCrimson and "crimsonBgHover" or "cardBgHover")
  local baseEdge  = opts.edge      or (isCrimson and "brassEdge"      or "cardLine")
  local hoverEdge = opts.edgeHover or "cardLineHover"
  local baseText  = opts.textColor or (isCrimson and "hearthCream"    or "text")
  local hoverText = opts.textHover or (isCrimson and "hearthCream"    or "accent")

  local btn = T.Panel(parent, {
    name = opts.name,
    kind = "Button",
    bg = baseBg,
    edge = baseEdge,
  })
  if type(btn) ~= "table" then return nil end

  -- Subtle vertical bevel sheen so buttons feel carved instead of flat.
  if type(btn.CreateTexture) == "function" then
    local sheenPath = T.MediaPath(T.media.barFill)
    local okS, sheen = pcall(btn.CreateTexture, btn, nil, "ARTWORK")
    if okS and type(sheen) == "table" and sheenPath then
      disablePixelSnap(sheen)
      call(sheen, "SetTexture", sheenPath)
      call(sheen, "SetAlpha", T.alpha.sheen)
      call(sheen, "SetPoint", "TOPLEFT", btn, "TOPLEFT", T.space.hair, -T.space.hair)
      call(sheen, "SetPoint", "BOTTOMRIGHT", btn, "BOTTOMRIGHT", -T.space.hair, T.space.hair)
      btn._sheen = sheen
    end
  end

  local fs = T.Text(btn, opts.font or "body", baseText, text or "")
  if type(fs) == "table" then
    call(fs, "SetPoint", "CENTER", btn, "CENTER", 0, 0)
    call(fs, "SetJustifyH", "CENTER")
    call(btn, "SetFontString", fs)
    btn._label = fs
  end
  call(btn, "SetText", text or "")
  -- State paints (audit Hark-A-06): a button is a small state machine —
  -- base, hover, pushed (the mouse held down on it) and disabled — and
  -- every script below only moves the state and repaints, so the faces
  -- can never disagree about which one is showing. Disabled wins over
  -- everything: a disabled button neither hover-lights nor presses,
  -- where before it looked identical to an active one.
  local state = { hovered = false, pressed = false, disabled = false }
  local function paint(bgTok, edgeTok, textTok, alphaScale)
    local k = alphaScale or 1
    local br, bg, bb, ba = T.R(bgTok)
    call(btn, "SetBackdropColor", br, bg, bb, ba * k)
    local er, eg, eb, ea = T.R(edgeTok)
    call(btn, "SetBackdropBorderColor", er, eg, eb, ea * k)
    if type(fs) == "table" then
      local tr, tg, tb, ta = T.R(textTok)
      call(fs, "SetTextColor", tr, tg, tb, ta * k)
    end
    if type(btn._sheen) == "table" then
      call(btn._sheen, "SetAlpha", T.alpha.sheen * k)
    end
  end
  local function repaint()
    if state.disabled then
      paint(baseBg, baseEdge, "textMuted", T.alpha.disabled)
    elseif state.pressed then
      paint(baseBg, hoverEdge, hoverText)
    elseif state.hovered then
      paint(hoverBg, hoverEdge, hoverText)
    else
      paint(baseBg, baseEdge, baseText)
    end
  end
  if type(opts.onClick) == "function" then
    call(btn, "SetScript", "OnClick", opts.onClick)
  end
  call(btn, "SetScript", "OnEnter", function(self)
    state.hovered = true
    repaint()
    if type(opts.onEnter) == "function" then opts.onEnter(self) end
  end)
  call(btn, "SetScript", "OnLeave", function(self)
    state.hovered = false
    state.pressed = false
    repaint()
    if type(opts.onLeave) == "function" then opts.onLeave(self) end
  end)
  call(btn, "SetScript", "OnMouseDown", function()
    state.pressed = true
    repaint()
  end)
  call(btn, "SetScript", "OnMouseUp", function()
    state.pressed = false
    repaint()
  end)
  -- Hidden mid-press (a page switch under the mouse) never gets its
  -- OnLeave or OnMouseUp: clear both flags or the pushed border sticks
  -- to the next hover.
  call(btn, "SetScript", "OnHide", function()
    state.pressed = false
    state.hovered = false
    repaint()
  end)
  -- OnEnable / OnDisable fire when a Button is enabled or disabled.
  -- Installed through the guarded call, so a client without those
  -- handlers simply never repaints for them — the button still works.
  call(btn, "SetScript", "OnDisable", function()
    state.disabled = true
    repaint()
  end)
  call(btn, "SetScript", "OnEnable", function()
    state.disabled = false
    repaint()
  end)
  return btn
end

--- The page header every pack page leads with (audit Qwen-V3): title,
--- sub-line, Refresh button and the rule under them, built once here so
--- the pages cannot drift apart — they had: Home's Refresh label set
--- font "small" and drew the rule, Gear Radar's did neither. Each page
--- passes its own words and its own refresh action; the geometry lives
--- here only. `rule = false` keeps the rule off (Gear Radar's tiles lead
--- instead) and shortens bodyTop by the rule's own drop, so each page's
--- body lands exactly where it lands today. Returns the pieces —
--- { title, sub, refresh, rule, bodyTop } — because the pages keep
--- writing to their title/sub strings after the build.
function T.PageHeader(parent, opts)
  opts = opts or {}
  local out = {}
  local title = T.Text(parent, "display", opts.titleColor or "text",
    opts.title or "")
  if type(title) == "table" then
    T.HeadingFont(title)
    call(title, "SetPoint", "TOPLEFT", parent, "TOPLEFT", 0, -T.space.xs)
  end
  out.title = title
  local sub = T.Text(parent, "small", "textMuted", opts.sub or "")
  if type(sub) == "table" then
    call(sub, "SetPoint", "TOPLEFT", parent, "TOPLEFT",
      0, -(T.space.lg + T.space.xs))
  end
  out.sub = sub
  if type(opts.onRefresh) == "function" then
    local btn = T.Button(parent, "Refresh", {
      font = "small", onClick = opts.onRefresh })
    if type(btn) == "table" then
      call(btn, "SetSize", T.space.xl * 2 + T.space.md, T.space.lg)
      call(btn, "SetPoint", "TOPRIGHT", parent, "TOPRIGHT",
        -T.space.xl, -T.space.xs)
    end
    out.refresh = btn
  end
  local ruleY = T.space.lg + T.space.md + T.space.xs
  if opts.rule ~= false then
    local rule = T.Rule(parent, "sectionRule")
    if type(rule) == "table" then
      call(rule, "SetPoint", "TOPLEFT", parent, "TOPLEFT", 0, -ruleY)
      call(rule, "SetPoint", "TOPRIGHT", parent, "TOPRIGHT", 0, -ruleY)
    end
    out.rule = rule
    out.bodyTop = ruleY + T.space.sm
  else
    out.bodyTop = ruleY - T.space.xs + T.space.sm
  end
  return out
end

--- ── The checkbox (audit Hark-A-01) ──────────────────────────────────────
--- A CheckButton in the kit's own dress, replacing the raw
--- UICheckButtonTemplate the settings pages used: the box is the flat
--- card surface with a hairline edge (brass on hover), and the tick is
--- the client's own check art, referenced by path and shown by the
--- button's native checked-texture mechanism — so a programmatic
--- SetChecked paints it too, with no repaint bookkeeping at call
--- sites. The label is a kit label riding on the button's right.
--- Returns the button and the label (either may be nil on a client
--- that refuses the frame).
function T.Checkbox(parent, opts)
  opts = opts or {}
  -- BackdropTemplate is load-bearing: on this client SetBackdrop only
  -- exists on frames built with it (the rule the rest of the pack
  -- follows), so a templateless CheckButton's box would never paint —
  -- the unticked toggle would be invisible (review, batch 5).
  local btn = T.NewFrame("CheckButton", nil, parent, "BackdropTemplate")
  if type(btn) ~= "table" then return nil, nil end
  call(btn, "SetSize", T.space.lg, T.space.lg)
  -- The kit states its mouse, never inherits it: a control whose
  -- hover/click depends on a client default for its frame kind is a
  -- control that can go silently dead to the mouse (the Pack Settings
  -- tooltips' second cause — the harness's own model is born with
  -- mouse on Buttons only, and the shipped page believed the kind's
  -- default instead of saying so).
  call(btn, "EnableMouse", true)
  if type(btn.SetBackdrop) == "function" then
    pcall(btn.SetBackdrop, btn, {
      bgFile = T.tex.solid, edgeFile = T.tex.edge, tile = false,
      edgeSize = T.size.windowEdge, insets = T.inset.edge,
    })
    local r, g, b, a = T.R("cardBg")
    call(btn, "SetBackdropColor", r, g, b, a)
    local er, eg, eb, ea = T.R("cardLine")
    call(btn, "SetBackdropBorderColor", er, eg, eb, ea)
  end
  if type(btn.CreateTexture) == "function"
    and type(btn.SetCheckedTexture) == "function" then
    local okT, tex = pcall(btn.CreateTexture, btn, nil, "OVERLAY")
    if okT and type(tex) == "table" then
      call(tex, "SetTexture", T.tex.check)
      call(tex, "SetPoint", "TOPLEFT", btn, "TOPLEFT",
        -T.size.checkOverhang, T.size.checkOverhang)
      call(tex, "SetPoint", "BOTTOMRIGHT", btn, "BOTTOMRIGHT",
        T.size.checkOverhang, -T.size.checkOverhang)
      pcall(btn.SetCheckedTexture, btn, tex)
    end
  end
  local label = nil
  if type(opts.label) == "string" and opts.label ~= "" then
    label = T.Text(btn, "body", "text", opts.label)
    if type(label) == "table" then
      call(label, "SetPoint", "LEFT", btn, "RIGHT", T.space.xs, 0)
      call(label, "SetJustifyH", "LEFT")
    end
    -- The label is the row, to the eye — but it is a FontString riding
    -- OUTSIDE the box's rect, and a FontString is never a mouse target:
    -- hovering the words fired nothing, which is why Pack Settings'
    -- tooltips showed nowhere in game while every harness leg (which
    -- invokes the handler directly) stayed green. Extend the box's
    -- hit rect over its label, so the words hover — and click — as
    -- part of the control, the way the client's own labelled boxes do.
    if type(label) == "table" and type(btn.SetHitRectInsets) == "function" then
      local w = 0
      if type(label.GetStringWidth) == "function" then
        local okW, gw = pcall(label.GetStringWidth, label)
        if okW and type(gw) == "number" and gw > 0 then w = gw end
      end
      if w > 0 then
        pcall(btn.SetHitRectInsets, btn, 0, -(T.space.xs + w), 0, 0)
      end
    end
  end
  local function paintEdge(hover)
    local er, eg, eb, ea = T.R(hover and "cardLineHover" or "cardLine")
    call(btn, "SetBackdropBorderColor", er, eg, eb, ea)
  end
  if type(btn.SetScript) == "function" then
    if type(opts.onClick) == "function" then
      pcall(btn.SetScript, btn, "OnClick", function(self)
        opts.onClick(self, type(self.GetChecked) == "function"
          and self:GetChecked() and true or false)
      end)
    end
    pcall(btn.SetScript, btn, "OnEnter", function(self)
      paintEdge(true)
      if type(opts.onEnter) == "function" then opts.onEnter(self) end
    end)
    pcall(btn.SetScript, btn, "OnLeave", function(self)
      paintEdge(false)
      if type(opts.onLeave) == "function" then opts.onLeave(self) end
    end)
  end
  return btn, label
end

--- ── The bar (audit Hark-A-04) ───────────────────────────────────────────
--- A cavity with one or more fill segments, replacing the hand-built
--- texture widths Home's bars each restated: the cavity is the bar
--- panel (barCavity / brassEdge), the fills are the shipped bar-fill
--- texture tinted per segment. SetFill(i, startFrac, widthFrac) states
--- a segment as fractions of the inner width (the cavity minus its
--- hairline insets): Home's XP bar is two segments (current, then the
--- turn-in segment stacked after it), a profession bar is one. A
--- segment with no width hides, as the hand-built fills did.
function T.Bar(parent, opts)
  opts = opts or {}
  local cavity = T.Panel(parent, { bg = "barCavity", edge = "brassEdge" })
  if type(cavity) ~= "table" then return nil end
  local width = type(opts.width) == "number" and opts.width or 0
  local height = type(opts.height) == "number" and opts.height or 0
  call(cavity, "SetSize", width, height)
  local fillPath = (type(T.MediaPath) == "function"
      and type(T.media) == "table" and T.MediaPath(T.media.barFill))
    or (type(T.tex) == "table" and T.tex.solid) or nil
  local bar = { cavity = cavity, fills = {}, width = width, height = height }
  local innerH = height - T.space.hair * 2
  if innerH < 0 then innerH = 0 end
  if type(cavity.CreateTexture) == "function" then
    for i, tok in ipairs(opts.fills or {}) do
      local okT, tex = pcall(cavity.CreateTexture, cavity, nil, "ARTWORK")
      if okT and type(tex) == "table" then
        call(tex, "SetTexture", fillPath)
        local r, g, b, a = T.R(tok)
        call(tex, "SetVertexColor", r, g, b, a)
        call(tex, "SetPoint", "TOPLEFT", cavity, "TOPLEFT",
          T.space.hair, -T.space.hair)
        call(tex, "SetSize", 0, innerH)
        call(tex, "Hide")
        bar.fills[i] = tex
      end
    end
  end
  function bar:SetFill(i, startFrac, widthFrac)
    local tex = self.fills[i]
    if type(tex) ~= "table" then return end
    local innerW = self.width - T.space.hair * 2
    if innerW < 0 then innerW = 0 end
    -- Clamped here, not by callers: a segment never starts outside the
    -- cavity and never reaches past its far edge.
    local sf = tonumber(startFrac) or 0
    if sf < 0 then sf = 0 elseif sf > 1 then sf = 1 end
    local wf = tonumber(widthFrac) or 0
    if wf < 0 then wf = 0 elseif wf > 1 - sf then wf = 1 - sf end
    local x = math.floor(innerW * sf)
    local w = math.floor(innerW * wf)
    call(tex, "ClearAllPoints")
    call(tex, "SetPoint", "TOPLEFT", self.cavity, "TOPLEFT",
      T.space.hair + x, -T.space.hair)
    call(tex, "SetWidth", w)
    if w > 0 then call(tex, "Show") else call(tex, "Hide") end
  end
  return bar
end

--- ── The edit box (audit Hark-A-05) ──────────────────────────────────────
--- A multiline EditBox that can actually be typed into on this client,
--- replacing the raw construction the bug popup hand-rolled: a
--- templateless EditBox has no font object, and without one SetText
--- does not render and the box has no usable height. The font cascade
--- is the popup's own, moved here: a client font object first
--- (ChatFontNormal, GameFontHighlight, GameFontNormal), else the
--- theme's T.SetFont restating the box's own file at the token size —
--- on this client a fontless box's own file is the client's default,
--- so the render is unchanged — else the direct call naming that same
--- default. Text colour is the theme's white; escape clears focus and
--- runs the caller's onEscape.
function T.EditBox(parent, opts)
  opts = opts or {}
  local edit = T.NewFrame("EditBox", opts.name, parent)
  if type(edit) ~= "table" then return nil end
  local function fallbackFont()
    if T.SetFont(edit, T.size.editFont, "") then return true end
    if type(edit.SetFont) == "function" then
      pcall(edit.SetFont, edit, "Fonts\\FRIZQT__.TTF", T.size.editFont, "")
      return true
    end
    return false
  end
  if type(edit.SetFontObject) == "function" then
    local applied = false
    for _, fontName in ipairs({ "ChatFontNormal", "GameFontHighlight", "GameFontNormal" }) do
      local font = rawget(_G, fontName)
      if font ~= nil and pcall(edit.SetFontObject, edit, font) then
        applied = true
        break
      end
    end
    if not applied then fallbackFont() end
  else
    fallbackFont()
  end
  if type(edit.SetTextColor) == "function" then
    local r, g, b, a = T.R("white")
    pcall(edit.SetTextColor, edit, r, g, b, a)
  end
  if type(edit.EnableMouse) == "function" then pcall(edit.EnableMouse, edit, true) end
  if type(edit.EnableKeyboard) == "function" then pcall(edit.EnableKeyboard, edit, true) end
  if type(edit.SetMultiLine) == "function" then pcall(edit.SetMultiLine, edit, true) end
  if type(edit.SetAutoFocus) == "function" then pcall(edit.SetAutoFocus, edit, false) end
  if type(edit.SetTextInsets) == "function" then
    pcall(edit.SetTextInsets, edit, T.size.editInset, T.size.editInset,
      T.size.editInset, T.size.editInset)
  end
  if type(edit.SetScript) == "function" then
    pcall(edit.SetScript, edit, "OnEscapePressed", function(self)
      if type(self.ClearFocus) == "function" then self:ClearFocus() end
      if type(opts.onEscape) == "function" then opts.onEscape() end
    end)
  end
  return edit
end

--- ── The dropdown (audit Hark-A-02) ──────────────────────────────────────
--- A real menu for the settings that used to be click-to-cycle buttons:
--- the face is a kit button carrying the current choice and a caret;
--- clicking it opens a menu of every choice (the current one marked
--- "> ", the vendored menu's own convention), clicking a row chooses
--- it, clicking the face again closes. Opening one dropdown closes
--- whichever was open. The caller owns the choice list and the
--- current value — getOptions returns { value, label, current }
--- entries, onSelect receives the chosen entry — the widget owns the
--- furniture. Rows are pooled on the menu, rebuilt at each opening.
--- The mouse cursor in UI units (what a cursor-anchored menu hangs off), or
--- nil when the host has no cursor read (a headless spec). GetCursorPosition
--- answers in SCREEN pixels, so it is divided by the UI scale.
function T.CursorPosition()
  local getCursor = rawget(_G, "GetCursorPosition")
  if type(getCursor) ~= "function" then return nil end
  local ok, cx, cy = pcall(getCursor)
  if not ok or type(cx) ~= "number" or type(cy) ~= "number" then return nil end
  local scale = 1
  local ui = rawget(_G, "UIParent")
  if type(ui) == "table" then
    local s = nil
    if type(ui.GetEffectiveScale) == "function" then
      local okE, v = pcall(ui.GetEffectiveScale, ui)
      if okE and type(v) == "number" and v > 0 then s = v end
    elseif type(ui.GetScale) == "function" then
      local okS, v = pcall(ui.GetScale, ui)
      if okS and type(v) == "number" and v > 0 then s = v end
    end
    if type(s) == "number" then scale = s end
  end
  return cx / scale, cy / scale
end

local openDropdown = nil
local pendingRearmMenus = setmetatable({}, { __mode = "k" })

local function isKeyboardCombatBlocked()
  if type(pkg.InCombat) == "function" then
    local ok, inCombat = pcall(pkg.InCombat)
    if not ok or inCombat then return true end
  end
  local icl = rawget(_G, "InCombatLockdown")
  if type(icl) == "function" then
    local ok, locked = pcall(icl)
    if not ok or locked then return true end
  end
  return false
end

local function isMenuShown(m)
  if type(m) ~= "table" or type(m.IsShown) ~= "function" then return false end
  local ok, shown = pcall(m.IsShown, m)
  return ok and shown == true
end

local function setMenuPropagate(m, flag)
  if type(m) ~= "table" then return end
  if type(m.SetPropagateKeyboardInput) ~= "function" then return end
  if not flag then
    pendingRearmMenus[m] = true
  end
  if isKeyboardCombatBlocked() then
    if flag then pendingRearmMenus[m] = true end
    return
  end
  local ok = pcall(m.SetPropagateKeyboardInput, m, flag)
  if flag and ok then
    pendingRearmMenus[m] = nil
  end
end

if type(pkg.WatchEvents) == "function" then
  pkg.WatchEvents({
    events = { "PLAYER_REGEN_ENABLED" },
    onEvent = function(_, event)
      if event ~= "PLAYER_REGEN_ENABLED" then return end
      local toRearm = {}
      for m in pairs(pendingRearmMenus) do
        toRearm[#toRearm + 1] = m
      end
      for _, m in ipairs(toRearm) do
        if pendingRearmMenus[m] and not isMenuShown(m) then
          setMenuPropagate(m, true)
        end
      end
    end,
  })
end

local function scheduleRearm(m)
  if type(m) ~= "table" then return end
  local timer = rawget(_G, "C_Timer")
  if type(timer) ~= "table" or type(timer.After) ~= "function" then return end
  pcall(timer.After, 0, function()
    if pendingRearmMenus[m] and not isMenuShown(m) then
      setMenuPropagate(m, true)
    end
  end)
end

function T.Dropdown(parent, opts)
  opts = opts or {}
  local menu
  local rows = {}
  local rowPool = {}
  local ruleTex
  local handle = {}
  local isOpen = false
  -- WhisperMessenger parity Card 1 (Dec 28 2026): a CURSOR-anchored menu
  -- (opts.cursor = true) has no button face — the caller opens it at a point
  -- (handle:OpenAt(x, y), or at the mouse through T.CursorPosition), and a
  -- full-screen click catcher (opts.closeOnOutsideClick = true) closes it on
  -- any click that missed the menu. Both are opt-in: every existing dropdown
  -- caller behaves exactly as before.
  local cursorAnchor = {}
  local catcher = nil
  local function faceText()
    local lbl = type(opts.getLabel) == "function" and opts.getLabel() or ""
    return type(lbl) == "string" and lbl or ""
  end
  -- Layout B (Whispers, Dec 28 2026): the face may be a caller-built button
  -- (our 24x24 header control, which carries its own faces). A face that
  -- carries SetFaceActive paints its own open state; T.Dropdown only tells
  -- it. A kit face has none and is unaffected.
  local function setFaceActive(flag)
    local face = handle.button
    if type(face) == "table" and type(face.SetFaceActive) == "function" then
      pcall(face.SetFaceActive, face, flag)
    end
  end
  local closingFromEscape = false
  local function closeMenu(fromEscape)
    local fromEsc = fromEscape == true or closingFromEscape
    isOpen = false
    if fromEsc then
      local prev = closingFromEscape
      closingFromEscape = true
      if type(menu) == "table" then call(menu, "Hide") end
      closingFromEscape = prev
    else
      if type(menu) == "table" then call(menu, "Hide") end
    end
    if type(catcher) == "table" then call(catcher, "Hide") end
    if openDropdown == handle then openDropdown = nil end
    setFaceActive(false)
    if not fromEsc and type(menu) == "table" and pendingRearmMenus[menu]
      and not isMenuShown(menu) then
      setMenuPropagate(menu, true)
    end
  end
  -- The outside-click catcher: ONE pooled full-screen transparent button under
  -- the menu (same FULLSCREEN_DIALOG strata, one level below it) whose only job
  -- is "a click elsewhere closes the menu". Created on the first open, never
  -- per open; opt-in (opts.closeOnOutsideClick) so existing dropdowns keep
  -- their exact old click behaviour.
  local function ensureCatcher()
    if opts.closeOnOutsideClick ~= true then return nil end
    if type(catcher) == "table" then return catcher end
    local ui = rawget(_G, "UIParent")
    if type(ui) ~= "table" then return nil end
    local c = T.Fill(ui, "windowBg", { kind = "Button", alpha = 0 })
    if type(c) ~= "table" then return nil end
    call(c, "SetAllPoints", ui)
    call(c, "SetFrameStrata", "FULLSCREEN_DIALOG")
    local menuLvl = 0
    if type(menu) == "table" and type(menu.GetFrameLevel) == "function" then
      local okL, v = pcall(menu.GetFrameLevel, menu)
      if okL and type(v) == "number" then menuLvl = v end
    end
    call(c, "SetFrameLevel", math.max(0, menuLvl - 1))
    call(c, "SetScript", "OnMouseDown", function() closeMenu() end)
    call(c, "SetScript", "OnMouseWheel", function() closeMenu() end)
    call(c, "Hide")
    catcher = c
    return c
  end
  -- The menu drops below the face by default. When the face sits low in
  -- its window there is no room below: the menu is parented to the page
  -- and clamped only to the SCREEN, so it would hang off the window's
  -- bottom edge over the game world (the owner's v0.4.8-beta test, on
  -- the vendored Settings page's own menus; the kit takes the same
  -- rule). Flip above the face when below would overflow the window
  -- and above fits inside it. The window is the face's highest
  -- ancestor short of UIParent; any read that fails keeps the drop.
  local function placeMenu()
    -- A cursor-anchored menu hangs off the mouse point, clamped to the screen:
    -- TOPLEFT of the menu at the cursor in UIParent space, one hairline below
    -- it. The face is an invisible anchor frame in that mode, never a button.
    if opts.cursor == true then
      local ui = rawget(_G, "UIParent")
      if type(ui) == "table" and type(cursorAnchor.x) == "number"
        and type(cursorAnchor.y) == "number" then
        call(menu, "ClearAllPoints")
        call(menu, "SetPoint", "TOPLEFT", ui, "BOTTOMLEFT", cursorAnchor.x,
          cursorAnchor.y - T.space.xs)
        return
      end
    end
    -- The face is reached through the handle: it is built after this
    -- function's definition, so the local cannot be captured directly.
    local face = handle.button
    if type(menu) ~= "table" or type(face) ~= "table" then return end
    local below = true
    if type(face.GetBottom) == "function" and type(face.GetTop) == "function"
      and type(menu.GetHeight) == "function" then
      local win, guard = face, 0
      while type(win) == "table" and guard < 32 do
        local p = nil
        if type(win.GetParent) == "function" then
          local okP, par = pcall(win.GetParent, win)
          if okP then p = par end
        end
        if type(p) ~= "table" or p == rawget(_G, "UIParent") then break end
        win = p
        guard = guard + 1
      end
      if type(win) == "table" and win ~= face
        and type(win.GetBottom) == "function"
        and type(win.GetTop) == "function" then
        local okB, faceB = pcall(face.GetBottom, face)
        local okT, faceT = pcall(face.GetTop, face)
        local okH, menuH = pcall(menu.GetHeight, menu)
        local okWB, winB = pcall(win.GetBottom, win)
        local okWT, winT = pcall(win.GetTop, win)
        if okB and okT and okH and okWB and okWT
          and type(faceB) == "number" and type(faceT) == "number"
          and type(menuH) == "number" and type(winB) == "number"
          and type(winT) == "number"
          and faceB - T.space.xs - menuH < winB
          and faceT + T.space.xs + menuH <= winT then
          below = false
        end
      end
    end
    call(menu, "ClearAllPoints")
    if below then
      call(menu, "SetPoint", "TOPLEFT", face, "BOTTOMLEFT", 0, -T.space.xs)
    else
      call(menu, "SetPoint", "BOTTOMLEFT", face, "TOPLEFT", 0, T.space.xs)
    end
  end
  -- SetPropagateKeyboardInput is COMBAT-PROTECTED on this client (16001): in
  -- combat it raises ADDON_ACTION_BLOCKED even inside pcall, so a pcall is not a
  -- guard. Every site that touches the flag goes through here — creation,
  -- openMenu's re-arm, and the Escape handler's off-switch — so they cannot
  -- drift apart again. In combat nothing is set: the menu still opens, Escape
  -- still closes it, and the first open out of combat re-arms propagation.
  local function setPropagate(flag)
    setMenuPropagate(menu, flag)
  end
  local function openMenu()
    if type(menu) ~= "table" then return end
    if openDropdown ~= nil and openDropdown ~= handle then
      openDropdown:Close()
    end
    local options = type(opts.getOptions) == "function"
      and opts.getOptions() or {}
    local w = type(opts.width) == "number" and opts.width or 220
    -- Layout B (Whispers, Dec 28 2026): a row may be a DANGER row
    -- (entry.danger = true) — the quiet danger faces at rest, the dangerMuted
    -- wash and edge under the mouse, its label textPrimary — and a 1px
    -- cardLine @0.35 rule is drawn above it with T.space.xs above and below.
    -- WhisperMessenger parity Card 1 (Dec 28 2026) adds SECTIONS to the same
    -- widget (never a second menu widget):
    --   entry.section = true  — a rule above the row opens a new section; the
    --                           danger row's own rule is the same rule, drawn
    --                           once (a section's first row never doubles it).
    --   entry.disabled = true — the row is a disabled T.Button (the kit's
    --                           textMuted @ T.alpha.disabled face), and its
    --                           click does nothing (the menu stays open).
    --   opts.alignLeft = true — the row labels are left-aligned inside the
    --                           row (a context menu reads as a list of words;
    --                           the settings dropdowns keep their centred look).
    -- Rows are pooled per (kind, index): a danger row and a normal row carry
    -- different faces (two different T.Buttons), so a menu whose first open was
    -- a danger row (a held draft's "Discard draft") can later reuse that index
    -- for a normal row without inheriting the danger faces.
    local y = T.space.xs
    local ruleShown = false
    local used = {}
    local lastWasRule = false
    for k in pairs(rows) do rows[k] = nil end
    for i, entry in ipairs(options) do
      local isDanger = type(entry) == "table" and entry.danger == true
      local isDisabled = type(entry) == "table" and entry.disabled == true
      local wantsRule = type(entry) == "table"
        and (entry.section == true or isDanger == true) and i > 1
      if wantsRule and not lastWasRule then
        y = y + T.space.xs
        if type(ruleTex) ~= "table" and type(menu.CreateTexture) == "function" then
          ruleTex = T.Rule(menu, "cardLine", T.space.hair)
          if type(ruleTex) == "table" then call(ruleTex, "SetAlpha", 0.35) end
        end
        if type(ruleTex) == "table" then
          call(ruleTex, "ClearAllPoints")
          call(ruleTex, "SetPoint", "TOPLEFT", menu, "TOPLEFT", T.space.xs, -y)
          call(ruleTex, "SetPoint", "TOPRIGHT", menu, "TOPRIGHT", -T.space.xs, -y)
          call(ruleTex, "Show")
          ruleShown = true
        end
        y = y + T.space.hair + T.space.xs
        lastWasRule = true
      else
        lastWasRule = false
      end
      local rowKey = (isDanger and "d" or "n") .. tostring(i)
      local row = rowPool[rowKey]
      if type(row) ~= "table" then
        local rowOpts = {
          onClick = function(self)
            local e = self._entry
            if type(e) == "table" and e.disabled == true then return end
            closeMenu()
            if type(opts.onSelect) == "function" and type(e) == "table" then
              opts.onSelect(e)
            end
            handle:Refresh()
          end,
        }
        if isDanger then
          -- The danger faces as tokens (Theme.pack dangerWash / dangerEdge):
          -- transparent at rest (tabOff = black @0), the dangerMuted @0.14
          -- wash + @0.65 edge under the mouse, the word textPrimary both ways.
          rowOpts.bg = "tabOff"
          rowOpts.bgHover = "dangerWash"
          rowOpts.edge = "tabOff"
          rowOpts.edgeHover = "dangerEdge"
          rowOpts.textColor = "textPrimary"
          rowOpts.textHover = "textPrimary"
        end
        row = T.Button(menu, "", rowOpts)
        if type(row) == "table" then
          call(row, "SetHeight", T.space.lg)
          if opts.alignLeft == true and type(row._label) == "table" then
            call(row._label, "ClearAllPoints")
            call(row._label, "SetPoint", "LEFT", row, "LEFT", T.space.sm, 0)
            call(row._label, "SetJustifyH", "LEFT")
            call(row._label, "SetWordWrap", false)
          end
          rowPool[rowKey] = row
        end
      end
      if type(row) == "table" then
        used[rowKey] = true
        rows[i] = row
        call(row, "ClearAllPoints")
        call(row, "SetPoint", "TOPLEFT", menu, "TOPLEFT", T.space.xs, -y)
        call(row, "SetPoint", "TOPRIGHT", menu, "TOPRIGHT", -T.space.xs, -y)
        row._entry = entry
        local txt = (entry.current and "> " or "") .. tostring(entry.label or "")
        if entry.checked ~= nil then
          txt = (entry.checked and "[x] " or "[ ] ") .. txt
        end
        if type(row._label) == "table" then call(row._label, "SetText", txt) end
        call(row, "SetText", txt)
        if isDisabled then
          call(row, "Disable")
        else
          call(row, "Enable")
        end
        call(row, "Show")
        y = y + T.space.lg
      end
    end
    for key, row in pairs(rowPool) do
      if not used[key] and type(row) == "table" then call(row, "Hide") end
    end
    if type(ruleTex) == "table" and not ruleShown then call(ruleTex, "Hide") end
    call(menu, "SetSize", w, y + T.space.xs)
    placeMenu()
    -- Re-arm keyboard propagation on every show (Ara's review fix
    -- on S4-04/C07): Escape turns propagation off for its press and
    -- the creation-time set runs only once, so without this a menu
    -- closed by Escape would swallow every keystroke in all its
    -- later sessions — the defect this item exists to fix,
    -- returning through the side door. Out of combat only: the call
    -- is combat-protected, so an open in combat makes none.
    setPropagate(true)
    call(menu, "Show")
    if opts.closeOnOutsideClick == true then
      local c = ensureCatcher()
      if type(c) == "table" then call(c, "Show") end
    end
    isOpen = true
    openDropdown = handle
    setFaceActive(true)
  end
  local face
  if type(opts.face) == "table" then
    -- The caller's own button (Layout B: the 24x24 header control). The
    -- widget wires its click and its hide; the label is the caller's.
    face = opts.face
    if type(face.SetScript) == "function" then
      pcall(face.SetScript, face, "OnClick", function()
        if isOpen then closeMenu() else openMenu() end
      end)
    end
  elseif opts.cursor == true then
    -- A cursor-anchored menu has NO face button: an invisible 0x0 anchor
    -- frame keeps the widget's layering maths (the menu rides the face's level
    -- + 10) without drawing or catching anything. The menu opens only through
    -- handle:OpenAt.
    face = T.NewFrame("Frame", nil, parent)
    if type(face) == "table" then
      call(face, "SetSize", T.space.hair, T.space.hair)
      call(face, "SetPoint", "TOPLEFT", parent, "TOPLEFT", 0, 0)
      call(face, "Hide")
    end
  else
    face = T.Button(parent, "", {
      onClick = function()
        if isOpen then closeMenu() else openMenu() end
      end,
      onEnter = opts.onEnter,
      onLeave = opts.onLeave,
    })
  end
  if type(face) ~= "table" then return nil end
  menu = T.Panel(parent, { bg = "cardBg", edge = "cardLine" })
  if type(menu) == "table" then
    call(menu, "SetPoint", "TOPLEFT", face, "BOTTOMLEFT", 0, -T.space.xs)
    -- Layering is relative, never absolute: the window's levels derive
    -- from its own base, so a flat number can land under the rows the
    -- menu drops over. Ride a higher strata and the face's own level.
    call(menu, "SetFrameStrata", "FULLSCREEN_DIALOG")
    local faceLvl = 0
    if type(face.GetFrameLevel) == "function" then
      local okL, v = pcall(face.GetFrameLevel, face)
      if okL and type(v) == "number" then faceLvl = v end
    end
    call(menu, "SetFrameLevel", faceLvl + 10)
    call(menu, "SetClampedToScreen", true)
    -- However the menu goes away — row hidden, window closed — the
    -- widget's open state goes with it, so it never reappears "open".
    if type(menu.SetScript) == "function" then
      pcall(menu.SetScript, menu, "OnHide", function() closeMenu() end)
      -- Escape closes; every other key passes through to the game.
      -- Propagation is set here at creation and re-armed on every
      -- show in openMenu (audit S4-04 + Tinker C07): the old shape
      -- set it from inside OnKeyDown, after the keystroke that
      -- fired the handler had already been consumed — the first
      -- keypress with a menu open was always eaten — and nothing
      -- ever set it back to false. Now every key propagates from
      -- the start, and the handler intercepts only ESCAPE:
      -- propagation off for that press, then close (openMenu's
      -- re-arm restores it for the menu's next session). All three
      -- propagation calls — this one, openMenu's re-arm and the
      -- handler's off-switch — go through setPropagate, which makes
      -- none of them in combat (the shared fail-closed pkg.InCombat
      -- from the S4-01 batch; the call raises
      -- ADDON_ACTION_BLOCKED in combat even inside pcall). The menu
      -- still opens in combat and Escape still closes it.
      if type(menu.EnableKeyboard) == "function" then
        pcall(menu.EnableKeyboard, menu, true)
        setPropagate(true)
        pcall(menu.SetScript, menu, "OnKeyDown", function(_, key)
          if key == "ESCAPE" then
            setPropagate(false)
            closeMenu(true)
            scheduleRearm(menu)
          end
        end)
      end
    end
    call(menu, "Hide")
  end
  if type(face.SetScript) == "function" then
    -- The face may already carry its own OnHide (the header buttons reset
    -- their hover face there). Hiding the face still has to close the menu,
    -- so the widget's handler CHAINS the face's instead of replacing it —
    -- otherwise the button stays stuck in its hover face after a hide.
    local priorHide = nil
    if type(face.GetScript) == "function" then
      local okH, fn = pcall(face.GetScript, face, "OnHide")
      if okH and type(fn) == "function" then priorHide = fn end
    end
    pcall(face.SetScript, face, "OnHide", function(self)
      closeMenu()
      if type(priorHide) == "function" then
        pcall(priorHide, self)
      end
    end)
  end
  -- The caret is its own label riding the face's right edge, so the
  -- face's own text stays exactly the current choice's name. A caller-built
  -- face (Layout B's header control) carries its own glyph and gets none; a
  -- cursor menu has no face at all.
  if type(opts.face) ~= "table" and opts.cursor ~= true then
    local caret = T.Text(face, "body", "textMuted", "v")
    if type(caret) == "table" then
      call(caret, "SetPoint", "RIGHT", face, "RIGHT", -T.space.sm, 0)
    end
  end
  handle.button = face
  handle.menu = menu
  handle.rows = rows
  face._dropdown = handle
  function handle:Refresh()
    local txt = faceText()
    if type(face._label) == "table" then call(face._label, "SetText", txt) end
    call(face, "SetText", txt)
  end
  function handle:Close()
    closeMenu()
  end
  -- Cursor-anchored open (opts.cursor = true): the caller passes the point in
  -- UI units (T.CursorPosition()); a bare OpenAt() reads the mouse itself. The
  -- menu closes the same ways as every other dropdown — a row, Escape, a face
  -- hide, the outside click (opts.closeOnOutsideClick), handle:Close().
  function handle:OpenAt(x, y)
    if opts.cursor ~= true then return false end
    if type(x) ~= "number" or type(y) ~= "number" then
      x, y = T.CursorPosition()
    end
    if type(x) == "number" and type(y) == "number" then
      cursorAnchor.x, cursorAnchor.y = x, y
    end
    openMenu()
    return isOpen
  end
  function handle:IsOpen()
    return isOpen == true
  end
  handle:Refresh()
  return handle
end

--- ── The tooltip (audit Hark-A-05) ───────────────────────────────────────
--- The settings page wrote the same GameTooltip block eight times —
--- owner, title, one wrapped body line in the text colour, show; hide
--- on leave. T.Tooltip states it once: the anchor is ANCHOR_RIGHT and
--- the body wraps in the theme's text colour, as every one of the
--- eight copies had it. A missing body states the title alone.
function T.Tooltip(owner, title, body)
  local tip = rawget(_G, "GameTooltip")
  if type(tip) ~= "table" or type(owner) ~= "table" then return end
  if type(tip.SetOwner) == "function" then
    if not pcall(tip.SetOwner, tip, owner, "ANCHOR_RIGHT") then return end
  end
  if type(tip.SetText) == "function" then pcall(tip.SetText, tip, title or "") end
  if type(body) == "string" and body ~= "" and type(tip.AddLine) == "function" then
    local r, g, b = T.R("text")
    pcall(tip.AddLine, tip, body, r, g, b, true)
  end
  if type(tip.Show) == "function" then pcall(tip.Show, tip) end
end

--- Hide the shared tooltip (the OnLeave half of the same block).
function T.HideTooltip()
  local tip = rawget(_G, "GameTooltip")
  if type(tip) == "table" and type(tip.Hide) == "function" then
    pcall(tip.Hide, tip)
  end
end

--- ── The scroll list (audit Hark-A-18 / A-03, Bruce-V4) ──────────────────
--- One scrolling surface for the window's lists: a ScrollFrame, its child,
--- the wheel (stepped, clamped to a range the caller states from what it
--- actually painted — never the child's pooled height), and the cue the
--- lists never had: a slim track and thumb at the frame's right edge,
--- riding an overlay frame above the child so they stay put while
--- the child moves. The
--- thumb shows the viewport's share of the content and where in it the
--- reader sits; when everything fits, the cue hides. Callers keep their
--- own anchoring and range maths; the widget owns the mechanics and the
--- cue. Every client call is guarded — a surface that cannot be built
--- returns nil and the caller keeps its no-scroll fallback, the shape the
--- lists were originally built with.
function T.ScrollList(parent, opts)
  if type(parent) ~= "table" then return nil end
  opts = opts or {}
  local step = type(opts.step) == "number" and opts.step or T.space.lg
  local frame = T.NewFrame("ScrollFrame", nil, parent)
  if type(frame) ~= "table" then return nil end
  local child = T.NewFrame("Frame", nil, frame)
  if type(child) == "table" then
    if type(frame.SetScrollChild) == "function" then
      pcall(frame.SetScrollChild, frame, child)
    end
  else
    child = nil
  end
  local h = { frame = frame, child = child, max = 0 }
  -- The cue rides an overlay frame above the scroll child: textures on
  -- the ScrollFrame itself draw UNDER the child and its rows, so on a
  -- list of opaque cards the cue would never be seen (review, batch 5).
  local cue = T.NewFrame("Frame", nil, frame)
  if type(cue) == "table" then
    call(cue, "SetAllPoints", frame)
    local lvl = 0
    if type(frame.GetFrameLevel) == "function" then
      local okL, v = pcall(frame.GetFrameLevel, frame)
      if okL and type(v) == "number" then lvl = v end
    end
    call(cue, "SetFrameLevel", lvl + 5)
    h.cue = cue
  end
  local cueHost = type(cue) == "table" and cue or frame
  local track = T.Swatch(cueHost, "cardLine", T.size.scrollCueW, T.space.hair)
  local thumb = T.Swatch(cueHost, "textMuted", T.size.scrollCueW, T.space.hair)
  if type(track) == "table" then
    call(track, "SetPoint", "TOPRIGHT", cueHost, "TOPRIGHT", -T.space.xs, 0)
    call(track, "SetPoint", "BOTTOMRIGHT", cueHost, "BOTTOMRIGHT", -T.space.xs, 0)
  end
  local function viewH()
    if type(frame.GetHeight) == "function" then
      local ok, v = pcall(frame.GetHeight, frame)
      if ok and type(v) == "number" and v > 0 then return v end
    end
    return 0
  end
  function h:GetOffset()
    if type(frame.GetVerticalScroll) == "function" then
      local ok, v = pcall(frame.GetVerticalScroll, frame)
      if ok and type(v) == "number" then return v end
    end
    return 0
  end
  function h:Paint()
    local vh = viewH()
    if type(track) ~= "table" or type(thumb) ~= "table" then return end
    if h.max <= 0 or vh <= 0 then
      call(track, "Hide")
      call(thumb, "Hide")
      return
    end
    call(track, "Show")
    call(thumb, "Show")
    local th = (vh * vh) / (vh + h.max)
    if th < T.size.scrollThumbMin then th = T.size.scrollThumbMin end
    if th > vh then th = vh end
    local off = self:GetOffset()
    if off < 0 then off = 0 end
    if off > h.max then off = h.max end
    call(thumb, "SetHeight", th)
    call(thumb, "ClearAllPoints")
    call(thumb, "SetPoint", "TOPRIGHT", cueHost, "TOPRIGHT",
      -T.space.xs, -(off / h.max) * (vh - th))
  end
  function h:Sync()
    self:Paint()
  end
  function h:SetOffset(pos)
    pos = tonumber(pos) or 0
    if pos < 0 then pos = 0 end
    if pos > h.max then pos = h.max end
    if type(frame.SetVerticalScroll) == "function" then
      pcall(frame.SetVerticalScroll, frame, pos)
    end
    self:Paint()
    if type(opts.onScroll) == "function" then opts.onScroll(pos) end
    return pos
  end
  function h:SetRange(maxPos)
    h.max = math.max(0, tonumber(maxPos) or 0)
    if self:GetOffset() > self.max then
      self:SetOffset(self.max)
    else
      self:Paint()
    end
  end
  function h:SetContent(w2, h2)
    if type(child) == "table" then call(child, "SetSize", w2, h2) end
  end
  if type(frame.EnableMouseWheel) == "function"
    and type(frame.SetScript) == "function" then
    pcall(frame.EnableMouseWheel, frame, true)
    pcall(frame.SetScript, frame, "OnMouseWheel", function(_, delta)
      h:SetOffset(h:GetOffset() - (tonumber(delta) or 0) * step)
    end)
  end
  -- A list built before layout has no height yet; repaint the cue when
  -- the frame is sized, or it stays hidden until the first wheel turn.
  if type(frame.SetScript) == "function" then
    local prev = nil
    if type(frame.GetScript) == "function" then
      local okG, g = pcall(frame.GetScript, frame, "OnSizeChanged")
      if okG and type(g) == "function" then prev = g end
    end
    pcall(frame.SetScript, frame, "OnSizeChanged", function(...)
      if prev then pcall(prev, ...) end
      h:Paint()
    end)
  end
  h:Paint()
  return h
end
