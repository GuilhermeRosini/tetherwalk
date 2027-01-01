// SPDX-License-Identifier: GPL-3.0-or-later

// walk-at-once: a direction the character does not face starts the step at once (own_walk_at_once, on by default), instead of turning
// first. In the real game, on foot, in a room for two: the step begins on the next frame and the partner sees it; against something solid,
// and against the partner when solid, the character still turns to face it without moving; off, the game's own 8 frames of turning and the
// quick tap that only turns are back, in that player's game alone.
import { Duo } from '../lib/duo.mjs';
import { KEY } from '../lib/emu.mjs';
import { pos, partnerObj, posStr } from '../lib/game.mjs';
import { sym, REC } from '../lib/addr.mjs';

export const unlocked = true;
export const title = 'a step starts at once, without the turn before it';
export function skip() {
  return /^BPE/.test(REC.gameCode) ? null : `${REC.id} lacks own_walk_at_once: the game turns first`;
}

const STATE = sym('gPlayerAvatar') + 2; // runningState: 0 standing, 1 turning, 2 moving
const DIR = { DOWN: 1, UP: 2, LEFT: 3, RIGHT: 4 }, AWAY = { DOWN: 'UP', UP: 'DOWN', LEFT: 'RIGHT', RIGHT: 'LEFT' };
const faces = async (e) => Number(await e.lua('return tostring(coop.client.save:position().dir)'));
const rule = (e, v) => e.lua(`return tostring((coop.client:set_rule("own_walk_at_once", ${v})))`);

// one press from a standstill, held `hold` frames: how many of them only turned, and what became of the character
async function press(d, e, dir, hold) {
  const from = await pos(e), was = await faces(e);
  let turning = 0;
  await e.keys(KEY[dir]);
  for (let i = 0; i < hold; i++) { await d.step(1); if ((await e.r8(STATE)) === 1) turning++; }
  await e.keys(0);
  await d.step(40);
  const to = await pos(e);
  return { dir, turned: was !== DIR[dir], turning, moved: Math.abs(to.x - from.x) + Math.abs(to.y - from.y), faces: (await faces(e)) === DIR[dir], at: posStr(to) };
}
const text = (rows) => rows.map((r) => `${r.dir}: ${r.turning} turning, ${r.moved} tile(s), ${r.at}`).join('; ');

export default async function (t, states) {
  const d = await Duo.start({ stateA: states.littleroot, stateB: states.littleroot });
  try {
    await d.connect();
    d.chunk = 1;
    await d.step(150);
    const on = [];
    for (const dir of ['DOWN', 'UP', 'DOWN', 'LEFT']) on.push(await press(d, d.A, dir, 4));
    const fresh = on.filter((r) => r.turned);
    t.check('(1) a tap on a direction not faced walks one tile, with no frame of turning', fresh.length >= 2 && fresh.every((r) => r.turning === 0 && r.faces) && fresh.filter((r) => r.moved === 1).length >= 2, text(on));
    await d.step(60);
    const a = await pos(d.A), seen = await partnerObj(d.B);
    t.check('(2) the partner sees the same place', seen?.active && seen.x === a.x && seen.y === a.y, `${posStr(a)}, on B ${seen?.x},${seen?.y}`);

    // on to the first thing that stops it
    let wall = null;
    for (const dir of ['LEFT', 'UP', 'RIGHT', 'DOWN']) {
      for (let i = 0; i < 12 && !wall; i++) {
        const r = await press(d, d.A, dir, 4);
        if (r.moved === 0) wall = dir;
      }
      if (wall) break;
    }
    const back = await press(d, d.A, AWAY[wall], 4), again = await press(d, d.A, wall, 4), into = await press(d, d.A, wall, 4);
    t.check('(3) something solid is faced without moving', wall && back.moved === 1 && again.moved === 1 && into.moved === 0 && into.faces, `${wall}: ${text([back, again, into])}`);

    t.check('(4) off is A\'s own', (await rule(d.A, false)) === 'true' && (await d.B.lua('return tostring(coop.client:_rules().own_walk_at_once)')) === 'true', '');
    await d.step(40);
    const off = [await press(d, d.A, AWAY[wall], 4)];
    off.push(await press(d, d.A, wall, 4), await press(d, d.A, AWAY[wall], 20));
    t.check('(4) off: the game turns first, and a tap only turns', off[0].moved === 0 && off[0].faces && off[0].turning > 0 && off[1].moved === 0 && off[2].turning >= 7 && off[2].moved >= 1, text(off));
    const b = [];
    for (const dir of ['DOWN', 'UP', 'DOWN']) b.push(await press(d, d.B, dir, 4));
    t.check('(4) B\'s steps still start at once', b.every((r) => r.turning === 0) && b.some((r) => r.turned && r.moved === 1), text(b));
    await rule(d.A, true);
    await d.step(40);
    const last = await press(d, d.A, wall, 4);
    t.check('(5) on again', last.turning === 0 && last.turned && last.moved === 1, text([last]));
  } finally { await d.close(); }
}
