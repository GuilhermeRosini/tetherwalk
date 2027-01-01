// SPDX-License-Identifier: GPL-3.0-or-later

// agreed-speed: the fast-forward of a room as the portal asks for it (coop.extras ag): one wish alone changes nothing, both make it
// run in both games wherever they are, and one going back to x1 ends it. Pass = what each game's status line reports (x.ff, x.fm: the
// factor in force; x.fp: the partner's wish).
import { Duo } from '../lib/duo.mjs';
import { KEY } from '../lib/emu.mjs';
import { inOverworld } from '../lib/game.mjs';

export const unlocked = true;
export const title = 'the fast-forward runs only once both players asked for it';

const choose = (e, n) => e.lua(`coop.extras({ag=true, ff=${n}}); return "ok"`);
const view = async (e) => JSON.parse(await e.lua('return require("lib.json").encode(coop.client:x_view() or {})'));
const factor = (v, n) => (n > 1 && v.ff ? Math.min(n, v.fm ?? n) : 1); // portal.gd fast_factor

export default async function (t, states) {
  const d = await Duo.start({ stateA: states.littleroot, stateB: states.route110 ?? states.littleroot });
  try {
    await choose(d.A, 1); await choose(d.B, 1);
    await d.connect();
    await d.step(300);
    let a = await view(d.A), b = await view(d.B);
    t.check('both hear a partner at x1', a.fp === 1 && b.fp === 1, `${a.fp}/${b.fp}`);
    await choose(d.A, 2);
    await d.step(120);
    a = await view(d.A); b = await view(d.B);
    t.check('one asks: the other hears it and nothing runs faster', factor(a, 2) === 1 && b.fp === 2 && factor(b, 1) === 1, JSON.stringify([a, b]));
    await choose(d.B, 2);
    await d.step(120);
    a = await view(d.A); b = await view(d.B);
    t.check('the other accepts: x2 in both games', factor(a, 2) === 2 && factor(b, 2) === 2, JSON.stringify([a, b]));
    // START, then down the menu until a screen of its own opens (the party, the bag or the trainer card)
    const press = async (k, n) => { await d.A.keys(KEY[k]); await d.step(4); await d.A.keys(0); await d.step(n); };
    await press('START', 40);
    await press('A', 150);
    a = await view(d.A); b = await view(d.B);
    t.check('a full-screen menu of one of them: still x2 in both', !(await inOverworld(d.A)) && factor(a, 2) === 2 && factor(b, 2) === 2, JSON.stringify([await inOverworld(d.A), a, b]));
    await press('B', 150); await press('B', 60);
    await choose(d.B, 1);
    await d.step(120);
    a = await view(d.A);
    t.check('one goes back to x1: so does the other', factor(a, 2) === 1 && a.fp === 1, JSON.stringify(a));
  } finally { await d.close(); }
}
