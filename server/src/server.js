// DirektCab server: app API, live updates over WebSocket, share page and webhooks.
import http from 'node:http'; import fs from 'node:fs'; import path from 'node:path'; import { createHash, randomBytes } from 'node:crypto'; import { fileURLToPath } from 'node:url'; import { WebSocketServer } from 'ws';
import { createDb } from './db.js'; import { createActions, AppError } from './actions.js'; import { createMaps } from './maps.js'; import { createMapKeys } from './mapkeys.js'; import { passwords, createMail, createPush, createPayments, createTurn } from './services.js'; import * as pages from './pages.js'; import QR from 'qrcode';

const root = path.join(path.dirname(fileURLToPath(import.meta.url)), '..');
try { process.loadEnvFile(path.join(root, '.env')); } catch { /* settings can come from the host */ }
const env = process.env, DEV = env.DEV_MODE === '1';
const need = (ok, msg) => { if (!ok) { console.error(msg); process.exit(1); } };
need(env.DATABASE_URL, 'Set DATABASE_URL to your PostgreSQL address.');
if (!DEV) {
  need(env.ADMIN_EMAIL && (env.ADMIN_PASSWORD || '').length >= 10, 'Set ADMIN_EMAIL, and ADMIN_PASSWORD with 10 characters or more.');
  need((env.SECRET || '').length >= 24, 'Set SECRET to a random text of 24 letters or more.');
  need(/^https:\/\//.test(env.PUBLIC_URL || ''), 'Set PUBLIC_URL to your https address, like https://direktcab.in');
}

const db = createDb(env.DATABASE_URL, env.DATABASE_SSL); await db.migrate();
const hash = s => createHash('sha256').update((env.SECRET || 'direktcab-test') + s).digest('hex');
const maps = createMaps(env, { get: async k => (await db.one('select value from geo_cache where key=$1', [k]))?.value, put: (k, v) => db.q('insert into geo_cache values($1,$2) on conflict(key) do update set value=excluded.value, at=now()', [k, JSON.stringify(v)]) }, {
  get: async m => Object.fromEntries((await db.aux.q('select kind, n from map_use where month=$1', [m])).map(r => [r.kind, r.n])),
  add: async (m, f) => { for (const k in f) await db.aux.q('insert into map_use values($1,$2,$3) on conflict(month, kind) do update set n=map_use.n+excluded.n', [m, k, f[k]]); return Object.fromEntries((await db.aux.q('select kind, n from map_use where month=$1', [m])).map(r => [r.kind, r.n])); },
}); setInterval(maps.flush, 15e3).unref();
maps.admin = createMapKeys({ env, db, maps, fail: (s, m) => { throw new AppError(s, m); } }); await maps.admin.load(); setInterval(() => maps.admin.load().catch(e => console.error('map keys:', e.message)), 3e4).unref();
const push = createPush(env, db), payments = createPayments(env), mail = createMail(env), towns = JSON.parse(fs.readFileSync(path.join(root, 'public/towns.json'), 'utf8'));
const actions = createActions({ db, maps, hash, passwords, mail, push, payments, towns, turn: createTurn(env), config: { dev: DEV } });
await actions.ensureAdmin({ email: env.ADMIN_EMAIL || 'admin@example.com', password: env.ADMIN_PASSWORD || 'admin-test-1' });
const sweep = () => actions.sweep().catch(e => console.error('sweep:', e.message)); sweep(); setInterval(sweep, 6e5).unref();
const pumps = () => actions.cngSync().catch(e => console.error('cng pumps:', e.message)); setTimeout(pumps, 5e3).unref(); setInterval(pumps, 6e5).unref();
const session = async token => token ? db.one('select u.*, s.id sid from sessions s join users u on u.id=s.user_id where s.id=$1 and s.until>now() and not u.deleted', [hash(token)]) : null;

/* ---------- live updates ---------- */
const sockets = new Map(); // user -> open connections
const stopListening = db.listen(({ u, e }) => { const m = JSON.stringify(e); for (const id of u) for (const s of sockets.get(id) || []) { if (s.readyState === 1) s.send(m); if (e.t === 'out') s.close(4001); } });
const wss = new WebSocketServer({ noServer: true, maxPayload: 4096 });
wss.on('connection', ws => {
  let uid; ws.alive = true; const late = setTimeout(() => uid || ws.close(4000), 10e3);
  ws.on('pong', () => { ws.alive = true; }); ws.on('error', () => {});
  ws.on('message', async m => {
    if (uid) return; let token; try { token = JSON.parse(m).token; } catch { return ws.close(4000); }
    const u = await session(String(token || '')).catch(() => null); if (!u || u.blocked) return ws.close(4001);
    uid = u.id; clearTimeout(late); if (!sockets.has(uid)) sockets.set(uid, new Set()); sockets.get(uid).add(ws); ws.send('{"t":"ready"}');
  });
  ws.on('close', () => { clearTimeout(late); const s = sockets.get(uid); if (s) { s.delete(ws); if (!s.size) sockets.delete(uid); } });
});
setInterval(() => { for (const ws of wss.clients) { if (!ws.alive) { ws.terminate(); continue; } ws.alive = false; ws.ping(); } }, 25e3).unref();

/* ---------- http ---------- */
const TYPES = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.css': 'text/css; charset=utf-8', '.json': 'application/json', '.svg': 'image/svg+xml', '.png': 'image/png', '.woff2': 'font/woff2', '.wasm': 'application/wasm', '.ttf': 'font/ttf', '.otf': 'font/otf' };
const free = env.TILE_URL || 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', tileHost = new URL(free.replace(/[{}]/g, '')).host.replace(/^s\./, '*.');
const own = p => `${(env.PUBLIC_URL || `http://localhost:${+env.PORT || 3000}`).replace(/\/$/, '')}/tiles/${p}/{z}/{x}/{y}{r}.png`;
const sat = env.SAT_URL || 'https://tiles.maps.eox.at/wmts/1.0.0/s2cloudless_3857/default/g/{z}/{y}/{x}.jpg', satCredit = env.SAT_CREDIT || 'EOxCloudless https://cloudless.eox.at by EOX IT Services GmbH (Contains modified Copernicus Sentinel data 2016 & 2017)', satZoom = Number(env.SAT_ZOOM) || (env.SAT_URL ? 20 : 14), satHost = new URL(sat.replace(/[{}]/g, '')).host.replace(/^s\./, '*.');
/** What the app and the web pages show right now. The admin can change it at any time. */
const look = () => { const s = maps.provider, c = maps.credits(), g = s === 'google'; return { map: maps.chosen, tile: c ? own(s) : free, tileCredit: c ? c.credit : env.TILE_CREDIT || '© OpenStreetMap contributors', tileMark: c?.mark || '', sat: g ? own('google-sat') : sat, satCredit: g ? c.sat : satCredit, satMark: g ? c.mark : '', satZoom: g ? 20 : satZoom }; };
const SEC = { 'Permissions-Policy': 'geolocation=(self), microphone=(self), camera=(self), payment=(), usb=()', 'Cross-Origin-Opener-Policy': 'same-origin', 'X-Content-Type-Options': 'nosniff', 'X-Frame-Options': 'DENY', 'Referrer-Policy': 'strict-origin-when-cross-origin', 'Content-Security-Policy': `default-src 'self'; img-src 'self' data: blob: https://${tileHost} https://${satHost}${DEV ? ' http://localhost:*' : ''}; script-src 'self' 'wasm-unsafe-eval'; style-src 'self' 'unsafe-inline'; connect-src 'self' blob: ws: wss: https://${tileHost} https://${satHost}${DEV ? ' http://localhost:*' : ''}; frame-ancestors 'none'; base-uri 'none'; form-action 'self'`, ...(DEV ? {} : { 'Strict-Transport-Security': 'max-age=31536000' }) };
const send = (res, s, body, h = {}) => { res.writeHead(s, { ...SEC, 'Cache-Control': 'no-store', 'Content-Type': 'application/json', ...h }); res.end(typeof body === 'string' || Buffer.isBuffer(body) ? body : JSON.stringify(body)); };
const ipOf = q => (env.TRUST_PROXY === '1' && String(q.headers['x-forwarded-for'] || '').split(',').at(-1).trim()) || q.socket.remoteAddress;
const bearer = q => /^Bearer ([\w-]+)$/.exec(q.headers.authorization || '')?.[1];
const read = (q, max) => new Promise((ok, no) => { const b = []; let n = 0; q.on('data', c => { n += c.length; if (n > max) { no(new AppError(413, 'This file is too large. The limit is 6 MB.')); q.resume(); } else b.push(c); }); q.on('end', () => ok(Buffer.concat(b))); q.on('error', no); });
const kindOf = b => b.subarray(0, 3).toString('hex') === 'ffd8ff' ? 'image/jpeg' : b.subarray(0, 8).toString('hex') === '89504e470d0a1a0a' ? 'image/png' : b.subarray(0, 4).toString() === 'RIFF' && b.subarray(8, 12).toString() === 'WEBP' ? 'image/webp' : b.subarray(0, 5).toString() === '%PDF-' ? 'application/pdf' : null;
const HTML = { 'Content-Type': TYPES['.html'] };

/** Map pictures of the chosen service through our server, so that the key stays here. Everything else goes on to the free map. */
const askers = new Map(); setInterval(() => askers.clear(), 6e4).unref();
async function picture(q, res, p) {
  const none = () => send(res, 404, 'Not found', { 'Content-Type': 'text/plain' }), m = /^\/tiles\/(?:(ola|google|google-sat|other)\/)?(\d{1,2})\/(\d{1,7})\/(\d{1,7})(@2x)?\.png$/.exec(p); if (!m) return none();
  const [z, x, y] = m.slice(2, 5).map(Number), n = 2 ** z, isSat = m[1] === 'google-sat', want = isSat ? 'google' : m[1] || maps.provider; if (z > 20 || x >= n || y >= n) return none();
  const ip = ipOf(q), many = (askers.get(ip) || 0) + 1; askers.set(ip, many);
  const lng = v => v / n * 360 - 180, lat = v => Math.atan(Math.sinh(Math.PI * (1 - 2 * v / n))) * 180 / Math.PI, india = z >= 4 && lng(x + 1) > 67 && lng(x) < 98.5 && lat(y) > 5 && lat(y + 1) < 38;
  const t = india && many <= 900 && want === maps.provider ? await maps.tile(z, x, y, !!m[5], isSat) : null, open = { 'Access-Control-Allow-Origin': '*', 'Cross-Origin-Resource-Policy': 'cross-origin' };
  if (t) return send(res, 200, t.body, { ...open, 'Content-Type': t.type, 'Cache-Control': t.cache });
  if (z > (isSat ? satZoom : 19)) return none();
  res.writeHead(302, { ...SEC, ...open, 'Cache-Control': 'public, max-age=60', Location: (isSat ? sat : free).replace('{z}', z).replace('{x}', x).replace('{y}', y).replace('{r}', '').replace('{s}', 'a') }); res.end();
}

const still = new Map(); // files of the website, kept in memory
async function handle(q, res) {
  const url = new URL(q.url, 'http://x'), p = url.pathname;
  if (p === '/healthz') { await db.q('select 1'); return send(res, 200, { ok: true }); }
  if (p === '/config') return send(res, 200, { ...look(), typeahead: maps.typeahead, dev: DEV, minBuild: Number(env.MIN_APP_BUILD) || 0, shareUrl: (env.PUBLIC_URL || '') + '/t/' });
  if (q.method === 'POST') {
    if (p === '/hooks/razorpay') { const r = payments.webhook(await read(q, 262144), q.headers['x-razorpay-signature']); if (!r.valid) return send(res, 400, { error: 'Bad signature.' }); if (r.paid) await actions.onlinePaid(r.paid); return send(res, 200, { ok: true }); }
    const token = bearer(q), user = await session(token), ctx = { user, session: user?.sid, ip: ipOf(q) };
    if (p === '/upload') {
      if (!user) throw new AppError(401, 'Please log in.'); if (user.blocked) throw new AppError(403, 'This account is blocked.');
      const b = await read(q, 6 * 1048576), type = kindOf(b); if (!type) throw new AppError(400, 'Use a photo (JPG, PNG, WebP) or a PDF.');
      if ((await db.one('select count(*) n from files where owner=$1', [user.id])).n >= 30) throw new AppError(429, 'Too many files. Please try again tomorrow.');
      const id = randomBytes(16).toString('hex'); await db.q('insert into files(id,owner,type,bytes) values($1,$2,$3,$4)', [id, user.id, type, b]); return send(res, 200, { file: id });
    }
    if (p.startsWith('/api/')) { let body; try { body = JSON.parse((await read(q, 65536)).toString() || '{}'); } catch (e) { if (e instanceof AppError) throw e; throw new AppError(400, 'Bad request.'); } return send(res, 200, await actions.call(p.slice(5), body, ctx)); }
  }
  if (q.method !== 'GET' && q.method !== 'HEAD') return send(res, 405, { error: 'Not allowed.' });
  if (p.startsWith('/file/')) {
    if (url.searchParams.has('s')) { const fid = p.slice(6); if (!await actions.fileSigned(fid, url.searchParams.get('e'), url.searchParams.get('s'))) return send(res, 403, 'This link has ended. Open the document again.', { 'Content-Type': 'text/plain' }); const f = await db.one('select type, bytes from files where id=$1', [fid]); return f ? send(res, 200, f.bytes, { 'Content-Type': f.type, 'Content-Disposition': `inline; filename="document.${f.type.split('/')[1]}"`, 'Content-Security-Policy': f.type === 'application/pdf' ? "frame-ancestors 'none'" : "default-src 'none'; img-src 'self'; style-src 'unsafe-inline'", 'Cache-Control': 'private, max-age=600' }) : send(res, 404, 'Not found', { 'Content-Type': 'text/plain' }); }
    const user = await session(bearer(q)), f = user && await db.one('select id, owner, type, bytes from files where id=$1', [p.slice(6)]); if (!f || user.blocked || !await actions.canSeeFile(f, user)) return send(res, 404, { error: 'Not found.' });
    return send(res, 200, f.bytes, { 'Content-Type': f.type, 'Content-Disposition': 'inline', 'Cache-Control': 'private, max-age=3600' });
  }
  if (p.startsWith('/pub/')) { const f = await actions.publicFile(p.slice(5)) && await db.one('select type, bytes from files where id=$1', [p.slice(5)]); return f ? send(res, 200, f.bytes, { 'Content-Type': f.type, 'Cache-Control': 'public, max-age=3600' }) : send(res, 404, 'Not found', { 'Content-Type': 'text/plain' }); }
  if (p.startsWith('/tiles/')) return picture(q, res, p);
  if (p.startsWith('/t/')) { const l = look(); return send(res, 200, pages.share(l.tile, l.tileCredit), HTML); }
  if (p.startsWith('/driver/')) { const [, , slug, file] = p.split('/'), d = await actions.web.driver(String(slug)), url = `${env.PUBLIC_URL || ''}/driver/${slug}`; if (!d) return send(res, 404, pages.missing(), HTML); return file === 'qr.svg' ? send(res, 200, await QR.toString(url, { type: 'svg', margin: 1, errorCorrectionLevel: 'M' }), { 'Content-Type': 'image/svg+xml' }) : send(res, 200, pages.driver(d, url), HTML); }
  if (p === '/sitemap.xml') { const base = env.PUBLIC_URL || '', u = ['/', ...towns.map(t => pages.townPath(t)), ...(await actions.web.slugs()).map(x => '/driver/' + x)]; return send(res, 200, `<?xml version="1.0" encoding="UTF-8"?><urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">${u.map(x => `<url><loc>${base}${x}</loc></url>`).join('')}</urlset>`, { 'Content-Type': 'application/xml' }); }
  if (p === '/robots.txt') return send(res, 200, `User-agent: *\nDisallow: /t/\nDisallow: /admin\nSitemap: ${env.PUBLIC_URL || ''}/sitemap.xml\n`, { 'Content-Type': 'text/plain' });
  const place = pages.findTown(towns, p); if (place?.town) return send(res, 200, pages.town(place.town, towns, await actions.web.town({ lat: place.town[1], lng: place.town[2] })), HTML); if (place?.state) return send(res, 200, pages.state(place.state, place.list), HTML);
  const page = { '/': pages.home, '/privacy': pages.privacy, '/terms': pages.terms, '/delete-account': pages.remove, '/paid': pages.paid }[p]; if (page) return send(res, 200, page(env, towns, p === '/' ? await actions.web.board() : null), HTML);
  if (p === '/app' || p === '/admin') { res.writeHead(301, { Location: p + '/' + url.search }); return res.end(); }
  const pub = path.join(root, 'public'), f = path.normalize(path.join(pub, decodeURIComponent(p)));
  if (!f.startsWith(pub + path.sep) || !fs.existsSync(f)) return send(res, 404, 'Not found', { 'Content-Type': 'text/plain' });
  const file = fs.statSync(f).isDirectory() ? path.join(f, 'index.html') : f; if (!fs.existsSync(file)) return send(res, 404, 'Not found', { 'Content-Type': 'text/plain' });
  const st = fs.statSync(file), tag = `"${st.size.toString(36)}-${Math.round(st.mtimeMs).toString(36)}"`, h = { 'Content-Type': TYPES[path.extname(file)] || 'application/octet-stream', ETag: tag, 'Cache-Control': /vendor|canvaskit|\/fonts\//.test(file) ? 'public, max-age=604800' : 'no-cache' };
  if (String(q.headers['if-none-match'] || '').includes(tag.slice(1, -1))) { res.writeHead(304, { ...SEC, ...h }); return res.end(); }
  let b = still.get(file); if (b?.tag !== tag) still.set(file, b = { tag, body: fs.readFileSync(file) }); send(res, 200, b.body, h);
}
const server = http.createServer((q, res) => handle(q, res).catch(e => { if (!(e instanceof AppError) && !(e instanceof URIError)) console.error(new Date().toISOString(), q.method, q.url.split('?')[0], e); if (!res.headersSent) send(res, e.status || (e instanceof URIError ? 400 : 500), { error: e instanceof AppError ? e.message : 'Something went wrong. Please try again.' }); }));
server.on('upgrade', (q, socket, head) => { if (new URL(q.url, 'http://x').pathname !== '/ws') return socket.destroy(); wss.handleUpgrade(q, socket, head, ws => wss.emit('connection', ws)); });
server.requestTimeout = 60e3;
server.listen(+env.PORT || 3000, () => console.log(`DirektCab on port ${server.address().port}${DEV ? ` (TEST MODE. Admin login: ${env.ADMIN_EMAIL || 'admin@example.com'} / ${env.ADMIN_PASSWORD ? 'your ADMIN_PASSWORD' : 'admin-test-1'})` : ''}. Maps: ${maps.provider}. Push: ${push.on ? 'on' : 'off'}. Online payment: ${payments.on ? 'on' : 'off'}. Call relay: ${env.TURN_SECRET ? 'on' : 'off'}.`));
let stopping = false; for (const sig of ['SIGTERM', 'SIGINT']) process.on(sig, async () => { if (stopping) return; stopping = true; setTimeout(() => process.exit(0), 5000).unref(); for (const ws of wss.clients) ws.close(1012); server.close(); server.closeIdleConnections?.(); await maps.flush(); await stopListening(); await db.close(); process.exit(0); });
