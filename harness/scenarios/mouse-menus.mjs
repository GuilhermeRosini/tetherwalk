// SPDX-License-Identifier: GPL-3.0-or-later

// The mouse in the game's own menus (lua/lib/mouse.lua), on the running game: pointing moves the cursor, a click takes the option, the
// right button goes back. Places are pixels of the game's 240x160.
import { Emu, KEY, LUA_MAIN, ROM } from '../lib/emu.mjs';
import { sym } from '../lib/addr.mjs';
import { state } from '../lib/boot.mjs';
import { givePokemon, giveItem, setFlag, walk, goTo, inOverworld } from '../lib/game.mjs';

export const title = 'the mouse: start menu, bag, party, battle, Yes/No and the title menu';
export const skip = () => (/emerald/i.test(ROM) ? null : 'the menus of this game are not known to the mouse yet');

export default async function (t, states) {
  const only = process.env.MOUSE_PART;
  const e = await Emu.start({ name: 'mouse', scripts: [LUA_MAIN] });
  const D = JSON.parse(await e.lua('return require("lib.json").encode(require("data.mouse").bpee)')); // the addresses the mouse itself reads
  const CB2 = D.main + 4, MENU = D.menu, PARTY_SLOT = D.party + 9, CONTROLLER = D.controllers, MAP = D.battle_map;
  const BAG = D.bag, PARTY = D.checks.party, TITLE = D.checks.title, ACTION = D.action, MOVE = D.move, LIST = D.list_task, PRINTER = sym('sTextPrinters'), BATTLE = D.battle;
  const mouse = async (what, x, y, wait = 60) => { await e.lua(`coop.mouse("${what}"${x === undefined ? '' : `, ${x}, ${y}`})`); await e.frames(wait); };
  const row = async () => {
    for (let i = 0; i < 16; i++) { const k = await e.rr(D.tasks + i * 40, 40); if (k[4] === 1 && k.readUInt32LE(0) === LIST) return k.readUInt16LE(32) + k.readUInt16LE(34); }
    return -1;
  };
  const fresh = async (mon) => {
    await e.load(states.route102); await e.frames(60);
    await givePokemon(e, mon); await givePokemon(e, { slot: 1, count: 2, species: 280 }); await givePokemon(e, { slot: 2, count: 3, species: 261 });
    await giveItem(e, 13, 5); await giveItem(e, 14, 3); await giveItem(e, 17, 2);
    for (const f of [0x860, 0x861, 0x862]) await setFlag(e, f);
  };
  const fight = async () => {
    await goTo(e, 21, 16, { maxSteps: 40 }); // Route 102's grass
    for (let i = 0; i < 80 && (await inOverworld(e)); i++) await walk(e, ['RIGHT', 'LEFT'][i % 2], 4);
    for (let n = 0; n < 60 && (await e.r32(CONTROLLER)) !== ACTION; n++) await e.press(KEY.B, 4, 26);
    await e.frames(20);
  };
  const field = async () => {
    await fresh({ level: 20, hp: 60, stat: 30, exp: 5000 });
    await e.press(KEY.START, 4, 40);
    // rows of 16 from y 17: POKéDEX, POKéMON, BAG, POKéNAV, name, SAVE, OPTION, EXIT
    const hand = () => e.logs.filter((l) => l.startsWith('@@coop-mouse')).at(-1) === '@@coop-mouse 1';
    await mouse('move', 60, 100, 20);
    t.check('the field is nothing to click: the arrow', !hand());
    await mouse('move', 200, 105, 90);
    t.check('an option is: the hand', hand());
    t.check('pointing moves the cursor of the start menu', (await e.r8(MENU + 2)) === 5, await e.r8(MENU + 2));
    await mouse('left', 200, 57, 200);
    t.check('a click opens the bag', (await e.r32(CB2)) === BAG);
    await mouse('move', 170, 56);
    t.check('pointing at the third item', (await row()) === 2, await row());
    await mouse('left', 170, 40, 90);
    t.check('a click on the second item opens its choices', (await row()) === 1 && (await e.r8(MENU + 5)) === 6);
    await mouse('move', 200, 145);
    t.check('the choices of an item are a grid', (await e.r8(MENU + 2)) === 3, await e.r8(MENU + 2));
    await mouse('move', 170, 24);
    t.check('the list behind them waits', (await row()) === 1, await row());
    await mouse('right', 0, 0);
    await mouse('left', 102, 14, 90);
    t.check('the arrow beside the pocket turns it', (await e.r8(D.checks.bag_state + 5)) === 1, (await e.rr(D.checks.bag_state, 12)).toString('hex'));
    await mouse('right', 0, 0, 200); await mouse('left', 200, 41, 200);
    t.check('the right button went back and a click opens the party', (await e.r32(CB2)) === PARTY);
    await mouse('move', 170, 44);
    t.check('pointing at the third Pokémon', (await e.r8(PARTY_SLOT)) === 2, await e.r8(PARTY_SLOT));
    await mouse('move', 40, 50);
    t.check('and back to the first', (await e.r8(PARTY_SLOT)) === 0, await e.r8(PARTY_SLOT));
    await mouse('left', 170, 20, 90);
    t.check('a click on the second opens its choices', (await e.r8(PARTY_SLOT)) === 1 && (await e.r8(MENU + 5)) === 8);
    await mouse('left', 190, 145, 60); await mouse('left', 210, 145, 200);
    t.check('two clicks on CANCEL leave the party', (await inOverworld(e)));
  };
  const wild = async () => {
    await fresh({ level: 20, hp: 60, stat: 30, exp: 5000, moves: [[10, 35], [45, 40], [33, 35], [71, 20]] });
    await fight();
    await mouse('move', 205, 145);
    t.check('pointing at RUN', (await e.r8(D.action_cursor)) === 3, await e.r8(D.action_cursor));
    await mouse('left', 150, 127);
    t.check('a click on FIGHT shows the moves', (await e.r32(CONTROLLER)) === MOVE);
    await mouse('move', 100, 145);
    t.check('pointing at the fourth move', (await e.r8(D.move_cursor)) === 3, await e.r8(D.move_cursor));
    await mouse('right', 0, 0); await mouse('left', 205, 127, 260);
    t.check('the right button goes back and BAG opens', (await e.r32(CB2)) === BAG);
  };
  const learn = async () => { // one point from level 6, where it learns a fifth move: the battle asks Yes or No
    await fresh({ level: 5, hp: 90, stat: 200, exp: 178, moves: [[10, 35], [45, 40], [33, 35], [43, 30]] });
    await fight();
    const arrow = async (i) => ((await e.r16(MAP + ((9 + i * 2) * 32 + 25) * 2)) & 0x3ff) === 1;
    let seen = false;
    for (let i = 0; i < 400 && !(seen = await arrow(0)); i++) {
      const f = await e.r32(CONTROLLER);
      await (f === ACTION || f === MOVE || i % 6 === 5 ? e.press(KEY.A, 2, 6) : e.frames(8));
    }
    t.check('the battle asks Yes or No', seen);
    await e.frames(20); await mouse('move', 215, 98);
    t.check('pointing at No', await arrow(1));
    await mouse('move', 100, 40); await mouse('left', 100, 40);
    t.check('a click beside the question answers nothing', await arrow(1));
    await mouse('left', 215, 80, 200);
    t.check('a click on Yes shows the moves to forget', (await e.r32(CB2)) !== BATTLE, (await e.r32(CB2)).toString(16));
  };
  const titles = async () => {
    await fresh({});
    await e.press(KEY.START, 4, 40); await mouse('left', 200, 105, 90);
    for (let i = 0; i < 12; i++) await e.press(KEY.A, 4, 60);
    await e.reset();
    for (let i = 0; i < 40 && (await e.r32(CB2)) !== TITLE; i++) await e.press(KEY.START, 4, 30);
    await e.frames(90);
    const at = async () => { for (let i = 0; i < 16; i++) { const k = await e.rr(D.tasks + i * 40, 16); if (k[4] === 1 && k.readUInt32LE(0) === D.title_task) return k.readUInt16LE(10); } return -1; };
    await mouse('move', 100, 112); t.check('pointing at OPTION', (await at()) === 2, await at());
    await mouse('move', 100, 80); t.check('pointing at NEW GAME', (await at()) === 1, await at());
    await mouse('left', 100, 30, 200); t.check('a click on CONTINUE leaves the title menu', (await e.r32(CB2)) !== TITLE || (await at()) === -1);
  };
  // a message of the moving truck, 24 frames after a press in the middle of it: how far the text is, in three ways
  const talk = async () => {
    const far = async (down, up) => {
      await e.load(state('intro')); 
      for (let i = 0; i < 150 && (await e.r8(PRINTER + 0x1b)) === 0; i++) await e.press(i % 2 ? KEY.A : KEY.DOWN, 4, 12);
      await e.frames(6); // the game does not hear a press on the frame that draws a letter
      const from = await e.r32(PRINTER);
      await down(); await e.frames(24);
      const n = (await e.r32(PRINTER)) - from; // characters
      await up(); await e.frames(2);
      return n;
    };
    const none = async () => {};
    const key = await far(() => e.keys(KEY.A), () => e.keys(0));
    const held = await far(() => e.lua('coop.mouse("left", 60, 60)'), () => e.lua('coop.mouse("let")'));
    const click = await far(() => e.lua('coop.mouse("left", 60, 60) coop.mouse("let")'), none);
    const slow = await far(none, none);
    t.check('the left button held runs a message like the A key held', held > click && Math.abs(held - key) <= 3, `slow ${slow}, a click ${click}, held ${held}, the key ${key}`);
  };
  const parts = { talk, field, wild, learn, titles };
  try { for (const [n, f] of Object.entries(parts)) if (!only || only === n) await f(); } finally { await e.close(); }
}
