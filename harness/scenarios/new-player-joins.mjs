// SPDX-License-Identifier: GPL-3.0-or-later

// new-player-joins: somebody with a new game and no Pokémon joins a partner with badges, a team and the Pokédex ("together").
//   (1) Nothing is merged: the new player is asked which starter they want, at the level of the partner's team less a little.
//   (2) The choice: the starter, already evolved for its level, the Pokédex, the items the partner's story assumes, a few Balls and
//       Potions, and the new player stands at the Pokémon Center the partner used last, free to walk.
//   (3) What the partner does between the join and the choice is in the new player's story too, and the partner's own story, team and bag
//       are as they were.
//   (4) From there on the story is one: a flag of either reaches the other.
//   (5) Littleroot's two houses, whose scenes the new player never played, hold nobody up; and the two games are saved together.
// Twice: two boys, the new one out of the house already; and a girl, still in the truck, who joins a boy.
import { Duo } from '../lib/duo.mjs';
import { pos, posStr, flag, setFlag, setVar, varGet, givePokemon, giveItem, bagCount, partyMon, walk, PLAYER_PARTY_COUNT } from '../lib/game.mjs';
import { state } from '../lib/boot.mjs';
import { A } from '../lib/addr.mjs';
import { lua, saveFromMenu } from './joint-save.mjs';
import { benchWarp } from './leash-map-change-no-warp.mjs';

export const title = 'a new player joins a game that is well on its way: a starter to choose, the partner\'s story, and a place beside them';

const DEX = 0x861, BADGE1 = 0x867, CUT = 339, HM_CUT = 0x89, MET = 0x57; // FLAG_RECEIVED_HM01; MET: any one-time story flag with no item to it
const STARTER = [277, 280, 283], TORCHIC = 280, COMBUSKEN = 281;
const nc = async (e) => JSON.parse(await e.lua('local v = coop.client:nc_view() return require("lib.json").encode(v or {})'));
const count = (e) => e.r8(PLAYER_PARTY_COUNT);

async function play(t, states, girl, from) {
  t.note(`---- ${girl ? 'a girl joins a boy' : 'two boys'}, from ${from ? 'the truck' : 'Littleroot Town'}`);
  const d = await Duo.start({ stateA: states.slateport, stateB: from ?? states.littleroot });
  try {
    for (const id of [0x860, DEX, BADGE1, BADGE1 + 1, HM_CUT]) await setFlag(d.A, id);
    await setVar(d.A, 0x92, 7); // VAR_LITTLEROOT_INTRO_STATE: the house scenes are over
    await givePokemon(d.A, { species: STARTER[0] + 1, level: 24 });
    await givePokemon(d.A, { species: 288, level: 22, slot: 1 });
    await giveItem(d.A, CUT, 1);
    const sb1 = await d.A.r32(A.gSaveBlock1Ptr);
    await d.A.w8(sb1 + 0x1c, 0); await d.A.w8(sb1 + 0x1d, 1); await d.A.w16(sb1 + 0x20, 19); await d.A.w16(sb1 + 0x22, 20); // healed in Slateport City
    const heal = { group: await d.A.r8(sb1 + 0x1c), map: await d.A.r8(sb1 + 0x1d), x: await d.A.r16(sb1 + 0x20), y: await d.A.r16(sb1 + 0x22) };
    t.note(`A at ${posStr(await pos(d.A))}, its heal place ${JSON.stringify(heal)}; B at ${posStr(await pos(d.B))}`);
    if (girl) await d.B.w8((await d.B.r32(A.gSaveBlock2Ptr)) + 8, 1);
    const bagA = await d.A.lua('return coop.client.save:bag_raw()');
    await d.connect();

    const asked = await d.until(async () => (await nc(d.B)).l !== undefined, { max: 3000 });
    const ask = await nc(d.B);
    t.check('(1) the new player is asked for a starter a little below the partner\'s team', asked >= 0 && ask.l === 21 && ask.s.length === 3 && ask.b.length === 3, `${asked} frames: ${JSON.stringify(ask)}`);
    t.check('(1) nothing is merged yet', (await count(d.B)) === 0 && (await flag(d.B, DEX)) === 0 && (await flag(d.B, BADGE1)) === 0, '');
    await d.step(60);
    await setFlag(d.A, MET);
    await d.step(120);
    const began = (await lua(d.B, 'coop.newcomer(2)'));
    const given = await d.until(async () => (await count(d.B)) === 1, { max: 900 });
    const there = await d.until(async () => { const p = await pos(d.B); return p && p.group === heal.group && p.map === heal.map; }, { max: 1200 });
    await d.step(120);
    const mon = await partyMon(d.B, 0);
    t.check('(2) the starter chosen, evolved for its level', began === 'true' && given >= 0 && mon.species === COMBUSKEN && mon.level === 21, `${given}: ${JSON.stringify(mon)}`);
    const p = await pos(d.B);
    t.check('(2) at the partner\'s Pokémon Center', there >= 0 && p.x === heal.x && p.y === heal.y, `${there}: ${posStr(p)}`);
    const has = [await bagCount(d.B, 4), await bagCount(d.B, 13), await bagCount(d.B, CUT)];
    t.check('(2) the Pokédex, 10 Poké Balls, 5 Potions and the HM the story assumes', (await flag(d.B, DEX)) === 1 && (await flag(d.B, 0x860)) === 1 && has.join() === '10,5,1', has.join());
    t.check('(3) the partner\'s story, with what they did meanwhile', (await flag(d.B, BADGE1 + 1)) === 1 && (await flag(d.B, MET)) === 1 && (await varGet(d.B, 0x92)) === 7, `badge ${await flag(d.B, BADGE1 + 1)}, flag ${await flag(d.B, MET)}, intro ${await varGet(d.B, 0x92)}, A ${await varGet(d.A, 0x92)}`);
    t.check('(3) the partner\'s game is as it was', (await count(d.A)) === 2 && (await flag(d.A, BADGE1)) === 1 && (await varGet(d.A, 0x92)) === 7
      && (await d.A.lua('return coop.client.save:bag_raw()')) === bagA, `${await count(d.A)}`);
    const before = await pos(d.B);
    const after = await walk(d.B, 'DOWN', 1);
    t.check('(2) free to walk', after.y > before.y && (await lua(d.B, 'coop.client.nc')) === 'nil', `${posStr(before)} -> ${posStr(after)}`);
    await setFlag(d.A, BADGE1 + 2);
    await setFlag(d.B, MET + 1);
    const both = await d.until(async () => (await flag(d.B, BADGE1 + 2)) === 1 && (await flag(d.A, MET + 1)) === 1, { max: 900 });
    t.check('(4) the story is one from here on', both >= 0, `${both}`);
    for (const [map, name] of [[0, "the boy's house"], [2, "the girl's house"]]) {
      await benchWarp(d.B, 1, map, 5, 5);
      await d.until(async () => (await pos(d.B))?.group === 1, { max: 300 });
      await d.step(240);
      const a = await pos(d.B), b = await walk(d.B, 'DOWN', 1);
      t.check(`(5) free to walk in ${name}`, a.group === 1 && a.map === map && b.y > a.y, `${posStr(a)} -> ${posStr(b)}; var ${await varGet(d.B, 0x82)}/${await varGet(d.B, 0x8c)}`);
    }
    await d.step(120);
    const s = await saveFromMenu(d, d.B);
    await d.step(120);
    const n = [await lua(d.A, 'coop.client:_n()'), await lua(d.B, 'coop.client:_n()')];
    t.check('(5) a joint save with the new player', n[0] === n[1] && Number(n[0]) > 0, `${n}, asked ${s.asked}`);
  } finally { await d.close(); }
}

export default async function (t, states) {
  await play(t, states, false);
  await play(t, states, true, state('intro'));
}
