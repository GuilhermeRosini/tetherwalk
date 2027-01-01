// SPDX-License-Identifier: GPL-3.0-or-later

// agreed-speed: the fast-forward of a room as the portal asks for it (coop.extras ag): one wish alone changes nothing, both make it
// run in both games wherever they are, and one going back to x1 ends it. Pass = what each game's status line reports (x.ff, x.fm: the
// factor in force; x.fp: the partner's wish).
import { Duo } from '../lib/duo.mjs';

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
    await choose(d.B, 1);
    await d.step(120);
    a = await view(d.A);
    t.check('one goes back to x1: so does the other', factor(a, 2) === 1 && a.fp === 1, JSON.stringify(a));
  } finally { await d.close(); }
}
