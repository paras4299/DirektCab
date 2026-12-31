// Address search and road routes. Ola Maps when OLA_MAPS_KEY is set, OpenStreetMap services otherwise.
const T = 8000;
const j = async (url, o = {}) => { const r = await fetch(url, { ...o, signal: AbortSignal.timeout(T) }); if (!r.ok) throw new Error(`${new URL(url).host} answered ${r.status}`); return r.json(); };
export function decode(s) { const out = []; let i = 0, a = 0, b = 0; while (i < s.length) { for (const k of [0, 1]) { let sh = 0, r = 0, c; do { c = s.charCodeAt(i++) - 63; r |= (c & 31) << sh; sh += 5; } while (c >= 32); const d = r & 1 ? ~(r >> 1) : r >> 1; k ? b += d : a += d; } out.push([a / 1e5, b / 1e5]); } return out; }
export function createMaps(env, cache) {
  const key = env.OLA_MAPS_KEY, ola = env.OLA_URL || 'https://api.olamaps.io', osrm = env.OSRM_URL || 'https://router.project-osrm.org', nom = env.NOMINATIM_URL || 'https://nominatim.openstreetmap.org';
  const head = { 'User-Agent': `DirektCab/1.0 (${env.CONTACT_EMAIL || 'contact not set'})`, 'X-Request-Id': crypto.randomUUID() };
  // Nominatim allows one request a second at most, for all users together.
  let gate = Promise.resolve(); const slow = f => { const p = gate.then(f); gate = p.catch(() => {}).then(() => new Promise(r => setTimeout(r, 1100))); return p; };
  // Suggestions while typing come from Photon. Its free server asks for fair use: one call a second for all users, everything is kept, and a busy moment gives no suggestions instead of a queue.
  const photon = env.PHOTON_URL === 'off' ? null : env.PHOTON_URL || 'https://photon.komoot.io'; let waiting = 0, turn = Promise.resolve();
  const fair = f => { if (waiting > 3) return Promise.resolve(null); waiting++; const p = turn.then(f).finally(() => waiting--); turn = p.catch(() => {}).then(() => new Promise(r => setTimeout(r, env.PHOTON_URL ? 50 : 1000))); return p; };
  const cached = async (k, f) => { const h = await cache.get(k); if (h) return h; const v = await f(); if (v != null) await cache.put(k, v); return v; };
  return {
    provider: key ? 'ola' : 'osm',
    places: q => cached('p:' + q.toLowerCase(), async () => key
      ? ((await j(`${ola}/places/v1/autocomplete?input=${encodeURIComponent(q)}&api_key=${key}`, { headers: head })).predictions || []).filter(p => p.geometry?.location).slice(0, 6).map(p => ({ name: p.description, lat: p.geometry.location.lat, lng: p.geometry.location.lng }))
      : (await slow(() => j(`${nom}/search?format=jsonv2&countrycodes=in&limit=6&q=${encodeURIComponent(q)}`, { headers: head }))).map(p => ({ name: p.display_name.split(', ').slice(0, 3).join(', '), lat: +p.lat, lng: +p.lon }))),
    suggest: q => key ? null : !photon ? [] : cached('s:' + q.toLowerCase(), () => fair(async () => ((await j(`${photon}/api?lang=en&limit=8&bbox=68,6,98,38&q=${encodeURIComponent(q)}`, { headers: head })).features || []).filter(f => f.properties?.countrycode === 'IN' && f.properties.name).slice(0, 6).map(({ properties: p, geometry: g }) => ({ name: [...new Set([p.name, p.city || p.district || p.county, p.state])].filter(Boolean).join(', '), lat: g.coordinates[1], lng: g.coordinates[0] })))),
    reverse: (lat, lng) => cached(`r:${lat.toFixed(4)},${lng.toFixed(4)}`, async () => key
      ? (await j(`${ola}/places/v1/reverse-geocode?latlng=${lat},${lng}&api_key=${key}`, { headers: head })).results?.[0]?.formatted_address || null
      : (await slow(() => j(`${nom}/reverse?format=jsonv2&zoom=16&lat=${lat}&lon=${lng}`, { headers: head }))).display_name?.split(', ').slice(0, 3).join(', ') || null),
    route: (a, b) => cached(`d:${a.lat.toFixed(3)},${a.lng.toFixed(3)};${b.lat.toFixed(3)},${b.lng.toFixed(3)}`, async () => {
      if (key) { const r = (await j(`${ola}/routing/v1/directions?origin=${a.lat},${a.lng}&destination=${b.lat},${b.lng}&api_key=${key}`, { method: 'POST', headers: head })).routes?.[0]; if (!r) throw new Error('No road route found'); const l = r.legs, line = r.overview_polyline?.points || r.overview_polyline; return { pts: decode(line), km: Math.round(l.reduce((s, x) => s + x.distance, 0) / 1000), min: Math.round(l.reduce((s, x) => s + x.duration, 0) / 60), src: 'ola' }; }
      const r = (await j(`${osrm}/route/v1/driving/${a.lng},${a.lat};${b.lng},${b.lat}?overview=simplified&geometries=geojson`, { headers: head })).routes?.[0]; if (!r) throw new Error('No road route found');
      return { pts: r.geometry.coordinates.map(c => [c[1], c[0]]), km: Math.round(r.distance / 1000), min: Math.round(r.duration / 60), src: 'osrm' };
    }),
  };
}
