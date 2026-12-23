# MightiePack Calm UI — Design Document

**Date:** 2026-12-21  
**Target Addon:** MightiePack (`https://github.com/jnickles85-bit/NodeTrail`)  
**Target Client:** World of Warcraft: Forever (`Interface: 16001`, Patch `1.60.x`, Lua 5.1.5)  
**Status:** Ready for owner approval (builder review complete)

---

## 1. Intent & Why

Jeremy wants World of Warcraft: Forever to feel **more relaxed and softer** at rest while making **high-priority questing and dungeon signals jump out unmistakably** when it's time to react.

Right now, default Forever UI elements break that calm in two opposite ways:
- **Noisy or clashing chrome:** Cold navy-blue stock tooltips clash with MightiePack's warm craft aesthetic; transparent chat sits awkwardly over terrain; the Objective Tracker occupies screen space that quest-arrow addon users don't need.
- **Easy-to-miss combat signals:** Blizzard's default aggro warning is subtle; mana-using casters/healers blend into melee packs; player DoTs on the Target Frame (`Shraa Balack` screenshot) are tiny icons mixed in with everyone else's debuffs; interruptible enemy casts don't visually pop hard enough.

Rather than inventing a brand-new aesthetic from scratch (or building a 200-slider designer like Plater/ElvUI), this feature extends **MightiePack's existing warm walnut-and-gold craft identity** (`MightiePack/Theme.lua`) out into a small set of high-impact game UI surfaces, paired with soft rounded typography (**Nunito**).

It serves two audiences simultaneously:
1. **Jeremy's daily Forever play** — clean toggles and font controls in-game, with centralized palette/metric tokens in `Theme.lua` that are fast to tweak between sessions as he playtests.
2. **MightiePack's CurseForge users** — strictly **opt-in (default OFF)** with independent sub-toggles so players who already use ElvUI, MF Nameplates, BetterBlizzFrames, TSM, or Auctionator are never stepped on.

---

## 2. Goals, Non-Goals & Anti-Goals

### Goals
1. **Opt-in single MightiePack module** (default OFF in Pack Settings) exposing **6 independent sub-toggles** inside a dedicated `/mp` UI page:
   - **Fonts** (3-slot curated font picker + optional `LibSharedMedia-3.0`)
   - **Tooltips** (Smoked Walnut & Double Gold craft skin)
   - **Chat** (Smoked Walnut & Double Gold framed panel + tabs)
   - **Objective Tracker** (hide/disable toggle)
   - **Target Frame DoTs** (enlarged, separated player DoTs with crisp countdowns)
   - **Nameplates** (Calm Craft bars + caster/mana cue + role-aware aggro alert + secret-safe interruptible cast highlight + enlarged player DoTs)
2. **Respect Forever `16001` Secret Values & Combat Lockdown** — zero Lua errors on secret values, zero combat taint, verified via a read-only live `16001` probe before implementing combat-facing nameplate/aura hooks.
3. **Preserve Blizzard Edit Mode** — never move, anchor-fight, or replace Blizzard's Edit Mode HUD layout (action bars, player/target frame positions, XP bar, micro menu, bag bar).
4. **Stay 100% consistent with MightiePack's engineering invariants** — Lua 5.1.5 runtime, `Theme.lua` as the single color/token source of truth, full unit-test coverage in `tests/`, and README/TOC/Window parity.

### Non-Goals (Out of Scope for v1)
- **Town floating names:** Friendly player names and town NPC names stay WoW defaults.
- **HUD repositioning:** Never override Blizzard's Edit Mode placement.
- **Action bar overhaul:** Deferred out of v1 (may be revisited later after playtesting).
- **Per-NPC priority mob databases / allowlists & spell-specific interrupt whitelists:** Blocked inside instances by Forever `16001` Secret Values, and explicitly skipped for open world in v1 (automatic mana-bar + elite/rare cues cover both open world and dungeons consistently).
- **In-game color pickers & bar/DoT size sliders:** Deferred out of v1 — the `/mp` UI page stays minimal (6 toggles + 3-slot font/size/outline pickers), while palette colors and bar/icon dimensions live in `Theme.lua` for fast iteration between sessions.
- **Custom nameplate / unit-frame replacement from scratch:** We skin and overlay Blizzard's native frames in-place rather than replacing secure unit frames or nameplate templates.
- **Power-user layout designer:** No drag-and-drop widget editor or hundreds of per-element sliders.

### Anti-Goals (Failure Conditions)
- **Stepping on existing MightiePack users:** Any UI, font, chat, tooltip, tracker, or nameplate change occurring while the module (or that sub-toggle) is OFF is a failure.
- **Combat taint or secret-value errors:** Any `ADDON_ACTION_FORBIDDEN`, `attempt to compare/index (a secret value)`, or protected-frame mutation during `InCombatLockdown()` is a failure.
- **Unreadable chat:** Recoloring or lightening the chat backdrop in a way that washes out WoW's default chat channel colors (white `/say`, yellow system/auction, pale blue party, green guild, red yell, pink whisper) is a failure.
- **Second color palette:** Hardcoding inline RGB literals outside `MightiePack/Theme.lua` (which breaks `tests/theme_tokens_spec.lua`).
- **Breaking reload-to-restore:** Disabling the module (or any sub-feature that hooks Blizzard frames/fonts) must cleanly prompt a UI reload (matching MightiePack's existing Pack Settings rule) and leave zero lingering changes after reload.

---

## 3. Technical Constraints (Forever `16001` & MightiePack Repo)

1. **Runtime & Packaging:**
   - Lua **5.1.5** semantics only; all specs in `tests/` must pass under `lua5.1`.
   - Every shipped `.ttf` font and texture must be declared in `MightiePack/MightiePack.toc` under `## Assets:` and be legally redistributable on CurseForge (OFL / open license with license text included).
   - `tests/audit_round2_player_spec.lua` checks parity between `README.md`, `MightiePack.toc`, `Window.lua`, and files on disk; `tests/theme_tokens_spec.lua` forbids inline RGB triples; `tests/no_nodetrail_keys_spec.lua` guards SavedVariables naming.
   - `C_AddOns.GetAddOnMetadata` / guarded `pcall` helpers (never assume legacy globals exist).
2. **Secret Values (`16001` / 12.0 Engine):**
   - Always check `issecretvalue and issecretvalue(v)` **before** any comparison, arithmetic, table lookup, or `tostring(v)` (matching `Modules/Touchstone/Probe.lua`).
   - Inside dungeons/raids/PvP, `UnitGUID`, `UnitName`, `UnitDetailedThreatSituation` percentages, aura spell IDs/durations, and `notInterruptible` can be Secret Values.
   - Interruptible cast highlights must use Blizzard's C++-side secret sinks (e.g., `Region:SetAlphaFromBoolean(notInterruptible, 0, 1)`) so the engine toggles visibility without Lua ever branching on the secret boolean.
   - DoT countdowns rely on Blizzard's native cooldown/aura timer rendering rather than Lua arithmetic on secret expiration times; optional `<3s` border color shifts are included **only if** the live `16001` probe confirms a secret-safe duration curve API (`C_CurveUtil`) works for unit auras in instances.
3. **Combat Lockdown (`InCombatLockdown()`):**
   - Never call `Show`, `Hide`, `SetPoint`, `SetSize`, or reparent protected Blizzard frames (such as `ObjectiveTrackerFrame`, secure unit frames, or protected nameplate containers) during combat; defer to `PLAYER_REGEN_ENABLED` (same pattern as `Modules/XpOverlay/Core.lua`).
4. **Role Source:**
   - Role-aware nameplate aggro reads MightiePack's existing character role (Tank vs. non-Tank) from Touchstone's role system, with a safe fallback to non-Tank ("warn when mob is on me") if Touchstone is disabled or role is unset.

---

## 4. Approaches Considered

| Approach | Summary | Trade-offs |
|---|---|---|
| **1. One Opt-In UI Module with 6 Sub-Toggles + Live Probe (Picked)** | Single default-OFF module registered in `Modules.lua`, one dedicated `/mp` UI settings page, 6 isolated sub-files (`Fonts`, `Tooltips`, `Chat`, `ObjectiveTracker`, `TargetDots`, `Nameplates`) skinning Blizzard's native `16001` frames in-place across 2 waves (Wave 1 Chrome → Live Probe → Wave 2 Combat). | Keeps Pack Settings tidy; puts all toggles + 3-slot font controls on one page; low maintenance across Forever patches; easiest to pivot later (splitting into 6 modules, a standalone addon, or swapping `Nameplates.lua` to custom frames). Works within Blizzard's base nameplate layout. |
| **2. Six Separate Top-Level MightiePack Modules** | Register each of the 6 features directly as its own row in Pack Settings (`Options.lua`). | Reuses existing Pack Settings rows directly, *but* bloats Pack Settings from ~2 rows to 8+ and splits controls (checkboxes in Pack Settings vs. font pickers/sliders on a separate page). |
| **3. Full Custom Nameplate Replacement (Platynator-Style)** | Hide Blizzard's nameplate visuals and draw custom MightiePack nameplate frames from scratch alongside chrome modules. | Maximum pixel-level layout freedom, *but* high maintenance risk whenever Blizzard tweaks Forever `16001` Secret Values or secure aura containers, and unnecessary since Blizzard's Edit Mode & bronze Target Frame are already liked. |

**Why Approach #1 was chosen:** Lowest maintenance risk on `16001`, cleanest UX inside MightiePack, immediate delivery of zero-risk Wave 1 chrome while de-risking Wave 2 with a real `16001` probe, and lowest pivot cost in every direction (including splitting into a standalone addon later like `NodeTrail`).

---

## 5. Decided Design Details

### 5.1 Module Organization, Defaults & Rollout Waves
- **Registration:** One opt-in module in `MightiePack/Modules.lua`, **default OFF** in Pack Settings.
- **Sub-Toggle Defaults on First Opt-In** *(Designer Call)*: When a player opts in and turns the master UI module ON, the 5 visual/combat sub-toggles (**Fonts**, **Tooltips**, **Chat**, **Target Frame DoTs**, **Nameplates**) default **ON** so enabling the module delivers an immediate calm UI, while **Hide Objective Tracker** defaults **OFF** so players without a quest-arrow addon aren't surprised by their tracker disappearing.
- **UI Page (Minimal v1):** Dedicated sidebar entry in `MightiePack/Window.lua` hosting:
  - Master module status / quick link to enable,
  - Six independent sub-toggles (turning off a hooked surface prompts the standard MightiePack reload confirmation),
  - The 3-slot Font controls (font dropdown, size, outline per slot). No color pickers or bar-size sliders in v1 — colors and bar metrics live in `Theme.lua`.
- **Two-Wave Implementation:**
  - **Wave 1 (Chrome & Typography — Zero Secret-Value Risk):** Module scaffold + `/mp` UI page + Fonts + Tooltips + Chat + Objective Tracker.
  - **Live `16001` Probe (Gate between Wave 1 and Wave 2):** Read-only diagnostic slash command (following `Modules/Touchstone/Probe.lua`) writing `issecretvalue`-safe snapshots to SavedVariables from both open world and a live Forever dungeon:
    - `UnitThreatSituation("player", unit)` return values and secretness on nameplates in dungeons,
    - `UnitPowerType(unit)` return values and secretness on dungeon mobs (verifying mana-caster cue),
    - `UnitCastingInfo` / `UnitChannelInfo` `notInterruptible` secretness + `Region:SetAlphaFromBoolean` support on `16001`,
    - Exact child region names/paths on Blizzard's `16001` `CompactUnitFrame` nameplates (health bar, cast bar, name text, native player-debuff container) and `TargetFrame` debuff pool (including whether in-place reordering of `TargetFrame` debuffs is safe during dungeon combat),
    - Whether `C_CurveUtil` supports secret-safe expiring-DoT visual cues in dungeons.
  - **Wave 2 (Combat Clarity — Probe-Verified):** Target Frame DoTs + Enemy Nameplates.
  - **Wave 2 Probe Fallback Policy:**
    - *`TargetFrame` debuff promotion:* If the live probe shows Blizzard blocks or taints in-place reordering of `TargetFrame`'s native debuff grid during combat, `TargetDots.lua` falls back to a **dedicated enlarged player-DoT overlay row** (`HARMFUL|PLAYER`) anchored cleanly to `TargetFrame` (accepting that Blizzard's small native icons may remain underneath).
    - *Threat / power cues* *(Designer Call)*: If `UnitThreatSituation` or `UnitPowerType` returns secret values inside dungeons, those specific cues fail closed via `issecretvalue()` and gracefully degrade to wherever the client keeps them non-secret (e.g., open world) rather than raising Lua errors.

### 5.2 Visual System (All Tokens Added to `MightiePack/Theme.lua`)
- **Surface Style (Decided — Option A: Smoked Walnut & Double Gold):**
  - Background fill: `woodDeep` (`#1B140E`) at ~94% alpha.
  - Outer border: `gold` (`#DAB05D`, 1px).
  - Inner recessed hairline: `goldDim` (`#7A6233`, inset inside a 2px dark gap) to match MightiePack's title/header bar 1:1.
- **Combat Palette (Decided — Option A: Calm Craft, Loud Alerts):**
  - Normal enemy nameplate bar (at rest): muted terracotta (`#9E473F` / `#7D332C`), quiet `goldDim` (`#7A6233`) border, warm cream (`#F8E7BF`) text.
  - Mana-using caster/healer enemy bar: calm steel-blue (`#4B6D9E` / `#375178`), muted steel border (`#6E8CB8`), subtle caster/mana indicator.
  - Elite / Rare enemy cue: subtle warm antique-gold border highlight (`#DAB05D`) / rank badge layered cleanly on top of either melee or mana-caster bar color.
  - Role-aware aggro warning: bright crimson-red bar shift + pulsing red border (`#EF4444` / `#FCA5A5`) + unmistakable `!` alert tag.
  - Interruptible enemy cast: warm gold pulsing glow (`#F6D17A` / `#FFF3C4`) around the nameplate + crisp amber-gold castbar (`#D97706` → `#FBBF24`) directly beneath.
  - Player DoT icons: bold `gold` (`#DAB05D`) border, crisp outlined countdown text in chosen nameplate/UI font; optional warm amber expiring border (`#F59E0B`) if `16001` probe confirms secret-safe support.

### 5.3 Feature-by-Feature Behavior

1. **Fonts (`Fonts.lua`)**
   - **Ownership & Decoupling Rule** *(Designer Call)*: `Fonts.lua` is the **sole owner** of font overrides across all 3 slots:
     - When `Fonts = OFF`, **zero fonts are changed anywhere** — even if `Tooltips`, `Chat`, `TargetDots`, or `Nameplates` are ON (those skins preserve Blizzard's default fonts).
     - When `Fonts = ON`, each of the 3 slots applies independently to its domain regardless of whether the corresponding walnut/combat frame skin is ON. Setting any individual slot to `Blizzard Default` leaves that surface's font completely untouched (so users running Plater or Prat can keep their own nameplate or chat fonts).
   - **Bundled OFL `.ttf` pack in `MightiePack/Fonts/`:**
     - `Nunito` (default soft rounded font)
     - `Comic Neue` (soft playful Comic-Sans cousin)
     - `Fredoka` (plump friendly rounded)
     - `Quicksand` (airy light rounded)
     - `EB Garamond` (already shipped in `MightiePack/Fonts/EBGaramond-SemiBold.ttf`)
     - Plus `Blizzard Default` (passthrough / no override).
   - **Optional `LibSharedMedia-3.0` detection:** If `LibStub` + `LibSharedMedia-3.0` are already loaded by another addon, include their registered fonts in the dropdown automatically (no bundled library required).
   - **3 Independent Slots** (each with Font, Size adjustment/offset, and Outline choice: None / Thin Outline / Thick Outline):
     1. **UI & Tooltips** — Blizzard UI font objects (`GameFontNormal*`, `GameTooltipText`, `GameTooltipHeaderText`, etc.).
     2. **Chat** — Chat frames (`ChatFrame1..N` font strings).
     3. **Nameplates & Numbers** — Nameplate name/health/cast text, Target DoT countdowns, and load-time world/damage font globals where supported (`NAMEPLATE_FONT`, `DAMAGE_TEXT_FONT`, with clear note that world/damage text changes take effect on `/reload`).

2. **Tooltips (`Tooltips.lua`)**
   - Skins `GameTooltip` (and standard item/comparison tooltips such as `ItemRefTooltip`, `ShoppingTooltip1/2`) in-place with the **Smoked Walnut & Double Gold** backdrop (`Theme.lua`), warm parchment body text, and soft health-bar cavity (`barCavity` + `goldDim` border). Font styling is left to `Fonts.lua`'s UI & Tooltips slot.
   - Coexists cleanly with Touchstone, Forager, OffSpec, and Auctionator/TSM tooltip lines (never strips or rebuilds tooltip text lines).

3. **Chat (`Chat.lua`)**
   - Frames the active chat window(s) with the **Smoked Walnut & Double Gold** backdrop and matching walnut/gold tabs (`wood` `#37281A` active tab with `gold` border, recessed `woodDeep` idle tabs). Font styling is left to `Fonts.lua`'s Chat slot.
   - **Never recolors WoW's chat channels** so white, yellow, blue, green, red, and pink text remain crisp against dark walnut.

4. **Objective Tracker (`ObjectiveTracker.lua`)**
   - Simple toggle to hide/disable `ObjectiveTrackerFrame` (for players relying on quest-arrow addons).
   - Strictly guarded by `InCombatLockdown()` (if toggled in combat, defers until `PLAYER_REGEN_ENABLED`) and cleanly restores when toggled back ON or disabled.

5. **Target Frame DoTs (`TargetDots.lua`)**
   - Leaves Blizzard's Forever bronze `TargetFrame` artwork, portrait, health/mana bars, and Edit Mode position completely untouched.
   - Promotes **the player's own DoTs/debuffs** ahead of other players' debuffs, enlarged (e.g., ~28px vs. ~17px for others' debuffs), framed with a crisp `gold` border, and styled with bold outlined countdown text (using `Fonts.lua`'s Nameplates & Numbers slot when Fonts is enabled).
   - If the live `16001` probe finds in-place debuff reordering unsafe/blocked in combat, renders a **dedicated enlarged player-DoT overlay row** anchored cleanly to `TargetFrame` instead.

6. **Nameplates (`Nameplates.lua`)**
   - **Enemy nameplates only** (out questing and in dungeons); friendly player/NPC town names are left untouched as WoW defaults.
   - Skins Blizzard's native `CompactUnitFrame` enemy nameplates in-place using the **Calm Craft, Loud Alerts** palette (font styling owned by `Fonts.lua`'s Nameplates & Numbers slot):
     - **Base calm state:** Muted terracotta bar, quiet `goldDim` border, clean percentage/health styling.
     - **Automatic priority cues (identical in open world & dungeons):**
       - *Mana-using casters/healers:* Non-secret `UnitPowerType(unit)` mana check tints mana-using enemies calm steel-blue with a subtle caster/mana tag.
       - *Elites & Rares:* `UnitClassification(unit)` adds a subtle antique-gold trim/badge so elites and rares stand out cleanly without an allowlist to maintain.
     - **Role-aware aggro** *(Solo/Pet Guard: Designer Call)*:
       - **When active:** Fires only when the player is in a group (`IsInGroup()`) **or** has an active pet (`UnitExists("pet")`) so solo Hunters/Warlocks get pet-aggro clarity while pure solo questing stays completely calm (no nonstop red alarm on every solo mob).
       - **Role flip:** Reads MightiePack's Touchstone role:
         - *Non-Tank (DPS / Healer):* Urgent pulsing red border + `!` marker when threat status indicates pulling / holding aggro on the mob.
         - *Tank:* Urgent pulsing red border + `!` marker when threat status indicates *not* tanking or losing threat on an engaged mob.
     - **Interruptible cast highlight:** Attaches a warm-gold pulsing glow frame to the nameplate driven by Blizzard's C++-side secret-safe sink (`SetAlphaFromBoolean(notInterruptible, 0, 1)`) whenever an enemy is casting *any* interruptible spell, paired with a crisp styled castbar.
     - **Player DoTs on nameplates:** Enlarges and styles Blizzard's native player-debuff icons above the enemy nameplate bar with bold outlined countdown numbers so multi-dot pulls remain readable without clicking every mob.

---

## 6. What's Left to the Builder

- **Module display name & slash command** (e.g., `"Calm UI"` or `"Interface"` and `/mp ui`).
- **SavedVariables schema** under `MightiePackDB` (respecting `tests/no_nodetrail_keys_spec.lua` and safe corruption/defaults repair).
- **Exact `Theme.lua` token names** for the new combat palette entries (muted terracotta, steel-blue caster, aggro crimson pulse, kick gold glow) and exact pixel metrics (bar height, border insets, icon sizes, pulse frequency).
- **Exact WoW hook wiring** for `TargetFrame` debuffs, `CompactUnitFrame` nameplates, `GameTooltip` NineSlice/backdrop, `ChatFrame` backdrop/tabs, and `ObjectiveTrackerFrame` hide/restore — informed by the Wave-1-to-Wave-2 live `16001` probe.
- **Exact `.ttf` weight selection** within the 4 OFL families (e.g., `Nunito-Bold.ttf` or `Nunito-SemiBold.ttf`) for optimal WoW bitmap rendering clarity at small sizes.
- **Unit-test harness extensions** in `tests/support/fakeui.lua` and `tests/support/wowclient.lua`, plus new Lua 5.1.5 spec files covering secret-value guards, combat deferral, role-aware aggro flipping, opt-in default-OFF invariance, and `Theme.lua` token compliance.
- **Future action-bar polish** (explicitly deferred out of v1).
