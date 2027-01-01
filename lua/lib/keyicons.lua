-- SPDX-License-Identifier: GPL-3.0-or-later

-- The pictures of the buttons in the game's own texts ("press A"), redrawn to name what this player really presses: a key of the
-- keyboard or a button of their controller. Only the ROM's copy in memory changes, never the file, and nothing is sent to the partner.
-- The game reads the picture when it prints a text: one already on screen keeps the old picture.
--
-- The pictures are drawn here, pixel by pixel, from the small original font below (no graphic of a game is copied).
local romselect = require("lib.romselect")
local M = {}
M.__index = M

local ROM_BASE = require("lib.loader").ROM_BASE
local HEIGHT = 12
local ORDER = { "a", "b", "l", "r", "start", "select" }
local PAD = { "up", "down", "left", "right" }

-- The routed ROM's table, read once at require time like the other data (mGBA's package.path changes afterwards)
local DATA = (function()
  local ok, d = pcall(require, "data.keyicons")
  if ok and type(d) == "table" then return d end
  return nil
end)()

-- Glyphs, 5 rows each, "#" lit
local GLYPHS = {
  A = ".#./#.#/###/#.#/#.#", B = "##./#.#/##./#.#/##.", C = ".##/#../#../#../.##", D = "##./#.#/#.#/#.#/##.",
  E = "###/#../##./#../###", F = "###/#../##./#../#..", G = ".##/#../#.#/#.#/.##", H = "#.#/#.#/###/#.#/#.#",
  I = "###/.#./.#./.#./###", J = "..#/..#/..#/#.#/.#.", K = "#.#/#.#/##./#.#/#.#", L = "#../#../#../#../###",
  M = "#.#/###/###/#.#/#.#", N = "##./#.#/#.#/#.#/#.#", O = "###/#.#/#.#/#.#/###", P = "##./#.#/##./#../#..",
  Q = ".#./#.#/#.#/###/.##", R = "##./#.#/##./#.#/#.#", S = ".##/#../.#./..#/##.", T = "###/.#./.#./.#./.#.",
  U = "#.#/#.#/#.#/#.#/###", V = "#.#/#.#/#.#/#.#/.#.", W = "#.#/#.#/###/###/#.#", X = "#.#/#.#/.#./#.#/#.#",
  Y = "#.#/#.#/.#./.#./.#.", Z = "###/..#/.#./#../###",
  ["0"] = ".#./#.#/#.#/#.#/.#.", ["1"] = ".#./##./.#./.#./###", ["2"] = "##./..#/.#./#../###", ["3"] = "##./..#/.#./..#/##.",
  ["4"] = "#.#/#.#/###/..#/..#", ["5"] = "###/#../##./..#/##.", ["6"] = ".##/#../###/#.#/###", ["7"] = "###/..#/.#./.#./.#.",
  ["8"] = "###/#.#/###/#.#/###", ["9"] = "###/#.#/###/..#/##.",
  [","] = ".../.../.../.#./#..", ["."] = ".../.../.../.../.#.", [";"] = ".../.#./.../.#./#..", ["/"] = "..#/..#/.#./#../#..",
  ["-"] = ".../.../###/.../...", ["="] = ".../###/.../###/...", ["["] = "##./#../#../#../##.", ["]"] = ".##/..#/..#/..#/.##",
  ["'"] = ".#./.#./.../.../...", ["+"] = ".../.#./###/.#./...",
}
-- Whole-name pictures: the signs of a PlayStation controller and the arrow keys
local SIGNS = {
  ["@cross"] = "#...#/.#.#./..#../.#.#./#...#", ["@circle"] = ".###./#...#/#...#/#...#/.###.",
  ["@square"] = "#####/#...#/#...#/#...#/#####", ["@triangle"] = "..#../.#.#./.#.#./#...#/#####",
  ["@up"] = "..#../.###./#.#.#/..#../..#..", ["@down"] = "..#../..#../#.#.#/.###./..#..",
  ["@left"] = "..#../.#.../#####/.#.../..#..", ["@right"] = "..#../...#./#####/...#./..#..",
}

local function glyph(art)
  local rows = {}
  for row in art:gmatch("[^/]+") do rows[#rows + 1] = row end
  return rows
end

--- The lit pixels of a label as 5 strings, nil when it holds a character without a glyph or is longer than 5.
---@param label string "X", "ENTER", "@cross"
---@return string[]?
function M.letters(label)
  if SIGNS[label] then return glyph(SIGNS[label]) end
  if #label < 1 or #label > 5 then return nil end
  local out = { "", "", "", "", "" }
  for c in label:gmatch(".") do
    if not GLYPHS[c] then return nil end
    for i, row in ipairs(glyph(GLYPHS[c])) do out[i] = out[i] .. (out[i] == "" and "" or ".") .. row end
  end
  return out
end

--- A picture: HEIGHT rows of colour numbers (0 clear, 1 the button, 2 its letters and shadow) and its width (8, 16 or 24).
---@param label string
---@return integer[][]? rows
---@return integer? width
function M.draw(label)
  local text = M.letters(label)
  if not text then return nil end
  local w = (#text[1] + 2 <= 7 and 8) or (#text[1] + 2 <= 15 and 16) or 24
  local body = w - 1 -- the last column is the shadow
  local rows = {}
  for y = 0, HEIGHT - 1 do
    local row = {}
    for x = 0, w - 1 do
      local edge = y == 4 or y == 10 -- the rounded top and bottom of the button
      local c = 0
      if edge and x == 0 then
        c = y == 10 and 2 or 0
      elseif y >= 4 and y <= 10 and x < (edge and body - 1 or body) then
        c = 1
      elseif y >= 4 and y <= 10 and x == (edge and body - 1 or body) then
        c = 2
      elseif y == 11 and x > 0 and x < body - 1 then
        c = 2
      end
      row[x + 1] = c
    end
    rows[y + 1] = row
  end
  local left = (body - #text[1]) // 2
  for i, line in ipairs(text) do
    for x = 1, #line do
      if line:sub(x, x) == "#" then rows[4 + i + 1][left + x] = 2 end
    end
  end
  return rows, w
end

local function unhex(h) return (h:gsub("%x%x", function(x) return string.char(tonumber(x, 16)) end)) end

--- data: nil = the routed ROM's.
---@param env table { mem = { readRange }, rom_write8 = function(offset, value) }
---@param data table?
function M.new(env, data)
  return setmetatable({ env = env, data = data or DATA, shown = {} }, M)
end

-- The ROM's own bytes, kept before the first write; nil (and nothing is ever written) when this is not the ROM the data describes
function M:_original()
  if self.orig ~= nil then return self.orig or nil end
  self.orig = false
  local d = self.data
  if not d or (romselect.current and romselect.current.id ~= d.rom) then return nil end
  local table_bytes = self.env.mem.readRange(d.table, d.count * 4)
  if table_bytes ~= unhex(d.orig) then return nil end
  local o = { table = table_bytes, tiles = self.env.mem.readRange(d.tiles, d.stride * 32 * 4) }
  self.orig = o
  return o
end

local function put(bytes, at, s) -- at: 0-based
  for i = 1, #s do bytes[at + i] = s:byte(i) end
end

-- One picture into the sheet: the two rows of tiles under column `tile`
local function blit(sheet, stride, tile, rows, w)
  for y = 0, HEIGHT - 1 do
    for x = 0, w - 1, 2 do
      local t = tile + x // 8 + (y // 8) * stride
      sheet[t * 32 + (y % 8) * 4 + (x % 8) // 2 + 1] = rows[y + 1][x + 1] | (rows[y + 1][x + 2] << 4)
    end
  end
end

--- The table and the sheet with these labels in place of the ROM's pictures. A label that cannot be drawn keeps the ROM's picture.
---@param o table the original { table, tiles }
---@param labels table<string, string> button (a, b, l, r, start, select, up, down, left, right) -> label
---@return integer[] table_bytes
---@return integer[] tile_bytes
function M:compose(o, labels)
  local d = self.data
  local head, sheet = {}, {}
  put(head, 0, o.table)
  put(sheet, 0, o.tiles)
  local art, all = {}, true
  for _, k in ipairs(ORDER) do
    local rows, w = nil, nil
    if labels[k] then rows, w = M.draw(labels[k]) end
    if not rows then all = false end
    art[k] = { rows = rows, w = w }
  end
  -- the original pictures move too when a label takes their place: their pixels come from the untouched copy
  if all or next(labels) then
    local spans = {}
    for i, s in ipairs(d.spans) do spans[i] = { s[1], s[2] } end
    for _, k in ipairs(ORDER) do
      local a, row = art[k], d.rows[k]
      local from = string.unpack("<I2", o.table, row * 4 + 1)
      local w = a.w or o.table:byte(row * 4 + 3)
      for _, s in ipairs(spans) do
        if s[2] * 8 >= w then
          if a.rows then
            blit(sheet, d.stride, s[1], a.rows, w)
          else
            for c = 0, w // 8 - 1 do
              for _, down in ipairs({ 0, d.stride }) do
                put(sheet, (s[1] + c + down) * 32, o.tiles:sub((from + c + down) * 32 + 1, (from + c + down) * 32 + 32))
              end
            end
          end
          put(head, row * 4, string.pack("<I2I1I1", s[1], w, HEIGHT))
          s[1], s[2] = s[1] + w // 8, s[2] - w // 8
          break
        end
      end
    end
  end
  -- the directions: all four or none, each in its own place (one tile wide)
  local pad = {}
  for _, k in ipairs(PAD) do
    local rows, w = nil, nil
    if labels[k] then rows, w = M.draw(labels[k]) end
    if rows and w == 8 then pad[#pad + 1] = { d.rows[k], rows } end
  end
  if #pad == #PAD then
    for _, p in ipairs(pad) do blit(sheet, d.stride, (string.unpack("<I2", o.table, p[1] * 4 + 1)), p[2], 8) end
  end
  return head, sheet
end

function M:_write(base, bytes, before, key)
  local now = self.shown[key]
  for i = 1, #bytes do
    if bytes[i] ~= (now and now[i] or before:byte(i)) then self.env.rom_write8(base - ROM_BASE + i - 1, bytes[i]) end
  end
  self.shown[key] = bytes
end

--- Shows these labels from the next text on; nil or {} brings the game's own pictures back.
---@param labels table<string, string>?
---@return boolean shown false when this game's pictures are not known
function M:set(labels)
  local o = self:_original()
  if not o then return false end
  local head, sheet = self:compose(o, labels or {})
  self:_write(self.data.tiles, sheet, o.tiles, "tiles")
  self:_write(self.data.table, head, o.table, "table")
  return true
end

return M
