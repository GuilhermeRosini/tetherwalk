-- SPDX-License-Identifier: GPL-3.0-or-later

-- Where the game keeps the small pictures of the GBA's buttons that its texts show (lib/keyicons.lua redraws them).
-- `table` holds 4 bytes per picture: the tile it starts at (u16), its width and its height in pixels. The sheet at `tiles` is 4bpp,
-- `stride` tiles wide. `spans` are the columns a picture may use, { first tile, columns }: the buttons' own and the sheet's empty ones.
return {
  rom = "bpee",
  table = 0x082E9D5C,
  tiles = 0x082E9D90,
  stride = 16,
  count = 13,
  -- the picture's row in the table, in the game's order
  rows = { a = 0, b = 1, l = 2, r = 3, start = 4, select = 5, up = 6, down = 7, left = 8, right = 9 },
  -- what the table reads in the original ROM: anything else there is left alone
  orig = "0000080c0100080c0200100c0400100c0600180c0900180c0c00080c0d00080c0e00080c0f00080c2000080c2100080c2200080c",
  spans = { { 0, 12 }, { 35, 13 } },
}
