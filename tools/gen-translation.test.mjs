// SPDX-License-Identifier: GPL-3.0-or-later

// The translation's line breaks, presses and codes (tools/gen-translation.mjs), without a ROM.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { encode, facts, packedEnd, paginate, readSource, wrap } from './gen-translation.mjs';

const width = (s) => s.replace(/\\[pl]|\|/g, '').length * 6;

test('a text becomes the game\'s characters and codes', () => {
  assert.deepEqual(encode('Ação|{V01}\\p'), [0xbb, 0x19, 0x1d, 0xe3, 0xfe, 0xfd, 0x01, 0xfb]);
  assert.throws(() => encode('€'), /no character/);
  assert.deepEqual(facts(encode('{C0104}a|b\\pc{V02}')), { codes: ['C0104', 'V02'], presses: 1, lines: 2 });
});

test('a story text keeps the number of presses of the game\'s', () => {
  const words = 'Uma frase curta. Outra frase um pouco maior, com vírgula. E a terceira frase, que fecha o texto todo aqui.';
  for (const presses of [2, 3]) assert.equal(facts(encode(paginate(words, presses, width))).presses, presses, String(presses));
  assert.equal(facts(encode(paginate('Um.\\pDois.\\pTrês.', 1, width))).presses, 1, 'short pages are joined');
  assert.equal(paginate(`${words} ${words}`, 0, width), null, 'too long for one box');
  assert.ok(wrap(words, width).every((l) => width(l) <= 208));
  assert.ok(wrap(words, width, 184).every((l) => width(l) <= 184), 'a phone call has a narrower box');
  assert.equal(facts(encode(paginate(words, 3, width, 184))).presses, 3);
});

test('a packed picture is told from other data, so that no address is looked for inside it', () => {
  // 32 bytes: 8 as they are, then 24 copied from 8 before
  const picture = Buffer.from([0x10, 32, 0, 0, 0x00, 1, 2, 3, 4, 5, 6, 7, 8, 0xc0, 0x90, 0x07, 0x90, 0x07, 0xff, 0xff, 0xff, 0xff]);
  assert.equal(packedEnd(picture, 0), 18);
  const text = Buffer.from(picture);
  text[0] = 0x11;
  assert.equal(packedEnd(text, 0), 0, 'another header');
  const far = Buffer.from(picture);
  far[15] = 0x20;
  assert.equal(packedEnd(far, 0), 0, 'a copy from before the beginning');
});

test('every line of the sources is readable and no place comes twice', () => {
  const dir = join(dirname(fileURLToPath(import.meta.url)), 'translations', 'emerald-pt');
  const seen = new Set();
  for (const f of readdirSync(dir)) {
    for (const r of readSource(f, readFileSync(join(dir, f), 'utf8'))) {
      assert.ok(!seen.has(r.at), `${r.where}: twice`);
      seen.add(r.at);
      if (!r.text.startsWith('=')) encode(r.text);
    }
  }
  assert.ok(seen.size > 900);
});
