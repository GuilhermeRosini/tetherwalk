-- SPDX-License-Identifier: GPL-3.0-or-later

-- Where each game keeps what the mouse needs to know of its menus (lib/mouse.lua), one row per ROM. Everything here is only read.
-- `*_task`, `action`, `move` and `target` are code addresses as the game stores them (thumb bit set). Checked on the running game.
return {
  bpee = {
    windows = 0x02020004,   -- 12 bytes each: bg, left, top, width, height (tiles), palette, block, pixels (u32)
    menu = 0x0203CD90,      -- the choice menu: left, top, cursor, first, last, window, font, width, height, columns, rows
    tasks = 0x03005E00,     -- 16 of 40 bytes: function (u32), active, ..., data at +8
    main = 0x030022C0,      -- callback 2 at +4
    list_task = 0x081AE459, -- a scrolling list
    title_task = 0x0803024D, -- CONTINUE, NEW GAME, OPTION
    party_task = 0x081B1371, -- "Choose a POKéMON."
    party = 0x0203CEC8,     -- slot at +9, the second slot at +10, what is being done at +11
    bag = 0x081AAD5D,       -- callback 2 of the bag
    battle = 0x08038421,    -- callback 2 of a battle
    controllers = 0x03005D60, -- what each of the four battlers waits for
    action = 0x08057589, action_cursor = 0x020244AC,
    move = 0x08057BFD, move_cursor = 0x020244B0,
    target = 0x08057825, target_cursor = 0x03005D74, absent = 0x02024210, -- a bit for each battler that is not there
    battler_sprites = 0x020241E4, sprites = 0x02020630, -- 68 bytes each, x at +0x20, y at +0x22
    battlers = 0x0202406C,
    battle_map = 0x0600C000, -- the text layer's map in a battle: its Yes/No draws its arrow there
    party_count = 0x020244E9,
    checks = { party = 0x081B01B1, title = 0x0802F6B1, bag_state = 0x0203CE58 }, -- callbacks 2 and the bag's state, for harness/scenarios
  },
}
