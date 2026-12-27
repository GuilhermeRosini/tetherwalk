// SPDX-License-Identifier: GPL-3.0-or-later

// The macOS build from source: build.sh, the extension file and the stamp agree on the library's name, and a release does not ask
// for it. Static checks on the files, and the
// wrapper that keeps the tests out of the player's folder run with a stand-in for Godot; nothing is built.
import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { isolatedGodot } from '../harness/lib/platform.mjs';

const read = (f) => readFileSync(fileURLToPath(new URL(`./${f}`, import.meta.url)), 'utf8');

test('the extension file names the macOS libraries that the build writes', () => {
  const ext = read('project/mgba.gdextension');
  for (const arch of ['arm64', 'x86_64']) assert.ok(ext.includes(`macos.${arch} = "res://bin/libmgba_godot.macos.template_release.${arch}.dylib"`), arch);
  assert.match(read('build.sh'), /--macos\) TARGET=macos/);
  assert.match(read('build.sh'), /-DCMAKE_OSX_ARCHITECTURES=\$\(uname -m\)/); // godot-cpp names the file after it
  assert.ok(read('native-stamp.sh').includes('macos) echo "libmgba_godot.macos.template_release.$(uname -m).dylib"'));
});

test('a release does not ask for the macOS library', () => {
  assert.match(read('native-stamp.sh'), /for t in linux windows android; do/);
});

const WRAPPER = fileURLToPath(new URL('../harness/lib/godot-macos.sh', import.meta.url));
const tmp = mkdtempSync(join(tmpdir(), 'macos-'));
test.after(() => rmSync(tmp, { recursive: true, force: true }));
const fake = join(tmp, 'fake-godot');
writeFileSync(fake, '#!/bin/sh\necho "$HOME|$*"\n', { mode: 0o755 });

test('on a Mac Godot always goes through the wrapper, given as a path or as a command name', () => {
  assert.equal(isolatedGodot(fake, 'darwin', ''), WRAPPER);
  assert.equal(isolatedGodot('fake-godot', 'darwin', `/nowhere:${tmp}`), WRAPPER);
  assert.equal(isolatedGodot('fake-godot', 'darwin', '/nowhere'), 'fake-godot');
  assert.equal(isolatedGodot(fake, 'linux', ''), fake);
});

test('the wrapper moves the home into the private folder, by path and by command name', { skip: process.platform === 'win32' }, () => {
  const data = join(tmp, 'data');
  for (const GODOT of [fake, 'fake-godot']) {
    const r = spawnSync(WRAPPER, ['--headless', 'a b'], { encoding: 'utf8', env: { ...process.env, PATH: `${tmp}:${process.env.PATH}`, GODOT, XDG_DATA_HOME: data } });
    assert.equal(r.stdout.trim(), `${data}|--headless a b`, r.stderr);
  }
});

test('without sha256sum the build and the stamp use shasum', { skip: spawnSync('shasum', ['--version']).error && 'needs shasum' }, () => {
  const file = join(tmp, 'x');
  writeFileSync(file, 'abc');
  for (const script of ['build.sh', 'native-stamp.sh']) {
    const line = read(script).split('\n').find((l) => l.includes('shasum -a 256'));
    const run = (sum) => spawnSync('sh', ['-c', `command() { return 1; }\n${line}\necho "${sum}  ${file}" | sha256sum -c -`], { encoding: 'utf8' });
    assert.equal(run('ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad').status, 0, script);
    assert.notEqual(run('0'.repeat(64)).status, 0, script);
  }
});
