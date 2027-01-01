-- SPDX-License-Identifier: GPL-3.0-or-later

-- The game's own texts in the player's language (lib/translation.lua) over a made-up ROM. harness/scenarios/game-language.mjs runs it on
-- the game itself.
local Translation = require("lib.translation")
local romselect = require("lib.romselect")
local T = {}

local BASE = 0x08000000
local DATA = {
  id = "bpee", lang = "pt", from = 0x9000, fonts = { 0x4000 }, widths = 0x1000, letters = { { 8, 3, 4, 2 }, { 9, 3, 4, 9 } },
  texts = { { 0x100, 0x9000, { 0x20, 0x31 }, "aabbff" }, { 0x110, 0x9003, { 0x40 }, "ccff" } },
}

local function rom()
  local b, writes = {}, 0
  local function put(at, s) for i = 1, #s do b[at + i - 1] = s:byte(i) end end
  put(0x20, string.pack("<I4", BASE + 0x100)); put(0x31, string.pack("<I4", BASE + 0x100)); put(0x40, string.pack("<I4", BASE + 0x110))
  put(0x9000, ("\255"):rep(64))
  put(0x4000 + 3 * 64, ("L"):rep(64)); put(0x4000 + 4 * 64, ("T"):rep(64)); put(0x5000 + 3, "\6")
  local env = {
    mem = { readRange = function(a, n)
      local out = {}
      for i = 0, n - 1 do out[i + 1] = string.char(b[a - BASE + i] or 0) end
      return table.concat(out)
    end },
    rom_write8 = function(at, v) b[at] = v; writes = writes + 1 end,
  }
  local function at(a) return string.unpack("<I4", env.mem.readRange(BASE + a, 4)) - BASE end
  return env, at, function() return writes end, put
end

local function with_rom(id, f)
  local was = romselect.current
  romselect.current = { id = id }
  local ok, err = pcall(f)
  romselect.current = was
  assert(ok, err)
end

function T.pointers_turn_to_the_translation_and_back()
  with_rom("bpee", function()
    local env, at, writes = rom()
    local t = Translation.new(env, DATA, {})
    assert(t:set("en") == false and writes() == 0, "another language writes nothing")
    assert(t:set("pt") and at(0x20) == 0x9000 and at(0x31) == 0x9000 and at(0x40) == 0x9003)
    assert(env.mem.readRange(BASE + 0x9000, 6) == "\xAA\xBB\xFF\xCC\xFF\xFF")
    assert(Translation.original(BASE + 0x9003) == BASE + 0x110 and Translation.original(BASE + 0x110) == BASE + 0x110)
    local n = writes()
    assert(t:set("pt") and writes() == n, "asked again, nothing to do")
    assert(Translation.new(env, DATA, {}):set("pt") and writes() == n, "the mod loaded again finds it done")
    assert(t:set("en") == false and at(0x20) == 0x100 and at(0x31) == 0x100 and at(0x40) == 0x110)
  end)
end

function T.whole_words_are_written_at_once()
  with_rom("bpee", function()
    local env, at = rom()
    local words, put8 = 0, env.rom_write8
    env.rom_write32 = function(a, v)
      assert(a % 4 == 0)
      words = words + 1
      for i, c in ipairs({ string.pack("<I4", v):byte(1, 4) }) do put8(a + i - 1, c) end
    end
    assert(Translation.new(env, DATA, {}):set("pt") and words > 0)
    assert(at(0x20) == 0x9000 and at(0x31) == 0x9000 and at(0x40) == 0x9003)
    assert(env.mem.readRange(BASE + 0x9000, 6) == "\xAA\xBB\xFF\xCC\xFF\xFF")
  end)
end

function T.the_missing_letters_are_drawn()
  with_rom("bpee", function()
    local env = rom()
    Translation.new(env, DATA, {}):set("pt")
    assert(env.mem.readRange(BASE + 0x4000 + 8 * 64, 64) == ("T"):rep(4) .. ("L"):rep(60)) -- two rows of the tilde, then the letter
    assert(env.mem.readRange(BASE + 0x4000 + 9 * 64, 64) == ("T"):rep(34) .. ("L"):rep(30)) -- a cut in the lower tile
    assert(env.mem.readRange(BASE + 0x5000 + 8, 1) == "\6")
  end)
end

function T.another_game_or_a_used_place_is_left_alone()
  with_rom("bpre", function()
    local env, _, writes = rom()
    assert(Translation.new(env, DATA, {}):set("pt") == false and writes() == 0)
  end)
  with_rom("bpee", function()
    local env, at, writes, put = rom()
    put(0x9004, "x")
    assert(Translation.new(env, DATA, {}):set("pt") == false and writes() == 0 and at(0x20) == 0x100)
  end)
end

function T.a_pointer_the_mod_turned_elsewhere_stays_and_its_page_follows_the_new_text()
  with_rom("bpee", function()
    local env, at, _, put = rom()
    put(0x40, string.pack("<I4", BASE + 0x7777))
    local sibs = { beats = { { at = BASE + 0x40, orig = BASE + 0x110, len = 30 } } }
    local t = Translation.new(env, DATA, sibs)
    t:set("pt")
    assert(at(0x40) == 0x7777 and sibs.beats[1].orig == BASE + 0x9003 and sibs.beats[1].len == 1)
    t:set("en")
    assert(at(0x40) == 0x7777 and sibs.beats[1].orig == BASE + 0x110 and sibs.beats[1].len == 30)
  end)
end

function T.the_emerald_texts_are_well_formed()
  local d = require("data.translation")
  assert(d.id == "bpee" and #d.texts > 1000)
  local at, sites = d.from, {}
  for _, t in ipairs(d.texts) do
    assert(t[2] == at and #t[3] > 0 and t[4]:sub(-2) == "ff", string.format("%x", t[1]))
    for _, s in ipairs(t[3]) do assert(not sites[s], "two texts for one pointer"); sites[s] = true end
    at = at + #t[4] // 2
  end
  assert(at < 0xFD0000)
end

return T
