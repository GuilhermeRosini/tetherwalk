// SPDX-License-Identifier: GPL-3.0-or-later

// partner-switched: one player's game with a friend, then with another one, then with the first again, on the same save file.
//   (1) A plays with B; each has its own things, and both games are saved.
//   (2) Another day A plays with C, who was never here: a pair of their own, and C is given nothing of B's. Both games are saved.
//   (3) A plays with B again: the first pair, B has what B had, and nothing C has reached either of them.
import { checkpointsOn } from '../lib/duo.mjs';
import { Emu, LUA_MAIN } from '../lib/emu.mjs';
import { giveItem, bagCount } from '../lib/game.mjs';
import { lua, saveFromMenu } from './joint-save.mjs';
import { pairOn, reopen, newest, cps, quiet } from './old-checkpoint-loads.mjs';

export const title = 'one save file played with a friend, with another, and with the first again: each keeps what is theirs';
export const unlocked = true;

const OF = { A: [13, 3], B: [22, 7], C: [26, 5] }; // Potion, Super Potion, Max Potion... one item id each, so that whose it is can be told
const bag = async (e) => { const o = {}; for (const [who, [id]] of Object.entries(OF)) o[who] = await bagCount(e, id); return JSON.stringify(o); };
const ask = (e) => lua(e, 'coop.client:_pp_who() ~= nil');

async function saved(d) {
  const was = await newest(d.A);
  await saveFromMenu(d, d.A);
  await d.until(async () => (await quiet(d)) && (await newest(d.A)) !== was && (await newest(d.A)) === (await newest(d.B)), { max: 1800 });
  return newest(d.A);
}

async function meet(d) {
  await d.connect();
  const asked = [];
  const n = await d.until(async () => {
    for (const [k, e] of [['A', d.A], ['B', d.B]]) if ((await ask(e)) === 'true') { asked.push(k); await e.lua('return tostring(coop.cp_who(true))'); }
    return (await quiet(d)) && (await newest(d.A)) !== '' && (await newest(d.A)) === (await newest(d.B));
  }, { max: 1800 });
  return { n, asked: asked.join('') };
}

export default async function (t, states) {
  const d = await pairOn(states);
  let friend = null, third = null;
  try {
    const one = await meet(d);
    await giveItem(d.A, ...OF.A);
    await giveItem(d.B, ...OF.B);
    const first = await saved(d);
    const pair1 = (await cps(d.A)).pair;
    t.check('(1) A and B are saved together, each with its own things', one.n >= 0 && first !== '' && (await bag(d.A)) === '{"A":3,"B":0,"C":0}' && (await bag(d.B)) === '{"A":0,"B":7,"C":0}', `pair ${pair1}, ${first}; A ${await bag(d.A)}, B ${await bag(d.B)}`);

    friend = d.B;
    d.B = await Emu.start({ name: 'C', scripts: [LUA_MAIN] }); // a device of its own, with no saves
    d.ports.set(d.B, await d.net.portFor(d.B));
    await checkpointsOn(d.B);
    await reopen(d, 'B', { state: states.littleroot });
    third = d.B;
    await reopen(d, 'A', { state: states.littleroot });
    const two = await meet(d);
    await giveItem(d.B, ...OF.C);
    const second = await saved(d);
    const pair2 = (await cps(d.A)).pair;
    t.check('(2) A and C are a pair of their own, with nothing asked', two.n >= 0 && pair2 !== '' && pair2 !== pair1 && (await cps(d.B)).pair === pair2 && two.asked === '', `pair ${pair2}, ${second}, asked ${two.asked || 'nobody'}`);
    t.check('(2) C has only what C was given', (await bag(d.B)) === '{"A":0,"B":0,"C":5}', `A ${await bag(d.A)}, C ${await bag(d.B)}`);

    d.B = friend;
    friend = null;
    await reopen(d, 'B', { state: states.littleroot });
    await reopen(d, 'A', { state: states.littleroot });
    const three = await meet(d);
    await d.step(120);
    const at = await cps(d.A);
    t.check('(3) A and B are the first pair again', three.n >= 0 && at.pair === pair1 && (await cps(d.B)).pair === pair1, `pair ${at.pair}, asked ${three.asked || 'nobody'}`);
    t.check('(3) each has what they had, and nothing of C\'s', (await bag(d.A)) === '{"A":3,"B":0,"C":0}' && (await bag(d.B)) === '{"A":0,"B":7,"C":0}', `A ${await bag(d.A)}, B ${await bag(d.B)}`);
  } finally {
    await d.close();
    await Promise.allSettled([friend, third].filter(Boolean).map((e) => e.close()));
  }
}
