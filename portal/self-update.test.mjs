// SPDX-License-Identifier: GPL-3.0-or-later

// The update of this fork's downloads (portal/project/self_update.gd): which release is taken, the swap of the files and the way back when it
// fails. portal/project/tests/check_self_update.gd runs headless in Godot (no ROM) against releases made and served here.
import test from 'node:test';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { createHash } from 'node:crypto';
import { spawn, execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { findGodot, scratchEnv, freePort } from '../harness/lib/platform.mjs';

const PROJECT = join(dirname(fileURLToPath(import.meta.url)), 'project');
const GODOT = findGodot();
const skip = process.platform !== 'linux' ? 'the archives are made with GNU tar and python3' : existsSync(GODOT) ? false : 'no Godot';

test('the update of a download of this fork (check_self_update.gd)', { skip, timeout: 120000 }, async () => {
  const dir = mkdtempSync(join(tmpdir(), 'self-update-'));
  const { env, cleanup } = scratchEnv('self-update');
  const top = (name, files) => {
    const at = join(dir, name, 'TetherwalkOnline');
    for (const [f, text] of Object.entries(files)) { mkdirSync(dirname(join(at, f)), { recursive: true }); writeFileSync(join(at, f), text, { mode: 0o755 }); }
    return at;
  };
  const tar = (name, ...more) => { const f = join(dir, `${name}.tar.gz`); execFileSync('tar', ['-C', join(dir, name), ...more, '-czf', f, 'TetherwalkOnline']); return f; };
  const two = { 'Tetherwalk.x86_64': 'program 2', 'lua/coop_main.lua': 'lua 2', 'new.txt': 'new' };
  top('good', two);
  const good = tar('good');
  const zip = join(dir, 'good.zip');
  execFileSync('python3', ['-c', 'import shutil,sys; shutil.make_archive(sys.argv[1][:-4], "zip", sys.argv[2], "TetherwalkOnline")', zip, join(dir, 'good')]);
  symlinkSync('/etc/passwd', join(top('link', two), 'a-link'));
  top('outside', two);
  top('folder', { 'Tetherwalk.x86_64': 'program 2', 'arquivos/lua/coop_main.lua': 'lua 2', 'arquivos/licenses/a.txt': '2', 'arquivos/LICENSE': '2' });
  top('noprogram', { 'readme.txt': 'x' });
  const cut = join(dir, 'cut.tar.gz');
  writeFileSync(cut, readFileSync(good).subarray(0, 120));
  const files = { good, zip, folder: tar('folder'), cut, link: tar('link'), noprogram: tar('noprogram'), outside: tar('outside', '-P', '--transform', 's,new.txt,../../out.txt,') };
  let base = '';
  const server = createServer((req, res) => {
    const u = req.url.split('?')[0];
    if (u === '/repos/owner/repo/releases') {
      const name = 'TetherwalkOnline-v0.5.0-linux-x64.tar.gz';
      const body = readFileSync(good);
      const asset = { name, size: body.length, digest: `sha256:${createHash('sha256').update(body).digest('hex')}`, browser_download_url: `${base}/owner/repo/releases/download/v0.5.0-online/${name}` };
      res.end(JSON.stringify([{ tag_name: 'v0.5.0-online', name: 'v0.5.0', body: 'Faster.\n\n---\n\nmore', draft: false, prerelease: false, assets: [asset] }]));
    } else if (u.startsWith('/owner/repo/releases/download/')) res.end(readFileSync(good));
    else { res.writeHead(404); res.end(); }
  });
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  base = `http://127.0.0.1:${server.address().port}`;
  try {
    const args = Object.entries({ ...files, dir: join(dir, 'installed'), base, closed: `http://127.0.0.1:${freePort()}` }).map(([k, v]) => `--${k}=${v}`);
    const out = await new Promise((done) => { // not spawnSync: the server above answers meanwhile
      const p = spawn(GODOT, ['--headless', '--path', PROJECT, '--script', 'res://tests/check_self_update.gd', '--', ...args], { env });
      let text = '';
      for (const s of [p.stdout, p.stderr]) s.on('data', (d) => { text += d; });
      const timer = setTimeout(() => p.kill(), 100000);
      p.on('close', () => { clearTimeout(timer); done(text); });
    });
    const lines = out.split('\n').filter((l) => l.startsWith('SELF '));
    assert.deepEqual(lines.filter((l) => l.includes('=FAIL')), [], out.slice(-3000));
    assert.ok(!/SCRIPT ERROR|Parse Error/.test(out), out.slice(-3000));
    assert.ok(out.includes('SELF done failed=0') && lines.length > 35, out.slice(-3000));
  } finally { server.close(); cleanup(); rmSync(dir, { recursive: true, force: true }); }
});
