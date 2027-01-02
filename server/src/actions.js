// DirektCab rules. Every action runs in one database transaction unless it is marked "outside".
import { km, project, thin, match, istDay } from './geo.js'; import { createCalls } from './calls.js'; import { createControl } from './control.js'; import { createCng } from './cng.js';
// Runs on Node, and in the browser preview, so it uses only the standard Web Crypto.
const randomInt = n => crypto.getRandomValues(new Uint32Array(1))[0] % n;
const newToken = () => btoa(String.fromCharCode(...crypto.getRandomValues(new Uint8Array(32)))).replace(/[+/=]/g, c => ({ '+': '-', '/': '_', '=': '' })[c]);

export class AppError extends Error { constructor(status, msg) { super(msg); this.status = status; } }
const fail = (s, m) => { throw new AppError(s, m); };
const DAY = 864e5, MIN = 6e4, HOUR = 36e5, now = () => Date.now(), D = ms => new Date(ms);
export const DOCS = { licence: 'Driving licence', rc: 'Registration certificate (RC)', permit: 'Commercial permit', insurance: 'Car insurance', police: 'Police verification', aadhaar: 'Aadhaar card with the first 8 digits hidden' };
export const CAR_PHOTOS = { front: 'Car from the front', inside: 'Seats and inside', boot: 'Boot space' }, CAR_TYPES = { hatchback: 'Hatchback', sedan: 'Sedan', suv: 'SUV or 7-seater', tempo: 'Tempo traveller' };
// Usual one-way rates per km in rupees, used until enough of our own drivers have filled in theirs.
const RATES = { hatchback: [10, 14], sedan: [11, 15], suv: [15, 22], tempo: [20, 28] };
const LIVE = ['confirmed', 'arrived', 'live'], OPEN = ['requested', 'countered'];
const id = (n = 12) => { const a = 'abcdefghjkmnpqrstuvwxyz23456789'; return Array.from({ length: n }, () => a[randomInt(a.length)]).join(''); };
const rs = n => '₹' + Number(n).toLocaleString('en-IN');
const digits = n => Array.from({ length: n }, () => randomInt(10)).join('');

/* ---------- input checks ---------- */
const str = (v, name, min = 1, max = 80) => { v = String(v ?? '').trim().replace(/\s+/g, ' '); if (v.length < min) fail(400, `Enter ${name}.`); if (v.length > max) fail(400, `${name[0].toUpperCase() + name.slice(1)} is too long.`); return v; };
const int = (v, name, lo, hi) => { v = Number(v); if (!Number.isInteger(v) || v < lo || v > hi) fail(400, `${name} must be between ${lo} and ${hi}.`); return v; };
const place = (v, name) => { const lat = Number(v?.lat), lng = Number(v?.lng); if (!v || !(lat >= 6 && lat <= 38 && lng >= 68 && lng <= 98)) fail(400, `Choose ${name} from the list or the map.`); return { name: str(v.name, name, 1, 140), lat, lng }; };
const day = v => { if (!/^\d{4}-\d\d-\d\d$/.test(v || '') || isNaN(Date.parse(v))) fail(400, 'Choose a date.'); return v; };
const mobile = v => { const p = String(v || '').replace(/\D/g, '').replace(/^(91|0)(?=\d{10}$)/, ''); return /^[6-9]\d{9}$/.test(p) ? p : null; };
const email = v => { v = String(v || '').trim().toLowerCase(); return v.length <= 120 && /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(v) ? v : fail(400, 'Enter a valid email address.'); };
const password = v => { v = String(v ?? ''); if (v.length < 8) fail(400, 'Use at least 8 characters for the password.'); if (v.length > 200) fail(400, 'This password is too long.'); return v; };
const dateOr = v => v ? day(v) : null;
/** What the price covers. Both sides see the same words before they agree. */
const termsOf = t => { t = t && typeof t === 'object' ? t : {}; const w = v => v === 'extra' ? 'extra' : 'included', n = (v, hi) => Number.isInteger(Number(v)) && v !== null && v !== '' && Number(v) >= 0 && Number(v) <= hi ? Number(v) : null; return { toll: w(t.toll), parking: t.parking === 'included' ? 'included' : 'extra', allowance: w(t.allowance), waitFree: n(t.waitFree, 24) ?? 1, extraKm: n(t.extraKm, 200) }; };
const slugOf = n => String(n).toLowerCase().normalize('NFD').replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '').slice(0, 40) || 'driver';
const upiOk = v => /^[\w.\-]{2,60}@[a-zA-Z][\w.]{1,40}$/.test(v);

/* ---------- rows to app objects ---------- */
const P = (r, k) => ({ name: r[k + '_name'], lat: r[k + '_lat'], lng: r[k + '_lng'] });
const tripOf = r => r && { id: r.id, driverId: r.driver_id, from: P(r, 'from'), to: P(r, 'to'), leave: r.leave, seats: r.seats, price: r.price, regular: r.regular, terms: r.terms, detour: r.detour, status: r.status, route: r.route };
const bookingOf = r => ({
  id: r.id, tripId: r.trip_id, driverId: r.driver_id, customerId: r.customer_id, pickup: P(r, 'pickup'), drop: P(r, 'drop'), people: r.people, note: r.note,
  listed: r.listed, offer: r.offer, offerBy: r.offer_by, fare: r.fare, km: r.km, leave: r.leave, status: r.status, code: r.code, share: r.share, at: r.created_at,
  confirmedAt: r.confirmed_at, startedAt: r.started_at, doneAt: r.done_at, cancelledBy: r.cancelled_by, reason: r.reason, fee: r.fee,
  pos: r.pos_at ? { lat: r.pos_lat, lng: r.pos_lng, at: r.pos_at } : null, leftKm: r.left_km, eta: r.eta, offRoute: r.off_route,
  terms: r.terms, passenger: r.passenger_name ? { name: r.passenger_name, phone: r.passenger_phone } : null,
  readyAt: r.ready_at, readyAsked: r.ready_asked, readyLate: r.ready_late, spot: r.spot_at ? { lat: r.spot_lat, lng: r.spot_lng, at: r.spot_at } : null,
  paid: r.paid, rating: r.rating, overcharge: r.overcharge, review: r.review });
const settingsOf = r => ({ planPrice: r.plan_price, planDays: r.plan_days, trialDays: r.trial_days, businessUpi: r.business_upi, freeCancelHours: r.free_cancel_hours, cancelFee: r.cancel_fee, detourKm: r.detour_km, supportPhone: r.support_phone, phoneMode: r.phone_mode, calendar: r.calendar, calls: r.calls, requests: r.requests, signup: r.signup, cng: r.cng, cngAll: r.cng_all, announcement: r.announcement });
/** A local ride has no other end: its second name says how long the cab stays, like '8 h local ride, 80 km'. */
const wayText = (a, b) => { const x = String(a).split(',')[0], y = String(b).split(',')[0]; return /^\d+ h local ride/.test(y) ? `${x}, ${y}` : `${x} to ${y}`; };
const PACKS = { 2: 20, 4: 40, 6: 60, 8: 80, 10: 100, 12: 120 };
const priceOf = (d, s) => d.plan_price ?? s.planPrice;
const ACTIVE = `d.status = 'approved' and d.plan_until > now() and not u.blocked and not u.deleted`;

const requestOf = r => ({ hours: r.route.src === 'local' ? r.route.min / 60 : null, id: r.id, customerId: r.customer_id, from: P(r, 'from'), to: P(r, 'to'), leave: r.leave, flexible: r.flexible, people: r.people, carType: r.car_type, cars: r.cars, days: r.days, budget: r.budget, note: r.note, km: r.route.km, min: r.route.min, status: r.status, at: r.created_at });

const MAPS = { free: 'Free map', ola: 'Ola Maps', google: 'Google Maps', other: 'Other map' };
export function createActions({ db, maps, hash, passwords, mail, push, payments, towns = [], turn = async () => [], config }) {
  const { dev } = config;
  /* ---------- helpers; "c" is the open transaction ---------- */
  const settings = async c => settingsOf(await c.one('select * from settings where id=1'));
  const changed = (c, users, event = {}) => c.q("select pg_notify('dc', $1)", [JSON.stringify({ u: [...new Set([].concat(users))], e: { t: 'change', ...event } })]);
  async function notify(c, userId, text, link = null) {
    await c.q('insert into notifs(id,user_id,text,link) values($1,$2,$3,$4)', [id(), userId, text, link && JSON.stringify(link)]);
    await changed(c, userId, { text }); c.after(() => push.send(userId, text, link));
  }
  const tellAdmins = async (c, text, link) => { for (const a of await c.q('select id from users where admin and not deleted')) await notify(c, a.id, text, link); };
  async function limit(key, max, ms, msg = 'Too many tries. Please wait a few minutes.') { // kept outside the transaction, so failed tries count too
    const r = await db.aux.one(`insert into rate_limits as l values($1, now(), 1) on conflict(key) do update set
      n = case when l.start < now() - $2 * interval '1 millisecond' then 1 else l.n + 1 end, start = case when l.start < now() - $2 * interval '1 millisecond' then now() else l.start end returning n`, [key, ms]);
    if (r.n > max) fail(429, msg);
  }
  async function scores(c, ids) {
    const rows = ids.length ? await c.q(`select driver_id, count(*) filter (where status='done') done, count(*) filter (where status='cancelled' and cancelled_by='driver') bad,
      count(rating) ratings, avg(rating)::float8 rating, count(*) filter (where overcharge) overcharge from bookings where driver_id = any($1) group by 1`, [ids]) : [];
    const by = Object.fromEntries(rows.map(r => [r.driver_id, r]));
    return i => { const r = by[i] || { done: 0, bad: 0, ratings: 0, overcharge: 0 }, n = r.done + r.bad; return { trips: r.done, completed: n >= 5 ? Math.round(100 * r.done / n) : null, rating: r.ratings ? +r.rating.toFixed(1) : null, ratings: r.ratings, overcharge: r.overcharge }; };
  }
  const DRV = 'select d.*, u.phone, u.email, u.blocked from drivers d join users u on u.id = d.id';
  const photosOf = async (c, ids) => { const o = {}; if (ids.length) for (const r of await c.q("select driver_id, kind, file from car_photos where driver_id = any($1) order by case kind when 'front' then 0 when 'inside' then 1 else 2 end", [ids])) (o[r.driver_id] ??= []).push({ kind: r.kind, file: r.file }); return o; };
  const more = d => ({ slug: d.slug, about: d.about, perKm: d.per_km, year: d.car_year, luggage: d.luggage, carType: d.car_type, home: d.home_name, verifiedAt: d.verified_at });
  const townNear = p => { let b = null, x = Infinity; for (const t of towns) { const y = (t[1] - p.lat) ** 2 + ((t[2] - p.lng) * .9) ** 2; if (y < x) { x = y; b = t; } } return b?.[0] || p.name.split(',')[0]; };
  async function roadRoute(from, to) {
    let r = null; try { r = await maps.route(from, to); } catch (e) { console.error('route:', e.message); }
    if (!r || r.pts.length < 2) { const k = km([from.lat, from.lng], [to.lat, to.lng]) * 1.25; r = { pts: [[from.lat, from.lng], [to.lat, to.lng]], km: Math.round(k), min: Math.round(k / 55 * 60), src: 'estimate' }; }
    return { ...r, pts: thin(r.pts) };
  }
  async function insertTrip(c, t) {
    const la = t.route.pts.map(p => p[0]), ln = t.route.pts.map(p => p[1]);
    await c.q('insert into trips(id,driver_id,from_name,from_lat,from_lng,to_name,to_lat,to_lng,leave,seats,price,route,min_lat,max_lat,min_lng,max_lng,regular,terms,detour,status,request_id) values($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17,$18,$19,$20,$21)',
      [t.id, t.driverId, t.from.name, t.from.lat, t.from.lng, t.to.name, t.to.lat, t.to.lng, D(t.leave), t.seats, t.price, JSON.stringify(t.route), Math.min(...la), Math.max(...la), Math.min(...ln), Math.max(...ln), t.regular || null, JSON.stringify(t.terms), t.detour || null, t.status || 'open', t.requestId || null]);
  }
  const newSession = async (c, uid, days = 60) => { const token = newToken(); await c.q('insert into sessions values($1,$2,$3)', [await hash(token), uid, D(now() + days * DAY)]); return token; };
  const card = (d, score) => ({ ...more(d), id: d.id, name: d.name, car: d.car, color: d.color, plate: d.plate, seats: d.seats, ac: d.ac, photo: d.photo, ...score(d.id) });
  const planOn = d => d.plan_until > now();
  async function needDriver(c, u) { const d = await c.one(`${DRV} where d.id=$1`, [u.id]); if (!d || d.status !== 'approved') fail(403, 'Your driver account is not approved yet.'); if (!planOn(d)) fail(402, 'Your monthly plan has ended. Renew it to continue.'); return d; }

  /** Open trips on a day that pass near both places. */
  /** The road sign on the home screen: where cabs go from here, and the lowest fare. Big towns nearby fill the empty lines. */
  function board(trips, at, s) {
    const by = new Map(); for (const t of trips) { const m = match(t, at, t.to, t.detour || s.detourKm); if (!m || m.km < 20) continue; const k = townNear(t.to), x = by.get(k); if (!x) by.set(k, { to: { ...t.to, name: k }, km: m.km, min: m.fare, count: 1, at: m.at }); else { x.count++; if (m.fare < x.min) { x.min = m.fare; x.at = m.at; x.km = m.km; } } }
    const out = [...by.values()].sort((a, b) => b.count - a.count || a.min - b.min).slice(0, 5);
    for (const t of towns) { if (out.length >= 4) break; const d = km([at.lat, at.lng], [t[1], t[2]]); if (d > 45 && d < 330 && !out.some(x => x.to.name === t[0] || km([x.to.lat, x.to.lng], [t[1], t[2]]) < 25)) out.push({ to: { name: t[0], lat: t[1], lng: t[2] }, km: Math.round(d * 1.25), min: null, count: 0, at: null }); }
    return out;
  }
  async function findTrips(c, { pickup, drop, date, days = 1, people, notDriver, notTrip }, detour) {
    const pad = 50 / 90, start = Date.parse(date + 'T00:00:00+05:30');
    const rows = await c.q(`select t.*, d.name dname from trips t join drivers d on d.id = t.driver_id join users u on u.id = d.id
      where t.status='open' and t.leave > now() and t.leave >= $1 and t.leave < $2 and t.seats >= $3 and ${ACTIVE}
      and least($4::float8,$6::float8) >= t.min_lat - $8 and greatest($4::float8,$6::float8) <= t.max_lat + $8 and least($5::float8,$7::float8) >= t.min_lng - $8 and greatest($5::float8,$7::float8) <= t.max_lng + $8
      and t.driver_id <> $9 and t.id <> $10 order by t.leave limit 500`, [D(start), D(start + days * DAY), people, pickup.lat, pickup.lng, drop.lat, drop.lng, pad, notDriver || '', notTrip || '']);
    return rows.map(r => { const t = tripOf(r), m = match(t, pickup, drop, t.detour || detour); return m && { t, m }; }).filter(Boolean);
  }
  async function alertMatches(c, t) {
    const s = await settings(c);
    for (const a of await c.q(`select a.* from alerts a, drivers d join users u on u.id = d.id where d.id=$1 and ${ACTIVE} and (a.date=$2 or a.date is null) and a.user_id<>$1 and a.people<=$3`, [t.driverId, istDay(t.leave), t.seats])) {
      const pickup = P(a, 'pickup'), drop = P(a, 'drop');
      const m = match(t, pickup, drop, t.detour || s.detourKm);
      if (m && (!a.max_price || m.fare <= a.max_price)) await notify(c, a.user_id, `${wayText(pickup.name, drop.name)} is open for ${rs(m.fare)}.`, { view: 'trip', id: t.id, pickup, drop, people: a.people });
    }
  }

  /* ---------- bookings ---------- */
  const link = b => ({ view: 'booking', id: b.id });
  /** Locks the trip first and then the booking, always in this order, and checks who is asking. */
  async function own(c, bid, u, who) {
    const pre = await c.one('select trip_id, driver_id, customer_id from bookings where id=$1', [String(bid || '')]);
    const allowed = pre && (who === 'customer' ? [pre.customer_id] : who === 'driver' ? [pre.driver_id] : [pre.customer_id, pre.driver_id]);
    if (!pre || !allowed.includes(u.id)) fail(404, 'Booking not found.');
    const t = tripOf(await c.one('select * from trips where id=$1 for update', [pre.trip_id]));
    return { b: bookingOf(await c.one('select * from bookings where id=$1 for update', [bid])), t };
  }
  async function set(c, b, fields) {
    const k = Object.keys(fields); await c.q(`update bookings set ${k.map((x, i) => `${x}=$${i + 2}`).join(',')} where id=$1`, [b.id, ...Object.values(fields)]);
    await changed(c, [b.customerId, b.driverId]);
  }
  const setTrip = (c, t, status) => { t.status = status; return c.q('update trips set status=$2 where id=$1', [t.id, status]); };
  async function declineOthers(c, tripId, keep, text) {
    for (const o of await c.q(`update bookings set status='declined' where trip_id=$1 and id<>$2 and status = any($3) returning id, customer_id`, [tripId, keep || '', OPEN])) await notify(c, o.customer_id, text, link(o));
  }
  async function confirm(c, b, t) {
    if (t.status !== 'open') fail(409, 'This trip is no longer available.');
    if (t.leave < now() - HOUR) fail(409, 'This trip has already left.');
    if (!await c.one(`select 1 from drivers d join users u on u.id=d.id where d.id=$1 and ${ACTIVE}`, [b.driverId])) fail(409, 'This driver cannot take bookings right now.');
    await setTrip(c, t, 'booked'); await set(c, b, { status: 'confirmed', fare: b.offer, code: digits(4), code_tries: 0, confirmed_at: D(now()), share: id(24) });
    await declineOthers(c, t.id, b.id, 'The driver took another booking. Please choose another driver.');
  }
  async function views(c, rows, u) {
    if (!rows.length) return [];
    const drivers = Object.fromEntries((await c.q(`${DRV} where d.id = any($1)`, [[...new Set(rows.map(r => r.driver_id))]])).map(d => [d.id, d]));
    const people = Object.fromEntries((await c.q('select id,name,phone from users where id = any($1)', [[...new Set(rows.map(r => r.customer_id))]])).map(x => [x.id, x]));
    const routes = Object.fromEntries((await c.q('select id, route from trips where id = any($1)', [[...new Set(rows.map(r => r.trip_id))]])).map(x => [x.id, x.route])), s = await settings(c), score = await scores(c, Object.keys(drivers)), photos = await photosOf(c, Object.keys(drivers));
    return rows.map(r => {
      const b = bookingOf(r), me = u.id === b.customerId ? 'customer' : u.id === b.driverId ? 'driver' : u.admin ? 'admin' : fail(404, 'Booking not found.');
      const d = drivers[b.driverId], cu = people[b.customerId], open = LIVE.includes(b.status), v = { ...b, me, driver: { ...card(d, score), photos: photos[d.id] || [] }, customer: { id: b.customerId, name: cu?.name || 'Customer' }, route: routes[b.tripId] };
      if (me !== 'customer' || !['confirmed', 'arrived'].includes(b.status)) v.code = null;
      if (me === 'customer') { Object.assign(v.driver, control.phoneOf(d, s, open)); v.driver.upi = ['live', 'done'].includes(b.status) ? d.upi : null; }
      if (me !== 'customer' && !open) v.spot = null; if (me === 'driver') { v.customer.phone = open ? cu?.phone : null; if (!open) v.passenger = null; }
      if (me === 'admin') { v.customer.phone = cu?.phone; v.driver.phone = d.phone; }
      return v;
    });
  }
  const early = b => !dev && b.leave - now() > 3 * HOUR;
  async function thread(c, q, u) { const t = tripOf(await c.one('select * from trips where id=$1', [String(q.tripId || '')])); if (!t) fail(404, 'Trip not found.'); const cu = t.driverId === u.id ? q.customerId : u.id; if (!cu || cu === t.driverId || !await c.one('select 1 from users where id=$1', [cu])) fail(404, 'Chat not found.'); return { t, cu }; }
  async function finishPayment(c, p) {
    const d = await c.one('select * from drivers where id=$1 for update', [p.driver_id]);
    await c.q('update drivers set plan_until=$2 where id=$1', [d.id, D(Math.max(d.plan_until || 0, now()) + p.days * DAY)]);
    await notify(c, d.id, `Payment received. Your plan is on for ${p.days} days.`, { view: 'post' });
  }

  const A = {
    /* ---------- account ---------- */
    async 'auth.signup'(_c, q, _u, ctx) { if (!(await settings(db)).signup) fail(403, 'New accounts are closed for a short time. Please try again later.');
      const name = str(q.name, 'your name', 2, 50), phone = mobile(q.phone) || fail(400, 'Enter a valid 10-digit mobile number.'), mailTo = email(q.email), pass = await passwords.hash(password(q.password)); await limit('signup' + ctx.ip, 20, HOUR);
      return db.tx(async c => {
        if (await c.one('select 1 from users where phone=$1', [phone])) fail(409, 'This mobile number already has an account. Log in instead.'); if (await c.one('select 1 from users where lower(email)=$1', [mailTo])) fail(409, 'This email already has an account. Log in instead.');
        const uid = id(); await c.q('insert into users(id,phone,name,email,pass) values($1,$2,$3,$4,$5)', [uid, phone, name, mailTo, pass]); return { token: await newSession(c, uid) };
      });
    },
    async 'auth.login'(_c, q, _u, ctx) {
      const key = String(q.login || '').trim().toLowerCase(), wrong = 'The email, mobile number or password is not right.'; if (!key || !q.password) fail(400, 'Enter your email or mobile number, and your password.');
      await limit('loginip' + ctx.ip, 60, HOUR); await limit('login' + (mobile(key) || key).slice(0, 120), 10, 15 * MIN); const u = await findUser(db, key);
      if (!await passwords.check(String(q.password).slice(0, 200), u?.pass) || !u) fail(400, wrong); if (u.blocked) fail(403, 'This account is blocked. Please contact support.'); if (q.admin && !u.admin) fail(403, 'This account is not an admin.');
      return { token: await newSession(db, u.id, q.admin ? 1 : 60) };
    },
    async 'auth.forgot'(_c, q, _u, ctx) {
      await limit('forgot' + ctx.ip, 10, HOUR); if (!mail.on) return { sent: false }; const u = await findUser(db, String(q.login || '').trim().toLowerCase());
      if (u?.email && !u.blocked) { await limit('forgotu' + u.id, 3, HOUR); const code = digits(6); await saveReset(db, u.id, code, 15 * MIN); if (!await mail.send(u.email, 'Your DirektCab code', `Your code to set a new password is ${code}. It works for 15 minutes. If you did not ask for this, ignore this email.`)) fail(503, 'We could not send the email. Please try again.'); }
      return { sent: true }; // the same answer for unknown accounts, so nobody can find out who is registered
    },
    async 'auth.reset'(_c, q, _u, ctx) {
      await limit('reset' + ctx.ip, 20, HOUR); const pass = await passwords.hash(password(q.password)), u = await findUser(db, String(q.login || '').trim().toLowerCase()), bad = 'This code is not right or has expired.';
      const o = u && await db.one('update password_resets set tries = tries + 1 where user_id=$1 returning *', [u.id]); if (!o || o.until < now() || o.tries > 5 || await hash(u.id + String(q.code || '').trim()) !== o.hash) fail(400, bad);
      return db.tx(async c => { if (!await c.one('delete from password_resets where user_id=$1 and hash=$2 returning 1 ok', [u.id, o.hash])) fail(400, bad); await c.q('update users set pass=$2 where id=$1', [u.id, pass]); await c.q('delete from sessions where user_id=$1', [u.id]); return { token: await newSession(c, u.id) }; });
    },
    async 'me.password'(_c, q, u, ctx) {
      await limit('pass' + u.id, 10, HOUR); if (!await passwords.check(String(q.old || ''), u.pass)) fail(400, 'Your current password is not right.'); const pass = await passwords.hash(password(q.password));
      return db.tx(async c => { await c.q('update users set pass=$2 where id=$1', [u.id, pass]); await c.q('delete from sessions where user_id=$1 and id<>$2', [u.id, ctx.session]); return {}; });
    },
    async 'auth.logout'(c, q, _u, ctx) { if (q.pushToken) await c.q('delete from push_tokens where token=$1', [String(q.pushToken)]); await c.q('delete from sessions where id=$1', [ctx.session]); return {}; },
    async 'push.register'(c, q, u) { const t = str(q.token, 'a token', 20, 4096); await c.q('insert into push_tokens values($1,$2,$3,now()) on conflict(token) do update set user_id=excluded.user_id, at=now()', [t, u.id, String(q.platform || '').slice(0, 20)]); return {}; },
    async me(c, _q, u) {
      const s = await settings(c), d = await c.one(`${DRV} where d.id=$1 and d.status<>'deleted'`, [u.id]); let driver = null;
      if (d) { const p = await c.one("select ref, at from payments where driver_id=$1 and status='pending'", [u.id]); driver = { id: d.id, name: d.name, car: d.car, color: d.color, plate: d.plate, seats: d.seats, ac: d.ac, upi: d.upi, photo: d.photo, planPrice: priceOf(d, s), aadhaarChecked: !!d.aadhaar_checked, calendar: control.showsCalendar(d, s), numberShown: d.phone_mode || s.phoneMode, ...more(d), homePlace: d.home_name ? P(d, 'home') : null, insuranceUntil: d.insurance_until, permitUntil: d.permit_until, photos: (await photosOf(c, [u.id]))[u.id] || [], status: d.status, reason: d.reason, planUntil: d.plan_until || 0, planOn: planOn(d), docs: await docsOf(c, u.id), score: (await scores(c, [u.id]))(u.id), paying: p || null }; }
      const { detourKm, ...pub } = s;
      return { user: { id: u.id, name: u.name, phone: u.phone || '', email: u.email || '', admin: u.admin, contact: u.contact_name ? { name: u.contact_name, phone: u.contact_phone } : null, saved: (await c.q('select driver_id from saved_drivers where user_id=$1 order by at', [u.id])).map(r => r.driver_id) }, driver, settings: { ...pub, onlinePay: payments.on }, unread: (await c.one('select count(*) n from notifs where user_id=$1 and not read', [u.id])).n };
    },
    async 'me.update'(c, q, u) {
      if (q.name !== undefined) await c.q('update users set name=$2 where id=$1', [u.id, str(q.name, 'your name', 2, 50)]);
      if (q.email !== undefined) { const e = email(q.email); if (await c.one('select 1 from users where lower(email)=$1 and id<>$2', [e, u.id])) fail(409, 'This email already has an account.'); await c.q('update users set email=$2 where id=$1', [u.id, e]); }
      if (q.contact !== undefined) { const k = q.contact; await c.q('update users set contact_name=$2, contact_phone=$3 where id=$1', [u.id, k ? str(k.name, 'contact name', 2, 50) : null, k ? mobile(k.phone) || fail(400, 'Enter a valid mobile number for your contact.') : null]); }
      return {};
    },
    async 'me.delete'(c, _q, u) { return removeAccount(c, u); },
    async notifs(c, _q, u) { const l = await c.q('select id, text, link, read, at from notifs where user_id=$1 order by at desc limit 50', [u.id]); await c.q('update notifs set read=true where user_id=$1 and not read', [u.id]); return l; },
    async save(c, q, u) {
      if (!await c.one("select 1 from drivers where id=$1 and status<>'deleted'", [String(q.driverId || '')])) fail(404, 'Driver not found.');
      if (!await c.one('delete from saved_drivers where user_id=$1 and driver_id=$2 returning 1 ok', [u.id, q.driverId])) await c.q('insert into saved_drivers values($1,$2) on conflict do nothing', [u.id, q.driverId]);
      return { saved: (await c.q('select driver_id from saved_drivers where user_id=$1', [u.id])).map(r => r.driver_id) };
    },
    async 'saved.list'(c, _q, u) {
      const l = await c.q(`${DRV} join saved_drivers s on s.driver_id=d.id where s.user_id=$1 and d.status='approved' order by s.at desc`, [u.id]), ids = l.map(d => d.id), score = await scores(c, ids);
      const trips = await c.q(`select t.* from trips t join drivers d on d.id=t.driver_id join users u on u.id=d.id where t.driver_id = any($1) and t.status='open' and t.leave>now() and ${ACTIVE} order by t.leave`, [ids]);
      return l.map(d => ({ ...card(d, score), trips_open: trips.filter(t => t.driver_id === d.id).map(t => ({ ...tripOf(t), route: undefined })) }));
    },

    /* ---------- driver account ---------- */
    async 'driver.save'(c, q, u) {
      const o = await c.one('select * from drivers where id=$1 for update', [u.id]);
      const plate = String(q.plate || '').toUpperCase().replace(/[^A-Z0-9]/g, ''); if (!/^([A-Z]{2}\d{1,2}[A-Z]{0,3}\d{4}|\d{2}BH\d{4}[A-Z]{1,2})$/.test(plate)) fail(400, 'Enter a valid car number, like RJ14TA1234.');
      if (await c.one("select 1 from drivers where plate=$1 and id<>$2 and status<>'deleted'", [plate, u.id])) fail(409, 'This car number is already registered.');
      const upi = String(q.upi || '').trim(); if (!upiOk(upi)) fail(400, 'Enter a valid UPI ID, like name@bank.');
      const name = str(q.name, 'your full name', 2, 50), v = [u.id, name, str(q.car, 'car model', 2, 40), str(q.color, 'car colour', 2, 20), plate, int(q.seats, 'Seats', 1, 12), !!q.ac, upi, !!q.showPhone];
      const x = { about: String(q.about ?? o?.about ?? '').trim().slice(0, 400), per_km: q.perKm ? int(q.perKm, 'Rate per km', 5, 200) : null, car_year: q.year ? int(q.year, 'Car year', 1995, new Date().getFullYear() + 1) : null, luggage: int(q.luggage ?? 2, 'Bags', 0, 20), car_type: Object.hasOwn(CAR_TYPES, q.carType) ? q.carType : 'sedan', insurance_until: dateOr(q.insuranceUntil), permit_until: dateOr(q.permitUntil) }, h = q.home ? place(q.home, 'your town') : null;
      const recheck = o?.status === 'approved' && (o.plate !== plate || o.name !== name), status = recheck ? 'pending' : o?.status && o.status !== 'deleted' ? o.status : 'draft';
      await c.q(`insert into drivers(id,name,car,color,plate,seats,ac,upi,show_phone,status) values($1,$2,$3,$4,$5,$6,$7,$8,$9,$10) on conflict(id) do update set name=$2,car=$3,color=$4,plate=$5,seats=$6,ac=$7,upi=$8,show_phone=$9,status=$10`, [...v, status]);
      const k = Object.keys(x); await c.q(`update drivers set ${k.map((f, i) => `${f}=$${i + 5}`).join(',')}, home_name=coalesce($2,home_name), home_lat=coalesce($3,home_lat), home_lng=coalesce($4,home_lng) where id=$1`, [u.id, h?.name ?? null, h?.lat ?? null, h?.lng ?? null, ...Object.values(x)]);
      if (!o?.slug) await c.q('update drivers set slug=$2 where id=$1', [u.id, `${slugOf(name)}-${digits(4)}`]);
      if (recheck) await tellAdmins(c, `${name} changed car or name details. Please check again.`, { view: 'adrivers' }); return { status };
    },
    async 'driver.doc'(c, q, u) {
      const d = await c.one('select * from drivers where id=$1 for update', [u.id]) || fail(400, 'Save your details first.'); const carKind = /^car_(\w+)$/.exec(q.kind)?.[1]; if (q.kind !== 'photo' && !Object.hasOwn(DOCS, q.kind) && !(carKind && Object.hasOwn(CAR_PHOTOS, carKind))) fail(400, 'Unknown document.');
      const f = await c.one('select type from files where id=$1 and owner=$2', [String(q.file || ''), u.id]) || fail(400, 'Upload failed. Try again.');
      if (carKind) { if (!f.type.startsWith('image/')) fail(400, 'Use a photo here.'); const old = await c.one('select file from car_photos where driver_id=$1 and kind=$2', [u.id, carKind]); await c.q('insert into car_photos values($1,$2,$3) on conflict(driver_id,kind) do update set file=excluded.file, at=now()', [u.id, carKind, q.file]); if (old) await c.q('delete from files where id=$1', [old.file]); return {}; }
      if (q.kind === 'photo') { if (!f.type.startsWith('image/')) fail(400, 'Use a photo here.'); await c.q('update drivers set photo=$2 where id=$1', [u.id, q.file]); if (d.photo) await c.q('delete from files where id=$1', [d.photo]); return {}; }
      const old = await c.one('select file from driver_docs where driver_id=$1 and kind=$2', [u.id, q.kind]);
      await c.q('insert into driver_docs values($1,$2,$3) on conflict(driver_id,kind) do update set file=excluded.file, at=now()', [u.id, q.kind, q.file]); if (old) await c.q('delete from files where id=$1', [old.file]);
      if (d.status === 'approved' && !old) await tellAdmins(c, `${d.name} added a document: ${DOCS[q.kind]}.`, { view: 'adrivers' }); else if (d.status === 'approved') { await c.q("update drivers set status='pending' where id=$1", [u.id]); await tellAdmins(c, `${d.name} changed a document. Please check again.`, { view: 'adrivers' }); } else if (d.status === 'rejected') await c.q("update drivers set status='draft' where id=$1", [u.id]); return {};
    },
    async 'driver.submit'(c, _q, u) {
      const d = await c.one('select * from drivers where id=$1 for update', [u.id]) || fail(400, 'Save your details first.'), docs = await docsOf(c, u.id), miss = Object.keys(DOCS).filter(k => !docs[k] && !(k === 'aadhaar' && d.aadhaar_checked));
      if (miss.length) fail(400, `Still needed: ${miss.map(k => DOCS[k]).join(', ')}.`); if (['approved', 'pending'].includes(d.status)) return {};
      await c.q("update drivers set status='pending', reason=null where id=$1", [u.id]); await tellAdmins(c, `${d.name} sent documents for checking.`, { view: 'adrivers' }); return {};
    },
    /** A short-lived address for one file, so that the browser itself can open a photo or a PDF. */
    async 'file.link'(c, q, u) { const f = await c.one('select id, owner, type from files where id=$1', [String(q.id || '')]); if (!f || !(f.owner === u.id || u.admin || await publicFile(f.id))) fail(404, 'This file is not there any more.'); const e = Math.floor(now() / 1000) + 600; return { url: `/file/${f.id}?e=${e}&s=${await signFile(f.id, e)}`, pdf: f.type === 'application/pdf' }; },
    async 'plan.free'(c, _q, u) { const d = await c.one('select * from drivers where id=$1 for update', [u.id]), s = await settings(c); if (d?.status !== 'approved' || priceOf(d, s) !== 0) fail(403, 'Your plan is not free.'); if (!planOn(d)) await c.q('update drivers set plan_until=$2 where id=$1', [u.id, D(now() + s.planDays * DAY)]); return {}; },
    async 'plan.pay'(c, q, u) {
      const d = await c.one('select * from drivers where id=$1 for update', [u.id]), s = await settings(c); if (d?.status !== 'approved') fail(403, 'Your documents must be approved before you pay.');
      if (await c.one("select 1 from payments where driver_id=$1 and status='pending'", [u.id])) fail(409, 'Your last payment is still being checked.');
      const ref = String(q.ref || '').replace(/\s/g, ''); if (!/^\d{12}$/.test(ref)) fail(400, 'Enter the 12-digit UPI reference (UTR) number.'); if (await c.one("select 1 from payments where ref=$1 and status<>'rejected'", [ref])) fail(409, 'This reference number was already used.');
      await c.q('insert into payments(id,driver_id,amount,days,ref) values($1,$2,$3,$4,$5)', [id(), u.id, priceOf(d, s), s.planDays, ref]); await tellAdmins(c, `${d.name} paid ${rs(priceOf(d, s))}. Check the UPI reference.`, { view: 'apay' }); return {};
    },
    async 'plan.online'(c, _q, u) {
      if (!payments.on) fail(503, 'Online payment is not set up yet. Pay by UPI below.'); const d = await c.one(`${DRV} where d.id=$1`, [u.id]), s = await settings(c); if (d?.status !== 'approved') fail(403, 'Your documents must be approved before you pay.');
      await limit('pay' + u.id, 10, HOUR);
      const old = await c.one("select link_url from payments where driver_id=$1 and status='created' and amount=$2 and days=$3 and at > now() - interval '1 day' order by at desc limit 1", [u.id, priceOf(d, s), s.planDays]); if (old) return { url: old.link_url };
      const pid = id(); let l; try { l = await payments.link({ id: pid, amount: priceOf(d, s), days: s.planDays, name: d.name, phone: d.phone }); } catch (e) { console.error(e.message); fail(503, 'The payment page did not open. Please try again.'); }
      await c.q("insert into payments(id,driver_id,amount,days,method,link_id,link_url,status) values($1,$2,$3,$4,'online',$5,$6,'created')", [pid, u.id, priceOf(d, s), s.planDays, l.id, l.url]); return { url: l.url };
    },

    /* ---------- driver trips ---------- */
    async 'trip.post'(_c, q, u) {
      const d = await needDriver(db, u), from = place(q.from, 'where you start'), to = place(q.to, 'where you go'), leave = Number(q.leave); if (!(leave > now() + 10 * MIN)) fail(400, 'Choose a time at least 10 minutes from now.'); if (leave > now() + 60 * DAY) fail(400, 'Choose a date in the next 60 days.');
      const air = km([from.lat, from.lng], [to.lat, to.lng]); if (air < 10) fail(400, 'Start and end are too close.');
      const seats = int(q.seats, 'Seats', 1, d.seats), price = int(q.price, 'Price', 100, 100000); await limit('post' + u.id, 20, DAY);
      const regular = q.regular ? int(q.regular, 'Usual fare', 100, 100000) : null; if (regular && regular < price) fail(400, 'The usual fare must be more than your return price.'); if (regular && regular > price * 4) fail(400, 'The usual fare looks too high. Enter what you really charge.');
      const detour = q.detour ? int(q.detour, 'Extra distance', 2, 50) : null, r = await roadRoute(from, to);
      return db.tx(async c => {
        await c.q('select 1 from drivers where id=$1 for update', [u.id]);
        if (await c.one("select 1 from trips where driver_id=$1 and status in ('open','booked','live') and leave > $2 and leave < $3", [u.id, D(leave - 2 * HOUR), D(leave + 2 * HOUR)])) fail(409, 'You already have a trip around this time.');
        const t = { id: id(), driverId: u.id, from, to, leave, seats, price, route: r, regular, detour, terms: termsOf(q.terms) }; await insertTrip(c, t);
        await alertMatches(c, t); return { id: t.id };
      });
    },
    async 'trip.mine'(c, _q, u) { return (await c.q("select t.*, (select count(*) from bookings b where b.trip_id=t.id and b.status = any($2)) requests from trips t where driver_id=$1 order by leave desc limit 40", [u.id, OPEN])).map(t => ({ ...tripOf(t), route: { km: t.route.km, min: t.route.min }, requests: t.requests })); },
    async 'trip.cancel'(c, q, u) { const t = tripOf(await c.one('select * from trips where id=$1 and driver_id=$2 for update', [String(q.id || ''), u.id])); if (!t) fail(404, 'Trip not found.'); if (t.status !== 'open') fail(409, 'This trip has a booking. Cancel the booking instead.'); await setTrip(c, t, 'cancelled'); await declineOthers(c, t.id, null, 'The driver removed this trip. Please choose another driver.'); return {}; },
    async 'driver.home'(c, _q, u) {
      const d = await c.one(`${DRV} where d.id=$1`, [u.id]) || fail(403, 'Register as a driver first.'), rows = await c.q('select * from bookings where driver_id=$1 and status = any($2)', [u.id, [...OPEN, ...LIVE]]), v = await views(c, rows, u);
      const full = (await c.q("select * from trips where driver_id=$1 and status in ('open','booked') and leave > now() - interval '1 day' order by leave", [u.id])).map(tripOf); let leads = [];
      if (d.status === 'approved' && planOn(d)) {
        const s = await settings(c), open = full.filter(t => t.status === 'open' && t.leave > now()), days = [...new Set(open.map(t => istDay(t.leave)))];
        for (const a of days.length ? await c.q('select a.*, u.name from alerts a join users u on u.id=a.user_id where (a.date = any($1::date[]) or a.date is null) and a.user_id<>$2 order by a.at desc limit 200', [days, u.id]) : []) { const pickup = P(a, 'pickup'), drop = P(a, 'drop'), t = open.find(t => (!a.date || istDay(t.leave) === a.date) && t.seats >= a.people && match(t, pickup, drop, t.detour || s.detourKm)); if (t) leads.push({ id: a.id, name: a.name || 'Customer', people: a.people, pickup, drop, tripId: t.id }); }
      }
      return { trips: full.map(t => ({ ...t, route: { km: t.route.km, min: t.route.min } })), leads: leads.slice(0, 20), requests: v.filter(b => OPEN.includes(b.status)).sort((a, b) => b.at - a.at), active: v.filter(b => LIVE.includes(b.status)).sort((a, b) => a.leave - b.leave) };
    },
    async earnings(c, _q, u) {
      const m = istDay(now()).slice(0, 7), from = D(Date.parse(m + '-01T00:00:00+05:30')), w = [0, 0, 0, 0, 0]; let count = 0;
      for (const r of await c.q("select extract(day from done_at at time zone 'Asia/Kolkata')::int d, sum(fare)::int s, count(*) n from bookings where driver_id=$1 and status='done' and done_at>=$2 group by 1", [u.id, from])) { w[Math.floor((r.d - 1) / 7)] += r.s; count += r.n; }
      const l = await c.q("select id, pickup_name, drop_name, fare, done_at, paid from bookings where driver_id=$1 and status='done' order by done_at desc limit 100", [u.id]);
      return { month: w.reduce((a, b) => a + b, 0), count, weeks: w, list: l.map(b => ({ id: b.id, from: b.pickup_name, to: b.drop_name, fare: b.fare, at: b.done_at, paid: b.paid })) };
    },

    /* ---------- customer ---------- */
    async search(c, q, u) {
      const pickup = place(q.pickup, 'pickup'), drop = place(q.drop, 'drop'), people = int(q.people, 'Passengers', 1, 12), date = day(q.date), s = await settings(c);
      if (km([pickup.lat, pickup.lng], [drop.lat, drop.lng]) < 5) fail(400, 'Pickup and drop are too close. DirektCab is for trips between places.');
      const today = istDay(now()), first = [istDay(Date.parse(date) - 2 * DAY), today].sort().at(-1), span = await findTrips(c, { pickup, drop, date: first, days: 7, people, notDriver: u.id }, s.detourKm), found = span.filter(f => istDay(f.t.leave) === date);
      const days = Array.from({ length: 7 }, (_, i) => { const k = istDay(Date.parse(first) + i * DAY), f = span.filter(x => istDay(x.t.leave) === k); return { date: k, count: f.length, min: f.length ? Math.min(...f.map(x => x.m.fare)) : null }; });
      const a = townNear(pickup), b = townNear(drop); if (!await c.one("select 1 from searches where user_id=$1 and from_town=$2 and to_town=$3 and at > now() - interval '1 hour'", [u.id, a, b])) await c.q('insert into searches(user_id,from_town,to_town,date) values($1,$2,$3,$4)', [u.id, a, b, date]);
      const ids = [...new Set(found.map(f => f.t.driverId))], drivers = Object.fromEntries((await c.q(`${DRV} where d.id = any($1)`, [ids])).map(d => [d.id, d])), score = await scores(c, ids), photos = await photosOf(c, ids);
      return { days, list: found.map(({ t, m }) => ({ ...t, route: { km: t.route.km, min: t.route.min }, ...m, driver: { ...card(drivers[t.driverId], score), photos: photos[t.driverId] || [] } })), alert: !!await c.one('select 1 from alerts where user_id=$1 and (date=$2 or date is null) and pickup_name=$3 and drop_name=$4', [u.id, date, pickup.name, drop.name]) };
    },
    async trip(c, q, u) {
      const t = tripOf(await c.one('select * from trips where id=$1', [String(q.id || '')])), d = t && await c.one(`${DRV} where d.id=$1`, [t.driverId]); if (!d) fail(404, 'Trip not found.');
      const b = await c.one('select id from bookings where trip_id=$1 and customer_id=$2 and status = any($3)', [t.id, u.id, [...OPEN, ...LIVE]]);
      const rv = await c.q("select b.review, b.rating, b.done_at, u.name from bookings b join users u on u.id=b.customer_id where b.driver_id=$1 and b.review<>'' order by b.done_at desc limit 5", [d.id]);
      return { ...t, match: q.pickup && q.drop ? match(t, place(q.pickup, 'pickup'), place(q.drop, 'drop'), t.detour || (await settings(c)).detourKm) : null, driver: { ...card(d, await scores(c, [d.id])), photos: (await photosOf(c, [d.id]))[d.id] || [] }, days: control.showsCalendar(d, await settings(c)) ? (await calendars(c, [d.id], istDay(now()), 14))(d.id) : [], booking: b?.id || null, saved: !!await c.one('select 1 from saved_drivers where user_id=$1 and driver_id=$2', [u.id, d.id]), reviews: rv.map(r => ({ text: r.review, rating: r.rating, name: (r.name || 'Customer').split(' ')[0], at: r.done_at })) };
    },
    async 'alert.toggle'(c, q, u) {
      const p = place(q.pickup, 'pickup'), d = place(q.drop, 'drop'), date = day(q.date); if (await c.one('delete from alerts where user_id=$1 and date=$2 and pickup_name=$3 and drop_name=$4 returning 1 ok', [u.id, date, p.name, d.name])) return { on: false };
      if ((await c.one('select count(*) n from alerts where user_id=$1', [u.id])).n >= 10) fail(409, 'You can keep up to 10 alerts.'); if (date < istDay(now())) fail(400, 'Choose a date from today.');
      await addAlert(c, u.id, date, int(q.people, 'Passengers', 1, 12), p, d); return { on: true };
    },
    async 'booking.request'(c, q, u) {
      if (!u.name) fail(400, 'Add your name first.'); await limit('req' + u.id, 20, HOUR);
      const t = tripOf(await c.one('select * from trips where id=$1 for update', [String(q.tripId || '')])), people = int(q.people, 'Passengers', 1, 12);
      if (!t || t.status !== 'open' || t.leave < now() || t.seats < people || !await c.one(`select 1 from drivers d join users u on u.id=d.id where d.id=$1 and ${ACTIVE}`, [t.driverId])) fail(409, 'This trip is no longer available.'); if (t.driverId === u.id) fail(400, 'You cannot book your own trip.');
      if (await c.one('select 1 from bookings where trip_id=$1 and customer_id=$2 and status = any($3)', [t.id, u.id, OPEN])) fail(409, 'You already asked this driver. Please wait for the answer.');
      const p = place(q.pickup, 'pickup'), d = place(q.drop, 'drop'), m = match(t, p, d, t.detour || (await settings(c)).detourKm); if (!m) fail(409, 'This driver does not pass near your pickup and drop.');
      const offer = q.offer == null || q.offer === '' ? m.fare : int(q.offer, 'Your offer', Math.ceil(m.fare * .5), m.fare * 2), b = { id: id() }, who = q.passenger?.name ? { name: str(q.passenger.name, 'passenger name', 2, 50), phone: mobile(q.passenger.phone) || fail(400, 'Enter a valid mobile number for the passenger.') } : null;
      await c.q("insert into bookings(id,trip_id,driver_id,customer_id,pickup_name,pickup_lat,pickup_lng,drop_name,drop_lat,drop_lng,people,note,listed,offer,offer_by,km,leave,terms,passenger_name,passenger_phone) values($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,'customer',$15,$16,$17,$18,$19)", [b.id, t.id, t.driverId, u.id, p.name, p.lat, p.lng, d.name, d.lat, d.lng, people, String(q.note || '').trim().slice(0, 200), m.fare, offer, m.km, D(m.at), JSON.stringify(t.terms), who?.name ?? null, who?.phone ?? null]);
      await notify(c, t.driverId, `${u.name} wants ${p.name} to ${d.name} for ${rs(offer)}.`, link(b)); return b;
    },
    async 'booking.counter'(c, q, u) { const { b } = await own(c, q.id, u, 'driver'); await needDriver(c, u); if (b.status !== 'requested') fail(409, 'This request has changed.'); const offer = int(q.price, 'Price', 50, 100000); await set(c, b, { offer, offer_by: 'driver', status: 'countered' }); await notify(c, b.customerId, `The driver offers ${rs(offer)} for your trip.`, link(b)); return {}; },
    async 'booking.accept'(c, q, u) {
      const { b, t } = await own(c, q.id, u);
      if (b.status === 'requested' && u.id === b.driverId) { await needDriver(c, u); await confirm(c, b, t); await notify(c, b.customerId, `Your ride is booked for ${rs(b.offer)}.`, link(b)); }
      else if (b.status === 'countered' && u.id === b.customerId) { await confirm(c, b, t); await notify(c, b.driverId, `${u.name} accepted ${rs(b.offer)}. The ride is booked.`, link(b)); } else fail(409, 'This request has changed.'); return {};
    },
    async 'booking.decline'(c, q, u) { const { b } = await own(c, q.id, u), driver = u.id === b.driverId; if (!OPEN.includes(b.status)) fail(409, 'This request has changed.'); await set(c, b, driver ? { status: 'declined' } : { status: 'cancelled', cancelled_by: 'customer' }); await notify(c, driver ? b.customerId : b.driverId, driver ? 'The driver could not take your request.' : 'The customer withdrew the request.', link(b)); return {}; },
    async 'booking.cancel'(c, q, u) {
      const { b, t } = await own(c, q.id, u), s = await settings(c), driver = u.id === b.driverId; if (!['confirmed', 'arrived'].includes(b.status)) fail(409, 'This booking cannot be cancelled now.');
      const fee = !driver && b.leave - now() < s.freeCancelHours * HOUR ? s.cancelFee : 0; await set(c, b, { status: 'cancelled', cancelled_by: driver ? 'driver' : 'customer', reason: str(q.reason, 'a reason', 2, 120), fee, cancelled_at: D(now()), share: null });
      await setTrip(c, t, !driver && t.leave > now() ? 'open' : 'cancelled'); if (t.status === 'open') await alertMatches(c, t);
      if (driver) {
        const date = istDay(b.leave), alt = (await findTrips(c, { pickup: b.pickup, drop: b.drop, date, people: b.people, notDriver: b.driverId, notTrip: b.tripId }, s.detourKm)).length;
        if (!alt && date >= istDay(now())) await addAlert(c, b.customerId, date, b.people, b.pickup, b.drop);
        await notify(c, b.customerId, `Your driver cancelled. ${alt ? `${alt} other driver${alt > 1 ? 's are' : ' is'} going your way.` : 'We will tell you when another driver posts this route.'}`, { view: 'results', pickup: b.pickup, drop: b.drop, people: b.people, date });
      } else await notify(c, b.driverId, `${u.name} cancelled the booking.${t.status === 'open' ? ' Your trip is open to other customers again.' : ''}`, link(b)); return { fee };
    },
    async 'booking.ready'(c, q, u) { const { b } = await own(c, q.id, u, 'driver'); if (b.status !== 'confirmed') fail(409, 'This booking has changed.'); if (b.readyAt) return {}; if (!dev && b.leave - now() > 12 * HOUR) fail(409, 'You can do this from 12 hours before pickup.'); await set(c, b, { ready_at: D(now()) }); await notify(c, b.customerId, 'Your driver confirmed again and is coming on time.', link(b)); return {}; },
    /** The customer shows where he is standing, only to his own driver and only until the trip starts. */
    async 'booking.spot'(c, q, u) {
      const b = await c.one('select * from bookings where id=$1 and customer_id=$2 for update', [String(q.id || ''), u.id]) || fail(404, 'Booking not found.'); if (!['confirmed', 'arrived'].includes(b.status) || b.leave - now() > 3 * HOUR) return { stop: true };
      if (q.off) { await c.q('update bookings set spot_lat=null, spot_lng=null, spot_at=null where id=$1', [b.id]); await changed(c, b.driver_id); return {}; } const lat = Number(q.lat), lng = Number(q.lng); if (!(Math.abs(lat) <= 90 && Math.abs(lng) <= 180)) fail(400, 'Bad location.');
      await c.q('update bookings set spot_lat=$2, spot_lng=$3, spot_at=now() where id=$1', [b.id, lat, lng]); await changed(c, b.driver_id, b.spot_at ? { t: 'spot', id: b.id, lat, lng } : {}); return {};
    },
    async 'booking.arrived'(c, q, u) { const { b } = await own(c, q.id, u, 'driver'); if (b.status !== 'confirmed') fail(409, 'This booking has changed.'); if (early(b)) fail(409, 'You can do this from 3 hours before pickup.'); await set(c, b, { status: 'arrived', arrived_at: D(now()) }); await notify(c, b.customerId, 'Your driver has reached the pickup point.', link(b)); return {}; },
    async 'booking.start'(_c, q, u) {
      // A wrong code must be counted, so the counter is saved before the answer goes out.
      const wrong = await db.tx(async c => {
        const { b, t } = await own(c, q.id, u, 'driver'); if (!['confirmed', 'arrived'].includes(b.status)) fail(409, 'This booking has changed.'); if (early(b)) fail(409, 'You can start from 3 hours before pickup.');
        const { code_tries } = await c.one('select code_tries from bookings where id=$1', [b.id]); if (code_tries >= 5) fail(429, 'Too many wrong codes. Ask support for help.');
        if (String(q.code || '') !== b.code) { await c.q('update bookings set code_tries=code_tries+1 where id=$1', [b.id]); return true; }
        await set(c, b, { status: 'live', started_at: D(now()), spot_lat: null, spot_lng: null, spot_at: null }); await setTrip(c, t, 'live'); await notify(c, b.customerId, 'Your trip has started. Share your live trip with family.', link(b));
      });
      if (wrong) fail(400, 'Wrong start code. Ask the customer for the 4-digit code.'); return {};
    },
    async 'booking.pos'(c, q, u) {
      const r = await c.one('select b.*, t.route from bookings b join trips t on t.id=b.trip_id where b.id=$1 and b.driver_id=$2 for update of b', [String(q.id || ''), u.id]) || fail(404, 'Booking not found.'), b = bookingOf(r);
      if (!LIVE.includes(b.status) || (b.status !== 'live' && b.leave - now() > 3 * HOUR)) return { stop: true };
      const lat = Number(q.lat), lng = Number(q.lng); if (!(Math.abs(lat) <= 90 && Math.abs(lng) <= 180)) fail(400, 'Bad location.');
      if (r.route.src === 'local') { // stays around the town: there is no road to follow and no arrival time
        await c.q('update bookings set pos_lat=$2,pos_lng=$3,pos_at=now(),left_km=null,eta=null,off_route=null where id=$1', [b.id, lat, lng]); await changed(c, [b.customerId, b.driverId], { t: 'pos', id: b.id, lat, lng, at: now(), leftKm: null, eta: null, offRoute: null }); return {}; }
      const p = project([lat, lng], r.route.pts), e = project([b.drop.lat, b.drop.lng], r.route.pts), leftKm = Math.max(0, Math.round((e.along - p.along) / p.total * r.route.km)), eta = now() + Math.round(leftKm / (r.route.km / r.route.min || 1) * MIN);
      const lim = r.route.src === 'estimate' ? 30 : 4, left = b.status === 'live' && p.off > lim, off = left ? b.offRoute || now() : b.offRoute && p.off < lim / 2 ? null : b.offRoute;
      await c.q('update bookings set pos_lat=$2,pos_lng=$3,pos_at=now(),left_km=$4,eta=$5,off_route=$6 where id=$1', [b.id, lat, lng, leftKm, D(eta), off ? D(off) : null]);
      await changed(c, [b.customerId, b.driverId], { t: 'pos', id: b.id, lat, lng, at: now(), leftKm, eta, offRoute: off });
      if (left && !b.offRoute) { await notify(c, b.customerId, 'Your car has left the planned route. If you feel unsafe, use Emergency in the app.', link(b)); await tellAdmins(c, `A live trip left its route: ${wayText(b.pickup.name, b.drop.name)}.`, { view: 'asafety' }); } return {};
    },
    async 'booking.done'(c, q, u) { const { b, t } = await own(c, q.id, u, 'driver'); if (b.status !== 'live') fail(409, 'This trip is not running.'); await set(c, b, { status: 'done', done_at: D(now()), share: null }); await setTrip(c, t, 'done'); await notify(c, b.customerId, `Trip complete. Pay ${rs(b.fare)} to your driver, nothing more.`, link(b)); return {}; },
    async 'booking.paid'(c, q, u) { const { b } = await own(c, q.id, u, 'driver'); if (b.status !== 'done') fail(409, 'Finish the trip first.'); if (!['upi', 'cash'].includes(q.method)) fail(400, 'Choose UPI or cash.'); await set(c, b, { paid: q.method }); return {}; },
    async 'booking.rate'(c, q, u) { const { b } = await own(c, q.id, u, 'customer'); if (b.status !== 'done') fail(409, 'You can rate after the trip.'); if (b.rating) fail(409, 'You already rated this trip.'); await set(c, b, { rating: int(q.rating, 'Rating', 1, 5), overcharge: !!q.overcharge, review: String(q.review || '').trim().slice(0, 300) }); if (q.overcharge) await tellAdmins(c, `Overcharge report on ${wayText(b.pickup.name, b.drop.name)}.`, { view: 'asafety' }); return {}; },
    async booking(c, q, u) { const r = await c.one('select * from bookings where id=$1', [String(q.id || '')]) || fail(404, 'Booking not found.'); return (await views(c, [r], u))[0]; },
    async 'booking.list'(c, _q, u) { return (await c.q('select b.*, d.name dname from bookings b join drivers d on d.id=b.driver_id where customer_id=$1 order by b.created_at desc limit 60', [u.id])).map(b => ({ id: b.id, from: b.pickup_name, to: b.drop_name, leave: b.leave, status: b.status, price: b.fare || b.offer, driver: b.dname, rated: !!b.rating, fee: b.fee, by: b.cancelled_by })); },
    async shared(c, q) { const b = q.token && await c.one('select b.*, d.name dname, d.car, d.color, d.plate, t.route from bookings b join drivers d on d.id=b.driver_id join trips t on t.id=b.trip_id where share=$1', [String(q.token)]) || fail(404, 'This trip link has ended.'), v = bookingOf(b); return { from: v.pickup.name, to: v.drop.name, pickup: v.pickup, drop: v.drop, status: v.status, pos: v.pos, eta: v.eta, leftKm: v.leftKm, offRoute: !!v.offRoute, driver: { name: b.dname, car: b.car, color: b.color, plate: b.plate }, route: b.route }; },
    async sos(c, q, u) { const b = bookingOf(await c.one('select * from bookings where id=$1 and (customer_id=$2 or driver_id=$2)', [String(q.id || ''), u.id]) || fail(404, 'Booking not found.')); const lat = Number(q.lat), lng = Number(q.lng), has = q.lat != null && Math.abs(lat) <= 90 && Math.abs(lng) <= 180; await c.q('insert into sos(id,booking_id,by_user,role,lat,lng) values($1,$2,$3,$4,$5,$6)', [id(), b.id, u.id, u.id === b.driverId ? 'driver' : 'customer', has ? lat : b.pos?.lat, has ? lng : b.pos?.lng]); await tellAdmins(c, `EMERGENCY: ${u.name} needs help on ${wayText(b.pickup.name, b.drop.name)}.`, { view: 'asafety' }); return {}; },

    async home(c, q, u) { // the first screen: what is moving near this place
      const at = q.place ? place(q.place, 'a place') : null, to = at && q.to ? place(q.to, 'a place') : null, s = await settings(c);
      const rows = await c.q(`select t.* from trips t join drivers d on d.id=t.driver_id join users u on u.id=d.id where t.status='open' and t.leave > now() and t.leave < now() + interval '5 days' and ${ACTIVE} and t.driver_id<>$1
        and ($2::float8 is null or ($2 between t.min_lat - 0.5 and t.max_lat + 0.5 and $3 between t.min_lng - 0.5 and t.max_lng + 0.5)) order by t.leave limit 200`, [u.id, at?.lat ?? null, at?.lng ?? null]);
      const trips = rows.map(tripOf), list = trips.map(t => { if (!at) return { t, when: t.leave }; const p = project([at.lat, at.lng], t.route.pts); return p.off <= Math.max(t.detour || s.detourKm, 25) && p.total - p.along > 10 ? { t, when: t.leave + Math.round(t.route.min * MIN * p.along / p.total) } : null; }).filter(Boolean).slice(0, 12);
      const ids = [...new Set(list.map(x => x.t.driverId))], drivers = Object.fromEntries((await c.q(`${DRV} where d.id = any($1)`, [ids])).map(d => [d.id, d])), score = await scores(c, ids), photos = await photosOf(c, ids);
      const act = await c.q('select * from bookings where customer_id=$1 and status = any($2) order by leave limit 3', [u.id, [...LIVE, ...OPEN]]);
      const far = to && km([at.lat, at.lng], [to.lat, to.lng]) >= 5, span = far ? await findTrips(c, { pickup: at, drop: to, date: istDay(now()), days: 7, people: 1, notDriver: u.id }, s.detourKm) : [];
      const week = far ? Array.from({ length: 7 }, (_, i) => { const date = istDay(now() + i * DAY), f = span.filter(x => istDay(x.t.leave) === date); return { date, count: f.length, min: f.length ? Math.min(...f.map(x => x.m.fare)) : null }; }) : [];
      const recent = (await c.q("select from_town, to_town from searches where user_id=$1 and at > now() - interval '60 days' group by 1, 2 order by max(at) desc limit 6", [u.id])).map(x => ({ from: x.from_town, to: x.to_town }));
      return { board: at ? board(trips, at, s) : [], week, recent, deals: list.map(({ t, when }) => ({ ...t, route: { km: t.route.km, min: t.route.min }, when, driver: { ...card(drivers[t.driverId], score), photos: photos[t.driverId] || [] } })), active: await views(c, act, u), requests: await myRequests(c, u, true) };
    },
    /** What a trip should cost: the road, what drivers charge per km, and what is on offer now. */
    async 'fare.check'(c, q, u) {
      const from = place(q.from, 'where you start'), to = place(q.to, 'where you go'), type = Object.hasOwn(CAR_TYPES, q.carType || '') ? q.carType : 'sedan', price = q.price ? int(q.price, 'Price', 100, 1000000) : null;
      if (km([from.lat, from.lng], [to.lat, to.lng]) < 5) fail(400, 'Start and end are too close.'); await limit('fare' + u.id, 30, HOUR);
      const r = await roadRoute(from, to), rates = (await c.q(`select d.per_km from drivers d join users u on u.id=d.id where ${ACTIVE} and d.car_type=$1 and d.per_km is not null order by d.per_km`, [type])).map(x => x.per_km), own = rates.length >= 5;
      const [lo, hi] = own ? [rates[Math.floor(rates.length * .25)], rates[Math.ceil(rates.length * .75) - 1]] : RATES[type], round = n => Math.round(n / 50) * 50;
      const low = round(r.km * lo), high = Math.max(round(r.km * hi), low + 100), s = await settings(c), open = (await findTrips(c, { pickup: from, drop: to, date: istDay(now()), days: 7, people: 1, notDriver: u.id }, s.detourKm)).sort((a, b) => a.m.fare - b.m.fare)[0];
      return { km: r.km, min: r.min, low, high, perKm: [lo, hi], source: own ? 'drivers' : 'estimate', drivers: rates.length, price, verdict: price == null ? null : price > high ? 'high' : price < low ? 'low' : 'fair', diff: price == null ? 0 : price > high ? price - high : price < low ? low - price : 0, cheapest: open ? { fare: open.m.fare, date: istDay(open.t.leave), tripId: open.t.id } : null };
    },
    /** Every working driver, by town, name, car or number plate. */
    async 'drivers.list'(c, q, u) {
      await limit('dl' + u.id, 300, HOUR); const at = q.place ? place(q.place, 'a town') : null, type = Object.hasOwn(CAR_TYPES, q.carType || '') ? q.carType : null, like = `%${String(q.q || '').trim().slice(0, 40).replace(/[%_\\]/g, '')}%`, s = await settings(c), page = int(q.page ?? 0, 'Page', 0, 100);
      const l = await c.q(`select d.*, u.phone, u.blocked, count(*) over() total, case when $1::float8 is null then null else 111.2*sqrt(power(d.home_lat-$1,2)+power((d.home_lng-$2::float8)*cos(radians($1)),2)) end dist from drivers d join users u on u.id=d.id where ${ACTIVE} and ($3='%%' or d.name ilike $3 or d.car ilike $3 or d.home_name ilike $3 or d.plate ilike replace($3,' ','')) and ($4::text is null or d.car_type=$4) and ($1::float8 is null or 111.2*sqrt(power(d.home_lat-$1,2)+power((d.home_lng-$2::float8)*cos(radians($1)),2)) <= 60) order by dist nulls last, (select count(*) from bookings b where b.driver_id=d.id and b.status='done') desc, d.name limit 30 offset $5`, [at?.lat ?? null, at?.lng ?? null, like, type, page * 30]);
      const ids = l.map(d => d.id), score = await scores(c, ids), photos = await photosOf(c, ids), cal = await calendars(c, ids, istDay(now()), 1), towns_ = page || at || q.q ? [] : (await c.q(`select split_part(d.home_name, ',', 1) town, count(*) n, avg(d.home_lat)::float8 lat, avg(d.home_lng)::float8 lng from drivers d join users u on u.id=d.id where ${ACTIVE} and d.home_name is not null group by 1 order by 2 desc, 1 limit 20`)).map(t => ({ name: t.town, lat: t.lat, lng: t.lng, count: t.n }));
      return { total: l[0]?.total || 0, towns: towns_, list: l.map(d => ({ ...card(d, score), km: d.dist == null ? null : Math.round(d.dist), photos: photos[d.id] || [], day: control.showsCalendar(d, s) ? cal(d.id)[0] : null })) };
    },
    async 'drivers.near'(c, q, _u) {
      const at = place(q.place, 'a place'), date = q.date ? day(q.date) : istDay(now()), l = (await c.q(`select d.*, u.phone, u.blocked from drivers d join users u on u.id=d.id where ${ACTIVE} and d.home_lat between $1::float8 - 0.9 and $1::float8 + 0.9 and d.home_lng between $2::float8 - 0.9 and $2::float8 + 0.9 limit 300`, [at.lat, at.lng])).map(d => ({ d, km: Math.round(km([at.lat, at.lng], [d.home_lat, d.home_lng])) })).filter(x => x.km <= 80).sort((a, b) => a.km - b.km).slice(0, 50);
      const ids = l.map(x => x.d.id), score = await scores(c, ids), photos = await photosOf(c, ids), cal = await calendars(c, ids, date, 1), s = await settings(c);
      return l.map(({ d, km }) => ({ ...card(d, score), km, photos: photos[d.id] || [], day: control.showsCalendar(d, s) ? cal(d.id)[0] : null }));
    },
    async 'driver.view'(c, q, u) { const d = await c.one(`${DRV} where (d.id=$1 or d.slug=$1) and d.status='approved'`, [String(q.id || '')]) || fail(404, 'Driver not found.'); return profile(c, d, u); },
    async 'driver.calendar'(c, _q, u) { return (await calendars(c, [u.id], istDay(now()), 30))(u.id); },
    async 'driver.day'(c, q, u) {
      if (!await c.one("select 1 from drivers where id=$1 and status<>'deleted'", [u.id])) fail(403, 'Register as a driver first.'); const date = day(q.date); if (date < istDay(now()) || date > istDay(now() + 60 * DAY)) fail(400, 'Choose a date in the next 60 days.');
      if (!['available', 'busy', 'returning', 'after'].includes(q.status)) fail(400, 'Choose a status.'); await c.q('insert into driver_days values($1,$2,$3,$4) on conflict(driver_id,date) do update set status=excluded.status, after_hour=excluded.after_hour', [u.id, date, q.status, q.status === 'after' ? int(q.after, 'Hour', 0, 23) : null]); return {};
    },
    async 'alert.save'(c, q, u) { const p = place(q.pickup, 'pickup'), d = place(q.drop, 'drop'), date = q.date ? day(q.date) : null; if (date && date < istDay(now())) fail(400, 'Choose a date from today.'); if ((await c.one('select count(*) n from alerts where user_id=$1', [u.id])).n >= 10) fail(409, 'You can keep up to 10 alerts.'); await c.q('delete from alerts where user_id=$1 and pickup_name=$2 and drop_name=$3 and date is not distinct from $4', [u.id, p.name, d.name, date]); await addAlert(c, u.id, date, int(q.people ?? 1, 'Passengers', 1, 12), p, d, q.maxPrice ? int(q.maxPrice, 'Highest price', 100, 100000) : null); return {}; },
    async 'alert.list'(c, _q, u) { return (await c.q('select * from alerts where user_id=$1 order by at desc', [u.id])).map(a => ({ id: a.id, pickup: P(a, 'pickup'), drop: P(a, 'drop'), date: a.date, people: a.people, maxPrice: a.max_price })); },
    async 'alert.delete'(c, q, u) { await c.q('delete from alerts where id=$1 and user_id=$2', [String(q.id || ''), u.id]); return {}; },

    /* ---------- customer requests, driver offers ---------- */
    async 'request.post'(_c, q, u) { if (!(await settings(db)).requests) fail(403, 'Requests are off right now. Please search for a cab.');
      const from = place(q.from, 'where you start'), hours = q.hours ? Object.hasOwn(PACKS, q.hours) ? Number(q.hours) : fail(400, 'Choose how long you need the cab.') : 0, to = hours ? { ...from, name: `${hours} h local ride, ${PACKS[hours]} km` } : place(q.to, 'where you go'), leave = Number(q.leave), people = int(q.people, 'Passengers', 1, 200), cars = int(q.cars ?? 1, 'Cars', 1, 20), back = q.back && !hours ? day(q.back) : null, days = back ? Math.round((Date.parse(back) - Date.parse(istDay(leave))) / DAY) + 1 : int(q.days ?? 1, 'Days', 1, 15); if (back && !(days >= 1 && days <= 15)) fail(400, 'Choose a day to come back, up to 14 days later.'); if (!(leave > now() + 30 * MIN)) fail(400, 'Choose a time at least 30 minutes from now.'); if (leave > now() + 90 * DAY) fail(400, 'Choose a date in the next 90 days.');
      if (!hours && km([from.lat, from.lng], [to.lat, to.lng]) < 5) fail(400, 'Start and end are too close.'); await limit('request' + u.id, 10, DAY); const r = hours ? { pts: [[from.lat, from.lng], [from.lat + .0004, from.lng + .0004]], km: PACKS[hours], min: hours * 60, src: 'local' } : await roadRoute(from, to), rid = id();
      return db.tx(async c => {
        if ((await c.one("select count(*) n from requests where customer_id=$1 and status='open'", [u.id])).n >= 5) fail(409, 'You have 5 open requests. Close one first.');
        await c.q('insert into requests(id,customer_id,from_name,from_lat,from_lng,to_name,to_lat,to_lng,leave,flexible,people,car_type,cars,days,budget,note,route) values($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17)', [rid, u.id, from.name, from.lat, from.lng, to.name, to.lat, to.lng, D(leave), !!q.flexible, people, Object.hasOwn(CAR_TYPES, q.carType || '') ? q.carType : null, cars, days, q.budget ? int(q.budget, 'Budget', 100, 1000000) : null, `${back ? `Round trip, same cab. Back on ${new Date(back + 'T12:00:00Z').toLocaleDateString('en-IN', { day: 'numeric', month: 'short', timeZone: 'UTC' })}. ` : ''}${String(q.note || '').trim()}`.trim().slice(0, 340), JSON.stringify(r)]);
        const near = await c.q(`select d.id from drivers d join users u on u.id=d.id where ${ACTIVE} and d.id<>$1 and (d.home_lat between $2::float8-1.1 and $2::float8+1.1 and d.home_lng between $3::float8-1.1 and $3::float8+1.1 or exists (select 1 from trips t where t.driver_id=d.id and t.status='open' and t.leave between $4::timestamptz - interval '1 day' and $4::timestamptz + interval '1 day' and $2 between t.min_lat-0.3 and t.max_lat+0.3 and $3 between t.min_lng-0.3 and t.max_lng+0.3)) limit 200`, [u.id, from.lat, from.lng, D(leave)]);
        for (const d of near) await notify(c, d.id, `${leave < now() + 3 * HOUR ? 'Needs a cab now' : 'New request'}: ${wayText(from.name, to.name)}${cars > 1 ? `, ${cars} cars` : ''}. Send your price.`, { view: 'request', id: rid }); return { id: rid, drivers: near.length };
      });
    },
    async 'request.mine'(c, _q, u) { return myRequests(c, u, false); },
    async 'request.cancel'(c, q, u) { const r = await c.one("update requests set status='cancelled' where id=$1 and customer_id=$2 and status='open' returning id, from_name, to_name", [String(q.id || ''), u.id]) || fail(409, 'This request is already closed.'); for (const o of await c.q("update offers set status='declined' where request_id=$1 and status='open' returning driver_id", [r.id])) await notify(c, o.driver_id, `The customer closed the request ${wayText(r.from_name, r.to_name)}.`); return {}; },
    async 'request.get'(c, q, u) {
      const r = await c.one('select r.*, u.name from requests r join users u on u.id=r.customer_id where r.id=$1', [String(q.id || '')]) || fail(404, 'Request not found.'), mine = r.customer_id === u.id; if (!mine && !u.admin) await needDriver(c, u);
      const os = await c.q('select * from offers where request_id=$1 and ($2 or driver_id=$3) order by price', [r.id, mine || u.admin, u.id]), ids = os.map(o => o.driver_id), ds = Object.fromEntries((await c.q(`${DRV} where d.id = any($1)`, [ids])).map(d => [d.id, d])), score = await scores(c, ids), photos = await photosOf(c, ids);
      return { ...requestOf(r), route: r.route, mine, customer: (r.name || 'Customer').split(' ')[0], offers: os.filter(o => o.status !== 'withdrawn').map(o => ({ id: o.id, price: o.price, terms: o.terms, note: o.note, status: o.status, bookingId: o.booking_id, at: o.at, driver: { ...card(ds[o.driver_id], score), photos: photos[o.driver_id] || [] } })) };
    },
    async 'request.open'(c, q, u) {
      const d = await needDriver(c, u), l = await c.q("select r.*, u.name, (select count(*) from offers o where o.request_id=r.id and o.status='open') offers, (select o.price from offers o where o.request_id=r.id and o.driver_id=$1 and o.status='open') mine from requests r join users u on u.id=r.customer_id where r.status='open' and r.leave>now() and r.customer_id<>$1 order by r.created_at desc limit 300", [u.id]), trips = (await c.q("select * from trips where driver_id=$1 and status='open' and leave>now()", [u.id])).map(tripOf);
      return l.map(r => { const away = d.home_lat == null ? null : Math.round(km([d.home_lat, d.home_lng], [r.from_lat, r.from_lng])), onWay = trips.some(t => Math.abs(t.leave - r.leave) < DAY && match(t, P(r, 'from'), P(r, 'to'), 30)); return { ...requestOf(r), customer: (r.name || 'Customer').split(' ')[0], offers: r.offers, mine: r.mine, away, onWay }; }).filter(r => q.all || r.onWay || r.mine || r.away === null || r.away <= 120).slice(0, 60);
    },
    async 'offer.send'(c, q, u) {
      await needDriver(c, u); await limit('offer' + u.id, 60, DAY); const r = await c.one("select * from requests where id=$1 and status='open' and leave>now() for update", [String(q.id || '')]) || fail(409, 'This request is closed.'); if (r.customer_id === u.id) fail(400, 'This is your own request.'); const price = int(q.price, 'Price', 100, 1000000);
      const had = await c.one('select status from offers where request_id=$1 and driver_id=$2', [r.id, u.id]); if (had?.status === 'accepted') fail(409, 'Your offer was already accepted.');
      await c.q("insert into offers(id,request_id,driver_id,price,terms,note) values($1,$2,$3,$4,$5,$6) on conflict(request_id,driver_id) do update set price=excluded.price, terms=excluded.terms, note=excluded.note, status='open', at=now()", [id(), r.id, u.id, price, JSON.stringify(termsOf(q.terms)), String(q.note || '').trim().slice(0, 200)]);
      await notify(c, r.customer_id, `${u.name} offers ${rs(price)} for ${wayText(r.from_name, r.to_name)}.`, { view: 'request', id: r.id }); return {};
    },
    async 'offer.withdraw'(c, q, u) { const o = await c.one("update offers set status='withdrawn' where request_id=$1 and driver_id=$2 and status='open' returning request_id", [String(q.id || ''), u.id]) || fail(409, 'This offer is closed.'); const r = await c.one('select customer_id from requests where id=$1', [o.request_id]); await changed(c, r.customer_id); return {}; },
    async 'offer.accept'(c, q, u) {
      const pre = await c.one('select request_id from offers where id=$1', [String(q.id || '')]), r = pre && await c.one("select * from requests where id=$1 and customer_id=$2 for update", [pre.request_id, u.id]) || fail(404, 'Offer not found.'), o = await c.one("select * from offers where id=$1 and status='open' for update", [q.id]); if (r.status !== 'open' || !o) fail(409, 'This offer is closed.'); if (r.leave < now()) fail(409, 'The time of this request has passed.');
      await c.q('select 1 from drivers where id=$1 for update', [o.driver_id]); const d = await c.one(`select d.* from drivers d join users u on u.id=d.id where d.id=$1 and ${ACTIVE}`, [o.driver_id]); if (!d) fail(409, 'This driver cannot take bookings right now.');
      if (await c.one("select 1 from trips where driver_id=$1 and status in ('booked','live') and leave between $2::timestamptz - interval '2 hours' and $2::timestamptz + interval '2 hours'", [d.id, D(r.leave)])) fail(409, 'This driver took another trip at that time. Choose another offer.');
      const t = { id: id(), driverId: d.id, from: P(r, 'from'), to: P(r, 'to'), leave: r.leave, seats: d.seats, price: o.price, route: r.route, terms: o.terms, status: 'booked', requestId: r.id }, bid = id(); await insertTrip(c, t);
      await c.q("insert into bookings(id,trip_id,driver_id,customer_id,pickup_name,pickup_lat,pickup_lng,drop_name,drop_lat,drop_lng,people,note,listed,offer,offer_by,fare,km,leave,terms,status,code,confirmed_at,share) values($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$13,'driver',$13,$14,$15,$16,'confirmed',$17,now(),$18)", [bid, t.id, d.id, u.id, t.from.name, t.from.lat, t.from.lng, t.to.name, t.to.lat, t.to.lng, Math.min(r.people, d.seats), r.note, o.price, r.route.km, D(r.leave), JSON.stringify(o.terms), digits(4), id(24)]);
      await c.q("update offers set status='accepted', booking_id=$2 where id=$1", [o.id, bid]); await notify(c, d.id, `${u.name} accepted your offer of ${rs(o.price)}. The ride is booked.`, { view: 'booking', id: bid });
      if ((await c.one("select count(*) n from offers where request_id=$1 and status='accepted'", [r.id])).n >= r.cars) { await c.q("update requests set status='done' where id=$1", [r.id]); for (const x of await c.q("update offers set status='declined' where request_id=$1 and status='open' returning driver_id", [r.id])) await notify(c, x.driver_id, `The customer chose another offer for ${wayText(r.from_name, r.to_name)}.`); } return { id: bid };
    },

    /* ---------- driver business ---------- */
    async demand(c, _q, u) {
      await needDriver(c, u); // only routes that at least 2 different people looked for, so nobody can be singled out
      return (await c.q("select from_town, to_town, count(distinct who) people from (select user_id who, from_town, to_town from searches where at > now() - interval '7 days') x where from_town<>to_town group by 1,2 having count(distinct who) >= 2 order by 3 desc, 1 limit 20")).map(r => ({ from: r.from_town, to: r.to_town, people: r.people }));
    },
    async business(c, q, u) {
      const month = /^\d{4}-\d\d$/.test(q.month || '') ? q.month : istDay(now()).slice(0, 7), a = month + '-01', next = istDay(Date.parse(a) + 32 * DAY).slice(0, 7) + '-01', from = D(Date.parse(a + 'T00:00:00+05:30')), to = D(Date.parse(next + 'T00:00:00+05:30'));
      const days = await c.q("select extract(day from done_at at time zone 'Asia/Kolkata')::int d, sum(fare)::int s, count(*) n from bookings where driver_id=$1 and status='done' and done_at>=$2 and done_at<$3 group by 1 order by 1", [u.id, from, to]), ex = await c.q('select id, date, kind, amount, note from expenses where driver_id=$1 and date>=$2 and date<$3 order by date desc, at desc', [u.id, a, next]);
      const income = days.reduce((x, r) => x + r.s, 0), spent = ex.reduce((x, r) => x + r.amount, 0), d = await c.one('select insurance_until, permit_until from drivers where id=$1', [u.id]) || {}, soon = istDay(now() + 30 * DAY);
      const cust = await c.q("select u.name, count(*) trips, sum(b.fare)::int total, max(b.done_at) last from bookings b join users u on u.id=b.customer_id where b.driver_id=$1 and b.status='done' group by b.customer_id, u.name order by 2 desc, 4 desc limit 30", [u.id]);
      return { month, income, spent, profit: income - spent, trips: days.reduce((x, r) => x + r.n, 0), days, expenses: ex, unpaid: (await c.q("select id, pickup_name, drop_name, fare, done_at from bookings where driver_id=$1 and status='done' and paid is null order by done_at desc limit 30", [u.id])).map(b => ({ id: b.id, from: b.pickup_name, to: b.drop_name, fare: b.fare, at: b.done_at })), customers: cust.map(x => ({ name: x.name || 'Customer', trips: x.trips, total: x.total, last: x.last })), expiring: [['Car insurance', d.insurance_until], ['Permit', d.permit_until]].filter(x => x[1] && x[1] <= soon).map(([name, date]) => ({ name, date })), enquiries: (await c.one("select (select count(*) from bookings where driver_id=$1 and created_at > now() - interval '30 days') + (select count(*) from offers where driver_id=$1 and at > now() - interval '30 days') n", [u.id])).n };
    },
    async 'expense.add'(c, q, u) { if (!['fuel', 'toll', 'repair', 'food', 'other'].includes(q.kind)) fail(400, 'Choose a type.'); const date = day(q.date || istDay(now())); if (date > istDay(now())) fail(400, 'Choose today or an earlier date.'); await c.q('insert into expenses(id,driver_id,date,kind,amount,note) values($1,$2,$3,$4,$5,$6)', [id(), u.id, date, q.kind, int(q.amount, 'Amount', 1, 1000000), String(q.note || '').trim().slice(0, 100)]); return {}; },
    async 'expense.delete'(c, q, u) { await c.q('delete from expenses where id=$1 and driver_id=$2', [String(q.id || ''), u.id]); return {}; },

    /* ---------- chat ---------- */
    async chat(c, q, u) {
      const { t, cu } = await thread(c, q, u), d = await c.one(`${DRV} where d.id=$1`, [t.driverId]), o = u.id === cu ? { driverId: d.id, name: d.name } : { id: cu, name: (await c.one('select name from users where id=$1', [cu])).name };
      return { trip: { id: t.id, from: t.from.name, to: t.to.name, leave: t.leave, price: t.price }, other: o, list: (await c.q('select * from (select id, sender, text, at from messages where trip_id=$1 and customer_id=$2 order by at desc limit 200) x order by at', [t.id, cu])).map(m => ({ id: m.id, me: m.sender === u.id, text: m.text, at: m.at })) };
    },
    async 'chat.send'(c, q, u) {
      await limit('msg' + u.id, 40, 5 * MIN); const { t, cu } = await thread(c, q, u), text = str(q.text, 'a message', 1, 500), to = u.id === cu ? t.driverId : cu, last = await c.one('select sender, at from messages where trip_id=$1 and customer_id=$2 order by at desc limit 1', [t.id, cu]);
      if (u.id !== cu && !last && !await c.one('select 1 from bookings where trip_id=$1 and customer_id=$2', [t.id, cu])) fail(403, 'Wait for the customer to write first.');
      await c.q('insert into messages(id,trip_id,customer_id,sender,text) values($1,$2,$3,$4,$5)', [id(), t.id, cu, u.id, text]);
      if (!last || last.sender !== u.id || now() - last.at > 5 * MIN) await notify(c, to, `${u.name || 'New message'}: ${text.slice(0, 60)}`, { view: 'chat', tripId: t.id, customerId: cu }); else await changed(c, to); await changed(c, u.id); return {};
    },

    /* ---------- maps ---------- */
    /** While typing. No answer is not an error: the app always has its own list of towns. */
    async suggest(_c, q, u) { await limit('sug' + u.id, 300, HOUR); const t = str(q.q, 'a place', 3, 100), near = Number(q.lat) > 5 && Number(q.lng) > 60 ? { lat: Number(Number(q.lat).toFixed(2)), lng: Number(Number(q.lng).toFixed(2)) } : null; try { return (q.v === 2 && await maps.google?.(t, near)) || (await maps.suggest?.(t) ?? []); } catch (e) { console.error('suggest:', e.message); return []; } },
    async places(_c, q, u) { await limit('geo' + u.id, 150, HOUR); try { const t = str(q.q, 'a place', 3, 100); return (q.v === 2 && await maps.google?.(t)) || await maps.places(t); } catch (e) { if (e instanceof AppError) throw e; console.error('places:', e.message); fail(503, 'Address search is not available right now. Choose a city or use the map.'); } },
    /** Where a suggestion of Google is. Only asked for the one that was chosen. */
    async 'place.pick'(_c, q, u) { await limit('geo' + u.id, 150, HOUR); const pid = String(q.pid || ''), at = /^[\w-]{10,300}$/.test(pid) ? await maps.placeOf?.(pid) : null; if (!at) fail(409, 'This place did not open. Choose it on the map.'); return { ...place({ ...at, name: q.name }, 'a place') }; },
    async reverse(_c, q, u) { await limit('geo' + u.id, 150, HOUR); const lat = Number(q.lat), lng = Number(q.lng); if (!(Math.abs(lat) <= 90 && Math.abs(lng) <= 180)) fail(400, 'Bad location.'); return { name: await maps.reverse(lat, lng).catch(() => null) }; },

    /* ---------- admin ---------- */
    async 'admin.home'(c) {
      const one = async (sql, a) => (await c.one(sql, a)).n, act = `select count(*) n from drivers d join users u on u.id=d.id where ${ACTIVE}`, b = await c.one("select count(*) requests, count(confirmed_at) confirmed, count(*) filter (where status='done') done, count(*) filter (where cancelled_by='driver') cancels, count(*) filter (where confirmed_at >= $1) today from bookings", [D(Date.parse(istDay(now()) + 'T00:00:00+05:30'))]);
      return { customers: await one('select count(*) n from users u where not deleted and not admin and not exists (select 1 from drivers d where d.id=u.id)'), drivers: await one("select count(*) n from drivers where status='approved'"), paying: await one(act), pending: await one("select count(*) n from drivers where status='pending'"), payments: await one("select count(*) n from payments where status='pending'"), open: await one("select count(*) n from trips where status='open' and leave>now()"), today: b.today, requests: b.requests, confirmed: b.confirmed, done: b.done, driverCancels: b.cancels,
        planIncome: await one("select coalesce(sum(amount),0)::int n from payments where status='paid'"), sos: await one("select count(*) n from sos where status='open'"), openRequests: await one("select count(*) n from requests where status='open' and leave>now()"),
        days: await c.q("select to_char(g, 'YYYY-MM-DD') date, (select count(*) from bookings where (created_at at time zone 'Asia/Kolkata')::date = g::date) asked, (select count(*) from bookings where (confirmed_at at time zone 'Asia/Kolkata')::date = g::date) booked, (select count(*) from users where (created_at at time zone 'Asia/Kolkata')::date = g::date and not deleted) joined from generate_series((now() at time zone 'Asia/Kolkata')::date - 13, (now() at time zone 'Asia/Kolkata')::date, interval '1 day') g"),
        routes: (await c.q("select from_town, to_town, count(*) n from searches where at > now() - interval '7 days' group by 1,2 order by 3 desc limit 8")).map(r => ({ from: r.from_town, to: r.to_town, n: r.n })), live: (await c.q('select b.*, d.name dname from bookings b join drivers d on d.id=b.driver_id where b.status = any($1) order by b.leave limit 200', [LIVE])).map(x => ({ id: x.id, from: x.pickup_name, to: x.drop_name, status: x.status, pos: bookingOf(x).pos, driver: x.dname })), settings: await settings(c) };
    },
    async 'admin.drivers'(c, q) {
      const like = `%${String(q.q || '').trim().replace(/[%_\\]/g, '')}%`, l = await c.q(`${DRV} where d.status<>'deleted' and (d.name ilike $1 or d.plate ilike $1 or u.phone like $1) order by (d.status='pending') desc, d.created_at desc limit 200`, [like]), score = await scores(c, l.map(d => d.id)), photos = await photosOf(c, l.map(d => d.id)), docs = await c.q('select driver_id, kind, file from driver_docs where driver_id = any($1)', [l.map(d => d.id)]);
      return l.map(d => ({ id: d.id, name: d.name, car: d.car, color: d.color, plate: d.plate, seats: d.seats, photo: d.photo, carPhotos: photos[d.id] || [], slug: d.slug, home: d.home_name, year: d.car_year, carType: d.car_type, insuranceUntil: d.insurance_until, permitUntil: d.permit_until, createdAt: d.created_at, status: d.status, reason: d.reason, phone: d.phone, email: d.email, blocked: d.blocked, price: d.plan_price, planOn: planOn(d), planUntil: d.plan_until || 0, score: score(d.id), docs: Object.fromEntries(docs.filter(x => x.driver_id === d.id).map(x => [x.kind, { file: x.file }])) }));
    },
    async 'admin.users'(c, q) { const like = `%${String(q.q || '').trim().replace(/[%_\\]/g, '')}%`; return (await c.q("select u.id, u.name, u.phone, u.email, u.blocked, u.admin, u.created_at at, (select count(*) from bookings b where b.customer_id=u.id and b.status='done') trips from users u where not deleted and (name ilike $1 or phone like $1 or email ilike $1) order by created_at desc limit 200", [like])); },
    async 'admin.bookings'(c, q) { const st = { active: LIVE, waiting: OPEN, done: ['done'], cancelled: ['cancelled', 'declined'] }[q.status] || null; return (await c.q('select b.*, d.name dname, u.name cname from bookings b join drivers d on d.id=b.driver_id join users u on u.id=b.customer_id where ($1::text[] is null or b.status = any($1)) order by b.created_at desc limit 200', [st])).map(b => ({ id: b.id, from: b.pickup_name, to: b.drop_name, leave: b.leave, status: b.status, price: b.fare || b.offer, driver: b.dname, customer: b.cname, by: b.cancelled_by, reason: b.reason })); },
    async 'admin.requests'(c) { return (await c.q("select r.*, u.name cname, u.phone, (select count(*) from offers o where o.request_id=r.id) offers from requests r join users u on u.id=r.customer_id order by (r.status='open') desc, r.created_at desc limit 200")).map(r => ({ ...requestOf(r), customer: r.cname, phone: r.phone, offers: r.offers })); },
    async 'admin.resetcode'(c, q) { const u = await c.one('select id, email, phone from users where id=$1 and not admin and not deleted', [String(q.id || '')]) || fail(404, 'Account not found.'), code = digits(8); await saveReset(c, u.id, code, HOUR); return { code, login: u.email || u.phone }; },
    async 'admin.review'(c, q, u) {
      const d = await c.one("select * from drivers where id=$1 and status='pending' for update", [String(q.id || '')]) || fail(409, 'This driver is not waiting for a check.'), s = await settings(c);
      if (q.ok) { const trial = !d.trial_used && s.trialDays > 0; await c.q("update drivers set status='approved', verified_at=now(), reason=null, trial_used=trial_used or $2, plan_until=$3 where id=$1", [d.id, trial, trial ? D(Math.max(d.plan_until || 0, now()) + s.trialDays * DAY) : d.plan_until ? D(d.plan_until) : null]); await control.log(c, u, 'Approved driver', d.name); await notify(c, d.id, 'Your documents are approved. You can now start your plan.', { view: 'plan' }); }
      else { const reason = str(q.reason, 'a reason', 3, 200); await c.q("update drivers set status='rejected', reason=$2 where id=$1", [d.id, reason]); await control.log(c, u, 'Sent driver back', d.name, reason); await notify(c, d.id, `Please fix your documents: ${reason}`, { view: 'register' }); } return {};
    },
    async 'admin.payments'(c) { return c.q("select p.id, p.amount, p.days, p.method, p.ref, p.note, p.status, p.at, d.id did, d.name driver, u.phone from payments p join drivers d on d.id=p.driver_id join users u on u.id=d.id where p.status<>'created' order by (p.status='pending') desc, p.at desc limit 200"); },
    async 'admin.pay'(c, q, u) { const p = await c.one("update payments set status=$2, checked_at=now() where id=$1 and status='pending' returning *", [String(q.id || ''), q.ok ? 'paid' : 'rejected']) || fail(409, 'This payment was already checked.'); await control.log(c, u, q.ok ? 'Confirmed payment' : 'Rejected payment', (await c.one('select name from drivers where id=$1', [p.driver_id])).name, rs(p.amount)); if (q.ok) await finishPayment(c, p); else await notify(c, p.driver_id, 'We could not find your payment. Check the reference number and send it again.', { view: 'plan' }); return {}; },
    async 'admin.safety'(c) {
      const sel = 'b.id bid, b.pickup_name, b.drop_name, b.status bstatus, b.fare, b.review, b.driver_id, b.pos_lat, b.pos_lng, b.pos_at, d.name dname, du.phone dphone, cu.name cname, cu.phone cphone', join = 'join drivers d on d.id=b.driver_id join users du on du.id=d.id join users cu on cu.id=b.customer_id', n = x => ({ id: x.bid, from: x.pickup_name, to: x.drop_name, driver: x.dname, driverId: x.driver_id, driverPhone: x.dphone, customer: x.cname, customerPhone: x.cphone, pos: x.pos_at ? { lat: x.pos_lat, lng: x.pos_lng, at: x.pos_at } : null, status: x.bstatus, fare: x.fare, review: x.review });
      return { sos: (await c.q(`select s.*, ${sel} from sos s join bookings b on b.id=s.booking_id ${join} order by (s.status='open') desc, s.at desc limit 50`)).map(s => ({ id: s.id, role: s.role, at: s.at, status: s.status, pos: s.lat != null ? { lat: s.lat, lng: s.lng } : null, booking: n(s) })), offRoute: (await c.q(`select ${sel} from bookings b ${join} where b.status='live' and b.off_route is not null`)).map(n), overcharge: (await c.q(`select ${sel} from bookings b ${join} where b.overcharge order by b.done_at desc limit 50`)).map(n) };
    },
    async 'admin.sos'(c, q) { if (!await c.one("update sos set status='closed' where id=$1 returning 1 ok", [String(q.id || '')])) fail(404, 'Not found.'); return {}; },
    async 'admin.block'(c, q, u) { const x = await c.one('update users set blocked = not blocked where id=$1 and not admin and id<>$2 returning blocked, name', [String(q.id || ''), u.id]) || fail(400, 'This account cannot be blocked.'); await control.log(c, u, x.blocked ? 'Blocked account' : 'Unblocked account', x.name); if (x.blocked) { await c.q('delete from sessions where user_id=$1', [q.id]); await changed(c, q.id, { t: 'out' }); } return x; },
    /** Map services: which one is on, their keys (never sent back) and how many calls are used. The tests ask the service, so nothing here runs inside a transaction. */
    async 'admin.maps'() { return maps.admin.list(); },
    async 'admin.maps.test'(_c, q, u) { await limit('mt' + u.id, 30, HOUR); return { tests: await maps.admin.test(q) }; },
    async 'admin.maps.save'(_c, q, u) { await limit('mt' + u.id, 30, HOUR); const r = await maps.admin.save(q); await db.tx(async c => { await r.write(c, u); await control.log(c, u, r.changed ? 'Saved map key' : 'Changed map limit', MAPS[r.s]); }); return { tests: r.tests, ...await maps.admin.done(r) }; },
    async 'admin.maps.pick'(_c, q, u) { await limit('mt' + u.id, 30, HOUR); const r = await maps.admin.pick(q); await db.tx(async c => { await r.write(c); await control.log(c, u, r.what === 'map' ? 'Changed the map' : 'Changed search and routes', MAPS[r.v]); }); return maps.admin.list(); },
    async 'admin.maps.remove'(_c, q, u) { const r = await maps.admin.remove(q); await db.tx(async c => { await r.write(c); await control.log(c, u, 'Removed map key', MAPS[r.s]); }); return maps.admin.list(); },
    async 'admin.settings'(c, q, u) {
      const b = String(q.businessUpi || '').trim(); if (b && !upiOk(b)) fail(400, 'Enter a valid UPI ID for payments.'); await control.log(c, u, 'Changed settings', null, `plan ${rs(q.planPrice)} for ${q.planDays} days`);
      return settingsOf(await c.one('update settings set plan_price=$1,plan_days=$2,trial_days=$3,free_cancel_hours=$4,cancel_fee=$5,detour_km=$6,business_upi=$7,support_phone=$8 where id=1 returning *', [int(q.planPrice, 'Plan price', 1, 10000), int(q.planDays, 'Plan days', 1, 366), int(q.trialDays, 'Free trial days', 0, 90), int(q.freeCancelHours, 'Free cancel hours', 0, 48), int(q.cancelFee, 'Cancel fee', 0, 100), int(q.detourKm, 'Pickup range', 2, 50), b, String(q.supportPhone || '').replace(/[^\d+]/g, '').slice(0, 15)]));
    },
  };
  async function removeAccount(c, u) {
      if (await c.one('select 1 from bookings where (customer_id=$1 or driver_id=$1) and status = any($2)', [u.id, LIVE])) fail(409, 'Finish or cancel the active booking first.');
      await c.q('select 1 from trips where driver_id=$1 or id in (select trip_id from bookings where customer_id=$1) order by id for update', [u.id]);
      for (const b of await c.q("update bookings set status='cancelled', cancelled_by='account closed' where (customer_id=$1 or driver_id=$1) and status = any($2) returning customer_id, driver_id", [u.id, OPEN])) await changed(c, [b.customer_id, b.driver_id]);
      await c.q("update trips set status='cancelled' where driver_id=$1 and status='open'", [u.id]);
      await c.q("update messages set text='Message deleted' where sender=$1", [u.id]);
      await c.q("update drivers set name='Deleted driver', car='', color='', plate='', upi='', photo=null, status='deleted', plan_until=null, slug=null, about='', home_name=null, home_lat=null, home_lng=null where id=$1", [u.id]);
      await c.q("update requests set status='cancelled' where customer_id=$1 and status='open'", [u.id]); await c.q("update offers set status='withdrawn' where driver_id=$1 and status='open'", [u.id]); await c.q("update requests set note='' where customer_id=$1", [u.id]); await c.q("update bookings set passenger_name=null, passenger_phone=null where customer_id=$1", [u.id]);
      for (const t of ['cng_reviews where driver_id', 'car_photos where driver_id', 'driver_days where driver_id', 'expenses where driver_id', 'searches where user_id', 'password_resets where user_id', 'driver_docs where driver_id', 'files where owner', 'notifs where user_id', 'alerts where user_id', 'saved_drivers where user_id', 'push_tokens where user_id', 'sessions where user_id']) await c.q(`delete from ${t}=$1`, [u.id]);
      await c.q("update users set name='Deleted user', phone=null, email=null, pass=null, contact_name=null, contact_phone=null, deleted=true, admin=false where id=$1", [u.id]); return {};
    }
  const findUser = (c, key) => { const p = mobile(key); return p && !key.includes('@') ? c.one('select * from users where phone=$1 and not deleted', [p]) : c.one('select * from users where lower(email)=$1 and not deleted', [key]); };
  const saveReset = async (c, uid, code, ms) => c.q('insert into password_resets values($1,$2,$3,0) on conflict(user_id) do update set hash=excluded.hash, until=excluded.until, tries=0', [uid, await hash(uid + code), D(now() + ms)]);
  const myRequests = async (c, u, open) => (await c.q(`select r.*, (select count(*) from offers o where o.request_id=r.id and o.status='open') offers, (select min(o.price) from offers o where o.request_id=r.id and o.status='open') best from requests r where customer_id=$1 ${open ? "and status='open'" : ''} order by created_at desc limit 30`, [u.id])).map(r => ({ ...requestOf(r), offers: r.offers, best: r.best }));
  /** For each day: what the driver set, unless a booking says otherwise. */
  async function calendars(c, ids, first, n) {
    const last = istDay(Date.parse(first) + n * DAY), set = await c.q('select * from driver_days where driver_id = any($1) and date >= $2 and date < $3', [ids, first, last]), trips = await c.q("select driver_id, status, leave from trips where driver_id = any($1) and status in ('open','booked','live') and leave >= $2 and leave < $3", [ids, D(Date.parse(first + 'T00:00:00+05:30')), D(Date.parse(last + 'T00:00:00+05:30'))]);
    return i => Array.from({ length: n }, (_, k) => { const date = istDay(Date.parse(first) + k * DAY), t = trips.filter(x => x.driver_id === i && istDay(x.leave) === date), s = set.find(x => x.driver_id === i && x.date === date); return t.some(x => x.status !== 'open') ? { date, status: 'booked' } : t.length ? { date, status: 'returning' } : { date, status: s?.status || 'available', after: s?.after_hour ?? null }; });
  }
  async function profile(c, d, u) {
    const trips = await c.q(`select t.* from trips t join drivers d on d.id=t.driver_id join users u on u.id=d.id where t.driver_id=$1 and t.status='open' and t.leave>now() and ${ACTIVE} order by t.leave limit 10`, [d.id]), rv = await c.q("select b.review, b.rating, b.done_at, u.name from bookings b join users u on u.id=b.customer_id where b.driver_id=$1 and b.rating is not null order by b.done_at desc limit 10", [d.id]), s = await settings(c), web = control.phoneOf(d, s, false);
    return { ...card(d, await scores(c, [d.id])), phone: web.phone, team: web.team, photos: (await photosOf(c, [d.id]))[d.id] || [], trips_open: trips.map(tripOf).map(t => ({ ...t, route: { km: t.route.km, min: t.route.min } })), days: control.showsCalendar(d, s) ? (await calendars(c, [d.id], istDay(now()), 14))(d.id) : [], reviews: rv.map(r => ({ text: r.review, rating: r.rating, name: (r.name || 'Customer').split(' ')[0], at: r.done_at })), saved: u ? !!await c.one('select 1 from saved_drivers where user_id=$1 and driver_id=$2', [u.id, d.id]) : false };
  }
  const docsOf = async (c, did) => Object.fromEntries((await c.q('select kind, file, at from driver_docs where driver_id=$1', [did])).map(r => [r.kind, { file: r.file, at: r.at }]));
  const addAlert = (c, uid, date, people, p, d, max = null) => c.q('insert into alerts(id,user_id,date,people,pickup_name,pickup_lat,pickup_lng,drop_name,drop_lat,drop_lng,max_price) values($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11) on conflict do nothing', [id(), uid, date, people, p.name, p.lat, p.lng, d.name, d.lat, d.lng, max]);

  const signFile = async (fid, e) => (await hash(`file:${fid}:${e}`)).slice(0, 48);
  const control = createControl({ fail, str, int, mobile, email, dateOr, place, upiOk, id, rs, D, istDay, LIVE, OPEN, CAR_TYPES, DOCS, DRV, settings, notify, changed, link, planOn, docsOf, photosOf, scores, calendars, more, setTrip, declineOthers, removeAccount, priceOf, wayText }); Object.assign(A, control.A);
  const cng = createCng({ fail, str, id, D, km, project, settings, tellAdmins, notify, log: control.log, limit, roadRoute, place, maps, db, dev }); Object.assign(A, cng.A);
  const calls = createCalls({ settings, fail, id, limit, changed, notify, push, turn, DRV, ACTIVE }); Object.assign(A, calls.A);
  const PUBLIC = new Set(['call.decline', 'auth.signup', 'auth.login', 'auth.forgot', 'auth.reset', 'shared']);
  // These talk to outside services or must keep their counters, so they manage their own transactions.
  const OUTSIDE = new Set(['auth.signup', 'auth.login', 'auth.forgot', 'auth.reset', 'me.password', 'request.post', 'trip.post', 'booking.start', 'places', 'suggest', 'place.pick', 'cng.near', 'cng.route', 'admin.cng.import', 'admin.cng.check', 'admin.maps', 'admin.maps.test', 'admin.maps.save', 'admin.maps.pick', 'admin.maps.remove', 'reverse', 'plan.online', 'fare.check']);
  const publicFile = async fid => !!await db.one("select 1 from drivers where photo=$1 and status='approved' union all select 1 from car_photos p join drivers d on d.id=p.driver_id where p.file=$1 and d.status='approved' union all select 1 from cng_logos where file=$1", [fid]);
  return {
    publicFile,
    async call(name, q, ctx) {
      const f = Object.hasOwn(A, name) ? A[name] : fail(404, 'Unknown request.'); let u = null; q = q && typeof q === 'object' ? q : {};
      if (name === 'call.decline') u = ctx.user; if (!PUBLIC.has(name)) { u = ctx.user; if (!u) fail(401, 'Please log in.'); if (u.blocked) fail(403, 'This account is blocked. Please contact support.'); if (name.startsWith('admin.') && !u.admin) fail(403, 'Admins only.'); }
      try { return await (OUTSIDE.has(name) ? f(db, q, u, ctx) : db.tx(c => f(c, q, u, ctx))) ?? {}; }
      catch (e) { if (e.code === '23505') fail(409, /ref/.test(e.constraint) ? 'This reference number was already used.' : /plate/.test(e.constraint) ? 'This car number is already registered.' : 'This was already done. Refresh and check.'); throw e; }
    },
    fileSigned: async (fid, e, sig) => Number(e) > now() / 1000 && Number(e) < now() / 1000 + 700 && sig === await signFile(fid, e),
    canSeeFile: async (f, u) => f.owner === u.id || u.admin || await publicFile(f.id),
    onlinePaid: ({ linkId, amount, ref }) => db.tx(async c => { const p = await c.one("update payments set status='paid', checked_at=now(), ref=$2 where link_id=$1 and status='created' and amount<=$3 returning *", [linkId, ref || null, amount]); if (p) await finishPayment(c, p); return !!p; }),
    /** Pages that anyone may open on the web. */
    web: {
      driver: async slug => { const d = await db.one(`${DRV} where d.slug=$1 and d.status='approved' and not u.blocked`, [slug]); return d && profile(db, d, null); },
      town: async p => {
        const near = (await db.q(`select d.*, u.phone, u.blocked from drivers d join users u on u.id=d.id where ${ACTIVE} and d.home_lat between $1::float8 - 0.7 and $1::float8 + 0.7 and d.home_lng between $2::float8 - 0.7 and $2::float8 + 0.7 limit 100`, [p.lat, p.lng])).map(d => ({ d, km: Math.round(km([p.lat, p.lng], [d.home_lat, d.home_lng])) })).filter(x => x.km <= 60).sort((a, b) => a.km - b.km).slice(0, 30), score = await scores(db, near.map(x => x.d.id));
        const trips = (await db.q(`select t.*, d.name dname, d.slug, d.car from trips t join drivers d on d.id=t.driver_id join users u on u.id=d.id where t.status='open' and t.leave>now() and ${ACTIVE} and $1::float8 between t.min_lat-0.3 and t.max_lat+0.3 and $2::float8 between t.min_lng-0.3 and t.max_lng+0.3 order by t.leave limit 60`, [p.lat, p.lng])).filter(r => project([p.lat, p.lng], r.route.pts).off <= 25).slice(0, 12);
        return { drivers: near.map(({ d, km }) => ({ ...card(d, score), km })), trips: trips.map(r => ({ ...tripOf(r), driverName: r.dname, slug: r.slug, car: r.car })) };
      },
      board: async () => (await db.q(`select t.*, d.name dname, d.slug, d.car from trips t join drivers d on d.id=t.driver_id join users u on u.id=d.id where t.status='open' and t.leave>now() and ${ACTIVE} order by t.leave limit 8`)).map(r => ({ ...tripOf(r), route: { km: r.route.km }, driverName: r.dname, slug: r.slug, car: r.car })),
      slugs: async () => (await db.q(`select d.slug from drivers d join users u on u.id=d.id where ${ACTIVE} and slug is not null limit 5000`)).map(r => r.slug),
    },
    async ensureAdmin({ email: e, password: pw, name = 'Admin' }) {
      const pass = await passwords.hash(password(pw)), m = email(e), u = await db.one('select id, pass from users where lower(email)=$1', [m]);
      if (!u) await db.q('insert into users(id,name,email,pass,admin) values($1,$2,$3,$4,true)', [id(), name, m, pass]);
      else { const same = await passwords.check(pw, u.pass); await db.q('update users set admin=true, pass=$2 where id=$1', [u.id, same ? u.pass : pass]); if (!same) await db.q('delete from sessions where user_id=$1', [u.id]); }
    },
    cngSync: cng.sync,
    sweep: () => db.tx(async c => {
      if (!(await c.one('select pg_try_advisory_xact_lock(7262) ok')).ok) return; // only one server copy cleans up at a time
      await calls.sweep(c); await control.sweep(c); await cng.sweep(c); await c.q('delete from password_resets where until < now()'); await c.q("delete from searches where at < now() - interval '60 days'"); for (const r of await c.q("update requests set status='expired' where status='open' and leave < now() returning id")) await c.q("update offers set status='declined' where request_id=$1 and status='open'", [r.id]); await c.q('delete from sessions where until < now()'); await c.q("delete from alerts where date < (now() at time zone 'Asia/Kolkata')::date"); await c.q("delete from notifs where at < now() - interval '60 days'"); await c.q("delete from rate_limits where start < now() - interval '2 days'"); await c.q("delete from geo_cache where at < now() - interval '30 days'");
      await c.q("delete from files f where at < now() - interval '1 day' and not exists (select 1 from driver_docs d where d.file=f.id) and not exists (select 1 from drivers d where d.photo=f.id) and not exists (select 1 from car_photos p where p.file=f.id)");
      for (const t of await c.q("update trips set status='expired' where status='open' and leave < now() - interval '1 hour' returning id")) await declineOthers(c, t.id, null, 'This driver did not answer in time. Please choose another driver.');
      for (const d of await c.q("update drivers set warned_for=plan_until where status='approved' and plan_until > now() and plan_until < now() + interval '3 days' and warned_for is distinct from plan_until returning id")) await notify(c, d.id, 'Your plan ends in less than 3 days. Renew to keep getting customers.', { view: 'plan' });
    }),
  };
}
