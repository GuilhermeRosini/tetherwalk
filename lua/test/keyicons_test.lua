-- SPDX-License-Identifier: GPL-3.0-or-later

local K = require("lib.keyicons")
local romselect = require("lib.romselect")
local data = require("data.keyicons")
local T = {}

local function unhex(h) return (h:gsub("%x%x", function(x) return string.char(tonumber(x, 16)) end)) end

-- A made-up sheet: every tile of the original pictures holds its own number, the spare columns are clear
local function rom(table_hex)
  local bytes, writes = {}, 0
  local function put(at, s) for i = 1, #s do bytes[at + i - 1] = s:byte(i) end end
  for t = 0, data.stride * 4 - 1 do put(data.tiles + t * 32, string.char((t % 16 < 12 and t < 32) and t + 1 or 0):rep(32)) end
  put(data.table, unhex(table_hex or data.orig))
  local env = {
    mem = { readRange = function(a, n)
      local out = {}
      for i = 0, n - 1 do out[i + 1] = string.char(bytes[a + i] or 0) end
      return table.concat(out)
    end },
    rom_write8 = function(off, v) bytes[0x08000000 + off] = v; writes = writes + 1 end,
  }
  return env, function() return writes end
end

local function with_rom(id, f)
  local was = romselect.current
  romselect.current = { id = id }
  local ok, err = pcall(f)
  romselect.current = was
  assert(ok, err)
end

local function row(env, k) return string.unpack("<I2I1I1", env.mem.readRange(data.table + data.rows[k] * 4, 4)) end

function T.every_label_fits_its_width()
  for label, want in pairs({ X = 8, ["@cross"] = 8, ["@up"] = 8, L1 = 16, OPT = 16, ENTER = 24, BKSP = 24 }) do
    local rows, w = K.draw(label)
    assert(w == want and #rows == 12 and #rows[1] == w, label)
  end
  assert(K.draw("TOOLONG") == nil and K.draw("\195\135") == nil and K.draw("") == nil)
end

function T.a_button_has_the_games_shape()
  local rows, lines = K.draw("X"), {}
  for i, r in ipairs(rows) do lines[i] = table.concat(r) end
  assert(lines[4] == "00000000" and lines[5] == "01111120" and lines[6] == "11212112" and lines[11] == "21111120" and lines[12] == "02222200",
    table.concat(lines, "/"))
end

function T.keyboard_labels_are_placed_without_overlap()
  with_rom("bpee", function()
    local env = rom()
    assert(K.new(env):set({ a = "ENTER", b = "SPACE", l = "SHIFT", r = "CTRL", start = "ENTER", select = "BKSP" }))
    local used = {}
    for _, k in ipairs({ "a", "b", "l", "r", "start", "select" }) do
      local tile, w, h = row(env, k)
      assert(w == 24 and h == 12, k)
      for c = tile, tile + w // 8 - 1 do
        assert(not used[c], "two pictures share a tile")
        used[c] = true
        local free = false
        for _, s in ipairs(data.spans) do free = free or (c >= s[1] and c < s[1] + s[2]) end
        assert(free, "outside the columns a picture may use")
      end
    end
  end)
end

function T.the_originals_come_back_byte_for_byte()
  with_rom("bpee", function()
    local env, writes = rom()
    local read = function() return env.mem.readRange(data.table, 52) .. env.mem.readRange(data.tiles, 2048) end
    local before = read()
    local k = K.new(env)
    assert(k:set({}) and writes() == 0, "nothing to change, nothing written")
    k:set({ a = "X", b = "Z", l = "A", r = "S", start = "ENTER", select = "BKSP", up = "W", down = "S", left = "A", right = "D" })
    assert(read() ~= before)
    local n = writes()
    k:set({ a = "X", b = "Z", l = "A", r = "S", start = "ENTER", select = "BKSP", up = "W", down = "S", left = "A", right = "D" })
    assert(writes() == n, "the same labels write nothing")
    k:set(nil)
    assert(read() == before)
  end)
end

function T.a_label_that_cannot_be_drawn_keeps_the_games_picture()
  with_rom("bpee", function()
    local env = rom()
    K.new(env):set({ a = "ENTER", b = "\195\135", up = "W" })
    local tile, w = row(env, "b")
    assert(w == 8 and env.mem.readRange(data.tiles + tile * 32, 32) == string.char(2):rep(32), "B's own pixels, moved")
    local up = row(env, "up")
    assert(up == 12, "one direction alone changes nothing")
  end)
end

function T.another_game_is_never_written()
  with_rom("bpre", function()
    local env, writes = rom()
    assert(K.new(env):set({ a = "X" }) == false and writes() == 0)
  end)
  with_rom("bpee", function()
    local env, writes = rom(("00"):rep(52))
    assert(K.new(env):set({ a = "X" }) == false and writes() == 0)
  end)
end

return T
