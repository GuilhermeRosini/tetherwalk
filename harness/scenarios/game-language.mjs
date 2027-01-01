// SPDX-License-Identifier: GPL-3.0-or-later

// The game's own texts in Portuguese (lua/lib/translation.lua), on the running game: the pointers turn, a menu is drawn in the other
// language, and turning it off brings the ROM's own back byte by byte.
import { Emu, KEY, LUA_MAIN, ROM } from '../lib/emu.mjs';
import { inOverworld } from '../lib/game.mjs';

export const title = "the game's own texts in Portuguese, and back";
export const skip = () => (/emerald/i.test(ROM) ? null : 'this game has no translation yet');

export default async function (t, states) {
  const e = await Emu.start({ name: 'language', scripts: [LUA_MAIN] });
  const D = JSON.parse(await e.lua('return require("lib.json").encode(require("data.mouse").bpee)'));
  // every pointer: turned to the translation, still the ROM's, or neither
  const count = () => e.lua(`local d = require("data.translation"); local on, off, other = 0, 0, 0
    for _, t in ipairs(d.texts) do for _, s in ipairs(t[3]) do
      local v = string.unpack("<I4", emu.memory.cart0:readRange(s, 4)) % 0x1000000
      if v == t[2] then on = on + 1 elseif v == t[1] then off = off + 1 else other = other + 1 end
    end end return on .. " " .. off .. " " .. other`);
  const menu = async () => {
    await e.press(KEY.START, 4, 40);
    const win = await e.rr(D.windows + (await e.r8(D.menu + 5)) * 12, 12); // the menu's own window: its size in tiles and its picture
    const tiles = (await e.rr(win.readUInt32LE(8), win[3] * win[4] * 32)).toString('hex');
    await e.press(KEY.B, 4, 40);
    return tiles;
  };
  await e.load(states.route102);
  await e.frames(60);
  const english = await menu();
  const before = (await count()).split(' ').map(Number);
  t.check('at first every pointer is the ROM\'s', before[0] === 0 && before[1] > 1000 && before[2] === 0, before.join(' '));
  await e.lua('coop.language("pt")');
  const on = (await count()).split(' ').map(Number);
  t.check('in Portuguese they all lead to the translation', on[0] === before[1] && on[1] + on[2] === 0, on.join(' '));
  const portuguese = await menu();
  t.check('the start menu is drawn in the other language', portuguese !== english);
  await e.lua('coop.language("en")');
  const off = (await count()).split(' ').map(Number);
  t.check('and back to the ROM\'s own', off.join() === before.join(), off.join(' '));
  t.check('the start menu is the first one again', (await menu()) === english);
  await e.lua('coop.language("de")');
  t.check('a language without a translation changes nothing', (await count()) === before.join(' '));
  t.check('the game goes on', await inOverworld(e));
  await e.close();
}
