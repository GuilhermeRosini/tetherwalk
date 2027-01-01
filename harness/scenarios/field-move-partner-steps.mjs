// SPDX-License-Identifier: GPL-3.0-or-later

// field-move-partner-steps: one player answers the question of a field move while the other keeps walking on sand beside. The game
// notes the party slot of the Pokemon that will use the move and reads it after the answer; the partner's footprints use the same
// memory, and the slot must not change. (0) A move picked in the party menu (Sweet Scent; Radical Red's menu has Teleport): the game reads the slot after the player's
// pose. (1) Surf, at the edge of the water. (2) The question of an object in the way: a tree (Cut; FireRed, LeafGreen, Radical Red) or
// a rock (Rock Smash; Emerald). In all: the slot is the same in every frame up to its use, the bag, the Pokemon in the PC and the
// party stay byte for byte, the move does its work, and afterwards the partner is free and its ghost stands where it is.
// Emerald also: (3) Strength (the rock of (2), which for this part has a boulder's script) and (4) Dive (after it the two are on
// different maps, so the last look at the ghost is left out). They go before (2), which breaks the rock.
// Radical Red surfs with no question and its tree notes no slot (seen here): there (1) and (2) only look at what the move did and left.
// Invented setup (it does not exist in the game): the warps, the party of two (the second knows the four moves), the HMs, the badges
// and the party's line in the start menu.
import { KEY } from '../lib/emu.mjs';
import { Duo } from '../lib/duo.mjs';
import { pos, posStr, givePokemon, setFlag, flag, inOverworld, bagAt, bagSlots, giveItem, POCKET_ORDER } from '../lib/game.mjs';
import { A, K, REC, SPECIES, sym } from '../lib/addr.mjs';
import { install, freeNow } from './leash-radius-stop.mjs';
import { benchWarp } from './leash-map-change-no-warp.mjs';

export const title = 'a field move uses the Pokemon it asked for while the partner walks beside';
export function skip() {
  return /^(bp(e|r|g)|rr)/.test(REC.id) ? undefined : 'the places are those of Emerald and FireRed/LeafGreen';
}

const RR = REC.id.startsWith('rr');
const EMERALD = REC.id.startsWith('bpe');
const CUT = 15, SURF = 57, ROCK_SMASH = 249, SWEET_SCENT = 230, TELEPORT = 100, SLOT = 1, STATUS_NONE = 2, STRENGTH = 70, DIVE = 291, SURFING = 0x08, PREVENT_STEP = 6, OBJ_BYTES = 0x24;
const HMS = [0, 2, 5]; // of the first three (Radical Red asks for the HM in the bag)
const PARTY_IN_MENU = EMERALD ? 0x860 : 0x828; // FLAG_SYS_POKEMON_GET
const USE_STRENGTH = 0x889, UNDERWATER = 50; // Emerald's FLAG_SYS_USE_STRENGTH; the map under Route 124
const FIRST_BADGE = EMERALD ? 0x867 : 0x820;
// at: where the player stands and looks; strip: the first of five tiles of sand in a row, where the partner walks (pret map data)
const PLACES = EMERALD
  ? [{ name: '(1) Surf', group: 0, map: 1, at: [6, 57], face: 'DOWN', strip: [8, 58] }, { name: '(3) Strength', group: 26, map: 1, at: [25, 11], face: 'UP', strip: [19, 8], object: [25, 10], move: STRENGTH, ready: boulderScript, worked: async (e) => Boolean(await flag(e, USE_STRENGTH)) },
    { name: '(4) Dive', group: 0, map: 39, at: [65, 53], face: 'UP', strip: [68, 50], move: DIVE, away: true, worked: async (e) => (await pos(e))?.map === UNDERWATER },
    { name: '(2) Rock Smash', group: 26, map: 1, at: [25, 11], face: 'UP', strip: [19, 8], object: [25, 10] }]
  : [{ name: '(1) Surf', group: 3, map: 5, at: [8, 7], face: 'LEFT', strip: [8, 8] }, { name: '(2) Cut', group: 3, map: 5, at: [19, 25], face: 'UP', strip: [19, 22], object: [19, 24] }];
const STRIP = 5;

const DIR = { DOWN: 1, UP: 2, LEFT: 3, RIGHT: 4 };
const facing = async (e) => Number(await e.lua('local c = coop.client; return c.save:object(c.save:player_object_id()).dir'));
const status = (e) => e.r8(A.sGlobalScriptContextStatus);
const free = async (e) => (await inOverworld(e)) && (await freeNow(e));
async function put(d, e, p, [x, y]) {
  await benchWarp(e, p.group, p.map, x, y);
  const f = await d.until(async () => { const q = await pos(e); return q?.group === p.group && q.map === p.map && (await free(e)); }, { max: 900 });
  await d.step(60);
  return f >= 0;
}
// what a wrong slot could hurt: every pocket of the bag, the Pokemon in the PC and the own party
async function belongings(e) {
  const out = {};
  const key = (await e.r32((await e.r32(sym('gSaveBlock2Ptr'))) + K.SB2_KEY)) & 0xffff; // a menu renews it: the quantities are compared without it
  for (const k of POCKET_ORDER) {
    const b = await e.rr(await bagAt(e, k), bagSlots(k) * 4);
    for (let i = 2; i < b.length; i += 4) b.writeUInt16LE(b.readUInt16LE(i) ^ key, i);
    out[k] = b.toString('hex');
  }
  out.pc = (await e.rr(await e.r32(sym('gPokemonStoragePtr')), 14 * 30 * 80 + 4)).toString('hex');
  out.party = (await e.rr(sym('gPlayerParty'), 200)).toString('hex');
  return out;
}
// the only object the player can reach gets the script of a boulder (Fiery Path's, map 24.14, read in the ROM through its header)
const TEMPLATES = 0xC70, TEMPLATE = 0x18, SCRIPT = 0x10;
async function boulderScript(e, p) {
  const header = await e.r32((await e.r32(sym('gMapGroups') + 24 * 4)) + 14 * 4);
  const objects = await e.r32((await e.r32(header + 4)) + 4);
  const script = await e.r32(objects + TEMPLATE + SCRIPT); // its second object
  const at = (await e.r32(sym('gSaveBlock1Ptr'))) + TEMPLATES;
  for (let i = 0; i < 64; i++) {
    const b = await e.rr(at + i * TEMPLATE, 8);
    if (b.readInt16LE(4) === p.object[0] && b.readInt16LE(6) === p.object[1]) { await e.w32(at + i * TEMPLATE + SCRIPT, script); return true; }
  }
  return false;
}
// is there an object of the map's own at the tile
async function objectAt(e, [x, y]) {
  const b = await e.rr(sym('gObjectEvents'), 16 * OBJ_BYTES);
  for (let i = 0; i < 16; i++) if ((b[i * OBJ_BYTES] & 1) && b[i * OBJ_BYTES + 8] < 0xf0 && b.readInt16LE(i * OBJ_BYTES + 0x10) === x + 7 && b.readInt16LE(i * OBJ_BYTES + 0x12) === y + 7) return true;
  return false;
}
const ghostAt = (e) => e.lua('local c = coop.client; local o = c.obj_id and c.save:object(c.obj_id); return o and o.active and (o.x .. "," .. o.y) or "none"');

// both on the map, the partner on its strip and the player facing its side; true when they are
async function place(d, p) {
  const { A: a, B: b } = d;
  const ok = (await put(d, b, p, p.strip)) && (await put(d, a, p, p.at));
  let faces = false;
  const turns = (on) => a.lua(`coop.client:set_rule("own_walk_at_once", ${!on}); return "ok"`); // open water ahead: the key has to turn, not step
  await turns(true); await d.step(20);
  for (let i = 0; i < 10 && !faces; i++) { // the first key right after a warp may be lost
    await a.keys(KEY[p.face]); await d.step(12); await a.keys(0); await d.step(30);
    faces = (await facing(a)) === DIR[p.face];
  }
  await turns(false); await d.step(20);
  return ok && faces;
}
// the partner, to and fro on its strip: turn() before each few frames; it also turns when somebody of the map's stands in its way
function walker(b, p) {
  let key = KEY.RIGHT, last = null, still = 0;
  const w = { steps: 0, async turn() {
    const q = await pos(b);
    if (last !== null && q.x !== last) w.steps++;
    still = q.x === last ? still + 1 : 0;
    if (still > 12) { still = 0; key = key === KEY.RIGHT ? KEY.LEFT : KEY.RIGHT; }
    last = q.x;
    if (q.x >= p.strip[0] + STRIP - 1) key = KEY.LEFT; else if (q.x <= p.strip[0]) key = KEY.RIGHT;
    await b.keys(key);
  } };
  return w;
}
const posing = async (e) => (await e.r8(A.gPlayerAvatar + PREVENT_STEP)) !== 0;
const kept = (before, after) => Object.keys(before).filter((k) => before[k] !== after[k]);
const list = (wrong) => [...wrong].map(([v, n]) => `${v} in ${n} frames`).join(', ');

async function fromMenu(t, d, p) {
  const { A: a, B: b } = d, name = `(0) ${RR ? 'Teleport' : 'Sweet Scent'} from the menu`;
  t.check(`${name}: both are in place`, await place(d, p), `A ${posStr(await pos(a))}, B ${posStr(await pos(b))}`);
  const before = await belongings(a), w = walker(b, p), wrong = new Map();
  const wait = async (n) => { for (let i = 0; i < n; i += 4) { await w.turn(); await d.step(4); } };
  const press = async (key, n) => { await a.keys(key); await wait(4); await a.keys(0); await wait(n); };
  await wait(80);
  // the party is the first line; the second Pokemon; its last move is above "switch", "item" and "cancel" (Radical Red has one line more)
  await press(KEY.START, 40);
  if (RR) for (let i = 0; i < 2; i++) await press(KEY.UP, 12); // its bench state left the cursor two lines below
  await press(KEY.A, 120); await press(KEY.RIGHT, 12); await press(KEY.A, 24);
  for (let i = 0; i < (RR ? 5 : 4); i++) await press(KEY.UP, 12);
  await a.keys(KEY.A); await wait(4); await a.keys(0);
  if (RR) { await wait(90); await a.keys(KEY.A); await wait(4); await a.keys(0); } // it asks first: yes
  let used = false, frames = 0;
  for (; frames < 600 && !used; frames++) { if (frames % 4 === 0) await w.turn(); await d.step(1); used = await posing(a); }
  w.steps = 0;
  for (let i = 0; i < 400 && (await posing(a)); i++) { // the pose and the Pokemon crossing the screen
    if (i % 4 === 0) await w.turn();
    const slot = await a.r32(A.gFieldEffectArguments);
    if (slot !== SLOT) wrong.set(slot, (wrong.get(slot) ?? 0) + 1);
    await d.step(1);
  }
  t.check(`${name}: the partner walked while the player posed`, used && w.steps >= (RR ? 2 : 3), `used ${used} after ${frames}, ${w.steps} steps`);
  t.check(`${name}: the noted slot is the Pokemon's in every frame`, wrong.size === 0, list(wrong));
  const done = await d.until(async () => { if (!(await posing(a)) && (await free(a))) return true; await a.press(KEY.A, 4, 4); await w.turn(); await d.step(20); return false; }, { max: 900 });
  await b.keys(0); await d.step(60);
  const changed = kept(before, await belongings(a));
  t.check(`${name}: the bag, the PC and the party are as they were, and the player is free`, changed.length === 0 && done >= 0, `${changed.join(', ')} free ${done}`);
}

async function part(t, d, p) {
  const { A: a, B: b } = d;
  if (p.move) await user(a, p.move);
  const ok = (await place(d, p)) && (!p.ready || (await p.ready(a, p)));
  t.check(`${p.name}: both are in place`, ok && (!p.object || (await objectAt(a, p.object))), `A ${posStr(await pos(a))}, B ${posStr(await pos(b))}`);
  const before = await belongings(a), w = walker(b, p);
  for (let i = 0; i < 40; i++) { await w.turn(); await d.step(2); }
  await a.keys(KEY.A); await d.step(4); await a.keys(0);
  const asked = await d.until(async () => (await status(a)) !== STATUS_NONE, { max: 60 });
  // five seconds at the question, then yes; the slot is read in every frame until the game uses it
  const wrong = new Map();
  w.steps = 0;
  let used = false, frames = 0;
  const over = async () => (RR && p.object ? !(await objectAt(a, p.object)) : (await posing(a)) || (!p.away && ((await a.r8(A.gPlayerAvatar)) & SURFING) !== 0));
  for (; frames < 1500 && !used; frames++) {
    if (frames % 8 === 0) await w.turn();
    if (frames >= 300) await a.keys(frames % 40 < 4 ? KEY.A : 0);
    else if (p.object && frames >= 100 && frames < 104) await a.keys(KEY.A); // the text before the question of a tree or a rock
    else await a.keys(0);
    await d.step(1);
    used = await over();
    const slot = await a.r32(A.gFieldEffectArguments);
    if (!used && !RR && slot !== SLOT) wrong.set(slot, (wrong.get(slot) ?? 0) + 1);
  }
  await a.keys(0);
  if (RR) t.check(`${p.name}: the move was used`, used, `after ${frames}`);
  else {
    t.check(`${p.name}: the partner walked while the game asked, and the move was used`, asked >= 0 && used && w.steps >= 10, `asked ${asked}, used ${used} after ${frames}, ${w.steps} steps`);
    t.check(`${p.name}: the noted slot is the Pokemon's in every frame`, wrong.size === 0, list(wrong));
  }
  for (let i = 0; i < 60; i++) { await w.turn(); await d.step(8); }
  await b.keys(0);
  const done = await d.until(async () => {
    if ((await free(a)) && (await free(b))) return true;
    if (p.ready) await a.press(KEY.A, 4, 4); // Strength ends with a text of its own
    return false;
  }, { max: 900 });
  await d.step(60);
  const changed = kept(before, await belongings(a));
  t.check(`${p.name}: the bag, the PC and the party are as they were`, changed.length === 0, changed.join(', '));
  const worked = p.worked ? await p.worked(a) : p.object ? !(await objectAt(a, p.object)) : ((await a.r8(A.gPlayerAvatar)) & SURFING) !== 0;
  t.check(`${p.name}: the move did its work and both are free`, worked && done >= 0, `worked ${worked}, free ${done}; A ${posStr(await pos(a))}`);
  if (p.away) return;
  const x0 = (await pos(b)).x;
  for (const key of x0 > p.strip[0] + 1 ? [KEY.LEFT, KEY.RIGHT] : [KEY.RIGHT, KEY.LEFT]) { // somebody of the map's may stand on one side
    if ((await pos(b)).x === x0) { await b.keys(key); await d.step(40); await b.keys(0); await d.step(60); }
  }
  const q = await pos(b), g = await ghostAt(a);
  t.check(`${p.name}: the partner still walks and its ghost stands where it is`, q.x !== x0 && g === `${q.x},${q.y}`, `B ${posStr(q)}, ghost ${g}`);
}

// the second Pokemon, which knows the moves
const user = (e, last = RR ? TELEPORT : SWEET_SCENT) => givePokemon(e, { species: SPECIES.MUDKIP, slot: SLOT, count: 2, moves: [[CUT, 30], [SURF, 15], [ROCK_SMASH, 15], [last, 20]] });

export default async function (t, states) {
  const d = await Duo.start({ stateA: states.littleroot, stateB: states.littleroot });
  try {
    await d.connect();
    await install(d.A, d.B);
    for (const e of d.all) {
      for (let i = 0; i < 8; i++) await setFlag(e, FIRST_BADGE + i);
      await setFlag(e, PARTY_IN_MENU);
      for (const n of HMS) await giveItem(e, K.ITEM_HM01 + n, 1, 'tms');
      await givePokemon(e, { species: SPECIES.TREECKO, count: 2 });
      await user(e);
    }
    await d.step(60);
    await fromMenu(t, d, PLACES[0]);
    for (const p of PLACES) await part(t, d, p);
  } finally { await d.close(); }
}
