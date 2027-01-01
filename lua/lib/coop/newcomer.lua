-- SPDX-License-Identifier: GPL-3.0-or-later

-- A new player in a game that is well on its way ("together", two players): somebody with no save joins a partner who has the Pokédex.
-- The join merge alone would tell that game "the starter was given" and nobody would ever give one. So the merge waits: the new player
-- picks one of the game's three starters (the portal asks; the status line's `nc`), and then, in this order,
--   1. asks the partner for its story again (`nq`), for the partner played on meanwhile;
--   2. takes that story whole (Coop:_reunite_apply) with the items it assumes, and keeps nothing of its own first minutes;
--   3. receives the starter a little below the partner's level, evolved if that level asks for it, and a few Poké Balls and Potions;
--   4. goes to the Pokémon Center the partner used last, which is also where it wakes up from then on.
-- Nothing is saved on the way: closed in the middle, it is a new game again and the question comes back.
-- What a game says of itself for this rides on its "state" (`nw`): an older build says nothing, and the merge is the one it knows.
local syms = require("data.symbols")
local flagsync = require("lib.flagsync")
local follow = require("lib.follow")
local gamerules = require("lib.gamerules")
local gifts = require("lib.gifts")
local mailbox = require("lib.mailbox")
local marks = require("lib.coop.continue_marks")
local obs = require("lib.obs")
local policy = require("lib.flagpolicy")
local rnd = require("lib.randomizer")
local story = require("lib.story")
local C = require("lib.coop.common")
local A, K = syms.addr, syms.const
local Coop, STARTER_VAR, starter_name = C.Coop, C.STARTER_VAR, C.starter_name

-- a whole number from `lo` to `hi`, or nil
local function within(v, lo, hi) v = C.int(v) return v and v >= lo and v <= hi and v or nil end

local NC = {
  BELOW = 2, LEAST = 5,        -- the starter's level: this much below the average of the partner's team, never under the game's own
  BALLS = { 4, 10 }, POTIONS = { 13, 5 }, -- { item, how many }
  ASK_EVERY = 300,             -- frames before the story is asked for again (the partner is in a battle)
  SB1_HEAL = 0x1C,             -- SaveBlock1.lastHealLocation: { s8 group, s8 map, s8 warpId, pad, s16 x, s16 y }
}
local EVO_LEVEL = 4            -- gEvolutionTable's method "at this level"
local EVO_ROWS, EVO_BYTES = 5, 8
local SB2_GENDER = 8

--- The species a starter is at a level: its evolutions by level, as the game's own table has them.
---@param mem table memory reader
---@param sp integer species
---@param level integer
---@return integer species
function NC.grown(mem, sp, level)
  for _ = 1, 2 do
    local next_sp
    for r = 0, EVO_ROWS - 1 do
      local a = rnd.EVO + (sp * EVO_ROWS + r) * EVO_BYTES
      if mem.read16(a) == EVO_LEVEL and mem.read16(a + 2) <= level then next_sp = next_sp or mem.read16(a + 4) end
    end
    if not next_sp or next_sp == 0 then break end
    sp = next_sp
  end
  return sp
end

--- The starter's level for a partner whose team has this average.
---@param average integer
---@return integer
function NC.level(average) return math.max(NC.LEAST, math.min(100, average) - NC.BELOW) end

--- Whether `a` is a new player beside `b`: no Pokémon at all, and a partner with a team and a Pokédex.
---@param a table? { c = Pokémon in the party, d = 1 with a Pokédex }
---@param b table?
---@return boolean
function NC.is_new(a, b) return a ~= nil and b ~= nil and a.c == 0 and b.c > 0 and b.d == 1 end

--- What came over the wire, or nil when it is not whole.
---@param w any
---@return table? { c, d, l, g?, h? = { g, m, x, y } }
function NC.valid(w)
  if type(w) ~= "table" then return nil end
  local o = { c = within(w.c, 0, 6), d = within(w.d, 0, 1), l = within(w.l, 0, 100), g = within(w.g, 0, 1) }
  if not (o.c and o.d and o.l) then return nil end
  if type(w.h) == "table" then
    local g, m, x, y = within(w.h[1], 0, 255), within(w.h[2], 0, 255), within(w.h[3], 0, 1023), within(w.h[4], 0, 1023)
    if g and m and x and y then o.h = { g, m, x, y } end
  end
  return o
end

-- Two players, one story, and a game whose starters and marks are known
local function applies(self)
  local t = marks.of()
  return not self.trio and not policy.individual and not K.PICK_TABLE and t ~= nil and t.dex ~= nil and #rnd.starter_addrs() == 3
end

local function nc_gender(self) return self.env.mem.read8(self.save:sb2() + SB2_GENDER) end

--- What this game says of itself with its story.
---@return table? nw { c, d, l, h, g = 0 a boy, 1 a girl }
function Coop:_nc_says()
  local t, mem, sb1 = marks.of(), self.env.mem, self.save:sb1()
  if self.trio or not (t and t.dex and sb1) then return nil end
  local n = mem.read8(A.gPlayerPartyCount)
  if n > 6 then return nil end
  local ref, h = gamerules.party_ref(mem), sb1 + NC.SB1_HEAL
  return { g = nc_gender(self), c = n, d = self.save:flag(t.dex) or 0, l = ref and ref.average or 0,
    h = { mem.read8(h), mem.read8(h + 1), mem.read16(h + 4), mem.read16(h + 6) } }
end

--- A story of the partner's that came in. True when it is not for the join merge: this player is new and has to choose first, or the
--- partner is, and its first minutes are no story of this game.
---@param msg table its "state"
---@return boolean
function Coop:_nc_meets(msg)
  local theirs, mine = NC.valid(msg.nw), applies(self) and self:_nc_says() or nil
  local known = self.nc_peer
  self.nc_peer = mine ~= nil and NC.is_new(theirs, mine) or nil
  if self.nc_peer then
    -- told again: what it heard may be of before this game had its Pokédex, and that would ask its player nothing
    if not known then self.state_due = true end
    self.env.log("newcomer: the partner is new here, its story is not merged")
    return true
  end
  if not (mine and NC.is_new(mine, theirs)) then self:_nc_end(); return false end
  local nc = self.nc
  if nc and nc.pick and nc.asked then
    if not self:_free_for_pair(false, true) then nc.asked = nil; return true end -- asked again once free
    self:_nc_take(msg, theirs)
  elseif not nc or nc.level ~= NC.level(theirs.l) then
    self.nc = nc or {}
    self.nc.level, self.nc.view = NC.level(theirs.l), nil
    self.view_rev = (self.view_rev or 0) + 1
    self.env.log(string.format("newcomer: the partner is well on its way, a starter of level %d to choose", self.nc.level))
  end
  return true
end

--- The newcomer's part is over, done or not.
function Coop:_nc_end()
  if not self.nc then return end
  self.nc, self.view_rev = nil, (self.view_rev or 0) + 1
end

--- Whether this game's own story stays here: a new player's first minutes, until the partner's is taken.
---@return boolean
function Coop:_nc_quiet() return self.nc ~= nil and not self.nc.took end

--- Whether the player stands still: the choice is on screen, or what follows it is under way.
---@return boolean
function Coop:_nc_holds() return self.nc ~= nil and self.nc.free == true and not self.nc.took end

--- The choice as the status line carries it: { l = level, s = { the three names }, b = { the starters they come from },
--- i = { their icons, as hex of this ROM (lib/obs.lua O:icon) } }, or nil with nothing to choose.
---@return table?
function Coop:nc_view()
  local nc, mem = self.nc, self.env.mem
  if not (nc and nc.free) or nc.pick then return nil end
  if not nc.view then -- made once: the status line asks for it whenever anything on it changes
    local s, b, ic, o = {}, {}, {}, obs.new(mem, self.save, self.geo)
    for i = 0, 2 do
      local sp = NC.grown(mem, mem.read16(rnd.STARTERS + i * 2), nc.level)
      s[i + 1], b[i + 1], ic[i + 1] = C.species_name(mem, sp), starter_name(mem, i), o:icon(sp) or ""
    end
    nc.view = { l = nc.level, s = s, b = b, i = ic }
  end
  return nc.view
end

--- The player chose (coop.newcomer, from the portal).
---@param i integer 1 to 3, in the game's own order
---@return boolean ok
function Coop:newcomer(i)
  local nc = self.nc
  i = within(i, 1, 3)
  if not (i and nc and nc.free) or nc.pick then return false end
  nc.pick, self.view_rev = i, (self.view_rev or 0) + 1
  return true
end

--- The partner's story, asked for after the choice: it is taken whole, and the gifts are queued.
---@param msg table its "state"
---@param theirs table NC.valid of its `nw`
function Coop:_nc_take(msg, theirs)
  local nc, mem, s = self.nc, self.env.mem, self.save
  local vars = flagsync.unhex(msg.vars)
  if not vars or not self:_reunite_apply(msg.flags, msg.vars, true) then
    nc.asked = nil
    return
  end
  -- the rival's starter is settled already: the one the partner's story has (lib/story.lua)
  s:write_var(STARTER_VAR, marks.var(vars, STARTER_VAR))
  s:write_flag(story.SETTLED_FLAG, 1)
  s:write_flag(K.FLAG_SYS_POKEMON_GET, 1)
  local own = marks.of().born -- what the first minutes at home leave, which nobody is going to play here
  local flags, other = flagsync.unhex(msg.flags), theirs.g ~= nc_gender(self) -- a boy and a girl: each one's house is the other's neighbour
  for _, i in ipairs(own and own.vars or {}) do s:write_var(i, own.value) end
  for _, p in ipairs(own and own.pairs or {}) do
    local a, b = marks.bit(flags, p[1]), marks.bit(flags, p[2])
    if other then a, b = b, a end
    s:write_flag(p[1], a)
    s:write_flag(p[2], b)
  end
  self.sync:scan(s:flags_raw(), s:vars_raw()) -- the partner's own story: nothing of it to send back
  local sp = NC.grown(mem, mem.read16(rnd.STARTERS + (nc.pick - 1) * 2), nc.level)
  local first = { k = mailbox.GIFT.MON, i = sp, n = nc.level, h = 0, nc = true }
  table.insert(self.gift_q, 1, { c = gifts.command(first), msg = first })
  for _, it in ipairs({ NC.BALLS, NC.POTIONS }) do
    local m = { k = mailbox.GIFT.ADD, i = it[1], n = it[2], nc = true }
    self.gift_q[#self.gift_q + 1] = { c = gifts.command(m), msg = m }
  end
  nc.took, nc.heal = true, theirs.h
  self.env.log(string.format("newcomer: %s, level %d, and the partner's story", starter_name(mem, nc.pick - 1), nc.level))
end

--- Every frame in the overworld.
---@param pos table this player's position
function Coop:_nc_tick(pos)
  local nc = self.nc
  if not nc then return end
  if not nc.took then
    if not self:_partner_ok() or not applies(self) then return self:_nc_end() end -- gone before the choice: this game is its own again
    if not nc.free and self:_free_for_pair() then nc.free, self.view_rev = true, (self.view_rev or 0) + 1 end
    if nc.pick and (not nc.asked or self.frame - nc.asked > NC.ASK_EVERY) and self:_free_for_pair(false, true) then
      nc.asked = self.frame
      self:send({ t = "nq" })
    end
    return
  end
  if #self.gift_q > 0 or self.pending then return end
  local h, sb1 = nc.heal, self.save:sb1()
  if h and sb1 and self:_partner_ok() then
    local mem, a = self.env.mem, sb1 + NC.SB1_HEAL
    mem.write8(a, h[1]); mem.write8(a + 1, h[2]); mem.write8(a + 2, 0xFF)
    mem.write16(a + 4, h[3]); mem.write16(a + 6, h[4])
    local dw, ew = self:_warp_bytes(sb1)
    self.follow_in = { g0 = pos.group, m0 = pos.map, g = h[1], m = h[2], w = 0xFF, x = h[3], y = h[4], dw = dw, ew = ew, lh = true, go = true, own = true }
    self.env.log(string.format("newcomer: to the partner's Pokémon Center, %d:%d (%d,%d)", h[1], h[2], h[3], h[4]))
  end
  self:_nc_end()
  self.state_due, self.tell_again = true, nil -- the partner takes this game for one of its story from here on
end

return NC
