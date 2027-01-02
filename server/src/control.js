// What the admin can change: single accounts, plans and billing, app switches, messages. Every change is written to admin_log.
const DAY = 864e5, HOUR = 36e5;

export function createControl({ fail, str, int, mobile, email, dateOr, place, upiOk, id, rs, D, istDay, LIVE, OPEN, CAR_TYPES, DOCS, DRV, settings, notify, changed, link, planOn, docsOf, photosOf, scores, calendars, more, setTrip, declineOthers, removeAccount, priceOf, wayText }) {
  const now = () => Date.now(), modes = ['booked', 'always', 'team'];
  const log = (c, u, action, target, detail = '') => c.q('insert into admin_log(admin,action,target,detail) values($1,$2,$3,$4)', [u.id, action, target, String(detail).slice(0, 300)]);
  const driver = async (c, did) => await c.one("select * from drivers where id=$1 and status<>'deleted' for update", [String(did || '')]) || fail(404, 'Driver not found.');
  const mode = (v, empty) => v === null || v === '' || v === undefined ? empty : modes.includes(v) ? v : fail(400, 'Choose who sees the number.');

  const A = {
    async 'admin.driver'(c, q) {
      const d = await c.one(`${DRV} where d.id=$1 and d.status<>'deleted'`, [String(q.id || '')]) || fail(404, 'Driver not found.'), s = await settings(c), docs = await docsOf(c, d.id);
      const types = Object.fromEntries((await c.q('select id, type from files where owner=$1', [d.id])).map(f => [f.id, f.type]));
      return { ...more(d), id: d.id, name: d.name, phone: d.phone, email: d.email, blocked: d.blocked, car: d.car, color: d.color, plate: d.plate, seats: d.seats, ac: d.ac, upi: d.upi, photo: d.photo, status: d.status, reason: d.reason, createdAt: d.created_at, insuranceUntil: d.insurance_until, permitUntil: d.permit_until,
        homePlace: d.home_name ? { name: d.home_name, lat: d.home_lat, lng: d.home_lng } : null, planOn: planOn(d), planUntil: d.plan_until || 0, planPrice: d.plan_price, price: priceOf(d, s), phoneMode: d.phone_mode, calendar: d.calendar, note: d.admin_note, aadhaarChecked: d.aadhaar_checked,
        docs: Object.fromEntries(Object.entries(docs).map(([k, v]) => [k, { ...v, pdf: types[v.file] === 'application/pdf' }])), carPhotos: (await photosOf(c, [d.id]))[d.id] || [], score: (await scores(c, [d.id]))(d.id), days: (await calendars(c, [d.id], istDay(now()), 14))(d.id),
        payments: await c.q("select id, amount, days, method, ref, note, status, at from payments where driver_id=$1 and status<>'created' order by at desc limit 12", [d.id]), defaults: { price: s.planPrice, days: s.planDays, phoneMode: s.phoneMode, calendar: s.calendar },
        trips: (await c.q("select id, from_name, to_name, leave, price, status from trips where driver_id=$1 and status in ('open','booked','live') order by leave limit 20", [d.id])).map(t => ({ id: t.id, from: t.from_name, to: t.to_name, leave: t.leave, price: t.price, status: t.status })) };
    },
    async 'admin.driver.save'(c, q, u) {
      const d = await driver(c, q.id), f = {}, has = k => q[k] !== undefined;
      if (has('name')) f.name = str(q.name, 'the full name', 2, 50); if (has('car')) f.car = str(q.car, 'the car model', 2, 40); if (has('color')) f.color = str(q.color, 'the car colour', 2, 20); if (has('seats')) f.seats = int(q.seats, 'Seats', 1, 12); if (has('ac')) f.ac = !!q.ac;
      if (has('plate')) { const p = String(q.plate).toUpperCase().replace(/[^A-Z0-9]/g, ''); if (!/^([A-Z]{2}\d{1,2}[A-Z]{0,3}\d{4}|\d{2}BH\d{4}[A-Z]{1,2})$/.test(p)) fail(400, 'Enter a valid car number, like RJ14TA1234.'); f.plate = p; }
      if (has('upi')) f.upi = upiOk(String(q.upi).trim()) ? String(q.upi).trim() : fail(400, 'Enter a valid UPI ID, like name@bank.'); if (has('carType')) f.car_type = Object.hasOwn(CAR_TYPES, q.carType) ? q.carType : fail(400, 'Choose a car type.');
      if (has('perKm')) f.per_km = q.perKm ? int(q.perKm, 'Rate per km', 5, 200) : null; if (has('year')) f.car_year = q.year ? int(q.year, 'Car year', 1995, new Date().getFullYear() + 1) : null; if (has('insuranceUntil')) f.insurance_until = dateOr(q.insuranceUntil); if (has('permitUntil')) f.permit_until = dateOr(q.permitUntil);
      if (q.home) { const h = place(q.home, 'the town'); Object.assign(f, { home_name: h.name, home_lat: h.lat, home_lng: h.lng }); }
      if (has('planPrice')) f.plan_price = q.planPrice === null || q.planPrice === '' ? null : int(q.planPrice, 'Plan price', 0, 100000); if (has('phoneMode')) f.phone_mode = mode(q.phoneMode, null); if (has('calendar')) f.calendar = q.calendar === null || q.calendar === '' ? null : !!q.calendar; if (has('note')) f.admin_note = String(q.note || '').trim().slice(0, 500);
      const k = Object.keys(f); if (!k.length) return {}; await c.q(`update drivers set ${k.map((x, i) => `${x}=$${i + 2}`).join(',')} where id=$1`, [d.id, ...Object.values(f)]);
      const names = { plan_price: 'plan price', phone_mode: 'number setting', calendar: 'calendar setting', admin_note: 'note', per_km: 'rate', car_type: 'car type', car_year: 'car year', home_name: 'town' }, diff = k.filter(x => !/_l(at|ng)$/.test(x) && String(d[x] ?? '') !== String(f[x] ?? '')); if (diff.length) await log(c, u, 'Changed driver', d.name, diff.map(x => x === 'admin_note' ? 'note' : `${names[x] || x.replace(/_/g, ' ')}: ${f[x] ?? 'app default'}`).join(', '));
      if (diff.includes('plan_price')) await notify(c, d.id, f.plan_price === null ? 'Your plan price is the usual price again.' : f.plan_price ? `Your plan price is now ${rs(f.plan_price)}.` : 'Your plan is now free.', { view: 'plan' });
      await changed(c, d.id); return {};
    },
    /** Turns one plan on or off. With an amount it is also written down as a payment. */
    async 'admin.plan'(c, q, u) {
      const d = await driver(c, q.id), s = await settings(c); if (d.status !== 'approved') fail(409, 'Approve this driver first.');
      if (q.op === 'off') { await c.q('update drivers set plan_until=now() where id=$1', [d.id]); await log(c, u, 'Turned plan off', d.name); await notify(c, d.id, 'Your plan is off. Renew it to get customers.', { view: 'plan' }); return {}; }
      if (q.op === 'until') { const day = dateOr(q.until) || fail(400, 'Choose a date.'), at = Date.parse(day + 'T23:59:00+05:30'); if (at < now() || at > now() + 1100 * DAY) fail(400, 'Choose a date in the next 3 years.'); await c.q('update drivers set plan_until=$2 where id=$1', [d.id, D(at)]); await log(c, u, 'Set plan end', d.name, day); await notify(c, d.id, 'Your plan is on.', { view: 'post' }); return {}; }
      if (q.op !== 'pay') fail(400, 'Unknown request.');
      const days = int(q.days ?? s.planDays, 'Days', 1, 400), amount = int(q.amount ?? priceOf(d, s), 'Amount', 0, 100000), method = amount === 0 ? 'free' : ['cash', 'upi'].includes(q.method) ? q.method : 'cash', ref = String(q.ref || '').replace(/\s/g, '').slice(0, 40) || null;
      await c.q("insert into payments(id,driver_id,amount,days,method,ref,note,status,checked_at) values($1,$2,$3,$4,$5,$6,$7,'paid',now())", [id(), d.id, amount, days, method, ref, String(q.note || '').trim().slice(0, 200)]);
      await c.q('update drivers set plan_until=$2 where id=$1', [d.id, D(Math.max(d.plan_until || 0, now()) + days * DAY)]); await log(c, u, amount ? 'Recorded payment' : 'Gave free days', d.name, `${rs(amount)}, ${days} days`); await notify(c, d.id, amount ? `Payment of ${rs(amount)} received. Your plan is on for ${days} more days.` : `You got ${days} free days on your plan.`, { view: 'post' }); return {};
    },
    async 'admin.billing'(c, q) {
      const month = /^\d{4}-\d\d$/.test(q.month || '') ? q.month : istDay(now()).slice(0, 7), a = month + '-01', next = istDay(Date.parse(a) + 32 * DAY).slice(0, 7) + '-01', from = D(Date.parse(a + 'T00:00:00+05:30')), to = D(Date.parse(next + 'T00:00:00+05:30')), s = await settings(c);
      const l = await c.q(`${DRV} where d.status='approved' order by d.plan_until asc nulls first limit 1000`), paid = await c.q("select driver_id, sum(amount)::int sum, max(at) last from payments where status='paid' and at >= $1 and at < $2 group by 1", [from, to]), by = Object.fromEntries(paid.map(p => [p.driver_id, p]));
      const list = l.map(d => { const left = (d.plan_until || 0) - now(); return { id: d.id, name: d.name, phone: d.phone, plate: d.plate, photo: d.photo, home: d.home_name, price: priceOf(d, s), own: d.plan_price !== null, until: d.plan_until || 0, state: left <= 0 ? 'off' : left < 5 * DAY ? 'due' : 'on', paid: by[d.id]?.sum || 0 }; });
      return { month, income: paid.reduce((x, p) => x + p.sum, 0), expected: list.filter(x => x.state !== 'off').reduce((x, d) => x + d.price, 0), on: list.filter(x => x.state !== 'off').length, due: list.filter(x => x.state === 'due').length, off: list.filter(x => x.state === 'off').length, price: s.planPrice, days: s.planDays, list,
        months: await c.q("select to_char(at at time zone 'Asia/Kolkata','YYYY-MM') m, sum(amount)::int sum, count(*) n from payments where status='paid' and at > now() - interval '370 days' group by 1 order by 1") };
    },
    async 'admin.remind'(c, q, u) {
      const l = await c.q(`${DRV} where d.status='approved' and not u.blocked and ${q.id ? 'd.id=$1' : "$1::text is null and (d.plan_until is null or d.plan_until < now() + interval '5 days')"}`, [q.id ? String(q.id) : null]), s = await settings(c); let n = 0;
      for (const d of l) { const p = priceOf(d, s); if (!p) continue; n++; await notify(c, d.id, planOn(d) ? `Your plan ends soon. Renew for ${rs(p)} to keep getting customers.` : `Your plan has ended. Renew for ${rs(p)} to get customers again.`, { view: 'plan' }); }
      await log(c, u, 'Sent plan reminder', q.id ? l[0]?.name : `${n} drivers`); return { sent: n };
    },
    async 'admin.message'(c, q, u) {
      const text = str(q.text, 'a message', 3, 300), who = q.id ? 'one' : ['drivers', 'customers', 'all'].includes(q.who) ? q.who : fail(400, 'Choose who gets it.');
      const l = await c.q(`select u.id, u.name from users u left join drivers d on d.id=u.id and d.status<>'deleted' where not u.deleted and not u.blocked and not u.admin and ${who === 'one' ? 'u.id=$1' : who === 'drivers' ? '$1::text is null and d.id is not null' : who === 'customers' ? '$1::text is null and d.id is null' : '$1::text is null'}`, [q.id ? String(q.id) : null]);
      for (const x of l) await notify(c, x.id, text); await log(c, u, 'Sent message', who === 'one' ? l[0]?.name : who, text); return { sent: l.length };
    },
    async 'admin.user'(c, q) {
      const x = await c.one('select id, name, phone, email, blocked, admin, contact_name, contact_phone, created_at from users where id=$1 and not deleted', [String(q.id || '')]) || fail(404, 'Account not found.');
      const n = await c.one("select count(*) filter (where status='done') done, count(*) filter (where status='cancelled' and cancelled_by='customer') cancelled, coalesce(sum(fare) filter (where status='done'),0)::int spent from bookings where customer_id=$1", [x.id]);
      return { id: x.id, name: x.name, phone: x.phone, email: x.email, blocked: x.blocked, admin: x.admin, at: x.created_at, contact: x.contact_name ? `${x.contact_name}, ${x.contact_phone}` : null, ...n, driver: !!await c.one("select 1 from drivers where id=$1 and status<>'deleted'", [x.id]),
        rides: (await c.q('select b.id, pickup_name, drop_name, leave, b.status, coalesce(fare, offer) price, d.name dname from bookings b join drivers d on d.id=b.driver_id where customer_id=$1 order by b.created_at desc limit 15', [x.id])).map(b => ({ id: b.id, from: b.pickup_name, to: b.drop_name, leave: b.leave, status: b.status, price: b.price, driver: b.dname })) };
    },
    async 'admin.user.save'(c, q, u) {
      const x = await c.one('select * from users where id=$1 and not deleted and not admin for update', [String(q.id || '')]) || fail(404, 'Account not found.'), name = str(q.name, 'the name', 2, 50), p = mobile(q.phone) || fail(400, 'Enter a valid mobile number.'), e = email(q.email);
      if (await c.one('select 1 from users where (phone=$1 or lower(email)=$2) and id<>$3 and not deleted', [p, e, x.id])) fail(409, 'Another account uses this number or email.');
      await c.q('update users set name=$2, phone=$3, email=$4 where id=$1', [x.id, name, p, e]); await log(c, u, 'Changed account', name, [x.name !== name && 'name', x.phone !== p && 'mobile', x.email !== e && 'email'].filter(Boolean).join(', ')); await changed(c, x.id); return {};
    },
    async 'admin.user.delete'(c, q, u) { const x = await c.one('select id, name from users where id=$1 and not deleted and not admin', [String(q.id || '')]) || fail(404, 'Account not found.'); await changed(c, x.id, { t: 'out' }); await removeAccount(c, x); await log(c, u, 'Deleted account', x.name); return {}; },
    /** Identity papers should not stay longer than needed. */
    async 'admin.doc.delete'(c, q, u) {
      const d = await driver(c, q.id); if (!Object.hasOwn(DOCS, q.kind)) fail(400, 'Unknown document.'); const f = await c.one('delete from driver_docs where driver_id=$1 and kind=$2 returning file', [d.id, q.kind]) || fail(404, 'This document is already gone.');
      await c.q('delete from files where id=$1', [f.file]); if (q.kind === 'aadhaar') await c.q('update drivers set aadhaar_checked=now() where id=$1', [d.id]); await log(c, u, q.kind === 'aadhaar' ? 'Checked and deleted Aadhaar copy' : 'Deleted document', d.name, DOCS[q.kind]); return {};
    },
    async 'admin.trips'(c) { return (await c.q("select t.*, d.name dname, d.car from trips t join drivers d on d.id=t.driver_id where t.status='open' and t.leave > now() order by t.leave limit 300")).map(t => ({ id: t.id, driverId: t.driver_id, driver: t.dname, car: t.car, from: t.from_name, to: t.to_name, leave: t.leave, seats: t.seats, price: t.price })); },
    async 'admin.trip.cancel'(c, q, u) { const t = await c.one("select * from trips where id=$1 and status='open' for update", [String(q.id || '')]) || fail(409, 'This trip is not open any more.'); await setTrip(c, t, 'cancelled'); await declineOthers(c, t.id, null, 'This trip was removed. Please choose another driver.'); await notify(c, t.driver_id, `Your trip ${wayText(t.from_name, t.to_name)} was removed by DirektCab.`); await log(c, u, 'Removed trip', `${t.from_name} to ${t.to_name}`); return {}; },
    async 'admin.booking.cancel'(c, q, u) {
      const pre = await c.one('select trip_id from bookings where id=$1', [String(q.id || '')]) || fail(404, 'Booking not found.'), t = await c.one('select * from trips where id=$1 for update', [pre.trip_id]), b = await c.one('select * from bookings where id=$1 for update', [q.id]), reason = str(q.reason, 'a reason', 3, 120); if (![...OPEN, ...LIVE].includes(b.status)) fail(409, 'This booking is already closed.');
      await c.q("update bookings set status='cancelled', cancelled_by='DirektCab team', reason=$2, cancelled_at=now(), share=null, fee=0 where id=$1", [b.id, reason]); if (LIVE.includes(b.status)) await setTrip(c, t, 'cancelled');
      for (const x of [b.customer_id, b.driver_id]) await notify(c, x, `DirektCab cancelled this booking: ${reason}`, link({ id: b.id })); await log(c, u, 'Cancelled booking', `${b.pickup_name} to ${b.drop_name}`, reason); return {};
    },
    async 'admin.switches'(c, q, u) {
      const s = await settings(c), b = (k) => q[k] === undefined ? s[k] : !!q[k], v = { calendar: b('calendar'), calls: b('calls'), requests: b('requests'), signup: b('signup'), cng: b('cng'), cngAll: b('cngAll'), phoneMode: mode(q.phoneMode, s.phoneMode), announcement: q.announcement === undefined ? s.announcement : String(q.announcement).trim().slice(0, 200) };
      if (v.phoneMode === 'team' && !s.supportPhone) fail(400, 'Save your support phone first. Customers see that number instead.');
      await c.q('update settings set calendar=$1, calls=$2, requests=$3, signup=$4, phone_mode=$5, announcement=$6, cng=$7, cng_all=$8 where id=1', [v.calendar, v.calls, v.requests, v.signup, v.phoneMode, v.announcement, v.cng, v.cngAll]);
      const d = Object.keys(v).filter(k => v[k] !== s[k]); if (d.length) await log(c, u, 'Changed app switches', null, d.map(k => `${k}: ${v[k] === true ? 'on' : v[k] === false ? 'off' : v[k] || 'empty'}`).join(', ')); return settings(c);
    },
    async 'admin.log'(c) { return c.q('select l.id, l.action, l.target, l.detail, l.at, u.name admin from admin_log l join users u on u.id=l.admin order by l.at desc limit 200'); },
  };
  /** The number a customer sees for a driver: his own, the DirektCab team, or none yet. */
  const phoneOf = (d, s, booked) => { const m = d.phone_mode || s.phoneMode; return m === 'team' ? { phone: s.supportPhone || null, team: true } : m === 'always' || booked ? { phone: d.phone, team: false } : { phone: null, team: false }; };
  const showsCalendar = (d, s) => d.calendar ?? s.calendar;

  async function sweep(c) {
    const s = await settings(c);
    for (const d of await c.q("select * from drivers where status='approved' and plan_price=0 and (plan_until is null or plan_until < now() + interval '1 day')")) await c.q('update drivers set plan_until=$2 where id=$1', [d.id, D(Math.max(d.plan_until || 0, now()) + s.planDays * DAY)]);
    // The driver says again that he is coming. Without an answer the customer and the team hear about it in time.
    for (const b of await c.q("update bookings set ready_asked=now() where status='confirmed' and ready_at is null and ready_asked is null and leave > now() and leave < now() + interval '4 hours' and confirmed_at < now() - interval '1 hour' returning id, driver_id, customer_id, pickup_name")) { await notify(c, b.driver_id, `Are you coming? Tell your customer that you will be at ${b.pickup_name.split(',')[0]} on time.`, link(b)); await notify(c, b.customer_id, 'Your trip is today. Keep your phone near you.', link(b)); }
    for (const b of await c.q("update bookings set ready_late=now() where status='confirmed' and ready_at is null and ready_late is null and ready_asked < now() - interval '1 hour' and leave > now() and leave < now() + interval '2 hours' returning id, driver_id, customer_id, pickup_name, drop_name")) { await notify(c, b.customer_id, 'Your driver has not confirmed yet. Please call now, or ask other drivers for a price.', link(b)); for (const a of await c.q('select id from users where admin and not deleted')) await notify(c, a.id, `A driver has not confirmed: ${wayText(b.pickup_name, b.drop_name)}.`, { view: 'rides' }); }
    await c.q("delete from admin_log where at < now() - interval '2 years'"); await c.q("update bookings set spot_lat=null, spot_lng=null, spot_at=null where spot_at is not null and status in ('done','cancelled')");
  }
  return { A, log, phoneOf, showsCalendar, sweep };
}
