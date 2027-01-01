// The keys of the map services, managed by the admin. They are stored encrypted and never sent to a browser or an app.
import { createCipheriv, createDecipheriv, createHash, randomBytes } from 'node:crypto';
import { NAMES, FREE_CALLS } from './maps.js';

export function createMapKeys({ env, db, maps, fail }) {
  const box = createHash('sha256').update((env.SECRET || 'direktcab-test') + '|map keys').digest();
  const lock = t => { const iv = randomBytes(12), c = createCipheriv('aes-256-gcm', box, iv), b = Buffer.concat([c.update(t, 'utf8'), c.final()]); return [iv, c.getAuthTag(), b].map(x => x.toString('base64url')).join('.'); };
  const open = s => { try { const [iv, tag, b] = s.split('.').map(x => Buffer.from(x, 'base64url')), d = createDecipheriv('aes-256-gcm', box, iv); d.setAuthTag(tag); return d.update(b, undefined, 'utf8') + d.final('utf8'); } catch { return null; } };
  const service = s => Object.hasOwn(NAMES, s) && s !== 'free' ? s : fail(400, 'Choose a map service.');

  /** Reads the choice and the keys. Runs at the start, after each change and every 30 seconds, so several servers stay equal. */
  async function load() {
    const s = await db.one('select map_pick, search_pick from settings where id=1'), keys = {};
    for (const r of await db.q('select * from map_keys')) { const key = open(r.secret); keys[r.service] = { key, hint: r.hint, credit: r.credit, limit: r.monthly, at: r.at, lost: key === null }; }
    maps.use({ map: s.map_pick, search: s.search_pick, keys });
  }
  const list = async () => { await load(); return maps.status(); };

  function clean(s, q) {
    const key = String(q.key || '').trim(); if (!key) return null;
    if (s !== 'other') return /^[\w-]{16,200}$/.test(key) ? key : fail(400, 'This does not look like a key. Copy it again, without spaces.');
    let u; try { u = new URL(key.replace(/[{}]/g, '')); } catch { fail(400, 'Enter the full address, starting with https://'); }
    if (u.protocol !== 'https:' || u.username || u.port || !/\.[a-z]{2,}$/i.test(u.hostname) || /\.(local|internal|localhost)$/i.test(u.hostname)) fail(400, 'Enter a public address that starts with https://');
    if (!['{z}', '{x}', '{y}'].every(t => key.includes(t)) || key.length > 500) fail(400, 'The address must contain {z}, {x} and {y}.'); return key;
  }
  return {
    load, list,
    /** After saving: takes over the new key and keeps what its test said. */
    async done(r) { await load(); maps.tested(r.s, r.tests); return maps.status(); },
    async save(q) {
      const s = service(q.service), key = clean(s, q), old = await db.one('select * from map_keys where service=$1', [s]); if (!key && !old) fail(400, s === 'other' ? 'Enter the address of the map.' : 'Enter the key.');
      const monthly = q.monthly === '' || q.monthly == null ? old?.monthly || FREE_CALLS[s] : Number(q.monthly); if (!Number.isInteger(monthly) || monthly < 1 || monthly > 1e8) fail(400, 'Enter how many calls are allowed in a month.');
      const credit = String(q.credit ?? old?.credit ?? '').trim().slice(0, 160); if (s === 'other' && credit.length < 3) fail(400, 'Enter the credit line that this map service asks for.');
      const tests = key ? await maps.test(s, { key, credit }) : null; if (tests && !tests.some(t => t.ok)) fail(409, `Not saved. ${tests[0].error}`);
      const hint = key ? s === 'other' ? new URL(key.replace(/[{}]/g, '')).hostname : key.slice(-4) : old.hint;
      return { s, tests, changed: !!key, write: (c, u) => c.q('insert into map_keys(service,secret,hint,credit,monthly,by) values($1,$2,$3,$4,$5,$6) on conflict(service) do update set secret=excluded.secret, hint=excluded.hint, credit=excluded.credit, monthly=excluded.monthly, by=excluded.by, at=now()', [s, key ? lock(key) : old.secret, hint, credit, monthly, u.id]) };
    },
    test: async q => { const s = service(q.service); await load(); const t = await maps.test(s) || fail(409, 'Add a key first.'); maps.tested(s, t); return t; },
    /** Google may also be chosen without a key here: then only Android apps that were built with GOOGLE_MAPS_KEY show it. */
    async pick(q) {
      await load(); const what = q.what === 'search' ? 'search' : 'map', v = String(q.service || ''); if (!(what === 'map' ? ['free', 'ola', 'google', 'other'] : ['free', 'ola', 'google']).includes(v)) fail(400, 'Choose a map service.');
      if (what === 'search' && v === 'google' && maps.provider !== 'google') fail(409, 'Choose Google Maps as the map first. Google allows its search only together with its map.');
      if (v !== 'free' && !(what === 'map' && v === 'google' && !await db.one("select 1 from map_keys where service='google'"))) { const t = await maps.test(v, null, what) || fail(409, `Add a key for ${NAMES[v]} first.`), bad = t.find(x => !x.ok); if (bad) fail(409, `${NAMES[v]} stays off. ${bad.error}`); }
      return { what, v, write: c => c.q(`update settings set ${what === 'map' ? 'map_pick' : 'search_pick'}=$1 where id=1`, [v]) };
    },
    async remove(q) { const s = service(q.service); return { s, write: async c => { await c.q('delete from map_keys where service=$1', [s]); await c.q("update settings set map_pick = case when map_pick=$1 then 'free' else map_pick end, search_pick = case when search_pick=$1 then 'free' else search_pick end where id=1", [s]); } }; },
  };
}
