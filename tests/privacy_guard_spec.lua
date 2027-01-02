-- privacy_guard_spec.lua — the PUBLIC-REPO privacy guard over the WHOLE repo.
--
-- The repo is public. Every tracked text file in the repo tree — extensions
-- .lua, .md, .txt, .toc, .xml, .json, .yml, .yaml — is walked from the repo
-- root and checked against the matchers below, each stated here so the check
-- is auditable. The walk excludes ONLY `tests/privacy_guard_spec.lua` itself
-- and the `.git` directory (never descended into); no directory is exempt
-- (not docs/, evidence/, MightiePack/ or tests/fixtures/).
--
-- Cryptographic limit (be honest): the denylist hashes below use a committed,
-- public salt (`SALT = "mightiepack-privacy-guard-v1:"`). Personal names are
-- dictionary-guessable, so salted SHA-256 provides DETERRENCE against casual
-- reading and scraping — NOT cryptographic secrecy.
--
--  1. LIVE-SV DUMP HEADER. A WoW client SavedVariables write carries no Lua
--     comment banner: its FIRST non-blank line is the assignment itself, e.g.
--         MightiePackDB = {
--         MightiePackWhisperDB = {
--         ChestAdvisorDB = {
--     So a file whose first non-blank line is `<clientSVName> = {` (names:
--     MightiePackDB, MightiePackWhisperDB, MightiePackWhisperCharDB,
--     MightiePackCharDB, MightiePack_TownListDB, ChestAdvisorDB, NodeTrailDB,
--     StatForgeDB, OnTheGrindDB) FAILS — that is the exact live-dump shape the
--     old fixtures had. The committed synthetic fixtures open with a
--     `-- Synthetic ... FICTIONAL DATA ONLY` comment banner and are small, so
--     they never match.
--
--  2. OLD LIVE FIXTURE NAMES, in any scanned path or file content
--     (case-insensitive): 3 salted SHA-256 hashes in HASH_OLD_FIXTURE below,
--     checked against `[%w%-]+` tokens containing `-` (full token plus
--     2-segment, hyphen-wrapped 2-segment, and 3-segment windows).
--
--  3. THE REAL HANG EVIDENCE SV PATH token (included in HASH_OLD_FIXTURE).
--
--  4. THE NAME DENYLIST (case-insensitive):
--       18 real player / character / owner entries (4 single-word in
--       HASH_DENY_SINGLE + 14 two-word pairs in HASH_DENY_PAIR, gated by 11
--       distinct first-word hashes in HASH_PAIR_FIRST so pair hashing only
--       runs when the preceding `%w+` token is a known first word). Two
--       redundant full-name entries whose first words are already covered by
--       single-word entries were dropped during the hash migration.
--       Rule 4 splits raw `%w+` tokens at camelCase and letter/digit
--       boundaries before lowercasing (plus `-s`/`-es` plural stripping on
--       tokens and pairs, B18-01), which also flags the HASH_DENY_WORD entry
--       inside camelCase identifiers (B18-02/04).
--       (Whitemane is deliberately NOT listed — it is a realm name.)
--       plus a lowercase substring scan (HASH_DENY_SUBSTR, 18 hashes covering
--       the 4 single-word entries + 14 space-stripped joined pairs, gated by
--       HASH_SUBSTR_PREFIX3 at the exact known lengths with SUBSTR_MIN_LEN = 8)
--       over `%a+` tokens to catch all-lowercase joins (`myname`, `namething`,
--       `namereport.md`) and `-es` plurals (B18-05); HASH_DENY_WORD is NOT
--       included in HASH_DENY_SUBSTR;
--       plus 1 word-boundary token (HASH_DENY_WORD), matched per `%w+` token
--       and camelCase/digit sub-token so `IsTankRole`, `specTank`, `totalsTank`
--       never match;
--       plus the OS username (DENY_OSUSER): stays SUBSTRING matching per
--       owner ruling (hex-encoded needle decoded at load), EXCEPT the public
--       repo slug `jnickles85-bit` (GitHub owner in URLs/repo tables), which
--       is stripped before the search.
--
-- The spec skips ITSELF (tests/privacy_guard_spec.lua) because the matchers
-- and synthetic self-test vectors are its own data, and never descends into
-- `.git`. Nothing else is excluded.
--
-- It also pins the committed synthetic fixtures themselves: both must exist,
-- be small (< 4 KB each — the live dumps were 5.5 KB and 26 KB) and stay
-- fictional. On dd7f236 (before the scrub) this spec FAILS. At the scrub head
-- it passes.
--
-- Run from the repo root:  lua5.1 tests/privacy_guard_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)[/\\]tests[/\\][^/\\]+$") or "."

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. msg .. "\n")
  end
end

local SELF = "tests/privacy_guard_spec.lua"

-- ── Repo root ──────────────────────────────────────────────────────────────

-- The repo root as an absolute forward-slash path: the spec may be run from
-- the repo root as `lua tests/privacy_guard_spec.lua` (root "."), in which case
-- the directory listing's absolute output needs the real prefix to strip.
local function absRoot()
  local r = root:gsub("\\", "/")
  if r ~= "." and (r:match("^%a:/") or r:match("^/")) then
    return (r:gsub("/+$", ""))
  end
  local p = io.popen((package.config:sub(1, 1) == "\\") and "cd" or "pwd")
  local c = p and p:read("*a") or ""
  if p then
    p:close()
  end
  c = c:gsub("[\r\n]+$", ""):gsub("\\", "/"):gsub("/+$", "")
  -- Run from inside tests/ (source `privacy_guard_spec.lua`): the repo root is
  -- the parent of that directory.
  if c:match("/tests$") then
    c = c:gsub("/tests$", "")
  end
  if c == "" then
    return "."
  end
  return c
end
local PROOT = absRoot()

local sha256 = dofile(PROOT .. "/tests/support/sha256.lua")

-- Public committed salt (deterrence, not secrecy — see header comment).
local SALT = "mightiepack-privacy-guard-v1:"

local hashCache = {}
local function memoSha256(tok)
  local h = hashCache[tok]
  if not h then
    h = sha256(SALT .. tok)
    hashCache[tok] = h
  end
  return h
end

local prefix3Cache = {}
local function memoPrefix3(p3)
  local h = prefix3Cache[p3]
  if not h then
    h = sha256(SALT .. "p3:" .. p3)
    prefix3Cache[p3] = h
  end
  return h
end

local function unhex(h)
  return (h:gsub("%x%x", function(cc)
    return string.char(tonumber(cc, 16))
  end))
end

-- ── The matchers ───────────────────────────────────────────────────────────

-- Rule 1: client SavedVariables names that a real client dump starts with.
local SV_DUMP_VARS = {
  MightiePackDB = true,
  MightiePackWhisperDB = true,
  MightiePackWhisperCharDB = true,
  MightiePackCharDB = true,
  MightiePack_TownListDB = true,
  ChestAdvisorDB = true,
  NodeTrailDB = true,
  StatForgeDB = true,
  OnTheGrindDB = true,
}

-- Rule 2/3: salted SHA-256 hashes of old fixture / hang-evidence path tokens.
local HASH_OLD_FIXTURE = {
  ["c1933f87aa47d358f6bd5f0896095654546f02c08d7a09af59b9767d00052b10"] = true,
  ["4d24e0e33568800a0ae1589505ba29806bed16a538b2de06544b5454faffd304"] = true,
  ["88adbc911a12f8a8649b78333d5db4a66f280125dd9ce1d61c5b246fc6212667"] = true,
}

-- Rule 4: salted SHA-256 name denylist (4 single-word + 14 two-word entries).
-- Whitemane is deliberately NOT on the denylist: it is a realm name.
local HASH_DENY_SINGLE = {
  ["6d2ef50279be438776a6aafdcd3738b7d7a10cb82f6c5f3cc2772f7fb3f06670"] = true,
  ["7243e4a5ac7a65fe6872269262fba3d27ad814b48c1f55254fc8adac4eebf756"] = true,
  ["1140355001b18f8b6857b74bf7519af246b90dd4c0beba763b670a4025ad04ff"] = true,
  ["4c7310f857813f3195747c67327c94cccdf1c9d91d4b1dca82f5e660287e9f5d"] = true,
}

local HASH_DENY_PAIR = {
  ["266b644036192a775771c7e1353d09cb10611419b19af12d47435777351a577b"] = true,
  ["f07a81e3e265741c88e7daabd4b2611d4ff104ad744b03fbd0bf0efcfe727f54"] = true,
  ["ecb35daf0e4b4a9d2469f7b504c9a0ccf0e15bb07f743471d596ffc1a0468bb9"] = true,
  ["8819f5d26d54f53c4f2d780190e36185e634e4ee86cfa9356857cb9dbc4a6dc7"] = true,
  ["1307361c37d3d952c24f1f275fc1553c6228a7052713a53f26b9284bcfee5077"] = true,
  ["b0ac4a61d1780af82578a7084776dcaf559480e6d11f07af158ec5e42e383b1c"] = true,
  ["c16439ced8e95b9250add08a164d8c87e6f04db3955ebd8a6e0f424596e4f33a"] = true,
  ["ab5176ba5df32564c43cb7cfc20f78a25c38fc491bf33ca95f19c1c16f007815"] = true,
  ["3a5635eca676dc3b2b167fda360f5ba16e331bccc14393c208ff160e6c98c327"] = true,
  ["723f7505c074055951a248aa4fc7c5ae7f6177808bbeb265c26b8658268c2c7b"] = true,
  ["7edcf26d8539a6b5aa77a1c3d83c8fc3be9fdcb6332c50332123163d9a2f6739"] = true,
  ["d0b6de03e3846080f0ebc760ed4d48d43feb797ffb06bcb2373e41e68006a71b"] = true,
  ["35208e26e77fad794401f81057d8d242def6f14e040be43e9d3cebc391fe1241"] = true,
  ["d5f2aed533753f27a824858aac4b5e50b4e7df770910684c5ecdf5c6283f080b"] = true,
}

-- First-word gate for HASH_DENY_PAIR: pair hashing only runs when prevHash hits.
local HASH_PAIR_FIRST = {
  ["17ee02eb23f76b11d758847d3f09b6acbbeccbf56d3d9142e2aafce10f8e622a"] = true,
  ["3027b2f1e4ff21c3bf83c660df08a397ecf185d54d1a9e2ba6da94d4a63812ca"] = true,
  ["468366c1ad030fa5bc4cb34bad0abdcd020af04cb9aeec08dba08b25ffb2958d"] = true,
  ["5eff462c4fb6223dfc20f72546aabb242dfb3a1704ec3f3484eacb2d9ca63923"] = true,
  ["64d9a6bede1823b22c94faa8d63d87321bbb757f28a15621ca75e882ebeea704"] = true,
  ["b521f2ef0e39b696822763a8b967ba2088cff112c62e25a3a2774bcc1ef1d8fb"] = true,
  ["d38d85d83058bd7e20e2dc6a0e722dbd89102bd05d44c80b36a5406b55ec4331"] = true,
  ["d9f010d6fa9aeb1fdb970c86af153da5e6f4fd6ba3d0d9caf74c3522c4cd9b85"] = true,
  ["e2f0095032550bd8b7d0b428ec64a7e3ac4a9991c15c277ccf1969dae8e23731"] = true,
  ["e90b16b1d969c6582cb66e7d388694f9cc337e71ee0d4edba2fb462b897d5fe6"] = true,
  ["f02710d27929d0ee999ac02b91fae20bdf457e583aee756e3fca1f99618851a1"] = true,
}

-- Lowercase substring denylist (B18-05): 4 single-word + 14 space-stripped
-- joined pairs (HASH_DENY_WORD is intentionally excluded). Gated by salted
-- 3-char prefix hashes mapped to the exact known target lengths.
local SUBSTR_MIN_LEN = 8

local HASH_DENY_SUBSTR = {
  ["04a7517e16d0e9499f56aeb846b2d82146ecfbe98365c4b55620b0fe1f410613"] = true,
  ["1140355001b18f8b6857b74bf7519af246b90dd4c0beba763b670a4025ad04ff"] = true,
  ["134d2ae6f82bdd41f5f228da0150cd4d6003c5f94ac9884b7b1b816fda0e8780"] = true,
  ["1a0500caeacf1813d1c7c78244a663a627cbae7af9df5cc61845d06170655b09"] = true,
  ["1d67e509bd989a58044a1549acafe2e7fd7ee77b15730f462c84d575b318c628"] = true,
  ["26b5b21586e01d3a5eb5b594df8c3a71d57578347f1ef933c203c9039d493aa7"] = true,
  ["2ed5221f9ddad17bd299470c78affb95d28a57820ff8935a4ad78959e3e97664"] = true,
  ["37c4bf91a532a068034fa344985bcf100373430be38824a9794f22e3138cbd63"] = true,
  ["4af05c2e132f0cc4725bbc241e8a3dbfb2b304cee6de5bbfd84ecb4626b69a7f"] = true,
  ["4b73fb21088d0d429bf4899d1924d11445c05db5fa448c878ac18751a5754309"] = true,
  ["4c7310f857813f3195747c67327c94cccdf1c9d91d4b1dca82f5e660287e9f5d"] = true,
  ["4dc5438f73acf9b5c08b9937ae7d3cbc853e50037d8fcab249e7efedf55f18aa"] = true,
  ["58a3f39bad6c9f2e84b664e47f2c2608886195c60310670a8f63b1bba4422b54"] = true,
  ["6d2ef50279be438776a6aafdcd3738b7d7a10cb82f6c5f3cc2772f7fb3f06670"] = true,
  ["7243e4a5ac7a65fe6872269262fba3d27ad814b48c1f55254fc8adac4eebf756"] = true,
  ["ad6aa06793b57a7fb73d3990fabab917e8e5fa83ac31378e0d5325e1707a26cd"] = true,
  ["d77bad987ec2777950a4ffdbf08c763068205a6189b5dca0222d5f2947edc56b"] = true,
  ["efd39da0a4b963aded2fc22cd582ae237639ad4d9e48b8cd8d671838196e8e59"] = true,
}

local HASH_SUBSTR_PREFIX3 = {
  ["0d80f9dd03f76d417b787964261e1f53fbf4e58fe8d69b97b50ba3cbd4adbb59"] = { 15 },
  ["1e72872f6a4679c3fef5ce3dda52ab94c447c9567212fcac9f38afb8d99c5fe2"] = { 15 },
  ["2f00936f1639d7f8281678563abcc7591a76ffe116dcd4988adda0a8484a1e82"] = { 9 },
  ["5f56265536d5f0f8bdc6d6e71ac646ff8fa467dd7025e7f022a6ea9eb634f468"] = { 16 },
  ["5ff13ef0b88015b409741b0b59a54361b0ad52769b8fec4ce862dc6eff18e1bf"] = { 14 },
  ["8007d8d59459485b0141a9f7e7a98acb3b678b2ae757a1c76af08e170a9b5a0d"] = { 12 },
  ["a9d09feaa6e446486810ba77f3211be320b6d2c95e69d89527a9c7a2546a6d0d"] = { 11, 12 },
  ["b49da8002d94ef22564b72e5a1ca1206c612199764638c85d485684d2e9debf2"] = { 11 },
  ["b5b034ab5ecab0e0ae31063bd419a745868a13778109449112918739d99e1438"] = { 15 },
  ["b996c8b0da0235e890147d0a4fb11a524e89c9f47b9a27e838e5dbd0d9ff5b72"] = { 9 },
  ["bfb9bed6a4ea4ff874914acab26eea67fa2ac0750521b3adaab82ca58e4eff3b"] = { 13 },
  ["ec8a5c033cc36406a6a146ead8e8d3e2fb48e4e7333fa169c2b7a98808c11494"] = { 13 },
  ["f58cfb4b9b21307771bac2cb628ba7421eaac086d35d500e9d75fda16b15c1cf"] = { 15 },
  ["f6a4d5499ec917dfe893d799287a9bd2802e8a03d739730acf6b685354d92901"] = { 11 },
  ["fda5e66fe1e216c06fd5ddcd4e6a3bd180a0806a4964bd08fa7dad593f57778b"] = { 8 },
}

-- Word-boundary denylist entry: never matches IsTankRole / specTank / totalsTank.
local HASH_DENY_WORD = {
  ["b74f3583bd1e91cf382be56c9cd0a344ce8214b51910eeabc21828889dc24ad6"] = true,
}

-- Owner ruling: DENY_OSUSER stays plain substring matching (hex-encoded needle)
-- so embedded path fragments are still caught outside ALLOWED_SLUG.
local DENY_OSUSER = unhex("6a6e69636b")
local ALLOWED_SLUG = "jnickles85-bit"

local LIVE_MATCHERS = {
  svDumpVars = SV_DUMP_VARS,
  hashOldFixture = HASH_OLD_FIXTURE,
  hashSingle = HASH_DENY_SINGLE,
  hashPair = HASH_DENY_PAIR,
  hashPairFirst = HASH_PAIR_FIRST,
  hashDenySubstr = HASH_DENY_SUBSTR,
  hashSubstrPrefix3 = HASH_SUBSTR_PREFIX3,
  substrMinLen = SUBSTR_MIN_LEN,
  hashWord = HASH_DENY_WORD,
  denyOsuser = DENY_OSUSER,
  allowedSlug = ALLOWED_SLUG,
}

-- ── Scanning helpers ───────────────────────────────────────────────────────

local function firstNonBlankLine(content)
  for line in content:gmatch("[^\r\n]+") do
    if line:match("%S") then
      return line
    end
  end
  return nil
end

local function countPlain(hay, needle)
  local n, i = 0, 1
  while true do
    local a, b = hay:find(needle, i, true)
    if not a then
      return n
    end
    n = n + 1
    i = b + 1
  end
end

local function stripPlain(hay, needle)
  local out, i = {}, 1
  while true do
    local a, b = hay:find(needle, i, true)
    if not a then
      out[#out + 1] = hay:sub(i)
      return table.concat(out)
    end
    out[#out + 1] = hay:sub(i, a - 1)
    i = b + 1
  end
end

local function scanHyphenTokens(text, hashOldFixture, hits)
  for tok in text:gmatch("[%w%-]+") do
    if tok:find("-", 1, true) then
      local th = memoSha256(tok)
      if hashOldFixture[th] then
        hits[th] = (hits[th] or 0) + 1
      end
      local segs = {}
      for seg in tok:gmatch("%w+") do
        segs[#segs + 1] = seg
      end
      local n = #segs
      for i = 1, n - 1 do
        local s2 = segs[i] .. "-" .. segs[i + 1]
        if s2 ~= tok then
          local h2 = memoSha256(s2)
          if hashOldFixture[h2] then
            hits[h2] = (hits[h2] or 0) + 1
          end
        end
        local hw = "-" .. s2 .. "-"
        if hw ~= tok then
          local hwH = memoSha256(hw)
          if hashOldFixture[hwH] then
            hits[hwH] = (hits[hwH] or 0) + 1
          end
        end
        if i <= n - 2 then
          local s3 = s2 .. "-" .. segs[i + 2]
          if s3 ~= tok then
            local h3 = memoSha256(s3)
            if hashOldFixture[h3] then
              hits[h3] = (hits[h3] or 0) + 1
            end
          end
        end
      end
    end
  end
end

local pluralFormsCache = {}
local function pluralForms(tok)
  local list = pluralFormsCache[tok]
  if list then
    return list
  end
  list = { tok }
  if #tok >= 4 and tok:sub(-1) == "s" then
    list[#list + 1] = tok:sub(1, -2)
  end
  if #tok >= 5 and tok:sub(-2) == "es" then
    list[#list + 1] = tok:sub(1, -3)
  end
  pluralFormsCache[tok] = list
  return list
end

local function addPluralForms(list, seenSet, v)
  if not v then
    return
  end
  local forms = pluralForms(v)
  for i = 1, #forms do
    local f = forms[i]
    if not seenSet[f] then
      seenSet[f] = true
      list[#list + 1] = f
    end
  end
end

local subtokCache = {}
local function rawTokenSubtokens(rawTok)
  local entry = subtokCache[rawTok]
  if entry then
    return entry
  end
  local full = rawTok:lower()
  local subs
  if not rawTok:find("%u") and not rawTok:find("%d") then
    subs = { full }
  else
    local s = rawTok
      :gsub("(%u+)(%u%l)", "%1 %2")
      :gsub("(%l)(%u)", "%1 %2")
      :gsub("(%a)(%d)", "%1 %2")
      :gsub("(%d)(%a)", "%1 %2")
    subs = {}
    for part in s:gmatch("%w+") do
      subs[#subs + 1] = part:lower()
    end
  end
  local seen, cands = {}, {}
  local function addCand(c)
    addPluralForms(cands, seen, c)
  end
  addCand(full)
  for i = 1, #subs do
    addCand(subs[i])
  end
  local firstAlpha, lastAlpha
  for i = 1, #subs do
    local sub = subs[i]
    if sub:find("%a") then
      if not firstAlpha then
        firstAlpha = sub
      end
      lastAlpha = sub
    end
  end
  local startToks, endToks = {}, {}
  local seenS, seenE = {}, {}
  addPluralForms(startToks, seenS, full)
  addPluralForms(startToks, seenS, subs[1])
  addPluralForms(startToks, seenS, firstAlpha)
  addPluralForms(endToks, seenE, full)
  addPluralForms(endToks, seenE, subs[#subs])
  addPluralForms(endToks, seenE, lastAlpha)
  entry = {
    full = full,
    subs = subs,
    cands = cands,
    startToks = startToks,
    endToks = endToks,
  }
  subtokCache[rawTok] = entry
  return entry
end

local function scanWordTokens(text, m, singleHits, wordHits, pairHits)
  local prevEndToks, prevEndHashes
  local hashSingle = m.hashSingle
  local hashWord = m.hashWord
  local hashPairFirst = m.hashPairFirst
  local hashPair = m.hashPair
  local function checkPairForms(firstTok, secondTok)
    local fForms = pluralForms(firstTok)
    local sForms
    for i = 1, #fForms do
      local ff = fForms[i]
      if hashPairFirst[memoSha256(ff)] then
        if not sForms then
          sForms = pluralForms(secondTok)
        end
        for j = 1, #sForms do
          local ph = memoSha256(ff .. " " .. sForms[j])
          if hashPair[ph] then
            pairHits[ph] = (pairHits[ph] or 0) + 1
          end
        end
      end
    end
  end
  for rawTok in text:gmatch("%w+") do
    local info = rawTokenSubtokens(rawTok)
    local cands = info.cands
    for i = 1, #cands do
      local h = memoSha256(cands[i])
      if hashSingle[h] then
        singleHits[h] = (singleHits[h] or 0) + 1
      end
      if hashWord[h] then
        wordHits[h] = (wordHits[h] or 0) + 1
      end
    end

    -- Cross-token pairs (consecutive full %w+ tokens and boundary sub-tokens).
    if prevEndToks then
      local startToks = info.startToks
      for i = 1, #prevEndToks do
        if hashPairFirst[prevEndHashes[i]] then
          local pt = prevEndToks[i]
          for j = 1, #startToks do
            local ph = memoSha256(pt .. " " .. startToks[j])
            if hashPair[ph] then
              pairHits[ph] = (pairHits[ph] or 0) + 1
            end
          end
        end
      end
    end

    -- Intra-token pairs (consecutive sub-tokens and consecutive alpha sub-tokens).
    local subs = info.subs
    local n = #subs
    if n > 1 then
      local prevAlpha
      local prevSub = subs[1]
      if prevSub:find("%a") then
        prevAlpha = prevSub
      end
      for i = 2, n do
        local sub = subs[i]
        checkPairForms(prevSub, sub)
        if prevAlpha and prevAlpha ~= prevSub and sub:find("%a") then
          checkPairForms(prevAlpha, sub)
        end
        prevSub = sub
        if sub:find("%a") then
          prevAlpha = sub
        end
      end
    end

    local endToks = info.endToks
    local endHashes = {}
    for i = 1, #endToks do
      endHashes[i] = memoSha256(endToks[i])
    end
    prevEndToks = endToks
    prevEndHashes = endHashes
  end
end

local substrTokChecked = setmetatable({}, { __mode = "k" })
local function scanLowerSubstrings(lowerText, m, subHits)
  local minLen = m.substrMinLen
  local p3map = m.hashSubstrPrefix3
  local denySub = m.hashDenySubstr
  local tokCache = substrTokChecked[m]
  if not tokCache then
    tokCache = {}
    substrTokChecked[m] = tokCache
  end
  for tok in lowerText:gmatch("%a+") do
    local tlen = #tok
    if tlen >= minLen then
      local found = tokCache[tok]
      if found == nil then
        local hits
        for i = 1, tlen - minLen + 1 do
          local lens = p3map[memoPrefix3(tok:sub(i, i + 2))]
          if lens then
            for j = 1, #lens do
              local L = lens[j]
              if i + L - 1 <= tlen then
                local h = memoSha256(tok:sub(i, i + L - 1))
                if denySub[h] then
                  if not hits then
                    hits = {}
                  end
                  hits[#hits + 1] = h
                end
              end
            end
          end
        end
        found = hits or false
        tokCache[tok] = found
      end
      if found then
        for i = 1, #found do
          local h = found[i]
          subHits[h] = (subHits[h] or 0) + 1
        end
      end
    end
  end
end

local function noteHashHits(rules, label, hitMap)
  local keys = {}
  for k in pairs(hitMap) do
    keys[#keys + 1] = k
  end
  table.sort(keys)
  for _, h in ipairs(keys) do
    rules[#rules + 1] = { rule = label .. " [" .. h:sub(1, 8) .. "]", count = hitMap[h] }
  end
end

local function scanBuffer(content, rel, m)
  local rules = {}

  local lower = content:lower()
  local relLower = rel:lower()

  -- Rule 1: the first non-blank line is a client SV assignment.
  local first = firstNonBlankLine(content)
  local var = first and first:match("^%s*([%w_]+)%s*=%s*{%s*$")
  if var and m.svDumpVars[var] then
    rules[#rules + 1] = { rule = "live-SV dump header", count = 1, sample = first:gsub("%s+$", "") }
  end

  -- Rule 2 + 3: old fixture names and the real hang evidence path token.
  local fixHits = {}
  scanHyphenTokens(lower, m.hashOldFixture, fixHits)
  scanHyphenTokens(relLower, m.hashOldFixture, fixHits)
  noteHashHits(rules, "live fixture/evidence hash", fixHits)

  -- Rule 4: hashed token denylist (single-word, word-boundary, two-word pairs).
  -- Pass raw (un-lowercased) text so camelCase splitting happens before lowercasing.
  local singleHits, wordHits, pairHits = {}, {}, {}
  scanWordTokens(content, m, singleHits, wordHits, pairHits)
  scanWordTokens(rel, m, singleHits, wordHits, pairHits)
  noteHashHits(rules, "denylist single hash", singleHits)
  noteHashHits(rules, "denylist word hash", wordHits)
  noteHashHits(rules, "denylist pair hash", pairHits)

  -- Rule 4 (B18-05): lowercase substring scan for all-lowercase joins and -es plurals.
  local subHits = {}
  scanLowerSubstrings(lower, m, subHits)
  scanLowerSubstrings(relLower, m, subHits)
  noteHashHits(rules, "denylist substr hash", subHits)

  -- Rule 4 (OS username): owner ruling keeps substring matching after
  -- stripping ALLOWED_SLUG.
  local osuserText = stripPlain(lower, m.allowedSlug)
  local osuserRel = stripPlain(relLower, m.allowedSlug)
  local ou = countPlain(osuserText, m.denyOsuser) + countPlain(osuserRel, m.denyOsuser)
  if ou > 0 then
    rules[#rules + 1] = {
      rule = "denylist OS user (outside " .. m.allowedSlug .. ")",
      count = ou,
    }
  end

  return rules
end

-- ── Unit self-tests (NIST vectors + synthetic in-memory matcher tests) ────

check(sha256("") == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
  "self-test: NIST SHA-256 empty string")
check(sha256("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
  "self-test: NIST SHA-256 'abc'")
check(sha256("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq")
  == "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1",
  "self-test: NIST SHA-256 448-bit vector")

do
  local function h(tok)
    return sha256((SALT .. tok):lower())
  end
  local synth = {
    svDumpVars = { FakeDumpDB = true },
    hashOldFixture = {
      [h("fake-fix-tok")] = true,
      [h("-wrap-pair-")] = true,
      [h("two-seg")] = true,
    },
    hashSingle = { [h("zyxword")] = true },
    hashPair = { [h("alphafoo betabar")] = true },
    hashPairFirst = { [h("alphafoo")] = true },
    hashDenySubstr = {
      [h("zyxword")] = true,
      [h("alphafoobetabar")] = true,
    },
    hashSubstrPrefix3 = {
      [h("p3:zyx")] = { 7 },
      [h("p3:alp")] = { 15 },
    },
    substrMinLen = 7,
    hashWord = { [h("gammabaz")] = true },
    denyOsuser = "fakeuser",
    allowedSlug = "fake-slug",
  }

  local function countRule(rules, prefix)
    local total = 0
    for _, r in ipairs(rules) do
      if r.rule:sub(1, #prefix) == prefix then
        total = total + r.count
      end
    end
    return total
  end

  check(#scanBuffer("-- clean comment\nlocal x = 1\n", "tests/clean.lua", synth) == 0,
    "self-test: clean synthetic input yields 0 hits")
  check(countRule(scanBuffer("Hello ZyxWord!", "a.lua", synth), "denylist single hash") == 1,
    "self-test: single-word hash hit (case-insensitive)")
  check(countRule(scanBuffer("Alphafoo Betabar", "a.lua", synth), "denylist pair hash") == 1,
    "self-test: 2-word pair hash hit")
  check(countRule(scanBuffer("Alphafoo Other", "a.lua", synth), "denylist pair hash") == 0,
    "self-test: non-matching 2-word pair does not hit")
  check(countRule(scanBuffer("a gammabaz b", "a.lua", synth), "denylist word hash") == 1,
    "self-test: DENY_WORD hit")
  check(countRule(scanBuffer("isgammabazrole", "a.lua", synth), "denylist word hash") == 0,
    "self-test: DENY_WORD respects non-split word boundaries")
  check(countRule(scanBuffer("Zyxword85", "a.lua", synth), "denylist single hash") == 1,
    "self-test: single-word hash hit across letter/digit boundary")
  check(countRule(scanBuffer("fooZyxwordBar", "a.lua", synth), "denylist single hash") == 1,
    "self-test: single-word hash hit inside camelCase identifier")
  check(countRule(scanBuffer("Zyxwords", "a.lua", synth), "denylist single hash") == 1,
    "self-test: single-word hash hit with trailing 's' stripped")
  check(countRule(scanBuffer("Zyxwords85", "a.lua", synth), "denylist single hash") == 1,
    "self-test: single-word hash hit with trailing 's' before digits")
  check(countRule(scanBuffer("AlphafooBetabar", "a.lua", synth), "denylist pair hash") == 1,
    "self-test: 2-word pair hash hit across camelCase boundary")
  check(countRule(scanBuffer("Alphafoo85 Betabar", "a.lua", synth), "denylist pair hash") == 1,
    "self-test: 2-word pair hash hit across digit boundary before space")
  check(countRule(scanBuffer("Alphafoo Betabars", "a.lua", synth), "denylist pair hash") == 1,
    "self-test: cross-token pair hit with last-word '-s' plural")
  check(countRule(scanBuffer("AlphafooBetabars", "a.lua", synth), "denylist pair hash") == 1,
    "self-test: camelCase pair hit with last-word '-s' plural")
  check(countRule(scanBuffer("Alphafoo Betabares", "a.lua", synth), "denylist pair hash") == 1,
    "self-test: cross-token pair hit with last-word '-es' plural")
  check(countRule(scanBuffer("AlphafooBetabares", "a.lua", synth), "denylist pair hash") == 1,
    "self-test: camelCase pair hit with last-word '-es' plural")
  check(#scanBuffer("-- Alphafoo Betabars", "a.lua", synth) > 0,
    "self-test: comment with pluralized spaced pair fails cleanly")
  check(#scanBuffer("-- AlphafooBetabars", "a.lua", synth) > 0,
    "self-test: comment with pluralized camelCase pair fails cleanly")
  check(countRule(scanBuffer("myzyxword", "a.lua", synth), "denylist substr hash") == 1,
    "self-test: lowercase substr hit (prefix join)")
  check(countRule(scanBuffer("zyxwordthing", "a.lua", synth), "denylist substr hash") == 1,
    "self-test: lowercase substr hit (suffix join)")
  check(countRule(scanBuffer("zyxwordreport.md", "a.lua", synth), "denylist substr hash") == 1,
    "self-test: lowercase substr hit (filename stem)")
  check(countRule(scanBuffer("zyxwordes", "a.lua", synth), "denylist substr hash") == 1,
    "self-test: lowercase substr hit ('-es' plural)")
  check(countRule(scanBuffer("myalphafoobetabarreport.md", "a.lua", synth), "denylist substr hash") == 1,
    "self-test: lowercase substr hit (joined pair embedded in filename)")
  check(countRule(scanBuffer("alphafoobetabares", "a.lua", synth), "denylist substr hash") == 1,
    "self-test: lowercase substr hit (joined pair '-es' plural)")
  check(countRule(scanBuffer("Gammabaz99", "a.lua", synth), "denylist word hash") == 1,
    "self-test: DENY_WORD hit across letter/digit boundary")
  check(countRule(scanBuffer("myGammabaz", "a.lua", synth), "denylist word hash") == 1,
    "self-test: DENY_WORD hit across camelCase boundary")
  check(countRule(scanBuffer("pre_fake-fix-tok_post", "a.lua", synth), "live fixture/evidence hash") == 1,
    "self-test: 3-segment hyphenated fixture hash hit")
  check(countRule(scanBuffer("pre-wrap-pair-post", "a.lua", synth), "live fixture/evidence hash") == 1,
    "self-test: hyphen-wrapped 2-segment fixture hash hit")
  check(countRule(scanBuffer("pre-two-seg-post", "a.lua", synth), "live fixture/evidence hash") == 1,
    "self-test: 2-segment hyphenated fixture hash hit")
  check(countRule(scanBuffer("path", "dir/fake-fix-tok.lua", synth), "live fixture/evidence hash") == 1,
    "self-test: fixture hash hit in relative path")
  check(countRule(scanBuffer("url fake-slug ok", "a.lua", synth), "denylist OS user") == 0,
    "self-test: ALLOWED_SLUG excluded from OS user check")
  check(countRule(scanBuffer("embeddedfakeusertok", "a.lua", synth), "denylist OS user") == 1,
    "self-test: DENY_OSUSER catches substring outside ALLOWED_SLUG")
  check(countRule(scanBuffer("fake-slug and fakeuser", "a.lua", synth), "denylist OS user") == 1,
    "self-test: DENY_OSUSER still hits when ALLOWED_SLUG also appears")
  check(countRule(scanBuffer("\n  FakeDumpDB = {\n", "a.lua", synth), "live-SV dump header") == 1,
    "self-test: SV_DUMP_VARS hit")
  check(countRule(scanBuffer("-- Synthetic FICTIONAL DATA ONLY\nFakeDumpDB = {\n", "a.lua", synth),
    "live-SV dump header") == 0,
    "self-test: commented synthetic header does not trip SV_DUMP_VARS")
end

-- ── File walk: the WHOLE repo tree ─────────────────────────────────────────

-- Only these extensions are scanned; nothing else is read.
local SCAN_EXT = {
  lua = true,
  md = true,
  txt = true,
  toc = true,
  xml = true,
  json = true,
  yml = true,
  yaml = true,
}

local function shellQuote(s)
  return "'" .. s:gsub("'", "'\\''") .. "'"
end

-- Recursively list every file under the repo root (POSIX paths, relative to
-- it). The `.git` directory is never descended into. Windows walks with `dir`
-- per directory; POSIX (CI) uses `find -name .git -prune`.
local function walkTree()
  local list = {}
  local sep = package.config:sub(1, 1)
  if sep == "\\" then
    local prefix = PROOT:lower() .. "/"
    local function walk(absDir)
      local function run(cmd)
        local p = io.popen(cmd .. " 2>nul")
        local out = p and p:read("*a") or ""
        if p then
          p:close()
        end
        return out
      end
      -- Subdirectories: skip `.git` entirely (never descend into it).
      for name in run('dir /b /ad "' .. absDir .. '"'):gmatch("[^\r\n]+") do
        if name ~= ".git" then
          walk(absDir .. sep .. name)
        end
      end
      -- Files.
      for name in run('dir /b /a-d "' .. absDir .. '"'):gmatch("[^\r\n]+") do
        local full = (absDir .. "/" .. name):gsub("\\", "/")
        local rel = full
        if full:sub(1, #prefix):lower() == prefix then
          rel = full:sub(#prefix + 1)
        end
        list[#list + 1] = rel
      end
    end
    walk((PROOT:gsub("/", "\\")))
  else
    local p = io.popen("find " .. shellQuote(PROOT)
      .. " -name .git -prune -o -type f -print 2>/dev/null")
    if p then
      local out = p:read("*a")
      p:close()
      local prefix = (PROOT == ".") and "./" or (PROOT .. "/")
      for line in (out or ""):gmatch("[^\r\n]+") do
        local rel = line
        if rel:sub(1, #prefix) == prefix then
          rel = rel:sub(#prefix + 1)
        end
        list[#list + 1] = rel
      end
    end
  end
  return list
end

local function scanRel(rel)
  local ext = rel:match("%.([%w_]+)$")
  if not ext or not SCAN_EXT[ext:lower()] then
    return false
  end
  -- Exclude ONLY the spec itself (its matchers are its own data) and `.git`.
  if rel == SELF then
    return false
  end
  if rel == ".git" or rel:sub(1, 5) == ".git/" then
    return false
  end
  return true
end

local files = {}
for _, rel in ipairs(walkTree()) do
  if scanRel(rel) then
    files[#files + 1] = rel
  end
end
table.sort(files)
check(#files > 100, "privacy guard: the walk found tracked text files in the repo tree (got "
  .. #files .. ") — a broken walk must not read as a pass")

-- ── The scan ───────────────────────────────────────────────────────────────

local t0 = os.clock()
local hitFiles, totalOccurrences, scanned = 0, 0, 0
for _, rel in ipairs(files) do
  if rel ~= SELF then
    scanned = scanned + 1
    local f = io.open(PROOT .. "/" .. rel, "rb")
    local rules
    if not f then
      rules = { { rule = "unreadable file", count = 1 } }
    else
      local content = f:read("*a") or ""
      f:close()
      rules = scanBuffer(content, rel, LIVE_MATCHERS)
    end
    if #rules > 0 then
      hitFiles = hitFiles + 1
      local parts = {}
      for _, r in ipairs(rules) do
        totalOccurrences = totalOccurrences + r.count
        parts[#parts + 1] = string.format("%s x%d%s", r.rule, r.count,
          r.sample and (" [e.g. " .. r.sample .. "]") or "")
      end
      check(false, "privacy guard: " .. rel .. " — " .. table.concat(parts, "; "))
    end
  end
end
local elapsed = os.clock() - t0

check(hitFiles == 0, string.format(
  "privacy guard: %d occurrence(s) in %d file(s) in the repo tree (%d scanned)",
  totalOccurrences, hitFiles, scanned))

-- ── The committed synthetic fixtures stay synthetic and small ──────────────

local FIXTURES = {
  "tests/fixtures/whispers-sv-account-fixture.lua",
  "tests/fixtures/whispers-sv-char-fixture.lua",
}
for _, rel in ipairs(FIXTURES) do
  local f = io.open(PROOT .. "/" .. rel, "rb")
  check(f ~= nil, "privacy guard: synthetic fixture exists: " .. rel)
  if f then
    local body = f:read("*a") or ""
    f:close()
    check(#body < 4096, "privacy guard: " .. rel .. " stays small ("
      .. #body .. " bytes; the live dumps were 5.5 KB and 26 KB)")
    check(body:find("FICTIONAL DATA ONLY", 1, true) ~= nil,
      "privacy guard: " .. rel .. " declares FICTIONAL DATA ONLY")
  end
end

if failed > 0 then
  io.stderr:write(string.format(
    "privacy_guard_spec: %d check(s) failed — %d occurrence(s) in %d file(s) (%d files scanned, %.2fs)\n",
    failed, totalOccurrences, hitFiles, scanned, elapsed))
  os.exit(1)
end
print(string.format("privacy_guard_spec: ok (%d files scanned, 0 hits, %.2fs)", scanned, elapsed))
