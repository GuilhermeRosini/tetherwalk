-- SPDX-License-Identifier: GPL-3.0-or-later

-- The mouse in the game's menus (lib/mouse.lua) over a made-up memory. harness/scenarios/mouse-menus.mjs runs it on the game itself.
local Mouse = require("lib.mouse")
local romselect = require("lib.romselect")
local d = require("data.mouse").bpee
local T = {}

local PIXELS, A, B, RIGHT, LEFT, UP, DOWN = 0x02010000, 1, 2, 16, 32, 64, 128
local RUNS = { 2, 3, 4, 5, 6, 6, 5, 4, 3, 2 }

-- A game with one choice menu in window 1 at tile 22,1 that answers the keys as the real one does
local function game(opt)
  local g = { bytes = {}, cur = opt.cur or 0, pressed = {}, last = 0 }
  local function w8(a, v) g.bytes[a] = v & 255 end
  local function r8(a) return g.bytes[a] or 0 end
  local w, h = opt.width or 7, opt.height or 12
  function g:draw()
    for i = 0, w * h * 32 - 1 do w8(PIXELS + i, 0x11) end
    local cols = opt.real_cols or 1
    local x0, y0 = (self.cur % cols) * (opt.wide or 0), 1 + self.cur // cols * 16
    for i, n in ipairs(opt.no_arrow and {} or RUNS) do
      for c = 1, n do
        local x, y = x0 + c, y0 + 2 + i
        local a = PIXELS + ((y >> 3) * w + (x >> 3)) * 32 + (y & 7) * 4 + ((x & 7) >> 1)
        w8(a, x & 1 == 1 and (r8(a) & 15) | 0x20 or (r8(a) & 0xF0) | 2)
      end
    end
    w8(d.menu + 2, self.cur)
  end
  for i, v in ipairs({ 0, 1, 0, 0, opt.last, 1, 1, opt.wide or 0, 16, opt.cols or 0, opt.cols or 0, 0 }) do w8(d.menu + i - 1, v) end
  for i, v in ipairs({ 0, 22, 1, w, h, 15, 0, 0, PIXELS & 255, PIXELS >> 8 & 255, PIXELS >> 16 & 255, PIXELS >> 24 }) do w8(d.windows + 12 + i - 1, v) end
  g:draw()
  local mem = { read8 = r8, readRange = function(a, n)
    local out = {}
    for i = 1, n do out[i] = string.char(r8(a + i - 1)) end
    return table.concat(out)
  end }
  mem.read16 = function(a) return r8(a) | r8(a + 1) << 8 end
  mem.read32 = function(a) return mem.read16(a) | mem.read16(a + 2) << 16 end
  g.mouse, g.frame = Mouse.new(mem), 0
  function g:run(n)
    for _ = 1, n do
      self.frame = self.frame + 1
      local k = self.mouse:keys(self.frame)
      assert(self.mouse:keys(self.frame) == k, "a second read in the same frame is the same")
      local new = k & ~self.last
      self.last = k
      if new ~= 0 then self.pressed[#self.pressed + 1] = new end
      local cols, to = opt.real_cols or 1, self.cur
      if new == UP then to = to - cols elseif new == DOWN then to = to + cols
      elseif cols > 1 and new == LEFT then to = to - 1 elseif cols > 1 and new == RIGHT then to = to + 1 end
      if to >= 0 and to <= opt.last and not opt.stuck then self.cur = to end
      if to ~= self.cur or new ~= 0 then self:draw() end
    end
    return table.concat(self.pressed, " ")
  end
  return g
end

local function emerald(f)
  return function()
    local was = romselect.current
    romselect.current = { id = "bpee" }
    local ok, err = pcall(f)
    romselect.current = was
    assert(ok, err)
  end
end

T.pointing_moves_and_takes_nothing = emerald(function()
  local g = game({ last = 4 })
  g.mouse:event("move", 200, 60) -- rows of 16 from y 9
  assert(g:run(80) == "128 128 128" and g.cur == 3, table.concat(g.pressed, " "))
end)

T.a_click_goes_there_and_accepts = emerald(function()
  local g = game({ last = 4, cur = 3 })
  g.mouse:event("left", 200, 30)
  assert(g:run(80) == "64 64 1", table.concat(g.pressed, " "))
end)

T.a_click_beside_the_menu_takes_nothing = emerald(function()
  local g = game({ last = 4 })
  g.mouse:event("left", 40, 60)
  assert(g:run(60) == "")
end)

T.an_option_that_does_not_answer_is_not_taken = emerald(function()
  local g = game({ last = 4, stuck = true })
  g.mouse:event("left", 200, 60)
  assert(not (" " .. g:run(200) .. " "):find(" 1 ", 1, true), table.concat(g.pressed, " "))
end)

T.a_grid_uses_both_ways = emerald(function()
  local g = game({ last = 3, width = 14, height = 4, cols = 2, real_cols = 2, wide = 56 })
  g.mouse:event("left", 22 * 8 + 60, 30)
  assert(g:run(80) == "128 16 1", table.concat(g.pressed, " "))
end)

T.the_columns_of_the_menu_before_are_ignored = emerald(function()
  local g = game({ last = 4, cols = 2, wide = 56 })
  g.mouse:event("left", 200, 60)
  assert(g:run(80) == "128 128 128 1", table.concat(g.pressed, " "))
end)

T.with_no_menu_the_button_alone = emerald(function()
  local g = game({ last = 4, no_arrow = true })
  g.mouse:event("left", 200, 60)
  g.mouse:event("right", 200, 60)
  g.mouse:event("down", 200, 60)
  assert(g:run(60) == "1 2", table.concat(g.pressed, " "))
end)

T.held_with_no_menu_it_is_a_held = emerald(function()
  local g = game({ last = 4, no_arrow = true })
  g.mouse:event("left", 200, 60)
  assert(g:run(90) == "1" and g.last == 1, "one press, still down")
  g.mouse:event("let")
  g:run(1)
  assert(g.last == 0, "let go")
  g.mouse:event("left", 200, 60)
  g.mouse:event("let")
  assert(g:run(60) == "1 1" and g.last == 0, "a quick click is one press")
  g.mouse:event("left", 200, 60)
  g:run(30)
  g.mouse:event("off")
  g:run(1)
  assert(g.last == 0, "a panel opened")
end)

T.held_on_an_option_it_takes_it_once = emerald(function()
  local g = game({ last = 4 })
  g.mouse:event("left", 200, 30)
  assert(g:run(90) == "128 1" and g.last == 0, table.concat(g.pressed, " "))
end)

T.a_menu_that_opens_lets_go = emerald(function()
  local opt = { last = 4, no_arrow = true }
  local g = game(opt)
  g.mouse:event("left", 200, 60)
  g:run(20)
  opt.no_arrow = nil
  g:draw()
  g:run(Mouse.LOOK + 1)
  assert(g.last == 0)
end)

T.the_wheel_goes_up_and_down = emerald(function()
  local g = game({ last = 4, cur = 1 })
  g.mouse:event("down", 200, 60)
  g.mouse:event("up", 200, 60)
  assert(g:run(60) == "128 64", table.concat(g.pressed, " "))
end)

T.off_forgets_what_was_asked = emerald(function()
  local g = game({ last = 4 })
  g.mouse:event("left", 200, 60)
  g.mouse:event("off")
  assert(g:run(40) == "")
end)

T.it_says_when_an_option_is_under_it = emerald(function()
  local g = game({ last = 2 })
  local function over(x, y)
    if x then g.mouse:event("move", x, y) end
    g.frame = g.frame + Mouse.LOOK
    return g.mouse:over(g.frame)
  end
  assert(not over(), "a mouse that is not over the picture")
  assert(over(200, 30), "an option")
  assert(not over(20, 100), "beside the menu")
  assert(over(200, 30))
  g.mouse:event("off")
  assert(not over(), "gone")
end)

-- The target of a move in a pair battle: who the mouse means, for the player on the left (battler 0) and the one on the right (2)
T.a_target_is_the_partner_only_when_clicked = emerald(function()
  for _, me in ipairs({ 0, 2 }) do
    local g = game({ last = 4, no_arrow = true })
    local function w16(a, v) g.bytes[a], g.bytes[a + 1] = v & 255, v >> 8 end
    local function w32(a, v) w16(a, v & 0xFFFF); w16(a + 2, v >> 16) end
    w32(d.main + 4, d.battle); w32(d.controllers + me * 4, d.target)
    for t, at in pairs({ [0] = { 32, 86 }, { 200, 55 }, { 90, 93 }, { 152, 46 } }) do
      g.bytes[d.battler_sprites + t] = t
      w16(d.sprites + t * 68 + 0x20, at[1]); w16(d.sprites + t * 68 + 0x22, at[2])
    end
    g.bytes[d.target_cursor] = 1
    g.mouse.d = d
    local function pick(x, y, click) return g.mouse:screen().pick(x, y, click) end
    for y = 112, 159 do for x = 0, 239, 3 do assert(pick(x, y, true) == 1, "on the move just chosen: the opponent pointed at") end end
    for y = 0, 111 do for x = 0, 239, 3 do
      local t = pick(x, y)
      assert(t == nil or t == 1 or t == 3, "passing over a place never points at a friend")
    end end
    local mate = { [0] = { 90, 93 }, [2] = { 32, 86 } }
    assert(pick(mate[me][1], mate[me][2], true) == (me + 2) % 4, "the partner when clicked")
    assert(pick(50, 20) == 1 and pick(40, 45) == 3, "the opponents' names and HP")
    g.bytes[d.absent] = 1 << 1
    assert(pick(200, 55, true) ~= 1 and pick(50, 20) == nil and pick(40, 45) == 3, "a fainted one is not there")
    g.bytes[d.target_cursor] = (me + 2) % 4
    assert(pick(30, 121, true) == nil, "with the partner pointed at, a click on the text takes nothing")
  end
end)

function T.another_game_has_the_buttons_alone()
  local was = romselect.current
  romselect.current = { id = "bpre" }
  local g = game({ last = 4 })
  g.mouse:event("left", 200, 60)
  local got = g:run(40)
  romselect.current = was
  assert(got == "1", got)
end

return T
