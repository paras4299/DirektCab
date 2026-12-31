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
    const gas = Object.fromEntries((await c.q(`select distinct on (r.cng) r.cng, r.gas, r.wait, r.at, split_part(u.name,' ',1) by from cng_reports r join users u on u.id=r.driver_id where r.cng = any($1) and r.at > $2 order by r.cng, r.at desc`, [ids, D(now() - FRESH)])).map(r => [r.cng, r]));
    const price = Object.fromEntries((await c.q('select distinct on (cng) cng, price::float8 price, at from cng_reports where cng = any($1) and price is not null and at > $2 order by cng, at desc', [ids, D(now() - 14 * DAY)])).map(r => [r.cng, r]));
    return l.map(x => { const g = gas[x.id], p = price[x.id]; return { id: x.id, name: x.name, brand: x.brand, address: x.address, hours: x.hours, lat: x.lat, lng: x.lng, km: x.km, along: x.along, off: x.off, report: g ? { gas: g.gas, wait: g.wait, at: g.at, by: g.by } : null, price: p ? { rs: p.price, at: p.at } : null }; });
  }
  const box = (c, a, b, x, y) => c.q("select * from cng where status='live' and lat between $1 and $2 and lng between $3 and $4 limit 3000", [a, b, x, y]);

  const A = {
    async 'cng.near'(c, q, u) {
      await driver(c, u); const p = spot(q), l = (await box(c, p.lat - .75, p.lat + .75, p.lng - .8, p.lng + .8)).map(x => ({ ...x, km: Math.round(km([p.lat, p.lng], [x.lat, x.lng]) * 10) / 10 })).filter(x => x.km <= 80).sort((a, b) => a.km - b.km).slice(0, 60);
      return { list: await told(c, l) };
    },
    /** Pumps within 3 km of the road, in the order in which the car passes them. */
    async 'cng.route'(_c, q, u) {
      await driver(db, u); let route;
      if (q.bookingId) { const b = await db.one('select t.route from bookings b join trips t on t.id=b.trip_id where b.id=$1 and (b.driver_id=$2 or $3)', [String(q.bookingId), u.id, !!u.admin]) || fail(404, 'Booking not found.'); route = b.route; } else { await limit('cr' + u.id, 60, HOUR); route = await roadRoute(place(q.from, 'where you start'), place(q.to, 'where you go')); }
      const la = route.pts.map(p => p[0]), ln = route.pts.map(p => p[1]), l = [], near = route.src === 'local' ? 15 : route.src === 'estimate' ? 8 : 3;
      for (const x of await box(db, Math.min(...la) - .15, Math.max(...la) + .15, Math.min(...ln) - .15, Math.max(...ln) + .15)) { const p = project([x.lat, x.lng], route.pts); if (p.off <= near) l.push({ ...x, off: Math.round(p.off * 10) / 10, along: Math.round(p.total ? route.km * p.along / p.total : 0) }); }
      l.sort((a, b) => a.along - b.along); return { route, list: await told(db, l.slice(0, 120)) };
    },
    async 'cng.report'(c, q, u) {
      await working(c, u); const x = await c.one("select * from cng where id=$1 and status='live'", [String(q.id || '')]) || fail(404, 'This pump is not on the list any more.');
      if (typeof q.gas !== 'boolean') fail(400, 'Say if the pump has gas.'); const wait = q.gas ? WAITS.includes(q.wait) ? q.wait : fail(400, 'Say how long the line is.') : null, price = q.price == null || q.price === '' ? null : num(q.price, 'Enter the price for one kg.'); if (price !== null && !(price >= 20 && price <= 300)) fail(400, 'Enter the price for one kg, like 82.50.');
      if (q.lat != null && km([num(q.lat), num(q.lng)], [x.lat, x.lng]) > 5 && !dev) fail(409, 'You are far from this pump. Tell others when you are there.');
      await limit('cg' + u.id, 30, HOUR); await c.q("delete from cng_reports where cng=$1 and driver_id=$2 and at > now() - interval '15 minutes'", [x.id, u.id]); await c.q('insert into cng_reports(cng,driver_id,gas,wait,price) values($1,$2,$3,$4,$5)', [x.id, u.id, q.gas, wait, price]); return (await told(c, [x]))[0];
    },
    async 'cng.add'(c, q, u) {
      await working(c, u); const p = spot(q), name = str(q.name, 'the name of the pump', 3, 80); await limit('ca' + u.id, 10, DAY);
      if ((await box(c, p.lat - .002, p.lat + .002, p.lng - .002, p.lng + .002)).length) fail(409, 'This pump is already on the map.');
      await c.q("insert into cng(id,name,address,lat,lng,source,status,added_by,edited) values($1,$2,$3,$4,$5,'driver','pending',$6,true)", [id(), name, String(q.address || '').trim().slice(0, 160), p.lat, p.lng, u.id]); await tellAdmins(c, `${u.name} added a CNG pump: ${name}.`, { view: 'acng' }); return {};
    },
    async 'cng.problem'(c, q, u) { await working(c, u); await limit('cp' + u.id, 20, DAY); const why = { closed: 'Closed for good', place: 'Wrong place on the map', nocng: 'No CNG here' }[q.why] || fail(400, 'Choose what is wrong.'); const x = await c.one("update cng set flag=$2 where id=$1 and status='live' returning name", [String(q.id || ''), `${why}, says ${u.name}`]) || fail(404, 'This pump is not on the list any more.'); await tellAdmins(c, `CNG pump ${x.name}: ${why.toLowerCase()}.`, { view: 'acng' }); return {}; },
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
