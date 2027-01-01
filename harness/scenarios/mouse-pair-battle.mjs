// SPDX-License-Identifier: GPL-3.0-or-later

// The mouse in a pair battle (lua/lib/mouse.lua): each player's own clicks choose the move and which opponent it is for.
import { Duo } from '../lib/duo.mjs';
import { givePokemon } from '../lib/game.mjs';
import { waitTurn, strong, GROWL, TACKLE } from './pair-battle-switches.mjs';
import { bothToRoute101, encounter } from './wild-pair-battle.mjs';
import { sym, fn, SPECIES } from '../lib/addr.mjs';
import { ROM } from '../lib/emu.mjs';

export const title = 'the mouse in a pair battle: the move and its target';
export const skip = () => (/emerald/i.test(ROM) ? null : 'the menus of this game are not known to the mouse yet');

const CURSOR = sym('gMultiUsePlayerCursor'), FUNCS = sym('gBattlerControllerFuncs'), IDS = sym('gBattlerSpriteIds'), SPRITES = sym('gSprites');

export default async function (t, states) {
  const d = await Duo.start({ stateA: states.littleroot, stateB: states.littleroot });
  const mouse = async (e, what, x, y, wait = 60) => { await e.lua(`coop.mouse("${what}", ${x}, ${y})`); await d.step(wait); };
  const at = async (e, b) => { const s = SPRITES + (await e.r8(IDS + b)) * 68; return [await e.r16(s + 0x20), await e.r16(s + 0x22)]; };
  const { move: MOVE, target: TARGET } = JSON.parse(await d.A.lua('return require("lib.json").encode(require("data.mouse").bpee)'));
  try {
    await d.connect();
    const mv = [[TACKLE, 35], [GROWL, 40]];
    await givePokemon(d.A, strong(SPECIES.TREECKO, mv)); await givePokemon(d.B, strong(SPECIES.MUDKIP, mv));
    await bothToRoute101(d);
    await encounter(d, d.A);
    t.check('a wild pair battle', await waitTurn(d, { max: 3 * 3600 }));
    for (const [e, b, name] of [[d.A, 0, 'A'], [d.B, 2, 'B']]) {
      await d.until(async () => (await e.r32(FUNCS + b * 4)) === (fn('HandleInputChooseAction#1')), { max: 3600 });
      await mouse(e, 'left', 150, 127, 90);
      await d.until(async () => (await e.r32(FUNCS + b * 4)) === MOVE, { max: 600 });
      await mouse(e, 'left', 30, 127, 90);
      const f = await e.r32(FUNCS + b * 4);
      t.check(`${name}: a click on FIGHT and one on TACKLE ask for the target`, f === TARGET, f.toString(16));
      for (const foe of [1, 3, 1]) {
        const [x, y] = await at(e, foe);
        await mouse(e, 'move', x, y, 90);
        t.check(`${name}: pointing at opponent ${foe} (${x},${y})`, (await e.r8(CURSOR)) === foe, await e.r8(CURSOR));
      }
      const [x, y] = await at(e, 3);
      await mouse(e, 'left', x, y, 90);
      t.check(`${name}: a click takes the other one`, (await e.r32(FUNCS + b * 4)) !== TARGET && (await e.r8(CURSOR)) === 3);
    }
  } finally { await d.close(); }
}
