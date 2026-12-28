-- SPDX-License-Identifier: GPL-3.0-or-later

-- The party slot a field move left in gFieldEffectArguments[0] while it asks (lib/coop/ghost.lua _slot_tick): the effects of a
-- partner who keeps walking write there too, and the game then reads their number as a party slot. A small model of the game's
-- frame: its script and tasks first (they set the slot and read it), then the sprites (the ghost's effects), then this mod.
local F = require("test.fake")
local Coop = require("lib.coop")
local mailbox = require("lib.mailbox")
local syms = require("data.symbols")
local A = syms.addr

local T = {}

local ARG, RESULT = A.gFieldEffectArguments, A.gSpecialVar_Result
local STATUS, MODE, LOCK = A.sGlobalScriptContextStatus, A.sGlobalScriptContext + 1, A.sLockFieldControls
local STEP = A.gPlayerAvatar + 6 -- preventStep
local INTR_CHECK = A.gMain + 0x1C
local RUNNING, WAITING, NONE, BYTECODE, NATIVE = 0, 1, 2, 1, 2
local YES = 1

local function game()
  local env = F.rom_env()
  F.game_boot(env, 0, 9, 10, 10, 4)
  local m = env.mem
  m.write8(STATUS, NONE)
  local g = { env = env, m = m, client = Coop.new(env) }
  -- one frame: what the game's script or tasks do, then the effect of a step of the partner's ghost, then the mod
  function g.frame(script, effect)
    if script then script() end
    if effect then for i = 0, 7 do m.write32(ARG + i * 4, effect + i) end end
    g.client:on_frame()
  end
  function g.ask(slot) -- the script finds the slot, leaves it and prints the question
    return function() m.write8(LOCK, 1); m.write16(RESULT, slot); m.write32(ARG, slot); m.write8(STATUS, RUNNING); m.write8(MODE, NATIVE) end
  end
  function g.yesno() m.write8(STATUS, WAITING); m.write8(MODE, BYTECODE) end
  function g.yes() m.write16(RESULT, YES); m.write8(STATUS, RUNNING); m.write8(MODE, BYTECODE) end
  function g.text() m.write8(STATUS, RUNNING); m.write8(MODE, NATIVE) end
  function g.slot() return m.read32(ARG) end
  return g
end

-- 0x48: what a sand footprint left in the case that was found; 0x13 a tile's x (grass, water), 0xF1 the ghost's own id (a jump's shadow)
local EFFECTS = { 0x48, 0x13, 0xF1, 0x1F8, 0xFFFFFFF8 }

function T.the_slot_outlives_every_step_of_the_partner()
  for slot = 0, 5 do
    for _, e in ipairs(EFFECTS) do
      local g = game()
      g.frame(nil, e) -- the partner was walking before
      g.frame(g.ask(slot))
      for i = 1, 40 do g.frame(nil, i % 16 == 0 and e or nil); assert(g.slot() == slot, "while the question is printed") end
      for i = 1, 40 do g.frame(g.yesno, i % 16 == 0 and e or nil); assert(g.slot() == slot, "while it waits for the answer") end
      g.frame(g.yes, e)
      assert(g.slot() == slot, "the answer is no slot: yes is 1")
      for _ = 1, 20 do g.frame(g.text, e); assert(g.slot() == slot, "while the last text is printed") end
    end
  end
end

function T.also_when_the_step_falls_in_the_frame_the_slot_was_set()
  for slot = 0, 5 do
    local g = game()
    g.frame(g.ask(slot), 0x48)
    assert(g.slot() == slot, "the script's own result says it: " .. g.slot())
    -- the same in a game that was locked for a while before, with another slot remembered
    g = game()
    g.m.write8(LOCK, 1); g.m.write16(RESULT, 7)
    g.frame(nil, 3)
    g.frame(nil, 0x48)
    g.frame(g.ask(slot), 0x48)
    assert(g.slot() == slot, "a remembered slot gives way to the new one: " .. g.slot())
  end
end

function T.a_move_from_the_party_menu_never_reads_past_the_party()
  local g = game()
  g.m.write8(LOCK, 1); g.m.write16(RESULT, 200)
  g.frame(function() g.m.write32(ARG, 4) end)
  for _ = 1, 30 do g.frame(nil, 0x48); assert(g.slot() == 4) end
  g = game()
  g.m.write8(LOCK, 1); g.m.write16(RESULT, 200)
  g.frame(nil, 0x48)
  assert(g.slot() < 6, "nothing known: still a slot of the party")
end

function T.the_side_the_player_looks_to_stays_too()
  local g = game()
  g.frame(g.ask(2))
  g.frame(g.yesno, 0x48)
  assert(g.m.read32(ARG + 4) == 4, "Secret Power reads it a frame after it was written")
end

function T.nothing_is_written_when_no_move_can_wait()
  local g = game()
  g.frame(nil, 0x48)
  assert(g.slot() == 0x48, "a free player")
  g.m.write8(LOCK, 1); g.m.write32(A.gMain + 4, 0x08000001)
  g.frame(nil, 0x48)
  assert(g.slot() == 0x48, "a menu or a battle")
end

function T.an_effect_half_done_keeps_its_own_arguments()
  local g = game()
  g.frame(g.ask(3))
  g.m.write16(INTR_CHECK, 1) -- a frame that took longer than one: the mod runs in the middle of the game's work
  g.frame(nil, 0x48)
  assert(g.slot() == 0x48)
  g.m.write16(INTR_CHECK, 0)
  g.frame()
  assert(g.slot() == 3, "put back when the work is done, before anybody reads it")
end

-- The stub makes the ghost's blob, its icon and a boulder's dust at the start of a frame, before the game's script and tasks read the
-- slot in that same frame: such a command waits out the frames in which they may.
function T.the_mods_own_effects_wait_for_the_move()
  local g = game()
  local c = g.client
  if not (A.FldEff_SurfBlob and A.gSprites) then return "skip: this game draws no blob" end
  local ghost = { id = 3, x = 5, y = 5, var = "surf" }
  local function blob() c.frame = c.frame + 100; local r = c:_blob_cmd(ghost); return r ~= nil and r.cmd == mailbox.CMD.BLOB end
  assert(blob(), "a free player")
  g.ask(1)()
  assert(blob(), "the question is being printed: nobody reads the slot in the next frame")
  g.yesno()
  assert(blob(), "nor while it waits for the answer")
  g.yes()
  assert(not blob(), "the script goes on in the next frame")
  g.text()
  assert(blob())
  g.yesno(); g.m.write8(STEP, 1)
  assert(not blob(), "the player's pose: the game reads the slot when it ends")
  g.m.write8(STEP, 0); g.m.write8(STATUS, NONE); g.m.write8(LOCK, 0)
  assert(blob(), "and it comes as soon as the move is over")
end

-- Fishing sets the same byte as the pose, for as long as the player waits for a bite or leaves its last text open: a partner who
-- gets on the water beside must not stay without a blob all that time.
function T.a_player_who_fishes_does_not_hold_the_partners_effects()
  local g = game()
  local c = g.client
  if not (A.FldEff_SurfBlob and A.gSprites) then return "skip: this game draws no blob" end
  local ghost = { id = 3, x = 5, y = 5, var = "surf" }
  local function due() return c:_blob_cmd(ghost) == nil end
  g.m.write8(LOCK, 1); g.m.write8(STEP, 1)
  for i = 1, 60 do g.frame(); assert(due(), "the pose of a field move lasts 24 frames, more in a slow place: " .. i) end
  for _ = 1, 90 do g.frame() end
  assert(not due(), "still held after 150 frames: this is no pose")
  g.m.write8(STEP, 0); g.frame()
  g.m.write8(STEP, 1); g.frame()
  assert(due(), "and a move after it is waited for again")
end

return T
