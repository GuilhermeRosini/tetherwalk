// SPDX-License-Identifier: GPL-3.0-or-later

// The start menu (portal/project/start_menu.gd): its pages, the way back, the three games and the language button.
// portal/project/tests/check_start_menu.gd runs in Godot (no ROM, no emulation, no window). Skips without Godot.
import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { existsSync } from 'node:fs';
import { join, resolve, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { findGodot, scratchEnv } from '../harness/lib/platform.mjs';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const PROJECT = join(ROOT, 'portal', 'project');
const GODOT = findGodot();
const scratch = scratchEnv("start-menu");
test.after(() => scratch.cleanup());
const skip = existsSync(GODOT) ? false : 'no Godot';

test('the start menu: its pages, the way back, the games and the language (check_start_menu.gd)', { skip, timeout: 120000 }, () => {
  const r = spawnSync(GODOT, ['--headless', '--path', PROJECT, '--script', 'res://tests/check_start_menu.gd'], { encoding: 'utf8', timeout: 100000, windowsHide: true, env: { ...scratch.env, COOP_FAR_MAILBOX: 'http://127.0.0.1:9', COOP_FAR_STUN: 'off', COOP_FAR_UPNP: '0' } });
  const text = `${r.stdout}\n${r.stderr}`;
  const lines = text.split('\n').filter((l) => /^(PASS|FAIL) /.test(l));
  assert.ok(!/SCRIPT ERROR|Parse Error/.test(text), text.slice(-2500));
  assert.ok(lines.length > 15, `too few checks ran (${lines.length}):\n${text.slice(-1500)}`);
  assert.deepEqual(lines.filter((l) => l.startsWith('FAIL')), [], text.slice(-2000));
  assert.equal(r.status, 0, text.slice(-1500));
  assert.ok(text.includes('START done failed=0'), text.slice(-500));
});
