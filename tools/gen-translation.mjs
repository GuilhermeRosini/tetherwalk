#!/usr/bin/env node
// SPDX-License-Identifier: GPL-3.0-or-later

// Writes lua/data/translation.lua: the game's own texts in Brazilian Portuguese, for lib/translation.lua to put in the ROM's copy in
// memory. The source is tools/translations/emerald-pt/*.txt: one text per line, `<its place in the ROM, hex>|<the Portuguese>`, never the
// game's English. The ROM is only read, to find who points at each text and to check the translation against it.
//
//   node tools/gen-translation.mjs [--check] <rom>
//
// In a source line: `|` breaks the line, `\p` opens a new box, `\l` scrolls one line, `{..}` are the game's own codes ({V01} the player's
// name, {C0104} a colour...), `=<place>` takes another line's text. In story.txt the lines are broken here, to the width of the message
// box, and each text keeps the English one's number of presses: in co-op the two games go through a shared box press by press, and the
// partner may play in English.
import { readFileSync, readdirSync } from 'node:fs';
import { crc32 } from 'node:zlib';
import { join } from 'node:path';
import { writer, root } from './games/index.mjs';

const ROM = 0x08000000;
const CRC = 0x1f1c08fb; // Pokémon Emerald (USA, Europe)
const SOURCE = 'tools/translations/emerald-pt';
const OUT = 'lua/data/translation.lua';
const BASE = 0xe60000; // the unused end of the ROM, after the mod's own code and tables (data/stub.lua) ...
const LIMIT = 0xfd0000; // ... and before the siblings' pages (lib/sibtext.lua)
const DATA_END = 0x680000; // graphics and sound after this: four bytes that look like a pointer there are not one
const GIFTS = 0x670000; // the scripts of the gift cards run from a copy in RAM: their vmessage (0xbd) counts from there, never turned
const SCRIPTS = [0x1d0000, 0x2d0000];
const WIDTHS = 0x6542e4; // the normal font's glyph widths
const FONTS = [0x62bae4, 0x633ce4, 0x63bee4, 0x6440e4, 0x64c2e4];
const LETTERS = [['ã', 'a', 'ñ', 6], ['õ', 'o', 'ñ', 6], ['Ã', 'A', 'Ñ', 3], ['Õ', 'O', 'Ñ', 3]];
const BOX = 208; // pixels of a line of the message box
const PHONE = 184; // and of a POKéNAV call's, which has the phone beside it: the files named story-phone, and what the scripts call with pokenavcall
const DEX = 224; // and of a POKéDEX entry: the files named desc-dex
// What BIRCH asks before the adventure stays in its box until the next line, and the game then wipes only this much of it
// (NewGameBirchSpeech_ClearWindow: 27 columns of 6 pixels): a longer line leaves its end behind
const BIRCH = { box: 162, at: new Set([0x2c8bd0, 0x2c8bdd, 0x2c8bff, 0x2c8c1c]) };
const VAR = { V00: 60, V01: 42, V02: 60, V03: 60, V04: 60, V05: 0, V06: 42 }; // the widest usual value of a name

// The game's characters; ã õ Ã Õ are on four it never prints (lib/translation.lua draws them)
const CHARS = { ' ': 0, À: 1, Á: 2, Â: 3, Ç: 4, È: 5, É: 6, Ê: 7, Ã: 8, Ì: 9, Ó: 0x0e, Ô: 0x0f, Õ: 0x10, Ú: 0x12, Ñ: 0x14, à: 0x16, á: 0x17, ç: 0x19, è: 0x1a,
  é: 0x1b, ê: 0x1c, ã: 0x1d, ó: 0x23, ô: 0x24, õ: 0x25, ú: 0x27, ñ: 0x29, º: 0x2a, ª: 0x2b, '&': 0x2d, '+': 0x2e, '=': 0x35, ';': 0x36, Í: 0x5a, '%': 0x5b,
  '(': 0x5c, ')': 0x5d, â: 0x68, í: 0x6f, '!': 0xab, '?': 0xac, '.': 0xad, '-': 0xae, '…': 0xb0, '“': 0xb1, '”': 0xb2, '‘': 0xb3, "'": 0xb4, '♂': 0xb5,
  '♀': 0xb6, '¥': 0xb7, ',': 0xb8, '×': 0xb9, '/': 0xba, ':': 0xf0 };
for (let i = 0; i < 10; i++) CHARS[String(i)] = 0xa1 + i;
for (let i = 0; i < 26; i++) { CHARS[String.fromCharCode(65 + i)] = 0xbb + i; CHARS[String.fromCharCode(97 + i)] = 0xd5 + i; }
const ARGS = { 1: 1, 2: 1, 3: 1, 4: 3, 5: 1, 6: 1, 8: 1, 0xb: 2, 0xc: 1, 0xd: 1, 0xe: 1, 0x10: 2, 0x11: 1, 0x12: 1, 0x13: 1, 0x14: 1 };
const TOKEN = /\{([^}]*)\}|\\([pl])|\||./gsu;

// A source text as bytes, without the end mark
export function encode(text) {
  const out = [];
  for (const [whole, code, press] of text.matchAll(TOKEN)) {
    if (press) out.push(press === 'p' ? 0xfb : 0xfa);
    else if (code !== undefined) {
      const kind = { V: [0xfd], C: [0xfc], D: [0xf7], K: [] }[code[0]];
      if (!kind || !/^([0-9A-Fa-f]{2})+$/.test(code.slice(1))) throw new Error(`unknown code ${whole}`);
      out.push(...kind, ...Buffer.from(code.slice(1), 'hex'));
    } else if (whole === '|') out.push(0xfe);
    else if (CHARS[whole] === undefined) throw new Error(`the game has no character ${whole}`);
    else out.push(CHARS[whole]);
  }
  return out;
}

// What a text holds: its codes in order of name, its presses, and its lines
export function facts(bytes) {
  const codes = [];
  let presses = 0;
  let lines = 1;
  let most = 1;
  for (let i = 0; i < bytes.length; i++) {
    const c = bytes[i];
    if (c === 0xfc) {
      const n = ARGS[bytes[i + 1]] ?? 0;
      codes.push('C' + Buffer.from(bytes.slice(i + 1, i + 2 + n)).toString('hex'));
      i += 1 + n;
    } else if (c === 0xfd || c === 0xf7 || c === 0xf8 || c === 0xf9) codes.push({ 0xfd: 'V', 0xf7: 'D', 0xf8: 'K8', 0xf9: 'K9' }[c] + bytes[++i].toString(16).padStart(2, '0'));
    else if (c === 0xfb) { presses++; lines = 1; }
    else if (c === 0xfa) presses++;
    else if (c === 0xfe) most = Math.max(most, ++lines);
  }
  return { codes: [...new Set(codes)].sort(), presses, lines: most };
}

export function measure(text, widths) {
  let w = 0;
  for (const [whole, code, press] of text.matchAll(TOKEN)) {
    if (press || whole === '|') continue;
    w += code !== undefined ? VAR[code] ?? 0 : widths[CHARS[whole]];
  }
  return w;
}

// The widest line of a text in bytes: a menu's box is as wide as the English text needs
export function widest(bytes, widths) {
  let most = 0;
  let w = 0;
  for (let i = 0; i < bytes.length; i++) {
    const c = bytes[i];
    if (c === 0xfc) i += 1 + (ARGS[bytes[i + 1]] ?? 0);
    else if (c === 0xfd) w += VAR[`V${bytes[++i].toString(16).padStart(2, '0').toUpperCase()}`] ?? 0;
    else if (c === 0xf7 || c === 0xf8 || c === 0xf9) i++;
    else if (c === 0xfe || c === 0xfa || c === 0xfb) w = 0;
    else w += widths[c];
    most = Math.max(most, w);
  }
  return most;
}

// Words into lines no wider than the box; `|` stays a break
export function wrap(page, width, box = BOX) {
  const lines = [];
  for (const part of page.split('|')) {
    let line = '';
    for (const word of part.trim().split(' ')) {
      const longer = line ? `${line} ${word}` : word;
      if (line && width(longer) > box) { lines.push(line); line = word; } else line = longer;
    }
    lines.push(line);
  }
  return lines;
}

const pressesOf = (pages, width, box) => pages.reduce((n, p) => n + Math.max(0, wrap(p, width, box).length - 2), pages.length - 1);

// A story text in boxes of two lines with exactly `presses` presses: pages that fit in one box are joined, or cut after a sentence, until
// it does. Null when there is no way (the translation is too long).
export function paginate(text, presses, width, box = BOX) {
  const tail = /\\p$/.test(text) ? '\\p' : '';
  let pages = text.replace(/\\p$/, '').split('\\p').map((p) => p.trim());
  const want = presses - (tail ? 1 : 0);
  for (let n = pressesOf(pages, width, box); n !== want; n = pressesOf(pages, width, box)) {
    // the ways to join two pages, or to cut one: after a sentence, after a comma, and last in the middle of one
    const ways = [[], [], []];
    pages.forEach((p, i) => {
      if (n > want) {
        if (i + 1 < pages.length) ways[0].push([...pages.slice(0, i), `${p} ${pages[i + 1]}`, ...pages.slice(i + 2)]);
        return;
      }
      [/[.!?…”] /g, /[,:] /g, / /g].forEach((end, kind) => {
        const cuts = [...p.matchAll(end)].map((m) => m.index + m[0].length).sort((x, y) => Math.abs(x - p.length / 2) - Math.abs(y - p.length / 2));
        for (const at of cuts) ways[kind].push([...pages.slice(0, i), p.slice(0, at).trim(), p.slice(at), ...pages.slice(i + 1)]);
      });
    });
    const closer = (t) => { const k = pressesOf(t, width, box); return n > want ? k < n && k >= want : k > n && k <= want; };
    const even = (t) => n < want && pressesOf(t, width, box) === n; // no closer yet, but a page that ends with a sentence: the next cut may be
    const next = ways[0].find(closer) ?? ways[0].find(even) ?? ways[1].find(closer) ?? ways[2].find(closer);
    if (!next) return null;
    pages = next;
  }
  return pages.map((p) => wrap(p, width, box).map((l, i) => (i === 0 ? '' : i === 1 ? '|' : '\\l') + l).join('')).join('\\p') + tail;
}

export function readSource(name, text) {
  const rows = [];
  text.split('\n').forEach((line, i) => {
    if (!line || line.startsWith('#')) return;
    const m = /^([0-9a-f]{6})\|(.*)$/.exec(line);
    if (!m) throw new Error(`${name}:${i + 1}: not "<place>|<text>"`);
    rows.push({ at: parseInt(m[1], 16), text: m[2], where: `${name}:${i + 1}`, story: name.startsWith('story'), box: name.startsWith('story-phone') ? PHONE : name.startsWith('desc-dex') ? DEX : BOX });
  });
  return rows;
}

// Where the LZ77 picture at `a` ends, or 0 when there is none
export function packedEnd(rom, a) {
  const size = rom.readUInt32LE(a) >>> 8;
  if (rom[a] !== 0x10 || size < 32 || size > 0x20000 || size % 4) return 0;
  let p = a + 4;
  for (let out = 0; out < size;) {
    const flags = rom[p++];
    for (let bit = 0x80; bit && out < size; bit >>= 1) {
      if (!(flags & bit)) { out++; p++; continue; }
      if (((rom[p] & 15) << 8 | rom[p + 1]) + 1 > out) return 0;
      out += (rom[p] >> 4) + 3;
      p += 2;
    }
    if (p >= rom.length) return 0;
  }
  return p;
}

// Every place inside a packed picture that something points at: four of its bytes can look like the address of a text, and turning them
// spoils the picture (the moving truck's tiles were one)
function pictures(rom) {
  const inside = new Uint8Array(BASE);
  const seen = new Set();
  for (let a = 0; a < BASE; a += 4) {
    const to = rom.readUInt32LE(a) - ROM;
    if (to < 0 || to >= BASE || to % 4 || seen.has(to)) continue;
    seen.add(to);
    const end = packedEnd(rom, to);
    if (end) inside.fill(1, to, end);
  }
  return inside;
}

function pointers(rom) {
  const sites = new Map();
  const packed = pictures(rom);
  // loadword, message, messageautoscroll, messageinstant, pokenavcall, bufferstring, trainerbattle (two or three texts)
  const opcode = (a) => [0x67, 0x9b, 0xdb, 0xdf].includes(rom[a - 1]) || (rom[a - 2] === 0x85 && rom[a - 1] < 3) || (rom[a - 2] === 0x0f && rom[a - 1] === 0) || rom[a - 6] === 0x5c || rom[a - 10] === 0x5c || rom[a - 14] === 0x5c;
  for (let a = 0; a < DATA_END; a++) {
    if (rom[a + 3] !== 0x08) continue;
    if (a % 4 !== 0 && !(a >= SCRIPTS[0] && a < SCRIPTS[1] && opcode(a))) continue;
    if (packed[a]) continue;
    if (a >= GIFTS && rom[a - 1] === 0xbd) continue;
    const to = rom.readUInt32LE(a) - ROM;
    if (!sites.has(to)) sites.set(to, []);
    sites.get(to).push(a);
  }
  return sites;
}

function main() {
  const argv = process.argv.slice(2);
  const path = argv.find((a) => !a.startsWith('--'));
  if (!path) { console.error('usage: node tools/gen-translation.mjs [--check] <rom>'); process.exit(2); }
  const rom = readFileSync(path);
  if (crc32(rom) !== CRC) { console.error('gen-translation: not Pokémon Emerald (USA, Europe)'); process.exit(1); }
  const dir = join(root, SOURCE);
  const rows = readdirSync(dir).filter((f) => f.endsWith('.txt')).sort().flatMap((f) => readSource(f, readFileSync(join(dir, f), 'utf8')));
  const problems = [];
  const notes = [];
  const byPlace = new Map();
  for (const r of rows) {
    if (byPlace.has(r.at)) problems.push(`${r.where}: ${r.at.toString(16)} twice`);
    byPlace.set(r.at, r);
  }
  const sites = pointers(rom);
  for (const r of rows) if (sites.get(r.at)?.some((a) => rom[a - 1] === 0xdf)) r.box = PHONE;
  for (const r of rows) if (BIRCH.at.has(r.at)) r.box = BIRCH.box;
  const widths = rom.subarray(WIDTHS, WIDTHS + 512);
  const width = (s) => measure(s, widths);
  const english = (at) => rom.subarray(at, rom.indexOf(0xff, at));
  const same = new Map();
  const done = [];
  for (const r of rows) {
    const eng = english(r.at);
    const was = facts([...eng]);
    try {
      let text = r.text.startsWith('=') ? byPlace.get(parseInt(r.text.slice(1), 16)).text : r.text;
      if (r.story) {
        const fit = paginate(text, was.presses, width, r.box);
        if (!fit) throw new Error(`no way to ${was.presses} presses (now ${pressesOf(text.replace(/\\p$/, '').split('\\p'), width, r.box) + (/\\p$/.test(text) ? 1 : 0)})`);
        text = fit;
      }
      const bytes = encode(text);
      const room = widest(eng, widths);
      const need = widest(bytes, widths);
      if (!r.story && need > room) notes.push(`${r.where}: ${need} pixels, the game's has ${room}: ${text}`);
      const is = facts(bytes);
      if (is.presses !== was.presses) throw new Error(`${is.presses} presses, the game's has ${was.presses}`);
      if (is.lines > was.lines && !r.story) throw new Error(`${is.lines} lines, the game's has ${was.lines}`);
      const extra = is.codes.filter((c) => !was.codes.includes(c));
      if (extra.length) throw new Error(`codes the game's text lacks: ${extra}`);
      const lost = was.codes.filter((c) => !is.codes.includes(c));
      if (lost.length) notes.push(`${r.where}: without ${lost}`);
      for (const line of text.split(/\||\\[pl]/)) if (width(line) > (r.story ? r.box : Math.max(r.box, room))) throw new Error(`a line of ${width(line)} pixels: ${line}`);
      if (!sites.has(r.at)) throw new Error('nothing points at it');
      done.push({ at: r.at, bytes });
      same.set(eng.toString('hex'), bytes);
    } catch (e) { problems.push(`${r.where}: ${e.message}`); }
  }
  // The same English text kept in other places takes the same translation
  for (const at of [...sites.keys()].sort((a, b) => a - b)) {
    if (byPlace.has(at) || at < 0x1000 || at >= DATA_END || rom[at - 1] !== 0xff) continue;
    const end = rom.indexOf(0xff, at);
    if (end - at < 4 || end - at > 1200) continue;
    const bytes = same.get(english(at).toString('hex'));
    if (bytes) done.push({ at, bytes });
  }
  for (const r of rows.filter((x) => x.story && !x.text.startsWith('='))) {
    const fit = paginate(r.text, facts([...english(r.at)]).presses, width, r.box) ?? '';
    for (const page of fit.split('\\p').slice(0, -1)) if (!/[.!?…”:]$/.test(page)) notes.push(`${r.where}: a page ends in the middle of a sentence: ${page.slice(-40)}`);
  }
  if (argv.includes('--notes')) console.log(notes.join('\n'));
  if (problems.length) { console.error(problems.join('\n')); console.error(`gen-translation: ${problems.length} problems`); process.exit(1); }
  done.sort((a, b) => a.at - b.at);
  let next = BASE;
  let lua = `-- Generated by tools/gen-translation.mjs from ${SOURCE}: do not edit by hand.\n`;
  lua += '-- texts: { the text\'s place in the ROM, where its translation goes, the pointers to it, its bytes }\n';
  lua += '-- fonts: the glyphs of the five Latin fonts. letters: { the character to draw, the letter, the one with its tilde, rows of the tilde }\n';
  lua += `return {\n  id = "bpee", lang = "pt", from = 0x${BASE.toString(16)},\n`;
  lua += `  fonts = { ${FONTS.map((f) => '0x' + f.toString(16)).join(', ')} }, widths = 0x8000,\n`;
  lua += `  letters = { ${LETTERS.map(([to, from, tilde, rows]) => `{ ${CHARS[to]}, ${CHARS[from]}, ${CHARS[tilde]}, ${rows} }`).join(', ')} },\n  texts = {\n`;
  for (const d of done) {
    const hex = Buffer.from([...d.bytes, 0xff]).toString('hex');
    lua += `    { 0x${d.at.toString(16)}, 0x${next.toString(16)}, { ${sites.get(d.at).map((at) => '0x' + at.toString(16)).join(', ')} }, "${hex}" },\n`;
    next += hex.length / 2; // one place each, even for equal texts: lib/translation.lua tells from the place which text it was
  }
  lua += '  },\n}\n';
  if (next > LIMIT) { console.error('gen-translation: no room left'); process.exit(1); }
  const out = writer(argv.includes('--check'));
  out.write(OUT, lua);
  console.log(`${done.length} texts, ${next - BASE} bytes`);
  process.exit(out.done('gen-translation'));
}

if (process.argv[1] && import.meta.url === new URL(`file://${process.argv[1]}`).href) main();
