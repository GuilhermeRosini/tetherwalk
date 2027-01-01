// SPDX-License-Identifier: GPL-3.0-or-later

// Stand-ins for what far_link.gd asks on the internet, for the checks: a mailbox that speaks ntfy's POST and JSON stream, and a STUN server.
import { createServer } from 'node:http';
import { createSocket } from 'node:dgram';

export async function mailbox({ host = '127.0.0.1', port = 0 } = {}) {
  const topics = new Map();
  const of = (t) => topics.get(t) ?? topics.set(t, { notes: [], readers: new Set() }).get(t);
  let n = 0;
  const server = createServer((req, res) => {
    const url = new URL(req.url, 'http://x');
    const [, topic, json] = url.pathname.split('/');
    const box = of(topic);
    if (req.method === 'POST') {
      let body = '';
      req.on('data', (d) => { body += d; });
      req.on('end', () => {
        const note = { id: `note${String(++n).padStart(8, '0')}`, time: Math.floor(Date.now() / 1000), event: 'message', topic, message: body };
        box.notes.push(note);
        for (const r of box.readers) r.write(JSON.stringify(note) + '\n');
        res.end(JSON.stringify(note));
      });
      return;
    }
    if (json !== 'json') { res.statusCode = 404; res.end(); return; }
    res.writeHead(200, { 'Content-Type': 'application/x-ndjson' });
    res.write(JSON.stringify({ id: 'open', event: 'open', topic }) + '\n');
    const since = url.searchParams.get('since');
    for (const note of box.notes.slice(since === 'all' ? 0 : box.notes.findIndex((x) => x.id === since) + 1)) res.write(JSON.stringify(note) + '\n');
    box.readers.add(res);
    res.on('close', () => box.readers.delete(res));
  });
  await new Promise((r) => server.listen(port, host, r));
  return { url: `http://${host}:${server.address().port}`, topics, close: () => { server.closeAllConnections(); server.close(); } };
}

export async function stun({ host = '127.0.0.1', port = 0 } = {}) {
  const s = createSocket('udp4');
  s.on('message', (m, from) => {
    if (m.length < 20 || m.readUInt16BE(0) !== 1) return;
    const out = Buffer.alloc(32);
    out.writeUInt16BE(0x0101, 0); out.writeUInt16BE(12, 2); m.copy(out, 4, 4, 20);
    out.writeUInt16BE(0x20, 20); out.writeUInt16BE(8, 22); out[25] = 1;
    out.writeUInt16BE(from.port ^ 0x2112, 26);
    from.address.split('.').forEach((x, i) => { out[28 + i] = Number(x) ^ [0x21, 0x12, 0xa4, 0x42][i]; });
    s.send(out, from.port, from.address);
  });
  await new Promise((r) => s.bind(port, host, r));
  return { at: `${host}:${s.address().port}`, close: () => s.close() };
}
