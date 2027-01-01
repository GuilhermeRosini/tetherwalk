-- SPDX-License-Identifier: GPL-3.0-or-later

-- The game's own texts in the player's language. Only the ROM's copy in memory changes, never the file: each translated text goes to
-- the unused end of the ROM, and the pointers to the English one are turned to it. The English text stays where it was, so what the mod
-- checks there is intact, and turning the translation off only turns the pointers back. Nothing is sent to the partner, who may play
-- in another language: a shared box is known by its English text's place (M.original).
--
-- The game's fonts lack a few letters (a and o with a tilde): they are drawn from the letter and the tilde the font does have.
local ROM_BASE = require("lib.loader").ROM_BASE
local romselect = require("lib.romselect")
local M = {}
M.__index = M

local GLYPH = 0x40 -- bytes of a glyph: four 8x8 tiles of 2 bits a pixel, top left, top right, bottom left, bottom right
local CHUNK = 4096

-- Read once at require time like the other data (mGBA's package.path changes afterwards)
local function data_of(name)
  local ok, d = pcall(require, name)
  return ok and type(d) == "table" and d or nil
end
local DATA, SIBS = data_of("data.translation"), data_of("data.sibs")

local back = {} -- [address of a translated text] = the address of the game's own

--- The address of the game's own text when this one is a translation's, else the same address.
---@param addr integer
---@return integer
function M.original(addr) return back[addr] or addr end

---@param env table mem.readRange, rom_write8(offset, value), and rom_write32 too where there is one: the whole game is half a megabyte of text
---@param data table? the texts (the routed ROM's by default)
---@param sibs table? the records of lib/sibtext.lua, whose pages follow three of the game's texts
function M.new(env, data, sibs)
  return setmetatable({ env = env, data = data or DATA, sibs = sibs or SIBS, on = false }, M)
end

local function unhex(h) return (h:gsub("%x%x", function(x) return string.char(tonumber(x, 16)) end)) end

-- Is there a translation into `lang` of the game that runs?
function M:has(lang)
  local d, cur = self.data, romselect.current
  return d ~= nil and d.lang == lang and cur ~= nil and cur.id == d.id
end

-- Only what differs is written, four bytes at a time where they lie on a word. offset: from the start of the ROM
function M:_put(offset, bytes)
  local write8, write32 = self.env.rom_write8, self.env.rom_write32
  for i = 1, #bytes, CHUNK do
    local want = bytes:sub(i, i + CHUNK - 1)
    local have = self.env.mem.readRange(ROM_BASE + offset + i - 1, #want)
    local base, k = offset + i - 2, 1
    while have ~= want and k <= #want do
      if write32 and (base + k) % 4 == 0 and k + 3 <= #want then
        local word = string.unpack("<I4", want, k)
        if word ~= string.unpack("<I4", have, k) then write32(base + k, word) end
        k = k + 4
      else
        if have:byte(k) ~= want:byte(k) then write8(base + k, want:byte(k)) end
        k = k + 1
      end
    end
  end
end

-- The texts at their places, one string from data.from on. Once per run, whatever the language is later: a saved state may hold the
-- address of one. False when something else already uses that part of the ROM.
function M:_place()
  if self.placed then return true end
  local d, parts = self.data, {}
  local at = d.from
  for i, t in ipairs(d.texts) do
    parts[i] = unhex(t[4])
    assert(t[2] == at, "translation: the texts are not one after the other")
    at = at + #parts[i]
  end
  local all = table.concat(parts)
  for i = 1, #all, CHUNK do
    local want = all:sub(i, i + CHUNK - 1)
    local have = self.env.mem.readRange(ROM_BASE + d.from + i - 1, #want)
    if have ~= want and have:find("[^\255]") then return false end
  end
  self:_put(d.from, all)
  for i, t in ipairs(d.texts) do
    back[ROM_BASE + t[2]] = ROM_BASE + t[1]
    self.size = self.size or {}
    self.size[t[1]] = #parts[i] - 1
  end
  self:_letters()
  self.placed = true
  return true
end

-- The byte where row r (0-15) of a glyph's left half starts
local function row_at(r) return r < 8 and r * 2 or 0x20 + (r - 8) * 2 end

function M:_letters()
  local d, mem = self.data, self.env.mem
  for _, font in ipairs(d.fonts) do
    for _, l in ipairs(d.letters) do
      local letter = mem.readRange(ROM_BASE + font + l[2] * GLYPH, GLYPH)
      local tilde = mem.readRange(ROM_BASE + font + l[3] * GLYPH, GLYPH)
      local cut = row_at(l[4])
      self:_put(font + l[1] * GLYPH, tilde:sub(1, cut) .. letter:sub(cut + 1))
      self:_put(font + d.widths + l[1], mem.readRange(ROM_BASE + font + d.widths + l[2], 1))
    end
  end
end

--- Shows the game's texts in `lang` from the next one on; any language without a translation brings the game's own back.
---@param lang string "pt"
---@return boolean translated
function M:set(lang)
  local d = self.data
  local on = self:has(lang)
  if on == self.on then return on end
  if on and not self:_place() then return false end
  for _, t in ipairs(d.texts) do
    local own, ours = string.pack("<I4", ROM_BASE + t[1]), string.pack("<I4", ROM_BASE + t[2])
    for _, site in ipairs(t[3]) do
      local was = self.env.mem.readRange(ROM_BASE + site, 4)
      if was == (on and own or ours) then self:_put(site, on and ours or own) end -- a pointer the mod turned elsewhere is left alone
      self:_sibling(site, on and t[2] or t[1], t[1])
    end
  end
  self.on = on
  return on
end

-- lib/sibtext.lua puts a page after this text: after the one that is shown now
function M:_sibling(site, place, own)
  for _, b in ipairs(self.sibs and self.sibs.beats or {}) do
    if b.at == ROM_BASE + site then
      b.own_len = b.own_len or b.len
      b.orig, b.len = ROM_BASE + place, place == own and b.own_len or self.size[own]
    end
  end
end

return M
