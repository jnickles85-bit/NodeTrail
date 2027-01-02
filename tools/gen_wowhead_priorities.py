#!/usr/bin/env python3
"""Generate Verdict.WEIGHTS from data/wowhead_stat_priorities.json.

Wowhead is the sole source for every shipped Touchstone profile (Mightie,
2026-11-11). This script walks the fetched Forever pages and emits
order-only, cap-aware Lua tables. Re-run after updating the JSON:

    python3 tools/gen_wowhead_priorities.py
    python3 tools/gen_wowhead_priorities.py --check   # exit 1 if stale, write nothing

data/leveling_stat_priorities.json adds a nested Leveling-context list to
each pack it names. Leveling lists are sourced from the Maxroll Dec 2026
leveling guides (with owner-preserved PR #311 Protection Paladin and PR #401
Holy Priest exceptions), using same-level caps: 5% weapon/ranged Hit, 4%
spell Hit, 5% Expertise, and dynamic uncapped Defense. If an optional
orderDoc block is present, its sha256 and orderVerbatim line membership are
checked; otherwise each record is self-contained (matching the dungeon file).

data/dungeon_stat_priorities.json adds a nested Dungeon-context list to
each pack it names (Mightie, Dec 13, 2026). No source publishes a
dungeon-only ordered list, so there is no order doc: the record itself is
the source of record, its caps are spelled out per tier, and its
orderVerbatim is checked against its tiers on every run. Only Protection
Paladin carries one today — its Wowhead Balanced list adapted to
level-62 dungeon bosses.

The marked region in MightiePack/Modules/Touchstone/ChestAdvisor/Verdict.lua
is replaced in place. Do not hand-edit that region.
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
JSON_PATH = ROOT / "data" / "wowhead_stat_priorities.json"
CAVEATS_PATH = ROOT / "data" / "wowhead_profile_caveats.json"
LEVELING_PATH = ROOT / "data" / "leveling_stat_priorities.json"
DUNGEON_PATH = ROOT / "data" / "dungeon_stat_priorities.json"
VERDICT_PATH = ROOT / "MightiePack" / "Modules" / "Touchstone" / "ChestAdvisor" / "Verdict.lua"

START = "-- <wowhead-priorities-start>"
END = "-- <wowhead-priorities-end>"

# Parser words and default rating-per-percent (percent caps only).
PERCENT_SCALE = {
    "Hit": 10,
    "Haste": 10,
    "Crit": 14,
    "Dodge": 12,
    "Parry": 15,
    "BlockChance": 5,
}

# Expertise is a percent cap (6.5% / 14%) but has no sourced
# rating-per-percent on Forever, so it is not in PERCENT_SCALE.
PERCENT_UNIT_WORDS = set(PERCENT_SCALE) | {"Expertise"}
RAW_UNIT_WORDS = {"Defense", "WeaponSkill", "Armor"}

# Wowhead list words -> one or more parser keys. Intra-tier bundles are
# preserved as given; Haste / Cast Speed both map to Haste and are
# de-duplicated. Avoidance is not split on the page, so Dodge and Parry
# share a tier and use the source-free same-direction / TRADE_OFF rule.
STAT_MAP = {
    # Bonus Armor is flat armor from a shield/consumable/attachment line; the
    # parser and both tank models already price it as Armor.
    "bonus armor": ["BonusArmor"],
    # Feral Attack Power is the cat's own attack-power stat (see
    # Physical.SPEC_PROFILES.DRUID.feral_cat feral = true).
    "feral attack power": ["FeralAttackPower"],
    "feral ap": ["FeralAttackPower"],
    "hit chance": ["Hit"],
    "hit": ["Hit"],
    "% hit chance": ["Hit"],
    "expertise": ["Expertise"],
    "reduced dodge/parry chance": ["Expertise"],
    "reduced chance to be dodged/parried": ["Expertise"],
    "critical strike chance": ["Crit"],
    "critical strike": ["Crit"],
    "crit chance": ["Crit"],
    "crit": ["Crit"],
    "spell critical strike chance": ["Crit"],
    "1% critical strike chance": ["Crit"],
    "1% hit chance": ["Hit"],
    "1% reduced dodge/parry chance": ["Expertise"],
    "1% haste": ["Haste"],
    "% critical strike chance": ["Crit"],
    "haste": ["Haste"],
    "spell haste": ["Haste"],
    "haste rating": ["Haste"],
    "cast speed": ["Haste"],
    "strength": ["Strength"],
    "agility": ["Agility"],
    "stamina": ["Stamina"],
    "intellect": ["Intellect"],
    "spirit": ["Spirit"],
    "armor": ["Armor"],
    "attack power": ["AttackPower"],
    "ranged attack power": ["RangedAttackPower"],
    "(ranged) attack power": ["RangedAttackPower", "AttackPower"],
    "spell damage": ["SpellDamage", "SpellPower"],
    "spell power": ["SpellPower", "SpellDamage"],
    # Parser words (Verdict.lua WEIGHT_WORD): healing power is "Healing" and
    # each school is "<School>Power", never "<School>Damage".
    "healing power": ["Healing"],
    "spell healing": ["Healing"],
    "shadow damage": ["ShadowPower"],
    "fire damage": ["FirePower"],
    "frost damage": ["FrostPower"],
    "nature damage": ["NaturePower"],
    "arcane damage": ["ArcanePower"],
    "holy damage": ["HolyPower"],
    "spell penetration": ["SpellPenetration"],
    "spell piercing": ["SpellPenetration"],
    "spell pierce": ["SpellPenetration"],
    "weapon skill": ["WeaponSkill"],
    "weapon dps": ["WeaponDps"],
    # Leveling pages (Icy Veins) say "Weapon Damage"; the item line is DPS.
    "weapon damage": ["WeaponDps"],
    "weapon dps/damage": ["WeaponDps"],
    # "+5 Feral Combat Skill" parses as WeaponSkill (Verdict skill parser).
    "feral combat skill": ["WeaponSkill"],
    "block value": ["Block"],
    # Leveling pages say just "Block". Where the page does not split value
    # from chance (Protection Warrior names both in its text) it is a tie.
    # Protection Paladin's Icy Veins page defines Block as the chance to block,
    # so that record's tier says "Block Chance" and maps to BlockChance only.
    "block": ["Block", "BlockChance"],
    "critical chance": ["Crit"],
    "attack power (ap)": ["AttackPower"],
    "mana per 5": ["MP5"],
    "mana per 5 (mp5)": ["MP5"],
    'mp5 ("mana per 5")': ["MP5"],
    "haste / cast speed": ["Haste"],
    "speed": ["WeaponSpeed"],
    "mp5": ["MP5"],
    "mana per 5 seconds": ["MP5"],
    "block chance": ["BlockChance"],
    "defense": ["Defense"],
    "dodge": ["Dodge"],
    "parry": ["Parry"],
    "avoidance": ["Dodge", "Parry"],
    # Leveling doc lines (docs/forever-l60-stat-priorities-2026-11-29.txt).
    # Every weapon-damage phrase is the item's Weapon DPS line.
    "ranged weapon damage": ["WeaponDps"],
    "dagger damage": ["WeaponDps"],
    "main-hand weapon damage": ["WeaponDps"],
    "main-hand dagger damage": ["WeaponDps"],
    "ap": ["AttackPower"],
}

# Registry keys. Default tank variants use the short key (prot, feral_bear).
CLASS_TOKEN = {
    "Warrior": "WARRIOR",
    "Paladin": "PALADIN",
    "Druid": "DRUID",
    "Shaman": "SHAMAN",
    "Priest": "PRIEST",
    "Mage": "MAGE",
    "Warlock": "WARLOCK",
    "Rogue": "ROGUE",
    "Hunter": "HUNTER",
}

# Third field is the profile family: every Hit tier on a "spell" profile
# is hitKind = "spell". "melee" profiles default to melee; a numbered-list
# item that itself is a spell or poison cap (Prot Paladin, Rogue) is still
# marked spell from the line, not from caps-map keywords.
SPEC_KEYS = {
    ("Warrior", "Arms", None): ("arms", "Arms", "melee"),
    ("Warrior", "Fury", None): ("fury", "Fury", "melee"),
    ("Warrior", "Protection", "Balanced"): ("prot", "Protection", "melee"),
    ("Warrior", "Protection", "Defensive"): ("prot_defensive", "Protection (Defensive)", "melee"),
    ("Warrior", "Protection", "Offensive"): ("prot_offensive", "Protection (Offensive)", "melee"),
    ("Paladin", "Holy", None): ("holy", "Holy", "spell"),
    ("Paladin", "Protection", "Balanced"): ("prot", "Protection", "melee"),
    ("Paladin", "Protection", "Defensive"): ("prot_defensive", "Protection (Defensive)", "melee"),
    ("Paladin", "Protection", "Offensive"): ("prot_offensive", "Protection (Offensive)", "melee"),
    ("Paladin", "Retribution", None): ("ret", "Retribution", "melee"),
    ("Druid", "Balance", None): ("balance", "Balance", "spell"),
    ("Druid", "Feral (Cat)", None): ("feral_cat", "Feral (Cat)", "melee"),
    ("Druid", "Feral (Bear)", "Defensive"): ("feral_bear", "Feral (Bear, Defensive)", "melee"),
    ("Druid", "Feral (Bear)", "Offensive"): ("feral_bear_offensive", "Feral (Bear, Offensive)", "melee"),
    ("Druid", "Restoration", None): ("resto", "Restoration", "spell"),
    ("Shaman", "Elemental", None): ("elemental", "Elemental", "spell"),
    ("Shaman", "Enhancement", None): ("enhancement", "Enhancement", "melee"),
    ("Shaman", "Restoration", None): ("resto", "Restoration", "spell"),
    ("Priest", "Discipline", None): ("disc", "Discipline", "spell"),
    ("Priest", "Holy", None): ("holy", "Holy", "spell"),
    ("Priest", "Shadow", None): ("shadow", "Shadow", "spell"),
    ("Mage", "Arcane", None): ("arcane", "Arcane", "spell"),
    ("Mage", "Fire", None): ("fire", "Fire", "spell"),
    ("Mage", "Frost", None): ("frost", "Frost", "spell"),
    ("Warlock", "Affliction", None): ("affliction", "Affliction", "spell"),
    ("Warlock", "Demonology", None): ("demonology", "Demonology", "spell"),
    ("Warlock", "Destruction", None): ("destruction", "Destruction", "spell"),
    ("Rogue", "Assassination", None): ("assassination", "Assassination", "melee"),
    ("Rogue", "Combat", None): ("combat", "Combat", "melee"),
    ("Rogue", "Subtlety", None): ("subtlety", "Subtlety", "melee"),
    ("Hunter", "Beast Mastery", None): ("beast_mastery", "Beast Mastery", "ranged"),
    ("Hunter", "Marksmanship", None): ("marksmanship", "Marksmanship", "ranged"),
    ("Hunter", "Survival", None): ("survival", "Survival", "ranged"),
}

CLASS_ORDER = [
    "WARRIOR", "PALADIN", "DRUID", "SHAMAN", "PRIEST",
    "MAGE", "WARLOCK", "ROGUE", "HUNTER",
]

# Display names for a bundled tier (first word if unlisted).
TIER_NAME = {
    frozenset(["WeaponDps", "WeaponSpeed"]): "Weapon DPS & Speed",
    frozenset(["Armor", "BonusArmor"]): "Armor & Bonus Armor",
    frozenset(["AttackPower", "FeralAttackPower"]): "Attack Power & Feral AP",
    frozenset(["Strength", "AttackPower"]): "Strength & Attack Power",
    frozenset(["Agility", "Crit"]): "Agility & Critical Strike Chance",
    frozenset(["SpellDamage", "SpellPower", "HolyPower"]): "Spell Damage",
    frozenset(["SpellDamage", "SpellPower"]): "Spell Damage",
    frozenset(["SpellPower", "SpellDamage"]): "Spell Damage",
    frozenset(["SpellDamage", "SpellPower", "ShadowPower"]): "Spell Damage & Shadow Damage",
    frozenset(["SpellPower", "SpellDamage", "ShadowPower"]): "Spell Damage & Shadow Damage",
    frozenset(["SpellDamage", "SpellPower", "FirePower"]): "Spell Damage & Fire Damage",
    frozenset(["SpellPower", "SpellDamage", "FirePower"]): "Spell Damage & Fire Damage",
    frozenset(["SpellPower", "SpellDamage", "FirePower", "ShadowPower"]): "Spell Damage, Fire Damage & Shadow Damage",
    frozenset(["SpellDamage", "SpellPower", "FrostPower", "ArcanePower"]): "Spell Damage, Frost Damage & Arcane Damage",
    frozenset(["SpellDamage", "SpellPower", "FrostPower"]): "Spell Damage & Frost Damage",
    frozenset(["SpellDamage", "SpellPower", "ArcanePower"]): "Spell Damage & Arcane Damage",
    frozenset(["NaturePower", "FirePower"]): "Nature Damage & Fire Damage",
    frozenset(["Agility", "Strength"]): "Agility & Strength",
    frozenset(["Dodge", "Parry"]): "Avoidance",
    frozenset(["RangedAttackPower", "AttackPower"]): "Ranged Attack Power",
}

WORD_NAME = {
    "BonusArmor": "Bonus Armor",
    "FeralAttackPower": "Feral AP",
    "Hit": "Hit",
    "Expertise": "Expertise",
    "Crit": "Crit",
    "Haste": "Haste",
    "Strength": "Strength",
    "Agility": "Agility",
    "Stamina": "Stamina",
    "Intellect": "Intellect",
    "Spirit": "Spirit",
    "Armor": "Armor",
    "AttackPower": "Attack Power",
    "RangedAttackPower": "Ranged Attack Power",
    "SpellDamage": "Spell Damage",
    "SpellPower": "Spell Power",
    "Healing": "Healing Power",
    "ShadowPower": "Shadow Damage",
    "FirePower": "Fire Damage",
    "FrostPower": "Frost Damage",
    "NaturePower": "Nature Damage",
    "ArcanePower": "Arcane Damage",
    "HolyPower": "Holy Damage",
    "Block": "Block Value",
    "SpellPenetration": "Spell Penetration",
    "WeaponSkill": "Weapon Skill",
    "WeaponDps": "Weapon DPS",
    "WeaponSpeed": "Speed",
    "MP5": "MP5",
    "BlockChance": "Block Chance",
    "Defense": "Defense",
    "Dodge": "Dodge",
    "Parry": "Parry",
}


def norm_stat(raw: str) -> str:
    s = raw.strip()
    s = re.sub(r"\s+", " ", s)
    s = s.strip(" .")
    return s.lower()


def map_stat(raw: str) -> list[str]:
    key = norm_stat(raw)
    # Strip trailing parenthetical leftovers already split out of tiers.
    if key in STAT_MAP:
        return list(STAT_MAP[key])
    # Soft fallback: leading "1% " or "% " already covered; try without them.
    key2 = re.sub(r"^1%\s+", "", key)
    key2 = re.sub(r"^%\s+", "", key2)
    if key2 in STAT_MAP:
        return list(STAT_MAP[key2])
    raise SystemExit(f"unmapped Wowhead stat word: {raw!r}")


def first_number_pair(text: str) -> tuple[float | None, float | None]:
    m = re.search(r"(\d+(?:\.\d+)?)(?:\s*-\s*(\d+(?:\.\d+)?))?", text)
    if not m:
        return None, None
    a = float(m.group(1))
    b = float(m.group(2)) if m.group(2) else None
    return a, b


def _num(s: str):
    n = float(s)
    return int(n) if n == int(n) else n


def parse_total_spell_hit_percent(line: str, caps_text: str):
    """Read a total / boss spell-hit cap from the page text. Do not invent 17."""
    blob = f"{line} {caps_text}"
    lower = blob.lower()
    # Bare "suppression" is not enough: Retribution's caps mention
    # "Classic hit suppression was removed" without stating a 17% total.
    if not any(
        s in lower
        for s in (
            "from gear",
            "from talent",
            "% total",
            "total;",
            "boss cap",
            "in suppression",
            "minus suppression",
        )
    ):
        return None
    m = re.search(r"(\d+(?:\.\d+)?)\s*%\s*total", blob, re.I)
    if m:
        return _num(m.group(1))
    m = re.search(r"(?:usual\s+)?(\d+(?:\.\d+)?)\s*%\s*boss(?:\s+cap)?", blob, re.I)
    if m:
        return _num(m.group(1))
    m = re.search(r"(\d+(?:\.\d+)?)\s*%\s*from gear(?:\s*,)?\s*minus", blob, re.I)
    if m:
        return _num(m.group(1))
    m = re.search(r"until\s+(\d+(?:\.\d+)?)\s*%", line, re.I)
    if m:
        return _num(m.group(1))
    m = re.search(r"(\d+(?:\.\d+)?)\s*%\s*\(", caps_text)
    if m:
        return _num(m.group(1))
    return None


def is_total_spell_hit(line: str, caps_text: str) -> bool:
    return parse_total_spell_hit_percent(line, caps_text) is not None


def parse_cap(line: str, caps: dict, words: list[str], who: str = "", post_cap_words: set | None = None) -> dict:
    """Read cap / after-floor from a verbatim line, falling back to the page caps map.

    `who` names the record in a warning; `post_cap_words` is the set of words
    that already carry a ">N" tier earlier on the same list.
    """
    info: dict = {}
    lower = line.lower()

    after_m = re.search(r"\bafter\s+(\d+(?:\.\d+)?)\s*%?", line, re.I)
    until_m = re.search(
        r"\b(?:until|before|to minimum|up to|to)\s+(\d+(?:\.\d+)?)(?:\s*-\s*(\d+(?:\.\d+)?))?\s*%?",
        line,
        re.I,
    )
    paren_m = re.search(r"\((\d+(?:\.\d+)?)(?:\s*-\s*(\d+(?:\.\d+)?))?\s*%", line)
    capword_m = re.search(r"(\d+(?:\.\d+)?)\s*%\s*cap", line, re.I)
    raw_until = re.search(
        r"\b(?:until|before|to)\s+(\d+(?:\.\d+)?)(?!\s*-\s*\d)(?!\s*%)",
        line,
        re.I,
    )

    caps_blob = " ".join(str(v) for v in caps.values())

    if after_m and "after" in lower:
        # "Hit Chance after 8%" / "Defense after 440"
        n = float(after_m.group(1))
        span_has_pct = "%" in line[after_m.start(): after_m.end() + 2]
        word = words[0] if words else None
        if span_has_pct or word in PERCENT_UNIT_WORDS:
            info["afterPercent"] = n
        elif word in RAW_UNIT_WORDS:
            info["afterValue"] = int(n) if n == int(n) else n
            info["capUnit"] = "raw"
        # else: unit cannot be read from the page; leave unmarked.
        return info

    # ">440": the stat ranked ABOVE its cap ("4. Defense (>440, Thick Hide)").
    # It is an after-floor, never a fresh cap — reading it through the page
    # caps map (the old fall-through) stamped capValue 440 on it, and
    # apply_second_caps then added afterValue 440, a zero-width [440, 440]
    # clamp window that priced the tier at nothing (Druid Feral Bear raid,
    # audit 2026-12-14, F-01). A word whose unit cannot be read gets NO mark
    # and a warning — never a silent empty parse.
    post_m = re.search(r">\s*(\d+(?:\.\d+)?)", line)
    if post_m:
        n = float(post_m.group(1))
        span_has_pct = "%" in line[post_m.start(): post_m.end() + 2]
        word = words[0] if words else None
        if span_has_pct or word in PERCENT_UNIT_WORDS:
            info["afterPercent"] = int(n) if n == int(n) else n
        elif word in RAW_UNIT_WORDS:
            info["afterValue"] = int(n) if n == int(n) else n
            info["capUnit"] = "raw"
        else:
            print(
                "WARNING: {}: '>N' line has no readable unit for {!r}, left unmarked: {!r}".format(
                    who or "?", word, line),
                file=sys.stderr,
            )
        return info

    # "Defense (Otherwise)": the TALENT alternative, not a cap statement.
    # The page's tier 7 reads "Defense (Otherwise)" because the ">440" line
    # (tier 4) carries the Thick Hide condition: a bear WITHOUT Thick Hide
    # ranks Defense 7th at ANY value. This pack assumes the talent is taken,
    # so the tier is kept as the after-floor it would be under Thick Hide —
    # an inert duplicate of the earlier ">N" tier for the same stat — and
    # ONLY when that earlier ">N" tier exists on the same list
    # (post_cap_words). With no earlier ">N" tier for the stat there is
    # nothing to inherit: the tier is left unmarked and a warning names the
    # record and the line.
    if "otherwise" in lower:
        word = words[0] if words else None
        if not post_cap_words or word not in post_cap_words:
            print(
                "WARNING: {}: '(Otherwise)' line with no earlier '>N' tier for {!r}, "
                "left unmarked: {!r}".format(who or "?", word, line),
                file=sys.stderr,
            )
            return info
        cap = cap_from_map(words, caps, line)
        if "capPercent" in cap:
            info["afterPercent"] = cap["capPercent"]
        elif "capValue" in cap:
            info["afterValue"] = cap["capValue"]
            info["capUnit"] = "raw"
        return info

    # "until 11-12%" from gear + talents -> total 17% spell hit cap.
    if until_m or paren_m or capword_m:
        total = parse_total_spell_hit_percent(line, caps_blob)
        if total is not None and "hit" in lower:
            info["capPercent"] = total
            info["comment"] = (
                "page states a from-gear hit target (talents cover the rest); "
                "clamp the player's total hit, which already includes talents, at the "
                f"{total}% cap stated on the page"
            )
            return info

    if until_m:
        a = float(until_m.group(1))
        b = float(until_m.group(2)) if until_m.group(2) else None
        span = line[until_m.start(): until_m.end() + 3]
        is_pct = "%" in span or (words and words[0] in PERCENT_UNIT_WORDS)
        if b is not None:
            # A listed range like 11-12%: if we didn't already promote to 17%,
            # use the upper end of the listed range.
            a = b
        if is_pct:
            info["capPercent"] = int(a) if a == int(a) else a
        else:
            info["capValue"] = int(a) if a == int(a) else a
            info["capUnit"] = "raw"
        return info

    if capword_m:
        a = float(capword_m.group(1))
        info["capPercent"] = int(a) if a == int(a) else a
        return info

    if paren_m:
        a = float(paren_m.group(1))
        b = float(paren_m.group(2)) if paren_m.group(2) else None
        total = parse_total_spell_hit_percent(line, caps_blob)
        if total is not None and "hit" in lower:
            info["capPercent"] = total
            info["comment"] = (
                "page states a from-gear hit target (talents cover the rest); "
                "clamp the player's total hit, which already includes talents, at the "
                f"{total}% cap stated on the page"
            )
            return info
        if b is not None:
            a = b
        info["capPercent"] = int(a) if a == int(a) else a
        return info

    if raw_until and words and words[0] in ("Defense", "WeaponSkill", "Armor"):
        a = float(raw_until.group(1))
        info["capValue"] = int(a) if a == int(a) else a
        info["capUnit"] = "raw"
        return info

    # Fallback: page caps map for a first occurrence that omitted "until N"
    # in the numbered list (Hunter Survival Hit 9%; Feral Bear Offensive Hit 8%).
    return cap_from_map(words, caps, line)


def cap_from_map(words: list[str], caps: dict, line: str) -> dict:
    if not words:
        return {}
    word = words[0]
    # Only apply a map cap when this is clearly the same stat.
    candidates = []
    for label, text in (caps or {}).items():
        lab = label.lower()
        if word == "Hit" and "hit" in lab:
            # Prefer melee / ability over a body-only spell aside when the
            # list item itself does not mention spells.
            candidates.append((label, text, lab))
        elif word == "Expertise" and ("expertise" in lab or "dodge/parry" in lab or "reduced" in lab):
            candidates.append((label, text, lab))
        elif word == "WeaponSkill" and "weapon skill" in lab:
            candidates.append((label, text, lab))
        elif word == "Defense" and lab.startswith("defense"):
            candidates.append((label, text, lab))
    if not candidates:
        return {}
    # Skip "mentioned in the body, not as a numbered rank" 27% dual-wield.
    filtered = []
    for label, text, lab in candidates:
        tl = text.lower()
        if "not as a numbered" in tl or "dual-wield" in lab or "white" in lab:
            continue
        filtered.append((label, text, lab))
    if not filtered:
        return {}
    # Prefer ability/melee over spell if several hit caps exist and the
    # line does not say poison/spell.
    lower = line.lower()
    if word == "Hit":
        if "poison" in lower or "spell" in lower:
            pref = [c for c in filtered if "poison" in c[2] or "spell" in c[2]]
            if pref:
                filtered = pref
        else:
            pref = [c for c in filtered if "ability" in c[2] or "melee" in c[2] or c[2] == "hit chance"]
            if pref:
                filtered = pref
    label, text, lab = filtered[0]
    total = parse_total_spell_hit_percent(line, text)
    if total is not None and word == "Hit":
        return {
            "capPercent": total,
            "comment": (
                "page states a from-gear hit target (talents cover the rest); "
                "clamp the player's total hit, which already includes talents, at the "
                f"{total}% cap stated on the page"
            ),
        }
    # First number in the caps text.
    m = re.search(r"(\d+(?:\.\d+)?)", text)
    if not m:
        return {}
    a = float(m.group(1))
    comment = None
    if word == "Hit" and "until" not in lower and "%" not in line:
        comment = (
            "numbered list omits the cap wording; the same page states this cap "
            f"({text.split('(')[0].strip()})"
        )
    if word in PERCENT_UNIT_WORDS or "%" in text:
        info = {"capPercent": int(a) if a == int(a) else a}
        if comment:
            info["comment"] = comment
        return info
    return {"capValue": int(a) if a == int(a) else a, "capUnit": "raw"}


def tier_display_name(words: list[str], raw_names: list[str]) -> str:
    if "WeaponDps" in words and "WeaponSpeed" in words:
        return "Weapon DPS & Speed"
    key = frozenset(words)
    if key in TIER_NAME:
        return TIER_NAME[key]
    if len(words) == 1:
        return WORD_NAME.get(words[0], words[0])
    if "SpellDamage" in words and "SpellPower" in words:
        # The parser reads either name as the same item line; name it once.
        words = [w for w in words if w != "SpellPower"]
    return " & ".join(WORD_NAME.get(w, w) for w in words)


def hit_kind_for(line: str, profile_kind: str) -> str:
    """Hit kind comes from the profile family in SPEC_KEYS, not caps keywords.

    Every Hit tier on a spell profile is spell (this is what Arcane/Fire
    need: their caps text never says 'spell cap'). On a melee profile the
    default is melee; a numbered-list item that itself is a spell or
    poison cap stays spell.
    """
    if profile_kind == "spell":
        return "spell"
    lower = (line or "").lower()
    if "poison" in lower or "spell cap" in lower:
        return "spell"
    if profile_kind == "ranged":
        return "ranged"
    return "melee"


def build_tier(raw_stats: list[str], verbatim: str, caps: dict, class_name: str, profile_kind: str = "melee", who: str = "", post_cap_words: set | None = None) -> dict | None:
    words: list[str] = []
    seen = set()
    for raw in raw_stats:
        for w in map_stat(raw):
            if w not in seen:
                words.append(w)
                seen.add(w)
    # Paladin "Spell Damage" / "Spell Power" also includes Holy Damage
    # (the Ret page body treats Holy Damage as the same stat family).
    if class_name == "Paladin" and any(w in ("SpellDamage", "SpellPower") for w in words):
        if "HolyPower" not in seen:
            words.append("HolyPower")
            seen.add("HolyPower")
    if not words:
        return None
    # Hunter "Attack Power" (Survival) also accepts ranged AP on items.
    if class_name == "Hunter" and words == ["AttackPower"]:
        words.append("RangedAttackPower")

    leveling = "only while leveling" in (verbatim or "").lower()
    cap = parse_cap(verbatim or "", caps or {}, words, who, post_cap_words)
    name = tier_display_name(words, raw_stats)
    tier: dict = {"name": name, "stats": words}
    if "WeaponDps" in words and "WeaponSpeed" in words:
        tier["special"] = "dps_then_speed"
    if leveling:
        tier["levelingOnly"] = True
    tier.update(cap)
    # Percent caps get a rating scale for the first percent-stat word
    # that has a sourced factor. Expertise has no sourced factor: store
    # the tooltip percent and compare it directly (valueUnit = percent).
    if "capPercent" in tier or "afterPercent" in tier:
        if "Expertise" in words:
            tier["valueUnit"] = "percent"
        else:
            scale_word = next((w for w in words if w in PERCENT_SCALE), words[0])
            if scale_word in PERCENT_SCALE:
                tier["ratingPerPercent"] = PERCENT_SCALE[scale_word]
        if "Hit" in words:
            tier["hitKind"] = hit_kind_for(verbatim or "", profile_kind)
    return tier


def apply_second_caps(tiers: list[dict]) -> None:
    """A later occurrence of the same stat inherits the previous cap as its floor."""
    last_hi: dict[str, tuple[str, float]] = {}
    for t in tiers:
        words = t.get("stats") or []
        if not words:
            continue
        word = words[0]
        # After-only floor already set from "after N".
        if "afterPercent" in t or "afterValue" in t:
            unit = "percent" if "afterPercent" in t else "raw"
            val = t.get("afterPercent", t.get("afterValue"))
            last_hi[word] = (unit, val)
            # If a later hard cap is also present (Hit to 17% after 8%), keep both.
            if "capPercent" in t:
                last_hi[word] = ("percent", t["capPercent"])
            elif "capValue" in t:
                last_hi[word] = ("raw", t["capValue"])
            continue
        if word in last_hi and ("capPercent" in t or "capValue" in t):
            unit, val = last_hi[word]
            if unit == "percent" and "afterPercent" not in t:
                t["afterPercent"] = val
            elif unit == "raw" and "afterValue" not in t:
                t["afterValue"] = val
                t["capUnit"] = "raw"
        if "capPercent" in t:
            last_hi[word] = ("percent", t["capPercent"])
        elif "capValue" in t:
            last_hi[word] = ("raw", t["capValue"])


def drop_bear_offensive_dup(spec_name: str, profile: str, verbatim: list, tiers_raw: list) -> tuple[list, list, bool]:
    """Feral Bear Offensive lists Strength twice (items 6 and 8). Keep the first."""
    if spec_name != "Feral (Bear)" or profile != "Offensive":
        return verbatim, tiers_raw, False
    seen_str = False
    new_v, new_t = [], []
    dropped = False
    for line, raw in zip(verbatim, tiers_raw):
        is_str = [norm_stat(x) for x in raw] == ["strength"]
        if is_str and seen_str:
            dropped = True
            continue
        if is_str:
            seen_str = True
        new_v.append(line)
        new_t.append(raw)
    return new_v, new_t, dropped


def lua_num(n) -> str:
    if isinstance(n, float) and n == int(n):
        return str(int(n))
    return str(n)


def lua_str(s: str) -> str:
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def emit_tier(t: dict, indent: str) -> str:
    parts = [f"name = {lua_str(t['name'])}", "stats = { " + ", ".join(lua_str(w) for w in t["stats"]) + " }"]
    if t.get("special"):
        parts.append(f"special = {lua_str(t['special'])}")
    if t.get("levelingOnly"):
        parts.append("levelingOnly = true")
    if "capPercent" in t:
        parts.append(f"capPercent = {lua_num(t['capPercent'])}")
    if "afterPercent" in t:
        parts.append(f"afterPercent = {lua_num(t['afterPercent'])}")
    if "capValue" in t:
        parts.append(f"capValue = {lua_num(t['capValue'])}")
    if "afterValue" in t:
        parts.append(f"afterValue = {lua_num(t['afterValue'])}")
    if t.get("capUnit") == "raw" or "capValue" in t or "afterValue" in t:
        parts.append('capUnit = "raw"')
    if t.get("valueUnit"):
        parts.append(f"valueUnit = {lua_str(t['valueUnit'])}")
    if t.get("hitKind"):
        parts.append(f"hitKind = {lua_str(t['hitKind'])}")
    if "ratingPerPercent" in t:
        parts.append(f"ratingPerPercent = {lua_num(t['ratingPerPercent'])}")
    line = indent + "{ " + ", ".join(parts) + " },"
    if t.get("comment"):
        line += " -- " + t["comment"]
    return line


def source_string(rec: dict) -> str:
    url = rec["url"]
    updated = rec.get("updated") or "unknown"
    fetched = rec.get("fetched") or "2026-11-11"
    author = rec.get("author")
    heading = rec.get("heading") or (rec["spec"] + " Stat Priority in WoW Forever")
    source_label = "Maxroll" if "maxroll.gg" in url else "Wowhead"
    if author:
        attribution = f"{source_label} {heading}, by {author}. "
    else:
        attribution = f"{source_label} {heading}. "
    bits = [
        f"{url} (updated {updated}, fetched {fetched}). ",
        attribution,
    ]
    intro = rec.get("intro") or ""
    notes = " ".join(rec.get("notes") or []) if isinstance(rec.get("notes"), list) else (rec.get("notes") or "")
    blob = intro + " " + str(notes)
    low = blob.lower()
    if "third-party simulator" in low:
        bits.append(
            "The page is built from third-party simulator data and says to expect "
            "it to shift over time. "
        )
    elif re.search(r"\bbeta\b", blob, re.I) or "will shift" in low:
        bits.append(
            "The page is built from beta data and says the priority will shift once "
            "level 60 dungeon and raid gear is available. "
        )
    if rec.get("crossCheck"):
        bits.append(str(rec["crossCheck"]).strip() + " ")
    bits.append("Order-only; no invented numeric weights.")
    return "".join(bits)


def _resolve_context_caveat(entry: dict, field: str, default: str | None) -> str | None:
    if field not in entry:
        return default
    val = entry[field]
    if val is None:
        return None
    if isinstance(val, str) and val.strip():
        return val.strip()
    return None


def load_caveats() -> tuple[dict[str, dict[str, str | None]], dict[str, str]]:
    """Per-profile one-line caveats, keyed CLASS.weightsKey (e.g. SHAMAN.enhancement).

    Each value may be a string, or an object with `text` (raid/default),
    optional `text_dungeon` / `text_leveling` per-context overrides (`null`
    or blank omits the caveat on that context), and an optional `source` URL
    (the official citation for the claim). Only the text is appended to
    verdicts; `source` is recorded as a Lua comment.
    """
    if not CAVEATS_PATH.is_file():
        return {}, {}
    data = json.loads(CAVEATS_PATH.read_text(encoding="utf-8"))
    raw = data.get("caveats") if isinstance(data, dict) else None
    out: dict[str, dict[str, str | None]] = {}
    sources: dict[str, str] = {}
    if isinstance(raw, dict):
        for k, v in raw.items():
            if not isinstance(k, str) or not k:
                continue
            if isinstance(v, str) and v.strip():
                t = v.strip()
                out[k] = {"raid": t, "dungeon": t, "leveling": t}
            elif isinstance(v, dict):
                raw_text = v.get("text") if "text" in v else v.get("caveat")
                raid_text = raw_text.strip() if isinstance(raw_text, str) and raw_text.strip() else None
                dungeon_text = _resolve_context_caveat(v, "text_dungeon", raid_text)
                leveling_text = _resolve_context_caveat(v, "text_leveling", raid_text)
                if any(x is not None for x in (raid_text, dungeon_text, leveling_text)):
                    out[k] = {
                        "raid": raid_text,
                        "dungeon": dungeon_text,
                        "leveling": leveling_text,
                    }
                src = v.get("source") or v.get("url")
                if isinstance(src, str) and src.strip():
                    sources[k] = src.strip()
    return out, sources


# Leveling caps: same-level Hit (5% melee/ranged, 4% spell), 5% Expertise
# dodge cap, and dynamic/uncapped Defense (no L63 440 raid cap on leveling).
LEVELING_HIT_CAP = {"melee": 5, "ranged": 5, "spell": 4}
LEVELING_EXPERTISE_CAP = 5.0
# Same-level dual-wield auto-attack (white hit) cap: 5% + 19% = 24%.
LEVELING_WHITE_HIT_CAP = 24
LEVELING_CAPPED_WORDS = ("Hit", "Expertise")
SCHOOL_WORDS = {"shadow", "fire", "frost", "arcane", "nature", "holy"}


def leveling_doc_sha256(path: Path) -> str:
    """sha256 of the doc with CRLF folded to LF, so a Windows checkout
    (core.autocrlf) hashes the same as CI."""
    import hashlib
    return hashlib.sha256(path.read_bytes().replace(b"\r\n", b"\n")).hexdigest()


def leveling_doc_lines(data: dict) -> set[str]:
    doc = data.get("orderDoc")
    if not isinstance(doc, dict) or not doc.get("path") or not doc.get("sha256"):
        raise SystemExit("leveling JSON needs orderDoc.path and orderDoc.sha256")
    path = ROOT / doc["path"]
    if not path.is_file():
        raise SystemExit(f"leveling order doc missing: {doc['path']}")
    got = leveling_doc_sha256(path)
    if got != doc["sha256"]:
        raise SystemExit(f"leveling order doc sha256 mismatch for {doc['path']}: recorded {doc['sha256']}, file {got}")
    text = path.read_bytes().replace(b"\r\n", b"\n").decode("utf-8")
    return {ln.strip() for ln in text.split("\n") if ln.strip()}


def _split_top(text: str, seps: tuple[str, ...]) -> list[str]:
    """Split on any separator outside parentheses."""
    out, buf, depth, i = [], "", 0, 0
    while i < len(text):
        ch = text[i]
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
        if depth == 0:
            hit = next((sep for sep in seps if text.startswith(sep, i)), None)
            if hit:
                out.append(buf.strip())
                buf = ""
                i += len(hit)
                continue
        buf += ch
        i += 1
    out.append(buf.strip())
    return [x for x in out if x]


def _first_upper(text: str) -> float | None:
    m = re.search(r"\b(?:up to|toward|to)\s+(\d+(?:\.\d+)?)\s*%", text, re.I)
    return _num(m.group(1)) if m else None


def parse_order_line(line: str, profile_kind: str) -> list[dict]:
    """A doc line ("Spec: A > B ≈ C > ...") -> leveling tiers, each
    {"raw": [stat names], "cap": {...}}.

    ">" separates tiers; "≈", "/" and "," inside one step are ties on one
    tier. Parentheticals are notes, except three shapes the doc uses:
    "(generic > Arcane > Nature)" ranks school damage under Spell Power,
    "(then to 14%)" is a second Expertise window, and "up to / toward N%"
    is the upper end of a second Hit window. A capped stat (Hit,
    Expertise, Defense) tied with others gets its own tier in the order
    written, because a tier carries one cap; uncapped neighbours stay tied.
    """
    if ": " not in line:
        raise SystemExit(f"leveling orderVerbatim has no 'Spec: ' label: {line!r}")
    body = line.split(": ", 1)[1]
    tiers: list[dict] = []
    last_cap: dict[str, float] = {}

    def capped_tier(word: str, raw_name: str, item_text: str, continuation_upper: float | None, force_cont: bool = False) -> dict:
        cont = force_cont or word in last_cap
        cap: dict = {}
        if word == "Hit":
            kind = hit_kind_for(item_text, profile_kind)
            if cont:
                if continuation_upper is not None and kind != "spell":
                    upper = min(continuation_upper, LEVELING_WHITE_HIT_CAP)
                elif continuation_upper is not None:
                    upper = continuation_upper
                else:
                    upper = LEVELING_WHITE_HIT_CAP
                cap = {"afterPercent": last_cap["Hit"], "capPercent": upper, "hitKind": kind,
                       "comment": f"leveling: second Hit window, after the {lua_num(last_cap['Hit'])}% leveling cap up to {lua_num(upper)}%"}
            else:
                kind_label = "spell" if kind == "spell" else ("ranged" if kind == "ranged" else "weapon")
                cap = {"capPercent": LEVELING_HIT_CAP[kind], "hitKind": kind,
                       "comment": f"leveling: same-level {kind_label} hit cap"}
            last_cap["Hit"] = cap["capPercent"]
        elif word == "Expertise":
            if cont:
                upper = continuation_upper
                if upper is None:
                    raise SystemExit(f"second Expertise window with no upper number: {item_text!r}")
                cap = {"afterPercent": last_cap["Expertise"], "capPercent": upper,
                       "comment": f"leveling: second Expertise window, {lua_num(last_cap['Expertise'])}% to {lua_num(upper)}%"}
            else:
                cap = {"capPercent": LEVELING_EXPERTISE_CAP,
                       "comment": "leveling: same-level Expertise dodge cap (5%)"}
            last_cap["Expertise"] = cap["capPercent"]
        return {"raw": [raw_name], "cap": cap}

    for group in _split_top(body, (" > ",)):
        pending: list[str] = []

        def flush():
            if pending:
                tiers.append({"raw": list(pending), "cap": {}})
                pending.clear()

        for item in _split_top(group, (" ≈ ", " / ", "/", ", ")):
            parens = re.findall(r"\(([^()]*)\)", item)
            base = re.sub(r"\([^()]*\)", "", item).strip()
            low = base.lower()
            is_extra = bool(re.search(r"\b(?:extra|past|up to|toward)\b|^expertise to\b", low))
            name = re.sub(r"\b(?:extra|past|up to|toward|to)\b", " ", low)
            name = re.sub(r"(?<![a-z])\d+(?:\.\d+)?\s*%?", " ", name)
            name = re.sub(r"\s+", " ", name).strip(" ,")
            if name in SCHOOL_WORDS:
                name += " damage"
            words = map_stat(name)
            if words and words[0] in LEVELING_CAPPED_WORDS and len(words) == 1:
                flush()
                upper = _first_upper(base) or next((u for u in (_first_upper(p) for p in parens) if u is not None), None)
                if any(re.search(r"\bthen to\b", p_, re.I) for p_ in parens):
                    # "Expertise 6.5% (then to 14%)": first window, then the second.
                    tiers.append(capped_tier(words[0], name, base, None))
                    tiers.append(capped_tier(words[0], name, item, upper, force_cont=True))
                else:
                    tiers.append(capped_tier(words[0], name, item, upper if is_extra else None))
                continue
            pending.append(name)
            for p_ in parens:
                if " > " in p_:
                    subs = [x.strip().lower() for x in p_.split(" > ")]
                    if subs[0] != "generic":
                        raise SystemExit(f"unrecognised sub-order in {item!r}")
                    flush()
                    for sub in subs[1:]:
                        tiers.append({"raw": [sub + " damage" if sub in SCHOOL_WORDS else sub], "cap": {}})
        flush()
    return tiers


def load_leveling() -> dict[tuple[str, str, str | None], dict]:
    """Leveling-context lists keyed (class, spec, profile). A record with no
    profile covers every variant of that spec (one Protection list for
    Balanced, Defensive and Offensive); a record with a profile covers
    that variant only (Feral Bear: Survival is Defensive, Threat is
    Offensive)."""
    if not LEVELING_PATH.is_file():
        return {}
    data = json.loads(LEVELING_PATH.read_text(encoding="utf-8"))
    doc_lines = leveling_doc_lines(data) if data.get("orderDoc") else None
    out: dict[tuple[str, str, str | None], dict] = {}
    for rec in data.get("specs") or []:
        k = (rec["class"], rec["spec"], rec.get("profile"))
        if k in out:
            raise SystemExit(f"duplicate leveling list for {k}")
        verb = rec.get("orderVerbatim")
        if doc_lines is not None and isinstance(verb, str) and "\n" not in verb and "\r" not in verb and verb.strip() and verb.strip() not in doc_lines:
            raise SystemExit(f"leveling orderVerbatim is not a line of the order doc for {rec['class']} {rec['spec']}: {verb!r}")
        out[k] = rec
    for (c, s_, p_) in out:
        if p_ is not None and (c, s_, None) in out:
            raise SystemExit(f"leveling list for {(c, s_)} is given both per variant and for every variant")
    return out


def leveling_source_string(rec: dict) -> str:
    updated = rec.get("updated") or "unknown"
    fetched = rec.get("fetched") or "unknown"
    author = rec.get("author") or "unknown"
    return (
        f"{rec['url']} (updated {updated}, fetched {fetched}). "
        f"{rec['source']} {rec['spec']} {rec['class']} leveling stat priority, by {author}. "
        + f"Order from {rec['orderSource']}: {rec['orderVerbatim']}. "
        + "Leveling context below 60 only. "
        "Same-level caps: Hit 5% weapon/ranged or 4% spell, Expertise 5%, Defense uncapped. "
        "Order-only; no invented numeric weights."
    )


def _leveling_words(raw: list[str], rec: dict, class_name: str, profile_kind: str) -> list[str]:
    t = build_tier(raw, "", {}, class_name, profile_kind)
    if t is None:
        raise SystemExit(f"empty leveling tier for {rec['class']} {rec['spec']}: {raw}")
    return t["stats"]


# A list whose source ranks Intellect for Champion of the Light carries
# intellectCotl in its record (Jeremy's ruling, Dec 5, 2026):
# Verdict.orderReason names a deciding Intellect on such a list with
# the reason it is ranked — "Intellect (ranked for Champion of the
# Light)". The flag is data, set only on a record whose source carries
# the evidence, and the comment emitted with it states that evidence
# for the list kind. No record without the evidence gets the flag.
COTL_PROFILE_COMMENT = [
    "The source page's own notes name why Intellect is ranked:",
    "\"Champion of the Light currently converts 60% of Intellect",
    "to Spell Power at 3/3\" (data/wowhead_stat_priorities.md,",
    "the Retribution section of the page transcribed). Jeremy,",
    "Dec 5, 2026: where Intellect decides on this list, the",
    "reason line says so (Verdict.orderReason); the detail's",
    "decidedBy keeps the bare word.",
]
COTL_LEVELING_COMMENT = [
    "The compiled priorities doc this order is transcribed",
    "from names why Intellect is ranked, in its Retribution",
    "notes: \"Champion of the Light converts 60% of Intellect",
    "to Spell Power\" (docs/forever-l60-stat-priorities-",
    "2026-11-29.txt). Same ruling as the endgame list:",
    "Verdict.orderReason annotates a deciding Intellect;",
    "detail.decidedBy keeps the bare word.",
]


COTL_DUNGEON_COMMENT = [
    "The same ruling reaches this list in Dungeon context: Champion of",
    "the Light converts 60% of Intellect to Spell Power at 3/3, which is",
    "why the spec's Raid list ranks Intellect, and the Dungeon block",
    "mirrors that list. Jeremy, Dec 5, 2026 (extended to the Dungeon block",
    "with the healer/physical family, Dec 13, 2026): where Intellect",
    "decides, Verdict.orderReason says it is ranked for Champion of the",
    "Light; detail.decidedBy keeps the bare word.",
]


def emit_leveling(display: str, rec: dict, class_name: str, profile_kind: str, caveat: str | None = None, caveat_source: str | None = None) -> str:
    """The nested `leveling` order inside a pack. The tiers are the spec's
    line in the order doc (orderVerbatim). Hit, Expertise and Defense carry
    the doc's caps (Mightie, 2026-11-30); see parse_order_line."""
    who = f"{rec['class']} {rec['spec']}" + (f" ({rec['profile']})" if rec.get("profile") else "")
    for field in ("orderNote", "orderSource", "orderVerbatim"):
        val = rec.get(field)
        if not isinstance(val, str) or not val.strip() or "\n" in val or "\r" in val:
            # Each is emitted inside a one-line Lua comment or string, so a
            # newline would end the comment and turn the rest into code.
            raise SystemExit(f"leveling {field} must be one non-empty line for {who}")
    # Page match: the original page's numbered lines and their stats stay
    # one-for-one, and every stat the page ranked is on the doc's line or
    # is named in pageStatsNotOnDocLine.
    verbatim = list(rec.get("verbatim") or [])
    page_tiers = list(rec.get("pageTiers") or [])
    if len(verbatim) != len(page_tiers):
        raise SystemExit(f"leveling verbatim/pageTiers length mismatch for {who}: {len(verbatim)} vs {len(page_tiers)}")
    tiers_raw = list(rec.get("tiers") or [])
    tier_words = [_leveling_words(raw, rec, class_name, profile_kind) for raw in tiers_raw]
    on_line = {w for ws in tier_words for w in ws}
    page_words = {w for raw in page_tiers for w in _leveling_words(raw, rec, class_name, profile_kind)}
    declared = set(rec.get("pageStatsNotOnDocLine") or [])
    if page_words - on_line != declared:
        raise SystemExit(
            f"leveling page stats not on the doc line for {who}: found {sorted(page_words - on_line)}, "
            f"pageStatsNotOnDocLine says {sorted(declared)}"
        )
    # Order match: the tiers are the doc line's tiers, one for one.
    parsed = parse_order_line(rec["orderVerbatim"], profile_kind)
    want = [_leveling_words(t["raw"], rec, class_name, profile_kind) for t in parsed]
    if want != tier_words:
        raise SystemExit(f"leveling tiers do not match orderVerbatim for {who}: tiers {tier_words}, line {want}")
    lines = ["\t\t\tleveling = {"]
    lines.append(f"\t\t\t\tname = {lua_str(display)},")
    lines.append('\t\t\t\tkind = "order",')
    lines.append('\t\t\t\tcontext = "leveling",')
    lines.append(f"\t\t\t\tlistSource = {lua_str(rec['source'])},")
    lines.append(f"\t\t\t\turl = {lua_str(rec['url'])},")
    lines.append(f"\t\t\t\tupdated = {lua_str(rec.get('updated') or '')},")
    lines.append(f"\t\t\t\tfetched = {lua_str(rec.get('fetched') or '')},")
    if caveat:
        lines.append(f"\t\t\t\tcaveat = {lua_str(caveat)},")
        if caveat_source:
            lines.append(f"\t\t\t\t-- caveat source: {caveat_source}")
    lines.append(f"\t\t\t\t-- order note: {rec['orderNote']}")
    lines.append("\t\t\t\ttiers = {")
    for raw, ptier in zip(tiers_raw, parsed):
        t = build_tier(raw, "", {}, class_name, profile_kind)
        cap = dict(ptier["cap"])
        comment = cap.pop("comment", None)
        t.update(cap)
        if "capPercent" in t or "afterPercent" in t:
            words = t["stats"]
            if "Expertise" in words:
                t["valueUnit"] = "percent"
            elif words[0] in PERCENT_SCALE:
                t["ratingPerPercent"] = PERCENT_SCALE[words[0]]
        if comment:
            t["comment"] = comment
        lines.append(emit_tier(t, "\t\t\t\t\t"))
    lines.append("\t\t\t\t},")
    if rec.get("intellectCotl"):
        for c in COTL_LEVELING_COMMENT:
            lines.append(f"\t\t\t\t-- {c}")
        lines.append("\t\t\t\tintellectCotl = true,")
    lines.append(f"\t\t\t\tsource = {lua_str(leveling_source_string(rec))},")
    lines.append("\t\t\t},")
    return "\n".join(lines)


def load_dungeon() -> dict[tuple[str, str, str | None], dict]:
    """Dungeon-context lists keyed (class, spec, profile), the leveling
    keying: a record with no profile covers every variant of that spec
    (one Protection list for Balanced, Defensive and Offensive); a record
    with a profile covers that variant only."""
    if not DUNGEON_PATH.is_file():
        return {}
    data = json.loads(DUNGEON_PATH.read_text())
    out: dict[tuple[str, str, str | None], dict] = {}
    for rec in data.get("specs") or []:
        k = (rec["class"], rec["spec"], rec.get("profile"))
        if k in out:
            raise SystemExit(f"duplicate dungeon list for {k}")
        out[k] = rec
    for (c, s_, p_) in out:
        if p_ is not None and (c, s_, None) in out:
            raise SystemExit(f"dungeon list for {(c, s_)} is given both per variant and for every variant")
    return out


def _dungeon_tier(raw, rec: dict, class_name: str, profile_kind: str) -> dict:
    """One dungeon tier: a bare stat list, or an object with `stats` plus
    the cap fields spelled out (capPercent / afterPercent / capValue /
    afterValue / hitKind). No doc line carries these caps, so the record
    states them and they are applied verbatim after build_tier maps the
    words; the window fill (rating scale, Expertise's percent unit) is
    the same as every other list's."""
    who = f"{rec['class']} {rec['spec']}"
    if isinstance(raw, dict):
        stats_raw = raw["stats"]
        explicit = {k: raw[k] for k in ("capPercent", "afterPercent", "capValue", "afterValue", "hitKind") if k in raw}
    else:
        stats_raw = raw
        explicit = {}
    t = build_tier(stats_raw, "", {}, class_name, profile_kind)
    if t is None:
        raise SystemExit(f"empty dungeon tier for {who}: {stats_raw}")
    t.update(explicit)
    words = t["stats"]
    if ("capValue" in t or "afterValue" in t) and words[0] not in RAW_UNIT_WORDS:
        raise SystemExit(f"dungeon raw cap on a non-raw word for {who}: {words}")
    if ("capPercent" in t or "afterPercent" in t) and words[0] not in PERCENT_UNIT_WORDS:
        raise SystemExit(f"dungeon percent cap on a non-percent word for {who}: {words}")
    if "hitKind" in t and "Hit" not in words:
        raise SystemExit(f"dungeon hitKind on a non-Hit tier for {who}: {words}")
    if "capPercent" in t or "afterPercent" in t:
        if "Expertise" in words:
            t["valueUnit"] = "percent"
        elif words[0] in PERCENT_SCALE:
            t["ratingPerPercent"] = PERCENT_SCALE[words[0]]
        if "Hit" in words and "hitKind" not in t:
            t["hitKind"] = hit_kind_for("", profile_kind)
    return t


def _dungeon_verbatim_words(rec: dict, class_name: str) -> list[list[str]]:
    """The orderVerbatim's tiers as word lists: '>' separates tiers,
    '/' ties on one tier, parentheticals are cap notes, not stats."""
    out: list[list[str]] = []
    for group in rec["orderVerbatim"].split(" > "):
        group = re.sub(r"\([^()]*\)", "", group).strip()
        words: list[str] = []
        for piece in group.split(" / "):
            for w in map_stat(piece.strip()):
                if w not in words:
                    words.append(w)
        if class_name == "Paladin" and any(w in ("SpellDamage", "SpellPower") for w in words):
            if "HolyPower" not in words:
                words.append("HolyPower")
        out.append(words)
    return out


def emit_dungeon(display: str, rec: dict, class_name: str, profile_kind: str, caveat: str | None = None, caveat_source: str | None = None) -> str:
    """The nested `dungeon` order inside a pack. The record is the source
    of record (no order doc): its tiers carry their caps outright, and
    its orderVerbatim must parse to the same tiers, one for one."""
    who = f"{rec['class']} {rec['spec']}" + (f" ({rec['profile']})" if rec.get("profile") else "")
    for field in ("orderNote", "source", "orderVerbatim"):
        val = rec.get(field)
        if not isinstance(val, str) or not val.strip() or "\n" in val or "\r" in val:
            raise SystemExit(f"dungeon {field} must be one non-empty line for {who}")
    tiers = [_dungeon_tier(raw, rec, class_name, profile_kind) for raw in rec.get("tiers") or []]
    if not tiers:
        raise SystemExit(f"dungeon list with no tiers for {who}")
    want = _dungeon_verbatim_words(rec, class_name)
    got = [t["stats"] for t in tiers]
    if want != got:
        raise SystemExit(f"dungeon tiers do not match orderVerbatim for {who}: tiers {got}, line {want}")
    # Window coherence: a second window on a word opens where the first
    # window's cap put its floor.
    seen_cap: dict[str, float] = {}
    for t in tiers:
        word = t["stats"][0]
        after = t.get("afterPercent", t.get("afterValue"))
        if after is not None and seen_cap.get(word) != after:
            raise SystemExit(
                f"dungeon second window for {who} on {word} opens at {after}, "
                f"but the first window capped at {seen_cap.get(word)}")
        if "capPercent" in t:
            seen_cap[word] = t["capPercent"]
        elif "capValue" in t:
            seen_cap[word] = t["capValue"]
    lines = ["\t\t\tdungeon = {"]
    lines.append(f"\t\t\t\tname = {lua_str(display)},")
    lines.append('\t\t\t\tkind = "order",')
    lines.append('\t\t\t\tcontext = "dungeon",')
    if caveat:
        lines.append(f"\t\t\t\tcaveat = {lua_str(caveat)},")
        if caveat_source:
            lines.append(f"\t\t\t\t-- caveat source: {caveat_source}")
    lines.append(f"\t\t\t\t-- order note: {rec['orderNote']}")
    lines.append("\t\t\t\ttiers = {")
    for t in tiers:
        lines.append(emit_tier(t, "\t\t\t\t\t"))
    lines.append("\t\t\t\t},")
    if rec.get("intellectCotl"):
        for c in COTL_DUNGEON_COMMENT:
            lines.append(f"\t\t\t\t-- {c}")
        lines.append("\t\t\t\tintellectCotl = true,")
    lines.append(f"\t\t\t\tsource = {lua_str(rec['source'])},")
    lines.append("\t\t\t},")
    return "\n".join(lines)


def emit_profile(key: str, display: str, rec: dict, tiers: list[dict], extra_comments: list[str], caveat: str | None = None, caveat_source: str | None = None, leveling: str | None = None, dungeon: str | None = None) -> str:
    lines = []
    lines.append(f"\t\t{key} = {{")
    lines.append(f"\t\t\tname = {lua_str(display)},")
    lines.append('\t\t\tkind = "order",')
    lines.append(f"\t\t\turl = {lua_str(rec['url'])},")
    lines.append(f"\t\t\tupdated = {lua_str(rec.get('updated') or '')},")
    lines.append(f"\t\t\tfetched = {lua_str(rec.get('fetched') or '2026-11-11')},")
    if rec.get("profile"):
        lines.append(f"\t\t\tvariant = {lua_str(rec['profile'])},")
    if caveat:
        lines.append(f"\t\t\tcaveat = {lua_str(caveat)},")
        if caveat_source:
            lines.append(f"\t\t\t-- caveat source: {caveat_source}")
    for c in extra_comments:
        lines.append(f"\t\t\t-- {c}")
    lines.append("\t\t\ttiers = {")
    for t in tiers:
        lines.append(emit_tier(t, "\t\t\t\t"))
    lines.append("\t\t\t},")
    if rec.get("intellectCotl"):
        for c in COTL_PROFILE_COMMENT:
            lines.append(f"\t\t\t-- {c}")
        lines.append("\t\t\tintellectCotl = true,")
    src = source_string(rec)
    # Lua long string concat like the existing Ret source, wrapped.
    # Keep one quoted string; Lua allows long lines.
    lines.append(f"\t\t\tsource = {lua_str(src)},")
    if leveling:
        lines.append(leveling)
    if dungeon:
        lines.append(dungeon)
    lines.append("\t\t},")
    return "\n".join(lines)


HEADER = '''-- THE WEIGHTS. One order-only profile per class AND talent spec, keyed
-- by the same short keys the Gear-for picker uses (ret, arms, fury, …).
-- Wowhead is the SOLE source for every shipped profile (Mightie,
-- 2026-11-11). ForeverDB numeric tables are not shipped.
--
-- Generated by tools/gen_wowhead_priorities.py from
-- data/wowhead_stat_priorities.json (28 Wowhead Forever pages, fetched
-- 2026-11-29), data/leveling_stat_priorities.json, data/dungeon_stat_priorities.json and optional data/wowhead_profile_caveats.json. Re-run
-- the generator after updating any of those files; do not hand-edit this
-- region. A profile.caveat is a one-line note appended to verdicts;
-- it does not change the published order. Remove the entry when the
-- Wowhead page catches up.
--
-- Each profile is kind = "order": walk the published tiers
-- lexicographically, first differing tier decides. Intra-tier bundles
-- use the source-free rule (same direction decides, a conflict is
-- TRADE_OFF, no unit conversion). Caps come from the page itself
-- (melee hit is 8% or 9% depending on the list; several specs have a
-- second cap on the same stat). Leveling-only tagged tiers apply only
-- when the player is below 60. Tanks default to Wowhead's Balanced
-- list (Protection) or Defensive (Feral Bear; that page has no
-- Balanced list). Variants are also in the picker.
--
-- LEVELING CONTEXT. A pack may also carry a nested `leveling` order from
-- data/leveling_stat_priorities.json, sourced from the Maxroll Dec 2026
-- leveling guides (with owner-preserved PR #311 Protection Paladin and
-- PR #401 Holy Priest exceptions). It is in force when the Context setting
-- is Leveling and the player is below 60 (an unknown level counts as
-- below); Dungeon, Raid and level 60 keep the Wowhead list. Same-level
-- leveling caps: Hit 5% weapon/ranged or 4% spell, Expertise 5% dodge cap,
-- and Defense uncapped/dynamic (no L63 440 raid cap while leveling).
--
-- DUNGEON CONTEXT (Mightie, Dec 13, 2026). A pack may also carry a
-- nested `dungeon` order from data/dungeon_stat_priorities.json. It is
-- in force when the Context setting is Dungeon, at any level; Raid, a
-- nil context and level-60 Leveling keep the Wowhead list. A pack may
-- carry one for any spec today: no source publishes a dungeon-only
-- ordered list, so the record itself is the source of record — the
-- spec's Wowhead list adapted to level-62 dungeon bosses (Defense
-- cap 435, melee/ranged Hit cap 6% total, Expertise 5.5% dodge / 11%
-- parry), except the Druid Bear pair, whose dungeon orders are the Dec 13
-- owner-adopted blend. A capped stat may stand twice on such a list, once to
-- its cap and once after it; the walk clamps each swap by the window
-- between the two positions, so movement that crosses the cap is
-- judged at the pre-cap position and only movement wholly above the
-- cap is judged at the post-cap position.
'''


def generate_lua(data: dict) -> str:
    grouped: dict[str, list[str]] = {c: [] for c in CLASS_ORDER}
    comments_for: dict[tuple, list[str]] = {}
    seen_keys = set()
    caveats, caveat_sources = load_caveats()
    leveling = load_leveling()
    leveling_used = set()
    dungeon = load_dungeon()
    dungeon_used = set()

    for rec in data["specs"]:
        class_name = rec["class"]
        spec_name = rec["spec"]
        profile = rec.get("profile")  # None, Defensive, Balanced, Offensive
        token = CLASS_TOKEN[class_name]
        ident = (class_name, spec_name, profile)
        if ident not in SPEC_KEYS:
            raise SystemExit(f"no registry key for {ident}")
        key, display, profile_kind = SPEC_KEYS[ident]
        verbatim = list(rec.get("verbatim") or [])
        tiers_raw = list(rec.get("tiers") or [])
        if len(verbatim) != len(tiers_raw):
            raise SystemExit(f"verbatim/tiers length mismatch for {ident}: {len(verbatim)} vs {len(tiers_raw)}")
        verbatim, tiers_raw, dropped = drop_bear_offensive_dup(spec_name, profile, verbatim, tiers_raw)
        extra = []
        if dropped:
            extra.append(
                "Wowhead typo: the Offensive list prints Strength as both item 6 and item 8. "
                "The second occurrence is dropped; the first is kept."
            )
        if spec_name == "Feral (Bear)" and profile == "Defensive":
            extra.append(
                "The page body cites an Armor cap of 17265, but the numbered list is just "
                "'Armor' with no 'until' wording, so no armor cap is applied."
            )
        if spec_name == "Survival":
            extra.append(
                "The numbered list is '% Hit Chance' with no 'until' cap; the same page "
                "states the 8% yellow-hit cap in the body (9% before 2026-11-20), and that cap is applied."
            )
        caps = rec.get("caps") or {}
        tiers = []
        post_cap_words: set = set()
        who = f"{class_name} {spec_name}" + (f" ({profile})" if profile else "")
        for raw, line in zip(tiers_raw, verbatim):
            # Retribution (2026-11-23) ranks "per 1%" / "per +1": "Hit Chance
            # (1%)" and "Weapon Skill (+1)" are unit markers, not caps. Strip
            # them so the page's real caps (its caps map) are what apply.
            line = re.sub(r"\s*\((?:1%|\+1)\)", "", line)
            t = build_tier(raw, line, caps, class_name, profile_kind, who, post_cap_words)
            if t is None:
                raise SystemExit(f"empty tier for {ident}: {raw}")
            tiers.append(t)
            # An earlier ">N" tier for the stat is what an "(Otherwise)" line
            # inherits its after-floor from (see parse_cap).
            if t["stats"] and re.search(r">\s*\d", line):
                post_cap_words.add(t["stats"][0])
        apply_second_caps(tiers)
        # Preserve trailing duplicate post-cap tiers (notably Wowhead's
        # "Defense (Otherwise)" tier 8 on Feral Bear raid). It is intentionally
        # kept as an inert bottom tier so Dodge (tier 7, a survival stat) is
        # never promoted into the MINOR_LOSS_BOTTOM_TIERS forgiven slot
        # (Batch 2 audit B3).
        caveat_entry = caveats.get(f"{token}.{key}") or {}
        raid_caveat = caveat_entry.get("raid")
        dungeon_caveat = caveat_entry.get("dungeon")
        leveling_caveat = caveat_entry.get("leveling")
        caveat_source = caveat_sources.get(f"{token}.{key}")
        lv_key = (class_name, spec_name, profile) if (class_name, spec_name, profile) in leveling else (class_name, spec_name, None)
        lv_rec = leveling.get(lv_key)
        lv_block = None
        if lv_rec is not None:
            lv_block = emit_leveling(
                display, lv_rec, class_name, profile_kind,
                leveling_caveat, caveat_source if leveling_caveat else None,
            )
            leveling_used.add(lv_key)
        dg_key = (class_name, spec_name, profile) if (class_name, spec_name, profile) in dungeon else (class_name, spec_name, None)
        dg_rec = dungeon.get(dg_key)
        dg_block = None
        if dg_rec is not None:
            dg_block = emit_dungeon(
                display, dg_rec, class_name, profile_kind,
                dungeon_caveat, caveat_source if dungeon_caveat else None,
            )
            dungeon_used.add(dg_key)
        block = emit_profile(
            key, display, rec, tiers, extra,
            raid_caveat, caveat_source if raid_caveat else None,
            lv_block, dg_block,
        )
        grouped[token].append(block)
        k = (token, key)
        if k in seen_keys:
            raise SystemExit(f"duplicate key {k}")
        seen_keys.add(k)

    unused = set(leveling) - leveling_used
    if unused:
        raise SystemExit(f"leveling list with no endgame profile: {sorted(unused)}")

    unused_d = set(dungeon) - dungeon_used
    if unused_d:
        raise SystemExit(f"dungeon list with no endgame profile: {sorted(unused_d)}")

    expected = set((CLASS_TOKEN[c], v[0]) for (c, s, p), v in SPEC_KEYS.items())
    if seen_keys != expected:
        raise SystemExit(f"key set mismatch: missing {expected-seen_keys} extra {seen_keys-expected}")

    out = [START, HEADER.rstrip(), "Verdict.WEIGHTS = {"]
    for token in CLASS_ORDER:
        out.append(f"\t{token} = {{")
        out.append("\n".join(grouped[token]))
        out.append("\t},")
    out.append("}")
    out.append(END)
    return "\n".join(out) + "\n"


def splice(lua: str, verdict_text: str) -> str:
    if START in verdict_text and END in verdict_text:
        pre = verdict_text.split(START, 1)[0]
        post = verdict_text.split(END, 1)[1]
        if post.startswith("\n"):
            post = post[1:]
        return pre + lua + post
    # First run: replace the ForeverDB WEIGHTS block.
    # Cut from the "THE WEIGHTS." comment through the closing of Verdict.WEIGHTS.
    m = re.search(
        r"-- THE WEIGHTS\. One profile per class AND talent spec.*?\nVerdict\.WEIGHTS = \{.*?\n\}\n",
        verdict_text,
        flags=re.S,
    )
    if not m:
        raise SystemExit("could not find the WEIGHTS block to replace in Verdict.lua")
    return verdict_text[: m.start()] + lua + verdict_text[m.end():]


def main() -> int:
    check_only = "--check" in sys.argv[1:]
    data = json.loads(JSON_PATH.read_text(encoding="utf-8"))
    lua = generate_lua(data)
    text = VERDICT_PATH.read_text(encoding="utf-8")
    new = splice(lua, text)
    if new == text:
        print("Verdict.lua already up to date")
        return 0
    if check_only:
        print("Verdict.lua is out of date with the data files; re-run tools/gen_wowhead_priorities.py")
        return 1
    VERDICT_PATH.write_text(new, encoding="utf-8", newline="\n")
    print(f"wrote {VERDICT_PATH.relative_to(ROOT)} ({len(lua.splitlines())} generated lines)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
