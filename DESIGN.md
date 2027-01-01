---
version: alpha
name: MightiePack
description: Warm, dark, tonal UI craft for WoW Forever (build 71619) — tonal elevation instead of gold wireframes, a Carbon spacing scale, an 11px type floor, and a rule that anything reading as a word clears 4.5:1 in every state (the below-floor deltas are recorded, not hidden).
colors:
  # primary is the spec-required primary accent: the gold #DAB05D (craft `gold`),
  # reached in code as T.pack `tabUnder` / `navGroupText` / `cardLineHover`.
  primary: "#DAB05D"
  # Every other key is a T.pack token name, verbatim — the string a module hands to
  # T.R(name). #RRGGBBAA carries the token's own standing alpha where Theme.lua states one.
  # Dark surfaces — the window shell (flat pack chrome)
  windowBg: "#1B140EF7"
  sidebarBg: "#37281A"
  panel: "#161513"
  panelBg: "#161513D9"
  panelFill: "#161513E6"
  panelBand: "#523A22"
  panelDeep: "#0E0D0C"
  cardBg: "#161513"
  cardBgHover: "#201E1B"
  craftBand: "#161513"
  barCavity: "#0B0806"
  pillText: "#0E0D0C"
  offSpecPillBg: "#0E0D0CEB"
  # Whispers tonal set — the exemplar of tonal elevation
  bubbleIn: "#1C1A18"
  bubbleOut: "#23171C"
  bubbleWashIn: "#1C1A1833"
  bubbleWashOut: "#23171C52"
  bubbleWashFailed: "#C9585847"
  rowHover: "#1E1B1A"
  rowSelected: "#241D1B"
  toastCard: "#191716F5"
  sendIdle: "#181615"
  # Text tiers
  textPrimary: "#EDE8E1"
  textSecondary: "#9E978E"
  textMeta: "#847D73"
  textTime: "#847D7373"
  hearthCream: "#F8E7BF"
  navActiveText: "#F8E7BF"
  navGroupText: "#DAB05D"
  navIdleText: "#EDE3CB"
  ledgerText: "#EDE3CB"
  ledgerMuted: "#B3A487"
  ledgerDim: "#877A63"
  # Hairlines and edges
  hairline: "#332E25D9"
  sectionRule: "#332E258C"
  cardLine: "#7A6233"
  cardLineHover: "#DAB05D"
  panelBorder: "#332E25E6"
  ledgerLine: "#FFFFFF13"
  ledgerLine2: "#FFFFFF1F"
  # Semantic states and verdict words
  statusGreen: "#68B878"
  dangerMuted: "#C95858"
  dangerWash: "#C9585824"
  dangerEdge: "#C95858A6"
  ledgerUpgrade: "#22C55E"
  ledgerTradeoff: "#F59E0B"
  ledgerNoUpgrade: "#9A8C74"
  ledgerBlocked: "#808080"
  ledgerRefused: "#7B4535"
  # Ledger surfaces — the ruled sheet (V1 · Ledger)
  ledgerBg: "#171310"
  ledgerBand: "#1E1913"
  ledgerSurface: "#262019"
  ledgerRaised: "#322A1F"
  # Module accents
  whisperRose: "#D96B8A"
  # Whispers standalone shell tokens (v3 polish pass)
  bgCanvas: "#16120FFC"
  bgSidebar: "#1D1713FC"
  bgHeader: "#221B16FC"
  tabActiveFill: "#2E241A"
  bgBubbleIn: "#28201B"
  bgBubbleOut: "#3B242D"
  bgInput: "#120E0C"
  bgToast: "#161210F0"
  borderFrame: "#A8844A"
  borderSubtle: "#4E3E30"
  borderFocus: "#C8A45D"
  borderBubbleOut: "#8C586A"
  goldActive: "#D4AF5A"
  goldEyebrow: "#A88A52"
  whisperTextPrimary: "#EDE4D5"
  whisperTextSecondary: "#9E9080"
  whisperTextMuted: "#857868"
  statusOnline: "#4ADE80"
  statusSeen: "#6BAF7B"
  rowSelectedGrad: "#D4AF5A4D"
  orbBg: "#161210"
  goldDim: "#7A6233"
  tabUnder: "#DAB05D"
  tabGlow: "#DAB05D3D"
  brassEdge: "#A67F3C"
  crimsonBg: "#612018"
  crimsonBgHover: "#7C2A20"
  offSpecUp: "#73C7FF"
  offSpecTrade: "#A6C2E0"
  xpSegment: "#DAB05DE6"
  xpSegmentMark: "#F6D17A"
  dotExpireBorder: "#F59E0B"
  # Navigation plates and status dots
  tabOff: "#00000000"
  tabHover: "#523A228C"
  tabActive: "#1B140EEB"
  dotOff: "#6B655B"
  dotMissing: "#EF4444"
  dotWaiting: "#F59E0B"
  dotEmpty: "#A39C8E"
  dotScored: "#7A6233"
  dotVerdict: "#22C55E"
  # Calm UI combat plates — owned by `Modules/CalmUI`
  plateNormal: "#9E473F"
  plateNormalDark: "#7D332C"
  plateNeutral: "#F2D10D"
  plateCaster: "#3898FF"
  plateCasterDark: "#246BB8"
  plateCasterEdge: "#6EC1FF"
  plateEliteEdge: "#DAB05D"
  plateAggro: "#EF4444"
  plateAggroPulse: "#FCA5A5"
  plateKickGlow: "#F6D17A"
  plateKickPulse: "#FFF3C4"
  plateCastBar: "#D97706"
  plateCastBarBright: "#FBBF24"
  # The body's own palette (StatForge.Colors, read live through T.Brand()).
  brand:
    accent: "#DAB05D"
    accentDim: "#7A6233"
    bg: "#0E0D0C"
    surface: "#161513"
    surfaceHover: "#201E1B"
    border: "#332E25"
    text: "#EAE5DA"
    textMuted: "#A39C8E"
    textDim: "#6B655B"
    success: "#22C55E"
    warning: "#F59E0B"
    danger: "#EF4444"
    white: "#FFFFFF"
    black: "#000000"
  # Derived washes: token@alpha painted over a stated base, pre-blended to an opaque
  # sRGB hex so a machine can compute contrast. Never repaint them at a new alpha.
  wash:
    tabHover55WindowBg: "#392919"
    goldDim15WindowBg: "#292014"
    goldDim24WindowBg: "#322717"
    whisperRose08WindowBg: "#2C1C1A"
    dangerWashCardBg: "#2F1E1D"
    dangerMuted14WindowBg: "#331E18"
    dangerMuted14RowPlate: "#4D2F22"
    dangerMuted14Toast: "#32201F"
    dangerMuted28BubbleOut: "#51292D"
typography:
  heading:
    fontFamily: GameFontNormal
    fontSize: 13px
    fontWeight: 400
  body:
    fontFamily: GameFontNormal
    fontSize: 12px
    fontWeight: 400
  label:
    fontFamily: GameFontNormalSmall
    fontSize: 11px
    fontWeight: 400
  input:
    fontFamily: ChatFontNormal
    fontSize: 13px
    fontWeight: 400
  serif-heading:
    fontFamily: EB Garamond SemiBold
    fontSize: 16px
    fontWeight: 400
  ledger-name:
    fontFamily: GameFontNormal
    fontSize: 15px
    fontWeight: 400
  ledger-reason:
    fontFamily: GameFontNormalSmall
    fontSize: 12px
    fontWeight: 400
  ledger-pill:
    fontFamily: GameFontNormal
    fontSize: 11px
    fontWeight: 400
rounded:
  none: 0px
  bubble: 8px
  panel: 24px
spacing:
  hairline: 1px
  s2: 2px
  s4: 4px
  s8: 8px
  s12: 12px
  s16: 16px
  s24: 24px
  s32: 32px
components:
  # ── Buttons — the constructors and their states ───────────────────────────
  button-primary:
    backgroundColor: "{colors.bubbleOut}"
    textColor: "{colors.hearthCream}"
    typography: "{typography.label}"
    rounded: "{rounded.none}"
    height: 32px
    width: 56px
  button-primary-hover:
    backgroundColor: "{colors.wash.goldDim24WindowBg}"
    textColor: "{colors.hearthCream}"
    height: 32px
    width: 56px
  button-primary-crimson:
    backgroundColor: "{colors.crimsonBg}"
    textColor: "{colors.hearthCream}"
    typography: "{typography.body}"
    rounded: "{rounded.none}"
    height: 24px
  button-primary-crimson-hover:
    backgroundColor: "{colors.crimsonBgHover}"
    textColor: "{colors.hearthCream}"
    height: 24px
  button-secondary:
    backgroundColor: "{colors.cardBg}"
    textColor: "{colors.brand.text}"
    typography: "{typography.body}"
    rounded: "{rounded.none}"
    height: 24px
  button-secondary-hover:
    backgroundColor: "{colors.cardBgHover}"
    textColor: "{colors.brand.accent}"
    height: 24px
  button-disabled:
    backgroundColor: "{colors.panel}"
    textColor: "{colors.brand.textMuted}"
    typography: "{typography.body}"
    height: 24px
  button-ghost:
    backgroundColor: "{colors.windowBg}"
    textColor: "{colors.textSecondary}"
    typography: "{typography.label}"
    rounded: "{rounded.none}"
    height: 24px
    width: 40px
  button-ghost-hover:
    backgroundColor: "{colors.wash.tabHover55WindowBg}"
    textColor: "{colors.textPrimary}"
    height: 24px
    width: 40px
  button-pin-active:
    backgroundColor: "{colors.wash.goldDim15WindowBg}"
    textColor: "{colors.textPrimary}"
    typography: "{typography.label}"
    height: 24px
    width: 40px
  button-pin-active-hover:
    backgroundColor: "{colors.wash.goldDim24WindowBg}"
    textColor: "{colors.textPrimary}"
    height: 24px
    width: 40px
  button-danger-hover:
    backgroundColor: "{colors.wash.dangerMuted14WindowBg}"
    textColor: "{colors.textPrimary}"
    typography: "{typography.label}"
    height: 24px
    width: 32px
  button-danger-hover-toast:
    backgroundColor: "{colors.wash.dangerMuted14Toast}"
    textColor: "{colors.textPrimary}"
    typography: "{typography.label}"
    height: 18px
    width: 18px
  button-close:
    backgroundColor: "{colors.cardBg}"
    textColor: "{colors.brand.text}"
    typography: "{typography.label}"
    rounded: "{rounded.none}"
    height: 24px
    width: 24px
  button-close-hover:
    backgroundColor: "{colors.wash.dangerMuted14WindowBg}"
    textColor: "{colors.textPrimary}"
    height: 24px
    width: 24px
  menu-danger-row:
    backgroundColor: "{colors.cardBg}"
    textColor: "{colors.textPrimary}"
    typography: "{typography.label}"
    height: 24px
    width: 160px
  menu-danger-row-hover:
    backgroundColor: "{colors.wash.dangerWashCardBg}"
    textColor: "{colors.textPrimary}"
    height: 24px
    width: 160px
  rail-search-pencil:
    backgroundColor: "{colors.windowBg}"
    textColor: "{colors.textSecondary}"
    typography: "{typography.label}"
    rounded: "{rounded.none}"
    size: 24px
  rail-search-pencil-hover:
    backgroundColor: "{colors.wash.tabHover55WindowBg}"
    textColor: "{colors.textPrimary}"
    size: 24px
  button-send:
    backgroundColor: "{colors.cardBg}"
    textColor: "{colors.brand.text}"
    typography: "{typography.label}"
    rounded: "{rounded.none}"
    height: 32px
    width: 56px
  button-send-ready:
    backgroundColor: "{colors.bubbleOut}"
    textColor: "{colors.hearthCream}"
    typography: "{typography.label}"
    height: 32px
    width: 56px
  button-send-hover:
    backgroundColor: "{colors.wash.goldDim24WindowBg}"
    textColor: "{colors.hearthCream}"
    typography: "{typography.label}"
    height: 32px
    width: 56px
  # ── Window chrome ────────────────────────────────────────────────────────
  window-field:
    backgroundColor: "{colors.windowBg}"
    rounded: "{rounded.none}"
  window-sidebar:
    backgroundColor: "{colors.sidebarBg}"
  chrome-panel:
    backgroundColor: "{colors.panel}"
  settings-card:
    backgroundColor: "{colors.panelBg}"
    textColor: "{colors.brand.text}"
  transcript-well:
    backgroundColor: "{colors.panelDeep}"
  window-title:
    backgroundColor: "{colors.panel}"
    textColor: "{colors.brand.accent}"
    typography: "{typography.heading}"
  serif-page-title:
    backgroundColor: "{colors.panel}"
    textColor: "{colors.hearthCream}"
    typography: "{typography.serif-heading}"
  panel-edge:
    backgroundColor: "{colors.hairline}"
    height: 1px
  panel-border:
    backgroundColor: "{colors.panelBorder}"
    height: 1px
  section-rule:
    backgroundColor: "{colors.sectionRule}"
    height: 1px
  hairline-rule:
    backgroundColor: "{colors.cardLine}"
    height: 1px
  nav-entry:
    backgroundColor: "{colors.sidebarBg}"
    textColor: "{colors.navIdleText}"
    typography: "{typography.body}"
    height: 32px
  nav-entry-rest-plate:
    backgroundColor: "{colors.tabOff}"
    height: 32px
  nav-entry-hover:
    backgroundColor: "{colors.tabHover}"
    textColor: "{colors.navIdleText}"
    height: 32px
  nav-entry-active:
    backgroundColor: "{colors.tabActive}"
    textColor: "{colors.navActiveText}"
    typography: "{typography.heading}"
    height: 32px
  nav-group-header:
    backgroundColor: "{colors.sidebarBg}"
    textColor: "{colors.navGroupText}"
    typography: "{typography.label}"
  nav-active-glow:
    backgroundColor: "{colors.tabGlow}"
  nav-accent-bar:
    backgroundColor: "{colors.tabUnder}"
    height: 2px
  filigree-trim:
    backgroundColor: "{colors.brassEdge}"
  # ── Whispers: rail, bubbles, inputs, toast, medallion ────────────────────
  rail-row:
    backgroundColor: "{colors.windowBg}"
    textColor: "{colors.textSecondary}"
    height: 48px
    padding: "8px 12px"
  rail-row-hover:
    backgroundColor: "{colors.wash.tabHover55WindowBg}"
    textColor: "{colors.textSecondary}"
    height: 48px
  rail-row-selected:
    backgroundColor: "{colors.wash.goldDim15WindowBg}"
    textColor: "{colors.textSecondary}"
    height: 48px
  rail-row-unread:
    backgroundColor: "{colors.wash.whisperRose08WindowBg}"
    textColor: "{colors.textSecondary}"
    height: 48px
  rail-selected-bar:
    backgroundColor: "{colors.tabUnder}"
    width: 2px
    height: 48px
  rail-unread-pill:
    backgroundColor: "{colors.whisperRose}"
    textColor: "{colors.panelDeep}"
    typography: "{typography.label}"
    rounded: "{rounded.none}"
    height: 16px
    width: 16px
  rail-split-rule:
    backgroundColor: "{colors.cardLine}"
    height: 1px
  bubble-in:
    backgroundColor: "{colors.bubbleIn}"
    textColor: "{colors.textPrimary}"
    typography: "{typography.body}"
    rounded: "{rounded.bubble}"
    padding: "8px 12px"
  bubble-out:
    backgroundColor: "{colors.bubbleOut}"
    textColor: "{colors.textPrimary}"
    typography: "{typography.body}"
    rounded: "{rounded.bubble}"
    padding: "8px 12px"
  bubble-failed:
    backgroundColor: "{colors.bubbleOut}"
    textColor: "{colors.textPrimary}"
    typography: "{typography.body}"
    rounded: "{rounded.bubble}"
    padding: "8px 12px"
  bubble-class-in:
    backgroundColor: "{colors.bubbleWashIn}"
    textColor: "{colors.textPrimary}"
    typography: "{typography.body}"
    rounded: "{rounded.bubble}"
    padding: "8px 12px"
  bubble-class-out:
    backgroundColor: "{colors.bubbleWashOut}"
    textColor: "{colors.textPrimary}"
    typography: "{typography.body}"
    rounded: "{rounded.bubble}"
    padding: "8px 12px"
  bubble-class-failed:
    backgroundColor: "{colors.wash.dangerMuted28BubbleOut}"
    textColor: "{colors.textPrimary}"
    typography: "{typography.body}"
    rounded: "{rounded.bubble}"
    padding: "8px 12px"
  seen-line:
    backgroundColor: "{colors.panelDeep}"
    textColor: "{colors.statusGreen}"
    typography: "{typography.label}"
  bubble-sender-out:
    backgroundColor: "{colors.panelDeep}"
    textColor: "{colors.textSecondary}"
    typography: "{typography.label}"
  bubble-meta:
    backgroundColor: "{colors.panelDeep}"
    textColor: "{colors.textMeta}"
    typography: "{typography.label}"
  group-time:
    backgroundColor: "{colors.panelDeep}"
    textColor: "{colors.textTime}"
    typography: "{typography.label}"
  composer-box:
    backgroundColor: "{colors.panelDeep}"
    textColor: "{colors.brand.white}"
    typography: "{typography.input}"
    height: 32px
  composer-placeholder:
    backgroundColor: "{colors.panelDeep}"
    textColor: "{colors.textMeta}"
    typography: "{typography.label}"
  toast-card:
    backgroundColor: "{colors.toastCard}"
    textColor: "{colors.textSecondary}"
    typography: "{typography.label}"
    rounded: "{rounded.none}"
    height: 48px
    width: 280px
  toast-sender:
    backgroundColor: "{colors.toastCard}"
    textColor: "{colors.whisperRose}"
    typography: "{typography.body}"
  toast-avatar:
    backgroundColor: "{colors.panelDeep}"
    textColor: "{colors.textPrimary}"
    typography: "{typography.label}"
    height: 24px
    width: 24px
  toast-bar:
    backgroundColor: "{colors.whisperRose}"
    width: 2px
    height: 48px
  floating-medallion:
    backgroundColor: "{colors.panelDeep}"
    textColor: "{colors.textPrimary}"
    size: 40px
  floating-badge:
    backgroundColor: "{colors.whisperRose}"
    textColor: "{colors.panelDeep}"
    typography: "{typography.label}"
    height: 16px
    width: 16px
  # ── Forager, ledger, XP overlay ──────────────────────────────────────────
  forager-list-panel:
    backgroundColor: "{colors.panelFill}"
  forager-answer-band:
    backgroundColor: "{colors.panelBand}"
    textColor: "{colors.textPrimary}"
    typography: "{typography.heading}"
  ledger-summary-band:
    backgroundColor: "{colors.craftBand}"
    textColor: "{colors.ledgerText}"
  ledger-row:
    backgroundColor: "{colors.ledgerBg}"
    textColor: "{colors.ledgerText}"
  ledger-row-surface:
    backgroundColor: "{colors.ledgerSurface}"
    textColor: "{colors.ledgerText}"
  ledger-row-raised:
    backgroundColor: "{colors.ledgerRaised}"
    textColor: "{colors.ledgerText}"
  ledger-band:
    backgroundColor: "{colors.ledgerBand}"
    textColor: "{colors.ledgerMuted}"
  ledger-rule:
    backgroundColor: "{colors.ledgerLine}"
    height: 1px
  ledger-rule-section:
    backgroundColor: "{colors.ledgerLine2}"
    height: 1px
  ledger-name:
    backgroundColor: "{colors.ledgerBg}"
    textColor: "{colors.ledgerText}"
    typography: "{typography.ledger-name}"
  ledger-reason:
    backgroundColor: "{colors.ledgerBg}"
    textColor: "{colors.ledgerMuted}"
    typography: "{typography.ledger-reason}"
  ledger-verdict-upgrade:
    backgroundColor: "{colors.ledgerBg}"
    textColor: "{colors.ledgerUpgrade}"
  ledger-verdict-tradeoff:
    backgroundColor: "{colors.ledgerBg}"
    textColor: "{colors.ledgerTradeoff}"
  ledger-verdict-noupgrade:
    backgroundColor: "{colors.ledgerBg}"
    textColor: "{colors.ledgerNoUpgrade}"
  ledger-verdict-blocked:
    backgroundColor: "{colors.ledgerBg}"
    textColor: "{colors.ledgerBlocked}"
  ledger-pill-upgrade:
    backgroundColor: "{colors.ledgerUpgrade}"
    textColor: "{colors.pillText}"
    typography: "{typography.ledger-pill}"
    height: 16px
  ledger-pill-tradeoff:
    backgroundColor: "{colors.ledgerTradeoff}"
    textColor: "{colors.pillText}"
    typography: "{typography.ledger-pill}"
    height: 16px
  ledger-pill-blocked:
    backgroundColor: "{colors.ledgerBlocked}"
    textColor: "{colors.pillText}"
    typography: "{typography.ledger-pill}"
    height: 16px
  ledger-pill-noupgrade:
    backgroundColor: "{colors.ledgerNoUpgrade}"
    textColor: "{colors.pillText}"
    typography: "{typography.ledger-pill}"
    height: 16px
  ledger-pill-refused:
    backgroundColor: "{colors.ledgerRefused}"
    height: 16px
  verdict-upgrade-line:
    backgroundColor: "{colors.panel}"
    textColor: "{colors.brand.success}"
    typography: "{typography.label}"
  verdict-tradeoff-line:
    backgroundColor: "{colors.panel}"
    textColor: "{colors.brand.warning}"
    typography: "{typography.label}"
  verdict-danger-word:
    backgroundColor: "{colors.panel}"
    textColor: "{colors.brand.danger}"
    typography: "{typography.label}"
  offspec-upgrade-pill:
    backgroundColor: "{colors.offSpecPillBg}"
    textColor: "{colors.offSpecUp}"
    typography: "{typography.label}"
  offspec-tradeoff-pill:
    backgroundColor: "{colors.offSpecPillBg}"
    textColor: "{colors.offSpecTrade}"
    typography: "{typography.label}"
  progress-bar-cavity:
    backgroundColor: "{colors.barCavity}"
  xp-overlay-segment:
    backgroundColor: "{colors.xpSegment}"
  xp-overlay-cap:
    backgroundColor: "{colors.xpSegmentMark}"
  # ── Calm UI combat nameplates (Modules/CalmUI) ───────────────────────────
  calm-plate-melee:
    backgroundColor: "{colors.plateNormal}"
  calm-plate-melee-shadow:
    backgroundColor: "{colors.plateNormalDark}"
  calm-plate-neutral:
    backgroundColor: "{colors.plateNeutral}"
  calm-plate-caster:
    backgroundColor: "{colors.plateCaster}"
  calm-plate-caster-shadow:
    backgroundColor: "{colors.plateCasterDark}"
  calm-plate-caster-edge:
    backgroundColor: "{colors.plateCasterEdge}"
  calm-plate-elite-edge:
    backgroundColor: "{colors.plateEliteEdge}"
  calm-plate-aggro:
    backgroundColor: "{colors.plateAggro}"
  calm-plate-aggro-pulse:
    backgroundColor: "{colors.plateAggroPulse}"
  calm-plate-kick-glow:
    backgroundColor: "{colors.plateKickGlow}"
  calm-plate-kick-pulse:
    backgroundColor: "{colors.plateKickPulse}"
  calm-cast-bar:
    backgroundColor: "{colors.plateCastBar}"
  calm-cast-bar-bright:
    backgroundColor: "{colors.plateCastBarBright}"
  calm-dot-expire-border:
    backgroundColor: "{colors.dotExpireBorder}"
  # ── Surface status dots (Window.Status) ──────────────────────────────────
  status-dot-off:
    backgroundColor: "{colors.dotOff}"
  status-dot-missing:
    backgroundColor: "{colors.dotMissing}"
  status-dot-waiting:
    backgroundColor: "{colors.dotWaiting}"
  status-dot-empty:
    backgroundColor: "{colors.dotEmpty}"
  status-dot-scored:
    backgroundColor: "{colors.dotScored}"
  status-dot-verdict:
    backgroundColor: "{colors.dotVerdict}"
---

# MightiePack — Design Specification

## Overview

MightiePack's windows are drawn by the game client's own Lua Frame API on WoW
Forever (build 71619). There is no CSS, no flexbox, no border-radius and no
shadow blur: every surface is a frame, a flat colour fill or a texture, and the
pack's visual identity is carried by **tone** — a stepped ladder of warm
near-blacks — plus a named spacing scale, an explicit type size per surface, and
one accent per module. Gold/amber wireframes around every nested frame were the
old look and are banned below.

**The one unit.** 1 design `px` = 1 WoW UI unit (one screen pixel at the
client's UI scale). A `13px` title is `SetFont(path, 13, flags)`; a `12px` gap is
`12` in a `SetPoint` offset. Nothing in this file is a CSS length, and nothing
may be converted to `em`/`rem`.

**Source of truth.** The values here were extracted from `MightiePack/Theme.lua`
at commit `bcadd30` (main, after PR #461 merged Layout B + Amendment A1 at
`da7a712`; PR #462 and PR #463 merged after it and left Theme.lua unchanged) and
re-verified by script: all **87** `T.pack` entries, `T.craftPalette`,
`T.ledgerPalette` and `T.Brand()` = `StatForge.Colors`. Theme.lua wins if the two
ever disagree — a stale number in this file is a bug in this file.

**Token layers.** Three layers, in this order:

| Layer | Lives in | What it is |
|---|---|---|
| Token | `T.pack[name]` | The only string module code may hand to `T.R(name)` / `T.Fill` / `T.Panel` / `T.Text` / `T.Rule` / `T.Swatch`. |
| Value | `T.craftPalette` · `T.ledgerPalette` · `T.Brand()` | Absolute 0–1 float triples. A `T.pack` token names one of these (plus an alpha where stated). |
| YAML (this file) | front matter `colors:` | Hex derived from those floats (`round(v × 255)`). Every flat key is a `T.pack` token name, verbatim. |

- **A `T.craftPalette` name is not a token.** `gold`, `goldBright`, `wood`, `woodDeep`,
  `leather`, `brass`, `crimson`, `crimsonHover`, `panelRaised`, `skyBlue`, `slateBlue`
  exist only as values. Handing `T.Fill` / `T.R` the bare name resolves through
  `T.Dim` to the **white fallback** — the `panelDeep` defect, which painted whole
  surfaces white on the live client while the headless suite stayed green.
  Register the token in `T.pack`; never pass a craft name.
- **No colour literal in module code** — not `SetColorTexture(r, g, b)`, not a
  local table, not `SetTextColor(r, g, b)`. Every colour is a `T.pack` token read
  through `T.R(name[, alpha])`. `tests/theme_tokens_spec.lua` (W16) fails on a
  literal, and pins that every token a module hands the theme resolves to a real
  colour.
- **Alpha is a call-site argument.** `T.R("goldDim", 0.15)` is the gold-brown at
  15% (the active Pin wash); a token's own `alpha` in `T.pack` is its default when
  the caller passes none. The `#RRGGBBAA` hex in the YAML front matter carries
  that standing alpha.
- **Derived washes.** `colors.wash.*` in the front matter are not palette entries:
  they are `token @ alpha` pre-blended over a named base into an opaque sRGB hex
  so a machine (and the linter) can compute WCAG contrast. Module code never
  paints a wash by name — it paints the token at its alpha (`T.Fill(f, "goldDim",
  { alpha = 0.15 })`). Never re-alpha a wash.

**Craft rules.** This file is the token half of the pack's UI craft rules; the
rule half lives in the vault at
`C:\Users\Player\Documents\Agent's Vault\skills\wow-ui-craft\SKILL.md` (tonal
elevation, Carbon spacing, four button constructors, message/list polish, the
five WoW Forever ergonomics states, the ban list), with the definition of done in
that skill's **Verification** section (no separate DoD file sits beside it
today). Read both before writing UI code.

**Status.** Draft for owner review. Docs-only: no addon code changes with this
file; the rules bind new and changed UI once Jeremy approves it.

## Colors

Every token below is a `T.pack` entry. The `Hex` column is `round(v × 255)` from
the Lua floats in the same row; `α` is the token's standing alpha (pass no alpha
to `T.R` and you get this one). Tokens are listed by role, and each row names the
surface that owns it.

### Dark surfaces — the window shell

| Token | Hex | Lua floats (r, g, b) | α | Role |
|---|---|---|---|---|
| `windowBg` | `#1B140E` | 0.106, 0.078, 0.055 | 0.97 | The window field under everything else — craft `woodDeep` at 0.97; since Amendment A1 also the Whispers shell (header, contacts rail, composer footer). |
| `sidebarBg` | `#37281A` | 0.216, 0.157, 0.102 | 1 | The sidebar column — craft `wood`. |
| `panel` | `#161513` | 0.086, 0.082, 0.075 | 1 | Flat pack chrome — `T.Button` faces, cards, the "..." thread menu field (craft `panel`). |
| `panelBg` | `#161513` | 0.086, 0.082, 0.075 | 0.85 | Pack Settings card surface (craft `panel` @0.85). |
| `panelFill` | `#161513` | 0.086, 0.082, 0.075 | 0.9 | Forager list-panel fill (brand `surface` @0.90). |
| `panelBand` | `#523A22` | 0.322, 0.227, 0.133 | 1 | Forager answer-panel header band (craft `leather`). |
| `panelDeep` | `#0E0D0C` | 0.055, 0.052, 0.047 | 1 | The deep sheet: transcript well, search box, composer box, floating-icon face. |
| `cardBg` | `#161513` | 0.086, 0.082, 0.075 | 1 | Card surface — the `T.Button` base fill (craft `panel`). |
| `cardBgHover` | `#201E1B` | 0.125, 0.118, 0.106 | 1 | Card hover surface (craft `panelRaised`). |
| `craftBand` | `#161513` | 0.086, 0.082, 0.075 | 1 | Summary band on the ledger tabs (craft `panel`). |
| `barCavity` | `#0B0806` | 0.043, 0.031, 0.024 | 1 | Sunken progress-bar cavity (craft `barCavity`). |
| `pillText` | `#0E0D0C` | 0.055, 0.052, 0.047 | 1 | The word on a coloured pill — craft `panelDeep` used as TEXT. |
| `offSpecPillBg` | `#0E0D0C` | 0.055, 0.052, 0.047 | 0.92 | OS+ / OS? pill backdrop (`panelDeep` @0.92). |

The Whispers window is the reference build of the tonal shell. Since Amendment A1
(PR #461, `da7a712`) its shell — header 32px, contacts rail (the drawer), composer
footer, and the bottom tab band (32px, in the column only, under the composer and
flush to the window's bottom edge; Card 4 Q6) — is the pack's own warm panel brown
`windowBg` around a `panelDeep`
transcript well, with 1px `cardLine` hairlines at every seam and `panel` /
`cardBg` on its buttons and the "..." thread menu. The pack window proper is the
same shell at 960 × 640: `windowBg` field + `sidebarBg` sidebar, `panel` content
with `panelBg` cards.

### Whispers tonal set — the exemplar of tonal elevation

| Token | Hex | Lua floats (r, g, b) | α | Role |
|---|---|---|---|---|
| `bubbleIn` | `#1C1A18` | 0.11, 0.102, 0.094 | 1 | Incoming chat bubble — the dark base the sender's class is washed over, and the neutral fill when no class is known. |
| `bubbleOut` | `#23171C` | 0.137, 0.09, 0.11 | 1 | Outgoing chat bubble base (your own class washes over it) / quiet-primary fill. |
| `bubbleWashIn` | `#1C1A18` | 0.11, 0.102, 0.094 | 0.20 | Incoming-bubble wash: the sender's class colour at **0.20** over `bubbleIn` (composed by `T.ClassWash`). |
| `bubbleWashOut` | `#23171C` | 0.137, 0.09, 0.11 | 0.32 | Outgoing-bubble wash: the player's own class at **0.32** over `bubbleOut` — the deeper of the two. |
| `bubbleWashFailed` | `#C95858` | 0.788, 0.345, 0.345 | 0.28 | Failed-line wash: `dangerMuted` at **0.28** over the direction's base (`T.Wash`) — tinted, never stroked. |
| `rowHover` | `#1E1B1A` | 0.118, 0.106, 0.102 | 1 | Registered tonal token — retired from the Whispers rail row at Amendment A1 (hover is the `tabHover` leather plate @0.55); no current caller. |
| `rowSelected` | `#241D1B` | 0.141, 0.114, 0.106 | 1 | Registered tonal token — retired from the Whispers rail row at Amendment A1 (selected is the `goldDim` @0.15 wash + the 2px `tabUnder` tick); no current caller. |
| `toastCard` | `#191716` | 0.098, 0.09, 0.086 | 0.96 | Toast card fill — the token carries its own 0.96 alpha. |
| `sendIdle` | `#181615` | 0.094, 0.086, 0.082 | 1 | Registered — retired as the Send idle face at Amendment A1 (the Send now rests on `cardBg`); no current caller. |

Six steps, close in value on purpose: the messenger separates its surfaces by
tone, not by borders. `bubbleOut` is the only one with a warm cast (0.137, 0.090,
0.110) — the outgoing side is never identical to the incoming side even in
silhouette.

Since Whispers polish #2 (PR #460) the two bubble bases are only the **start** of
a bubble fill: each bubble is its speaker's class colour washed over the base at
the direction's own alpha (`bubbleWashIn` 0.20 over `bubbleIn` incoming,
`bubbleWashOut` 0.32 over `bubbleOut` outgoing), composed at paint time by
`T.ClassWash(washToken, classToken)` so no per-class colour is ever stated in the
doc or in a call site. The three wash tokens carry the base's own floats plus
their wash strength; with no class known (a Battle.net thread, a legacy record, a
token the client's `RAID_CLASS_COLORS` does not name) the base fill is painted
untouched — never a guessed class. A failed line takes `bubbleWashFailed`
(`dangerMuted` @0.28) over the same base instead. The rose is no longer the
outgoing tint: `whisperRose` stays on the rail's unread wash / bar / pill, the
floating icon, the toast and the focus ring.

Amendment A1 (PR #461, `da7a712`) moved the messenger's shell off neutral `panel`
onto the pack's warm `windowBg` and its rail-row states onto the pack's own
language: hover is the nav's leather plate (`tabHover` @0.55), selected is the
warm `goldDim` @0.15 wash + the 2px `tabUnder` gold tick, unread stays the
`whisperRose` @0.08 wash — all over `windowBg` now, so the contrast rows below
are re-run on that base. `rowHover`, `rowSelected` and `sendIdle` remain `T.pack`
tokens but no longer have a Whispers caller.

### Text tiers

| Token | Hex | Lua floats (r, g, b) | α | Role |
|---|---|---|---|---|
| `textPrimary` | `#EDE8E1` | 0.929, 0.91, 0.882 | 1 | Bubble body, button labels, front glyph of the icon. |
| `textSecondary` | `#9E978E` | 0.62, 0.592, 0.557 | 1 | Ghost labels, rail preview and clock, "You", toast preview. |
| `textMeta` | `#847D73` | 0.518, 0.49, 0.451 | 1 | Placeholders, system lines, the empty-state line, the new-target hint — **panelDeep only** (see below). |
| `textTime` | `#847D73` | 0.518, 0.49, 0.451 | 0.45 | The burst's group clock — `textMeta` at 45%, on the transcript well only. Measured 1.87:1: a recorded below-floor delta. |
| `hearthCream` | `#F8E7BF` | 0.973, 0.906, 0.749 | 1 | Candlelit cream: the active nav entry, crimson-button labels. |
| `navActiveText` | `#F8E7BF` | 0.973, 0.906, 0.749 | 1 | The current nav entry's word (craft `hearthCream`). |
| `navGroupText` | `#DAB05D` | 0.855, 0.69, 0.365 | 1 | Sidebar group headers (craft `gold`). |
| `navIdleText` | `#EDE3CB` | 0.929, 0.89, 0.796 | 1 | Idle nav entries over the wood sidebar (ledger `text`). |
| `ledgerText` | `#EDE3CB` | 0.929, 0.89, 0.796 | 1 | The ledger sheet's body word (parchment, `#EDE3CB`). |
| `ledgerMuted` | `#B3A487` | 0.702, 0.643, 0.529 | 1 | The ledger's secondary word. |
| `ledgerDim` | `#877A63` | 0.529, 0.478, 0.388 | 1 | The ledger's third-tier word — measured 4.39:1 on `ledgerBg`, below the 4.5:1 floor (see the contrast table). |

- **The 4.5:1 floor is a floor for words.** `textPrimary` is the default word;
  `textSecondary` is the quiet word; `textMeta` is the *third* tier and it is
  **panelDeep-only** — measured 4.77:1 on `panelDeep` but 4.49:1 on `panel`,
  4.48:1 on the warm shell `windowBg` and 4.39:1 on `toastCard`, all under the
  floor. Never paint `textMeta` on the chrome. (The Whispers polish spec's
  original metadata grey, `#6E6861`, measured 3.53:1 on `panelDeep` and was
  rejected outright — that is why `textMeta` is `#847D73`, not that grey.)
- `ledgerDim` measures 4.39:1 on `ledgerBg` — a recorded below-floor delta in the
  vendored ledger pages, kept for parity and flagged in **Do's and Don'ts**. Do
  not copy it for new work.
- **`textTime` is a recorded below-floor delta by ruling** (Whispers polish #2, PR
  #460): Jeremy's direction was that the burst's clock dims while the sender name
  keeps full strength, so the group timestamp is `textMeta` at 45%. It measures
  **1.87:1** on `panelDeep` (`textMeta` @0.45 composited over the `#0E0D0C` well
  is `#433F3A`), far under the floor. It is a *secondary* mark beside a
  full-strength name and is never the only thing that carries the time: the rail
  row's own clock and the `Seen <time>` line are `textSecondary` / `statusGreen`
  at 1.0.
  Never reuse `textTime` for a word a player must read on its own — and never
  raise it back to `textMeta` @1 without Jeremy's say, because the dim is his
  look ruling.
- The brand's `textDim` measures 3.16:1 on `panel`; it is a legacy "off"/rank
  word in the older tabs, not a word colour for new surfaces.

### The body's own palette (`T.Brand()` → `StatForge.Colors`)

| Token (`T.R("…")`) | Hex | Lua floats (r, g, b) | Role |
|---|---|---|---|
| `accent` | `#DAB05D` | 0.855, 0.69, 0.365 | Gold chrome accent — `T.Text(..., "accent")` (the Whispers title). |
| `accentDim` | `#7A6233` | 0.48, 0.385, 0.2 | Quiet trim gold. |
| `bg` | `#0E0D0C` | 0.055, 0.052, 0.047 | Brand base surface (`#0E0D0C`). |
| `surface` | `#161513` | 0.086, 0.082, 0.075 | Brand surface (`#161513`). |
| `surfaceHover` | `#201E1B` | 0.125, 0.118, 0.106 | Brand surface, hovered (`#201E1B`). |
| `border` | `#332E25` | 0.2, 0.18, 0.145 | Brand border — the base of `hairline` / `sectionRule` / `panelBorder`. |
| `text` | `#EAE5DA` | 0.918, 0.898, 0.855 | Brand body word (`#EAE5DA`). |
| `textMuted` | `#A39C8E` | 0.64, 0.61, 0.555 | Brand muted word. |
| `textDim` | `#6B655B` | 0.42, 0.395, 0.355 | Brand dim word. |
| `success` | `#22C55E` | 0.133, 0.773, 0.369 | Brand success — the ledger's upgrade word. Never a chrome accent. |
| `warning` | `#F59E0B` | 0.961, 0.62, 0.043 | Brand warning — the ledger's trade-off word. |
| `danger` | `#EF4444` | 0.937, 0.267, 0.267 | Brand danger `#EF4444` — deliberately NOT shadowed by a pack token. |
| `white` | `#FFFFFF` | 1, 1, 1 | White (1, 1, 1). |
| `black` | `#000000` | 0, 0, 0 | Black (0, 0, 0). |

These names are paintable too: `T.R("danger")` resolves through `T.Dim` to the
body's own table, and the lookups are live (`T.Brand()` returns
`StatForge.Colors` itself, so the frame and the vendored body can never drift).
Rules:

- **Brand danger `#EF4444` is deliberately NOT shadowed by a pack token.**
  Registering the Whispers red as `T.pack.danger` would have repainted every
  `T.R("danger")` caller in the pack — GearRadar's urgent tint, ProofInspector,
  BestSetView, the status dots. Whispers' red is therefore named for its one
  home, `dangerMuted`.
- **Verdict colours do not move.** `success` / `warning` / `danger` are verdict
  colours; gold is chrome and never a verdict. `SF.VERDICT_KINDS` maps
  upgrade → `success`, trade-off → `warning` on every surface (tooltip line, bag
  arrow, chip, ledger mark, log).

### Hairlines and edges

| Token | Hex | Lua floats (r, g, b) | α | Role |
|---|---|---|---|---|
| `hairline` | `#332E25` | 0.2, 0.18, 0.145 | 0.85 | One hairline: plate edges and section rules (brand `border` @0.85). |
| `sectionRule` | `#332E25` | 0.2, 0.18, 0.145 | 0.55 | A quieter section rule (brand `border` @0.55). |
| `cardLine` | `#7A6233` | 0.48, 0.385, 0.2 | 1 | The pack's gold-brown edge at rest (craft `goldDim`). |
| `cardLineHover` | `#DAB05D` | 0.855, 0.69, 0.365 | 1 | The same edge under the mouse (craft `gold`). |
| `panelBorder` | `#332E25` | 0.2, 0.18, 0.145 | 0.9 | A firmer panel border than `hairline` (brand `border` @0.90). |
| `ledgerLine` | `#FFFFFF` | 1, 1, 1 | 0.075 | The ledger's row rule — white @7.5%. |
| `ledgerLine2` | `#FFFFFF` | 1, 1, 1 | 0.12 | The ledger's section rule — white @12%. |

A hairline is a **1px rule** (`T.space.hair`), drawn as a flat texture or a
backdrop edge — never a ring around every nested frame. Use it at pane splits
(header/body, rail/pane, well/composer), for the row split inside the rail
(`cardLine @0.35`) and for the focus ring. Everything else separates by tone.
**A bubble carries no rule at all** — it is a single borderless fill (see
**Shapes** and **Bubbles**); the pre-#460 1px rim the incoming / outgoing /
failed bubbles wore (`cardLine @0.85`, `whisperRose @0.38`, `dangerMuted @0.6`)
is gone.

### Semantic states and verdict words

| Token | Hex | Lua floats (r, g, b) | α | Role |
|---|---|---|---|---|
| `statusGreen` | `#68B878` | 0.408, 0.722, 0.471 | 1 | The Seen read line; also a passing state. |
| `dangerMuted` | `#C95858` | 0.788, 0.345, 0.345 | 1 | Whispers' own red: the failed-bubble wash (`bubbleWashFailed`, @0.28) and the base of `dangerWash` / `dangerEdge` — **not** the brand danger. |
| `dangerWash` | `#C95858` | 0.788, 0.345, 0.345 | 0.14 | The danger hover wash as a token (`dangerMuted` @0.14) — `T.Button`'s danger face: the "..." menu's danger row, the row strip's `Del`, the close `x`. |
| `dangerEdge` | `#C95858` | 0.788, 0.345, 0.345 | 0.65 | The same hover's edge (`dangerMuted` @0.65). |
| `ledgerUpgrade` | `#22C55E` | 0.133, 0.773, 0.369 | 1 | Ledger verdict: upgrade (brand `success`). |
| `ledgerTradeoff` | `#F59E0B` | 0.961, 0.62, 0.043 | 1 | Ledger verdict: trade-off (brand `warning`). |
| `ledgerNoUpgrade` | `#9A8C74` | 0.604, 0.549, 0.455 | 1 | Ledger verdict: not an upgrade (warm grey). |
| `ledgerBlocked` | `#808080` | 0.502, 0.502, 0.502 | 1 | Ledger verdict: blocked (true neutral grey). |
| `ledgerRefused` | `#7B4535` | 0.482, 0.271, 0.208 | 1 | Ledger pill tint: can't judge / refused (muted red-brown). |

The ledger status set is the pack's one vocabulary for "how did this item
judge": upgrade, trade-off, not-an-upgrade, blocked, refused. `refused` is a
pill **tint**, not a word colour (panelDeep over it measures 2.54:1 — do not put
a word on it). `dangerMuted` is the base of the danger faces (`dangerWash` /
`dangerEdge`) and the failed-bubble wash; `statusGreen` is the Seen read line.

### Ledger surfaces

| Token | Hex | Lua floats (r, g, b) | α | Role |
|---|---|---|---|---|
| `ledgerBg` | `#171310` | 0.09, 0.075, 0.063 | 1 | The ledger sheet. |
| `ledgerBand` | `#1E1913` | 0.118, 0.098, 0.075 | 1 | A ledger section band. |
| `ledgerSurface` | `#262019` | 0.149, 0.125, 0.098 | 1 | A raised ledger row. |
| `ledgerRaised` | `#322A1F` | 0.196, 0.165, 0.122 | 1 | An open / hovered ledger row. |

The ledger sheet is a flat, ruled drawing: one dark language, no border art, no
icons, no corner radius, no shadow. Its palette is absolute (`T.ledgerPalette`,
read through `T.Ledger(name)`), not derived from the brand.

### Module accents

| Token | Hex | Lua floats (r, g, b) | α | Role |
|---|---|---|---|---|
| `whisperRose` | `#D96B8A` | 0.851, 0.42, 0.541 | 1 | Whispers: unread launcher orb ring, unread indicator badge, unread row wash/bar. |
| `goldDim` | `#7A6233` | 0.48, 0.385, 0.2 | 1 | Restrained selection accent: selected bar, active Pin wash, card edge at rest. |
| `tabUnder` | `#DAB05D` | 0.855, 0.69, 0.365 | 1 | The active nav entry's underline (craft `gold`). |
| `tabGlow` | `#DAB05D` | 0.855, 0.69, 0.365 | 0.24 | The active nav entry's flat gold wash (craft `gold` @0.24). |
| `brassEdge` | `#A67F3C` | 0.651, 0.498, 0.235 | 1 | Hammered brass filigree trim and the crimson button's edge (craft `brass`). |
| `crimsonBg` | `#612018` | 0.38, 0.125, 0.094 | 1 | Crimson-wax primary button base (craft `crimson`). |
| `crimsonBgHover` | `#7C2A20` | 0.486, 0.165, 0.125 | 1 | Crimson-wax primary button hover (craft `crimsonHover`). |
| `offSpecUp` | `#73C7FF` | 0.45, 0.78, 1 | 1 | Off-spec upgrade pill word and tooltip line (craft `skyBlue`). |
| `offSpecTrade` | `#A6C2E0` | 0.65, 0.76, 0.88 | 1 | Off-spec trade-off pill word and tooltip line (craft `slateBlue`). |
| `xpSegment` | `#DAB05D` | 0.855, 0.69, 0.365 | 0.9 | Turn-in XP overlay segment (craft `gold` @0.9). |
| `xpSegmentMark` | `#F6D17A` | 0.965, 0.82, 0.48 | 1 | Turn-in XP overlay level-up cap (craft `goldBright`). |
| `dotExpireBorder` | `#F59E0B` | 0.961, 0.62, 0.043 | 1 | Calm UI: expiring DoT border highlight (brand `warning`). |

**Who owns what.** `whisperRose` and the Whispers tonal set belong to
`Modules/Whispers` (unread wash / bar / pill, badge, toast sender name and bar,
the medallion's back glyph, the focus ring — the outgoing bubble's tint is the
speaker's own class since PR #460, not the rose, and the Send hover is gold since
Amendment A1). The gold family is pack chrome: `gold` (the brand `accent`) and
`goldDim` are restrained — active selection bar, key focus, card edge at rest,
active Pin wash — never a word and never a wash on body text. `brassEdge`,
`crimsonBg` / `crimsonBgHover` and `hearthCream` belong to the Hearth & Walnut
Lodge chrome (filigree trim, crimson-wax primary buttons, candlelit headings).
`offSpecUp` / `offSpecTrade` and `offSpecPillBg` belong to Quest Rewards and
Group Loot Rolls. `xpSegment` / `xpSegmentMark` belong to `Modules/XpOverlay`.
`dotExpireBorder` belongs to `Modules/CalmUI`.

### Navigation plates and status dots

| Token | Hex | Lua floats (r, g, b) | α | Role |
|---|---|---|---|---|
| `tabOff` | `#000000` | 0, 0, 0 | 0 | Nav plate at rest — nothing at all (black @0.0). |
| `tabHover` | `#523A22` | 0.322, 0.227, 0.133 | 0.55 | Nav plate hovered — a leather tint (craft `leather` @0.55). |
| `tabActive` | `#1B140E` | 0.106, 0.078, 0.055 | 0.92 | The current nav plate — the deep-wood recess (craft `woodDeep` @0.92). |
| `dotOff` | `#6B655B` | 0.42, 0.395, 0.355 | 1 | Status dot: off (brand `textDim`). |
| `dotMissing` | `#EF4444` | 0.937, 0.267, 0.267 | 1 | Status dot: missing (brand `danger`). |
| `dotWaiting` | `#F59E0B` | 0.961, 0.62, 0.043 | 1 | Status dot: waiting (brand `warning`). |
| `dotEmpty` | `#A39C8E` | 0.64, 0.61, 0.555 | 1 | Status dot: empty (brand `textMuted`). |
| `dotScored` | `#7A6233` | 0.48, 0.385, 0.2 | 1 | Status dot: scored (brand `accentDim`). |
| `dotVerdict` | `#22C55E` | 0.133, 0.773, 0.369 | 1 | Status dot: verdict ready (brand `success`). |

### Calm UI combat plates — owned by `Modules/CalmUI`

| Token | Hex | Lua floats (r, g, b) | α | Role |
|---|---|---|---|---|
| `plateNormal` | `#9E473F` | 0.62, 0.278, 0.247 | 1 | Muted terracotta melee nameplate bar. |
| `plateNormalDark` | `#7D332C` | 0.49, 0.2, 0.173 | 1 | Muted terracotta shadow. |
| `plateNeutral` | `#F2D10D` | 0.95, 0.82, 0.05 | 1 | Stock-WoW neutral yellow bar. |
| `plateCaster` | `#3898FF` | 0.22, 0.596, 1 | 1 | Bright mana-blue caster bar. |
| `plateCasterDark` | `#246BB8` | 0.141, 0.42, 0.722 | 1 | Mana-blue shadow. |
| `plateCasterEdge` | `#6EC1FF` | 0.431, 0.757, 1 | 1 | Crisp mana-blue caster border. |
| `plateEliteEdge` | `#DAB05D` | 0.855, 0.69, 0.365 | 1 | Elite nameplate border (craft `gold`). |
| `plateAggro` | `#EF4444` | 0.937, 0.267, 0.267 | 1 | Role-aware aggro alert red (brand `danger`). |
| `plateAggroPulse` | `#FCA5A5` | 0.988, 0.647, 0.647 | 1 | Aggro pulse peak. |
| `plateKickGlow` | `#F6D17A` | 0.965, 0.82, 0.48 | 1 | Interruptible-cast glow (craft `goldBright`). |
| `plateKickPulse` | `#FFF3C4` | 1, 0.953, 0.769 | 1 | Interruptible cast pulse peak. |
| `plateCastBar` | `#D97706` | 0.851, 0.467, 0.024 | 1 | Amber cast-bar base. |
| `plateCastBarBright` | `#FBBF24` | 0.984, 0.749, 0.141 | 1 | Amber cast-bar bright. |

"Calm Craft, Loud Alerts": the nameplates are muted (terracotta melee, mana-blue
caster, stock-yellow neutral) and the *alert* states are loud (aggro red, pulse
peaks, amber cast bar). These are fill colours, not words: `textPrimary` over
`plateCaster` measures 2.43:1 and over `plateNeutral` 1.24:1, so a nameplate
label takes its own treatment (outline/shadow), never a word token on the bar.

### Derived washes (for contrast maths, not for painting)

| Wash token | Composition | Hex | Word over it (textPrimary / textSecondary) | Why |
|---|---|---|---|---|
| `wash.tabHover55WindowBg` | `tabHover` (leather) @ 0.55 over `windowBg` | `#392919` | 11.45:1 / 4.83:1 | Rail row hovered, ghost hover plate, pencil hover — the worst word pair on the rail. |
| `wash.goldDim15WindowBg` | `goldDim` @ 0.15 over `windowBg` | `#292014` | 13.17:1 / 5.56:1 | Rail row selected; Pin active in the row strip. |
| `wash.goldDim24WindowBg` | `goldDim` @ 0.24 over `windowBg` | `#322717` | 12.02:1 / 5.07:1 | Pin active + hover; Send ready + hover. |
| `wash.whisperRose08WindowBg` | `whisperRose` @ 0.08 over `windowBg` | `#2C1C1A` | 13.35:1 / 5.63:1 | Rail row unread wash. |
| `wash.dangerWashCardBg` | `dangerWash` (`dangerMuted` @ 0.14) over `cardBg` | `#2F1E1D` | 12.97:1 / 5.47:1 | The "..." menu's danger row hover (`cardBg` is `panel` `#161513`, so the hex equals the old panel wash). |
| `wash.dangerMuted14WindowBg` | `dangerMuted` @ 0.14 over `windowBg` | `#331E18` | 12.89:1 / 5.44:1 | Danger face on the warm shell — the close `x` hovered. |
| `wash.dangerMuted14RowPlate` | `dangerMuted` @ 0.14 over the hover plate (`tabHover` @ 0.55 / `windowBg`) | `#4D2F22` | 9.81:1 / 4.14:1 | The strip's `Del` hovered on a hovered row — never a secondary word there. |
| `wash.dangerMuted14Toast` | `dangerMuted` @ 0.14 over `toastCard` | `#32201F` | 12.66:1 / 5.34:1 | Toast close-x hover wash on the card. |
| `wash.dangerMuted28BubbleOut` | `dangerMuted` @ 0.28 over `bubbleOut` | `#51292D` | 10.07:1 / 4.25:1 | Failed-line bubble wash (`bubbleWashFailed`) — never a secondary word. |

## Typography

WoW's font surface is `SetFont(path, size, flags)` and nothing else: there is no
weight axis ("semibold" is not selectable), no letter-spacing, and no text
shadow property — only `SetShadowColor` / `SetShadowOffset`. Weight therefore
reads through **size and colour**, never through a bold flag. The `fontWeight`
in the tokens is `400` everywhere because the flags the pack sets are `""`.

Font objects are the client's own, named in `MightiePack/Theme.lua` (`T.font`),
and `T.SetFont(fs, px)` restyles a FontString **in its own face** at an explicit
pixel size — it reads the path and base flags off the FontString and never names
a font file. The one shipped face is EB Garamond SemiBold (`T.headingFont`),
for pack page titles only, applied by `T.HeadingFont(fs)` at the inherited size
**+2** (Garamond's x-height runs small — the vendored painter's rule, mirrored);
`T.font.display` / `heading` / `body` / `small` / `hint` / `quiet` are the
client's `GameFont*` objects the pack asks for, and each surface then states its
size.

| Token | Font object | Size | Used on |
|---|---|---|---|
| `heading` | `GameFontNormal` (`T.font.heading`) | 13px | Window title ("Whispers", or the open contact), section headings, tab labels |
| `body` | `GameFontNormal` (`T.font.body`) | 12px | Bubble body, rail row names, ledger reasons, toast sender |
| `label` | `GameFontNormalSmall` (`T.font.small`) | 11px | Labels, timestamps (the burst clock wears `textTime`), counts, badges, the Seen line, placeholders |
| `input` | `ChatFontNormal` (fallback `GameFontHighlight`, `GameFontNormal`) | 13px | Every `T.EditBox` — composer, search, new-target entry (`T.size.editFont`) |
| `serif-heading` | EB Garamond SemiBold (`T.headingFont`) | 16px | Pack page titles (inherited size + 2) |
| `ledger-name` | `GameFontNormal` | 15px | The ledger row's item name (`T.list.nameSize`) |
| `ledger-reason` | `GameFontNormalSmall` | 12px | The ledger row's reason line (`T.list.reasonSize`) |
| `ledger-pill` | `GameFontNormal` | 11px | The verdict pill word (`T.list.pillSize`) |

- **11px type floor.** Timestamps, badges, counts, labels and the Seen line are
  **≥ 11px**; body is 12px; titles are 11–13px. No 10px labels on pack surfaces.
  The floor is stated in code as `LABEL_SIZE = 11`, `BODY_SIZE = 12`,
  `HEADER_TITLE_SIZE = 13` (Whispers `METRICS`).
- **Header buttons stay 24px tall** (pack mouse density, deliberate): a 32px
  header holds a 24px button with 4px of air above and below.
- **The thread header wears the pack's heading face.** Whispers' header title is
  `T.HeadingFont` at `HEADER_TITLE_SIZE` + 2 = **15px** (EB Garamond SemiBold) —
  the pack's page-title face on the warm cream tier; it paints in the class
  colour while that class colour clears 4.5:1 on `windowBg`, else `hearthCream`,
  and "Whispers" in `accent` gold when no thread is selected (Amendment A1,
  `W35`).
- **Recorded sub-floor legacy values** (kept for parity, not precedents): the
  sidebar's version stamp is set at `T.size.versionSize = 9`, and the vendored
  ledger list's uppercase column-label line reads `T.list.labelSize = 10`
  (`UpgradesTab` / `LogTab`). Both predate the floor; raising them is a
  follow-up, not something this draft changes.
- **Drop shadow** is native and applied by `T.TextShadow(fs, strong)`: black from
  the ledger palette at `T.alpha.shadow` (0.85) for ordinary labels and
  `T.alpha.shadowStrong` (1) for `display` / `heading`, offset `1, -1`. It exists
  so labels pop off textured wood and leather — it is not a card shadow.
- **Placeholders** are the pack's own FontStrings in `textMeta` at 11px, on a
  `panelDeep` box, inset `T.size.editInset` (6) — the same inset the EditBox's
  own text carries, so the placeholder and the first typed character sit on one
  x. "Enter to send", "Search chats", "Name or BattleTag".
- **The group clock dims, the name does not.** The burst's timestamp (the
  `Time` beside `Name` coming in, the `Time` beside `You` going out) is
  `textTime` — `textMeta` at 45%, 11px — while the sender name is painted at full
  strength and the `Seen` line stays `statusGreen` @1.0 (Whispers polish #2, PR
  #460). Measured 1.87:1 on the `panelDeep` well: a recorded below-floor delta by
  Jeremy's ruling, listed in the contrast table and in **Do's and Don'ts**. Do
  not reach for `textTime` anywhere a word has to stand on its own.

## Layout

One grid, named, with no magic numbers. Every inset, padding, row height and
control gap is an exact Carbon step:

```
2 · 4 · 8 · 12 · 16 · 24 · 32
```

plus two structural values that are **not** gaps: `1px` is the hairline
(`T.space.hair`) and `48px` is a control band (rail row height, one-line composer
footer) — it is a `height` in the component table, never a spacing step.

| YAML | px | `T.space` | Notes |
|---|---|---|---|
| `hairline` | 1 | `hair` | Rules only. Never a gap. |
| `s2` | 2 | — | `ROW_LINE_GAP`; the 2px selection / unread bar. |
| `s4` | 4 | `xs` | **Intra-group** gap: in-group bubble gap, meta line gap, header button gap, action-button gap, Seen gap. |
| `s8` | 8 | `sm` | **Between-items** step: meta part gap (name vs clock), toast gap (card vs medallion), composer padding-y, row padding-y, search margin. |
| `s12` | 12 | — | **Inter-group** gap and the pack's most used step: `TRANSCRIPT_PAD`, `ROW_PAD_X`, `COMPOSER_PAD_X`, `BUBBLE_PAD_H`, `HEADER_PAD_X`, `TOAST_PAD_X`. |
| `s16` | 16 | `md` | `STATUS_LINE_HEIGHT`, band padding. |
| `s24` | 24 | `lg` | Section gap, scroll step, sub-option indent. |
| `s32` | 32 | `xl` | Header height, tab height, a one-line settings row pitch. |

- **Intra-group gap 4, inter-group gap 12.** Inside one cluster of related things
  (bubbles in a burst, name and clock, two header buttons) the gap is 4; between
  two clusters (bubble burst → next burst, row → row, band → band) it is 12. The
  two pure separations that are neither — meta parts and the toast card — sit at
  8, the between-items step.
- **Map to the constants, never to the number.** A surface states its rhythm with
  the named constant (`M.TRANSCRIPT_PAD`, `M.ROW_PAD_X`, `M.COMPOSER_PAD_X`,
  `M.BUBBLE_PAD_H`, `M.META_PART_GAP`, `M.TOAST_GAP`, `M.HEADER_PAD_X`,
  `M.HEADER_BUTTON_GAP`, `M.BUBBLE_GAP`, `M.BUBBLE_GAP_IN_GROUP`, `M.META_GAP`,
  `M.SEEN_GAP`, `M.ACTION_GAP`; Layout B adds `M.COLUMN_WIDTH`,
  `M.COLUMN_MIN_WIDTH`, `M.RAIL_WIDTH`, `M.RAIL_DIVIDER`, `M.WINDOW_MAX_WIDTH`,
  `M.WINDOW_DEFAULT_HEIGHT`, `M.WINDOW_MIN_HEIGHT`,
  `M.WINDOW_MAX_HEIGHT_FRACTION`, `M.HEADER_TOGGLE_WIDTH`, `M.HEADER_MENU_WIDTH`,
  `M.HEADER_CLOSE_CLEARANCE`, `M.HEADER_ICON_SIZE`, `M.HEADER_TITLE_GAP`,
  `M.HEADER_STATUS_SLOT`, `M.SEARCH_PENCIL_SIZE`, `M.SEARCH_PENCIL_GAP`, the
  `M.ROW_ACTION_*` strip, `M.MENU_WIDTH`, `M.MENU_ROW_HEIGHT` and
  `M.MENU_RULE_ALPHA`). If a value cannot be hit on the scale, say so in
  the PR body with the reason — never silently substitute it. Existing recorded
  exceptions: `T.size.rowPadTop = 11` and `T.size.rowPadBottom = 12` on the ledger
  rows, `T.size.bodyPad = 20` (the window's content inset and the ledger's body
  inset), `T.size.editInset = 6` (EditBox text inset), and `T.list.cardGap = 6` /
  `cardPad = 10`.

**Window geometry (Standalone Whispers v3 refactor — supersedes Layout B below).**

The standalone **MightiePack Whispers** floating frame renders independently of the main MightiePack frame using dedicated warm espresso-charcoal, burnished-gold, and `whisperRose` tokens lifted for WoW gamma (`bgCanvas` `#16120F` α `0.99`, `bgSidebar` `#1D1713` α `0.99`, `bgHeader` `#221B16` α `0.99`, `tabActiveFill` `#2E241A`, `bgBubbleIn` `#28201B`, `bgBubbleOut` `#3B242D`, `bgInput` `#120E0C`, `bgToast` `#161210` α `0.94`, `borderFrame` `#A8844A`, `borderSubtle` `#4E3E30`, `borderFocus` `#C8A45D`, `borderBubbleOut` `#8C586A`, `goldActive` `#D4AF5A`, `goldEyebrow` `#A88A52`, `whisperTextPrimary` `#EDE4D5`, `whisperTextSecondary` `#9E9080`, `whisperTextMuted` `#857868`, `statusOnline` `#4ADE80`, `statusSeen` `#6BAF7B`, `rowSelectedGrad` α `0.30`, `orbBg` `#161210`):

| Surface | Value |
|---|---|
| Default / minimum / max | `760 × 520` open (`220` sidebar + `1` divider + `539` column) · `539 × 520` closed; min `600 × 400` open (`379` column) · `379 × 400` closed; max `1200` wide and `85%` of `UIParent:GetHeight()` tall; `LAYOUT_VERSION = 3` |
| Outer window chrome | Opaque `bgCanvas` (`0.99` α) base + non-interactive `W.chromeOverlay` (`frameLvl + 20`) carrying 8-slice `whisper-frame-edge.tga` (`borderFrame` `#A8844A`) + `T.FiligreeCorners` (`18px`) so child regions never cover the gold frame |
| Top window bar (`36px`) | `bgHeader` + `1px borderSubtle` bottom rule; left cluster (`compose`, `roster`, `trash`, divider, `<`/`>` collapse toggle with unread pill); overlapping top-center carved plaque (`plaque-bg.tga`, `176×28`) with `hearthCream` serif `Whispers` title; right cluster (`gear` + single framed crimson/gold `X` close button matching Home) |
| Left sidebar (`220px`) | `bgSidebar` + `1px borderSubtle` right divider; `36px` top mode switcher (`Whispers` / `Groups` / `Channels` as `4px` rounded 9-slice pills: active `tabActiveFill` + `borderFocus`, inactive `bgHeader` + `borderSubtle`); clean `28px` rounded `4px` search bar (`12px` h-margin / `8px` v-margin, `bgInput`, left `whisper-search.tga`, optional clear `×` only when non-empty); `52px` contact rows (`32×32` framed avatar + monogram fallback + `8px` presence dot, `3px solid goldActive` left bar + `rowSelectedGrad` α `0.30` wash) |
| Contact header (`56px`) | `bgHeader` + `1px borderSubtle` bottom divider; `36×36` framed avatar, class-colored warm serif name (DK/Shaman/DH/classless fall back to `whisperTextPrimary`), `·`-separated metadata subline (`Level 60 Dwarf Paladin · Offline · Last online 57m` or `Online · <Zone>`), right-aligned friend note (hidden when empty) + compact `4px` rounded `Invite` button (`bgHeader`, `borderSubtle`, hover `borderFocus`, hidden on threads/empty); no `(Uses MP)` or `(Invite)` text badges |
| Message thread (`bgCanvas` α `0.99`) | `16px` viewport insets, `4px` intra-cluster / `16px` inter-cluster rhythm, `8px` v / `12px` h bubble padding, `72%` max width, `44px` min bubble width (`20px` inner + `2×12` pad); **`6px` rounded 9-slice bubbles** (`whisper-round-fill.tga` + `whisper-round-border.tga`: `bgBubbleIn` + `borderSubtle` neutral for ALL incoming senders; `bgBubbleOut` + `borderBubbleOut` outgoing); strictly left-aligned text (`GetUnboundedStringWidth` fallback to `GetStringWidth`); class colors strictly on sender names; `24×24` framed cluster avatar on `groupStart` only (`32px` follow-up indent); outgoing read receipt right-aligned **above** the first bubble of an answered outgoing cluster (`Seen ` in `statusSeen` + `<Time> · You` in `whisperTextMuted`, omitted when unread) |
| Composer bar (`52px`) | `bgHeader` + `1px borderSubtle` top divider; full-width `4px` rounded `bgInput` well (`36px` tall at 1 line, grows to 3 lines, `12px` h-margins, `borderSubtle`/`borderFocus`, `Enter to send...` placeholder); inline right-aligned `18×18` icons (`whisper-link.tga`, `whisper-emoji.tga`, `goldActive` `whisper-send.tga`) |
| Floating orb & toast | `40×40` draggable orb (`orbBg`, `whisper-orb-speech.tga`, `2px` `borderFrame` idle / `whisperRose` unread ring + unread badge, left-click toggle, shift-click mark all read, right-click quick menu); `260px` max-width `4px` rounded toast anchored `8px` above-left (`bgToast` α `0.94`, `borderFrame`, hover pauses auto-dismiss fade) |

- **Vendored monochrome & 9-slice icon assets (`Modules/Whispers/Media/`):** `whisper-compose.tga`, `whisper-roster.tga`, `whisper-trash.tga`, `whisper-gear.tga`, `whisper-search.tga`, `whisper-link.tga`, `whisper-emoji.tga`, `whisper-send.tga`, `whisper-orb-speech.tga`, `whisper-rivet.tga`, `whisper-round-fill.tga`, `whisper-round-border.tga`, `whisper-frame-edge.tga`, `whisper-emoji-atlas.tga` (registered in `T.whispersMedia`, `MightiePack.toc` `## Assets:`, `LICENSE_WHISPERS`, and `README.md`).
- **Emoji wire format & rendering (`Modules/Whispers/Emoji.lua`):** Strictly printable 7-bit ASCII insert strings (bytes `32..126`; zero raw UTF-8 emoji tofu). Row 1 uses native WoW raid icons (`{rt1}`–`{rt8}` via `T.tex.raidIcons`), Rows 2–3 use `whisper-emoji-atlas.tga` (`128×128`, 4×4 `32×32` icons), and Row 4 uses pure ASCII emoticons (`^_^`, `-__-`, `:/`, `T_T`, `o/`, `\o/`, `o7`, `>_<`). Bubbles substitute `{rt1}`–`{rt8}` and exact whole-token atlas codes with `|T...|t` at render time only (preserving hyperlinks, URLs, timestamps, and stored history verbatim). Popover is a `4px` rounded 9-slice card (`bgToast` / `borderFrame`) anchored `BOTTOMRIGHT` to `TOPRIGHT` of `W.emojiBtn` (`0, 8`).
- **Contrast note (`whisperTextMuted` below-floor delta):** On the lifted standalone surfaces, `whisperTextPrimary` clears 11.29–14.50:1, `whisperTextSecondary` clears 5.23–5.90:1, and **`whisperTextMuted` (`#857868`, 3.78–4.50:1)** is a design-specified muted delta reserved strictly for timestamps. Text people read — placeholders, the new-target hint, the empty-transcript line, and hotkey hints — renders in `whisperTextSecondary`.

**Historical Layout B note (superseded by v3 above).**

Whispers is no longer a 900 × 560 two-pane desktop. It is a **conversation
column** (420 default, floor 360) with a **collapsible contacts rail** — the
drawer: 220 open behind a 1px `cardLine` hairline, or closed; two states, never a
drag or a width — capped at 960 wide and 85% of the screen tall. The old two-pane
constants (`WINDOW_MIN_WIDTH 640`, `CONTACTS_MIN_WIDTH 180`, `CONTACTS_RAIL_WIDTH
46`, `RAIL_COLLAPSE_BELOW 110` / `RAIL_EXPAND_ABOVE 125`, `DIVIDER`,
`DIVIDER_HANDLE_WIDTH`, and the header button widths `+ New 48` / `Pin 40` /
`Read 40` / `Del 32`) are deleted from `Window.lua`.

| Surface | Value |
|---|---|
| Whispers default / minimum | 641 × 560 open (220 rail + 1 hairline + 420 column) · 420 × 560 closed; floor 581 × 320 open (360 column) · 360 × 320 closed; hard cap **960** wide (column 739 open) and **85% of `UIParent:GetHeight()`** tall (`WINDOW_MAX_HEIGHT_FRACTION` 0.85, UI units — the 560 default is clamped down to 85% of the UI height on a small client), default height 560, floor 320 |
| Contacts rail (the drawer) | 220 wide, `RAIL_DIVIDER` 1px `cardLine` hairline (a rule, not a handle); open by default for a fresh character; the closed drawer takes 0px (the column is the whole 420 window); `Tab` toggles it ONLY while a Whispers EditBox holds focus; it auto-opens on new unread on another thread, never in combat lockdown (deferred to `PLAYER_REGEN_ENABLED`); toggling holds the window's right edge; saved geometry gains `railOpen` + `layoutVersion` 2, and a pre-Layout-B table (width 900 / `contactsWidth` 300 / `contactsCollapsed` 46) resets its width to the default for its rail state (641 open / 420 closed) once |
| Pack window | 960 × 640; sidebar 200 (brand, nav, settings at its foot) |
| Header band | 32px full width on `windowBg`, `cardLine @1` rule along its foot. Left to right: rail toggle 24 × 24 at `HEADER_PAD_X` 12 (GhostButton, `>` closed / `<` open, unread pill at its top-right while the rail is closed — 16px tall `whisperRose`, `panelDeep` text, 1px `panelDeep` knockout rim, `Win.UnreadTotal()`, 99+ cap); rail caption "Contacts" 11px `textSecondary` at 44 while the rail is open; the thread cluster starting at the column's left edge — `ThreadLeft` 233 open (220 + 1 + 12) / 40 closed (12 + 24 + 4) — class icon 16 + `HEADER_TITLE_GAP` 8 + name (15px heading face, width cap 268 at 641) + the presence glyph 11px `textSecondary` in a reserved `HEADER_STATUS_SLOT` 32 (where /who goes later); right cluster: the "..." thread menu 24 × 24 with `HEADER_CLOSE_CLEARANCE` 12, then the close `x` 24 × 24 at −12 |
| Rail search row | 48px band (32px box + 2 × 8 margin): search box at (8, −8), `172` wide — it ends `SEARCH_PENCIL_GAP` 8 + `SEARCH_PENCIL_SIZE` 24 short of the rail's right margin; the pencil 24 × 24 at the band's top-right (−8, −12) |
| Rail row | 48px tall, 12 × 8 padding (208 wide in a 220 rail after the 12px scroll-cue gutter), one left x for name and preview, time top-right, unread pill bottom-right; the hover strip is an opaque 144 × 24 plate at the row's bottom-right with Pin 40 · 4 · Read 40 · 8 · Del 32 (strip 124, inset `ROW_PAD_X` 12), the buttons one frame level above the plate |
| "..." thread menu | `MENU_WIDTH` 160, `MENU_ROW_HEIGHT` 24, rows `Pin`/`Unpin`, `Mark read`, then a 1px `cardLine @0.35` rule (`MENU_RULE_ALPHA`, 4px above and below) and the danger row `Delete...` (a held draft: one row, `Discard draft`) |
| Composer | One line: 48px footer on `windowBg` (cardLine top hairline), 8 × 12 padding, 32px box, Send 32 × 56 at `SEND_RIGHT_INSET` (`GRIP_SIZE` 18 + 4) from the right; the box grows 18px per extra visible line to a cap of 3 (box 32 / 50 / 68, footer 48 → 66 → 84, plus a 16px status band while a refused send shows), then the EditBox scrolls; empty → one line again |
| New-target strip | `columnWidth − 24` wide (396 at 420), 32 tall, `panelDeep` + `cardLine`, centred on the transcript pane's top edge, 4px under the header, above every bubble row |
| Toast | 280 × 48, 24px avatar, 18px close, 2px left bar, `TOAST_PAD_X` 12 |
| Floating medallion | 40px (2px ring + 38px face), 26px glyph canvas (visible glyph 20px), 16px badge at `-4, -4` |
| Bubble | max 72% of the column (302 at 420), min inner 24 (min bubble 48), padding 12 × 8, transcript margin 12; the bubble column is the 420 column minus the 12px scroll-cue gutter (408) |

- **The drawer is a state, not a width.** The old divider drag and its 110 / 125
  hysteresis are gone: the rail is open (220 + 1 hairline) or closed (0), and
  `Win.CalculateLayout` clamps width into `[windowMinWidth(railOpen), 960]` and
  height into `[320, 85% of the screen]` — so a hand-edited or half-migrated
  SavedVariables table can never lay out a 900px frame. Opening the rail grows
  the window by 221 and clamps a wide column back to the 960 cap; closing it
  shrinks the window by 221.
- **The header is the thread header.** With no thread selected the title reads
  "Whispers" in `accent` gold; with a thread it reads the contact's name —
  class-coloured while the class colour clears 4.5:1 on `windowBg` (Evoker passes
  at 4.87:1; Death Knight, Shaman and Demon Hunter fall back to `hearthCream`),
  the 16px class icon still carrying the class. The presence glyph (AFK / DND /
  off) sits in its reserved 32px slot. The "..." menu hides with no thread. Pin /
  Read / Del left the header for the rail-row hover strip and the "..." menu;
  `+ New` became the pencil in the rail's search row.

## Elevation & Depth

Depth is **tonal**, not shadowed. The ladder, deepest to lightest, is the whole
system:

| Step | Token | Reads as |
|---|---|---|
| 1 | `panelDeep` `#0E0D0C` | the well: transcript, search box, composer box, new-target strip, medallion face |
| 2 | `windowBg` `#1B140E` @0.97 | the Whispers shell (Amendment A1): header, contacts rail (the drawer), composer footer, bottom tab band — the pack's warm wood-deep panel |
| 3 | `panel` `#161513` (`cardBg`) | the pack's flat chrome and cards: `T.Button` faces, the "..." thread menu panel, settings cards |
| 4 | `panelRaised` `#201E1B` (`cardBgHover`) | a raised / hovered card |
| 5 | `bubbleIn` `#1C1A18` | their bubble's base — one step off the well, then the sender's class over it (`bubbleWashIn` @0.20) |
| 6 | `tabHover` @0.55 / `goldDim` @0.15 over step 2 | a rail row under the mouse / open (the hover plate `#392919` / the selected wash `#292014`) |
| 7 | `bubbleOut` `#23171C` | your bubble's base — raised and warm, then your own class over it (`bubbleWashOut` @0.32, the deeper wash) |
| 8 | `toastCard` `#191716` @0.96 | a floating card above the game world |

- **Rules stay on the seams.** A 1px `cardLine` rule is drawn where two surfaces
  meet: under the header, above the composer footer, at the rail/pane divider
  (`cardLine @1`), along the tab band's top edge under the composer footer, and
  at `@0.35` between two resting rail rows. A **bubble wears
  no rule at all** — incoming, outgoing and failed alike are one borderless fill
  on the well (the pre-#460 `cardLine @0.85` / `whisperRose @0.38` /
  `dangerMuted @0.6` rims are gone; polish #2, PR #460). Depth is tonal: the fill
  carries the speaker's class, and a failed line carries the `dangerMuted` wash.
  A bubble inside a bubble, or a frame around every row, is the ban-list pattern.
- **One focus ring.** A focused EditBox (search, composer) turns its box border
  from `cardLine @1` to `whisperRose @0.65`; its box is always `panelDeep`.
- **No frame shadows.** There is no blur. A floating element (toast, medallion)
  separates by tone + its own border (`cardLine` at rest, `whisperRose @0.75`
  hovered on the toast; `goldDim @0.85` ring at rest, `whisperRose @1.00` ring
  when hovered or unread on the medallion). The only sheen in the pack is
  `T.Button`'s `bar-fill` plate at `T.alpha.sheen` (0.14), drawn one pixel inside
  the button so it reads as carved, not flat.
- **Text shadow is depth for type, not for surfaces** (see Typography).

## Shapes

The Frame API has **no corner radius**, and a backdrop `edgeFile` tiles along the
edge — it mangles a corner ring (the `LogTab` card-edge lesson), so it is not a
way to fake one. Roundness in MightiePack therefore comes from **art**:

1. **The nine-slice mask (rounded bubbles).** A 24 × 24 32-bit TGA — white RGB,
   alpha carries the rounded-rect silhouette — sliced into thirds: the four 8px
   corners `(0, 1/3) (2/3, 1) × (0, 1/3) (2/3, 1)`, the four straights, and the
   centre. Nine textures, **one layer per plate** (the `fill` layer, inset 0):
   since Whispers polish #2 (PR #460) the bubble is **borderless** — there is no
   `border` layer, no `BUBBLE_RIM` and no edge token; the nine slices are tinted
   with the bubble's one opaque fill (the class wash, below). Corners are anchored
   to the frame's corners, straights and centre between them, so a resized bubble
   needs no re-layout; the nine textures are built once per pooled row and the
   text sits on the frame's `OVERLAY` layer above the plate (`ARTWORK` sub-level
   0).
   - The shipped mask is `MightiePack/Modules/Whispers/Media/whisper-bubble.tga`
     with `BUBBLE_CORNER = 8` (`Window.lua`). The mask itself landed with **PR
     #458** (`deee69d`); **PR #460** (`b9126f6`) dropped `BUBBLE_RIM` and made the
     plate one borderless fill layer. The plate is drawn on a plain frame with no
     backdrop and no edge (`W33` pins both).
   - The second Whispers mask is `whisper-grip.tga` — 18 × 18, three diagonal
     ticks in the bottom-right corner — the resize grip's hover-only glyph
     (`GRIP_SIZE` 18, tinted `textMeta`, hidden at rest over an invisible
     `windowBg @0` hit box; no `cardLine` outline on the grip, polish #2).
   - The third is `whisper-pencil.tga` — 32 × 32, 32bpp, white RGB + alpha with
     the ink filling its canvas — the "New whisper" pencil that replaced `+ New`
     (Layout B, PR #461 / `da7a712`): drawn at 16px inside a 24 × 24 ghost button
     in the rail's search row, tinted `textSecondary` → `textPrimary` on hover
     (`W35` pins the 16px draw, the ink fill and the tint).
   - New media rule: own or MIT-licensed art only, a notice in the module's
     `LICENSE_*`, the file listed in `MightiePack.toc`'s `## Assets` line and the
     README fence, and a spec pin on the media name / TOC entry.
2. **Shipped panel art corners.** `T.size.artCorner = 24` is the one corner
   slice the pack's own panel art is cut at (`panel-edge.tga`, `panel-fill.tga`,
   `panel-band.tga`, the sidebar, the bug popup): the `rounded.panel` token. A
   panel that cannot resolve its art keeps its flat surface — no substitute
   shape is invented.
3. **Everything else is square** (`rounded.none`): buttons, rows, cards, inputs,
   pills (16px tall rectangles), badges. `rounded: 0px` is the honest default in
   a Frame-API UI.

## Components

Component entries in the front matter use token refs and the property whitelist
(`backgroundColor`, `textColor`, `typography`, `rounded`, `padding`, `size`,
`height`, `width`); variants are separate entries (`button-ghost` /
`button-ghost-hover`). The faces below are the pack's button language: two
`T.Button` constructors (Secondary default, loud crimson) and the Whispers
chrome faces the module builds on `T.Fill` (`BUTTON_FACES` in `Window.lua`:
ghost, pin, danger, close, send), all resting on the warm shell `windowBg`.

### Buttons — the constructors

| Constructor | Rest | Hover | Where |
|---|---|---|---|
| **PrimaryButton — the quiet primary** (`button-primary`, the Send face) | fill `bubbleOut`, edge `cardLine`, label `textSecondary` / brand `text` (idle); edge `tabUnder` (gold) @0.85, label `hearthCream` (ready) | fill `goldDim @0.24` over `windowBg` (`#322717`), edge `tabUnder` (gold), label `hearthCream` | Whispers `Send` — the one gold primary, one per view (Amendment A1) |
| **PrimaryButton, loud** (`button-primary-crimson`) | fill `crimsonBg`, edge `brassEdge`, label `hearthCream` | fill `crimsonBgHover`, edge **`cardLineHover`** (gold `#DAB05D`), label `hearthCream` | `T.Button(style = "crimson")` — the pack's crimson-wax primary |
| **SecondaryButton** (`button-secondary`) | fill `cardBg` (`panel`), edge `cardLine`, label brand `text` | fill `cardBgHover` (`panelRaised`), edge `cardLineHover` (gold), label brand `accent` | `T.Button` default — settings rows, dialogs, the bubble `Retry` / `Discard` |
| **GhostButton** (`button-ghost`) | transparent over `windowBg`, no edge, label `textSecondary` | fill `tabHover` leather @0.55 (`#392919`), edge `cardLine`, label `textPrimary` | the header rail toggle and `...`, the row strip's `Read`, the search-row pencil |
| **DangerAction** (`button-danger-hover`) | Ghost rest | fill `dangerMuted @0.14` (`dangerWash`), edge `dangerMuted @0.65` (`dangerEdge`), label `textPrimary` | the row strip's `Del`, the "..." menu's danger row, the toast's `x` — separated from the safe controls by at least one non-danger button |
| **Close** (`button-close`) | fill `cardBg`, edge `cardLine`, label brand `text` | fill `dangerMuted @0.14` over `windowBg`, edge `dangerMuted @0.65`, label `textPrimary` | the header close `x` — a real pack button at rest, danger under the mouse (Amendment A1) |
| **Pin, active** (`button-pin-active`) | fill `goldDim @0.15` over `windowBg`, edge `goldDim @0.65`, label `textPrimary` | fill `goldDim @0.24` over `windowBg`, edge `@0.85`, label `textPrimary` | the row strip's `Pin` on a pinned thread |

- **A word is text.** Every face's label is `textPrimary`, `textSecondary`, brand
  `text`, or `hearthCream` — never gold, rose or danger. The danger / gold / rose
  stay on the wash and the edge as decoration: `dangerMuted` as a word on its own
  hover wash measured 3.78:1 and `goldDim` on its active wash 2.78:1, both under
  the floor, which is why the shipped faces (and `tests/whispers_window_spec.lua`
  W25 / W-02) pin the label to a text token. An earlier draft of the craft rule
  said "danger label on hover"; the shipped, tested rule is the wash, not the
  word. Gold is reserved for the primary: the ready `Send`'s `tabUnder` edge and
  `hearthCream` word.
- **Destructive controls are never dressed like safe ones**: `Del` is a ghost
  that only turns red under the mouse; the close `x` rests as a quiet pack button
  (`cardBg` + `cardLine` + brand `text`) and turns the danger wash on hover;
  neither sits immediately beside a same-styled toggle.
- **Disabled** (`T.Button` only) paints `textMuted` at `T.alpha.disabled` (0.55).
- **Pin** (`button-pin-active`): active = `goldDim @0.15` over `windowBg`, edge
  `goldDim @0.65`, label `textPrimary`; active + hover = `goldDim @0.24` wash,
  edge `@0.85`. The gold is the wash and the edge; the word stays `textPrimary`.
- **`T.Button`'s hover edge is `cardLineHover` for every style**
  (`hoverEdge = opts.edgeHover or "cardLineHover"`), and none of the three
  crimson callers (`Modules/AuctionUpgrades/Panel.lua`,
  `Modules/ProofInspector/Panel.lua`, `Window/ForagerTab.lua`) passes
  `edgeHover`. The crimson primary's edge therefore goes brass → gold `#DAB05D`
  under the mouse (and stays gold while pressed); `brassEdge` is its rest edge.
  The `T.Dropdown` danger row is a `T.Button` too, and passes its own
  `bgHover = "dangerWash"` / `edgeHover = "dangerEdge"` (the alphas live on the
  tokens).

### Send — three states

| State | Fill | Edge | Label |
|---|---|---|---|
| Idle (box empty) `button-send` | `cardBg` `#161513` | `cardLine` | brand `text` `#EAE5DA` (14.53:1) |
| Ready (box holds text) `button-send-ready` / `button-primary` | `bubbleOut` `#23171C` | `tabUnder` gold @0.85 | `hearthCream` `#F8E7BF` (14.18:1) |
| Hover, ready `button-send-hover` | `goldDim @0.24` over `windowBg` `#322717` | `tabUnder` gold @1.0 | `hearthCream` (11.98:1) |

Send is the composer box's own height (32px, and 50 / 68 as the box grows), 56px
wide, 8px gap to the box, `SEND_RIGHT_INSET = GRIP_SIZE + 4` clear of the resize
grip. It is never raw text. The idle (empty box) face has no hover: hovering a
Send that cannot fire does not repaint it.

### Bubbles

Borderless and class-tinted since Whispers polish #2 (PR #460): the plate is one
fill layer, and the fill is the speaker's class colour washed over the direction's
dark base at the direction's own alpha (`T.ClassWash`). There is **no edge** — not
a rim layer, not a backdrop, not a 1px rule — on any bubble.

| | Incoming | Outgoing | Failed outgoing |
|---|---|---|---|
| Fill | `bubbleWashIn` — the sender's class @**0.20** over `bubbleIn` | `bubbleWashOut` — the player's own class @**0.32** over `bubbleOut` | `bubbleWashFailed` — `dangerMuted` @**0.28** over the direction's base (`bubbleOut` here) |
| Fill, no class known | `bubbleIn` untouched (neutral) | `bubbleOut` untouched (neutral) | `dangerMuted @0.28` over `bubbleOut` |
| Edge | none | none | none |
| Text | `textPrimary` 12px | `textPrimary` 12px | `textPrimary` 12px |
| Shape | 8px nine-slice, one fill layer, padding 12 × 8 | same | same |

- **Whose class is whose.** Incoming wears the **sender's** class — the
  descriptor's `bubbleClassTag`, the line's own `classTag` when it carries one,
  else the contact record's. Outgoing wears the **player's own** class
  (`rt.localPlayerClassTag`, the character being played), falling back to the
  line's stored `senderClassTag` when the runtime has none. When both sides share
  a class, the deeper outgoing alpha plus the left/right side still carry it.
- **No class known ⇒ the neutral base.** A Battle.net thread, a legacy record, a
  token the client's `RAID_CLASS_COLORS` does not name: `T.ClassWash` returns the
  base fill untouched. Never a guessed class, and the outgoing side of a classless
  thread still wears the player's own class.
- **The rose is not the outgoing tint any more.** `whisperRose @0.38` was the
  pre-#460 outgoing edge; the rose now lives on the rail's unread wash / bar /
  pill, the floating icon, the toast and the focus ring (the Send states are gold
  + cream since Amendment A1). `dangerMuted` stays the failed line's wash
  (tinted, never stroked) with the "Not sent — <reason>" caption and Retry /
  Discard beneath it.
- Shrink-wrapped to the text: width = measured text + 24, minimum 48, cap **72%
  of the column**, transcript margin 12 each side. Incoming left, outgoing right.
- **Burst grouping.** Consecutive same-sender bubbles group: the name/time line
  paints on the first bubble of a burst only, 4px above it — incoming
  "Name (class colour) + Time" left-aligned; outgoing "Time + You" right-aligned
  with "You" in `textSecondary` (never a class colour). The **clock is `textTime`**
  (`textMeta` @0.45 — it dims; the name keeps full strength); `META_PART_GAP` 8
  between name and clock; `BUBBLE_GAP_IN_GROUP` 4 inside a burst, `BUBBLE_GAP` 12
  on sender switch. A system line breaks a burst.
- **Seen line.** 11px `statusGreen`, right-aligned, 4px **under** the last read
  outgoing bubble ("Seen 21:04"), on the `panelDeep` well (8.06:1).
- **System lines** (offline notices) are one centred `textMeta` line, not a
  bubble. **Failed / blocked lines** keep their actions under the bubble: failed
  ⇒ `Retry` + `Discard` plus a `textPrimary` caption "Not sent — <reason>";
  blocked ⇒ `Discard`.
- Links in bubble text are live: click opens via `SetItemRef`, shift-click
  inserts into the pack's own composer.

### Rail rows, inputs, toast, medallion

- **Rail row** (`rail-row`): 48px, 12 × 8 padding, 208 wide in a 220 rail (after
  the 12px scroll-cue gutter). The name is 12px — the contact's class colour
  when known, else `hearthCream` (the warm cream tier) — and the preview and
  clock are 11px `textSecondary` on one left x beyond the 20px status glyph
  column and the 20px class column (a 16px client class icon at
  `CLASS_ICON_TCOORDS[classTag]` through `T.ClassIcon` + a 4px gap, reserved on
  every row so names share one left edge; no icon, never a placeholder, when no
  class is known — PR #460), `PIN` in `textSecondary`, the time in a 40px right
  slot. States (Amendment A1, PR #461): rest transparent over `windowBg`; hover
  the nav's leather plate `tabHover @0.55` (`#392919`); selected a `goldDim @0.15`
  warm wash (`#292014`) + a 2px `tabUnder` gold tick; unread a `whisperRose @0.08`
  wash (`#2C1C1A`) + a 2px `whisperRose` bar + a 16px `whisperRose` count pill
  with `panelDeep` text (hidden at zero, 99+ cap). A `cardLine @0.35` hairline
  splits one row from the next, not a box around each row. A quarantine /
  unresolved (`needsResolution`) thread wears a quiet 11px `?` in `textSecondary`
  at the row's bottom-left (W-10 / W36).
- **Rail row action strip** (§2.4.4): on hover the row's bottom-right band is
  covered by an OPAQUE 144 × 24 plate — the row's own state colour pre-blended
  over the pane (`tabHover @0.55` over `windowBg`, or `goldDim @0.15` when the
  row is selected) — and three 24px buttons ride one frame level above it: `Pin`
  40 · 4 · `Read` 40 · 8 (danger gap) · `Del` 32, inset `ROW_PAD_X` 12 (strip 124
  wide). `Del` is the danger face (`dangerMuted @0.14` wash / `@0.65` edge under
  the mouse); `Pin` takes the gold active face while pinned; `Read` is a ghost.
  The unread pill hides while the strip is up and returns on leave. `Del` asks
  through the delete `StaticPopup` naming the contact.
- **Search row**: 32px tall on `panelDeep`, `cardLine` border → `whisperRose
  @0.65` on focus, placeholder `textMeta` 11px, inset 6, at (8, −8) in the rail
  and `172` wide — it ends `SEARCH_PENCIL_GAP` 8 + `SEARCH_PENCIL_SIZE` 24 short
  of the rail's right margin. **The pencil** (the old `+ New`, demoted): a 24 ×
  24 ghost button at the search row's top-right (−8, −12), the module's own
  `whisper-pencil.tga` drawn at 16px, tinted `textSecondary` at rest →
  `textPrimary` on the `tabHover @0.55` plate, tooltip "New whisper"; click opens
  the new-target strip, re-homed to the column (396 × 32 at 420, `panelDeep` +
  `cardLine`, 4px under the header, above every bubble row). The rail's empty
  state is one centred 11px `textSecondary` line — "No chats yet" (`textMeta`
  would sit on the 4.5:1 line on the warm pane).
- **Thread header** (§2.4.1): left to right the rail toggle 24 × 24 (`>` closed /
  `<` open, unread pill at its top-right while the rail is closed), the rail
  caption "Contacts" while the drawer is open, then the thread cluster — class
  icon 16 + 8 + name + the presence glyph in its reserved 32px slot — and on the
  right the "..." thread menu and the close `x` (see Layout).
- **"..." thread menu** (§2.4.2): the kit's `T.Dropdown` on the header face, 160
  wide, 24px rows: `Pin` / `Unpin`, `Mark read`, then a 1px `cardLine @0.35` rule
  (4px above, 4px below) and the danger row `Delete...` — or, for a held `+ New`
  draft, that single danger row is `Discard draft` (there is no record to pin or
  mark). The danger row rests transparent (`tabOff`) and wears the `dangerWash`
  (`dangerMuted @0.14`) wash + `dangerEdge` (`dangerMuted @0.65`) edge with a
  `textPrimary` word under the mouse; no thread → the face hides and the menu has
  no rows. One menu at a time; Escape closes it.
- **Composer**: `panelDeep` box with the same border treatment, multi-line,
  `Enter` sends and `Shift-Enter` breaks the line, blank sends nothing;
  `SetMaxBytes(800)` with the 4-part split cap. The placeholder shows only while
  the box is empty — "Enter to send" with a thread, "No chat selected" with none.
- **Toast** (`toast-card`): 280 × 48, `toastCard @0.96`, a 2px `whisperRose` left
  bar, a 24px `panelDeep` avatar, the sender at 12px `whisperRose` over the
  preview at 11px `textSecondary`, the `×` (`button-danger-hover-toast`, 18px)
  top-right. Border `cardLine` at rest → `whisperRose @0.75` hovered. Fades after
  `TOAST_SECONDS` (5).
- **Floating medallion**: a 40px disc — `panelDeep @0.94` face inside a 2px ring
  (`goldDim @0.85` at rest, `whisperRose @1.00` hovered or unread) — with the
  two-bubble glyph (back `whisperRose`, front `textPrimary`) and the unread badge
  at the top-right corner with a 1px `panelDeep` knockout rim.

### Contrast — the shipped pairs, computed

WCAG 2.x relative luminance on the stated **8-bit sRGB hex**: each wash is the
named token's 8-bit hex alpha-composited in sRGB over the base token's 8-bit hex
(channel blend in float on those bytes — no re-quantisation), which is the maths
`tests/whispers_window_spec.lua` W25 runs. The class washes blend the client's
`RAID_CLASS_COLORS` entry over the base hex at the wash token's own alpha, exactly
as `T.ClassWash` does; W33 sweeps all 13 classes. Amendment A1 (PR #461) moved the
Whispers shell onto `windowBg` (`#1B140E`), so every rail and chrome word pair
below is re-run on that base. Every **word** pair must clear **4.5:1** in every
state it can be in — the rows marked *recorded delta* are below it by an owner
ruling, not by oversight.

| Pair | Ratio | Verdict |
|---|---|---|
| `textPrimary` on `windowBg` (the warm shell) | 14.94 | pass |
| `textPrimary` on the rail states — hover `tabHover @0.55` / selected `goldDim @0.15` / unread `whisperRose @0.08` | 11.45 / 13.17 / 13.35 | pass |
| `textSecondary` on `windowBg` (rail rest, the "Contacts" caption, the rail's empty line) | 6.31 | pass |
| `textSecondary` on the rail states — hover / selected / unread | 4.83 / 5.56 / 5.63 | pass — hover is the worst word pair on the rail |
| `hearthCream` on `windowBg` / hover / selected / unread (the classless row name) | 14.89 / 11.41 / 13.13 / 13.30 | pass |
| `accent` on `windowBg` (the no-thread title "Whispers") | 8.98 | pass |
| `textPrimary` on `panel` / `cardBg` (menu field, pack cards) | 14.97 | pass |
| `textSecondary` on `panel` / `cardBg` | 6.32 | pass |
| brand `text` on `cardBg` (close `x` at rest, idle Send) | 14.53 | pass |
| brand `accent` on `cardBgHover` (Secondary hover label) | 8.19 | pass |
| `hearthCream` on `crimsonBg` / `crimsonBgHover` (loud primary rest / hover) | 9.94 / 7.77 | pass |
| `hearthCream` on `bubbleOut` (ready Send) | 14.18 | pass |
| `hearthCream` on `goldDim @0.24` over `windowBg` (ready Send hover) | 11.98 | pass |
| `textPrimary` on `goldDim @0.15` / `@0.24` over `windowBg` (Pin active / active hover) | 13.17 / 12.02 | pass |
| `textPrimary` on `dangerMuted @0.14` over `cardBg` (menu `Delete...`) / `windowBg` (close `x`) / the hover plate (strip `Del`) / `toastCard` (toast `x`) | 12.97 / 12.89 / 9.81 / 12.66 | pass — the danger face's word is `textPrimary` everywhere |
| `textSecondary` on `dangerMuted @0.14` over the hover plate (strip `Del` hovered) | 4.14 | **fail** — never a secondary word on the danger face |
| `textPrimary` on `bubbleIn` / `bubbleOut` (neutral bubble, no class known) | 14.24 / 14.23 | pass |
| `textSecondary` on `bubbleIn` / `bubbleOut` (neutral bubble) | 6.01 / 6.01 | pass |
| `textPrimary` on `bubbleWashIn` — the sender's class @0.20 over `bubbleIn`, all 13 classes | 7.50 (Priest) … 12.50 (Death Knight) | pass — the worst class clears the floor |
| `textPrimary` on `bubbleWashOut` — your own class @0.32 over `bubbleOut`, all 13 classes | 4.91 (Priest) … 10.96 (Death Knight) | pass — this pair sets the outgoing alpha ceiling |
| `textSecondary` on the class washes (worst class: `bubbleWashIn` / `bubbleWashOut`) | 3.17 / 2.07 | **fail** — never a secondary word on a class bubble |
| `textPrimary` on `bubbleWashFailed` (`dangerMuted` @0.28 over `bubbleIn` / `bubbleOut`) | 10.17 / 10.07 | pass — the failed line stays readable (`wash.dangerMuted28BubbleOut`) |
| `textSecondary` on `panelDeep` (the "You" on the outgoing meta line) | 6.72 | pass |
| `textTime` on `panelDeep` (the group clock) | 1.87 | **fail** — *recorded delta*: the clock dims by Jeremy's ruling (PR #460) |
| `textMeta` on `panelDeep` (meta, hints, placeholders) | 4.77 | pass — the floor of the palette |
| `textMeta` on `panel` / `windowBg` / `toastCard` | 4.49 / 4.48 / 4.39 | **fail** — why `textMeta` is panelDeep-only |
| `#6E6861` on `panelDeep` (the rejected metadata grey) | 3.53 | **rejected** |
| `statusGreen` on `panelDeep` (Seen line) | 8.06 | pass |
| `panelDeep` on `whisperRose` (count pill, badge) | 7.52 | pass |
| `whisperRose` on `toastCard` (toast sender) | 6.92 | pass |
| `whisperRose` on `windowBg` (the unread bar) | 7.05 | pass — a bar, never a word |
| brand `danger` `#EF4444` on `panel` | 4.85 | pass — a verdict word, still not a chrome accent |
| brand `textDim` on `panel` (legacy "off"/rank words) | 3.16 | **fail** — legacy, do not copy |
| `ledgerDim` on `ledgerBg` | 4.39 | **fail** — recorded delta in the vendored ledger pages |
| `panelDeep` on `ledgerRefused` | 2.54 | **fail** — `refused` is a pill tint, not a word surface |

**Class wash fills — the 13 `RAID_CLASS_COLORS` classes.** The fill hex is the base
blended with the class at the wash alpha (`T.ClassWash`), rounded to `#RRGGBB`;
the ratio is `textPrimary` `#EDE8E1` over that fill. Incoming at 0.20 over
`bubbleIn` `#1C1A18`; outgoing at 0.32 over `bubbleOut` `#23171C`.

| Class | Incoming fill | In ratio | Outgoing fill | Out ratio |
|---|---|---|---|---|
| PRIEST | `#494846` | 7.50 | `#696165` | **4.91** |
| ROGUE | `#494628` | 7.88 | `#695E34` | 5.29 |
| MONK | `#164831` | 8.61 | `#186143` | 6.07 |
| HUNTER | `#393F2A` | 8.98 | `#4E5338` | 6.54 |
| MAGE | `#233D42` | 9.52 | `#2C4F5E` | 7.19 |
| PALADIN | `#473138` | 9.76 | `#663D4F` | 7.38 |
| WARRIOR | `#3E3429` | 9.97 | `#574136` | 7.73 |
| DRUID | `#492E15` | 10.23 | `#693816` | 7.92 |
| WARLOCK | `#342F3B` | 10.68 | `#473954` | 8.68 |
| EVOKER | `#21322D` | 11.02 | `#283F3C` | 9.23 |
| SHAMAN | `#162B40` | 11.83 | `#18345A` | 10.32 |
| DEMONHUNTER | `#371E3B` | 12.16 | `#4C1F54` | 10.56 |
| DEATHKNIGHT | `#3E1B1F` | 12.50 | `#571926` | 10.96 |

The failed-line wash is not a class wash: `dangerMuted` `#C95858` @0.28 over
`bubbleOut` is `#51292D` — the front matter's `wash.dangerMuted28BubbleOut`
(10.07:1 for `textPrimary`); over `bubbleIn` it is `#4C2B2A` (10.17:1, recorded in
the table above). Both clear the floor with room to spare.

**Header name — the 13 `RAID_CLASS_COLORS` classes on `windowBg`.** `Win.ClassHeaderColor`
paints the thread header's name in the class colour only while that colour clears
4.5:1 on the warm shell `#1B140E` (Amendment A1, §5.2, pinned by `W-02` / `W34`);
the classes that do not fall back to `hearthCream` `#F8E7BF` (14.89:1), and the
16px class icon still carries the class.

| Class | Colour | Ratio on `windowBg` | Header name |
|---|---|---|---|
| PRIEST | `#FFFFFF` | 18.21 | class colour |
| ROGUE | `#FFF468` | 15.95 | class colour |
| MONK | `#00FF98` | 13.67 | class colour |
| HUNTER | `#AAD372` | 10.64 | class colour |
| MAGE | `#3FC7EB` | 9.18 | class colour |
| PALADIN | `#F48CBA` | 8.07 | class colour |
| WARRIOR | `#C69B6D` | 7.21 | class colour |
| DRUID | `#FF7C0A` | 7.06 | class colour |
| WARLOCK | `#8788EE` | 5.89 | class colour |
| EVOKER | `#33937F` | 4.87 | class colour — the worst class that clears the floor |
| SHAMAN | `#0070DD` | 3.78 | **fallback `hearthCream`** |
| DEMONHUNTER | `#A330C9` | 3.32 | **fallback `hearthCream`** |
| DEATHKNIGHT | `#C41E3A` | 3.12 | **fallback `hearthCream`** |

The **rail row** name paints the class colour for every known class without that
floor — the module's own recorded below-floor delta (§8.1): Death Knight (3.12
rest), Shaman (3.78) and Demon Hunter (3.32) sit under 4.5:1 in every row state
and Evoker clears at rest (4.87) only to drop to 3.73 on the hover plate; the
worst pair is Death Knight on the hover plate at 2.39:1. The header applies the
floor; the rail row keeps the class tint as a recorded delta, the icon and the
name still carrying the class.

### WoW Forever ergonomics (build 71619)

- **Five states for every surface**: empty (the transcript's centred `textMeta`
  line on the well — "No whispers yet — open Contacts and use the pencil by
  Search to start one.  /mpw hide toggles whispers in your default chat."; the
  rail's centred `textSecondary` "No chats yet"; the composer's `textMeta` "No
  chat selected" / "Enter to send"), populated / overflow (scroll, cap, pin),
  hover / selected / focus (painted, never assumed), combat-locked / disabled (no
  protected call in lockdown), error (a visible reason — a refused send shows
  "Not sent — <reason>", never a silent refusal).
- **Escape** releases an EditBox's focus cleanly and never traps movement keys;
  the composer clears focus before the window closes; combat start clears the
  focus (`CLEAR_FOCUS_ON_COMBAT_START`). Never auto-focus on an incoming whisper.
- **Persist** frame bounds and state per character in SavedVariables and restore
  on open (the Whispers window geometry and the medallion position both persist).
- **Guard** protected / hardware-event actions (`InCombatLockdown`, `pcall`
  around `SendChatMessage` / `SetItemRef`), and **never taint ChatEdit** —
  `ChatEdit_InsertLink` is never called; the composer inserts directly.
- Delete always confirms through a `StaticPopup` naming the contact.

## Do's and Don'ts

**Do**

- Do separate surfaces by tone; use a hairline only at a pane split, a row split
  or the focus ring.
- Do read every colour through `T.R(name[, alpha])` from a `T.pack` token, and
  every offset from `T.space` / the surface's named metric constant.
- Do state the type size per surface (`11px` floor, `12px` body, `13px` title —
  `15px` on the Whispers thread header's heading face — `24px` header buttons).
- Do paint every state a control can be in — rest, hover, selected, unread,
  disabled, error — and pin it in a spec (W16 for token resolution, W25 for the
  contrast floor).
- Do group consecutive same-sender bubbles, and put the Seen line under the last
  read outgoing bubble.
- Do let the speaker's class tint a bubble — `T.ClassWash(washToken, classTag)`
  over the direction's base, the neutral base when no class is known — and keep
  the bubble borderless (one fill layer, no edge token).
- Do keep destructive actions muted at rest, red only on hover, and apart from
  safe controls.
- Do check a new token against the contrast table and the 4.5:1 floor before
  registering it, and add its row here.

**Don't**

- ❌ No 1px gold/amber border around every nested frame, panel, row or bubble.
- ❌ No edge, rim, backdrop or 1px rule on a bubble — the pre-#460
  `cardLine` / `whisperRose` / `dangerMuted` outlines are gone; the fill carries
  the state (class wash, or the `dangerMuted` wash when a send fails).
- ❌ No box-in-box borders as the primary hierarchy device.
- ❌ No raw-text primary buttons (Send, Add, Confirm).
- ❌ No destructive button placed identically beside a safe toggle.
- ❌ No off-scale spacing numbers (5, 7, 11, 13, 18, 40…) and no silently
  substituted values — flag the reason instead.
- ❌ No module-local colour literals, `SetColorTexture(r, g, b)` literals,
  `SetTextColor` literals, or bare `T.craftPalette` names handed to the theme
  (the `panelDeep` white-fallback defect).
- ❌ No word label under 4.5:1 in any state (rest, hover, selected, unread,
  focus); accents stay on bars, edges and washes. `textMeta` never on `panel`,
  `windowBg` or `toastCard`; `goldDim`, `whisperRose`, `dangerMuted` never as a
  word; a `textSecondary` word never on a class wash (worst 3.17:1 incoming /
  2.07:1 outgoing) or on the danger face's hover plate (4.14:1). The only
  below-floor words are the recorded deltas: `textMeta` @0.45 as `textTime` on
  the group clock (1.87:1, Jeremy's dim-by-ruling), `ledgerDim` on `ledgerBg`
  (4.39:1, vendored parity), and the Whispers rail row's class-coloured name
  (Death Knight 3.12:1 on the pane, 2.39:1 hovered; Shaman 3.78:1; Demon Hunter
  3.32:1; Evoker 4.87:1 at rest, 3.73:1 hovered — the header applies the floor,
  the rail row does not, §8.1).
- ❌ No type under 11px (the sidebar version stamp at 9px and the vendored
  ledger's 10px column label are recorded legacy deltas, not precedents).
- ❌ No unpainted state — a hover, selected, unread, empty or error state left to
  the client default.
- ❌ No frame shadows, no blur, no corner radius faked with a tiled `edgeFile`.
- ❌ No new third-party art (own or MIT-licensed only, and it needs its licence
  notice, TOC `## Assets` entry, README fence and a spec pin).
