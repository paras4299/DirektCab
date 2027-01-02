// Address search, road routes and map pictures. The admin chooses the service; OLA_MAPS_KEY in .env also turns Ola on.
// OpenStreetMap services answer otherwise, also when a paid service fails or its free calls of this month are used.
export const NAMES = { free: 'Free map', ola: 'Ola Maps', google: 'Google Maps', other: 'Other map' };
/** Calls of each kind in a month, a little below what each service gives free in India. */
export const FREE_CALLS = { ola: 90000, google: 650000, other: 90000 };
const T = 8000;
const j = async (url, o = {}) => { const r = await fetch(url, { ...o, signal: AbortSignal.timeout(T) }); if (!r.ok) throw new Error(`${new URL(url).host} answered ${r.status}`); return r.json(); };
export function decode(s) { const out = []; let i = 0, a = 0, b = 0; while (i < s.length) { for (const k of [0, 1]) { let sh = 0, r = 0, c; do { c = s.charCodeAt(i++) - 63; r |= (c & 31) << sh; sh += 5; } while (c >= 32); const d = r & 1 ? ~(r >> 1) : r >> 1; k ? b += d : a += d; } out.push([a / 1e5, b / 1e5]); } return out; }
export function createMaps(env, cache, usage) {
  const envKey = (env.OLA_MAPS_KEY || '').trim(), google = env.GOOGLE_TILE_URL || 'https://tile.googleapis.com', ola = env.OLA_URL || 'https://api.olamaps.io', osrm = env.OSRM_URL || 'https://router.project-osrm.org', nom = env.NOMINATIM_URL || 'https://nominatim.openstreetmap.org';
  const head = { 'User-Agent': `DirektCab/1.0 (${env.CONTACT_EMAIL || 'contact not set'})`, 'X-Request-Id': crypto.randomUUID() };
  // Nominatim allows one request a second at most, for all users together.
  let gate = Promise.resolve(); const slow = f => { const p = gate.then(f); gate = p.catch(() => {}).then(() => new Promise(r => setTimeout(r, 1100))); return p; };
  // Suggestions while typing come from Photon. Its free server asks for fair use: one call a second for all users, everything is kept, and a busy moment gives no suggestions instead of a queue.
  const photon = env.PHOTON_URL === 'off' ? null : env.PHOTON_URL || 'https://photon.komoot.io'; let waiting = 0, turn = Promise.resolve();
  const fair = f => { if (waiting > 3) return Promise.resolve(null); waiting++; const p = turn.then(f).finally(() => waiting--); turn = p.catch(() => {}).then(() => new Promise(r => setTimeout(r, env.PHOTON_URL ? 50 : 1000))); return p; };
  const cached = async (k, f) => { const h = await cache.get(k); if (h) return h; const v = await f(); if (v != null) await cache.put(k, v); return v; };
  /* ---------- which service, with which key ---------- */
  const KINDS = { ola: ['tiles', 'search', 'geocode', 'routes', 'pumps'], google: ['tiles', 'search', 'geocode', 'pumps'], other: ['tiles'] }, base = envKey ? { ola: { key: envKey, hint: envKey.slice(-4), credit: '', limit: Number(env.OLA_MONTHLY_LIMIT) || FREE_CALLS.ola, env: true } } : {};
  let cfg = { map: '', search: '', keys: base };
  const has = s => !!cfg.keys[s]?.key, map = () => cfg.map ? (cfg.map === 'free' || !has(cfg.map) ? 'free' : cfg.map) : has('ola') && !env.TILE_URL ? 'ola' : 'free', olaOn = () => cfg.search !== 'free' && has('ola');
  // Google allows its search only together with its map. Without that, and for routes, Ola or the free services answer.
  const search = () => cfg.search === 'google' && map() === 'google' ? 'google' : olaOn() ? 'ola' : 'free', TESTS = { 'Map pictures': 'tiles', 'Address search': 'search', 'Place of an address': 'geocode', 'Road routes': 'routes', 'CNG pumps': 'pumps' };

  /* ---------- calls, inside the monthly limit ---------- */
  const month = () => new Date(Date.now() + 198e5).toISOString().slice(0, 7); let used = {}, fresh = {}, at = month(), loaded = !usage; const pause = {}, last = {};
  const ready = async () => { if (month() !== at) { await flush(); at = month(); used = {}; fresh = {}; loaded = !usage; } if (!loaded) { used = await usage.get(at); loaded = true; } }, count = id => (used[id] || 0) + (fresh[id] || 0);
  /** Writes the counts of the last seconds to the database and takes over what other servers counted. */
  const flush = async () => { if (!usage || !Object.keys(fresh).length) return; const f = fresh, m = at; fresh = {}; try { const all = await usage.add(m, f); if (m === at) used = all; } catch (e) { for (const k in f) fresh[k] = (fresh[k] || 0) + f[k]; console.error('map use:', e.message); } };
  /** One request. Errors say in plain words what is wrong and never hold the key or the address. */
  async function send(s, key, url, o = {}) {
    let r; try { r = await fetch(url, { redirect: 'error', ...o, headers: { ...head, 'X-Request-Id': crypto.randomUUID(), ...o.headers }, signal: AbortSignal.timeout(o.wait || T) }); } catch { throw Object.assign(new Error(`${NAMES[s]} did not answer.`), { rest: 15e3 }); }
    const wrong = r.ok && o.check ? await r.clone().json().then(o.check, () => 'gave no usable answer') : null; if (wrong) throw Object.assign(new Error(`${NAMES[s]} says: ${String(wrong).replaceAll(key, 'the key').slice(0, 220)}`), { rest: 6e4 });
    if (r.ok || (o.soft && [400, 404].includes(r.status))) { if (!r.ok) r.body?.cancel().catch(() => {}); return r; }
    const said = await r.json().then(d => String(d?.error?.message || d?.message || d?.error_message || '').replaceAll(key, 'the key').replace(/\s+/g, ' ').slice(0, 220), () => ''), no = [401, 403].includes(r.status) || (s === 'google' && r.status === 400);
    throw Object.assign(new Error(`${no ? `${NAMES[s]} does not accept the key.` : r.status === 429 ? `${NAMES[s]} says: too many calls.` : `${NAMES[s]} answered with error ${r.status}.`}${said ? ` It says: ${said}` : ''}`), { rest: no ? 6e5 : r.status === 429 ? 6e4 : 0 });
  }
  // Google gives fewer free calls for these in India than for map pictures: 35,000 pump searches, 70,000 address searches, 70,000 places of an address.
  const FREE_PART = { 'google:pumps': 30000, 'google:search': 65000, 'google:geocode': 65000 };
  /** Null means: use the free service now. */
  async function ask(s, kind, make, o = {}) {
    const k = cfg.keys[s], id = `${s}:${kind}`; if (!k?.key) return null; await ready().catch(() => {}); if (!loaded || count(id) >= Math.min(k.limit, FREE_PART[id] || k.limit) || pause[id] > Date.now()) return null;
    try { const url = await make(k.key); fresh[id] = (fresh[id] || 0) + 1; const r = await send(s, k.key, url, { ...o, ...o.with?.(k.key) }); if (r.ok) last[id] = { ok: true, seen: Date.now() }; return r; } catch (e) {
      const text = 'rest' in e ? e.message : `${NAMES[s]} gave no usable answer.`; if (last[id]?.ok !== false || last[id].error !== text) console.error(`maps (${id}): ${text}`); if (e.rest !== 0) pause[id] = Date.now() + (e.rest || 15e3); last[id] = { ok: false, seen: Date.now(), error: text }; return null;
    }
  }
  const olaUrl = path => key => `${ola}${path}${path.includes('?') ? '&' : '?'}api_key=${encodeURIComponent(key)}`;
  const read = async (kind, path, o, take) => { if (!olaOn()) return null; const r = await ask('ola', kind, olaUrl(path), o); if (!r) return null; try { return take(await r.json()); } catch { return null; } };
  const find = q => read('search', `/places/v1/autocomplete?input=${encodeURIComponent(q)}`, {}, d => (d.predictions || []).filter(p => p.geometry?.location).slice(0, 6).map(p => ({ name: p.description, lat: p.geometry.location.lat, lng: p.geometry.location.lng })));
  // Address search by Google. The list is never kept. Only what the customer chooses goes into his own booking.
  const gAuto = (q, near) => ({ method: 'POST', body: JSON.stringify({ input: q, includedRegionCodes: ['in'], languageCode: 'en', regionCode: 'in', ...(near && { locationBias: { circle: { center: { latitude: near.lat, longitude: near.lng }, radius: 50000 } } }) }) }), gHead = key => ({ headers: { 'Content-Type': 'application/json', 'X-Goog-Api-Key': key } });
  const gHits = d => (d.suggestions || []).map(x => x.placePrediction).filter(p => p?.placeId).slice(0, 6).map(p => ({ pid: p.placeId, name: [p.structuredFormat?.mainText?.text || p.text?.text, String(p.structuredFormat?.secondaryText?.text || '').replace(/,? ?India$/, '')].filter(Boolean).join(', ').slice(0, 140), src: 'google' }));
  const geoUrl = pid => key => `${env.GOOGLE_GEOCODE_URL || 'https://maps.googleapis.com'}/maps/api/geocode/json?place_id=${encodeURIComponent(pid)}&key=${encodeURIComponent(key)}`, geoCheck = d => ['OK', 'ZERO_RESULTS', 'NOT_FOUND'].includes(d.status) ? null : d.error_message || d.status || 'no answer';
  const some = l => l?.length ? l : null;

  /* ---------- CNG pumps, asked live ---------- */
  // Only places that say CNG themselves. A petrol pump without that word may have no gas for the car.
  // The word must be in the name, not in the address: a tea shop "opposite CNG pump" is no pump.
  const isCng = p => { const n = String(p.name || p.structured_formatting?.main_text || String(p.description || '').split(',')[0]), fuel = /gas_station|fuel|petrol|cng/i.test((p.types || []).join(' ')); return (/\bcng\b/i.test(n) || (fuel && /\b(adani (total )?gas|torrent gas|gujarat gas|sabarmati gas|mahanagar gas|indraprastha gas|gail gas)\b/i.test(n))) && !/\b(kits?|fitting|fitment|conversion|repair|service cent|spare|garage|cylinder|office|opp|opposite|near|behind)\b/i.test(n); };
  const toPump = p => { const at = p.geometry?.location, name = String(p.name || p.structured_formatting?.main_text || p.description || 'CNG pump').split(',')[0].trim().slice(0, 80); return at && Number.isFinite(at.lat) && Number.isFinite(at.lng) ? { id: 'ola-' + String(p.place_id || p.reference || `${at.lat},${at.lng}`).slice(0, 120), name, address: String(p.formatted_address || p.structured_formatting?.secondary_text || p.description || '').replace(name + ', ', '').slice(0, 160), lat: at.lat, lng: at.lng } : null; };
  const at2 = (lat, lng) => `${lat.toFixed(2)},${lng.toFixed(2)}`, textUrl = (lat, lng, q = 'CNG pump') => `/places/v1/textsearch?input=${encodeURIComponent(q)}&location=${at2(lat, lng)}&radius=30000&size=50`, nearUrl = (lat, lng) => `/places/v1/nearbysearch?layers=venue&types=gas_station&location=${at2(lat, lng)}&radius=30000&withCentroid=true&rankBy=distance&limit=50`;
  // One question brings only a few answers, so each area is asked in different words.
  const clean = t => String(t || '').replace(/[\p{Extended_Pictographic}\uFE0F]/gu, '').replace(/^[2-9CFGHJMPQRVWX]{4,8}\+[2-9CFGHJMPQRVWX]{2,3}(,\s*|\s+|$)/, '').trim();
  const WORDS = [textUrl, (a, b) => textUrl(a, b, 'CNG station'), (a, b) => textUrl(a, b, 'CNG filling station'), nearUrl], areas = new Map(), known = new Map();
  /** Pumps around one point. The answer is kept in memory for a day, so many drivers in one area share it. */
  async function around(lat, lng) {
    const a = Math.round(lat * 5) / 5, b = Math.round(lng * 5) / 5, id = `${a},${b}`, h = areas.get(id); if (h && h.until > Date.now()) return h.wait; const box = { until: Date.now() + 6e4 }; areas.set(id, box); if (areas.size > 3000) areas.delete(areas.keys().next().value);
    const get = async url => { const r = await ask('ola', 'pumps', olaUrl(url(a, b))); return r ? await r.json().then(d => (d.predictions || d.results || []).filter(isCng).map(toPump).filter(Boolean), () => null) : null; };
    box.wait = Promise.all(WORDS.map(get)).then(l => {
      const list = [...new Map(l.flatMap(x => x || []).map(p => [p.id, p])).values()], all = l.every(Boolean); for (const p of list) known.set(p.id, p); while (known.size > 20000) known.delete(known.keys().next().value);
      if (all) box.until = Date.now() + 864e5; else if (!l.some(Boolean)) areas.delete(id); return list;
    }); return box.wait;
  }
  // Google Places, only while Google is the map: its places may not stand on another map. Nothing but the id is remembered.
  const places = env.GOOGLE_PLACES_URL || 'https://places.googleapis.com', seenIds = new Set();
  const fields = key => ({ headers: { 'Content-Type': 'application/json', 'X-Goog-Api-Key': key, 'X-Goog-FieldMask': 'places.id,places.displayName,places.formattedAddress,places.location,places.types,places.primaryTypeDisplayName,places.businessStatus,nextPageToken' } });
  const googlePump = p => ({ id: 'g-' + p.id, name: (clean(p.displayName?.text).split(',')[0] || 'CNG pump').slice(0, 80), address: clean(String(p.formattedAddress || '').replace(/,? India$/, '')).slice(0, 160), lat: p.location?.latitude, lng: p.location?.longitude, types: p.types, kind: p.primaryTypeDisplayName?.text || '', shut: /CLOSED/.test(p.businessStatus || '') });
  // Google also answers "CNG pump" with petrol pumps that do not say CNG in their name. Some have it, some do not, so they are marked.
  // Many pumps are called just "IndianOil" there. Then Google's own category says that it is a CNG station.
  const cngKind = p => /natural gas|\bcng\b/i.test(p.kind) && !/\b(kits?|fitting|conversion|repair|office)\b/i.test(p.name);
  const maybeCng = p => ((p.types || []).includes('gas_station') || /\b(indian ?oil|hindustan petroleum|bharat petroleum|hp|bpcl|hpcl|iocl|nayara|essar|jio|reliance|shell|petroleum|petrol|filling station|fuels?)\b/i.test(p.name)) && !/\b(ev|electric|charging|kits?|lpg|office|biodiesel|bio diesel)\b/i.test(p.name);
  async function googleFind(where, pages, words = 'CNG pump') {
    const out = []; let token; for (let i = 0; i < pages; i++) {
      const r = await ask('google', 'pumps', () => `${places}/v1/places:searchText`, { method: 'POST', body: JSON.stringify({ textQuery: words, pageSize: 20, languageCode: 'en', regionCode: 'IN', ...where, ...(token && { pageToken: token }) }), with: fields }); if (!r) break;
      const d = await r.json().catch(() => ({})); out.push(...(d.places || []).map(googlePump).map(p => isCng(p) || cngKind(p) ? p : maybeCng(p) ? { ...p, maybe: true } : null).filter(p => p && !p.shut && Number.isFinite(p.lat) && Number.isFinite(p.lng))); if (!(token = d.nextPageToken)) break;
    }
    for (const p of out) { delete p.types; delete p.kind; delete p.shut; seenIds.add(p.id); } while (seenIds.size > 50000) seenIds.delete(seenIds.values().next().value); return out;
  }
  const encode = l => { let s = '', a = 0, b = 0; const put = v => { v = v < 0 ? ~(v << 1) : v << 1; while (v >= 32) { s += String.fromCharCode((32 | (v & 31)) + 63); v >>= 5; } s += String.fromCharCode(v + 63); }; for (const [x, y] of l) { const p = Math.round(x * 1e5), q = Math.round(y * 1e5); put(p - a); put(q - b); a = p; b = q; } return s; };

  /* ---------- map pictures ---------- */
  // Google wants a session for each kind of map. It lives about two weeks.
  const sessions = new Map();
  async function session(key, sat) {
    const id = key + (sat ? '|sat' : ''), h = sessions.get(id); if (h && h.until > Date.now()) return h.wait; const box = { until: Date.now() + 6e4 }; sessions.set(id, box);
    box.wait = (async () => {
      const r = await send('google', key, `${google}/v1/createSession?key=${encodeURIComponent(key)}`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ mapType: sat ? 'satellite' : 'roadmap', language: 'en-IN', region: 'IN', scale: 'scaleFactor2x', highDpi: true, ...(sat && { layerTypes: ['layerRoadmap'] }) }) }), d = await r.json(); if (!d.session) throw new Error('no session');
      const v = await send('google', key, `${google}/tile/v1/viewport?session=${encodeURIComponent(d.session)}&key=${encodeURIComponent(key)}&zoom=6&north=36&south=7&east=97&west=68`).then(x => x.json(), () => ({})); box.until = Math.min(Number(d.expiry) * 1000 - 36e5 || 0, Date.now() + 864e5) || Date.now() + 36e5; box.copyright = v.copyright || `Map data ©${new Date().getFullYear()} Google`; return { token: d.session, copyright: box.copyright };
    })(); try { return await box.wait; } catch (e) { sessions.delete(id); throw e; }
  }
  const copyright = sat => { const k = cfg.keys.google?.key, h = k && sessions.get(k + (sat ? '|sat' : '')); return h?.copyright || `Map data ©${new Date().getFullYear()} Google`; };
  // Pictures are kept in memory only when the service allows it in its answer.
  const tiles = new Map(), KEEP = Number(env.TILE_MEMORY) || 1500; let sharp = true; const style = env.OLA_STYLE || 'default-light-standard';
  const address = (s, z, x, y, o) => s === 'google' ? async key => `${google}/v1/2dtiles/${z}/${x}/${y}?session=${encodeURIComponent((await session(key, o.sat)).token)}&key=${encodeURIComponent(key)}`
    : s === 'ola' ? olaUrl(`/tiles/v1/styles/${encodeURIComponent(style)}/${z}/${x}/${y}${o.big ? '@2x' : ''}.png`) : key => key.replaceAll('{z}', z).replaceAll('{x}', x).replaceAll('{y}', y).replaceAll('{r}', o.big ? '@2x' : '').replaceAll('{s}', 'a');
  const image = async r => { const type = r.headers.get('content-type') || '', body = Buffer.from(await r.arrayBuffer().catch(() => new ArrayBuffer(0))); return /^image\/(png|jpe?g|webp)/.test(type) && body.length > 60 ? { type, body } : null; };
  async function tile(z, x, y, big, sat = false) {
    const s = map(); if (s === 'free' || (sat && s !== 'google')) return null; const id = `${s}${sat}/${z}/${x}/${y}${big ? '@2x' : ''}`, h = tiles.get(id); if (h && h.until > Date.now()) { tiles.delete(id); tiles.set(id, h); return h; } tiles.delete(id);
    const want = big && (s !== 'ola' || sharp), get = b => ask(s, 'tiles', address(s, z, x, y, { big: b, sat }), { wait: 6000, soft: s === 'ola' && b });
    let r = await get(want); if (r && !r.ok) { r = await get(false); if (r) sharp = false; } const pic = r && await image(r); if (!pic) return null;
    const cc = r.headers.get('cache-control') || '', max = Math.min(Number(/max-age=(\d+)/.exec(cc)?.[1]) || 0, 864e2), out = { ...pic, cache: /no-store|no-cache/.test(cc) || !max ? 'no-cache' : `${/private/.test(cc) ? 'private' : 'public'}, max-age=${max}`, until: Date.now() + max * 1000 };
    if (out.cache.startsWith('public')) { tiles.set(id, out); if (tiles.size > KEEP) tiles.delete(tiles.keys().next().value); } return out;
  }
  /** Tries a key with real calls. [what] is 'map', 'search' or empty for both. */
  async function test(s, k = null, what = '') {
    const key = k?.key || cfg.keys[s]?.key; if (!key) return null; const out = [], one = async (name, f) => { try { if (!await f()) throw Object.assign(new Error(`${NAMES[s]} gave no usable answer.`), { rest: 0 }); out.push({ name, ok: true }); } catch (e) { out.push({ name, ok: false, error: 'rest' in e ? e.message : `${NAMES[s]} gave no usable answer.` }); } };
    if (what !== 'search') await one('Map pictures', async () => image(await send(s, key, await address(s, 8, 180, 108, { big: false, sat: false })(key), { wait: 9000 })));
    if (s === 'google' && what !== 'search') await one('Satellite', async () => image(await send(s, key, await address(s, 8, 180, 108, { big: false, sat: true })(key), { wait: 9000 })));
    if (s === 'ola' && what !== 'map') { await one('Address search', async () => (await (await send(s, key, olaUrl('/places/v1/autocomplete?input=Rajkot')(key))).json()).predictions?.length); await one('Road routes', async () => (await (await send(s, key, olaUrl('/routing/v1/directions?origin=22.29,70.79&destination=22.47,70.06&overview=full')(key), { method: 'POST' })).json()).routes?.length); }
    if (s === 'ola' && !what) await one('CNG pumps', async () => { const r = await Promise.all([textUrl, nearUrl].map(async f => (await (await send(s, key, olaUrl(f(22.3, 70.8))(key))).json()).predictions || [])); if (!r.flat().filter(isCng).map(toPump).filter(Boolean).length) throw Object.assign(new Error('Ola Maps knows no CNG pump near Rajkot.'), { rest: 0 }); return true; });
    if (s === 'google' && what !== 'map') { let pid = ''; await one('Address search', async () => { pid = gHits(await (await send(s, key, `${places}/v1/places:autocomplete`, { ...gAuto('Rajkot'), ...gHead(key) })).json())[0]?.pid; return pid; }); if (pid) await one('Place of an address', async () => (await (await send(s, key, geoUrl(pid)(key), { check: geoCheck })).json()).results?.length); }
    if (s === 'google' && !what) await one('CNG pumps', async () => (await (await send(s, key, `${places}/v1/places:searchText`, { method: 'POST', body: JSON.stringify({ textQuery: 'CNG pump in Rajkot', pageSize: 5, regionCode: 'IN' }), ...fields(key) })).json()).places?.length);
    for (const t of out) { const id = `${s}:${TESTS[t.name]}`; fresh[id] = (fresh[id] || 0) + (id.endsWith('undefined') ? 0 : 1); if (t.ok) delete pause[id]; } delete fresh[`${s}:undefined`]; return out;
  }

  return {
    get provider() { return map(); }, get typeahead() { return search() !== 'free'; }, get chosen() { return cfg.map; }, tile, flush, test,
    /** Takes over the choice of the admin. A key from the admin wins over the one in .env. */
    use(c) { const was = map(); cfg = { ...c, keys: { ...base, ...c.keys } }; for (const s in KINDS) if (cfg.keys[s]?.key !== this.seen?.[s]) for (const k of KINDS[s]) { delete pause[`${s}:${k}`]; delete last[`${s}:${k}`]; } this.seen = Object.fromEntries(Object.keys(KINDS).map(s => [s, cfg.keys[s]?.key])); if (was !== map()) tiles.clear(); },
    /** Shows the result of a test on the page of the admin. */
    tested(s, tests) { for (const t of tests || []) { const k = TESTS[t.name]; if (k) last[`${s}:${k}`] = { ok: t.ok, seen: Date.now(), ...(t.error && { error: t.error }) }; } },
    /** Names and credit lines that have to be on the map. */
    credits() { const s = map(); return s === 'ola' ? { credit: 'Ola Maps, © OpenStreetMap contributors', mark: 'Ola Maps' } : s === 'google' ? { credit: `Google Maps, ${copyright(false)}`, mark: 'Google Maps', sat: `Google Maps, ${copyright(true)}` } : s === 'other' ? { credit: cfg.keys.other.credit, mark: '' } : null; },
    /** For the admin: which service is on, does its key work, how much is used. Never the key itself. */
    async status() { await ready().catch(() => {}); return { month: at, chosen: cfg.map, map: map(), search: search(), services: Object.keys(KINDS).map(s => { const k = cfg.keys[s]; return { service: s, name: NAMES[s], key: !!k?.key, hint: k?.hint || '', lost: !!k?.lost, env: !!k?.env, credit: k?.credit || '', limit: k?.limit || FREE_CALLS[s], use: KINDS[s].map(x => ({ kind: x, most: Math.min(k?.limit || FREE_CALLS[s], FREE_PART[`${s}:${x}`] || Infinity), n: count(`${s}:${x}`), ...last[`${s}:${x}`] })) }; }) }; },
    /** Suggestions by Google, without their place: that is asked when the customer chooses one. Null: ask the other services. */
    async google(q, near) { if (search() !== 'google') return null; const r = await ask('google', 'search', () => `${places}/v1/places:autocomplete`, { ...gAuto(q, near), with: gHead }); return r ? some(gHits(await r.json().catch(() => ({})))) : null; },
    async placeOf(pid) { const r = await ask('google', 'geocode', geoUrl(pid), { check: geoCheck }), at = r && (await r.json()).results?.[0]?.geometry?.location; return at ? { lat: at.lat, lng: at.lng } : null; },
    places: q => cached('p:' + q.toLowerCase(), async () => some(await find(q))
      || (await slow(() => j(`${nom}/search?format=jsonv2&countrycodes=in&limit=6&q=${encodeURIComponent(q)}`, { headers: head }))).map(p => ({ name: p.display_name.split(', ').slice(0, 3).join(', '), lat: +p.lat, lng: +p.lon }))),
    suggest: async q => !olaOn() && !photon ? [] : cached('s:' + q.toLowerCase(), async () => some(await find(q)) || (!photon ? null : fair(async () => ((await j(`${photon}/api?lang=en&limit=8&bbox=68,6,98,38&q=${encodeURIComponent(q)}`, { headers: head })).features || []).filter(f => f.properties?.countrycode === 'IN' && f.properties.name).slice(0, 6).map(({ properties: p, geometry: g }) => ({ name: [...new Set([p.name, p.city || p.district || p.county, p.state])].filter(Boolean).join(', '), lat: g.coordinates[1], lng: g.coordinates[0] }))))),
    /** Pumps by Ola near these points, and by Google in the box or along the road, when there are keys. [road] is a list of parts of the road. */
    async pumps(points, { box, near, road } = {}) {
      const byGoogle = map() === 'google' ? road ? Promise.all(road.flatMap(l => [['CNG pump', 3], ['compressed natural gas station', 1]].map(([w, n]) => googleFind({ searchAlongRouteParameters: { polyline: { encodedPolyline: encode(l) } } }, n, w)))) : Promise.all([box, near].filter(Boolean).flatMap(b => [['CNG pump', 3], ['compressed natural gas station', 1]].map(([w, n]) => googleFind({ locationRestriction: { rectangle: { low: { latitude: b[0], longitude: b[2] }, high: { latitude: b[1], longitude: b[3] } } } }, n, w)))) : [];
      const l = []; if (has('ola')) for (let i = 0; i < points.length; i += 5) l.push(...(await Promise.all(points.slice(i, i + 5).map(p => around(p[0], p[1])))).flat());
      const all = [...new Map([...(await byGoogle).flat(), ...l].map(p => [p.id, p])).values()]; return [...all.filter(p => !p.maybe), ...all.filter(p => p.maybe)];
    },
    seenId: pid => seenIds.has(pid),
    pump: pid => known.get(pid) || null,
    /** Every fuel station in India where OpenStreetMap says that it has CNG. */
    cng: env.OVERPASS_URL === 'off' ? null : async () => {
      const ask = '[out:json][timeout:170];area["ISO3166-1"="IN"][admin_level=2]->.i;(nwr["amenity"="fuel"]["fuel:cng"="yes"](area.i);nwr["amenity"="fuel"]["fuel:cng"!~"."]["name"~"CNG|Gujarat Gas|Mahanagar Gas|Indraprastha Gas|Sabarmati Gas|Adani Gas",i](area.i););out center tags;'; let last;
      for (const url of env.OVERPASS_URL ? [env.OVERPASS_URL] : ['https://overpass-api.de/api/interpreter', 'https://overpass.private.coffee/api/interpreter', 'https://overpass.kumi.systems/api/interpreter']) try {
        const r = await fetch(url, { method: 'POST', headers: { ...head, 'Content-Type': 'application/x-www-form-urlencoded' }, body: 'data=' + encodeURIComponent(ask), signal: AbortSignal.timeout(18e4) }); if (!r.ok) throw new Error(`${new URL(url).host} answered ${r.status}`); const d = await r.json(); if (d.remark) throw new Error(`${new URL(url).host}: ${d.remark}`);
        return d.elements.map(e => { const t = e.tags || {}, p = e.center || e, brand = t.brand || t.operator || ''; return { osm: e.type[0] + e.id, name: (t['name:en'] || t.name || (brand ? `${brand} CNG` : 'CNG pump')).slice(0, 80), brand: brand.slice(0, 60), address: [t['addr:street'], t['addr:city'] || t['addr:place']].filter(Boolean).join(', ').slice(0, 160), hours: (t.opening_hours || '').slice(0, 60), lat: p.lat, lng: p.lon }; }).filter(x => x.lat && x.lng);
      } catch (e) { last = e; } throw last;
    },
    reverse: (lat, lng) => cached(`r:${lat.toFixed(4)},${lng.toFixed(4)}`, async () => await read('geocode', `/places/v1/reverse-geocode?latlng=${lat},${lng}`, {}, d => d.results?.[0]?.formatted_address || null)
      || (await slow(() => j(`${nom}/reverse?format=jsonv2&zoom=16&lat=${lat}&lon=${lng}`, { headers: head }))).display_name?.split(', ').slice(0, 3).join(', ') || null),
    route: (a, b) => cached(`d2:${a.lat.toFixed(3)},${a.lng.toFixed(3)};${b.lat.toFixed(3)},${b.lng.toFixed(3)}`, async () => {
      const o = await read('routes', `/routing/v1/directions?origin=${a.lat},${a.lng}&destination=${b.lat},${b.lng}&overview=full`, { method: 'POST' }, d => { const r = d.routes[0], pts = decode(r.overview_polyline?.points || r.overview_polyline), sum = k => r.legs.reduce((s, x) => s + x[k], 0), km = sum('distance') / 1000; return pts.length > 1 && km > 0 ? { pts, km: Math.round(km), min: Math.round(sum('duration') / 60), src: 'ola' } : null; }); if (o) return o;
      const r = (await j(`${osrm}/route/v1/driving/${a.lng},${a.lat};${b.lng},${b.lat}?overview=full&geometries=geojson`, { headers: head })).routes?.[0]; if (!r) throw new Error('No road route found');
      return { pts: r.geometry.coordinates.map(c => [c[1], c[0]]), km: Math.round(r.distance / 1000), min: Math.round(r.duration / 60), src: 'osrm' };
    }),
  };
}
