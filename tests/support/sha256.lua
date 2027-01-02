-- tests/support/sha256.lua — pure-Lua 5.1 SHA-256 (FIPS 180-4).
--
-- Zero bit/bit32 dependency: uses IEEE-754 double 32-bit unsigned arithmetic
-- (exact through 2^53) and 8-bit lookup tables for XOR/AND. Returns a
-- 64-character lowercase hex digest.

local floor = math.floor
local sbyte = string.byte
local schar = string.char
local sformat = string.format
local srep = string.rep

local TWO32 = 4294967296
local INV256 = 0.00390625 -- 1 / 256, exact in IEEE-754

-- Build 8-bit XOR and AND lookup tables (65,536 entries each) from 4-bit
-- nibble tables so module load is negligible.
local xor8 = {}
local and8 = {}
do
  local x4, a4 = {}, {}
  for a = 0, 15 do
    for b = 0, 15 do
      local x, y, xr, ar, p = a, b, 0, 0, 1
      for _ = 1, 4 do
        local xb = x % 2
        local yb = y % 2
        if xb ~= yb then
          xr = xr + p
        elseif xb == 1 then
          ar = ar + p
        end
        x = (x - xb) * 0.5
        y = (y - yb) * 0.5
        p = p * 2
      end
      x4[a * 16 + b] = xr
      a4[a * 16 + b] = ar
    end
  end
  for a = 0, 255 do
    local ah = (a - a % 16) -- a_hi * 16
    local al = (a % 16) * 16
    local base = a * 256
    for b = 0, 255 do
      local bh = (b - b % 16) * 0.0625 -- b_hi
      local bl = b % 16
      xor8[base + b] = x4[ah + bh] * 16 + x4[al + bl]
      and8[base + b] = a4[ah + bh] * 16 + a4[al + bl]
    end
  end
end

local function band(a, b)
  local a0 = a % 256; a = (a - a0) * INV256
  local a1 = a % 256; a = (a - a1) * INV256
  local a2 = a % 256; local a3 = (a - a2) * INV256
  local b0 = b % 256; b = (b - b0) * INV256
  local b1 = b % 256; b = (b - b1) * INV256
  local b2 = b % 256; local b3 = (b - b2) * INV256
  return and8[a0 * 256 + b0]
    + and8[a1 * 256 + b1] * 256
    + and8[a2 * 256 + b2] * 65536
    + and8[a3 * 256 + b3] * 16777216
end

local function bxor3(a, b, c)
  local a0 = a % 256; a = (a - a0) * INV256
  local a1 = a % 256; a = (a - a1) * INV256
  local a2 = a % 256; local a3 = (a - a2) * INV256
  local b0 = b % 256; b = (b - b0) * INV256
  local b1 = b % 256; b = (b - b1) * INV256
  local b2 = b % 256; local b3 = (b - b2) * INV256
  local c0 = c % 256; c = (c - c0) * INV256
  local c1 = c % 256; c = (c - c1) * INV256
  local c2 = c % 256; local c3 = (c - c2) * INV256
  return xor8[xor8[a0 * 256 + b0] * 256 + c0]
    + xor8[xor8[a1 * 256 + b1] * 256 + c1] * 256
    + xor8[xor8[a2 * 256 + b2] * 256 + c2] * 65536
    + xor8[xor8[a3 * 256 + b3] * 256 + c3] * 16777216
end

-- Initial hash values (first 32 bits of fractional parts of square roots of first 8 primes).
local H0_1 = 0x6a09e667
local H0_2 = 0xbb67ae85
local H0_3 = 0x3c6ef372
local H0_4 = 0xa54ff53a
local H0_5 = 0x510e527f
local H0_6 = 0x9b05688c
local H0_7 = 0x1f83d9ab
local H0_8 = 0x5be0cd19

-- Round constants (first 32 bits of fractional parts of cube roots of first 64 primes).
local K = {
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
  0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
  0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
  0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
  0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
  0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
}

-- Reusable message schedule table to avoid per-call allocations.
local W = {}

local function pad(msg)
  local len = #msg
  local bitLen = len * 8
  -- 64-bit big-endian bit length (exact for inputs up to 2^50 bytes).
  local hi = floor(bitLen / TWO32)
  local lo = bitLen % TWO32
  local zeroCount = (55 - len) % 64
  return msg
    .. "\128"
    .. srep("\0", zeroCount)
    .. schar(
      floor(hi / 16777216) % 256,
      floor(hi / 65536) % 256,
      floor(hi / 256) % 256,
      hi % 256,
      floor(lo / 16777216) % 256,
      floor(lo / 65536) % 256,
      floor(lo / 256) % 256,
      lo % 256
    )
end

local function sha256(msg)
  local padded = pad(msg)
  local h1, h2, h3, h4 = H0_1, H0_2, H0_3, H0_4
  local h5, h6, h7, h8 = H0_5, H0_6, H0_7, H0_8
  local plen = #padded

  for offset = 1, plen, 64 do
    for i = 1, 16 do
      local j = offset + (i - 1) * 4
      local b1, b2, b3, b4 = sbyte(padded, j, j + 3)
      W[i] = b1 * 16777216 + b2 * 65536 + b3 * 256 + b4
    end
    for i = 17, 64 do
      local x = W[i - 15]
      local r7 = (x % 128) * 33554432 + (x - x % 128) * 0.0078125 -- rotr 7
      local r18 = (x % 262144) * 16384 + (x - x % 262144) * 0.000003814697265625 -- rotr 18
      local s3 = (x - x % 8) * 0.125 -- shr 3
      local s0 = bxor3(r7, r18, s3)

      local y = W[i - 2]
      local r17 = (y % 131072) * 32768 + (y - y % 131072) * 0.00000762939453125 -- rotr 17
      local r19 = (y % 524288) * 8192 + (y - y % 524288) * 0.0000019073486328125 -- rotr 19
      local s10 = (y - y % 1024) * 0.0009765625 -- shr 10
      local s1 = bxor3(r17, r19, s10)

      W[i] = (W[i - 16] + s0 + W[i - 7] + s1) % TWO32
    end

    local a, b, c, d = h1, h2, h3, h4
    local e, f, g, h = h5, h6, h7, h8

    for i = 1, 64 do
      local er6 = (e % 64) * 67108864 + (e - e % 64) * 0.015625 -- rotr 6
      local er11 = (e % 2048) * 2097152 + (e - e % 2048) * 0.00048828125 -- rotr 11
      local er25 = (e % 33554432) * 128 + (e - e % 33554432) * 0.0000000298023223876953125 -- rotr 25
      local S1 = bxor3(er6, er11, er25)

      local ch = g + band(e, f) - band(e, g)
      local temp1 = (h + S1 + ch + K[i] + W[i]) % TWO32

      local ar2 = (a % 4) * 1073741824 + (a - a % 4) * 0.25 -- rotr 2
      local ar13 = (a % 8192) * 524288 + (a - a % 8192) * 0.0001220703125 -- rotr 13
      local ar22 = (a % 4194304) * 1024 + (a - a % 4194304) * 0.0000002384185791015625 -- rotr 22
      local S0 = bxor3(ar2, ar13, ar22)

      local ab = band(a, b)
      local maj = ab + band(c, a + b - 2 * ab)
      local temp2 = (S0 + maj) % TWO32

      h = g
      g = f
      f = e
      e = (d + temp1) % TWO32
      d = c
      c = b
      b = a
      a = (temp1 + temp2) % TWO32
    end

    h1 = (h1 + a) % TWO32
    h2 = (h2 + b) % TWO32
    h3 = (h3 + c) % TWO32
    h4 = (h4 + d) % TWO32
    h5 = (h5 + e) % TWO32
    h6 = (h6 + f) % TWO32
    h7 = (h7 + g) % TWO32
    h8 = (h8 + h) % TWO32
  end

  return sformat("%08x%08x%08x%08x%08x%08x%08x%08x", h1, h2, h3, h4, h5, h6, h7, h8)
end

return sha256
