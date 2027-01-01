-- SPDX-License-Identifier: GPL-3.0-or-later

-- The mouse in the game's own menus: pointing at an option moves the cursor to it, the left button takes it, the right one is B and
-- the wheel goes up and down. The game knows only its buttons, so the mouse plays them: each frame this reads where the cursor and the
-- options are, and presses what brings the one to the other. It writes nothing in the game's memory, and its presses are added to
-- the player's own before anything else looks at them (Coop:on_keys_read), so every rule for the keys holds for the mouse too.
-- Held where there is no menu, the left button is A held: a message runs fast until it is let go.
-- The way it works follows menu_mouse.cpp of Mario Party Trinity Online (by GuilhermeRosini, GPL-3.0).
local romselect = require("lib.romselect")
local DATA = require("data.mouse")

local M = {}
M.__index = M

local A, B, RIGHT, LEFT, UP, DOWN = 1, 2, 16, 32, 64, 128
M.HOLD = 3   -- frames a press lasts
M.WAIT = 14  -- frames a cursor has to answer one
M.TRIES = 3  -- presses without an answer before the mouse gives up
M.LOOK = 6   -- frames between two looks at what is under the mouse
M.LIFE = 300 -- frames after which a way not finished is forgotten

function M.new(mem) return setmetatable({ mem = mem, held = 0, hold = 0, rest = 0, queue = {} }, M) end

local function u16(s, i) return s:byte(i + 1) | s:byte(i + 2) << 8 end
local function u32(s, i) return u16(s, i) | u16(s, i + 2) << 16 end

--- What the mouse did, in the game's 240x160: "move", "left", "let" (the left button is up again), "right", "up", "down"; "off" forgets it
function M:event(what, x, y)
  if what == "off" then
    self.at, self.goal, self.queue, self.down = nil, nil, {}, false
    return
  end
  if what == "let" then self.down = false; return end
  if what == "left" then self.down = true end
  if x then self.at = { x = x, y = y } end
  if what == "move" then self.moved = true
  elseif #self.queue < 4 then self.queue[#self.queue + 1] = { what = what, x = x, y = y } end
end

-- Is the game's arrow drawn at x, y of window w? Its rows grow and shrink from the left edge, in any font.
-- Returns the colour it is drawn in (3: the grey of a list that waits behind another menu), or nil
local function arrow(self, w, x, y)
  local mem, width, pixels = self.mem, w:byte(4), u32(w, 8)
  if pixels >> 24 ~= 2 or width == 0 or x < 0 or y < 0 or x + 8 > width * 8 then return nil end
  local runs, colour, last = {}, nil, nil
  for r = 0, 15 do
    local row, n = y + r, 0
    if row >= w:byte(5) * 8 then break end
    local function px(c)
      local v = mem.read8(pixels + ((row >> 3) * width + ((x + c) >> 3)) * 32 + (row & 7) * 4 + (((x + c) & 7) >> 1))
      return ((x + c) & 1) == 1 and v >> 4 or v & 15
    end
    local bg = px(0)
    while n < 7 and px(n + 1) ~= bg do n = n + 1 end
    if n > 0 then
      if last and r ~= last + 1 then return nil end
      runs[#runs + 1], last = n, r
      if n >= 4 and not colour then colour = px(1) end
    end
  end
  local top = 1
  while runs[top + 1] and runs[top + 1] > runs[top] do top = top + 1 end
  local tail = top
  while runs[tail + 1] and runs[tail + 1] <= runs[tail] do tail = tail + 1 end
  if #runs < 6 or #runs > 12 or top < 3 or tail ~= #runs or runs[top] < 4 or runs[#runs] > 2 then return nil end
  return colour
end

local function window(self, id)
  if id > 31 then return nil end
  return self.mem.readRange(self.d.windows + id * 12, 12)
end

-- A grid of options: `pick` gives the option at a place, `step` the press that leads from one to another
local function grid(columns)
  return function(from, to, flip)
    local fc, tc, fr, tr = from % columns, to % columns, from // columns, to // columns
    local down = tr > fr and DOWN or tr < fr and UP or nil
    local side = tc > fc and RIGHT or tc < fc and LEFT or nil
    if flip then return side or down end
    return down or side
  end
end

local function choice(self)
  local m = self.mem.readRange(self.d.menu, 12)
  local left, top, cur, first, final, id, high = m:byte(1), m:byte(2), m:byte(3), m:byte(4), m:byte(5), m:byte(6), m:byte(9)
  if cur > final or first > cur or high == 0 or high > 32 then return nil end
  local w = window(self, id)
  if not w then return nil end
  local cols, wide = m:byte(10), m:byte(8)
  -- a plain list leaves the columns of the grid before it in the struct: options that fit one under another are a list
  if cols < 2 or wide == 0 or (final + 1) * high <= w:byte(5) * 8 then cols = 1 end
  if not arrow(self, w, left + (cur % cols) * wide, top + (cur // cols) * high) then return nil end
  local x0, y0, right = w:byte(2) * 8 + left, w:byte(3) * 8 + top, (w:byte(2) + w:byte(4)) * 8
  return { id = "choice" .. id, cursor = cur, step = grid(cols), pick = function(x, y)
    if x < x0 - 4 or x >= right + 4 or y < y0 then return nil end
    local c = cols > 1 and math.min(math.max((x - x0) // wide, 0), cols - 1) or 0
    local i = (y - y0) // high * cols + c
    return i >= first and i <= final and i or nil
  end }
end

local FONT_HIGH = { [0] = 12, 16, 14, 14, 14, 14, 16, 16, 8 }

local function list(self, task, bag)
  local d = task:sub(9)
  local total, shown, id = u16(d, 12), u16(d, 14), d:byte(17)
  local scroll, row = u16(d, 24), u16(d, 26)
  local w = window(self, id)
  if not w or total == 0 or shown == 0 then return nil end
  local high = (FONT_HIGH[d:byte(24) & 63] or 16) + (d:byte(23) >> 3 & 7)
  local top = d:byte(21) & 15
  local colour = arrow(self, w, d:byte(20), top + row * high)
  if not colour or colour == 3 then return nil end
  local x0, y0, right = w:byte(2) * 8, w:byte(3) * 8 + top, (w:byte(2) + w:byte(4)) * 8
  return { id = "list" .. id, cursor = scroll + row, step = grid(1), pick = function(x, y)
    local r = (y - y0) // high
    if x < x0 - 4 or x >= right + 4 or y < y0 or r >= shown or scroll + r >= total then return nil end
    return scroll + r
  end, button = bag and function(x, y) -- the pocket's name, between its two arrows
    return y < 32 and x < 110 and (x < 54 and LEFT or RIGHT) or nil
  end or nil }
end

-- CONTINUE is twice as high as the others. The last kind has five and scrolls: the mouse leaves it to the keys
local TITLE = { [0] = { 0, 32, 64 }, { 0, 64, 96, 128 }, { 0, 64, 96, 128, 160 } }

local function title(task)
  local rows = TITLE[u16(task, 8)]
  return { id = "title", cursor = u16(task, 10), step = grid(1), pick = function(_, y)
    for i = 1, rows and #rows - 1 or 0 do if y >= rows[i] and y < rows[i + 1] then return i - 1 end end
  end }
end

local function party(self)
  local d = self.d
  local p, n = self.mem.readRange(d.party, 12), self.mem.read8(d.party_count)
  local second = p:byte(12) == 8 or p:byte(12) == 10 -- a switch, Softboiled: the slot it goes to
  return { id = "party", cursor = p:byte(second and 11 or 10), step = grid(1), pick = function(x, y)
    for i = 0, math.min(n, 6) - 1 do
      local w = window(self, i)
      local l, t = w:byte(2) * 8, w:byte(3) * 8
      if x >= l - 8 and x < l + w:byte(4) * 8 and y >= t and y < t + w:byte(5) * 8 then return i end
    end
    if x >= 184 and y >= 132 then return 7 end -- CANCEL
  end }
end

local TEXT_TOP = 112 -- the battle's text and its menus begin here
local FOE_BOX = { [1] = { 8, 112, 6, 32 }, [3] = { 0, 100, 32, 58 } } -- the opponents' names and HP: left, right, top, bottom

local function battle(self)
  local d, mem = self.d, self.mem
  for b = 0, 3 do
    local f = mem.read32(d.controllers + b * 4)
    if f == d.action or f == d.move then
      local act = f == d.action
      return { id = (act and "action" or "move") .. b, cursor = mem.read8((act and d.action_cursor or d.move_cursor) + b), step = grid(2),
        pick = function(x, y)
          if y < 114 or (act and x < 124) or (not act and x >= 158) then return nil end
          return (y >= 136 and 2 or 0) + (x >= (act and 186 or 74) and 1 or 0)
        end }
    elseif f == d.target then
      local cursor, absent = mem.read8(d.target_cursor), mem.read8(d.absent)
      local function there(t) return t ~= b and absent & (1 << t) == 0 end
      return { id = "target" .. b, cursor = cursor, step = function() return RIGHT end, turns = 4, pick = function(x, y, click)
        -- the text below, where the move was just chosen, stands under the partner's Pokémon: a second click there takes the
        -- opponent the game points at, never the partner
        if y >= TEXT_TOP then return (cursor ~ b) & 1 == 1 and there(cursor) and cursor or nil end
        for t, box in pairs(FOE_BOX) do
          if (t ~ b) & 1 == 1 and there(t) and x >= box[1] and x < box[2] and y >= box[3] and y < box[4] then return t end
        end
        local best, near = nil, 40
        for t = 0, 3 do
          -- the partner only when clicked: on the way to an opponent the mouse passes over them
          if there(t) and (click or (t ~ b) & 1 == 1) then
            local s = d.sprites + mem.read8(d.battler_sprites + t) * 68
            local dist = math.max(math.abs(x - mem.read16(s + 0x20)), math.abs(y - mem.read16(s + 0x22)))
            if dist < near then best, near = t, dist end
          end
        end
        return best
      end }
    end
  end
  for i = 0, 1 do -- Yes and No: their arrow is two tiles of the map, at the right edge
    if mem.read16(d.battle_map + ((9 + i * 2) * 32 + 25) * 2) & 0x3FF == 1 and mem.read16(d.battle_map + ((10 + i * 2) * 32 + 25) * 2) & 0x3FF == 2 then
      return { id = "yesno", cursor = i, step = grid(1), pick = function(x, y)
        return x >= 196 and y >= 68 and y < 108 and (y >= 88 and 1 or 0) or nil
      end }
    end
  end
end

--- The menu that waits for the player, nil for none: its cursor, the option at a place and the way to it
function M:screen()
  local d, mem = self.d, self.mem
  local found = choice(self)
  if found then return found end
  local on_bag = mem.read32(d.main + 4) == d.bag
  local tasks = mem.readRange(d.tasks, 16 * 40)
  for i = 0, 15 do
    local at = i * 40
    if tasks:byte(at + 5) == 1 then
      local f, t = u32(tasks, at), tasks:sub(at + 1, at + 40)
      if f == d.party_task then return party(self)
      elseif f == d.title_task then return title(t)
      elseif f == d.list_task then
        found = list(self, t, on_bag)
        if found then return found end
      end
    end
  end
  return mem.read32(d.main + 4) == d.battle and battle(self) or nil
end

--- Is there an option of a menu under the mouse? Looked at a few times a second: nothing is read while the mouse is not over the picture
function M:over(frame)
  if not self.at then self.on = false
  elseif frame >= (self.look or 0) or frame + M.LOOK < (self.look or 0) then
    self.look = frame + M.LOOK
    self.d = DATA[romselect.current and romselect.current.id]
    local s, x, y = self.d and self:screen() or nil, self.at.x, self.at.y
    self.on = s ~= nil and (s.pick(x, y, true) ~= nil or s.button ~= nil and s.button(x, y) ~= nil)
  end
  return self.on or false
end

function M:press(k) self.held, self.hold, self.rest, self.grip = k, M.HOLD, 2, false end

--- The buttons the mouse holds in this frame
function M:keys(frame)
  if frame == self.frame then return self.held end -- the game reads its keys again in the same frame
  self.frame = frame
  if self.hold > 0 then
    self.hold = self.hold - 1
    if self.hold > 0 then return self.held end
    self.look_grip = frame + M.LOOK
  end
  if self.grip and self.down and not self.queue[1] then
    if frame < self.look_grip then return self.held end
    self.look_grip = frame + M.LOOK
    if not (self.d and self:screen()) then return self.held end -- a menu that opened is for the pointer
  end
  self.held, self.grip = 0, false
  if self.rest > 0 then self.rest = self.rest - 1; return 0 end
  if not (self.goal or self.moved or self.queue[1]) then return 0 end
  self.d = DATA[romselect.current and romselect.current.id]
  local s = self.d and self:screen() or nil
  local g = self.goal
  if g and (not s or s.id ~= g.id or frame - g.since > M.LIFE) then g, self.goal = nil, nil end

  local e = self.queue[1]
  if e and not (g and g.click) then
    table.remove(self.queue, 1)
    self.goal, self.moved, g = nil, false, nil
    if e.what == "right" then self:press(B)
    elseif e.what == "up" or e.what == "down" then if s then self:press(e.what == "up" and UP or DOWN) end
    elseif not s then self:press(A); self.grip = true -- a message is read on, a person is talked to
    else
      local to = s.pick(e.x, e.y, true)
      if to then g = { id = s.id, to = to, click = true, tries = 0, steps = 0, since = frame }
      elseif s.button then
        local k = s.button(e.x, e.y)
        if k then self:press(k) end
      end
    end
  elseif self.moved and self.at and not (g and g.click) then
    self.moved = false
    local to = s and s.pick(self.at.x, self.at.y)
    g = to and { id = s.id, to = to, tries = 0, steps = 0, since = frame } or nil
  end
  self.goal = g
  if not g or self.held ~= 0 then return self.held end

  if g.from then -- a press waits for its answer
    if s.cursor == g.from then
      if frame < g.until_ then return 0 end
      g.tries, g.flip = g.tries + 1, not g.flip
    else
      g.tries = 0
    end
    g.from = nil
  end
  if s.cursor == g.to then
    self.goal = nil
    if g.click then self:press(A) end
  elseif g.tries >= M.TRIES or g.steps >= (s.turns or 99) then
    self.goal = nil -- an option that is not there: nothing is taken
  else
    g.from, g.until_, g.steps = s.cursor, frame + M.HOLD + M.WAIT, g.steps + 1
    self:press(s.step(s.cursor, g.to, g.flip))
  end
  return self.held
end

return M
