-- Snapshot of StatForge.Weights at NodeTrail origin/main 17298ce
-- (17298cec6e364b37a92bfca75b7b180eddcd3ccb), the base of card t_448207fc (A7(c)).
-- The 26 pre-split weight keys, one entry per class+spec key (21 keys,
-- 18 unique table objects), read by loading Constants.lua + Weights.lua in
-- Lua 5.1. Committed so the A7(c) spec can assert no existing number moved.
return {
  DRUID = {
    damager = { STR = 0, AGI = 0, STA = 0.3, INT = 0.8, SPI = 0.6, ARMOR = 0.2, BLOCK = 0, HIT = 0.4, CRIT = 0.5, AP = 0, RAP = 0, MP5 = 0.6, HP5 = 0, DEF = 0, DODGE = 0, PARRY = 0, WDN = 0, FAP = 0, HEAL = 0, SPHOLY = 0, SPFIRE = 0, SPFROST = 0, SPSHADOW = 0, SPNATURE = 0, SPARCANE = 0, SPOW = 1.2 },
    healer = { STR = 0, AGI = 0, STA = 0.3, INT = 0.7, SPI = 0.8, ARMOR = 0.2, BLOCK = 0, HIT = 0, CRIT = 0.4, AP = 0, RAP = 0, MP5 = 0.8, HP5 = 0, DEF = 0, DODGE = 0, PARRY = 0, WDN = 0, FAP = 0, HEAL = 1, SPHOLY = 0, SPFIRE = 0, SPFROST = 0, SPSHADOW = 0, SPNATURE = 0, SPARCANE = 0, SPOW = 0 },
    melee = { STR = 1, AGI = 0.8, STA = 0.4, INT = 0, SPI = 0, ARMOR = 0.05, BLOCK = 0, HIT = 0.6, CRIT = 0.8, AP = 0.4, RAP = 0, MP5 = 0, HP5 = 0, DEF = 0, DODGE = 0, PARRY = 0, WDN = 6, FAP = 0.4, HEAL = 0, SPHOLY = 0, SPFIRE = 0, SPFROST = 0, SPSHADOW = 0, SPNATURE = 0, SPARCANE = 0, SPOW = 0 },
    spell = { STR = 0, AGI = 0, STA = 0.3, INT = 0.7, SPI = 0.8, ARMOR = 0.2, BLOCK = 0, HIT = 0, CRIT = 0.4, AP = 0, RAP = 0, MP5 = 0.8, HP5 = 0, DEF = 0, DODGE = 0, PARRY = 0, WDN = 0, FAP = 0, HEAL = 1, SPHOLY = 0, SPFIRE = 0, SPFROST = 0, SPSHADOW = 0, SPNATURE = 0, SPARCANE = 0, SPOW = 0 },
    tank = { STR = 0.5, AGI = 0.6, STA = 1, INT = 0, SPI = 0, ARMOR = 0.25, BLOCK = 0, HIT = 0, CRIT = 0, AP = 0, RAP = 0, MP5 = 0, HP5 = 0.3, DEF = 0.6, DODGE = 0.8, PARRY = 0, WDN = 6, FAP = 0, HEAL = 0, SPHOLY = 0, SPFIRE = 0, SPFROST = 0, SPSHADOW = 0, SPNATURE = 0, SPARCANE = 0, SPOW = 0 },
  },
  HUNTER = {
    melee = { STR = 0, AGI = 1, STA = 0.3, INT = 0.65, SPI = 0.1, ARMOR = 0.05, BLOCK = 0, HIT = 0.7, CRIT = 0.9, AP = 0.3, RAP = 0.45, MP5 = 0, HP5 = 0, DEF = 0, DODGE = 0, PARRY = 0, WDN = 6, FAP = 0, HEAL = 0, SPHOLY = 0, SPFIRE = 0, SPFROST = 0, SPSHADOW = 0, SPNATURE = 0, SPARCANE = 0, SPOW = 0 },
  },
  MAGE = {
    spell = { STR = 0, AGI = 0, STA = 0.3, INT = 0.8, SPI = 0.4, ARMOR = 0.2, BLOCK = 0, HIT = 0.8, CRIT = 0.6, AP = 0, RAP = 0, MP5 = 0.4, HP5 = 0, DEF = 0, DODGE = 0, PARRY = 0, WDN = 0, FAP = 0, HEAL = 0, SPHOLY = 0, SPFIRE = 1, SPFROST = 1, SPSHADOW = 0, SPNATURE = 0, SPARCANE = 0, SPOW = 1.2 },
  },
  PALADIN = {
    melee = { STR = 1, AGI = 0.5, STA = 0.3, INT = 0.09, SPI = 0, ARMOR = 0.05, BLOCK = 0, HIT = 0.7, CRIT = 1, AP = 0.4, RAP = 0, MP5 = 0, HP5 = 0, DEF = 0, DODGE = 0, PARRY = 0, WDN = 6, FAP = 0, HEAL = 0, SPHOLY = 0, SPFIRE = 0, SPFROST = 0, SPSHADOW = 0, SPNATURE = 0, SPARCANE = 0, SPOW = 0.3 },
    spell = { STR = 0, AGI = 0, STA = 0.3, INT = 0.8, SPI = 0.6, ARMOR = 0.2, BLOCK = 0, HIT = 0, CRIT = 0.6, AP = 0, RAP = 0, MP5 = 1.2, HP5 = 0, DEF = 0, DODGE = 0, PARRY = 0, WDN = 0, FAP = 0, HEAL = 1.2, SPHOLY = 0, SPFIRE = 0, SPFROST = 0, SPSHADOW = 0, SPNATURE = 0, SPARCANE = 0, SPOW = 0 },
    tank = { STR = 0.15, AGI = 0.35, STA = 1, INT = 0.2, SPI = 0, ARMOR = 0.35, BLOCK = 0.5, HIT = 0.8, CRIT = 0, AP = 0, RAP = 0, MP5 = 0, HP5 = 0, DEF = 1.2, DODGE = 0.65, PARRY = 0.6, WDN = 0, FAP = 0, HEAL = 0, SPHOLY = 0.8, SPFIRE = 0, SPFROST = 0, SPSHADOW = 0, SPNATURE = 0, SPARCANE = 0, SPOW = 0.8 },
  },
  PRIEST = {
    damager = { STR = 0, AGI = 0, STA = 0.3, INT = 0.8, SPI = 0.6, ARMOR = 0.2, BLOCK = 0, HIT = 0.4, CRIT = 0.5, AP = 0, RAP = 0, MP5 = 0.6, HP5 = 0, DEF = 0, DODGE = 0, PARRY = 0, WDN = 0, FAP = 0, HEAL = 0, SPHOLY = 0, SPFIRE = 0, SPFROST = 0, SPSHADOW = 1, SPNATURE = 0, SPARCANE = 0, SPOW = 1.2 },
    healer = { STR = 0, AGI = 0, STA = 0.3, INT = 0.7, SPI = 0.6, ARMOR = 0.2, BLOCK = 0, HIT = 0, CRIT = 0.4, AP = 0, RAP = 0, MP5 = 0.8, HP5 = 0, DEF = 0, DODGE = 0, PARRY = 0, WDN = 0, FAP = 0, HEAL = 0.8, SPHOLY = 0, SPFIRE = 0, SPFROST = 0, SPSHADOW = 0, SPNATURE = 0, SPARCANE = 0, SPOW = 0 },
    spell = { STR = 0, AGI = 0, STA = 0.3, INT = 0.8, SPI = 0.6, ARMOR = 0.2, BLOCK = 0, HIT = 0.4, CRIT = 0.5, AP = 0, RAP = 0, MP5 = 0.6, HP5 = 0, DEF = 0, DODGE = 0, PARRY = 0, WDN = 0, FAP = 0, HEAL = 0, SPHOLY = 0, SPFIRE = 0, SPFROST = 0, SPSHADOW = 1, SPNATURE = 0, SPARCANE = 0, SPOW = 1.2 },
  },
  ROGUE = {
    melee = { STR = 0.5, AGI = 1, STA = 0.3, INT = 0, SPI = 0, ARMOR = 0.05, BLOCK = 0, HIT = 0.8, CRIT = 0.9, AP = 0.4, RAP = 0, MP5 = 0, HP5 = 0, DEF = 0, DODGE = 0, PARRY = 0, WDN = 6, FAP = 0, HEAL = 0, SPHOLY = 0, SPFIRE = 0, SPFROST = 0, SPSHADOW = 0, SPNATURE = 0, SPARCANE = 0, SPOW = 0 },
  },
  SHAMAN = {
    healer = { STR = 0, AGI = 0, STA = 0.3, INT = 0.7, SPI = 0.8, ARMOR = 0.2, BLOCK = 0, HIT = 0, CRIT = 0.4, AP = 0, RAP = 0, MP5 = 0.8, HP5 = 0, DEF = 0, DODGE = 0, PARRY = 0, WDN = 0, FAP = 0, HEAL = 1, SPHOLY = 0, SPFIRE = 0, SPFROST = 0, SPSHADOW = 0, SPNATURE = 0, SPARCANE = 0, SPOW = 0 },
    melee = { STR = 1, AGI = 0.7, STA = 0.3, INT = 0.12, SPI = 0.06, ARMOR = 0.05, BLOCK = 0, HIT = 0.7, CRIT = 0.9, AP = 0.4, RAP = 0, MP5 = 0, HP5 = 0, DEF = 0, DODGE = 0, PARRY = 0, WDN = 6, FAP = 0, HEAL = 0, SPHOLY = 0, SPFIRE = 0, SPFROST = 0, SPSHADOW = 0, SPNATURE = 0, SPARCANE = 0, SPOW = 0 },
    spell = { STR = 0, AGI = 0, STA = 0.3, INT = 0.7, SPI = 0.8, ARMOR = 0.2, BLOCK = 0, HIT = 0, CRIT = 0.4, AP = 0, RAP = 0, MP5 = 0.8, HP5 = 0, DEF = 0, DODGE = 0, PARRY = 0, WDN = 0, FAP = 0, HEAL = 0, SPHOLY = 0, SPFIRE = 0, SPFROST = 0, SPSHADOW = 0, SPNATURE = 1, SPARCANE = 0, SPOW = 1 },
  },
  WARLOCK = {
    spell = { STR = 0, AGI = 0, STA = 0.3, INT = 0.7, SPI = 0.3, ARMOR = 0.2, BLOCK = 0, HIT = 0.8, CRIT = 0.7, AP = 0, RAP = 0, MP5 = 0.4, HP5 = 0, DEF = 0, DODGE = 0, PARRY = 0, WDN = 0, FAP = 0, HEAL = 0, SPHOLY = 0, SPFIRE = 0.8, SPFROST = 0, SPSHADOW = 1, SPNATURE = 0, SPARCANE = 0, SPOW = 1 },
  },
  WARRIOR = {
    melee = { STR = 1, AGI = 0.6, STA = 0.3, INT = 0, SPI = 0, ARMOR = 0.05, BLOCK = 0, HIT = 0.8, CRIT = 1.2, AP = 0.45, RAP = 0, MP5 = 0, HP5 = 0, DEF = 0, DODGE = 0, PARRY = 0, WDN = 6, FAP = 0, HEAL = 0, SPHOLY = 0, SPFIRE = 0, SPFROST = 0, SPSHADOW = 0, SPNATURE = 0, SPARCANE = 0, SPOW = 0 },
    tank = { STR = 0.6, AGI = 0.3, STA = 1, INT = 0, SPI = 0, ARMOR = 0.35, BLOCK = 0.5, HIT = 0.5, CRIT = 0, AP = 0.2, RAP = 0, MP5 = 0, HP5 = 0.3, DEF = 1.3, DODGE = 1.1, PARRY = 0.9, WDN = 0, FAP = 0, HEAL = 0, SPHOLY = 0, SPFIRE = 0, SPFROST = 0, SPSHADOW = 0, SPNATURE = 0, SPARCANE = 0, SPOW = 0 },
  },
}
