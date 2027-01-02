import { COMPANIES, companyOf } from './companies.js';
// CNG pumps: where they are (OpenStreetMap, drivers, the admin) and whether they have gas (drivers).
const HOUR = 36e5, DAY = 864e5, FRESH = 3 * HOUR, WAITS = [0, 10, 30, 60];

export function createCng({ fail, str, id, D, km, project, settings, tellAdmins, notify, log, limit, roadRoute, place, maps, db, dev }) {
  const now = () => Date.now(), num = (v, m) => { const n = Number(v); return v !== null && v !== '' && Number.isFinite(n) ? n : fail(400, m); };
  const spot = q => { const lat = num(q.lat, 'Choose the place on the map.'), lng = num(q.lng, 'Choose the place on the map.'); if (!(lat > 6 && lat < 38 && lng > 67 && lng < 98)) fail(400, 'This place is outside India.'); return { lat, lng }; };
  const driver = async (c, u) => { if (!(await settings(c)).cng && !u.admin) fail(403, 'CNG pumps are off right now.'); if (!u.admin && !await c.one("select 1 from drivers where id=$1 and status<>'deleted'", [u.id])) fail(403, 'This page is for drivers.'); };
  const working = async (c, u) => { await driver(c, u); if (!u.admin && !await c.one("select 1 from drivers where id=$1 and status='approved'", [u.id])) fail(403, 'You can do this after your papers are approved.'); };

  /** Adds the last word of drivers: gas and queue count for 3 hours, the price for 14 days. */
  async function told(c, l) {
    if (!l.length) return []; const ids = l.map(x => x.id);
    const gas = Object.fromEntries((await c.q(`select distinct on (r.cng) r.cng, r.gas, r.wait, r.at, split_part(u.name,' ',1) by from cng_reports r join users u on u.id=r.driver_id where r.cng = any($1) and r.at > $2 and r.gas is not null order by r.cng, r.at desc`, [ids, D(now() - FRESH)])).map(r => [r.cng, r]));
    const price = Object.fromEntries((await c.q('select distinct on (cng) cng, price::float8 price, at from cng_reports where cng = any($1) and price is not null and at > $2 order by cng, at desc', [ids, D(now() - 14 * DAY)])).map(r => [r.cng, r]));
    const rated = Object.fromEntries((await c.q('select cng, round(avg(stars),1)::float8 stars, count(*) n from cng_reviews where cng = any($1) group by cng', [ids])).map(r => [r.cng, r]));
    return l.map(x => { const g = gas[x.id], p = price[x.id], r = rated[x.id]; return { id: x.id, maybe: !!x.maybe && !g && !p, company: companyOf(x), stars: r?.stars ?? null, reviews: r?.n || 0, name: x.name, brand: x.brand, address: x.also ? [x.also, x.address].filter(Boolean).join(', ').slice(0, 200) : x.address, hours: x.hours, lat: x.lat, lng: x.lng, km: x.km, along: x.along, off: x.off, report: g ? { gas: g.gas, wait: g.wait, at: g.at, by: g.by } : null, price: p ? { rs: p.price, at: p.at } : null }; });
  }
  /** Names of the companies, and the pictures that the admin uploaded for them. */
  const companies = async c => { const f = Object.fromEntries((await c.q('select company, file from cng_logos')).map(r => [r.company, r.file])); return Object.fromEntries(Object.entries(COMPANIES).map(([k, [name]]) => [k, { name, logo: f[k] || null }])); };
  const box = (c, a, b, x, y) => c.q("select * from cng where status='live' and lat between $1 and $2 and lng between $3 and $4 limit 3000", [a, b, x, y]);

  /** Points on the road, one about every [step] km, and always both ends. */
  function steps(pts, step, most) {
    const sum = [0]; for (let i = 1; i < pts.length; i++) sum.push(sum[i - 1] + km(pts[i - 1], pts[i])); const total = sum.at(-1), n = Math.min(most, Math.max(1, Math.ceil(total / step))), out = [pts[0]]; let i = 1;
    for (let k = 1; k <= n; k++) { const at = total * k / n; while (i < pts.length - 1 && sum[i] < at) i++; const len = sum[i] - sum[i - 1] || 1, f = Math.min(1, Math.max(0, (at - sum[i - 1]) / len)); out.push([pts[i - 1][0] + (pts[i][0] - pts[i - 1][0]) * f, pts[i - 1][1] + (pts[i][1] - pts[i - 1][1]) * f]); } return out;
  }
  /** Adds pumps that Ola Maps and Google know, but not where we have a pump ourselves within 300 metres, also when the admin hides it. */
  /** Pumps that are not sure to have CNG come only when the admin wants all, or for his own check. */
  async function withOla(c, own, points, a, b, x, y, { road, near, check } = {}) {
    const found = await maps.pumps?.(points, { box: [a, b, x, y], near, road }).catch(e => { console.error('pumps:', e.message); return []; }) || [], all = check || (await settings(c)).cngAll;
    const marks = new Map((await c.q('select id, has from cng_marks where id = any($1)', [[...own, ...found].map(p => p.id)])).map(r => [r.id, r.has])); if (!check) own = own.filter(p => marks.get(p.id) !== false);
    const more = found.filter(p => check || marks.get(p.id) !== false).map(p => marks.has(p.id) ? { ...p, maybe: !marks.get(p.id), mark: marks.get(p.id) } : p).sort((p, q) => !!p.maybe - !!q.maybe); if (!more.length) return own;
    const ours = await c.q('select lat, lng from cng where lat between $1 and $2 and lng between $3 and $4', [a - .01, b + .01, x - .01, y + .01]), out = [...own], mine = new Map(out.map((p, i) => [p.id, i])), live = [];
    for (const p of more) if (mine.has(p.id)) { const i = mine.get(p.id); if (p.id.startsWith('g-')) out[i] = { ...out[i], name: p.name, address: p.address, lat: p.lat, lng: p.lng }; } else if (p.lat >= a && p.lat <= b && p.lng >= x && p.lng <= y && !ours.some(o => km([o.lat, o.lng], [p.lat, p.lng]) < .3) ) {
      // A gas company and the petrol pump it stands on are one place. Both names stay, because drivers know either.
      const same = live.find(o => km([o.lat, o.lng], [p.lat, p.lng]) < .15); if (!same) live.push({ brand: '', hours: '', ...p }); else if (!same.also && p.name.toLowerCase() !== same.name.toLowerCase()) same.also = p.name;
    } return [...out, ...live.filter(p => all || !p.maybe)];
  }
  /** A pump on our own list. One by Ola joins it when somebody says something about it. */
  async function pumpOf(c, pid, at) {
    const gone = () => fail(404, 'This pump is not on the list any more. Look again.'); let x = await c.one('select * from cng where id=$1', [pid]); if (x) return x.status === 'live' ? x : gone(); // Google does not let us keep its places. We keep the id and where the driver stood.
    if (pid.startsWith('g-') && maps.seenId?.(pid)) { if (!at) fail(409, 'Turn on your location and tell us when you are at the pump.'); await c.q("insert into cng(id,name,lat,lng,source) values($1,'CNG pump',$2,$3,'driver') on conflict(id) do nothing", [pid, at.lat, at.lng]); return c.one('select * from cng where id=$1', [pid]); }
    const p = pid.startsWith('ola-') && maps.pump?.(pid); if (!p) gone();
    await c.q("insert into cng(id,name,address,lat,lng,source) values($1,$2,$3,$4,$5,'ola') on conflict(id) do nothing", [pid, p.name, p.address, p.lat, p.lng]); return c.one('select * from cng where id=$1', [pid]);
  }

  /** Pumps close to a road, in the order in which the car passes them. */
  async function along(route, check) {
      const la = route.pts.map(p => p[0]), ln = route.pts.map(p => p[1]), l = [], near = route.src === 'local' ? 15 : route.src === 'estimate' ? 8 : 3;
      const len = route.pts.reduce((n, p, i) => i ? n + km(route.pts[i - 1], p) : 0, 0), parts = Math.min(8, Math.max(1, Math.ceil(len / 60))), fine = steps(route.pts, .8, 900), size = Math.ceil(fine.length / parts), road = Array.from({ length: parts }, (_, i) => fine.slice(i * size, (i + 1) * size + 1)).filter(l => l.length > 1);
      const e = [Math.min(...la) - .15, Math.max(...la) + .15, Math.min(...ln) - .15, Math.max(...ln) + .15];
      for (const x of await withOla(db, await box(db, ...e), steps(route.pts, 28, 28), ...e, { road, check })) { const p = project([x.lat, x.lng], route.pts); if (p.off <= (x.maybe ? 1 : near)) l.push({ ...x, off: Math.round(p.off * 10) / 10, along: Math.round(p.total ? route.km * p.along / p.total : 0) }); }
      return l.sort((a, b) => a.along - b.along);
  }

  const A = {
    async 'cng.near'(c, q, u) {
      await driver(c, u); const p = spot(q), e = [p.lat - .75, p.lat + .75, p.lng - .8, p.lng + .8]; await limit('cn' + u.id, 120, HOUR);
      const l = (await withOla(c, await box(c, ...e), [[0, 0], [.35, 0], [-.35, 0], [0, .37], [0, -.37]].map(([a, b]) => [p.lat + a, p.lng + b]), ...e, { near: [p.lat - .2, p.lat + .2, p.lng - .21, p.lng + .21] })).map(x => ({ ...x, km: Math.round(km([p.lat, p.lng], [x.lat, x.lng]) * 10) / 10 })).filter(x => x.km <= 80).sort((a, b) => a.km - b.km).slice(0, 100);
      return { list: await told(c, l), companies: await companies(c) };
    },
    /** Pumps within 3 km of the road, in the order in which the car passes them. */
    async 'cng.route'(_c, q, u) {
      await driver(db, u); let route;
      if (q.bookingId) { const b = await db.one('select t.route from bookings b join trips t on t.id=b.trip_id where b.id=$1 and (b.driver_id=$2 or $3)', [String(q.bookingId), u.id, !!u.admin]) || fail(404, 'Booking not found.'); route = b.route; } else { await limit('cr' + u.id, 60, HOUR); route = await roadRoute(place(q.from, 'where you start'), place(q.to, 'where you go')); }
      return { route, list: await told(db, (await along(route)).slice(0, 160)), companies: await companies(db) };
    },
    async 'cng.report'(c, q, u) {
      await working(c, u); const x = await pumpOf(c, String(q.id || ''), q.lat != null ? spot(q) : null);
      if (typeof q.gas !== 'boolean') fail(400, 'Say if the pump has gas.'); const wait = q.gas ? WAITS.includes(q.wait) ? q.wait : fail(400, 'Say how long the line is.') : null, price = q.price == null || q.price === '' ? null : num(q.price, 'Enter the price for one kg.'); if (price !== null && !(price >= 20 && price <= 300)) fail(400, 'Enter the price for one kg, like 82.50.');
      if (q.lat != null && km([num(q.lat), num(q.lng)], [x.lat, x.lng]) > 5 && !dev) fail(409, 'You are far from this pump. Tell others when you are there.');
      await limit('cg' + u.id, 30, HOUR); await c.q("delete from cng_reports where cng=$1 and driver_id=$2 and at > now() - interval '15 minutes'", [x.id, u.id]); await c.q('insert into cng_reports(cng,driver_id,gas,wait,price) values($1,$2,$3,$4,$5)', [x.id, u.id, q.gas, wait, price]); return (await told(c, [x]))[0];
    },
    /** Everything drivers said about one pump. A pump that nobody spoke about yet has nothing. */
    async 'cng.info'(c, q, u) {
      await driver(c, u); const pid = String(q.id || ''), x = await c.one('select * from cng where id=$1', [pid]); if (!x) return { pump: null, reviews: [], prices: [], mine: null, count: 0, stars: null };
      const l = await c.q("select r.stars, r.text, r.at, r.driver_id, split_part(u.name,' ',1) by from cng_reviews r join users u on u.id=r.driver_id where r.cng=$1 order by (r.text<>'') desc, r.at desc limit 50", [pid]), n = await c.one('select count(*) n, round(avg(stars),1)::float8 stars from cng_reviews where cng=$1', [pid]), m = l.find(r => r.driver_id === u.id) || await c.one('select stars, text from cng_reviews where cng=$1 and driver_id=$2', [pid, u.id]);
      const prices = await c.q("select r.price::float8 rs, r.at, split_part(u.name,' ',1) by from cng_reports r join users u on u.id=r.driver_id where r.cng=$1 and r.price is not null order by r.at desc limit 5", [pid]);
      return { pump: (await told(c, [x]))[0], count: n.n, stars: n.stars, mine: m ? { stars: m.stars, text: m.text } : null, prices, reviews: l.map(r => ({ stars: r.stars, text: r.text, at: r.at, by: r.by, me: r.driver_id === u.id })) };
    },
    async 'cng.review'(c, q, u) {
      await working(c, u); const stars = Number(q.stars), text = String(q.text || '').trim().slice(0, 300); if (!Number.isInteger(stars) || stars < 1 || stars > 5) fail(400, 'Choose 1 to 5 stars.'); await limit('cv' + u.id, 20, DAY);
      const x = await pumpOf(c, String(q.id || ''), q.lat != null ? spot(q) : null); await c.q('insert into cng_reviews(cng,driver_id,stars,text) values($1,$2,$3,$4) on conflict(cng,driver_id) do update set stars=excluded.stars, text=excluded.text, at=now()', [x.id, u.id, stars, text]); return {};
    },
    /** The price is still right, or it is a new one. Nothing is said about gas. */
    async 'cng.price'(c, q, u) {
      await working(c, u); const price = num(q.price, 'Enter the price for one kg.'); if (!(price >= 20 && price <= 300)) fail(400, 'Enter the price for one kg, like 82.50.'); await limit('cg' + u.id, 30, HOUR);
      const x = await pumpOf(c, String(q.id || ''), q.lat != null ? spot(q) : null); await c.q("delete from cng_reports where cng=$1 and driver_id=$2 and gas is null and at > now() - interval '15 minutes'", [x.id, u.id]); await c.q('insert into cng_reports(cng,driver_id,price) values($1,$2,$3)', [x.id, u.id, price]); return {};
    },
    async 'cng.add'(c, q, u) {
      await working(c, u); const p = spot(q), name = str(q.name, 'the name of the pump', 3, 80); await limit('ca' + u.id, 10, DAY);
      if ((await box(c, p.lat - .002, p.lat + .002, p.lng - .002, p.lng + .002)).length) fail(409, 'This pump is already on the map.');
      await c.q("insert into cng(id,name,address,lat,lng,source,status,added_by,edited) values($1,$2,$3,$4,$5,'driver','pending',$6,true)", [id(), name, String(q.address || '').trim().slice(0, 160), p.lat, p.lng, u.id]); await tellAdmins(c, `${u.name} added a CNG pump: ${name}.`, { view: 'acng' }); return {};
    },
    async 'cng.problem'(c, q, u) { await working(c, u); await limit('cp' + u.id, 20, DAY); const why = { closed: 'Closed for good', place: 'Wrong place on the map', nocng: 'No CNG here' }[q.why] || fail(400, 'Choose what is wrong.'); if (String(q.id).startsWith('g-') && !await c.one('select 1 from cng where id=$1', [q.id])) { await tellAdmins(c, `A CNG pump of Google Maps: ${why.toLowerCase()}, says ${u.name}. Report it to Google in its app.`, { view: 'acng' }); return {}; } const x = await pumpOf(c, String(q.id || '')); await c.q('update cng set flag=$2 where id=$1', [x.id, `${why}, says ${u.name}`]); await tellAdmins(c, `CNG pump ${x.name}: ${why.toLowerCase()}.`, { view: 'acng' }); return {}; },
    async 'admin.cng'(c, q) {
      const s = await c.one('select cng_at, cng_error from settings where id=1'), st = ['live', 'pending', 'closed', 'flag'].includes(q.status) ? q.status : 'live', like = `%${String(q.q || '').trim().replace(/[%_\\]/g, '')}%`, count = await c.one("select count(*) filter (where status='live') live, count(*) filter (where status='pending') pending, count(*) filter (where flag is not null and status='live') flag from cng");
      const l = await c.q(`select g.*, u.name who from cng g left join users u on u.id=g.added_by where ${st === 'flag' ? "g.flag is not null and g.status='live' and $1::text is not null" : 'g.status=$1'} and (g.name ilike $2 or g.address ilike $2 or g.brand ilike $2) order by g.at desc, g.name limit 300`, [st, like]), t = Object.fromEntries((await told(c, l)).map(x => [x.id, x]));
      return { at: s.cng_at, error: s.cng_error, count, list: l.map(x => ({ ...t[x.id], source: x.source, status: x.status, flag: x.flag, who: x.who })) };
    },
    async 'admin.cng.save'(c, q, u) {
      const p = spot(q), name = str(q.name, 'the name of the pump', 3, 80), status = ['live', 'closed'].includes(q.status) ? q.status : 'live', f = [name, String(q.address || '').trim().slice(0, 160), String(q.hours || '').trim().slice(0, 60), p.lat, p.lng, status];
      if (q.id) { const old = await c.one('select * from cng where id=$1 for update', [String(q.id)]) || fail(404, 'Pump not found.'); await c.q('update cng set name=$2,address=$3,hours=$4,lat=$5,lng=$6,status=$7,edited=true,flag=null where id=$1', [old.id, ...f]); if (old.status === 'pending' && old.added_by) await notify(c, old.added_by, status === 'live' ? `Thank you. ${name} is on the CNG map now.` : `We did not add ${name} to the CNG map.`); }
      else await c.q("insert into cng(id,name,address,hours,lat,lng,status,source,edited) values($1,$2,$3,$4,$5,$6,$7,'admin',true)", [id(), ...f]);
      await log(c, u, q.id ? 'Changed CNG pump' : 'Added CNG pump', name, status === 'closed' ? 'not shown' : ''); return {};
    },
    /** For the admin: every pump on a road that Google knows, also those without the word CNG, so that he can say which ones have it. */
    async 'admin.cng.check'(_c, q, u) {
      await limit('ck' + u.id, 40, HOUR); const l = await along(await roadRoute(place(q.from, 'where the road starts'), place(q.to, 'where the road ends')), true), gone = new Set((await db.q("select id from cng where status<>'live'")).map(r => r.id));
      return { sure: l.filter(x => !x.maybe && x.mark === undefined).length, list: l.filter(x => (x.maybe || x.mark !== undefined) && !gone.has(x.id)).slice(0, 200).map(x => ({ id: x.id, name: x.name, address: x.address, lat: x.lat, lng: x.lng, along: x.along, mark: x.mark ?? null })) };
    },
    /** Only the id of the place is kept, and if it has CNG. */
    async 'admin.cng.mark'(c, q, u) {
      const pid = String(q.id || ''); if (!/^(g|ola)-[\w-]{3,300}$/.test(pid)) fail(400, 'Unknown pump.');
      if (q.has == null) await c.q('delete from cng_marks where id=$1', [pid]); else await c.q('insert into cng_marks(id,has,by) values($1,$2,$3) on conflict(id) do update set has=excluded.has, by=excluded.by, at=now()', [pid, !!q.has, u.id]);
      await log(c, u, q.has == null ? 'Took back a CNG check' : q.has ? 'Pump has CNG' : 'Pump has no CNG', String(q.name || '').slice(0, 80)); return {};
    },
    async 'admin.cng.reviews'(c) { return c.q('select r.cng, r.driver_id, r.stars, r.text, r.at, g.name pump, g.address, u.name driver from cng_reviews r join cng g on g.id=r.cng join users u on u.id=r.driver_id order by r.at desc limit 200'); },
    async 'admin.cng.review.delete'(c, q, u) { const r = await c.one('delete from cng_reviews where cng=$1 and driver_id=$2 returning text', [String(q.cng || ''), String(q.driver || '')]) || fail(404, 'This review is already gone.'); await log(c, u, 'Deleted pump review', null, r.text); return {}; },
    async 'admin.cng.companies'(c) { return companies(c); },
    /** A picture for a company, or none: then the app shows its short name. */
    async 'admin.cng.logo'(c, q, u) {
      const k = Object.hasOwn(COMPANIES, q.company) ? q.company : fail(400, 'Unknown company.'), old = await c.one('delete from cng_logos where company=$1 returning file', [k]);
      if (q.file) { const f = await c.one("select id from files where id=$1 and owner=$2 and type in ('image/png','image/jpeg','image/webp') and length(bytes) <= 512000", [String(q.file), u.id]) || fail(400, 'Use a PNG, JPG or WebP picture up to 500 KB.'); await c.q('insert into cng_logos(company,file) values($1,$2)', [k, f.id]); }
      if (old && old.file !== q.file) await c.q('delete from files where id=$1', [old.file]); await log(c, u, q.file ? 'Changed company icon' : 'Removed company icon', COMPANIES[k][0]); return companies(c);
    },
    /** Many pumps at once: one line for each, "name, latitude, longitude". */
    async 'admin.cng.bulk'(c, q, u) {
      const lines = String(q.text || '').split('\n').map(x => x.trim()).filter(Boolean); if (!lines.length) fail(400, 'Enter one pump in each line.'); if (lines.length > 300) fail(400, 'At most 300 lines at once.'); let n = 0, same = 0;
      for (const [i, t] of lines.entries()) {
        const m = /^(.{3,240}?)[,;\t ]+(-?\d{1,2}\.\d{3,})[,;\t ]+(-?\d{1,3}\.\d{3,})$/.exec(t); if (!m) fail(400, `Line ${i + 1} is not right. Write: name, latitude, longitude`); let p; try { p = spot({ lat: m[2], lng: m[3] }); } catch { fail(400, `Line ${i + 1}: this place is outside India.`); }
        if ((await c.q("select lat, lng from cng where status<>'closed' and lat between $1 and $2 and lng between $3 and $4", [p.lat - .003, p.lat + .003, p.lng - .003, p.lng + .003])).some(o => km([o.lat, o.lng], [p.lat, p.lng]) < .15)) { same++; continue; }
        const [name, ...rest] = m[1].split(','); await c.q("insert into cng(id,name,address,lat,lng,source,edited) values($1,$2,$3,$4,$5,'admin',true)", [id(), name.trim().slice(0, 80), rest.join(',').trim().slice(0, 160), p.lat, p.lng]); n++;
      }
      await log(c, u, 'Added CNG pumps', null, `${n} from a list`); return { added: n, same };
    },
    async 'admin.cng.import'(_c, _q, u) { await limit('ci' + u.id, 5, HOUR); let n; try { n = await load(); } catch (e) { fail(502, `The free map service is busy (${e.message}). We try again by ourselves every 10 minutes.`); } await log(db, u, 'Updated CNG pumps', null, `${n} from OpenStreetMap`); return { count: n }; },
  };

  /** Takes all CNG pumps of India from OpenStreetMap. What drivers or the admin changed stays as it is. */
  async function load() {
    await db.q('update settings set cng_try=now() where id=1');
    try {
      const l = await maps.cng(); if (l.length < 1) throw new Error('empty answer');
      await db.tx(async c => {
        for (let i = 0; i < l.length; i += 400) { const p = l.slice(i, i + 400); await c.q(`insert into cng(id,osm,name,brand,address,hours,lat,lng,source) select 'o'||x.osm, x.osm, x.name, x.brand, x.address, x.hours, x.lat, x.lng, 'osm' from jsonb_to_recordset($1::jsonb) x(osm text, name text, brand text, address text, hours text, lat float8, lng float8)
          on conflict (osm) do update set name=excluded.name, brand=excluded.brand, address=excluded.address, hours=excluded.hours, lat=excluded.lat, lng=excluded.lng, status='live' where not cng.edited`, [JSON.stringify(p)]); }
        const had = (await c.one("select count(*) n from cng where source='osm'")).n; if (l.length > had * .7) await c.q("update cng set status='closed' where source='osm' and not edited and not osm = any($1)", [l.map(x => x.osm)]); // gone from the map there
        await c.q('update settings set cng_at=now(), cng_error=null where id=1');
      }); return l.length;
    } catch (e) { await db.q('update settings set cng_error=$1 where id=1', [String(e.message).slice(0, 200)]); throw e; }
  }
  /** Once a week. After a busy answer again in 10 minutes. */
  async function sync() { if (!maps.cng) return; const s = await db.one("select 1 from settings where id=1 and cng and (cng_at is null or cng_at < now() - interval '7 days') and (cng_try is null or cng_try < now() - interval '9 minutes')"); if (s) await load(); }
  return { A, sync, sweep: c => c.q("delete from cng_reports where at < now() - interval '30 days'") };
}
