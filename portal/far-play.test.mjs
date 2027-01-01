// SPDX-License-Identifier: GPL-3.0-or-later

// Two apps, each with its own saves, play together by the 12-character code alone, from the start menu's buttons
// (project/tests/check_far_play.gd) on a real ROM. The mailbox and the STUN servers are stand-ins on 127.0.0.1. Skips without Godot or a BPEE dump.
import test from 'node:test';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { existsSync, mkdirSync } from 'node:fs';
import { join, resolve, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { findGodot, scratchEnv, ownPorts } from '../harness/lib/platform.mjs';
import { findRom, readRoms } from '../tools/story-lib.mjs';
import { mailbox, stun } from './far-stand-ins.mjs';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const GODOT = findGodot();
const rom = existsSync(GODOT) ? process.env.COOP_ROM || findRom(readRoms().find((r) => r.id === 'bpee')) : null;

test('two apps meet by a code, play, lose the line and get it back (check_far_play.gd)', { skip: !existsSync(GODOT) ? 'no Godot' : !rom && 'no BPEE dump', timeout: 400000 }, async () => {
  const box = await mailbox(); const s1 = await stun(); const s2 = await stun();
  const homes = ['host', 'guest'].map((role) => ({ role, scratch: scratchEnv(`far-${role}`) }));
  const ctl = join(dirname(homes[0].scratch.env.COOP_PORTAL_CFG), 'ctl');
  mkdirSync(ctl, { recursive: true });
  try {
    const runs = await Promise.all(homes.map(({ role, scratch }) => new Promise((done) => {
      const env = { ...scratch.env, ...ownPorts(), COOP_PORTAL_ROMS: join(dirname(scratch.env.COOP_PORTAL_CFG), 'roms'), COOP_PORTAL_LANG: 'en', COOP_FAR_MAILBOX: box.url, COOP_FAR_STUN: `${s1.at},${s2.at}`, COOP_FAR_UPNP: '0' };
      mkdirSync(env.COOP_PORTAL_ROMS, { recursive: true });
      const p = spawn(GODOT, ['--headless', '--path', join(ROOT, 'portal', 'project'), '--script', 'res://tests/check_far_play.gd', '--', `--role=${role}`, `--rom=${rom}`, `--ctl=${ctl}`], { env, windowsHide: true });
      let text = '';
      p.stdout.on('data', (d) => { text += d; if (process.env.FAR_SHOW) process.stdout.write(d); }); p.stderr.on('data', (d) => { text += d; });
      const timer = setTimeout(() => p.kill('SIGKILL'), 380000);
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
