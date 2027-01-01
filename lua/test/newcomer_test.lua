-- SPDX-License-Identifier: GPL-3.0-or-later

-- A new player in a game well on its way (lib/coop/newcomer.lua): the level and the evolution of the starter, who counts as new, and what
-- is accepted from the wire. The whole join runs on a real ROM in harness/scenarios/new-player-joins.mjs.
local F = require("test.fake")
local NC = require("lib.coop.newcomer")
local rnd = require("lib.randomizer")
local T = {}

local function eq(a, b, what) assert(a == b, (what or "value") .. ": " .. tostring(a) .. " ~= " .. tostring(b)) end

-- species `sp` evolves into `into` at `level` (method 4, "at this level"), written in the row `r`
local function evolves(m, sp, r, method, level, into)
  local a = rnd.EVO + (sp * 5 + r) * 8
  m.write16(a, method); m.write16(a + 2, level); m.write16(a + 4, into)
end

function T.the_starter_is_a_little_below_the_partners_team()
  eq(NC.level(24), 22)
  eq(NC.level(100), 98)
  eq(NC.level(5), 5, "never under the game's own starter")
  eq(NC.level(0), 5)
end

function T.the_starter_comes_evolved_when_its_level_asks()
  local m = F.mem()
  evolves(m, 10, 0, 4, 16, 11)
  evolves(m, 11, 0, 7, 3, 99) -- by an item: not a matter of level
  evolves(m, 11, 1, 4, 36, 12)
  eq(NC.grown(m, 10, 15), 10)
  eq(NC.grown(m, 10, 16), 11)
  eq(NC.grown(m, 10, 35), 11)
  eq(NC.grown(m, 10, 36), 12)
  eq(NC.grown(m, 20, 50), 20, "no evolution")
end

function T.new_is_no_pokemon_beside_a_partner_with_a_team_and_a_pokedex()
  local new, far, start = { c = 0, d = 0, l = 0 }, { c = 3, d = 1, l = 24 }, { c = 1, d = 0, l = 5 }
  assert(NC.is_new(new, far))
  assert(not NC.is_new(far, new))
  assert(not NC.is_new(new, start), "the partner has no Pokédex yet: both begin together")
  assert(not NC.is_new(start, far), "a starter already: the join merge")
  assert(not NC.is_new(new, nil), "an older build says nothing")
  assert(not NC.is_new(nil, far))
end

function T.only_whole_words_are_taken_from_the_wire()
  local o = NC.valid({ c = 2, d = 1, l = 30, g = 1, h = { 2, 2, 7, 4 } })
  assert(o and o.c == 2 and o.d == 1 and o.l == 30 and o.g == 1 and o.h[1] == 2 and o.h[4] == 4)
  eq(NC.valid("x"), nil)
  eq(NC.valid({ c = 7, d = 1, l = 30 }), nil, "seven in a party")
  eq(NC.valid({ c = 1, d = 1, l = 101 }), nil, "over level 100")
  o = NC.valid({ c = 1, d = 1, l = 30, h = { 2, 2, 70000, 4 } })
  assert(o and o.h == nil, "a heal place off the map is left out")
end

return T
