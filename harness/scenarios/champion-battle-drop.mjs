// SPDX-License-Identifier: GPL-3.0-or-later

// champion-battle-drop: a pair walks up to the Champion together, each game's own scene asks for the battle and one 2v2 is fought. A line
// falls in it. The Champion's room begins its scene only once, for whoever enters, and only that scene opens the way to the Hall of Fame:
// each of the two has to go on from it with a battle of their own.
//   guest: B's line falls for 6 s (the first turn)   host: A's line falls for 6 s   instant: B's falls and is back at once
//   lose:  as guest, and then B's team falls to the Champion while A wins alone: A gets the title, B wakes up outside and walks
// Nobody is left in the Champion's room; guest, host, instant: both get the title.
// Invented memory setup: both warped into the last member's room of a new game, one Pokémon each, the members' flags and the League's
// variable written, the Champion's reserves without HP and the one on the field at 1 HP (lose: B's Pokémon instead).
// COOP_CHAMPION=guest (or host, instant, lose): only that one. COOP_LUA_A / COOP_LUA_B (lib/emu.mjs) put another version of the mod in one game.
import { Duo } from '../lib/duo.mjs';
import { KEY } from '../lib/emu.mjs';
import { A, BM, MON, flag, giveOwn, pos, posStr, setFlag, setVar } from '../lib/game.mjs';
import { PLACE, REC, flagId } from '../lib/addr.mjs';
import { teleport } from '../lib/story-case.mjs';
import { look } from '../lib/bot.mjs';
import { luaErrors } from '../lib/invariants.mjs';
import { enemyMoves, pairState, strong, waitTurn } from './pair-battle-switches.mjs';

export const title = "the line falls in the Champion's battle: both go on to the Hall of Fame and get the title";
export const unlocked = true;

const FRLG = { group: 1, last: 78, champion: 79, hall: 80, flags: [0x4B8, 0x4B9, 0x4BA, 0x4BB], state: 0x68, heal: [3, 9, 11, 7] };
const EMERALD = { group: 16, last: 3, champion: 4, hall: 11, flags: [0x4FB, 0x4FC, 0x4FD, 0x4FE], state: 0x9C, heal: [0, 8, 18, 6] };
const PLACES = { bpee: EMERALD, bpre: FRLG, bpre1: FRLG, bpge: FRLG, bpge1: FRLG, rr41: FRLG };
const LAST_HEAL = 0x1C;
const HARMLESS = PLACE.harmlessMove ?? 45, SWIFT = 129;
const CLEAR = flagId('FLAG_SYS_GAME_CLEAR');
const STEP = { 1: KEY.DOWN, 2: KEY.UP, 3: KEY.LEFT, 4: KEY.RIGHT };
const OUTAGE = 360;

export const skip = () => (PLACES[REC.id] ? null : 'the League rooms are not set up for this game');

export default async function (t, states) {
  for (const how of (process.env.COOP_CHAMPION ?? 'guest,host,instant,lose').split(',')) await once(t, states, PLACES[REC.id], how);
}

async function once(t, states, L, how) {
  const d = await Duo.start({ stateA: states.route102, stateB: states.route102 });
  const { A: a, B: b } = d;
  const say = async () => (await Promise.all(d.all.map(async (e) => `${e.name} ${posStr(await pos(e))} title ${await flag(e, CLEAR)}`))).join(', ');
  const at = async (e, map) => { const p = await pos(e); return p?.group === L.group && p.map === map; };
  const said = (e, from) => [...new Set(e.logs.slice(from).filter((l) => /trainer battle|pair battle|back to before/.test(l) && !/^@@|__EVAL/.test(l)))].join(' | ');
  try {
    const S = PLACE.gym?.species ?? [277, 280, 283], mon = { level: 60, exp: 211060, hp: 700, stat: 600 };
    for (const [i, e] of d.all.entries()) {
      const heal = (await e.r32(A.gSaveBlock1Ptr)) + LAST_HEAL, [g, m, x, y] = L.heal;
      await e.w8(heal, g); await e.w8(heal + 1, m); await e.w8(heal + 2, 0xFF); await e.w16(heal + 4, x); await e.w16(heal + 6, y);
      await giveOwn(e, strong(S[i * 2], [[SWIFT, 60], [SWIFT, 60]], mon));
    }
    await d.connect();
    for (const e of d.all) { for (const f of L.flags) await setFlag(e, f); await setVar(e, L.state, 4); }
    await d.step(60);
    await teleport(d, b, L.group, L.last, 5, 7);
    await teleport(d, a, L.group, L.last, 6, 7);
    await d.step(200);

    // the key of e's next tick: a scene or a battle by A, the rest on foot to the door above, round whoever stands there
    const next = async (e) => {
      const s = await look(e), p = await pos(e);
      if (!p || !s.free) return KEY.A;
      const o = await pos(e === a ? b : a), beside = o && o.group === p.group && o.map === p.map ? `b["${o.x},${o.y}"] = true` : '';
      const k = await e.lua(`local f, c = require("lib.follow"), coop.client; local p, b, best = c.save:position(), {}, nil
        if not p then return "0" end
        ${beside}
        for _, o in ipairs(c:_objects()) do b[o.x .. "," .. o.y] = true end
        local h, i = f.header(c.env.mem, p.group, p.map), 0
        local w = f.warp_by_id(c.env.mem, h, 0)
        while w do if w.y < p.y and (not best or w.y < best.y) then best = w end; i = i + 1; w = f.warp_by_id(c.env.mem, h, i) end
        local r = best and f.path(c.env.mem, p.x, p.y, best.x, best.y + 1, b, 60)
        return r and tostring(r[1] or 2) or "2"`);
      return STEP[k] ?? 0;
    };
    const tick = async (es) => {
      const keys = await Promise.all(es.map(next));
      for (const [i, e] of es.entries()) await e.keys(keys[i]);
      await d.step(4);
      for (const [i, e] of es.entries()) if (keys[i] === KEY.A) await e.keys(0);
      await d.step(12); for (const e of es) await e.keys(0); await d.step(6);
    };

    const from = d.all.map((e) => e.logs.length);
    for (let i = 0; i < 600 && !((await pairState(a)) === 'battle' && (await pairState(b)) === 'battle'); i++) await tick(d.all);
    const turn = await waitTurn(d);
    t.check(`${how}: both scenes ask for the battle and one 2v2 is fought (precondition)`, turn && (await at(a, L.champion)) && (await at(b, L.champion))
      && b.hasLog(/at the same time as the partner: a single 2v2/, from[1]), `${await say()}; B ${said(b, from[1])}`);

    const off = how === 'host' ? a : b, cut = d.all.map((e) => e.logs.length);
    if (how === 'instant') d.net.cut(off);
    else { d.net.down(off); await d.step(OUTAGE); d.net.up(off); }

    // each game's own battle from here on, to the Hall (lose: B to the League's nurse)
    const fought = [0, 0];
    let fell = false;
    const arrived = async () => (await at(a, L.hall)) && (how === 'lose' ? fell : await at(b, L.hall));
    for (let i = 0; i < 1800 && !(await arrived()); i++) {
      for (const [n, e] of d.all.entries()) {
        if (!(await look(e)).bat || (await pairState(e)) !== 'nil') continue;
        fought[n]++;
        for (let j = 1; j < 6; j++) await e.w16(A.gEnemyParty + j * MON.bytes + MON.hp, 0);
        if (!(await look(e)).bmenu) continue;
        const hp = (k) => A.gBattleMons + k * BM.bytes + BM.hp;
        if (how === 'lose' && e === b) {
          await enemyMoves({ A: e }, SWIFT); await e.w16(hp(0), 1);
          for (let m = 0; m < 4; m++) await e.w16(A.gBattleMons + BM.moves + 2 * m, HARMLESS);
        } else {
          await e.w16(hp(0), mon.hp);
          if ((await e.r16(hp(1))) > 1) await e.w16(hp(1), 1);
        }
      }
      if (how === 'lose' && fought[1] && (await look(b)).overworld && (await pos(b))?.group !== L.group) fell = true;
      await tick(fell ? [a] : d.all); // on foot B would go into the League again
    }
    t.check(`${how}: each fights the Champion alone and goes on ${how === 'lose' ? '(A to the Hall, B, fallen, out of the League)' : 'to the Hall'}`,
      fought[0] > 0 && fought[1] > 0 && (await arrived()), `battle ticks ${fought}; ${await say()}; A ${said(a, cut[0])}; B ${said(b, cut[1])}`);

    const need = how === 'lose' ? [a] : d.all;
    const got = async () => (await Promise.all(need.map((e) => flag(e, CLEAR)))).every((c) => Number(c) === 1);
    for (let i = 0; i < 900 && !(await got()); i++) await tick(need);
    t.check(`${how}: ${need.length > 1 ? 'both get' : 'A gets'} the title`, await got(), await say());
    if (how === 'lose') {
      for (let i = 0; i < 200 && !(await look(b)).free; i++) { await b.press(KEY.B, 4, 4); await d.step(10); }
      t.check(`${how}: B is free, outside the League`, (await look(b)).free && (await pos(b))?.group !== L.group, await say());
    }
    const errors = d.all.flatMap((e) => luaErrors(e));
    t.check(`${how}: no Lua error`, !errors.length, errors.slice(0, 3).join(' | '));
  } finally { await d.close(); }
}
