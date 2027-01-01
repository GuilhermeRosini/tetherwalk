// SPDX-License-Identifier: GPL-3.0-or-later

// The line between two homes (far_code.gd, far_mailbox.gd, far_link.gd): portal/project/tests/check_far.gd runs in Godot against a mailbox
// and two STUN servers of this file, all on 127.0.0.1. Skips without Godot.
import test from 'node:test';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { existsSync } from 'node:fs';
import { join, resolve, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { findGodot, scratchEnv } from '../harness/lib/platform.mjs';
import { mailbox, stun } from './far-stand-ins.mjs';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const GODOT = findGodot();
const scratch = scratchEnv('far');
test.after(() => scratch.cleanup());
const skip = existsSync(GODOT) ? false : 'no Godot';

test('two homes meet by a code and carry a game (check_far.gd)', { skip, timeout: 150000 }, async () => {
  const box = await mailbox(); const s1 = await stun(); const s2 = await stun();
  try {
    const env = { ...scratch.env, COOP_FAR_MAILBOX: box.url, COOP_FAR_STUN: `${s1.at},${s2.at}`, COOP_FAR_UPNP: '0' };
    const p = spawn(GODOT, ['--headless', '--path', join(ROOT, 'portal', 'project'), '--script', 'res://tests/check_far.gd'], { env, windowsHide: true });
    let text = '';
    p.stdout.on('data', (d) => { text += d; }); p.stderr.on('data', (d) => { text += d; });
    const timer = setTimeout(() => p.kill(), 120000);
    const code = await new Promise((r) => p.on('close', r));
    clearTimeout(timer);
    if (process.env.FAR_SHOW) console.log(text);
    assert.ok(!/SCRIPT ERROR|Parse Error/.test(text), text.slice(-3000));
    assert.deepEqual(text.split('\n').filter((l) => /^FAR .*=FAIL/.test(l)), [], text.slice(-3000));
    assert.ok(text.includes('FAR done failed=0') && code === 0, text.slice(-1500));
    const notes = [...box.topics.values()].flatMap((t) => t.notes.map((n) => n.message)).join('\n');
    assert.ok(notes.length > 100 && !/192\.168|127\.0|Ana|Bruno/.test(notes + Buffer.from(notes, 'base64').toString('latin1')), 'the mailbox can read a note');
  } finally { box.close(); s1.close(); s2.close(); }
});
