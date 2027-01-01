# MightiePack — Touchstone (and the NodeTrail hand-over)

MightiePack is an umbrella addon for WoW Forever Classic (Interface 16001). It
ships **six switchable modules** — **Touchstone** (gear upgrade advice; formerly
StatForge), **Forager** (where to find herbs, ore, cloth and leather), **On the
Grind** (a session loot ledger), **Node Sparkles** (the herb or ore node in front
of you), **Whispers** (every whisper in one messenger window) and **Town List**
(the rested-zone shopping list, `/shop`) — and
the one window they live in, which also carries the home dashboard, the gear
radar, dungeon loot-roll badges, off-spec hints, quest-reward marks and the
turn-in XP overlay. It holds the door open for **NodeTrail**, which is its own
addon again: the herb and skinning recorder with route guidance now lives in the
`NodeTrail` folder.

**If you gathered herbs or skinned beasts while NodeTrail was part of this pack,
your history comes with you into the NodeTrail addon.** See
[NodeTrail moved out](#nodetrail-moved-out) — it takes one login.

## Install
1. Install the `NodeTrail` addon if you want the recorder (it is a separate
   download now).
2. Copy the `MightiePack` folder into the client's AddOns folder.
3. If you are coming from an older pack, keep both installed and **enabled for
   one login** — that login is what carries your history over to NodeTrail.
   After it, you can delete either one you do not want.
4. Remove any old standalone `Touchstone` folder: it defines the globals the
   pack's vendored copy uses (`StatForge` / `StatForgeDB`), and two copies must
   never write `StatForgeDB`.
5. GatherMate2 is optional.

## NodeTrail moved out

NodeTrail (herb routes, herb tooltips, Alchemy recipe uses, the skinning
recorder and its farming circles) is a **separate addon** now. This pack does
not ship its files, does not answer `/nt`, and does not start its recorder.

It does keep **one thing**: the `NodeTrailDB` declaration in its TOC. Saved
variables are stored by the game in one file per addon, so a history that was
recorded while NodeTrail lived here is in `MightiePack.lua`. That declaration is
what makes the game load it, and it is what lets the NodeTrail addon take the
history over on the first login with both installed — it then writes it to
`NodeTrail.lua` and owns it from there. The pack reads and writes **no key** of
that store (`tests/no_nodetrail_keys_spec.lua` pins that), and the declaration
comes out in a later release, once nobody is migrating any more.

What that means for you:

* Keep MightiePack installed **and enabled** for the first login after you
  install NodeTrail. Then `/nt migrated` in NodeTrail shows what was carried
  over and whether anything is missing.
* If you delete this pack *before* that login, the game never loads
  `MightiePack.lua` — nothing is deleted, but no addon can read it either.

## Modules

Six modules can be switched on and off in Pack Settings, and all six are **on by
default** — a fresh install works out of the box; untick one if you don't want it.

| Module | Description | Default |
|--------|-------------|---------|
| Touchstone (formerly StatForge) | Gear upgrade advice (vendored Touchstone 0.8.3) | On |
| Forager | Where to find herbs, ore, cloth and leather: a sourced zone guide plus your own remembered finds, shared across your characters | On |
| On the Grind (`OnTheGrind`) | Session loot valuation ledger: prices every drop from Auctionator or TSM, shows gold/hour live, saves sessions to history; changing the price source mid-session reprices the open session, unsellable drops (no market or vendor price) are left out, and the running session + window survive `/reload`. Its own small floating window (collapsible to a one-line strip), opened with `/otg` | On |
| Node Sparkles (`NodeSparkles`) | Sparkles at the herb or ore node in front of you (the game's soft interact target, up to 15 yards): green for herbs, orange for ore. Turns on soft interact targeting and its nameplate; your own values for those settings are saved first and put back when the module is turned off. Hidden in combat and in instances | On |
| Whispers (`Whispers`) | Every character and Battle.net whisper in one messenger window: account-wide history shared across your characters, unread badges, AFK/DND status, and an opt-in "hide from the default chat" (GM/DEV-flagged lines are never hidden) that lets the module's own sound cover the cue. `/mpw` toggles the window; its chat-bubble transcript, contacts rail, composer and thread controls live in the window, a draggable floating speech-bubble button (unread badge, shift-click marks all read) sits at the screen edge, and a new whisper shows a short toast preview beside it. The window is a conversation column (~420 wide) with a collapsible contacts rail (220 wide, a drawer behind a hairline): a thread header with the rail toggle, the contact's class icon and name and a `...` thread menu, Tab toggling the rail while you are typing, the rail auto-opening when another thread has unread (never in combat), a pencil in the search row to start a new whisper, and Pin / Read / Del on a rail row's hover strip. Its surfaces follow the MightiePack theme (the pack's warm panel browns around the dark transcript well; gold reserved for the primary Send). The window size, position and rail state are saved per character. **Between two MightiePack clients** it also speaks its own addon channel (prefix `MPWH`, whisper channel): a contact whose client answers the hello handshake carries the `(Uses MP)` header badge (otherwise the header shows the `(Invite)` hint, and presence expires when they go quiet), their read confirmation is a true Seen receipt, `typing…` shows in the header and the contact's rail row while they type, reactions travel between clients, and a long whisper reassembles into ONE message on the receiving pack client — every contact without the pack keeps the plain-text fallback exactly as before. Two switches on the Settings page govern it (true Seen receipts, typing indicators, both on by default; off sends nothing on the channel), `/mpw comm` prints the channel's counters, and while the game restricts addon whisper traffic (boss encounters, chat lockdown) the module steps aside so whispers fall through to the default chat. On by default; refuses to run while the standalone WhisperMessenger addon folder is installed (two copies would double-record every whisper). Its third-party notices (WhisperMessenger, MIT) live in `MightiePack/Modules/Whispers/LICENSE_WHISPERS`. **Bundle A-2 adds per-contact data and the thread header:** the right-click contact menu carries **Mute / Unmute** (a muted thread still receives whispers, collected silently — no unread pill, no alert, no toast, no auto-open), **Notify when online** (a checkbox: one quiet `<name> is now online.` chat line on an offline → online transition, driven by the client's friend events and /who answers), **Set nickname…** and **Edit note…** (small input dialogs; the nickname overrides the rail row and the header title while the real name stays reachable on the header's second line and the rail tooltip; a note shows right-aligned in the header as `Note: Brother`), and **Export conversation** (the thread's `[time] sender: text` lines into the pack's Ctrl+C copy popup); the header's second line also shows **level, race, class** (the level in its quest-difficulty colour) and **presence** (`Online` / `Offline – last online <duration>`) from quiet, cached **`/who`** lookups behind the **Look up players with `/who`** Settings toggle (on by default; one lookup per 5 s, one per name per 10 minutes, a cached line stale-outs after 10 minutes, never asked in combat or chat lockdown, unknown stays unknown); the Seen line names the character that sent the line (`Seen 9:41 PM — You – Mightie`), and a thread belonging to another of your characters opens read-only (`Another character's history — read-only.`, composer hidden, send refused) | On |
| Town List (`TownList`) | The rested-zone shopping list: one-off buys, restock targets (keep at least N in your bags, per character) and free-text notes. Its own small floating window pops when you enter a rested zone (an inn) and something is actionable — silent when nothing is — opened any time with `/shop` or `/mp shop`; dismissed it stays closed in that zone. Settings carry an "Auto-open in rested zones" toggle (default on). Keeps its own store in `MightiePack_TownListDB` | On |

The rest ships inside the window, on the pages below, with a switch of its own
where it has one:

| Feature | Where it lives | Default |
|---------|----------------|---------|
| Home | `HEARTH` → **Home** — portrait, XP bar, gold, bag space, professions, suggestions | on, no switch |
| Upgrades, Log, Settings | `TOUCHSTONE` group — the vendored body's own pages | with Touchstone |
| Gear Radar | `TOUCHSTONE` → **Gear Radar** — weakest slots and the live Stat Focus strip | with Touchstone |
| Lookup | `FORAGER` → **Lookup** — the Forager answer page | with Forager |
| Dungeon loot-roll badges | upgrade arrow on the Group Loot roll icon | on — "Dungeon loot roll badges" |
| Quest reward marks | Main-spec arrow on reward buttons | on, with Touchstone |
| Off-spec badges | `OS+` pills on reward buttons and roll icons | on — "Quest reward off-spec badges" |
| Turn-in XP overlay | gold turn-in segment on the XP bar, with its upgrade lines | on — "Turn-in XP overlay" |
| Off-spec hints | tooltip and roll lines for a chosen second spec | off — `/mp offspec` |

Every judging feature — the roll badges, the reward marks, the XP overlay's
upgrade lines, Gear Radar — reads Touchstone's verdict. With Touchstone off
they have nothing to say, and say nothing.

Touchstone's files are generated into `MightiePack/Modules/Touchstone/` by
`tools/sync_touchstone.py` from the pinned StatForge commit, plus anchored
fold edits and post-copy patches under `tools/touchstone-patches/`. Do not
hand-edit the vendored files without adding or updating a patch — a re-sync
would drop an unanchored change (including the ChestAdvisor secret-values
guard). The module refuses to run while the standalone `Touchstone` addon
folder is installed. Remove that folder and reload to use the vendored copy.

## Slash commands

Aliases: `/mp` = `/mpack` = `/mightiepack`. Touchstone (formerly StatForge)
registers `/touchstone`, `/sf`, and `/statforge` on one handler, and `/ts`,
`/up`, `/upgrade`, and `/chestadvice` on the advisor handler. Commands marked
**(diag)** are diagnostics.

| Command | Description |
|---------|-------------|
| `/mp` or `/mp options` or `/mp config` | Open the MightiePack window on its **Pack Settings** tab |
| `/mp status` | Print pack version, interface, client build, and module on/off state, plus the source layer's counters |
| `/mp why [itemlink]` | Open the floating **Why? Proof Inspector** for a pasted item link or the item under your cursor |
| `/mp source <itemlink\|id>` | Where this client says an item comes from — an observation with a count and a date, a cited shipped row, or a named refusal. `/mp source audit` counts how much of what you carry the pack can explain; `/mp source probe` reads both loot-source call shapes on an open window and records nothing; `/mp source loot` re-reads the open loot window |
| `/mp texcheck` **(diag)** | Report which Phase 2 art textures this client carries, per art slot |
| `/mp bug` | Open the bug report popup (no upload — copy and paste into Discord) |
| `/mp idea [area]` | Open the idea popup (optional area: nodetrail, touchstone, skinning, general) |
| `/touchstone` (aliases `/sf`, `/statforge`) | Open the MightiePack window on its **Touchstone** tab |
| `/touchstone options` | Open Touchstone on the Settings tab |
| `/touchstone diag` or `diagnostics` **(diag)** | Open the Touchstone diagnostics panel |
| `/touchstone doctor` **(diag)** | Print the diagnostics report and open the panel |
| `/touchstone probe` **(diag)** | Run the deep probe into SavedVariables |
| `/touchstone probe reset <spec>` **(diag)** | Clear the learned pool floors for one spec (e.g. `PALADIN.holy`) |
| `/touchstone stats <itemlink>` **(diag)** | Print this client's `C_Item.GetItemStats` pairs for a pasted link |
| `/ts` (aliases `/up`, `/upgrade`, `/chestadvice`) | Open the MightiePack window on its **Touchstone** tab |
| `/ts help` | Print the advisor command list |
| `/ts scale <0.5-1.5>` | Window scale (also the Settings slider; saved across `/reload`) |
| `/up role <melee\|spell\|clear>` | Record the focus role for a hybrid class |
| `/up context <leveling\|dungeon\|raid>` | What the advice is judged for (persisted per character; default leveling) |
| `/up posture <survival-first\|balanced\|threat-first>` | Tank posture for a Protection paladin: how a threat loss may veto or a threat gain may promote (persisted per character; default balanced) |
| `/up talents` | Show the talent trees Touchstone reads and what Auto picked (read-only) |
| `/up spec [key\|name\|auto]` | Which spec Touchstone scores gear for (overrides talents and `/up role`) |
| `/up tooltip <on\|off>` | Item-tooltip verdict line (default on) |
| `/up detail <full\|compact\|upgrades>` | How much the tooltip shows (default full) |
| `/up toast <on\|off>` | "Upgrade found!" toast (default on) |
| `/up toast lifetime <seconds>` | Toast lifetime, 1–30 (default 3.5) |
| `/up toasts` or `/up testtoast` **(diag)** | Raise one "Test Upgrade" toast now |
| `/up toastdebug [on\|off\|dump]` **(diag)** | Trace every toast transition with timestamps |
| `/up glyphs <on\|off>` | Colorblind-safe marker glyphs (default on) |
| `/up bagmark <on\|off>` | Green up-arrows on upgrades in your bags, the bank and quest rewards (default on) |
| `/up reset` | Restore display defaults and clear a chosen Gear-for spec; does not clear `/up role` or the log |
| `/up log` / `/up log clear` | Disagreement log (items you equipped that were not called an upgrade) |
| `/up rescan` | Re-scan bags now |
| `/up probe` **(diag)** | Run the Phase D probes (read-only) |
| `/up diag` **(diag)** | Write a SavedVariables + global diag record; print rows to chat |
| `/mpw` | Whispers: toggle the messenger window (the floating speech-bubble button toggles it too; shift-click that button marks every conversation read) |
| `/mpw hide <on\|off>` | Whispers: hide whispers (and the AFK/DND status lines) from the default chat; GM/DEV-flagged lines are never hidden |
| `/mpw reply` | Whispers: open the most recent incoming whisper's conversation |
| `/mpw perf` **(diag)** | Print the Whispers session counters and stored-message count |
| `/mpw comm` **(diag)** | Print the MightiePack comm channel status: prefix registered, live pack peers, sent / received / dropped counters, restricted state |
| `/mpw clear` | Whispers: remove the active conversation |
| `/shop` or `/mp shop` | TownList: open the shopping list (`toggle`, `open`, `close`, `auto on\|off`, `all`, `clear`, `probe`) |

Retired Touchstone words (`/touchstone export`, `/touchstone gear`) print that
those features are retired; they are not silently ignored. The retired pack
words `/mp herbs` and `/mp skinning` (and `/mp skindiag`) answer the same way:
they moved out of the pack with NodeTrail, and the reply says so.

## Options
- Open with `/mp`, `/mpack`, or `/mightiepack` — the window opens on Pack Settings.
- The sidebar is grouped, in this order:
  - **HEARTH** → Home
  - **TOUCHSTONE** → Upgrades, Log, Settings, Gear Radar
  - **FORAGER** → Lookup
  - **INTERFACE** → Calm UI
  - **Pack Settings**, pinned to the foot of the sidebar rather than stacked with
    the groups
- Home, the four Touchstone pages and Gear Radar are pages *inside* the Touchstone
  tab rather than separate tabs; Lookup is the Forager tab.
- Tick a module: turns on immediately, no reload.
- Untick: confirm popup "Turn off <module>? This needs a UI reload." OK saves it off and runs ReloadUI(); Cancel (or Escape) keeps it on and re-ticks the box.
- `/up`, `/upgrade`, `/chestadvice`, `/ts`, `/touchstone`, `/sf`, `/statforge` open the window on Touchstone.
- `/nt` and `/nodetrail` belong to the separate NodeTrail addon. `/mp skindiag` is retired and answers where those diagnostics went.
- `/otg` toggles the On the Grind window (`/otg start|pause|new|show|hide|collapse|status` for the rest).
- `/mpw` is Whispers' own command (see the slash table): `/mpw hide on|off` turns the default-chat hiding on or off, `/mpw reply` opens the latest incoming whisper, `/mpw perf` prints the counters, `/mpw comm` prints the comm channel status (peers, counters, restricted state) and `/mpw clear` removes the active conversation. Whispers keeps its own settings in `MightiePackWhisperDB` / `MightiePackWhisperCharDB`, apart from the pack's other stores — and its user-facing settings are on the Pack Settings page in the WHISPERS section: hide from the default chat (the same switch as `/mpw hide`, either one moves the other), open on an incoming whisper, open when I whisper, the incoming and sent sounds, the taskbar flash, true Seen receipts and typing indicators (both for contacts who also run MightiePack), **Look up players with `/who`** (the cached header lookup, on by default), and how long whisper history is kept (one days control; pinned conversations are kept). Changes apply immediately. Its floating speech-bubble button sits at the right screen edge on first launch (drag it anywhere; the position is saved per character), shows a badge with the total unread and toggles the window on click — a shift-click marks every conversation read — and a new whisper from a chat that is not open shows a short toast preview beside it (never in combat). **Moderation:** right-click a contact to **Block for 1 day / 1 week / Block forever** — or **Unblock** once blocked; a blocked player's whispers are dropped at ingest, their existing thread opens read-only (`Blocked — unblock this player to chat.`) and sends are refused; Settings lists the live blocks (**Blocked players**, with time left or `forever`) beside an **Unblock** button. The **keyword filter** (Settings under WHISPERS: add box + Add / Enter, one **Remove** per rule) hides incoming **channel-chat only** lines containing a rule — plain case-insensitive substring, never whispers or guild/officer/party/raid — and stands down during boss fights / PvP (fails open). There is no Requests tab: the tab bar is Whispers | Groups | Channels, and a stranger's whisper opens a normal thread, counts unread and alerts as usual.
- `/shop` (or `/mp shop`) opens the TownList shopping list — `/shop add <item, qty, or note>` quick-adds a row, `/shop auto on|off` sets the "Auto-open in rested zones" toggle (also a Pack Settings sub-option under the Town List row), `/shop all` peeks the done rows, `/shop clear` clears done rows and `/shop probe` prints its diagnostics. The list keeps its own store in `MightiePack_TownListDB`.

## Layout
Shipping addon (the CurseForge zip contains this folder only):

```
MightiePack/MightiePack.toc
MightiePack/Bindings.xml
MightiePack/BugReport.lua
MightiePack/Core.lua
MightiePack/ErrorHandler.lua
MightiePack/Fonts/ComicNeue-Bold.ttf
MightiePack/Fonts/EBGaramond-SemiBold.ttf
MightiePack/Fonts/Fredoka-SemiBold.ttf
MightiePack/Fonts/Nunito-Bold.ttf
MightiePack/Fonts/OFL-ComicNeue.txt
MightiePack/Fonts/OFL-Fredoka.txt
MightiePack/Fonts/OFL-Nunito.txt
MightiePack/Fonts/OFL-Quicksand.txt
MightiePack/Fonts/OFL.txt
MightiePack/Fonts/Quicksand-Bold.ttf
MightiePack/Media/bar-fill.tga
MightiePack/Media/crest.tga
MightiePack/Media/filigree-corner.tga
MightiePack/Media/hearth-scene.tga
MightiePack/Media/leather-tile.tga
MightiePack/Media/nav-sep.tga
MightiePack/Media/plaque-bg.tga
MightiePack/Media/wood-tile.tga
MightiePack/Modules.lua
MightiePack/Modules/AuctionUpgrades/Core.lua
MightiePack/Modules/AuctionUpgrades/Panel.lua
MightiePack/Modules/CalmUI/BuffAlerts.lua
MightiePack/Modules/CalmUI/Chat.lua
MightiePack/Modules/CalmUI/Core.lua
MightiePack/Modules/CalmUI/Fonts.lua
MightiePack/Modules/CalmUI/Nameplates.lua
MightiePack/Modules/CalmUI/ObjectiveTracker.lua
MightiePack/Modules/CalmUI/Probe.lua
MightiePack/Modules/CalmUI/TargetDots.lua
MightiePack/Modules/CalmUI/Tooltips.lua
MightiePack/Modules/Forager/Core.lua
MightiePack/Modules/Forager/Data.lua
MightiePack/Modules/GearRadar/Core.lua
MightiePack/Modules/Hearth/Core.lua
MightiePack/Modules/LootRoll/Core.lua
MightiePack/Modules/Models/BestSet.lua
MightiePack/Modules/Models/Caster.lua
MightiePack/Modules/Models/CasterAuthority.lua
MightiePack/Modules/Models/Healer.lua
MightiePack/Modules/Models/HealerAuthority.lua
MightiePack/Modules/Models/Physical.lua
MightiePack/Modules/Models/PhysicalAuthority.lua
MightiePack/Modules/Models/PlayerTraits.lua
MightiePack/Modules/Models/SpiritCal.lua
MightiePack/Modules/Models/StatFocus.lua
MightiePack/Modules/Models/Tank.lua
MightiePack/Modules/Models/TankAuthority.lua
MightiePack/Modules/Models/Threat.lua
MightiePack/Modules/Models/TieBreak.lua
MightiePack/Modules/Models/TooltipPhrasing.lua
MightiePack/Modules/Models/TruthLayer.lua
MightiePack/Modules/Models/VerdictEvidence.lua
MightiePack/Modules/NodeSparkles/Core.lua
MightiePack/Modules/OffSpec/Core.lua
MightiePack/Modules/OnTheGrind/Core.lua
MightiePack/Modules/OnTheGrind/PriceSources.lua
MightiePack/Modules/OnTheGrind/Window.lua
MightiePack/Modules/Planner/Core.lua
MightiePack/Modules/Planner/CraftRoute.lua
MightiePack/Modules/Planner/DropRoute.lua
MightiePack/Modules/ProofInspector/Core.lua
MightiePack/Modules/ProofInspector/Panel.lua
MightiePack/Modules/QuestRewards/Core.lua
MightiePack/Modules/Sources/Core.lua
MightiePack/Modules/Sources/Data.lua
MightiePack/Modules/Touchstone/Bootstrap.lua
MightiePack/Modules/Touchstone/BootstrapEnd.lua
MightiePack/Modules/Touchstone/ChestAdvisor/Arbitration.lua
MightiePack/Modules/Touchstone/ChestAdvisor/card-edge.tga
MightiePack/Modules/Touchstone/ChestAdvisor/ChestAdvisor.lua
MightiePack/Modules/Touchstone/ChestAdvisor/compass.tga
MightiePack/Modules/Touchstone/ChestAdvisor/marker.tga
MightiePack/Modules/Touchstone/ChestAdvisor/Marks.lua
MightiePack/Modules/Touchstone/ChestAdvisor/medallion-mask.tga
MightiePack/Modules/Touchstone/ChestAdvisor/medallion-ring.tga
MightiePack/Modules/Touchstone/ChestAdvisor/panel-band.tga
MightiePack/Modules/Touchstone/ChestAdvisor/panel-edge.tga
MightiePack/Modules/Touchstone/ChestAdvisor/panel-fill.tga
MightiePack/Modules/Touchstone/ChestAdvisor/pill-cap.tga
MightiePack/Modules/Touchstone/ChestAdvisor/rail-log.tga
MightiePack/Modules/Touchstone/ChestAdvisor/rail-settings.tga
MightiePack/Modules/Touchstone/ChestAdvisor/rail-upgrades.tga
MightiePack/Modules/Touchstone/ChestAdvisor/shadow.tga
MightiePack/Modules/Touchstone/ChestAdvisor/StatOrders.lua
MightiePack/Modules/Touchstone/ChestAdvisor/Verdict.lua
MightiePack/Modules/Touchstone/Constants.lua
MightiePack/Modules/Touchstone/Core.lua
MightiePack/Modules/Touchstone/Diagnostics.lua
MightiePack/Modules/Touchstone/GearAPI.lua
MightiePack/Modules/Touchstone/Integration.lua
MightiePack/Modules/Touchstone/LogTab.lua
MightiePack/Modules/Touchstone/OptionsTab.lua
MightiePack/Modules/Touchstone/Probe.lua
MightiePack/Modules/Touchstone/UI.lua
MightiePack/Modules/Touchstone/UpgradesTab.lua
MightiePack/Modules/Touchstone/Weights.lua
MightiePack/Modules/TownList/TownList_Adapter.lua
MightiePack/Modules/TownList/TownList_Core.lua
MightiePack/Modules/TownList/TownList_Engine.lua
MightiePack/Modules/TownList/TownList_Parse.lua
MightiePack/Modules/TownList/TownList_Window.lua
MightiePack/Modules/Window/BestSetView.lua
MightiePack/Modules/Whispers/Actions.lua
MightiePack/Modules/Whispers/Comm.lua
MightiePack/Modules/Whispers/Core.lua
MightiePack/Modules/Whispers/Filters.lua
MightiePack/Modules/Whispers/Identity.lua
MightiePack/Modules/Whispers/Ingest.lua
MightiePack/Modules/Whispers/Media/whisper-bubble.tga
MightiePack/Modules/Whispers/Media/whisper-compose.tga
MightiePack/Modules/Whispers/Media/whisper-disc.tga
MightiePack/Modules/Whispers/Media/whisper-emoji.tga
MightiePack/Modules/Whispers/Media/whisper-emoji-atlas.tga
MightiePack/Modules/Whispers/Media/whisper-frame-edge.tga
MightiePack/Modules/Whispers/Media/whisper-gear.tga
MightiePack/Modules/Whispers/Media/whisper-glyph-back.tga
MightiePack/Modules/Whispers/Media/whisper-glyph-front.tga
MightiePack/Modules/Whispers/Media/whisper-grip.tga
MightiePack/Modules/Whispers/Media/whisper-link.tga
MightiePack/Modules/Whispers/Media/whisper-orb-speech.tga
MightiePack/Modules/Whispers/Media/whisper-pencil.tga
MightiePack/Modules/Whispers/Media/whisper-rivet.tga
MightiePack/Modules/Whispers/Media/whisper-roster.tga
MightiePack/Modules/Whispers/Media/whisper-round-border.tga
MightiePack/Modules/Whispers/Media/whisper-round-fill.tga
MightiePack/Modules/Whispers/Media/whisper-search.tga
MightiePack/Modules/Whispers/Media/whisper-send.tga
MightiePack/Modules/Whispers/Media/whisper-trash.tga
MightiePack/Modules/Whispers/Mention.lua
MightiePack/Modules/Whispers/Moderation.lua
MightiePack/Modules/Whispers/MessageSplit.lua
MightiePack/Modules/Whispers/Emoji.lua
MightiePack/Modules/Whispers/Pending.lua
MightiePack/Modules/Whispers/Retention.lua
MightiePack/Modules/Whispers/Send.lua
MightiePack/Modules/Whispers/Store.lua
MightiePack/Modules/Whispers/TextLimits.lua
MightiePack/Modules/Whispers/Transport.lua
MightiePack/Modules/Whispers/Who.lua
MightiePack/Modules/Whispers/Window.lua
MightiePack/Modules/XpOverlay/Core.lua
MightiePack/Options.lua
MightiePack/Theme.lua
MightiePack/Window.lua
MightiePack/Window/CalmUITab.lua
MightiePack/Window/ForagerTab.lua
MightiePack/Window/GearRadarTab.lua
MightiePack/Window/HearthTab.lua
MightiePack/Window/TouchstoneTab.lua
```

Also shipped in the zip (not listed above): `CHANGELOG.md`, `LICENSE` and `RELEASING.md`.

Repo-only (not shipped): `README.md`, `tests/`,
`tools/` (`sync_touchstone.py`, `touchstone-patches/`, `gen_wowhead_priorities.py`),
`data/`, `evidence/`, `docs/archive/HANDOFF.md`, `.github/`, `.luacheckrc`,
`.pkgmeta`.

## Tests

Run every spec in `tests/` under Lua 5.1 — the client's own runtime; a newer Lua
accepts syntax and semantics the client refuses, so a green run anywhere else
proves nothing. The folder is the list; this section does not enumerate it,
because a count in prose goes stale the first time a spec is added and then
reads as a promise the suite no longer keeps.

CI runs exactly this, on Lua 5.1.5, one process per spec, and reports the
failures rather than stopping at the first:

```
fails=0
for f in tests/*.lua; do lua5.1 "$f" || fails=$((fails + 1)); done
echo "$fails failure(s)"; exit $fails
```

A handful of specs — the ones that mutate a copy of a file and re-run a spec
through a child process — build their child with POSIX syntax (`VAR=value cmd`,
`mkdir -p`, `cp`, single-quoted paths). Under `cmd.exe` that child never starts,
so on Windows run those through bash (Git Bash or WSL); the rest run wherever
Lua 5.1 does.

The other gate is `python3 tools/sync_touchstone.py --verify-shipped`: it fails
by name when a patch stops applying to the pinned StatForge commit.

The checks that keep *this file* honest live in `tests/audit_round2_player_spec.lua`
(E9): it compares the module list, the sidebar entries and the layout block above
against the TOC, `Window.lua` and the folder on disk, and fails naming whatever
was added or dropped without a README line.
