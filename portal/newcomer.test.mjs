// SPDX-License-Identifier: GPL-3.0-or-later

// A new player joins somebody who is well into the story, two apps with a real ROM and the 12-character code
// (project/tests/check_newcomer.gd). The mailbox and the STUN servers are stand-ins on 127.0.0.1. Skips without Godot, a BPEE dump or the bench's states.
import test from 'node:test';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { inflateSync } from 'node:zlib';
import { join, resolve, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { findGodot, scratchEnv, ownPorts } from '../harness/lib/platform.mjs';
import { findRom, readRoms } from '../tools/story-lib.mjs';
import { mailbox, stun } from './far-stand-ins.mjs';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const GODOT = findGodot();
const rom = existsSync(GODOT) ? process.env.COOP_ROM || findRom(readRoms().find((r) => r.id === 'bpee')) : null;

const STATES = { host: join(ROOT, '.local', 'states', 'slateport.ss0'), guest: join(ROOT, '.local', 'states', 'intro.ss0') }; // harness/lib/boot.mjs
// The bench's savestate is a PNG with the state in a chunk of its own; the app's core takes the state alone
function bare(path) {
  const b = readFileSync(path);
  for (let i = 8; i < b.length; i += b.readUInt32BE(i) + 12) {
    if (b.toString('latin1', i + 4, i + 8) === 'gbAs') return inflateSync(b.subarray(i + 8, i + 8 + b.readUInt32BE(i)));
  }
  throw new Error(`no state in ${path}`);
}
const states = Object.values(STATES).every((f) => existsSync(f));

test('a new player is asked for a starter and gets it, by a code (check_newcomer.gd)', { skip: !existsSync(GODOT) ? 'no Godot' : (!rom && 'no BPEE dump') || (!states && 'no bench states'), timeout: 300000 }, async () => {
  const box = await mailbox(); const s1 = await stun(); const s2 = await stun();
  const homes = ['host', 'guest'].map((role) => ({ role, scratch: scratchEnv(`newcomer-${role}`) }));
  const ctl = join(dirname(homes[0].scratch.env.COOP_PORTAL_CFG), 'ctl');
  mkdirSync(ctl, { recursive: true });
  for (const [role, path] of Object.entries(STATES)) writeFileSync(join(ctl, `${role}.state`), bare(path));
  try {
    const runs = await Promise.all(homes.map(({ role, scratch }) => new Promise((done) => {
      const env = { ...scratch.env, ...ownPorts(), COOP_PORTAL_ROMS: join(dirname(scratch.env.COOP_PORTAL_CFG), 'roms'), COOP_PORTAL_LANG: 'en', COOP_FAR_MAILBOX: box.url, COOP_FAR_STUN: `${s1.at},${s2.at}`, COOP_FAR_UPNP: '0' };
      mkdirSync(env.COOP_PORTAL_ROMS, { recursive: true });
      const p = spawn(GODOT, ['--headless', '--path', join(ROOT, 'portal', 'project'), '--script', 'res://tests/check_newcomer.gd', '--', `--role=${role}`, `--rom=${rom}`, `--ctl=${ctl}`, `--state=${join(ctl, `${role}.state`)}`], { env, windowsHide: true });
      let text = '';
      p.stdout.on('data', (d) => { text += d; if (process.env.FAR_SHOW) process.stdout.write(d); }); p.stderr.on('data', (d) => { text += d; });
      const timer = setTimeout(() => p.kill('SIGKILL'), 280000);
      p.on('close', (status) => { clearTimeout(timer); done({ role, status, text }); });
    })));
    for (const r of runs) {
      const lines = r.text.split('\n').filter((l) => l.startsWith('FARPLAY '));
      assert.ok(!/SCRIPT ERROR|Parse Error/.test(r.text), `${r.role}: ${r.text.slice(-3000)}`);
      assert.deepEqual(lines.filter((l) => /=FAIL/.test(l)), [], lines.join('\n'));
      assert.ok(lines.includes(`FARPLAY ${r.role} done failed=0`) && r.status === 0, lines.join('\n') + r.text.slice(-1500));
    }
  } finally { box.close(); s1.close(); s2.close(); homes.forEach((h) => h.scratch.cleanup()); }
});
